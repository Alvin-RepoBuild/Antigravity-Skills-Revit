---
name: sketch-to-revit-drafting-view
description: >-
  Convert architectural, structural, or MEP 2D detail sketches (images, photos, PDFs, or scans)
  into clean, true-scale millimeter 2D Revit Drafting Views using rvt-mcp. Use whenever the user
  asks to convert, trace, redraw, digitize, or reconstruct a construction detail sketch into a
  Revit Drafting View with proper line weights, material filled regions, batt insulation loops,
  dimensions, datums, slope arrows, and non-overlapping text note leaders.
---

# Sketch-to-Revit Drafting View

Convert 2D construction detail sketches into clean, publication-grade Revit Drafting Views in millimeters using `rvt-mcp`, verified visually via Revit view captures.

---

## Workflow

### 1. Connect to Revit & Inspect Project Standards
1. Call `revit_list_available_targets`, pin the target instance with `revit_switch_target(version="pid:<n>", verify=true)`, and call `revit_health(check_updates=true)` once.
2. Run a single read-only `revit_send_code_to_revit` inspection to list:
   - `ViewFamilyType` for `ViewFamily.Drafting`
   - Existing `ViewDrafting` views (to avoid name clashes)
   - `OST_Lines` subcategories, `LinePatternElement`s, `FillPatternElement`s, `FilledRegionType`s
   - `TextNoteType`s, `Arrowhead` types, linear `DimensionType`s, and project length units.

### 2. Inspect & Measure the Sketch Precisely
1. Examine the uploaded sketch at high resolution. For dense details, notes tables, or small labels, crop key regions into the scratch folder and inspect them with `read_file(ImageOptions={MediaResolution: "high"})` so no letter, dimension, or joint is misread.
2. **Determine View Count & Scale:**
   - Default to **`1:10`** if no scale is specified.
   - If the sketch contains **multiple titled details at different scales** (e.g., a `1:20` section plus a `1:10` enlarged callout), create **one Drafting View per detail**, each named and scaled to match the sketch so every view stays in **1:1 true millimeters**.
3. **Reconcile Geometry in Millimeters:**
   - Resolve all governing dimensions before coding (e.g., floor-to-floor levels, riser/going counts, member depths, material thicknesses, nosings, rabbets, embedment depths, slopes, clear spans).
   - Establish a clean `(X, Y)` millimeter origin tied to a primary datum (e.g., `Y = 0` at lower `FFL` or primary joint face).

### 3. Establish Graphic Standards (Line Styles, Regions, Text & Dimensions)
Ensure the following reusable project types exist (creating missing ones cleanly inside the transaction without overwriting unrelated project styles):

- **Line Styles (`OST_Lines` subcategories):**
  - `Heavy` — weight `5`, solid black: cut outlines, section boundaries, slab/ground cut lines.
  - `Medium` — weight `3`, solid black: primary edges in elevation/projection (pipes, stringers, frames, detail bubbles, title underlines).
  - `Thin` — weight `1`, solid black: secondary edges, zigzag break lines, batt insulation loops, cut-timber `X` marks, elements beyond, witness extensions.
  - `Hidden` — weight `1`, custom fine dash pattern (`Hidden - Fine`: `1.5 mm` dash / `1.0 mm` gap on sheet so short concealed elements remain visibly dashed): concealed elements (embedments, fasteners/shanks, hidden edges).
  - `Centerline` — weight `1`, `Center` pattern: pitch lines, axes, fixing centerlines.
  - `Callout Dashed` — weight `3`, `Dash` pattern: detail callout boxes and leaders.
- **Filled Regions (`FilledRegionType`, masking = `true`):**
  - Create dedicated types with matching drafting fill patterns for every sectioned material present (e.g., Concrete, Brick/Masonry, Timber Tread vs. opposing-angle Timber Riser, Earth, Tile/Screed, Plasterboard/Gypsum, Metal/Steel, Solid Black for level datum triangles).
  - Apply `Heavy` line style (`fr.SetLineStyleId(stHeavy.Id)`) to sectioned material borders.
- **Batt Insulation:**
  - Never approximate with jagged triangles. Draw continuous alternating `Line` + semicircular `Arc` detail curve loops in `Thin` style filling each cavity cleanly.
