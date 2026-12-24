import SwiftUI

final class ReminderOverlay {
    private var glass = [NSPanel]()
    private var card: NSPanel?
    var visible: Bool { card != nil }

    private func panel(_ frame: NSRect) -> NSPanel {
        let p = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.backgroundColor = .clear
        p.isOpaque = false
        p.hasShadow = false
        p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        p.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        return p
    }

    func setFog(_ on: Bool) {
        glass.forEach { $0.orderOut(nil) }
        glass.removeAll()
        guard on, visible else { return }
        for screen in NSScreen.screens {
            let pane = panel(screen.visibleFrame)
            pane.ignoresMouseEvents = true
            let frost = NSVisualEffectView(frame: NSRect(origin: .zero, size: pane.frame.size))
            frost.blendingMode = .behindWindow
            frost.state = .active
            frost.material = .hudWindow
            pane.contentView = frost
            pane.alphaValue = 0
            pane.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 1.25
                pane.animator().alphaValue = 0.86
            }
            glass.append(pane)
        }
    }

    func show(issue: Issue, demo: Bool, photo: NSImage?, fog: Bool, pause: @escaping () -> Void) {
        hide()
        guard let bounds = NSScreen.main?.visibleFrame else { return }
        let rect = NSRect(x: bounds.midX - 172, y: bounds.midY - 193, width: 344, height: 386)
        let p = panel(rect)
        p.level = NSWindow.Level(rawValue: p.level.rawValue + 1)
        p.contentView = NSHostingView(rootView: WarningView(issue: issue, demo: demo, photo: photo, pause: pause))
        card = p
        setFog(fog)
        p.alphaValue = 0
        p.setFrameOrigin(NSPoint(x: rect.minX, y: rect.minY - 32))
        p.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.28
            p.animator().alphaValue = 1
            p.animator().setFrame(rect, display: true)
        }
    }

    func update(issue: Issue) {
        guard let host = card?.contentView as? NSHostingView<WarningView> else { return }
        let old = host.rootView
        host.rootView = WarningView(issue: issue, demo: old.demo, photo: old.photo, pause: old.pause)
    }

    func hide() {
        card?.orderOut(nil)
        card = nil
        setFog(false)
    }
}
