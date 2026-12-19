import Foundation

func clipboardHistoryTests() {
    let directory = "/data/clipboard-history/"

    suite("Clipboard history: newest first, duplicates move up, limits per kind") {
        let history = ClipboardHistory(directory: directory)
        history.insert(kind: .text, time: 1, text: "one")
        history.insert(kind: .text, time: 2, text: "two")
        let again = history.insert(kind: .text, time: 3, text: "one")
        expect(history.entries.map(\.text) == ["one", "two"] && again.replaced.count == 1 && again.entry.id == 3)
        for index in 1...12 { history.insert(kind: .text, time: 4, text: "item\(index)") }
        let removed = history.prune(now: 4, minutes: 0, limit: 10)
        expect(history.entries.count == 10 && history.entries[0].text == "item12" && removed.count == 4)
        for index in 1...12 { history.insert(kind: .image, time: 5, fingerprint: "png:\(index)", source: "capture") }
        _ = history.prune(now: 5, minutes: 0, limit: 10)
        expect(history.entries.filter { $0.kind == .image }.count == 10 && history.entries.filter { $0.kind == .text }.count == 10)
        expect(history.entries[0].source == "capture")
        history.insert(kind: .image, time: 6, fingerprint: "png:12")
        expect(history.entries.filter { $0.fingerprint == "png:12" }.count == 1 && history.entries[0].source == nil)
    }
    suite("Clipboard history: retention cutoff is inclusive and zero keeps forever") {
        let history = ClipboardHistory(directory: directory)
        history.insert(kind: .text, time: 0, text: "old")
        expect(history.prune(now: 172_800, minutes: 0, limit: 10).isEmpty && history.entries.count == 1)
        history.insert(kind: .text, time: 100, text: "one-day")
        expect(history.nextExpiry(minutes: 1440) == 86_400)
        _ = history.prune(now: 100 + 86_399, minutes: 1440, limit: 10)
        expect(history.entries.map(\.text) == ["one-day"])
        _ = history.prune(now: 100 + 86_400, minutes: 1440, limit: 10)
        expect(history.entries.isEmpty && history.nextExpiry(minutes: 1440) == nil)
    }
    suite("Clipboard history: managed paths only") {
        let history = ClipboardHistory(directory: directory)
        expect(history.isManaged(directory + "clip_1700000000000_3.png") && history.isManaged(directory + "clip_1_2.preview.png"))
        for path in [directory + "../clip_1_2.png", directory + "clip_a_2.png", "/elsewhere/clip_1_2.png", directory + "clip_1_2.jpg"] {
            expect(!history.isManaged(path), path)
        }
        let entry = ClipEntry(id: 7, kind: .image, time: 1.5)
        expect(history.imagePath(for: entry) == directory + "clip_1500_7.png")
        expect(ClipboardHistory.previewPath(for: directory + "clip_1500_7.png") == directory + "clip_1500_7.preview.png")
    }
    suite("Clipboard history: records round trip and load validation") {
        let history = ClipboardHistory(directory: directory)
        history.insert(kind: .text, time: 10, text: "hello")
        var image = history.insert(kind: .image, time: 11, fingerprint: "png:a", width: 40, height: 30, bytes: 1234, source: "capture").entry
        image.path = directory + "clip_11000_2.png"
        image.previewPath = directory + "clip_11000_2.preview.png"
        history.update(image)
        let files: [String: FileInfo] = [image.path!: FileInfo(isFile: true, size: 5000), image.previewPath!: FileInfo(isFile: true, size: 100)]
        let restored = ClipboardHistory(directory: directory)
        let rewrite = restored.load(history.records, now: 20, minutes: 30, fileInfo: { files[$0] }, hasImage: { _ in false })
        expect(!rewrite && restored.entries == history.entries && restored.records == history.records)
        restored.insert(kind: .text, time: 21, text: "next")
        expect(restored.entries[0].id == 3)

        let records: Value = [
            ["id": 1, "kind": "text", "time": 5, "text": "ok"],
            ["id": 1.5, "kind": "text", "time": 5, "text": "fractional id"],
            ["id": 2, "kind": "image", "time": 5, "path": "/elsewhere/clip_1_2.png"],
            ["id": 3, "kind": "image", "time": 5, "path": .string(directory + "clip_5000_3.png"), "width": 10],
            ["id": 4, "kind": "text", "time": 5, "text": .string(String(repeating: "x", count: 65537))],
        ]
        let strict = ClipboardHistory(directory: directory)
        let big = [directory + "clip_5000_3.png": FileInfo(isFile: true, size: 99)]
        _ = strict.load(records, now: 6, minutes: 30, fileInfo: { big[$0] }, hasImage: { _ in true })
        expect(strict.entries.map(\.id) == [1, 3] && strict.entries[1].width == nil && strict.entries[1].bytes == 99)

        let expired = ClipboardHistory(directory: directory)
        expect(expired.load([["id": 1, "kind": "image", "time": 0, "path": .string(directory + "clip_0_1.png")]], now: 4000, minutes: 30,
                            fileInfo: { _ in nil }, hasImage: { _ in false }))
        expect(!expired.load([["id": 1, "kind": "image", "time": 0, "path": "/bad"], ["kind": "text"]], now: 4000, minutes: 30,
                             fileInfo: { _ in nil }, hasImage: { _ in false }))
        expect(!expired.load("nonsense", now: 0, minutes: 0, fileInfo: { _ in nil }, hasImage: { _ in false }))
    }
    suite("Clipboard history: menu labels collapse whitespace and fit the width") {
        let narrow: (String) -> Bool = { $0.count <= 41 }
        expect(ClipboardHistory.menuLabel(String(repeating: "测试", count: 30), fits: narrow).count == 41)
        expect(ClipboardHistory.menuLabel("  a\n\n b\tc  ", fits: { _ in true }) == "a b c")
        expect(ClipboardHistory.menuLabel(String(repeating: "y", count: 300), fits: { _ in true }).count == 100)
        expect(ClipboardHistory.menuLabel(String(repeating: "界", count: 500), fits: { _ in true }).count == 100)
        expect(ClipboardHistory.byteLabel(2048) == "2 KB" && ClipboardHistory.byteLabel(3_145_728) == "3.0 MB")
    }
}

