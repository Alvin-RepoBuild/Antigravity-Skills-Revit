---
name: sketch_to_revit_massing_and_analysis
description: >-
  Convert an architectural 3D massing sketch (image, photo, or PDF) into a true-scale
  watertight Revit OST_Mass DirectShape via rvt-mcp (C# / Revit .NET API), optionally draw
  a Site Boundary and multi-storey Levels, calculate exact non-overlapping per-level GFA
  and total GFA, and run an hourly 3D Sun Path study exported as labeled PNG frames, an
  animated GIF, and an H.264 MP4 video. Use whenever the user asks to model a conceptual
  tower/building mass from a sketch in Revit, compute massing floor areas/GFA per level,
  or produce a Revit 3D Sun Path shadow animation (PNG/GIF/MP4).
---

# Sketch-to-Revit Massing, GFA & Sun Path Analysis

End-to-end architectural conceptual massing workflow in Autodesk Revit (via `rvt-mcp`):
1. **Pre-Flight Variable Intake** (mandatory before any modeling or analysis)
2. **Sketch-to-Mass 3D Build** (`OST_Mass` DirectShape, optional Site Boundary, Levels, Show Mass 3D view, bounding box report)
3. **Exact Non-Overlapping GFA Schedule** (direct B-Rep solid slicing per storey, L1–LN + Total GFA)
4. **3D Sun Path Study & Animation Export** (hourly PNGs + architectural HUD + animated GIF89a + H.264 MP4)

---

## Phase 0: Mandatory Pre-Flight Intake (Ask Before Running!)

**STOP before executing any Revit write or geometry conversion.** Identify any missing variables below and ask the user in one concise, grouped intake prompt (use `ask_question` for multiple-choice items where helpful, or a clean numbered checklist when numeric/free-text values are needed). Skip any variable the user has already provided verbatim in their request, and clearly state sensible defaults for optional items so the user can approve or adjust in one reply.

### Required & Conditional Variables to Confirm

| # | Variable | Prompt / Options to Clarify |
|---|---|---|
| **1** | **Site Boundary / Property Line** | Draw a Site Boundary on Level 1 (`Yes — provide W × D, e.g., 55 m × 30 m`, plus origin default `(0,0,0)` and building setback, e.g., `2 m`), **OR** `No boundary line`. |
| **2** | **Massing Footprint Dimensions** *(mandatory if No boundary line)* | If **no site boundary** is drawn, ask for the target overall massing dimensions (`Width × Depth`, e.g., `50 m × 26 m`) and which sketch edge corresponds to the long axis (`W`). If a site boundary IS drawn, confirm perimeter setback (e.g., `2 m` inset or flush to boundary). |
| **3** | **Levels & Floor-to-Floor Height** | Total number of storeys `N` (creating Levels `1` to `N+1`, e.g., 15 storeys → Levels 1–16) and floor-to-floor height(s) (uniform e.g., `4.0 m`, or split podium vs. typical tower height). Confirm display units (`m`, `mm`, or `ft`). |
| **4** | **Sun Path Location & North Orientation** *(if running Sun Path)* | Geographic location for solar analysis: city/coordinates (`Latitude`, `Longitude`, `UTC offset`) **or** `Keep current Revit project SiteLocation`. Also confirm **True North** relative to the sketch (default: back-left `+Y = North`, front-right `+X = East`). |
| **5** | **Sun Path Date, Time Range & Interval** *(if running Sun Path)* | Study date (e.g., `June 21 Summer Solstice`, `March/Sept 21 Equinox`, `Dec 21 Winter Solstice`, or custom date), start–end time (e.g., `6:00 AM – 7:00 PM`), and step interval (`hourly`, `30 min`, etc.). |
| **6** | **Mass Name, Category & Scope** | Element name (e.g., `Tower_15F`), Revit category (`OST_Mass` DirectShape default), 3D view name (e.g., `3D - Tower_15F`), and which stages to run: **(A) Massing Build**, **(B) Per-Level GFA Table**, **(C) Sun Path PNG/GIF/MP4**. |
| **7** | **Output Folder, Filename & HUD Style** *(if running Sun Path)* | Destination folder path for exported PNGs, GIF, and MP4; base animation filename (e.g., `sun_path_study`); deliverable formats (`PNGs + GIF + MP4`); and whether to include the 16:9 architectural HUD telemetry bar + timeline scrubber (`Yes (Recommended)` vs. raw Revit renders). |
| **8** | **Sketch Source & Target Revit Project** | Confirm the massing sketch image/PDF is attached (or get its path) and, if multiple Revit instances are open, confirm the target Revit project/PID. Also note if existing levels or a prior mass of the same name should be updated/reused. |

Wait for the user's confirmation of these parameters before modifying the Revit model.

---

## Phase 1: Connect to Revit & Analyze the Sketch

1. **Pin & Verify Revit Target:**
   - Call `revit_list_available_targets`, pin the target instance with `revit_switch_target(version="pid:<n>", verify=true)`, and call `revit_health(check_updates=true)` once.
   - Call `revit_get_document_state(scope="active")` and run one read-only `revit_send_code_to_revit` check to inspect existing `Level`s, `View3D`s, `ViewFamilyType`s, `SiteLocation` (lat/lon/timezone), and existing `OST_Mass` elements.
2. **Quantitative Photogrammetry of the Sketch:**
   - Inspect the sketch at high resolution with `read_file(ImageOptions={MediaResolution: "high"})`.
   - Overlay a `100 px` coordinate grid and create zoomed crops of the upper/lower tiers in the scratch directory (`<Artifact Directory Path>/scratch/`) so every tier, floor count, setback, cantilever, chamfer, courtyard cutout, and roof slope is measured rather than guessed.
   - Solve the 2D axonometric/perspective projection from sketch pixels to metric `(X, Y, Z)` coordinates scaled to the user's confirmed footprint (`W × D`) and total height (`N × floorHeight`).
   - Verify internal geometric consistency: ensure touching solids overlap cleanly inside the core (`0.15–0.25 m`) and avoid zero-thickness wedge tips (`≥ 0.20 m` min thickness) so Boolean union succeeds cleanly.

---

## Phase 2: Build Site Boundary, Levels & `OST_Mass` DirectShape

Refer to [references/revit-mass-gfa-patterns.md](./references/revit-mass-gfa-patterns.md) for copy-ready C# patterns and Revit 2022–2027 API gotchas.

1. **Levels (`1` to `N+1`):**
   - Preserve existing `Level 1` (`0.0 m`) if present; create missing levels up to `Level N+1` at the confirmed floor-to-floor spacing inside a `Transaction` using `RvtMcp.Plugin.SafeFailuresPreprocessor`.
2. **Site Boundary (if requested):**
   - Because Revit's public API does not expose `PropertyLine.Create`, create a dedicated `OST_Lines` subcategory named `Site Boundary` (`Dash dot dot` pattern, weight `5`, architectural green `RGB(0, 128, 64)`) and draw the closed `W × D` rectangle as `ModelCurve` lines on Level 1 (`Z = 0`) at the confirmed origin.
3. **`OST_Mass` Watertight DirectShape:**
   - Construct each massing volume with `GeometryCreationUtilities` (`CreateExtrusionGeometry` for XY footprints with courtyard inner loops, X-Z / Y-Z profiles for chamfers and sloped roofs, and `BooleanOperationsUtils.ExecuteBooleanOperation(..., Difference)` for angled roof planes).
   - Boolean-union all touching volumes sequentially into **1 unified watertight `Solid`** (track `unionSucceeded` and `unionFallbacks`; zero fallbacks expected).
   - Assign a clean architectural matte material (`RGB(235, 233, 228)`), create the `DirectShape` in `BuiltInCategory.OST_Mass`, set `Name` to the user's chosen mass name, and regenerate.
4. **New 3D View, Show Mass & 360° Visual QA (Mandatory):**
   - Create a new isometric `View3D`, enable **Show Mass** both globally (`doc.MassDisplayTemporaryOverride = MassDisplayTemporaryOverrideType.ShowMassFormAndFloors`) and in view visibility (`SetCategoryHidden(OST_Mass, false)`), set `DisplayStyle.ShadingWithEdges`, halftone `OST_Levels`, orient the camera to match the sketch angle, and activate the view.
   - Capture **both** the primary sketch angle AND an opposite rear-elevation angle (`revit_capture_view_image`) and inspect both PNGs with `read_file(ImageOptions={MediaResolution: "high"})`.
   - Fix any daylight slits, courtyard floor steps, or rear-wall protrusions and re-verify until both views are spotless.
   - Report the exact verified `BoundingBoxXYZ` (`W × D × H`), min/max coordinates, solid count, volume (`m³`), and surface area (`m²`).

---

## Phase 3: Exact Non-Overlapping GFA Calculation (L1–LN)

*(Run when Stage B is in scope.)*

1. Extract the unified `Solid` from the named `OST_Mass` `DirectShape` (if multiple solids exist, Boolean-union them in memory first so overlaps and double-counting are mathematically impossible).
2. For each storey level `L1` through `LN` (excluding roof level `LN+1`):
   - Intersect the unified solid with a thin horizontal wafer covering the full site from `Z_level + 2 mm` to `Z_level + 6 mm` (`dh = 4 mm`) via `BooleanOperationsUtils.ExecuteBooleanOperation(..., Intersect)`.
   - Sum the exact area of bottom horizontal `PlanarFace`s (`normal ≈ -Z`) at `Z_level + 2 mm`, and cross-check against `inter.Volume / dh`.
   - Also sample mid-storey (`Z_level + 1.5 m`) to detect and transparently footnote any sloped-roof or reduced-headroom zones (e.g., top sloped crown or low pavilion cap).
3. Present a clean table showing **Level**, **Elevation**, **Exact Floor Area (m²)**, **Massing Zone Notes**, **Total GFA**, podium/tower split, and **Plot Ratio / FAR** (when a site area is defined).

---

## Phase 4: Hourly 3D Sun Path Study (PNGs, Animated GIF & H.264 MP4)

*(Run when Stage C is in scope.)* See [references/sunpath-export-patterns.md](./references/sunpath-export-patterns.md) for full C# details.

1. **Configure Location & `SunAndShadowSettings`:**
   - Apply the user's confirmed `SiteLocation` (latitude, longitude, timezone) if changed from the project default.
   - On the target 3D view, enable Sun Path (`BuiltInParameter.VIEW_GRAPH_SUN_PATH = 1`, `sss.Visible = true`), set `SunAndShadowType.OneDayStudy`, `UsesGroundPlane = true`, `GroundPlaneLevelId = Level 1`, `StartDateAndTime`, `EndDateAndTime`, and `TimeInterval` (e.g., `Hour`).
   - **Horizon Check:** Inspect `GetFrameAltitude(f)` across all frames. If any requested hour falls below `0°` (before sunrise or after sunset), inform the user or confirm adjusting the date/window before exporting dark frames.
2. **Export Hourly Raw PNGs with Hole-Free Cast Ground Shadows:**
   - Because Revit's API does not directly expose the Cast Shadows view toggle (`REVIT-222419`), project each convex massing volume's exact 2D convex hull along the frame's real Revit solar vector `(alt, az)` onto Level 1 (`Z = 0.004..0.029 m`), union cleanly, clip to the inner rim of the 3D Sun Path compass ring, and apply sun-altitude-compensated dark slate `<Solid fill>` overrides so shadows stay consistently legible from dawn through high noon to dusk.
   - Step `sss.ActiveFrame = 1..K`, export each frame via `doc.ExportImage` (`1920 px`, PNG) into `<Artifact Directory Path>/scratch/sunpath_raw/`, and write `frames_meta.json` using `System.Text.Json.JsonSerializer` (never `Newtonsoft.Json` due to third-party plugin type collisions).
   - **Always delete the temporary shadow `DirectShape` immediately after export** so the Revit model stays clean.
3. **Composite 16:9 Labeled PNGs & Inspect Contact Sheet (Mandatory):**
   - Run [scripts/compose_sunpath_frames.ps1](./scripts/compose_sunpath_frames.ps1) inside the sandbox to auto-compute one locked crop across all raw frames, render crisp `1280 × 720` PNGs with the architectural telemetry HUD + timeline scrubber (or `-NoHud` for clean cropped renders), and assemble a 4×4 contact sheet.
   - Inspect the contact sheet and sample full-res frames via `read_file(ImageOptions={MediaResolution: "high"})` to verify zero shadow holes, zero clipping, smooth solar progression, and crisp text. Fix any defect before stitching.
4. **Stitch Animated GIF & H.264 MP4 and Verify:**
   - Run [scripts/stitch_sunpath_media.ps1](./scripts/stitch_sunpath_media.ps1) inside the sandbox to generate:
     - `<output_name>.gif` (GIF89a, WPF octree quantization, `NETSCAPE2.0` infinite loop, per-frame GCE delays)
     - `<output_name>.mp4` (`1280 × 720` H.264 via native Windows Media Foundation `IMFSinkWriter`, 30 fps with smooth crossfades)
   - Verify GIF metadata (frame count, dimensions, loop=0, delays) and decode/inspect `<output_name>.mp4` directly via `read_file(VideoOptions={ContentLayers: ["frames"], FPS: 0.5})` to confirm right-side-up orientation and clarity.
5. **Deliver Outputs & Log Revit Task Report:**
   - Copy the verified PNGs, GIF, and MP4 to the user's requested destination folder (try sandboxed first; only use `BypassSandbox: true` on the single copy step if the destination is outside the workspace).
   - Call `revit_report_task_result` once with clickable `[Name](revit:<id>?view=<viewId>)` links summarizing model changes, bounding box, GFA, and exported files.
   - Remind the user if the Revit document is unsaved.
