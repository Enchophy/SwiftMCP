import Foundation
import Testing
@testable import SwiftMCP

// MARK: - JSON Schema Tests

@Test func stringSchema() {
    let schema = String.jsonSchema
    #expect(schema == .string)
    #expect(schema.dictionaryRepresentation["type"] == .string("string"))
}

@Test func integerSchema() {
    let schema = Int.jsonSchema
    #expect(schema == .integer)
    #expect(schema.dictionaryRepresentation["type"] == .string("integer"))
}

@Test func numberSchema() {
    let schema = Double.jsonSchema
    #expect(schema == .number)
    #expect(schema.dictionaryRepresentation["type"] == .string("number"))
}

@Test func booleanSchema() {
    let schema = Bool.jsonSchema
    #expect(schema == .boolean)
    #expect(schema.dictionaryRepresentation["type"] == .string("boolean"))
}

@Test func arraySchema() {
    let schema = [String].jsonSchema
    #expect(schema == .array(items: .string))
    #expect(schema.dictionaryRepresentation["type"] == .string("array"))
}

@Test func optionalSchema() {
    let schema = Optional<Int>.jsonSchema
    #expect(schema == .integer)
}

@Test func objectSchema() {
    let schema = JSONSchema.object(
        properties: ["name": .string, "age": .integer],
        required: ["name"]
    )
    #expect(schema.dictionaryRepresentation["type"] == .string("object"))
}

@Test func schemaRoundTrip() throws {
    let schema = JSONSchema.object(
        properties: [
            "query": .string,
            "limit": .integer,
            "tags": .array(items: .string),
        ],
        required: ["query"]
    )
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    let data = try encoder.encode(schema)
    let decoded = try JSONDecoder().decode(JSONSchema.self, from: data)
    #expect(schema == decoded)
}

// MARK: - JSON-RPC Message Tests

@Test func parseRequest() throws {
    let json = """
    {"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2024-11-05"}}
    """
    let request = try parseJSONRPCRequest(from: json.data(using: .utf8)!)
    #expect(request.jsonrpc == "2.0")
    #expect(request.id == .int(1))
    #expect(request.method == "initialize")
    #expect(request.params != nil)
}

@Test func parseRequestWithStringID() throws {
    let json = """
    {"jsonrpc":"2.0","id":"abc-123","method":"tools/list"}
    """
    let request = try parseJSONRPCRequest(from: json.data(using: .utf8)!)
    #expect(request.id == .string("abc-123"))
    #expect(request.method == "tools/list")
}

@Test func parseNotification() throws {
    let json = """
    {"jsonrpc":"2.0","method":"notifications/initialized"}
    """
    let request = try parseJSONRPCRequest(from: json.data(using: .utf8)!)
    #expect(request.id == nil)
    #expect(request.method == "notifications/initialized")
}

@Test func encodeResponse() throws {
    let response = JSONRPCResponse(id: .int(1), result: .object(["key": .string("value")]))
    let data = try encodeJSONRPCResponse(response)
    let str = String(data: data, encoding: .utf8)!
    #expect(str.contains("\"jsonrpc\""))
    #expect(str.contains("\"result\""))
}

@Test func encodeErrorResponse() throws {
    let response = JSONRPCResponse(
        id: .int(1),
        error: JSONRPCError(code: -32601, message: "Method not found")
    )
    let data = try encodeJSONRPCResponse(response)
    let str = String(data: data, encoding: .utf8)!
    #expect(str.contains("-32601"))
    #expect(str.contains("Method not found"))
}

// MARK: - JSONValue Tests

@Test func jsonValueTypes() {
    #expect(JSONValue.string("hello").stringValue == "hello")
    #expect(JSONValue.int(42).intValue == 42)
    #expect(JSONValue.double(3.14).doubleValue == 3.14)
    #expect(JSONValue.bool(true).boolValue == true)
    #expect(JSONValue.array([.int(1)]).arrayValue != nil)
    #expect(JSONValue.object(["a": .int(1)]).objectValue != nil)
    #expect(JSONValue.null.stringValue == nil)
}

