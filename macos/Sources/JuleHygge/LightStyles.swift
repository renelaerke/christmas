import AppKit

/// Other forms of the Christmas string (Settings.lightStyle), as src/LayerLights.cs on Windows: the lights Danish
/// houses have in December, warm white instead of coloured bulbs, and an American string. The coloured string (0)
/// is as it was. The others are built the way the Mac's coloured string is: what never changes (the wire, the
/// icicles' strands, the spruce with its hearts, every light dimmed) is drawn once into the lights' sprite, and each
/// light's bright version is a layer of its own whose opacity follows how brightly it is lit (`LightStyles.level`).
/// Everything is drawn by static functions of a width and a scale (y down), so --lys-test can draw the forms
/// under each other into a picture without a screen.
enum LightStyles {
    static let coloured = 0, warm = 1, small = 2, icicles = 3, garland = 4, american = 5, eaves = 6, count = 7
    /// Their names (the Danish text is the key to the language files), in the order of the setting.
    static let names = ["Farvede pærer", "Varm hvid lyskæde", "Små varme lys", "Istapper", "Grangirlande med lys og julehjerter", "Amerikansk lyskæde", "Varme lys langs tagrenden"]

    enum Kind { case bulb, small, tiny, c9, cluster }
    /// A light: where it sits, what kind it is, and its number (which gives it its own pace).
    struct Point { let x, y: F; let kind: Kind; let colour, idx: Int }

    /// The American string: large bulbs (the kind called C9) close together in a straight row along the edge, in
    /// strong colours, and the light runs along the row.
    static let americanColours = [C(240, 40, 40), C(40, 196, 76), C(52, 112, 255), C(255, 146, 30), C(255, 238, 190)]
    static let americanStep: F = 44
    /// The icicles: a strand every `icicleStep` units, as long as the next number of the row.
    static let icicleStart: F = 9, icicleStep: F = 25
    static let icicleLengths: [F] = [20, 46, 30, 58, 24, 40, 52, 28, 36, 60, 22, 44]

    static func swag(_ u: F, _ top: F, _ sag: F) -> F { top + sag * (1 - (2 * u - 1) * (2 * u - 1)) }

    /// Every light of a form along a width `w`, with the string's top at `top`.
    static func points(_ style: Int, w: F, s: F, top: F) -> [Point] {
        var list: [Point] = []
        var idx = 0
        func swags(span: F, n: Int, _ at: (F, F, Int) -> (F, F)) {
            var x0 = -span * 0.3
            while x0 < w {
                for b in 0..<n {
                    let u = (F(b) + 0.5) / F(n)
                    let p = at(x0, u, idx)
                    list.append(Point(x: p.0, y: p.1, kind: style == warm ? .bulb : .small, colour: 0, idx: idx))
                    idx += 1
                }
                x0 += span
            }
        }
        switch style {
        case warm: swags(span: 230 * s, n: 5) { x0, u, _ in (x0 + u * 230 * s, swag(u, top + 1, 22 * s)) }
        case small: swags(span: 200 * s, n: 10) { x0, u, _ in (x0 + u * 200 * s, swag(u, top + 3 * s, 18 * s) + 1.5 * s) }
        case garland: swags(span: 260 * s, n: 7) { x0, u, i in (x0 + u * 260 * s, swag(u, top + 5 * s, 24 * s) + F(3 + i * 7 % 5) * s) }
        case icicles:
            var x = icicleStart * s, n = 0
            while x < w {
                let len = icicleLengths[n % icicleLengths.count] * s
                var y = 9 * s
                while y <= len + 0.5 { list.append(Point(x: x, y: top + 2 * s + y, kind: .tiny, colour: 0, idx: idx)); idx += 1; y += 9.5 * s }
                x += icicleStep * s; n += 1
            }
        case eaves:
            var wires: [[CGPoint]] = []
            return eavesPoints(w: w, s: s, top: top, twinklers: true, wires: &wires)
        case american:
            var x = 20 * s
            while x < w { list.append(Point(x: x, y: top + 3 * s, kind: .c9, colour: idx % americanColours.count, idx: idx)); idx += 1; x += americanStep * s }
        default: break
        }
        return list
    }

