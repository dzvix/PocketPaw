import AppKit

enum Pose: String, CaseIterable {
    case idle, curious, happy, eat, sleep, walk
    var walking: Bool { self == .walk }
}
enum Accessory: String, Codable, CaseIterable {
    case glasses = "暖金圆框眼镜"
    case shades = "酷黑墨镜"
    case hat = "派对帽"
    case scarf = "红领巾"
}
enum SizeTier: String, Codable, CaseIterable {
    case mini = "迷你"
    case compact = "小巧"
    case regular = "标准"
    case large = "大只"
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let value = try container.decode(String.self)
        switch value {
        case "mini": self = .mini
        case "regular": self = .regular
        case "large": self = .large
        default:
            guard let tier = Self(rawValue: value) else {
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unknown size tier")
            }
            self = tier
        }
    }

    var size: CGSize {
        switch self {
        case .mini: return CGSize(width: 236, height: 236)
        case .compact: return CGSize(width: 268, height: 282)
        case .regular: return CGSize(width: 306, height: 336)
        case .large: return CGSize(width: 366, height: 410)
        }
    }

    var photoScale: CGFloat { bodyHeight / 490 }

    var bodyHeight: CGFloat {
        switch self {
        case .mini: return 97
        case .compact: return 132
        case .regular: return 176
        case .large: return 236
        }
    }

    func windowSize(working: Bool) -> CGSize {
        guard working && (size.width < 286 || size.height < 316) else { return size }
        return CGSize(width: max(size.width, 296), height: max(size.height, 332))
    }
}

enum Weather: String, Codable, CaseIterable {
    case off, automatic, blossom, firefly, leaf, snow, rain

    var title: String {
        switch self {
        case .off: return "关闭天气"
        case .automatic: return "跟随季节"
        case .blossom: return "春 · 樱花"
        case .firefly: return "夏 · 萤火虫"
        case .leaf: return "秋 · 落叶"
        case .snow: return "冬 · 飘雪"
        case .rain: return "雨天"
        }
    }

    func resolved(month: Int) -> Weather {
        guard self == .automatic else { return self }
        switch month {
        case 3...5: return .blossom
        case 6...8: return .firefly
        case 9...11: return .leaf
        default: return .snow
        }
    }

    var current: Weather {
        guard self == .automatic else { return self }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return resolved(month: calendar.component(.month, from: Date()))
    }

    func count(width: CGFloat, eco: Bool) -> Int {
        let density: CGFloat
        switch self {
        case .snow, .rain: density = 116
        case .firefly: density = 29
        case .blossom, .leaf: density = 44
        default: return 0
        }
        return min(240, max(6, Int(density * width / 1440))) / (eco ? 2 : 1)
    }
}

struct PetState: Codable {
    private static let key = "pocketpaw_macos_state"
    var size = SizeTier.compact
    var windowSize: CGSize { size.windowSize(working: working) }
    var origin: CGPoint?
    var alwaysOnTop = true
    var allowDesktopWalk = false
    // Optional keys allow the synthesized decoder to load pre-2.3 saves.
    var weather: Weather?
    var windowWalk: Bool?
    var savePower: Bool?
    var avoidFullscreen: Bool?
    var climate: Weather { weather ?? .off }
    var onWindows: Bool { windowWalk == true }
    var eco: Bool { savePower == true }
    var working = false
    var muted = false
    var muteTyping = false
    var custom = false
    var accessories = Set<Accessory>()
    var drinkMinutes = 45
    var homeMinutes = 18 * 60
    var battery = true
    var day = Date()
    var taps = 0
    var fullness = 72, joy = 78, energy = 90, bond = 0
    var level: Int { 1 + bond / 100 }

    mutating func resetDay(_ now: Date) {
        if !Calendar.current.isDate(day, inSameDayAs: now) {
            day = now
            taps = 0
        }
    }

    mutating func toggle(_ item: Accessory) {
        if accessories.remove(item) == nil {
            if item == .glasses { accessories.remove(.shades) }
            if item == .shades { accessories.remove(.glasses) }
            accessories.insert(item)
        }
    }

    static func load() -> PetState {
        guard let data = UserDefaults.standard.data(forKey: key),
            let value = try? JSONDecoder().decode(Self.self, from: data)
        else { return Self() }
        return value
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) { UserDefaults.standard.set(data, forKey: Self.key) }
    }
}

enum Action { case feed, ball, snowball, work, sleep, dress, chicken, tap, click, rub, moved, menu }

struct Scene {
    var tier = SizeTier.compact
    var windowSize: CGSize { tier.windowSize(working: work) }
    var deskTop: CGFloat { windowSize.height - 114 }
    var deskOffset: CGPoint { CGPoint(x: windowSize.width / 2 - 170, y: deskTop - 266) }
    var keys: CGRect { keyboard.offsetBy(dx: deskOffset.x, dy: deskOffset.y) }
    var perchRise: CGFloat = 0
    var bar: CGRect {
        let w = min(270, windowSize.width - 12)
        return CGRect(x: (windowSize.width - w) / 2, y: work ? 6 : windowSize.height - max(50, perchRise), width: w, height: 44)
    }
    var ground: CGFloat { windowSize.height - 8 - max(perchRise, 50 * capsule) }

