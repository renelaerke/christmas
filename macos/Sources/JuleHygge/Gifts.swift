import AppKit
import QuartzCore

/// A gift Santa has dropped (Christmas theme only), as src/Gifts.cs on Windows: it sails down under a small
/// parachute, lies on the snow, and is picked up by a nisse, pushed along by the plow, or fades away after a while.
/// `x` and `y` are global, in the screens' own points with y down, as Santa's place is.
final class GiftDrop {
    enum State { case falling, lying, pushed, gone }
    var x: F = 0, y: F = 0, vx: F = 0, vy: F = 0, age: F = 0, rest: F = 0   // rest: seconds it has been lying
    var state = State.falling
    var colour = 0
    weak var on: ScreenOverlay?   // the screen it falls over and lands on
    weak var wanted: Nisse?       // the nisse on its way to fetch it
    /// How long a gift may lie before it is gone (it fades over the last two seconds), and how many may lie on a screen.
    static let patience: F = 120, fadeTime: F = 2
    static let mostLying = 5
    var alpha: F { state == .lying ? max(0, min(1, (Self.patience - rest) / Self.fadeTime)) : 1 }

    func release() {
        if let w = wanted, w.fetch === self { w.fetch = nil }
        wanted = nil
    }
}

extension Controller {
    var christmas: Bool { theme == .jul }

    /// Called when Santa sets out: he will drop one to three gifts, somewhere over the screens.
    func planGifts(minX: F, maxX: F, virtual: Bool) {
        giftPlaces.removeAll()
        guard christmas, !virtual else { return }
        for _ in 0..<Int.random(in: 1...3) { giftPlaces.append(minX + (0.12 + 0.76 * R()) * (maxX - minX)) }
    }

    /// While Santa flies: a gift is let go where he passes one of the places, from the sack at the back of the sleigh.
    private func dropGifts() {
        for i in stride(from: giftPlaces.count - 1, through: 0, by: -1) where (santaX - giftPlaces[i]) * santaDir >= 0 {
            giftPlaces.remove(at: i)
            let x = santaX - santaDir * 74 * santaScale * 1.1, y = santaY - 40 * santaScale
            // (between two screens nobody would see it)
            guard let over = overlays.first(where: { !$0.isVirtual && x >= $0.screenBounds.minX && x < $0.screenBounds.maxX && y < $0.screenBounds.maxY }) else { continue }
            let gift = GiftDrop()
            gift.x = x; gift.y = y
            gift.vx = santaDir * santaSpeed * 0.35; gift.vy = 20 * over.S
            gift.on = over
            gift.colour = Int.random(in: 0..<ScreenOverlay.gifts.count)
            gifts.append(gift)
            ErrorLog.debug("santa dropped a gift at x=\(Int(x))")
        }
    }

    /// JULE_GIFTS=N (for testing): N gifts sail down over the primary screen right after start, without Santa.
    func testGifts() {
        guard let n = Int(ProcessInfo.processInfo.environment["JULE_GIFTS"] ?? ""), n > 0, christmas,
              let primary = overlays.first(where: { $0.isPrimary && !$0.isVirtual }) else { return }
        let b = primary.screenBounds
        for i in 0..<n {
            let gift = GiftDrop()
            gift.x = b.minX + b.width * F(i + 1) / F(n + 1); gift.y = b.minY + b.height * 0.72
            gift.vy = 20 * primary.S
            gift.on = primary
            gift.colour = i
            gifts.append(gift)
        }
    }

