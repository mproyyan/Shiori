import Foundation

/// Repository contract for managing user-defined library categories.
public protocol CategoryRepository: Sendable {
    func observeCategories() -> AsyncThrowingStream<[Category], Error>
    func observeCategoryIDs(forMangaID mangaID: Int64) -> AsyncThrowingStream<Set<Int64>, Error>
    func createCategory(name: String) async throws -> Category
    func renameCategory(id: Int64, name: String) async throws
    func reorderCategories(orderedIDs: [Int64]) async throws
    func deleteCategory(id: Int64) async throws
    func assignCategories(mangaID: Int64, categoryIDs: [Int64]) async throws
}
