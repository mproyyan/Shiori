import SwiftUI

/// Declarative placeholder view rendered inside each tab root during Milestone 0.
struct TabPlaceholderView: View {
    @State private var viewModel: TabPlaceholderViewModel

    init(tab: AppTab) {
        _viewModel = State(initialValue: TabPlaceholderViewModel(tab: tab))
    }

    var body: some View {
        ContentUnavailableView(
            viewModel.emptyTitle,
            systemImage: viewModel.systemImage,
            description: Text(viewModel.emptyDescription)
        )
        .navigationTitle(viewModel.title)
    }
}
