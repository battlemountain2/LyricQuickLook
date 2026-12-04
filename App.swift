import SwiftUI

@main
struct LyricQuickLookApp: App {
    var body: some Scene {
        WindowGroup("Lyric Quick Look") {
            PlayerView()
        }
        .windowResizability(.contentMinSize)
    }
}
