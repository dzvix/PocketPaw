import AppKit

final class PetPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init(_ state: PetState) {
        super.init(
            contentRect: CGRect(origin: .zero, size: state.windowSize),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isMovable = false
        ignoresMouseEvents = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        level = state.alwaysOnTop ? .floating : .normal
        place(state.origin)
    }

    func resize(for state: PetState) {
        let size = state.windowSize
        guard frame.size != size else { return }
        let origin = CGPoint(x: frame.midX - size.width / 2, y: frame.minY)
        setContentSize(size)
        place(origin)
    }

    func place(_ origin: CGPoint?) {
        let proposed = CGRect(origin: origin ?? .zero, size: frame.size)
        let target =
            origin == nil
            ? NSScreen.main
            : NSScreen.screens.max {
                $0.visibleFrame.overlap(proposed) < $1.visibleFrame.overlap(proposed)
            }
        guard let r = target?.visibleFrame else { return }
        let p = origin ?? CGPoint(x: r.maxX - frame.width - 24, y: r.minY + 10)
        setFrameOrigin(
            CGPoint(
                x: max(r.minX, min(p.x, r.maxX - frame.width)),
                y: max(r.minY, min(p.y, r.maxY - frame.height))))
    }
}

extension CGRect {
    fileprivate func overlap(_ other: CGRect) -> CGFloat {
        let part = intersection(other)
        return part.width * part.height
    }
}
