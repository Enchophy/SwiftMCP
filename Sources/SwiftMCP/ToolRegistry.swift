import Foundation

/// A registered tool with its definition and invocation handler.
public struct RegisteredTool: Sendable {
    /// The tool's definition (name, description, schema).
    public let definition: MCPToolDefinition
    /// The handler that invokes the tool with JSON arguments and returns a result.
    public let handler: @Sendable ([String: JSONValue]) async throws -> ToolCallResult
}

/// Thread-safe registry for MCP tools.
public actor ToolRegistry {
    private var tools: [String: RegisteredTool] = [:]

    public init() {}

    /// Register a tool with its definition and handler.
    public func register(_ tool: RegisteredTool) {
        tools[tool.definition.name] = tool
    }

    /// List all registered tool definitions.
    public func listTools() -> [MCPToolDefinition] {
        tools.values.map(\.definition)
    }

    /// Call a tool by name with the given arguments.
    public func call(name: String, arguments: [String: JSONValue]) async throws -> ToolCallResult {
        guard let tool = tools[name] else {
            throw MCPError.toolNotFound(name)
        }
        return try await tool.handler(arguments)
    }

    /// Check if a tool with the given name exists.
    public func hasTool(named name: String) -> Bool {
        tools[name] != nil
    }

    /// The number of registered tools.
    public var count: Int { tools.count }
}

// MARK: - Argument Extraction Helpers

/// Extract a typed value from JSON arguments.
public func extractArgument<T>(_ key: String, from args: [String: JSONValue]) throws -> T {
    guard let value = args[key] else {
        throw MCPError.invalidParams("Missing required argument: \(key)")
    }
    return try convertJSONValue(value, to: T.self, key: key)
}

/// Extract an optional typed value from JSON arguments.
public func extractOptionalArgument<T>(_ key: String, from args: [String: JSONValue]) throws -> T? {
    guard let value = args[key] else { return nil }
    if case .null = value { return nil }
    return try convertJSONValue(value, to: T.self, key: key)
}

private func convertJSONValue<T>(_ value: JSONValue, to type: T.Type, key: String) throws -> T {
    if T.self == String.self {
        guard let v = value.stringValue else {
            throw MCPError.invalidParams("Argument '\(key)' must be a string")
        }
        return v as! T
    } else if T.self == Int.self {
        guard let v = value.intValue else {
            throw MCPError.invalidParams("Argument '\(key)' must be an integer")
        }
        return v as! T
    } else if T.self == Double.self {
        guard let v = value.doubleValue else {
            throw MCPError.invalidParams("Argument '\(key)' must be a number")
        }
        return v as! T
    } else if T.self == Float.self {
        guard let v = value.doubleValue else {
            throw MCPError.invalidParams("Argument '\(key)' must be a number")
        }
        return Float(v) as! T
    } else if T.self == Bool.self {
        guard let v = value.boolValue else {
            throw MCPError.invalidParams("Argument '\(key)' must be a boolean")
        }
        return v as! T
    } else if T.self == [String].self {
        guard let arr = value.arrayValue else {
            throw MCPError.invalidParams("Argument '\(key)' must be an array")
        }
        let strings = try arr.enumerated().map { i, v in
            guard let s = v.stringValue else {
                throw MCPError.invalidParams("Argument '\(key)[\(i)]' must be a string")
            }
            return s
        }
        return strings as! T
    } else if T.self == [Int].self {
        guard let arr = value.arrayValue else {
            throw MCPError.invalidParams("Argument '\(key)' must be an array")
        }
        let ints = try arr.enumerated().map { i, v in
            guard let n = v.intValue else {
                throw MCPError.invalidParams("Argument '\(key)[\(i)]' must be an integer")
            }
            return n
        }
        return ints as! T
    } else {
        // Fall back to re-encoding through JSON for Codable types
        guard let decodableType = T.self as? Decodable.Type else {
            throw MCPError.invalidParams("Cannot convert argument '\(key)' to \(T.self)")
        }
        let encoder = JSONEncoder()
        let data = try encoder.encode(value)
        let decoded = try decodableType.init(from: JSONDecoder(), data: data)
        return decoded as! T
    }
}

private extension Decodable {
    init(from decoder: JSONDecoder, data: Data) throws {
        self = try decoder.decode(Self.self, from: data)
    }
}
