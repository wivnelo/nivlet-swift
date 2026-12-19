import AppKit

enum Alert {
    private static var visible: [NSPanel] = []
    private static let padding: CGFloat = 18
    private static let spacing: CGFloat = 8

    static func show(_ message: String, duration: TimeInterval = 2) {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let label = NSTextField(labelWithString: message)
        label.font = .systemFont(ofSize: 27)
        label.textColor = .white
        label.alignment = .center
        label.maximumNumberOfLines = 0
        label.preferredMaxLayoutWidth = screen.visibleFrame.width * 0.6
        let textSize = label.fittingSize
        let size = NSSize(width: textSize.width + padding * 2, height: textSize.height + padding * 2)
        let top = visible.last.map { $0.frame.minY - spacing } ?? screen.frame.midY + size.height / 2
        let panel = NSPanel(contentRect: NSRect(x: screen.frame.midX - size.width / 2, y: top - size.height, width: size.width, height: size.height),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .screenSaver
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .transient]
        let background = NSView(frame: NSRect(origin: .zero, size: size))
        background.wantsLayer = true
        background.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.75).cgColor
        background.layer?.cornerRadius = 27
        label.frame = NSRect(x: padding, y: padding, width: textSize.width, height: textSize.height)
        background.addSubview(label)
        panel.contentView = background
        panel.orderFrontRegardless()
        visible.append(panel)
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) {
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.15
                panel.animator().alphaValue = 0
            }, completionHandler: {
                panel.orderOut(nil)
                visible.removeAll { $0 === panel }
            })
        }
    }
}
