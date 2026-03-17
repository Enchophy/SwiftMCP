import Foundation

/// Protocol for MCP transport implementations.
///
/// A transport is responsible for receiving JSON-RPC messages from a client
/// and sending responses back.
public protocol MCPTransport: Sendable {
    /// Start the transport, providing a handler for incoming messages.
    /// The handler receives raw JSON data and returns raw JSON response data.
    func start(handler: @escaping @Sendable (Data) async -> Data?) async throws

    /// Stop the transport.
    func stop() async
}

/// Transport configuration for the MCP server.
public enum TransportConfig: Sendable {
    /// Standard I/O transport (stdin/stdout). Default for Claude Code.
    case stdio
    /// HTTP with Server-Sent Events transport.
    case http(host: String = "127.0.0.1", port: UInt16 = 8100)
}
