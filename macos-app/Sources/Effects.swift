import AppKit

extension Canvas {
    func pill(_ text: String, _ x: CGFloat, _ y: CGFloat, maxWidth: CGFloat = 322) {
        let w = min(maxWidth, CGFloat(text.count) * 12 + 20)
        layer {
            shadow(6, 2)
            box(CGRect(x: x - w / 2, y: y - 14, width: w, height: 28), 14, cream, 0.96)
        }
        label(text, x, y, 12, ink, maxWidth: w - 12)
    }

    func effects(_ s: Scene) {
        let width = s.windowSize.width
        let floor = s.work ? s.deskTop : s.ground
        if s.asleep {
            for i in 0...2 {
                let p = (s.time / 3 + Double(i) / 3).truncatingRemainder(dividingBy: 1)
                layer {
                    c.setAlpha(sin(p * .pi))
                    label(i == 0 ? "Z" : "z", width - 76 + 35 * p + sin(7 * p) * 6, floor - s.tier.bodyHeight * 0.4 - 90 * p, 19 + 14 * p, 0xFFCA76)
                }
            }
        }
        if s.hearts > 0 {
            for i in 0..<13 {
                let p = (s.hearts + Double(i) * 0.37).truncatingRemainder(dividingBy: 1)
                let x = i % 2 == 0 ? 30 + Double(i) * 4 : width - 32 - Double(i) * 3
                layer {
                    c.setAlpha(sin(p * .pi) * min(1, (1 - s.hearts) * 4))
                    label(
                        "♥", x + 8 * sin(7 * p), (floor - 32) * (1 - p) + 26 * p, 14 + CGFloat(i % 4) * 5,
                        i % 3 == 0 ? 0xFF9B3B : 0xF06640)
                }
            }
        }
        let m = s.mouth
        if s.food > 0 {
            let p = min(1, s.food / 0.65)
            let x = 28 + (m.x - 28) * p
            let y = floor - 36 + (m.y - floor + 36) * p - 86 * 4 * p * (1 - p)
            if p < 1 {
                layer {
                    rotate(p * 320, x, y)
                    box(CGRect(x: x - 12, y: y - 10, width: 24, height: 21), 5, 0x9E4D25)
                    box(CGRect(x: x - 12, y: y - 13, width: 24, height: 19), 5, 0xE89247)
                    for i in [-6, 0, 6] { oval(x + CGFloat(i), y - 4, 1.6, 2.4, 0xA65226) }
                }
            } else {
                let d = (s.food - 0.65) / 0.35
                for i in -5...5 {
                    oval(
                        m.x + CGFloat(i) * 12 * d, m.y + min(100, floor - m.y - 16) * d * d - Double(i % 3) * 16 * d, 3, 3, 0xEE9744,
                        1 - d)
                }
            }
        }
        if s.ball > 0 && !(s.snowball && s.ball > 0.85 && !s.work && s.food == 0) {
            let t = s.ball
            var x: CGFloat
            var y: CGFloat
            if s.snowball {
                let center = s.snowballCenter
                x = center.x
                y = center.y
            } else if t < 0.6 {
                let p = t / 0.6
                x = 43 + (width - 96) * p
                y = floor - 24 - abs(sin(p * 2 * .pi)) * min(floor - 50, 166 - 95 * p)
            } else {
                let p = (t - 0.6) / 0.4
                x = width - 53 + (m.x - width + 53) * p
                y = floor - 24 + (m.y - floor + 24) * p - 57 * 4 * p * (1 - p)
            }
            layer {
                rotate(720 * t, x, y)
                if s.snowball {
                    shadow(5, 2)
                    oval(x, y, 16, 16, 0x9CC8E8)
                    oval(x - 1, y - 2, 15, 14, 0xE3F5FF)
                    oval(x - 4, y - 5, 10, 9, 0xFFFFFF)
                    for i in 0..<8 {
                        let a = Double(i) * 2.4
                        oval(x + 11 * cos(a), y + 11 * sin(a), 1.6, 1.6, 0xC0E1F8)
                    }
                    return
                }
                oval(x, y, 18, 18, 0x82A520)
                oval(x - 1, y - 2, 16, 16, 0xC1DE3F)
                for sign: CGFloat in [-1, 1] {
                    c.move(to: CGPoint(x: x + sign * 12, y: y - 13))
                    c.addQuadCurve(
                        to: CGPoint(x: x + sign * 12, y: y + 13), control: CGPoint(x: x - sign * 4, y: y))
                    stroke(cream, 2.2)
                }
            }
        }
        let crown = CGPoint(x: 341, y: 123).applying(s.transform)
        snowSplash(crown.x, crown.y, s.snowBurst)
        if s.chicken > 0 {
            layer {
                c.translateBy(x: 54, y: floor - 60)
                rotate(-15, 0, 0)
                let squeeze = sin(s.chicken * .pi)
                c.scaleBy(x: 1 + 0.33 * squeeze, y: 1 - 0.45 * squeeze)
                for x: CGFloat in [-10, 10] { oval(x, 49, 10, 5, caramel) }
                oval(0, 16, 23, 34, 0xFFC632)
                box(CGRect(x: -10, y: -46, width: 20, height: 57), 8, 0xFFCF40)
                for x: CGFloat in [-9, 0, 9] { oval(x, -67, 6, 10, 0xE44930) }
                oval(0, -50, 21, 22, 0xFFD348)
                for x: CGFloat in [-10, 10] {
                    oval(x, -56, 7, 8, cream)
                    oval(x + 1, -56, 3, 4, ink)
                }
                oval(0, -41, 10, 9, caramel)
                oval(0, -41, 6, 5, ink)
                box(CGRect(x: -14, y: -26, width: 28, height: 8), 4, 0xDB3829)
                line([26, -61, 41, -74], caramel, 4)
                line([29, -50, 48, -51], caramel, 4)
                line([26, -40, 39, -28], caramel, 4)
            }
        }
    }
}
