using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;

namespace JuleHygge
{
    // A picture kept between frames (premultiplied ARGB): GDI+ draws into it, and the frame code reads it pixel
    // by pixel. X and Y say where its top left corner is on the screen.
    sealed class Picture : IDisposable
    {
        public readonly int W, H;
        public int X, Y;
        public IntPtr Pixels;
        public Bitmap Bitmap;

        public Picture(int w, int h)
        {
            W = Math.Max(1, w); H = Math.Max(1, h);
            Pixels = Marshal.AllocHGlobal(new IntPtr((long)W * H * 4));
            Bitmap = new Bitmap(W, H, W * 4, PixelFormat.Format32bppPArgb, Pixels);
        }

        public Rectangle Box { get { return new Rectangle(X, Y, W, H); } }

        // A fresh drawing surface on the empty picture, in screen coordinates (so the drawing code needs no
        // changes). The caller disposes it.
        public Graphics Begin()
        {
            Layer.Zero(Pixels, (long)W * H * 4);
            var pg = Graphics.FromImage(Bitmap);
            pg.SmoothingMode = SmoothingMode.AntiAlias;
            pg.CompositingQuality = CompositingQuality.HighSpeed;
            pg.TranslateTransform(-X, -Y);
            return pg;
        }

        public void Dispose()
        {
            if (Bitmap != null) { Bitmap.Dispose(); Bitmap = null; }
            if (Pixels != IntPtr.Zero) { Marshal.FreeHGlobal(Pixels); Pixels = IntPtr.Zero; }
        }
    }

    // What seldom changes is kept as pictures instead of being drawn again in every frame: the snow on the
    // window edges, the light string, and the pile at the bottom. (Measured on three screens, 2026-11-29: the
    // light string, the pile and clearing them took 5 of the 16 ms a tick, 20 times a second.)
    //
    // A frame is then put together like this:
    //   1. Where something moved in the last frame, or a kept picture changed, the frame is put back to the kept
    //      pictures alone (Restore): emptied, then the window snow, then the light string over it.
    //   2. What moves behind the pile is drawn (Santa, sparks, the snowman and the children).
    //   3. The pile is laid over it, in the columns that were put back (GroundSlabs, LayGround).
    //   4. What moves in front of the pile is drawn (nisser, the plow, the snow).
    // So the layering is the same as when everything was drawn every frame.
    partial class Layer
    {
        [DllImport("msvcrt.dll", CallingConvention = CallingConvention.Cdecl)] static extern IntPtr memcpy(IntPtr dest, IntPtr src, UIntPtr count);

        internal static void Zero(IntPtr p, long bytes) { memset(p, 0, new UIntPtr((ulong)bytes)); }

        // Where the kept pictures changed in this frame, or the frame was put back to them (sent to the screen,
        // but not cleared in the next frame as `dirty` is).
        readonly List<Rectangle> keptChanged = new List<Rectangle>();
        readonly List<Rectangle> ignoredMarks = new List<Rectangle>();

        // ---------------------------------------------------------------- putting the frame back
        // Empties the rectangles and lays the kept pictures under everything (window snow, then the lights) back in.
        unsafe void Restore(List<Rectangle> rects)
        {
            g.Flush(FlushIntention.Sync);
            uint* buf = (uint*)pixels.ToPointer();
            for (int k = 0; k < rects.Count; k++)
            {
                var r = rects[k];
                int x0 = Math.Max(0, r.Left), x1 = Math.Min(W, r.Right);
                int y0 = Math.Max(0, r.Top), y1 = Math.Min(H, r.Bottom);
                if (x0 >= x1 || y0 >= y1) continue;
                int n = x1 - x0;
                bool ledgeHere = false;
                for (int i = 0; i < ledgeArt.Count && !ledgeHere; i++)
                {
                    var p = ledgeArt[i].Pic;
                    ledgeHere = p != null && p.X < x1 && p.X + p.W > x0 && p.Y < y1 && p.Y + p.H > y0;
                }
                // (the lights round the windows count as window snow here: LayerWindowLights.cs)
                for (int i = 0; i < frameArt.Count && !ledgeHere; i++)
                {
                    var p = frameArt[i].Pic;
                    ledgeHere = p != null && p.X < x1 && p.X + p.W > x0 && p.Y < y1 && p.Y + p.H > y0;
                }
                // (where only the light string is, its rows are copied in and nothing needs emptying first)
                if (!ledgeHere && lightsOn && y1 <= lightsPic.H) { Lay(lightsPic, x0, y0, x1, y1, true); continue; }
                if (x0 == 0 && x1 == W) memset(new IntPtr(buf + (long)y0 * W), 0, new UIntPtr((ulong)(y1 - y0) * (ulong)W * 4));
                else
                    for (int y = y0; y < y1; y++)
                    {
                        uint* p = buf + (long)y * W + x0;
                        if (n >= 64) memset(new IntPtr(p), 0, new UIntPtr((ulong)n * 4));
                        else for (int i = 0; i < n; i++) p[i] = 0;
                    }
                if (!ledgeHere && (!lightsOn || y0 >= lightsPic.H)) continue;
                bool empty = true;
                // the lights round the windows first: the snow on a window's edge lies over them
                for (int i = 0; i < frameArt.Count; i++)
                    if (frameArt[i].Pic != null && Lay(frameArt[i].Pic, x0, y0, x1, y1, empty)) empty = false;
                for (int i = 0; i < ledgeArt.Count; i++)
                    if (ledgeArt[i].Pic != null && Lay(ledgeArt[i].Pic, x0, y0, x1, y1, empty)) empty = false;
                if (lightsOn) Lay(lightsPic, x0, y0, x1, y1, empty);
            }
        }

