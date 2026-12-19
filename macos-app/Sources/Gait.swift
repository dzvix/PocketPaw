import CoreGraphics
import Foundation

// Painter's order. b/f = back/front, f/n = far/near.
enum WalkPart: String, CaseIterable {
  case bf = "leg_bf"
  case ff = "leg_ff"
  case tail, body
  case bn = "leg_bn"
  case fn = "leg_fn"
}

struct Gait {
  static let stride = 148.0  // source pixels travelled per full cycle
  let phase: Double
  let scale: Double

  var bob: Double { 0.9 * (1 - cos(4 * .pi * phase)) }

  func transform(_ part: WalkPart) -> CGAffineTransform {
    switch part {
    case .body: return .identity
    case .tail:
      let angle = 0.14 * sin(2 * .pi * (phase - 0.09))
      return CGAffineTransform(translationX: 111, y: 412)
        .rotated(by: angle).translatedBy(x: -111, y: -412)
    case .bf: return leg(205, 582, jointY: 476, center: 156, inset: -9, far: true, opposite: false)
    case .ff: return leg(381, 594, jointY: 480, center: 330, inset: -26, far: true, opposite: true)
    case .bn: return leg(132, 597, jointY: 453, center: 153, inset: 0, far: false, opposite: true)
    case .fn: return leg(311, 604, jointY: 469, center: 327, inset: 0, far: false, opposite: false)
    }
  }

  private func leg(
    _ x: Double, _ y: Double, jointY: Double, center: Double, inset: Double,
    far: Bool, opposite: Bool
  ) -> CGAffineTransform {
    let p = (phase + (opposite ? 0.5 : 0)).truncatingRemainder(dividingBy: 1)
    // Stance retreats exactly one pixel per pixel of travel. The swing
    // starts and ends at that same velocity, with zero vertical velocity.
    let u = max(0, 2 * p - 1)
    let arc = sin(.pi * u)
    let reach = Self.stride * (0.25 - p + u - sin(2 * .pi * u) / (2 * .pi))
    let lift = 30 * arc * arc
    let pitch = 0.18 * sin(2 * .pi * u) * arc
    let dx = center + reach - x - inset
    let dy = (far ? 593.0 : 604.0) - y - lift + bob / scale
    // The still shows the far legs ahead of their sockets. Recenter
    // their roots under the coat so the pairs can pass in either order.
    // Pin the cap under the coat, aim the leg at its sole target and
    // keep the sole level throughout contact, including during body bob.
    let length = y - jointY
    return CGAffineTransform(
      a: 1, b: pitch, c: dx / length, d: 1 + dy / length,
      tx: inset - jointY * dx / length, ty: -jointY * dy / length - pitch * x)
  }
}
