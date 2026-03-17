import Foundation

/// An MCP (Model Context Protocol) server.
///
/// `MCPServer` is the main entry point for building MCP servers in Swift.
/// Register tools, resources, and prompts, then call `run()` to start serving.
///
/// ```swift
/// let server = MCPServer(name: "my-server", version: "1.0")
///
/// server.tool("add", description: "Add two numbers") {
///     (a: Int, b: Int) -> Int in
///     return a + b
/// }
///
/// server.run()
/// ```
public final class MCPServer: @unchecked Sendable {
    /// The server name.
    public let name: String
    /// The server version.
    public let version: String

    private let toolRegistry = ToolRegistry()
    private var resources: [MCPResourceDefinition] = []
    private var resourceHandlers: [String: @Sendable (String) async throws -> MCPResourceContent] = [:]
    private var prompts: [MCPPromptDefinition] = []
    private var promptHandlers: [String: @Sendable ([String: String]) async throws -> [MCPPromptMessage]] = [:]
    private let lock = NSLock()

    /// Create a new MCP server.
    /// - Parameters:
    ///   - name: The server name advertised to clients.
    ///   - version: The server version string.
    public init(name: String, version: String) {
        self.name = name
        self.version = version
    }

    // MARK: - Tool Registration

    /// Register a tool with no parameters.
    @discardableResult
    public func tool<R: Encodable & Sendable>(
        _ name: String,
        description: String,
        handler: @escaping @Sendable () async throws -> R
    ) -> Self {
        let definition = MCPToolDefinition(
            name: name,
            description: description,
            inputSchema: .object(properties: [:], required: [])
        )
        let registered = RegisteredTool(definition: definition) { _ in
            let result = try await handler()
            return encodeResult(result)
        }
        Task { await toolRegistry.register(registered) }
        return self
    }

    /// Register a tool with one parameter.
    @discardableResult
    public func tool<A: JSONSchemaRepresentable & Sendable, R: Encodable & Sendable>(
        _ name: String,
        description: String,
        param p1: (name: String, type: A.Type),
        handler: @escaping @Sendable (A) async throws -> R
    ) -> Self {
        let schema = JSONSchema.object(
            properties: [p1.name: A.jsonSchema],
            required: [p1.name]
        )
        let definition = MCPToolDefinition(name: name, description: description, inputSchema: schema)
        let p1Name = p1.name
        let registered = RegisteredTool(definition: definition) { args in
            let a: A = try extractArgument(p1Name, from: args)
            let result = try await handler(a)
            return encodeResult(result)
        }
        Task { await toolRegistry.register(registered) }
        return self
    }

    /// Register a tool with two parameters.
    @discardableResult
    public func tool<A: JSONSchemaRepresentable & Sendable, B: JSONSchemaRepresentable & Sendable, R: Encodable & Sendable>(
        _ name: String,
        description: String,
        params p1: (name: String, type: A.Type),
        _ p2: (name: String, type: B.Type),
        handler: @escaping @Sendable (A, B) async throws -> R
    ) -> Self {
        let schema = JSONSchema.object(
            properties: [p1.name: A.jsonSchema, p2.name: B.jsonSchema],
            required: [p1.name, p2.name]
        )
        let definition = MCPToolDefinition(name: name, description: description, inputSchema: schema)
        let p1Name = p1.name
        let p2Name = p2.name
        let registered = RegisteredTool(definition: definition) { args in
            let a: A = try extractArgument(p1Name, from: args)
            let b: B = try extractArgument(p2Name, from: args)
            let result = try await handler(a, b)
            return encodeResult(result)
        }
        Task { await toolRegistry.register(registered) }
        return self
    }

    /// Register a tool with three parameters.
    @discardableResult
    public func tool<A: JSONSchemaRepresentable & Sendable, B: JSONSchemaRepresentable & Sendable, C: JSONSchemaRepresentable & Sendable, R: Encodable & Sendable>(
        _ name: String,
        description: String,
        params p1: (name: String, type: A.Type),
        _ p2: (name: String, type: B.Type),
        _ p3: (name: String, type: C.Type),
        handler: @escaping @Sendable (A, B, C) async throws -> R
    ) -> Self {
        let schema = JSONSchema.object(
            properties: [p1.name: A.jsonSchema, p2.name: B.jsonSchema, p3.name: C.jsonSchema],
            required: [p1.name, p2.name, p3.name]
        )
        let definition = MCPToolDefinition(name: name, description: description, inputSchema: schema)
        let p1Name = p1.name
        let p2Name = p2.name
        let p3Name = p3.name
        let registered = RegisteredTool(definition: definition) { args in
            let a: A = try extractArgument(p1Name, from: args)
            let b: B = try extractArgument(p2Name, from: args)
            let c: C = try extractArgument(p3Name, from: args)
            let result = try await handler(a, b, c)
            return encodeResult(result)
        }
        Task { await toolRegistry.register(registered) }
        return self
    }

