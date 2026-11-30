using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Drawing.Text;
using System.IO;

namespace JuleHygge
{
    // Other forms of the Christmas string (Settings.LightStyle), after the lights on Danish houses in December:
    // warm white instead of coloured bulbs. The coloured string (0) is as it was (RenderLights, RenderBulbs). The
    // others are built the same way: what never changes (the wire, the icicles' strands, the spruce) is drawn once,
    // and every light is a small picture per brightness, laid over it at the rate the lights glow (RenderStyled).
    // Everything is drawn by static functions of a width and a scale, so --lys-test can draw the forms side by
    // side into a picture without a screen.
    partial class Layer
    {
        public const int LightsColoured = 0, LightsWarm = 1, LightsSmall = 2, LightsIcicles = 3, LightsGarland = 4, LightsAmerican = 5, LightStyleCount = 6;
        internal static readonly string[] LightStyleNames = {
            "Farvede pærer", "Varm hvid lyskæde", "Små varme lys", "Istapper", "Grangirlande med lys og julehjerter", "Amerikansk lyskæde" };

        // A light: where it sits, what kind it is, and its number (which gives it its own pace).
        struct LightPoint { public float X, Y; public int Kind, Colour, Idx; }
        const int KindBulb = 0, KindSmall = 1, KindTiny = 2, KindC9 = 3;

        // The American string: large bulbs (the kind called C9) close together in a straight row along the eaves, in
        // strong colours, and the light runs along the row.
        static readonly Color[] AmericanColors = {
            Color.FromArgb(240, 40, 40), Color.FromArgb(40, 196, 76), Color.FromArgb(52, 112, 255), Color.FromArgb(255, 146, 30), Color.FromArgb(255, 238, 190) };
        const float AmericanStep = 44;

        // The icicles: a strand every IcicleStep units, as long as the next number of the row.
        const float IcicleStart = 9, IcicleStep = 25;
        static readonly float[] IcicleLengths = { 20, 46, 30, 58, 24, 40, 52, 28, 36, 60, 22, 44 };

        static float Swag(float u, float top, float sag) { return top + sag * (1 - (2 * u - 1) * (2 * u - 1)); }

        static List<LightPoint> LightPointsFor(int style, int w, float s)
        {
            var list = new List<LightPoint>();
            int idx = 0;
            if (style == LightsWarm)
            {
                float span = 230 * s, sag = 22 * s;
                for (float x0 = -span * 0.3f; x0 < w; x0 += span)
                    for (int b = 0; b < 5; b++, idx++)
                    {
                        float u = (b + 0.5f) / 5;
                        list.Add(new LightPoint { X = x0 + u * span, Y = Swag(u, 1, sag), Kind = KindBulb, Idx = idx });
                    }
            }
            else if (style == LightsSmall)
            {
                float span = 200 * s, sag = 18 * s;
                for (float x0 = -span * 0.3f; x0 < w; x0 += span)
                    for (int b = 0; b < 10; b++, idx++)
                    {
                        float u = (b + 0.5f) / 10;
                        list.Add(new LightPoint { X = x0 + u * span, Y = Swag(u, 3 * s, sag) + 1.5f * s, Kind = KindSmall, Idx = idx });
                    }
            }
            else if (style == LightsIcicles)
            {
                int n = 0;
                for (float x = IcicleStart * s; x < w; x += IcicleStep * s, n++)
                {
                    float len = IcicleLengths[n % IcicleLengths.Length] * s;
                    for (float y = 9 * s; y <= len + 0.5f; y += 9.5f * s, idx++)
                        list.Add(new LightPoint { X = x, Y = 2 * s + y, Kind = KindTiny, Idx = idx });
                }
            }
            else if (style == LightsGarland)
            {
                float span = 260 * s, sag = 24 * s;
                for (float x0 = -span * 0.3f; x0 < w; x0 += span)
                    for (int b = 0; b < 7; b++, idx++)
                    {
                        float u = (b + 0.5f) / 7;
                        list.Add(new LightPoint { X = x0 + u * span, Y = Swag(u, 5 * s, sag) + (3 + idx * 7 % 5) * s, Kind = KindSmall, Idx = idx });
                    }
            }
            else if (style == LightsAmerican)
            {
                for (float x = 20 * s; x < w; x += AmericanStep * s, idx++)
                    list.Add(new LightPoint { X = x, Y = 3 * s, Kind = KindC9, Colour = idx % AmericanColors.Length, Idx = idx });
            }
            return list;
        }

