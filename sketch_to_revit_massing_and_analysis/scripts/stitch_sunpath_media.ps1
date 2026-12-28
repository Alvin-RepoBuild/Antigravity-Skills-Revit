param(
    [Parameter(Mandatory=$true)][string]$FramesDir,
    [string]$OutputName = "sun_path_study",
    [string]$FramePattern = "sun_path_*.png",
    [int]$GifDelayCs = 65,
    [int]$GifLastDelayCs = 130,
    [int]$Fps = 30,
    [int]$HoldFrames = 18,
    [int]$BlendFrames = 6,
    [int]$LastHoldFrames = 42,
    [uint32]$Bitrate = 4500000
)

$ErrorActionPreference = 'Stop'

$csCode = @'
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Imaging;
using System.IO;
using System.Runtime.InteropServices;
using System.Windows.Media.Imaging;

public class SunPathMediaStitcher
{
    public static void BuildGif(string[] pngPaths, string gifOutPath, int delayCentisec, int lastDelayCentisec)
    {
        var enc = new GifBitmapEncoder();
        foreach (var p in pngPaths)
        {
            using (var fs = File.OpenRead(p))
            {
                var dec = BitmapDecoder.Create(fs, BitmapCreateOptions.PreservePixelFormat, BitmapCacheOption.OnLoad);
                enc.Frames.Add(BitmapFrame.Create(dec.Frames[0]));
            }
        }
        byte[] raw;
        using (var ms = new MemoryStream())
        {
            enc.Save(ms);
            raw = ms.ToArray();
        }

        using (var outMs = new MemoryStream())
        {
            outMs.Write(new byte[] { 0x47, 0x49, 0x46, 0x38, 0x39, 0x61 }, 0, 6);
            int pos = 6;

            byte packed = raw[pos + 4];
            outMs.Write(raw, pos, 7);
            pos += 7;

            if ((packed & 0x80) != 0)
            {
                int gctSize = 3 * (1 << ((packed & 0x07) + 1));
                outMs.Write(raw, pos, gctSize);
                pos += gctSize;
            }

            // NETSCAPE2.0 infinite loop application extension
            byte[] netscape = new byte[] {
                0x21, 0xFF, 0x0B,
                0x4E, 0x45, 0x54, 0x53, 0x43, 0x41, 0x50, 0x45, 0x32, 0x2E, 0x30,
                0x03, 0x01, 0x00, 0x00, 0x00
            };
            outMs.Write(netscape, 0, netscape.Length);

            int frameIdx = 0;
            int total = pngPaths.Length;

            while (pos < raw.Length)
            {
                byte b = raw[pos];
                if (b == 0x3B)
                {
                    outMs.WriteByte(0x3B);
                    break;
                }
                else if (b == 0x21)
                {
                    byte label = raw[pos + 1];
                    int start = pos;
                    pos += 2;
                    while (pos < raw.Length && raw[pos] != 0) pos += 1 + raw[pos];
                    pos++;

                    if (label == 0xF9) continue;
                    if (label == 0xFF && (pos - start) >= 14 &&
                        raw[start + 3] == 0x4E && raw[start + 4] == 0x45 && raw[start + 5] == 0x54)
                        continue;

                    outMs.Write(raw, start, pos - start);
                }
                else if (b == 0x2C)
                {
                    int d = (frameIdx == total - 1) ? lastDelayCentisec : delayCentisec;
                    byte[] gce = new byte[] {
                        0x21, 0xF9, 0x04, 0x04,
                        (byte)(d & 0xFF), (byte)((d >> 8) & 0xFF),
                        0x00, 0x00
                    };
                    outMs.Write(gce, 0, gce.Length);

                    int start = pos;
                    byte imgPacked = raw[pos + 9];
                    pos += 10;
                    if ((imgPacked & 0x80) != 0)
                    {
                        int lctSize = 3 * (1 << ((imgPacked & 0x07) + 1));
                        pos += lctSize;
                    }
                    pos += 1;
                    while (pos < raw.Length && raw[pos] != 0) pos += 1 + raw[pos];
                    pos++;

                    outMs.Write(raw, start, pos - start);
                    frameIdx++;
                }
                else pos++;
            }

            File.WriteAllBytes(gifOutPath, outMs.ToArray());
        }
    }

