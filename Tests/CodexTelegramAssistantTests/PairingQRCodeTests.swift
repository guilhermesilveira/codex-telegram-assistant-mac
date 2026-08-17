import AppKit
import Testing
import Vision
@testable import CodexTelegramAssistant

@MainActor
struct PairingQRCodeTests {
    @Test
    func generatesSquareQRCodeImageForTelegramDeepLink() throws {
        let url = try #require(
            PairingDeepLink.makeURL(
                botUsername: "atlas_bot",
                code: "12345678"
            )
        )
        let image = try #require(PairingQRCode.image(for: url, dimension: 180))
        var proposedRect = NSRect(origin: .zero, size: image.size)
        let cgImage = try #require(
            image.cgImage(forProposedRect: &proposedRect, context: nil, hints: nil)
        )
        let request = VNDetectBarcodesRequest()
        let handler = VNImageRequestHandler(cgImage: cgImage)
        try handler.perform([request])
        let decodedPayload = request.results?
            .first(where: { $0.symbology == .qr })?
            .payloadStringValue

        #expect(image.size == NSSize(width: 180, height: 180))
        #expect(!image.representations.isEmpty)
        #expect(decodedPayload == url.absoluteString)
    }
}
