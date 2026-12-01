import AppKit

typealias F = CGFloat

func R() -> F { F.random(in: 0..<1) }

/// sRGB color from 0–255 components (same argument order as GDI+ Color.FromArgb(r, g, b) with alpha last).
func C(_ r: Int, _ g: Int, _ b: Int, _ a: Int = 255) -> CGColor {
    CGColor(srgbRed: F(r) / 255, green: F(g) / 255, blue: F(b) / 255, alpha: F(max(0, min(255, a))) / 255)
}

func withAlpha(_ c: CGColor, _ a: Int) -> CGColor { c.copy(alpha: F(max(0, min(255, a))) / 255) ?? c }

func shade(_ c: CGColor, _ f: F) -> CGColor {
    let p = c.converted(to: CGColorSpace(name: CGColorSpace.sRGB)!, intent: .defaultIntent, options: nil)?.components ?? [0, 0, 0, 1]
    return CGColor(srgbRed: min(1, p[0] * f), green: min(1, p[1] * f), blue: min(1, p[2] * f), alpha: p.count > 3 ? p[3] : 1)
}

enum JuleClock {
    /// Sæt miljøvariablen JULE_DATE=2026-12-10 for at teste julekalender og snemand på en anden dato.
    static var today: Date {
        if let s = ProcessInfo.processInfo.environment["JULE_DATE"], let d = parse(s) { return d }
        return Calendar.current.startOfDay(for: Date())
    }

    static func parse(_ s: String) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        guard let d = f.date(from: s) else { return nil }
        return Calendar.current.startOfDay(for: d)
    }

    static func format(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: d)
    }

    static func parts(_ d: Date) -> (year: Int, month: Int, day: Int) {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return (c.year!, c.month!, c.day!)
    }

    static func make(_ y: Int, _ m: Int, _ d: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: y, month: m, day: d))!
    }

    static func days(from a: Date, to b: Date) -> Int {
        Calendar.current.dateComponents([.day], from: a, to: b).day ?? 0
    }
}

/// One app per settings file (see main.swift): an exclusive flock on "<settings file>.lock", held until the process
/// exits. The file stays; only the lock on it matters, and it cannot be left behind: the kernel drops it when the
/// process ends in any way (quit, crash, kill -9, shutdown). It is not handed on to the supervisor's child (O_CLOEXEC).
enum SingleInstance {
    nonisolated(unsafe) private static var fd: Int32 = -1

    /// True when this process now holds the lock. A copy that is busy quitting (the old supervisor right after an
    /// update, which starts the new version 1.5 s later) is given up to 3 s to let go.
    static func acquire() -> Bool {
        let url = Settings.fileURL.appendingPathExtension("lock")
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        fd = open(url.path, O_RDWR | O_CREAT | O_CLOEXEC, 0o644)
        if fd < 0 { ErrorLog.write("enkelt-kopi: kan ikke åbne \(url.path) (\(errno))"); return true }   // the bundle id checks still apply
        let until = Date().addingTimeInterval(3)
        // Only "another process holds it" keeps this copy out. Any other failure (a file system without flock)
        // lets it start: a broken lock must never mean that nothing starts.
        while flock(fd, LOCK_EX | LOCK_NB) != 0 {
            guard errno == EWOULDBLOCK else { ErrorLog.write("enkelt-kopi: flock fejlede (\(errno)); starter alligevel"); return true }
            if Date() > until { close(fd); fd = -1; return false }
            usleep(100_000)
        }
        return true
    }
}

