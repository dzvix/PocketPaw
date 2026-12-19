// From macos-app: swift -module-cache-path /tmp/swift_modcache ../scripts/rig_walk.swift ../assets/cutout
import CoreGraphics
import Foundation
import ImageIO

guard CommandLine.arguments.count == 2 else {
  fputs("Usage: rig_walk.swift <cutout-directory>\n", stderr)
  exit(64)
}
let dir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let source = dir.appendingPathComponent("walk3.png")
let w = 540
let h = 640
let space = CGColorSpace(name: CGColorSpace.sRGB)!
func bitmap() -> CGContext {
  CGContext(
    data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
}
guard let file = CGImageSourceCreateWithURL(source as CFURL, nil),
  let image = CGImageSourceCreateImageAtIndex(file, 0, nil), image.width == w, image.height == h
else { throw CocoaError(.fileReadCorruptFile) }
let input = bitmap()
input.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
let pixels = input.data!.assumingMemoryBound(to: UInt8.self)

// Coordinates are in the original top-down matte. Keep the outer fur alpha.
// Overlap the rounded caps under the coat instead of cutting along a shared seam.
func ramp(_ distance: Double, _ radius: Double) -> Double {
  let t = min(1, max(0, 0.5 + distance / (2 * radius)))
  return t * t * (3 - 2 * t)
}
func contour(_ t: Double, _ points: [(Double, Double)]) -> Double {
  var (a, b) = points[0]
  if t <= a { return b }
  for (u, v) in points.dropFirst() {
    if t <= u { return b + (v - b) * (t - a) / (u - a) }
    (a, b) = (u, v)
  }
  return b
}
func layer(_ name: String, mask: (Double, Double) -> Double) throws {
  let output = bitmap()
  let bytes = output.data!.assumingMemoryBound(to: UInt8.self)
  for y in 0..<h {
    for x in 0..<w {
      let i = (y * w + x) * 4
      guard pixels[i + 3] > 0 else { continue }
      let k = mask(Double(x), Double(y))
      // The photographed rim light becomes a pale stripe when the
      // near hock crosses the dark far leg. Blend in adjacent black fur.
      let rim =
        name == "leg_bn" && x < 120 && y > 490 && y < 568
        ? 0.82 * ramp(111 - Double(x), 6) * ramp(562 - Double(y), 6) * ramp(Double(y) - 502, 12)
        : 0
      for c in i..<(i + 3) {
        let channel = Double(pixels[c])
        let inside = rim > 0 ? min(channel, Double(pixels[c + 12 * 4])) : channel
        bytes[c] = UInt8((k * (channel + rim * (inside - channel))).rounded())
      }
      bytes[i + 3] = UInt8((k * Double(pixels[i + 3])).rounded())
    }
  }
  let url = dir.appendingPathComponent("walk_\(name).png")
  guard let dst = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)
  else { throw CocoaError(.fileWriteUnknown) }
  CGImageDestinationAddImage(dst, output.makeImage()!, nil)
  guard CGImageDestinationFinalize(dst) else { throw CocoaError(.fileWriteUnknown) }
}
func rump(_ y: Double) -> Double {
  contour(y, [(370, 78), (403, 88), (430, 102), (460, 104), (480, 93)])
}
try layer("tail") { x, y in
  let end = contour(y, [(382, 96), (403, 122), (427, 123), (456, 105), (475, 96), (490, 86)])
  return ramp(y - 384, 8) * ramp(end - x, 4)
}
try layer("body") { x, y in
  let belly = contour(
    x,
    [
      (90, 455), (114, 482), (145, 494), (174, 488), (205, 504),
      (235, 522), (270, 514), (306, 523), (353, 518), (389, 500), (423, 487),
    ])
  // Leave the outer thigh tuft on the moving leg only.
  let haunch = contour(y, [(443, 102), (464, 111), (484, 123)])
  return ramp(x - (y < 443 ? rump(y) : haunch), 5) * ramp(belly - y, 6)
}

// The two dividers run down the actual occlusion edges and into the gaps
// between toes. Above each fork use extra fur for the hidden side of the joint.
func hind(_ y: Double) -> Double {
  contour(y, [(478, 189), (499, 179), (519, 166), (533, 152), (557, 154), (590, 174)])
}
func fore(_ y: Double) -> Double {
  contour(y, [(474, 332), (516, 319), (535, 322), (570, 333), (602, 352)])
}
func cap(_ x: Double, _ y: Double, _ cx: Double, _ top: Double) -> Double {
  ramp(y - top - (x - cx) * (x - cx) / 65, 10)
}
try layer("leg_bf") { x, y in
  let left = contour(
    y, [(486, 145), (499, 155), (510, 158), (525, 151), (535, 153), (560, 154), (590, 174)])
  let right = contour(y, [(490, 219), (516, 222), (542, 219), (570, 250)])
  return cap(x, y, 184, 453) * ramp(x - left, 5) * ramp(right - x, 4)
}
try layer("leg_ff") { x, y in
  let right = contour(y, [(465, 375), (497, 381), (519, 388), (564, 415)])
  return cap(x, y, 350, 460) * ramp(x - fore(y) - 5 * ramp(523 - y, 9), 4) * ramp(right - x, 4)
}
try layer("leg_bn") { x, y in
  cap(x, y, 150, 407) * ramp(x - max(rump(y), 116 - 23 * ramp(y - 469, 18)), 5)
    * ramp(hind(y) - x, 3)
}
try layer("leg_fn") { x, y in
  let left = contour(y, [(478, 253), (519, 251), (535, 245)])
  return cap(x, y, 292, 432) * ramp(x - left, 5) * ramp(fore(y) - x, 3)
}
