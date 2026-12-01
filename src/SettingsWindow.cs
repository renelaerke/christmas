using System;
using System.Collections.Generic;
using System.Drawing;
using System.Globalization;
using System.Runtime.InteropServices;
using System.Windows.Forms;

namespace JuleHygge
{
    // The settings window: every option that used to be an item in the tray menu, on pages, and the global
    // hotkeys. The tray menu keeps only the quick actions (BuildTray). A change takes effect at once and is saved,
    // exactly as a click in the menu did; the texts follow the theme and the language as the menu's do
    // (ThemeText), and are set again whenever either changes (ApplyTexts). The window is drawn in the colours of
    // the theme that is on (SettingsControls.cs).
    partial class Controller
    {
        SettingsForm settings;

        // Opens the window, or brings the one that is open to the front (there is never more than one).
        // `page`: the page to show, counted from 0 (-1 = leave it where it is).
        public void ShowSettings(int page = -1)
        {
            // JULE_OFFSCREEN=1 (for pictures of the window in tests): it opens outside every screen and takes no focus.
            bool offscreen = Environment.GetEnvironmentVariable("JULE_OFFSCREEN") == "1";
            if (settings == null || settings.IsDisposed)
            {
                // The window opens in the middle of the screen the mouse is on, laid out for that screen's scaling.
                var area = offscreen ? new Rectangle(-30000, -30000, 0, 0) : Screen.FromPoint(Cursor.Position).WorkingArea;
                float scale = Ui.ScaleAt(new Point(area.X + area.Width / 2, area.Y + area.Height / 2));
                // JULE_UI_SCALE=1.75 (tests): the window is laid out for that scaling, whatever the screen's is.
                float forced;
                if (float.TryParse(Environment.GetEnvironmentVariable("JULE_UI_SCALE"), NumberStyles.Float, CultureInfo.InvariantCulture, out forced)
                    && forced >= 0.5f && forced <= 5) scale = forced;
                settings = new SettingsForm(this, scale, area);
                settings.Quiet = offscreen;
            }
            if (page >= 0) settings.ShowPage(page);
            settings.ApplyTexts();
            if (offscreen) { settings.Show(); return; }
            settings.Show();
            if (settings.WindowState == FormWindowState.Minimized) settings.WindowState = FormWindowState.Normal;
            // (briefly topmost, so the window comes to the front also when Windows will not hand over the focus)
            settings.TopMost = true;
            settings.Activate();
            settings.TopMost = false;
        }

        // The themes' names, by Settings.Theme (their Danish texts are the keys to the language files).
        internal static readonly string[] ThemeNames = { "Jul", "Efterår", "De dødes dag", "Halloween", "Nytår", "Karneval" };

        // The text of something that follows the theme, in the user's language, from its Christmas text: the
        // autumn text, the text on De dødes dag, the text for each folk that is not called nisser (by the folk's
        // number less one), and the other themes' own tables (HalloweenTexts and so on, by the Christmas text).
        internal string ThemeText(string jul, string efteraar, string muertos, string[] folk = null)
        {
            string s;
            if (Autumn) s = efteraar ?? jul;
            else if (Muertos) s = muertos ?? jul;
            else if (Halloween) { if (!HalloweenTexts.TryGetValue(jul, out s)) s = jul; }
            else if (Nytaar) { if (!NytaarTexts.TryGetValue(jul, out s)) s = jul; }
            else if (Karneval) { if (!((Rhein && RheinTexts.TryGetValue(jul, out s)) || KarnevalTexts.TryGetValue(jul, out s))) s = jul; }
            else s = (folk != null ? folk[WalkerFolk - 1] : null) ?? jul;
            return Lang.T(s);
        }

        // Whether the theme that is on has the thing at all (no autumn text: not in autumn; no text for De dødes
        // dag: not there, nor on Halloween or at carnival; and what New Year does not have).
        internal bool ThemeShows(string jul, string efteraar, string muertos)
        {
            return Autumn ? efteraar != null : (Muertos || Halloween || Karneval) ? muertos != null : Nytaar ? !NytaarHidden.Contains(jul) : true;
        }

