using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;

namespace JuleHygge
{
    // A gift Santa has dropped (Christmas theme only): it sails down under a small parachute, lies on the snow,
    // and is picked up by a nisse, pushed along by the plow, or fades away after a while. X and Y are in the
    // screens' own (global) pixels, as Santa's place is.
    class GiftDrop
    {
        public const int Falling = 0, Lying = 1, Pushed = 2, Gone = 3;
        public float X, Y, VX, VY, Age, Rest;   // Rest: seconds it has been lying
        public int State, Colour;
        public Layer On;        // the screen it falls over and lands on
        public Nisse Wanted;    // the nisse on its way to fetch it
        // How long a gift may lie before it is gone (it fades over the last two seconds), and how many may lie on a screen.
        public const float Patience = 120, FadeTime = 2;
        public const int MostLying = 5;
        public float Alpha { get { return State == Lying ? Math.Max(0, Math.Min(1, (Patience - Rest) / FadeTime)) : 1; } }
    }

    partial class Controller
    {
        public readonly List<GiftDrop> Gifts = new List<GiftDrop>();
        // Where along his path Santa lets a gift go on this trip (global x), one to three places.
        readonly List<float> giftPlaces = new List<float>();

        // Called when Santa sets out: he will drop one to three gifts, somewhere over the screens.
        void PlanGifts()
        {
            giftPlaces.Clear();
            if (!Christmas) return;
            int n = 1 + Rnd.Next(3);
            for (int i = 0; i < n; i++) giftPlaces.Add(santaMinX + (0.12f + 0.76f * R()) * (santaMaxX - santaMinX));
        }

        // While Santa flies: a gift is let go where he passes one of the places, from the sack at the back of the sleigh.
        void DropGifts()
        {
            for (int i = giftPlaces.Count - 1; i >= 0; i--)
            {
                if ((SantaX - giftPlaces[i]) * SantaDir < 0) continue;
                giftPlaces.RemoveAt(i);
                float x = SantaX - SantaDir * 74 * SantaScale * 1.1f, y = SantaY - 40 * SantaScale;
                Layer over = null;
                foreach (var l in layers) if (x >= l.ScreenBounds.Left && x < l.ScreenBounds.Right && y < l.ScreenBounds.Bottom) { over = l; break; }
                if (over == null) continue;   // (between two screens: nobody would see it)
                var gift = new GiftDrop { X = x, Y = y, VX = SantaDir * SantaSpeed * 0.35f, VY = 20 * over.S, On = over, Colour = Rnd.Next(Layer.GiftColours) };
                Gifts.Add(gift);
                ErrorLog.Debug("santa dropped a gift at x=" + (int)x);
            }
        }

        // JULE_GIFTS=N (for testing): N gifts sail down over the primary screen right after start, without Santa.
        void TestGifts()
        {
            int n;
            if (!int.TryParse(Environment.GetEnvironmentVariable("JULE_GIFTS"), out n) || n <= 0 || !Christmas) return;
            Layer primary = null;
            foreach (var l in layers) if (l.IsPrimary) primary = l;
            if (primary == null) return;
            var b = primary.ScreenBounds;
            for (int i = 0; i < n; i++)
                Gifts.Add(new GiftDrop { X = b.Left + b.Width * (i + 1f) / (n + 1), Y = b.Top + b.Height * 0.72f, VY = 20 * primary.S, On = primary, Colour = i });
        }