    var pose = Pose.idle
    var asleep: Bool { pose == .sleep && night }
    var weather = Weather.off
    var snowball = false, parachute = false, airborne = false
    var snowBurst = 0.0, lean = 0.0, snowCover = 1.0
    var walkPhase = 0.0
    var gait: Gait { Gait(phase: walkPhase, scale: tier.photoScale) }
    var wear = Set<Accessory>()
    var work = false, night = false, mirrored = false
    var time = 0.0, lift = 0.0, squash = 0.0, offset = 0.0
    var capsule = 0.0, hearts = 0.0, food = 0.0, ball = 0.0, chicken = 0.0
    var bubble = "", bubbleAlpha = 1.0
    var count = 0, left = 0.0, right = 0.0
    var chatter = 0.0
    var custom = false

    // curious.png leans left. Mirror its eye midpoint (342.5,229.5) into
    // the clockwise accessory pose (357,246), keeping the paws grounded.
    var photoAlignment: CGAffineTransform {
        guard pose == .curious && !custom else { return .identity }
        return CGAffineTransform(translationX: 357, y: 604).scaledBy(x: -0.956, y: 0.956)
            .translatedBy(x: -342.5, y: -604)
    }
    var photoTransform: CGAffineTransform { photoAlignment.concatenating(transform) }

    // One stage transform for sprites, accessories, targets and inverse alpha lookup.
    var transform: CGAffineTransform {
        let breath = pose.walking ? 0 : sin(time * (pose == .sleep ? 1.65 : 2.65)) * 0.009
        let sx = pose.walking ? 1 : min(1.16, max(0.86, 1 - breath * 0.5 + squash))
        let sy = pose.walking ? 1 : min(1.16, max(0.86, 1 + breath - squash))
        // The seated alpha silhouette spans rows 115..<605. In work mode
        // anchor the chest at the tabletop so squash cannot reveal the feet.
        let scale = work ? (deskTop - 52) / 414 : tier.photoScale
        let shift = pose == .sleep || pose.walking || custom ? 0 : 540 * 0.065
        let tailRoom: CGFloat = pose == .curious && !custom ? -35 * scale : 0
        let x = windowSize.width / 2 + offset + (mirrored ? -tailRoom : tailRoom)
        return CGAffineTransform(translationX: x, y: (work ? deskTop : ground) - lift)
            .rotated(by: lean)
            .scaledBy(x: scale * sx * (mirrored ? -1 : 1), y: scale * sy)
            .translatedBy(x: -270 - shift, y: work ? -446 : -605)
    }
    // walk_body ends at column 496. Reserve room for a 16 pt radius
    // beyond the nose and one point of padding at the panel edge.
    private var walkingNoseX: CGFloat { windowSize.width / 2 + (497 - 270) * tier.photoScale }
    var chaseReach: CGFloat {
        min(48, windowSize.width - walkingNoseX - 33)
    }
    var snowballCenter: CGPoint {
        let floor = (work ? deskTop : ground) - 18
        let p = min(1, ball / 0.85)
        // Leave 12 pt of daylight at launch. The last bounce meets the nose.
        let x = walkingNoseX + 16 + 12
        let end = walkingNoseX + chaseReach + 16
        let bounce = abs(sin(p * 2 * .pi)) * (1 - p) * 100
        let meet = max(0, (p - 0.75) * 4)
        return CGPoint(x: x + (end - x) * (1 - pow(1 - p, 2)),
                       y: floor - bounce - (151 * tier.photoScale - 18) * meet * meet)
    }
    var mouth: CGPoint {
        CGPoint(x: custom ? 270 : 344, y: 311).applying(transform)
    }
}

struct Walk {
    var direction: Double
    var remaining: Double
    static let speed = 44.0
    var travelled = 0.0
    var startY: CGFloat?
    var positionX: CGFloat?
    func phase(for tier: SizeTier) -> Double {
        (travelled / (Gait.stride * tier.photoScale)).truncatingRemainder(dividingBy: 1)
    }

    mutating func position(frame: CGRect, area: CGRect, dt: Double) -> CGPoint {
        let y = startY ?? frame.minY
        startY = y
        // Keep fractional movement independent of window server rounding.
        let x = advance(x: positionX ?? frame.minX, bounds: area.minX...(area.maxX - frame.width), dt: dt)
        positionX = x
        let floor = area.minY + 2
        let p = min(1, travelled / (Self.speed * 0.32))
        let ease = p * p * (3 - 2 * p)
        return CGPoint(x: x, y: y * (1 - ease) + floor * ease)
    }

    mutating func advance(x: CGFloat, bounds: ClosedRange<CGFloat>, dt: Double) -> CGFloat {
        let origin = min(bounds.upperBound, max(bounds.lowerBound, x))
        let edge = direction < 0 ? bounds.lowerBound : bounds.upperBound
        let toEdge = abs(edge - origin)
        let distance = min(remaining, dt * Self.speed, toEdge)
        let next = origin + direction * distance
        if distance == toEdge { direction *= -1 }
        remaining -= distance
        travelled += distance
        return next
    }
}
