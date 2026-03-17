import Foundation

/// MCP transport over standard I/O (stdin/stdout).
///
/// This is the default transport for Claude Code integration.
/// Messages are sent as newline-delimited JSON over stdin/stdout.
public final class StdioTransport: MCPTransport, @unchecked Sendable {
    private var isRunning = false
    private let readQueue = DispatchQueue(label: "com.swiftmcp.stdio.read")

    public init() {}

    public func start(handler: @escaping @Sendable (Data) async -> Data?) async throws {
        isRunning = true

        // Set stdout to unbuffered for immediate output
        setbuf(stdout, nil)

        // Read from stdin line by line
        while isRunning {
            guard let line = await readLine() else {
                // stdin closed
                break
            }

            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }

            guard let data = trimmed.data(using: .utf8) else { continue }

            if let responseData = await handler(data) {
                await writeLine(responseData)
            }
        }
    }

    public func stop() async {
        isRunning = false
    }

    private func readLine() async -> String? {
        await withCheckedContinuation { continuation in
            readQueue.async {
                if let line = Swift.readLine(strippingNewline: true) {
                    continuation.resume(returning: line)
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    private func writeLine(_ data: Data) async {
        guard var output = String(data: data, encoding: .utf8) else { return }
        output += "\n"
        if let outputData = output.data(using: .utf8) {
            FileHandle.standardOutput.write(outputData)
        }
    }
}
