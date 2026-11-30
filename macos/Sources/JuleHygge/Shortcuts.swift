import AppKit

/// Boss mode and the global hotkeys (the keys themselves are in Hotkeys.swift), as src/Shortcuts.cs on Windows.
extension Controller {
    /// Registers the keys from the settings. Keys another app already has are named in one notification; the
    /// rest work, and so does the menu.
    func startHotkeys() {
        let h = Hotkeys { [weak self] in self?.onHotkey($0) }
        hotkeys = h
        var refused: [String] = []
        for i in 0..<Hotkeys.count where !h.set(i, cfg.hotkeys[i]) { refused.append(h.key(i)) }
        if !refused.isEmpty {
            notify(L("Genvejstaster"), L("{0} bruges af et andet program. Vælg en anden tast under Indstillinger.", refused.joined(separator: ", ")), opensCalendar: false)
        }
    }

    func hotkeyOf(_ action: Int) -> String { hotkeys?.key(action) ?? "" }
    func hotkeyRefused(_ action: Int) -> Bool { hotkeys?.refused(action) ?? false }

    /// Gives an action another key ("" = none), at once, and saves it. False if it is refused (another app has
    /// it): the key is kept as chosen, so the settings window can show the warning.
    @discardableResult
    func setHotkey(_ action: Int, _ key: String) -> Bool {
        guard let h = hotkeys else { return false }
        let ok = h.set(action, key)
        cfg.hotkeys[action] = h.key(action)
        cfg.save()
        return ok
    }

    /// A key chosen in the settings window while the keys are let go of: saved now, registered when they are taken again.
    func rememberHotkey(_ action: Int, _ key: String) {
        hotkeys?.remember(action, key)
        cfg.hotkeys[action] = hotkeys?.key(action) ?? ""
        cfg.save()
    }

    /// While the settings window reads a new key from the keyboard, the keys are let go of.
    func suspendHotkeys(_ suspend: Bool) { if suspend { hotkeys?.suspend() } else { hotkeys?.resume() } }

    private func onHotkey(_ action: Int) {
        switch action {
        case Hotkeys.boss: toggleBoss()
        case Hotkeys.santa:   // (the geese, the witch, the rockets: whatever the theme sends)
            if bossMode { return }
            if screensPausedForCamera { sendSantaToCamera() } else { launchSanta() }
        case Hotkeys.plow: if !bossMode { sendPlow() }
        case Hotkeys.sound: toggleSound()
        case Hotkeys.settings:
            // (after the hotkey's event has been handled)
            DispatchQueue.main.async { [weak self] in self?.showSettings() }
        default: break
        }
    }

    /// Boss mode: everything is hidden at once and nothing is drawn or played until it is switched off again
    /// (the hotkey, or "Pause (skjul alt)" in the menu). It is never saved: the app always starts unpaused.
    func toggleBoss() {
        bossMode.toggle()
        ErrorLog.debug("boss mode \(bossMode ? "on" : "off")")
        // hidden at once, before anything else
        if bossMode { for o in overlays { o.blank() } }
        setAsleep("boss", bossMode)   // stops the frames and the sound, or starts them again (unless the Mac is locked or asleep)
        if !bossMode { for o in overlays { o.unblank() } }
        updateStatusLook()
    }

    /// The sound key: everything off, or back on as it was (both sounds, if none was on before).
    func toggleSound() {
        let wasOn = cfg.sound || cfg.plowSound
        if wasOn {
            soundWasSanta = cfg.sound; soundWasPlow = cfg.plowSound
            cfg.sound = false; cfg.plowSound = false
        } else {
            cfg.sound = soundWasSanta; cfg.plowSound = soundWasPlow
            if !cfg.sound && !cfg.plowSound { cfg.sound = true; cfg.plowSound = true }
        }
        cfg.save()
        refreshSettings()
        notify("Jule-hygge", L(wasOn ? "Lyd fra" : "Lyd til"), opensCalendar: false)
    }

    /// Shows the key that works for an action beside its menu item (none if it is unset or was refused).
    func showHotkey(_ item: NSMenuItem, _ action: Int) {
        let k = hotkeys.flatMap { $0.refused(action) ? nil : Hotkeys.menuKey($0.key(action)) }
        item.keyEquivalent = k?.0 ?? ""
        item.keyEquivalentModifierMask = k?.1 ?? []
    }

    /// The menu bar icon and its tooltip say when the app is paused (boss mode): the two bars of a pause sign.
    private func updateStatusLook() {
        statusItem.button?.image = bossMode ? Self.pausedImage : AppIcon.menuBarImage
        statusItem.button?.toolTip = bossMode ? "Jule-hygge (" + L("på pause") + ")" : "Jule-hygge"
    }

    private static let pausedImage: NSImage = {
        let img = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.black.setStroke()
            let ring = NSBezierPath(ovalIn: NSRect(x: 1.5, y: 1.5, width: 15, height: 15))
            ring.lineWidth = 1.5
            ring.stroke()
            NSColor.black.setFill()
            NSBezierPath(rect: NSRect(x: 6, y: 5, width: 2.2, height: 8)).fill()
            NSBezierPath(rect: NSRect(x: 9.8, y: 5, width: 2.2, height: 8)).fill()
            return true
        }
        img.isTemplate = true
        return img
    }()
}
