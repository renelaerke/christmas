using System;
using System.Collections.Generic;
using System.Drawing;

namespace JuleHygge
{
    // An experiment (2026-11-30): cluster lights round the windows on the desktop, as Danish houses have them round
    // their windows in December. A thick band of tiny warm lights runs just outside each window's frame (the same
    // windows that carry snow: not maximized or fullscreen ones), hidden where a window in front covers it, and
    // gone while the window is moved. The lights burn steadily, so each side of a window is a kept picture
    // (FrameArt), drawn again only when the window or the windows in front of it change; Restore lays them in
    // under the window snow and the light string, like the snow on the windows.
    partial class Layer
    {
        sealed class FrameArt
        {
            public long Id;
            public int Side;        // 0 top, 1 bottom, 2 left, 3 right
            public Picture Pic;
            public int Place;       // where the window and the windows in front of it are
            public bool Seen;
        }
        readonly List<FrameArt> frameArt = new List<FrameArt>();
        Picture[] frameLightPics;   // a cluster light at its three steady brightnesses

        // How far outside the frame the band's middle runs, and how far a light may stray from it.
        float FrameOut { get { return 4.5f * S; } }
        float FrameJitter { get { return 3.4f * S; } }
        int FrameGlow { get { return (int)Math.Ceiling(7.5f * S) + 2; } }

        void RefreshWindowLights()
        {
            foreach (var a in frameArt) a.Seen = false;
            if (c.WindowLightsOn)
                foreach (var l in c.LedgeList)
                {
                    if (l.Moving) continue;
                    int place = unchecked((int)2166136261);
                    place = Mix(Mix(Mix(Mix(place, (int)l.Settled.Left), (int)l.Settled.Top), (int)l.Settled.Right), (int)l.Settled.Bottom);
                    foreach (var f in l.Front) place = Mix(Mix(Mix(Mix(place, (int)f.Left), (int)f.Top), (int)f.Right), (int)f.Bottom);
                    for (int side = 0; side < 4; side++)
                    {
                        Rectangle box;
                        if (!FrameSideBox(l.Settled, side, out box)) continue;
                        FrameArt art = null;
                        foreach (var a in frameArt) if (a.Id == l.Id && a.Side == side) { art = a; break; }
                        if (art == null) { art = new FrameArt { Id = l.Id, Side = side }; frameArt.Add(art); }
                        art.Seen = true;
                        if (art.Pic != null && art.Place == place && art.Pic.Box == box) continue;
                        if (art.Pic != null) keptChanged.Add(art.Pic.Box);
                        if (art.Pic == null || art.Pic.W != box.Width || art.Pic.H != box.Height)
                        {
                            if (art.Pic != null) art.Pic.Dispose();
                            art.Pic = new Picture(box.Width, box.Height);
                        }
                        art.Pic.X = box.X; art.Pic.Y = box.Y;
                        DrawFrameSide(l, side, art.Pic);
                        art.Place = place;
                        keptChanged.Add(art.Pic.Box);
                    }
                }
            for (int i = frameArt.Count - 1; i >= 0; i--)
            {
                var a = frameArt[i];
                if (a.Seen) continue;
                if (a.Pic != null) { keptChanged.Add(a.Pic.Box); a.Pic.Dispose(); }
                frameArt.RemoveAt(i);
            }
        }

        // The box (on this screen) that one side's band and its glow can reach. The top and bottom take the corners.
        bool FrameSideBox(RectangleF r, int side, out Rectangle box)
        {
            float o = FrameOut, reach = FrameJitter + FrameGlow + 1;
            float ox = ScreenBounds.X, oy = ScreenBounds.Y;
            RectangleF b;
            if (side == 0) b = RectangleF.FromLTRB(r.Left - o - reach, r.Top - o - reach, r.Right + o + reach, r.Top - o + reach);
            else if (side == 1) b = RectangleF.FromLTRB(r.Left - o - reach, r.Bottom + o - reach, r.Right + o + reach, r.Bottom + o + reach);
            else if (side == 2) b = RectangleF.FromLTRB(r.Left - o - reach, r.Top - o, r.Left - o + reach, r.Bottom + o);
            else b = RectangleF.FromLTRB(r.Right + o - reach, r.Top - o, r.Right + o + reach, r.Bottom + o);
            int left = Math.Max(0, (int)Math.Floor(b.Left - ox)), top = Math.Max(0, (int)Math.Floor(b.Top - oy));
            int right = Math.Min(W, (int)Math.Ceiling(b.Right - ox)), bottom = Math.Min(H, (int)Math.Ceiling(b.Bottom - oy));
            box = right > left && bottom > top ? Rectangle.FromLTRB(left, top, right, bottom) : Rectangle.Empty;
            return !box.IsEmpty;
        }

        // Lays the lights of one side into its picture: a light every ClusterStep along the frame, strayed a little
        // both ways (the same each time, from the window's id), and left out where a window in front covers it.
        unsafe void DrawFrameSide(Ledge l, int side, Picture pic)
        {
            Zero(pic.Pixels, (long)pic.W * pic.H * 4);
            int ax = FrameGlow;
            if (frameLightPics == null)
            {
                frameLightPics = new Picture[3];
                for (int v = 0; v < 3; v++)
                {
                    frameLightPics[v] = new Picture(2 * ax, 2 * ax);
                    using (var g2 = frameLightPics[v].Begin()) DrawLightPoint(g2, ax, ax, KindCluster, v, ClusterLevel(v), S);
                }
            }
            var r = l.Settled;
            float o = FrameOut, step = ClusterStep * S, jit = FrameJitter;
            float ox = ScreenBounds.X, oy = ScreenBounds.Y;
            bool across = side < 2;
            float from = across ? r.Left - o : r.Top - o + step, to = across ? r.Right + o : r.Bottom + o - step * 0.5f;
            float line = side == 0 ? r.Top - o : side == 1 ? r.Bottom + o : side == 2 ? r.Left - o : r.Right + o;
            // only the stretch that reaches this picture
            float picFrom = (across ? pic.X + ox : pic.Y + oy) - ax, picTo = (across ? pic.X + pic.W + ox : pic.Y + pic.H + oy) + ax;
            int i0 = Math.Max(0, (int)Math.Floor((picFrom - from) / step) - 1);
            long seed = l.Id * 4 + side;
            for (int i = i0; ; i++)
            {
                float t = from + i * step;
                if (t > to || t > picTo + step) break;
                float along = t + (Hash01(seed, i * 3) - 0.5f) * 0.8f * step;
                float off = (Hash01(seed, i * 3 + 1) - 0.5f) * 2 * jit;
                float gx = across ? along : line + off, gy = across ? line + off : along;
                bool hidden = false;
                foreach (var f in l.Front) if (f.Left - 1 <= gx && gx <= f.Right + 1 && f.Top - 1 <= gy && gy <= f.Bottom + 1) { hidden = true; break; }
                if (hidden) continue;
                int v = (int)(Hash01(seed, i * 3 + 2) * 3);
                LayOnto(pic, frameLightPics[Math.Min(2, v)], (int)Math.Round(gx - ox) - pic.X - ax, (int)Math.Round(gy - oy) - pic.Y - ax);
            }
        }

        void DisposeWindowLights()
        {
            foreach (var a in frameArt) if (a.Pic != null) a.Pic.Dispose();
            frameArt.Clear();
            if (frameLightPics != null) { foreach (var p in frameLightPics) p.Dispose(); frameLightPics = null; }
        }
    }
}
