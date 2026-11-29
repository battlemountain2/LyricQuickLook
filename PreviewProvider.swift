import CoreGraphics
import Foundation
import QuickLookUI
import UniformTypeIdentifiers

final class PreviewProvider: QLPreviewProvider, QLPreviewingController {
    func providePreview(for request: QLFilePreviewRequest) async throws -> QLPreviewReply {
        let url = request.fileURL
        let title = url.deletingPathExtension().lastPathComponent
        let details = await TrackDetails.alongside(url)
        let reply = QLPreviewReply(dataOfContentType: .html, contentSize: CGSize(width: 700, height: 640)) { reply in
            reply.stringEncoding = .utf8
            let source = try LyricPreview.read(url)
            return Data(LyricPreview.html(for: source, filename: title, track: details).utf8)
        }
        reply.title = title
        return reply
    }
}
