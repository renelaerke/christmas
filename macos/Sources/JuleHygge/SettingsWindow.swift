import AppKit

/// The settings window, as src/SettingsWindow.cs on Windows: every option that used to be an item in the menu, on
/// pages, and the global hotkeys. The menu keeps only the quick actions (buildStatusItem). A change takes effect at
/// once and is saved, exactly as a click in the menu did; the texts follow the theme and the language as the menu's
/// do (`themeText`), and are set again whenever either changes (`applyTexts`). The window is drawn in the colours
/// of the theme that is on (SettingsUI.swift). The Mac has one page Windows has not: JuleHygge Kamera.
extension Controller {
    /// Opens the window, or brings the one that is open to the front (there is never more than one).
    /// `page`: the page to show, counted from 0 (nil = leave it where it is).
    func showSettings(page: Int? = nil) {
        let w = settingsWindow ?? SettingsWindow(controller: self)
        if settingsWindow == nil {
            settingsWindow = w
            // in the middle of the screen the mouse is on
            let mouse = NSEvent.mouseLocation
            let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
            if let area = screen?.visibleFrame {
                w.setFrameOrigin(NSPoint(x: area.midX - w.frame.width / 2, y: area.midY - w.frame.height / 2))
            }
        }
        if let page { w.showPage(page) }
        w.applyTexts()
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
    }

    /// Brings the open window up to date after a change made elsewhere (the menu, a hotkey).
    func refreshSettings() { settingsWindow?.applyTexts() }

    /// Test aid (--indstillinger-billeder=DIR): every page as a PNG, drawn by the window itself without showing it
    /// (a picture of the screen could catch someone else's window, and a window popping up disturbs the user).
    func writeSettingsPictures(to dir: String) {
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let w = SettingsWindow(controller: self)
        for i in 0..<SettingsWindow.pageNames.count {
            w.showPage(i)
            w.applyTexts()
            guard let view = w.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?
                .write(to: URL(fileURLWithPath: dir).appendingPathComponent(String(format: "side-%d.png", i)))
        }
        w.close()
    }

    /// The text of something that follows the theme, in the user's language, from its Christmas text: the autumn
    /// text, the text on De dødes dag, the text for each folk that is not called nisser, and the other themes' own
    /// tables (by the Christmas text). nil when the theme that is on does not have the thing at all. The menu and
    /// the settings window both ask here.
    func themeText(_ jul: String, _ efteraar: String?, _ muertos: String?, folk f: [Folk: String] = [:]) -> String? {
        switch theme {
        case .karneval:
            if muertos == nil || Self.karnevalHidden.contains(jul) { return nil }
            return L((carnival == .rhein ? Self.rheinTitles[jul] : nil) ?? Self.karnevalTitles[jul] ?? jul)
        case .nytaar:
            if Self.nytaarHidden.contains(jul) { return nil }
            return L(Self.nytaarTitles[jul] ?? jul)
        case .halloween:
            if muertos == nil || Self.halloweenHidden.contains(jul) { return nil }
            return L(Self.halloweenTitles[jul] ?? jul)
        case .muertos:
            return muertos.map { L($0) }
        case .efteraar:
            return efteraar.map { L($0) }
        case .jul:
            let own = f[folk]
            return own == "" ? nil : L(own ?? jul)
        }
    }

    /// What the snowman is called and how far it has come, as the menu said it.
    var snowmanText: String {
        switch theme {
        case .karneval: return L(carnival == .rhein ? "Pragtvogn (trin {0} af {1})" : "Karnevalsvogn (trin {0} af {1})", snowmanStage, Self.snowmanMaxStage)
        case .nytaar: return L("Ur med pynt (trin {0} af {1})", snowmanStage, Self.snowmanMaxStage)
        case .halloween: return L("Græskarlygter (trin {0} af {1})", snowmanStage, Self.snowmanMaxStage)
        case .muertos: return L("Ofrenda (alter) (trin {0} af {1})", snowmanStage, Self.snowmanMaxStage)
        case .efteraar: return L("Høstak med fugleskræmsel (trin {0} af {1})", snowmanStage, Self.snowmanMaxStage)
        case .jul: return L("Snemand")
        }
    }

