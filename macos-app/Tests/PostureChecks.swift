import Foundation

@main struct PostureChecks {
    static func main() {
        let good = Reading(width: 0.20, y: 0.55, roll: 2, pitch: 4)
        let close = Reading(width: 0.26, y: 0.55, roll: 1, pitch: 3)
        let low = Reading(width: 0.20, y: 0.43, roll: 0, pitch: -18)
        let tilt = Reading(width: 0.20, y: 0.55, roll: -19, pitch: nil)
        var sensor = Posture()
        var t = 0.0
        func pass(_ frame: Reading?, _ count: Int = 1) {
            for _ in 0..<count {
                t += 0.2
                sensor.accept(frame, at: t, delay: 3, sensitivity: 1)
            }
        }
        pass(good, 7)
        pass(nil)
        pass(good, 6)
        precondition(!sensor.ready)
        pass(close, 6)
        precondition(!sensor.ready)
        pass(good, 13)
        precondition(sensor.ready && sensor.issue == nil)
        pass(low, 14)
        precondition(sensor.issue == .low && !sensor.alert)
        pass(good)
        precondition(sensor.issue == nil && !sensor.alert)
        pass(close, 17)
        precondition(sensor.alert && sensor.issue == .near)
        pass(good)
        precondition(!sensor.alert)
        pass(tilt, 17)
        precondition(sensor.issue == .tilt && sensor.alert)
        pass(nil)
        precondition(!sensor.alert && sensor.ready && sensor.issue == nil)
        pass(low, 13)
        t += 5
        pass(low, 5)
        precondition(!sensor.alert)
        pass(low, 13)
        precondition(sensor.alert && sensor.issue == .low)
        pass(good)
        pass(Reading(width: 0.222, y: 0.54, roll: 7, pitch: nil), 25)
        precondition(sensor.issue == nil)
        pass(Reading(width: 0.20, y: 0.52, roll: 0, pitch: -18), 18)
        let lookingUp = sensor.issue
        pass(good)
        pass(Reading(width: 0.20, y: 0.52, roll: 0, pitch: 25), 18)
        let lookingDown = sensor.issue
        pass(tilt, 2)
        guard lookingUp == nil && lookingDown == .low && sensor.alert && sensor.issue == .tilt else {
            print("FAIL upward=\(String(describing: lookingUp)) downward=\(String(describing: lookingDown)) switched=\(String(describing: sensor.issue))")
            exit(1)
        }
        var today = ShiftStats()
        today.track(15, bad: false)
        today.track(5, bad: true)
        precondition(today.score == 75)
        today.resetIfNeeded(today.day.addingTimeInterval(90000))
        precondition(today.score == nil && today.total == 0)
        print("Calibration, delay, recovery, missing frames, distance, tilt, lowering and daily score passed")
    }
}