        // How brightly a light is lit (0.1 to 1). Warm white lights do not blink like the coloured ones: they glow,
        // each breathing slowly at its own pace, and among the small ones one twinkles now and then.
        static float LightLevel(int style, int idx, double time)
        {
            // the American string: the light runs along the row, a wave every seven bulbs or so
            if (style == LightsAmerican) return 0.3f + 0.7f * (0.5f + 0.5f * (float)Math.Sin(time * 2.4 - idx * 0.9));
            double a = Math.Sin(time * (0.5 + (idx * 37 % 10) * 0.05) + idx * 1.7);
            if (style == LightsWarm) return 0.84f + 0.16f * (float)a;
            double tw = Math.Sin(time * (1.1 + (idx * 53 % 17) * 0.09) + idx * 2.3);
            float v = 0.8f + 0.18f * (float)a - (tw < -0.95 ? 0.4f : 0);
            return Math.Max(0.1f, Math.Min(1, v));
        }

        // What never changes: the wire, the icicles' strands, the spruce with its hearts.
        static void DrawLightsBase(Graphics g, int style, int w, float s)
        {
            if (style == LightsWarm || style == LightsSmall)
            {
                bool bulbs = style == LightsWarm;
                float span = (bulbs ? 230 : 200) * s, sag = (bulbs ? 22 : 18) * s, top = bulbs ? 1 : 3 * s;
                using (var wire = new Pen(Color.FromArgb(225, 36, 33, 30), (bulbs ? 2f : 1.3f) * s))
                    for (float x0 = -span * 0.3f; x0 < w; x0 += span)
                    {
                        var pts = new PointF[13];
                        for (int k = 0; k <= 12; k++) pts[k] = new PointF(x0 + k / 12f * span, Swag(k / 12f, top, sag));
                        g.DrawCurve(wire, pts);
                    }
            }
            else if (style == LightsIcicles)
            {
                using (var wire = new Pen(Color.FromArgb(225, 36, 33, 30), 1.7f * s))
                using (var strand = new Pen(Color.FromArgb(175, 44, 40, 36), 1f * s))
                {
                    g.DrawLine(wire, 0, 2 * s, w, 2 * s);
                    int n = 0;
                    for (float x = IcicleStart * s; x < w; x += IcicleStep * s, n++)
                        g.DrawLine(strand, x, 2 * s, x, 2 * s + IcicleLengths[n % IcicleLengths.Length] * s);
                }
            }
            else if (style == LightsGarland) DrawSpruce(g, w, s);
            else if (style == LightsAmerican)
            {
                using (var cord = new Pen(Color.FromArgb(235, 22, 58, 34), 2.4f * s)) g.DrawLine(cord, 0, 3 * s, w, 3 * s);
            }
        }

        // A garland of spruce in swags: short needles in a few greens all along it, and a woven heart (julehjerte)
        // hanging where two swags meet.
        static void DrawSpruce(Graphics g, int w, float s)
        {
            float span = 260 * s, sag = 24 * s, top = 5 * s;
            Color[] greens = { Color.FromArgb(255, 18, 62, 38), Color.FromArgb(255, 28, 84, 48), Color.FromArgb(255, 40, 104, 58), Color.FromArgb(255, 22, 72, 44) };
            uint seed = 12345;
            for (float x0 = -span * 0.3f; x0 < w; x0 += span)
            {
                // the branch itself, then the needles: densest in the middle of its thickness
                using (var branch = new Pen(Color.FromArgb(255, 44, 34, 24), 2.2f * s))
                {
                    var pts = new PointF[13];
                    for (int k = 0; k <= 12; k++) pts[k] = new PointF(x0 + k / 12f * span, Swag(k / 12f, top, sag) + 4 * s);
                    g.DrawCurve(branch, pts);
                }
                int steps = (int)(span / (1.6f * s));
                for (int i = 0; i <= steps; i++)
                {
                    float u = i / (float)steps, x = x0 + u * span, y = Swag(u, top, sag) + 4 * s;
                    for (int k = 0; k < 3; k++)
                    {
                        seed = seed * 1664525 + 1013904223;
                        float a = (float)((seed >> 8) % 1000 / 1000.0 * Math.PI * 2);
                        float len = (4.5f + (seed >> 20) % 5) * s, off = ((int)((seed >> 4) % 7) - 3) * 0.9f * s;
                        using (var needle = new Pen(greens[(seed >> 28) % greens.Length], 1.15f * s))
                            g.DrawLine(needle, x, y + off, x + (float)Math.Cos(a) * len, y + off + (float)Math.Sin(a) * len * 0.75f);
                    }
                }
            }
            for (float x0 = -span * 0.3f; x0 < w + span; x0 += span)
            {
                using (var thread = new Pen(Color.FromArgb(230, 190, 30, 40), 1.1f * s)) g.DrawLine(thread, x0, top + 3 * s, x0, top + 16 * s);
                DrawWovenHeart(g, x0, top + 22 * s, 21 * s);
            }
        }

