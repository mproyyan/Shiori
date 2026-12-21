import Foundation

/// Dynamic search filter schema returned by `getFilterList()` in JS Extension API v1.0.
public indirect enum FilterDefinition: Sendable, Equatable, Hashable, Codable {
    case header(name: String)
    case separator
    case text(key: String, name: String, defaultValue: String? = nil)
    case checkbox(key: String, name: String, defaultValue: Bool? = nil)
    case triState(key: String, name: String, defaultValue: TriStateValue? = nil)
    case select(key: String, name: String, options: [String], defaultIndex: Int? = nil)
    case sort(key: String, name: String, options: [String], defaultIndex: Int? = nil, defaultAscending: Bool? = nil)
    case group(key: String, name: String, children: [FilterDefinition])

    private enum CodingKeys: String, CodingKey {
        case type
        case key
        case name
        case defaultValue
        case options
        case defaultIndex
        case defaultAscending
        case children
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(String.self, forKey: .type)

        switch type {
        case "header":
            self = .header(name: try container.decode(String.self, forKey: .name))
        case "separator":
            self = .separator
        case "text":
            self = .text(
                key: try container.decode(String.self, forKey: .key),
                name: try container.decode(String.self, forKey: .name),
                defaultValue: try container.decodeIfPresent(String.self, forKey: .defaultValue)
            )
        case "checkbox":
            self = .checkbox(
                key: try container.decode(String.self, forKey: .key),
                name: try container.decode(String.self, forKey: .name),
                defaultValue: try container.decodeIfPresent(Bool.self, forKey: .defaultValue)
            )
        case "triState":
            self = .triState(
                key: try container.decode(String.self, forKey: .key),
                name: try container.decode(String.self, forKey: .name),
                defaultValue: try container.decodeIfPresent(TriStateValue.self, forKey: .defaultValue)
            )
        case "select":
            self = .select(
                key: try container.decode(String.self, forKey: .key),
                name: try container.decode(String.self, forKey: .name),
                options: try container.decode([String].self, forKey: .options),
                defaultIndex: try container.decodeIfPresent(Int.self, forKey: .defaultIndex)
            )
        case "sort":
            self = .sort(
                key: try container.decode(String.self, forKey: .key),
                name: try container.decode(String.self, forKey: .name),
                options: try container.decode([String].self, forKey: .options),
                defaultIndex: try container.decodeIfPresent(Int.self, forKey: .defaultIndex),
                defaultAscending: try container.decodeIfPresent(Bool.self, forKey: .defaultAscending)
            )
        case "group":
            self = .group(
                key: try container.decode(String.self, forKey: .key),
                name: try container.decode(String.self, forKey: .name),
                children: try container.decode([FilterDefinition].self, forKey: .children)
            )
        default:
            throw DecodingError.dataCorruptedError(
                forKey: .type,
                in: container,
                debugDescription: "Unknown filter definition type: \(type)"
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)

        switch self {
        case .header(let name):
            try container.encode("header", forKey: .type)
            try container.encode(name, forKey: .name)
        case .separator:
            try container.encode("separator", forKey: .type)
        case .text(let key, let name, let defaultValue):
            try container.encode("text", forKey: .type)
            try container.encode(key, forKey: .key)
            try container.encode(name, forKey: .name)
            try container.encodeIfPresent(defaultValue, forKey: .defaultValue)
        case .checkbox(let key, let name, let defaultValue):
            try container.encode("checkbox", forKey: .type)
            try container.encode(key, forKey: .key)
            try container.encode(name, forKey: .name)
            try container.encodeIfPresent(defaultValue, forKey: .defaultValue)
        case .triState(let key, let name, let defaultValue):
            try container.encode("triState", forKey: .type)
            try container.encode(key, forKey: .key)
            try container.encode(name, forKey: .name)
            try container.encodeIfPresent(defaultValue, forKey: .defaultValue)
        case .select(let key, let name, let options, let defaultIndex):
            try container.encode("select", forKey: .type)
            try container.encode(key, forKey: .key)
            try container.encode(name, forKey: .name)
            try container.encode(options, forKey: .options)
            try container.encodeIfPresent(defaultIndex, forKey: .defaultIndex)
        case .sort(let key, let name, let options, let defaultIndex, let defaultAscending):
            try container.encode("sort", forKey: .type)
            try container.encode(key, forKey: .key)
            try container.encode(name, forKey: .name)
            try container.encode(options, forKey: .options)
            try container.encodeIfPresent(defaultIndex, forKey: .defaultIndex)
            try container.encodeIfPresent(defaultAscending, forKey: .defaultAscending)
        case .group(let key, let name, let children):
            try container.encode("group", forKey: .type)
            try container.encode(key, forKey: .key)
            try container.encode(name, forKey: .name)
            try container.encode(children, forKey: .children)
        }
    }
}