        void UpdateGifts(float dt)
        {
            if (SantaActive && Christmas) DropGifts();
            for (int i = Gifts.Count - 1; i >= 0; i--)
            {
                var gift = Gifts[i];
                var on = gift.On;
                if (gift.State == GiftDrop.Gone || on == null || !layers.Contains(on) || !Christmas) { Release(gift); Gifts.RemoveAt(i); continue; }
                float s = on.S;
                gift.Age += dt;
                if (gift.State == GiftDrop.Falling)
                {
                    // under the parachute: the push Santa gave it dies away, the wind takes it a little, and it sways
                    gift.VX += (Wind * s * 0.12f - gift.VX) * Math.Min(1, dt * 1.6f);
                    gift.VY += (58 * s - gift.VY) * Math.Min(1, dt * 2.5f);
                    gift.X += (gift.VX + (float)Math.Cos(gift.Age * 2.3) * 14 * s) * dt;
                    gift.Y += gift.VY * dt;
                    var b = on.ScreenBounds;
                    gift.X = Math.Max(b.Left + 24 * s, Math.Min(b.Right - 24 * s, gift.X));
                    if (gift.Y >= b.Top + on.GroundTop(gift.X - b.Left))
                    {
                        gift.State = GiftDrop.Lying;
                        gift.Rest = 0;
                        // never more than a handful lying about on a screen: the oldest makes room
                        // (those already fading away are not counted, and not asked again)
                        int lying = 0; GiftDrop oldest = null;
                        foreach (var other in Gifts)
                            if (other.On == on && other.State == GiftDrop.Lying && other.Rest < GiftDrop.Patience - GiftDrop.FadeTime)
                            {
                                lying++;
                                if (other != gift && (oldest == null || other.Rest > oldest.Rest)) oldest = other;
                            }
                        if (lying > GiftDrop.MostLying && oldest != null) oldest.Rest = GiftDrop.Patience - GiftDrop.FadeTime;
                        ErrorLog.Debug("gift landed at x=" + (int)gift.X + " (" + lying + " lying on that screen)");
                    }
                }
                else if (gift.State == GiftDrop.Lying)
                {
                    gift.Rest += dt;
                    if (gift.Rest >= GiftDrop.Patience) { Release(gift); Gifts.RemoveAt(i); }
                }
            }
        }

        static void Release(GiftDrop gift)
        {
            if (gift.Wanted != null && gift.Wanted.Fetch == gift) gift.Wanted.Fetch = null;
            gift.Wanted = null;
        }
    }

    partial class Layer
    {
        public static int GiftColours { get { return Gifts.Length; } }

        // Where something lands on this screen: the top of the pile (or the ground) at x, in this screen's pixels.
        public float GroundTop(float x) { return groundY - HeapAt(Math.Max(0, Math.Min(W - 1, x))); }

        float GiftScale { get { return S * 1.25f; } }

        // A lying gift goes to the nearest nisse that is free to fetch it and has no gift already. The children's
        // place is left alone: a gift there is not fetched, and no nisse goes through it for one on the other side.
        void SendForGifts()
        {
            if (c.Gifts.Count == 0) return;
            float zl, zr;
            bool zone = PlayZone(out zl, out zr);
            foreach (var gift in c.Gifts)
            {
                if (gift.On != this) continue;
                if (gift.Wanted != null && (gift.Wanted.Fetch != gift || !nisser.Contains(gift.Wanted))) gift.Wanted = null;
                if (gift.State != GiftDrop.Lying || gift.Wanted != null || !NisserOn || !c.Christmas) continue;
                float gx = gift.X - ScreenBounds.X;
                if (zone && gx > zl - 12 * S && gx < zr + 12 * S) continue;
                Nisse best = null;
                int carrying = 0, busy = 0, beyond = 0;
                foreach (var n in nisser)
                {
                    if (n.CarriesGift) { carrying++; continue; }
                    if (n.Fetch != null || n.State == 2 || n.Magic > 0 || n.MeetTimer > 0 || n.Entering || n.Leaving || n.Crossing) { busy++; continue; }
                    if (zone && (n.X < zl) != (gx < zl)) { beyond++; continue; }
                    if (best == null || Math.Abs(n.X - gx) < Math.Abs(best.X - gx)) best = n;
                }
                if (best == null)
                {
                    if ((int)(c.Time / 5) != (int)((c.Time - 0.06) / 5))
                        ErrorLog.Debug("gift at x=" + (int)gx + " waits: of " + nisser.Count + " nisser " + carrying + " carry one already, " + busy + " are busy, " + beyond + " are beyond the children");
                    continue;
                }
                best.Fetch = gift;
                gift.Wanted = best;
            }
        }