    static readonly Guid MF_MT_MAJOR_TYPE = new Guid("48eba18e-f8c9-4687-bf11-0a74c9f96a8f");
    static readonly Guid MF_MT_SUBTYPE = new Guid("f7e34c9a-42e8-4714-b74b-cb29d72c35e5");
    static readonly Guid MF_MT_AVG_BITRATE = new Guid("20332624-fb0d-4d9e-bd0d-cbf6786c102e");
    static readonly Guid MF_MT_INTERLACE_MODE = new Guid("e2724bb8-e676-4806-b4b2-a8d6efb44ccd");
    static readonly Guid MF_MT_FRAME_SIZE = new Guid("1652c33d-d6b2-4012-b834-72030849a37d");
    static readonly Guid MF_MT_FRAME_RATE = new Guid("c459a2e8-3d2c-4e44-b132-fee5156c7bb0");
    static readonly Guid MF_MT_PIXEL_ASPECT_RATIO = new Guid("c6376a1e-8d0a-4027-be45-6d9a0ad39bb6");

    static readonly Guid MFMediaType_Video = new Guid("73646976-0000-0010-8000-00aa00389b71");
    static readonly Guid MFVideoFormat_H264 = new Guid("34363248-0000-0010-8000-00aa00389b71");
    static readonly Guid MFVideoFormat_RGB32 = new Guid("00000016-0000-0010-8000-00aa00389b71");

    [DllImport("mfplat.dll", ExactSpelling = true)] static extern int MFStartup(int version, int dwFlags);
    [DllImport("mfplat.dll", ExactSpelling = true)] static extern int MFShutdown();
    [DllImport("mfplat.dll", ExactSpelling = true)] static extern int MFCreateMediaType(out IMFMediaType ppMFType);
    [DllImport("mfplat.dll", ExactSpelling = true)] static extern int MFCreateSample(out IMFSample ppIMFSample);
    [DllImport("mfplat.dll", ExactSpelling = true)] static extern int MFCreateMemoryBuffer(int cbMaxLength, out IMFMediaBuffer ppBuffer);
    [DllImport("mfreadwrite.dll", ExactSpelling = true, CharSet = CharSet.Unicode)]
    static extern int MFCreateSinkWriterFromURL(string pwszOutputURL, IntPtr pByteStream, IntPtr pAttributes, out IMFSinkWriter ppSinkWriter);

    [ComImport, InterfaceType(ComInterfaceType.InterfaceIsIUnknown), Guid("2cd2d921-c447-44a7-a13c-4adabfc247e3")]
    interface IMFAttributes
    {
        void _GetItem(); void _GetItemType(); void _CompareItem(); void _Compare();
        void _GetUINT32(); void _GetUINT64(); void _GetDouble(); void _GetGUID();
        void _GetStringLength(); void _GetString(); void _GetAllocatedString();
        void _GetBlobSize(); void _GetBlob(); void _GetAllocatedBlob(); void _GetUnknown();
        void _SetItem(); void _DeleteItem(); void _DeleteAllItems();
        [PreserveSig] int SetUINT32(ref Guid guidKey, uint unValue);
        [PreserveSig] int SetUINT64(ref Guid guidKey, ulong unValue);
        void _SetDouble();
        [PreserveSig] int SetGUID(ref Guid guidKey, ref Guid guidValue);
    }

    [ComImport, InterfaceType(ComInterfaceType.InterfaceIsIUnknown), Guid("44ae0fa8-ea31-4109-8d2e-4cae4997c555")]
    interface IMFMediaType : IMFAttributes
    {
        new void _GetItem(); new void _GetItemType(); new void _CompareItem(); new void _Compare();
        new void _GetUINT32(); new void _GetUINT64(); new void _GetDouble(); new void _GetGUID();
        new void _GetStringLength(); new void _GetString(); new void _GetAllocatedString();
        new void _GetBlobSize(); new void _GetBlob(); new void _GetAllocatedBlob(); new void _GetUnknown();
        new void _SetItem(); new void _DeleteItem(); new void _DeleteAllItems();
        [PreserveSig] new int SetUINT32(ref Guid guidKey, uint unValue);
        [PreserveSig] new int SetUINT64(ref Guid guidKey, ulong unValue);
        new void _SetDouble();
        [PreserveSig] new int SetGUID(ref Guid guidKey, ref Guid guidValue);
    }

