import AppKit
import WebKit

final class SettingsWindow: NSObject, NSWindowDelegate, WKScriptMessageHandler {
    private let window: NSWindow
    private let webView: WKWebView
    private let onMessage: (Value) -> Void
    private let onCloseRequest: () -> Void

    init(page: URL, title: String, onMessage: @escaping (Value) -> Void, onCloseRequest: @escaping () -> Void) {
        self.onMessage = onMessage
        self.onCloseRequest = onCloseRequest
        let configuration = WKWebViewConfiguration()
        webView = WKWebView(frame: .zero, configuration: configuration)
        let primary = NSScreen.screens.first?.frame ?? .zero
        window = NSWindow(contentRect: NSRect(x: primary.minX + 180, y: primary.maxY - 160 - 720, width: 980, height: 720),
                          styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        super.init()
        configuration.userContentController.add(self, name: "toolkit")
        #if DEBUG
        configuration.userContentController.addUserScript(WKUserScript(
            source: "window.__errors=[];window.addEventListener('error',e=>window.__errors.push(String(e.message)));",
            injectionTime: .atDocumentStart, forMainFrameOnly: true))
        #endif
        window.title = title
        window.backgroundColor = .windowBackgroundColor
        window.titlebarAppearsTransparent = true
        showBrand(title)
        window.isReleasedWhenClosed = false
        window.contentView = webView
        window.delegate = self
        webView.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
    }

    private func showBrand(_ title: String) {
        guard let close = window.standardWindowButton(.closeButton), let titlebar = close.superview else { return }
        window.titleVisibility = .hidden
        let icon = NSImageView(image: NSApp.applicationIconImage)
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.setAccessibilityLabel("Nivlet")
        let label = NSTextField(labelWithString: title)
        label.font = .boldSystemFont(ofSize: 13)
        label.textColor = .secondaryLabelColor
        let brand = NSStackView(views: [icon, label])
        brand.alignment = .centerY
        brand.spacing = 6
        brand.translatesAutoresizingMaskIntoConstraints = false
        titlebar.addSubview(brand)
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 16),
            icon.heightAnchor.constraint(equalToConstant: 16),
            brand.centerXAnchor.constraint(equalTo: titlebar.centerXAnchor),
            brand.centerYAnchor.constraint(equalTo: close.centerYAnchor)
        ])
    }

    var isVisible: Bool { window.isVisible }

    func show() {
        NSApp.setActivationPolicy(.regular)
        NSApp.unhide(nil)
        window.level = .normal
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func hide() {
        window.orderOut(nil)
        NSApp.setActivationPolicy(.accessory)
    }

    func call(_ function: String, _ arguments: Value...) {
        let list = arguments.map { $0.json() }.joined(separator: ",")
        webView.evaluateJavaScript("\(function)(\(list))")
    }

    func run(_ script: String, completion: ((Any?) -> Void)? = nil) {
        webView.evaluateJavaScript(script) { result, error in completion?(result ?? error.map { "\($0)" }) }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        onCloseRequest()
        return false
    }

    func windowWillClose(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        let body = Value(foundation: message.body)
        if body.fields != nil { onMessage(body) }
    }
}
