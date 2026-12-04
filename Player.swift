import AVFoundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Lyrics parsing for playback

struct LyricLine: Identifiable {
    let id: Int
    let time: Double
    let text: String
}

/// Structured parse of an .lrc file for the player: one entry per
/// timestamp, sorted, with the file's [offset:] tag applied. The
/// preview only needed display text, so this lives here; reading the
/// file itself (encodings and all) reuses LyricPreview.read.
enum KaraokeLyrics {
    static func parse(_ source: String) -> [LyricLine] {
        var offset = 0.0
        var raw: [(time: Double, text: String)] = []
        let timeTag = try! NSRegularExpression(
            pattern: #"\[(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?\]"#)
        let metadataTag = try! NSRegularExpression(
            pattern: #"^\[([a-zA-Z]+):([^\]]*)\]$"#)
        for rawLine in source.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            var body = rawLine.trimmingCharacters(in: .whitespaces)
            if let tag = metadataTag.firstMatch(in: body, range: NSRange(body.startIndex..., in: body)),
               let key = Range(tag.range(at: 1), in: body),
               let value = Range(tag.range(at: 2), in: body) {
                if body[key].lowercased() == "offset" {
                    offset = (Double(body[value].trimmingCharacters(in: .whitespaces)) ?? 0) / 1000
                }
                continue
            }
            var times: [Double] = []
            while let tag = timeTag.firstMatch(in: body, range: NSRange(body.startIndex..., in: body)),
                  let full = Range(tag.range, in: body),
                  let mm = Range(tag.range(at: 1), in: body),
                  let ss = Range(tag.range(at: 2), in: body) {
                var seconds = (Double(body[mm]) ?? 0) * 60 + (Double(body[ss]) ?? 0)
                if tag.range(at: 3).location != NSNotFound,
                   let fraction = Range(tag.range(at: 3), in: body) {
                    let digits = body[fraction]
                    if let value = Double(digits) {
                        seconds += value / pow(10, Double(digits.count))
                    }
                }
                times.append(seconds)
                body.removeSubrange(full)
                body = body.trimmingCharacters(in: .whitespaces)
            }
            let text = body.trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty else { continue }
            for time in times { raw.append((time, text)) }
        }
        return raw.sorted { $0.time < $1.time }
            .enumerated()
            .map { LyricLine(id: $0.offset, time: max(0, $0.element.time - offset), text: $0.element.text) }
    }
}

// MARK: - Player model

@MainActor
final class KaraokePlayerModel: ObservableObject {
    @Published var lines: [LyricLine] = []
    @Published var title = ""
    @Published var artist: String?
    @Published var album: String?
    @Published var year: String?
    @Published var artworkData: Data?
    @Published var largeArtworkData: Data?
    @Published var showingLargeCover = false
    @Published var palette = LyricPreview.CoverPalette.default
    @Published var isPlaying = false
    @Published var currentTime = 0.0
    @Published var duration = 0.0
    @Published var hasSong = false
    @Published var note: String?
    // Scrub state lives on the model, not in @State: this project
    // builds with bare swiftc and the Command Line Tools, which lack
    // the SwiftUIMacros plugin the @State macro needs.
    @Published var scrubbing = false
    @Published var scrubValue = 0.0

    private var player: AVPlayer?
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?

    var currentIndex: Int? {
        guard !lines.isEmpty else { return nil }
        var index: Int?
        for (i, line) in lines.enumerated() {
            if line.time <= currentTime { index = i } else { break }
        }
        return index
    }

    /// Open either half of a song: the audio file or its .lrc. The
    /// other half is the sibling file with the same name, the same
    /// pairing the Quick Look preview already assumes.
    func open(fileAt url: URL) {
        let audioExtensions = ["m4a", "mp3", "flac", "aac", "alac", "aiff", "wav", "mp4"]
        let ext = url.pathExtension.lowercased()
        var audioURL: URL?
        var lrcURL: URL?
        if ext == "lrc" {
            lrcURL = url
            audioURL = sibling(of: url, extensions: audioExtensions)
        } else if audioExtensions.contains(ext) {
            audioURL = url
            lrcURL = sibling(of: url, extensions: ["lrc"])
        } else {
            note = "That file is not audio or an .lrc I can play."
            return
        }
        guard let audioURL else {
            note = "No audio file sits next to that .lrc with the same name."
            return
        }
        Task { await load(audio: audioURL, lyrics: lrcURL) }
    }