@Test func jsonValueRoundTrip() throws {
    let value = JSONValue.object([
        "name": .string("test"),
        "count": .int(42),
        "active": .bool(true),
        "tags": .array([.string("a"), .string("b")]),
        "meta": .null,
    ])
    let data = try JSONEncoder().encode(value)
    let decoded = try JSONDecoder().decode(JSONValue.self, from: data)
    #expect(value == decoded)
}

// MARK: - Tool Registry Tests

@Test func toolRegistration() async {
    let registry = ToolRegistry()
    let tool = RegisteredTool(
        definition: MCPToolDefinition(
            name: "test",
            description: "A test tool",
            inputSchema: .object(properties: [:], required: [])
        ),
        handler: { _ in .text("ok") }
    )
    await registry.register(tool)
    #expect(await registry.count == 1)
    #expect(await registry.hasTool(named: "test") == true)
}

@Test func toolList() async {
    let registry = ToolRegistry()
    let tool1 = RegisteredTool(
        definition: MCPToolDefinition(
            name: "tool1",
            description: "First tool",
            inputSchema: .object(properties: ["x": .integer], required: ["x"])
        ),
        handler: { _ in .text("1") }
    )
    let tool2 = RegisteredTool(
        definition: MCPToolDefinition(
            name: "tool2",
            description: "Second tool",
            inputSchema: .object(properties: [:], required: [])
        ),
        handler: { _ in .text("2") }
    )
    await registry.register(tool1)
    await registry.register(tool2)

    let tools = await registry.listTools()
    #expect(tools.count == 2)
    #expect(tools.contains { $0.name == "tool1" })
    #expect(tools.contains { $0.name == "tool2" })
}

@Test func toolCall() async throws {
    let registry = ToolRegistry()
    let tool = RegisteredTool(
        definition: MCPToolDefinition(
            name: "greet",
            description: "Greet someone",
            inputSchema: .object(properties: ["name": .string], required: ["name"])
        ),
        handler: { args in
            let name: String = try extractArgument("name", from: args)
            return .text("Hello, \(name)!")
        }
    )
    await registry.register(tool)

    let result = try await registry.call(name: "greet", arguments: ["name": .string("World")])
    #expect(result.content.count == 1)
    if case .text(let text) = result.content[0] {
        #expect(text == "Hello, World!")
    } else {
        Issue.record("Expected text content")
    }
}

@Test func toolNotFound() async {
    let registry = ToolRegistry()
    do {
        _ = try await registry.call(name: "nonexistent", arguments: [:])
        Issue.record("Should have thrown")
    } catch let error as MCPError {
        if case .toolNotFound(let name) = error {
            #expect(name == "nonexistent")
        } else {
            Issue.record("Wrong error type: \(error)")
        }
    } catch {
        Issue.record("Unexpected error: \(error)")
    }
}

// MARK: - Argument Extraction Tests

@Test func extractStringArgument() throws {
    let args: [String: JSONValue] = ["name": .string("Alice")]
    let name: String = try SwiftMCP.extractArgument("name", from: args)
    #expect(name == "Alice")
}

@Test func extractIntArgument() throws {
    let args: [String: JSONValue] = ["count": .int(42)]
    let count: Int = try SwiftMCP.extractArgument("count", from: args)
    #expect(count == 42)
}

@Test func extractBoolArgument() throws {
    let args: [String: JSONValue] = ["flag": .bool(true)]
    let flag: Bool = try SwiftMCP.extractArgument("flag", from: args)
    #expect(flag == true)
}

@Test func extractDoubleArgument() throws {
    let args: [String: JSONValue] = ["value": .double(3.14)]
    let value: Double = try SwiftMCP.extractArgument("value", from: args)
    #expect(abs(value - 3.14) < 0.001)
}

@Test func extractOptionalPresent() throws {
    let args: [String: JSONValue] = ["name": .string("Bob")]
    let name: String? = try extractOptionalArgument("name", from: args)
    #expect(name == "Bob")
}

