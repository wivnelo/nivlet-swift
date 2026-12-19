import Foundation

final class TapDetector {
    private static let tapWindow: TimeInterval = 0.4
    private static let pressWindow: TimeInterval = 0.35
    private static let keyCodes: [Modifier: (left: Int, right: Int)] = [.cmd: (55, 54), .alt: (58, 61), .ctrl: (59, 62)]

    private let modifier: Modifier
    private let wantedKeyCode: Int?
    private let clock: () -> TimeInterval
    private let onDoubleTap: () -> Void
    private var down = false
    private var clean = false
    private var downAt: TimeInterval = 0
    private var lastTap: TimeInterval?

    init(modifier: Modifier, side: TapTrigger.Side?, clock: @escaping () -> TimeInterval, onDoubleTap: @escaping () -> Void) {
        self.modifier = modifier
        self.clock = clock
        self.onDoubleTap = onDoubleTap
        wantedKeyCode = side.flatMap { side in Self.keyCodes[modifier].map { side == .left ? $0.left : $0.right } }
    }

    func flagsChanged(_ flags: Set<Modifier>, keyCode: Int?) {
        let now = clock()
        let only = flags == [modifier] && (wantedKeyCode == nil || keyCode == wantedKeyCode)
        if only && !down {
            down = true
            clean = true
            downAt = now
        } else if flags.isEmpty && down {
            down = false
            if clean && now - downAt <= Self.pressWindow {
                if let lastTap, now - lastTap <= Self.tapWindow {
                    self.lastTap = nil
                    onDoubleTap()
                } else {
                    lastTap = now
                }
            } else {
                lastTap = nil
            }
        } else if !only {
            down = !flags.isEmpty && down
            clean = false
            lastTap = nil
        }
    }

    func keyDown() {
        clean = false
        lastTap = nil
    }
}