        // What the snowman is called and how far it has come, as the menu said it.
        string SnowmanText()
        {
            return Karneval ? Lang.T(Rhein ? "Pragtvogn (trin {0} af {1})" : "Karnevalsvogn (trin {0} af {1})", SnowmanStage, SnowmanMaxStage)
                : Nytaar ? Lang.T("Ur med pynt (trin {0} af {1})", SnowmanStage, SnowmanMaxStage)
                : Autumn ? Lang.T("Høstak med fugleskræmsel (trin {0} af {1})", SnowmanStage, SnowmanMaxStage)
                : Muertos ? Lang.T("Ofrenda (alter) (trin {0} af {1})", SnowmanStage, SnowmanMaxStage)
                : Halloween ? Lang.T("Græskarlygter (trin {0} af {1})", SnowmanStage, SnowmanMaxStage) : Lang.T("Snemand");
        }

        // What each hotkey does, in the user's language (the two that send something follow the theme).
        internal string HotkeyActionText(int action)
        {
            switch (action)
            {
                case Hotkeys.Boss: return Lang.T("Pause (skjul alt)");
                case Hotkeys.Santa: return ThemeText("Send julemanden afsted nu!", "Send gæssene afsted nu!", "Send sommerfuglene afsted nu!");
                case Hotkeys.Plow: return ThemeText("Send sneploven ud nu!", "Send løvsugeren ud nu!", "Send æselkærren ud nu!");
                case Hotkeys.Sound: return Lang.T("Lyd til/fra");
                default: return Lang.T("Åbn indstillinger");
            }
        }

        sealed class SettingsForm : Form
        {
            readonly Controller c;
            readonly SideNav nav = new SideNav();
            readonly Panel content = new Panel();
            readonly List<Panel> pages = new List<Panel>();
            // What each page holds, from the top down (rows, the theme cards, a button).
            readonly List<List<Control>> parts = new List<List<Control>>();
            // Sets every control from the settings and every text in the user's language: run by ApplyTexts.
            readonly List<Action> appliers = new List<Action>();
            // True while ApplyTexts sets the controls: their change handlers then do nothing.
            bool applying;
            List<Control> page;
            Panel pagePanel;
            ThemeCards cards;

            // The pages' names (their Danish texts are the keys to the language files) and their icons in
            // Windows' icon font: colours, a cloud, people, a loudspeaker, a screen, a keyboard, a cog.
            static readonly string[] PageNames = { "Tema", "Vejr", "Figurer", "Lyd", "Skærm og strøm", "Genvejstaster", "Generelt" };
            static readonly string[] PageGlyphs = { "", "", "", "", "", "", "" };

            Settings Cfg { get { return c.Cfg; } }

            // (set for a window that is opened for a test picture: it must not take the focus from the user's work)
            public bool Quiet;
            protected override bool ShowWithoutActivation { get { return Quiet; } }

            // A text and whether it is shown, both asked again whenever the theme or the language changes.
            sealed class Wording { public Func<string> Text; public Func<bool> Shown; }
            Wording Plain(string da) { return new Wording { Text = () => Lang.T(da), Shown = () => true }; }
            Wording Themed(string jul, string efteraar, string muertos, string[] folk = null)
            {
                return new Wording { Text = () => c.ThemeText(jul, efteraar, muertos, folk), Shown = () => c.ThemeShows(jul, efteraar, muertos) };
            }

            // The screen area the window opens in the middle of (empty: where it is put, for a test picture), the
            // size its inside is to have, and true while everything is being built.
            readonly Rectangle area;
            Size wanted;
            bool building;

            // `scale`: the scaling of the screen the window opens on (1 at 100 %).
            public SettingsForm(Controller controller, float scale, Rectangle openIn)
            {
                c = controller;
                area = openIn;
                FormBorderStyle = FormBorderStyle.FixedSingle;
                MaximizeBox = false;
                StartPosition = FormStartPosition.Manual;
                Icon = c.AppIcon;
                KeyPreview = true;

                nav.Glyphs = PageGlyphs;
                nav.NameOf = i => Lang.T(PageNames[i]);
                nav.Brand = "Jule-hygge";
                nav.Logo = c.AppIcon.ToBitmap();
                nav.Changed += (s, e) => ShowPage(nav.Selected);
                Controls.Add(nav);
                Controls.Add(content);

                Build(scale);
                // (on the right screen from the start, so the window is made with that screen's scaling)
                Location = area.Width > 0 ? new Point(area.X + (area.Width - Width) / 2, area.Y + (area.Height - Height) / 2) : area.Location;
            }