        // A Danish woven paper heart, red and white: the heart's shape in red, with the weave as white squares
        // on the slant inside it.
        static void DrawWovenHeart(Graphics g, float cx, float cy, float size)
        {
            float r = size / 4f;
            using (var heart = new GraphicsPath())
            {
                heart.AddArc(cx - 2 * r, cy - r, 2 * r, 2 * r, 180, 180);
                heart.AddArc(cx, cy - r, 2 * r, 2 * r, 180, 180);
                heart.AddLine(cx + 2 * r, cy, cx, cy + 2.5f * r);
                heart.CloseFigure();
                using (var red = new SolidBrush(Color.FromArgb(255, 204, 32, 44))) g.FillPath(red, heart);
                var state = g.Save();
                g.SetClip(heart, CombineMode.Intersect);
                g.TranslateTransform(cx, cy + 0.55f * r);
                g.RotateTransform(45);
                float cell = r * 0.7f;
                using (var white = new SolidBrush(Color.FromArgb(255, 250, 246, 240)))
                    for (int i = -2; i < 2; i++)
                        for (int j = -2; j < 2; j++)
                            if (((i + j) & 1) == 0) g.FillRectangle(white, i * cell, j * cell, cell, cell);
                g.Restore(state);
                using (var edge = new Pen(Color.FromArgb(150, 120, 14, 24), Math.Max(1f, size / 22f))) g.DrawPath(edge, heart);
            }
        }

        static void SoftGlow(Graphics g, float cx, float cy, float r, Color c)
        {
            using (var p = new GraphicsPath())
            {
                p.AddEllipse(cx - r, cy - r, 2 * r, 2 * r);
                using (var b = new PathGradientBrush(p))
                {
                    b.CenterColor = c;
                    b.SurroundColors = new[] { Color.FromArgb(0, c) };
                    g.FillPath(b, p);
                }
            }
        }

        // One light, lit `br` (0.1 to 1). A bulb hangs from (x, y) on the wire; a small light sits at (x, y).
        static void DrawLightPoint(Graphics g, float x, float y, int kind, int colour, float br, float s)
        {
            if (kind == KindBulb)
            {
                float w = 7 * s, h = 11 * s;
                SoftGlow(g, x, y + 10 * s, 14 * s, Color.FromArgb((int)(150 * br), 255, 184, 92));
                using (var socket = new SolidBrush(Color.FromArgb(255, 44, 40, 34))) g.FillRectangle(socket, x - 2.5f * s, y, 5 * s, 4 * s);
                float k = 0.55f + 0.45f * br;
                using (var bulb = new SolidBrush(Color.FromArgb(255, (int)(255 * k), (int)(226 * k), (int)(170 * k)))) g.FillEllipse(bulb, x - w / 2, y + 3 * s, w, h);
                using (var shine = new SolidBrush(Color.FromArgb((int)(175 * br), 255, 255, 248))) g.FillEllipse(shine, x - w / 4, y + 5 * s, w / 3, h / 3);
                return;
            }
            if (kind == KindC9)
            {
                // a large bulb in its socket on the cord, pointing down
                Color col = AmericanColors[colour];
                float w = 9.5f * s, h = 15 * s;
                SoftGlow(g, x, y + 12 * s, 16 * s, Color.FromArgb((int)(165 * br), col));
                using (var socket = new SolidBrush(Color.FromArgb(255, 24, 66, 40))) g.FillRectangle(socket, x - 3 * s, y - 1 * s, 6 * s, 6 * s);
                float k = 0.42f + 0.58f * br;
                using (var bulb = new SolidBrush(Color.FromArgb(255, (int)(col.R * k), (int)(col.G * k), (int)(col.B * k)))) g.FillEllipse(bulb, x - w / 2, y + 4 * s, w, h);
                using (var shine = new SolidBrush(Color.FromArgb((int)(185 * br), 255, 255, 255))) g.FillEllipse(shine, x - w / 3.4f, y + 6.5f * s, w / 3, h / 3.4f);
                return;
            }
            float f = kind == KindTiny ? 0.82f : 1f;
            SoftGlow(g, x, y, 8.5f * s * f, Color.FromArgb((int)(125 * br), 255, 178, 88));
            SoftGlow(g, x, y, 4.2f * s * f, Color.FromArgb((int)(215 * br), 255, 216, 150));
            float r = 1.6f * s * f;
            using (var core = new SolidBrush(Color.FromArgb((int)(255 * (0.5f + 0.5f * br)), 255, 247, 226))) g.FillEllipse(core, x - r, y - r, 2 * r, 2 * r);
        }