@Test func extractOptionalMissing() throws {
    let args: [String: JSONValue] = [:]
    let name: String? = try extractOptionalArgument("name", from: args)
    #expect(name == nil)
}

@Test func extractMissingRequiredArgument() throws {
    let args: [String: JSONValue] = [:]
    #expect(throws: MCPError.self) {
        let _: String = try SwiftMCP.extractArgument("name", from: args)
    }
}

@Test func extractWrongTypeArgument() throws {
    let args: [String: JSONValue] = ["name": .int(42)]
    #expect(throws: MCPError.self) {
        let _: String = try SwiftMCP.extractArgument("name", from: args)
    }
}

// MARK: - MCPServer Integration Tests

@Test func initializeHandshake() async throws {
    let server = MCPServer(name: "test-server", version: "1.0.0")
    try await Task.sleep(nanoseconds: 10_000_000)

    let request = """
    {"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2024-11-05","capabilities":{},"clientInfo":{"name":"test","version":"1.0"}}}
    """

    let responseData = await server.handleMessage(request.data(using: .utf8)!)
    #expect(responseData != nil)

    let response = try JSONDecoder().decode(JSONRPCResponse.self, from: responseData!)
    #expect(response.id == .int(1))
    #expect(response.error == nil)
    #expect(response.result != nil)

    if case .object(let obj) = response.result {
        if case .object(let serverInfo) = obj["serverInfo"] {
            #expect(serverInfo["name"] == .string("test-server"))
            #expect(serverInfo["version"] == .string("1.0.0"))
        } else {
            Issue.record("Missing serverInfo")
        }
    } else {
        Issue.record("Result should be an object")
    }
}

@Test func toolsListViaServer() async throws {
    let server = MCPServer(name: "test", version: "1.0")
    server.tool(
        "add",
        description: "Add numbers",
        params: (name: "a", type: Int.self),
        (name: "b", type: Int.self),
        handler: { (a: Int, b: Int) -> Int in a + b }
    )
    try await Task.sleep(nanoseconds: 50_000_000)

    let request = """
    {"jsonrpc":"2.0","id":2,"method":"tools/list"}
    """

    let responseData = await server.handleMessage(request.data(using: .utf8)!)
    #expect(responseData != nil)

    let response = try JSONDecoder().decode(JSONRPCResponse.self, from: responseData!)
    #expect(response.error == nil)

    if case .object(let obj) = response.result,
       case .array(let tools) = obj["tools"] {
        #expect(tools.count == 1)
        if case .object(let tool) = tools[0] {
            #expect(tool["name"] == .string("add"))
            #expect(tool["description"] == .string("Add numbers"))
        }
    } else {
        Issue.record("Expected tools array in result")
    }
}

@Test func toolCallViaServer() async throws {
    let server = MCPServer(name: "test", version: "1.0")
    server.tool(
        "add",
        description: "Add numbers",
        params: (name: "a", type: Int.self),
        (name: "b", type: Int.self),
        handler: { (a: Int, b: Int) -> Int in a + b }
    )
    try await Task.sleep(nanoseconds: 50_000_000)

    let request = """
    {"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"add","arguments":{"a":3,"b":4}}}
    """

    let responseData = await server.handleMessage(request.data(using: .utf8)!)
    #expect(responseData != nil)

    let response = try JSONDecoder().decode(JSONRPCResponse.self, from: responseData!)
    #expect(response.error == nil)

    if case .object(let obj) = response.result,
       case .array(let content) = obj["content"],
       case .object(let item) = content.first,
       case .string(let text) = item["text"] {
        #expect(text == "7")
    } else {
        Issue.record("Expected text content with result")
    }
}

