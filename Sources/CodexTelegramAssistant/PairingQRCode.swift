import AppKit
import CoreImage

enum PairingQRCode {
    @MainActor
    static func image(for url: URL, dimension: CGFloat = 168) -> NSImage? {
        guard dimension > 0,
              let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }

        filter.setValue(Data(url.absoluteString.utf8), forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let outputImage = filter.outputImage else { return nil }

        let scale = max(1, floor(dimension / outputImage.extent.width))
        let scaledImage = outputImage.transformed(
            by: CGAffineTransform(scaleX: scale, y: scale)
        )
        let context = CIContext()
        guard let cgImage = context.createCGImage(
            scaledImage,
            from: scaledImage.extent.integral
        ) else { return nil }

        return NSImage(
            cgImage: cgImage,
            size: NSSize(width: dimension, height: dimension)
        )
    }
}
