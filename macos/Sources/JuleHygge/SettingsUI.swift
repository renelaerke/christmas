import AppKit

/// The settings window's look, as src/SettingsControls.cs on Windows. Its side panel and its accents take the
/// colours of the theme that is on, so the window changes with the theme; the rest is a warm paper with white
/// cards. All of it is drawn here: rounded cards, switches instead of checkboxes, a row of choices instead of a
/// pop-up where the choices are few. Every view is flipped (origin at the top left, as on Windows).
enum Ui {
    struct Palette { let sideTop, sideBottom, accent, onAccent, pile: NSColor }

    static func rgb(_ r: Int, _ g: Int, _ b: Int, _ a: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: a)
    }

    /// By theme (Settings.theme), the same as Windows' `Ui.Themes`: Christmas green with Santa's red, autumn brown
    /// and orange, the purple and marigold of De dødes dag, Halloween's night and pumpkin, New Year's night blue and
    /// gold, carnival's green and pink. `pile` is what lies at the bottom in the theme's small picture.
    static let themes: [Palette] = [
        Palette(sideTop: rgb(20, 70, 48), sideBottom: rgb(9, 36, 25), accent: rgb(198, 32, 46), onAccent: .white, pile: rgb(248, 252, 255)),
        Palette(sideTop: rgb(112, 62, 26), sideBottom: rgb(58, 31, 14), accent: rgb(216, 104, 20), onAccent: .white, pile: rgb(122, 62, 24)),
        Palette(sideTop: rgb(86, 38, 120), sideBottom: rgb(42, 17, 64), accent: rgb(232, 126, 12), onAccent: .white, pile: rgb(168, 72, 8)),
        Palette(sideTop: rgb(54, 34, 78), sideBottom: rgb(20, 13, 30), accent: rgb(230, 108, 18), onAccent: .white, pile: rgb(96, 46, 20)),
        Palette(sideTop: rgb(24, 44, 100), sideBottom: rgb(9, 17, 46), accent: rgb(214, 164, 44), onAccent: rgb(30, 24, 8), pile: rgb(92, 70, 120)),
        Palette(sideTop: rgb(14, 108, 92), sideBottom: rgb(7, 58, 56), accent: rgb(222, 50, 128), onAccent: .white, pile: rgb(150, 60, 110)),
    ]
    static var now = themes[0]

    static let paper = rgb(247, 244, 239), card = NSColor.white, border = rgb(230, 224, 214),
        text = rgb(44, 40, 36), muted = rgb(118, 110, 100), track = rgb(204, 197, 186), well = rgb(240, 236, 229),
        warning = rgb(178, 62, 20)

    static let body = NSFont.systemFont(ofSize: 13), strong = NSFont.systemFont(ofSize: 13, weight: .semibold),
        small = NSFont.systemFont(ofSize: 11.5), title = NSFont.systemFont(ofSize: 22, weight: .semibold),
        nav = NSFont.systemFont(ofSize: 13.5), brand = NSFont.systemFont(ofSize: 17, weight: .semibold)

    static func mix(_ a: NSColor, _ b: NSColor, _ t: CGFloat) -> NSColor {
        let x = a.usingColorSpace(.sRGB) ?? a, y = b.usingColorSpace(.sRGB) ?? b
        return NSColor(srgbRed: x.redComponent + (y.redComponent - x.redComponent) * t, green: x.greenComponent + (y.greenComponent - x.greenComponent) * t,
                       blue: x.blueComponent + (y.blueComponent - x.blueComponent) * t, alpha: 1)
    }

    static func fill(_ c: NSColor, _ r: NSRect, _ radius: CGFloat) {
        c.setFill(); NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius).fill()
    }

    static func outline(_ c: NSColor, _ r: NSRect, _ radius: CGFloat, _ width: CGFloat) {
        c.setStroke()
        let p = NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius)
        p.lineWidth = width
        p.stroke()
    }

    static func attrs(_ font: NSFont, _ color: NSColor, center: Bool = false, wrap: Bool = true) -> [NSAttributedString.Key: Any] {
        let p = NSMutableParagraphStyle()
        p.lineBreakMode = wrap ? .byWordWrapping : .byTruncatingTail
        if center { p.alignment = .center }
        return [.font: font, .foregroundColor: color, .paragraphStyle: p]
    }

    /// The size a text needs, wrapped at `width` (a single line when width is 0).
    static func measure(_ s: String, _ font: NSFont, width: CGFloat = 0) -> NSSize {
        if s.isEmpty { return .zero }
        let r = (s as NSString).boundingRect(with: NSSize(width: width > 0 ? width : 100_000, height: 100_000),
                                             options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font])
        return NSSize(width: ceil(r.width), height: ceil(r.height))
    }

    static func draw(_ s: String, _ font: NSFont, _ color: NSColor, in r: NSRect, center: Bool = false, wrap: Bool = true) {
        (s as NSString).draw(with: r, options: [.usesLineFragmentOrigin, .usesFontLeading, .truncatesLastVisibleLine],
                             attributes: attrs(font, color, center: center, wrap: wrap))
    }

    /// A single line, centred vertically in `r`.
    static func drawLine(_ s: String, _ font: NSFont, _ color: NSColor, in r: NSRect, center: Bool = false) {
        let h = measure(s, font).height
        draw(s, font, color, in: NSRect(x: r.minX, y: r.minY + (r.height - h) / 2, width: r.width, height: h), center: center, wrap: false)
    }
}