    func updateGifts(_ dt: F) {
        if santaActive && christmas { dropGifts() }
        for i in stride(from: gifts.count - 1, through: 0, by: -1) {
            let gift = gifts[i]
            guard gift.state != .gone, let on = gift.on, overlays.contains(where: { $0 === on }), christmas else {
                gift.release(); gifts.remove(at: i); continue
            }
            let s = on.S
            gift.age += dt
            switch gift.state {
            case .falling:
                // under the parachute: the push Santa gave it dies away, the wind takes it a little, and it sways
                gift.vx += (wind * s * 0.12 - gift.vx) * min(1, dt * 1.6)
                gift.vy += (58 * s - gift.vy) * min(1, dt * 2.5)
                gift.x += (gift.vx + cos(gift.age * 2.3) * 14 * s) * dt
                gift.y += gift.vy * dt
                let b = on.screenBounds
                gift.x = max(b.minX + 24 * s, min(b.maxX - 24 * s, gift.x))
                if gift.y >= b.minY + on.groundTop(gift.x - b.minX) {
                    gift.state = .lying
                    gift.rest = 0
                    // never more than a handful lying about on a screen: the oldest makes room
                    // (those already fading away are not counted, and not asked again)
                    let lying = gifts.filter { $0.on === on && $0.state == .lying && $0.rest < GiftDrop.patience - GiftDrop.fadeTime }
                    if lying.count > GiftDrop.mostLying, let oldest = lying.filter({ $0 !== gift }).max(by: { $0.rest < $1.rest }) {
                        oldest.rest = GiftDrop.patience - GiftDrop.fadeTime
                    }
                    ErrorLog.debug("gift landed at x=\(Int(gift.x)) (\(lying.count) lying on that screen)")
                }
            case .lying:
                gift.rest += dt
                if gift.rest >= GiftDrop.patience { gift.release(); gifts.remove(at: i) }
            default: break
            }
        }
    }
}

extension ScreenOverlay {
    /// Where something lands on this screen: the top of the pile (or the ground) at x, in this screen's points.
    func groundTop(_ x: F) -> F { groundY - heapAt(max(0, min(W - 1, x))) }

    private var giftScale: F { S * 1.25 }

    /// A lying gift goes to the nearest nisse that is free to fetch it and has no gift already. The children's
    /// place is left alone: a gift there is not fetched, and no nisse goes through it for one on the other side.
    func sendForGifts() {
        guard !c.gifts.isEmpty else { return }
        let zone = playZone()
        let nisserOn = cfg.nisser && c.theme.hasNisser
        for gift in c.gifts where gift.on === self {
            if let w = gift.wanted, w.fetch !== gift || !nisser.contains(where: { $0 === w }) { gift.wanted = nil }
            guard gift.state == .lying, gift.wanted == nil, nisserOn, c.christmas else { continue }
            let gx = gift.x - screenBounds.minX
            if let z = zone, gx > z.left - 12 * S && gx < z.right + 12 * S { continue }
            var best: Nisse?
            var carrying = 0, busy = 0, beyond = 0
            for n in nisser {
                if n.carriesGift { carrying += 1; continue }
                if n.fetch != nil || n.state == 2 || n.magic > 0 || n.meetTimer > 0 || n.entering || n.leaving || n.crossing { busy += 1; continue }
                if let z = zone, (n.x < z.left) != (gx < z.left) { beyond += 1; continue }
                if best == nil || abs(n.x - gx) < abs(best!.x - gx) { best = n }
            }
            guard let best else {
                if Int(c.time / 5) != Int((c.time - 0.06) / 5) {
                    ErrorLog.debug("gift at x=\(Int(gx)) waits: of \(nisser.count) nisser \(carrying) carry one already, \(busy) are busy, \(beyond) are beyond the children")
                }
                continue
            }
            best.fetch = gift
            gift.wanted = best
        }
    }

