import Foundation

struct ClipEntry: Equatable {
    enum Kind: String { case text, image }

    let id: Int
    let kind: Kind
    let time: Double
    var text: String?
    var path: String?
    var previewPath: String?
    var width: Double?
    var height: Double?
    var source: String?
    var fingerprint: String?
    var bytes: Int?

    static func text(id: Int, time: Double, _ text: String) -> ClipEntry {
        ClipEntry(id: id, kind: .text, time: time, text: text)
    }
}

struct FileInfo {
    let isFile: Bool
    let size: Int
}

final class ClipboardHistory {
    static let maximumTextBytes = 65536
    static let maximumImageFileBytes = 10_485_760
    static let maximumImagePixels: Double = 25_000_000

    let directory: String
    private(set) var entries: [ClipEntry] = []
    private(set) var nextID = 0

    init(directory: String) {
        self.directory = directory.hasSuffix("/") ? directory : directory + "/"
    }

    func isManaged(_ path: String?) -> Bool {
        guard let path, path.hasPrefix(directory) else { return false }
        let name = String(path.dropFirst(directory.count))
        return name.range(of: #"^clip_\d+_\d+(\.preview)?\.png$"#, options: .regularExpression) != nil
    }

    func imagePath(for entry: ClipEntry) -> String {
        directory + String(format: "clip_%.0f_%d.png", entry.time * 1000, entry.id)
    }

    static func previewPath(for path: String) -> String {
        String(path.dropLast(4)) + ".preview.png"
    }

    @discardableResult
    func insert(kind: ClipEntry.Kind, time: Double, text: String? = nil, fingerprint: String? = nil, width: Double? = nil, height: Double? = nil,
                bytes: Int? = nil, source: String? = nil) -> (entry: ClipEntry, replaced: [ClipEntry]) {
        let replaced = entries.filter { (text != nil && $0.text == text) || (fingerprint != nil && $0.fingerprint == fingerprint) }
        entries.removeAll { (text != nil && $0.text == text) || (fingerprint != nil && $0.fingerprint == fingerprint) }
        nextID += 1
        let entry = ClipEntry(id: nextID, kind: kind, time: time, text: text, width: width, height: height,
                              source: kind == .image ? source : nil, fingerprint: fingerprint, bytes: bytes)
        entries.insert(entry, at: 0)
        return (entry, replaced)
    }

    func update(_ entry: ClipEntry) {
        if let index = entries.firstIndex(where: { $0.id == entry.id }) { entries[index] = entry }
    }

    func entry(_ id: Int) -> ClipEntry? { entries.first { $0.id == id } }

    func prune(now: Double, minutes: Int, limit: Int) -> [ClipEntry] {
        var removed: [ClipEntry] = []
        if minutes > 0 {
            let cutoff = now - Double(minutes) * 60
            removed += entries.filter { $0.time <= cutoff }
            entries.removeAll { $0.time <= cutoff }
        }
        var images = 0, texts = 0
        entries = entries.filter { entry in
            if entry.kind == .image { images += 1 } else { texts += 1 }
            let keep = entry.kind == .image ? images <= ClipboardConfig.maximumImages : texts <= limit
            if !keep { removed.append(entry) }
            return keep
        }
        return removed
    }

    func removeAll() -> [ClipEntry] {
        defer { entries = [] }
        return entries
    }

    func nextExpiry(minutes: Int) -> Double? {
        guard minutes > 0 else { return nil }
        return entries.map { $0.time + Double(minutes) * 60 }.min()
    }

    var records: Value {
        .array(entries.map { entry in
            guard entry.kind == .image else {
                return ["id": .number(Double(entry.id)), "kind": "text", "time": .number(entry.time), "text": .string(entry.text ?? "")]
            }
            var record: [String: Value] = ["id": .number(Double(entry.id)), "kind": "image", "time": .number(entry.time)]
            record["path"] = entry.path.map(Value.string)
            record["previewPath"] = entry.previewPath.map(Value.string)
            record["width"] = entry.width.map(Value.number)
            record["height"] = entry.height.map(Value.number)
            record["source"] = entry.source.map(Value.string)
            record["fingerprint"] = entry.fingerprint.map(Value.string)
            record["bytes"] = entry.bytes.map { .number(Double($0)) }
            return .object(record)
        })
    }

    func load(_ records: Value, now: Double, minutes: Int, fileInfo: (String) -> FileInfo?, hasImage: (ClipEntry) -> Bool) -> Bool {
        guard case .array(let items) = records else { return false }
        entries = []
        var expiredMissing = false, unresolved = false
        let cutoff = now - Double(minutes) * 60
        for record in items {
            let time = record["time"].number
            let validTime = time.map { $0.isFinite } ?? false
            var item: ClipEntry?
            if validTime, let id = record["id"].number, id > 0, id.rounded() == id {
                if record["kind"] == "text", let text = record["text"].string, text.utf8.count <= Self.maximumTextBytes {
                    item = .text(id: Int(id), time: time!, text)
                }
                if record["kind"] == "image", isManaged(record["path"].string), let path = record["path"].string,
                   let info = fileInfo(path), info.isFile, info.size <= Self.maximumImageFileBytes {
                    let preview = record["previewPath"].string.flatMap { isManaged($0) && fileInfo($0) != nil ? $0 : nil }
                    let width = record["width"].number.flatMap { $0 > 0 ? $0 : nil }
                    let height = width == nil ? nil : record["height"].number.flatMap { $0 > 0 ? $0 : nil }
                    let candidate = ClipEntry(id: Int(id), kind: .image, time: time!, path: path, previewPath: preview,
                                              width: height == nil ? nil : width, height: height,
                                              source: record["source"] == "capture" ? "capture" : nil,
                                              fingerprint: record["fingerprint"].string, bytes: record["bytes"].number.map(Int.init) ?? info.size)
                    item = preview != nil || hasImage(candidate) ? candidate : nil
                }
            }
            if let item {
                nextID = max(nextID, item.id)
                entries.append(item)
            } else if validTime && minutes > 0 && time! <= cutoff {
                expiredMissing = true
            } else {
                unresolved = true
            }
        }
        return expiredMissing && !unresolved
    }

    static func menuLabel(_ text: String, fits: (String) -> Bool) -> String {
        var source = text
        if source.utf8.count > 1200 {
            var bytes = Array(source.utf8.prefix(1200))
            while let last = bytes.last, last & 0xC0 == 0x80 || last >= 0xC0 { bytes.removeLast(); if last >= 0xC0 { break } }
            source = String(decoding: bytes, as: UTF8.self)
        }
        source = source.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        var characters = Array(source.unicodeScalars)
        if characters.count > 100 { characters = Array(characters.prefix(100)) }
        let collapsed = String(String.UnicodeScalarView(characters))
        if fits(collapsed) { return collapsed }
        var low = 1, high = characters.count, best = ""
        while low <= high {
            let middle = (low + high) / 2
            let candidate = String(String.UnicodeScalarView(characters.prefix(middle)))
            if fits(candidate + "…") { best = candidate; low = middle + 1 } else { high = middle - 1 }
        }
        return best + "…"
    }

    static func byteLabel(_ bytes: Int) -> String {
        bytes < 1_048_576 ? String(format: "%.0f KB", Double(bytes) / 1024) : String(format: "%.1f MB", Double(bytes) / 1_048_576)
    }
}