/// The base of the drawn controls: flipped, and clicked with the mouse.
class DrawnView: NSView {
    override var isFlipped: Bool { true }
    var background = Ui.card { didSet { needsDisplay = true } }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
}

/// On or off: a switch, in the theme's colour when it is on.
final class ToggleSwitch: DrawnView {
    var changed: ((Bool) -> Void)?
    var isOn = false { didSet { if oldValue != isOn { needsDisplay = true } } }

    init() { super.init(frame: NSRect(x: 0, y: 0, width: 42, height: 24)) }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        let r = bounds.insetBy(dx: 1, dy: 1)
        Ui.fill(isOn ? Ui.now.accent : Ui.track, r, r.height / 2)
        let d = r.height - 6, x = isOn ? r.maxX - d - 3 : r.minX + 3
        NSColor(white: 0, alpha: 0.16).setFill(); NSBezierPath(ovalIn: NSRect(x: x, y: r.minY + 4, width: d, height: d)).fill()
        NSColor.white.setFill(); NSBezierPath(ovalIn: NSRect(x: x, y: r.minY + 3, width: d, height: d)).fill()
    }

    override func mouseDown(with event: NSEvent) { isOn.toggle(); changed?(isOn) }
}

/// One of a few: the choices side by side, the chosen one filled with the theme's colour.
final class Segmented: DrawnView {
    private var items: [String] = []
    private var edges: [CGFloat] = [0]
    private var hover = -1
    var selected = -1 { didSet { needsDisplay = true } }
    var changed: ((Int) -> Void)?

    init() { super.init(frame: NSRect(x: 0, y: 0, width: 100, height: 30)) }
    required init?(coder: NSCoder) { fatalError() }

    /// The choices' texts. The control takes the width they need; `most` is the room there is (the texts get less
    /// air around them if they would not fit).
    func setItems(_ texts: [String], most: CGFloat) {
        items = texts
        var pad: CGFloat = 14
        for round in 0..<2 {
            var x: CGFloat = 3
            edges = []
            for t in texts { edges.append(x); x += max(36, Ui.measure(t, Ui.body).width + 2 * pad) }
            edges.append(x)
            if x + 3 <= most || round == 1 { break }
            pad = 6
        }
        setFrameSize(NSSize(width: min(most, edges.last! + 3), height: 30))
        needsDisplay = true
        updateTrackingAreas()
    }

    private func at(_ x: CGFloat) -> Int { (0..<items.count).first { x >= edges[$0] && x < edges[$0 + 1] } ?? -1 }