    /// Register a tool with a raw handler that receives JSON arguments directly.
    @discardableResult
    public func tool(
        _ name: String,
        description: String,
        schema: JSONSchema,
        handler: @escaping @Sendable ([String: JSONValue]) async throws -> ToolCallResult
    ) -> Self {
        let definition = MCPToolDefinition(name: name, description: description, inputSchema: schema)
        let registered = RegisteredTool(definition: definition, handler: handler)
        Task { await toolRegistry.register(registered) }
        return self
    }

    // MARK: - Resource Registration

    /// Register a resource.
    @discardableResult
    public func resource(
        uri: String,
        name: String,
        description: String? = nil,
        mimeType: String? = nil,
        handler: @escaping @Sendable (String) async throws -> MCPResourceContent
    ) -> Self {
        lock.lock()
        resources.append(MCPResourceDefinition(uri: uri, name: name, description: description, mimeType: mimeType))
        resourceHandlers[uri] = handler
        lock.unlock()
        return self
    }

    // MARK: - Prompt Registration

    /// Register a prompt template.
    @discardableResult
    public func prompt(
        _ name: String,
        description: String? = nil,
        arguments: [MCPPromptArgument]? = nil,
        handler: @escaping @Sendable ([String: String]) async throws -> [MCPPromptMessage]
    ) -> Self {
        lock.lock()
        prompts.append(MCPPromptDefinition(name: name, description: description, arguments: arguments))
        promptHandlers[name] = handler
        lock.unlock()
        return self
    }

    // MARK: - Running the Server

    /// Run the server with the specified transport.
    /// - Parameter transport: The transport configuration. Defaults to `.stdio`.
    public func run(transport: TransportConfig = .stdio) {
        let transportImpl: MCPTransport
        switch transport {
        case .stdio:
            transportImpl = StdioTransport()
        case .http(let host, let port):
            transportImpl = HTTPTransport(host: host, port: port)
        }

        // Use a semaphore to keep the process alive
        let semaphore = DispatchSemaphore(value: 0)

        Task {
            do {
                try await transportImpl.start { [weak self] data in
                    guard let self = self else { return nil }
                    return await self.handleMessage(data)
                }
            } catch {
                FileHandle.standardError.write(
                    "Server error: \(error.localizedDescription)\n".data(using: .utf8)!
                )
            }
            semaphore.signal()
        }

        semaphore.wait()
    }

    /// Run the server asynchronously with the specified transport.
    /// - Parameter transport: The transport configuration. Defaults to `.stdio`.
    public func runAsync(transport: TransportConfig = .stdio) async throws {
        let transportImpl: MCPTransport
        switch transport {
        case .stdio:
            transportImpl = StdioTransport()
        case .http(let host, let port):
            transportImpl = HTTPTransport(host: host, port: port)
        }

        try await transportImpl.start { [weak self] data in
            guard let self = self else { return nil }
            return await self.handleMessage(data)
        }
    }

    // MARK: - Message Handling

    /// Handle an incoming JSON-RPC message and return the response.
    public func handleMessage(_ data: Data) async -> Data? {
        do {
            let request = try parseJSONRPCRequest(from: data)

            // Notifications (no id) don't get responses
            if request.id == nil {
                await handleNotification(request)
                return nil
            }

            let result = try await dispatch(request)
            let response = JSONRPCResponse(id: request.id, result: result)
            return try encodeJSONRPCResponse(response)
        } catch let error as MCPError {
            // Try to extract the ID from the raw data for error responses
            let id = extractID(from: data)
            let response = JSONRPCResponse(
                id: id,
                error: JSONRPCError(code: error.code, message: error.localizedDescription)
            )
            return try? encodeJSONRPCResponse(response)
        } catch {
            let id = extractID(from: data)
            let response = JSONRPCResponse(
                id: id,
                error: JSONRPCError(code: -32603, message: error.localizedDescription)
            )
            return try? encodeJSONRPCResponse(response)
        }
    }

    private func handleNotification(_ request: JSONRPCRequest) async {
        // Handle known notifications silently
        switch request.method {
        case "notifications/initialized", "notifications/cancelled":
            break
        default:
            break
        }
    }

    private func dispatch(_ request: JSONRPCRequest) async throws -> JSONValue {
        switch request.method {
        case "initialize":
            return try encodeToJSONValue(buildInitializeResult())

        case "ping":
            return .object([:])

        case "tools/list":
            let tools = await toolRegistry.listTools()
            return try encodeToJSONValue(["tools": tools])

        case "tools/call":
            return try await handleToolCall(request.params)

        case "resources/list":
            let res = lock.withLock { resources }
            return try encodeToJSONValue(["resources": res])

        case "resources/read":
            return try await handleResourceRead(request.params)

        case "prompts/list":
            let p = lock.withLock { prompts }
            return try encodeToJSONValue(["prompts": p])

        case "prompts/get":
            return try await handlePromptGet(request.params)

        default:
            throw MCPError.methodNotFound(request.method)
        }
    }

