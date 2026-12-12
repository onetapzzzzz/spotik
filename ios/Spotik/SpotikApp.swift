import SwiftUI

@main
struct SpotikApp: App {
    @StateObject private var settings = Settings()
    @StateObject private var player = PlayerStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(settings)
                .environmentObject(player)
                .preferredColorScheme(.dark)
                .tint(.green)
        }
    }
}
