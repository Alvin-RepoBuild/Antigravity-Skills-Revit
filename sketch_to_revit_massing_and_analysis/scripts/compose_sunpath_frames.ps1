param(
    [Parameter(Mandatory=$true)][string]$RawDir,
    [Parameter(Mandatory=$true)][string]$OutDir,
    [Parameter(Mandatory=$true)][string]$ContactSheetPath,
    [string]$Title = "3D SUN PATH STUDY",
    [string]$Subtitle = "Hourly Solar & Shadow Analysis",
    [string]$ModelLine1 = "",
    [string]$ModelLine2 = "",
    [string]$ModelLine3 = "",
    [string]$ModelLine4 = "",
    [string]$ShadowNote = "Projected on Level 1",
    [int]$Width = 1280,
    [int]$Height = 720,
    [switch]$NoHud
)

$ErrorActionPreference = 'Stop'

$csCode = @'
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Drawing.Text;
using System.IO;
using System.Runtime.InteropServices;
using System.Web.Script.Serialization;

public class SunPathFrameCompositor
{
    public static string Run(
        string rawDir, string outDir, string contactSheetPath,
        string title, string subtitle,
        string m1, string m2, string m3, string m4, string shadowNote,
        int W, int H, bool noHud)
    {
        Directory.CreateDirectory(outDir);
        string metaJson = File.ReadAllText(Path.Combine(rawDir, "frames_meta.json"));
        var ser = new JavaScriptSerializer();
        var frames = ser.Deserialize<List<Dictionary<string, object>>>(metaJson);
        if (frames == null || frames.Count == 0) throw new InvalidOperationException("No frames found in frames_meta.json");

        // Auto-compute locked union content bounding box across all raw frames (zero jitter!)
        int minX = int.MaxValue, minY = int.MaxValue, maxX = 0, maxY = 0;
        int rawW = 0, rawH = 0;
        foreach (var fm in frames)
        {
            string rp = fm["rawPng"].ToString();
            using (var bmp = new Bitmap(rp))
            {
                rawW = bmp.Width;
                rawH = bmp.Height;
                var bd = bmp.LockBits(new Rectangle(0, 0, rawW, rawH), ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
                byte[] bytes = new byte[rawW * rawH * 4];
                Marshal.Copy(bd.Scan0, bytes, 0, bytes.Length);
                bmp.UnlockBits(bd);

                for (int y = 0; y < rawH; y += 4)
                {
                    int row = y * rawW * 4;
                    for (int x = 0; x < rawW; x += 4)
                    {
                        int idx = row + x * 4;
                        if (bytes[idx] < 250 || bytes[idx + 1] < 250 || bytes[idx + 2] < 250)
                        {
                            if (x < minX) minX = x;
                            if (x > maxX) maxX = x;
                            if (y < minY) minY = y;
                            if (y > maxY) maxY = y;
                        }
                    }
                }
            }
        }

        int pad = 24;
        int cx0 = Math.Max(0, minX - pad);
        int cy0 = Math.Max(0, minY - pad);
        int cx1 = Math.Min(rawW, maxX + pad);
        int cy1 = Math.Min(rawH, maxY + pad);
        Rectangle srcCrop = new Rectangle(cx0, cy0, Math.Max(16, cx1 - cx0), Math.Max(16, cy1 - cy0));

        var outPaths = new List<string>();
        for (int i = 0; i < frames.Count; i++)
        {
            var fm = frames[i];
            int hour24 = Convert.ToInt32(fm["hour24"]);
            string label = fm["label"].ToString();
            double altDeg = Convert.ToDouble(fm["altDeg"]);
            double azDeg = Convert.ToDouble(fm["azDeg"]);
            double shArea = fm.ContainsKey("shadowAreaSqM") ? Convert.ToDouble(fm["shadowAreaSqM"]) : 0.0;
            string rawPng = fm["rawPng"].ToString();

            double compassAz = (azDeg % 360.0 + 360.0) % 360.0;
            string compassDir = GetCompassDir(compassAz);

            using (var rawBmp = new Bitmap(rawPng))
            using (var canvas = new Bitmap(W, H, PixelFormat.Format32bppArgb))
            using (var g = Graphics.FromImage(canvas))
            {
                g.SmoothingMode = SmoothingMode.AntiAlias;
                g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                g.PixelOffsetMode = PixelOffsetMode.HighQuality;
                g.TextRenderingHint = TextRenderingHint.ClearTypeGridFit;
                g.Clear(Color.White);

                if (noHud)
                {
                    double sc = Math.Min((W - 40.0) / srcCrop.Width, (H - 40.0) / srcCrop.Height);
                    int dw = (int)Math.Round(srcCrop.Width * sc);
                    int dh = (int)Math.Round(srcCrop.Height * sc);
                    g.DrawImage(rawBmp, new Rectangle((W - dw) / 2, (H - dh) / 2, dw, dh), srcCrop, GraphicsUnit.Pixel);
                }
                else
                {
                    // Viewport on left-center (leaving right telemetry card & top/bottom bars)
                    int vpX = 25, vpY = 58, vpW = W - 380, vpH = H - 136;
                    double sc = Math.Min((vpW - 10.0) / srcCrop.Width, (vpH - 2.0) / srcCrop.Height);
                    int dw = (int)Math.Round(srcCrop.Width * sc);
                    int dh = (int)Math.Round(srcCrop.Height * sc);
                    g.DrawImage(rawBmp, new Rectangle(vpX + (vpW - dw) / 2, vpY + (vpH - dh) / 2, dw, dh), srcCrop, GraphicsUnit.Pixel);

                    // Header bar
                    using (var hdrBr = new SolidBrush(Color.FromArgb(24, 34, 48)))
                        g.FillRectangle(hdrBr, 0, 0, W, 50);
                    using (var accentBr = new SolidBrush(Color.FromArgb(245, 158, 11)))
                        g.FillRectangle(accentBr, 0, 47, W, 3);

                    using (var fTitle = new Font("Segoe UI", 14.5f, FontStyle.Bold))
                    using (var fSub = new Font("Segoe UI", 10.5f, FontStyle.Regular))
                    using (var wBr = new SolidBrush(Color.White))
                    using (var sBr = new SolidBrush(Color.FromArgb(203, 213, 225)))
                    {
                        g.DrawString(title, fTitle, wBr, 24, 11);
                        var sz = g.MeasureString(subtitle, fSub);
                        g.DrawString(subtitle, fSub, sBr, W - sz.Width - 24, 15);
                    }

                    // Right telemetry card
                    Rectangle card = new Rectangle(W - 338, 74, 312, H - 172);
                    using (var cardPath = RoundedRect(card, 12))
                    using (var cardBg = new SolidBrush(Color.FromArgb(248, 250, 252)))
                    using (var cardPen = new Pen(Color.FromArgb(203, 213, 225), 1.5f))
                    {
                        g.FillPath(cardBg, cardPath);
                        g.DrawPath(cardPen, cardPath);
                    }

                    int cx = card.X + 24, cy = card.Y + 22;
                    Color sunCol = (altDeg < 25.0) ? Color.FromArgb(234, 88, 12) : Color.FromArgb(245, 158, 11);
                    using (var sunHalo = new SolidBrush(Color.FromArgb(55, sunCol)))
                        g.FillEllipse(sunHalo, cx - 2, cy + 4, 40, 40);
                    using (var sunBr = new SolidBrush(sunCol))
                        g.FillEllipse(sunBr, cx + 5, cy + 11, 26, 26);

                    using (var fLbl = new Font("Segoe UI", 8.5f, FontStyle.Bold))
                    using (var fTime = new Font("Segoe UI", 24f, FontStyle.Bold))
                    using (var fVal = new Font("Segoe UI", 14.5f, FontStyle.Bold))
                    using (var fSmall = new Font("Segoe UI", 9.5f, FontStyle.Regular))
                    using (var darkBr = new SolidBrush(Color.FromArgb(15, 23, 42)))
                    using (var mutedBr = new SolidBrush(Color.FromArgb(100, 116, 139)))
                    using (var divPen = new Pen(Color.FromArgb(226, 232, 240), 1f))
                    {
                        g.DrawString("LOCAL SOLAR TIME", fLbl, mutedBr, cx + 48, cy);
                        g.DrawString(label, fTime, darkBr, cx + 46, cy + 14);

                        int yCur = cy + 70;
                        g.DrawLine(divPen, cx, yCur, card.Right - 24, yCur);
                        yCur += 16;

                        g.DrawString("SOLAR ALTITUDE", fLbl, mutedBr, cx, yCur);
                        g.DrawString(altDeg.ToString("F1") + "°", fVal, darkBr, cx, yCur + 16);
                        string altNote = altDeg > 55 ? "High Solar Angle" : (altDeg > 25 ? "Mid Solar Angle" : (altDeg > 0 ? "Low Golden Angle" : "Below Horizon"));
                        g.DrawString(altNote, fSmall, mutedBr, cx + 82, yCur + 22);
                        int barY = yCur + 50, barW = 264;
                        using (var trackBr = new SolidBrush(Color.FromArgb(226, 232, 240)))
                        using (var fillBr = new SolidBrush(sunCol))
                        {
                            g.FillRectangle(trackBr, cx, barY, barW, 8);
                            int fillW = (int)Math.Round(barW * Math.Min(1.0, Math.Max(0.0, altDeg / 90.0)));
                            g.FillRectangle(fillBr, cx, barY, fillW, 8);
                        }
                        yCur += 74;

                        g.DrawLine(divPen, cx, yCur, card.Right - 24, yCur);
                        yCur += 16;

                        g.DrawString("SOLAR AZIMUTH (FROM NORTH)", fLbl, mutedBr, cx, yCur);
                        g.DrawString(compassAz.ToString("F1") + "°  (" + compassDir + ")", fVal, darkBr, cx, yCur + 16);
                        yCur += 56;

                        g.DrawLine(divPen, cx, yCur, card.Right - 24, yCur);
                        yCur += 16;

                        g.DrawString("GROUND SHADOW FOOTPRINT", fLbl, mutedBr, cx, yCur);
                        g.DrawString(shArea.ToString("N1") + " m²", fVal, darkBr, cx, yCur + 16);
                        g.DrawString(shadowNote, fSmall, mutedBr, cx, yCur + 44);
                        yCur += 74;

                        g.DrawLine(divPen, cx, yCur, card.Right - 24, yCur);
                        yCur += 16;

                        g.DrawString("PROJECT MODEL SUMMARY", fLbl, mutedBr, cx, yCur);
                        int sy = yCur + 20;
                        foreach (var line in new[] { m1, m2, m3, m4 })
                        {
                            if (!string.IsNullOrWhiteSpace(line))
                            {
                                g.DrawString(line, fSmall, darkBr, cx, sy);
                                sy += 20;
                            }
                        }
                        g.DrawString("Frame " + (i + 1) + " of " + frames.Count, fLbl, mutedBr, cx, sy + 6);
                    }

                    // Bottom timeline scrubber
                    int botY = H - 72;
                    using (var botBg = new SolidBrush(Color.FromArgb(241, 245, 249)))
                        g.FillRectangle(botBg, 0, botY, W, 72);
                    using (var topLine = new Pen(Color.FromArgb(203, 213, 225), 1f))
                        g.DrawLine(topLine, 0, botY, W, botY);

                    int tx0 = 56, tx1 = W - 56, ty = botY + 26;
                    using (var trPen = new Pen(Color.FromArgb(203, 213, 225), 4f))
                        g.DrawLine(trPen, tx0, ty, tx1, ty);

                    float denom = Math.Max(1, frames.Count - 1);
                    float progX = tx0 + (tx1 - tx0) * (float)i / denom;
                    using (var progPen = new Pen(Color.FromArgb(245, 158, 11), 4f))
                        g.DrawLine(progPen, tx0, ty, progX, ty);

                    using (var fTick = new Font("Segoe UI", 8.5f, FontStyle.Regular))
                    using (var fTickBold = new Font("Segoe UI", 9.0f, FontStyle.Bold))
                    using (var tickBr = new SolidBrush(Color.FromArgb(100, 116, 139)))
                    using (var activeBr = new SolidBrush(Color.FromArgb(15, 23, 42)))
                    using (var dotBr = new SolidBrush(Color.FromArgb(148, 163, 184)))
                    using (var activeDotBr = new SolidBrush(Color.FromArgb(245, 158, 11)))
                    {
                        for (int k = 0; k < frames.Count; k++)
                        {
                            float kx = tx0 + (tx1 - tx0) * (float)k / denom;
                            int h24 = Convert.ToInt32(frames[k]["hour24"]);
                            string shortLbl = h24 == 0 ? "12 AM" : (h24 == 12 ? "12 PM" : (h24 < 12 ? h24 + " AM" : (h24 - 12) + " PM"));
                            bool isCur = (k == i);

                            if (isCur)
                            {
                                using (var halo = new SolidBrush(Color.FromArgb(70, 245, 158, 11)))
                                    g.FillEllipse(halo, kx - 11, ty - 11, 22, 22);
                                g.FillEllipse(activeDotBr, kx - 6.5f, ty - 6.5f, 13, 13);
                                using (var whiteRing = new Pen(Color.White, 2f))
                                    g.DrawEllipse(whiteRing, kx - 6.5f, ty - 6.5f, 13, 13);
                            }
                            else
                            {
                                g.FillEllipse(k < i ? activeDotBr : dotBr, kx - 3.5f, ty - 3.5f, 7, 7);
                            }

                            var fUse = isCur ? fTickBold : fTick;
                            var sz = g.MeasureString(shortLbl, fUse);
                            g.DrawString(shortLbl, fUse, isCur ? activeBr : tickBr, kx - sz.Width / 2f, ty + 13);
                        }
                    }
                }

                string outPng = Path.Combine(outDir, "sun_path_" + hour24.ToString("D2") + "00.png");
                canvas.Save(outPng, ImageFormat.Png);
                outPaths.Add(outPng);
            }
        }

        // Build contact sheet for visual QA
        int cols = 4;
        int rows = (int)Math.Ceiling(outPaths.Count / (double)cols);
        int tw = 384, th = (int)Math.Round(384.0 * H / W);
        using (var sheet = new Bitmap(cols * tw, rows * th))
        using (var sg = Graphics.FromImage(sheet))
        {
            sg.InterpolationMode = InterpolationMode.HighQualityBicubic;
            sg.Clear(Color.FromArgb(30, 41, 59));
            for (int i = 0; i < outPaths.Count; i++)
            {
                int r = i / cols, c = i % cols;
                using (var fb = new Bitmap(outPaths[i]))
                    sg.DrawImage(fb, c * tw, r * th, tw, th);
                using (var pen = new Pen(Color.FromArgb(71, 85, 105), 2))
                    sg.DrawRectangle(pen, c * tw, r * th, tw, th);
            }
            sheet.Save(contactSheetPath, ImageFormat.Png);
        }

        return string.Format("Composited {0} frames ({1}x{2}) from crop [{3},{4} {5}x{6}] -> {7}",
            outPaths.Count, W, H, srcCrop.X, srcCrop.Y, srcCrop.Width, srcCrop.Height, outDir);
    }

    static GraphicsPath RoundedRect(Rectangle r, int rad)
    {
        var path = new GraphicsPath();
        int d = rad * 2;
        path.AddArc(r.X, r.Y, d, d, 180, 90);
        path.AddArc(r.Right - d, r.Y, d, d, 270, 90);
        path.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90);
        path.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
        path.CloseFigure();
        return path;
    }

    static string GetCompassDir(double deg)
    {
        string[] dirs = { "N", "NNE", "NE", "ENE", "E", "ESE", "SE", "SSE", "S", "SSW", "SW", "WSW", "W", "WNW", "NW", "NNW" };
        return dirs[(int)Math.Round(deg / 22.5) % 16];
    }
}
'@

Add-Type -TypeDefinition $csCode -ReferencedAssemblies @('System.Drawing', 'System.Web.Extensions')
$res = [SunPathFrameCompositor]::Run(
    $RawDir, $OutDir, $ContactSheetPath,
    $Title, $Subtitle,
    $ModelLine1, $ModelLine2, $ModelLine3, $ModelLine4, $ShadowNote,
    $Width, $Height, [bool]$NoHud
)
Write-Output $res
