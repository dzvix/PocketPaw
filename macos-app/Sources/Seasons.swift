import AppKit

struct SnowTrack {
    struct Print {
        let x: CGFloat
        let time: Double
        let left: Bool
    }
    private(set) var prints = [Print]()
    mutating func step(x: CGFloat, at t: Double, spacing: CGFloat) {
        expire(at: t)
        if let last = prints.last, abs(x - last.x) < spacing { return }
        prints.append(Print(x: x, time: t, left: !(prints.last?.left ?? false)))
        if prints.count > 48 { prints.removeFirst() }
    }
    mutating func expire(at t: Double) {
        prints.removeAll { t - $0.time > 9 }
    }
}

// Shared by the animated layers and deterministic QA scenes. Local coordinates
// have a top-left origin, as on PetStageView.
struct WeatherParticle {
    let index: Int
    let weather: Weather
    var variant: Int { index % 3 }
    var side: CGFloat {
        switch weather {
        case .snow: return [5, 8, 13][variant]
        case .rain: return [12, 19, 26][variant]
        case .firefly: return [19, 27, 35][variant]
        default: return [12, 17, 22][variant]
        }
    }

    func sample(_ time: Double, in size: CGSize) -> (position: CGPoint, angle: Double, alpha: Double) {
        let i = Double(index)
        let u = (i * 0.618034 + 0.23).truncatingRemainder(dividingBy: 1)
        let v = (i * 0.381966 + i * i * 0.0741 + 0.36).truncatingRemainder(dividingBy: 1)
        let phase = i * 2.31 + time * (0.6 + 0.12 * Double(variant))
        if weather == .firefly {
            return (CGPoint(x: size.width * u + 36 * sin(phase),
                            y: size.height * (0.25 + v * 0.7) + 24 * cos(phase * 1.7)),
                    0, 0.58 + 0.39 * sin(phase * 2.6))
        }
        let speed = (weather == .rain ? 445.0 : 34.0) * (1 + Double(variant) * 0.45 + u * 0.15)
        let y = (v * size.height + time * speed).truncatingRemainder(dividingBy: size.height + 48) - 24
        let drift = weather == .rain ? -y * 0.17 : 31 * sin(phase) + y * 0.065
        let x = (u * size.width + drift + size.width * 2).truncatingRemainder(dividingBy: size.width)
        return (CGPoint(x: x, y: y), weather == .rain ? 0.17 : phase, 0.55 + 0.20 * Double(variant))
    }
}