    override func draw(_ dirtyRect: NSRect) {
        Ui.fill(Ui.well, bounds, bounds.height / 2)
        for i in items.indices {
            let r = NSRect(x: edges[i], y: 3, width: edges[i + 1] - edges[i], height: bounds.height - 6)
            if i == selected { Ui.fill(Ui.now.accent, r, r.height / 2) }
            else if i == hover { Ui.fill(Ui.mix(Ui.well, .black, 0.07), r, r.height / 2) }
            Ui.drawLine(items[i], Ui.body, i == selected ? Ui.now.onAccent : Ui.text, in: r, center: true)
        }
    }

    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow], owner: self))
    }
    override func mouseMoved(with event: NSEvent) { let h = at(convert(event.locationInWindow, from: nil).x); if h != hover { hover = h; needsDisplay = true } }
    override func mouseExited(with event: NSEvent) { hover = -1; needsDisplay = true }
    override func mouseDown(with event: NSEvent) {
        let i = at(convert(event.locationInWindow, from: nil).x)
        if i >= 0 && i != selected { selected = i; changed?(i) }
    }
}

/// A button: a white card with an outline.
final class FlatButton: DrawnView {
    var clicked: (() -> Void)?
    private var title = ""
    private var down = false

    init() { super.init(frame: NSRect(x: 0, y: 0, width: 80, height: 30)) }
    required init?(coder: NSCoder) { fatalError() }

    func setText(_ text: String) {
        title = text
        setFrameSize(NSSize(width: Ui.measure(text, Ui.body).width + 28, height: 30))
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let r = bounds.insetBy(dx: 0.5, dy: 0.5)
        Ui.fill(down ? Ui.mix(Ui.card, .black, 0.12) : Ui.card, r, 8)
        Ui.outline(Ui.track, r, 8, 1)
        Ui.drawLine(title, Ui.body, Ui.text, in: bounds, center: true)
    }

    override func mouseDown(with event: NSEvent) {
        down = true; needsDisplay = true
        // (clicked when the mouse is let go inside the button, as a real button)
        while let e = window?.nextEvent(matching: [.leftMouseUp, .leftMouseDragged]) {
            let inside = bounds.contains(convert(e.locationInWindow, from: nil))
            if e.type == .leftMouseUp { down = false; needsDisplay = true; if inside { clicked?() }; return }
            if inside != down { down = inside; needsDisplay = true }
        }
    }
}

/// One of a longer list (the languages, the folk) or of choices with long texts: a field that shows the one chosen
/// and opens a menu of them all when it is clicked.
final class Picker: DrawnView {
    private var items: [String] = []
    private var actions: [MenuAction] = []
    var selected = -1 { didSet { needsDisplay = true } }
    var changed: ((Int) -> Void)?

    init() { super.init(frame: NSRect(x: 0, y: 0, width: 150, height: 32)) }
    required init?(coder: NSCoder) { fatalError() }

    /// The choices' texts. The field takes the width the longest needs, but no more than `most`.
    func setItems(_ texts: [String], most: CGFloat) {
        items = texts
        let widest = texts.reduce(CGFloat(150)) { max($0, Ui.measure($1, Ui.body).width + 52) }
        setFrameSize(NSSize(width: min(most, widest), height: 32))
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let r = bounds.insetBy(dx: 0.5, dy: 0.5)
        Ui.fill(Ui.well, r, 8)
        Ui.outline(Ui.border, r, 8, 1)
        if items.indices.contains(selected) {
            Ui.drawLine(items[selected], Ui.body, Ui.text, in: NSRect(x: 12, y: 0, width: bounds.width - 40, height: bounds.height))
        }
        // the arrow
        let cx = bounds.width - 18, cy = bounds.height / 2 + 1, a: CGFloat = 4
        let p = NSBezierPath()
        p.move(to: NSPoint(x: cx - a, y: cy - a / 2)); p.line(to: NSPoint(x: cx, y: cy + a / 2)); p.line(to: NSPoint(x: cx + a, y: cy - a / 2))
        p.lineWidth = 1.6; p.lineCapStyle = .round; p.lineJoinStyle = .round
        Ui.muted.setStroke(); p.stroke()
    }

