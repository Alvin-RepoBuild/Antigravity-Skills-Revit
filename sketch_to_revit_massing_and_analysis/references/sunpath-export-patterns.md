# Revit Sun Path Study, Ground Shadows & Media Export Patterns

Reference guide for Stage C (hourly 3D Sun Path export, ground shadow projection, HUD compositing, GIF89a, and H.264 MP4 stitching).

---

## Critical Revit Sun Path & Shadow Gotchas

1. **Revit API does NOT expose the View Control Bar's "Cast Shadows" toggle (`REVIT-222419`):**
   - `BuiltInParameter.GRAPHIC_DISPLAY_OPTIONS_SHADOWS` returns `null` on normal `View3D` instances.
   - `ID_IMAGE_SHADOW_ON` is recognized by `LookupCommandId` but `CanPostCommand` returns `false`.
   - `DisplayStyle.Realistic` turns untextured mass solids dark charcoal without ground cast shadows.
   - **Solution:** Keep `DisplayStyle.ShadingWithEdges` (which dynamically shades every mass facade from `SunAndShadowSettings`) AND project each convex building volume's exact 2D convex hull onto Level 1 (`Z = 0.004..0.029 m`) along Revit's exact frame solar vector `(alt, az)`, clipped cleanly inside the 3D Sun Path compass ring. Delete the temporary `DirectShape` right after export.
2. **High-noon shadow washout in `ShadingWithEdges`:**
   - Under high overhead sun (`alt > 60°`), Revit's directional lighting brightens horizontal faces sharply, washing mid-gray ground shadows to near-white.
   - **Solution:** Compensate shadow darkness per frame by `sin(alt)`:
     ```csharp
     double sinAlt = Math.Sin(altRad);
     double darkFactor = Math.Max(0.28, 1.0 - 0.72 * sinAlt);
     var shCol = new Color((byte)Math.Round(78 * darkFactor), (byte)Math.Round(90 * darkFactor), (byte)Math.Round(108 * darkFactor));
     ```
     Apply `shCol` to both the temporary material (`Transparency = 35`) AND `OverrideGraphicSettings` foreground/background `<Solid fill>` + projection lines so shadows stay uniformly crisp from 6 AM through 12 PM to 7 PM.
3. **Revit Solar Azimuth & Projection Math:**
   - In Revit `SunAndShadowSettings`, `azRad` is clockwise from North (`+Y`): `0 = North (+Y)`, `+π/2 = East (+X)`, `±π = South (-Y)`, `-π/2 = West (-X)`.
   - Unit vector toward the sun:
     `sunDir = (cos(alt)*sin(az), cos(alt)*cos(az), sin(alt))`
   - Exact ground shadow projection of vertex `(x, y, z)` onto `Z = 0`:
     `x' = x - z * (sunDir.X / sunDir.Z)`, `y' = y - z * (sunDir.Y / sunDir.Z)`.
   - Convert to `0–360°` compass bearing for HUD display: `compassAz = (azDeg % 360 + 360) % 360`.
4. **Always clip low-angle shadows to the compass ring:**
   - Near sunrise/sunset (`alt < 5°`), shadows exceed 500–1,000 m and would force `FitToPage` to zoom out. Intersect the unioned ground shadow solid with a circular `clipDisc` centered on the model matching the inner rim of the Sun Path compass ring (e.g., `65–72 m` for a `105%` ring on a `55×30 m` site).
5. **Project `SiteLocation` & `DateTimeKind.Local`:**
   - To update location in Revit:
     ```csharp
     var sl = doc.SiteLocation;
     sl.Latitude = latDeg * Math.PI / 180.0;
     sl.Longitude = lonDeg * Math.PI / 180.0;
     sl.TimeZone = utcOffsetHours; // e.g., +8.0 for Singapore, -5.0 for Boston
     ```
   - Set `sss.StartDateAndTime = new DateTime(year, month, day, startHour, 0, 0, DateTimeKind.Local);` and verify `sss.GetFrameAltitude(f)` for every frame `1..N` before exporting (flag if any hour is `<= 0°`).
6. **Hide `OST_Levels` during Sun Path export:**
   - Hiding 3D level planes in the Sun Path view keeps the orange solar arc and hour labels uncluttered.
7. **Always use `System.Text.Json.JsonSerializer` to write `frames_meta.json`:**
   - Each entry should include: `frame`, `hour24`, `label`, `date`, `altDeg`, `azDeg`, `shadowAreaSqM`, `rawPng`.