extension Canvas {
    func mote(_ weather: Weather, variant: Int) {
        switch weather {
        case .snow:
            oval(0, 0, 9, 9, 0xBADEFF, 0.24)
            if variant == 2 {
                for _ in 0..<6 {
                    line([0, 0, 0, -9], 0xFAFFFF, 1.7)
                    line([-3, -6, 0, -4, 3, -6], 0xFAFFFF, 1.3)
                    c.rotate(by: .pi / 3)
                }
            } else { oval(0, 0, 6, 6, 0xFFFFFF, 0.94) }
        case .firefly:
            let glow = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                  colors: [color(0xF2FF88, 0.85).cgColor, color(0xC8FA54, 0).cgColor] as CFArray,
                                  locations: nil)!
            c.drawRadialGradient(glow, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 10, options: [])
            oval(0, 0, 2.1, 2.1, 0xFDFFB4)
            oval(0, 0, 1.1, 1.1, 0xFFFFFF)
        case .blossom:
            c.move(to: CGPoint(x: 0, y: 9))
            c.addCurve(to: CGPoint(x: -2, y: -9), control1: CGPoint(x: -10, y: 0), control2: CGPoint(x: -7, y: -9))
            c.addLine(to: CGPoint(x: 0, y: -6))
            c.addLine(to: CGPoint(x: 2, y: -9))
            c.addCurve(to: CGPoint(x: 0, y: 9), control1: CGPoint(x: 9, y: -9), control2: CGPoint(x: 8, y: 4))
            stroke(0xEF96AD, 0.8, [0xFFF0F2, 0xFFB6CE, 0xFFD2DF][variant])
            line([0, 7, 1, 1], 0xF88DAB, 1)
        case .leaf:
            line([0, 6, -8, 2, -6, 1, -9, -4, -4, -3, -4, -6, -2, -4, 0, -10,
                  3, -4, 5, -6, 4, -2, 9, -4, 6, 1, 8, 2], 0xAF5029, 0.7,
                 fill: [0xF19B32, 0xDF5936, 0xFFD063][variant])
            line([0, 9, 0, -5], 0xB05B28, 1)
            line([-5, -1, 0, 3, 5, -1], 0xB05B28, 0.7)
        case .rain:
            line([0, -9, 0, 9], 0x96D9FC, 1.3)
            line([0, 5, 0, 9], 0xE6FAFF, 1.4)
        default: break
        }
    }

    func bank(width: CGFloat, depth: CGFloat, track: SnowTrack, time: Double, offset: CGFloat = 0) {
        // Bottom is y=20. A low blue rim keeps the bank legible on white windows.
        for (dy, fill) in [(1.8, 0xB6D5F1), (0.0, 0xF3FBFF)] {
            c.move(to: CGPoint(x: 0, y: 20))
            for x in stride(from: CGFloat(0), to: width, by: 3) {
                let wave = sin(x / 19) + 0.7 * sin(x / 8) + 0.5 * sin(x / 34)
                let h = min(depth + wave * min(1, depth / 8), x + 2, width - x + 2)
                c.addLine(to: CGPoint(x: x, y: min(20, 20 - h + dy)))
            }
            c.addLine(to: CGPoint(x: width, y: 20))
            c.setFillColor(color(fill, 0.95).cgColor)
            c.fillPath()
        }
        for mark in track.prints {
            layer {
                c.translateBy(x: mark.x + offset, y: 20 - depth * 0.5 + (mark.left ? -1.4 : 1.4))
                c.setAlpha(min(1, max(0, (9 - time + mark.time) / 3)) * min(1, depth / 9))
                c.rotate(by: mark.left ? -0.36 : 0.36)
                oval(0, 1.2, 2.8, 1.8, 0x86ADCB)
                for i in -1...1 { oval(CGFloat(i) * 2.6, i == 0 ? -2.4 : -1.5, 1.05, 1.25, 0x86ADCB) }
            }
        }
    }

    func canopy(_ s: Scene) {
        let w = s.windowSize.width
        let h = s.tier.bodyHeight
        let bottom = s.ground - h - 16
        let span = min(w * 0.39, h * 0.66)
        layer {
            c.translateBy(x: w / 2, y: bottom)
            rotate(sin(s.time * 4) * 3, 0, 0)
            let height = min(span * 0.66, bottom - 6)
            shadow(3, 1)
            for i in 0...5 {
                let x = span * (CGFloat(i) * 0.4 - 1)
                line([x, 0, x * 0.27, h * 0.60], 0xFDF5E4, 1.3)
            }
            for i in 0..<5 {
                let x = span * (CGFloat(i) * 0.4 - 1)
                let x2 = x + span * 0.4
                c.move(to: CGPoint(x: 0, y: -height))
                c.addQuadCurve(to: CGPoint(x: x, y: 0), control: CGPoint(x: x * 0.94, y: -height))
                c.addQuadCurve(to: CGPoint(x: x2, y: 0), control: CGPoint(x: (x + x2) / 2, y: -span * 0.13))
                c.addQuadCurve(to: CGPoint(x: 0, y: -height), control: CGPoint(x: x2 * 0.94, y: -height))
                stroke(0xAD502E, 0.9, i % 2 == 0 ? 0xF27849 : 0xFFF4D9)
            }
        }
    }

    func seasonalDetails(_ s: Scene) {
        guard !s.work, !s.airborne, (!s.pose.walking || s.snowball), s.pose != .sleep else { return }
        if !s.custom && !s.wear.contains(.hat) && s.pose != .curious {
            layer {
                c.concatenate(s.transform)
                if s.weather == .rain {
                    shadow(5, 2)
                    oval(339, 148, 109, 33, 0xCE8025)
                    oval(339, 130, 84, 53, 0xFFBD37)
                    oval(339, 149, 115, 23, 0xFFE276)
                    oval(309, 97, 23, 6, 0xFFE9A7)
                    line([320, 107, 314, 121], 0xFFFAEA, 4)
                } else if s.weather == .snow && s.snowCover > 0 {
                    // Alpha ridge at y=117...124 in the three seated photos.
                    let x: CGFloat = s.pose.walking ? 411 : 342
                    let y: CGFloat = s.pose.walking ? 346 : (s.pose == .eat ? 124 : 125)
                    c.setAlpha(s.snowCover)
                    oval(x, y + 3, 39, 10, 0xC3DDEF)
                    oval(x, y, 38, 10, 0xF3FBFF)
                    oval(x - 9, y - 6, 19, 8, 0xFFFFFF)
                }
            }
        }
        if [.blossom, .leaf, .firefly].contains(s.weather) {
            layer {
                let p = s.time * 1.5
                let x = s.windowSize.width / 2 + sin(p) * s.windowSize.width * 0.34
                c.translateBy(x: x, y: s.ground - s.tier.bodyHeight - 22 + 17 * cos(2 * p))
                c.rotate(by: p)
                if s.weather == .firefly { c.scaleBy(x: 1.8, y: 1.8) }
                mote(s.weather, variant: 1)
            }
        }
    }

    func snowSplash(_ x: CGFloat, _ y: CGFloat, _ progress: Double) {
        guard progress > 0 && progress < 1 else { return }
        for i in 0..<18 {
            let a = CGFloat(i) * 2.4
            let r = CGFloat(35 + i * 3) * progress
            oval(x + cos(a) * r, y + sin(a) * r + 58 * progress * progress,
                 1 + CGFloat(i % 3), 2.1, 0xE2F5FF, 1 - progress)
        }
    }
}