            // Builds every page for a screen of the given scaling: at first, and again when the window is dragged
            // to a screen with another scaling.
            void Build(float scale)
            {
                int shown = nav.Selected;
                building = true;
                try
                {
                    SuspendLayout();
                    foreach (var old in pages.ToArray()) old.Dispose();
                    pages.Clear();
                    parts.Clear();
                    appliers.Clear();
                    Ui.Init(scale);
                    Ui.Now = Ui.Themes[Math.Max(0, Math.Min(Ui.Themes.Length - 1, Cfg.Theme))];
                    Font = Ui.Body;
                    BackColor = content.BackColor = Ui.Paper;
                    wanted = new Size(Ui.Px(860), Ui.Px(640));
                    ClientSize = wanted;
                    FitClient();
                    PlaceParts();

                    ThemePage();
                    Weather();
                    Characters();
                    Sound();
                    DisplayAndPower();
                    HotkeyPage();
                    General();
                    ResumeLayout();
                }
                finally { building = false; }
                ShowPage(shown);
                ApplyTexts();
            }

            void PlaceParts()
            {
                nav.SetBounds(0, 0, Ui.Px(214), ClientSize.Height);
                content.SetBounds(nav.Width, 0, ClientSize.Width - nav.Width, ClientSize.Height);
            }

            // Gives the window's inside exactly the size wanted. (Windows Forms works the border and the title bar
            // out for the primary screen's scaling; on a screen with another one they have another size.)
            void FitClient()
            {
                if (!IsHandleCreated) return;
                var d = wanted - ClientSize;
                if (!d.IsEmpty) Size = Size + d;
            }

            protected override void OnLoad(EventArgs e)
            {
                base.OnLoad(e);
                var before = ClientSize;
                FitClient();
                if (ClientSize != before) { PlaceParts(); ApplyTexts(); }
                if (area.Width > 0) Location = new Point(area.X + (area.Width - Width) / 2, area.Y + (area.Height - Height) / 2);
            }

            [StructLayout(LayoutKind.Sequential)] struct RECT { public int Left, Top, Right, Bottom; }

            protected override void WndProc(ref Message m)
            {
                // WM_DPICHANGED: the window was dragged to a screen with another scaling. Everything is built again
                // for it, at the place Windows suggests (which keeps the window under the mouse).
                if (m.Msg == 0x02E0)
                {
                    float scale = ((int)((long)m.WParam & 0xFFFF)) / 96f;
                    if (scale >= 0.5f && Math.Abs(scale - Ui.K) > 0.01f && !building)
                    {
                        Point at = Location;
                        if (m.LParam != IntPtr.Zero) { var r = (RECT)Marshal.PtrToStructure(m.LParam, typeof(RECT)); at = new Point(r.Left, r.Top); }
                        Build(scale);
                        Location = at;
                        var before = ClientSize;
                        FitClient();
                        if (ClientSize != before) { PlaceParts(); ApplyTexts(); }
                    }
                    return;
                }
                base.WndProc(ref m);
            }

            public void ShowPage(int index)
            {
                if (index < 0 || index >= pages.Count) return;
                nav.Selected = index;
                for (int i = 0; i < pages.Count; i++) pages[i].Visible = i == index;
            }

            // Every text in the user's language and the theme's words, every value as it stands in the settings,
            // and the window in the colours of the theme that is on.
            public void ApplyTexts()
            {
                if (IsDisposed || building) return;
                applying = true;
                try
                {
                    Ui.Now = Ui.Themes[Math.Max(0, Math.Min(Ui.Themes.Length - 1, Cfg.Theme))];
                    Text = "Jule-hygge: " + Lang.T("Indstillinger");
                    foreach (var a in appliers) a();
                    for (int i = 0; i < pages.Count; i++) Arrange(i);
                }
                finally { applying = false; }
                Invalidate(true);
            }

