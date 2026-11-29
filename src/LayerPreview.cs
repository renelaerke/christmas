using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;

namespace JuleHygge
{
    partial class Layer
    {
        // A small picture of a theme, for its card in the settings window: the theme's sky, what falls in it
        // (flakes, or the theme's own leaves, petals or confetti, the very pictures that fall on the screen) and
        // what lies at the bottom. `carnival` is the form carnival has (Controller.CarnivalRio or CarnivalRhein).
        internal static unsafe Bitmap ThemePreview(int theme, int carnival, int w, int h)
        {
            var bmp = new Bitmap(w, h, PixelFormat.Format32bppPArgb);
            var skin = Ui.Themes[Math.Max(0, Math.Min(Ui.Themes.Length - 1, theme))];
            var rnd = new Random(theme * 7919 + 11);
            float unit = h / 100f;
            // the top of the pile: two soft waves
            Func<float, float> ground = x => h - unit * (17 + 6 * (float)Math.Sin(x / w * 5.1 + theme) + 3 * (float)Math.Sin(x / w * 11.3 + 1));
            using (var g = Graphics.FromImage(bmp))
            {
                g.SmoothingMode = SmoothingMode.AntiAlias;
                using (var sky = new LinearGradientBrush(new Rectangle(0, 0, w, h + 1), Ui.Mix(skin.SideTop, Color.White, 0.16f), skin.SideBottom, 90f))
                    g.FillRectangle(sky, 0, 0, w, h);
                var pts = new PointF[w / 4 + 4];
                int n = 0;
                for (int x = 0; x <= w + 3 && n < pts.Length - 2; x += 4) pts[n++] = new PointF(x, ground(x));
                pts[n++] = new PointF(w, h); pts[n++] = new PointF(0, h);
                var hill = new PointF[n];
                Array.Copy(pts, hill, n);
                using (var b = new SolidBrush(skin.Pile)) g.FillPolygon(b, hill);
                if (theme == 0)
                {
                    // snow: soft flakes of every size, and a star or two
                    for (int i = 0; i < 26; i++)
                    {
                        float depth = (float)rnd.NextDouble(), r = unit * (1.2f + depth * depth * 4.2f);
                        float x = (float)rnd.NextDouble() * w, y = (float)rnd.NextDouble() * (h - unit * 22);
                        using (var b = new SolidBrush(Color.FromArgb((int)(120 + depth * 135), 255, 255, 255))) g.FillEllipse(b, x - r, y - r, 2 * r, 2 * r);
                    }
                    using (var pen = new Pen(Color.White, Math.Max(1f, unit * 1.3f)))
                        for (int i = 0; i < 2; i++)
                        {
                            float cx = w * (0.24f + 0.5f * i), cy = h * (0.3f + 0.22f * i), r = unit * 8;
                            for (int a = 0; a < 3; a++)
                            {
                                double t = a * Math.PI / 3 + 0.3 * i;
                                g.DrawLine(pen, cx - (float)Math.Cos(t) * r, cy - (float)Math.Sin(t) * r, cx + (float)Math.Cos(t) * r, cy + (float)Math.Sin(t) * r);
                            }
                        }
                }
            }
            if (theme == 0) return bmp;

            // (which pictures fall follows the theme that is on, see LeafSprite: set for this picture and put back)
            bool petals = Petals, confetti = Confetti;
            int form = CarnivalForm;
            Petals = theme == 2;
            Confetti = theme == 4 || theme == 5;
            CarnivalForm = theme == 5 ? carnival : 0;
            var data = bmp.LockBits(new Rectangle(0, 0, w, h), ImageLockMode.ReadWrite, PixelFormat.Format32bppPArgb);
            try
            {
                uint* buf = (uint*)data.Scan0.ToPointer();
                int kinds = theme == 4 ? ConfettiKinds : theme == 5 ? CarnivalKinds : LeafKinds;
                float size = unit * (Confetti ? 13 : 21);
                for (int i = 0; i < (Confetti ? 22 : 13); i++)
                    BlendLeaf(buf, w, h, LeafSprite(rnd.Next(kinds)), (float)rnd.NextDouble() * w, (float)rnd.NextDouble() * (h - unit * 26),
                        size * (0.7f + 0.6f * (float)rnd.NextDouble()), (float)rnd.NextDouble() * 6.28f, 255);
                // the pile is made of the same things, lying every way
                for (float x = -size / 2; x < w + size / 2; x += size * 0.42f)
                    for (int row = 0; row < 3; row++)
                        BlendLeaf(buf, w, h, LeafSprite(rnd.Next(kinds)), x + ((float)rnd.NextDouble() - 0.5f) * size * 0.4f,
                            ground(Math.Max(0, Math.Min(w, x))) + row * size * 0.36f + ((float)rnd.NextDouble() - 0.5f) * size * 0.2f,
                            size * (0.85f + 0.4f * (float)rnd.NextDouble()), (float)rnd.NextDouble() * 6.28f, 255);
            }
            finally
            {
                bmp.UnlockBits(data);
                Petals = petals; Confetti = confetti; CarnivalForm = form;
            }
            return bmp;
        }
    }
}