    // Cluster lights (klyngelys), as Danish houses have them round their windows: a thick band of many tiny warm
    // lights close together, burning steadily (WindowLights.swift lays them round the windows on the desktop).
    // clusterTwinkle: one light in so many sparkles in the string along the eaves (eavesPoints).
    static let clusterStep: F = 1.6
    static let clusterTwinkle = 11

    /// A number from 0 up to 1 from two whole numbers, the same every time (as Windows' `Hash01`).
    static func hash01(_ a: Int, _ b: Int) -> F {
        let a64 = Int64(a)
        var h = UInt32(truncatingIfNeeded: a64) &* 2654435761 ^ UInt32(truncatingIfNeeded: a64 >> 32) &* 40503 ^ UInt32(truncatingIfNeeded: b) &* 2246822519
        h ^= h >> 15; h = h &* 2246822507; h ^= h >> 13; h = h &* 3266489909; h ^= h >> 16
        return F(h & 0xFFFFFF) / F(0x1000000)
    }

    /// Three steady brightnesses (a light's colour picks one), so a string of steady lights is not flat.
    static func clusterLevel(_ variant: Int) -> F { variant == 0 ? 0.7 : variant == 1 ? 0.85 : 1 }

    /// The string along the eaves (style 7) is not a band: it is the warm white string along the eaves of a Danish
    /// house, hung by hand. It hangs in uneven swags between hooks at uneven distances, its lights are not evenly
    /// spaced, and from about half of them a crooked strand hangs down with one to five lights (like icicles, of
    /// every length). Everything comes from a hash of the light's number, so it looks the same every time it is
    /// drawn. `twinklers` picks the lights that sparkle (their own layers) or the steady ones (drawn once into the
    /// string's base); `wires` gets the wire and each strand as lines. (The owner turned down a dense band and then
    /// an even row on Windows: keep it random.)
    static let eavesTop: F = 4, eavesDeepest: F = 58

    static func eavesPoints(w: F, s: F, top: F, twinklers: Bool, wires: inout [[CGPoint]]) -> [Point] {
        // the hooks: 55 to 145 units apart, each a little higher or lower, and a swag of its own depth after it
        var hooks: [(x: F, y: F, sag: F)] = []
        var k = 0
        var hx = -30 * s
        while true {
            hooks.append((hx, top + (eavesTop + hash01(k, 11) * 3.5) * s, (1.5 + hash01(k, 12) * hash01(k, 13) * 12) * s))
            if hx > w + 30 * s { break }
            hx += (55 + hash01(k, 14) * 90) * s
            k += 1
        }
        func wireY(_ x: F) -> F {
            var i = 0
            while i < hooks.count - 2 && hooks[i + 1].x < x { i += 1 }
            let a = hooks[i], b = hooks[i + 1]
            let u = max(0, min(1, (x - a.x) / (b.x - a.x)))
            return a.y + (b.y - a.y) * u + a.sag * 4 * u * (1 - u)
        }
        var line: [CGPoint] = []
        var lx0 = -30 * s
        while lx0 <= w + 30 * s { line.append(CGPoint(x: lx0, y: wireY(lx0))); lx0 += 6 * s }
        wires.append(line)

        var list: [Point] = []
        var idx = 0
        k = 0
        var x = 4 * s
        while x < w + 20 * s {
            let lx = x, ly = wireY(x) + (hash01(k, 2) - 0.5) * 1.6 * s
            if (idx % clusterTwinkle == 0) == twinklers { list.append(Point(x: lx, y: ly, kind: .small, colour: 1 + Int(hash01(k, 3) * 2), idx: idx)) }
            idx += 1
            // a strand hangs from about half of them; most are short, a few are long
            let h = hash01(k, 4)
            if h >= 0.48 {
                let hh = (h - 0.48) / 0.52
                let n = 1 + Int(hh * hh * 4.99)
                var strand = [CGPoint(x: lx, y: ly)]
                var sx = lx, sy = ly
                let lean = (hash01(k, 5) - 0.5) * 2.4 * s
                for _ in 1...n {
                    // each step down is a little different, and the strand wanders a little sideways
                    sy += (6 + 4.5 * hash01(idx, 7)) * s
                    if sy > top + eavesDeepest * s { break }
                    sx += lean + (hash01(idx, 8) - 0.5) * 2.4 * s
                    strand.append(CGPoint(x: sx, y: sy))
                    if (idx % clusterTwinkle == 0) == twinklers { list.append(Point(x: sx, y: sy, kind: .small, colour: Int(hash01(idx, 6) * 3), idx: idx)) }
                    idx += 1
                }
                if strand.count > 1 { wires.append(strand) }
            }
            x += (7 + 13 * hash01(k, 1)) * s
            k += 1
        }
        return list
    }

