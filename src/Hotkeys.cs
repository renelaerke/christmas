using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Windows.Forms;

namespace JuleHygge
{
    // Global keyboard shortcuts (RegisterHotKey): they work while the user is in any other program, without the
    // tray menu. Each action has one key, kept in the settings file as text ("Ctrl+Alt+Shift+H", empty = none).
    // A key that another program already has is refused by Windows: the action then has no working key until it
    // is given another one, and the other actions' keys are untouched.
    sealed class Hotkeys : NativeWindow, IDisposable
    {
        // The actions, in the order of the settings page.
        public const int Boss = 0, Santa = 1, Plow = 2, Sound = 3, Settings = 4, Count = 5;
        // Their names in the settings file, and the keys a new installation starts with. Ctrl+Alt+Shift is rarely
        // taken by other programs (IDEs use many Ctrl+Alt keys, the Xbox Game Bar uses Win+Alt).
        public static readonly string[] Names = { "HotkeyBoss", "HotkeySanta", "HotkeyPlow", "HotkeySound", "HotkeySettings" };
        public static readonly string[] Defaults = { "Ctrl+Alt+Shift+H", "Ctrl+Alt+Shift+S", "Ctrl+Alt+Shift+P", "Ctrl+Alt+Shift+M", "Ctrl+Alt+Shift+O" };

        [DllImport("user32.dll", SetLastError = true)] static extern bool RegisterHotKey(IntPtr hWnd, int id, uint modifiers, uint vk);
        [DllImport("user32.dll")] static extern bool UnregisterHotKey(IntPtr hWnd, int id);
        const int WM_HOTKEY = 0x0312;
        const uint MOD_ALT = 1, MOD_CONTROL = 2, MOD_SHIFT = 4, MOD_NOREPEAT = 0x4000;

        readonly Action<int> onPressed;
        readonly string[] keys = new string[Count];
        readonly bool[] registered = new bool[Count];

        public Hotkeys(Action<int> onPressed)
        {
            this.onPressed = onPressed;
            for (int i = 0; i < Count; i++) keys[i] = "";
            CreateHandle(new CreateParams());
        }

        // The key an action is set to ("" = none), whether Windows accepted it or not.
        public string Key(int action) { return keys[action]; }

        // True if the action has a key that Windows refused, because another program has it.
        public bool Refused(int action) { return keys[action] != "" && !registered[action]; }

        // Gives the action this key ("" = none), at once. Returns false if Windows refuses it.
        public bool Set(int action, string key)
        {
            if (registered[action]) { UnregisterHotKey(Handle, action + 1); registered[action] = false; }
            uint mods, vk;
            keys[action] = Parse(key, out mods, out vk) ? Format(mods, vk) : "";
            if (keys[action] == "") return true;
            registered[action] = RegisterHotKey(Handle, action + 1, mods | MOD_NOREPEAT, vk);
            if (!registered[action]) ErrorLog.Debug("hotkey " + keys[action] + " refused (error " + Marshal.GetLastWin32Error() + ")");
            return registered[action];
        }

        // Notes an action's new key while the keys are let go of (Suspend): Resume registers it with the others.
        public void Remember(int action, string key)
        {
            if (registered[action]) { UnregisterHotKey(Handle, action + 1); registered[action] = false; }
            keys[action] = Normal(key);
        }

        // Lets go of every key for a moment (while the settings page reads a new combination from the keyboard,
        // which must reach the page and not set off the action it has now), and takes them again.
        public void Suspend()
        {
            for (int i = 0; i < Count; i++)
                if (registered[i]) { UnregisterHotKey(Handle, i + 1); registered[i] = false; }
        }
        public void Resume()
        {
            for (int i = 0; i < Count; i++) Set(i, keys[i]);
        }

