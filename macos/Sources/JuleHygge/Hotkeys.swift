import AppKit
import Carbon.HIToolbox

/// Global keyboard shortcuts (Carbon's RegisterEventHotKey, as src/Hotkeys.cs uses RegisterHotKey): they work
/// while the user is in any other app, without the menu, and need no Accessibility permission. Each action has
/// one key, kept in the settings file as text in the same form as on Windows ("Ctrl+Alt+Shift+H", empty = none;
/// on the Mac "Alt" is ⌥ Option, and "Cmd" ⌘ may be used too). A key another app has already registered is
/// refused: the action then has no working key until it is given another one, and the others are untouched.
final class Hotkeys {
    /// The actions, in the order of Windows' settings page.
    static let boss = 0, santa = 1, plow = 2, sound = 3, settings = 4, count = 5
    /// Their names in the settings file, and the keys a new installation starts with (the same as on Windows:
    /// ⌃⌥⇧ is rarely taken by other apps).
    static let names = ["HotkeyBoss", "HotkeySanta", "HotkeyPlow", "HotkeySound", "HotkeySettings"]
    static let defaults = ["Ctrl+Alt+Shift+H", "Ctrl+Alt+Shift+S", "Ctrl+Alt+Shift+P", "Ctrl+Alt+Shift+M", "Ctrl+Alt+Shift+O"]

    private let onPressed: (Int) -> Void
    private var keys = [String](repeating: "", count: count)
    private var refs = [EventHotKeyRef?](repeating: nil, count: count)
    private var handler: EventHandlerRef?
    private static let signature: OSType = 0x4A554C45   // "JULE"

    init(_ onPressed: @escaping (Int) -> Void) {
        self.onPressed = onPressed
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, user in
            guard let event, let user else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            let err = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                        nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard err == noErr, id.signature == Hotkeys.signature else { return OSStatus(eventNotHandledErr) }
            let me = Unmanaged<Hotkeys>.fromOpaque(user).takeUnretainedValue()
            let action = Int(id.id) - 1
            if action >= 0 && action < Hotkeys.count {
                ErrorLog.debug("hotkey \(me.keys[action]): \(Hotkeys.names[action])")
                me.onPressed(action)
            }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    deinit {
        for i in 0..<Self.count { unregister(i) }
        if let handler { RemoveEventHandler(handler) }
    }

    /// The key an action is set to ("" = none), whether it was accepted or not.
    func key(_ action: Int) -> String { keys[action] }

    /// True if the action has a key that was refused, because another app has it.
    func refused(_ action: Int) -> Bool { keys[action] != "" && refs[action] == nil }

    /// Gives the action this key ("" = none), at once. Returns false if it is refused.
    @discardableResult
    func set(_ action: Int, _ text: String) -> Bool {
        unregister(action)
        guard let (mods, code) = Self.parse(text) else { keys[action] = ""; return true }
        keys[action] = Self.format(mods, code)
        var ref: EventHotKeyRef?
        let err = RegisterEventHotKey(code, mods, EventHotKeyID(signature: Self.signature, id: UInt32(action + 1)),
                                      GetApplicationEventTarget(), 0, &ref)
        if err != noErr { ErrorLog.debug("hotkey \(keys[action]) refused (error \(err))"); return false }
        refs[action] = ref
        return true
    }

    /// Notes an action's new key while the keys are let go of (`suspend`): `resume` registers it with the others.
    func remember(_ action: Int, _ text: String) {
        unregister(action)
        keys[action] = Self.normal(text)
    }

    /// Lets go of every key for a moment (while the settings window reads a new combination from the keyboard,
    /// which must reach the window and not set off the action it has now), and takes them again.
    func suspend() { for i in 0..<Self.count { unregister(i) } }
    func resume() { for i in 0..<Self.count { set(i, keys[i]) } }

    private func unregister(_ action: Int) {
        if let r = refs[action] { UnregisterEventHotKey(r); refs[action] = nil }
    }

    // ---------------------------------------------------------------- keys as text
    /// The keys that may be used, by their names in the text (the same names as Windows' `Keys`).
    private static let codes: [String: Int] = {
        var d: [String: Int] = [
            "A": kVK_ANSI_A, "B": kVK_ANSI_B, "C": kVK_ANSI_C, "D": kVK_ANSI_D, "E": kVK_ANSI_E, "F": kVK_ANSI_F,
            "G": kVK_ANSI_G, "H": kVK_ANSI_H, "I": kVK_ANSI_I, "J": kVK_ANSI_J, "K": kVK_ANSI_K, "L": kVK_ANSI_L,
            "M": kVK_ANSI_M, "N": kVK_ANSI_N, "O": kVK_ANSI_O, "P": kVK_ANSI_P, "Q": kVK_ANSI_Q, "R": kVK_ANSI_R,
            "S": kVK_ANSI_S, "T": kVK_ANSI_T, "U": kVK_ANSI_U, "V": kVK_ANSI_V, "W": kVK_ANSI_W, "X": kVK_ANSI_X,
            "Y": kVK_ANSI_Y, "Z": kVK_ANSI_Z,
            "0": kVK_ANSI_0, "1": kVK_ANSI_1, "2": kVK_ANSI_2, "3": kVK_ANSI_3, "4": kVK_ANSI_4,
            "5": kVK_ANSI_5, "6": kVK_ANSI_6, "7": kVK_ANSI_7, "8": kVK_ANSI_8, "9": kVK_ANSI_9,
            "Space": kVK_Space, "Return": kVK_Return, "Enter": kVK_Return, "Tab": kVK_Tab,
            "Left": kVK_LeftArrow, "Right": kVK_RightArrow, "Up": kVK_UpArrow, "Down": kVK_DownArrow,
            "Home": kVK_Home, "End": kVK_End, "PageUp": kVK_PageUp, "PageDown": kVK_PageDown, "Delete": kVK_ForwardDelete,
        ]
        let f = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10, kVK_F11, kVK_F12]
        for (i, c) in f.enumerated() { d["F\(i + 1)"] = c }
        return d
    }()
    private static let names_: [Int: String] = Dictionary(codes.map { ($0.value, $0.key) }, uniquingKeysWith: { a, b in a == "Return" ? a : b })