    /// What each hotkey does, in the user's language (the two that send something follow the theme).
    func hotkeyActionText(_ action: Int) -> String {
        switch action {
        case Hotkeys.boss: return L("Pause (skjul alt)")
        case Hotkeys.santa: return themeText("Send julemanden afsted nu!", "Send gæssene afsted nu!", "Send sommerfuglene afsted nu!") ?? L("Send julemanden afsted nu!")
        case Hotkeys.plow: return themeText("Send sneploven ud nu!", "Send løvsugeren ud nu!", "Send æselkærren ud nu!") ?? L("Send sneploven ud nu!")
        case Hotkeys.sound: return L("Lyd til/fra")
        default: return L("Åbn indstillinger")
        }
    }
}

/// (the settings, as every page reads and writes them: the app's one controller's)
private var cfg: Settings { controller.cfg }

final class SettingsWindow: NSWindow, NSWindowDelegate {
    private unowned let c: Controller
    private let nav = SideNav()
    private let content = FlippedView()
    private var pages: [NSScrollView] = []
    private var parts: [[NSView]] = []
    /// Sets every control from the settings and every text in the user's language: run by applyTexts.
    private var appliers: [() -> Void] = []
    private var page: [NSView] = []
    private var pageView: FlippedView!
    private var cards: ThemeCards!
    private lazy var images = DotImages(scale: 2)

    /// The pages' names (their Danish texts are the keys to the language files) and their SF Symbols.
    static let pageNames = ["Tema", "Vejr", "Figurer", "Lyd", "Kamera", "Skærm og strøm", "Genvejstaster", "Generelt"]
    static let pageSymbols = ["paintpalette", "cloud.snow", "person.2", "speaker.wave.2", "video", "display", "keyboard", "gearshape"]
    static let hotkeyPage = 6

    private let width: CGFloat = 860, height: CGFloat = 640, side: CGFloat = 214, margin: CGFloat = 26

