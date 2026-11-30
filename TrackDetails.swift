import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

struct TrackDetails {
    var title: String?
    var artist: String?
    var album: String?
    var year: String?
    var artwork: Data?

    static func alongside(_ lyrics: URL) async -> TrackDetails {
        let directory = lyrics.deletingLastPathComponent()
        let audioTypes = ["m4a", "mp3", "flac", "aac", "alac", "aiff", "wav", "mp4"]
        let artworkTypes = ["jpg", "jpeg", "png", "webp", "heic"]
        let stem = lyrics.deletingPathExtension().lastPathComponent
        let files = (try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles, .skipsSubdirectoryDescendants]
        )) ?? []
        let names = Dictionary(files.map { ($0.lastPathComponent.lowercased(), $0) },
                               uniquingKeysWith: { first, _ in first })

        func sibling(named base: String, types: [String]) -> URL? {
            types.lazy.compactMap { names[base.lowercased() + "." + $0] }.first
        }

        var details = TrackDetails()
        if let audio = sibling(named: stem, types: audioTypes) {
            details = await fromAudio(audio)
        }
        if details.artwork == nil {
            let cover = [stem, "cover", "folder", "front", "album", "artwork"].lazy
                .compactMap { sibling(named: $0, types: artworkTypes) }.first
            if let cover, let image = CGImageSourceCreateWithURL(cover as CFURL, nil) {
                details.artwork = thumbnail(image)
            }
        }
        return details
    }

    private static func fromAudio(_ url: URL) async -> TrackDetails {
        let asset = AVURLAsset(url: url)
        let commonItems = (try? await asset.load(.commonMetadata)) ?? []
        let formatItems = (try? await asset.load(.metadata)) ?? []
        let items = commonItems + formatItems

        func first(_ identifier: AVMetadataIdentifier) -> AVMetadataItem? {
            AVMetadataItem.metadataItems(from: items, filteredByIdentifier: identifier).first
        }

        func string(_ identifier: AVMetadataIdentifier) async -> String? {
            guard let item = first(identifier),
                  let value = try? await item.load(.stringValue) else { return nil }
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }

        var details = TrackDetails()
        details.title = await string(.commonIdentifierTitle)
        details.artist = await string(.commonIdentifierArtist)
        details.album = await string(.commonIdentifierAlbumName)
        for identifier in [AVMetadataIdentifier.iTunesMetadataReleaseDate,
                           .id3MetadataReleaseTime, .id3MetadataYear,
                           .id3MetadataRecordingTime, .commonIdentifierCreationDate] {
            if let releaseYear = year(in: await string(identifier)) {
                details.year = releaseYear
                break
            }
        }
        if let item = first(.commonIdentifierArtwork),
           let data = try? await item.load(.dataValue),
           let image = CGImageSourceCreateWithData(data as CFData, nil) {
            details.artwork = thumbnail(image)
        }
        return details
    }

    static func year(in text: String?) -> String? {
        guard let text,
              let range = text.range(of: #"\b(?:18|19|20)\d{2}\b"#, options: .regularExpression) else {
            return nil
        }
        return String(text[range])
    }

    private static func thumbnail(_ source: CGImageSource) -> Data? {
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            // The preview never shows the cover larger than 132
            // points, so 264 pixels (retina) is plenty, and the
            // smaller image keeps every preview lean and fast.
            kCGImageSourceThumbnailMaxPixelSize: 264
        ] as CFDictionary
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else {
            return nil
        }
        let data = NSMutableData()
        guard let output = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(output, image, [kCGImageDestinationLossyCompressionQuality: 0.82] as CFDictionary)
        return CGImageDestinationFinalize(output) ? data as Data : nil
    }
}
