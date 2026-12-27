import AppKit

enum Style {
    static let width: CGFloat = 680
    static let header: CGFloat = 74
    static let radius: CGFloat = 24
    static let footer: CGFloat = 42
    static let section: CGFloat = 33
    static let row: CGFloat = 51
    static let maxHeight: CGFloat = 414

    static func color(_ light: Int, _ dark: Int) -> NSColor {
        NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat((hex >> 8) & 255) / 255,
                           blue: CGFloat(hex & 255) / 255, alpha: 1)
        }
    }

    static let paper = color(0xfaf9f7, 0x121214)
    static let ink = color(0x171719, 0xfff9f4)
    static let muted = color(0x67636a, 0xa39fa2)
    static let red = color(0xc61e3b, 0xff4258)
    static let hairline = ink.withAlphaComponent(0.105)
    static func mono(_ size: CGFloat) -> NSFont { .monospacedSystemFont(ofSize: size, weight: .medium) }

    static func text(_ value: String, _ rect: NSRect, _ font: NSFont, _ color: NSColor,
                     tracking: CGFloat = 0, middle: Bool = false) {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = middle ? .byTruncatingMiddle : .byTruncatingTail
        let height = ceil(font.ascender - font.descender + font.leading)
        let bounds = NSRect(x: rect.minX, y: round(rect.midY - height/2), width: rect.width, height: height + 1)
        (value as NSString).draw(in: bounds, withAttributes: [
            .font: font, .foregroundColor: color, .kern: tracking, .paragraphStyle: style
        ])
    }

    static func symbol(_ name: String, at center: NSPoint, size: CGFloat, color: NSColor) {
        guard let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: size, weight: .medium)
                .applying(.init(paletteColors: [color]))) else { return }
        let rect = NSRect(x: round(center.x - symbol.size.width/2), y: round(center.y - symbol.size.height/2),
                          width: symbol.size.width, height: symbol.size.height)
        symbol.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }

    // One beat, drawn on the same baseline as the wordmark and menu icon.
    static func pulse(at center: NSPoint, scale: CGFloat = 1, color: NSColor) {
        let path = NSBezierPath()
        let points: [(CGFloat, CGFloat)] = [(-18,1),(-11,1),(-8,-3),(-4,7),(0,-13),(4,11),(8,-3),(11,1),(18,1)]
        for (i, pair) in points.enumerated() {
            let p = NSPoint(x: center.x + pair.0 * scale, y: center.y + pair.1 * scale)
            if i == 0 { path.move(to: p) } else { path.line(to: p) }
        }
        path.lineWidth = 2.25 * scale
        path.lineJoinStyle = .round
        path.lineCapStyle = .round
        color.setStroke()
        path.stroke()
    }
}

final class Glass: NSView {
    override var isFlipped: Bool { true }
    let surface = NSView()
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = Style.radius
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        layer?.borderWidth = 1
        let background: NSView
        if #available(macOS 26, *) {
            let glass = NSGlassEffectView(frame: bounds)
            glass.cornerRadius = Style.radius
            background = glass
        } else {
            let blur = NSVisualEffectView(frame: bounds)
            blur.material = .popover
            blur.state = .active
            blur.blendingMode = .behindWindow
            background = blur
        }
        for view in [background, surface] {
            view.autoresizingMask = [.width, .height]
            view.frame = bounds
            addSubview(view)
        }
        surface.wantsLayer = true
        updateLayerColors()
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateLayerColors()
    }
    private func updateLayerColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            surface.layer?.backgroundColor = Style.paper.withAlphaComponent(0.89).cgColor
            layer?.borderColor = Style.ink.withAlphaComponent(0.14).cgColor
        }
        subviews.forEach { $0.needsDisplay = true }
    }
}

class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

final class SearchBar: FlippedView {
    let field = NSTextField()
    override init(frame: NSRect) {
        super.init(frame: frame)
        field.frame = NSRect(x: 64, y: 18, width: frame.width - 214, height: 38)
        field.font = .systemFont(ofSize: 28, weight: .regular)
        field.textColor = Style.ink
        field.focusRingType = .none
        field.isBordered = false
        field.drawsBackground = false
        field.isAutomaticTextCompletionEnabled = false
        field.usesSingleLineMode = true
        field.lineBreakMode = .byClipping
        field.cell?.isScrollable = true
        field.setAccessibilityLabel("Search apps and files")
        field.placeholderAttributedString = NSAttributedString(string: "Search apps and files", attributes: [
            .foregroundColor: Style.muted.withAlphaComponent(0.82), .font: NSFont.systemFont(ofSize: 28)
        ])
        addSubview(field)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirtyRect: NSRect) {
        Style.symbol("magnifyingglass", at: NSPoint(x: 36, y: 37), size: 23, color: Style.muted)
        Style.pulse(at: NSPoint(x: bounds.width - 125, y: 37), scale: 0.79, color: Style.red)
        Style.text("BLOODLIGHT", NSRect(x: bounds.width - 101, y: 0, width: 90, height: bounds.height),
                   .monospacedSystemFont(ofSize: 12, weight: .bold), Style.ink, tracking: 0.65)
    }
    override func mouseDown(with event: NSEvent) { window?.makeFirstResponder(field) }
}

final class Hints: FlippedView {
    var status = "" { didSet { needsDisplay = true } }
    override func draw(_ dirtyRect: NSRect) {
        Style.hairline.setFill()
        NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill()
        func key(_ glyph: String, _ x: CGFloat, _ w: CGFloat = 22) {
            let box = NSRect(x: x, y: 10, width: w, height: 20)
            Style.ink.withAlphaComponent(0.075).setFill()
            NSBezierPath(roundedRect: box, xRadius: 5, yRadius: 5).fill()
            let font = NSFont.systemFont(ofSize: 12, weight: .medium)
            let width = (glyph as NSString).size(withAttributes: [.font: font]).width
            Style.text(glyph, NSRect(x: round(box.midX - width/2), y: 10, width: w, height: 20), font, Style.ink)
        }
        func label(_ word: String, _ x: CGFloat, width: CGFloat = 112) {
            Style.text(word, NSRect(x: x, y: 0, width: width, height: 40), .systemFont(ofSize: 12), Style.muted)
        }
        if status.isEmpty {
            key("↑", 23)
            key("↓", 48)
            label("Navigate", 78)
        } else { label(status, 24, width: 240) }
        if !status.isEmpty { key("esc", bounds.width - 94, 31); label("Close", bounds.width - 56); return }
        let x = bounds.width - 266
        key("⌘", x)
        key("↩", x + 25)
        label("Show in Finder", x + 55)
        key("↩", x + 175)
        label("Open", x + 205)
    }
}