        // A nisse on its way to a gift: it walks straight there, a little faster than it strolls, and picks it up.
        // False when it has given the gift up (it is gone, the plow took it, or the nisse is leaving the screen).
        bool FetchGift(Nisse n, float dt)
        {
            var gift = n.Fetch;
            if (gift.State != GiftDrop.Lying || gift.On != this || n.Leaving || n.Crossing || n.Entering || n.CarriesGift || !c.Gifts.Contains(gift))
            {
                if (gift.Wanted == n) gift.Wanted = null;
                n.Fetch = null;
                return false;
            }
            float gx = gift.X - ScreenBounds.X;
            n.T += dt;
            if (n.T > 200 * (float)Math.PI) n.T -= 200 * (float)Math.PI;
            if (Math.Abs(gx - n.X) > 10 * S)
            {
                n.State = 0;
                n.Dir = gx > n.X ? 1 : -1;
                n.X += n.Dir * n.Speed * 1.3f * dt;
                n.WalkPhase += dt * n.Speed * 1.3f / (4.5f * S);
                return true;
            }
            n.CarriesGift = true;
            n.Gift = Gifts[gift.Colour % Gifts.Length];
            gift.State = GiftDrop.Gone;
            gift.Wanted = null;
            n.Fetch = null;
            n.State = 1;            // it stands a moment with it before it walks on
            n.StateTimer = 1.2f;
            ErrorLog.Debug("nisse picked up a gift at x=" + (int)n.X);
            return true;
        }

        // The plow does not drive through a gift that lies in its way: the gift is taken along before the blade
        // until the plow has left this screen.
        void PlowGifts(float sc)
        {
            if (c.Gifts.Count == 0) return;
            bool here = plowActive && PlowOnScreen;
            float blade = plowX + plowDir * 72 * sc;
            int pushed = 0;
            foreach (var gift in c.Gifts)
            {
                if (gift.On != this) continue;
                float gx = gift.X - ScreenBounds.X;
                if (gift.State == GiftDrop.Lying && here && (blade - gx) * plowDir >= 0 && (blade - gx) * plowDir < 46 * sc)
                {
                    gift.State = GiftDrop.Pushed;
                    if (gift.Wanted != null) { if (gift.Wanted.Fetch == gift) gift.Wanted.Fetch = null; gift.Wanted = null; }
                    ErrorLog.Debug("the plow takes a gift along from x=" + (int)gx);
                }
                if (gift.State != GiftDrop.Pushed) continue;
                if (!here) { gift.State = GiftDrop.Gone; continue; }
                gift.X = ScreenBounds.X + blade + plowDir * (12 + pushed * 11) * sc;
                pushed++;
            }
        }

        // ---------------------------------------------------------------- drawing
        Picture[] giftPics;

        // A gift's picture: the box with its ribbon and bow, as the ones the nisser carry, a little larger.
        Picture GiftPic(int colour)
        {
            if (giftPics == null) giftPics = new Picture[Gifts.Length];
            colour = ((colour % Gifts.Length) + Gifts.Length) % Gifts.Length;
            if (giftPics[colour] != null) return giftPics[colour];
            float s = GiftScale;
            var pic = giftPics[colour] = new Picture((int)Math.Ceiling(15 * s) + 2, (int)Math.Ceiling(15 * s) + 2);
            using (var pg = pic.Begin())
            using (var box = new SolidBrush(Gifts[colour]))
            using (var shade = new SolidBrush(Color.FromArgb(46, 0, 0, 0)))
            using (var rib = new Pen(Gold, 1.7f * s))
            {
                float x = 2 * s, y = 4.5f * s, w = 11 * s, h = 10 * s;
                pg.FillRectangle(box, x, y, w, h);
                pg.FillRectangle(shade, x, y + h * 0.72f, w, h * 0.28f);
                pg.DrawLine(rib, x + w / 2, y, x + w / 2, y + h);
                pg.DrawLine(rib, x, y + h / 2, x + w, y + h / 2);
                pg.DrawEllipse(rib, x + w / 2 - 3.3f * s, y - 3.2f * s, 3.2f * s, 3.2f * s);
                pg.DrawEllipse(rib, x + w / 2 + 0.1f * s, y - 3.2f * s, 3.2f * s, 3.2f * s);
            }
            return pic;
        }