        // Lays the part of a kept picture inside the rectangle over the frame. `onEmpty`: the frame is empty
        // there, so the rows are just copied. Returns false if the picture does not reach into the rectangle.
        unsafe bool Lay(Picture p, int x0, int y0, int x1, int y1, bool onEmpty)
        {
            int l = Math.Max(x0, p.X), t = Math.Max(y0, p.Y), r = Math.Min(x1, p.X + p.W), b = Math.Min(y1, p.Y + p.H);
            if (l >= r || t >= b) return false;
            uint* dst = (uint*)pixels.ToPointer();
            uint* src = (uint*)p.Pixels.ToPointer();
            int n = r - l;
            for (int y = t; y < b; y++)
            {
                uint* d = dst + (long)y * W + l;
                uint* s = src + (long)(y - p.Y) * p.W + (l - p.X);
                if (onEmpty) { memcpy(new IntPtr(d), new IntPtr(s), new UIntPtr((ulong)n * 4)); continue; }
                for (int i = 0; i < n; i++)
                {
                    uint sv = s[i];
                    if (sv == 0) continue;
                    uint dv = d[i], sa = sv >> 24;
                    if (dv == 0 || sa == 255) { d[i] = sv; continue; }
                    // premultiplied "over": source + destination * (255 - alpha) / 255, two channels at a time
                    uint inv = 255 - sa;
                    uint rb = (dv & 0x00FF00FF) * inv + 0x00800080;
                    rb = ((rb + ((rb >> 8) & 0x00FF00FF)) >> 8) & 0x00FF00FF;
                    uint ag = ((dv >> 8) & 0x00FF00FF) * inv + 0x00800080;
                    ag = (ag + ((ag >> 8) & 0x00FF00FF)) & 0xFF00FF00;
                    d[i] = sv + (rb | ag);
                }
            }
            return true;
        }

        // Runs drawing code against a kept picture instead of the frame: its GDI+ calls land in the picture, and
        // what it marks is forgotten (the picture's whole box is what changes).
        void DrawInto(Picture pic, Action draw)
        {
            var frame = g; var marks = dirty;
            g = pic.Begin(); dirty = ignoredMarks;
            try { draw(); g.Flush(FlushIntention.Sync); }
            finally { g.Dispose(); g = frame; dirty = marks; ignoredMarks.Clear(); }
        }

        // ---------------------------------------------------------------- the light string
        Picture lightsPic;
        bool lightsOn;