---

## Updating Revit Sun Settings & Exporting Hourly Raw PNGs

```csharp
// Enable Sun Path + OneDayStudy
v.get_Parameter(BuiltInParameter.VIEW_GRAPH_SUN_PATH)?.Set(1);
var sss = v.SunAndShadowSettings;
sss.SunAndShadowType = SunAndShadowType.OneDayStudy;
sss.RelativeToView = false;
sss.SunriseToSunset = false;
sss.UsesGroundPlane = true;
sss.GroundPlaneLevelId = level1Id;
sss.TimeInterval = SunStudyTimeInterval.Hour;
sss.StartDateAndTime = new DateTime(year, month, day, startHour, 0, 0, DateTimeKind.Local);
sss.EndDateAndTime = new DateTime(year, month, day, endHour, 0, 0, DateTimeKind.Local);
sss.Visible = true;
sss.get_Parameter(BuiltInParameter.VIEW_GRAPH_SUN_PATH_SIZE)?.Set(105);
sss.FitToModel();

// Per-frame export with locked camera & ImageExportOptions
var ieo = new ImageExportOptions
{
    ExportRange = ExportRange.SetOfViews,
    FilePath = prefixPath,
    FitDirection = FitDirectionType.Horizontal,
    HLRandWFViewsFileType = ImageFileType.PNG,
    ShadowViewsFileType = ImageFileType.PNG,
    ImageResolution = ImageResolution.DPI_150,
    ZoomType = ZoomFitType.FitToPage,
    PixelSize = 1920,
    ShouldCreateWebSite = false
};
ieo.SetViewsAndSheets(new List<ElementId> { v.Id });
doc.ExportImage(ieo);
```

---

## Media Post-Processing & Stitching Scripts

Both scripts live in `../scripts/`, run in Windows PowerShell 5.1 with **zero third-party dependencies** (built-in `.NET` `System.Drawing`, `PresentationCore`, and Windows Media Foundation `mfplat.dll` / `mfreadwrite.dll`), and execute safely inside the sandbox:

1. **Composite 16:9 PNGs + 4×4 Contact Sheet:**
   ```powershell
   powershell -ExecutionPolicy Bypass -File "<skill_dir>\scripts\compose_sunpath_frames.ps1" `
     -RawDir "<scratch>\sunpath_raw" `
     -OutDir "<scratch>\sunpath_out" `
     -ContactSheetPath "<scratch>\sunpath_contact_sheet.png" `
     -Title "TOWER_15F  •  3D SUN PATH STUDY" `
     -Subtitle "June 21, 2026 (Summer Solstice)  |  Hourly 6:00 AM – 7:00 PM" `
     -ModelLine1 "Mass: Tower_15F (15 Storeys, 60.0 m)" `
     -ModelLine2 "Envelope: 51.0 m × 26.0 m × 60.0 m" `
     -ModelLine3 "Site: 55.0 m × 30.0 m  |  GFA: 4,795.9 m²" `
     -ModelLine4 "Location: 42.41° N, 71.26° W (UTC-5)" `
     -ShadowNote "Projected on Level 1 (within 69m ring)"
   ```
   *(Pass `-NoHud` if the user wants clean cropped 16:9 Revit renders without the telemetry overlay.)*

2. **Stitch Animated GIF89a & H.264 MP4:**
   ```powershell
   powershell -ExecutionPolicy Bypass -File "<skill_dir>\scripts\stitch_sunpath_media.ps1" `
     -FramesDir "<scratch>\sunpath_out" `
     -OutputName "sun_path_study" `
     -GifDelayCs 65 -GifLastDelayCs 130 `
     -Fps 30 -HoldFrames 18 -BlendFrames 6 -LastHoldFrames 42
   ```

3. **Mandatory Verification Before Delivery:**
   - Visually inspect `<scratch>\sunpath_contact_sheet.png` via `read_file(ImageOptions={MediaResolution: "high"})`.
   - Confirm GIF frame count, loop count (`0` = infinite), and per-frame delays printed by `stitch_sunpath_media.ps1`.
   - Visually inspect `<scratch>\sunpath_out\<OutputName>.mp4` via `read_file(VideoOptions={ContentLayers: ["frames"], FPS: 0.5})` to confirm right-side-up orientation and crisp H.264 playback.