        // ------------------------------------------------------------ on the screen
        // The form the string has now: the others only replace the Christmas theme's own coloured bulbs.
        int LightStyleNow { get { return PlainBulbs && !c.Karneval ? cfg.LightStyle : LightsColoured; } }

        const int StyleLevels = 24, StyleColours = 8;
        List<LightPoint> stylePoints;
        Picture[] stylePics;      // by kind, colour and brightness
        int stylePicsFor = -1;

        void RenderStyled()
        {
            int style = LightStyleNow;
            if (lightsBase == null || lightsBase.W != lightsPic.W || lightsBase.H != lightsPic.H || lightsBaseForm != 100 + style)
            {
                if (lightsBase != null) lightsBase.Dispose();
                lightsBase = new Picture(lightsPic.W, lightsPic.H);
                lightsBaseForm = 100 + style;
                using (var lg = lightsBase.Begin()) DrawLightsBase(lg, style, W, S);
                stylePoints = LightPointsFor(style, W, S);
            }
            if (stylePics == null || stylePicsFor != style) { DisposeLightStyles(); stylePics = new Picture[4 * StyleColours * StyleLevels]; stylePicsFor = style; }
            memcpy(lightsPic.Pixels, lightsBase.Pixels, new UIntPtr((ulong)lightsPic.W * (ulong)lightsPic.H * 4));
            foreach (var p in stylePoints)
            {
                float br = LightLevel(style, p.Idx, c.Time);
                int level = Math.Max(0, Math.Min(StyleLevels - 1, (int)Math.Round((br - 0.1f) / 0.9f * (StyleLevels - 1))));
                // where the light sits in its own picture (a bulb hangs from that point, a small light is round it),
                // and how large the picture must be to hold its glow
                int ax, ay, ph;
                if (p.Kind == KindBulb) { ax = (int)Math.Ceiling(14 * S) + 2; ay = (int)Math.Ceiling(4 * S); ph = ay + (int)Math.Ceiling(24 * S) + 3; }
                else if (p.Kind == KindC9) { ax = (int)Math.Ceiling(16 * S) + 2; ay = (int)Math.Ceiling(4 * S) + 1; ph = ay + (int)Math.Ceiling(28 * S) + 3; }
                else { ax = ay = (int)Math.Ceiling(8.5f * S) + 2; ph = 2 * ay; }
                int slot = (p.Kind * StyleColours + p.Colour) * StyleLevels + level;
                var pic = stylePics[slot];
                if (pic == null)
                {
                    pic = stylePics[slot] = new Picture(2 * ax, ph);
                    using (var bg = pic.Begin()) DrawLightPoint(bg, ax, ay, p.Kind, p.Colour, 0.1f + 0.9f * level / (StyleLevels - 1), S);
                }
                LayOnto(lightsPic, pic, (int)Math.Round(p.X) - ax, (int)Math.Round(p.Y) - ay);
            }
        }