    override func mouseDown(with event: NSEvent) {
        guard !items.isEmpty else { return }
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.font = Ui.body
        actions = []
        for (i, t) in items.enumerated() {
            let a = MenuAction { [weak self] _ in
                guard let self, i != self.selected else { return }
                self.selected = i
                self.changed?(i)
            }
            actions.append(a)
            let it = NSMenuItem(title: t, action: #selector(MenuAction.run(_:)), keyEquivalent: "")
            it.target = a
            it.state = i == selected ? .on : .off
            menu.addItem(it)
        }
        menu.minimumWidth = bounds.width
        menu.popUp(positioning: menu.items.indices.contains(selected) ? menu.items[selected] : nil,
                   at: NSPoint(x: 0, y: bounds.height / 2 + 6), in: self)
    }
}

/// The themes as pictures to choose between: each card shows the theme's sky, what falls in it and what lies at
/// the bottom (`ThemePreview`), with its name under it. The chosen one has the theme's colour round it.
final class ThemeCards: DrawnView {
    var chosen: () -> Int = { 0 }
    var choose: ((Int) -> Void)?
    var nameOf: (Int) -> String = { "\($0)" }
    var picture: ((Int, NSSize) -> NSImage?)?
    private var pictures: [Int: NSImage] = [:]
    private var hover = -1
    private let columns = 3, count = 6, gap: CGFloat = 12, label: CGFloat = 28

    init() { super.init(frame: .zero); background = Ui.paper }
    required init?(coder: NSCoder) { fatalError() }

    private var cardW: CGFloat { (bounds.width - CGFloat(columns - 1) * gap) / CGFloat(columns) }
    private var cardH: CGFloat { floor(cardW * 0.74) }
    func neededHeight(_ width: CGFloat) -> CGFloat { 2 * floor((width - CGFloat(columns - 1) * gap) / CGFloat(columns) * 0.74) + gap }
    private func cardAt(_ i: Int) -> NSRect {
        NSRect(x: CGFloat(i % columns) * (cardW + gap), y: CGFloat(i / columns) * (cardH + gap), width: cardW, height: cardH)
    }

    /// (the pictures are made again when carnival changes its form, or the size changes)
    func forget() { pictures = [:]; needsDisplay = true }
    override func setFrameSize(_ newSize: NSSize) { if newSize != frame.size { pictures = [:] }; super.setFrameSize(newSize); updateTrackingAreas() }

    override func draw(_ dirtyRect: NSRect) {
        let now = chosen()
        for i in 0..<count {
            let card = cardAt(i), skin = Ui.themes[i]
            let pic = NSRect(x: card.minX, y: card.minY, width: card.width, height: card.height - label)
            if pictures[i] == nil, pic.width > 4, pic.height > 4 { pictures[i] = picture?(i, pic.size) }
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(roundedRect: card, xRadius: 10, yRadius: 10).addClip()
            Ui.card.setFill(); card.fill()
            pictures[i]?.draw(in: pic, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            NSGraphicsContext.restoreGraphicsState()
            Ui.drawLine(nameOf(i), i == now ? Ui.strong : Ui.body, Ui.text, in: NSRect(x: card.minX, y: card.maxY - label, width: card.width, height: label), center: true)
            if i == now {
                Ui.outline(skin.accent, card.insetBy(dx: 1.5, dy: 1.5), 9, 3)
                // a tick in the corner
                let d: CGFloat = 22, b = NSRect(x: card.maxX - d - 8, y: card.minY + 8, width: d, height: d)
                skin.accent.setFill(); NSBezierPath(ovalIn: b).fill()
                let p = NSBezierPath()
                p.move(to: NSPoint(x: b.minX + d * 0.27, y: b.minY + d * 0.52)); p.line(to: NSPoint(x: b.minX + d * 0.44, y: b.minY + d * 0.68))
                p.line(to: NSPoint(x: b.minX + d * 0.74, y: b.minY + d * 0.34))
                p.lineWidth = 2; p.lineCapStyle = .round; p.lineJoinStyle = .round
                skin.onAccent.setStroke(); p.stroke()
            } else {
                Ui.outline(i == hover ? Ui.track : Ui.border, card.insetBy(dx: 0.5, dy: 0.5), 10, 1)
            }
        }
    }

    private func at(_ p: NSPoint) -> Int { (0..<count).first { cardAt($0).contains(p) } ?? -1 }
    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow], owner: self))
    }
    override func mouseMoved(with event: NSEvent) { let h = at(convert(event.locationInWindow, from: nil)); if h != hover { hover = h; needsDisplay = true } }
    override func mouseExited(with event: NSEvent) { hover = -1; needsDisplay = true }
    override func mouseDown(with event: NSEvent) {
        let i = at(convert(event.locationInWindow, from: nil))
        if i >= 0 && i != chosen() { choose?(i) }
    }
}