        // The string is drawn again at the rate its bulbs twinkle (10 times a second, 4 in power-save mode),
        // not in every frame.
        void RefreshLights(float dt)
        {
            int lh = LightsHeight;
            if (!cfg.Lights)
            {
                if (lightsOn) { lightsOn = false; keptChanged.Add(lightsPic.Box); }
                return;
            }
            if (lightsPic == null || lightsPic.W != W || lightsPic.H != lh)
            {
                if (lightsPic != null) lightsPic.Dispose();
                lightsPic = new Picture(W, lh);
                lightsOn = false;
            }
            lightsTimer -= dt;
            if (lightsOn && lightsTimer > 0) return;
            lightsTimer = PS ? 0.25f : 0.1f;   // the twinkle is slow, so 4 updates/s is enough in power-save mode
            // (the strands of the string along the eaves sway in the wind, which needs more updates)
            if (PlainBulbs && LightStyleNow == LightsEaves) lightsTimer = PS ? 0.1f : 0.05f;
            // (the Christmas string has other forms than the coloured bulbs: see LayerLights.cs)
            if (PlainBulbs) { if (LightStyleNow == LightsColoured) RenderBulbs(); else RenderStyled(); }
            else using (var lg = lightsPic.Begin()) RenderLights(lg);
            lightsOn = true;
            keptChanged.Add(lightsPic.Box);
        }

        // The Christmas string (and carnival's, which hangs the same bulbs over its garland) only changes in how
        // brightly each bulb is lit. Drawing 30 to 45 bulbs with their glow took 1.8 ms on the laptop's screen, ten
        // times a second; so what does not change (the wire, the garland) is drawn once, and each bulb is a small
        // picture per colour and brightness (32 steps), laid over it.
        bool PlainBulbs { get { return !c.Autumn && !c.Muertos && !c.Halloween && !c.Nytaar; } }
        const int BulbLevels = 32;
        Picture lightsBase;
        int lightsBaseForm = -1;
        Picture[] bulbPics;

        void RenderBulbs()
        {
            int form = c.Karneval ? c.Carnival : 0;
            if (lightsBase == null || lightsBase.W != lightsPic.W || lightsBase.H != lightsPic.H || lightsBaseForm != form)
            {
                if (lightsBase != null) lightsBase.Dispose();
                lightsBase = new Picture(lightsPic.W, lightsPic.H);
                lightsBaseForm = form;
                using (var lg = lightsBase.Begin()) RenderLights(lg, false);
            }
            if (bulbPics == null) bulbPics = new Picture[BulbColors.Length * BulbLevels];
            memcpy(lightsPic.Pixels, lightsBase.Pixels, new UIntPtr((ulong)lightsPic.W * (ulong)lightsPic.H * 4));
            float span = 230 * S, sag = 22 * S, top = 1;
            int idx = 0, ax = (int)Math.Ceiling(13 * S) + 2;
            for (float x0 = -span * 0.3f; x0 < W; x0 += span)
                for (int b = 0; b < 4; b++, idx++)
                {
                    float u = (b + 0.5f) / 4;
                    float bx = x0 + u * span, by = top + sag * (1 - (2 * u - 1) * (2 * u - 1));
                    float br = 0.55f + 0.45f * (float)Math.Sin(c.Time * (1.3 + (idx * 37 % 10) * 0.12) + idx * 1.7);
                    int level = Math.Max(0, Math.Min(BulbLevels - 1, (int)Math.Round((br - 0.1f) / 0.9f * (BulbLevels - 1))));
                    int colour = idx % BulbColors.Length;
                    var pic = bulbPics[colour * BulbLevels + level];
                    if (pic == null)
                    {
                        // the bulb hangs from (ax, 2) in its picture: glow, socket, bulb and shine, as RenderLights draws them
                        pic = bulbPics[colour * BulbLevels + level] = new Picture(2 * ax, (int)Math.Ceiling(27 * S) + 4);
                        using (var bg = pic.Begin()) DrawBulb(bg, ax, 2, BulbColors[colour], 0.1f + 0.9f * level / (BulbLevels - 1));
                    }
                    LayOnto(lightsPic, pic, (int)Math.Round(bx) - ax, (int)Math.Round(by) - 2);
                }
        }

        // Lays a picture over another one, with its top left corner at x, y there.
        static unsafe void LayOnto(Picture dst, Picture src, int x, int y)
        {
            int l = Math.Max(0, x), t = Math.Max(0, y), r = Math.Min(dst.W, x + src.W), b = Math.Min(dst.H, y + src.H);
            if (l >= r || t >= b) return;
            uint* dp = (uint*)dst.Pixels.ToPointer();
            uint* sp = (uint*)src.Pixels.ToPointer();
            int n = r - l;
            for (int yy = t; yy < b; yy++)
            {
                uint* d = dp + (long)yy * dst.W + l;
                uint* s = sp + (long)(yy - y) * src.W + (l - x);
                for (int i = 0; i < n; i++)
                {
                    uint sv = s[i];
                    if (sv == 0) continue;
                    uint dv = d[i], sa = sv >> 24;
                    if (dv == 0 || sa == 255) { d[i] = sv; continue; }
                    uint inv = 255 - sa;
                    uint rb = (dv & 0x00FF00FF) * inv + 0x00800080;
                    rb = ((rb + ((rb >> 8) & 0x00FF00FF)) >> 8) & 0x00FF00FF;
                    uint ag = ((dv >> 8) & 0x00FF00FF) * inv + 0x00800080;
                    ag = (ag + ((ag >> 8) & 0x00FF00FF)) & 0xFF00FF00;
                    d[i] = sv + (rb | ag);
                }
            }
        }

