import AppKit

private final class CommandItem: NSMenuItem {
    var run: ((AppDelegate) -> Void)?
}
extension NSMenu {
    @discardableResult
    fileprivate func item(
        _ title: String, checked: Bool = false, enabled: Bool = true,
        run: ((AppDelegate) -> Void)? = nil
    ) -> NSMenuItem {
        autoenablesItems = false
        let i = CommandItem(
            title: title, action: run == nil ? nil : #selector(AppDelegate.performItem(_:)), keyEquivalent: "")
        i.target = NSApp.delegate
        i.run = run
        i.state = checked ? .on : .off
        i.isEnabled = enabled && run != nil
        addItem(i)
        return i
    }
    fileprivate func group(_ title: String, _ menu: NSMenu = NSMenu()) -> NSMenu {
        let i = item(title)
        i.isEnabled = true
        i.submenu = menu
        return menu
    }
    fileprivate func divider() { addItem(.separator()) }
}

extension AppDelegate {
    func pawIcon() -> NSImage {
        let image =
            NSImage(systemSymbolName: "pawprint.fill", accessibilityDescription: "PocketPaw")
            ?? NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
                NSColor.black.setFill()
                for i in 0...3 {
                    NSBezierPath(ovalIn: NSRect(x: i * 4 + 1, y: i == 0 || i == 3 ? 9 : 12, width: 3, height: 5))
                        .fill()
                }
                NSBezierPath(ovalIn: NSRect(x: 4, y: 1, width: 11, height: 9)).fill()
                return true
            }
        image.isTemplate = true
        return image
    }
    func menuNeedsUpdate(_ menu: NSMenu) {
        guard !menuOpen else { return }
        menu.removeAllItems()
        _ = fullMenu(menu)
    }
    func menuWillOpen(_ menu: NSMenu) {
        menuOpen = true
        motion.stopWalk(now)
    }
    func menuDidClose(_ menu: NSMenu) {
        menuOpen = false
        clockItems.removeAll()
    }
    @objc fileprivate func performItem(_ sender: CommandItem) {
        motion.lastTouch = now
        motion.stopWalk(now)
        sender.run?(self)
        refreshScene(at: now)
        persist(state)
    }

    func refreshClocks(_ date: Date) {
        let focus = reminders.remaining(date)
        let home = reminders.homeText(state.homeMinutes, now: date)
        let title = (supervisor.active ? " 监工" : "") + (focus.isEmpty ? "" : " " + focus)
        if status.button?.title != title { status.button?.title = title }
        status.button?.toolTip = home
        for i in clockItems {
            i.title = i.tag == 1 ? home : "计时剩余  " + focus
        }
    }

