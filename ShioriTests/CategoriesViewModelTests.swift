import Foundation
import ShioriCore
import Testing
@testable import Shiori

@MainActor
@Suite("CategoriesViewModel")
struct CategoriesViewModelTests {
    @Test("Validates empty and duplicate names, renames, reorders, and deletes categories")
    func crudAndValidation() async throws {
        let repo = InMemoryCategoryRepository()
        let vm = CategoriesViewModel(categoryRepository: repo)

        vm.draftName = "   "
        #expect(await vm.createCategory() == false)
        #expect(vm.validationError != nil)

        vm.draftName = "Reading"
        #expect(await vm.createCategory() == true)
        vm.draftName = "reading"
        #expect(await vm.createCategory() == false)

        vm.draftName = "Completed"
        #expect(await vm.createCategory() == true)

        let created = await repo.items
        vm.categories = created
        vm.beginRename(created[0])
        vm.draftName = "Active"
        #expect(await vm.commitRename() == true)

        let afterRename = await repo.items
        vm.categories = afterRename
        await vm.moveCategories(from: IndexSet(integer: 1), to: 0)
        #expect(vm.categories.map(\.name) == ["Completed", "Active"])

        let completed = try #require(vm.categories.first)
        let completedID = try #require(completed.id)
        let activeID = try #require(vm.categories.last?.id)
        try await repo.assignCategories(mangaID: 42, categoryIDs: [completedID, activeID])

        await vm.deleteCategory(completed)
        let remaining = await repo.items
        #expect(remaining.map(\.id) == [activeID])
        let remainingAssignments = await repo.assignments[42]
        #expect(remainingAssignments == [activeID])
    }
}
