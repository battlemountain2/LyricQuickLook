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
        if let text = String(data: data, encoding: .utf8) {
            return text
        }
        // Many downloaded lyric files are Shift-JIS (Japanese) or a
        // legacy Windows encoding. Windows-1252 decodes almost any
        // bytes, so it would turn Shift-JIS text into mojibake;
        // accept Shift-JIS first, but only when the decode actually
        // contains Japanese characters.
        if let text = String(data: data, encoding: .shiftJIS),
           text.unicodeScalars.contains(where: {
               (0x3040...0x30FF).contains($0.value) || (0x4E00...0x9FFF).contains($0.value)
           }) {
            return text
        }
        return String(data: data, encoding: .windowsCP1252)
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

        /// The same hue and lightness with saturation pushed up, the
        /// way music apps make cover colors feel vivid on screen.
        /// Near-gray colors stay near-gray.
        func boosted() -> RGB {
            let (h, s, l) = hsl
            guard s >= 0.05 else { return self }
            return Self.hsl(h: h, s: min(1, s * 1.4 + 0.05), l: l)
        }

        /// Relative luminance, 0 for black and 1 for white.
        var luminance: Double {
            func linear(_ value: Double) -> Double {
                value <= 0.03928 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
        }

        /// Blend toward another color, stopping at the first amount
        /// whose luminance is inside the requested range. Falls back
        /// to the strongest blend when none qualifies.
        func tuned(with other: RGB, amounts: [Double], minLuminance: Double? = nil, maxLuminance: Double? = nil) -> RGB {
            for amount in amounts {
                let candidate = blended(with: other, amount: amount)
                if let minLuminance, candidate.luminance < minLuminance { continue }
                if let maxLuminance, candidate.luminance > maxLuminance { continue }
                return candidate
            }
            return blended(with: other, amount: amounts.last ?? 0)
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
              let colors = dominantColors(of: artwork) else {
            return .default
        }
        let average = colors.first.boosted()
        let second = colors.second.boosted()
        let (hue, saturation, _) = colors.first.hsl
        // Grayscale and near-grayscale covers still set the theme:
        // the blends below stay neutral, and the accent becomes a
        // gray shade tuned for each mode instead of a tint.
        let monochrome = saturation < 0.14 && colors.second.hsl.s < 0.14
        let white = RGB(r: 1, g: 1, b: 1)
        let black = RGB(r: 0, g: 0, b: 0)
        let darkPaper = RGB(r: 0.098, g: 0.086, b: 0.125) // #191620
        let deep = RGB(r: 0.05, g: 0.045, b: 0.07)

        // One immersive gradient for the whole preview, header and
        // lyrics alike, in the spirit of Apple Music's lyrics view.
        // The top stop comes from the cover's dominant color, the
        // bottom stop from its second color, and the middle is a mix
        // of the two. Each stop is blended toward white or toward a
        // deep shade until its luminance is in the range where the
        // mode's text color keeps strong contrast, so a very bright
        // or very dark cover adapts instead of washing text out.
        let middle = average.blended(with: second, amount: 0.5)
        let heroLight = average.tuned(with: white, amounts: [0.66, 0.74, 0.82, 0.88], minLuminance: 0.50)
        let heroDark = average.tuned(with: darkPaper, amounts: [0.48, 0.58, 0.68, 0.78], maxLuminance: 0.16)
        let canvasLight = middle.tuned(with: white, amounts: [0.78, 0.84, 0.90], minLuminance: 0.62)
        let canvasDark = middle.tuned(with: darkPaper, amounts: [0.66, 0.74, 0.82], maxLuminance: 0.11)
        let bottomLight = second.tuned(with: white, amounts: [0.88, 0.92, 0.95], minLuminance: 0.76)
        let bottomDark = second.tuned(with: deep, amounts: [0.78, 0.86, 0.92], maxLuminance: 0.06)
        let shadowLight = average.blended(with: black, amount: 0.35).rgba(alpha: 0.35)
        let shadowDark = average.blended(with: black, amount: 0.55).rgba(alpha: 0.50)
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

    /// The cover's two dominant colors, found by clustering the
    /// pixels of a tiny (max 24px) copy of the cover thumbnail that
    /// TrackDetails already loaded. Sampling once keeps this
    /// effectively free. When the cover is effectively one color,
    /// both results are that color's average.
    private static func dominantColors(of artwork: Data) -> (first: RGB, second: RGB)? {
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

        // The pixel buffer's first rows are the bottom of the image
        // (Core Graphics draws upward), so the second half of the
        // rows is the cover's top half.
        var samples: [RGB] = []
        var topSamples: [RGB] = []
        var bottomSamples: [RGB] = []
        for row in 0..<height {
            for column in 0..<width {
                let index = (row * width + column) * 4
                let alpha = Double(pixels[index + 3]) / 255
                guard alpha > 0.5 else { continue }
                let color = RGB(r: Double(pixels[index]) / 255,
                                g: Double(pixels[index + 1]) / 255,
                                b: Double(pixels[index + 2]) / 255)
                samples.append(color)
                if row >= height / 2 {
                    topSamples.append(color)
                } else {
                    bottomSamples.append(color)
                }
            }
        }
        guard !samples.isEmpty else { return nil }

        // Vivid pixels weigh more than dull ones, so a mostly beige
        // cover with strong color accents still themes from its
        // colors, not just its beige.
        func mean(_ colors: [RGB]) -> RGB {
            var r = 0.0
            var g = 0.0
            var b = 0.0
            var total = 0.0
            for color in colors {
                let weight = 0.35 + color.hsl.s
                r += color.r * weight
                g += color.g * weight
                b += color.b * weight
                total += weight
            }
            return RGB(r: r / total, g: g / total, b: b / total)
        }
        func distance(_ a: RGB, _ b: RGB) -> Double {
            let dr = a.r - b.r
            let dg = a.g - b.g
            let db = a.b - b.b
            return dr * dr + dg * dg + db * db
        }

        // Two dominant colors of a pixel set: seed two clusters with
        // the most separated real pixels, then refine them a few
        // rounds (k-means with k = 2). A set that is effectively one
        // color returns that color twice.
        func cluster(_ set: [RGB]) -> (first: RGB, second: RGB) {
            let average = mean(set)
            var center1 = set.max { distance($0, average) < distance($1, average) } ?? average
            var center2 = set.max { distance($0, center1) < distance($1, center1) } ?? average
            var count1 = 0
            var count2 = 0
            for _ in 0..<6 {
                let group1 = set.filter { distance($0, center1) <= distance($0, center2) }
                let group2 = set.filter { distance($0, center1) > distance($0, center2) }
                if !group1.isEmpty { center1 = mean(group1) }
                if !group2.isEmpty { center2 = mean(group2) }
                count1 = group1.count
                count2 = group2.count
            }
            let minorityShare = Double(min(count1, count2)) / Double(set.count)
            guard minorityShare >= 0.15, distance(center1, center2) >= 0.04 else {
                return (average, average)
            }
            return count1 >= count2 ? (center1, center2) : (center2, center1)
        }

        // Spatial first: when the cover's top and bottom halves have
        // clearly different dominant colors, each half owns its end
        // of the gradient, the way the artwork itself is laid out.
        if topSamples.count >= 8, bottomSamples.count >= 8 {
            let top = cluster(topSamples).first
            let bottom = cluster(bottomSamples).first
            if distance(top, bottom) >= 0.04 {
                return (top, bottom)
            }
        }
        return cluster(samples)
    }

    // MARK: - HTML

    static func html(for source: String, filename: String, track: TrackDetails = TrackDetails()) -> String {
        var metadata: [String: String] = [:]
        var lines: [String] = []
        var timedLineCount = 0
        var lastSeconds = 0.0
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
            for stamp in times {
                let parts = stamp.split(separator: ":")
                if parts.count == 2, let minutes = Double(parts[0]), let seconds = Double(parts[1]) {
                    lastSeconds = max(lastSeconds, minutes * 60 + seconds)
                }
            }
            lines.append("<div class='line'><span class='time'>\(escape(time))</span><span>\(escape(body))</span></div>")
        }

        func tag(_ key: String) -> String? {
            metadata[key].flatMap { $0.isEmpty ? nil : $0 }
        }
        let title = tag("ti") ?? track.title ?? filename
        let artist = (tag("ar") ?? track.artist).map { "<p class='artist'>\(escape($0))</p>" } ?? ""
        let album = tag("al") ?? track.album
        let year = TrackDetails.year(in: tag("year") ?? tag("date")) ?? track.year
        // Song length for the header: the file's own [length:] tag
        // when it has one, otherwise the last lyric timestamp.
        var duration: String?
        if let stated = tag("length") {
            duration = stated
        } else if lastSeconds > 0 {
            let total = Int(lastSeconds.rounded())
            duration = "\(total / 60):\(String(format: "%02d", total % 60))"
        }
        let albumDetails = [album, year, duration].compactMap { $0 }.joined(separator: " · ")
        let albumHTML = albumDetails.isEmpty ? "" : "<p class='album'>\(escape(albumDetails))</p>"
        let palette = palette(from: track.artwork)
        let cover: String
        if let artwork = track.artwork {
            cover = "<img class='cover' src='data:image/jpeg;base64,\(artwork.base64EncodedString())' alt='Album artwork'>"
        } else {
            cover = "<div class='cover placeholder' aria-hidden='true'>&#9834;</div>"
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
        .placeholder { display:grid; place-items:center; box-sizing:border-box; background:var(--canvas); color:var(--accent); border:1px solid var(--rule); font-size:2.2rem; }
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
        @media (max-width:380px) {
          .heading { flex-direction:column; align-items:flex-start; gap:12px; padding-block:18px; }
          .cover { width:92px; }
          h1 { font-size:1.35rem; }
          .line { grid-template-columns:44px minmax(0,1fr); gap:8px; font-size:1rem; }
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
