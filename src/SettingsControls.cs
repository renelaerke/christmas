using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Text;
using System.Runtime.InteropServices;
using System.Windows.Forms;

namespace JuleHygge
{
    // The settings window's look. Its side panel and its accents take the colours of the theme that is on, so the
    // window changes with the theme; the rest is a warm paper with white cards. All of it is drawn here: rounded
    // cards, switches instead of checkboxes, a row of choices instead of a drop-down where the choices are few.
    static class Ui
    {
        public sealed class Palette { public Color SideTop, SideBottom, Accent, OnAccent, Pile; }

        // By theme (Settings.Theme): Christmas green with Santa's red, autumn brown and orange, the purple and
        // marigold of De dødes dag, Halloween's night and pumpkin, New Year's night blue and gold, carnival's
        // green and pink. Pile is what lies at the bottom in the theme's small picture.
        public static readonly Palette[] Themes = {
            new Palette { SideTop = Color.FromArgb(20, 70, 48), SideBottom = Color.FromArgb(9, 36, 25), Accent = Color.FromArgb(198, 32, 46), OnAccent = Color.White, Pile = Color.FromArgb(248, 252, 255) },
            new Palette { SideTop = Color.FromArgb(112, 62, 26), SideBottom = Color.FromArgb(58, 31, 14), Accent = Color.FromArgb(216, 104, 20), OnAccent = Color.White, Pile = Color.FromArgb(122, 62, 24) },
            new Palette { SideTop = Color.FromArgb(86, 38, 120), SideBottom = Color.FromArgb(42, 17, 64), Accent = Color.FromArgb(232, 126, 12), OnAccent = Color.White, Pile = Color.FromArgb(168, 72, 8) },
            new Palette { SideTop = Color.FromArgb(54, 34, 78), SideBottom = Color.FromArgb(20, 13, 30), Accent = Color.FromArgb(230, 108, 18), OnAccent = Color.White, Pile = Color.FromArgb(96, 46, 20) },
            new Palette { SideTop = Color.FromArgb(24, 44, 100), SideBottom = Color.FromArgb(9, 17, 46), Accent = Color.FromArgb(214, 164, 44), OnAccent = Color.FromArgb(30, 24, 8), Pile = Color.FromArgb(92, 70, 120) },
            new Palette { SideTop = Color.FromArgb(14, 108, 92), SideBottom = Color.FromArgb(7, 58, 56), Accent = Color.FromArgb(222, 50, 128), OnAccent = Color.White, Pile = Color.FromArgb(150, 60, 110) } };

        public static Palette Now = Themes[0];
        public static float K = 1;
        public static readonly Color Paper = Color.FromArgb(247, 244, 239), Card = Color.White, Border = Color.FromArgb(230, 224, 214),
            Text = Color.FromArgb(44, 40, 36), Muted = Color.FromArgb(118, 110, 100), Track = Color.FromArgb(204, 197, 186),
            Well = Color.FromArgb(240, 236, 229);
        public static Font Body, Strong, Small, Title, Nav, Icons, Brand;
        public static bool HasIcons;

        [StructLayout(LayoutKind.Sequential)] struct POINT { public int X, Y; }
        [DllImport("user32.dll")] static extern IntPtr MonitorFromPoint(POINT p, uint flags);
        [DllImport("shcore.dll")] static extern int GetDpiForMonitor(IntPtr monitor, int type, out uint x, out uint y);
        [DllImport("user32.dll")] static extern int GetSystemMetricsForDpi(int index, uint dpi);

        // The scale of the screen at a point (1 at 100 %, 1.75 at 175 %). The process is per-monitor DPI aware, so
        // Windows does not stretch a window on a screen with another scaling than the primary screen's: the window
        // must be laid out for the screen it is on. (Laid out for the primary screen's 175 %, it was 1.75 times
        // too large on an external screen at 100 %, and taller than a 1080p screen.)
        public static float ScaleAt(Point p)
        {
            try
            {
                uint x, y;
                if (GetDpiForMonitor(MonitorFromPoint(new POINT { X = p.X, Y = p.Y }, 2), 0, out x, out y) == 0 && x > 0) return x / 96f;
            }
            catch (Exception) { }   // (no shcore.dll before Windows 8.1)
            return SystemScale;
        }

        // The scale Windows itself uses for fonts given in points: the primary screen's.
        static float SystemScale { get { using (var g = Graphics.FromHwnd(IntPtr.Zero)) return g.DpiY / 96f; } }