    /// A nisse on its way to a gift: it walks straight there, a little faster than it strolls, and picks it up.
    /// False when it has given the gift up (it is gone, the plow took it, or the nisse is leaving the screen).
    func fetchGift(_ n: Nisse, _ dt: F) -> Bool {
        guard let gift = n.fetch else { return false }
        if gift.state != .lying || gift.on !== self || n.leaving || n.crossing || n.entering || n.carriesGift || !c.gifts.contains(where: { $0 === gift }) {
            if gift.wanted === n { gift.wanted = nil }
            n.fetch = nil
            return false
        }
        let gx = gift.x - screenBounds.minX
        n.t += dt
        if n.t > 200 * .pi { n.t -= 200 * .pi }
        if abs(gx - n.x) > 10 * S {
            n.state = 0
            n.dir = gx > n.x ? 1 : -1
            n.x += n.dir * n.speed * 1.3 * dt
            n.walkPhase += dt * n.speed * 1.3 / (4.5 * S)
            return true
        }
        n.carriesGift = true
        n.giftIndex = gift.colour % Self.gifts.count
        n.gift = Self.gifts[n.giftIndex]
        n.refreshVariant()
        gift.state = .gone
        gift.wanted = nil
        n.fetch = nil
        n.state = 1            // it stands a moment with it before it walks on
        n.stateTimer = 1.2
        ErrorLog.debug("nisse picked up a gift at x=\(Int(n.x))")
        return true
    }

    /// The plow does not drive through a gift that lies in its way: the gift is taken along before the blade until
    /// the plow has left this screen.
    func plowGifts() {
        guard !c.gifts.isEmpty else { return }
        let sc = S * plowScale
        let here = plowOnScreen
        let blade = plowX + plowDir * 72 * sc
        var pushed = 0
        for gift in c.gifts where gift.on === self {
            let gx = gift.x - screenBounds.minX
            if gift.state == .lying && here && (blade - gx) * plowDir >= 0 && (blade - gx) * plowDir < 46 * sc {
                gift.state = .pushed
                gift.release()
                ErrorLog.debug("the plow takes a gift along from x=\(Int(gx))")
            }
            guard gift.state == .pushed else { continue }
            if !here { gift.state = .gone; continue }
            gift.x = screenBounds.minX + blade + plowDir * (12 + F(pushed) * 11) * sc
            pushed += 1
        }
    }

    // ---------------------------------------------------------------- drawing
    /// A gift's picture: the box with its ribbon and bow, as the ones the nisser carry, a little larger.
    private func giftImage(_ colour: Int) -> CGImage? {
        let k = ((colour % Self.gifts.count) + Self.gifts.count) % Self.gifts.count
        if let img = giftImages[k] { return img }
        let s = giftScale, side = ceil(15 * s) + 2
        let img = renderImage(width: side, height: side, scale: backingScale) { g in
            let x = 2 * s, y = 4.5 * s, w = 11 * s, h = 10 * s
            g.setFillColor(Self.gifts[k]); g.fill(CGRect(x: x, y: y, width: w, height: h))
            g.setFillColor(C(0, 0, 0, 46)); g.fill(CGRect(x: x, y: y + h * 0.72, width: w, height: h * 0.28))
            g.setStrokeColor(Self.gold); g.setLineWidth(1.7 * s)
            g.move(to: CGPoint(x: x + w / 2, y: y)); g.addLine(to: CGPoint(x: x + w / 2, y: y + h))
            g.move(to: CGPoint(x: x, y: y + h / 2)); g.addLine(to: CGPoint(x: x + w, y: y + h / 2))
            g.strokePath()
            g.strokeEllipse(in: CGRect(x: x + w / 2 - 3.3 * s, y: y - 3.2 * s, width: 3.2 * s, height: 3.2 * s))
            g.strokeEllipse(in: CGRect(x: x + w / 2 + 0.1 * s, y: y - 3.2 * s, width: 3.2 * s, height: 3.2 * s))
        }
        giftImages[k] = img
        return img
    }

