import Foundation
import AppKit
import CoreImage
import Vision

struct Args {
    let rawDir: String
    let outDir: String
    let qaPath: String
}

func parseArgs() -> Args {
    let args = CommandLine.arguments
    let rawDir = args.count > 1 ? args[1] : "assets/raw"
    let outDir = args.count > 2 ? args[2] : "assets/cutout"
    let qaPath = args.count > 3 ? args[3] : "qa/matting-check.png"
    return Args(rawDir: rawDir, outDir: outDir, qaPath: qaPath)
}

func loadCGImage(path: String) -> CGImage? {
    let url = URL(fileURLWithPath: path)
    guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
          let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
        return nil
    }
    return img
}

struct RGBA {
    var r: UInt8
    var g: UInt8
    var b: UInt8
    var a: UInt8
}

func extractPixels(from cgImage: CGImage) -> (width: Int, height: Int, data: [UInt8])? {
    let w = cgImage.width
    let h = cgImage.height
    var data = [UInt8](repeating: 0, count: w * h * 4)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
    guard let ctx = CGContext(data: &data, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: colorSpace, bitmapInfo: bitmapInfo) else {
        return nil
    }
    ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
    return (w, h, data)
}

func makeCGImage(width: Int, height: Int, data: [UInt8]) -> CGImage? {
    var buf = data
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
    guard let ctx = CGContext(data: &buf, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: colorSpace, bitmapInfo: bitmapInfo) else {
        return nil
    }
    return ctx.makeImage()
}

func savePNG(_ cgImage: CGImage, to path: String) -> Bool {
    let url = URL(fileURLWithPath: path)
    guard let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else {
        return false
    }
    CGImageDestinationAddImage(dest, cgImage, nil)
    return CGImageDestinationFinalize(dest)
}

func sampleTopCornerBG(width: Int, height: Int, data: [UInt8]) -> (Double, Double, Double) {
    var sr = 0.0, sg = 0.0, sb = 0.0, cnt = 0.0
    let coords = [(12, 12), (width - 13, 12), (12, 40), (width - 13, 40)]
    for (cx, cy) in coords {
        for dy in -4...4 {
            for dx in -4...4 {
                let x = min(max(0, cx + dx), width - 1)
                let y = min(max(0, cy + dy), height - 1)
                let idx = (y * width + x) * 4
                sr += Double(data[idx])
                sg += Double(data[idx + 1])
                sb += Double(data[idx + 2])
                cnt += 1.0
            }
        }
    }
    return (sr / cnt, sg / cnt, sb / cnt)
}

func generateVisionMask(for cgImage: CGImage) throws -> (width: Int, height: Int, mask: [Float]) {
    let ciContext = CIContext(options: nil)
    let request = VNGenerateForegroundInstanceMaskRequest()
    let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
    try handler.perform([request])
    guard let result = request.results?.first else {
        throw NSError(domain: "Matting", code: 1, userInfo: [NSLocalizedDescriptionKey: "No foreground instance mask returned"])
    }
    let pixelBuffer = try result.generateScaledMaskForImage(forInstances: result.allInstances, from: handler)
    let maskCI = CIImage(cvPixelBuffer: pixelBuffer)
    let w = cgImage.width
    let h = cgImage.height
    let scaledMask: CIImage
    if Int(maskCI.extent.width) != w || Int(maskCI.extent.height) != h {
        let sx = CGFloat(w) / maskCI.extent.width
        let sy = CGFloat(h) / maskCI.extent.height
        scaledMask = maskCI.transformed(by: CGAffineTransform(scaleX: sx, y: sy))
    } else {
        scaledMask = maskCI
    }
    guard let rendered = ciContext.createCGImage(scaledMask, from: CGRect(x: 0, y: 0, width: w, height: h)) else {
        throw NSError(domain: "Matting", code: 2, userInfo: [NSLocalizedDescriptionKey: "Failed to render mask CGImage"])
    }
    guard let px = extractPixels(from: rendered) else {
        throw NSError(domain: "Matting", code: 3, userInfo: [NSLocalizedDescriptionKey: "Failed to extract mask pixels"])
    }
    var mask = [Float](repeating: 0, count: w * h)
    for i in 0..<(w * h) {
        mask[i] = Float(px.data[i * 4]) / 255.0
    }
    return (w, h, mask)
}