        // The fonts for a window on a screen of the scale `k`. A size in points follows the primary screen's
        // scaling whatever screen the window is on, so the sizes are corrected by the difference between the two
        // (by exactly 1 where there is none, which is every PC with one screen or one scaling).
        public static void Init(float k)
        {
            if (Body != null && k == K) return;
            K = k;
            foreach (var old in new[] { Body, Strong, Small, Title, Nav, Icons, Brand }) if (old != null) old.Dispose();
            float f = k / SystemScale;
            if (Math.Abs(f - 1) < 0.001f) f = 1;
            Body = new Font("Segoe UI", 10f * f);
            Strong = new Font("Segoe UI Semibold", 10f * f);
            Small = new Font("Segoe UI", 9f * f);
            Title = new Font("Segoe UI Semibold", 17f * f);
            Nav = new Font("Segoe UI", 10.5f * f);
            Brand = new Font("Segoe UI Semibold", 13f * f);
            // Windows' own icon font (Windows 10 and later). Without it the side panel just has no icons.
            Icons = new Font("Segoe MDL2 Assets", 12f * f);
            HasIcons = Icons.Name == "Segoe MDL2 Assets";
        }

        public static int Px(float v) { return (int)Math.Round(v * K); }

        // The width of a scroll bar on a screen of the scale the window is laid out for.
        public static int ScrollBarWidth
        {
            get
            {
                try { int w = GetSystemMetricsForDpi(2, (uint)Math.Round(K * 96)); if (w > 0) return w; }
                catch (Exception) { }   // (Windows 10 1607 and later)
                return SystemInformation.VerticalScrollBarWidth;
            }
        }

        public static GraphicsPath Round(RectangleF r, float radius)
        {
            float d = Math.Min(radius * 2, Math.Min(r.Width, r.Height));
            var p = new GraphicsPath();
            if (d <= 0) { p.AddRectangle(r); return p; }
            p.AddArc(r.X, r.Y, d, d, 180, 90);
            p.AddArc(r.Right - d, r.Y, d, d, 270, 90);
            p.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90);
            p.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
            p.CloseFigure();
            return p;
        }

        public static void Fill(Graphics g, Color c, RectangleF r, float radius)
        {
            using (var p = Round(r, radius))
            using (var b = new SolidBrush(c)) g.FillPath(b, p);
        }

        public static void Outline(Graphics g, Color c, RectangleF r, float radius, float width)
        {
            using (var p = Round(r, radius))
            using (var pen = new Pen(c, width)) g.DrawPath(pen, p);
        }

        public static void Smooth(Graphics g)
        {
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.TextRenderingHint = TextRenderingHint.ClearTypeGridFit;
        }

