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
        window.isReleasedWhenClosed = false
        window.contentView = webView
        window.delegate = self
        webView.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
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
