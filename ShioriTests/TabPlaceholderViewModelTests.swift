import Testing
@testable import Shiori

@MainActor
@Suite("TabPlaceholderViewModel")
struct TabPlaceholderViewModelTests {
    @Test("Provides non-empty copy and valid identifiers for all 5 tabs")
    func allTabsConfigured() {
        #expect(AppTab.allCases.count == 5)

        for tab in AppTab.allCases {
            let viewModel = TabPlaceholderViewModel(tab: tab)
            #expect(viewModel.tab == tab)
            #expect(!viewModel.title.isEmpty)
            #expect(!viewModel.systemImage.isEmpty)
            #expect(!viewModel.emptyTitle.isEmpty)
            #expect(!viewModel.emptyDescription.isEmpty)
            #expect(tab.accessibilityIdentifier == "tab.\(tab.rawValue)")
        }
    }
}
