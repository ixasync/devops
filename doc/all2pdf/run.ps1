<#
.SYNOPSIS
    Merge all images and text files in a target or current directory into a single PDF file with source file paths.
.EXAMPLE
    .\Merge-ToPdf.ps1
    .\Merge-ToPdf.ps1 -TargetDir "D:\MyDocs" -OutputPdf "D:\Result.pdf"
#>

param (
    [string]$TargetDir = ".",                  # Defaults to current directory
    [string]$OutputPdf = "Merged_Output.pdf"   # Defaults to Merged_Output.pdf
)

# Load Windows native drawing assembly
Add-Type -AssemblyName System.Drawing

# Inject lightweight native PDF builder (Pure C#, no external libraries or Office required)
$csharpCode = @"
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Imaging;
using System.IO;
using System.Text;

public class SimplePdfBuilder {
    private List<byte[]> pageImagesJpeg = new List<byte[]>();
    private List<Size> pageSizes = new List<Size>();

    // Add an image page with a top header bar showing the source file path
    public void AddImage(Image img, string sourcePath) {
        int headerHeight = Math.Max(40, (int)(img.Height * 0.04));
        int fontSize = Math.Max(12, (int)(headerHeight * 0.45));
        int totalHeight = img.Height + headerHeight;

        using (Bitmap canvas = new Bitmap(img.Width, totalHeight))
        using (Graphics g = Graphics.FromImage(canvas)) {
            g.Clear(Color.White);
            g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.AntiAlias;

            // Draw light gray header bar and source path text
            using (Brush bgBrush = new SolidBrush(Color.FromArgb(242, 242, 242)))
            using (Font headerFont = new Font("Microsoft YaHei", fontSize, FontStyle.Regular))
            using (Pen borderPen = new Pen(Color.LightGray, 1)) {
                g.FillRectangle(bgBrush, 0, 0, img.Width, headerHeight);
                g.DrawLine(borderPen, 0, headerHeight - 1, img.Width, headerHeight - 1);

                StringFormat sf = new StringFormat();
                sf.LineAlignment = StringAlignment.Center;
                sf.Trimming = StringTrimming.EllipsisPath;
                sf.FormatFlags = StringFormatFlags.NoWrap;

                RectangleF textRect = new RectangleF(10, 0, img.Width - 20, headerHeight);
                g.DrawString("Source: " + sourcePath, headerFont, Brushes.DimGray, textRect, sf);
            }

            // Draw original image below the header bar
            g.DrawImage(img, 0, headerHeight, img.Width, img.Height);

            SaveBitmapToPdf(canvas);
        }
    }

    // Add text pages (auto-pagination, includes source file path on every page)
    public void AddText(string sourcePath, string content) {
        int width = 1240;  // A4 ratio at 150 DPI
        int height = 1754;
        int margin = 80;
        Font headerFont = new Font("Microsoft YaHei", 9, FontStyle.Regular);
        Font bodyFont = new Font("Microsoft YaHei", 11, FontStyle.Regular);
        
        string fullText = new string('-', 55) + "\r\n" + content;
        string[] lines = fullText.Replace("\r\n", "\n").Split('\n');

        Bitmap bmp = new Bitmap(width, height);
        Graphics g = Graphics.FromImage(bmp);
        g.Clear(Color.White);
        g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.AntiAlias;

        DrawTextHeader(g, sourcePath, width, margin, headerFont);

        float y = margin + 35;
        float lineHeight = bodyFont.GetHeight(g) * 1.4f;
        RectangleF layoutRect = new RectangleF(margin, y, width - margin * 2, height - margin - y);

        StringBuilder pageBuffer = new StringBuilder();
        foreach (string line in lines) {
            string remaining = line;
            do {
                int take = Math.Min(remaining.Length, 48);
                string sub = remaining.Substring(0, take);
                remaining = remaining.Substring(take);

                if (y + lineHeight > height - margin) {
                    // Render current page and save
                    g.DrawString(pageBuffer.ToString(), bodyFont, Brushes.Black, layoutRect);
                    SaveBitmapToPdf(bmp);
                    g.Dispose();
                    bmp.Dispose();

                    // Start a new page with the source path header
                    bmp = new Bitmap(width, height);
                    g = Graphics.FromImage(bmp);
                    g.Clear(Color.White);
                    g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.AntiAlias;
                    DrawTextHeader(g, sourcePath, width, margin, headerFont);

                    y = margin + 35;
                    pageBuffer.Clear();
                }
                pageBuffer.AppendLine(sub);
                y += lineHeight;
            } while (remaining.Length > 0);
        }

        if (pageBuffer.Length > 0) {
            g.DrawString(pageBuffer.ToString(), bodyFont, Brushes.Black, layoutRect);
            SaveBitmapToPdf(bmp);
        }
        g.Dispose();
        bmp.Dispose();
        headerFont.Dispose();
        bodyFont.Dispose();
    }


     private void DrawTextHeader(Graphics g, string sourcePath, int pageWidth, int margin, Font font) {
        StringFormat sf = new StringFormat();
        sf.Trimming = StringTrimming.EllipsisPath;
        sf.FormatFlags = StringFormatFlags.NoWrap;
        RectangleF headerRect = new RectangleF(margin, margin - 25, pageWidth - margin * 2, 30);
        g.DrawString("Source: " + sourcePath, font, Brushes.DimGray, headerRect, sf);
    }

