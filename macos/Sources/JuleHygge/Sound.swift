import AVFoundation

/// Synthesized sound effects (the project has no sound files): Santa's sleigh bells with the
/// "Jingle Bells" chorus (James Lord Pierpont, 1857), "Deck the Halls" (Welsh traditional) or "We Wish You a
/// Merry Christmas" (English traditional), all public domain, and the snow plow's engine, scraping
/// and horn. One audio engine is shared and only runs while something is audible, so it costs nothing
/// the rest of the time.
///
/// **Nothing here may wait for the audio system on the main thread.** Starting an engine asks coreaudiod for the
/// output device, and when coreaudiod hangs that call does not return: on 2026-11-27 coreaudiod restarted and spun at
/// 100 % CPU, `engine.start()` ran inside the frame timer, and every animation stood still with the menu dead.
/// So the hub and its voices on the main thread only keep what each sound should do (on or off, volume, pan, speed),
/// and once per frame hand that over to an `AudioBackend`, which does every AVAudioEngine call on its own serial queue.
/// The backend retries a failed start (1 s, doubling to 30 s), is replaced when the output device goes away or its
/// engine stops on its own, and is replaced once more if a call has hung for 8 s. Sound may be late or silent then;
/// the snow never waits.
final class AudioHub {
    private var voices: [Voice] = []
    private var backend = AudioBackend(startAfter: 0)
    /// The engine is wanted while something plays and one second after; then it stops, so it costs nothing.
    private var engineOn = false
    private var quietSince: CFTimeInterval = 0
    /// True when the backend has been told that the engine is off, so a quiet frame need not tell it again.
    private var offSent = true
    /// Backends replaced because a call hung, still waiting for the audio system (at most one is left behind).
    private var stuck = 0
    private var stuckSince: CFTimeInterval = 0
    private var lastReplaced: CFTimeInterval = -10

    init() { wire(backend) }

    func voice(_ make: @escaping () -> AVAudioPCMBuffer?, loops: Bool, varispeed: Bool = false) -> Voice {
        let v = Voice(hub: self, id: voices.count, make: make, loops: loops, varispeed: varispeed)
        voices.append(v)
        return v
    }

    /// A voice has begun to play: the engine is wanted.
    fileprivate func wake() { engineOn = true; quietSince = 0 }

    /// Called once per frame after the voices were updated: ends finished one-shots, stops the engine one second
    /// after everything went quiet, and hands what should be heard to the backend.
    func idleCheck() {
        let now = CACurrentMediaTime()
        for v in voices { v.expire(now) }
        if voices.contains(where: { $0.playing }) { engineOn = true; quietSince = 0 }
        else if engineOn {
            if quietSince == 0 { quietSince = now }
            if now - quietSince > 1 { engineOn = false; quietSince = 0 }
        }
        watchdog(now)
        submit()
    }

    func stopAll() {
        for v in voices { v.halt() }
        engineOn = false
        quietSince = 0
        submit(force: true)
    }

    /// Where a looping voice is in its buffer: the backend's last reading, carried forward by the time since.
    fileprivate func position(of v: Voice, duration: Double) -> Double? {
        guard duration > 0, let (p, at) = backend.position(of: v.id) else { return nil }
        let now = CACurrentMediaTime()
        guard now - at < 0.5 else { return nil }
        return (p + (now - at) * Double(v.rate)).truncatingRemainder(dividingBy: duration)
    }

    private func submit(force: Bool = false) {
        if !engineOn && offSent && !force { return }
        offSent = !engineOn
        backend.submit(AudioBackend.Want(engineOn: engineOn, voices: voices.compactMap { $0.want }))
    }

    /// A call into the audio system that has not come back in 8 s is given up on: a fresh engine takes over, and the
    /// stuck one is dropped when (if) its call returns. Only one is left behind at a time, so a coreaudiod that hangs
    /// for good costs one waiting thread, not one per try.
    private func watchdog(_ now: CFTimeInterval) {
        guard let busy = backend.busyFor(now), busy > 8 else { return }
        guard stuck == 0 else { return }
        stuck += 1
        stuckSince = now - busy
        ErrorLog.write("sound: the audio system has not answered for \(Int(busy)) s; the frames go on, and a new audio engine is tried")
        replace(backend, startAfter: now, stuck: true)
    }

    private func wire(_ b: AudioBackend) {
        b.onLost = { [weak self] b, why in self?.lost(b, why) }
        b.onReturned = { [weak self] b in self?.returned(b) }
    }

    /// The backend's engine stopped by itself (device change, coreaudiod restarted): start over with a new engine.
    private func lost(_ b: AudioBackend, _ why: String) {
        guard b === backend else { return }
        let now = CACurrentMediaTime()
        // (never more than one new engine a second, should the device keep coming and going)
        let after = max(now, lastReplaced + 1)
        ErrorLog.write("sound: \(why); starting the audio engine again")
        replace(b, startAfter: after, stuck: false)
    }

    /// A backend that was given up on because it hung has got its answer at last.
    private func returned(_ b: AudioBackend) {
        guard b.wasStuck else { return }
        stuck = max(0, stuck - 1)
        ErrorLog.write("sound: the audio system answered again after \(Int(CACurrentMediaTime() - stuckSince)) s")
    }

    private func replace(_ old: AudioBackend, startAfter: CFTimeInterval, stuck: Bool) {
        old.wasStuck = stuck
        old.retire()
        lastReplaced = CACurrentMediaTime()
        backend = AudioBackend(startAfter: startAfter)
        wire(backend)
        offSent = false
        submit(force: true)
    }
}

/// One AVAudioEngine and its nodes. Every AVAudio call happens on `queue`; the main thread only hands over a `Want`
/// (the newest replaces one not yet applied) and reads positions back, under a lock that is never held across a call
/// into the audio system.
final class AudioBackend {
    struct VoiceWant {
        let id: Int
        let buffer: AVAudioPCMBuffer
        let loops: Bool
        let varispeed: Bool
        let on: Bool
        let volume: Float
        let pan: Float
        let rate: Float
        /// Counts the one-shot's plays: a new number means play it again from the start.
        let shot: Int
    }
    struct Want {
        let engineOn: Bool
        let voices: [VoiceWant]
    }

    private final class Node {
        let player = AVAudioPlayerNode()
        var varispeed: AVAudioUnitVarispeed?
        var buffer: AVAudioPCMBuffer?
        var started = false
        var shot = 0

        var position: Double? {
            guard started, let buffer, buffer.frameLength > 0, let node = player.lastRenderTime, node.isSampleTimeValid,
                  let t = player.playerTime(forNodeTime: node) else { return nil }
            let frames = Double(t.sampleTime) * buffer.format.sampleRate / t.sampleRate
            guard frames >= 0 else { return nil }
            return frames.truncatingRemainder(dividingBy: Double(buffer.frameLength)) / buffer.format.sampleRate
        }
    }

    /// Both called on the main queue.
    var onLost: ((AudioBackend, String) -> Void)?
    var onReturned: ((AudioBackend) -> Void)?
    /// Set by the hub (main thread) when this backend was replaced because a call hung.
    var wasStuck = false

    private let engine = AVAudioEngine()
    private let queue = DispatchQueue(label: "dk.julehygge.audio", qos: .userInitiated)
    private let lock = NSLock()
    // under `lock`
    private var pending: Want?
    private var queued = false
    private var busySince: CFTimeInterval = 0
    private var positions: [Int: (Double, CFTimeInterval)] = [:]
    private var retired = false
    // only on `queue`
    private var nodes: [Int: Node] = [:]
    private var running = false
    private var retryAt: CFTimeInterval
    private var failures = 0
    /// Once the engine is reported lost, this backend only waits to be retired.
    private var lostReported = false
    private var observer: NSObjectProtocol?

