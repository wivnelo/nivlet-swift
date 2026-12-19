struct BrowserInfo {
    enum ClearDataAdapter { case safariHistory, chromeShortcut, braveShortcut }

    let id: String
    let name: String
    let clearDataAdapter: ClearDataAdapter?

    static let catalog = [
        BrowserInfo(id: "com.apple.Safari", name: "Safari", clearDataAdapter: .safariHistory),
        BrowserInfo(id: "com.google.Chrome", name: "Chrome", clearDataAdapter: .chromeShortcut),
        BrowserInfo(id: "org.mozilla.firefox", name: "Firefox", clearDataAdapter: nil),
        BrowserInfo(id: "com.microsoft.edgemac", name: "Edge", clearDataAdapter: nil),
        BrowserInfo(id: "com.brave.Browser", name: "Brave", clearDataAdapter: .braveShortcut),
    ]

    static func known(_ id: String?) -> Bool { catalog.contains { $0.id == id } }
    static func named(_ id: String) -> BrowserInfo? { catalog.first { $0.id == id } }
}

struct DomainRule: Equatable {
    var domain: String
    var browser: String
    var subdomains: Bool
}

struct AppBrowserRule: Equatable {
    var bundleID: String
    var name: String
    var browser: String
}

struct BrowserConfig: ModuleConfig {
    var enabled: Bool
    var defaultBrowser: String
    var rules: [DomainRule]
    var appRules: [AppBrowserRule]

    static let defaults = BrowserConfig(enabled: false, defaultBrowser: "com.apple.Safari", rules: [], appRules: [])

    static func parse(_ value: Value) throws -> BrowserConfig {
        guard value.isTable, let enabled = value["enabled"].bool, let defaultBrowser = value["defaultBrowser"].string, BrowserInfo.known(defaultBrowser),
              value["rules"].isTable, value["rules"].elements.count <= 100 else { throw Failure("浏览器设置格式无效") }
        let appRulesValue = value["appRules"].isTruthy ? value["appRules"] : Value.array([])
        guard appRulesValue.isTable, appRulesValue.elements.count <= 100 else { throw Failure("来源应用规则格式无效") }
        var rules: [DomainRule] = []
        var seen = Set<String>()
        for rule in value["rules"].elements {
            guard rule.isTable else { throw Failure("域名规则格式无效") }
            guard let host = BrowserRouting.domain(rule["domain"].string), let browser = rule["browser"].string, BrowserInfo.known(browser),
                  let subdomains = rule["subdomains"].bool, seen.insert(host).inserted else { throw Failure("填写有效且不重复的域名，并选择浏览器") }
            rules.append(DomainRule(domain: host, browser: browser, subdomains: subdomains))
        }
        var appRules: [AppBrowserRule] = []
        seen = []
        for rule in appRulesValue.elements {
            guard rule.isTable, BundleID.isValid(rule["bundleID"]), let bundleID = rule["bundleID"].string, let name = rule["name"].string,
                  name.utf8.count <= 256, let browser = rule["browser"].string, BrowserInfo.known(browser),
                  seen.insert(bundleID.lowercased()).inserted else { throw Failure("来源应用规则无效或重复") }
            appRules.append(AppBrowserRule(bundleID: bundleID, name: name, browser: browser))
        }
        return BrowserConfig(enabled: enabled, defaultBrowser: defaultBrowser, rules: rules, appRules: appRules)
    }

    var value: Value {
        ["enabled": .bool(enabled), "defaultBrowser": .string(defaultBrowser),
         "rules": .array(rules.map { ["domain": .string($0.domain), "browser": .string($0.browser), "subdomains": .bool($0.subdomains)] }),
         "appRules": .array(appRules.map { ["bundleID": .string($0.bundleID), "name": .string($0.name), "browser": .string($0.browser)] })]
    }

    var browsers: [String] { [defaultBrowser] + rules.map(\.browser) + appRules.map(\.browser) }
}

struct RouteDecision: Equatable {
    let browser: String
    let url: String
}

enum BrowserRouting {
    static func labels(_ value: String?) -> String? {
        guard var host = value?.lowercased() else { return nil }
        if host.hasSuffix(".") { host.removeLast() }
        guard !host.isEmpty, host.utf8.count <= 253 else { return nil }
        for label in host.split(separator: ".", omittingEmptySubsequences: false) {
            guard (1...63).contains(label.utf8.count), label.unicodeScalars.allSatisfy(isHostCharacter),
                  label.first != "-", label.last != "-" else { return nil }
        }
        return host
    }

    static func domain(_ value: String?) -> String? {
        guard let host = labels(value), host.contains(".") else { return nil }
        return host
    }

    private static func isHostCharacter(_ scalar: Unicode.Scalar) -> Bool {
        scalar.isASCII && (scalar.properties.isAlphabetic || ("0"..."9").contains(scalar) || scalar == "-")
    }

    private static func isDigits(_ text: Substring) -> Bool {
        !text.isEmpty && text.allSatisfy { ("0"..."9").contains($0) }
    }

    static func ipv4(_ value: Substring) -> Bool {
        let octets = value.split(separator: ".", omittingEmptySubsequences: false)
        return octets.count == 4 && octets.allSatisfy { isDigits($0) && $0.count <= 3 && Int($0)! <= 255 }
    }

    private static func colonParts(_ value: Substring) -> [Substring] {
        value.isEmpty ? [] : value.split(separator: ":", omittingEmptySubsequences: false)
    }