            // Lays a page's parts out from the top down, each as high as its texts need.
            void Arrange(int index)
            {
                var panel = pages[index];
                int margin = Ui.Px(26), width = content.Width - 2 * margin - Ui.ScrollBarWidth;
                var scrolled = panel.AutoScrollPosition;
                int y = Ui.Px(22);
                bool was = applying;
                applying = true;   // (a control set here must not take it for the user's doing)
                foreach (var part in parts[index])
                {
                    var row = part as SettingRow;
                    var head = part as PageHead;
                    if (row != null) { if (row.Apply != null) row.Apply(); row.Arrange(width); }
                    else if (head != null) head.Arrange(width);
                    else if (part is ThemeCards) part.Size = new Size(width, ((ThemeCards)part).NeededHeight(width));
                    if (row != null && !row.Wanted) continue;
                    part.Location = new Point(margin + scrolled.X - (head != null ? head.Inset : 0), y + scrolled.Y);
                    y += part.Height + (head != null ? Ui.Px(14) : Ui.Px(8));
                }
                applying = was;
                // (a little air under the last part, also when the page scrolls)
                panel.AutoScrollMinSize = new Size(0, y + Ui.Px(14));
            }

            protected override void OnKeyDown(KeyEventArgs e)
            {
                // (Esc closes the window, unless a hotkey field is reading the keyboard: it handles Esc itself)
                if (e.KeyCode == Keys.Escape && !(ActiveControl is KeyField)) { Close(); e.Handled = true; }
                base.OnKeyDown(e);
            }

            protected override void OnFormClosed(FormClosedEventArgs e)
            {
                c.SuspendHotkeys(false);
                if (nav.Logo != null) nav.Logo.Dispose();
                base.OnFormClosed(e);
            }

            // A setter run by a control: saved at once, and everything that may depend on it is brought up to date.
            void Changed(Action set)
            {
                if (applying || building) return;
                set();
                Cfg.Save();
                c.ApplyTheme();
            }

            // ------------------------------------------------------------ the kinds of parts
            // The page's name in large letters and a line about what the page is for.
            sealed class PageHead : DrawnControl
            {
                public Func<string> Title, About;
                string title = "", about = "";
                int titleH;

                public PageHead() { BackColor = Ui.Paper; }

                // The head reaches a little to the left of the cards under it: the title is drawn a few pixels to
                // the left to line up with them, and a first letter with no air on its left (V, T) was cut.
                public int Inset { get { return Ui.Px(6); } }

                public void Arrange(int width)
                {
                    title = Title(); about = About();
                    titleH = TextRenderer.MeasureText(title, Ui.Title).Height;
                    int aboutH = TextRenderer.MeasureText(about, Ui.Body, new Size(width, 10000), TextFormatFlags.WordBreak | TextFormatFlags.NoPadding).Height;
                    Size = new Size(width + Inset, titleH + Ui.Px(2) + aboutH);
                    Invalidate();
                }

                protected override void OnPaint(PaintEventArgs e)
                {
                    e.Graphics.Clear(Ui.Paper);
                    TextRenderer.DrawText(e.Graphics, title, Ui.Title, new Point(Inset - Ui.Px(3), 0), Ui.Text, TextFormatFlags.NoPadding);
                    TextRenderer.DrawText(e.Graphics, about, Ui.Body, new Rectangle(Inset, titleH + Ui.Px(2), Width - Inset, Height - titleH), Ui.Muted, TextFormatFlags.WordBreak | TextFormatFlags.NoPadding);
                }
            }

            void Page(int index, string about)
            {
                pagePanel = new Panel();
                pagePanel.Dock = DockStyle.Fill;
                pagePanel.AutoScroll = true;
                pagePanel.BackColor = Ui.Paper;
                content.Controls.Add(pagePanel);
                pages.Add(pagePanel);
                page = new List<Control>();
                parts.Add(page);
                Add(new PageHead { Title = () => Lang.T(PageNames[index]), About = () => Lang.T(about) });
            }

            T Add<T>(T part) where T : Control
            {
                page.Add(part);
                pagePanel.Controls.Add(part);
                return part;
            }

            SettingRow Row(Wording name, Control editor, string help)
            {
                var row = new SettingRow { Title = name.Text, Shown = name.Shown, Editor = editor };
                if (help != null) row.Help = () => Lang.T(help);
                if (editor != null) row.Controls.Add(editor);
                return Add(row);
            }

            int EditorRoom { get { return content.Width - 2 * Ui.Px(26) - Ui.ScrollBarWidth - 2 * Ui.Px(14); } }