    /// The parachute: a white canopy with red panels and its three lines down to the box. Drawn once, hanging
    /// straight; the sway is a turn of its layer about the box's top.
    private var parachuteImage: CGImage? {
        if let p = parachute { return p }
        let s = giftScale, half = 15 * s, w = 2 * half + 4, h = 10 * s + 21 * s + 4 * s
        let img = renderImage(width: w, height: h, scale: backingScale) { g in
            let cx = w / 2, cy = 10 * s, boxTop = cy + 21 * s
            g.setStrokeColor(C(235, 235, 240, 200)); g.setLineWidth(max(1, 0.7 * s))
            for (fx, tx, ty) in [(-0.9, -4, 4), (0.0, 0, 3), (0.9, 4, 4)] as [(F, F, F)] {
                g.move(to: CGPoint(x: cx + half * fx, y: cy)); g.addLine(to: CGPoint(x: cx + tx * s, y: boxTop + ty * s))
            }
            g.strokePath()
            // (half an ellipse, 10 high: a curve whose handles stand 4/3 of that above its ends)
            let canopy = CGMutablePath()
            canopy.move(to: CGPoint(x: cx - half, y: cy))
            canopy.addCurve(to: CGPoint(x: cx + half, y: cy), control1: CGPoint(x: cx - half, y: cy - 13.3 * s), control2: CGPoint(x: cx + half, y: cy - 13.3 * s))
            canopy.closeSubpath()
            g.addPath(canopy); g.setFillColor(C(250, 250, 252, 245)); g.fillPath()
            g.saveGState()
            g.addPath(canopy); g.clip()
            g.setFillColor(withAlpha(Self.santaRed, 240))
            for k in stride(from: -2, through: 2, by: 2) { g.fill(CGRect(x: cx + (F(k) - 0.5) * half * 0.4, y: cy - 10 * s, width: half * 0.4, height: 10 * s)) }
            g.restoreGState()
        }
        parachute = img
        return img
    }

    /// The gifts over and on this screen: the ones sailing down under their parachutes, the ones lying on the snow
    /// (fading when their time is up) and the ones the plow pushes before it. One layer each (and one for the
    /// parachute), moved by the frame timer like everything else.
    func renderGifts() {
        var seen = Set<ObjectIdentifier>()
        let s = giftScale
        for gift in c.gifts where gift.on === self && gift.state != .gone {
            let id = ObjectIdentifier(gift)
            seen.insert(id)
            let layers = giftLayers[id] ?? {
                func make() -> CALayer {
                    let l = CALayer()
                    l.actions = ["position": NSNull(), "bounds": NSNull(), "contents": NSNull(), "transform": NSNull(), "hidden": NSNull(), "opacity": NSNull()]
                    giftLayer.addSublayer(l)
                    return l
                }
                let pair = (box: make(), chute: make())
                pair.box.contents = giftImage(gift.colour)
                pair.chute.contents = parachuteImage
                giftLayers[id] = pair
                return pair
            }()
            let x = gift.x - screenBounds.minX
            var y = gift.y - screenBounds.minY
            if gift.state != .falling {
                // on the snow, sunk a little into it (before the plow: on the snow it pushes)
                y = groundTop(x) + 1.5 * S - (gift.state == .pushed ? plowPileHeight * S * plowScale * 0.5 : 0)
            }
            let side = ceil(15 * s) + 2
            layers.box.bounds = CGRect(x: 0, y: 0, width: side, height: side)
            layers.box.position = CGPoint(x: x, y: H - (y - side / 2))
            layers.box.opacity = Float(gift.alpha)
            let falling = gift.state == .falling
            if layers.chute.isHidden == falling { layers.chute.isHidden = !falling }
            if falling {
                // the canopy over it, swinging a little with the sway (a turn about the top of the box)
                let half = 15 * s, cw = 2 * half + 4, ch = 35 * s
                let swing = sin(gift.age * 2.3) * 0.16
                layers.chute.bounds = CGRect(x: 0, y: 0, width: cw, height: ch)
                layers.chute.anchorPoint = CGPoint(x: 0.5, y: 0)
                layers.chute.position = CGPoint(x: x, y: H - (y - 15 * s + 4 * s))   // (its lines end 4 into the box)
                layers.chute.setAffineTransform(CGAffineTransform(rotationAngle: -swing * 0.7))
            }
        }
        for (id, pair) in giftLayers where !seen.contains(id) {
            pair.box.removeFromSuperlayer(); pair.chute.removeFromSuperlayer()
            giftLayers[id] = nil
        }
    }
}
