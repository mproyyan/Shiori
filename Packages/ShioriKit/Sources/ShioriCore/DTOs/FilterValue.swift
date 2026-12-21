import Foundation

/// Concrete filter value passed into `searchManga` in JS Extension API v1.0.
public enum FilterValue: Sendable, Equatable, Hashable, Codable {
    case text(key: String, value: String)
    case checkbox(key: String, value: Bool)
    case triState(key: String, value: TriStateValue)
    case select(key: String, index: Int)
    case sort(key: String, index: Int, ascending: Bool)

    private enum CodingKeys: String, CodingKey {
        case type
        case key
        case value
        case index
        case ascending
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(String.self, forKey: .type)
        let key = try container.decode(String.self, forKey: .key)

        switch type {
        case "text":
            self = .text(key: key, value: try container.decode(String.self, forKey: .value))
        case "checkbox":
            self = .checkbox(key: key, value: try container.decode(Bool.self, forKey: .value))
        case "triState":
            self = .triState(key: key, value: try container.decode(TriStateValue.self, forKey: .value))
        case "select":
            self = .select(key: key, index: try container.decode(Int.self, forKey: .index))
        case "sort":
            self = .sort(
                key: key,
                index: try container.decode(Int.self, forKey: .index),
                ascending: try container.decode(Bool.self, forKey: .ascending)
            )
        default:
            throw DecodingError.dataCorruptedError(
                forKey: .type,
                in: container,
                debugDescription: "Unknown filter value type: \(type)"
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)

        switch self {
        case .text(let key, let value):
            try container.encode("text", forKey: .type)
            try container.encode(key, forKey: .key)
            try container.encode(value, forKey: .value)
        case .checkbox(let key, let value):
            try container.encode("checkbox", forKey: .type)
            try container.encode(key, forKey: .key)
            try container.encode(value, forKey: .value)
        case .triState(let key, let value):
            try container.encode("triState", forKey: .type)
            try container.encode(key, forKey: .key)
            try container.encode(value, forKey: .value)
        case .select(let key, let index):
            try container.encode("select", forKey: .type)
            try container.encode(key, forKey: .key)
            try container.encode(index, forKey: .index)
        case .sort(let key, let index, let ascending):
            try container.encode("sort", forKey: .type)
            try container.encode(key, forKey: .key)
            try container.encode(index, forKey: .index)
            try container.encode(ascending, forKey: .ascending)
        }
    }
}
