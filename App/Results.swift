import AppKit
import UniformTypeIdentifiers

// Keep IconServices and disk reads off the keystroke path. The transferred
// bitmap is immutable and the cache only holds visible or recently used icons.
@MainActor
final class Icons {
    private let cache = NSCache<NSURL, NSImage>()
    private var pending = Set<URL>()
    private let queue = DispatchQueue(label: "dev.igol.BloodLight.icons", qos: .userInitiated)
    var loaded: (() -> Void)?

    init() { cache.countLimit = 128 }

    func image(_ item: Item) -> NSImage? {
        let url = item.url
        if let image = cache.object(forKey: url as NSURL) { return image }
        guard pending.insert(url).inserted else { return nil }
        queue.async { [weak self] in
            let bitmap = autoreleasepool {
                let icon: NSImage
                switch item.kind {
                case .app: icon = NSWorkspace.shared.icon(forFile: url.path)
                case .folder: icon = NSWorkspace.shared.icon(for: .folder)
                case .file: icon = NSWorkspace.shared.icon(for: UTType(filenameExtension: url.pathExtension) ?? .data)
                }
                var rect = NSRect(x: 0, y: 0, width: 64, height: 64)
                return icon.cgImage(forProposedRect: &rect, context: nil, hints: nil)
            }
            DispatchQueue.main.async { [weak self] in
                self?.pending.remove(url)
                if let bitmap {
                    self?.cache.setObject(NSImage(cgImage: bitmap, size: NSSize(width: 32, height: 32)), forKey: url as NSURL)
                    self?.loaded?()
                }
            }
        }
        return nil
    }
}

private final class AccessibleResult: NSAccessibilityElement {
    private let frameForRow: @MainActor @Sendable () -> NSRect
    private let press: @MainActor @Sendable () -> Bool

    init(owner: Results, row: Int, url: URL) {
        frameForRow = { [weak owner] in owner?.screenRect(row) ?? .zero }
        press = { [weak owner] in owner?.activate(row, url: url) ?? false }
        super.init()
    }

    override func accessibilityFrame() -> NSRect { MainActor.assumeIsolated(frameForRow) }
    override func accessibilityPerformPress() -> Bool { MainActor.assumeIsolated(press) }
}

final class Results: FlippedView {
    private var origins: [CGFloat] = []
    private var headings: [Int: String] = [:]
    private var items: [Item] = []
    private var selected = 0
    private var sameQuery = false
    private var accessibleRows = [AccessibleResult]()
    private let icons = Icons()
    var waiting = false
    var choose: (() -> Void)?
    var current: Item? { items.indices.contains(selected) ? items[selected] : nil }

    override init(frame: NSRect) {
        super.init(frame: frame)
        icons.loaded = { [weak self] in self?.needsDisplay = true }
        setAccessibilityElement(true)
        setAccessibilityRole(.list)
        setAccessibilityLabel("Search results")
    }
    required init?(coder: NSCoder) { fatalError() }

    func resetSelection() {
        sameQuery = false
        selected = 0
        scroll(.zero)
    }

    func apply(_ results: [Item], waiting: Bool) {
        let keep = sameQuery ? current : nil
        sameQuery = true
        self.waiting = waiting
        let itemsHadApps = items.first?.kind == .app
        items = results
        // Keep the target under the user's fingers on asynchronous refreshes.
        // On cold launch an arriving app takes priority over provisional files.
        selected = keep.flatMap { old in
            if old.kind != .app && results.first?.kind == .app && !itemsHadApps { return nil }
            return items.firstIndex { $0.url == old.url }
        } ?? 0
        origins.removeAll(keepingCapacity: true)
        headings.removeAll(keepingCapacity: true)
        var y: CGFloat = 0
        var last: Item.Kind?
        for (i, item) in items.enumerated() {
            if item.kind != last {
                headings[i] = switch item.kind {
                case .app: "Applications"
                case .file: "Files"
                case .folder: "Folders"
                }
                last = item.kind
                y += Style.section
            }
            origins.append(y)
            y += Style.row
        }
        frame.size.height = items.isEmpty ? 68 : y + 9
        needsDisplay = true
        accessibleRows = items.enumerated().map { index, item in
            let row = AccessibleResult(owner: self, row: index, url: item.url)
            row.setAccessibilityParent(self)
            row.setAccessibilityRole(.button)
            row.setAccessibilityLabel(item.kind == .app ? item.name : "\(item.name), \(item.parent)")
            row.setAccessibilitySelected(index == selected)
            return row
        }
        setAccessibilityChildren(accessibleRows)
        setAccessibilityValue(current?.name ?? (waiting ? "Searching" : "No results"))
    }