    private static func partsAreValid(_ parts: [Substring], allowIPv4: Bool) -> Bool {
        for (index, part) in parts.enumerated() {
            if part.isEmpty { return false }
            if index == parts.count - 1 && part.contains(".") {
                if !allowIPv4 || !ipv4(part) { return false }
            } else if !(1...4).contains(part.count) || !part.allSatisfy(\.isHexDigit) || !part.allSatisfy(\.isASCII) {
                return false
            }
        }
        return true
    }

    static func ipv6(_ value: String) -> String? {
        guard !value.isEmpty, value.utf8.count <= 80 else { return nil }
        var address = Substring(value)
        if let percent = value.firstIndex(of: "%") {
            let zone = value[value.index(after: percent)...]
            guard percent != value.startIndex, !zone.isEmpty,
                  zone.unicodeScalars.allSatisfy({ $0.isASCII && ($0.properties.isAlphabetic || ("0"..."9").contains($0) || ".-~_".unicodeScalars.contains($0)) })
            else { return nil }
            address = value[..<percent]
        }
        guard !address.contains(":::"), address.components(separatedBy: "::").count <= 2 else { return nil }
        if let gap = address.range(of: "::") {
            let left = colonParts(address[..<gap.lowerBound]), right = colonParts(address[gap.upperBound...])
            guard partsAreValid(left, allowIPv4: false), partsAreValid(right, allowIPv4: true) else { return nil }
            let count = left.count + right.count + (right.last?.contains(".") == true ? 1 : 0)
            return count < 8 ? address.lowercased() : nil
        }
        let parts = colonParts(address)
        let mapped = parts.last?.contains(".") == true
        guard parts.count == (mapped ? 7 : 8), partsAreValid(parts, allowIPv4: true) else { return nil }
        return address.lowercased()
    }

    private static func splitScheme(_ url: String) -> (scheme: Substring, authority: Substring)? {
        guard let separator = url.range(of: "://") else { return nil }
        let scheme = url[..<separator.lowerBound]
        guard !scheme.isEmpty, scheme.unicodeScalars.allSatisfy({ $0.isASCII && $0.properties.isAlphabetic }) else { return nil }
        let authority = url[separator.upperBound...].prefix { $0 != "/" && $0 != "?" && $0 != "#" }
        return authority.isEmpty ? nil : (scheme, authority)
    }

    private static func hasSpaceOrControl(_ url: String) -> Bool {
        url.utf8.contains { $0 <= 0x20 || $0 == 0x7F }
    }

    static func host(of url: String) throws -> String {
        guard url.utf8.count <= 16384, !hasSpaceOrControl(url) else { throw Failure("请输入有效的 HTTP / HTTPS 链接") }
        guard let (scheme, authority) = splitScheme(url), ["http", "https"].contains(scheme.lowercased()), !authority.contains("@") else {
            throw Failure("仅支持不含登录信息的 HTTP / HTTPS 链接")
        }
        var host: String?
        var port: Substring?
        if authority.hasPrefix("[") {
            if let close = authority.firstIndex(of: "]") {
                let inner = authority[authority.index(after: authority.startIndex)..<close]
                let tail = authority[authority.index(after: close)...]
                if !inner.isEmpty && tail.isEmpty { host = ipv6(String(inner)) }
                else if !inner.isEmpty && tail.hasPrefix(":") && isDigits(tail.dropFirst()) { host = ipv6(String(inner)); port = tail.dropFirst() }
            }
        } else if let colon = authority.firstIndex(of: ":") {
            let name = authority[..<colon], digits = authority[authority.index(after: colon)...]
            if !name.isEmpty && isDigits(digits) { host = labels(String(name)); port = digits }
        } else {
            host = labels(String(authority))
        }
        if let port, Int(port).map({ !(1...65535).contains($0) }) ?? true { throw Failure("端口无效") }
        guard let host else { throw Failure("域名无效；国际化域名请使用 punycode") }
        return host
    }

    static func passthrough(_ url: String) -> Bool {
        guard url.utf8.count <= 1_048_576, !hasSpaceOrControl(url), let (scheme, _) = splitScheme(url) else { return false }
        return ["http", "https"].contains(scheme.lowercased())
    }

    static func resolve(_ url: String, source: String?, config: BrowserConfig, fileState: (String) -> LocalFileState) throws -> RouteDecision {
        if let (scheme, _) = splitSchemeAllowingEmptyAuthority(url), scheme.lowercased() == "file" {
            return RouteDecision(browser: config.defaultBrowser, url: try LocalHTML.normalize(url, fileState: fileState))
        }
        let host: String
        do { host = try self.host(of: url) } catch {
            if passthrough(url) { return RouteDecision(browser: config.defaultBrowser, url: url) }
            throw error
        }
        guard config.enabled else { return RouteDecision(browser: config.defaultBrowser, url: url) }
        if let rule = config.rules.first(where: { host == $0.domain || $0.subdomains && !host.contains(":") && host.hasSuffix("." + $0.domain) }) {
            return RouteDecision(browser: rule.browser, url: url)
        }
        if let source, let rule = config.appRules.first(where: { $0.bundleID.lowercased() == source.lowercased() }) {
            return RouteDecision(browser: rule.browser, url: url)
        }
        return RouteDecision(browser: config.defaultBrowser, url: url)
    }

    private static func splitSchemeAllowingEmptyAuthority(_ url: String) -> (Substring, Substring)? {
        guard let colon = url.firstIndex(of: ":") else { return nil }
        let scheme = url[..<colon]
        guard !scheme.isEmpty, scheme.unicodeScalars.allSatisfy({ $0.isASCII && $0.properties.isAlphabetic }) else { return nil }
        return (scheme, url[colon...])
    }
}
