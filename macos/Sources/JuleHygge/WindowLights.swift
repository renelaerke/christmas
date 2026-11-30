import AppKit
import QuartzCore

/// Cluster lights round the windows on the desktop, as Danish houses have them round their windows in December
/// (as src/LayerWindowLights.cs on Windows, an experiment there too). A thick band of tiny warm lights runs just
/// outside each window's frame (the same windows that carry snow: not fullscreen ones), hidden where a window in
/// front covers it (`Ledge.front`), and gone while the window is moved. The lights burn steadily, so each side of a
/// window is one picture in a layer of its own, drawn again only when the window or the windows in front of it
/// change. The layers lie under the window snow.
extension ScreenOverlay {
    /// How far outside the frame the band's middle runs, and how far a light may stray from it.
    private var frameOut: F { 4.5 * S }
    private var frameJitter: F { 3.4 * S }
    private var frameGlow: F { ceil(7.5 * S) + 2 }

    func refreshWindowLights() {
        var seen = Set<String>()
        if c.windowLightsOn && !isVirtual {
            // (a window that fills a screen, as a maximized one does, has no frame to light: Windows leaves maximized
            // windows out of the scan, macOS only full-screen ones)
            let screens = NSScreen.screens.map(\.visibleFrame.size)
            for l in c.ledgeList where !l.moving && !screens.contains(where: { l.settled.width >= $0.width * 0.95 && l.settled.height >= $0.height * 0.9 }) {
                // (where the window and the windows in front of it are: the picture is drawn again when this changes)
                var hasher = Hasher()
                for r in [l.settled] + l.front { hasher.combine(Int(r.minX)); hasher.combine(Int(r.minY)); hasher.combine(Int(r.maxX)); hasher.combine(Int(r.maxY)) }
                let place = hasher.finalize()
                for side in 0..<4 {
                    guard let box = frameSideBox(l.settled, side) else { continue }
                    let key = "\(l.id)-\(side)"
                    seen.insert(key)
                    if let a = frameArt[key], a.place == place, a.box == box { continue }
                    let layer = frameArt[key]?.layer ?? {
                        let n = CALayer()
                        n.actions = ["position": NSNull(), "bounds": NSNull(), "contents": NSNull(), "hidden": NSNull()]
                        frameLightLayer.addSublayer(n)
                        return n
                    }()
                    layer.contents = drawFrameSide(l, side, box)
                    layer.frame = CGRect(x: box.minX, y: H - box.maxY, width: box.width, height: box.height)
                    frameArt[key] = (layer, place, box)
                }
            }
        }
        for (key, a) in frameArt where !seen.contains(key) {
            a.layer.removeFromSuperlayer()
            frameArt[key] = nil
        }
    }

    /// The box (on this screen, y down) that one side's band and its glow can reach. The top and bottom take the
    /// corners. nil when it is not on this screen.
    private func frameSideBox(_ r: CGRect, _ side: Int) -> CGRect? {
        let o = frameOut, reach = frameJitter + frameGlow + 1
        let b: CGRect
        switch side {
        case 0: b = CGRect(x: r.minX - o - reach, y: r.minY - o - reach, width: r.width + 2 * (o + reach), height: 2 * reach)
        case 1: b = CGRect(x: r.minX - o - reach, y: r.maxY + o - reach, width: r.width + 2 * (o + reach), height: 2 * reach)
        case 2: b = CGRect(x: r.minX - o - reach, y: r.minY - o, width: 2 * reach, height: r.height + 2 * o)
        default: b = CGRect(x: r.maxX + o - reach, y: r.minY - o, width: 2 * reach, height: r.height + 2 * o)
        }
        let local = b.offsetBy(dx: -screenBounds.minX, dy: -screenBounds.minY).integral.intersection(CGRect(x: 0, y: 0, width: W, height: H))
        return local.isEmpty || local.width < 1 || local.height < 1 ? nil : local
    }

    /// One side's lights in a picture: a light every `clusterStep` along the frame, strayed a little both ways (the
    /// same each time, from the window's number), and left out where a window in front covers it.
    private func drawFrameSide(_ l: Ledge, _ side: Int, _ box: CGRect) -> CGImage? {
        let ax = frameGlow, S = self.S
        if frameLightImages.isEmpty {
            frameLightImages = (0..<3).compactMap { v in
                renderImage(width: 2 * ax, height: 2 * ax, scale: backingScale) { g in
                    LightStyles.drawPoint(g, ax, ax, .cluster, v, LightStyles.clusterLevel(v), s: S)
                }
            }
        }
        let images = frameLightImages
        let r = l.settled
        let o = frameOut, step = LightStyles.clusterStep * S, jit = frameJitter
        let ox = screenBounds.minX, oy = screenBounds.minY
        let across = side < 2
        let from = across ? r.minX - o : r.minY - o + step, to = across ? r.maxX + o : r.maxY + o - step * 0.5
        let line = side == 0 ? r.minY - o : side == 1 ? r.maxY + o : side == 2 ? r.minX - o : r.maxX + o
        // only the stretch that reaches this picture
        let picFrom = (across ? box.minX + ox : box.minY + oy) - ax, picTo = (across ? box.maxX + ox : box.maxY + oy) + ax
        let i0 = max(0, Int(floor((picFrom - from) / step)) - 1)
        let seed = l.id * 4 + side
        return renderImage(width: box.width, height: box.height, scale: backingScale) { g in
            var i = i0
            while true {
                let t = from + F(i) * step
                if t > to || t > picTo + step { break }
                let along = t + (LightStyles.hash01(seed, i * 3) - 0.5) * 0.8 * step
                let off = (LightStyles.hash01(seed, i * 3 + 1) - 0.5) * 2 * jit
                let gx = across ? along : line + off, gy = across ? line + off : along
                let hidden = l.front.contains { $0.minX - 1 <= gx && gx <= $0.maxX + 1 && $0.minY - 1 <= gy && gy <= $0.maxY + 1 }
                if !hidden, !images.isEmpty {
                    let v = min(2, Int(LightStyles.hash01(seed, i * 3 + 2) * 3))
                    g.draw(images[min(v, images.count - 1)], in: CGRect(x: gx - ox - box.minX - ax, y: gy - oy - box.minY - ax, width: 2 * ax, height: 2 * ax))
                }
                i += 1
            }
        }
    }
}
