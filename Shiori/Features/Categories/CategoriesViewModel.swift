import Foundation
import Observation
import ShioriCore

/// MVVM ViewModel for creating, renaming, reordering, and deleting library categories.
@MainActor
@Observable
final class CategoriesViewModel {
    private let categoryRepository: any CategoryRepository

    var categories: [ShioriCore.Category] = []
    var draftName: String = ""
    var editingCategory: ShioriCore.Category?
    var validationError: String?

    @ObservationIgnored private var observationTask: Task<Void, Never>?

    init(categoryRepository: any CategoryRepository) {
        self.categoryRepository = categoryRepository
    }

    func startObserving() {
        observationTask?.cancel()
        observationTask = Task {
            do {
                for try await batch in categoryRepository.observeCategories() {
                    guard !Task.isCancelled else { return }
                    categories = batch
                }
            } catch is CancellationError {
                return
            } catch {
                validationError = error.localizedDescription
            }
        }
    }

    func stopObserving() {
        observationTask?.cancel()
    }

    func createCategory() async -> Bool {
        validationError = nil
        do {
            _ = try await categoryRepository.createCategory(name: draftName)
            draftName = ""
            return true
        } catch {
            validationError = error.localizedDescription
            return false
        }
    }

    func beginRename(_ category: ShioriCore.Category) {
        editingCategory = category
        draftName = category.name
        validationError = nil
    }

    func commitRename() async -> Bool {
        guard let editing = editingCategory, let id = editing.id else { return false }
        validationError = nil
        do {
            try await categoryRepository.renameCategory(id: id, name: draftName)
            editingCategory = nil
            draftName = ""
            return true
        } catch {
            validationError = error.localizedDescription
            return false
        }
    }

    func moveCategories(from source: IndexSet, to destination: Int) async {
        var reordered = categories
        let moved = source.map { reordered[$0] }
        for index in source.sorted(by: >) {
            reordered.remove(at: index)
        }
        let adjustedDestination = destination - source.count(where: { $0 < destination })
        reordered.insert(contentsOf: moved, at: max(0, min(adjustedDestination, reordered.count)))
        categories = reordered

        let ids = reordered.compactMap(\.id)
        do {
            try await categoryRepository.reorderCategories(orderedIDs: ids)
        } catch {
            validationError = error.localizedDescription
        }
    }

    func deleteCategory(_ category: ShioriCore.Category) async {
        guard let id = category.id else { return }
        do {
            try await categoryRepository.deleteCategory(id: id)
        } catch {
            validationError = error.localizedDescription
        }
    }

    func clearError() {
        validationError = nil
    }
}