        public static Color Mix(Color a, Color b, float t)
        {
            return Color.FromArgb((int)(a.R + (b.R - a.R) * t), (int)(a.G + (b.G - a.G) * t), (int)(a.B + (b.B - a.B) * t));
        }
    }

    // The base of the drawn controls: no flicker, and a look that is asked for again when the theme changes.
    abstract class DrawnControl : Control
    {
        protected DrawnControl()
        {
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
            BackColor = Ui.Card;
        }
    }

    // On or off: a switch, in the theme's colour when it is on.
    sealed class ToggleSwitch : DrawnControl
    {
        bool on;
        public event EventHandler CheckedChanged;

        public ToggleSwitch()
        {
            SetStyle(ControlStyles.Selectable, true);
            Size = new Size(Ui.Px(46), Ui.Px(26));
            Cursor = Cursors.Hand;
            TabStop = true;
        }

        public bool Checked
        {
            get { return on; }
            set { if (on == value) return; on = value; Invalidate(); if (CheckedChanged != null) CheckedChanged(this, EventArgs.Empty); }
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            var g = e.Graphics;
            Ui.Smooth(g);
            g.Clear(BackColor);
            var r = new RectangleF(1, 1, Width - 2, Height - 2);
            Ui.Fill(g, on ? Ui.Now.Accent : Ui.Track, r, r.Height / 2);
            float d = r.Height - Ui.Px(6), x = on ? r.Right - d - Ui.Px(3) : r.X + Ui.Px(3);
            using (var shade = new SolidBrush(Color.FromArgb(40, 0, 0, 0))) g.FillEllipse(shade, x, r.Y + Ui.Px(4), d, d);
            using (var knob = new SolidBrush(Color.White)) g.FillEllipse(knob, x, r.Y + Ui.Px(3), d, d);
            if (Focused && ShowFocusCues) Ui.Outline(g, Ui.Mix(Ui.Now.Accent, Color.Black, 0.2f), new RectangleF(0.5f, 0.5f, Width - 1, Height - 1), Height / 2f, 1);
        }

        protected override void OnClick(EventArgs e) { Focus(); Checked = !on; base.OnClick(e); }
        protected override void OnGotFocus(EventArgs e) { Invalidate(); base.OnGotFocus(e); }
        protected override void OnLostFocus(EventArgs e) { Invalidate(); base.OnLostFocus(e); }
        protected override void OnKeyDown(KeyEventArgs e)
        {
            if (e.KeyCode == Keys.Space || e.KeyCode == Keys.Enter) { Checked = !on; e.Handled = true; }
            base.OnKeyDown(e);
        }
    }

    // One of a few: the choices side by side, the chosen one filled with the theme's colour.
    sealed class Segmented : DrawnControl
    {
        string[] items = new string[0];
        int[] edges = new int[1];
        int selected = -1, hover = -1;
        public event EventHandler SelectedChanged;

        public Segmented()
        {
            SetStyle(ControlStyles.Selectable, true);
            Cursor = Cursors.Hand;
            TabStop = true;
            Height = Ui.Px(34);
        }

        public int Selected
        {
            get { return selected; }
            set { if (selected == value) return; selected = value; Invalidate(); if (SelectedChanged != null) SelectedChanged(this, EventArgs.Empty); }
        }

        // The choices' texts. The control takes the width they need; `most` is the room there is (the texts get
        // less air around them if they would not fit).
        public void SetItems(string[] texts, int most)
        {
            items = texts;
            edges = new int[texts.Length + 1];
            int pad = Ui.Px(16);
            for (int round = 0; round < 2; round++)
            {
                int x = Ui.Px(3);
                for (int i = 0; i < texts.Length; i++)
                {
                    edges[i] = x;
                    x += Math.Max(Ui.Px(40), TextRenderer.MeasureText(texts[i], Ui.Body).Width + 2 * pad - Ui.Px(8));
                }
                edges[texts.Length] = x;
                if (x + Ui.Px(3) <= most || round == 1) break;
                pad = Ui.Px(7);
            }
            Width = Math.Min(most, edges[texts.Length] + Ui.Px(3));
            Invalidate();
        }

        int At(int x)
        {
            for (int i = 0; i < items.Length; i++) if (x >= edges[i] && x < edges[i + 1]) return i;
            return -1;
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            var g = e.Graphics;
            Ui.Smooth(g);
            g.Clear(BackColor);
            Ui.Fill(g, Ui.Well, new RectangleF(0, 0, Width - 1, Height - 1), Height / 2f);
            for (int i = 0; i < items.Length; i++)
            {
                var r = new RectangleF(edges[i], Ui.Px(3), edges[i + 1] - edges[i], Height - 1 - 2 * Ui.Px(3));
                if (i == selected) Ui.Fill(g, Ui.Now.Accent, r, r.Height / 2);
                else if (i == hover) Ui.Fill(g, Ui.Mix(Ui.Well, Color.Black, 0.07f), r, r.Height / 2);
                TextRenderer.DrawText(g, items[i], Ui.Body, Rectangle.Round(r), i == selected ? Ui.Now.OnAccent : Ui.Text,
                    TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPadding);
            }
            if (Focused && ShowFocusCues) Ui.Outline(g, Ui.Mix(Ui.Now.Accent, Color.Black, 0.2f), new RectangleF(0.5f, 0.5f, Width - 2, Height - 2), Height / 2f, 1);
        }

        protected override void OnMouseMove(MouseEventArgs e) { int h = At(e.X); if (h != hover) { hover = h; Invalidate(); } base.OnMouseMove(e); }
        protected override void OnMouseLeave(EventArgs e) { hover = -1; Invalidate(); base.OnMouseLeave(e); }
        protected override void OnMouseDown(MouseEventArgs e) { Focus(); int i = At(e.X); if (i >= 0) Selected = i; base.OnMouseDown(e); }
        protected override void OnGotFocus(EventArgs e) { Invalidate(); base.OnGotFocus(e); }
        protected override void OnLostFocus(EventArgs e) { Invalidate(); base.OnLostFocus(e); }
        protected override bool IsInputKey(Keys keyData) { return keyData == Keys.Left || keyData == Keys.Right || base.IsInputKey(keyData); }
        protected override void OnKeyDown(KeyEventArgs e)
        {
            if (e.KeyCode == Keys.Left && selected > 0) { Selected = selected - 1; e.Handled = true; }
            if (e.KeyCode == Keys.Right && selected < items.Length - 1) { Selected = selected + 1; e.Handled = true; }
            base.OnKeyDown(e);
        }
    }

    // A button: a white card with an outline, which takes the theme's colour while it has the focus.
    sealed class FlatButton : DrawnControl
    {
        bool hover, down;

        public FlatButton()
        {
            SetStyle(ControlStyles.Selectable, true);
            Cursor = Cursors.Hand;
            TabStop = true;
            Height = Ui.Px(32);
        }

        public void SetText(string text)
        {
            Text = text;
            Width = TextRenderer.MeasureText(text, Ui.Body).Width + Ui.Px(30);
            Invalidate();
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            var g = e.Graphics;
            Ui.Smooth(g);
            g.Clear(BackColor);
            var r = new RectangleF(0.5f, 0.5f, Width - 1, Height - 1);
            Color fill = Ui.Card;
            if (down) fill = Ui.Mix(fill, Color.Black, 0.12f); else if (hover) fill = Ui.Mix(fill, Color.Black, 0.05f);
            Ui.Fill(g, fill, r, Ui.Px(8));
            Ui.Outline(g, Focused ? Ui.Now.Accent : Ui.Track, r, Ui.Px(8), 1);
            TextRenderer.DrawText(g, Text, Ui.Body, ClientRectangle, Ui.Text,
                TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.NoPadding);
        }

        protected override void OnMouseEnter(EventArgs e) { hover = true; Invalidate(); base.OnMouseEnter(e); }
        protected override void OnMouseLeave(EventArgs e) { hover = down = false; Invalidate(); base.OnMouseLeave(e); }
        protected override void OnMouseDown(MouseEventArgs e) { down = true; Focus(); Invalidate(); base.OnMouseDown(e); }
        protected override void OnMouseUp(MouseEventArgs e) { down = false; Invalidate(); base.OnMouseUp(e); }
        protected override void OnGotFocus(EventArgs e) { Invalidate(); base.OnGotFocus(e); }
        protected override void OnLostFocus(EventArgs e) { Invalidate(); base.OnLostFocus(e); }
        protected override void OnKeyDown(KeyEventArgs e)
        {
            if (e.KeyCode == Keys.Space || e.KeyCode == Keys.Enter) { OnClick(EventArgs.Empty); e.Handled = true; }
            base.OnKeyDown(e);
        }
    }

    // One of a longer list (the languages, the folk) or of choices with long texts: a field that shows the one
    // chosen and opens a list of them all when it is clicked (or with space; the arrow keys step through them).
    sealed class Picker : DrawnControl
    {
        string[] items = new string[0];
        int selected = -1;
        bool hover;
        ContextMenuStrip list;
        public event EventHandler SelectedChanged;

        public Picker()
        {
            SetStyle(ControlStyles.Selectable, true);
            Cursor = Cursors.Hand;
            TabStop = true;
            Height = Ui.Px(36);
        }

        public int Selected
        {
            get { return selected; }
            set { if (selected == value) return; selected = value; Invalidate(); if (SelectedChanged != null) SelectedChanged(this, EventArgs.Empty); }
        }

        // The choices' texts. The field takes the width the longest needs, but no more than `most`.
        public void SetItems(string[] texts, int most)
        {
            bool same = texts.Length == items.Length;
            for (int i = 0; same && i < texts.Length; i++) same = texts[i] == items[i];
            items = texts;
            int widest = Ui.Px(150);
            foreach (string t in texts) widest = Math.Max(widest, TextRenderer.MeasureText(t, Ui.Body).Width + Ui.Px(58));
            Width = Math.Min(most, widest);
            if (!same && list != null) { list.Dispose(); list = null; }
            Invalidate();
        }

        void Open()
        {
            if (items.Length == 0) return;
            if (list == null)
            {
                list = new ContextMenuStrip();
                list.Font = Ui.Body;
                list.ShowImageMargin = false;
                list.ShowCheckMargin = true;
                for (int i = 0; i < items.Length; i++)
                {
                    int index = i;
                    var it = new ToolStripMenuItem(items[i]);
                    it.Click += (s, e) => Selected = index;
                    list.Items.Add(it);
                }
            }
            for (int i = 0; i < list.Items.Count; i++) ((ToolStripMenuItem)list.Items[i]).Checked = i == selected;
            list.MinimumSize = new Size(Width, 0);
            list.Show(this, new Point(0, Height + Ui.Px(2)));
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing && list != null) { list.Dispose(); list = null; }
            base.Dispose(disposing);
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            var g = e.Graphics;
            Ui.Smooth(g);
            g.Clear(BackColor);
            var r = new RectangleF(0.5f, 0.5f, Width - 1, Height - 1);
            Ui.Fill(g, hover ? Ui.Mix(Ui.Well, Color.Black, 0.04f) : Ui.Well, r, Ui.Px(8));
            Ui.Outline(g, Focused ? Ui.Now.Accent : Ui.Border, r, Ui.Px(8), Focused ? 1.6f : 1);
            if (selected >= 0 && selected < items.Length)
                TextRenderer.DrawText(g, items[selected], Ui.Body, new Rectangle(Ui.Px(12), 0, Width - Ui.Px(44), Height), Ui.Text,
                    TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPadding);
            // the arrow
            float cx = Width - Ui.Px(20), cy = Height / 2f + Ui.Px(1), a = Ui.Px(4.5f);
            using (var pen = new Pen(Ui.Muted, Ui.Px(1.6f)) { StartCap = LineCap.Round, EndCap = LineCap.Round, LineJoin = LineJoin.Round })
                g.DrawLines(pen, new[] { new PointF(cx - a, cy - a / 2), new PointF(cx, cy + a / 2), new PointF(cx + a, cy - a / 2) });
        }

        protected override void OnMouseEnter(EventArgs e) { hover = true; Invalidate(); base.OnMouseEnter(e); }
        protected override void OnMouseLeave(EventArgs e) { hover = false; Invalidate(); base.OnMouseLeave(e); }
        protected override void OnMouseDown(MouseEventArgs e) { Focus(); Open(); base.OnMouseDown(e); }
        protected override void OnGotFocus(EventArgs e) { Invalidate(); base.OnGotFocus(e); }
        protected override void OnLostFocus(EventArgs e) { Invalidate(); base.OnLostFocus(e); }
        protected override bool IsInputKey(Keys keyData) { return keyData == Keys.Up || keyData == Keys.Down || base.IsInputKey(keyData); }
        protected override void OnKeyDown(KeyEventArgs e)
        {
            if (e.KeyCode == Keys.Space || e.KeyCode == Keys.Enter) { Open(); e.Handled = true; }
            if (e.KeyCode == Keys.Up && selected > 0) { Selected = selected - 1; e.Handled = true; }
            if (e.KeyCode == Keys.Down && selected < items.Length - 1) { Selected = selected + 1; e.Handled = true; }
            base.OnKeyDown(e);
        }
    }

    // The themes as pictures to choose between: each card shows the theme's sky, what falls in it and what lies
    // at the bottom (Layer.ThemePreview), with its name under it. The chosen one has the theme's colour round it.
    sealed class ThemeCards : DrawnControl
    {
        public Func<int> Chosen;
        public Action<int> Choose;
        public Func<int, string> NameOf;
        public Func<int, Size, Bitmap> Picture;
        readonly Bitmap[] pictures = new Bitmap[6];
        int hover = -1;
        const int Columns = 3, Count = 6;

        public ThemeCards()
        {
            SetStyle(ControlStyles.Selectable, true);
            Cursor = Cursors.Hand;
            BackColor = Ui.Paper;
            TabStop = true;
        }

        int Gap { get { return Ui.Px(12); } }
        int CardW { get { return (Width - (Columns - 1) * Gap) / Columns; } }
        int CardH { get { return (int)(CardW * 0.74f); } }
        public int NeededHeight(int width) { int w = (width - (Columns - 1) * Gap) / Columns; return 2 * (int)(w * 0.74f) + Gap; }

        Rectangle CardAt(int i) { return new Rectangle((i % Columns) * (CardW + Gap), (i / Columns) * (CardH + Gap), CardW, CardH); }

        // (the pictures are made again when carnival changes its form, or the size changes)
        public void Forget()
        {
            for (int i = 0; i < Count; i++) if (pictures[i] != null) { pictures[i].Dispose(); pictures[i] = null; }
            Invalidate();
        }

        protected override void OnResize(EventArgs e) { Forget(); base.OnResize(e); }
        protected override void Dispose(bool disposing) { if (disposing) Forget(); base.Dispose(disposing); }

        protected override void OnPaint(PaintEventArgs e)
        {
            var g = e.Graphics;
            Ui.Smooth(g);
            g.Clear(BackColor);
            int chosen = Chosen();
            int label = Ui.Px(30), round = Ui.Px(10);
            for (int i = 0; i < Count; i++)
            {
                var card = CardAt(i);
                var skin = Ui.Themes[i];
                var picture = new Rectangle(card.X, card.Y, card.Width, card.Height - label);
                if (pictures[i] == null && picture.Width > 4 && picture.Height > 4)
                {
                    try { pictures[i] = Picture(i, picture.Size); }
                    catch (Exception ex) { ErrorLog.Write(ex); }
                }
                using (var whole = Ui.Round(card, round))
                {
                    var state = g.Save();
                    g.SetClip(whole);
                    using (var b = new SolidBrush(Ui.Card)) g.FillRectangle(b, card);
                    if (pictures[i] != null) g.DrawImageUnscaled(pictures[i], picture.Location);
                    g.Restore(state);
                }
                TextRenderer.DrawText(g, NameOf(i), i == chosen ? Ui.Strong : Ui.Body, new Rectangle(card.X, card.Bottom - label, card.Width, label), Ui.Text,
                    TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis);
                var edge = new RectangleF(card.X + 0.5f, card.Y + 0.5f, card.Width - 1, card.Height - 1);
                if (i == chosen)
                {
                    Ui.Outline(g, skin.Accent, new RectangleF(card.X + 1.5f, card.Y + 1.5f, card.Width - 3, card.Height - 3), round, Ui.Px(3));
                    // a tick in the corner
                    float d = Ui.Px(22);
                    var badge = new RectangleF(card.Right - d - Ui.Px(8), card.Y + Ui.Px(8), d, d);
                    using (var b = new SolidBrush(skin.Accent)) g.FillEllipse(b, badge);
                    using (var pen = new Pen(skin.OnAccent, Ui.Px(2)) { StartCap = LineCap.Round, EndCap = LineCap.Round, LineJoin = LineJoin.Round })
                        g.DrawLines(pen, new[] { new PointF(badge.X + d * 0.27f, badge.Y + d * 0.52f), new PointF(badge.X + d * 0.44f, badge.Y + d * 0.68f), new PointF(badge.X + d * 0.74f, badge.Y + d * 0.34f) });
                }
                else Ui.Outline(g, i == hover ? Ui.Track : Ui.Border, edge, round, 1);
            }
        }

        int At(Point p)
        {
            for (int i = 0; i < Count; i++) if (CardAt(i).Contains(p)) return i;
            return -1;
        }

        protected override void OnMouseMove(MouseEventArgs e) { int h = At(e.Location); if (h != hover) { hover = h; Invalidate(); } base.OnMouseMove(e); }
        protected override void OnMouseLeave(EventArgs e) { hover = -1; Invalidate(); base.OnMouseLeave(e); }
        protected override void OnMouseDown(MouseEventArgs e) { Focus(); int i = At(e.Location); if (i >= 0 && i != Chosen()) Choose(i); base.OnMouseDown(e); }
        protected override bool IsInputKey(Keys keyData) { return keyData == Keys.Left || keyData == Keys.Right || keyData == Keys.Up || keyData == Keys.Down || base.IsInputKey(keyData); }
        protected override void OnKeyDown(KeyEventArgs e)
        {
            int now = Chosen(), to = now;
            if (e.KeyCode == Keys.Left) to = now - 1;
            if (e.KeyCode == Keys.Right) to = now + 1;
            if (e.KeyCode == Keys.Up) to = now - Columns;
            if (e.KeyCode == Keys.Down) to = now + Columns;
            if (to != now && to >= 0 && to < Count) { Choose(to); e.Handled = true; }
            base.OnKeyDown(e);
        }
    }

    // A hotkey's field: it shows the key as key caps, and takes a new one from the keyboard while it has the focus.
    sealed class KeyField : DrawnControl
    {
        public Action<Keys> Pressed;
        public string Key = "", Empty = "", Prompt = "";

        public KeyField()
        {
            SetStyle(ControlStyles.Selectable, true);
            Cursor = Cursors.Hand;
            TabStop = true;
            Size = new Size(Ui.Px(230), Ui.Px(36));
        }

        // (every key goes to the field while it reads: Alt+F4 must become a hotkey, not close the window)
        protected override bool ProcessCmdKey(ref Message msg, Keys keyData)
        {
            if (Focused && Pressed != null) { Pressed(keyData); return true; }
            return base.ProcessCmdKey(ref msg, keyData);
        }
        protected override bool IsInputKey(Keys keyData) { return true; }
        protected override void OnMouseDown(MouseEventArgs e) { Focus(); base.OnMouseDown(e); }
        protected override void OnGotFocus(EventArgs e) { Invalidate(); base.OnGotFocus(e); }
        protected override void OnLostFocus(EventArgs e) { Invalidate(); base.OnLostFocus(e); }

        protected override void OnPaint(PaintEventArgs e)
        {
            var g = e.Graphics;
            Ui.Smooth(g);
            g.Clear(BackColor);
            var r = new RectangleF(0.5f, 0.5f, Width - 1, Height - 1);
            Ui.Fill(g, Focused ? Ui.Mix(Ui.Card, Ui.Now.Accent, 0.07f) : Ui.Well, r, Ui.Px(8));
            Ui.Outline(g, Focused ? Ui.Now.Accent : Ui.Border, r, Ui.Px(8), Focused ? 1.6f : 1);
            if (Focused || Key == "")
            {
                TextRenderer.DrawText(g, Focused ? Prompt : Empty, Ui.Small, new Rectangle(Ui.Px(10), 0, Width - Ui.Px(14), Height), Focused ? Ui.Text : Ui.Muted,
                    TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPadding);
                return;
            }
            // each part of the key on a cap of its own
            float x = Ui.Px(7), capH = Height - Ui.Px(12), y = Ui.Px(6);
            string[] parts = Key.Split('+');
            for (int i = 0; i < parts.Length; i++)
            {
                int w = Math.Max(Ui.Px(26), TextRenderer.MeasureText(parts[i], Ui.Small).Width + Ui.Px(10));
                var cap = new RectangleF(x, y, w, capH);
                Ui.Fill(g, Color.FromArgb(214, 207, 196), new RectangleF(cap.X, cap.Y + Ui.Px(2), cap.Width, cap.Height), Ui.Px(5));
                Ui.Fill(g, Color.White, cap, Ui.Px(5));
                Ui.Outline(g, Ui.Track, cap, Ui.Px(5), 1);
                TextRenderer.DrawText(g, parts[i], Ui.Small, Rectangle.Round(cap), Ui.Text, TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.NoPadding);
                x += w + Ui.Px(5);
            }
        }
    }

    // One setting on its card: its name, a line that explains it if it needs one, and the control that sets it,
    // to the right of the name or (Below) under it.
    sealed class SettingRow : DrawnControl
    {
        public Func<string> Title, Help, Note;
        public Func<bool> Shown = () => true;
        public Control Editor;
        public bool Below;
        public Action Apply;       // sets the editor from the settings
        // Whether the row is to be shown (Visible itself also says no while the page or the window is hidden).
        public bool Wanted = true;
        string title = "", help = "", note = "";
        int titleH, helpH, noteH;

        public SettingRow() { BackColor = Ui.Paper; }

        int Pad { get { return Ui.Px(14); } }

        static int Measure(string text, Font font, int width)
        {
            if (string.IsNullOrEmpty(text)) return 0;
            return TextRenderer.MeasureText(text, font, new Size(Math.Max(20, width), 10000), TextFormatFlags.WordBreak | TextFormatFlags.NoPadding).Height;
        }

        // The texts as they are now, and the row's height for the width it has.
        public void Arrange(int width)
        {
            title = Title(); help = Help == null ? "" : Help(); note = Note == null ? "" : Note();
            Wanted = Shown();
            Visible = Wanted;
            Width = width;
            if (Editor != null) Editor.BackColor = Ui.Card;
            int room = width - 2 * Pad - (Editor != null && !Below ? Editor.Width + Ui.Px(14) : 0);
            titleH = Measure(title, Ui.Body, room);
            helpH = Measure(help, Ui.Small, room);
            noteH = Measure(note, Ui.Small, width - 2 * Pad);
            int textH = titleH + (helpH > 0 ? Ui.Px(3) + helpH : 0);
            int h;
            if (Editor == null) h = textH + 2 * Pad;
            else if (Below)
            {
                Editor.Location = new Point(Pad, Pad + textH + Ui.Px(9));
                h = Editor.Bottom + Pad;
            }
            else
            {
                h = Math.Max(textH, Editor.Height) + 2 * Pad - Ui.Px(4);
                Editor.Location = new Point(width - Pad - Editor.Width, (h - Editor.Height) / 2);
            }
            if (noteH > 0) h += noteH + Ui.Px(2);
            Height = h;
            Invalidate();
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            var g = e.Graphics;
            Ui.Smooth(g);
            g.Clear(Ui.Paper);
            var r = new RectangleF(0.5f, 0.5f, Width - 1, Height - 1);
            Ui.Fill(g, Ui.Card, r, Ui.Px(10));
            Ui.Outline(g, Ui.Border, r, Ui.Px(10), 1);
            int room = Width - 2 * Pad - (Editor != null && !Below ? Editor.Width + Ui.Px(14) : 0);
            int textH = titleH + (helpH > 0 ? Ui.Px(3) + helpH : 0);
            int top = Editor != null && !Below ? (Height - (noteH > 0 ? noteH + Ui.Px(2) : 0) - textH) / 2 : Pad;
            var flags = TextFormatFlags.WordBreak | TextFormatFlags.NoPadding;
            TextRenderer.DrawText(g, title, Ui.Body, new Rectangle(Pad, top, room, titleH), Ui.Text, flags);
            if (helpH > 0) TextRenderer.DrawText(g, help, Ui.Small, new Rectangle(Pad, top + titleH + Ui.Px(3), room, helpH), Ui.Muted, flags);
            if (noteH > 0) TextRenderer.DrawText(g, note, Ui.Small, new Rectangle(Pad, Height - Pad - noteH + Ui.Px(4), Width - 2 * Pad, noteH), Color.FromArgb(178, 62, 20), flags);
        }
    }

    // The side panel: the app's name, the pages to choose between, and the theme's ground along its bottom.
    sealed class SideNav : DrawnControl
    {
        public Func<int, string> NameOf;
        public string[] Glyphs = new string[0];
        public Image Logo;
        public string Brand = "";
        public event EventHandler Changed;
        int selected, hover = -1;

        public SideNav()
        {
            SetStyle(ControlStyles.Selectable, false);
            Cursor = Cursors.Hand;
        }

        public int Selected { get { return selected; } set { if (selected == value) return; selected = value; Invalidate(); if (Changed != null) Changed(this, EventArgs.Empty); } }

        int First { get { return Ui.Px(86); } }
        int ItemH { get { return Ui.Px(42); } }
        Rectangle ItemAt(int i) { return new Rectangle(Ui.Px(10), First + i * (ItemH + Ui.Px(4)), Width - Ui.Px(20), ItemH); }

        protected override void OnPaint(PaintEventArgs e)
        {
            var g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;
            using (var b = new LinearGradientBrush(new Rectangle(0, 0, Width, Height + 1), Ui.Now.SideTop, Ui.Now.SideBottom, 90f)) g.FillRectangle(b, ClientRectangle);

            // a string of lights along the top, in the theme's own colours
            Color[] bulbs = { Ui.Now.Accent, Color.FromArgb(240, 205, 110), Color.White, Ui.Mix(Ui.Now.Accent, Color.White, 0.45f) };
            using (var wire = new Pen(Color.FromArgb(120, 0, 0, 0), Ui.Px(1.5f)))
            {
                float span = Width / 2f, sag = Ui.Px(9);
                for (int s = 0; s < 2; s++)
                {
                    var pts = new PointF[9];
                    for (int i = 0; i <= 8; i++) { float u = i / 8f; pts[i] = new PointF(s * span + u * span, Ui.Px(2) + sag * (1 - (2 * u - 1) * (2 * u - 1))); }
                    g.DrawCurve(wire, pts);
                    for (int i = 0; i < 3; i++)
                    {
                        float u = (i + 0.5f) / 3, x = s * span + u * span, y = Ui.Px(2) + sag * (1 - (2 * u - 1) * (2 * u - 1));
                        Color c = bulbs[(s * 3 + i) % bulbs.Length];
                        using (var glow = new SolidBrush(Color.FromArgb(46, c))) g.FillEllipse(glow, x - Ui.Px(8), y, Ui.Px(16), Ui.Px(16));
                        using (var bulb = new SolidBrush(c)) g.FillEllipse(bulb, x - Ui.Px(3), y + Ui.Px(2), Ui.Px(6), Ui.Px(9));
                    }
                }
            }

            int left = Ui.Px(20);
            if (Logo != null) { g.InterpolationMode = InterpolationMode.HighQualityBicubic; g.DrawImage(Logo, left, Ui.Px(36), Ui.Px(28), Ui.Px(28)); left += Ui.Px(38); }
            using (var white = new SolidBrush(Color.White)) g.DrawString(Brand, Ui.Brand, white, left, Ui.Px(37));

            for (int i = 0; i < Glyphs.Length; i++)
            {
                var r = ItemAt(i);
                if (i == selected) Ui.Fill(g, Color.FromArgb(46, 255, 255, 255), r, Ui.Px(9));
                else if (i == hover) Ui.Fill(g, Color.FromArgb(22, 255, 255, 255), r, Ui.Px(9));
                if (i == selected) Ui.Fill(g, Ui.Now.Accent, new RectangleF(r.X, r.Y + Ui.Px(9), Ui.Px(4), r.Height - Ui.Px(18)), Ui.Px(2));
                using (var ink = new SolidBrush(Color.FromArgb(i == selected ? 255 : 214, 255, 255, 255)))
                {
                    float x = r.X + Ui.Px(16);
                    if (Ui.HasIcons)
                    {
                        var size = g.MeasureString(Glyphs[i], Ui.Icons);
                        g.DrawString(Glyphs[i], Ui.Icons, ink, x, r.Y + (r.Height - size.Height) / 2 + Ui.Px(1));
                        x += Ui.Px(32);
                    }
                    var text = g.MeasureString(NameOf(i), Ui.Nav);
                    g.DrawString(NameOf(i), Ui.Nav, ink, x, r.Y + (r.Height - text.Height) / 2);
                }
            }

            // the ground along the bottom: snow, or the theme's pile
            using (var hill = new GraphicsPath())
            {
                float h = Height, w = Width;
                hill.AddBezier(0, h - Ui.Px(26), w * 0.25f, h - Ui.Px(48), w * 0.45f, h - Ui.Px(14), w * 0.62f, h - Ui.Px(26));
                hill.AddBezier(w * 0.62f, h - Ui.Px(26), w * 0.78f, h - Ui.Px(38), w * 0.9f, h - Ui.Px(30), w, h - Ui.Px(20));
                hill.AddLine(w, h - Ui.Px(20), w, h);
                hill.AddLine(w, h, 0, h);
                hill.CloseFigure();
                using (var b = new SolidBrush(Color.FromArgb(235, Ui.Now.Pile))) g.FillPath(b, hill);
            }
        }

        int At(Point p)
        {
            for (int i = 0; i < Glyphs.Length; i++) if (ItemAt(i).Contains(p)) return i;
            return -1;
        }

        protected override void OnMouseMove(MouseEventArgs e) { int h = At(e.Location); if (h != hover) { hover = h; Invalidate(); } base.OnMouseMove(e); }
        protected override void OnMouseLeave(EventArgs e) { hover = -1; Invalidate(); base.OnMouseLeave(e); }
        protected override void OnMouseDown(MouseEventArgs e) { int i = At(e.Location); if (i >= 0) Selected = i; base.OnMouseDown(e); }
    }
}
