import SwiftUI

@main
struct GoodsListApp: App {
    @StateObject private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .onOpenURL { url in
                    Task { await model.join(input: url.absoluteString, ask: true) }
                }
                .onChange(of: scenePhase) { _, phase in
                    switch phase {
                    case .active: model.appBecameActive()
                    case .background: APIClient.networkMayHaveChanged()
                    default: break
                    }
                }
        }
    }
}
