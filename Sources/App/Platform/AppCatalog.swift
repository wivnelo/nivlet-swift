import AppKit

final class AppCatalog {
    private var icons: [String: (installed: Bool, url: String?)] = [:]

    static func path(for bundleID: String) -> String? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)?.path
    }

    static func isInstalled(_ bundleID: String) -> Bool {
        var directory: ObjCBool = false
        guard let path = path(for: bundleID) else { return false }
        return FileManager.default.fileExists(atPath: path, isDirectory: &directory) && directory.boolValue
    }

    static func name(for bundleID: String, fallback: String? = nil, path knownPath: String? = nil) -> String {
        guard let path = knownPath ?? path(for: bundleID) else { return fallback ?? bundleID }
        let display = FileManager.default.displayName(atPath: path)
        if !display.isEmpty { return display.hasSuffix(".app") ? String(display.dropLast(4)) : display }
        let info = Bundle(path: path)?.infoDictionary
        return info?["CFBundleDisplayName"] as? String ?? info?["CFBundleName"] as? String ?? fallback ?? bundleID
    }

    func icon(for bundleID: String, refresh: Bool = false) -> String? {
        let installed = Self.isInstalled(bundleID)
        if !refresh, let cached = icons[bundleID], cached.installed == installed { return cached.url }
        let url = installed ? Self.path(for: bundleID).flatMap { Self.dataURL(NSWorkspace.shared.icon(forFile: $0), side: 24) } : nil
        icons[bundleID] = (installed, url)
        return url
    }

    static func dataURL(_ image: NSImage, side: CGFloat) -> String? {
        let scale: CGFloat = 2
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(side * scale), pixelsHigh: Int(side * scale), bitsPerSample: 8,
                                            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        bitmap.size = NSSize(width: side, height: side)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        image.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        NSGraphicsContext.restoreGraphicsState()
        return bitmap.representation(using: .png, properties: [:]).map { "data:image/png;base64," + $0.base64EncodedString() }
    }

    static func withNames(_ config: Value) -> Value {
        guard case .object(var fields) = config else { return config }
        for key in ["rules", "appRules"] {
            guard case .array(let rules) = fields[key] ?? .null else { continue }
            fields[key] = .array(rules.map { rule in
                guard case .object(var copy) = rule, let id = copy["bundleID"]?.string else { return rule }
                copy["name"] = .string(name(for: id, fallback: copy["name"]?.string))
                return .object(copy)
            })
        }
        return .object(fields)
    }
}
