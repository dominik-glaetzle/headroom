import SwiftUI

@main
struct HeadroomApp: App {
    @StateObject private var model = UsageModel()

    var body: some Scene {
        MenuBarExtra {
            MenuView(model: model)
        } label: {
            Image(nsImage: StatusLabel.image(model.enabledProviders.map { ($0, model.menuBarText(for: $0)) }))
                .accessibilityLabel("Headroom")
        }
        .menuBarExtraStyle(.window)
    }
}
