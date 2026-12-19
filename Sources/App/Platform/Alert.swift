import AppKit

enum Alert {
    struct Style {
        var textSize: CGFloat = 27
        var radius: CGFloat = 27
        var padding: CGFloat = 18
        var fadeIn: TimeInterval = 0.15
        var fadeOut: TimeInterval = 0.15

        static let standard = Style()
        static let launcher = Style(textSize: 18, radius: 10, padding: 14, fadeIn: 0.1)
        static let capture = Style(textSize: 16, radius: 10, padding: 12, fadeIn: 0.1)
    }

    private static var visible: [NSPanel] = []
    private static let spacing: CGFloat = 8

    @discardableResult
    static func show(_ message: String, style: Style = .standard, duration: TimeInterval = 2) -> NSPanel? {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return nil }
        let label = NSTextField(labelWithString: message)
        label.font = .systemFont(ofSize: style.textSize)
        label.textColor = .white
        label.alignment = .center
        label.maximumNumberOfLines = 0
        label.preferredMaxLayoutWidth = screen.visibleFrame.width * 0.6
        let textSize = label.fittingSize
        let size = NSSize(width: textSize.width + style.padding * 2, height: textSize.height + style.padding * 2)
        let top = visible.last.map { $0.frame.minY - spacing } ?? screen.frame.midY + size.height / 2
        let panel = NSPanel(contentRect: NSRect(x: screen.frame.midX - size.width / 2, y: top - size.height, width: size.width, height: size.height),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .screenSaver
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .transient]
        panel.isReleasedWhenClosed = false
        let background = NSView(frame: NSRect(origin: .zero, size: size))
        background.wantsLayer = true
        background.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.75).cgColor
        background.layer?.cornerRadius = style.radius
        label.frame = NSRect(x: style.padding, y: style.padding, width: textSize.width, height: textSize.height)
        background.addSubview(label)
        panel.contentView = background
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        visible.append(panel)
        fade(panel, to: 1, duration: style.fadeIn)
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) { close(panel, fadeOut: style.fadeOut) }
        return panel
    }

    static func close(_ panel: NSPanel, fadeOut: TimeInterval = 0) {
        guard visible.contains(panel) else { return }
        visible.removeAll { $0 === panel }
        fade(panel, to: 0, duration: fadeOut) { panel.orderOut(nil) }
    }

    private static func fade(_ panel: NSPanel, to alpha: CGFloat, duration: TimeInterval, completion: (() -> Void)? = nil) {
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = duration
            panel.animator().alphaValue = alpha
        }, completionHandler: completion)
    }
}

final class Feedback {
    private let style: Alert.Style
    private let duration: TimeInterval
    private var current: NSPanel?

    init(style: Alert.Style, duration: TimeInterval) {
        self.style = style
        self.duration = duration
    }

    func show(_ message: String) {
        if let current { Alert.close(current) }
        current = Alert.show(message, style: style, duration: duration)
    }
}
