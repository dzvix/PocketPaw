import Foundation

struct Motion {
    var lastTouch = ProcessInfo.processInfo.systemUptime
    var nextWalk = 0.0
    var walk: Walk?
    var nap = false
    var bubble = ""
    var bubbleEnd = 0.0
    var happyEnd = 0.0, curiousEnd = 0.0, nextTilt = 0.0
    var jump = -10.0, rub = -10.0, hearts = -10.0
    var feed = -10.0, ball = -10.0, chicken = -10.0
    var snowball = false
    var left = -10.0, right = -10.0
    var clicks = [Double]()

    mutating func toggleWalk(_ t: Double, state: inout PetState) {
        state.allowDesktopWalk.toggle()
        state.windowWalk = false
        lastTouch = t
        guard state.allowDesktopWalk else {
            stopWalk(t)
            return
        }
        state.working = false
        nap = false
        bubbleEnd = t
        feed = -10
        ball = -10
        chicken = -10
        startWalk()
    }

    private mutating func startWalk() {
        curiousEnd = 0
        happyEnd = 0
        walk = Walk(direction: Bool.random() ? 1 : -1, remaining: .random(in: 180...380))
    }

    mutating func advanceWalk(
        _ t: Double, state: PetState, busy: Bool, frame: CGRect, area: CGRect, dt: Double
    ) -> CGPoint? {
        guard state.allowDesktopWalk, !state.working, !nap, !busy, area.width > frame.width else {
            stopWalk(t)
            return nil
        }
        if walk == nil {
            guard t >= nextWalk, t - lastTouch >= 3 else { return nil }
            startWalk()
        }
        let point = walk!.position(frame: frame, area: area, dt: dt)
        if walk!.remaining <= 0 { stopWalk(t) }
        return point
    }

    mutating func stopWalk(_ t: Double) {
        if walk != nil {
            walk = nil
            jump = t - 0.29
            nextWalk = t + Double.random(in: 6...14)
        }
    }

    mutating func say(_ text: String, _ t: Double, duration: Double = 2) {
        bubble = text
        bubbleEnd = t + duration
    }

    mutating func click(_ t: Double) -> Bool {
        jump = t
        clicks.removeAll { t - $0 > 2.5 }
        clicks.append(t)
        if clicks.count >= 5 {
            clicks.removeAll()
            happyEnd = t + 2
            hearts = t
            say("最喜欢你啦！", t)
            return true
        }
        curiousEnd = t + 1.6
        say(["摸鱼呢？", "喝口水吧～", "赏颗冻干嘛", "在呢，随时待命！"].randomElement()!, t)
        return false
    }

    mutating func frame(_ t: Double, _ state: PetState, dark: Bool) -> Scene {
        var s = Scene(tier: state.size)
        s.time = t
        s.custom = state.custom
        s.weather = state.climate.current
        if let walk {
            s.pose = .walk
            s.walkPhase = walk.phase(for: state.size)
            s.mirrored = walk.direction < 0
            s.lift = s.gait.bob
            return s
        }
        s.wear = state.accessories
        s.work = state.working
        s.night = nap || (dark && s.work)
        if t >= nextTilt {
            if nextTilt > 0 && !nap && !state.allowDesktopWalk && t - lastTouch > 4 { curiousEnd = t + 1.4 }
            nextTilt = t + Double.random(in: 15...34)
        }
        func progress(_ start: Double, _ duration: Double) -> Double {
            let p = (t - start) / duration
            return (0...1).contains(p) ? p : 0
        }
        if t < bubbleEnd {
            s.bubble = bubble
            s.bubbleAlpha = min(1, (bubbleEnd - t) * 3)
        }
        if nap {
            s.pose = .sleep
            return s
        }
        s.chicken = progress(chicken, 1.3)
        s.food = progress(feed, 1.14)
        s.ball = progress(ball, 1.65)
        s.hearts = progress(hearts, 1.6)
        s.snowball = snowball && s.ball > 0
        if snowball { s.snowBurst = progress(ball + 1.55, 0.62) }
        if s.food > 0 || s.ball > 0.85 {
            s.pose = .eat
        } else if s.chicken > 0 {
            s.pose = .curious
        } else if t < happyEnd {
            s.pose = .happy
        } else if t < curiousEnd {
            s.pose = .curious
        }
        if s.ball > 0 && !s.snowball { s.offset = 22 * sin(s.ball * .pi) * sin((s.ball - 0.3) * 4) }
        if s.snowball && !s.work && s.food == 0 && s.ball < 0.75 {
            let reach = min(48, (s.windowSize.width - 540 * s.tier.photoScale) / 2 - 3)
            let p = s.ball / 0.75
            s.pose = .walk
            s.wear = []
            s.offset = reach * (p - 1)
            s.walkPhase = (reach * p / (Gait.stride * s.tier.photoScale)).truncatingRemainder(dividingBy: 1)
            s.lift = s.gait.bob
        } else if s.snowBurst > 0 && !s.work {
            s.lean = sin(26 * s.snowBurst) * 0.05 * (1 - s.snowBurst)
        }
        let j = progress(jump, 0.46)
        s.lift += max(0, sin(j * 4.6)) * 12
        s.squash = 0.085 * sin(24 * (t - rub)) * exp(-5 * (t - rub)) - sin(j * 2 * .pi) * 0.035
        s.left = max(0, 1 - (t - left) / 0.16)
        s.right = max(0, 1 - (t - right) / 0.16)
        s.count = state.taps
        s.chatter = max(0, 1 - (t - max(left, right)) / 1.5)
        return s
    }
}