        protected override void WndProc(ref Message m)
        {
            if (m.Msg == WM_HOTKEY)
            {
                int action = m.WParam.ToInt32() - 1;
                if (action >= 0 && action < Count)
                {
                    ErrorLog.Debug("hotkey " + keys[action] + ": " + Names[action]);
                    try { onPressed(action); }
                    catch (Exception ex) { ErrorLog.Write(ex); }
                }
            }
            base.WndProc(ref m);
        }

        public void Dispose()
        {
            if (Handle == IntPtr.Zero) return;
            for (int i = 0; i < Count; i++)
                if (registered[i]) { UnregisterHotKey(Handle, i + 1); registered[i] = false; }
            DestroyHandle();
        }

        // ---------------------------------------------------------------- keys as text
        // "Ctrl+Alt+Shift+H" as RegisterHotKey's modifiers and virtual key. False for an empty or unreadable text,
        // and for a key with neither Ctrl nor Alt (it would take a key away from ordinary typing).
        public static bool Parse(string text, out uint mods, out uint vk)
        {
            mods = 0; vk = 0;
            if (string.IsNullOrEmpty(text)) return false;
            foreach (string raw in text.Split('+'))
            {
                string part = raw.Trim();
                if (part.Length == 0) return false;
                if (part.Equals("Ctrl", StringComparison.OrdinalIgnoreCase) || part.Equals("Control", StringComparison.OrdinalIgnoreCase)) mods |= MOD_CONTROL;
                else if (part.Equals("Alt", StringComparison.OrdinalIgnoreCase)) mods |= MOD_ALT;
                else if (part.Equals("Shift", StringComparison.OrdinalIgnoreCase)) mods |= MOD_SHIFT;
                else
                {
                    if (vk != 0) return false;   // two keys
                    Keys key;
                    if (part.Length == 1 && part[0] >= '0' && part[0] <= '9') key = Keys.D0 + (part[0] - '0');
                    else if (!Enum.TryParse(part, true, out key)) return false;
                    if (IsModifier(key) || key == Keys.None || (int)key > 0xFF) return false;
                    vk = (uint)key;
                }
            }
            return vk != 0 && (mods & (MOD_CONTROL | MOD_ALT)) != 0;
        }

        static bool IsModifier(Keys key)
        {
            return key == Keys.ControlKey || key == Keys.LControlKey || key == Keys.RControlKey || key == Keys.ShiftKey || key == Keys.LShiftKey
                || key == Keys.RShiftKey || key == Keys.Menu || key == Keys.LMenu || key == Keys.RMenu || key == Keys.LWin || key == Keys.RWin;
        }

        static string Format(uint mods, uint vk)
        {
            var parts = new List<string>();
            if ((mods & MOD_CONTROL) != 0) parts.Add("Ctrl");
            if ((mods & MOD_ALT) != 0) parts.Add("Alt");
            if ((mods & MOD_SHIFT) != 0) parts.Add("Shift");
            var key = (Keys)vk;
            parts.Add(key >= Keys.D0 && key <= Keys.D9 ? ((int)(key - Keys.D0)).ToString() : key.ToString());
            return string.Join("+", parts.ToArray());
        }

        // What the user has pressed in the settings page (a KeyDown's KeyData), as text: "" while only Ctrl, Alt
        // or Shift are down. The text may still be one Parse refuses (no Ctrl or Alt): the page says so.
        public static string FromKeyData(Keys keyData)
        {
            Keys key = keyData & Keys.KeyCode;
            if (IsModifier(key) || key == Keys.None) return "";
            uint mods = 0;
            if ((keyData & Keys.Control) != 0) mods |= MOD_CONTROL;
            if ((keyData & Keys.Alt) != 0) mods |= MOD_ALT;
            if ((keyData & Keys.Shift) != 0) mods |= MOD_SHIFT;
            return Format(mods, (uint)key);
        }

        // The same key, written the one way Format writes it ("" if it cannot be read).
        public static string Normal(string text)
        {
            uint mods, vk;
            return Parse(text, out mods, out vk) ? Format(mods, vk) : "";
        }
    }
}