        // ---------------------------------------------------------------- snow on the window edges
        sealed class LedgeArt
        {
            public long Id;
            public Picture Pic;
            public int Sig;         // what the picture shows (the pile's heights, in half pixels)
            public int Place;       // where the window and the visible parts of its edge are
            public double At;       // when it was drawn
            public bool Seen;
        }
        readonly List<LedgeArt> ledgeArt = new List<LedgeArt>();

        static int Mix(int h, int v) { unchecked { return (h ^ v) * 16777619; } }

        // The pile on one window edge, as far as it is on this screen: its box, and two numbers that change when
        // the picture must be drawn again (sig: the snow itself; place: the window). False if there is nothing to draw.
        bool MeasureLedge(Ledge l, out Rectangle box, out int sig, out int place)
        {
            float ox = ScreenBounds.X, oy = ScreenBounds.Y, step = Ledge.Step, u = Ledge.U;
            box = Rectangle.Empty; sig = unchecked((int)2166136261); place = sig;
            // a window dragged around (same size) takes its snow along, so the pile is hidden until it settles;
            // a window that shrinks (minimize) or is resized leaves the snow where it was until it is gone
            bool dragged = l.Moving && l.Rect.Size == l.Settled.Size;
            if (!l.HasSnow || dragged) return false;
            if (l.Settled.Right <= ox || l.Settled.Left >= ox + W || l.Settled.Top <= oy || l.Settled.Top > oy + H) return false;
            float minX = float.MaxValue, maxX = float.MinValue, maxH = 0, maxD = 0;
            place = Mix(Mix(place, (int)l.Settled.Left), (int)l.Settled.Top);
            foreach (var seg in l.Visible)
            {
                float x0 = Math.Max(seg[0], ox), x1 = Math.Min(seg[1], ox + W);
                if (x1 - x0 < 4) continue;
                place = Mix(Mix(place, (int)x0), (int)x1);
                for (float x = x0; x <= x1; x += step)
                {
                    float h = l.HeightAt(x), d = l.HangAt(x);
                    sig = Mix(sig, (int)(h * 2) | ((int)(d * 2) << 12));
                    if (h > 0.4f * u || d > 0.4f * u)
                    {
                        minX = Math.Min(minX, x - step); maxX = Math.Max(maxX, x + step);
                        maxH = Math.Max(maxH, h); maxD = Math.Max(maxD, d);
                    }
                }
            }
            if (maxX < minX) return false;
            // (a leaf pile's leaves lie over its edges)
            float m = c.Leaves ? 17 * u + 3 : 3 * u + 4;
            float baseY = l.Settled.Top - oy;
            int left = Math.Max(0, (int)Math.Floor(minX - ox - m)), right = Math.Min(W, (int)Math.Ceiling(maxX - ox + m));
            int top = Math.Max(0, (int)Math.Floor(baseY - maxH - m)), bottom = Math.Min(H, (int)Math.Ceiling(baseY + maxD + m + 1));
            if (right <= left || bottom <= top) return false;
            box = Rectangle.FromLTRB(left, top, right, bottom);
            return true;
        }

