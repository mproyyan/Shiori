import Foundation

/// Represents either a single page or a paired landscape dual-page spread.
public enum ReaderSpreadItem: Identifiable, Sendable, Equatable, Hashable {
    case single(pageIndex: Int)
    case double(leadingIndex: Int, trailingIndex: Int)

    public var id: String {
        switch self {
        case .single(let pageIndex):
            "s-\(pageIndex)"
        case .double(let leading, let trailing):
            "d-\(leading)-\(trailing)"
        }
    }

    public var pageIndices: [Int] {
        switch self {
        case .single(let index):
            [index]
        case .double(let leading, let trailing):
            [leading, trailing]
        }
    }

    public var primaryPageIndex: Int {
        switch self {
        case .single(let index):
            index
        case .double(let leading, _):
            leading
        }
    }
}