func generateColorFallbackMask(width: Int, height: Int, data: [UInt8], bg: (Double, Double, Double)) -> [Float] {
    var mask = [Float](repeating: 0, count: width * height)
    for i in 0..<(width * height) {
        let idx = i * 4
        let r = Double(data[idx])
        let g = Double(data[idx + 1])
        let b = Double(data[idx + 2])
        let dist = sqrt(pow(r - bg.0, 2) + pow(g - bg.1, 2) + pow(b - bg.2, 2))
        let t = Float((dist - 16.0) / 24.0)
        mask[i] = min(max(t, 0.0), 1.0)
    }
    return mask
}

struct CutoutResult {
    let name: String
    let width: Int
    let height: Int
    let pixels: [UInt8]
    let bbox: CGRect
    let bottomCenterX: Double
    let bottomY: Int
}

func cutoutImage(name: String, path: String) -> CutoutResult? {
    guard let cg = loadCGImage(path: path),
          let px = extractPixels(from: cg) else {
        print("ERROR loading \(path)")
        return nil
    }
    let w = px.width
    let h = px.height
    let bg = sampleTopCornerBG(width: w, height: h, data: px.data)

    var mask: [Float]
    do {
        let vm = try generateVisionMask(for: cg)
        mask = vm.mask
        print("Vision mask OK for \(name): \(w)x\(h), bg=(\(Int(bg.0)),\(Int(bg.1)),\(Int(bg.2)))")
    } catch {
        print("Vision fallback for \(name): \(error.localizedDescription)")
        mask = generateColorFallbackMask(width: w, height: h, data: px.data, bg: bg)
    }

    var out = [UInt8](repeating: 0, count: w * h * 4)
    var minX = w, maxX = -1, minY = h, maxY = -1

    for y in 0..<h {
        for x in 0..<w {
            let p = y * w + x
            let idx = p * 4
            let r = Double(px.data[idx])
            let g = Double(px.data[idx + 1])
            let b = Double(px.data[idx + 2])

            let dist = sqrt(pow(r - bg.0, 2) + pow(g - bg.1, 2) + pow(b - bg.2, 2))
            // Suppress lingering floor shadow / studio gray bleed on semi-transparent edges
            var a = Double(mask[p])
            if a < 0.04 {
                a = 0.0
            } else if a < 0.85 {
                // Soften background-matched fringes near floor/fur
                if dist < 14.0 {
                    a *= (dist / 14.0) * 0.45
                }
            }
            // Floor shadow guard in lower region where luminance is darker than bg only slightly and neutral
            if y > Int(Double(h) * 0.72) && a > 0.02 && a < 0.92 {
                let dDark = (bg.0 + bg.1 + bg.2) / 3.0 - (r + g + b) / 3.0
                let chroma = max(abs(r - g), max(abs(g - b), abs(r - b)))
                if dDark > 0 && dDark < 42 && chroma < 14 && dist < 44 {
                    a *= 0.15
                }
            }

            if a <= 0.02 {
                out[idx] = 0; out[idx + 1] = 0; out[idx + 2] = 0; out[idx + 3] = 0
                continue
            }

            // De-spill studio taupe-gray from semi-transparent fur fringes
            var fr = r, fg = g, fb = b
            if a < 0.96 {
                let denom = max(a, 0.25)
                fr = (r - (1.0 - a) * bg.0) / denom
                fg = (g - (1.0 - a) * bg.1) / denom
                fb = (b - (1.0 - a) * bg.2) / denom
                fr = min(max(fr, 0.0), 255.0)
                fg = min(max(fg, 0.0), 255.0)
                fb = min(max(fb, 0.0), 255.0)
            }

            // Premultiply back for CGContext
            let alphaByte = UInt8(min(max(Int(round(a * 255.0)), 0), 255))
            let pf = Double(alphaByte) / 255.0
            out[idx]     = UInt8(min(max(Int(round(fr * pf)), 0), 255))
            out[idx + 1] = UInt8(min(max(Int(round(fg * pf)), 0), 255))
            out[idx + 2] = UInt8(min(max(Int(round(fb * pf)), 0), 255))
            out[idx + 3] = alphaByte

            if alphaByte > 24 {
                if x < minX { minX = x }
                if x > maxX { maxX = x }
                if y < minY { minY = y }
                if y > maxY { maxY = y }
            }
        }
    }

    let bbox = CGRect(x: minX, y: minY, width: max(1, maxX - minX + 1), height: max(1, maxY - minY + 1))

    // Compute horizontal center of bottom 18% (front paws grounding anchor)
    let footBandTop = minY + Int(Double(maxY - minY) * 0.82)
    var sumX = 0.0, weightSum = 0.0
    for y in footBandTop...maxY {
        for x in minX...maxX {
            let a = Double(out[(y * w + x) * 4 + 3])
            if a > 30 {
                sumX += Double(x) * a
                weightSum += a
            }
        }
    }
    let bottomCenterX = weightSum > 0 ? (sumX / weightSum) : Double(bbox.midX)

    return CutoutResult(name: name, width: w, height: h, pixels: out, bbox: bbox, bottomCenterX: bottomCenterX, bottomY: maxY)
}

