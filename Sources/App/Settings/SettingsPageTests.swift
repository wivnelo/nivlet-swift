#if DEBUG
import AppKit
import WebKit

final class SettingsPageTests: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
    private let page: URL
    private let fixture: Any
    private var files: [URL]
    private var failures = 0
    private var window: NSWindow?
    private var webView: WKWebView?
    private var current: URL?
    private var deadline: Timer?

    init(page: URL, fixture: URL, tests: URL) throws {
        self.page = page
        self.fixture = try JSONSerialization.jsonObject(with: Data(contentsOf: fixture))
        files = try FileManager.default.contentsOfDirectory(at: tests, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasSuffix("_ui.js") }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    func run() {
        guard !files.isEmpty else {
            print("UI groups failed: \(failures)")
            exit(failures == 0 ? 0 : 1)
        }
        current = files.removeFirst()
        let test = current
        deadline = Timer.scheduledTimer(withTimeInterval: 30, repeats: false) { [weak self] _ in
            if self?.current == test { self?.finish("FAIL timed out") }
        }
        let configuration = WKWebViewConfiguration()
        configuration.userContentController.add(self, name: "toolkit")
        configuration.userContentController.addUserScript(WKUserScript(
            source: "window.__errors=[];window.addEventListener('error',e=>window.__errors.push(String(e.message)));",
            injectionTime: .atDocumentStart, forMainFrameOnly: true))
        let view = WKWebView(frame: NSRect(x: 0, y: 0, width: 980, height: 720), configuration: configuration)
        view.navigationDelegate = self
        let host = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 980, height: 720), styleMask: [.borderless], backing: .buffered, defer: false)
        host.contentView = view
        host.alphaValue = 0
        host.ignoresMouseEvents = true
        host.orderFrontRegardless()
        window = host
        webView = view
        view.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {}

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard let current, let code = try? String(contentsOf: current, encoding: .utf8) else { return finish("FAIL unreadable test") }
        let function = code.range(of: #"window\.run\w+(?=\s*=\s*(async\s+)?function)"#, options: .regularExpression).map { String(code[$0].dropFirst(7)) } ?? ""
        let script = """
        window.receive(data);
        window.receiveSystemValues({ok:true,values:{network:'↓ 24 KB/s  ↑ 8 KB/s',cpu:'12% / 8 Core',memory:'6.2 / 16 GB',disk:'128 / 512 GB',ipv4:'192.0.2.10',ipv6:'2001:db8::10',date:'2026-11-01',lunar:'—'}});
        await document.fonts.ready;
        (0,eval)(code);
        const message = await window[name](data);
        if (window.__errors.length) throw new Error(window.__errors.join('\\n'));
        return String(message ?? '');
        """
        webView.callAsyncJavaScript(script, arguments: ["data": fixture, "code": code, "name": function], in: nil, in: .page) { [weak self] result in
            guard self?.current == current else { return }
            switch result {
            case .success: self?.finish("PASS")
            case .failure(let error):
                let detail = (error as NSError).userInfo["WKJavaScriptExceptionMessage"] as? String ?? error.localizedDescription
                self?.finish("FAIL " + detail.split(separator: "\n").first.map(String.init)!)
            }
        }
    }

    private func finish(_ status: String) {
        deadline?.invalidate()
        guard current != nil else { return }
        if status != "PASS" { failures += 1 }
        print(status, current!.lastPathComponent)
        current = nil
        window?.orderOut(nil)
        webView?.configuration.userContentController.removeScriptMessageHandler(forName: "toolkit")
        window = nil
        webView = nil
        DispatchQueue.main.async { self.run() }
    }
}
#endif