    private void SaveBitmapToPdf(Bitmap bmp) {
        using (MemoryStream ms = new MemoryStream()) {
            ImageCodecInfo jpgEncoder = GetEncoder(ImageFormat.Jpeg);
            EncoderParameters myEncoderParameters = new EncoderParameters(1);
            myEncoderParameters.Param[0] = new EncoderParameter(System.Drawing.Imaging.Encoder.Quality, 90L);
            bmp.Save(ms, jpgEncoder, myEncoderParameters);
            
            pageImagesJpeg.Add(ms.ToArray());
            pageSizes.Add(new Size(bmp.Width, bmp.Height));
        }
    }

    public void Save(string filePath) {
        using (FileStream fs = new FileStream(filePath, FileMode.Create)) {
            List<long> offsets = new List<long>();
            WriteAscii(fs, "%PDF-1.4\n");

            int pageCount = pageImagesJpeg.Count;
            offsets.Add(fs.Position);
            WriteAscii(fs, "1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n");

            offsets.Add(fs.Position);
            StringBuilder kids = new StringBuilder();
            for (int i = 0; i < pageCount; i++) {
                kids.Append((3 + i * 3) + " 0 R ");
            }
            WriteAscii(fs, string.Format("2 0 obj\n<< /Type /Pages /Kids [{0}] /Count {1} >>\nendobj\n", kids.ToString(), pageCount));

            for (int i = 0; i < pageCount; i++) {
                int pageObj = 3 + i * 3;
                int contentObj = pageObj + 1;
                int imgObj = pageObj + 2;
                int w = pageSizes[i].Width;
                int h = pageSizes[i].Height;
                byte[] imgBytes = pageImagesJpeg[i];

                offsets.Add(fs.Position);
                WriteAscii(fs, string.Format("{0} 0 obj\n<< /Type /Page /Parent 2 0 R /Resources << /XObject << /Im{1} {2} 0 R >> >> /MediaBox [0 0 {3} {4}] /Contents {5} 0 R >>\nendobj\n",
                    pageObj, i, imgObj, w, h, contentObj));

                string streamCmd = string.Format("q\n{0} 0 0 {1} 0 0 cm\n/Im{2} Do\nQ\n", w, h, i);
                offsets.Add(fs.Position);
                WriteAscii(fs, string.Format("{0} 0 obj\n<< /Length {1} >>\nstream\n{2}endstream\nendobj\n",
                    contentObj, streamCmd.Length, streamCmd));

                offsets.Add(fs.Position);
                WriteAscii(fs, string.Format("{0} 0 obj\n<< /Type /XObject /Subtype /Image /Width {1} /Height {2} /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode /Length {3} >>\nstream\n",
                    imgObj, w, h, imgBytes.Length));
                fs.Write(imgBytes, 0, imgBytes.Length);
                WriteAscii(fs, "\nendstream\nendobj\n");
            }

            long xrefPos = fs.Position;
            WriteAscii(fs, string.Format("xref\n0 {0}\n0000000000 65535 f \n", offsets.Count + 1));
            foreach (long off in offsets) {
                WriteAscii(fs, string.Format("{0:D10} 00000 n \n", off));
            }

            WriteAscii(fs, string.Format("trailer\n<< /Size {0} /Root 1 0 R >>\nstartxref\n{1}\n%%EOF", offsets.Count + 1, xrefPos));
        }
    }

    private void WriteAscii(Stream s, string text) {
        byte[] bytes = Encoding.ASCII.GetBytes(text);
        s.Write(bytes, 0, bytes.Length);
    }

    private ImageCodecInfo GetEncoder(ImageFormat format) {
        foreach (ImageCodecInfo codec in ImageCodecInfo.GetImageDecoders()) {
            if (codec.FormatID == format.Guid) return codec;
        }
        return null;
    }
}
"@

Add-Type -TypeDefinition $csharpCode -ReferencedAssemblies System.Drawing

# Resolve paths
$resolvedDir = (Resolve-Path $TargetDir).Path
if (-not [System.IO.Path]::IsPathRooted($OutputPdf)) {
    $OutputPdf = Join-Path $resolvedDir $OutputPdf
}

# Supported file extensions
$imgExts = @(".jpg", ".jpeg", ".png", ".bmp", ".gif", ".tif", ".tiff")
$txtExts = @(".txt", ".md", ".log", ".csv", ".json", ".xml", ".ini", ".ps1", ".py", ".cs", ".js", ".html")

# Get and sort matching files by name (exclude output file itself)
$files = Get-ChildItem -Path $resolvedDir -File | Where-Object {
    ($_.FullName -ne $OutputPdf) -and ($imgExts -contains $_.Extension.ToLower() -or $txtExts -contains $_.Extension.ToLower())
} | Sort-Object Name

if ($files.Count -eq 0) {
    Write-Warning "No supported image or text files found in [$resolvedDir]."
    exit
}

$pdf = New-Object SimplePdfBuilder
Write-Host "Processing directory: $resolvedDir" -ForegroundColor Cyan

foreach ($file in $files) {
    $ext = $file.Extension.ToLower()
    Write-Host "Merging: $($file.FullName) ..." -ForegroundColor Gray

    if ($imgExts -contains $ext) {
        try {
            $img = [System.Drawing.Image]::FromFile($file.FullName)
            $pdf.AddImage($img, $file.FullName)
            $img.Dispose()
        } catch {
            Write-Warning "Skipped corrupted or unsupported image: $($file.FullName)"
        }
    }
    elseif ($txtExts -contains $ext) {
        try {
            $content = Get-Content -Path $file.FullName -Raw -Encoding UTF8
            if ($null -eq $content) { $content = "" }
            $pdf.AddText($file.FullName, $content)
        } catch {
            Write-Warning "Failed to read text file: $($file.FullName)"
        }
    }
}

$pdf.Save($OutputPdf)
Write-Host "`nDone! Saved PDF to: $OutputPdf" -ForegroundColor Green