/// A hotkey's field: it shows the key as key caps, and takes a new one from the keyboard while it reads.
final class KeyField: DrawnView {
    var key = "", empty = "", prompt = ""
    var pressed: ((UInt16, NSEvent.ModifierFlags) -> Void)?
    var focusChanged: ((Bool) -> Void)?
    private(set) var reading = false

    init() { super.init(frame: NSRect(x: 0, y: 0, width: 210, height: 32)) }
    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }
    override func becomeFirstResponder() -> Bool { reading = true; needsDisplay = true; focusChanged?(true); return true }
    override func resignFirstResponder() -> Bool { reading = false; needsDisplay = true; focusChanged?(false); return true }
    override func mouseDown(with event: NSEvent) { window?.makeFirstResponder(self) }

    // (every key goes to the field while it reads: ⌘Q or ⌘W must become a hotkey, not close something)
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard reading else { return false }
        pressed?(event.keyCode, event.modifierFlags)
        return true
    }
    override func keyDown(with event: NSEvent) { if reading { pressed?(event.keyCode, event.modifierFlags) } }

    override func draw(_ dirtyRect: NSRect) {
        let r = bounds.insetBy(dx: 0.5, dy: 0.5)
        Ui.fill(reading ? Ui.mix(Ui.card, Ui.now.accent, 0.07) : Ui.well, r, 8)
        Ui.outline(reading ? Ui.now.accent : Ui.border, r, 8, reading ? 1.6 : 1)
        if reading || key.isEmpty {
            Ui.drawLine(reading ? prompt : empty, Ui.small, reading ? Ui.text : Ui.muted, in: NSRect(x: 10, y: 0, width: bounds.width - 14, height: bounds.height))
            return
        }
        // each part of the key on a cap of its own
        var x: CGFloat = 6
        let capH = bounds.height - 12, y: CGFloat = 5
        for part in key.split(separator: "+").map({ Hotkeys.cap(String($0)) }) {
            let w = max(26, Ui.measure(part, Ui.small).width + 12)
            let cap = NSRect(x: x, y: y, width: w, height: capH)
            Ui.fill(Ui.rgb(214, 207, 196), cap.offsetBy(dx: 0, dy: 2), 5)
            Ui.fill(.white, cap, 5)
            Ui.outline(Ui.track, cap, 5, 1)
            Ui.drawLine(part, Ui.small, Ui.text, in: cap, center: true)
            x += w + 5
        }
    }
}

/// The page's name in large letters and a line about what the page is for.
final class PageHead: DrawnView {
    var title: () -> String = { "" }
    var about: () -> String = { "" }
    private var t = "", a = ""
    private var titleH: CGFloat = 0

    init() { super.init(frame: .zero) }
    required init?(coder: NSCoder) { fatalError() }

    func arrange(_ width: CGFloat) {
        t = title(); a = about()
        titleH = Ui.measure(t, Ui.title).height
        setFrameSize(NSSize(width: width, height: titleH + 3 + Ui.measure(a, Ui.body, width: width).height))
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        Ui.draw(t, Ui.title, Ui.text, in: NSRect(x: 0, y: 0, width: bounds.width, height: titleH), wrap: false)
        Ui.draw(a, Ui.body, Ui.muted, in: NSRect(x: 0, y: titleH + 3, width: bounds.width, height: bounds.height - titleH - 3))
    }
    override func resetCursorRects() {}
}

/// One setting on its card: its name, a line that explains it if it needs one, and the control that sets it, to
/// the right of the name or (`below`) under it.
final class SettingRow: DrawnView {
    var title: () -> String = { "" }
    var help: (() -> String)?
    var note: (() -> String)?
    var shown: () -> Bool = { true }
    let editor: NSView?
    var below = false
    var apply: (() -> Void)?   // sets the editor from the settings
    private var t = "", h = "", n = ""
    private var titleH: CGFloat = 0, helpH: CGFloat = 0, noteH: CGFloat = 0
    private let pad: CGFloat = 14