        // Keeps a picture of the pile on each window edge. A pile is drawn again when its window has moved, and
        // otherwise when it has changed by half a pixel somewhere, at most four times a second.
        void RefreshLedges()
        {
            foreach (var a in ledgeArt) a.Seen = false;
            if (cfg.WindowSnow)
                foreach (var l in c.LedgeList)
                {
                    Rectangle box; int sig, place;
                    if (!MeasureLedge(l, out box, out sig, out place)) continue;
                    LedgeArt art = null;
                    foreach (var a in ledgeArt) if (a.Id == l.Id) { art = a; break; }
                    if (art == null) { art = new LedgeArt { Id = l.Id, At = -10 }; ledgeArt.Add(art); }
                    art.Seen = true;
                    bool stale = art.Pic == null || art.Place != place || (art.Sig != sig && c.Time - art.At >= 0.25);
                    if (!stale) continue;
                    if (art.Pic != null) keptChanged.Add(art.Pic.Box);
                    if (art.Pic == null || art.Pic.W != box.Width || art.Pic.H != box.Height)
                    {
                        if (art.Pic != null) art.Pic.Dispose();
                        art.Pic = new Picture(box.Width, box.Height);
                    }
                    art.Pic.X = box.X; art.Pic.Y = box.Y;
                    var ledge = l; var pic = art.Pic;
                    DrawInto(pic, () => DrawLedge(ledge, pic));
                    art.Sig = sig; art.Place = place; art.At = c.Time;
                    keptChanged.Add(pic.Box);
                }
            for (int i = ledgeArt.Count - 1; i >= 0; i--)
            {
                var a = ledgeArt[i];
                if (a.Seen) continue;
                if (a.Pic != null) { keptChanged.Add(a.Pic.Box); a.Pic.Dispose(); }
                ledgeArt.RemoveAt(i);
            }
        }

        // ---------------------------------------------------------------- the pile at the bottom
        Picture groundPic;
        bool groundOn, groundAll;
        float[] heapDrawn;
        double groundAt = -10;
        byte[] slabCols;
        readonly List<Rectangle> slabs = new List<Rectangle>();
        // What was drawn behind the pile in the last frame (see GroundSlabs).
        readonly List<Rectangle> behindPile = new List<Rectangle>();

        // The pile is drawn again when it has changed by a third of a pixel somewhere, at most five times a second
        // (in every frame while the plow is on this screen, twice a second for a leaf pile, which lays itself out
        // no more often).
        void RefreshGround()
        {
            float max = 0;
            for (int i = 0; i < heap.Length; i++) if (heap[i] > max) max = heap[i];
            if (max < 0.5f)
            {
                if (groundOn) { groundOn = false; keptChanged.Add(groundPic.Box); }
                return;
            }
            // room for the highest drift (30 S in a storm, 34 S for leaves) and the leaves lying over its top
            int room = (int)Math.Ceiling(52 * S) + 2, top = (int)groundY - room, height = room + 4;
            if (groundPic == null || groundPic.W != W || groundPic.H != height)
            {
                if (groundPic != null) groundPic.Dispose();
                groundPic = new Picture(W, height);
                groundPic.Y = top;
                groundOn = false;
            }
            if (heapDrawn == null || heapDrawn.Length != heap.Length) { heapDrawn = new float[heap.Length]; groundOn = false; }
            bool moved = groundPic.Y != top;
            bool stale = !groundOn || moved;
            if (!stale)
            {
                float diff = 0;
                for (int i = 0; i < heap.Length; i++) diff = Math.Max(diff, Math.Abs(heap[i] - heapDrawn[i]));
                double wait = PlowOnScreen ? 0 : c.Leaves ? 0.5 : diff > 1.5f * S ? 0.1 : 0.2;
                stale = diff >= 0.3f && c.Time - groundAt >= wait;
            }
            if (!stale) return;
            if (groundOn) keptChanged.Add(groundPic.Box);   // (where it was, if the ground has moved)
            groundPic.Y = top;
            if (c.Leaves) DrawInto(groundPic, DrawLeafPile); else RasterGround(groundPic);
            Array.Copy(heap, heapDrawn, heap.Length);
            groundAt = c.Time;
            groundOn = true; groundAll = true;
        }