    [ComImport, InterfaceType(ComInterfaceType.InterfaceIsIUnknown), Guid("045FA593-8799-42b8-BC8D-8968C6453507")]
    interface IMFMediaBuffer
    {
        [PreserveSig] int Lock(out IntPtr ppbBuffer, out int pcbMaxLength, out int pcbCurrentLength);
        [PreserveSig] int Unlock();
        [PreserveSig] int GetCurrentLength(out int pcbCurrentLength);
        [PreserveSig] int SetCurrentLength(int cbCurrentLength);
        [PreserveSig] int GetMaxLength(out int pcbMaxLength);
    }

    [ComImport, InterfaceType(ComInterfaceType.InterfaceIsIUnknown), Guid("c40a00f2-b93a-4d80-ae8c-5a1c634f58e4")]
    interface IMFSample : IMFAttributes
    {
        new void _GetItem(); new void _GetItemType(); new void _CompareItem(); new void _Compare();
        new void _GetUINT32(); new void _GetUINT64(); new void _GetDouble(); new void _GetGUID();
        new void _GetStringLength(); new void _GetString(); new void _GetAllocatedString();
        new void _GetBlobSize(); new void _GetBlob(); new void _GetAllocatedBlob(); new void _GetUnknown();
        new void _SetItem(); new void _DeleteItem(); new void _DeleteAllItems();
        [PreserveSig] new int SetUINT32(ref Guid guidKey, uint unValue);
        [PreserveSig] new int SetUINT64(ref Guid guidKey, ulong unValue);
        new void _SetDouble();
        [PreserveSig] new int SetGUID(ref Guid guidKey, ref Guid guidValue);
        void _SetString(); void _SetBlob(); void _SetUnknown(); void _LockStore();
        void _UnlockStore(); void _GetCount(); void _GetItemByIndex(); void _CopyAllItems();
        [PreserveSig] int GetSampleFlags(out uint pdwSampleFlags);
        [PreserveSig] int SetSampleFlags(uint dwSampleFlags);
        [PreserveSig] int GetSampleTime(out long phnsSampleTime);
        [PreserveSig] int SetSampleTime(long hnsSampleTime);
        [PreserveSig] int GetSampleDuration(out long phnsSampleDuration);
        [PreserveSig] int SetSampleDuration(long hnsSampleDuration);
        [PreserveSig] int GetBufferCount(out int pdwBufferCount);
        [PreserveSig] int GetBufferByIndex(int dwIndex, out IMFMediaBuffer ppBuffer);
        [PreserveSig] int ConvertToContiguousBuffer(out IMFMediaBuffer ppBuffer);
        [PreserveSig] int AddBuffer(IMFMediaBuffer pBuffer);
    }

    [ComImport, InterfaceType(ComInterfaceType.InterfaceIsIUnknown), Guid("3137f1cd-fe5e-4805-a5d8-fb477448cb3d")]
    interface IMFSinkWriter
    {
        [PreserveSig] int AddStream(IMFMediaType pTargetMediaType, out int pdwStreamIndex);
        [PreserveSig] int SetInputMediaType(int dwStreamIndex, IMFMediaType pInputMediaType, IntPtr pEncodingParameters);
        [PreserveSig] int BeginWriting();
        [PreserveSig] int WriteSample(int dwStreamIndex, IMFSample pSample);
        [PreserveSig] int SendStreamTick(int dwStreamIndex, long llTimestamp);
        [PreserveSig] int PlaceMarker(int dwMarkerType, int dwStreamIndex, IntPtr pvContext);
        [PreserveSig] int NotifyEndOfSegment(int dwStreamIndex);
        [PreserveSig] int Flush(int dwStreamIndex);
        [PreserveSig] int Finalize();
    }

    static ulong PackSize(uint hi, uint lo) { return ((ulong)hi << 32) | lo; }
    static void CheckHR(int hr, string where) { if (hr < 0) throw new COMException("MF failed at " + where + " HR=0x" + hr.ToString("X8"), hr); }

