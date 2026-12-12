import SwiftUI

@main
struct PoloPlayApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .environmentObject(model.location)
                .environmentObject(model.nav)
                .environmentObject(model.music)
                .environmentObject(model.spotify)
                .environmentObject(model.media)
                .environmentObject(model.contacts)
                .environmentObject(model.voice)
                .environmentObject(model.weather)
                .environmentObject(model.volume)
                .environmentObject(model.audio)
        }
    }
}
