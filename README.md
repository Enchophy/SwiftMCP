# SwiftMCP

A Swift library for building [Model Context Protocol](https://modelcontextprotocol.io) (MCP) servers. Expose tools, resources, and prompts to AI clients like Claude with a clean, type-safe API.

## Features

- Fluent builder API for registering tools, resources, and prompts
- Automatic JSON Schema generation via `JSONSchemaRepresentable`
- Type-safe parameter handling — 0 to 3 typed parameters, plus a raw JSON escape hatch
- Two transports: **stdio** (for Claude Code) and **HTTP + SSE**
- Swift concurrency throughout (async/await, actors, Sendable)
- Pure Swift — no external dependencies (Foundation + Network only)
- macOS 13+ / Swift 5.9+

## Installation

Add SwiftMCP to your `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/Enchophy/SwiftMCP.git", from: "0.1.0")
]
```

Then add it to your target:

```swift
.target(
    name: "MyServer",
    dependencies: ["SwiftMCP"]
)
```

## Quick Start

```swift
import SwiftMCP

let server = MCPServer(name: "my-server", version: "1.0.0")
    .tool("greet", description: "Greet someone by name",
          param: ("name", String.self)) { (name: String) in
        "Hello, \(name)!"
    }
    .tool("add", description: "Add two numbers",
          params: ("a", Int.self), ("b", Int.self)) { (a: Int, b: Int) in
        a + b
    }

server.run() // starts on stdio
```

That's it. Your server is now usable from Claude Code or any MCP client.

## Registering Tools

### No parameters

```swift
server.tool("ping", description: "Health check") {
    "pong"
}
```

### Typed parameters (1–3)

```swift
// One parameter
server.tool("upper", description: "Uppercase a string",
            param: ("text", String.self)) { (text: String) in
    text.uppercased()
}

// Two parameters
server.tool("repeat", description: "Repeat text N times",
            params: ("text", String.self), ("count", Int.self)) { (text: String, count: Int) in
    String(repeating: text, count: count)
}

// Three parameters
server.tool("replace", description: "Find and replace in text",
            params: ("text", String.self), ("find", String.self), ("replacement", String.self))
{ (text: String, find: String, replacement: String) in
    text.replacingOccurrences(of: find, with: replacement)
}
```

Parameter types must conform to `JSONSchemaRepresentable`. Built-in conformances: `String`, `Int`, `Double`, `Float`, `Bool`, `Array<T>`, and `Optional<T>`.

### Raw JSON handler

For more complex input schemas, drop down to the raw handler:

```swift
server.tool("query", description: "Run a query",
            schema: .object(properties: [
                "sql": .string,
                "limit": .integer
            ], required: ["sql"])) { args in
    let sql: String = try extractArgument("sql", from: args)
    let limit: Int = try extractOptionalArgument("limit", from: args) ?? 100
    // ...
    return .text("Done")
}
```

### Return types

Tool handlers can return any `Encodable` value (auto-converted to text), or use `ToolCallResult` / `MCPContent` for more control:

```swift
// Return structured error
return ToolCallResult.error("Something went wrong")

// Return image content
return MCPContent.image(data: base64String, mimeType: "image/png")
```

## Resources

```swift
server.resource(uri: "file:///config.json",
                name: "Config",
                description: "App configuration",
                mimeType: "application/json") { uri in
    MCPResourceContent(uri: uri, mimeType: "application/json",
                       text: "{ \"debug\": true }", blob: nil)
}
```

## Prompts

```swift
server.prompt("summarize",
              description: "Summarize text",
              arguments: [
                  MCPPromptArgument(name: "text", description: "Text to summarize", required: true)
              ]) { args in
    [MCPPromptMessage(role: "user",
                      content: .text("Summarize this: \(args["text"] ?? "")"))]
}
```

## Transports

### stdio (default)

```swift
server.run() // or server.run(transport: .stdio)
```

Reads/writes newline-delimited JSON over stdin/stdout. This is what Claude Code and most MCP clients expect.

### HTTP + SSE

```swift
server.run(transport: .http(host: "127.0.0.1", port: 8080))
```

Exposes two endpoints:
- `GET /sse` — Server-Sent Events stream for server-to-client messages
- `POST /messages` — Client-to-server JSON-RPC messages

### Async

Both transports also have an async variant:

```swift
try await server.runAsync(transport: .stdio)
```

## Claude Code Integration

Add your server to Claude Code's config (`~/.claude/claude_desktop_config.json`):

```json
{
  "mcpServers": {
    "my-server": {
      "command": "/path/to/my-server"
    }
  }
}
```

## License

[0BSD](LICENSE)
