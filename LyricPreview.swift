import Foundation

enum LyricPreview {
    private static let timeTag = try! NSRegularExpression(pattern: #"^\[(\d{1,3}:[0-5]\d)(?:[.:]\d{1,3})?\]"#)
    private static let metadataTag = try! NSRegularExpression(pattern: #"^\[([a-zA-Z]+):([^\]]*)\]$"#)

    static func read(_ url: URL) throws -> String {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let limit = 1024 * 1024
        let data = try file.read(upToCount: limit + 1) ?? Data()
        guard data.count <= limit else {
            throw CocoaError(.fileReadTooLarge)
        }
        let hasUTF16BOM = data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF])
        if hasUTF16BOM, let text = String(data: data, encoding: .utf16) {
            return text
        }
        return String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .windowsCP1252)
            ?? String(decoding: data, as: UTF8.self)
    }

    static func html(for source: String, filename: String, track: TrackDetails = TrackDetails()) -> String {
        var metadata: [String: String] = [:]
        var lines: [String] = []
        var timedLineCount = 0
        for raw in source.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            var body = raw.trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: "\u{FEFF}")))
            if let tag = metadataTag.firstMatch(in: body, range: NSRange(body.startIndex..., in: body)),
               let key = Range(tag.range(at: 1), in: body),
               let value = Range(tag.range(at: 2), in: body) {
                metadata[body[key].lowercased()] = body[value].trimmingCharacters(in: .whitespaces)
                continue
            }

            var times: [String] = []
            while let tag = timeTag.firstMatch(in: body, range: NSRange(body.startIndex..., in: body)),
                  let full = Range(tag.range, in: body),
                  let clock = Range(tag.range(at: 1), in: body) {
                times.append(String(body[clock]))
                body.removeSubrange(full)
                body = body.trimmingCharacters(in: .whitespaces)
            }
            if body.isEmpty {
                if lines.last != "<div class='gap'></div>" && !lines.isEmpty {
                    lines.append("<div class='gap'></div>")
                }
                continue
            }

            let time = times.joined(separator: " · ")
            if !time.isEmpty { timedLineCount += 1 }
            lines.append("<div class='line'><span class='time'>\(escape(time))</span><span>\(escape(body))</span></div>")
        }

        func tag(_ key: String) -> String? {
            metadata[key].flatMap { $0.isEmpty ? nil : $0 }
        }
        let title = tag("ti") ?? track.title ?? filename
        let artist = (tag("ar") ?? track.artist).map { "<p class='artist'>\(escape($0))</p>" } ?? ""
        let album = tag("al") ?? track.album
        let year = TrackDetails.year(in: tag("year") ?? tag("date")) ?? track.year
        let albumDetails = [album, year].compactMap { $0 }.joined(separator: " · ")
        let albumHTML = albumDetails.isEmpty ? "" : "<p class='album'>\(escape(albumDetails))</p>"
        let cover: String
        if let artwork = track.artwork {
            cover = "<img class='cover' src='data:image/jpeg;base64,\(artwork.base64EncodedString())' alt='Album artwork'>"
        } else {
            cover = ""
        }
        let bodyHTML = lines.isEmpty ? "<p>This lyric file is empty.</p>" : lines.joined(separator: "\n")
        return """
        <!doctype html>
        <html lang="en"><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <meta name="color-scheme" content="light dark">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; img-src data:">
        <style>
        :root { color-scheme:light dark; --paper:#f9f7fc; --ink:#211a2e; --muted:#635b73; --accent:#6d4498; --hero:#eee7f7; --rule:#e0d8ea; }
        @media (prefers-color-scheme:dark) {
          :root { --paper:#191620; --ink:#f7f1ff; --muted:#beb0cc; --accent:#c5a6ee; --hero:#30243d; --rule:#3d3248; }
        }
        body { margin:0; background:var(--paper); color:var(--ink); font:16px/1.45 -apple-system, sans-serif; }
        header { background:radial-gradient(ellipse at top right,var(--hero),transparent 75%),var(--paper); border-bottom:1px solid var(--rule); }
        .frame { max-width:800px; box-sizing:border-box; margin:auto; padding-inline:clamp(20px,6vw,48px); }
        .heading { display:flex; align-items:center; gap:clamp(16px,4vw,30px); padding-block:30px; }
        .cover { flex:none; width:clamp(78px,24vw,140px); aspect-ratio:1; object-fit:cover; border-radius:14px; box-shadow:0 8px 22px rgba(22,13,38,.2); }
        .track { min-width:0; overflow-wrap:anywhere; }
        h1 { font:760 clamp(1.8rem,5.6vw,3rem)/1.04 -apple-system, sans-serif; letter-spacing:-.035em; margin:0; }
        p { margin:0; }
        .artist { font-size:1.04rem; font-weight:620; margin-top:9px; }
        .album { color:var(--muted); font-size:.89rem; margin-top:4px; }
        .lyrics { padding-block:26px 42px; }
        .line { display:grid; grid-template-columns:clamp(50px,13vw,86px) minmax(0,1fr); gap:15px; padding:5px 0; overflow-wrap:anywhere; font:1.15rem/1.45 ui-serif, Georgia, serif; }
        .time { color:var(--accent); font:.72rem/2.35 ui-monospace, "SF Mono", monospace; font-variant-numeric:tabular-nums; }
        .untimed .line { display:block; } .untimed .time { display:none; }
        .gap { height:.7em; }
        </style></head><body>
        <header><div class="frame heading">\(cover)<div class="track"><h1>\(escape(title))</h1>\(artist)\(albumHTML)</div></div></header>
        <main class="frame lyrics \(timedLineCount == 0 ? "untimed" : "timed")">\(bodyHTML)
        </main></body></html>
        """
    }

    private static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
    }
}