@Test func pingResponse() async throws {
    let server = MCPServer(name: "test", version: "1.0")

    let request = """
    {"jsonrpc":"2.0","id":4,"method":"ping"}
    """

    let responseData = await server.handleMessage(request.data(using: .utf8)!)
    #expect(responseData != nil)

    let response = try JSONDecoder().decode(JSONRPCResponse.self, from: responseData!)
    #expect(response.error == nil)
    #expect(response.result == .object([:]))
}

@Test func methodNotFound() async throws {
    let server = MCPServer(name: "test", version: "1.0")

    let request = """
    {"jsonrpc":"2.0","id":5,"method":"nonexistent/method"}
    """

    let responseData = await server.handleMessage(request.data(using: .utf8)!)
    #expect(responseData != nil)

    let response = try JSONDecoder().decode(JSONRPCResponse.self, from: responseData!)
    #expect(response.error != nil)
    #expect(response.error?.code == -32601)
}

@Test func notificationNoResponse() async throws {
    let server = MCPServer(name: "test", version: "1.0")

    let request = """
    {"jsonrpc":"2.0","method":"notifications/initialized"}
    """

    let responseData = await server.handleMessage(request.data(using: .utf8)!)
    #expect(responseData == nil)
}

// MARK: - MCPContent Tests

@Test func textContentCoding() throws {
    let content = MCPContent.text("Hello, world!")
    let data = try JSONEncoder().encode(content)
    let decoded = try JSONDecoder().decode(MCPContent.self, from: data)
    if case .text(let text) = decoded {
        #expect(text == "Hello, world!")
    } else {
        Issue.record("Expected text content")
    }
}

@Test func imageContentCoding() throws {
    let content = MCPContent.image(data: "base64data", mimeType: "image/png")
    let data = try JSONEncoder().encode(content)
    let decoded = try JSONDecoder().decode(MCPContent.self, from: data)
    if case .image(let imgData, let mimeType) = decoded {
        #expect(imgData == "base64data")
        #expect(mimeType == "image/png")
    } else {
        Issue.record("Expected image content")
    }
}

// MARK: - MCPError Tests

@Test func errorCodes() {
    #expect(MCPError.parseError("test").code == -32700)
    #expect(MCPError.methodNotFound("test").code == -32601)
    #expect(MCPError.invalidParams("test").code == -32602)
    #expect(MCPError.internalError("test").code == -32603)
}

// MARK: - Resource Tests

@Test func resourceRegistrationAndList() async throws {
    let server = MCPServer(name: "test", version: "1.0")
    server.resource(
        uri: "file:///test.txt",
        name: "Test File",
        description: "A test file",
        mimeType: "text/plain"
    ) { _ in
        MCPResourceContent(uri: "file:///test.txt", text: "Hello!")
    }

    let request = """
    {"jsonrpc":"2.0","id":1,"method":"resources/list"}
    """
    let responseData = await server.handleMessage(request.data(using: .utf8)!)
    let response = try JSONDecoder().decode(JSONRPCResponse.self, from: responseData!)
    #expect(response.error == nil)

    if case .object(let obj) = response.result,
       case .array(let resources) = obj["resources"] {
        #expect(resources.count == 1)
    } else {
        Issue.record("Expected resources array")
    }
}

// MARK: - Prompt Tests

@Test func promptRegistrationAndList() async throws {
    let server = MCPServer(name: "test", version: "1.0")
    server.prompt(
        "greet",
        description: "Generate a greeting",
        arguments: [MCPPromptArgument(name: "name", description: "Name to greet", required: true)]
    ) { args in
        let name = args["name"] ?? "World"
        return [MCPPromptMessage(role: "user", content: .text("Hello, \(name)!"))]
    }

    let request = """
    {"jsonrpc":"2.0","id":1,"method":"prompts/list"}
    """
    let responseData = await server.handleMessage(request.data(using: .utf8)!)
    let response = try JSONDecoder().decode(JSONRPCResponse.self, from: responseData!)
    #expect(response.error == nil)

    if case .object(let obj) = response.result,
       case .array(let prompts) = obj["prompts"] {
        #expect(prompts.count == 1)
    } else {
        Issue.record("Expected prompts array")
    }
}
