#if DEBUG
import AppKit

func runClipboardMenuTest(directory: URL) -> Never {
    let suite = "dev.local.DesktopToolkit.menu-test"
    let defaults = UserDefaults(suiteName: suite)!
    let clipboard = Clipboard(store: Store(defaults: defaults), directory: directory)
    let now = Date().timeIntervalSince1970
    clipboard.history.insert(kind: .text, time: now, text: "sample")
    var entry = clipboard.history.insert(kind: .image, time: now).entry
    let path = clipboard.history.imagePath(for: entry)
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 40, pixelsHigh: 20, bitsPerSample: 8, samplesPerPixel: 4,
                                  hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    try! bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
    entry.path = path
    clipboard.history.update(entry)
    let menu = NSMenu()
    clipboard.menuNeedsUpdate(menu)
    let items = menu.items.flatMap { [$0] + ($0.submenu?.items ?? []) }.filter { $0.image != nil }
    let hidden = items.filter { item in
        item.responds(to: Selector((NSMenuItem.imageVisibilityKey))) && item.value(forKey: NSMenuItem.imageVisibilityKey) as? Int != 1
    }
    defaults.removePersistentDomain(forName: suite)
    print("images \(items.count) hidden \(hidden.count)")
    exit(0)
}
#endif
