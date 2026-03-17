import Foundation

/// A JSON Schema representation used to describe tool input parameters.
public indirect enum JSONSchema: Codable, Equatable, Sendable {
    case string
    case integer
    case number
    case boolean
    case array(items: JSONSchema)
    case object(properties: [String: JSONSchema], required: [String])
    case any

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(dictionaryRepresentation)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let dict = try container.decode([String: JSONSchemaValue].self)
        self = JSONSchema.from(dictionary: dict)
    }

    /// Dictionary representation of this schema.
    public var dictionaryRepresentation: [String: JSONSchemaValue] {
        switch self {
        case .string:
            return ["type": .string("string")]
        case .integer:
            return ["type": .string("integer")]
        case .number:
            return ["type": .string("number")]
        case .boolean:
            return ["type": .string("boolean")]
        case .array(let items):
            return [
                "type": .string("array"),
                "items": .object(items.dictionaryRepresentation),
            ]
        case .object(let properties, let required):
            var props: [String: JSONSchemaValue] = [:]
            for (key, schema) in properties {
                props[key] = .object(schema.dictionaryRepresentation)
            }
            var result: [String: JSONSchemaValue] = [
                "type": .string("object"),
                "properties": .object(props),
            ]
            if !required.isEmpty {
                result["required"] = .array(required.map { .string($0) })
            }
            return result
        case .any:
            return [:]
        }
    }

    static func from(dictionary: [String: JSONSchemaValue]) -> JSONSchema {
        guard case .string(let type) = dictionary["type"] else { return .any }
        switch type {
        case "string": return .string
        case "integer": return .integer
        case "number": return .number
        case "boolean": return .boolean
        case "array":
            if case .object(let items) = dictionary["items"] {
                return .array(items: from(dictionary: items))
            }
            return .array(items: .any)
        case "object":
            var props: [String: JSONSchema] = [:]
            if case .object(let p) = dictionary["properties"] {
                for (key, value) in p {
                    if case .object(let schema) = value {
                        props[key] = from(dictionary: schema)
                    }
                }
            }
            var req: [String] = []
            if case .array(let r) = dictionary["required"] {
                req = r.compactMap { if case .string(let s) = $0 { return s } else { return nil } }
            }
            return .object(properties: props, required: req)
        default: return .any
        }
    }
}

/// A flexible JSON value type used within JSON Schema representations.
public enum JSONSchemaValue: Codable, Equatable, Sendable {
    case string(String)
    case int(Int)
    case double(Double)
    case bool(Bool)
    case array([JSONSchemaValue])
    case object([String: JSONSchemaValue])
    case null

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let v): try container.encode(v)
        case .int(let v): try container.encode(v)
        case .double(let v): try container.encode(v)
        case .bool(let v): try container.encode(v)
        case .array(let v): try container.encode(v)
        case .object(let v): try container.encode(v)
        case .null: try container.encodeNil()
        }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let v = try? container.decode(Bool.self) {
            self = .bool(v)
        } else if let v = try? container.decode(Int.self) {
            self = .int(v)
        } else if let v = try? container.decode(Double.self) {
            self = .double(v)
        } else if let v = try? container.decode(String.self) {
            self = .string(v)
        } else if let v = try? container.decode([JSONSchemaValue].self) {
            self = .array(v)
        } else if let v = try? container.decode([String: JSONSchemaValue].self) {
            self = .object(v)
        } else {
            self = .null
        }
    }
}

// MARK: - Swift type to JSON Schema mapping

/// Protocol for types that can describe their JSON Schema.
public protocol JSONSchemaRepresentable {
    /// The JSON Schema describing this type.
    static var jsonSchema: JSONSchema { get }
}

extension String: JSONSchemaRepresentable {
    public static var jsonSchema: JSONSchema { .string }
}

extension Int: JSONSchemaRepresentable {
    public static var jsonSchema: JSONSchema { .integer }
}

extension Double: JSONSchemaRepresentable {
    public static var jsonSchema: JSONSchema { .number }
}

extension Float: JSONSchemaRepresentable {
    public static var jsonSchema: JSONSchema { .number }
}

extension Bool: JSONSchemaRepresentable {
    public static var jsonSchema: JSONSchema { .boolean }
}

extension Array: JSONSchemaRepresentable where Element: JSONSchemaRepresentable {
    public static var jsonSchema: JSONSchema {
        .array(items: Element.jsonSchema)
    }
}

extension Optional: JSONSchemaRepresentable where Wrapped: JSONSchemaRepresentable {
    public static var jsonSchema: JSONSchema {
        Wrapped.jsonSchema
    }
}