    private func buildInitializeResult() -> InitializeResult {
        var capabilities = ServerCapabilities()

        Task {
            if await toolRegistry.count > 0 {
                capabilities.tools = .init()
            }
        }

        // Always advertise tool capability since tools may be added
        capabilities.tools = ServerCapabilities.ToolCapability()

        lock.lock()
        if !resources.isEmpty {
            capabilities.resources = ServerCapabilities.ResourceCapability()
        }
        if !prompts.isEmpty {
            capabilities.prompts = ServerCapabilities.PromptCapability()
        }
        lock.unlock()

        return InitializeResult(
            protocolVersion: "2024-11-05",
            capabilities: capabilities,
            serverInfo: ServerInfo(name: name, version: version)
        )
    }

    private func handleToolCall(_ params: [String: JSONValue]?) async throws -> JSONValue {
        guard let params = params,
              let nameValue = params["name"],
              let name = nameValue.stringValue else {
            throw MCPError.invalidParams("Missing 'name' in tools/call")
        }

        var arguments: [String: JSONValue] = [:]
        if let argsValue = params["arguments"], let argsObj = argsValue.objectValue {
            arguments = argsObj
        }

        do {
            let result = try await toolRegistry.call(name: name, arguments: arguments)
            return try encodeToJSONValue(result)
        } catch let error as MCPError {
            let errorResult = ToolCallResult.error(error.localizedDescription)
            return try encodeToJSONValue(errorResult)
        } catch {
            let errorResult = ToolCallResult.error(error.localizedDescription)
            return try encodeToJSONValue(errorResult)
        }
    }

    private func handleResourceRead(_ params: [String: JSONValue]?) async throws -> JSONValue {
        guard let params = params,
              let uriValue = params["uri"],
              let uri = uriValue.stringValue else {
            throw MCPError.invalidParams("Missing 'uri' in resources/read")
        }

        let handler = lock.withLock { resourceHandlers[uri] }

        guard let handler = handler else {
            throw MCPError.resourceNotFound(uri)
        }

        let content = try await handler(uri)
        return try encodeToJSONValue(["contents": [content]])
    }

    private func handlePromptGet(_ params: [String: JSONValue]?) async throws -> JSONValue {
        guard let params = params,
              let nameValue = params["name"],
              let name = nameValue.stringValue else {
            throw MCPError.invalidParams("Missing 'name' in prompts/get")
        }

        let (handler, def) = lock.withLock {
            (promptHandlers[name], prompts.first { $0.name == name })
        }

        guard let handler = handler else {
            throw MCPError.promptNotFound(name)
        }

        var args: [String: String] = [:]
        if let argsValue = params["arguments"], let argsObj = argsValue.objectValue {
            for (key, value) in argsObj {
                if let str = value.stringValue {
                    args[key] = str
                }
            }
        }

        let messages = try await handler(args)
        return try encodeToJSONValue(PromptGetResult(description: def?.description, messages: messages))
    }

    private func extractID(from data: Data) -> JSONRPCID? {
        guard let dict = try? JSONDecoder().decode([String: JSONValue].self, from: data),
              let idValue = dict["id"] else {
            return nil
        }
        switch idValue {
        case .int(let v): return .int(v)
        case .string(let v): return .string(v)
        default: return nil
        }
    }
}

// MARK: - Internal Types

struct InitializeResult: Encodable {
    let protocolVersion: String
    let capabilities: ServerCapabilities
    let serverInfo: ServerInfo
}

struct PromptGetResult: Encodable {
    let description: String?
    let messages: [MCPPromptMessage]
}

// MARK: - Helpers

func encodeToJSONValue<T: Encodable>(_ value: T) throws -> JSONValue {
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    let data = try encoder.encode(value)
    return try JSONDecoder().decode(JSONValue.self, from: data)
}

func encodeResult<R: Encodable>(_ result: R) -> ToolCallResult {
    if let content = result as? MCPContent {
        return ToolCallResult(content: [content])
    }
    if let callResult = result as? ToolCallResult {
        return callResult
    }
    if let contents = result as? [MCPContent] {
        return ToolCallResult(content: contents)
    }

    // Convert to string representation
    if let str = result as? String {
        return .text(str)
    }
    if let data = try? JSONEncoder().encode(result),
       let str = String(data: data, encoding: .utf8) {
        return .text(str)
    }
    return .text(String(describing: result))
}