func renderAligned(cutout: CutoutResult, scale: Double, targetBottomY: Double, targetCenterX: Double, canvasW: Int = 540, canvasH: Int = 640) -> CGImage? {
    guard let srcImg = makeCGImage(width: cutout.width, height: cutout.height, data: cutout.pixels) else { return nil }
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
    guard let ctx = CGContext(data: nil, width: canvasW, height: canvasH, bitsPerComponent: 8, bytesPerRow: canvasW * 4, space: colorSpace, bitmapInfo: bitmapInfo) else {
        return nil
    }
    ctx.interpolationQuality = .high
    ctx.clear(CGRect(x: 0, y: 0, width: canvasW, height: canvasH))

    let drawW = Double(cutout.width) * scale
    let drawH = Double(cutout.height) * scale

    // CoreGraphics y-axis is bottom-up, whereas our pixel scan y=0 is top.
    // Top-down bottom pixel is cutout.bottomY -> distance from bottom of src image = (cutout.height - 1 - cutout.bottomY)
    let srcDistFromBottom = Double(cutout.height - 1 - cutout.bottomY) * scale
    // Target bottom in top-down coords is targetBottomY -> in CG bottom-up coords:
    let targetCgBottomY = Double(canvasH) - targetBottomY
    let originY = targetCgBottomY - srcDistFromBottom
    let originX: Double
    if cutout.name == "sleep" || cutout.name.hasPrefix("walk") {
        originX = targetCenterX - Double(cutout.bbox.midX) * scale
    } else {
        originX = targetCenterX - cutout.bottomCenterX * scale
    }

    ctx.draw(srcImg, in: CGRect(x: originX, y: originY, width: drawW, height: drawH))
    return ctx.makeImage()
}

