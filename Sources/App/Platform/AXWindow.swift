import AppKit
import ApplicationServices

struct AXWindow: Hashable {
    let element: AXUIElement

    static func focused() -> AXWindow? {
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        var window: CFTypeRef?
        guard AXUIElementCopyAttributeValue(AXUIElementCreateApplication(app.processIdentifier), kAXFocusedWindowAttribute as CFString, &window) == .success,
              let window, CFGetTypeID(window) == AXUIElementGetTypeID() else { return nil }
        return AXWindow(element: window as! AXUIElement)
    }

    static func == (lhs: AXWindow, rhs: AXWindow) -> Bool { CFEqual(lhs.element, rhs.element) }
    func hash(into hasher: inout Hasher) { hasher.combine(CFHash(element)) }

    private func attribute(_ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }

    var isStandard: Bool { attribute(kAXSubroleAttribute) as? String == kAXStandardWindowSubrole }
    var isFullScreen: Bool { attribute("AXFullScreen") as? Bool == true }

    var frame: CGRect {
        get {
            var origin = CGPoint.zero, size = CGSize.zero
            if let value = attribute(kAXPositionAttribute) { AXValueGetValue(value as! AXValue, .cgPoint, &origin) }
            if let value = attribute(kAXSizeAttribute) { AXValueGetValue(value as! AXValue, .cgSize, &size) }
            return CGRect(origin: origin, size: size)
        }
        nonmutating set {
            var origin = newValue.origin, size = newValue.size
            guard let position = AXValueCreate(.cgPoint, &origin), let dimensions = AXValueCreate(.cgSize, &size) else { return }
            AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, dimensions)
            AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, position)
            AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, dimensions)
        }
    }

    var screen: DisplayScreen? {
        let frame = self.frame
        return DisplayScreen.all.max { $0.fullFrame.intersection(frame).area < $1.fullFrame.intersection(frame).area }
            .flatMap { $0.fullFrame.intersection(frame).area > 0 ? $0 : DisplayScreen.main }
    }

    func move(to target: DisplayScreen) {
        guard let source = screen else { return }
        let from = source.frame, to = target.frame, current = frame
        let moved = CGRect(x: to.minX + (current.minX - from.minX) / from.width * to.width,
                           y: to.minY + (current.minY - from.minY) / from.height * to.height,
                           width: current.width / from.width * to.width, height: current.height / from.height * to.height)
        frame = WindowLayout.fit(moved, in: to)
    }
}

struct DisplayScreen: Equatable {
    let id: CGDirectDisplayID
    let fullFrame: CGRect
    let frame: CGRect

    init(_ screen: NSScreen) {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
        func flipped(_ rect: CGRect) -> CGRect { CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height) }
        id = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
        fullFrame = flipped(screen.frame)
        frame = flipped(screen.visibleFrame)
    }

    static var all: [DisplayScreen] { NSScreen.screens.map(DisplayScreen.init) }
    static var main: DisplayScreen? { NSScreen.main.map(DisplayScreen.init) }
    static func find(_ id: CGDirectDisplayID) -> DisplayScreen? { all.first { $0.id == id } }

    func neighbor(east: Bool) -> DisplayScreen? {
        let center = CGPoint(x: fullFrame.midX, y: fullFrame.midY)
        return Self.all.filter { $0 != self && (east ? $0.fullFrame.midX > center.x : $0.fullFrame.midX < center.x) }
            .min { hypot($0.fullFrame.midX - center.x, $0.fullFrame.midY - center.y) < hypot($1.fullFrame.midX - center.x, $1.fullFrame.midY - center.y) }
    }
}

private extension CGRect {
    var area: CGFloat { isNull ? 0 : width * height }
}