    private func sibling(of url: URL, extensions: [String]) -> URL? {
        let directory = url.deletingLastPathComponent()
        let stem = url.deletingPathExtension().lastPathComponent.lowercased()
        let files = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles, .skipsSubdirectoryDescendants])) ?? []
        let names = Dictionary(files.map { ($0.lastPathComponent.lowercased(), $0) },
                               uniquingKeysWith: { first, _ in first })
        return extensions.lazy.compactMap { names[stem + "." + $0] }.first
    }

    private func load(audio: URL, lyrics: URL?) async {
        teardown()
        note = nil
        lines = []
        if let lyrics, let source = try? LyricPreview.read(lyrics) {
            lines = KaraokeLyrics.parse(source)
        }
        if lines.isEmpty {
            note = "Playing without synced lyrics: no matching .lrc found."
        }
        let details = await TrackDetails.alongside(lyrics ?? audio)
        title = details.title ?? audio.deletingPathExtension().lastPathComponent
        artist = details.artist
        album = details.album
        year = details.year
        artworkData = details.artwork
        largeArtworkData = await Self.largeArtwork(audio: audio, fallback: details.artwork)
        palette = LyricPreview.palette(from: details.artwork)

        let asset = AVURLAsset(url: audio)
        if let loaded = try? await asset.load(.duration) {
            let seconds = CMTimeGetSeconds(loaded)
            duration = seconds.isFinite ? seconds : 0
        }
        let item = AVPlayerItem(asset: asset)
        let newPlayer = AVPlayer(playerItem: item)
        player = newPlayer
        timeObserver = newPlayer.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.1, preferredTimescale: 600),
            queue: .main
        ) { [weak self] time in
            let seconds = CMTimeGetSeconds(time)
            Task { @MainActor in
                guard let self, self.player === newPlayer else { return }
                self.currentTime = seconds.isFinite ? seconds : 0
            }
        }
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.isPlaying = false }
        }
        currentTime = 0
        hasSong = true
        newPlayer.play()
        isPlaying = true
    }

    /// The cover at player size. TrackDetails caps its thumbnail at
    /// 264px for the preview; the click-to-enlarge view wants more,
    /// so the embedded artwork is re-thumbnailed at 800px here.
    private static func largeArtwork(audio: URL, fallback: Data?) async -> Data? {
        let asset = AVURLAsset(url: audio)
        let items = (try? await asset.load(.commonMetadata)) ?? []
        guard let item = AVMetadataItem.metadataItems(
                from: items, filteredByIdentifier: .commonIdentifierArtwork).first,
              let data = try? await item.load(.dataValue),
              let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            return fallback
        }
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 800
        ] as CFDictionary
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else {
            return fallback
        }
        let out = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            out, UTType.jpeg.identifier as CFString, 1, nil) else {
            return fallback
        }
        CGImageDestinationAddImage(destination, image,
            [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? out as Data : fallback
    }

    func togglePlay() {
        guard let player else { return }
        if isPlaying {
            player.pause()
            isPlaying = false
        } else {
            if duration > 0, currentTime >= duration - 0.25 {
                seek(to: 0)
            }
            player.play()
            isPlaying = true
        }
    }

    func seek(to seconds: Double) {
        let target = CMTime(seconds: max(0, seconds), preferredTimescale: 600)
        player?.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
        currentTime = seconds
    }

    private func teardown() {
        if let player, let timeObserver {
            player.removeTimeObserver(timeObserver)
        }
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        player?.pause()
        player = nil
        timeObserver = nil
        endObserver = nil
        isPlaying = false
    }
}

// MARK: - Colors from the preview palette

extension Color {
    init(hex: String) {
        var text = hex
        if text.hasPrefix("#") { text.removeFirst() }
        let value = UInt64(text, radix: 16) ?? 0
        self.init(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }
}

func formatTime(_ seconds: Double) -> String {
    guard seconds.isFinite, seconds >= 0 else { return "0:00" }
    let total = Int(seconds.rounded())
    return "\(total / 60):\(String(format: "%02d", total % 60))"
}

// MARK: - Player view

struct PlayerView: View {
    @StateObject private var model = KaraokePlayerModel()

    var body: some View {
        ZStack {
            background
            if model.hasSong {
                VStack(spacing: 0) {
                    header
                    lyrics
                    transport
                }
            } else {
                emptyState
            }
        }
        .frame(minWidth: 660, minHeight: 480)
        .sheet(isPresented: $model.showingLargeCover) { largeCover }
        .onAppear {
            if let path = CommandLine.arguments.dropFirst().first {
                model.open(fileAt: URL(fileURLWithPath: path))
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first else { return false }
            model.open(fileAt: url)
            return true
        }
    }

    private var background: some View {
        ZStack {
            LinearGradient(
                colors: [Color(hex: model.palette.heroDark),
                         Color(hex: model.palette.canvasDark),
                         Color(hex: model.palette.bottomDark)],
                startPoint: .top, endPoint: .bottom
            )
            if let data = model.artworkData, let image = NSImage(data: data) {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
                    .blur(radius: 70)
                    .opacity(0.35)
            }
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.8), value: model.artworkData)
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "music.mic")
                .font(.system(size: 44))
                .foregroundStyle(.white.opacity(0.9))
            Text("Lyric Quick Look Player")
                .font(.title.bold())
                .foregroundStyle(.white)
            Text("Open a song and its lyrics play along, Apple Music style.\nPick the audio file or the .lrc; the matching file sits next to it.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.white.opacity(0.75))
                .fixedSize(horizontal: false, vertical: true)
            Button(action: openPanel) {
                Label("Open a Song…", systemImage: "folder")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            if let note = model.note {
                Text(note)
                    .font(.callout)
                    .foregroundStyle(.white.opacity(0.85))
            }
            Text("Tip: you can also drag a file onto this window.\nThe Finder Quick Look preview still works exactly as before.")
                .font(.footnote)
                .multilineTextAlignment(.center)
                .foregroundStyle(.white.opacity(0.5))
        }
        .padding(40)
    }