    /// How brightly a light is lit (0.1 to 1). Warm white lights do not blink like the coloured ones: they glow,
    /// each breathing slowly at its own pace, and among the small ones one twinkles now and then.
    static func level(_ style: Int, _ idx: Int, _ time: Double) -> F {
        // the American string: the light runs along the row, a wave every seven bulbs or so
        if style == american { return 0.3 + 0.7 * (0.5 + 0.5 * F(sin(time * 2.4 - Double(idx) * 0.9))) }
        // a light along the eaves that sparkles: dimmer most of the time, and a short bright flash now and then
        if style == eaves {
            let p = max(0, sin(time * (0.9 + Double(idx * 29 % 13) * 0.11) + Double(idx) * 2.9))
            return 0.45 + 0.55 * F(pow(p, 6))
        }
        let a = sin(time * (0.5 + Double(idx * 37 % 10) * 0.05) + Double(idx) * 1.7)
        if style == warm { return 0.84 + 0.16 * F(a) }
        let tw = sin(time * (1.1 + Double(idx * 53 % 17) * 0.09) + Double(idx) * 2.3)
        return max(0.1, min(1, 0.8 + 0.18 * F(a) - (tw < -0.95 ? 0.4 : 0)))
    }

    private static func curve(_ g: CGContext, _ x0: F, _ span: F, _ top: F, _ sag: F) {
        g.beginPath()
        for k in 0...24 {
            let u = F(k) / 24, p = CGPoint(x: x0 + u * span, y: swag(u, top, sag))
            if k == 0 { g.move(to: p) } else { g.addLine(to: p) }
        }
        g.strokePath()
    }

    /// What never changes: the wire, the icicles' strands, the spruce with its hearts.
    static func drawBase(_ g: CGContext, _ style: Int, w: F, s: F, top: F) {
        g.setLineCap(.round)
        switch style {
        case warm, small:
            let bulbs = style == warm
            let span = (bulbs ? 230 : 200) * s, sag = (bulbs ? 22 : 18) * s, t = top + (bulbs ? 1 : 3 * s)
            g.setStrokeColor(C(36, 33, 30, 225)); g.setLineWidth((bulbs ? 2 : 1.3) * s)
            var x0 = -span * 0.3
            while x0 < w { curve(g, x0, span, t, sag); x0 += span }
        case icicles:
            g.line(C(36, 33, 30, 225), 1.7 * s, 0, top + 2 * s, w, top + 2 * s)
            var x = icicleStart * s, n = 0
            while x < w { g.line(C(44, 40, 36, 175), s, x, top + 2 * s, x, top + 2 * s + icicleLengths[n % icicleLengths.count] * s); x += icicleStep * s; n += 1 }
        case garland: drawSpruce(g, w: w, s: s, top: top)
        case american: g.line(C(22, 58, 34, 235), 2.4 * s, 0, top + 3 * s, w, top + 3 * s)
        case eaves:
            // a pale wire along the eaves and down each strand (white, as on a white house), then the steady lights
            var wires: [[CGPoint]] = []
            let steady = eavesPoints(w: w, s: s, top: top, twinklers: false, wires: &wires)
            g.setStrokeColor(C(226, 220, 206, 105)); g.setLineWidth(1.1 * s); g.setLineJoin(.round)
            for line in wires { g.addLines(between: line); g.strokePath() }
            for p in steady { drawPoint(g, p.x, p.y, p.kind, p.colour, clusterLevel(p.colour), s: s) }
        default: break
        }
    }