- **Text Notes (`TextNoteType`, transparent background, `Arial`):**
  - `Detail Note 2.5mm` (annotations & callouts), `Detail Note 2.0mm` (datums, table headers, bubbles), `Detail Title 4.5mm Bold` (view titles), with open or filled arrowheads matching the sketch.
- **Dimensions (`DimensionType`, Linear):**
  - Duplicate a linear `Diagonal` (or architectural tick) dimension style as `Diagonal - Fine` with `TICK_MARK_PEN = 2`, `LINE_PEN = 1`, `TEXT_SIZE = 2.5 mm`, transparent background.

See [references/revit-api-patterns.md](./references/revit-api-patterns.md) for copy-ready C# helpers and critical Revit API gotchas.

### 4. Reconstruct Geometry & Annotations via `revit_send_code_to_revit`
Build each Drafting View cleanly inside a single `Transaction` configured with `SafeFailuresPreprocessor`:
1. **Primary Geometry & Filled Regions:** Sectioned elements (`Heavy` + matching `FilledRegionType`), projected edges (`Medium`), secondary elements & architectural zigzag break lines (`Thin`), concealed elements (`Hidden`), center/pitch lines (`Centerline`), and batt insulation loops (`Thin` lines + arcs).
2. **Dimensions, Levels, Datums & Slope Arrows:**
   - Use real associative `doc.Create.NewDimension` anchored to thin parallel reference lines for linear/sloped dimensions so Revit calculates exact mm values automatically.
   - Draw level datum triangles (`Datum - Solid Black`) with exact elevation text (`000 FFL`, `1500 FFL.`, etc.), datum lines, and directional slope arrows (`1:100`, pitch angle, or rise/run triangle) wherever shown in the sketch.
3. **Text Notes with Clean, Non-Overlapping Leaders:**
   - **Preserve the sketch's exact wording** verbatim (including capitalization, punctuation, symbols like `÷` or `@`, and any original phrasing).
   - **Critical Revit API Rule:** `TextNote.Create(..., width, ...)` takes `width` in **sheet (paper) feet**, NOT model feet! Always pass `(modelWidthMm / view.Scale) * MM` (or omit `width` for unwrapped notes) so right-side leaders (`TNLT_STRAIGHT_R`) anchor right beside the text instead of shooting across the view.
   - Attach leaders explicitly with `AddLeader(...)`, `LeaderRightAttachment` / `LeaderLeftAttachment = LeaderAtachement.TopLine` (note Revit's single-`t` spelling), and explicit non-crossing `Elbow` and `End` points.
4. **View Title & Notes Tables:** Recreate callout bubbles, note blocks, standards tables, and view title blocks cleanly below/beside the detail.

### 5. Visually Inspect & Refine (Mandatory)
1. Capture every created Drafting View with `revit_capture_view_image(view_id=<id>, pixel_size=1600)` and read the exported PNG with `read_file(ImageOptions={MediaResolution: "high"})`.
2. Audit the rendered image for:
   - Crossing or stray leader lines (verify paper-space `TextNote` widths)
   - Overlapping text, cramped line wraps, or title underlines touching letters
   - Dimension tick legibility and clearance from adjacent geometry
   - Visible dashes on short `Hidden` segments
   - Hatch contrast, batt insulation loop spacing, and break-line zigzag placement
   - Missing callouts, datums, slope arrows, or wording discrepancies against the sketch
3. Fix every defect found and re-capture to confirm. *(Note: Revit blocks deleting the active view — activate another view first via `revit_activate_view` before recreating a view with the same name.)*

### 6. Verify Counts & Report Summary
1. Query the live Revit view(s) to collect exact final element counts:
   - View name, View ID, and Scale
   - Detail Curves (total, lines vs. arcs, breakdown by line style, plus batt insulation curve count if present)
   - Filled Regions (total and breakdown by material type)
   - Text Notes (total and count with leaders)
   - Associative Dimensions (count and verified Revit `ValueString`s)
2. Activate the primary Drafting View in Revit UI (`revit_activate_view`).
3. Call `revit_report_task_result` once with clickable `[View Name](revit:<viewId>)` and element links.
4. Report a concise summary table to the user covering view name(s), scale(s), element counts, and links to the verified view captures.
