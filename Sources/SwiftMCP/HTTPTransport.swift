import Foundation
import Network

/// MCP transport over HTTP with Server-Sent Events (SSE).
///
/// Provides an SSE endpoint at `/sse` for server-to-client messages
/// and a POST endpoint at `/messages` for client-to-server messages.
public final class HTTPTransport: MCPTransport, @unchecked Sendable {
    private let host: String
    private let port: UInt16
    private var listener: NWListener?
    private var handler: (@Sendable (Data) async -> Data?)?
    private let queue = DispatchQueue(label: "com.swiftmcp.http")
    private var sseConnections: [NWConnection] = []
    private let lock = NSLock()
    private var sessionId: String = UUID().uuidString

    public init(host: String = "127.0.0.1", port: UInt16 = 8100) {
        self.host = host
        self.port = port
    }

    public func start(handler: @escaping @Sendable (Data) async -> Data?) async throws {
        self.handler = handler

        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true

        guard let port = NWEndpoint.Port(rawValue: self.port) else {
            throw MCPError.transportError("Invalid port: \(self.port)")
        }
        let nwListener = try NWListener(using: params, on: port)
        self.listener = nwListener

        nwListener.stateUpdateHandler = { state in
            switch state {
            case .ready:
                if let actualPort = nwListener.port {
                    FileHandle.standardError.write(
                        "MCP HTTP server listening on \(self.host):\(actualPort)\n".data(using: .utf8)!
                    )
                }
            case .failed(let error):
                FileHandle.standardError.write(
                    "HTTP listener failed: \(error)\n".data(using: .utf8)!
                )
            default:
                break
            }
        }

        nwListener.newConnectionHandler = { [weak self] connection in
            self?.handleConnection(connection)
        }

        nwListener.start(queue: queue)

        // Keep running until stopped
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            self.lock.lock()
            self._stopContinuation = continuation
            self.lock.unlock()
        }
    }

    private var _stopContinuation: CheckedContinuation<Void, Never>?

    public func stop() async {
        listener?.cancel()
        listener = nil

        let (connections, cont) = lock.withLock {
            let c = sseConnections
            let s = _stopContinuation
            _stopContinuation = nil
            sseConnections.removeAll()
            return (c, s)
        }

        for conn in connections {
            conn.cancel()
        }
        cont?.resume()
    }

    private func handleConnection(_ connection: NWConnection) {
        connection.start(queue: queue)
        receiveHTTPRequest(on: connection)
    }

    private func receiveHTTPRequest(on connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self = self, let data = data, !data.isEmpty else {
                if isComplete || error != nil {
                    connection.cancel()
                }
                return
            }

            guard let requestString = String(data: data, encoding: .utf8) else {
                connection.cancel()
                return
            }

            self.routeHTTPRequest(requestString, rawData: data, connection: connection)
        }
    }

    private func routeHTTPRequest(_ request: String, rawData: Data, connection: NWConnection) {
        let lines = request.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else {
            connection.cancel()
            return
        }

        let parts = requestLine.components(separatedBy: " ")
        guard parts.count >= 2 else {
            connection.cancel()
            return
        }

        let method = parts[0]
        let path = parts[1]

        if method == "GET" && path == "/sse" {
            handleSSE(connection: connection)
        } else if method == "POST" && path.hasPrefix("/messages") {
            handleMessage(request: request, connection: connection)
        } else {
            let response = "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\n\r\n"
            sendHTTPResponse(response, on: connection, close: true)
        }
    }

    private func handleSSE(connection: NWConnection) {
        lock.lock()
        sseConnections.append(connection)
        lock.unlock()

        let headers = [
            "HTTP/1.1 200 OK",
            "Content-Type: text/event-stream",
            "Cache-Control: no-cache",
            "Connection: keep-alive",
            "Access-Control-Allow-Origin: *",
            "",
            "",
        ].joined(separator: "\r\n")

        if let data = headers.data(using: .utf8) {
            connection.send(content: data, completion: .contentProcessed({ [weak self] error in
                guard let self = self, error == nil else { return }
                // Send the endpoint event
                let event = "event: endpoint\ndata: /messages?sessionId=\(self.sessionId)\n\n"
                if let eventData = event.data(using: .utf8) {
                    connection.send(content: eventData, completion: .contentProcessed({ _ in }))
                }
            }))
        }
    }

    private func handleMessage(request: String, connection: NWConnection) {
        // Extract body from HTTP request
        let parts = request.components(separatedBy: "\r\n\r\n")
        guard parts.count >= 2 else {
            let response = "HTTP/1.1 400 Bad Request\r\nContent-Length: 0\r\n\r\n"
            sendHTTPResponse(response, on: connection, close: true)
            return
        }

        let body = parts.dropFirst().joined(separator: "\r\n\r\n")
        guard let bodyData = body.data(using: .utf8), let handler = self.handler else {
            let response = "HTTP/1.1 400 Bad Request\r\nContent-Length: 0\r\n\r\n"
            sendHTTPResponse(response, on: connection, close: true)
            return
        }

        Task {
            if let responseData = await handler(bodyData) {
                // Send response via HTTP
                let responseBody = String(data: responseData, encoding: .utf8) ?? ""
                let httpResponse = [
                    "HTTP/1.1 200 OK",
                    "Content-Type: application/json",
                    "Content-Length: \(responseBody.utf8.count)",
                    "Access-Control-Allow-Origin: *",
                    "",
                    responseBody,
                ].joined(separator: "\r\n")
                self.sendHTTPResponse(httpResponse, on: connection, close: true)

                // Also send as SSE event to connected clients
                self.broadcastSSE(data: responseData)
            } else {
                let response = "HTTP/1.1 202 Accepted\r\nContent-Length: 0\r\n\r\n"
                self.sendHTTPResponse(response, on: connection, close: true)
            }
        }
    }

    private func broadcastSSE(data: Data) {
        guard let text = String(data: data, encoding: .utf8) else { return }
        let event = "event: message\ndata: \(text)\n\n"
        guard let eventData = event.data(using: .utf8) else { return }

        lock.lock()
        let connections = sseConnections
        lock.unlock()

        for conn in connections {
            conn.send(content: eventData, completion: .contentProcessed({ _ in }))
        }
    }

    private func sendHTTPResponse(_ response: String, on connection: NWConnection, close: Bool) {
        guard let data = response.data(using: .utf8) else { return }
        connection.send(content: data, completion: .contentProcessed({ _ in
            if close {
                connection.cancel()
            }
        }))
    }
}