            // On or off.
            void Toggle(Wording name, Func<bool> get, Action<bool> set, string help = null)
            {
                var sw = new ToggleSwitch();
                sw.CheckedChanged += (s, e) => Changed(() => set(sw.Checked));
                var row = Row(name, sw, help);
                row.Apply = () => sw.Checked = get();
            }

            // One of a few short choices, side by side: beside the name if there is room, otherwise under it.
            void Segments(Wording name, Func<string[]> names, int[] values, Func<int> get, Action<int> set, string help = null)
            {
                var seg = new Segmented();
                seg.SelectedChanged += (s, e) => { if (seg.Selected >= 0) Changed(() => set(values[seg.Selected])); };
                var row = Row(name, seg, help);
                appliers.Add(() =>
                {
                    seg.SetItems(names(), EditorRoom);
                    row.Below = seg.Width > EditorRoom * 0.56f;
                    seg.Selected = Array.IndexOf(values, get());
                });
            }

            // One of a longer list, or of choices with long texts: a drop-down.
            void Dropdown(Wording name, Func<string[]> names, int[] values, Func<int> get, Action<int> set, string help = null)
            {
                var list = new Picker();
                list.SelectedChanged += (s, e) => { if (list.Selected >= 0) Changed(() => set(values[list.Selected])); };
                var row = Row(name, list, help);
                appliers.Add(() =>
                {
                    list.SetItems(names(), EditorRoom);
                    row.Below = list.Width > EditorRoom * 0.5f;
                    list.Selected = Array.IndexOf(values, get());
                });
            }

            Func<string[]> Each(params string[] da) { return () => Array.ConvertAll(da, s => Lang.T(s)); }

            // ------------------------------------------------------------ the pages
            void ThemePage()
            {
                Page(0, "Vælg, hvad der falder, flyver og går på dit skrivebord.");
                cards = Add(new ThemeCards());
                cards.Chosen = () => Cfg.Theme;
                cards.NameOf = i => Lang.T(ThemeNames[i]);
                cards.Picture = (theme, size) => Layer.ThemePreview(theme, c.Carnival, size.Width, size.Height);
                cards.Choose = theme => { if (!applying && Cfg.Theme != theme) { Cfg.Theme = theme; Cfg.Save(); c.ThemeChanged(); } };
                // which carnival: only in the Karneval theme (its card shows the one chosen)
                Dropdown(new Wording { Text = () => Lang.T("Karneval fra"), Shown = () => c.Karneval },
                    () => new[] { Lang.T("Automatisk efter sprog og land ({0})", Lang.T(CarnivalNames[CarnivalAuto - 1])), Lang.T(CarnivalNames[0]), Lang.T(CarnivalNames[1]) },
                    new[] { 0, CarnivalRio, CarnivalRhein }, () => Cfg.Carnival, v => { Cfg.Carnival = v; c.BuildLayers(); c.WarmSounds(); cards.Forget(); });
                // Nisser or elves: only in the Christmas theme, as the carnival's form is only in the carnival's.
                // Automatic follows the language and region; the others are for when that is wrong. (In the other
                // themes the walkers are animals, calacas and so on, whatever the folk.)
                Dropdown(Themed("Nisser eller alfer", null, null),
                    () => new[] { Lang.T("Automatisk efter sprog og land ({0})", Lang.T(Folk.Name(Folk.Auto))), Lang.T(Folk.Names[0]), Lang.T(Folk.Names[1]),
                                  Lang.T(Folk.Names[2]), Lang.T(Folk.Names[3]), Lang.T(Folk.Names[4]) },
                    new[] { 0, Folk.Nisser, Folk.Alfer, Folk.Wichtel, Folk.Kabouter, Folk.Paekapikk }, () => Cfg.Folk, v => Cfg.Folk = v);
            }

