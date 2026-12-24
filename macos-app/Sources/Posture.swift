import Foundation

// Vision coordinates have the origin at the bottom left. Use proportions relative
// to the user's seated baseline, not an absolute camera angle or physical distance.
struct Reading {
    let width, y, roll: Double
    let pitch: Double?
}

enum Issue: String {
    case low = "低头了", tilt = "头歪啦", near = "靠得太近"
    var message: String {
        switch self {
        case .near: return "再往前，就钻进屏幕啦！"
        case .tilt: return "歪头这事，交给我就好。"
        case .low: return "抬抬头，看看我嘛！"
        }
    }
}

struct Posture {
    private var reference: Reading?
    private var samples = [Reading]()
    private var started = 0.0, last = -10.0, since = 0.0
    private(set) var issue: Issue?
    private(set) var progress = 0.0
    private(set) var available = false
    var ready: Bool { reference != nil }
    var alert: Bool { ready && issue != nil && progress >= 1 }
    var calibrating: Bool { !samples.isEmpty && !ready }

    mutating func accept(_ reading: Reading?, at now: Double, delay: Double, sensitivity: Double) {
        if now - last > 0.85 || reading == nil {
            samples.removeAll()
            issue = nil
            progress = 0
        }
        last = now
        available = reading != nil
        guard let r = reading else { return }
        guard let base = reference else {
            if let first = samples.first,
               abs(r.width / first.width - 1) > 0.12 || abs(r.y - first.y) > 0.055 || abs(r.roll - first.roll) > 9 {
                samples.removeAll()
            }
            if samples.isEmpty { started = now }
            samples.append(r)
            progress = min(1, (now - started) / 2, Double(samples.count) / 7)
            if progress >= 1 {
                func median(_ v: [Double]) -> Double { v.sorted()[v.count / 2] }
                let pitches = samples.compactMap(\.pitch)
                reference = Reading(width: median(samples.map(\.width)), y: median(samples.map(\.y)),
                                    roll: median(samples.map(\.roll)), pitch: pitches.isEmpty ? nil : median(pitches))
                samples.removeAll()
                progress = 0
            }
            return
        }
        let drop = (base.y - r.y) / base.width
        let nod = (r.pitch ?? base.pitch ?? 0) - (base.pitch ?? 0)
        // Lower release threshold dampens jitter near a boundary. A missing
        // pitch estimate alone must never trigger a reminder.
        let k = sensitivity * (issue == nil ? 1 : 0.82)
        let next: Issue?
        if drop > 0.36 * k || (base.pitch != nil && nod > 16 * k && drop > 0.10 * k) {
            next = .low
        } else if abs(r.roll - base.roll) > 15 * k {
            next = .tilt
        } else if r.width / base.width > 1 + 0.19 * k {
            next = .near
        } else { next = nil }
        if issue == nil { since = now }
        issue = next
        progress = next == nil ? 0 : min(1, (now - since) / max(0.5, delay))
    }
}

struct ShiftStats: Codable {
    var day = Date()
    private(set) var total = 0.0, away = 0.0
    var warnings = 0
    var score: Int? { total > 0 ? Int((100 * (total - away) / total).rounded()) : nil }
    mutating func resetIfNeeded(_ now: Date) {
        if !Calendar.current.isDate(now, inSameDayAs: day) { self = ShiftStats(day: now) }
    }
    mutating func track(_ seconds: Double, bad: Bool) {
        total += seconds
        if bad { away += seconds }
    }
}