    private var header: some View {
        HStack(spacing: 14) {
            Button {
                model.showingLargeCover = true
            } label: {
                if let data = model.artworkData, let image = NSImage(data: data) {
                    Image(nsImage: image)
                        .resizable()
                        .frame(width: 52, height: 52)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .shadow(radius: 6)
                } else {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(.white.opacity(0.15))
                        .frame(width: 52, height: 52)
                        .overlay(Image(systemName: "music.note")
                            .foregroundStyle(.white.opacity(0.7)))
                }
            }
            .buttonStyle(.plain)
            .help("Show the cover art big")
            VStack(alignment: .leading, spacing: 2) {
                Text(model.title)
                    .font(.headline)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if let artist = model.artist {
                    Text(artist)
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.7))
                        .lineLimit(1)
                }
                let albumLine = [model.album, model.year]
                    .compactMap { $0 }
                    .joined(separator: " · ")
                if !albumLine.isEmpty {
                    Text(albumLine)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.55))
                        .lineLimit(1)
                }
            }
            Spacer()
            if let note = model.note {
                Text(note)
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.6))
            }
            Button(action: model.togglePlay) {
                Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 17))
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white)
            .help(model.isPlaying ? "Pause" : "Play")
            Button(action: openPanel) {
                Image(systemName: "folder")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.white.opacity(0.85))
            .help("Open another song")
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private var largeCover: some View {
        VStack(spacing: 16) {
            if let data = model.largeArtworkData ?? model.artworkData,
               let image = NSImage(data: data) {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 520, maxHeight: 520)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .shadow(radius: 12)
            }
            VStack(spacing: 2) {
                Text(model.title)
                    .font(.title3.bold())
                if let artist = model.artist {
                    Text(artist)
                        .foregroundStyle(.secondary)
                }
                let albumLine = [model.album, model.year]
                    .compactMap { $0 }
                    .joined(separator: " · ")
                if !albumLine.isEmpty {
                    Text(albumLine)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            Button("Done") { model.showingLargeCover = false }
                .keyboardShortcut(.defaultAction)
        }
        .padding(28)
        .frame(minWidth: 440, minHeight: 440)
    }

    private var lyrics: some View {
        ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 22) {
                    ForEach(model.lines) { line in
                        lineRow(line)
                            .id(line.id)
                    }
                }
                .padding(.horizontal, 46)
                .padding(.vertical, 230)
            }
            .onChange(of: model.currentIndex) { index in
                guard let index else { return }
                withAnimation(.easeInOut(duration: 0.5)) {
                    proxy.scrollTo(index, anchor: .center)
                }
            }
        }
    }

    private func lineRow(_ line: LyricLine) -> some View {
        let current = model.currentIndex
        let distance = current.map { abs($0 - line.id) } ?? 99
        return Text(line.text)
            .font(.system(size: distance == 0 ? 27 : 23,
                          weight: distance == 0 ? .bold : .semibold))
            .foregroundStyle(.white)
            .opacity(distance == 0 ? 1 : distance == 1 ? 0.72 : distance == 2 ? 0.52 : 0.36)
            .blur(radius: distance > 2 ? 0.7 : 0)
            .fixedSize(horizontal: false, vertical: true)
            .contentShape(Rectangle())
            .onTapGesture { model.seek(to: line.time) }
            .animation(.easeInOut(duration: 0.35), value: current)
    }

    private var transport: some View {
        HStack(spacing: 14) {
            Button(action: model.togglePlay) {
                Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 20))
                    .frame(width: 34, height: 34)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white)
            .keyboardShortcut(.space, modifiers: [])
            Text(formatTime(model.scrubbing ? model.scrubValue : model.currentTime))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.white.opacity(0.8))
                .frame(width: 36, alignment: .trailing)
            Slider(
                value: Binding(
                    get: { model.scrubbing ? model.scrubValue : model.currentTime },
                    set: { model.scrubValue = $0 }
                ),
                in: 0...max(model.duration, 0.1),
                onEditingChanged: { editing in
                    model.scrubbing = editing
                    if editing {
                        model.scrubValue = model.currentTime
                    } else {
                        model.seek(to: model.scrubValue)
                    }
                }
            )
            .tint(.white)
            Text(formatTime(model.duration))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.white.opacity(0.8))
                .frame(width: 36, alignment: .leading)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .background(.black.opacity(0.18))
    }

    private func openPanel() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        var types: [UTType] = [.audio]
        if let lrc = UTType(filenameExtension: "lrc") {
            types.append(lrc)
        }
        panel.allowedContentTypes = types
        panel.message = "Pick the audio file or its .lrc; the other half is found next to it."
        if panel.runModal() == .OK, let url = panel.url {
            model.open(fileAt: url)
        }
    }
}
