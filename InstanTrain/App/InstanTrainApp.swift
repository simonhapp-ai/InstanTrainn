import SwiftUI
import UserNotifications

@main
struct InstanTrainApp: App {
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .onOpenURL { model.handle(url: $0) }
                .task {
                    UNUserNotificationCenter.current().delegate = NotificationRouter.shared
                    NotificationRouter.shared.open = { [model] url in model.handle(url: url) }
                }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { model.sceneBecameActive() }
            if phase == .background { model.sceneWentToBackground() }
        }
    }
}
