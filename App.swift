import SwiftUI

@main
struct LyricQuickLookApp: App {
    var body: some Scene {
        WindowGroup("Lyric Quick Look") {
            VStack(alignment: .leading, spacing: 14) {
                Image(systemName: "music.note.list")
                    .font(.system(size: 32))
                    .foregroundStyle(.tint)
                Text("Lyric Quick Look").font(.title.bold())
                Text("Select an .lrc file in Finder and press Space.")
                Text("If Finder shows a generic preview, enable Lyric Quick Look in System Settings → General → Login Items & Extensions → Quick Look.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(28)
            .frame(width: 395)
        }
        .windowResizability(.contentSize)
    }
}
