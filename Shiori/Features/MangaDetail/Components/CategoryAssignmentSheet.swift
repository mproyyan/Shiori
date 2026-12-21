import ShioriCore
import SwiftUI

/// Multi-select sheet assigning a manga to one or more custom categories.
struct CategoryAssignmentSheet: View {
    let categories: [ShioriCore.Category]
    @State private var selection: Set<Int64>
    let onSave: (Set<Int64>) -> Void
    @Environment(\.dismiss) private var dismiss

    init(
        categories: [ShioriCore.Category],
        initialSelection: Set<Int64>,
        onSave: @escaping (Set<Int64>) -> Void
    ) {
        self.categories = categories
        _selection = State(initialValue: initialSelection)
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            List {
                if categories.isEmpty {
                    ContentUnavailableView(
                        "No Categories",
                        systemImage: "folder",
                        description: Text("Create categories from More → Categories first.")
                    )
                } else {
                    ForEach(categories) { category in
                        if let id = category.id {
                            Button {
                                toggle(id)
                            } label: {
                                HStack {
                                    Label(category.name, systemImage: "folder")
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    if selection.contains(id) {
                                        Image(systemName: "checkmark")
                                            .foregroundStyle(.tint)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Set Categories")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: closeSheet)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(selection)
                    }
                }
            }
        }
    }

    private func toggle(_ id: Int64) {
        if selection.contains(id) {
            selection.remove(id)
        } else {
            selection.insert(id)
        }
    }

    private func closeSheet() {
        dismiss()
    }
}