    static byte[] LoadBottomUpBgra(string pngPath, out int width, out int height)
    {
        using (var bmp = new Bitmap(pngPath))
        {
            width = bmp.Width;
            height = bmp.Height;
            int stride = width * 4;
            byte[] buf = new byte[stride * height];
            var bd = bmp.LockBits(new Rectangle(0, 0, width, height), ImageLockMode.ReadOnly, PixelFormat.Format32bppRgb);
            try
            {
                for (int y = 0; y < height; y++)
                {
                    IntPtr srcRow = IntPtr.Add(bd.Scan0, (height - 1 - y) * bd.Stride);
                    Marshal.Copy(srcRow, buf, y * stride, stride);
                }
            }
            finally { bmp.UnlockBits(bd); }
            return buf;
        }
    }

    public static string BuildMp4(string[] pngPaths, string mp4OutPath, int fps, int holdFrames, int blendFrames, int lastHoldFrames, uint bitrate)
    {
        if (File.Exists(mp4OutPath)) File.Delete(mp4OutPath);
        int width = 0, height = 0;
        var rawFrames = new List<byte[]>();
        foreach (var p in pngPaths) rawFrames.Add(LoadBottomUpBgra(p, out width, out height));

        CheckHR(MFStartup(0x00020070, 0), "MFStartup");
        try
        {
            IMFSinkWriter writer;
            CheckHR(MFCreateSinkWriterFromURL(mp4OutPath, IntPtr.Zero, IntPtr.Zero, out writer), "MFCreateSinkWriterFromURL");

            IMFMediaType outType;
            CheckHR(MFCreateMediaType(out outType), "MFCreateMediaType(out)");
            Guid gMaj = MF_MT_MAJOR_TYPE, gVid = MFMediaType_Video;
            Guid gSub = MF_MT_SUBTYPE, gH264 = MFVideoFormat_H264;
            Guid gBit = MF_MT_AVG_BITRATE, gInt = MF_MT_INTERLACE_MODE;
            Guid gSz = MF_MT_FRAME_SIZE, gRate = MF_MT_FRAME_RATE, gPar = MF_MT_PIXEL_ASPECT_RATIO;

            CheckHR(outType.SetGUID(ref gMaj, ref gVid), "out.Major");
            CheckHR(outType.SetGUID(ref gSub, ref gH264), "out.Sub");
            CheckHR(outType.SetUINT32(ref gBit, bitrate), "out.Bitrate");
            CheckHR(outType.SetUINT32(ref gInt, 2), "out.Interlace");
            CheckHR(outType.SetUINT64(ref gSz, PackSize((uint)width, (uint)height)), "out.Size");
            CheckHR(outType.SetUINT64(ref gRate, PackSize((uint)fps, 1)), "out.FPS");
            CheckHR(outType.SetUINT64(ref gPar, PackSize(1, 1)), "out.PAR");

            int streamIdx;
            CheckHR(writer.AddStream(outType, out streamIdx), "AddStream");

            IMFMediaType inType;
            CheckHR(MFCreateMediaType(out inType), "MFCreateMediaType(in)");
            Guid gRgb = MFVideoFormat_RGB32;
            CheckHR(inType.SetGUID(ref gMaj, ref gVid), "in.Major");
            CheckHR(inType.SetGUID(ref gSub, ref gRgb), "in.Sub");
            CheckHR(inType.SetUINT32(ref gInt, 2), "in.Interlace");
            CheckHR(inType.SetUINT64(ref gSz, PackSize((uint)width, (uint)height)), "in.Size");
            CheckHR(inType.SetUINT64(ref gRate, PackSize((uint)fps, 1)), "in.FPS");
            CheckHR(inType.SetUINT64(ref gPar, PackSize(1, 1)), "in.PAR");

            CheckHR(writer.SetInputMediaType(streamIdx, inType, IntPtr.Zero), "SetInputMediaType");
            CheckHR(writer.BeginWriting(), "BeginWriting");

            long frameDur = 10000000L / fps;
            long rtStart = 0;
            int totalWritten = 0;
            int byteLen = width * height * 4;
            byte[] blendBuf = new byte[byteLen];

            Action<byte[]> writeOne = (pixels) =>
            {
                IMFMediaBuffer mb;
                CheckHR(MFCreateMemoryBuffer(byteLen, out mb), "CreateMemBuf");
                IntPtr pData; int maxL, curL;
                CheckHR(mb.Lock(out pData, out maxL, out curL), "Lock");
                Marshal.Copy(pixels, 0, pData, byteLen);
                CheckHR(mb.Unlock(), "Unlock");
                CheckHR(mb.SetCurrentLength(byteLen), "SetLen");

                IMFSample sample;
                CheckHR(MFCreateSample(out sample), "CreateSample");
                CheckHR(sample.AddBuffer(mb), "AddBuffer");
                CheckHR(sample.SetSampleTime(rtStart), "SetTime");
                CheckHR(sample.SetSampleDuration(frameDur), "SetDur");
                CheckHR(writer.WriteSample(streamIdx, sample), "WriteSample");

                Marshal.ReleaseComObject(sample);
                Marshal.ReleaseComObject(mb);
                rtStart += frameDur;
                totalWritten++;
            };

            for (int i = 0; i < rawFrames.Count; i++)
            {
                int hold = (i == rawFrames.Count - 1) ? lastHoldFrames : holdFrames;
                for (int h = 0; h < hold; h++) writeOne(rawFrames[i]);

                if (i < rawFrames.Count - 1 && blendFrames > 0)
                {
                    var a = rawFrames[i];
                    var b = rawFrames[i + 1];
                    for (int bf = 1; bf <= blendFrames; bf++)
                    {
                        float t = (float)bf / (blendFrames + 1);
                        float it = 1f - t;
                        for (int k = 0; k < byteLen; k++)
                            blendBuf[k] = (byte)(a[k] * it + b[k] * t);
                        writeOne(blendBuf);
                    }
                }
            }

            CheckHR(writer.Finalize(), "Finalize");
            Marshal.ReleaseComObject(inType);
            Marshal.ReleaseComObject(outType);
            Marshal.ReleaseComObject(writer);

            return string.Format("MP4 OK: {0} ({1}x{2} @ {3}fps, {4} frames, {5:F2}s, {6:N0} bytes)",
                Path.GetFileName(mp4OutPath), width, height, fps, totalWritten, (double)totalWritten / fps, new FileInfo(mp4OutPath).Length);
        }
        finally { MFShutdown(); }
    }
}
'@