        // The snow pile, written straight into its picture column by column: white under the heights in `heap`
        // (a straight line from each to the next), soft along its top, with the faint blue outline along it and
        // one row under the ground line. (It was a polygon filled and outlined by GDI+, which took 1.5 to 2 ms on
        // a wide screen; this is the same picture in a tenth of the time.)
        unsafe void RasterGround(Picture pic)
        {
            Zero(pic.Pixels, (long)pic.W * pic.H * 4);
            uint* px = (uint*)pic.Pixels.ToPointer();
            int w = pic.W, rows = pic.H, top = pic.Y;
            // the fill (245; 248, 252, 255) and the outline (110; 170, 200, 230), premultiplied
            const float fa = 245, fr = 248 * 245 / 255f, fg = 252 * 245 / 255f, fb = 245;
            const float la = 110, lr = 170 * 110 / 255f, lg = 200 * 110 / 255f, lb = 230 * 110 / 255f;
            uint solid = (245u << 24) | ((uint)(fr + 0.5f) << 16) | ((uint)(fg + 0.5f) << 8) | 245u;
            float half = 0.75f * S, bottom = groundY + 1;
            for (int x = 0; x < w; x++)
            {
                float fx = (float)x / HeapStep;
                int i = Math.Min((int)fx, heap.Length - 2);
                float t = fx - i, h = heap[i] * (1 - t) + heap[i + 1] * t;
                float slope = (heap[i + 1] - heap[i]) / HeapStep;
                // the surface here, and how far the outline reaches above and below it (it is 1.5 S across its own direction)
                float ys = groundY - h, reach = half * (float)Math.Sqrt(1 + slope * slope);
                float lineTop = ys - reach, lineEnd = ys + reach;
                int y0 = (int)Math.Floor(lineTop - 0.5f), y1 = (int)Math.Ceiling(bottom + 0.5f);
                if (y0 < top) y0 = top;
                if (y1 > top + rows - 1) y1 = top + rows - 1;
                // under the outline everything is plain fill, down to the row the ground line cuts through
                int plainFrom = (int)Math.Ceiling(lineEnd + 0.5f), plainTo = (int)Math.Floor(bottom - 0.5f);
                uint* p = px + (long)(y0 - top) * w + x;
                for (int y = y0; y <= y1; y++, p += w)
                {
                    if (y >= plainFrom && y <= plainTo) { *p = solid; continue; }
                    // the shares of this pixel that the fill and the outline cover
                    float lo = y - 0.5f, hi = y + 0.5f;
                    float cf = (hi < bottom ? hi : bottom) - (lo > ys ? lo : ys);
                    float cl = (hi < lineEnd ? hi : lineEnd) - (lo > lineTop ? lo : lineTop);
                    if (cf > 1) cf = 1; else if (cf < 0) cf = 0;
                    if (cl > 1) cl = 1; else if (cl < 0) cl = 0;
                    if (cf <= 0 && cl <= 0) continue;
                    // the outline over the fill
                    float under = cf * (1 - la / 255f * cl);
                    *p = ((uint)(la * cl + fa * under + 0.5f) << 24) | ((uint)(lr * cl + fr * under + 0.5f) << 16)
                       | ((uint)(lg * cl + fg * under + 0.5f) << 8) | (uint)(lb * cl + fb * under + 0.5f);
                }
            }
        }

        // The columns of the pile's strip that must be put together again in this frame: wherever the frame is put
        // back (`restored` lists), and wherever something is drawn behind the pile. The last is known before it is
        // drawn: where it was drawn in the last frame, a little wider (what stands in the snow moves slowly), and
        // where Santa and the sparks are now. Each column is emptied here and gets the pile again in LayGround.
        void GroundSlabs(List<Rectangle> restoredA, List<Rectangle> restoredB)
        {
            slabs.Clear();
            if (!groundOn) { groundAll = false; return; }
            var box = groundPic.Box;
            if (slabCols == null || slabCols.Length != W + 1) slabCols = new byte[W + 1];
            if (groundAll) { for (int i = 0; i < W; i++) slabCols[i] = 1; }
            else
            {
                Array.Clear(slabCols, 0, slabCols.Length);
                SlabColumns(restoredA, box, 0);
                SlabColumns(restoredB, box, 0);
                SlabColumns(behindPile, box, (int)(10 * S));
                float ox = ScreenBounds.X, oy = ScreenBounds.Y;
                foreach (var sp in c.Sparks)
                    SlabColumn(box, sp.X - ox - sp.Size * 1.6f - 2, sp.Y - oy - sp.Size * 1.6f - 2, sp.Size * 3.2f + 5);
                foreach (var r in c.Rockets)
                    SlabColumn(box, r.X - ox - 7 * r.Scale - 2, r.Y - oy - 7 * r.Scale - 2, 14 * r.Scale + 5);
                if (c.SantaActive && !c.Nytaar)
                {
                    float sc = c.SantaScale * 1.1f, sx = c.SantaX - ox, sy = c.SantaY - oy;
                    if (c.Karneval) sy = groundY - HeapAt(Math.Max(0, Math.Min(W - 1, sx))) + S;
                    if (sy + FlyerBottom * sc + 6 > box.Top && sy - FlyerTop * sc - 4 < box.Bottom)
                        for (int x = Math.Max(0, (int)(sx - 330 * sc) - 4), x1 = Math.Min(W, (int)(sx + 330 * sc) + 6); x < x1; x++) slabCols[x] = 1;
                }
            }
            groundAll = false;
            slabCols[W] = 0;
            for (int x = 0; x < W; x++)
            {
                if (slabCols[x] == 0) continue;
                int from = x;
                while (slabCols[x] != 0) x++;
                slabs.Add(new Rectangle(from, box.Top, x - from, box.Height));
            }
            if (slabs.Count > 0) Restore(slabs);
        }