    init(editor: NSView?) {
        self.editor = editor
        super.init(frame: .zero)
        if let editor { addSubview(editor) }
    }
    required init?(coder: NSCoder) { fatalError() }

    private var room: CGFloat { bounds.width - 2 * pad - (editor != nil && !below ? editor!.frame.width + 14 : 0) }

    /// The texts as they are now, and the row's height for the width it has.
    func arrange(_ width: CGFloat) {
        t = title(); h = help?() ?? ""; n = note?() ?? ""
        isHidden = !shown()
        setFrameSize(NSSize(width: width, height: frame.height))
        titleH = Ui.measure(t, Ui.body, width: room).height
        helpH = Ui.measure(h, Ui.small, width: room).height
        noteH = Ui.measure(n, Ui.small, width: width - 2 * pad).height
        let textH = titleH + (helpH > 0 ? 3 + helpH : 0)
        var height: CGFloat
        if let e = editor {
            if below {
                e.setFrameOrigin(NSPoint(x: pad, y: pad + textH + 9))
                height = e.frame.maxY + pad
            } else {
                height = max(textH, e.frame.height) + 2 * pad - 4
                e.setFrameOrigin(NSPoint(x: width - pad - e.frame.width, y: (height - e.frame.height) / 2))
            }
        } else { height = textH + 2 * pad }
        if noteH > 0 { height += noteH + 2 }
        setFrameSize(NSSize(width: width, height: height))
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let r = bounds.insetBy(dx: 0.5, dy: 0.5)
        Ui.fill(Ui.card, r, 10)
        Ui.outline(Ui.border, r, 10, 1)
        let textH = titleH + (helpH > 0 ? 3 + helpH : 0)
        let top = editor != nil && !below ? (bounds.height - (noteH > 0 ? noteH + 2 : 0) - textH) / 2 : pad
        Ui.draw(t, Ui.body, Ui.text, in: NSRect(x: pad, y: top, width: room, height: titleH))
        if helpH > 0 { Ui.draw(h, Ui.small, Ui.muted, in: NSRect(x: pad, y: top + titleH + 3, width: room, height: helpH)) }
        if noteH > 0 { Ui.draw(n, Ui.small, Ui.warning, in: NSRect(x: pad, y: bounds.height - pad - noteH + 4, width: bounds.width - 2 * pad, height: noteH)) }
    }
    override func resetCursorRects() {}
}

/// The side panel: the app's name, the pages to choose between, and the theme's ground along its bottom.
final class SideNav: DrawnView {
    var nameOf: (Int) -> String = { "\($0)" }
    var symbols: [String] = []
    var logo: NSImage?
    var brand = ""
    var changed: ((Int) -> Void)?
    var selected = 0 { didSet { needsDisplay = true } }
    private var hover = -1

    init() { super.init(frame: .zero) }
    required init?(coder: NSCoder) { fatalError() }

    private let first: CGFloat = 86, itemH: CGFloat = 38
    private func itemAt(_ i: Int) -> NSRect { NSRect(x: 10, y: first + CGFloat(i) * (itemH + 4), width: bounds.width - 20, height: itemH) }