        void DisposeLightStyles()
        {
            if (stylePics != null) { foreach (var p in stylePics) if (p != null) p.Dispose(); stylePics = null; }
        }

        // ------------------------------------------------------------ --lys-test
        // The whole string of a form at a moment, drawn straight (as the test wants it, and as RenderStyled's
        // pictures add up to).
        static void DrawLightsWhole(Graphics g, int style, int w, float s, double time)
        {
            if (style == LightsColoured)
            {
                float span = 230 * s, sag = 22 * s;
                int idx = 0;
                using (var wire = new Pen(Color.FromArgb(220, 25, 60, 35), 2f * s))
                    for (float x0 = -span * 0.3f; x0 < w; x0 += span)
                    {
                        var pts = new PointF[13];
                        for (int k = 0; k <= 12; k++) pts[k] = new PointF(x0 + k / 12f * span, Swag(k / 12f, 1, sag));
                        g.DrawCurve(wire, pts);
                        for (int b = 0; b < 4; b++, idx++)
                        {
                            float u = (b + 0.5f) / 4;
                            float br = 0.55f + 0.45f * (float)Math.Sin(time * (1.3 + (idx * 37 % 10) * 0.12) + idx * 1.7);
                            DrawBulbAt(g, x0 + u * span, Swag(u, 1, sag), BulbColors[idx % BulbColors.Length], br, s);
                        }
                    }
                return;
            }
            DrawLightsBase(g, style, w, s);
            foreach (var p in LightPointsFor(style, w, s)) DrawLightPoint(g, p.X, p.Y, p.Kind, p.Colour, LightLevel(style, p.Idx, time), s);
        }

        // --lys-test=DIR[,PICTURE]: every form of the string under each other in one picture, on a night sky
        // (julelys.png) and, if a picture is given, over its upper part (julelys-paa-billede.png), as they look on
        // a screen 2560 pixels wide. Nothing is shown on the screen.
        public static void LightsTest(string arg)
        {
            string[] parts = arg.Split(new[] { ',' }, 2);
            string dir = parts[0];
            Directory.CreateDirectory(dir);
            const int w = 2560;
            float s = 1440 / 1080f;
            for (int pass = 0; pass < 2; pass++)
            {
                Bitmap back = null;
                if (pass == 1)
                {
                    if (parts.Length < 2 || !File.Exists(parts[1])) break;
                    back = new Bitmap(parts[1]);
                }
                int rowH = back != null ? 380 : 190;
                using (var sheet = new Bitmap(w, rowH * LightStyleCount, PixelFormat.Format32bppArgb))
                using (var g = Graphics.FromImage(sheet))
                using (var font = new Font("Segoe UI Semibold", 20f))
                using (var white = new SolidBrush(Color.White))
                using (var plate = new SolidBrush(Color.FromArgb(150, 0, 0, 0)))
                {
                    g.SmoothingMode = SmoothingMode.AntiAlias;
                    g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                    g.TextRenderingHint = TextRenderingHint.AntiAlias;
                    for (int style = 0; style < LightStyleCount; style++)
                    {
                        int y0 = style * rowH;
                        var row = new Rectangle(0, y0, w, rowH);
                        if (back != null) g.DrawImage(back, row, new Rectangle(0, 0, back.Width, back.Width * rowH / w), GraphicsUnit.Pixel);
                        else using (var sky = new LinearGradientBrush(new Rectangle(0, y0 - 1, w, rowH + 2), Color.FromArgb(14, 22, 48), Color.FromArgb(30, 44, 80), 90f)) g.FillRectangle(sky, row);
                        var state = g.Save();
                        g.SetClip(row);
                        g.TranslateTransform(0, y0);
                        DrawLightsWhole(g, style, w, s, 3.0);
                        g.Restore(state);
                        string label = (style + 1) + ". " + LightStyleNames[style];
                        var size = g.MeasureString(label, font);
                        g.FillRectangle(plate, 24, y0 + rowH - size.Height - 22, size.Width + 20, size.Height + 8);
                        g.DrawString(label, font, white, 34, y0 + rowH - size.Height - 18);
                    }
                    sheet.Save(Path.Combine(dir, back != null ? "julelys-paa-billede.png" : "julelys.png"), ImageFormat.Png);
                }
                if (back != null) back.Dispose();
            }
        }
    }
}