    func dressMenu() -> NSMenu {
        let m = NSMenu()
        for a in Accessory.allCases {
            m.item(a.rawValue, checked: state.accessories.contains(a)) { $0.state.toggle(a) }
        }
        m.divider()
        m.item("全部摘掉") { $0.state.accessories.removeAll() }
        return m
    }
    func fullMenu(_ m: NSMenu = NSMenu()) -> NSMenu {
        m.item("坐姿监工…") { $0.supervisor.show() }
        if supervisor.stopping {
            m.item("正在关闭相机…")
        } else if supervisor.active {
            m.item("暂停监工并关闭相机") { $0.supervisor.stop(.paused) }
            m.item("重新校准坐姿") { $0.supervisor.show(); $0.supervisor.calibrate() }
        } else if supervisor.previewing {
            m.item("结束预览") { $0.supervisor.stop() }
        } else {
            m.item("预览提醒（不开相机）") { $0.supervisor.preview() }
        }
        m.divider()
        m.item("\(state.custom ? "毛孩子" : "糯米") · Lv.\(state.level)    今日陪敲 \(state.taps) 次")
        m.item("饱饱 \(state.fullness)    开心 \(state.joy)    体力 \(state.energy)")
        let home = m.item("")
        home.tag = 1
        clockItems = [home]
        if reminders.focusEnd != nil { clockItems.append(m.item("")) }
        refreshClocks(Date())
        m.divider()
        m.item("陪我打工（全局拍键盘）", checked: state.working) { $0.act(.work) }
        m.item("桌面底边散步", checked: state.allowDesktopWalk && !state.onWindows) { $0.toggleWalk() }
        m.item("窗口散步", checked: state.onWindows) { $0.toggleWalk(windows: true) }
        let climate = m.group("四季天气")
        for weather in Weather.allCases {
            climate.item(weather.title, checked: weather == state.climate) {
                $0.state.weather = weather
            }
        }
        climate.divider()
        climate.item("省电模式", checked: state.eco) { $0.togglePower() }
        climate.item("全屏时隐藏桌宠和天气", checked: state.avoidFullscreen == true) {
            $0.state.avoidFullscreen = $0.state.avoidFullscreen != true
        }
        m.item(motion.nap ? "叫醒" : "哄睡") { $0.act(.sleep) }
        _ = m.group("装扮", dressMenu())
        let play = m.group("快速互动")
        play.item("🥩 喂冻干") { $0.act(.feed) }
        play.item("❄️ 扔雪球") { $0.act(.snowball) }
        play.item("🎾 扔网球") { $0.act(.ball) }
        play.item("🐤 捏尖叫鸡") { $0.act(.chicken) }
        let schedule = m.group("专注与提醒")
        for (minutes, title) in [(25, "25 分钟专注"), (5, "5 分钟摸鱼"), (1, "1 分钟演示"), (0, "停止计时")] {
            schedule.item(title) {
                $0.reminders.focusEnd = minutes == 0 ? nil : Date().addingTimeInterval(Double(minutes * 60))
                $0.refreshClocks(Date())
            }
        }
        schedule.divider()
        let drink = schedule.group("喝水与起身提醒")
        for n in [0, 30, 45, 60] {
            drink.item(n == 0 ? "关闭" : "\(n) 分钟", checked: state.drinkMinutes == n) {
                $0.state.drinkMinutes = n
                $0.reminders.scheduleDrink(n, now: Date())
            }
        }
        schedule.item("立即试一次喝水提醒") {
            $0.notices.append((Reminders.drink, false))
            $0.motion.bubbleEnd = 0
        }
        let homeTime = schedule.group("下班时间")
        for n in [0, 1050, 1080, 1110, 1140] {
            homeTime.item(
                n == 0 ? "关闭" : String(format: "%02d:%02d", n / 60, n % 60), checked: state.homeMinutes == n
            ) {
                $0.state.homeMinutes = n
                $0.reminders.scheduleHome(n, now: Date())
            }
        }
        schedule.item("低电量与充电提醒", checked: state.battery) { $0.state.battery.toggle() }
        m.divider()
        m.item(importing ? "正在处理照片…" : "换我家毛孩子照片…", enabled: !importing) { $0.photo() }
        m.item("恢复默认边牧「糯米」", enabled: state.custom && !importing) {
            try? $0.stage.setPhoto(nil)
            $0.state.custom = false
            $0.supervisor.refreshPhoto()
        }
        let appearance = m.group("体型与外观")
        for tier in SizeTier.allCases {
            appearance.item(tier.rawValue, checked: state.size == tier) {
                $0.state.size = tier
                $0.panel.resize(for: $0.state)
                $0.state.origin = $0.panel.frame.origin
            }
        }
        appearance.divider()
        appearance.item("始终置顶", checked: state.alwaysOnTop) {
            $0.state.alwaysOnTop.toggle()
            $0.panel.level = $0.state.alwaysOnTop ? .floating : .normal
        }
        appearance.item("复位到右下角") {
            $0.state.origin = nil
            $0.physics = PlatformMotion()
            $0.panel.place(nil)
        }
        let audio = m.group("声音")
        audio.item("静音", checked: state.muted) {
            $0.state.muted.toggle()
            $0.supervisor.muted = $0.state.muted
            if $0.state.muted { $0.sound.stop() }
        }
        audio.item("仅静音打字声", checked: state.muteTyping) { $0.state.muteTyping.toggle() }
        if !hooks.trusted {
            m.item("全局打字监听：需辅助功能授权（点击前往设置）") { $0.hooks.settings() }
        }
        m.divider()
        m.item(panel.isVisible ? "隐藏桌宠" : "显示桌宠") {
            if $0.panel.isVisible {
                $0.environment.hide()
                $0.panel.orderOut(nil)
            } else {
                $0.panel.orderFrontRegardless()
                _ = $0.stage.updatePointer($0.now, forceSync: true)
            }
            $0.syncActivity()
        }
        m.item("退出 PocketPaw") { _ in NSApp.terminate(nil) }
        return m
    }
}