            void Weather()
            {
                Page(1, "Hvor meget der falder, og hvor det lægger sig.");
                Toggle(Themed("Snevejr", "Løvfald", "Kronblade fra tagetes"), () => Cfg.Snow, v => Cfg.Snow = v);
                Segments(Themed("Snemængde", "Mængde af blade", "Mængde af kronblade"),
                    () => new[] { c.ThemeText("Let sne", "Få blade", "Få kronblade"), c.ThemeText("Normal", "Normal", "Normal"),
                                  c.ThemeText("Snestorm", "Efterårsstorm", "Kronbladsstorm"), c.ThemeText("Skiftende vejr", "Skiftende vejr", "Skiftende vejr") },
                    new[] { 0, 1, 2, 3 }, () => Cfg.SnowLevel, v => Cfg.SnowLevel = v);
                Toggle(Themed("Sne på proceslinjen", "Blade på proceslinjen", "Tagetes-tæppe på proceslinjen"), () => Cfg.SnowGround, v => Cfg.SnowGround = v);
                Toggle(Themed("Sne på vinduerne", "Blade på vinduerne", "Kronblade på vinduerne"), () => Cfg.WindowSnow, v => Cfg.WindowSnow = v,
                    "Lægger sig på overkanten af dine åbne vinduer.");
            }

            void Characters()
            {
                Page(2, "Hvem der kommer forbi, og hvor mange.");
                Toggle(Themed("Julemanden", "Trækgæs", "Monarksommerfugle"), () => Cfg.Santa, v => Cfg.Santa = v);
                Toggle(Themed("Sneplov rydder proceslinjen", "Løvsuger rydder proceslinjen", "Æselkærre samler kronbladene"), () => Cfg.Plow, v => Cfg.Plow = v);
                Toggle(new Wording { Text = c.SnowmanText, Shown = () => true }, () => Cfg.Snowman, v => Cfg.Snowman = v);
                // (the kite only exists in autumn)
                Toggle(new Wording { Text = () => Lang.T("Drage"), Shown = () => c.Autumn }, () => Cfg.Kite, v => Cfg.Kite = v);
                string[] folkNames = { null, "Alfer", "Wichtel", "Kabouters", "Päkapikud" };
                Toggle(Themed("Nisser", "Pindsvin og egern", "Calacas (skeletter)", folkNames), () => Cfg.Nisser, v => Cfg.Nisser = v);
                Segments(Themed("Antal nisser pr. skærm", "Antal dyr pr. skærm", "Antal calacas pr. skærm",
                        new[] { null, "Antal alfer pr. skærm", "Antal Wichtel pr. skærm", "Antal kabouters pr. skærm", "Antal päkapikud pr. skærm" }),
                    () => new[] { "1", "2", "3", "5", "8", "12" }, new[] { 1, 2, 3, 5, 8, 12 }, () => Cfg.NisseCount, v => Cfg.NisseCount = v);
            }

            void Sound()
            {
                // Sound is off by default; each source is switched on separately.
                Page(3, "Lyden er slået fra, indtil du slår den til.");
                Toggle(Themed("Lyd: bjælder og jingle når julemanden flyver", "Lyd: gåsetræk når gæssene flyver", "Lyd: guitar og marimba når sommerfuglene flyver"),
                    () => Cfg.Sound, v => { Cfg.Sound = v; c.WarmSounds(); });
                Toggle(Themed("Lyd: motor, skraben og horn fra sneploven", "Lyd: motor, sug og horn fra løvsugeren", "Lyd: hovtramp, hjulknirk og æselbrøl fra æselkærren"),
                    () => Cfg.PlowSound, v => { Cfg.PlowSound = v; c.WarmSounds(); });
                Segments(Plain("Lydstyrke"), Each("Lav", "Middel", "Høj"), new[] { 0, 1, 2 }, () => Cfg.SoundLevel, v => Cfg.SoundLevel = v);
            }