func systemReadingsTests() {
    suite("System readings: speeds, CPU deltas and lunar dates") {
        expect(SystemReadings.speed(512) == "512 B/s" && SystemReadings.speed(2048) == "2.0 KB/s" && SystemReadings.speed(3_145_728) == "3.0 MB/s")
        expect(SystemReadings.cpuPercentage(previous: nil, current: CPUTicks(active: 1, total: 2)) == nil)
        expect(SystemReadings.cpuPercentage(previous: CPUTicks(active: 10, total: 100), current: CPUTicks(active: 30, total: 200)) == 20)
        expect(SystemReadings.cpuPercentage(previous: CPUTicks(active: 10, total: 100), current: CPUTicks(active: 10, total: 100)) == nil)
        var parts = DateComponents()
        parts.year = 2024; parts.month = 2; parts.day = 10; parts.hour = 12
        let newYear = Calendar(identifier: .gregorian).date(from: parts)!
        expect(SystemReadings.lunar(newYear) == "甲辰年 正月初一", SystemReadings.lunar(newYear))
    }
    suite("System readings: network rates need two samples on the same interface") {
        var meter = NetworkMeter()
        meter.accept(["en0": InterfaceCounters(rx: 1000, tx: 500)], primary: "en0", now: 10)
        expect(!meter.ready && meter.display(now: 10) == "N/A")
        meter.accept(["en0": InterfaceCounters(rx: 3048, tx: 500)], primary: "en0", now: 12)
        expect(meter.ready && meter.rx == 1024 && meter.tx == 0 && meter.display(now: 13) == "↑ 0 B/s  ↓ 1.0 KB/s")
        expect(meter.display(now: 18) == "N/A")
        meter.accept(["en1": InterfaceCounters(rx: 9000, tx: 9000)], primary: "en1", now: 14)
        expect(!meter.ready && meter.rx == 0)
        meter.accept(["en1": InterfaceCounters(rx: 10, tx: 9000)], primary: "en1", now: 16)
        expect(!meter.ready && meter.rx == 0)
        meter.accept([:], primary: nil, now: 18)
        expect(!meter.ready)
    }
}
