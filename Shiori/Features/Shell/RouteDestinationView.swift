import SwiftUI

/// Placeholder push destination for every `AppRoute` case registered on tab stacks.
struct RouteDestinationView: View {
    let route: AppRoute

    var body: some View {
        ContentUnavailableView(
            route.title,
            systemImage: "square.stack.3d.up",
            description: Text("This destination is wired into navigation and will be implemented in a later milestone.")
        )
        .navigationTitle(route.title)
    }
}