    init(startAfter: CFTimeInterval) {
        retryAt = startAfter
        // the engine stops by itself when the output device changes or goes away (and when coreaudiod restarts)
        observer = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self] _ in
            self?.reportLost("the audio device changed")
        }
    }

    deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }

    /// Main thread: what should be heard now. Never waits for the queue.
    func submit(_ want: Want) {
        lock.lock()
        pending = want
        let start = !queued && !retired
        queued = true
        lock.unlock()
        if start { queue.async { self.applyPending() } }
    }

    /// Main thread: how long the queue has been inside a call into the audio system (nil when it is not).
    func busyFor(_ now: CFTimeInterval) -> CFTimeInterval? {
        lock.lock(); defer { lock.unlock() }
        return busySince > 0 ? now - busySince : nil
    }

    /// Main thread: the voice's last measured place in its buffer and when it was measured.
    func position(of id: Int) -> (Double, CFTimeInterval)? {
        lock.lock(); defer { lock.unlock() }
        return positions[id]
    }

    /// Main thread: this backend is no longer used. Its engine is stopped on its own queue, whenever that is free.
    func retire() {
        lock.lock()
        retired = true
        pending = nil
        lock.unlock()
        if let observer { NotificationCenter.default.removeObserver(observer); self.observer = nil }
        queue.async {
            for n in self.nodes.values where n.started { n.player.stop() }
            if self.running { self.engine.stop() }
            self.running = false
            self.nodes.removeAll()
        }
    }

    private func reportLost(_ why: String) {
        DispatchQueue.main.async { self.onLost?(self, why) }
    }

    private func log(_ msg: String) {
        DispatchQueue.main.async { ErrorLog.write(msg) }
    }

    private func applyPending() {
        lock.lock()
        let want = pending
        pending = nil
        queued = false
        let gone = retired
        if want != nil && !gone { busySince = CACurrentMediaTime() }
        lock.unlock()
        guard let want, !gone else { return }
        apply(want)
        lock.lock()
        busySince = 0
        let nowRetired = retired
        lock.unlock()
        if nowRetired { DispatchQueue.main.async { self.onReturned?(self) } }
    }

    private func apply(_ want: Want) {
        let now = CACurrentMediaTime()
        guard !lostReported else { return }
        // coreaudiod can stop the engine without a notification reaching us
        if running && !engine.isRunning {
            running = false
            lostReported = true
            for n in nodes.values { n.started = false }
            reportLost("the audio engine stopped by itself")
            return
        }
        guard want.engineOn else {
            if running {
                for n in nodes.values where n.started { n.player.stop(); n.started = false }
                engine.stop()
                running = false
            }
            setPositions([:])
            return
        }
        for w in want.voices where w.on { _ = node(for: w) }
        if !running {
            guard want.voices.contains(where: { $0.on }), now >= retryAt else { return }
            do {
                try AudioFault.beforeStart()
                try engine.start()
                running = true
                if failures > 0 { log("sound: the audio engine started after \(failures) failed attempts") }
                failures = 0
                AudioFault.afterStart(engine, on: queue)
            } catch {
                failures += 1
                let wait = min(30, pow(2, Double(failures - 1)))
                retryAt = CACurrentMediaTime() + wait
                // the first failure and then every tenth, so a long outage does not fill the log
                if failures == 1 || failures % 10 == 0 {
                    log("sound: the audio engine did not start (attempt \(failures): \(error.localizedDescription)); trying again in \(Int(wait)) s")
                }
                return
            }
        }
        lock.lock(); let gone = retired; lock.unlock()
        guard !gone, engine.isRunning else { return }
        var measured: [Int: (Double, CFTimeInterval)] = [:]
        for w in want.voices {
            guard let n = nodes[w.id] else { continue }
            if w.on {
                n.player.volume = w.volume
                n.player.pan = max(-1, min(1, w.pan))
                n.varispeed?.rate = w.rate
                if w.loops {
                    if !n.started {
                        n.player.scheduleBuffer(w.buffer, at: nil, options: .loops)
                        n.player.play()
                        n.started = true
                    }
                    if let p = n.position { measured[w.id] = (p, CACurrentMediaTime()) }
                } else if w.shot != n.shot {
                    n.shot = w.shot
                    n.player.stop()
                    n.player.scheduleBuffer(w.buffer, at: nil, options: [])
                    n.player.play()
                    n.started = true
                }
            } else if n.started {
                n.player.stop()
                n.started = false
            }
        }
        setPositions(measured)
    }

    private func setPositions(_ p: [Int: (Double, CFTimeInterval)]) {
        lock.lock(); positions = p; lock.unlock()
    }

    /// The voice's nodes, attached and connected the first time it plays (on this engine).
    private func node(for w: VoiceWant) -> Node {
        let n: Node
        if let have = nodes[w.id] { n = have } else {
            n = Node()
            engine.attach(n.player)
            if w.varispeed { let vs = AVAudioUnitVarispeed(); engine.attach(vs); n.varispeed = vs }
            nodes[w.id] = n
        }
        if n.buffer !== w.buffer {
            if let vs = n.varispeed {
                engine.connect(n.player, to: vs, format: w.buffer.format)
                engine.connect(vs, to: engine.mainMixerNode, format: w.buffer.format)
            } else { engine.connect(n.player, to: engine.mainMixerNode, format: w.buffer.format) }
            n.buffer = w.buffer
        }
        return n
    }
}

/// Test aid, `JULE_AUDIO_FAULT=hang=S,fail=N,lose=S`: the first engine start waits S seconds as if coreaudiod hung
/// (`hang`), the first N starts fail (`fail`), and S seconds after the first start the engine is told its device
/// changed (`lose`). With `JULE_TICKS=1` it shows that the frames go on meanwhile.
private enum AudioFault {
    private static let spec: [String: Double] = {
        var d: [String: Double] = [:]
        for part in (ProcessInfo.processInfo.environment["JULE_AUDIO_FAULT"] ?? "").split(separator: ",") {
            let kv = part.split(separator: "=", maxSplits: 1)
            if kv.count == 2, let v = Double(kv[1]) { d[String(kv[0])] = v }
        }
        return d
    }()
    private static let lock = NSLock()
    private static var hangs = spec["hang"] == nil ? 0 : 1
    private static var fails = Int(spec["fail"] ?? 0)
    private static var loses = spec["lose"] == nil ? 0 : 1

    struct Failure: LocalizedError { var errorDescription: String? { "JULE_AUDIO_FAULT fail" } }

    static func beforeStart() throws {
        guard !spec.isEmpty else { return }
        lock.lock()
        let hang = hangs > 0, fail = fails > 0
        if hang { hangs -= 1 } else if fail { fails -= 1 }
        lock.unlock()
        if hang { Thread.sleep(forTimeInterval: spec["hang"]!) }
        else if fail { throw Failure() }
    }

    static func afterStart(_ engine: AVAudioEngine, on queue: DispatchQueue) {
        guard let s = spec["lose"] else { return }
        lock.lock(); let go = loses > 0; loses = 0; lock.unlock()
        guard go else { return }
        queue.asyncAfter(deadline: .now() + s) {
            NotificationCenter.default.post(name: .AVAudioEngineConfigurationChange, object: engine)
        }
    }
}

/// One sound: a looping buffer whose volume and pan follow something on screen, or a one-shot.
/// It lives on the main thread and only records what it should do; the hub's backend makes it heard.
final class Voice {
    fileprivate let id: Int
    private unowned let hub: AudioHub
    private let make: () -> AVAudioPCMBuffer?
    private let loops: Bool
    private let varispeed: Bool
    private var buffer: AVAudioPCMBuffer?
    private var speed: Float = 1
    /// Playback speed (tempo and pitch together, like a tape), only for voices made with `varispeed: true`.
    var rate: Float {
        get { varispeed ? speed : 1 }
        set { speed = max(0.5, min(2, newValue)) }
    }
    private(set) var playing = false
    private var gain: Float = 0
    private var pan: Float = 0
    private var shot = 0
    private var shotEnds: CFTimeInterval = 0

    fileprivate init(hub: AudioHub, id: Int, make: @escaping () -> AVAudioPCMBuffer?, loops: Bool, varispeed: Bool) {
        self.hub = hub; self.id = id; self.make = make; self.loops = loops; self.varispeed = varispeed
    }

    /// Makes the sound ahead of time on a background queue, so the first time it plays does not hold the frames
    /// up (the march takes most of a second to synthesize).
    func warm() {
        guard buffer == nil else { return }
        let make = self.make
        DispatchQueue.global(qos: .utility).async {
            let made = make()
            DispatchQueue.main.async { [weak self] in if self?.buffer == nil { self?.buffer = made } }
        }
    }

    private func prepare() -> Bool {
        if buffer == nil { buffer = make() }
        return buffer != nil
    }

    /// What the backend should do with this voice (nil while it has no sound made yet).
    fileprivate var want: AudioBackend.VoiceWant? {
        guard let buffer else { return nil }
        return AudioBackend.VoiceWant(id: id, buffer: buffer, loops: loops, varispeed: varispeed, on: playing,
                                      volume: gain, pan: pan, rate: rate, shot: shot)
    }

    /// Looping voice: fades smoothly (about half a second) toward `level` (0…1) and pans to `pan` (−1…1).
    func update(level: Float, pan: Float, dt: Float) {
        if level > 0 && !playing {
            guard prepare() else { ErrorLog.debug("sound: a voice could not start"); return }
            gain = 0
            playing = true
            hub.wake()
        }
        guard playing else { return }
        gain += (level - gain) * min(1, dt * 4)
        self.pan = max(-1, min(1, pan))
        if level == 0 && gain < 0.003 { halt() }
    }

    /// How far into its buffer a looping voice is right now, in seconds (nil while it is silent). What comes out
    /// of the speakers is a few hundredths of a second behind this.
    var position: Double? {
        guard playing, let buffer, buffer.frameLength > 0 else { return nil }
        return hub.position(of: self, duration: Double(buffer.frameLength) / buffer.format.sampleRate)
    }

    /// Plays the whole buffer once.
    func playOnce(level: Float, pan: Float) {
        guard prepare(), let buffer else { return }
        gain = level
        self.pan = max(-1, min(1, pan))
        shot += 1
        playing = true
        // (it counts as playing for as long as it lasts, whether or not the audio system could play it)
        shotEnds = CACurrentMediaTime() + Double(buffer.frameLength) / buffer.format.sampleRate / Double(rate) + 0.1
        hub.wake()
    }

    /// Ends a one-shot whose time is up.
    fileprivate func expire(_ now: CFTimeInterval) {
        if !loops && playing && now >= shotEnds { halt() }
    }

    fileprivate func halt() {
        playing = false
        gain = 0
    }
}


enum Synth {
    static let sampleRate = 44_100.0