func extractPaw(from alignedIdle: CGImage, outPath: String) {
    guard let px = extractPixels(from: alignedIdle) else { return }
    let w = px.width
    let h = px.height

    // Inspect brightness*alpha across bottom front paws (y=548..600)
    func colLuma(_ x: Int, _ y0: Int, _ y1: Int) -> Double {
        var sum = 0.0
        for y in y0..<y1 {
            let idx = (y * w + x) * 4
            let a = Double(px.data[idx + 3]) / 255.0
            let lum = (Double(px.data[idx]) + Double(px.data[idx + 1]) + Double(px.data[idx + 2])) / 3.0
            sum += lum * a
        }
        return sum / Double(max(1, y1 - y0))
    }

    // Center gap between the two front paws sits around x=272..298
    var midSplitX = 284
    var minMidLum = 9999.0
    for x in 270...300 {
        let l = colLuma(x, 550, 602)
        if l < minMidLum {
            minMidLum = l
            midSplitX = x
        }
    }

    // Locate right outer edge of viewer's right front white paw (stop when white fur transitions to dark leg/background)
    var rightEdgeX = midSplitX + 54
    for x in (midSplitX + 42)...min(w - 1, midSplitX + 76) {
        let l = colLuma(x, 540, 595)
        if l < 115.0 {
            rightEdgeX = x - 1
            break
        }
    }

    // Find lowest opaque pixel inside [midSplitX, rightEdgeX]
    var pawMaxY = 590
    for y in 540..<620 {
        for x in midSplitX...rightEdgeX {
            if px.data[(y * w + x) * 4 + 3] > 90 && y > pawMaxY {
                pawMaxY = y
            }
        }
    }

    let cropX = max(0, midSplitX - 2)
    let cropEndX = min(w - 1, rightEdgeX + 2)
    let cropW = cropEndX - cropX + 1
    let cropTop = max(0, pawMaxY - 118)
    let cropBottom = min(h - 1, pawMaxY + 3)
    let cropH = cropBottom - cropTop + 1

    let outW = 140
    let outH = 150
    var pawData = [UInt8](repeating: 0, count: outW * outH * 4)

    let offsetX = (outW - cropW) / 2
    let offsetY = (outH - cropH) / 2 + 6

    for y in 0..<cropH {
        let srcY = cropTop + y
        let relY = Double(y) / Double(max(1, cropH - 1))
        let topFeather: Double = relY < 0.34 ? pow(relY / 0.34, 1.35) : 1.0

        for x in 0..<cropW {
            let srcX = cropX + x
            let dstX = offsetX + x
            let dstY = offsetY + y
            if dstX < 0 || dstX >= outW || dstY < 0 || dstY >= outH { continue }

            let sIdx = (srcY * w + srcX) * 4
            let dIdx = (dstY * outW + dstX) * 4
            let sa = Double(px.data[sIdx + 3]) / 255.0
            if sa <= 0.01 { continue }

            let edgeX = min(Double(x), Double(cropW - 1 - x)) / 6.0
            let sideFeather = min(max(edgeX, 0.0), 1.0)
            let factor = topFeather * sideFeather
            let na = min(max(sa * factor, 0.0), 1.0)

            let scaleRGB = sa > 0 ? (na / sa) : 0
            pawData[dIdx]     = UInt8(min(max(Int(round(Double(px.data[sIdx]) * scaleRGB)), 0), 255))
            pawData[dIdx + 1] = UInt8(min(max(Int(round(Double(px.data[sIdx + 1]) * scaleRGB)), 0), 255))
            pawData[dIdx + 2] = UInt8(min(max(Int(round(Double(px.data[sIdx + 2]) * scaleRGB)), 0), 255))
            pawData[dIdx + 3] = UInt8(min(max(Int(round(na * 255.0)), 0), 255))
        }
    }
    if let pawImg = makeCGImage(width: outW, height: outH, data: pawData) {
        _ = savePNG(pawImg, to: outPath)
        print("Extracted standalone right-front paw (\(outW)x\(outH)) span=[\(midSplitX)..\(rightEdgeX)] crop=(\(cropX),\(cropTop) \(cropW)x\(cropH)) -> \(outPath)")
    }
}

func buildQAContactSheet(images: [(String, CGImage)], paw: CGImage?, outPath: String) {
    let cellW = 270
    let cellH = 320
    let cols = images.count + (paw != nil ? 1 : 0)
    let totalW = cols * cellW
    let totalH = cellH * 2 // Top row: warm oat #F6F1EA, Bottom row: dark night #1B1816
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
    guard let ctx = CGContext(data: nil, width: totalW, height: totalH, bitsPerComponent: 8, bytesPerRow: totalW * 4, space: colorSpace, bitmapInfo: bitmapInfo) else { return }

    // CGContext origin is bottom-left: bottom row is y=0..cellH, top row is y=cellH..2*cellH
    ctx.setFillColor(red: 0.965, green: 0.945, blue: 0.918, alpha: 1.0)
    ctx.fill(CGRect(x: 0, y: cellH, width: totalW, height: cellH))
    ctx.setFillColor(red: 0.106, green: 0.094, blue: 0.086, alpha: 1.0)
    ctx.fill(CGRect(x: 0, y: 0, width: totalW, height: cellH))

    for (i, (_, img)) in images.enumerated() {
        let x = CGFloat(i * cellW)
        ctx.draw(img, in: CGRect(x: x, y: CGFloat(cellH), width: CGFloat(cellW), height: CGFloat(cellH)))
        ctx.draw(img, in: CGRect(x: x, y: 0, width: CGFloat(cellW), height: CGFloat(cellH)))
    }
    if let p = paw {
        let x = CGFloat(images.count * cellW) + CGFloat(cellW - 140) / 2.0
        ctx.draw(p, in: CGRect(x: x, y: CGFloat(cellH) + 85, width: 140, height: 150))
        ctx.draw(p, in: CGRect(x: x, y: 85, width: 140, height: 150))
    }

    if let qaImg = ctx.makeImage() {
        _ = savePNG(qaImg, to: outPath)
        print("Saved QA sheet -> \(outPath)")
    }
}

