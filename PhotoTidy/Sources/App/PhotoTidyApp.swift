import SwiftUI

@main
struct PhotoTidyApp: App {
    @StateObject private var engine = PhotoOrganizerEngine()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environmentObject(engine)
                .onChange(of: scenePhase) { _, newPhase in
                    if newPhase == .active {
                        engine.refreshAuthorizationStatus()
                    }
                }
        }
    }
}