    override func draw(_ dirtyRect: NSRect) {
        NSGradient(starting: Ui.now.sideTop, ending: Ui.now.sideBottom)?.draw(in: bounds, angle: 90)

        // a string of lights along the top, in the theme's own colours
        let bulbs = [Ui.now.accent, Ui.rgb(240, 205, 110), .white, Ui.mix(Ui.now.accent, .white, 0.45)]
        let span = bounds.width / 2, sag: CGFloat = 9
        func y(_ u: CGFloat) -> CGFloat { 2 + sag * (1 - (2 * u - 1) * (2 * u - 1)) }
        for s in 0..<2 {
            let wire = NSBezierPath()
            for i in 0...16 {
                let u = CGFloat(i) / 16, p = NSPoint(x: CGFloat(s) * span + u * span, y: y(u))
                if i == 0 { wire.move(to: p) } else { wire.line(to: p) }
            }
            wire.lineWidth = 1.5
            NSColor(white: 0, alpha: 0.47).setStroke(); wire.stroke()
            for i in 0..<3 {
                let u = (CGFloat(i) + 0.5) / 3, x = CGFloat(s) * span + u * span, yy = y(u)
                let c = bulbs[(s * 3 + i) % bulbs.count]
                c.withAlphaComponent(0.18).setFill(); NSBezierPath(ovalIn: NSRect(x: x - 8, y: yy, width: 16, height: 16)).fill()
                c.setFill(); NSBezierPath(ovalIn: NSRect(x: x - 3, y: yy + 2, width: 6, height: 9)).fill()
            }
        }

        var left: CGFloat = 20
        if let logo { logo.draw(in: NSRect(x: left, y: 36, width: 28, height: 28), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil); left += 38 }
        Ui.drawLine(brand, Ui.brand, .white, in: NSRect(x: left, y: 36, width: bounds.width - left - 8, height: 28))

        for i in symbols.indices {
            let r = itemAt(i)
            if i == selected { Ui.fill(NSColor(white: 1, alpha: 0.18), r, 9) }
            else if i == hover { Ui.fill(NSColor(white: 1, alpha: 0.09), r, 9) }
            if i == selected { Ui.fill(Ui.now.accent, NSRect(x: r.minX, y: r.minY + 9, width: 4, height: r.height - 18), 2) }
            let ink = NSColor(white: 1, alpha: i == selected ? 1 : 0.84)
            var x = r.minX + 16
            if let img = NSImage(systemSymbolName: symbols[i], accessibilityDescription: nil)?
                .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 14, weight: .regular).applying(.init(paletteColors: [ink]))) {
                let s = img.size
                img.draw(in: NSRect(x: x + (20 - s.width) / 2, y: r.midY - s.height / 2, width: s.width, height: s.height),
                         from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
                x += 32
            }
            Ui.drawLine(nameOf(i), Ui.nav, ink, in: NSRect(x: x, y: r.minY, width: r.maxX - x - 6, height: r.height))
        }

        // the ground along the bottom: snow, or the theme's pile
        let h = bounds.height, w = bounds.width
        let hill = NSBezierPath()
        hill.move(to: NSPoint(x: 0, y: h - 26))
        hill.curve(to: NSPoint(x: w * 0.62, y: h - 26), controlPoint1: NSPoint(x: w * 0.25, y: h - 48), controlPoint2: NSPoint(x: w * 0.45, y: h - 14))
        hill.curve(to: NSPoint(x: w, y: h - 20), controlPoint1: NSPoint(x: w * 0.78, y: h - 38), controlPoint2: NSPoint(x: w * 0.9, y: h - 30))
        hill.line(to: NSPoint(x: w, y: h)); hill.line(to: NSPoint(x: 0, y: h)); hill.close()
        Ui.now.pile.withAlphaComponent(0.92).setFill(); hill.fill()
    }

    private func at(_ p: NSPoint) -> Int { symbols.indices.first { itemAt($0).contains(p) } ?? -1 }
    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways], owner: self))
    }
    override func mouseMoved(with event: NSEvent) { let h = at(convert(event.locationInWindow, from: nil)); if h != hover { hover = h; needsDisplay = true } }
    override func mouseExited(with event: NSEvent) { hover = -1; needsDisplay = true }
    override func mouseDown(with event: NSEvent) {
        let i = at(convert(event.locationInWindow, from: nil))
        if i >= 0 && i != selected { selected = i; changed?(i) }
    }
    override func resetCursorRects() { for i in symbols.indices { addCursorRect(itemAt(i), cursor: .pointingHand) } }
}