        void SlabColumns(List<Rectangle> rects, Rectangle box, int wider)
        {
            for (int k = 0; k < rects.Count; k++)
            {
                var r = rects[k];
                if (r.Bottom <= box.Top || r.Top >= box.Bottom) continue;
                for (int x = Math.Max(0, r.Left - wider), x1 = Math.Min(W, r.Right + wider); x < x1; x++) slabCols[x] = 1;
            }
        }

        void SlabColumn(Rectangle box, float x, float y, float size)
        {
            if (y + size <= box.Top || y >= box.Bottom) return;
            for (int i = Math.Max(0, (int)x), i1 = Math.Min(W, (int)(x + size) + 1); i < i1; i++) slabCols[i] = 1;
        }

        // The pile, over what was drawn behind it, in the columns GroundSlabs emptied.
        void LayGround()
        {
            if (slabs.Count == 0) return;
            g.Flush(FlushIntention.Sync);
            foreach (var s in slabs) Lay(groundPic, s.Left, Math.Max(0, s.Top), s.Right, Math.Min(H, s.Bottom), false);
        }

        // ---------------------------------------------------------------- self-check
        // JULE_CHECK=1 (with JULE_DEBUG=1): every 7th frame is put together a second time from nothing (the kept
        // pictures laid in whole, then everything that moves), and the two are compared pixel by pixel. A
        // difference means that something was left behind or not put back: the log gets the number of pixels and
        // where they are. Slow, and for testing only.
        static readonly bool SelfCheck = Environment.GetEnvironmentVariable("JULE_CHECK") == "1";
        uint[] checkCopy;
        int checkFrame, checkBad;

