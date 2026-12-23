import AppKit
import QuickLookUI
import SceneKit
import UniformTypeIdentifiers

/// Pré-visualização do Finder (barra de espaço): renderiza o plate 1, o mesmo caminho do --render.
@objc(PreviewProvider)
final class PreviewProvider: QLPreviewProvider, QLPreviewingController {
    func providePreview(for request: QLFilePreviewRequest) async throws -> QLPreviewReply {
        let url = request.fileURL
        let model = try ThreeMFLoader.load(url: url, plate: 1)
        let built = SceneBuilder.build(model)
        let side: CGFloat = 800
        let image = SceneBuilder.snapshot(built, size: CGSize(width: side, height: side))
        guard let png = SceneBuilder.pngData(from: image) else {
            throw NSError(domain: "br.com.pki.3mfrender.preview", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "Não foi possível gerar a pré-visualização."])
        }
        let size = CGSize(width: side, height: side)
        return QLPreviewReply(dataOfContentType: .png, contentSize: size) { reply in
            reply.title = url.lastPathComponent
            return png
        }
    }
}
