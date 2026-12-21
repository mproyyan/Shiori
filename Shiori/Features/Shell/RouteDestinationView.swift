import SwiftUI

/// Destination resolver mapping every `AppRoute` to its screen or placeholder.
struct RouteDestinationView: View {
    let route: AppRoute
    @Environment(\.appEnvironment) private var environment
    @Environment(NavigationCoordinator.self) private var coordinator: NavigationCoordinator?

    var body: some View {
        switch route {
        case .mangaDetail(let mangaID):
            if let mangaRepo = environment?.mangaRepository,
               let chapterRepo = environment?.chapterRepository,
               let categoryRepo = environment?.categoryRepository,
               let historyRepo = environment?.historyRepository {
                MangaDetailView(
                    mangaID: mangaID,
                    mangaRepository: mangaRepo,
                    chapterRepository: chapterRepo,
                    categoryRepository: categoryRepo,
                    historyRepository: historyRepo,
                    onOpenReader: { mID, chID, initialPage in
                        coordinator?.openReader(mangaID: mID, chapterID: chID, initialPage: initialPage)
                    }
                )
            } else {
                placeholderView
            }

        case .categoriesManager:
            if let categoryRepo = environment?.categoryRepository {
                CategoriesManagerView(categoryRepository: categoryRepo)
            } else {
                placeholderView
            }

        default:
            placeholderView
        }
    }

    private var placeholderView: some View {
        ContentUnavailableView(
            route.title,
            systemImage: "square.stack.3d.up",
            description: Text("This destination is wired into navigation and will be implemented in a later milestone.")
        )
        .navigationTitle(route.title)
    }
}