            void DisplayAndPower()
            {
                Page(4, "Hvor det vises, og hvor meget strøm det må bruge.");
                Toggle(Themed("Julelys", "Løvranke med lygter", "Papel picado"), () => Cfg.Lights, v => Cfg.Lights = v);
                // which lights the Christmas theme hangs up (LayerLights.cs): the other themes have garlands of their own
                Dropdown(new Wording { Text = () => Lang.T("Julelysets stil"), Shown = () => c.Christmas && Cfg.Lights },
                    Each(Layer.LightStyleNames), new[] { 0, 1, 2, 3, 4, 5, 6 }, () => Cfg.LightStyle, v => Cfg.LightStyle = v);
                // (an experiment: cluster lights round the windows on the desktop, LayerWindowLights.cs)
                Toggle(new Wording { Text = () => Lang.T("Lys om vinduerne"), Shown = () => c.Christmas && Cfg.Lights }, () => Cfg.WindowLights, v => Cfg.WindowLights = v,
                    "Varme klyngelys rundt om kanten af de vinduer, der står på skrivebordet.");
                Toggle(Plain("Vis på alle skærme"), () => Cfg.AllScreens, v => { Cfg.AllScreens = v; c.BuildLayers(); });
                Toggle(Plain("Pause ved fuldskærm (spil/film)"), () => Cfg.PauseFullscreen, v => Cfg.PauseFullscreen = v,
                    "Holder pause, mens et spil eller en film fylder hele skærmen.");
                // (power-save mode: snow only in a band above the taskbar, and fewer frames; see Layer.Band)
                Dropdown(Plain("Strømspare"),
                    () => new[] { c.ThemeText("Fra - fuld sne på hele skærmen", "Fra - blade på hele skærmen", "Fra - kronblade på hele skærmen"),
                                  c.ThemeText("Til - sne kun nederst, stille blæser", "Til - blade kun nederst, stille blæser", "Til - kronblade kun nederst, stille blæser"),
                                  Lang.T("Kun når den bærbare kører på batteri") },
                    new[] { 0, 1, 2 }, () => Cfg.PowerSave, v => { Cfg.PowerSave = v; c.UpdatePowerSave(); },
                    "Mindre på skærmen og færre billeder i sekundet, så blæseren er stille, og batteriet holder længere.");
                Dropdown(Plain("Billedfrekvens"),
                    () => new[] { Lang.T("12 billeder/s - mindst strøm"), Lang.T("20 billeder/s - normal"),
                                  c.ThemeText("30 billeder/s - glattere sne", "30 billeder/s - glattere løvfald", "30 billeder/s - glattere kronbladsfald"),
                                  Lang.T("60 billeder/s - mest strøm (når sjældent helt op på Windows)") },
                    new[] { 12, 20, 30, 60 }, () => Cfg.FrameRate, v => { Cfg.FrameRate = v; c.UpdateFrameRate(); });
            }

            void General()
            {
                Page(6, "Start, sprog og opdateringer.");
                // The switch always mirrors the registry, and a failed write (e.g. locked down by policy) just leaves
                // it showing the real state.
                Toggle(Plain("Start med Windows"), () => GetAutostart(), v => SetAutostart(v));
                // The language: automatic (the one Windows is in, or English when there is no file for it), and every
                // language there is a file for, each under its own name. (The row also says "Language", so it can be
                // found by someone who cannot read the language chosen.)
                var codes = new List<string> { "" };
                foreach (var l in Lang.Listed) codes.Add(l.Code);
                var numbers = new int[codes.Count];
                for (int i = 0; i < numbers.Length; i++) numbers[i] = i;
                Dropdown(new Wording { Text = () => Lang.T("Sprog") == "Language" ? "Language" : Lang.T("Sprog") + " / Language", Shown = () => true },
                    () =>
                    {
                        var names = new string[codes.Count];
                        names[0] = Lang.T("Automatisk ({0})", Lang.NameOf(Lang.Automatic));
                        for (int i = 1; i < names.Length; i++) names[i] = Lang.NameOf(codes[i]);
                        return names;
                    },
                    numbers, () => Math.Max(0, codes.IndexOf(Lang.All.ContainsKey(Cfg.Language ?? "") ? Cfg.Language : "")),
                    v => { Cfg.Language = codes[v]; Lang.Setting = codes[v]; });
                if (Updater.IsReleaseBuild)
                {
                    Toggle(Plain("Opdatér automatisk"), () => Cfg.AutoUpdate, v => Cfg.AutoUpdate = v);
                    var check = new FlatButton();
                    check.Click += (s, e) => c.CheckForUpdate(true);
                    Row(new Wording { Text = () => Lang.T("Version {0}", Updater.Display(Updater.Current)), Shown = () => true }, check, null);
                    appliers.Add(() => check.SetText(Lang.T("Søg efter opdatering nu")));
                }
                else Row(Plain("Udviklerversion (opdaterer ikke)"), null, null);
            }