        // Lays a picture over the frame at x, y, as strong as `alpha` (0 to 255) says.
        unsafe void BlendPicture(Picture pic, int x, int y, int alpha)
        {
            int l = Math.Max(0, x), t = Math.Max(0, y), r = Math.Min(W, x + pic.W), b = Math.Min(H, y + pic.H);
            if (l >= r || t >= b || alpha <= 0) return;
            uint a = (uint)Math.Min(255, alpha);
            uint* buf = (uint*)pixels.ToPointer();
            uint* src = (uint*)pic.Pixels.ToPointer();
            for (int yy = t; yy < b; yy++)
            {
                uint* row = buf + (long)yy * W;
                uint* s = src + (long)(yy - y) * pic.W - x;
                for (int xx = l; xx < r; xx++)
                {
                    uint sv = s[xx];
                    if (sv == 0) continue;
                    if (a != 255)
                    {
                        uint srb = (sv & 0x00FF00FF) * a + 0x00800080; srb = ((srb + ((srb >> 8) & 0x00FF00FF)) >> 8) & 0x00FF00FF;
                        uint sag = ((sv >> 8) & 0x00FF00FF) * a + 0x00800080; sag = (sag + ((sag >> 8) & 0x00FF00FF)) & 0xFF00FF00;
                        sv = srb | sag;
                        if (sv == 0) continue;
                    }
                    uint d = row[xx], sa = sv >> 24;
                    if (d == 0 || sa == 255) { row[xx] = sv; continue; }
                    uint inv = 255 - sa;
                    uint rb = (d & 0x00FF00FF) * inv + 0x00800080; rb = ((rb + ((rb >> 8) & 0x00FF00FF)) >> 8) & 0x00FF00FF;
                    uint ag = ((d >> 8) & 0x00FF00FF) * inv + 0x00800080; ag = (ag + ((ag >> 8) & 0x00FF00FF)) & 0xFF00FF00;
                    row[xx] = sv + (rb | ag);
                }
            }
        }

        // The gifts over and on this screen: the ones sailing down under their parachutes, the ones lying on the
        // snow (fading when their time is up) and the ones the plow pushes before it.
        void DrawGifts()
        {
            if (c.Gifts.Count == 0) return;
            float s = GiftScale;
            foreach (var gift in c.Gifts)
            {
                if (gift.On != this || gift.State == GiftDrop.Gone) continue;
                var pic = GiftPic(gift.Colour);
                float x = gift.X - ScreenBounds.X, y = gift.Y - ScreenBounds.Y;
                if (gift.State != GiftDrop.Falling)
                {
                    // on the snow, sunk a little into it (before the plow: on the snow it pushes)
                    y = GroundTop(x) + 1.5f * S - (gift.State == GiftDrop.Pushed ? PlowPileHeight * S * PlowScale * 0.5f : 0);
                    g.Flush(FlushIntention.Sync);
                    int px = (int)Math.Round(x - pic.W / 2f), py = (int)Math.Round(y - pic.H);
                    Mark(px, py, pic.W, pic.H);
                    BlendPicture(pic, px, py, (int)(255 * gift.Alpha));
                    continue;
                }
                // sailing down: the canopy over it, swinging a little with the sway, and its lines to the box
                float swing = (float)Math.Sin(gift.Age * 2.3) * 0.16f;
                float boxTop = y - 15 * s, cx = x + swing * 26 * s, cy = boxTop - 21 * s, half = 15 * s;
                Mark(Math.Min(x, cx) - half - 2, cy - 11 * s, 2 * half + Math.Abs(cx - x) + 4, y - cy + 12 * s);
                using (var line = new Pen(Color.FromArgb(200, 235, 235, 240), Math.Max(1f, 0.7f * s)))
                {
                    g.DrawLine(line, cx - half * 0.9f, cy, x - 4 * s, boxTop + 4 * s);
                    g.DrawLine(line, cx, cy, x, boxTop + 3 * s);
                    g.DrawLine(line, cx + half * 0.9f, cy, x + 4 * s, boxTop + 4 * s);
                }
                using (var canopy = new GraphicsPath())
                {
                    canopy.AddArc(cx - half, cy - 10 * s, 2 * half, 20 * s, 180, 180);
                    canopy.CloseFigure();
                    using (var white = new SolidBrush(Color.FromArgb(245, 250, 250, 252))) g.FillPath(white, canopy);
                    var clip = g.Save();
                    g.SetClip(canopy, CombineMode.Intersect);
                    using (var red = new SolidBrush(Color.FromArgb(240, SantaRed)))
                        for (int k = -2; k <= 2; k += 2) g.FillRectangle(red, cx + (k - 0.5f) * half * 0.4f, cy - 10 * s, half * 0.4f, 10 * s);
                    g.Restore(clip);
                }
                g.Flush(FlushIntention.Sync);
                BlendPicture(pic, (int)Math.Round(x - pic.W / 2f), (int)Math.Round(y - pic.H), 255);
            }
        }

        void DisposeGifts()
        {
            if (giftPics != null) { foreach (var p in giftPics) if (p != null) p.Dispose(); giftPics = null; }
        }
    }
}