/// A small picture of a theme, for its card in the settings window (as Windows' `Layer.ThemePreview`): the theme's
/// sky, what falls in it (flakes, or the theme's own leaves, petals or confetti, the very pictures that fall on the
/// screen) and what lies at the bottom.
enum ThemePreview {
    static func image(theme: Int, carnival: Carnival, size: NSSize, images: DotImages) -> NSImage? {
        let w = size.width, h = size.height, skin = Ui.themes[max(0, min(Ui.themes.count - 1, theme))]
        var rng = SeededRandom(seed: UInt64(theme * 7919 + 11))
        func rnd() -> CGFloat { CGFloat(rng.next()) }
        let unit = h / 100
        // the top of the pile: two soft waves (y down)
        func ground(_ x: CGFloat) -> CGFloat { h - unit * (17 + 6 * sin(x / w * 5.1 + CGFloat(theme)) + 3 * sin(x / w * 11.3 + 1)) }
        guard let cg = renderImage(width: w, height: h, scale: 2, { g in
            let sky = CGGradient(colorsSpace: nil, colors: [Ui.mix(skin.sideTop, .white, 0.16).cgColor, skin.sideBottom.cgColor] as CFArray, locations: [0, 1])!
            g.drawLinearGradient(sky, start: .zero, end: CGPoint(x: 0, y: h), options: [])
            let hill = CGMutablePath()
            hill.move(to: CGPoint(x: 0, y: h))
            var x: CGFloat = 0
            while x <= w + 3 { hill.addLine(to: CGPoint(x: x, y: ground(min(x, w)))); x += 3 }
            hill.addLine(to: CGPoint(x: w, y: h)); hill.closeSubpath()
            g.addPath(hill); g.setFillColor(skin.pile.cgColor); g.fillPath()
            if theme == 0 {
                // snow: soft flakes of every size, and a star or two
                for _ in 0..<26 {
                    let depth = rnd(), r = unit * (1.2 + depth * depth * 4.2)
                    let fx = rnd() * w, fy = rnd() * (h - unit * 22)
                    g.setFillColor(CGColor(gray: 1, alpha: (120 + depth * 135) / 255))
                    g.fillEllipse(in: CGRect(x: fx - r, y: fy - r, width: 2 * r, height: 2 * r))
                }
                g.setStrokeColor(CGColor(gray: 1, alpha: 1)); g.setLineWidth(max(1, unit * 1.3)); g.setLineCap(.round)
                for i in 0..<2 {
                    let cx = w * (0.24 + 0.5 * CGFloat(i)), cy = h * (0.3 + 0.22 * CGFloat(i)), r = unit * 8
                    for a in 0..<3 {
                        let t = CGFloat(a) * .pi / 3 + 0.3 * CGFloat(i)
                        g.move(to: CGPoint(x: cx - cos(t) * r, y: cy - sin(t) * r)); g.addLine(to: CGPoint(x: cx + cos(t) * r, y: cy + sin(t) * r))
                    }
                }
                g.strokePath()
                return
            }
            let kinds: [CGImage] = theme == 2 ? images.petals : theme == 4 ? images.confetti
                : theme == 5 ? (carnival == .rhein ? images.kamelle : images.carnival) : images.leaves
            let confetti = theme == 4 || theme == 5
            let size = unit * (confetti ? 13 : 21)
            func lay(_ img: CGImage, _ x: CGFloat, _ y: CGFloat, _ s: CGFloat, _ angle: CGFloat) {
                g.saveGState()
                g.translateBy(x: x, y: y); g.rotate(by: angle)
                g.draw(img, in: CGRect(x: -s / 2, y: -s / 2, width: s, height: s))
                g.restoreGState()
            }
            for _ in 0..<(confetti ? 22 : 13) {
                lay(kinds[Int(rnd() * CGFloat(kinds.count)) % kinds.count], rnd() * w, rnd() * (h - unit * 26), size * (0.7 + 0.6 * rnd()), rnd() * 6.28)
            }
            // the pile is made of the same things, lying every way
            var px = -size / 2
            while px < w + size / 2 {
                for row in 0..<3 {
                    lay(kinds[Int(rnd() * CGFloat(kinds.count)) % kinds.count], px + (rnd() - 0.5) * size * 0.4,
                        ground(max(0, min(w, px))) + CGFloat(row) * size * 0.36 + (rnd() - 0.5) * size * 0.2, size * (0.85 + 0.4 * rnd()), rnd() * 6.28)
                }
                px += size * 0.42
            }
        }) else { return nil }
        return NSImage(cgImage: cg, size: size)
    }
}
