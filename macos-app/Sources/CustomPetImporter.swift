import AppKit
import CoreImage
import UniformTypeIdentifiers
import Vision

enum CustomPetImporter {
    static var destination: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PocketPaw/custom_pet.png")
    }
    static func choose(completion: @escaping (Result<URL, Error>) -> Void) -> Bool {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .heic, .webP]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = "换成我的毛孩子"
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result {
                let data = try render(url)
                let target = destination
                try FileManager.default.createDirectory(
                    at: target.deletingLastPathComponent(),
                    withIntermediateDirectories: true)
                try data.write(to: target, options: .atomic)
                return target
            }
            DispatchQueue.main.async { completion(result) }
        }
        return true
    }

    static func render(_ url: URL) throws -> Data {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 2048,
        ]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let photo = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
            let c = rgba(540, 640)
        else { throw CocoaError(.fileReadCorruptFile) }
        c.interpolationQuality = .high
        if let subject = try? cutout(photo) {
            let w = CGFloat(subject.width)
            let h = CGFloat(subject.height)
            let k = min(490 / w, 505 / h)
            c.draw(subject, in: CGRect(x: 270 - w * k / 2, y: 36, width: w * k, height: h * k))
        } else {
            c.setFillColor(CGColor(red: 1, green: 0.97, blue: 0.9, alpha: 1))
            c.fillEllipse(in: CGRect(x: 26, y: 36, width: 488, height: 488))
            c.addEllipse(in: CGRect(x: 38, y: 48, width: 464, height: 464))
            c.clip()
            let w = CGFloat(photo.width)
            let h = CGFloat(photo.height)
            let k = 464 / min(w, h)
            c.draw(photo, in: CGRect(x: 270 - w * k / 2, y: 280 - h * k / 2, width: w * k, height: h * k))
        }
        let data = NSMutableData()
        guard let image = c.makeImage(),
            let writer = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
        else {
            throw CocoaError(.fileWriteUnknown)
        }
        CGImageDestinationAddImage(writer, image, nil)
        guard CGImageDestinationFinalize(writer) else { throw CocoaError(.fileWriteUnknown) }
        return data as Data
    }

    private static func rgba(_ w: Int, _ h: Int) -> CGContext? {
        CGContext(
            data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }
    private static func cutout(_ image: CGImage) throws -> CGImage? {
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: image)
        try handler.perform([request])
        guard let result = request.results?.first, !result.allInstances.isEmpty else { return nil }
        let buffer = try result.generateMaskedImage(
            ofInstances: result.allInstances, from: handler,
            croppedToInstancesExtent: true)
        let ci = CIImage(cvPixelBuffer: buffer)
        guard let subject = CIContext().createCGImage(ci, from: ci.extent),
            let dst = rgba(subject.width, subject.height), let data = dst.data
        else { return nil }
        let w = subject.width
        let h = subject.height
        dst.draw(subject, in: CGRect(x: 0, y: 0, width: w, height: h))
        let pixels = data.assumingMemoryBound(to: UInt8.self)
        var solid = 0
        for y in 0..<h {
            for x in 0..<w {
                let p = pixels.advanced(by: (y * w + x) * 4)
                let a = Int(p[3])
                if a > 210 {
                    solid += 1
                    continue
                }
                if a < 9 || (y > h * 9 / 10 && a < 85) {
                    for i in 0...3 { p[i] = 0 }
                    continue
                }
                // Desaturate color spill at soft edges, preserving premultiplied alpha.
                let gray = (Int(p[0]) + Int(p[1]) * 2 + Int(p[2])) / 4
                for i in 0...2 {
                    let warm = gray + (1 - i) * a / 32
                    let blend = (Int(p[i]) * a + warm * (255 - a)) / 255
                    p[i] = UInt8(clamping: min(a, blend))
                }
            }
        }
        guard solid > w * h / 200 else { return nil }
        return dst.makeImage()
    }
}
