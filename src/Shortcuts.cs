using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Windows.Forms;

namespace JuleHygge
{
    // Boss mode and the global hotkeys (the keys themselves are in Hotkeys.cs).
    partial class Controller
    {
        Hotkeys hotkeys;

        // Boss mode: everything is hidden at once and nothing is drawn or played until it is switched off again
        // (the hotkey, or "Pause" in the tray menu). It is never saved: the app always starts unpaused.
        public bool BossMode { get; private set; }

        public string HotkeyOf(int action) { return hotkeys == null ? "" : hotkeys.Key(action); }
        public bool HotkeyRefused(int action) { return hotkeys != null && hotkeys.Refused(action); }

        // Registers the keys from the settings. Keys another program already has are named in one notice; the
        // rest work, and so do the tray menu and the settings window.
        void StartHotkeys()
        {
            hotkeys = new Hotkeys(OnHotkey);
            var refused = new List<string>();
            for (int i = 0; i < Hotkeys.Count; i++)
                if (!hotkeys.Set(i, Cfg.Hotkeys[i])) refused.Add(hotkeys.Key(i));
            if (refused.Count > 0)
            {
                balloonOpensCalendar = false;
                tray.ShowBalloonTip(8000, Lang.T("Genvejstaster"),
                    Lang.T("{0} bruges af et andet program. Vælg en anden tast under Indstillinger.", string.Join(", ", refused.ToArray())), ToolTipIcon.None);
            }
        }

        // Gives an action another key ("" = none), at once, and saves it. False if Windows refuses the key
        // (another program has it): the key is kept as chosen, so the settings page can show the warning.
        public bool SetHotkey(int action, string key)
        {
            bool ok = hotkeys.Set(action, key);
            Cfg.Hotkeys[action] = hotkeys.Key(action);
            Cfg.Save();
            return ok;
        }

        // A key chosen in the settings page while the keys are let go of: saved now, registered when they are taken again.
        public void RememberHotkey(int action, string key)
        {
            hotkeys.Remember(action, key);
            Cfg.Hotkeys[action] = hotkeys.Key(action);
            Cfg.Save();
        }

        // While the settings page reads a new key from the keyboard, the keys are let go of.
        public void SuspendHotkeys(bool suspend)
        {
            if (hotkeys == null) return;
            if (suspend) hotkeys.Suspend(); else hotkeys.Resume();
        }

        void OnHotkey(int action)
        {
            switch (action)
            {
                case Hotkeys.Boss: ToggleBoss(); break;
                case Hotkeys.Santa: LaunchSanta(); break;     // (the geese, the witch, the rockets: whatever the theme sends)
                case Hotkeys.Plow: SendPlow(); break;
                case Hotkeys.Sound: ToggleSound(); break;
                case Hotkeys.Settings: ShowSettings(); break;
            }
        }

        public void ToggleBoss()
        {
            BossMode = !BossMode;
            ErrorLog.Debug("boss mode " + (BossMode ? "on" : "off"));
            // hidden at once, before anything else: every screen is emptied and its window taken away
            if (BossMode) foreach (var l in layers) l.Blank();
            UpdateAsleep();   // stops the frames and the sound, or starts them again (unless the PC is locked or asleep)
            if (!BossMode) foreach (var l in layers) l.Unblank();
            UpdateTrayLook();
            if (settings != null && !settings.IsDisposed) settings.ApplyTexts();
        }

        // The sound key: everything off, or back on as it was (both sounds, if none was on before).
        bool soundWasSanta = true, soundWasPlow = true;

        void ToggleSound()
        {
            bool wasOn = Cfg.Sound || Cfg.PlowSound;
            if (wasOn)
            {
                soundWasSanta = Cfg.Sound; soundWasPlow = Cfg.PlowSound;
                Cfg.Sound = Cfg.PlowSound = false;
            }
            else
            {
                Cfg.Sound = soundWasSanta; Cfg.PlowSound = soundWasPlow;
                if (!Cfg.Sound && !Cfg.PlowSound) Cfg.Sound = Cfg.PlowSound = true;
            }
            Cfg.Save();
            WarmSounds();
            if (settings != null && !settings.IsDisposed) settings.ApplyTexts();
            balloonOpensCalendar = false;
            tray.ShowBalloonTip(2000, "Jule-hygge", Lang.T(wasOn ? "Lyd fra" : "Lyd til"), ToolTipIcon.None);
        }

        // ---------------------------------------------------------------- the tray icon while paused
        Icon pausedIcon;

        // The tray icon and its text say when the app is paused (boss mode).
        void UpdateTrayLook()
        {
            if (BossMode && pausedIcon == null) pausedIcon = MakePausedIcon();
            tray.Icon = BossMode ? pausedIcon : AppIcon;
            string name = BossMode ? "Jule-hygge (" + Lang.T("på pause") + ")" : "Jule-hygge";
            string text = string.IsNullOrEmpty(trayText) ? name : name + "  " + trayText;
            tray.Text = text.Length > 63 ? text.Substring(0, 63) : text;   // (a NotifyIcon's text can be no longer)
        }

        // A grey disc with the two bars of a pause button, where the red one has its snowflake.
        static Icon MakePausedIcon()
        {
            var bmp = new Bitmap(32, 32, PixelFormat.Format32bppArgb);
            using (var gg = Graphics.FromImage(bmp))
            {
                gg.SmoothingMode = SmoothingMode.AntiAlias;
                gg.Clear(Color.Transparent);
                using (var b = new SolidBrush(Color.FromArgb(112, 116, 126))) gg.FillEllipse(b, 1, 1, 30, 30);
                using (var w = new SolidBrush(Color.White))
                {
                    gg.FillRectangle(w, 9.5f, 9, 5, 14);
                    gg.FillRectangle(w, 17.5f, 9, 5, 14);
                }
            }
            return Icon.FromHandle(bmp.GetHicon());
        }
    }
}