Add-Type -TypeDefinition $csCode -ReferencedAssemblies @('System.Drawing', 'PresentationCore', 'WindowsBase', 'System.Xaml')

$pngs = [string[]](Get-ChildItem $FramesDir -Filter $FramePattern | Sort-Object Name | Select-Object -ExpandProperty FullName)
if ($pngs.Count -eq 0) { throw "No PNGs matching '$FramePattern' found in $FramesDir" }

$gifPath = Join-Path $FramesDir ($OutputName + ".gif")
$mp4Path = Join-Path $FramesDir ($OutputName + ".mp4")

[SunPathMediaStitcher]::BuildGif($pngs, $gifPath, $GifDelayCs, $GifLastDelayCs)

# Verify GIF metadata
$gif = [System.Drawing.Image]::FromFile($gifPath)
$dim = New-Object System.Drawing.Imaging.FrameDimension($gif.FrameDimensionsList[0])
$cnt = $gif.GetFrameCount($dim)
$delayItem = $gif.GetPropertyItem(0x5100)
$delays = for ($i = 0; $i -lt $cnt; $i++) { [BitConverter]::ToInt32($delayItem.Value, $i * 4) * 10 }
$loopCount = [BitConverter]::ToUInt16($gif.GetPropertyItem(0x5101).Value, 0)
$gw = $gif.Width; $gh = $gif.Height
$gif.Dispose()
Write-Output "GIF OK: $(Split-Path -Leaf $gifPath) (${gw}x${gh}, Frames=$cnt, LoopCount=$loopCount, Delays(ms)=$($delays -join ','), $((Get-Item $gifPath).Length) bytes)"

$mp4Msg = [SunPathMediaStitcher]::BuildMp4($pngs, $mp4Path, $Fps, $HoldFrames, $BlendFrames, $LastHoldFrames, $Bitrate)
Write-Output $mp4Msg