/// Repairs an installation left with several copies: before 2026-12-01 every start of every copy registered that copy
/// as a login item (Controller.migrateAutostart), so a reboot started all of them, and those old builds know nothing
/// of SingleInstance. The installed app (Controller.isInstalled) therefore looks for every other JuleHygge copy, asks
/// each to take away its own login item (`--unregister-login`, which every build with the bug has; a binary without
/// it is never run, since it would start a whole app) and quits the ones running on the same settings file as this one (a
/// copy started with its own JULE_SETTINGS is a deliberate test and is left running). Then it makes sure it has the login item
/// itself. It runs at start and again after 20 s and 90 s, because at login the old copies start in no fixed order.
enum CopyRepair {
    static func start(_ cfg: Settings) {
        guard Controller.isInstalled else { return }
        for delay in [0.5, 20, 90] {
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + delay) { pass(cfg) }
        }
    }

    private static func pass(_ cfg: Settings) {
        let me = Bundle.main.bundleURL.standardizedFileURL.path
        var running = NSWorkspace.shared.runningApplications.filter { app in
            guard let id = app.bundleIdentifier, id.hasPrefix("dk.julehygge.JuleHygge"), !id.hasPrefix("dk.julehygge.JuleHygge.Camera"),
                  let url = app.bundleURL?.standardizedFileURL.path else { return false }
            return url != me
        }
        // copies with the real bundle id that macOS knows of, running or not (an old download, build/, ~/Applications)
        var copies = Set(NSWorkspace.shared.urlsForApplications(withBundleIdentifier: "dk.julehygge.JuleHygge").map { $0.standardizedFileURL.path })
        copies.formUnion(running.compactMap { $0.bundleURL?.standardizedFileURL.path })
        copies.remove(me)
        // JULE_REPAIR_SCOPE=FOLDER (tests): only copies inside that folder are touched
        if let scope = ProcessInfo.processInfo.environment["JULE_REPAIR_SCOPE"], !scope.isEmpty {
            copies = copies.filter { $0.hasPrefix(scope) }
            running = running.filter { $0.bundleURL?.standardizedFileURL.path.hasPrefix(scope) == true }
        }
        for path in copies.sorted() {
            let bin = path.hasSuffix(".app") ? path + "/Contents/MacOS/JuleHygge" : path
            guard let data = FileManager.default.contents(atPath: bin), data.range(of: Data("--unregister-login".utf8)) != nil else { continue }
            let p = Process()
            p.executableURL = URL(fileURLWithPath: bin)
            p.arguments = ["--unregister-login"]
            p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
            do { try p.run(); p.waitUntilExit() } catch { continue }
            ErrorLog.debug("kopier: login-emnet fjernet for \(path)")
        }
        let mine = Settings.fileURL.standardizedFileURL.path
        for app in running where settingsPath(of: app.processIdentifier) == mine {
            quit(app)
        }
        if !copies.isEmpty || !running.isEmpty {
            ErrorLog.write("kopier: \(copies.count) andre kopier fundet, \(running.count) kørte; kun \(me) starter ved login")
        }
        // A copy with the same bundle id that took its login item away may have taken this copy's along.
        DispatchQueue.main.async { Controller.ensureAutostart(cfg) }
    }

    /// Quits a copy and its watcher: a normal quit first (the watcher then quits too), killed after 5 s.
    private static func quit(_ app: NSRunningApplication) {
        let pid = app.processIdentifier
        let watcher = parent(of: pid)
        let watcherIsItsOwn = watcher > 1 && executable(of: watcher) == executable(of: pid)
        let path = app.bundleURL?.path ?? "?"
        app.terminate()
        let until = Date().addingTimeInterval(5)
        while !app.isTerminated && Date() < until { usleep(200_000) }
        if !app.isTerminated {
            // the watcher would start the app again 5 s after a kill, so it goes first
            if watcherIsItsOwn { kill(watcher, SIGKILL) }
            app.forceTerminate()
        }
        ErrorLog.write("kopier: lukkede \(path) (pid \(pid))")
    }

    private static func parent(of pid: pid_t) -> pid_t {
        var info = kinfo_proc(), size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else { return 0 }
        return info.kp_eproc.e_ppid
    }

    private static func executable(of pid: pid_t) -> String {
        var buf = [CChar](repeating: 0, count: 4096)
        return proc_pidpath(pid, &buf, UInt32(buf.count)) > 0 ? String(cString: buf) : ""
    }

    /// The settings file a process runs on: its JULE_SETTINGS, else the real one (its environment, read as `ps -E`
    /// does). nil when it cannot be read, and then the copy is left alone.
    private static func settingsPath(of pid: pid_t) -> String? {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buf = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buf, &size, nil, 0) == 0 else { return nil }
        // argc, the executable path, then argv and the environment as C strings
        let key = Array("JULE_SETTINGS=".utf8)
        if let v = buf[..<size].split(separator: 0).first(where: { $0.starts(with: key) }), v.count > key.count {
            return URL(fileURLWithPath: String(decoding: v.dropFirst(key.count), as: UTF8.self)).standardizedFileURL.path
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/JuleHygge/settings.ini").standardizedFileURL.path
    }
}

/// Appends errors to ~/Library/Logs/JuleHygge.log (JULE_LOG overrides), capped so a repeating error cannot grow it forever.
enum ErrorLog {
    nonisolated(unsafe) static var written = 0

