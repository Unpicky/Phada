import SwiftUI

@main
struct PhoneAgentApp: App {
    @StateObject private var env = AgentEnvironment()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(env)
        }
    }
}
