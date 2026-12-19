import AppKit

func color(_ rgb: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(
        srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
        blue: CGFloat(rgb & 255) / 255, alpha: alpha)
}

let cream = 0xFFF8E9
let ink = 0x392B25
let caramel = 0xD96B38
let keyboard = CGRect(x: 32, y: 288, width: 276, height: 78)

struct Canvas {
    let c: CGContext
    func layer(_ draw: () -> Void) {
        c.saveGState()
        draw()
        c.restoreGState()
    }
    func rotate(_ deg: CGFloat, _ x: CGFloat, _ y: CGFloat) {
        c.translateBy(x: x, y: y)
        c.rotate(by: deg * .pi / 180)
        c.translateBy(x: -x, y: -y)
    }
    func shadow(_ blur: CGFloat = 9, _ dy: CGFloat = 3) {
        c.setShadow(offset: CGSize(width: 0, height: -dy), blur: blur, color: color(0x422310, 0.26).cgColor)
    }
    func box(_ r: CGRect, _ radius: CGFloat, _ fill: Int, _ a: CGFloat = 1) {
        color(fill, a).setFill()
        NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius).fill()
    }
    func oval(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ fill: Int, _ a: CGFloat = 1) {
        c.setFillColor(color(fill, a).cgColor)
        c.fillEllipse(in: CGRect(x: x - w, y: y - h, width: w * 2, height: h * 2))
    }
    func gradient(_ r: CGRect, _ a: Int, _ b: Int, diagonal: Bool = false) {
        let g = CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: [color(a).cgColor, color(b).cgColor] as CFArray, locations: nil)!
        c.drawLinearGradient(
            g, start: r.origin,
            end: CGPoint(x: diagonal ? r.maxX : r.minX, y: r.maxY), options: [])
    }
    func label(
        _ text: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ rgb: Int = ink,
        mono: Bool = false, maxWidth: CGFloat = 330
    ) {
        let font =
            mono
            ? NSFont.monospacedSystemFont(ofSize: size, weight: .medium)
            : NSFont.systemFont(ofSize: size, weight: .bold)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color(rgb)]
        let s = text.size(withAttributes: attrs)
        layer {
            c.translateBy(x: x, y: y)
            let k = min(1, maxWidth / max(1, s.width))
            c.scaleBy(x: k, y: k)
            text.draw(at: CGPoint(x: -s.width / 2, y: -s.height / 2), withAttributes: attrs)
        }
    }
    func line(_ coords: [CGFloat], _ rgb: Int, _ width: CGFloat, fill: Int? = nil) {
        c.move(to: CGPoint(x: coords[0], y: coords[1]))
        for i in stride(from: 2, to: coords.count, by: 2) {
            c.addLine(to: CGPoint(x: coords[i], y: coords[i + 1]))
        }
        stroke(rgb, width, fill)
    }
    func stroke(_ rgb: Int, _ width: CGFloat, _ fill: Int? = nil) {
        c.setStrokeColor(color(rgb).cgColor)
        c.setLineWidth(width)
        c.setLineCap(.round)
        c.setLineJoin(.round)
        if let fill {
            c.closePath()
            c.setFillColor(color(fill).cgColor)
            c.drawPath(using: .fillStroke)
        } else {
            c.strokePath()
        }
    }
    func image(_ image: CGImage, in r: CGRect) {
        layer {
            c.translateBy(x: 0, y: r.minY + r.maxY)
            c.scaleBy(x: 1, y: -1)
            c.draw(image, in: r)
        }
    }

    func accessories(_ s: Scene) {
        guard s.pose != .sleep && !s.pose.walking else { return }
        layer {
            if s.pose == .curious && !s.custom {
                c.translateBy(x: 10, y: 2)
                rotate(4, 332, 346)
            }
            if s.wear.contains(.scarf) {
                line([250, 314, 332, 331, 414, 314, 396, 351, 332, 396, 264, 350], 0x9F2C22, 4, fill: 0xD9483B)
                line([252, 315, 332, 336, 412, 315, 398, 339, 332, 357, 264, 339], 0x9F2C22, 3, fill: 0xE35648)
                oval(332, 346, 8, 8, 0xFFCC56)
                oval(330, 343, 3, 2, cream)
            }
            if s.work {
                line([262, 312, 330, 363, 398, 312], 0x526479, 8)
                // Keep the badge legible on the smallest desk, growing up
                // from its lower edge so it always clears the tabletop.
                let badgeScale = max(1, 0.57 / abs(s.transform.d))
                c.translateBy(x: 330, y: 421)
                c.scaleBy(x: badgeScale, y: badgeScale)
                c.translateBy(x: -330, y: -421)
                box(CGRect(x: 322, y: 357, width: 16, height: 10), 3, 0xA8ACAB)
                let card = CGRect(x: 284, y: 367, width: 92, height: 54)
                box(card, 10, cream)
                layer {
                    NSBezierPath(roundedRect: card, xRadius: 10, yRadius: 10).addClip()
                    box(CGRect(x: 284, y: 367, width: 92, height: 17), 0, caramel)
                    box(CGRect(x: 320, y: 372, width: 20, height: 5), 2, cream)
                }
                c.addPath(CGPath(roundedRect: card, cornerWidth: 10, cornerHeight: 10, transform: nil))
                stroke(ink, 3)
                label("实习边牧", 330, 395, 16)
                label("NO.007 · 摸鱼岗", 330, 411, 10, 0x746A62, mono: true, maxWidth: 88)
            }
        }
        layer {
            if s.pose == .curious && !s.custom {
                c.translateBy(x: 19, y: 14)
                rotate(12, 338, 232)
            }
            if s.wear.contains(.shades) {
                line([244, 227, 260, 222, 415, 222, 430, 226], 0xD89A3C, 5)
                for x: CGFloat in [260, 350] {
                    c.move(to: CGPoint(x: x, y: 217))
                    c.addLine(to: CGPoint(x: x + 65, y: 217))
                    c.addQuadCurve(to: CGPoint(x: x + 33, y: 250), control: CGPoint(x: x + 64, y: 250))
                    c.addQuadCurve(to: CGPoint(x: x, y: 217), control: CGPoint(x: x + 2, y: 252))
                    stroke(0xD89A3C, 4, 0x1F1C1A)
                    line([x + 11, 232, x + 20, 223], 0x716962, 3)
                }
            } else if s.wear.contains(.glasses) || s.work {
                let gold = 0xD9943A
                line([248, 227, 266, 230], gold, 5.2)
                line([410, 230, 428, 226], gold, 5.2)
                c.move(to: CGPoint(x: 322, y: 229))
                c.addQuadCurve(to: CGPoint(x: 354, y: 229), control: CGPoint(x: 338, y: 221))
                stroke(gold, 5.2)
                for x: CGFloat in [294, 382] {
                    oval(x, 232, 28, 28, 0xFFFAF0, 0.16)
                    c.addEllipse(in: CGRect(x: x - 28, y: 204, width: 56, height: 56))
                    stroke(gold, 5.2)
                    line([x - 18, 229, x - 9, 218], cream, 3)
                }
            }
            if s.wear.contains(.hat) {
                c.translateBy(x: 338, y: 130)
                rotate(-6, 0, 0)
                line([-42, 8, 0, -82, 42, 8], 0x7D3616, 4, fill: caramel)
                for y: CGFloat in [-42, -17] {
                    let w = (y + 82) * 0.42
                    c.move(to: CGPoint(x: -w, y: y))
                    c.addCurve(
                        to: CGPoint(x: w, y: y), control1: CGPoint(x: -5, y: y + 13),
                        control2: CGPoint(x: 6, y: y - 9))
                    stroke(y == -42 ? cream : 0xBDD98E, 10)
                }
                oval(0, -86, 12, 12, 0xFFD361)
                oval(0, 10, 44, 10, cream)
            }
        }
    }

    func desk(_ s: Scene, paw: CGImage) {
        let r = CGRect(x: -s.deskOffset.x, y: 266, width: s.windowSize.width, height: 114)
        layer {
            NSBezierPath(roundedRect: r, xRadius: 15, yRadius: 15).addClip()
            gradient(r, s.night ? 0x2E2722 : 0xF5CEA1, s.night ? 0x221D19 : 0xC38452)
            for i in 0..<21 {
                let y = 271 + CGFloat(i) * 5
                c.setAlpha(0.1)
                c.move(to: CGPoint(x: r.minX, y: y))
                c.addCurve(
                    to: CGPoint(x: r.maxX, y: y + 2), control1: CGPoint(x: 80, y: y - 9),
                    control2: CGPoint(x: 270, y: y + 8))
                stroke(i % 2 == 0 ? cream : 0x75331D, 1)
            }
            c.setAlpha(1)
            box(CGRect(x: r.minX, y: 266, width: r.width, height: 3), 0, cream, 0.6)
            box(CGRect(x: r.minX, y: 372, width: r.width, height: 8), 0, ink, 0.23)
        }
        layer {
            shadow(7, 4)
            box(keyboard, 13, 0x493C36)
        }
        box(keyboard.insetBy(dx: 2, dy: 2), 11, 0x76645A)
        func key(
            _ title: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ accent: Bool, _ press: Double = 0
        ) {
            var rect = CGRect(x: x, y: y, width: width, height: 30)
            box(rect, 6, accent ? 0xA84B25 : 0xC0A88F)
            rect.size.height -= 4 - 3 * press
            rect.origin.y += 3 * press
            box(rect, 6, press > 0.3 ? 0xFFCE63 : (accent ? caramel : cream))
            label(
                title, x + width / 2, rect.midY, title.count > 2 ? 11 : 13, accent ? cream : ink,
                maxWidth: width - 3)
        }
        for (i, t) in ["Q", "W", "E", "R", "T", "Y", "⌫"].enumerated() {
            key(t, 40 + CGFloat(i) * 38, 295, i == 6 ? 32 : 34, i == 6, i == 1 ? s.left : i == 5 ? s.right : 0)
        }
        key("摸", 40, 329, 34, true)
        key("A", 78, 329, 34, false)
        key("狂敲键盘 · 带薪摸鱼", 116, 329, 134, false)
        key("↵", 254, 329, 46, true)
        for left in [true, false] {
            let p = left ? s.left : s.right
            let x: CGFloat = left ? 95 : 247
            layer {
                c.translateBy(x: x, y: 250 + 12 * p)
                c.scaleBy(x: left ? -1 : 1, y: 1)
                rotate(7 - p * 12, 0, 25)
                shadow(4, 2)
                // Round the cut edge of the isolated foreleg.
                NSBezierPath(roundedRect: CGRect(x: -16, y: 0, width: 32, height: 69), xRadius: 16, yRadius: 16)
                    .addClip()
                image(paw, in: CGRect(x: -41, y: -13, width: 82, height: 88))
            }
            if p > 0 {
                for dir: CGFloat in [-1, 1] {
                    label("✦", x + dir * (32 - 10 * p), 300 + 12 * p, 9 + 7 * p, 0xFFDF76)
                }
            }
        }
    }
}
