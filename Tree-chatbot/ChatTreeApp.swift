import SwiftUI
import SwiftData

@main
struct ChatTreeApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .modelContainer(for: [Conversation.self, MessageNode.self, ProviderConfig.self])
        .windowStyle(.titleBar)
        .defaultSize(width: 1200, height: 800)

        Settings {
            SettingsView()
                .modelContainer(for: [ProviderConfig.self])
        }
    }
}