let args = parseArgs()
let names = ["idle", "happy", "eat", "curious", "sleep"]

if CommandLine.arguments.contains("--paw-only") {
    var alignedImages: [(String, CGImage)] = []
    for name in names {
        if let img = loadCGImage(path: "\(args.outDir)/\(name).png") {
            alignedImages.append((name, img))
        }
    }
    if let idleImg = alignedImages.first(where: { $0.0 == "idle" })?.1 {
        let pawPath = "\(args.outDir)/paw.png"
        extractPaw(from: idleImg, outPath: pawPath)
        let pawImg = loadCGImage(path: pawPath)
        buildQAContactSheet(images: alignedImages, paw: pawImg, outPath: args.qaPath)
    }
    exit(0)
}

if CommandLine.arguments.contains("--walk-only") {
    let walkNames = ["walk1", "walk2", "walk3"]
    var walkCuts: [String: CutoutResult] = [:]
    for name in walkNames {
        let path = "\(args.rawDir)/\(name).jpg"
        if let res = cutoutImage(name: name, path: path) {
            walkCuts[name] = res
            print("  \(name) bbox=\(res.bbox), bottomY=\(res.bottomY)")
        }
    }
    guard let ref = walkCuts["walk1"] else {
        print("Missing walk1 cutout!")
        exit(1)
    }
    // Keep one locked world scale across all 3 walk frames so puppy body size never pulses
    let walkScale = 472.0 / Double(ref.bbox.width)
    var alignedWalks: [(String, CGImage)] = []
    for name in walkNames {
        guard let cut = walkCuts[name] else { continue }
        if let img = renderAligned(cutout: cut, scale: walkScale, targetBottomY: 605.0, targetCenterX: 270.0) {
            let outPath = "\(args.outDir)/\(name).png"
            _ = savePNG(img, to: outPath)
            print("Saved aligned \(name) -> \(outPath)")
            alignedWalks.append((name, img))
        }
    }
    buildQAContactSheet(images: alignedWalks, paw: nil, outPath: args.qaPath)
    exit(0)
}

var cutouts: [String: CutoutResult] = [:]

for name in names {
    let jpgPath = "\(args.rawDir)/\(name).jpg"
    let pngPath = "\(args.rawDir)/\(name).png"
    let path = FileManager.default.fileExists(atPath: jpgPath) ? jpgPath : pngPath
    if let res = cutoutImage(name: name, path: path) {
        cutouts[name] = res
        print("  \(name) bbox=\(res.bbox), bottomCenterX=\(Int(res.bottomCenterX)), bottomY=\(res.bottomY)")
    }
}

guard let idleCut = cutouts["idle"] else {
    print("Missing idle cutout!")
    exit(1)
}

// Sitting scale locked by idle normalized height inside 3:4 frame -> 490px inside 540x640 canvas
let idleNormH = Double(idleCut.bbox.height) / Double(idleCut.height)
let sittingUnitScale = 490.0 / idleNormH
var alignedImages: [(String, CGImage)] = []

for name in names {
    guard let cut = cutouts[name] else { continue }
    let scale: Double
    if name == "sleep" {
        // Sleep pose stretches wider horizontally; fit width ~ 455px cleanly on the mat
        scale = min(455.0 / Double(cut.bbox.width), (sittingUnitScale / Double(cut.height)) * 1.05)
    } else {
        // Identical world scale relative to 3:4 frame so body/paws never shrink when ear perks up
        scale = sittingUnitScale / Double(cut.height)
    }
    if let img = renderAligned(cutout: cut, scale: scale, targetBottomY: 605.0, targetCenterX: 270.0) {
        let outPath = "\(args.outDir)/\(name).png"
        _ = savePNG(img, to: outPath)
        print("Saved aligned \(name) -> \(outPath)")
        alignedImages.append((name, img))
    }
}

if let idleImg = alignedImages.first(where: { $0.0 == "idle" })?.1 {
    let pawPath = "\(args.outDir)/paw.png"
    extractPaw(from: idleImg, outPath: pawPath)
    let pawImg = loadCGImage(path: pawPath)
    buildQAContactSheet(images: alignedImages, paw: pawImg, outPath: args.qaPath)
}