            // ------------------------------------------------------------ the hotkeys
            readonly KeyField[] keyFields = new KeyField[Hotkeys.Count];
            // What the user was told about a key just pressed (it stays until the next key or the next change).
            readonly string[] keyRemarks = new string[Hotkeys.Count];
            FlatButton reset;

            void HotkeyPage()
            {
                Page(5, "Taster, der virker i alle programmer. Klik i et felt, og tryk den tastekombination, du vil bruge. Esc fortryder.");
                for (int i = 0; i < Hotkeys.Count; i++)
                {
                    int action = i;
                    var field = keyFields[i] = new KeyField();
                    var clear = new FlatButton();
                    var both = new Panel();
                    both.Controls.Add(field);
                    both.Controls.Add(clear);
                    var row = Row(new Wording { Text = () => c.HotkeyActionText(action), Shown = () => true }, both,
                        action == Hotkeys.Boss ? "Skjuler alt med det samme og slår lyden fra. Tryk igen for at få det tilbage." : null);
                    row.Note = () => keyRemarks[action] ?? (c.HotkeyRefused(action) && !field.Focused ? Lang.T("Tasten bruges af et andet program") : "");

                    // While the field has the focus the keys are let go of, so that pressing one that is in use
                    // reaches the field instead of setting off its action.
                    field.GotFocus += (s, e) => { c.SuspendHotkeys(true); keyRemarks[action] = null; };
                    field.LostFocus += (s, e) => { c.SuspendHotkeys(false); ApplyTexts(); };
                    field.Pressed = keys => KeyPressed(action, keys);
                    clear.Click += (s, e) => { keyRemarks[action] = null; c.SetHotkey(action, ""); ApplyTexts(); };
                    appliers.Add(() =>
                    {
                        field.Key = c.HotkeyOf(action);
                        field.Empty = Lang.T("(ingen)");
                        field.Prompt = Lang.T("Tryk en tastekombination…");
                        clear.SetText(Lang.T("Ryd"));
                        field.BackColor = clear.BackColor = both.BackColor = Ui.Card;
                        clear.Location = new Point(field.Width + Ui.Px(8), (field.Height - clear.Height) / 2);
                        both.Size = new Size(clear.Right, field.Height);
                        field.Invalidate();
                    });
                }
                reset = Add(new FlatButton());
                reset.BackColor = Ui.Paper;
                reset.Click += (s, e) =>
                {
                    reset.Focus();   // (out of any field that is reading, so the keys are taken again)
                    for (int i = 0; i < Hotkeys.Count; i++) { keyRemarks[i] = null; c.SetHotkey(i, ""); }
                    for (int i = 0; i < Hotkeys.Count; i++) c.SetHotkey(i, Hotkeys.Defaults[i]);
                    ApplyTexts();
                };
                appliers.Add(() => reset.SetText(Lang.T("Nulstil til standard")));
            }

            // A key pressed in a field. Esc leaves the key as it was; Ctrl, Alt and Shift alone are waited out; a
            // combination without Ctrl or Alt is refused, and so is one that another action already has.
            void KeyPressed(int action, Keys keys)
            {
                if ((keys & Keys.KeyCode) == Keys.Escape && (keys & Keys.Modifiers) == Keys.None) { keyRemarks[action] = null; reset.Focus(); return; }
                if ((keys & Keys.KeyCode) == Keys.Tab && (keys & (Keys.Control | Keys.Alt)) == Keys.None) { SelectNextControl(keyFields[action], (keys & Keys.Shift) == Keys.None, true, true, true); return; }
                string key = Hotkeys.FromKeyData(keys);
                if (key == "") return;
                string remark = null;
                if (Hotkeys.Normal(key) == "") remark = Lang.T("En genvejstast skal have Ctrl eller Alt");
                for (int i = 0; i < Hotkeys.Count && remark == null; i++)
                    if (i != action && c.HotkeyOf(i) == key) remark = Lang.T("Bruges allerede til: {0}", c.HotkeyActionText(i));
                if (remark != null) { keyRemarks[action] = remark; Arrange(5); return; }
                keyRemarks[action] = null;
                // (noted while the keys are let go of: it is registered with the others when the field loses the focus,
                // and if Windows refuses it then, the row says so)
                c.RememberHotkey(action, key);
                reset.Focus();
            }
        }
    }
}
