import ShioriCore
import SwiftUI

/// Screen for managing custom library categories (CRUD + drag reorder).
struct CategoriesManagerView: View {
    @State private var viewModel: CategoriesViewModel
    @State private var isShowingAddSheet = false
    @State private var pendingDeletion: ShioriCore.Category?

    init(categoryRepository: any CategoryRepository) {
        _viewModel = State(initialValue: CategoriesViewModel(categoryRepository: categoryRepository))
    }

    var body: some View {
        List {
            if viewModel.categories.isEmpty {
                ContentUnavailableView(
                    "No Categories",
                    systemImage: "folder",
                    description: Text("Create categories like Reading, Plan to Read, or Completed to organize your shelf.")
                )
            } else {
                ForEach(viewModel.categories) { category in
                    Button {
                        viewModel.beginRename(category)
                    } label: {
                        Label(category.name, systemImage: "folder")
                            .foregroundStyle(.primary)
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button("Delete", systemImage: "trash", role: .destructive) {
                            pendingDeletion = category
                        }
                    }
                    .contextMenu {
                        Button("Rename", systemImage: "pencil") {
                            viewModel.beginRename(category)
                        }
                        Button("Delete", systemImage: "trash", role: .destructive) {
                            pendingDeletion = category
                        }
                    }
                }
                .onMove(perform: handleMove)
                .onDelete(perform: handleDelete)
            }
        }
        .navigationTitle("Categories")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if !viewModel.categories.isEmpty {
                    EditButton()
                }
                Button("Add Category", systemImage: "plus", action: openAddSheet)
            }
        }
        .sheet(isPresented: $isShowingAddSheet) {
            categoryNameSheet(title: "New Category", confirmTitle: "Create", editingCategory: nil, onSave: saveNewCategory)
        }
        .sheet(item: $viewModel.editingCategory) { category in
            categoryNameSheet(title: "Rename Category", confirmTitle: "Save", editingCategory: category, onSave: saveRename)
        }
        .confirmationDialog(
            "Delete Category?",
            isPresented: Binding(
                get: { pendingDeletion != nil },
                set: { if !$0 { pendingDeletion = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive, action: confirmDelete)
            Button("Cancel", role: .cancel) {
                pendingDeletion = nil
            }
        } message: {
            if let name = pendingDeletion?.name {
                Text("Deleting \"\(name)\" will detach it from any assigned manga without removing them from your library.")
            }
        }
        .task {
            viewModel.startObserving()
        }
        .onDisappear {
            viewModel.stopObserving()
        }
    }

    private func categoryNameSheet(
        title: String,
        confirmTitle: String,
        editingCategory: ShioriCore.Category?,
        onSave: @escaping () -> Void
    ) -> some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Category name", text: $viewModel.draftName)
                        .autocorrectionDisabled()
                } footer: {
                    if let error = viewModel.validationError {
                        Text(error)
                            .foregroundStyle(.red)
                    }
                }

                if let editingCategory {
                    Section {
                        Button("Delete Category", role: .destructive) {
                            viewModel.editingCategory = nil
                            viewModel.clearError()
                            pendingDeletion = editingCategory
                        }
                    }
                }
            }
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        isShowingAddSheet = false
                        viewModel.editingCategory = nil
                        viewModel.clearError()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(confirmTitle, action: onSave)
                }
            }
        }
        .presentationDetents([.height(editingCategory == nil ? 220 : 300)])
    }

    private func openAddSheet() {
        viewModel.draftName = ""
        viewModel.clearError()
        isShowingAddSheet = true
    }

    private func saveNewCategory() {
        Task {
            if await viewModel.createCategory() {
                isShowingAddSheet = false
            }
        }
    }

    private func saveRename() {
        Task {
            _ = await viewModel.commitRename()
        }
    }

    private func handleMove(from source: IndexSet, to destination: Int) {
        Task {
            await viewModel.moveCategories(from: source, to: destination)
        }
    }

    private func handleDelete(at offsets: IndexSet) {
        guard let index = offsets.first, viewModel.categories.indices.contains(index) else { return }
        pendingDeletion = viewModel.categories[index]
    }

    private func confirmDelete() {
        guard let target = pendingDeletion else { return }
        pendingDeletion = nil
        Task {
            await viewModel.deleteCategory(target)
        }
    }
}
