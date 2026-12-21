import Foundation
import ShioriCore
import Testing
@testable import Shiori

@MainActor
@Suite("CategoriesViewModel")
struct CategoriesViewModelTests {
    @Test("Validates empty and duplicate names, renames, and reorders categories")
    func crudAndValidation() async {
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
    }
}