    static func write(_ msg: String) {
        guard written < 200 else { return }
        written += 1
        let url = ProcessInfo.processInfo.environment["JULE_LOG"].map { URL(fileURLWithPath: $0) }   // tests log inside the project
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/JuleHygge.log")
        let line = "\(JuleClock.format(Date())) \(msg)\n"
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close()
        } else {
            try? line.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    static func debug(_ msg: String) {
        if ProcessInfo.processInfo.environment["JULE_DEBUG"] == "1" { write("[debug] " + msg) }
    }
}

final class Flake {
    var x: F = 0, y: F = 0, r: F = 0, vy: F = 0, phase: F = 0, sway: F = 0, swaySpd: F = 0, rot: F = 0, rotSpd: F = 0
    var a = 0
    var crystal = false
    /// Which leaf this is, its shape and colour (autumn theme): an index into DotImages.leaves.
    var kind = 0
    /// Only some flakes land on window edges; the rest fall past them.
    var catches = false
}

/// One raindrop in autumn's storm.
struct RainDrop {
    var x: F, y: F, speed: F
}

final class Spark {
    var x: F = 0, y: F = 0, vx: F = 0, vy: F = 0, life: F = 0, max: F = 0, size: F = 0
    var gold = false, star = false
    /// New Year's rockets: a spark of a burst has its burst's colour (1… = Theme.confettiColours, 0 = gold or
    /// white as above), is slowed by the air (`drag`, per second) and falls with its own weight (`gravity`,
    /// negative = Santa's sparks' own). `holds`: it stays fully lit and only fades at the very end (the digits).
    var colour = 0, holds = false
    var drag: F = 0, gravity: F = -1
}

/// One of New Year's rockets on its way up, in global coordinates: it bursts when it reaches `burstY`.
final class Rocket {
    var x: F = 0, y: F = 0, vy: F = 0, burstY: F = 0, scale: F = 1, sway: F = 0, trail: F = 0
    var colour = 1
}

final class Nisse {
    var x: F = 0, dir: F = 1, speed: F = 0, walkPhase: F = 0, t: F = 0, stateTimer: F = 0, size: F = 1
    var state = 0           // 0 = går, 1 = står stille, 2 = vinker
    var carriesGift = false
    var variant = ""
    var entering = false, leaving = false, crossing = false
    var tunic = C(115, 120, 130), mitten = C(210, 30, 40), gift = C(40, 140, 70)
    var tunicIndex = 0, giftIndex = 0
    /// Who this walker is, where a theme's walkers are people who differ in more than their clothes (New Year's
    /// guests: skin, hair, hat, dress or jacket). It never changes, whatever is handed over at a meeting.
    let look = Int.random(in: 0..<8)
    /// Meeting another nisse: both stop face to face, and halfway through the gift changes hands
    /// (handed over, or swapped if both carry one). `meetWith` is set on one of the two only.
    var meetTimer: F = 0, meetCooldown: F = 0
    weak var meetWith: Nisse?
    /// Magic past the children's snowman: gone for `magic` seconds, then back at `magicTo`.
    /// `zoneBumps` counts the turns at the play zone since the last time.
    var magic: F = 0, magicTo: F = 0
    var zoneBumps = 0
    /// The gift Santa dropped that this nisse is on its way to pick up (see Gifts.swift).
    var fetch: GiftDrop?
    func refreshVariant() { variant = "\(tunicIndex)-\(carriesGift ? giftIndex : -1)" }
}

final class PlowBit {
    var x: F = 0, y: F = 0, vx: F = 0, vy: F = 0, life: F = 0, max: F = 0, size: F = 0
    var smoke = false
    /// Which leaf this is, when the plow is autumn's leaf collector (an index into DotImages.leaves).
    var kind = 0
}

// MARK: - GDI+-agtige tegnehjælpere (y-aksen peger nedad i alle tegnefunktioner)

extension CGContext {
    func fillEllipse(_ c: CGColor, _ x: F, _ y: F, _ w: F, _ h: F) {
        setFillColor(c); fillEllipse(in: CGRect(x: x, y: y, width: w, height: h))
    }

    func strokeEllipse(_ c: CGColor, _ width: F, _ x: F, _ y: F, _ w: F, _ h: F) {
        setStrokeColor(c); setLineWidth(width); strokeEllipse(in: CGRect(x: x, y: y, width: w, height: h))
    }

    func fillRect(_ c: CGColor, _ x: F, _ y: F, _ w: F, _ h: F) {
        setFillColor(c); fill(CGRect(x: x, y: y, width: w, height: h))
    }

    func line(_ c: CGColor, _ width: F, _ x1: F, _ y1: F, _ x2: F, _ y2: F, round: Bool = false) {
        setStrokeColor(c); setLineWidth(width); setLineCap(round ? .round : .butt)
        beginPath(); move(to: CGPoint(x: x1, y: y1)); addLine(to: CGPoint(x: x2, y: y2)); strokePath()
    }

