import Foundation

func moduleConfigTests() {
    suite("Launcher rules: names, duplicates, shortcuts and bundle IDs") {
        func config(_ key: Value, _ id: String = "com.example.probe") -> Value {
            ["enabled": true, "rules": [["bundleID": .string(id), "name": "Probe", "shortcut": ["key": key, "mods": ["cmd", "ctrl"]]]]]
        }
        let parsed = try LauncherConfig.parse(config("k"))
        expect(parsed.rules[0].shortcut == Shortcut(key: "K", mods: [.ctrl, .cmd]) && parsed.conflicts(Shortcut(key: "K", mods: [.ctrl, .cmd])))
        expect(!parsed.conflicts(Shortcut(key: "J", mods: [.ctrl, .cmd])) && !parsed.conflicts(nil))
        expect(try LauncherConfig.parse(config("")).rules[0].shortcut == nil)
        expect(try LauncherConfig.parse(config("K", "st")).rules[0].bundleID == "st")
        expect(try LauncherConfig.parse(["enabled": false, "rules": [["bundleID": "com.a"]]]).rules[0].name == "com.a")
        expectFailure("请选择要启动的应用") { try LauncherConfig.parse(config("K", "not a bundle id")) }
        expectFailure("应用启动设置格式无效") { try LauncherConfig.parse(["enabled": true]) }
        let twoApps: Value = ["enabled": true, "rules": [["bundleID": "com.a", "shortcut": ["key": "J", "mods": ["ctrl"]]], ["bundleID": "com.b", "shortcut": ["key": "j", "mods": ["ctrl"]]]]]
        expectFailure("不同应用不能使用相同快捷键") { try LauncherConfig.parse(twoApps) }
        let sameApp: Value = ["enabled": true, "rules": [["bundleID": "com.example.probe"], ["bundleID": "COM.EXAMPLE.PROBE"]]]
        expectFailure("同一应用只能配置一个启动快捷键") { try LauncherConfig.parse(sameApp) }
        expect(try LauncherConfig.parse(parsed.value) == parsed)
    }
    suite("Input rules: availability only when enabled, case-insensitive duplicates") {
        let rule: Value = ["bundleID": "org.test.editor", "sourceID": "source.b", "name": "Editor"]
        expectFailure("输入法不可用，请重新选择：") { try InputConfig.parse(["enabled": true, "rules": [["bundleID": "org.test.editor", "sourceID": "gone"]]], available: ["source.b"]) }
        expect(try InputConfig.parse(["enabled": false, "rules": [["bundleID": "org.test.editor", "sourceID": "gone"]]], available: ["source.b"]).rules.count == 1)
        expectFailure("同一应用只能配置一条输入法规则") { try InputConfig.parse(["enabled": false, "rules": [rule, ["bundleID": "ORG.TEST.EDITOR", "sourceID": "source.a"]]]) }
        expectFailure("请选择应用和输入法") { try InputConfig.parse(["enabled": false, "rules": [["bundleID": "", "sourceID": "source.b"]]]) }
        expectFailure("请选择应用和输入法") { try InputConfig.parse(["enabled": false, "rules": [["bundleID": "st", "sourceID": ""]]]) }
        let parsed = try InputConfig.parse(["enabled": true, "rules": [rule]], available: ["source.b"])
        expect(try InputConfig.parse(parsed.value) == parsed)
    }
    suite("Clipboard settings ranges, flags and exclusions") {
        let base: [String: Value] = ["enabled": true, "limit": 50, "minutes": 30, "excluded": ["com.a", "com.a", "com.b"]]
        func parse(_ extra: [String: Value]) throws -> ClipboardConfig { try ClipboardConfig.parse(.object(base.merging(extra) { $1 })) }
        let parsed = try parse([:])
        expect(parsed.excluded == ["com.a", "com.b"] && parsed.images && !parsed.persistent && parsed.enabled)
        expect(try parse(["paused": true]).enabled == false)
        for (field, bad) in [("limit", Value.number(9)), ("limit", 101), ("limit", 10.5), ("minutes", -1), ("minutes", 1441), ("excluded", "x")] {
            expectFailure("容量须为 10–100 条，保留时间须为 1–1440 分钟或 0（永久）") { try parse([field: bad]) }
        }
        expectFailure("图片和缓存设置格式无效") { try parse(["persistent": 1]) }
        expectFailure("排除应用须填写有效 Bundle ID") { try parse(["excluded": ["bad id"]]) }
        expect(try ClipboardConfig.parse(ClipboardConfig.defaults.value) == ClipboardConfig.defaults)
    }
    suite("System info switches") {
        expect(SystemConfig.defaults["network"] && SystemConfig.defaults["lunar"])
        expectFailure("系统信息开关格式无效") { try SystemConfig.parse(["network": true]) }
        expectFailure("系统信息设置格式无效") { try SystemConfig.parse("x") }
        var fields = SystemConfig.defaults.value.fields!
        fields["cpu"] = false
        fields["mac"] = true
        expect(try SystemConfig.parse(.object(fields))["cpu"] == false)
    }
    suite("Capture settings and bare function keys") {
        let base: [String: Value] = ["enabled": true, "shortcut": ["key": "f1", "mods": []], "saveDirectory": "~/Pictures/Nivlet", "format": "png"]
        func parse(_ extra: [String: Value]) throws -> CaptureConfig { try CaptureConfig.parse(.object(base.merging(extra) { $1 })) }
        let parsed = try parse([:])
        expect(parsed.shortcut == Shortcut(key: "F1", mods: []) && parsed.snapWindows && parsed.loupe)
        expect(try parse(["shortcut": ["key": "F19", "mods": ["shift", "ctrl"]]]).shortcut == Shortcut(key: "F19", mods: [.ctrl, .shift]))
        expectFailure("快捷键支持字母、数字、方向键、Return、= 或 -") { try parse(["shortcut": ["key": "F20", "mods": []]]) }
        expectFailure("至少选择 Control、Option 或 Command") { try parse(["shortcut": ["key": "A", "mods": []]]) }
        expectFailure("未知修饰键") { try parse(["shortcut": ["key": "F2", "mods": ["hyper"]]]) }
        expect(try parse(["shortcut": false]).shortcut == nil && (try parse(["shortcut": false]).value["shortcut"]) == false)
        expectFailure("保存位置无效") { try parse(["saveDirectory": "Pictures"]) }
        expectFailure("截图格式无效") { try parse(["format": "gif"]) }
        expectFailure("截图设置格式无效") { try parse(["loupe": "yes"]) }
        expect(parsed.conflicts(Shortcut(key: "F1", mods: [])) && !CaptureConfig.defaults.conflicts(Shortcut(key: "F1", mods: [])))
        expect(try CaptureConfig.parse(parsed.value) == parsed)
    }
    suite("Translate settings and trigger overlap") {
        let defaults = TranslateConfig.defaults
        expect(!defaults.enabled && defaults.selectionTrigger == "doubleAlt" && defaults.mode == "auto" && defaults.remember && defaults.showSource && !defaults.autoCopy)
        expectFailure("翻译设置格式无效") { try TranslateConfig.parse(["enabled": true, "selectionTrigger": "tripleAlt"]) }
        expectFailure("翻译设置格式无效") { try TranslateConfig.parse(["enabled": true, "mode": "xx"]) }
        expect(try TranslateConfig.parse(["enabled": true, "selectionTrigger": "off"]).selectionTrigger == "off")
        expect(try TranslateConfig.parse(["enabled": true]).screenshotTrigger == "doubleCtrl")
        expectFailure("选词翻译和截图翻译不能使用同一个按键") { try TranslateConfig.parse(["enabled": true, "selectionTrigger": "doubleCtrl", "screenshotTrigger": "doubleCtrl"]) }
        expect(try TranslateConfig.parse(["enabled": true, "selectionTrigger": "off", "screenshotTrigger": "off"]).enabled)
        expect(try TranslateConfig.parse(["enabled": true, "selectionTrigger": "doubleLeftAlt", "screenshotTrigger": "doubleRightAlt"]).enabled)
        expectFailure("选词翻译和截图翻译不能使用同一个按键") { try TranslateConfig.parse(["enabled": true, "selectionTrigger": "doubleAlt", "screenshotTrigger": "doubleRightAlt"]) }
        expectFailure("选词翻译和截图翻译不能使用同一个按键") { try TranslateConfig.parse(["enabled": true, "selectionTrigger": "doubleLeftCmd", "screenshotTrigger": "doubleLeftCmd"]) }
        expect(try TranslateConfig.parse(["enabled": true, "selectionTrigger": "doubleLeftCmd", "screenshotTrigger": "doubleRightCtrl"]).enabled)
    }
    suite("Double-tap detection") {
        var now: TimeInterval = 0, fired = 0
        func detector(_ modifier: Modifier = .alt, side: TapTrigger.Side? = nil) -> TapDetector {
            TapDetector(modifier: modifier, side: side, clock: { now }) { fired += 1 }
        }
        func tap(_ detector: TapDetector, _ modifier: Modifier = .alt, gap: TimeInterval = 0.05, keyCode: Int? = nil) {
            now += gap; detector.flagsChanged([modifier], keyCode: keyCode)
            now += 0.05; detector.flagsChanged([], keyCode: keyCode)
        }
        var d = detector(); tap(d); tap(d, gap: 0.1); expect(fired == 1, "double tap fires")
        fired = 0; d = detector(); tap(d); tap(d, gap: 0.6); expect(fired == 0, "too slow")
        fired = 0; d = detector(); tap(d); d.keyDown(); tap(d, gap: 0.1); expect(fired == 0, "key between taps")
        fired = 0; d = detector(); tap(d); now += 0.05; d.flagsChanged([.alt, .cmd], keyCode: nil); d.flagsChanged([], keyCode: nil); tap(d, gap: 0.1); expect(fired == 0, "shortcut cancels")
        fired = 0; d = detector(); now += 1; d.flagsChanged([.alt], keyCode: nil); now += 0.8; d.flagsChanged([], keyCode: nil); tap(d, gap: 0.1); expect(fired == 0, "hold is not a tap")
        fired = 0; d = detector(); tap(d, .cmd); tap(d, .cmd, gap: 0.1); expect(fired == 0, "other modifiers")
        fired = 0; d = detector(); tap(d); tap(d, gap: 0.1); tap(d, gap: 0.1); expect(fired == 1, "third tap starts over")
        fired = 0; d = detector(side: .left); tap(d, keyCode: 58); tap(d, keyCode: 58); expect(fired == 1, "left option")
        fired = 0; d = detector(side: .left); tap(d, keyCode: 61); tap(d, keyCode: 61); expect(fired == 0, "right option ignored by left trigger")
        fired = 0; d = detector(side: .right); tap(d, keyCode: 61); tap(d, keyCode: 61); expect(fired == 1, "right option")
        fired = 0; d = detector(); tap(d, keyCode: 58); tap(d, keyCode: 61); expect(fired == 1, "either side")
    }
}