    /// A garland of spruce in swags: short needles in a few greens all along it, and a woven heart (julehjerte)
    /// hanging where two swags meet.
    private static func drawSpruce(_ g: CGContext, w: F, s: F, top base: F) {
        let span = 260 * s, sag = 24 * s, top = base + 5 * s
        let greens = [C(18, 62, 38), C(28, 84, 48), C(40, 104, 58), C(22, 72, 44)]
        var seed: UInt32 = 12345
        var x0 = -span * 0.3
        while x0 < w {
            // the branch itself, then the needles: densest in the middle of its thickness
            g.setStrokeColor(C(44, 34, 24)); g.setLineWidth(2.2 * s)
            curve(g, x0, span, top + 4 * s, sag)
            let steps = Int(span / (1.6 * s))
            g.setLineWidth(1.15 * s)
            for i in 0...steps {
                let u = F(i) / F(steps), x = x0 + u * span, y = swag(u, top, sag) + 4 * s
                for _ in 0..<3 {
                    seed = seed &* 1664525 &+ 1013904223
                    let a = F((seed >> 8) % 1000) / 1000 * .pi * 2
                    let len = (4.5 + F((seed >> 20) % 5)) * s, off = F(Int((seed >> 4) % 7) - 3) * 0.9 * s
                    g.setStrokeColor(greens[Int(seed >> 28) % greens.count])
                    g.move(to: CGPoint(x: x, y: y + off)); g.addLine(to: CGPoint(x: x + cos(a) * len, y: y + off + sin(a) * len * 0.75))
                    g.strokePath()
                }
            }
            x0 += span
        }
        x0 = -span * 0.3
        while x0 < w + span {
            g.line(C(190, 30, 40, 230), 1.1 * s, x0, top + 3 * s, x0, top + 16 * s)
            drawWovenHeart(g, x0, top + 22 * s, 21 * s)
            x0 += span
        }
    }

    /// A Danish woven paper heart, red and white: the heart's shape in red, with the weave as white squares on the
    /// slant inside it.
    private static func drawWovenHeart(_ g: CGContext, _ cx: F, _ cy: F, _ size: F) {
        let r = size / 4
        let heart = CGMutablePath()
        heart.addArc(center: CGPoint(x: cx - r, y: cy), radius: r, startAngle: .pi, endAngle: 2 * .pi, clockwise: false)
        heart.addArc(center: CGPoint(x: cx + r, y: cy), radius: r, startAngle: .pi, endAngle: 2 * .pi, clockwise: false)
        heart.addLine(to: CGPoint(x: cx, y: cy + 2.5 * r))
        heart.closeSubpath()
        g.addPath(heart); g.setFillColor(C(204, 32, 44)); g.fillPath()
        g.saveGState()
        g.addPath(heart); g.clip()
        g.translateBy(x: cx, y: cy + 0.55 * r); g.rotate(by: .pi / 4)
        let cell = r * 0.7
        g.setFillColor(C(250, 246, 240))
        for i in -2..<2 { for j in -2..<2 where (i + j) & 1 == 0 { g.fill(CGRect(x: F(i) * cell, y: F(j) * cell, width: cell, height: cell)) } }
        g.restoreGState()
        g.addPath(heart); g.setStrokeColor(C(120, 14, 24, 150)); g.setLineWidth(max(1, size / 22)); g.strokePath()
    }

    private static func glow(_ g: CGContext, _ cx: F, _ cy: F, _ r: F, _ c: CGColor) {
        let clear = c.copy(alpha: 0) ?? c
        g.drawRadialGradient(CGGradient(colorsSpace: nil, colors: [c, clear] as CFArray, locations: [0, 1])!,
                             startCenter: CGPoint(x: cx, y: cy), startRadius: 0, endCenter: CGPoint(x: cx, y: cy), endRadius: r, options: [])
    }