    func fillPoly(_ c: CGColor, _ pts: [(F, F)]) {
        guard let f = pts.first else { return }
        setFillColor(c); beginPath(); move(to: CGPoint(x: f.0, y: f.1))
        for p in pts.dropFirst() { addLine(to: CGPoint(x: p.0, y: p.1)) }
        closePath(); fillPath()
    }

    func fill(_ c: CGColor, _ path: CGPath) { setFillColor(c); addPath(path); fillPath() }

    func stroke(_ c: CGColor, _ width: F, _ path: CGPath) {
        setStrokeColor(c); setLineWidth(width); setLineCap(.butt); setLineJoin(.round); addPath(path); strokePath()
    }

    func bezier(_ c: CGColor, _ width: F, _ x0: F, _ y0: F, _ x1: F, _ y1: F, _ x2: F, _ y2: F, _ x3: F, _ y3: F) {
        setStrokeColor(c); setLineWidth(width); setLineCap(.round)
        beginPath(); move(to: CGPoint(x: x0, y: y0))
        addCurve(to: CGPoint(x: x3, y: y3), control1: CGPoint(x: x1, y: y1), control2: CGPoint(x: x2, y: y2))
        strokePath()
    }

    /// Fills a path with a linear gradient between two points.
    func fillGradient(_ path: CGPath, _ c1: CGColor, _ c2: CGColor, from: CGPoint, to: CGPoint) {
        guard let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [c1, c2] as CFArray, locations: [0, 1]) else { return }
        saveGState(); addPath(path); clip()
        drawLinearGradient(g, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        restoreGState()
    }
}

extension CGMutablePath {
    func curve(_ x1: F, _ y1: F, _ x2: F, _ y2: F, _ x3: F, _ y3: F) {
        addCurve(to: CGPoint(x: x3, y: y3), control1: CGPoint(x: x1, y: y1), control2: CGPoint(x: x2, y: y2))
    }
    func to(_ x: F, _ y: F) { addLine(to: CGPoint(x: x, y: y)) }
    func start(_ x: F, _ y: F) { move(to: CGPoint(x: x, y: y)) }
}

func starPoints(_ cx: F, _ cy: F, _ outer: F, _ inner: F, _ rot: F = 0) -> [(F, F)] {
    (0..<10).map { i in
        let a = -F.pi / 2 + F(i) * F.pi / 5 + rot
        let r = i % 2 == 0 ? outer : inner
        return (cx + cos(a) * r, cy + sin(a) * r)
    }
}

/// Renders a small image (y-down drawing) at the given point size and pixel scale.
func renderImage(width: F, height: F, scale: F, _ draw: (CGContext) -> Void) -> CGImage? {
    let pw = max(1, Int(ceil(width * scale))), ph = max(1, Int(ceil(height * scale)))
    guard let ctx = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    ctx.translateBy(x: 0, y: F(ph)); ctx.scaleBy(x: scale, y: -scale)
    draw(ctx)
    return ctx.makeImage()
}

/// One Euro filter (Casiez et al., 2012): smooths a noisy signal strongly while it holds still and follows
/// quickly when it moves, by raising the cutoff frequency with the signal's speed. Used to keep the camera's hat,
/// beard and suit steady without making them lag behind the head.
struct OneEuro {
    /// Cutoff (Hz) while still: lower = steadier. `beta` raises it per unit of speed: higher = less lag when moving.
    var minCutoff: Double, beta: Double, dCutoff: Double = 1
    private var x: Double?, dx: Double = 0
    /// `dCutoff` smooths the speed estimate; kept low so tracking noise is not mistaken for movement.
    /// Tuned on a simulated head (±4 px noise at 30 fps): position (0.3, 0.02, 0.2) shakes ~60 % less than a
    /// plain 0.45 blend and lags 5 px instead of 12 px at 300 px/s.
    init(minCutoff: Double, beta: Double, dCutoff: Double = 0.2) { self.minCutoff = minCutoff; self.beta = beta; self.dCutoff = dCutoff }

    private static func alpha(_ cutoff: Double, _ dt: Double) -> Double { 1 / (1 + 1 / (2 * .pi * cutoff * dt)) }

    mutating func filter(_ v: Double, dt: Double) -> Double {
        guard let prev = x else { x = v; return v }
        let dt = dt > 0 ? dt : 1.0 / 30
        dx += Self.alpha(dCutoff, dt) * ((v - prev) / dt - dx)
        let next = prev + Self.alpha(minCutoff + beta * abs(dx), dt) * (v - prev)
        x = next
        return next
    }
    mutating func filter(_ v: CGFloat, dt: CGFloat) -> CGFloat { CGFloat(filter(Double(v), dt: Double(dt))) }
}