    init(controller: Controller) {
        c = controller
        super.init(contentRect: NSRect(x: 0, y: 0, width: 860, height: 640), styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        delegate = self
        let root = FlippedView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        contentView = root
        nav.frame = NSRect(x: 0, y: 0, width: side, height: height)
        nav.symbols = Self.pageSymbols
        nav.nameOf = { L(Self.pageNames[$0]) }
        nav.brand = "Jule-hygge"
        nav.logo = AppIcon.image(size: 64, background: true)
        nav.changed = { [weak self] in self?.showPage($0) }
        content.frame = NSRect(x: side, y: 0, width: width - side, height: height)
        content.wantsLayer = true
        content.layer?.backgroundColor = Ui.paper.cgColor
        root.addSubview(nav)
        root.addSubview(content)

        themePage(); weatherPage(); charactersPage(); soundPage(); cameraPage(); displayPage(); hotkeyPage(); generalPage()
        showPage(0)
    }

    func showPage(_ index: Int) {
        guard pages.indices.contains(index) else { return }
        nav.selected = index
        for (i, p) in pages.enumerated() { p.isHidden = i != index }
        makeFirstResponder(nil)
    }

    /// Every text in the user's language and the theme's words, every value as it stands in the settings, and the
    /// window in the colours of the theme that is on.
    func applyTexts() {
        Ui.now = Ui.themes[max(0, min(Ui.themes.count - 1, cfg.theme))]
        title = "Jule-hygge: " + L("Indstillinger")
        for a in appliers { a() }
        for i in pages.indices { arrange(i) }
        func redraw(_ v: NSView) { v.needsDisplay = true; v.subviews.forEach(redraw) }
        if let v = contentView { redraw(v) }
    }

    /// Lays a page's parts out from the top down, each as high as its texts need.
    private func arrange(_ index: Int) {
        let w = content.frame.width - 2 * margin
        var y: CGFloat = 22
        for part in parts[index] {
            if let row = part as? SettingRow { row.apply?(); row.arrange(w); if row.isHidden { continue } }
            else if let head = part as? PageHead { head.arrange(w) }
            else if let cards = part as? ThemeCards { cards.setFrameSize(NSSize(width: w, height: cards.neededHeight(w))) }
            part.setFrameOrigin(NSPoint(x: margin, y: y))
            y += part.frame.height + (part is PageHead ? 14 : 8)
        }
        // (a little air under the last part, also when the page scrolls)
        if let doc = pages[index].documentView { doc.setFrameSize(NSSize(width: content.frame.width, height: max(content.frame.height, y + 14))) }
    }

    /// Esc closes the window, unless a hotkey field is reading the keyboard (it handles Esc itself).
    override func cancelOperation(_ sender: Any?) { if !(firstResponder is KeyField) { close() } }

    func windowWillClose(_ notification: Notification) {
        makeFirstResponder(nil)
        c.suspendHotkeys(false)
        if c.settingsWindow === self { c.settingsWindow = nil }
    }

    /// A setter run by a control: saved at once, and everything that may depend on it is brought up to date.
    private func changed(_ set: () -> Void) {
        set()
        cfg.save()
        applyTexts()
    }

    // ------------------------------------------------------------ the kinds of parts
    /// A text and whether it is shown, both asked again whenever the theme or the language changes.
    private struct Wording { let text: () -> String; let shown: () -> Bool }
    private func plain(_ da: String) -> Wording { Wording(text: { L(da) }, shown: { true }) }
    private func themed(_ jul: String, _ efteraar: String?, _ muertos: String?, folk: [Folk: String] = [:]) -> Wording {
        Wording(text: { [unowned self] in c.themeText(jul, efteraar, muertos, folk: folk) ?? L(jul) },
                shown: { [unowned self] in c.themeText(jul, efteraar, muertos, folk: folk) != nil })
    }

    private func newPage(_ index: Int, _ about: String) {
        let scroll = NSScrollView(frame: content.bounds)
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = true
        scroll.backgroundColor = Ui.paper
        pageView = FlippedView(frame: content.bounds)
        scroll.documentView = pageView
        content.addSubview(scroll)
        pages.append(scroll)
        page = []
        parts.append([])
        let head = PageHead()
        head.background = Ui.paper
        head.title = { L(Self.pageNames[index]) }
        head.about = { L(about) }
        add(head)
    }

    @discardableResult
    private func add<T: NSView>(_ part: T) -> T {
        pageView.addSubview(part)
        parts[parts.count - 1].append(part)
        return part
    }

    @discardableResult
    private func row(_ name: Wording, _ editor: NSView?, help: String? = nil) -> SettingRow {
        let r = SettingRow(editor: editor)
        r.title = name.text
        r.shown = name.shown
        if let help { r.help = { L(help) } }
        return add(r)
    }

    private var editorRoom: CGFloat { content.frame.width - 2 * margin - 28 }

    /// On or off.
    private func toggle(_ name: Wording, _ get: @escaping () -> Bool, _ set: @escaping (Bool) -> Void, help: String? = nil) {
        let sw = ToggleSwitch()
        sw.changed = { [unowned self] v in changed { set(v) } }
        row(name, sw, help: help).apply = { sw.isOn = get() }
    }

    /// One of a few short choices, side by side: beside the name if there is room, otherwise under it.
    private func segments(_ name: Wording, _ names: @escaping () -> [String], _ values: [Int], _ get: @escaping () -> Int,
                          _ set: @escaping (Int) -> Void, help: String? = nil) {
        let seg = Segmented()
        seg.changed = { [unowned self] i in changed { set(values[i]) } }
        let r = row(name, seg, help: help)
        appliers.append { [unowned self] in
            seg.setItems(names(), most: editorRoom)
            r.below = seg.frame.width > editorRoom * 0.56
            seg.selected = values.firstIndex(of: get()) ?? -1
        }
    }

    /// One of a longer list, or of choices with long texts: a pop-up.
    private func dropdown(_ name: Wording, _ names: @escaping () -> [String], _ values: [Int], _ get: @escaping () -> Int,
                          _ set: @escaping (Int) -> Void, help: String? = nil) {
        let list = Picker()
        list.changed = { [unowned self] i in changed { set(values[i]) } }
        let r = row(name, list, help: help)
        appliers.append { [unowned self] in
            list.setItems(names(), most: editorRoom)
            r.below = list.frame.width > editorRoom * 0.5
            list.selected = values.firstIndex(of: get()) ?? -1
        }
    }

    /// A button on its own under the rows (or in a row, with `name`).
    @discardableResult
    private func button(_ text: @escaping () -> String, name: Wording? = nil, _ action: @escaping () -> Void) -> FlatButton {
        let b = FlatButton()
        b.clicked = action
        if let name { row(name, b) } else { b.background = Ui.paper; add(b) }
        appliers.append { b.setText(text()) }
        return b
    }

    private func each(_ da: String...) -> () -> [String] { { da.map { L($0) } } }

    // ------------------------------------------------------------ the pages
    private func themePage() {
        newPage(0, "Vælg, hvad der falder, flyver og går på dit skrivebord.")
        cards = add(ThemeCards())
        cards.chosen = { cfg.theme }
        cards.nameOf = { L(Theme.names[$0]) }
        cards.picture = { [unowned self] theme, size in ThemePreview.image(theme: theme, carnival: c.carnival, size: size, images: images) }
        cards.choose = { [unowned self] theme in
            if cfg.theme != theme { cfg.theme = theme; cfg.save(); c.themeChanged(); applyTexts() }
        }
        // which carnival: only in the Karneval theme (its card shows the one chosen)
        dropdown(Wording(text: { L("Karneval fra") }, shown: { [unowned self] in c.theme == .karneval }),
                 { [unowned self] in [L("Automatisk efter sprog og land ({0})", L(Carnival.system.name))] + Carnival.names.map { L($0) } },
                 [0] + Carnival.allCases.map(\.rawValue), { cfg.carnival },
                 { [unowned self] v in cfg.carnival = v; c.buildOverlays(); c.warmCarnivalSound(); cards.forget() })
        // Nisser or elves: only in the Christmas theme, as the carnival's form is only in the carnival's. Automatic
        // follows the Mac's language and region; the others are for when that is wrong. (In the other themes the
        // walkers are animals, calacas and so on, whatever the folk.)
        dropdown(themed("Nisser eller alfer", nil, nil),
                 { [L("Automatisk efter sprog og land ({0})", L(Folk.system.name))] + Folk.names.map { L($0) } },
                 [0] + Folk.allCases.map(\.rawValue), { cfg.folk }, { cfg.folk = $0 })
    }

    private func weatherPage() {
        newPage(1, "Hvor meget der falder, og hvor det lægger sig.")
        toggle(themed("Snevejr", "Løvfald", "Kronblade fra tagetes"), { cfg.snow }, { cfg.snow = $0 })
        segments(themed("Snemængde", "Mængde af blade", "Mængde af kronblade"),
                 { [unowned self] in [c.themeText("Let sne", "Få blade", "Få kronblade") ?? L("Let sne"), L("Normal"),
                                      c.themeText("Snestorm", "Efterårsstorm", "Kronbladsstorm") ?? L("Snestorm"), L("Skiftende vejr")] },
                 [0, 1, 2, 3], { cfg.snowLevel }, { cfg.snowLevel = $0 })
        toggle(themed("Sne i bunden af skærmen", "Blade i bunden af skærmen", "Tagetes-tæppe i bunden af skærmen"), { cfg.snowGround }, { cfg.snowGround = $0 })
        toggle(themed("Sne på vinduerne", "Blade på vinduerne", "Kronblade på vinduerne"), { cfg.windowSnow }, { cfg.windowSnow = $0 },
               help: "Lægger sig på overkanten af dine åbne vinduer.")
    }

    private func charactersPage() {
        newPage(2, "Hvem der kommer forbi, og hvor mange.")
        toggle(themed("Julemanden", "Trækgæs", "Monarksommerfugle"), { cfg.santa }, { cfg.santa = $0 })
        toggle(themed("Sneplov rydder sneen", "Løvsuger rydder bladene", "Æselkærre samler kronbladene"), { cfg.plow }, { cfg.plow = $0 })
        toggle(Wording(text: { [unowned self] in c.snowmanText }, shown: { true }), { cfg.snowman }, { cfg.snowman = $0 })
        // (the kite only exists in autumn)
        toggle(Wording(text: { L("Drage") }, shown: { [unowned self] in c.theme == .efteraar }), { cfg.kite }, { cfg.kite = $0 })
        toggle(themed("Nisser", "Pindsvin og egern", "Calacas (skeletter)",
                      folk: [.alfer: "Alfer", .wichtel: "Wichtel", .kabouter: "Kabouters", .paekapikk: "Päkapikud"]), { cfg.nisser }, { cfg.nisser = $0 })
        segments(themed("Antal nisser pr. skærm", "Antal dyr pr. skærm", "Antal calacas pr. skærm",
                        folk: [.alfer: "Antal alfer pr. skærm", .wichtel: "Antal Wichtel pr. skærm", .kabouter: "Antal kabouters pr. skærm", .paekapikk: "Antal päkapikud pr. skærm"]),
                 { ["1", "2", "3", "5", "8", "12"] }, [1, 2, 3, 5, 8, 12], { cfg.nisseCount }, { cfg.nisseCount = $0 })
    }

    private func soundPage() {
        // Sound is off by default; each source is switched on separately.
        newPage(3, "Lyden er slået fra, indtil du slår den til.")
        toggle(themed("Lyd: bjælder og jingle når julemanden flyver", "Lyd: gåsetræk når gæssene flyver", "Lyd: guitar og marimba når sommerfuglene flyver"),
               { cfg.sound }, { [unowned self] in cfg.sound = $0; c.warmCarnivalSound() })
        toggle(themed("Lyd: motor, skraben og horn fra sneploven", "Lyd: motor, sug og horn fra løvsugeren", "Lyd: hovtramp, hjulknirk og æselbrøl fra æselkærren"),
               { cfg.plowSound }, { cfg.plowSound = $0 })
        segments(plain("Lydstyrke"), each("Lav", "Middel", "Høj"), [0, 1, 2], { cfg.soundLevel }, { cfg.soundLevel = $0 })
    }

    /// JuleHygge Kamera (the Mac only): what one wears in the camera picture, and the camera itself.
    private func cameraPage() {
        newPage(4, "Udklædning og baggrund i Teams og andre apps, der bruger kameraet.")
        toggle(plain("Pause skærmene mens JuleHygge Kamera bruges"), { cfg.cameraPausesScreens }, { cfg.cameraPausesScreens = $0 })
        // Halloween has one choice in the place of hat, beard and suit: the two costumes are alternatives
        dropdown(Wording(text: { L("Udklædning i kameraet") }, shown: { [unowned self] in c.theme == .halloween }),
                 each("Ingen", "Heksehat og heksenæse", "Græskarhoved"), [0, 1, 2], { cfg.cameraHalloween }, { cfg.cameraHalloween = $0 })
        toggle(themed("Nissehue på i kameraet", "Sydvest på i kameraet", "Blomsterkrans i håret i kameraet",
                      folk: [.alfer: "Alfehue på i kameraet", .wichtel: "Wichtelhue på i kameraet", .kabouter: "Kabouterhue på i kameraet", .paekapikk: "Päkapikk-hue på i kameraet"]),
               { cfg.cameraHat }, { cfg.cameraHat = $0 })
        toggle(themed("Nisseskæg i kameraet", nil, "Calavera-sminke på ansigtet i kameraet",
                      folk: [.alfer: "", .wichtel: "Wichtelskæg i kameraet", .kabouter: "Kabouterskæg i kameraet", .paekapikk: ""]),
               { cfg.cameraBeard }, { cfg.cameraBeard = $0 })
        toggle(themed("Nissedragt i kameraet", "Regnfrakke i kameraet", nil,
                      folk: [.alfer: "Alfedragt i kameraet", .wichtel: "Wichtelfrakke i kameraet", .kabouter: "Kabouterjakke i kameraet", .paekapikk: "Päkapikk-dragt i kameraet"]),
               { cfg.cameraSuit }, { cfg.cameraSuit = $0 })
        toggle(themed("Nisser og sne foran mig i kameraet", "Dyr og blade foran mig i kameraet", "Calacas og kronblade foran mig i kameraet",
                      folk: [.alfer: "Alfer og sne foran mig i kameraet", .wichtel: "Wichtel og sne foran mig i kameraet", .kabouter: "Kabouters og sne foran mig i kameraet", .paekapikk: "Päkapikud og sne foran mig i kameraet"]),
               { cfg.cameraFront }, { cfg.cameraFront = $0 })
        button({ L("Installér JuleHygge Kamera (baggrund i Teams)…") }) { [unowned self] in c.cameraInstaller.install() }
        button({ L("Fjern JuleHygge Kamera") }) { [unowned self] in c.cameraInstaller.remove() }
    }

    private func displayPage() {
        newPage(5, "Hvor det vises, og hvor meget strøm det må bruge.")
        toggle(themed("Julelys", "Løvranke med lygter", "Papel picado"), { cfg.lights }, { cfg.lights = $0 })
        // which lights the Christmas theme hangs up (LightStyles.swift): the other themes have garlands of their own
        dropdown(Wording(text: { L("Julelysets stil") }, shown: { [unowned self] in c.theme == .jul && cfg.lights }),
                 { LightStyles.names.map { L($0) } }, Array(0..<LightStyles.count), { cfg.lightStyle },
                 { [unowned self] in cfg.lightStyle = $0; c.buildOverlays() })
        // cluster lights round the windows on the desktop (WindowLights.swift)
        toggle(Wording(text: { L("Lys om vinduerne") }, shown: { [unowned self] in c.theme == .jul && cfg.lights }), { cfg.windowLights }, { cfg.windowLights = $0 },
               help: "Varme klyngelys rundt om kanten af de vinduer, der står på skrivebordet.")
        toggle(plain("Vis på alle skærme"), { cfg.allScreens }, { [unowned self] in cfg.allScreens = $0; c.buildOverlays() })
        toggle(plain("Pause ved fuldskærm (spil/film)"), { cfg.pauseFullscreen }, { cfg.pauseFullscreen = $0 },
               help: "Holder pause, mens et spil eller en film fylder hele skærmen.")
        dropdown(plain("Strømspare"),
                 { [unowned self] in [c.themeText("Fra - fuld sne på hele skærmen", "Fra - blade på hele skærmen", "Fra - kronblade på hele skærmen") ?? L("Fra - fuld sne på hele skærmen"),
                                      c.themeText("Til - sne kun nederst, stille blæser", "Til - blade kun nederst, stille blæser", "Til - kronblade kun nederst, stille blæser") ?? L("Til - sne kun nederst, stille blæser"),
                                      L("Kun på batteri eller i strømsparetilstand")] },
                 [0, 1, 2], { cfg.powerSave }, { [unowned self] in cfg.powerSave = $0; c.updatePowerSave() })
        dropdown(plain("Billedfrekvens"),
                 { [unowned self] in [L("12 billeder/s - mindst strøm"), L("20 billeder/s - normal"),
                                      c.themeText("30 billeder/s - glattere sne", "30 billeder/s - glattere løvfald", "30 billeder/s - glattere kronbladsfald") ?? L("30 billeder/s - glattere sne"),
                                      L("60 billeder/s - helt glat, mest strøm")] },
                 [12, 20, 30, 60], { cfg.frameRate }, { [unowned self] in cfg.frameRate = $0; c.startTimer() })
    }

    private func generalPage() {
        newPage(7, "Start, sprog og opdateringer.")
        toggle(plain("Start ved login"), { Controller.autostart }, { [unowned self] in cfg.autostart = $0; Controller.setAutostart($0) })
        // The language: automatic (the Mac's own, or English when there is no file for it), and every language there
        // is a file for, each under its own name. (The row also says "Language", so it can be found by someone who
        // cannot read the language chosen.)
        let codes = [""] + Lang.listed.map(\.code)
        dropdown(Wording(text: { L("Sprog") == "Language" ? "Language" : L("Sprog") + " / Language" }, shown: { true }),
                 { [L("Automatisk ({0})", Lang.all[Lang.automatic]?.name ?? Lang.automatic)] + Lang.listed.map(\.name) },
                 Array(codes.indices), { codes.firstIndex(of: Lang.all[cfg.language] != nil ? cfg.language : "") ?? 0 },
                 { cfg.language = codes[$0]; Lang.setting = codes[$0] })
        if Updater.isReleaseBuild {
            toggle(plain("Opdatér automatisk"), { cfg.autoUpdate }, { cfg.autoUpdate = $0 })
            button({ L("Søg efter opdatering nu") }, name: Wording(text: { L("Version {0}", Updater.current) }, shown: { true })) { [unowned self] in
                c.checkForUpdate(manual: true)
            }
        } else {
            row(Wording(text: { L(Updater.notUpdatingReason) }, shown: { true }), nil)
        }
        button({ L("Licenser…") }) { LicenseWindow.show() }
    }

    // ------------------------------------------------------------ the hotkeys
    private var keyFields: [KeyField] = []
    /// What the user was told about a key just pressed (it stays until the next key or the next change).
    private var keyRemarks = [String?](repeating: nil, count: Hotkeys.count)

    private func hotkeyPage() {
        newPage(Self.hotkeyPage, "Taster, der virker i alle programmer. Klik i et felt, og tryk den tastekombination, du vil bruge. Esc fortryder.")
        for action in 0..<Hotkeys.count {
            let field = KeyField(), clear = FlatButton(), both = FlippedView()
            keyFields.append(field)
            both.addSubview(field)
            both.addSubview(clear)
            let r = row(Wording(text: { [unowned self] in c.hotkeyActionText(action) }, shown: { true }), both,
                        help: action == Hotkeys.boss ? "Skjuler alt med det samme og slår lyden fra. Tryk igen for at få det tilbage." : nil)
            r.note = { [unowned self] in keyRemarks[action] ?? (c.hotkeyRefused(action) && !field.reading ? L("Tasten bruges af et andet program") : "") }
            // While the field reads, the keys are let go of, so that pressing one that is in use reaches the field
            // instead of setting off its action.
            field.focusChanged = { [unowned self] reading in
                if reading { keyRemarks[action] = nil; c.suspendHotkeys(true) } else { c.suspendHotkeys(false); applyTexts() }
            }
            field.pressed = { [unowned self] code, flags in keyPressed(action, code, flags) }
            clear.clicked = { [unowned self] in keyRemarks[action] = nil; c.setHotkey(action, ""); applyTexts() }
            appliers.append { [unowned self] in
                field.key = c.hotkeyOf(action)
                field.empty = L("(ingen)")
                field.prompt = L("Tryk en tastekombination…")
                clear.setText(L("Ryd"))
                clear.setFrameOrigin(NSPoint(x: field.frame.width + 8, y: (field.frame.height - clear.frame.height) / 2))
                both.setFrameSize(NSSize(width: clear.frame.maxX, height: field.frame.height))
            }
        }
        button({ L("Nulstil til standard") }) { [unowned self] in
            makeFirstResponder(nil)   // (out of any field that is reading, so the keys are taken again)
            for i in 0..<Hotkeys.count { keyRemarks[i] = nil; c.setHotkey(i, "") }
            for i in 0..<Hotkeys.count { c.setHotkey(i, Hotkeys.defaults[i]) }
            applyTexts()
        }
    }

    /// A key pressed in a field. Esc leaves the key as it was; a combination without Ctrl, Alt or Cmd is refused,
    /// and so is one that another action already has.
    private func keyPressed(_ action: Int, _ code: UInt16, _ flags: NSEvent.ModifierFlags) {
        let mods = flags.intersection([.control, .option, .shift, .command])
        if code == 53 && mods.isEmpty { keyRemarks[action] = nil; makeFirstResponder(nil); return }   // Esc
        let key = Hotkeys.fromEvent(keyCode: code, flags: mods)
        if key.isEmpty { return }
        var remark: String?
        if Hotkeys.normal(key).isEmpty { remark = L("En genvejstast skal have Ctrl eller Alt") }
        for i in 0..<Hotkeys.count where remark == nil && i != action && c.hotkeyOf(i) == key {
            remark = L("Bruges allerede til: {0}", c.hotkeyActionText(i))
        }
        if let remark { keyRemarks[action] = remark; arrange(Self.hotkeyPage); parts[Self.hotkeyPage].forEach { $0.needsDisplay = true }; return }
        keyRemarks[action] = nil
        // (noted while the keys are let go of: it is registered with the others when the field stops reading, and
        // if another app has it then, the row says so)
        c.rememberHotkey(action, key)
        makeFirstResponder(nil)
    }
}

/// A plain flipped container.
final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}