    func revealSelection() {
        guard origins.indices.contains(selected) else { scroll(.zero); return }
        var rect = NSRect(x: 0, y: origins[selected], width: bounds.width, height: Style.row + 4)
        if headings[selected] != nil {
            rect.origin.y -= Style.section
            rect.size.height += Style.section
        }
        scrollToVisible(rect)
    }

    func move(_ step: Int) {
        guard !items.isEmpty else { return }
        accessibleRows[selected].setAccessibilitySelected(false)
        selected = (selected + items.count + step) % items.count
        accessibleRows[selected].setAccessibilitySelected(true)
        revealSelection()
        needsDisplay = true
        setAccessibilityValue(items[selected].name)
        NSAccessibility.post(element: self, notification: .valueChanged)
        if NSWorkspace.shared.isVoiceOverEnabled, let window {
            NSAccessibility.post(element: window, notification: .announcementRequested, userInfo: [
                .announcement: items[selected].name,
                .priority: NSAccessibilityPriorityLevel.high.rawValue
            ])
        }
    }

    fileprivate func screenRect(_ row: Int) -> NSRect {
        guard let window, origins.indices.contains(row) else { return .zero }
        let rect = NSRect(x: 0, y: origins[row], width: bounds.width, height: Style.row)
        return window.convertToScreen(convert(rect, to: nil))
    }

    fileprivate func activate(_ row: Int, url: URL?) -> Bool {
        guard items.indices.contains(row), items[row].url == url else { return false }
        selected = row
        choose?()
        return true
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let i = origins.firstIndex(where: { point.y >= $0 && point.y < $0 + Style.row }) else { return }
        selected = i
        choose?()
    }

    override func draw(_ dirtyRect: NSRect) {
        if items.isEmpty {
            Style.text(waiting ? "Searching files…" : "No matches found",
                       NSRect(x: 26, y: 0, width: 400, height: 68), .systemFont(ofSize: 15), Style.muted)
            return
        }
        for (i, item) in items.enumerated() {
            let y = origins[i]
            if y > dirtyRect.maxY + Style.section { break }
            if y + Style.row < dirtyRect.minY { continue }
            if let heading = headings[i] {
                Style.text(heading.uppercased(), NSRect(x: 26, y: y - 32, width: 180, height: 32),
                           Style.mono(10.5), Style.muted, tracking: 1.15)
            }
            if i == selected {
                let rect = NSRect(x: 11, y: y + 1, width: bounds.width - 22, height: Style.row - 2)
                Style.red.withAlphaComponent(0.115).setFill()
                NSBezierPath(roundedRect: rect, xRadius: 12, yRadius: 12).fill()
                Style.red.setFill()
                NSBezierPath(roundedRect: NSRect(x: 12, y: y + 13, width: 3, height: 25), xRadius: 1.5, yRadius: 1.5).fill()
                Style.symbol("return", at: NSPoint(x: bounds.width - 40, y: y + 26), size: 15, color: Style.red)
            }
            if let image = icons.image(item) {
                image.draw(in: NSRect(x: 24, y: y + 8, width: 35, height: 35), from: .zero,
                           operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue])
            } else {
                Style.symbol(item.kind == .app ? "app" : item.kind == .folder ? "folder" : "doc",
                             at: NSPoint(x: 42, y: y + 25), size: 21, color: Style.muted)
            }
            let showParent = item.kind != .app || items.contains { $0.name == item.name && $0.url != item.url }
            let textWidth = bounds.width - 140
            Style.text(item.name, NSRect(x: 72, y: y + (showParent ? 3 : 0), width: textWidth, height: showParent ? 24 : Style.row),
                       .systemFont(ofSize: 16, weight: i == selected ? .semibold : .medium), Style.ink, middle: true)
            if showParent {
                Style.text(item.parent, NSRect(x: 72, y: y + 25, width: textWidth, height: 19),
                           .systemFont(ofSize: 12), Style.muted, middle: true)
            }
        }
    }
}
