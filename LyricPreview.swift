import CoreGraphics
import Foundation
import ImageIO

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

    // MARK: - Cover palette

    /// Colors derived once per preview from a tiny copy of the cover
    /// thumbnail that TrackDetails already loaded. No extra file reads,
    /// no network, no animation: the result is a few static CSS values.
    struct CoverPalette {
        var heroLight: String
        var heroDark: String
        var canvasLight: String
        var canvasDark: String
        var bottomLight: String
        var bottomDark: String
        var shadowLight: String
        var shadowDark: String
        var ruleLight: String
        var ruleDark: String
        var accentLight: String
        var accentDark: String
        var isMonochrome: Bool

        /// The original purple palette, used only when artwork is
        /// missing or cannot be decoded.
        static let `default` = CoverPalette(
            heroLight: "#eee7f7",
            heroDark: "#30243d",
            canvasLight: "#f4effa",
            canvasDark: "#231c2e",
            bottomLight: "#faf8fd",
            bottomDark: "#141118",
            shadowLight: "rgba(80,55,120,.35)",
            shadowDark: "rgba(0,0,0,.45)",
            ruleLight: "#e0d8ea",
            ruleDark: "#3d3248",
            accentLight: "#6d4498",
            accentDark: "#c5a6ee",
            isMonochrome: false
        )
    }

    private struct RGB {
        var r: Double
        var g: Double
        var b: Double

        func blended(with other: RGB, amount: Double) -> RGB {
            RGB(r: r + (other.r - r) * amount,
                g: g + (other.g - g) * amount,
                b: b + (other.b - b) * amount)
        }

        var hex: String {
            func byte(_ value: Double) -> Int {
                Int((min(1, max(0, value)) * 255).rounded())
            }
            return String(format: "#%02x%02x%02x", byte(r), byte(g), byte(b))
        }

        func rgba(alpha: Double) -> String {
            func byte(_ value: Double) -> Int {
                Int((min(1, max(0, value)) * 255).rounded())
            }
            return String(format: "rgba(%d,%d,%d,%.2f)", byte(r), byte(g), byte(b), alpha)
        }

        /// HSL with h in degrees, s and l in 0...1.
        var hsl: (h: Double, s: Double, l: Double) {
            let maxValue = max(r, g, b)
            let minValue = min(r, g, b)
            let lightness = (maxValue + minValue) / 2
            guard maxValue != minValue else { return (0, 0, lightness) }
            let delta = maxValue - minValue
            let saturation = lightness > 0.5
                ? delta / (2 - maxValue - minValue)
                : delta / (maxValue + minValue)
            let hue: Double
            switch maxValue {
            case r: hue = (g - b) / delta + (g < b ? 6 : 0)
            case g: hue = (b - r) / delta + 2
            default: hue = (r - g) / delta + 4
            }
            return (hue * 60, saturation, lightness)
        }

        static func hsl(h: Double, s: Double, l: Double) -> RGB {
            let chroma = (1 - abs(2 * l - 1)) * s
            let x = chroma * (1 - abs((h / 60).truncatingRemainder(dividingBy: 2) - 1))
            let m = l - chroma / 2
            let base: (Double, Double, Double)
            switch h {
            case ..<60: base = (chroma, x, 0)
            case ..<120: base = (x, chroma, 0)
            case ..<180: base = (0, chroma, x)
            case ..<240: base = (0, x, chroma)
            case ..<300: base = (x, 0, chroma)
            default: base = (chroma, 0, x)
            }
            return RGB(r: base.0 + m, g: base.1 + m, b: base.2 + m)
        }
    }

    static func palette(from artwork: Data?) -> CoverPalette {
        guard let artwork,
              let average = averageColor(of: artwork) else {
            return .default
        }
        let (hue, saturation, _) = average.hsl
        // Grayscale and near-grayscale covers still set the theme:
        // the blends below stay neutral, and the accent becomes a
        // gray shade tuned for each mode instead of a tint.
        let monochrome = saturation < 0.14
        let white = RGB(r: 1, g: 1, b: 1)
        let darkPaper = RGB(r: 0.098, g: 0.086, b: 0.125) // #191620

        // One immersive gradient for the whole preview, header and
        // lyrics alike, in the spirit of Apple Music's lyrics view:
        // richest at the top, easing to a softer (light mode) or
        // deeper (dark mode) shade at the bottom, so lyric text
        // keeps strong contrast everywhere on it.
        let heroLight = average.blended(with: white, amount: 0.66)
        let heroDark = average.blended(with: darkPaper, amount: 0.48)
        let canvasLight = average.blended(with: white, amount: 0.78)
        let canvasDark = average.blended(with: darkPaper, amount: 0.66)
        let bottomLight = average.blended(with: white, amount: 0.88)
        let bottomDark = average.blended(with: RGB(r: 0.05, g: 0.045, b: 0.07), amount: 0.78)
        let shadowLight = average.blended(with: RGB(r: 0, g: 0, b: 0), amount: 0.35).rgba(alpha: 0.35)
        let shadowDark = average.blended(with: RGB(r: 0, g: 0, b: 0), amount: 0.55).rgba(alpha: 0.50)
        let ruleLight = average.blended(with: white, amount: 0.45)
        let ruleDark = average.blended(with: white, amount: 0.18)

        let accentLight: RGB
        let accentDark: RGB
        if monochrome {
            accentLight = RGB.hsl(h: 0, s: 0, l: 0.34)
            accentDark = RGB.hsl(h: 0, s: 0, l: 0.84)
        } else {
            accentLight = RGB.hsl(h: hue, s: min(0.85, max(0.35, saturation)), l: 0.34)
            accentDark = RGB.hsl(h: hue, s: min(0.85, max(0.35, saturation)), l: 0.80)
        }
        return CoverPalette(
            heroLight: heroLight.hex,
            heroDark: heroDark.hex,
            canvasLight: canvasLight.hex,
            canvasDark: canvasDark.hex,
            bottomLight: bottomLight.hex,
            bottomDark: bottomDark.hex,
            shadowLight: shadowLight,
            shadowDark: shadowDark,
            ruleLight: ruleLight.hex,
            ruleDark: ruleDark.hex,
            accentLight: accentLight.hex,
            accentDark: accentDark.hex,
            isMonochrome: monochrome
        )
    }

    /// Average color of a tiny (max 24px) copy of the cover. Sampling
    /// the already-loaded thumbnail once keeps this effectively free.
    private static func averageColor(of artwork: Data) -> RGB? {
        guard let source = CGImageSourceCreateWithData(artwork as CFData, nil) else {
            return nil
        }
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 24
        ] as CFDictionary
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else {
            return nil
        }
        let width = image.width
        let height = image.height
        guard width > 0, height > 0 else { return nil }
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        guard let context = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))

        var red = 0.0
        var green = 0.0
        var blue = 0.0
        var count = 0.0
        for index in stride(from: 0, to: pixels.count, by: 4) {
            let alpha = Double(pixels[index + 3]) / 255
            guard alpha > 0.5 else { continue }
            red += Double(pixels[index]) / 255
            green += Double(pixels[index + 1]) / 255
            blue += Double(pixels[index + 2]) / 255
            count += 1
        }
        guard count > 0 else { return nil }
        return RGB(r: red / count, g: green / count, b: blue / count)
    }

    // MARK: - HTML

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
        let palette = palette(from: track.artwork)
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
        :root { color-scheme:light dark; --paper:#f9f7fc; --ink:#211a2e; --muted:#635b73; --accent:\(palette.accentLight); --hero:\(palette.heroLight); --canvas:\(palette.canvasLight); --bottom:\(palette.bottomLight); --shadow:\(palette.shadowLight); --rule:\(palette.ruleLight); }
        @media (prefers-color-scheme:dark) {
          :root { --paper:#191620; --ink:#f7f1ff; --muted:#beb0cc; --accent:\(palette.accentDark); --hero:\(palette.heroDark); --canvas:\(palette.canvasDark); --bottom:\(palette.bottomDark); --shadow:\(palette.shadowDark); --rule:\(palette.ruleDark); }
        }
        html { min-height:100%; }
        body { margin:0; min-height:100vh; background:linear-gradient(180deg,var(--hero),var(--canvas) 45%,var(--bottom)); background-color:var(--bottom); color:var(--ink); font:16px/1.45 -apple-system, sans-serif; }
        header { border-bottom:1px solid var(--rule); }
        .frame { max-width:800px; box-sizing:border-box; margin:auto; padding-inline:clamp(20px,6vw,48px); }
        .heading { display:flex; align-items:center; gap:clamp(16px,4vw,30px); padding-block:28px; }
        .cover { flex:none; width:clamp(78px,24vw,132px); aspect-ratio:1; object-fit:cover; border-radius:14px; box-shadow:0 10px 28px var(--shadow); }
        .track { min-width:0; overflow-wrap:anywhere; }
        h1 { font:800 clamp(1.7rem,5.4vw,2.9rem)/1.06 -apple-system, sans-serif; letter-spacing:-.03em; margin:0; }
        p { margin:0; }
        .artist { color:var(--muted); font-size:1rem; font-weight:500; margin-top:8px; }
        .album { color:var(--muted); font-size:.88rem; margin-top:3px; }
        .lyrics { padding-block:24px 56px; }
        .line { display:grid; grid-template-columns:clamp(50px,13vw,86px) minmax(0,1fr); gap:15px; padding:5px 0; overflow-wrap:anywhere; font:1.12rem/1.5 ui-serif, Georgia, serif; }
        .time { color:var(--accent); font:.72rem/2.3 ui-monospace, "SF Mono", monospace; font-variant-numeric:tabular-nums; text-align:right; }
        .untimed .line { display:block; } .untimed .time { display:none; }
        .gap { height:.7em; }
        @media (max-width:520px) {
          .frame { padding-inline:18px; }
          .heading { gap:14px; padding-block:20px; }
          .cover { width:72px; border-radius:10px; }
          h1 { font-size:1.5rem; }
          .artist { font-size:.94rem; margin-top:6px; }
          .lyrics { padding-block:18px 30px; }
          .line { grid-template-columns:52px minmax(0,1fr); gap:10px; font-size:1.04rem; }
          .time { font-size:.68rem; line-height:2.25; }
        }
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
