import Foundation

/// Errors that can occur during MCP operations.
public enum MCPError: Error, LocalizedError {
    /// The requested method is not recognized.
    case methodNotFound(String)
    /// Invalid parameters were provided.
    case invalidParams(String)
    /// An internal server error occurred.
    case internalError(String)
    /// Failed to parse a JSON-RPC message.
    case parseError(String)
    /// The requested tool was not found.
    case toolNotFound(String)
    /// The requested resource was not found.
    case resourceNotFound(String)
    /// The requested prompt was not found.
    case promptNotFound(String)
    /// Transport-level error.
    case transportError(String)

    public var errorDescription: String? {
        switch self {
        case .methodNotFound(let m): return "Method not found: \(m)"
        case .invalidParams(let m): return "Invalid params: \(m)"
        case .internalError(let m): return "Internal error: \(m)"
        case .parseError(let m): return "Parse error: \(m)"
        case .toolNotFound(let m): return "Tool not found: \(m)"
        case .resourceNotFound(let m): return "Resource not found: \(m)"
        case .promptNotFound(let m): return "Prompt not found: \(m)"
        case .transportError(let m): return "Transport error: \(m)"
        }
    }

    /// JSON-RPC error code for this error.
    public var code: Int {
        switch self {
        case .parseError: return -32700
        case .methodNotFound: return -32601
        case .invalidParams: return -32602
        case .internalError: return -32603
        case .toolNotFound: return -32602
        case .resourceNotFound: return -32602
        case .promptNotFound: return -32602
        case .transportError: return -32603
        }
    }
}