    /// One light, lit `br` (0.1 to 1). A bulb hangs from (x, y) on the wire; a small light sits at (x, y).
    static func drawPoint(_ g: CGContext, _ x: F, _ y: F, _ kind: Kind, _ colour: Int, _ br: F, s: F) {
        func a(_ v: F) -> Int { Int(max(0, min(255, v))) }
        switch kind {
        case .bulb:
            let w = 7 * s, h = 11 * s, k = 0.55 + 0.45 * br
            glow(g, x, y + 10 * s, 14 * s, C(255, 184, 92, a(150 * br)))
            g.fillRect(C(44, 40, 34), x - 2.5 * s, y, 5 * s, 4 * s)
            g.fillEllipse(C(a(255 * k), a(226 * k), a(170 * k)), x - w / 2, y + 3 * s, w, h)
            g.fillEllipse(C(255, 255, 248, a(175 * br)), x - w / 4, y + 5 * s, w / 3, h / 3)
        case .c9:
            // a large bulb in its socket on the cord, pointing down
            let col = americanColours[colour % americanColours.count].components ?? [1, 1, 1, 1]
            let w = 9.5 * s, h = 15 * s, k = 0.42 + 0.58 * br
            glow(g, x, y + 12 * s, 16 * s, CGColor(srgbRed: col[0], green: col[1], blue: col[2], alpha: 165 * br / 255))
            g.fillRect(C(24, 66, 40), x - 3 * s, y - 1 * s, 6 * s, 6 * s)
            g.fillEllipse(CGColor(srgbRed: col[0] * k, green: col[1] * k, blue: col[2] * k, alpha: 1), x - w / 2, y + 4 * s, w, h)
            g.fillEllipse(C(255, 255, 255, a(185 * br)), x - w / 3.4, y + 6.5 * s, w / 3, h / 3.4)
        case .cluster:
            // a tiny warm light: a golden glow round a small bright core (the band of them makes the light)
            glow(g, x, y, 7.5 * s, C(255, 170, 60, a(80 * br)))
            glow(g, x, y, 3 * s, C(255, 212, 128, a(220 * br)))
            let rc = 0.95 * s
            g.fillEllipse(C(255, 246, 214, a(255 * (0.55 + 0.45 * br))), x - rc, y - rc, 2 * rc, 2 * rc)
        case .small, .tiny:
            let f: F = kind == .tiny ? 0.82 : 1
            glow(g, x, y, 8.5 * s * f, C(255, 178, 88, a(125 * br)))
            glow(g, x, y, 4.2 * s * f, C(255, 216, 150, a(215 * br)))
            let r = 1.6 * s * f
            g.fillEllipse(C(255, 247, 226, a(255 * (0.5 + 0.5 * br))), x - r, y - r, 2 * r, 2 * r)
        }
    }

    /// How large a light's own picture must be to hold its glow, and where the light sits in it (a bulb hangs
    /// from that point, a small light is round it).
    static func box(_ kind: Kind, s: F) -> (w: F, h: F, ax: F, ay: F) {
        switch kind {
        case .bulb: let ax = ceil(14 * s) + 2, ay = ceil(4 * s); return (2 * ax, ay + ceil(24 * s) + 3, ax, ay)
        case .c9: let ax = ceil(16 * s) + 2, ay = ceil(4 * s) + 1; return (2 * ax, ay + ceil(28 * s) + 3, ax, ay)
        case .cluster: let a = ceil(7.5 * s) + 2; return (2 * a, 2 * a, a, a)
        case .small, .tiny: let a = ceil(8.5 * s) + 2; return (2 * a, 2 * a, a, a)
        }
    }

    /// --lys-test=DIR: every form of the string under each other in one picture on a night sky (julelys.png), as
    /// they look on a screen 2560 points wide. Nothing is shown on the screen. (The coloured string is drawn by the
    /// overlay itself, so its row shows only its name.)
    static func test(dir: String) {
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let w: F = 2560, s: F = 1440 / 1080, rowH: F = 190
        guard let img = renderImage(width: w, height: rowH * F(count - 1), scale: 1, { g in
            for style in 1..<count {
                let y0 = rowH * F(style - 1)
                let sky = CGGradient(colorsSpace: nil, colors: [C(14, 22, 48), C(30, 44, 80)] as CFArray, locations: [0, 1])!
                g.saveGState()
                g.clip(to: CGRect(x: 0, y: y0, width: w, height: rowH))
                g.drawLinearGradient(sky, start: CGPoint(x: 0, y: y0), end: CGPoint(x: 0, y: y0 + rowH), options: [])
                drawBase(g, style, w: w, s: s, top: y0)
                for p in points(style, w: w, s: s, top: y0) { drawPoint(g, p.x, p.y, p.kind, p.colour, level(style, p.idx, 3), s: s) }
                g.restoreGState()
                g.saveGState()
                g.translateBy(x: 0, y: y0 + rowH); g.scaleBy(x: 1, y: -1)
                let line = CTLineCreateWithAttributedString(NSAttributedString(string: "\(style + 1). \(names[style])",
                    attributes: [.font: NSFont.systemFont(ofSize: 26, weight: .semibold), .foregroundColor: NSColor.white]))
                g.textPosition = CGPoint(x: 34, y: 24)
                CTLineDraw(line, g)
                g.restoreGState()
            }
        }) else { return }
        try? NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?
            .write(to: URL(fileURLWithPath: dir).appendingPathComponent("julelys.png"))
    }
}