        unsafe void CheckFrame()
        {
            if (!SelfCheck || ++checkFrame % 7 != 0) return;
            g.Flush(FlushIntention.Sync);
            int n = W * H;
            if (checkCopy == null) checkCopy = new uint[n];
            uint* buf = (uint*)pixels.ToPointer();
            fixed (uint* copy = checkCopy)
            {
                memcpy(new IntPtr(copy), pixels, new UIntPtr((ulong)n * 4));
                var marks = dirty;
                dirty = ignoredMarks;
                try
                {
                    ClearAll();
                    foreach (var a in frameArt) if (a.Pic != null) Lay(a.Pic, 0, 0, W, H, false);
                    foreach (var a in ledgeArt) if (a.Pic != null) Lay(a.Pic, 0, 0, W, H, false);
                    if (lightsOn) Lay(lightsPic, 0, 0, W, H, false);
                    DrawLedgeExtras();
                    DrawSantaAndSparks();
                    if (IsPrimary && cfg.Kite && c.Autumn) DrawKite(0);
                    if (IsPrimary && cfg.Snowman) DrawSnowman();
                    g.Flush(FlushIntention.Sync);
                    if (groundOn) Lay(groundPic, 0, 0, W, H, false);
                    foreach (var nn in nisser) if (nn.Magic <= 0) DrawNisse(nn);
                    DrawPlow();
                    DrawGifts();
                    DrawRain();
                    DrawSnow();
                    g.Flush(FlushIntention.Sync);
                }
                finally { dirty = marks; ignoredMarks.Clear(); }
                int bad = 0, x0 = W, y0 = H, x1 = -1, y1 = -1;
                for (int i = 0; i < n; i++)
                {
                    uint a = copy[i], b = buf[i];
                    if (a == b) continue;
                    // (the same drawing twice can differ by a step where two pictures overlap; more is a real difference)
                    int da = (int)(a >> 24) - (int)(b >> 24), dr = (int)((a >> 16) & 255) - (int)((b >> 16) & 255);
                    int dg = (int)((a >> 8) & 255) - (int)((b >> 8) & 255), db = (int)(a & 255) - (int)(b & 255);
                    if (Math.Abs(da) <= 2 && Math.Abs(dr) <= 2 && Math.Abs(dg) <= 2 && Math.Abs(db) <= 2) continue;
                    bad++;
                    int x = i % W, y = i / W;
                    if (x < x0) x0 = x; if (x > x1) x1 = x; if (y < y0) y0 = y; if (y > y1) y1 = y;
                }
                // JULE_CHECK_DUMP=DIR saves the place both ways, for the first bad frames (a: as shown, b: from nothing)
                string dump = Environment.GetEnvironmentVariable("JULE_CHECK_DUMP");
                if (bad > 0 && checkBad < 12 && !string.IsNullOrEmpty(dump))
                {
                    // three pictures side by side, enlarged and over grey: as shown, from nothing, and the pixels that differ
                    var box = Rectangle.Intersect(Rectangle.FromLTRB(x0 - 30, y0 - 30, x1 + 31, y1 + 31), new Rectangle(0, 0, W, H));
                    int k = box.Width > 300 ? 1 : box.Width > 120 ? 2 : 4;
                    using (var bmp = new Bitmap(box.Width * k * 3 + 8, box.Height * k, PixelFormat.Format32bppArgb))
                    {
                        for (int y = 0; y < box.Height * k; y++)
                            for (int x = 0; x < box.Width * k; x++)
                            {
                                int i = (box.Y + y / k) * W + box.X + x / k;
                                for (int which = 0; which < 3; which++)
                                {
                                    uint v = which == 0 ? copy[i] : buf[i];
                                    int a = (int)(v >> 24), r = (int)((v >> 16) & 255) + 90 * (255 - a) / 255, gg = (int)((v >> 8) & 255) + 90 * (255 - a) / 255, b = (int)(v & 255) + 90 * (255 - a) / 255;
                                    var col = Color.FromArgb(255, Math.Min(255, r), Math.Min(255, gg), Math.Min(255, b));
                                    if (which == 2) col = copy[i] == buf[i] ? Color.FromArgb(255, 30, 30, 30) : Color.Magenta;
                                    bmp.SetPixel(which * (box.Width * k + 4) + x, y, col);
                                }
                            }
                        bmp.Save(System.IO.Path.Combine(dump, "check-" + W + "-" + checkBad.ToString("00") + ".png"), ImageFormat.Png);
                    }
                }
                memcpy(pixels, new IntPtr(copy), new UIntPtr((ulong)n * 4));
                if (bad > 0)
                {
                    checkBad++;
                    if (checkBad <= 40 || checkBad % 50 == 0)
                        ErrorLog.Debug("CHECK " + W + "x" + H + ": " + bad + " pixels differ, x " + x0 + ".." + x1 + ", y " + y0 + ".." + y1
                            + " (ground at " + (int)groundY + ", pile from " + (groundOn ? groundPic.Y : -1) + ")");
                }
                else if (checkFrame % 700 == 0) ErrorLog.Debug("CHECK " + W + "x" + H + ": ok, " + checkBad + " bad frames so far");
            }
        }

        void DisposeKept()
        {
            if (lightsPic != null) { lightsPic.Dispose(); lightsPic = null; }
            if (lightsBase != null) { lightsBase.Dispose(); lightsBase = null; }
            if (bulbPics != null) { foreach (var p in bulbPics) if (p != null) p.Dispose(); bulbPics = null; }
            DisposeLightStyles();
            if (crystalPics != null) { foreach (var p in crystalPics) if (p != null) p.Dispose(); crystalPics = null; }
            if (groundPic != null) { groundPic.Dispose(); groundPic = null; }
            foreach (var a in ledgeArt) if (a.Pic != null) a.Pic.Dispose();
            ledgeArt.Clear();
            DisposeWindowLights();
            lightsOn = groundOn = false;
        }

        // Forgets where the frame stands (after a pause): everything kept is laid in again and the whole screen sent.
        void RepaintAll()
        {
            if (lightsOn) keptChanged.Add(lightsPic.Box);
            foreach (var a in ledgeArt) if (a.Pic != null) keptChanged.Add(a.Pic.Box);
            foreach (var a in frameArt) if (a.Pic != null) keptChanged.Add(a.Pic.Box);
            groundAll = true;
            fullPresent = true;
        }
    }
}