    static func makeBuffer(seconds: Double, _ fill: (UnsafeMutablePointer<Float>, Int) -> Void) -> AVAudioPCMBuffer? {
        let n = Int(seconds * sampleRate)
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1),
              let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n)) else { return nil }
        buf.frameLength = AVAudioFrameCount(n)
        let out = buf.floatChannelData![0]
        for i in 0..<n { out[i] = 0 }
        fill(out, n)
        var peak: Float = 0
        for i in 0..<n { peak = max(peak, abs(out[i])) }
        if peak > 0.9 { let k = 0.9 / peak; for i in 0..<n { out[i] *= k } }
        return buf
    }

    /// Diesel idle-ish rumble. Every frequency is a whole number of cycles per loop, so the loop is seamless.
    static func plowEngine() -> AVAudioPCMBuffer? {
        let len = 2.0
        return makeBuffer(seconds: len) { out, n in
            var rng = SeededRandom(seed: 42)
            var lp = 0.0
            for i in 0..<n {
                let t = Double(i) / sampleRate
                // firing pulses at 24 Hz shape a 48 Hz fundamental with harmonics
                let firing = 0.6 + 0.4 * pow(max(0, sin(2 * .pi * 24 * t)), 3)
                var v = 0.0
                for (h, a) in [(48.0, 1.0), (96.0, 0.5), (144.0, 0.3), (192.0, 0.18), (240.0, 0.1)] { v += a * sin(2 * .pi * h * t + h) }
                // a little rattle: low-passed noise
                lp += (Double(rng.next()) * 2 - 1 - lp) * 0.05
                v = v * firing + lp * 0.6
                out[i] = Float(v * 0.2)
            }
        }
    }

    /// Scraping snow: band-limited noise with a slow grainy texture.
    static func plowScrape() -> AVAudioPCMBuffer? {
        return makeBuffer(seconds: 2.0) { out, n in
            var rng = SeededRandom(seed: 7)
            var lp = 0.0, hp = 0.0, prev = 0.0
            for i in 0..<n {
                let t = Double(i) / sampleRate
                let white = Double(rng.next()) * 2 - 1
                lp += (white - lp) * 0.35          // tame the hiss
                hp = 0.97 * (hp + lp - prev)       // remove the rumble
                prev = lp
                let grain = 0.7 + 0.3 * sin(2 * .pi * 7 * t) * sin(2 * .pi * 3 * t)
                out[i] = Float(hp * grain * 0.5)
            }
            let fade = Int(0.02 * sampleRate)
            for i in 0..<fade { let k = Float(i) / Float(fade); out[i] *= k; out[n - 1 - i] *= k }
        }
    }

    /// The leaf collector's suction (autumn's form of the scraping): a rush of air through a wide hose, i.e.
    /// noise shaped by a broad resonance and a hollow one from the hose, over the fan's steady whine.
    static func leafSuction() -> AVAudioPCMBuffer? {
        let len = 3.0
        return makeBuffer(seconds: len) { out, n in
            var rng = SeededRandom(seed: 77)
            let over = Int(0.3 * sampleRate)
            var air = [Float](repeating: 0, count: n + over)
            // two resonators (state-variable band-passes): the rush around 900 Hz and the hose around 260 Hz
            var lowA = 0.0, bandA = 0.0, lowB = 0.0, bandB = 0.0
            let fA: Double = 2 * sin(Double.pi * 900 / sampleRate), fB: Double = 2 * sin(Double.pi * 260 / sampleRate)
            for i in 0..<(n + over) {
                let t: Double = Double(i) / sampleRate
                let white: Double = Double(rng.next()) * 2 - 1
                let highA: Double = white - lowA - 1.4 * bandA
                bandA += fA * highA
                lowA += fA * bandA
                let highB: Double = white - lowB - 0.5 * bandB
                bandB += fB * highB
                lowB += fB * bandB
                // the air flutters a little as leaves pass through (whole cycles per loop)
                let w: Double = 2 * Double.pi * t / len
                let flutter: Double = 0.85 + 0.15 * sin(w * 4) * sin(w * 11 + 0.7)
                air[i] = Float((bandA * 0.55 + bandB * 0.12) * flutter)
            }
            for i in 0..<over {
                let k = Float(i) / Float(over)
                air[i] = air[i] * k + air[n + i] * (1 - k)
            }
            for i in 0..<n {
                let t: Double = Double(i) / sampleRate
                // the fan: a whine with a slow beat between two close tones (all whole cycles per loop)
                let whine: Double = 0.05 * sin(2 * Double.pi * 520 * t) + 0.035 * sin(2 * Double.pi * 524 * t)
                    + 0.02 * sin(2 * Double.pi * 1040 * t) + 0.012 * sin(2 * Double.pi * 1563 * t)
                out[i] = air[i] * 0.8 + Float(whine * 1.6)
            }
        }
    }

    /// Two-tone truck horn: "baa-baaa".
    static func plowHorn() -> AVAudioPCMBuffer? {
        return makeBuffer(seconds: 1.0) { out, n in
            func honk(_ t0: Double, _ len: Double) {
                let start = Int(t0 * sampleRate), count = Int(len * sampleRate)
                for k in 0..<count where start + k < n {
                    let t = Double(k) / sampleRate
                    let env = min(1, t / 0.02) * min(1, (len - t) / 0.05)
                    var v = 0.0
                    for f in [311.0, 370.0] {        // a slightly sour third, like a real truck horn
                        for h in 1...5 { v += sin(2 * .pi * f * Double(h) * t) / Double(h) }
                    }
                    out[start + k] += Float(v * env * 0.12)
                }
            }
            honk(0, 0.22)
            honk(0.32, 0.5)
        }
    }

    // ------------------------------------------------------------------ the donkey cart (the Day of the Dead's plow)

    /// The leg phases at which the drawn donkey's hooves land, as shares of a step cycle, with how loud each is:
    /// the near legs (phases 0 and π in `drawPetalCart`) louder than the far ones (1.2 and 1.2 + π).
    private static let hoofFalls: [(at: Double, loud: Double, pitch: Double)] = [
        (0, 1, 1.0), (1.2 / (2 * .pi), 0.7, 0.86), (0.5, 0.95, 1.07), (0.5 + 1.2 / (2 * .pi), 0.65, 0.9),
    ]

    /// Adds `make(k)` (k = samples since the start) at `start`, wrapping round the end of a loop of n samples.
    private static func addWrapped(_ out: UnsafeMutablePointer<Float>, _ n: Int, at start: Int, count: Int,
                                   _ make: (Int) -> Double) {
        for k in 0..<count { out[((start + k) % n + n) % n] += Float(make(k)) }
    }

    /// The donkey cart rolling: four hooves per step cycle (`cycle` seconds, Controller.donkeyStepCycle) and the
    /// wooden wheel creaking once a turn, over the low rumble of the wheel. The loop is 8 step cycles, which is
    /// exactly 5 turns of the wheel (the legs swing 1.6 times per turn of it), so both repeat seamlessly.
    static func donkeyCart(cycle: Double) -> AVAudioPCMBuffer? {
        let cycle = max(0.2, min(2, cycle))
        let len = 8 * cycle
        return makeBuffer(seconds: len) { out, n in
            var rng = SeededRandom(seed: 1102)
            func r() -> Double { Double(rng.next()) }
            // hooves: a short hollow "tok" (two inharmonic modes of the hoof and the ground) with a soft thump
            // and a click of grit, each a little different
            for c in 0..<8 {
                for f in hoofFalls {
                    let t0 = (Double(c) + f.at) * cycle + (r() - 0.5) * 0.012
                    let f1 = (760 + r() * 160) * f.pitch, f2 = f1 * 2.37
                    let loud = f.loud * (0.8 + 0.25 * r())
                    addWrapped(out, n, at: Int(t0 * sampleRate), count: Int(0.12 * sampleRate)) { k in
                        let t = Double(k) / sampleRate
                        let tok = 0.55 * sin(2 * .pi * f1 * t) * exp(-t / 0.016) + 0.22 * sin(2 * .pi * f2 * t) * exp(-t / 0.008)
                        let thump = 0.5 * sin(2 * .pi * 120 * t) * exp(-t / 0.035)
                        let grit = (r() * 2 - 1) * 0.35 * exp(-t / 0.003)
                        return loud * (tok + thump + grit) * 0.55
                    }
                }
            }
            // the wheel creaks once a turn: stick-slip pulses, getting quicker, ringing a wooden resonance
            let turn = len / 5
            for w in 0..<5 {
                let t0 = Double(w) * turn + turn * 0.35 + (r() - 0.5) * 0.04
                let dur = 0.2 + r() * 0.08, f0 = 150 + r() * 40, rise = 1.5 + r() * 0.3
                let res = 1250 + r() * 300
                let rr = 0.9965, cw = 2 * rr * cos(2 * .pi * res / sampleRate)
                var y1 = 0.0, y2 = 0.0, phase = 0.0
                addWrapped(out, n, at: Int(t0 * sampleRate), count: Int((dur + 0.06) * sampleRate)) { k in
                    let t = Double(k) / sampleRate
                    var x = 0.0
                    if t < dur {
                        phase += f0 * (1 + (rise - 1) * t / dur) / sampleRate
                        if phase >= 1 { phase -= 1; x = 1 }
                    }
                    let y = cw * y1 - rr * rr * y2 + x
                    y2 = y1; y1 = y
                    let env = t < dur ? sin(.pi * min(1, t / dur)) : 1
                    return y * env * 0.012
                }
            }
            // the rumble of the wheel on the ground: low-passed noise, cross-faded over the loop's seam
            let over = Int(0.2 * sampleRate)
            var lp = 0.0, lp2 = 0.0
            var rumble = [Double](repeating: 0, count: n + over)
            for i in 0..<(n + over) {
                lp += (r() * 2 - 1 - lp) * 0.02
                lp2 += (lp - lp2) * 0.05
                rumble[i] = lp2
            }
            for i in 0..<over { let k = Double(i) / Double(over); rumble[i] = rumble[i] * k + rumble[n + i] * (1 - k) }
            for i in 0..<n { out[i] += Float(rumble[i] * 0.2) }
        }
    }

    /// The calaca's broom: a swish on each forward stroke (the broom swings twice per step cycle), with a
    /// rustle of petals. Same loop length as `donkeyCart`, so the two keep the same pace.
    static func broomSweep(cycle: Double) -> AVAudioPCMBuffer? {
        let cycle = max(0.2, min(2, cycle))
        return makeBuffer(seconds: 8 * cycle) { out, n in
            var rng = SeededRandom(seed: 2011)
            func r() -> Double { Double(rng.next()) }
            for s in 0..<16 {
                let t0 = (Double(s) * 0.5 + 0.12) * cycle + (r() - 0.5) * 0.01
                let dur = cycle * 0.3, loud = 0.8 + 0.3 * r()
                // band-passed noise whose centre falls as the bristles slow down
                var low = 0.0, band = 0.0
                addWrapped(out, n, at: Int(t0 * sampleRate), count: Int(dur * sampleRate)) { k in
                    let t = Double(k) / sampleRate, u = t / dur
                    let fc = 3200 - 1700 * u
                    let f = 2 * sin(.pi * fc / sampleRate)
                    let high = (r() * 2 - 1) - low - 0.9 * band
                    band += f * high
                    low += f * band
                    let env = pow(sin(.pi * u), 2) * (1 - 0.4 * u)
                    // petals: a few tiny ticks in the swish
                    let tick = r() < 0.0015 ? (r() - 0.5) * 1.2 : 0
                    return (band * 0.5 + tick) * env * loud
                }
            }
        }
    }

    /// The donkey's bray (the cart's form of the horn): "hee-haw, hee-haw". The "hee" is drawn in, high and
    /// thin; the "haw" pushed out, low, loud and rough. A buzzy source (harmonics up to 5 kHz) through two
    /// formant resonances for each vowel.
    static func donkeyBray() -> AVAudioPCMBuffer? {
        return makeBuffer(seconds: 1.9) { out, n in
            var rng = SeededRandom(seed: 315)
            // (start, length, f0 from, f0 to, formant 1, formant 2, loudness, roughness)
            let parts: [(Double, Double, Double, Double, Double, Double, Double, Double)] = [
                (0.00, 0.30, 470, 560, 1150, 2700, 0.45, 0.10),
                (0.34, 0.42, 210, 150, 720, 1150, 1.00, 0.35),
                (0.84, 0.26, 450, 530, 1150, 2700, 0.40, 0.10),
                (1.14, 0.48, 200, 135, 700, 1100, 0.95, 0.40),
            ]
            for p in parts {
                let start = Int(p.0 * sampleRate), count = Int(p.1 * sampleRate)
                var phase = 0.0
                var l1 = 0.0, b1 = 0.0, l2 = 0.0, b2 = 0.0
                let g1 = 2 * sin(.pi * p.4 / sampleRate), g2 = 2 * sin(.pi * p.5 / sampleRate)
                var jitter = 0.0
                for k in 0..<count where start + k < n {
                    let t: Double = Double(k) / sampleRate, u: Double = t / p.1
                    // the pitch rises (hee) or falls (haw) along a curve, with a little wobble
                    let noise: Double = Double(rng.next()) * 2 - 1
                    jitter += (noise - jitter) * 0.002
                    let glide: Double = p.2 + (p.3 - p.2) * sin(Double.pi / 2 * u)
                    let wobble: Double = 1 + 0.025 * sin(2 * Double.pi * 6 * t) + 0.05 * jitter
                    let f0: Double = glide * wobble
                    phase += f0 / sampleRate
                    if phase >= 1 { phase -= 1 }
                    var src = 0.0
                    let harmonics = max(1, Int(5000 / f0))
                    for h in 1...harmonics { src += sin(2 * Double.pi * Double(h) * phase) / Double(h) }
                    // roughness: the voice flutters at about 28 Hz
                    let flutter: Double = 0.5 + 0.5 * sin(2 * Double.pi * 28 * t)
                    src *= 1 - p.7 * flutter
                    let h1: Double = src - l1 - 0.25 * b1; b1 += g1 * h1; l1 += g1 * b1
                    let h2: Double = src - l2 - 0.3 * b2; b2 += g2 * h2; l2 += g2 * b2
                    let env: Double = min(1, t / 0.03) * min(1, (p.1 - t) / 0.06)
                    let voice: Double = b1 * 0.6 + b2 * 0.35 + src * 0.05
                    out[start + k] += Float(voice * env * p.6 * 0.3)
                }
            }
        }
    }

    // ------------------------------------------------------------------ geese (autumn's flyer)

    /// The two moods of a flock of geese passing over; each trip picks one (alone twice as often as in wind).
    static let gooseMoods = ["alene", "blaest"]

    /// The flock itself is a recording (assets/lyd/gaes-flok.wav, see KILDER.md there; copied into the app's
    /// Resources by the build scripts): synthesized calls sounded far too artificial. It is the project's one
    /// sound file. Mixed to mono at the synth's sample rate, peak 0.6. Nil if the file is missing: no sound then.
    private static let gooseRecording: [Float]? = recording("gaes-flok")

    /// A recording from the app's Resources (assets/lyd), mixed to mono at the synth's sample rate, peak 0.6.
    private static func recording(_ name: String) -> [Float]? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "wav"),
              let file = try? AVAudioFile(forReading: url) else { return nil }
        let fmt = file.processingFormat
        let frames = AVAudioFrameCount(file.length)
        guard frames > 1, let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: frames),
              (try? file.read(into: buf)) != nil, let ch = buf.floatChannelData else { return nil }
        let m = Int(buf.frameLength), chans = Int(fmt.channelCount)
        guard m > 1, chans > 0 else { return nil }
        var mono = [Float](repeating: 0, count: m)
        for c in 0..<chans { for i in 0..<m { mono[i] += ch[c][i] / Float(chans) } }
        let ratio: Double = fmt.sampleRate / sampleRate
        let outN = Int(Double(m - 1) / ratio)
        var r = [Float](repeating: 0, count: max(0, outN))
        var peak: Float = 0
        for i in 0..<outN {
            let p: Double = Double(i) * ratio
            let j = min(m - 2, Int(p))
            let f = Float(p - Double(j))
            r[i] = mono[j] * (1 - f) + mono[j + 1] * f
            peak = max(peak, abs(r[i]))
        }
        if peak > 0 { let k = 0.6 / peak; for i in 0..<outN { r[i] *= k } }
        return r
    }

    // ------------------------------------------------------------------ the Rhineland wagon's band (a recording)

    /// What the Rhineland carnival's wagon plays: a real village brass band, because four synthesized marches
    /// (the last of them FM brass, `marchBand` below) never came to sound like brass (REL 2026-11-25). It is an
    /// excerpt of the Hannerl Polka played by Blaskapelle Franz Stremnitzer (CC BY 3.0; source, licence and how
    /// it was cut in assets/lyd/KILDER.md; the credit is shown from the menu, see Licenses.swift).
    /// Nil if the file is missing: the synthesized march plays then.
    static func rheinBand() -> AVAudioPCMBuffer? {
        guard let rec = recording("hannerl-polka"), rec.count > 1000 else { return marchBand() }
        return makeBuffer(seconds: Double(rec.count) / sampleRate) { out, n in
            for i in 0..<min(n, rec.count) { out[i] = rec[i] }
        }
    }

    /// Where every beat of that excerpt falls, in seconds from its start (found by tools/takt.py: a band never
    /// keeps one tempo exactly, and the walkers step on the band's beats, not on a clock's). The last number is
    /// the excerpt's length, where the first beat comes round again. Nil without the recording.
    static let rheinBeats: [Double]? = {
        guard Bundle.main.url(forResource: "hannerl-polka", withExtension: "wav") != nil,
              let url = Bundle.main.url(forResource: "hannerl-polka", withExtension: "takt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        let t = text.split(separator: "\n").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
        guard t.count > 8, zip(t, t.dropFirst()).allSatisfy({ $0 < $1 }) else { return nil }
        return t
    }()

    /// The beat number (whole numbers on the beats) at `position` seconds into the excerpt.
    static func rheinBeat(at position: Double) -> Double? {
        guard let t = rheinBeats else { return nil }
        let p = max(t[0], min(t[t.count - 1], position))
        var lo = 0, hi = t.count - 1
        while hi - lo > 1 { let m = (lo + hi) / 2; if t[m] <= p { lo = m } else { hi = m } }
        return Double(lo) + (p - t[lo]) / (t[hi] - t[lo])
    }

    /// One seamless loop of geese calling, as long as the recording: 0 = the flock alone, 1 = farther off
    /// (quieter and duller) over synthesized gusts of wind.
    static func geese(mood: Int) -> AVAudioPCMBuffer? {
        guard let rec = gooseRecording else { return nil }
        let over = Int(0.5 * sampleRate)
        guard rec.count > over * 4 else { return nil }
        let seconds = Double(rec.count - over) / sampleRate
        return makeBuffer(seconds: seconds) { out, n in fillGeese(out, n, rec, mood: mood, len: seconds) }
    }

    private static func fillGeese(_ out: UnsafeMutablePointer<Float>, _ n: Int, _ rec: [Float], mood: Int, len: Double) {
        do {
            var rng = SeededRandom(seed: UInt64(1200 + mood))
            func rnd() -> Double { Double(rng.next()) }

            // The recording, its tail cross-faded into its start so the loop has no seam; a far flock is
            // quieter and has lost its brightness (a one-pole low-pass).
            let tail = max(0, min(rec.count - n, n))
            let level: Float = mood == 0 ? 1 : 0.6
            let open: Float = mood == 0 ? 1 : 0.35
            var smooth: Float = 0
            for i in 0..<min(n, rec.count) {
                var s = rec[i]
                if i < tail { let k = Float(i) / Float(tail); s = s * k + rec[n + i] * (1 - k) }
                smooth += (s - smooth) * open
                out[i] = smooth * level
            }

            guard mood > 0 else { return }
            // The wind under the calls: made a little longer than the loop and cross-faded into its own
            // start, so the loop has no seam. (A third mood with rain was tried and dropped: it did not work.)
            let over = Int(0.5 * sampleRate)
            var bed = [Float](repeating: 0, count: n + over)
            var lp1 = 0.0, lp2 = 0.0
            for i in 0..<(n + over) {
                let tt = Double(i) / sampleRate
                let white = rnd() * 2 - 1
                // gusts: the wind grows louder and brighter together (whole cycles per loop)
                let w: Double = 2 * Double.pi * tt / len
                let g: Double = 0.5 + 0.5 * (0.6 * sin(w * 2) + 0.4 * sin(w * 5 + 1.3))
                let gust: Double = g * g
                let a: Double = 0.012 + 0.05 * gust
                lp1 += (white - lp1) * a
                lp2 += (lp1 - lp2) * a
                bed[i] = Float(lp2 * (0.25 + 0.75 * gust) * 1.9)
            }
            for i in 0..<over {
                let k = Float(i) / Float(over)
                bed[i] = bed[i] * k + bed[n + i] * (1 - k)
            }
            for i in 0..<n { out[i] += bed[i] }
        }
    }

    // ------------------------------------------------------------------ synthesis

    /// A tune for Santa's sleigh: melody as (MIDI note, beats; 0 = rest), one bass root per bar.
    /// `bassOffset` is the pickup (beats before the first full bar); the loop is a whole number of bars.
    struct Tune {
        let name: String
        let beat: Double            // seconds per beat
        let beatsPerBar: Int
        let bassOffset: Double
        let melody: [(Int, Double)]
        let bassRoots: [Int]

        static let all = [jingleBells, deckTheHalls, weWishYou]

        static let jingleBells: Tune = {
            let E5 = 76, F5 = 77, G5 = 79, C5 = 72, D5 = 74
            return Tune(name: "jingle-bells", beat: 0.36, beatsPerBar: 4, bassOffset: 0, melody: [
                (E5, 1), (E5, 1), (E5, 2),
                (E5, 1), (E5, 1), (E5, 2),
                (E5, 1), (G5, 1), (C5, 1.5), (D5, 0.5),
                (E5, 4),
                (F5, 1), (F5, 1), (F5, 1.5), (F5, 0.5),
                (F5, 1), (E5, 1), (E5, 1), (E5, 0.5), (E5, 0.5),
                (E5, 1), (D5, 1), (D5, 1), (E5, 1),
                (D5, 2), (G5, 2),
                (E5, 1), (E5, 1), (E5, 2),
                (E5, 1), (E5, 1), (E5, 2),
                (E5, 1), (G5, 1), (C5, 1.5), (D5, 0.5),
                (E5, 4),
                (F5, 1), (F5, 1), (F5, 1.5), (F5, 0.5),
                (F5, 1), (E5, 1), (E5, 1), (E5, 0.5), (E5, 0.5),
                (G5, 1), (G5, 1), (F5, 1), (D5, 1),
                (C5, 3), (0, 1),
            ], bassRoots: [C5, C5, C5, C5, F5, C5, D5, G5, C5, C5, C5, C5, F5, C5, G5, C5].map { $0 - 24 })
        }()

        /// "Deck the Halls", whole verse with its "fa la la" lines, in C.
        static let deckTheHalls: Tune = {
            let B4 = 71, C5 = 72, D5 = 74, E5 = 76, F5 = 77, Fs5 = 78, G5 = 79, A5 = 81, B5 = 83, C6 = 84
            let line1: [(Int, Double)] = [
                (G5, 1.5), (F5, 0.5), (E5, 1), (D5, 1),
                (C5, 1), (D5, 1), (E5, 1), (C5, 1),
                (D5, 0.5), (E5, 0.5), (F5, 0.5), (D5, 0.5), (E5, 1.5), (D5, 0.5),
                (C5, 1), (B4, 1), (C5, 2),
            ]
            let line3: [(Int, Double)] = [
                (D5, 1.5), (E5, 0.5), (F5, 1), (D5, 1),
                (E5, 1.5), (F5, 0.5), (G5, 1), (D5, 1),
                (E5, 0.5), (Fs5, 0.5), (G5, 1), (A5, 0.5), (B5, 0.5), (C6, 1),
                (B5, 1), (A5, 1), (G5, 2),
            ]
            let line4: [(Int, Double)] = [
                (G5, 1.5), (F5, 0.5), (E5, 1), (D5, 1),
                (C5, 1), (D5, 1), (E5, 1), (C5, 1),
                (A5, 0.5), (A5, 0.5), (A5, 0.5), (A5, 0.5), (G5, 1.5), (F5, 0.5),
                (E5, 1), (D5, 1), (C5, 2),
            ]
            let C = 48, F = 53, G = 55, D = 50
            return Tune(name: "deck-the-halls", beat: 0.34, beatsPerBar: 4, bassOffset: 0,
                        melody: line1 + line1 + line3 + line4,
                        bassRoots: [C, C, G, C, C, C, G, C, G, C, D, G, C, C, F, C])
        }()

        /// "We Wish You a Merry Christmas" in 3/4, in C. The pickup note sits at the end of the loop.
        static let weWishYou: Tune = {
            let G4 = 67, A4 = 69, B4 = 71, C5 = 72, D5 = 74, E5 = 76, F5 = 77
            let C = 48, F = 53, G = 55, D = 50, E = 52, A = 45
            return Tune(name: "we-wish-you", beat: 0.4, beatsPerBar: 3, bassOffset: 0, melody: [
                (C5, 1), (C5, 0.5), (D5, 0.5), (C5, 0.5), (B4, 0.5),
                (A4, 1), (A4, 1), (A4, 1),
                (D5, 1), (D5, 0.5), (E5, 0.5), (D5, 0.5), (C5, 0.5),
                (B4, 1), (G4, 1), (G4, 1),
                (E5, 1), (E5, 0.5), (F5, 0.5), (E5, 0.5), (D5, 0.5),
                (C5, 1), (A4, 1), (G4, 0.5), (G4, 0.5),
                (A4, 1), (D5, 1), (B4, 1),
                (C5, 2), (G4, 1),          // "year" + the pickup "We" of the next round
            ], bassRoots: [C, F, D, G, E, A, F, C])
        }()
    }

    /// Renders one loop of `tune`: the melody on a music-box/celesta-like tone, a soft bass and shaken sleigh bells.
    static func jingle(_ tune: Tune) -> AVAudioPCMBuffer? {
        let sampleRate = Synth.sampleRate
        let beat = tune.beat
        let melody = tune.melody
        let totalBeats = melody.reduce(0) { $0 + $1.1 }
        let seconds = totalBeats * beat
        let n = Int(seconds * sampleRate)
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1),
              let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n)) else { return nil }
        buf.frameLength = AVAudioFrameCount(n)
        let out = buf.floatChannelData![0]
        for i in 0..<n { out[i] = 0 }

        func freq(_ midi: Int) -> Double { 440 * pow(2, Double(midi - 69) / 12) }

        /// Celesta-like note: a few slightly inharmonic partials with a bright attack and a ringing decay.
        func addBell(_ t0: Double, _ midi: Int, _ len: Double, _ amp: Double) {
            let f = freq(midi)
            let partials: [(Double, Double, Double)] = [(1, 1.0, 2.2), (2.0, 0.35, 4), (3.01, 0.12, 7), (4.17, 0.06, 10)]
            let dur = min(len + 0.6, 2.5)
            let start = Int(t0 * sampleRate), count = Int(dur * sampleRate)
            for k in 0..<count {
                let idx = start + k
                if idx >= n { break }
                let t = Double(k) / sampleRate
                let attack = min(1, t / 0.004)
                var v = 0.0
                for (mul, a, decay) in partials { v += a * exp(-t * decay) * sin(2 * .pi * f * mul * t) }
                out[idx] += Float(v * amp * attack)
            }
        }

        /// Soft round bass note.
        func addBass(_ t0: Double, _ midi: Int, _ len: Double) {
            let f = freq(midi)
            let start = Int(t0 * sampleRate), count = Int(len * sampleRate)
            for k in 0..<count {
                let idx = start + k
                if idx >= n { break }
                let t = Double(k) / sampleRate
                let env = min(1, t / 0.01) * exp(-t * 3)
                out[idx] += Float(0.16 * env * (sin(2 * .pi * f * t) + 0.3 * sin(4 * .pi * f * t)))
            }
        }

        /// One sleigh bell: a short, bright cluster of inharmonic partials plus a little noise.
        var rng = SeededRandom(seed: 1857)
        func addJingle(_ t0: Double, _ amp: Double) {
            let base = 2300 + Double(rng.next()) * 500
            let partials: [Double] = [1, 1.47, 2.09, 2.56, 3.18]
            let start = Int(t0 * sampleRate), count = Int(0.09 * sampleRate)
            for k in 0..<count {
                let idx = start + k
                if idx >= n || idx < 0 { break }
                let t = Double(k) / sampleRate
                let env = exp(-t * 55)
                var v = 0.0
                for (j, p) in partials.enumerated() { v += sin(2 * .pi * base * p * t + Double(j)) / Double(j + 2) }
                v += (Double(rng.next()) * 2 - 1) * 0.35 * exp(-t * 120)
                out[idx] += Float(v * env * amp)
            }
        }

        // melody
        var t = 0.0
        for (note, len) in melody {
            if note > 0 { addBell(t, note, len * beat, 0.22) }
            t += len * beat
        }
        // bass: the root on the first beat of each bar and the fifth on the third
        let bpb = tune.beatsPerBar
        let bars = Int((totalBeats - tune.bassOffset) / Double(bpb))
        for b in 0..<bars {
            let root = tune.bassRoots[b % tune.bassRoots.count]
            let t0 = tune.bassOffset + Double(b * bpb)
            addBass(t0 * beat, root, beat * 1.8)
            addBass((t0 + 2) * beat, root + 7, beat * (Double(bpb) - 2 + 0.8))
        }
        // sleigh bells: a shake on every eighth note, accented on the beat, each shake a few bells
        var e = 0
        while Double(e) * 0.5 < totalBeats {
            let tb = Double(e) * 0.5 * beat
            let accent = e % 2 == 0 ? 1.0 : 0.6
            for j in 0..<4 { addJingle(tb + Double(j) * 0.012 + Double(rng.next()) * 0.006, 0.05 * accent) }
            e += 1
        }

        // gentle limiter so overlapping notes never clip
        var peak: Float = 0
        for i in 0..<n { peak = max(peak, abs(out[i])) }
        if peak > 0.9 { let k = 0.9 / peak; for i in 0..<n { out[i] *= k } }
        // tiny fades at the loop seam
        let fade = Int(0.01 * sampleRate)
        for i in 0..<fade { let k = Float(i) / Float(fade); out[i] *= k; out[n - 1 - i] *= k }
        return buf
    }

    // ------------------------------------------------------------------ halloween
    /// The witch's tune: an original slow waltz in A minor (8 bars of 3/4, about 10 s, looping), sung by a thin
    /// wavering voice that slides from note to note (like a theremin) over a low organ holding the bar's root and
    /// fifth. Written for JuleHygge, so it is free of rights.
    static func witchTune() -> AVAudioPCMBuffer? {
        let beat = 0.42
        let E4 = 64, Gs4 = 68, A4 = 69, B4 = 71, C5 = 72, D5 = 74, E5 = 76
        let melody: [(Int, Double)] = [
            (E5, 2), (C5, 1),   (D5, 2), (B4, 1),   (C5, 1), (B4, 1), (A4, 1),   (E4, 3),
            (A4, 2), (C5, 1),   (B4, 2), (Gs4, 1),  (A4, 3),                     (0, 3),
        ]
        let roots = [45, 40, 45, 40, 41, 40, 45, 45]
        func freq(_ midi: Int) -> Double { 440 * pow(2, Double(midi - 69) / 12) }
        let total = melody.reduce(0) { $0 + $1.1 } * beat
        return makeBuffer(seconds: total) { out, n in
            // the voice: the pitch glides toward each note, with a slow vibrato that deepens as the note is held
            var phase = 0.0, pitch = freq(melody[0].0), level = 0.0
            var noteStart = 0.0, idx = 0, noteEnd = melody[0].1 * beat
            for i in 0..<n {
                let t = Double(i) / sampleRate
                while t >= noteEnd && idx < melody.count - 1 { idx += 1; noteStart = noteEnd; noteEnd += melody[idx].1 * beat }
                let note = melody[idx].0
                let held = t - noteStart, left = noteEnd - t
                if note > 0 { pitch += (freq(note) - pitch) * 0.0009 }
                let want = note > 0 ? min(1, held / 0.06) * min(1, left / 0.09) : 0
                level += (want - level) * 0.002
                let vibrato = 1 + 0.008 * min(1, held / 0.35) * sin(2 * .pi * 5.6 * t)
                phase += pitch * vibrato / sampleRate
                if phase >= 1 { phase -= 1 }
                let voice = sin(2 * .pi * phase) + 0.16 * sin(4 * .pi * phase) + 0.05 * sin(6 * .pi * phase)
                out[i] += Float(voice * level * 0.34)
            }
            // the organ: root and fifth per bar, soft, swelling in and out so the loop has no click
            for (b, root) in roots.enumerated() {
                let start = Int(Double(b * 3) * beat * sampleRate), count = Int(3 * beat * sampleRate)
                let f = freq(root)
                for k in 0..<count where start + k < n {
                    let t = Double(k) / sampleRate, u = Double(k) / Double(count)
                    let env = min(1, u / 0.12) * min(1, (1 - u) / 0.12)
                    var v = 0.0
                    for (mult, amp) in [(1.0, 1.0), (1.5, 0.55), (2.0, 0.4), (3.0, 0.18), (4.0, 0.1)] { v += amp * sin(2 * .pi * f * mult * t) }
                    out[start + k] += Float(v * env * 0.1)
                }
            }
        }
    }

    // ------------------------------------------------------------------ karneval
    /// The band truck's drums: a samba batucada, two bars of 2/4 at 120 beats a minute (4 s, looping; the same
    /// beat the walkers step to, Controller.beat). An original pattern for the instruments of a bateria: the low
    /// surdo on the second beat of each bar with a softer answer on the first, the snare (caixa) running in
    /// sixteenths with accents, the small tamborim in its off-beat figure, two bells (agogô) high and low, a shaker
    /// throughout, and a whistle that calls at the start. Written for JuleHygge, so it is free of rights.
    static func batucada() -> AVAudioPCMBuffer? {
        let step = 0.125, steps = 32
        return makeBuffer(seconds: step * Double(steps)) { out, n in
            var rng = SeededRandom(seed: 2027)
            func noise() -> Double { Double(rng.next()) * 2 - 1 }
            func add(_ t0: Double, _ len: Double, _ f: (Double) -> Double) {
                let start = Int(t0 * sampleRate), count = Int(len * sampleRate)
                for k in 0..<count {
                    let i = (start + k) % n   // (a hit near the end rings on into the start: the loop has no seam)
                    out[i] += Float(f(Double(k) / sampleRate))
                }
            }
            for s in 0..<steps {
                let t = Double(s) * step, inBar = s % 16
                // surdo: a deep drum, its pitch dropping a little as it rings
                if inBar == 4 || inBar == 12 { add(t, 0.5) { x in 0.55 * exp(-x * 6) * sin(2 * .pi * (62 + 18 * exp(-x * 30)) * x) } }
                if inBar == 0 || inBar == 8 { add(t, 0.3) { x in 0.28 * exp(-x * 14) * sin(2 * .pi * (78 + 14 * exp(-x * 30)) * x) } }
                // caixa: sixteenths of filtered noise, accented on the off-beats
                let accent = [1.0, 0.35, 0.5, 0.8][s % 4]
                var last = 0.0
                add(t, 0.07) { x in
                    let v = noise(); let hp = v - last; last = v
                    return 0.16 * accent * exp(-x * 60) * hp
                }
                // tamborim: a dry high tap in the figure of a telecoteco
                if [0, 3, 6, 10, 12, 15].contains(inBar) {
                    add(t, 0.06) { x in 0.2 * exp(-x * 70) * (sin(2 * .pi * 1900 * x) + 0.5 * sin(2 * .pi * 2850 * x)) }
                }
                // agogô: two bells, high and low
                if [2, 6, 9, 14].contains(inBar) {
                    let f = inBar == 2 || inBar == 9 ? 880.0 : 660.0
                    add(t, 0.25) { x in 0.12 * exp(-x * 12) * (sin(2 * .pi * f * x) + 0.4 * sin(2 * .pi * f * 2.76 * x)) }
                }
                // shaker: soft hiss on every sixteenth
                add(t, 0.05) { x in 0.05 * (s % 2 == 0 ? 1 : 0.6) * sin(.pi * min(1, x / 0.05)) * noise() }
            }
            // the whistle at the start: three short calls, each with the pea's trill
            for (t, len) in [(0.0, 0.12), (0.25, 0.12), (0.5, 0.3)] {
                add(t, len) { x in
                    let env = min(1, x / 0.01) * min(1, (len - x) / 0.02)
                    return 0.1 * env * sin(2 * .pi * 2700 * x + 2.5 * sin(2 * .pi * 38 * x))
                }
            }
        }
    }

    /// The Rhineland's wagon: a brass band playing a march of our own, eight bars of 4/4 at 120 beats a minute (16 s,
    /// looping; the same beat the walkers step to). Written for JuleHygge, so it is free of rights: no carnival
    /// song is quoted.
    ///
    /// The first version (one voice to a part, every note alike and exactly on the beat) sounded thin and
    /// mechanical (REL 2026-11-25). What makes this one a band:
    /// - every part is several players, a few cents apart and a few milliseconds apart, so they beat and blur;
    /// - the instruments are a brass band's: trumpets with the tune, flugelhorns a third below them, trombones
    ///   holding the chord, horns off the beat, three tubas and a euphonium on it, and a glint of glockenspiel (a
    ///   marching band's lyre); their tone is FM brass, see `brass` below;
    /// - nobody plays like a clock: each note is a little early or late and a little louder or softer, and the
    ///   first beat of a bar is leaned on;
    /// - the drums are a snare with a roll into each phrase, a big drum and a cymbal with it;
    /// - and the whole band stands in a little room (a short reverb, run round the loop so it has no seam).
    static func marchBand() -> AVAudioPCMBuffer? {
        let beat = 0.5
        func freq(_ midi: Int) -> Double { 440 * pow(2, Double(midi - 69) / 12) }
        // per bar: the tuba's root, and the chord's three notes
        let C = (36, [55, 60, 64]), Fm = (41, [57, 60, 65]), G = (43, [55, 59, 62])
        let bars = [C, Fm, G, C, C, G, Fm, C]
        // the tune, in eighths: (note, length); two phrases of four bars
        let melody: [(Int, Int)] = [
            (67, 2), (72, 2), (76, 2), (79, 2),   (81, 3), (79, 1), (77, 2), (72, 2),
            (74, 2), (79, 2), (77, 1), (76, 1), (74, 2),   (72, 2), (76, 2), (72, 3), (0, 1),
            (76, 2), (79, 2), (84, 2), (79, 2),   (83, 3), (81, 1), (79, 2), (74, 2),
            (81, 2), (77, 2), (79, 1), (81, 1), (83, 2),   (84, 2), (79, 2), (72, 3), (0, 1)]
        /// The note a third below in C major (the second trumpet).
        func thirdBelow(_ midi: Int) -> Int {
            let scale = [0, 2, 4, 5, 7, 9, 11]
            let octave = midi / 12, degree = scale.firstIndex(of: midi % 12) ?? 0
            let d = degree - 2
            return d >= 0 ? octave * 12 + scale[d] : (octave - 1) * 12 + scale[d + 7]
        }
        return makeBuffer(seconds: beat * 32) { out, n in
            var rng = SeededRandom(seed: 1111)
            func rnd() -> Double { Double(rng.next()) }
            var dry = [Double](repeating: 0, count: n)
            func add(_ t0: Double, _ len: Double, _ f: (Double) -> Double) {
                var start = Int(t0 * sampleRate) % n
                if start < 0 { start += n }
                let count = Int(len * sampleRate)
                for k in 0..<count { dry[(start + k) % n] += f(Double(k) / sampleRate) }   // (a note near the end rings on into the start)
            }
            /// One part: `players` of them on the same note, each a few cents and a few milliseconds off the others.
            ///
            /// The tone is Chowning's FM brass (1973), which rests on Risset's analysis of the trumpet: a brass
            /// note's overtones are not a fixed set, they spread upward as the note gets louder and draw in again as
            /// it dies, and the low ones speak first. A carrier and a modulator at the same frequency give every
            /// harmonic, and the modulation index, which sets how far up they reach, follows the note's own loudness
            /// envelope: a quick attack that overshoots, a fall to about three quarters, and a release. `bright` is the
            /// index at the peak as a share of 6 (a trumpet about 5, a flugelhorn or horn about 3, a tuba under 3).
            /// The two versions before this added sine overtones in fixed proportions, which is how an organ pipe or a
            /// flute sounds however the proportions are chosen: "church organ or flute" (REL 2026-11-25).
            func brass(_ t0: Double, _ midi: Int, _ len: Double, _ amp: Double, bright: Double, players: Int, accent: Double = 1) {
                for player in 0..<players {
                    let cents = (rnd() - 0.5) * 14 + Double(player - players / 2) * 5
                    let f = freq(midi) * pow(2, cents / 1200)
                    let late = (rnd() - 0.35) * 0.022, loud = amp * accent * (0.8 + rnd() * 0.4) / Double(players).squareRoot()
                    let vibrato = len > 0.45 ? 0.003 + rnd() * 0.002 : 0, rate = 5.2 + rnd() * 0.8
                    let top = bright * 6 * (0.9 + rnd() * 0.2) * min(1.15, accent)
                    let total = len + 0.05
                    let attack = min(0.07, total * 0.3), release = min(0.09, total * 0.3)
                    var phase = rnd() * 6.28, drift = 0.0
                    add(t0 + late, total) { x in
                        // the loudness envelope, which the index follows
                        var e = x < attack ? x / attack : 0.75 + 0.25 * exp(-(x - attack) / 0.07)
                        if x > total - release { e *= max(0, (total - x) / release) }
                        // (the lips never hold a note dead still)
                        drift += ((rnd() - 0.5) * 0.012 - drift) * 0.004
                        let wobble = vibrato * min(1, x / 0.3) * sin(2 * .pi * rate * x)
                        phase += 2 * .pi * f * (1 + wobble + drift) / sampleRate
                        return loud * e * sin(phase + top * e * sin(phase))
                    }
                }
            }
            func noise() -> Double { rnd() * 2 - 1 }
            func snare(_ t0: Double, _ amp: Double) {
                var last = 0.0
                add(t0 + (rnd() - 0.5) * 0.008, 0.14) { x in
                    let w = noise(); let hp = w - last * 0.6; last = w
                    return amp * (exp(-x * 34) * hp * 0.8 + exp(-x * 50) * sin(2 * .pi * 190 * x) * 0.5)
                }
            }
            for (b, bar) in bars.enumerated() {
                let t = Double(b) * 4 * beat
                for q in 0..<4 {
                    let tq = t + Double(q) * beat
                    // the tuba on the beats: root and fifth, the first of the bar leaned on
                    // (three tubas, and a euphonium an octave above them: so low a note is hardly heard on small
                    // loudspeakers without it. REL asked for more tuba, 2026-11-25)
                    let low = bar.0 + (q % 2 == 0 ? 0 : 7)
                    brass(tq, low, beat * 0.9, 0.4, bright: 0.42, players: 3, accent: q == 0 ? 1.2 : 1)
                    brass(tq, low + 12, beat * 0.85, 0.14, bright: 0.4, players: 1)
                    // on the last beat of a bar the tubas walk up to the next one
                    if q == 3 { brass(tq + beat / 2, low + 2, beat * 0.42, 0.26, bright: 0.42, players: 2) }
                    // the horns off the beat
                    for note in bar.1 { brass(tq + beat / 2, note, beat * 0.3, 0.055, bright: 0.5, players: 2) }
                    // the big drum on every beat, heavier on one and three, with the cymbal
                    let heavy = q % 2 == 0 ? 1.0 : 0.55
                    add(tq, 0.32) { x in 0.3 * heavy * exp(-x * 11) * sin(2 * .pi * (54 + 22 * exp(-x * 28)) * x) }
                    var held = 0.0
                    add(tq + 0.004, 0.5) { x in
                        let w = noise(); let hp = w - held; held = w
                        return 0.035 * heavy * exp(-x * 7) * hp
                    }
                    // the snare: a tap on every eighth, a crack on two and four
                    snare(tq, q % 2 == 1 ? 0.2 : 0.07)
                    snare(tq + beat / 2, 0.06)
                }
                // trombones hold the chord, swelling a little through the bar
                for note in bar.1 { brass(t, note - 12, beat * 3.7, 0.04, bright: 0.6, players: 1) }
                // a roll into the next phrase, growing
                if b % 4 == 3 { for r in 0..<8 { snare(t + 3 * beat + Double(r) * beat / 8, 0.05 + 0.02 * Double(r)) } }
            }
            var at = 0.0
            for (i, (note, len)) in melody.enumerated() {
                let dur = Double(len) * beat / 2
                if note > 0 {
                    let onBar = Int((at / beat).rounded()) % 4 == 0 && at.truncatingRemainder(dividingBy: beat) < 0.01
                    // short notes are played short, long ones held
                    let held = len >= 2 ? dur * 0.9 : dur * 0.7
                    // (the trumpets play it in their middle register, an octave under where it is written here: up
                    // high it was shrill and thin)
                    brass(at, note - 12, held, 0.17, bright: 0.85, players: 3, accent: onBar ? 1.15 : 1)
                    brass(at, thirdBelow(note) - 12, held, 0.1, bright: 0.55, players: 2)
                    // the glockenspiel on top, only a glint (louder, its pure tones were part of the flute sound)
                    let f = freq(note + 12), ring = 0.011 * (0.8 + rnd() * 0.4)
                    add(at + (rnd() - 0.5) * 0.01, 0.6) { x in
                        ring * (exp(-x * 7) * sin(2 * .pi * f * x) + 0.4 * exp(-x * 12) * sin(2 * .pi * f * 2.76 * x) + 0.2 * exp(-x * 20) * sin(2 * .pi * f * 5.4 * x))
                    }
                }
                _ = i
                at += dur
            }
            // the room: four short echoes fed back on themselves, run twice round the loop (the second time round
            // it carries the tail of the first, so the loop has no seam)
            var wet = [Double](repeating: 0, count: n)
            for (delay, gain) in [(1310, 0.74), (1637, 0.72), (1811, 0.70), (1999, 0.68)] {
                var line = [Double](repeating: 0, count: delay)
                var p = 0
                for i in 0..<(2 * n) {
                    let y = dry[i % n] + line[p] * gain
                    line[p] = y
                    p = (p + 1) % delay
                    if i >= n { wet[i - n] += y * 0.25 }
                }
            }
            for i in 0..<n { out[i] = Float(dry[i] * 0.82 + wet[i] * 0.2) }
        }
    }

    // ------------------------------------------------------------------ nytår
    /// New Year's tune, to the rockets: "Auld Lang Syne", verse and refrain (16 bars of 4/4, about 29 s, looping).
    /// The melody is traditional (Scottish, 18th century) and free of rights; this arrangement is ours: a soft
    /// reed voice like an accordion over a slow bass and a held chord.
    static func auldLangSyne() -> AVAudioPCMBuffer? {
        let beat = 0.46
        let C4 = 60, D4 = 62, F4 = 65, G4 = 67, A4 = 69, C5 = 72, D5 = 74
        // every bar is a dotted quarter, an eighth and two quarters; the long notes take three beats, and the
        // fourth is the upbeat to the next line
        let melody: [(Int, Double)] = [
            (F4, 1.5), (F4, 0.5), (F4, 1), (A4, 1),   (G4, 1.5), (F4, 0.5), (G4, 1), (A4, 1),
            (F4, 1.5), (F4, 0.5), (A4, 1), (C5, 1),   (D5, 3), (D5, 1),
            (C5, 1.5), (A4, 0.5), (A4, 1), (F4, 1),   (G4, 1.5), (F4, 0.5), (G4, 1), (A4, 1),
            (F4, 1.5), (D4, 0.5), (D4, 1), (C4, 1),   (F4, 3), (D5, 1),
            (C5, 1.5), (A4, 0.5), (A4, 1), (F4, 1),   (G4, 1.5), (F4, 0.5), (G4, 1), (D5, 1),
            (C5, 1.5), (A4, 0.5), (A4, 1), (C5, 1),   (D5, 3), (D5, 1),
            (C5, 1.5), (A4, 0.5), (A4, 1), (F4, 1),   (G4, 1.5), (F4, 0.5), (G4, 1), (A4, 1),
            (F4, 1.5), (D4, 0.5), (D4, 1), (C4, 1),   (F4, 3), (C4, 1),
        ]
        // one chord a bar: F, C, F, B flat | F, C, B flat, F, twice (root, third, fifth)
        let F = [41, 57, 60], Cc = [36, 55, 60], Bb = [34, 58, 62]
        let chords = [F, Cc, F, Bb, F, Cc, Bb, F, F, Cc, F, Bb, F, Cc, Bb, F]
        func freq(_ midi: Int) -> Double { 440 * pow(2, Double(midi - 69) / 12) }
        let total = melody.reduce(0) { $0 + $1.1 } * beat
        return makeBuffer(seconds: total) { out, n in
            // the melody: two reeds a few cents apart (their slow beating is the accordion's tremolo)
            var t0 = 0.0
            for (note, len) in melody {
                let f = freq(note), dur = len * beat
                let start = Int(t0 * sampleRate), count = Int(dur * sampleRate)
                for k in 0..<count where start + k < n {
                    let t = Double(k) / sampleRate, left = dur - t
                    let env = min(1, t / 0.035) * min(1, left / 0.07) * (0.85 + 0.15 * exp(-t * 2.5))
                    var v = 0.0
                    for (mult, amp) in [(1.0, 1.0), (2.0, 0.42), (3.0, 0.2), (4.0, 0.1), (5.0, 0.05)] {
                        v += amp * (sin(2 * .pi * f * mult * t) + 0.8 * sin(2 * .pi * f * 1.006 * mult * t))
                    }
                    out[start + k] += Float(v * env * 0.085)
                }
                t0 += dur
            }
            // the left hand: the root on the first beat, the chord on the second and fourth, each bar fading in
            // and out so the loop has no click
            for (b, chord) in chords.enumerated() {
                let barStart = Double(b * 4) * beat
                func tone(_ at: Double, _ midi: Int, _ len: Double, _ amp: Double) {
                    let f = freq(midi)
                    let start = Int((barStart + at * beat) * sampleRate), count = Int(len * beat * sampleRate)
                    for k in 0..<count where start + k < n {
                        let t = Double(k) / sampleRate, u = Double(k) / Double(count)
                        let env = min(1, t / 0.02) * (1 - u) * (1 - u)
                        out[start + k] += Float(amp * env * (sin(2 * .pi * f * t) + 0.35 * sin(4 * .pi * f * t) + 0.12 * sin(6 * .pi * f * t)))
                    }
                }
                tone(0, chord[0], 2.2, 0.2)
                tone(2, chord[0] + 7, 1.8, 0.12)
                for at in [1.0, 3.0] { tone(at, chord[1], 0.9, 0.06); tone(at, chord[2], 0.9, 0.06) }
            }
        }
    }

    /// Midnight: twelve strokes of a tower bell, one every 1.3 s, each ringing on under the next. The partials are
    /// a bell's (hum, prime, minor third, fifth, octave and above), the low ones ringing longest.
    static func midnightBell() -> AVAudioPCMBuffer? {
        let gap = 1.3
        return makeBuffer(seconds: gap * 12 + 4.5) { out, n in
            let f = 233.0
            let partials: [(Double, Double, Double)] = [(0.5, 0.55, 0.55), (1, 1, 0.9), (1.19, 0.6, 1.3), (1.5, 0.35, 1.8), (2, 0.5, 2.2), (2.74, 0.22, 3.2), (4.07, 0.12, 5)]
            for s in 0..<12 {
                let start = Int(Double(s) * gap * sampleRate), count = Int(5.5 * sampleRate)
                for k in 0..<count where start + k < n {
                    let t = Double(k) / sampleRate
                    var v = 0.0
                    for (mult, amp, decay) in partials { v += amp * exp(-t * decay) * sin(2 * .pi * f * mult * t) }
                    // the clapper's knock
                    v += 0.5 * exp(-t * 60) * sin(2 * .pi * 1300 * t)
                    out[start + k] += Float(v * min(1, t / 0.003) * 0.16)
                }
            }
            let fade = Int(0.6 * sampleRate)
            for i in 0..<fade where n - 1 - i >= 0 { out[n - 1 - i] *= Float(i) / Float(fade) }
        }
    }

    /// The wind Halloween's ghosts blow the leaves away with: a hollow rush of air that rises and falls, and under
    /// it two wavering "oooo" voices a third apart. A 4 s loop: every tone and every swell is a whole number of
    /// cycles in it, and the air is made a little longer and faded into its own start, so there is no seam.
    static func ghostWind() -> AVAudioPCMBuffer? {
        let len = 4.0
        return makeBuffer(seconds: len) { out, n in
            var rng = SeededRandom(seed: 3110)
            let over = Int(0.3 * sampleRate)
            var air = [Double](repeating: 0, count: n + over)
            var low = 0.0, band = 0.0
            for i in 0..<(n + over) {
                let t = Double(i) / sampleRate
                // a resonance that slides up and down between about 350 and 900 Hz
                let fc = 620 + 280 * sin(2 * .pi * 0.5 * t)
                let f = 2 * sin(.pi * fc / sampleRate)
                let high = (Double(rng.next()) * 2 - 1) - low - 0.35 * band
                band += f * high
                low += f * band
                air[i] = band * (0.6 + 0.4 * sin(2 * .pi * 0.25 * t))
            }
            for i in 0..<over { let k = Double(i) / Double(over); air[i] = air[i] * k + air[n + i] * (1 - k) }
            for i in 0..<n {
                let t = Double(i) / sampleRate
                let swell = 0.5 + 0.5 * sin(2 * .pi * 0.25 * t - 1)
                let vib = 1 + 0.012 * sin(2 * .pi * 5 * t)
                let voices = sin(2 * .pi * 330 * vib * t) + 0.8 * sin(2 * .pi * 392 * vib * t + 1) + 0.25 * sin(2 * .pi * 660 * vib * t)
                out[i] = Float(air[i] * 0.22 + voices * swell * 0.035)
            }
        }
    }

    // ------------------------------------------------------------------ de dødes dag
    /// The butterflies' tune: an original little waltz in D minor (16 bars of 3/4, about 18 s, looping) in the
    /// style of a Mexican son: the melody on a marimba (long notes rolled, as marimba players do) over a guitar
    /// that plays the bass on the first beat and strums the chord on the second and third (down, up, down).
    /// Written for JuleHygge, so it is free of rights.
    static func muertosSon() -> AVAudioPCMBuffer? {
        let beat = 0.38
        let A4 = 69, Cs5 = 73, C5 = 72, D5 = 74, E5 = 76, F5 = 77, G5 = 79, A5 = 81, Bb5 = 82, C6 = 84, D6 = 86
        let melody: [(Int, Double)] = [
            (A4, 1), (D5, 1), (F5, 1),            (A5, 2), (G5, 0.5), (F5, 0.5),
            (E5, 1.5), (F5, 0.5), (G5, 1),        (A5, 2), (0, 1),
            (F5, 1), (E5, 0.5), (D5, 0.5), (F5, 1), (A5, 1), (D6, 1), (A5, 1),
            (Bb5, 1), (A5, 0.5), (G5, 0.5), (F5, 1), (E5, 2), (0, 1),
            (C5, 1), (F5, 1), (A5, 1),            (C6, 2), (A5, 1),
            (Bb5, 1), (G5, 1), (E5, 1),           (E5, 1), (G5, 1), (Bb5, 1),
            (A5, 1.5), (G5, 0.5), (F5, 1),        (F5, 1), (E5, 0.5), (D5, 0.5), (A5, 1),
            (G5, 1), (E5, 1), (Cs5, 1),           (D5, 2), (0, 1),
        ]
        // the guitar's chords, lowest string first (the first note is the bass)
        let Dm = [50, 57, 62, 65], A7 = [45, 52, 55, 61, 64], Gm = [43, 50, 55, 58, 62], Fmaj = [41, 48, 53, 57, 60], C7 = [48, 52, 58, 60, 64]
        let chords = [Dm, Dm, A7, A7, Dm, Dm, Gm, A7, Fmaj, Fmaj, C7, C7, Gm, Dm, A7, Dm]
        let totalBeats = melody.reduce(0) { $0 + $1.1 }
        let n = Int(totalBeats * beat * sampleRate)
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1),
              let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n)) else { return nil }
        buf.frameLength = AVAudioFrameCount(n)
        let out = buf.floatChannelData![0]
        for i in 0..<n { out[i] = 0 }
        func freq(_ midi: Int) -> Double { 440 * pow(2, Double(midi - 69) / 12) }
        var rng = SeededRandom(seed: 1102)

        /// One marimba stroke: the bar's fundamental with its 4th and 10th partials (a marimba bar is tuned so),
        /// all dying fast, plus a soft knock of the mallet. Wraps round the loop's end, so the seam is clean.
        func strike(_ t0: Double, _ midi: Int, _ amp: Double) {
            let f = freq(midi)
            let start = Int(t0 * sampleRate), count = Int(1.2 * sampleRate)
            for k in 0..<count {
                let t = Double(k) / sampleRate
                let env = min(1, t / 0.002)
                var v = exp(-t * 4.5) * sin(2 * .pi * f * t)
                v += 0.22 * exp(-t * 14) * sin(2 * .pi * f * 4 * t)
                v += 0.05 * exp(-t * 30) * sin(2 * .pi * f * 10 * t)
                v += 0.15 * exp(-t * 300) * sin(2 * .pi * 180 * t)
                out[(start + k) % n] += Float(v * env * amp)
            }
        }

        /// One plucked string (Karplus-Strong): a burst of soft noise circulating in a delay line one period
        /// long, averaged a little each round, so it rings and darkens like a nylon string.
        func pluck(_ t0: Double, _ midi: Int, _ amp: Double, _ len: Double) {
            let period = max(2, Int(sampleRate / freq(midi)))
            var line = [Double](repeating: 0, count: period)
            var prev = 0.0
            for i in 0..<period { let r = Double(rng.next()) * 2 - 1; prev = prev * 0.5 + r * 0.5; line[i] = prev }
            let start = Int(t0 * sampleRate), count = Int(len * sampleRate)
            var i = 0
            for k in 0..<count {
                let j = i % period, j2 = (i + 1) % period
                let v = line[j]
                line[j] = 0.4985 * (line[j] + line[j2])
                let fadeOut = k > count - 800 ? Double(count - k) / 800 : 1
                out[(start + k) % n] += Float(v * amp * fadeOut)
                i += 1
            }
        }

        func strum(_ t0: Double, _ chord: [Int], down: Bool, _ amp: Double) {
            let strings = down ? Array(chord.dropFirst()) : Array(chord.suffix(3).reversed())
            for (k, m) in strings.enumerated() { pluck(t0 + Double(k) * 0.011, m, amp, beat * 1.4) }
        }

        // melody: short notes struck once, long ones rolled
        var t = 0.0
        for (note, len) in melody {
            if note > 0 {
                if len >= 1.5 {
                    var r = 0.0
                    while r < len * beat - 0.1 { strike(t + r, note, r == 0 ? 0.30 : 0.17); r += 0.085 }
                } else {
                    strike(t, note, 0.30)
                }
            }
            t += len * beat
        }
        // guitar: bass on 1, strum down on 2, up on the "and", down on 3
        for (b, chord) in chords.enumerated() {
            let t0 = Double(b * 3) * beat
            pluck(t0, chord[0], 0.38, beat * 2.2)
            strum(t0 + beat, chord, down: true, 0.16)
            strum(t0 + beat * 1.5, chord, down: false, 0.10)
            strum(t0 + beat * 2, chord, down: true, 0.14)
        }

        var peak: Float = 0
        for i in 0..<n { peak = max(peak, abs(out[i])) }
        if peak > 0.9 { let k = 0.9 / peak; for i in 0..<n { out[i] *= k } }
        return buf
    }
}
