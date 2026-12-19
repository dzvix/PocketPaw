import AppKit
import ApplicationServices
import IOKit.ps

struct PowerReading {
    let plugged: Bool
    let percent: Int

    static func read() -> PowerReading? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
            let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { return nil }
        for source in list {
            guard let d = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                let current = d[kIOPSCurrentCapacityKey] as? Int,
                let maximum = d[kIOPSMaxCapacityKey] as? Int, maximum > 0
            else { continue }
            let ac = d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
            return PowerReading(plugged: ac, percent: current * 100 / maximum)
        }
        return nil
    }
}

struct Reminders {
    var focusEnd: Date?
    private var drinkDue: Date?
    private var homeDue: Date?
    private var lastPower: PowerReading?
    private var low = false
    private var nextPower = Date.distantPast
    static let drink = "💧 敲半天啦，喝口温水伸个懒腰！"

    mutating func scheduleDrink(_ minutes: Int, now: Date) {
        drinkDue = minutes > 0 ? now.addingTimeInterval(Double(minutes * 60)) : nil
    }
    mutating func scheduleHome(_ minutes: Int, now: Date) {
        homeDue =
            minutes > 0
            ? Calendar.current.nextDate(
                after: now,
                matching: DateComponents(hour: minutes / 60, minute: minutes % 60, second: 0),
                matchingPolicy: .nextTime) : nil
    }
    func homeText(_ minutes: Int, now: Date) -> String {
        guard minutes > 0 else { return "下班提醒已关闭" }
        let parts = Calendar.current.dateComponents([.hour, .minute], from: now)
        let diff = minutes - (parts.hour ?? 0) * 60 - (parts.minute ?? 0)
        return diff > 0 ? "距下班 \(diff/60)小时\(diff%60)分" : "已过下班时间，快回家！"
    }
    func remaining(_ now: Date) -> String {
        guard let end = focusEnd else { return "" }
        let s = max(0, Int(ceil(end.timeIntervalSince(now))))
        return String(format: "%02d:%02d", s / 60, s % 60)
    }
    mutating func checkPower(_ reading: PowerReading) -> String? {
        defer { lastPower = reading }
        if reading.plugged || reading.percent > 20 { low = false }
        if reading.plugged && lastPower?.plugged == false { return "⚡ 充上电啦，边牧陪你一起回血！" }
        if !reading.plugged && reading.percent <= 20 && !low {
            low = true
            return "⚡ 电量只剩 \(reading.percent)% 啦，快充个电吧！"
        }
        return nil
    }
    mutating func poll(_ now: Date, state: PetState, notify: (String, Bool) -> Void) {
        if let end = focusEnd, end <= now {
            focusEnd = nil
            notify("⏰ 时间到，完成啦！", true)
        }
        if let due = homeDue, due <= now {
            scheduleHome(state.homeMinutes, now: now)
            notify("下班啦！快收工回家～", true)
        }
        if let due = drinkDue, due <= now {
            scheduleDrink(state.drinkMinutes, now: now)
            notify(Self.drink, false)
        }
        if state.battery && now >= nextPower {
            nextPower = now.addingTimeInterval(30)
            if let reading = PowerReading.read(), let text = checkPower(reading) { notify(text, false) }
        }
    }
}

final class SystemHooks {
    private var local: Any?
    private var global: Any?
    var trusted: Bool { AXIsProcessTrusted() }
    func settings() {
        NSWorkspace.shared.open(
            URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }
    func monitor(_ enabled: Bool, beat: @escaping () -> Void) {
        if let local {
            NSEvent.removeMonitor(local)
            self.local = nil
        }
        if let global {
            NSEvent.removeMonitor(global)
            self.global = nil
        }
        guard enabled else { return }
        local = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            beat()
            return event
        }
        if trusted {
            global = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { _ in beat() }
        }
    }
}
