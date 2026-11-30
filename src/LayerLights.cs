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
        public const int LightsColoured = 0, LightsWarm = 1, LightsSmall = 2, LightsIcicles = 3, LightsGarland = 4, LightsAmerican = 5, LightsEaves = 6, LightStyleCount = 7;
        internal static readonly string[] LightStyleNames = {
            "Farvede pærer", "Varm hvid lyskæde", "Små varme lys", "Istapper", "Grangirlande med lys og julehjerter", "Amerikansk lyskæde", "Varme lys langs tagrenden" };

        // A light: where it sits, what kind it is, and its number (which gives it its own pace).
        struct LightPoint { public float X, Y; public int Kind, Colour, Idx; }
        const int KindBulb = 0, KindSmall = 1, KindTiny = 2, KindC9 = 3, KindCluster = 4;

        // Cluster lights (klyngelys), as Danish houses have them round their windows: a thick band of many tiny warm
        // lights close together, burning steadily (LayerWindowLights.cs lays them round the windows on the desktop).
        // ClusterTwinkle: one light in so many sparkles in the string along the top (EavesPoints).
        const float ClusterStep = 1.6f;
        const int ClusterTwinkle = 11;

        internal static float Hash01(long a, int b)
        {
            unchecked
            {
                uint h = (uint)a * 2654435761u ^ (uint)(a >> 32) * 40503u ^ (uint)b * 2246822519u;
                h ^= h >> 15; h *= 2246822507u; h ^= h >> 13; h *= 3266489909u; h ^= h >> 16;
                return (h & 0xFFFFFF) / (float)0x1000000;
            }
        }

        // The string along the top in this form (LightsEaves) is not a band: it is the warm white string along the
        // eaves of a Danish house, hung by hand. It hangs in uneven swags between hooks at uneven distances, its
        // lights are not evenly spaced, and from about half of them a crooked strand hangs down with one to five
        // lights (like icicles, of every length). Everything comes from a hash of the light's number, so it looks
        // the same every time it is drawn. The string along the eaves stays put; the strands sway in the wind
        // (PoseStrand), so they are drawn again at every update and are not part of the string's base.
        // `twinklers` picks the lights along the eaves that sparkle (laid in at the twinkle rate) or the steady ones
        // (drawn once into the base); `wire` gets the wire along the eaves, `strands` the strands at rest.
        const float EavesTop = 4f, EavesDeepest = 58f;

        sealed class EavesStrand
        {
            public float X, Y;          // where it hangs from the wire
            public float[] Drop, Side;  // each step down to the next light, and its crookedness sideways (at rest)
            public int[] Idx, Colour;   // the lights' numbers (for the twinkle) and steady brightness
            public float Freq, Phase;   // its own swing: a short strand swings a little faster than a long one
        }

        static List<LightPoint> EavesPoints(int w, float s, bool twinklers, List<PointF[]> wire, List<EavesStrand> strands)
        {
            // the hooks: 55 to 145 units apart, each a little higher or lower, and a swag of its own depth after it
            var hooks = new List<float[]>();   // x, y, sag of the swag to the next hook
            int k = 0;
            for (float x = -30 * s; ; k++)
            {
                hooks.Add(new[] { x, (EavesTop + Hash01(k, 11) * 3.5f) * s, (1.5f + Hash01(k, 12) * Hash01(k, 13) * 12) * s });
                if (x > w + 30 * s) break;
                x += (55 + Hash01(k, 14) * 90) * s;
            }
            Func<float, float> wireY = x =>
            {
                int i = 0;
                while (i < hooks.Count - 2 && hooks[i + 1][0] < x) i++;
                float[] a = hooks[i], b = hooks[i + 1];
                float u = Math.Max(0, Math.Min(1, (x - a[0]) / (b[0] - a[0])));
                return a[1] + (b[1] - a[1]) * u + a[2] * 4 * u * (1 - u);
            };
            if (wire != null)
            {
                var line = new List<PointF>();
                for (float x = -30 * s; x <= w + 30 * s; x += 6 * s) line.Add(new PointF(x, wireY(x)));
                wire.Add(line.ToArray());
            }

            var list = new List<LightPoint>();
            int idx = 0;
            k = 0;
            for (float x = 4 * s; x < w + 20 * s; x += (7 + 13 * Hash01(k, 1)) * s, k++)
            {
                float lx = x, ly = wireY(x) + (Hash01(k, 2) - 0.5f) * 1.6f * s;
                if ((idx % ClusterTwinkle == 0) == twinklers)
                    list.Add(new LightPoint { X = lx, Y = ly, Kind = KindSmall, Colour = 1 + (int)(Hash01(k, 3) * 2), Idx = idx });
                idx++;
                // a strand hangs from about half of them; most are short, a few are long
                float h = Hash01(k, 4);
                if (h < 0.48f) continue;
                float hh = (h - 0.48f) / 0.52f;
                int n = 1 + (int)(hh * hh * 4.99f);
                var drop = new List<float>(); var side = new List<float>(); var ids = new List<int>(); var cols = new List<int>();
                float sy = ly, lean = (Hash01(k, 5) - 0.5f) * 2.4f * s;
                for (int j = 1; j <= n; j++, idx++)
                {
                    // each step down is a little different, and the strand wanders a little sideways
                    float dy = (6 + 4.5f * Hash01(idx, 7)) * s;
                    if (sy + dy > EavesDeepest * s) break;
                    sy += dy;
                    drop.Add(dy); side.Add(lean + (Hash01(idx, 8) - 0.5f) * 2.4f * s);
                    ids.Add(idx); cols.Add((int)(Hash01(idx, 6) * 3));
                }
                if (strands != null && drop.Count > 0)
                    strands.Add(new EavesStrand { X = lx, Y = ly, Drop = drop.ToArray(), Side = side.ToArray(), Idx = ids.ToArray(), Colour = cols.ToArray(),
                        Freq = (float)(Math.PI * 2 * (0.36 + 0.18 * Hash01(k, 9) + 0.08 * (5 - drop.Count) / 5)), Phase = Hash01(k, 10) * 6.28f });
            }
            return list;
        }

        // Where a strand's lights are at a moment, in the wind (`wind` -1.5 to 1.5, Controller.Wind / 140): it leans
        // with the wind, and swings as a pendulum of its own, the more the windier, with a slower gust running
        // along the string, so neighbours move alike but not together. The angle grows a little toward the tip
        // and lags behind, as a chain does. pts[0] is where it hangs from; pts[j] is light j.
        static void PoseStrand(EavesStrand st, double time, float wind, float s, PointF[] pts)
        {
            // (gentle on purpose: the owner found a livelier first version jerky and violent. The swing's pace must
            // never depend on the wind: time times a changing pace makes the phase jump when the wind changes.)
            float aw = Math.Abs(wind);
            double gust = 0.5 + 0.5 * Math.Sin(time * 0.31 - st.X / (420 * s)) * Math.Sin(time * 0.13 + 1.3);
            float lean = wind * 0.16f * (float)(0.8 + 0.4 * gust);
            float amp = (float)((0.035 + 0.055 * aw) * (0.75 + 0.5 * gust));
            float x = st.X, y = st.Y;
            pts[0] = new PointF(x, y);
            for (int j = 0; j < st.Drop.Length; j++)
            {
                double t = time * st.Freq + st.Phase - j * 0.35;
                float a = (lean + amp * (float)(Math.Sin(t) + 0.12 * Math.Sin(t * 1.9 + 1.1))) * (1 + 0.1f * j);
                x += st.Side[j] + st.Drop[j] * (float)Math.Sin(a);
                y += st.Drop[j] * (float)Math.Cos(a);
                pts[j + 1] = new PointF(x, y);
            }
        }

        // The strands at a moment: a thin pale wire down each, and its lights (laid by `lay`).
        static void DrawStrands(Graphics g, List<EavesStrand> strands, double time, float wind, float s, Action<float, float, int, float> lay)
        {
            var pts = new PointF[7];
            using (var wire = new Pen(Color.FromArgb(105, 226, 220, 206), 1.1f * s))
                foreach (var st in strands)
                {
                    int n = st.Drop.Length + 1;
                    if (pts.Length != n) pts = new PointF[n];
                    PoseStrand(st, time, wind, s, pts);
                    if (g != null) g.DrawLines(wire, pts);
                    if (lay != null)
                        for (int j = 0; j < st.Drop.Length; j++)
                        {
                            float br = st.Idx[j] % ClusterTwinkle == 0 ? LightLevel(LightsEaves, st.Idx[j], time) : ClusterLevel(st.Colour[j]);
                            lay(pts[j + 1].X, pts[j + 1].Y, st.Colour[j], br);
                        }
                }
        }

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
            else if (style == LightsEaves) return EavesPoints(w, s, true, null, null);
            return list;
        }

        // How brightly a light is lit (0.1 to 1). Warm white lights do not blink like the coloured ones: they glow,
        // each breathing slowly at its own pace, and among the small ones one twinkles now and then.
        static float LightLevel(int style, int idx, double time)
        {
            // the American string: the light runs along the row, a wave every seven bulbs or so
            if (style == LightsAmerican) return 0.3f + 0.7f * (0.5f + 0.5f * (float)Math.Sin(time * 2.4 - idx * 0.9));
            // a light along the eaves that sparkles: dimmer most of the time, and a short bright flash now and then
            if (style == LightsEaves)
            {
                double p = Math.Max(0, Math.Sin(time * (0.9 + (idx * 29 % 13) * 0.11) + idx * 2.9));
                return 0.45f + 0.55f * (float)(p * p * p * p * p * p);
            }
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
            else if (style == LightsEaves)
            {
                // a pale wire along the eaves (white, as on a white house) and its steady lights; the strands sway, so
                // they are drawn at every update (DrawStrands)
                var wires = new List<PointF[]>();
                var steady = EavesPoints(w, s, false, wires, null);
                using (var wire = new Pen(Color.FromArgb(105, 226, 220, 206), 1.1f * s))
                    foreach (var line in wires) g.DrawLines(wire, line);
                foreach (var p in steady) DrawLightPoint(g, p.X, p.Y, p.Kind, p.Colour, ClusterLevel(p.Colour), s);
            }
        }

        // Three steady brightnesses (a light's Colour picks one), so a string of steady lights is not flat.
        static float ClusterLevel(int variant) { return variant == 0 ? 0.7f : variant == 1 ? 0.85f : 1f; }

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
            if (kind == KindCluster)
            {
                // a tiny warm light: a golden glow round a small bright core (the band of them makes the light)
                SoftGlow(g, x, y, 7.5f * s, Color.FromArgb((int)(80 * br), 255, 170, 60));
                SoftGlow(g, x, y, 3f * s, Color.FromArgb((int)(220 * br), 255, 212, 128));
                float rc = 0.95f * s;
                using (var core = new SolidBrush(Color.FromArgb((int)(255 * (0.55f + 0.45f * br)), 255, 246, 214))) g.FillEllipse(core, x - rc, y - rc, 2 * rc, 2 * rc);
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
                eavesStrands = null;
                if (style == LightsEaves) { eavesStrands = new List<EavesStrand>(); EavesPoints(W, S, true, null, eavesStrands); }
            }
            if (stylePics == null || stylePicsFor != style) { DisposeLightStyles(); stylePics = new Picture[5 * StyleColours * StyleLevels]; stylePicsFor = style; }
            memcpy(lightsPic.Pixels, lightsBase.Pixels, new UIntPtr((ulong)lightsPic.W * (ulong)lightsPic.H * 4));
            foreach (var p in stylePoints) LayStyleLight(p.Kind, p.Colour, LightLevel(style, p.Idx, c.Time), p.X, p.Y);
            // the strands along the eaves sway in the wind: their wires go straight into the picture, then their lights
            if (eavesStrands != null)
                using (var lg = Graphics.FromImage(lightsPic.Bitmap))
                {
                    lg.SmoothingMode = SmoothingMode.AntiAlias;
                    DrawStrands(lg, eavesStrands, c.Time, EavesWind, S, null);
                    lg.Flush(FlushIntention.Sync);
                    DrawStrands(null, eavesStrands, c.Time, EavesWind, S, (x, y, colour, br) => LayStrandLight(colour, br, x, y));
                }
        }

        List<EavesStrand> eavesStrands;
        float EavesWind { get { return Math.Max(-1.5f, Math.Min(1.5f, c.Wind / 140)); } }

        // A swaying light of a strand: as LayStyleLight, but placed to a quarter of a pixel (a picture for each of the
        // 16 offsets), since a light laid at whole pixels moves in visible steps when it swings slowly.
        Picture[] strandPics;   // by colour, brightness and offset

        void LayStrandLight(int colour, float br, float x, float y)
        {
            int level = Math.Max(0, Math.Min(StyleLevels - 1, (int)Math.Round((br - 0.1f) / 0.9f * (StyleLevels - 1))));
            int ax = (int)Math.Ceiling(8.5f * S) + 3;
            float fx = (float)Math.Floor(x), fy = (float)Math.Floor(y);
            int qx = Math.Min(3, (int)((x - fx) * 4 + 0.5f)), qy = Math.Min(3, (int)((y - fy) * 4 + 0.5f));
            if (strandPics == null) strandPics = new Picture[3 * StyleLevels * 16];
            int slot = ((Math.Min(2, colour) * StyleLevels + level) * 4 + qx) * 4 + qy;
            var pic = strandPics[slot];
            if (pic == null)
            {
                pic = strandPics[slot] = new Picture(2 * ax + 1, 2 * ax + 1);
                using (var bg = pic.Begin()) DrawLightPoint(bg, ax + qx / 4f, ax + qy / 4f, KindSmall, colour, 0.1f + 0.9f * level / (StyleLevels - 1), S);
            }
            LayOnto(lightsPic, pic, (int)fx - ax, (int)fy - ax);
        }

        // Lays one light of a form into the string's picture, from a small picture per kind, colour and brightness.
        void LayStyleLight(int kind, int colour, float br, float x, float y)
        {
            int level = Math.Max(0, Math.Min(StyleLevels - 1, (int)Math.Round((br - 0.1f) / 0.9f * (StyleLevels - 1))));
            // where the light sits in its own picture (a bulb hangs from that point, a small light is round it),
            // and how large the picture must be to hold its glow
            int ax, ay, ph;
            if (kind == KindBulb) { ax = (int)Math.Ceiling(14 * S) + 2; ay = (int)Math.Ceiling(4 * S); ph = ay + (int)Math.Ceiling(24 * S) + 3; }
            else if (kind == KindC9) { ax = (int)Math.Ceiling(16 * S) + 2; ay = (int)Math.Ceiling(4 * S) + 1; ph = ay + (int)Math.Ceiling(28 * S) + 3; }
            else if (kind == KindCluster) { ax = ay = (int)Math.Ceiling(7.5f * S) + 2; ph = 2 * ay; }
            else { ax = ay = (int)Math.Ceiling(8.5f * S) + 2; ph = 2 * ay; }
            int slot = (kind * StyleColours + colour) * StyleLevels + level;
            var pic = stylePics[slot];
            if (pic == null)
            {
                pic = stylePics[slot] = new Picture(2 * ax, ph);
                using (var bg = pic.Begin()) DrawLightPoint(bg, ax, ay, kind, colour, 0.1f + 0.9f * level / (StyleLevels - 1), S);
            }
            LayOnto(lightsPic, pic, (int)Math.Round(x) - ax, (int)Math.Round(y) - ay);
        }

        void DisposeLightStyles()
        {
            if (stylePics != null) { foreach (var p in stylePics) if (p != null) p.Dispose(); stylePics = null; }
            if (strandPics != null) { foreach (var p in strandPics) if (p != null) p.Dispose(); strandPics = null; }
        }

        // ------------------------------------------------------------ --lys-test
        // The whole string of a form at a moment, drawn straight (as the test wants it, and as RenderStyled's
        // pictures add up to).
        static void DrawLightsWhole(Graphics g, int style, int w, float s, double time, float wind = 0)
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
            if (style == LightsEaves)
            {
                var strands = new List<EavesStrand>();
                EavesPoints(w, s, true, null, strands);
                DrawStrands(g, strands, time, wind, s, (x, y, colour, br) => DrawLightPoint(g, x, y, KindSmall, colour, br, s));
            }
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