func browserTests() {
    let files: [String: LocalFileState] = ["/previews/A.html": .file, "/previews/B.HTM": .file, "/previews/C.xhtml": .file, "/previews/D.XHT": .file, "/previews/中文 空格 #?%25.html": .file,
                                           "/previews/literal%2F.html": .file, "/previews/unreadable.html": .unreadable]
    var checked: [String] = []
    let state: (String) -> LocalFileState = { checked.append($0); return files[$0] ?? .missing }
    var config = try! BrowserConfig.parse(["enabled": true, "defaultBrowser": "com.apple.Safari",
                                           "rules": [["domain": "Example.COM", "browser": "com.google.Chrome", "subdomains": true]]])
    func route(_ url: String, _ source: String? = nil) -> String? {
        (try? BrowserRouting.resolve(url, source: source, config: config, fileState: state))?.browser
    }
    func strict(_ url: String) -> Bool { (try? BrowserRouting.host(of: url)) != nil }
    suite("Domain boundaries and rejected URLs") {
        expect(config.rules[0].domain == "example.com")
        expect(route("https://example.com/a?x=1") == "com.google.Chrome" && route("https://a.example.com:443/x") == "com.google.Chrome")
        expect(route("https://notexample.com") == "com.apple.Safari" && route("https://example.com.evil.test") == "com.apple.Safari")
        for url in ["javascript:alert(1)", "https://user@example.com", "https://example.com:99999", "https://example.com/a b", "https://example.com\n"] {
            expect(!strict(url), url)
        }
        config.rules[0].subdomains = false
        expect(route("https://a.example.com") == "com.apple.Safari")
        config.rules[0].subdomains = true
    }
    suite("Source application rules and validation") {
        config.appRules = [AppBrowserRule(bundleID: "com.apple.mail", name: "Mail", browser: "com.microsoft.edgemac")]
        expect(route("https://other.test", "com.apple.mail") == "com.microsoft.edgemac" && route("https://example.com", "com.apple.mail") == "com.google.Chrome")
        expect(route("https://other.test", "com.other.app") == "com.apple.Safari" && route("https://other.test", "COM.APPLE.MAIL") == "com.microsoft.edgemac")
        let duplicate: Value = ["enabled": false, "defaultBrowser": "com.apple.Safari", "rules": [],
                                "appRules": [["bundleID": "com.example.app", "name": "App", "browser": "com.apple.Safari"], ["bundleID": "COM.EXAMPLE.APP", "name": "App", "browser": "com.apple.Safari"]]]
        expectFailure("来源应用规则无效或重复") { try BrowserConfig.parse(duplicate) }
        let dotless: Value = ["enabled": false, "defaultBrowser": "com.apple.Safari", "rules": [], "appRules": [["bundleID": "st", "name": "FinalShell", "browser": "com.apple.Safari"]]]
        expect(try BrowserConfig.parse(dotless).appRules[0].bundleID == "st")
        expectFailure("浏览器设置格式无效") { try BrowserConfig.parse(["enabled": false, "defaultBrowser": "dev.local.DesktopToolkit", "rules": []]) }
        expect(try BrowserConfig.parse(["enabled": false, "defaultBrowser": "com.apple.Safari", "rules": [], "appRules": false]).appRules.isEmpty)
        expect(try BrowserConfig.parse(config.value) == config)
    }
    suite("Localhost, single-label and IPv6 hosts; malicious URLs rejected") {
        for url in ["http://localhost:3000/", "http://localhost./", "http://wiki/page", "http://wiki:8080/page", "https://[::1]/", "https://[::1]:8443/x",
                    "https://[0:0:0:0:0:0:0:1]/", "https://[2001:db8::1]/", "https://[::ffff:127.0.0.1]/", "http://127.0.0.1:8080/x"] {
            expect(route(url) == "com.apple.Safari", url)
        }
        for url in ["javascript:alert(1)", "https://user@example.com", "https://example.com:99999", "https://example.com/a b", "https://example.com\n",
                    "https://user@[::1]/", "https://[::1]:99999/", "https://[gggg::1]/", "https://[::1::2]/", "https://[:::1]/", "http://[::1",
                    "http://-bad/", "http://./", "http://localhost:0/", "https://[::ffff:999.1.1.1]/"] {
            expect(!strict(url), url)
        }
        let saved = config
        config = try BrowserConfig.parse(["enabled": true, "defaultBrowser": "com.apple.Safari", "rules": [["domain": "127.0.0.1", "browser": "com.google.Chrome", "subdomains": true]]])
        expect(route("http://127.0.0.1:8080/x") == "com.google.Chrome" && route("https://[::ffff:127.0.0.1]/") == "com.apple.Safari" && route("http://localhost:3000/") == "com.apple.Safari")
        config = saved
    }
    suite("Unparseable HTTP(S) links pass through; other schemes stay rejected") {
        for url in ["https://user@example.com/x", "https://user:pass@example.com/", "https://example.com:99999/", "http://localhost:0/", "https://例子.测试/a",
                    "https://[gggg::1]/", "https://example.com/" + String(repeating: "a", count: 20000)] {
            expect(!strict(url) && route(url, "com.apple.mail") == "com.apple.Safari", url)
        }
        for url in ["javascript:alert(1)", "ftp://example.com/x", "file:///x", "https://example.com/a b", "https://example.com\n", "https:///x", "https://",
                    "example.com", "https://example.com/" + String(repeating: "a", count: 1_048_576)] {
            expect(route(url) == nil, String(url.prefix(60)))
        }
    }
    suite("Local HTML normalization") {
        let valid = [("file:///previews/A.html", "file:///previews/A.html"), ("FILE://LOCALHOST/previews/B.HTM", "file:///previews/B.HTM"),
                     ("file:///previews/C.xhtml", "file:///previews/C.xhtml"), ("file:///previews/D.XHT", "file:///previews/D.XHT"),
                     ("file:///previews/中文 空格 %23%3f%2525.html", "file:///previews/%E4%B8%AD%E6%96%87%20%E7%A9%BA%E6%A0%BC%20%23%3F%2525.html"),
                     ("file:///previews/literal%252F.html", "file:///previews/literal%252F.html"),
                     ("file:///previews/A.html?mode=preview&value=a%26b%3Dc#中文 章节", "file:///previews/A.html?mode=preview&value=a%26b%3Dc#%E4%B8%AD%E6%96%87%20%E7%AB%A0%E8%8A%82"),
                     ("file:///previews/A.html#chapter?part=1", "file:///previews/A.html#chapter?part=1"), ("file:///previews/A.html?#", "file:///previews/A.html?#")]
        for (input, output) in valid {
            expect((try? LocalHTML.normalize(input, fileState: state)) == output, input)
            expect((try? BrowserRouting.resolve(input, source: "com.apple.mail", config: config, fileState: state)) == RouteDecision(browser: "com.apple.Safari", url: output), input)
        }
        let invalid = ["file://remote.example/previews/A.html", "file://user@localhost/previews/A.html", "file://localhost:80/previews/A.html", "file://127.0.0.1/previews/A.html",
                       "file://[::1]/previews/A.html", "file://localhost./previews/A.html", "file:/previews/A.html", "file://previews/A.html", "file:previews/A.html",
                       "file:////remote/previews/A.html", "file:///%2Fremote/A.html", "file:///previews/A.txt", "file:///previews/A.html.lua", "file:///previews/A",
                       "file:///previews/missing.html", "file:///previews/unreadable.html", "file:///previews/A.html/", "file:///previews/A%00.html",
                       "file:///previews/A%0a.html", "file:///previews/A\n.html", "file:///previews/A%7f.html", "file:///previews/A%FF.html", "file:///previews/A%.html",
                       "file:///previews/A%0.html", "file:///previews/A%GG.html", "file:///previews/A.html?bad=%", "file:///previews/A.html#bad=%0D",
                       "file:///previews/A.html?bad=%00", "file:///previews/A.html#bad=%FF", "file:///previews/" + String(repeating: "a", count: 16384) + ".html"]
        for url in invalid { expect((try? LocalHTML.normalize(url, fileState: state)) == nil, String(url.prefix(60))) }
        expectFailure("本地文件仅支持 .html、.htm、.xhtml 和 .xht") { try LocalHTML.normalize("file:///previews/A.txt", fileState: state) }
        expectFailure("无法读取本地 HTML 文件") { try LocalHTML.normalize("file:///previews/unreadable.html", fileState: state) }
        for url in ["file:///previews/./A.html", "file:///previews/sub/../A.html", "file:///previews/%2e/A.html", "file:///previews/sub/%2E%2e/A.html", "file:///previews/%2E%2E/A.html"] {
            let before = checked.count
            expect((try? LocalHTML.normalize(url, fileState: state)) == nil && checked.count == before, url)
        }
    }
}
