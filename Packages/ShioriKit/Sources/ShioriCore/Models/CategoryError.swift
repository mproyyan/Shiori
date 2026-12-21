import Foundation

/// Validation errors thrown when creating or renaming library categories.
public enum CategoryError: Error, Sendable, Equatable, LocalizedError {
    case emptyName
    case duplicateName(String)

    public var errorDescription: String? {
        switch self {
        case .emptyName:
            String(localized: "Category name cannot be empty.")
        case .duplicateName(let name):
            String(localized: "A category named \"\(name)\" already exists.")
        }
    }
}