    /// "Ctrl+Alt+Shift+H" as Carbon's modifiers and key code. nil for an empty or unreadable text, and for a key
    /// with none of Ctrl, Alt or Cmd (it would take a key away from ordinary typing).
    static func parse(_ text: String) -> (UInt32, UInt32)? {
        var mods: UInt32 = 0
        var code: Int?
        for raw in text.split(separator: "+", omittingEmptySubsequences: false) {
            let part = raw.trimmingCharacters(in: .whitespaces)
            switch part.lowercased() {
            case "": return nil
            case "ctrl", "control": mods |= UInt32(controlKey)
            case "alt", "option", "opt": mods |= UInt32(optionKey)
            case "shift": mods |= UInt32(shiftKey)
            case "cmd", "command": mods |= UInt32(cmdKey)
            default:
                if code != nil { return nil }   // two keys
                // Windows writes digits as D0…D9 in some places; accept both
                let name = part.count == 2 && part.uppercased().hasPrefix("D") && part.last!.isNumber ? String(part.last!) : part
                guard let c = codes.first(where: { $0.key.lowercased() == name.lowercased() })?.value else { return nil }
                code = c
            }
        }
        guard let code, mods & UInt32(controlKey | optionKey | cmdKey) != 0 else { return nil }
        return (mods, UInt32(code))
    }

    static func format(_ mods: UInt32, _ code: UInt32) -> String {
        var parts: [String] = []
        if mods & UInt32(controlKey) != 0 { parts.append("Ctrl") }
        if mods & UInt32(optionKey) != 0 { parts.append("Alt") }
        if mods & UInt32(shiftKey) != 0 { parts.append("Shift") }
        if mods & UInt32(cmdKey) != 0 { parts.append("Cmd") }
        parts.append(names_[Int(code)] ?? "?")
        return parts.joined(separator: "+")
    }

    /// The same key, written the one way `format` writes it ("" if it cannot be read).
    static func normal(_ text: String) -> String { parse(text).map { format($0.0, $0.1) } ?? "" }

    /// What the user pressed in the settings window, as text: "" for a key that cannot be a hotkey. The text may
    /// still be one `parse` refuses (no Ctrl, Alt or Cmd): the window says so.
    static func fromEvent(keyCode: UInt16, flags: NSEvent.ModifierFlags) -> String {
        guard names_[Int(keyCode)] != nil else { return "" }
        var mods: UInt32 = 0
        if flags.contains(.control) { mods |= UInt32(controlKey) }
        if flags.contains(.option) { mods |= UInt32(optionKey) }
        if flags.contains(.shift) { mods |= UInt32(shiftKey) }
        if flags.contains(.command) { mods |= UInt32(cmdKey) }
        return format(mods, UInt32(keyCode))
    }

    /// A part of a key as the Mac shows it on a key cap: ⌃ ⌥ ⇧ ⌘ for the modifiers.
    static func cap(_ part: String) -> String {
        ["Ctrl": "⌃", "Alt": "⌥", "Shift": "⇧", "Cmd": "⌘", "Space": "␣", "Return": "↩", "Tab": "⇥",
         "Left": "←", "Right": "→", "Up": "↑", "Down": "↓", "Delete": "⌦"][part] ?? part
    }

    /// For a menu item: the key equivalent and modifier mask that make the menu show the key beside the item
    /// ("⌃⌥⇧H"). nil for none, or for a key the menu cannot show as a single character.
    static func menuKey(_ text: String) -> (String, NSEvent.ModifierFlags)? {
        let parts = normal(text).split(separator: "+").map(String.init)
        guard let last = parts.last, last.count == 1 else { return nil }
        var m: NSEvent.ModifierFlags = []
        if parts.contains("Ctrl") { m.insert(.control) }
        if parts.contains("Alt") { m.insert(.option) }
        if parts.contains("Shift") { m.insert(.shift) }
        if parts.contains("Cmd") { m.insert(.command) }
        return (last.lowercased(), m)
    }
}
