import SwiftUI

@main
struct CUKTECH10ULTRAApp: App {
    @StateObject private var bluetooth = BLEManager()
    var body: some Scene {
        WindowGroup {
            WebRootView()
                .environmentObject(bluetooth)
                .preferredColorScheme(.dark)
        }
    }
}
