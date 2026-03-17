import Foundation

// MARK: - Content Types

/// Content returned by MCP tools.
public enum MCPContent: Codable, Sendable {
    case text(String)
    case image(data: String, mimeType: String)
    case resource(uri: String, text: String, mimeType: String?)

    enum CodingKeys: String, CodingKey {
        case type, text, data, mimeType, uri
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .text(let text):
            try container.encode("text", forKey: .type)
            try container.encode(text, forKey: .text)
        case .image(let data, let mimeType):
            try container.encode("image", forKey: .type)
            try container.encode(data, forKey: .data)
            try container.encode(mimeType, forKey: .mimeType)
        case .resource(let uri, let text, let mimeType):
            try container.encode("resource", forKey: .type)
            try container.encode(uri, forKey: .uri)
            try container.encode(text, forKey: .text)
            try container.encodeIfPresent(mimeType, forKey: .mimeType)
        }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(String.self, forKey: .type)
        switch type {
        case "text":
            let text = try container.decode(String.self, forKey: .text)
            self = .text(text)
        case "image":
            let data = try container.decode(String.self, forKey: .data)
            let mimeType = try container.decode(String.self, forKey: .mimeType)
            self = .image(data: data, mimeType: mimeType)
        case "resource":
            let uri = try container.decode(String.self, forKey: .uri)
            let text = try container.decode(String.self, forKey: .text)
            let mimeType = try container.decodeIfPresent(String.self, forKey: .mimeType)
            self = .resource(uri: uri, text: text, mimeType: mimeType)
        default:
            throw DecodingError.dataCorrupted(
                .init(codingPath: [CodingKeys.type], debugDescription: "Unknown content type: \(type)")
            )
        }
    }
}

// MARK: - Tool Definition

/// Description of a tool exposed by the MCP server.
public struct MCPToolDefinition: Codable, Sendable {
    /// The unique name of the tool.
    public let name: String
    /// A human-readable description of what the tool does.
    public let description: String
    /// JSON Schema describing the tool's input parameters.
    public let inputSchema: JSONSchema

    public init(name: String, description: String, inputSchema: JSONSchema) {
        self.name = name
        self.description = description
        self.inputSchema = inputSchema
    }
}

// MARK: - Resource Definition

/// Description of a resource exposed by the MCP server.
public struct MCPResourceDefinition: Codable, Sendable {
    /// The URI of the resource.
    public let uri: String
    /// A human-readable name for the resource.
    public let name: String
    /// A description of the resource.
    public let description: String?
    /// The MIME type of the resource content.
    public let mimeType: String?

    public init(uri: String, name: String, description: String? = nil, mimeType: String? = nil) {
        self.uri = uri
        self.name = name
        self.description = description
        self.mimeType = mimeType
    }
}

/// Content of a resource.
public struct MCPResourceContent: Codable, Sendable {
    public let uri: String
    public let mimeType: String?
    public let text: String?
    public let blob: String?

    public init(uri: String, mimeType: String? = nil, text: String? = nil, blob: String? = nil) {
        self.uri = uri
        self.mimeType = mimeType
        self.text = text
        self.blob = blob
    }
}

// MARK: - Prompt Definition

/// Description of a prompt template exposed by the MCP server.
public struct MCPPromptDefinition: Codable, Sendable {
    /// The unique name of the prompt.
    public let name: String
    /// A description of the prompt.
    public let description: String?
    /// Arguments the prompt accepts.
    public let arguments: [MCPPromptArgument]?

    public init(name: String, description: String? = nil, arguments: [MCPPromptArgument]? = nil) {
        self.name = name
        self.description = description
        self.arguments = arguments
    }
}

/// An argument to a prompt template.
public struct MCPPromptArgument: Codable, Sendable {
    public let name: String
    public let description: String?
    public let required: Bool?

    public init(name: String, description: String? = nil, required: Bool? = nil) {
        self.name = name
        self.description = description
        self.required = required
    }
}

/// A message in a prompt response.
public struct MCPPromptMessage: Codable, Sendable {
    public let role: String
    public let content: MCPContent

    public init(role: String, content: MCPContent) {
        self.role = role
        self.content = content
    }
}

// MARK: - Server Capabilities

/// Capabilities the server advertises during initialization.
public struct ServerCapabilities: Codable, Sendable {
    public var tools: ToolCapability?
    public var resources: ResourceCapability?
    public var prompts: PromptCapability?

    public struct ToolCapability: Codable, Sendable {
        public var listChanged: Bool?
        public init(listChanged: Bool? = nil) { self.listChanged = listChanged }
    }

    public struct ResourceCapability: Codable, Sendable {
        public var subscribe: Bool?
        public var listChanged: Bool?
        public init(subscribe: Bool? = nil, listChanged: Bool? = nil) {
            self.subscribe = subscribe
            self.listChanged = listChanged
        }
    }

    public struct PromptCapability: Codable, Sendable {
        public var listChanged: Bool?
        public init(listChanged: Bool? = nil) { self.listChanged = listChanged }
    }

    public init(
        tools: ToolCapability? = nil,
        resources: ResourceCapability? = nil,
        prompts: PromptCapability? = nil
    ) {
        self.tools = tools
        self.resources = resources
        self.prompts = prompts
    }
}

// MARK: - Server Info

/// Information about the MCP server returned during initialization.
public struct ServerInfo: Codable, Sendable {
    public let name: String
    public let version: String

    public init(name: String, version: String) {
        self.name = name
        self.version = version
    }
}

// MARK: - Tool Call Result

/// The result of calling a tool.
public struct ToolCallResult: Codable, Sendable {
    public let content: [MCPContent]
    public let isError: Bool?

    public init(content: [MCPContent], isError: Bool? = nil) {
        self.content = content
        self.isError = isError
    }

    /// Create a successful text result.
    public static func text(_ text: String) -> ToolCallResult {
        ToolCallResult(content: [.text(text)])
    }

    /// Create an error result.
    public static func error(_ message: String) -> ToolCallResult {
        ToolCallResult(content: [.text(message)], isError: true)
    }
}
