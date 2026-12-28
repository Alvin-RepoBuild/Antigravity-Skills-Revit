---
name: image-to-revit-family
description: >-
  Convert a reference image, product photo, or 3D design sketch into a smooth, organic,
  loadable Autodesk Revit family (.rfa) with parametric materials via rvt-mcp (C# / Revit .NET API),
  load it into the active Revit project, place an instance at confirmed coordinates, and visually
  verify and refine the geometry across multi-angle studio captures. Use whenever the user asks to
  create a loadable Revit family (.rfa) from an image or photo (e.g., furniture, seating, lighting,
  casework, fixtures, sculptural or organic BIM objects). Do not use for 2D construction detail
  drafting views (use sketch-to-revit-drafting-view) or site massing, GFA, and sun-path studies
  (use sketch_to_revit_massing_and_analysis).
compatibility: >-
  Requires Autodesk Revit 2022-2027 (tested on Revit 2026) connected via rvt-mcp with
  revit_send_code_to_revit enabled and standard Revit .rft family templates installed.
---

# Image-to-Revit Loadable Family (`image-to-revit-family`)

Convert any product photo, furniture image, or object sketch into a smooth, non-boxy, loadable Revit `.rfa` family using pure analytical NURBS solids (`FreeFormElement` + `GeometryCreationUtilities.CreateLoftGeometry`), bind parametric materials, load and place the instance into the active Revit project, and iterate via 5-angle visual QA until it faithfully matches the reference image.

---

## Phase 0: Mandatory Pre-Flight Scale & Parameter Intake (Ask First!)

**STOP before creating geometry or mutating the Revit model.** A single image does not carry absolute real-world scale. Whenever any governing scale dimension is missing from the user's prompt, ask for it first in one concise intake message (skipping any detail the user already specified verbatim):

| # | Variable | What to Ask / Confirm |
|---|---|---|
| **1** | **Reference Dimension(s) & Units** *(Mandatory if omitted)* | Ask for **at least one governing reference dimension** to establish overall scale — e.g., **seat height** (chairs/sofas), **overall height** (lamps/cabinets/sculptures), **overall width**, **overall depth**, **tabletop height**, or **diameter** — plus display units (`mm`, `m`, or `in`). Confirm that all remaining proportions will be derived proportionally from the image relative to this anchor dimension unless additional exact dimensions (`W x D x H`) are supplied. |
| **2** | **Family Category & Name** | Confirm the Revit category (e.g., `Furniture`, `Lighting Fixtures`, `Plumbing Fixtures`, `Casework`, `Specialty Equipment`, or `Generic Model`) and desired `.rfa` filename / type name (default: descriptive name in the active workspace folder). |
| **3** | **Materials & Parametric Binding** | Confirm the distinct material zones observed in the image (e.g., upholstery fabric/leather, timber species, metal finish, glass) and confirm exposing each zone as a **parametric Family Material parameter** (`Type` parameter under *Materials and Finishes* by default, or `Instance` if requested). |
| **4** | **Placement & Orientation** | Confirm whether to load into the active Revit project and place an instance, plus target coordinates and host level (default: `(0, 0, 0)` on the lowest/ground `Level`, front of object facing `-Y` per standard Revit family convention). |
| **5** | **Key Visual Details** *(optional)* | Note any subtle design features observed in the photo (e.g., reclined backrest, flared armrests, contoured cushion, stitched crease, tapered splayed legs, arched apron rails, chamfered edges) so the user can confirm or adjust before modeling. |

Wait for the user's reply on any missing required item (especially **Reference Dimension**) before building the family.

---

## Phase 1: Connect to Revit & Inspect Environment

1. **Pin & Verify Revit Target:**
   - Call `revit_list_available_targets`, pin the intended instance with `revit_switch_target(version="pid:<n>", verify=true)`, and call `revit_health(check_updates=true)` once.
   - Call `revit_get_document_state(scope="active")` to confirm units and active document state.
2. **Single Read-Only Environment Inspection (`revit_send_code_to_revit`):**
   - Resolve `app.Application.FamilyTemplatePath` dynamically and locate the best matching `.rft` template for the requested category (preferring the project's unit system: Metric vs. Imperial; falling back gracefully to `Metric Generic Model.rft` / `Generic Model.rft` if a category template is absent, then reassigning `famDoc.OwnerFamily.FamilyCategoryId` inside the family).
   - List available `Level`s in the active project (for placement at `Z = 0` or requested level).
   - Query installed Autodesk Appearance Assets (`app.Application.GetAssets(AssetType.Appearance)`) matching the requested material families (wood, fabric, metal, stone, glass) and inspect their `BaseSchema`, `keyword`, and connected bitmap filenames so realistic textures are selected deliberately rather than guessed.

---

## Phase 2: Analyze Reference Image & Proportions

1. Inspect the uploaded reference image carefully (use `read_file(ImageOptions={MediaResolution: "high"})` if reading from disk).
2. Decompose the object into logical **material & sculptural components** (for example, on a lounge chair: continuous sculpted upholstered shell, nested curved seat cushion, and sculpted timber base with tapered splayed legs + arched apron rails).
3. Establish a clean **Revit Family Coordinate System**:
   - Origin `(0, 0, 0)` at the footprint center on `Ref. Level` (`Z = 0`).
   - Front faces `-Y`, Back extends toward `+Y`, Left/Right symmetric across `X = 0` (when symmetric).
4. **Scale Every Landmark to the User's Reference Dimension:**
   - Lock the exact anchor coordinate first (e.g., seat cushion crown `Z = 500.0 mm`, or overall top `Z = H_ref`).
   - Derive overall width, overall depth, overall height, member thicknesses, recline/splay angles, curve radii, and secondary details proportionally from the image silhouette relative to that anchor.
   - Check internal clearances mathematically before coding: ensure nested parts (cushions, inserts) stay strictly inside outer shell envelopes, and ensure structural supports (legs, rails, brackets) embed cleanly inside the solid wall thickness of supported shells without poking through inner faces or leaving air gaps.

---

## Phase 3: Build Smooth Organic Loadable Family (`.rfa`)

See [references/revit-nurbs-family-patterns.md](./references/revit-nurbs-family-patterns.md) for copy-ready C# patterns, Revit API lofting rules, appearance asset customization, and critical gotchas.

### Core Geometry Rules (No Boxy Primitives, No Faceted Meshes)
1. **Use `FreeFormElement` + `GeometryCreationUtilities.CreateLoftGeometry` (Never `DirectShape` or `TessellatedShapeBuilder`):**
   - `DirectShape` does **not** support associating `BuiltInParameter.MATERIAL_ID_PARAM` to a `FamilyParameter` — always use `FreeFormElement.Create(famDoc, solid)` inside the `.rft` family document so materials are truly parametric.
   - `TessellatedShapeBuilder` creates faceted meshes with dense visible triangulation edges in Shaded and Hidden Line views. `CreateLoftGeometry` builds **pure analytical NURBS solids** (typically 4–6 faces per component) that render smoothly in Realistic, Shaded, Consistent Colors, and Hidden Line views.
2. **Planar 4-Curve or 2-Arc Loft Profiles:**
   - Every `CurveLoop` passed to `CreateLoftGeometry` **must be strictly planar** (tilted/rotating section planes perpendicular to the symmetry plane are supported as long as adjacent planes never intersect inside the profile).
   - Never pass a single closed periodic `HermiteSpline` (it fails in `CreateLoftGeometry`), and **never pass normalized unit vectors to `HermiteSplineTangents`** (Revit interprets tangents as unnormalized velocity vectors in feet, causing 300 mm self-intersecting end-curls). Use natural `HermiteSpline.Create(pts, false)` instead.
   - For thick organic shells, cushions, and rounded rails, split each profile into **4 matching feature curves** `[InnerFaceSpline, RightRimArc, OuterFaceSpline, LeftRimArc]` — this eliminates centerline seams, locks parameter alignment across all stations, and guarantees rounded edges everywhere.
   - For circular/elliptical tapered elements (legs, rods, stems), slice horizontally on **`Z = const` planes** using 2-curve `Arc` or `Ellipse` loops so floor feet sit **100% flush on `Z = 0`**.
3. **Smooth Sculpted Transitions & Joinery:**
   - For sweeping multi-zone shells (e.g., seat bowl transitioning through flared armrests into a reclined high back), verify that rim coordinates and silhouette slopes (`dZ/dY`) progress monotonically with zero convex bumps or inward shelf pinches.
   - Taper end stations cleanly for plush rounded bullnose edges; fade local surface details (such as stitched creases) smoothly to `0` at edges (`(1 - u^2)^1.4`) so outer silhouettes stay smooth.
   - For rails/stretchers joining splayed legs, compute leg axis positions dynamically at `zMid` and tilt each rail's end cross-section plane coaxially with the splayed leg axis (staying orthogonal to the rail thickness axis) so joints merge seamlessly with zero overhanging vertical flaps.
   - Attempt progressive `BooleanOperationsUtils.ExecuteBooleanOperation(..., Union)` to combine multi-part same-material sub-frames into unified solids, with graceful fallback to clean overlapping `FreeFormElement`s bound to the same material parameter.

### Parametric Materials & Realistic Assets
1. Inside `famDoc` (wrapped in a `Transaction` with `RvtMcp.Plugin.SafeFailuresPreprocessor`), create a named `FamilyType` (e.g., `Standard - <RefDim>`).
2. Create dedicated Revit `Material` elements for each material zone with **both**:
   - Calibrated **Shading** `Color`, `Shininess`, `Smoothness` (`UseRenderAppearanceForShading = false` when needed for crisp shaded clarity).
   - Customized **Appearance Asset** (`AppearanceAssetElement.Create` + `AppearanceAssetEditScope`) duplicated from installed Autodesk library assets (preferring fine carpentry wood textures over plank flooring bitmaps, and fine woven fabrics with calibrated `generic_diffuse`, `generic_diffuse_image_fade`, `common_Tint_color`, `generic_bump_amount`, and `texture_RealWorldScaleX/Y`).
3. Add a `FamilyParameter` (`GroupTypeId.Materials`, `SpecTypeId.Reference.Material`) for each material zone, assign its default material on the active type, and bind every `FreeFormElement`'s `BuiltInParameter.MATERIAL_ID_PARAM` via `FamilyManager.AssociateElementParameterToFamilyParameter`.
4. Add a clean reference length parameter recording the user's governing reference dimension (e.g., `Seat Height` = confirmed value), enable `FAMILY_ALWAYS_VERTICAL` where appropriate, commit, and save the `.rfa`.
   - **Safe SaveAs Handling:** During visual refinement iterations, write intermediate drafts to `<Artifact Directory Path>/scratch/<FamilyName>_vN.rfa` with `OverwriteExistingFile = false` (avoiding `rvt-mcp`'s `SaveAs` overwrite prompt/block and protecting any pre-existing user files), or only remove a draft `.rfa` created earlier in the **same session** before writing the final `.rfa` to the user's workspace folder. Never overwrite or delete pre-existing user files without explicit confirmation.

---

## Phase 4: Load, Place & Verify Parametric Materials

1. Load the saved `.rfa` into the active project via `activeDoc.LoadFamily(path, overwriteOptions, out fam)` (inside a `Transaction` using `SafeFailuresPreprocessor`), activate the `FamilySymbol`, and place a `FamilyInstance` at the confirmed coordinates and `Level` (default `(0, 0, 0)` on `Level 1`).
   - *Note:* When reloading a revised `.rfa` into a project that already contains a Material of the same name from an earlier draft, Revit preserves the project's existing Material definition unless you also sync the updated `AppearanceAssetElement` / `Color` in the project document (or use clean versioning during drafts).
2. **Mandatory Live Parametric Material Verification (Rolled Back):**
   - Inside a temporary `Transaction` that is **always rolled back**, swap every exposed Material parameter on `inst.Symbol` to a test material, call `activeDoc.Regenerate()`, traverse `inst.get_Geometry(...)`, and assert that **100% of solid faces** updated to the swapped material ID.
3. Verify the placed instance's exact `LocationPoint`, `BoundingBoxXYZ` (`W x D x H`, `MinZ`), and exact governing reference dimension (e.g., cushion crown `Z` matches target within `±1 mm`).

---

## Phase 5: Mandatory Multi-Angle Visual QA & Iterative Refinement

**Never deliver after the first build without inspecting multi-angle renders.**

1. Inside a single **rolled-back** temporary `Transaction` (so no stray views pollute the project), create temporary `View3D` views with `OST_Levels` hidden and `ViewDetailLevel.Fine`, and export **5 studio inspection PNGs** into `<Artifact Directory Path>/scratch/<family>_vN/`:
   - `01_hero_realistic` — Perspective 3/4 view matching the **exact camera angle and eye level** of the user's reference photo (`DisplayStyle.Realistic`)
   - `02_hero_shaded` — Same hero 3/4 view in `DisplayStyle.ShadingWithEdges` (verifies clean NURBS edge topology and zero facet spiderwebs)
   - `03_side_ortho` — Orthographic side elevation (`DisplayStyle.Realistic`)
   - `04_front_ortho` — Orthographic front elevation (`DisplayStyle.Realistic`)
   - `05_rear34` — Perspective rear 3/4 view (`DisplayStyle.Realistic`)
2. Read **all 5 PNGs** via `read_file` and compare them critically side-by-side against the user's reference image. Check explicitly for:
   - Overall proportion accuracy relative to the user's reference dimension
   - Silhouette smoothness (no convex bumps, shelf notches, pointy corners, or pinched waists)
   - Zero internal component poke-through (e.g., cushions or inserts breaching the rear/side shell)
   - Flush floor contact (`MinZ = 0.0 mm`) and clean hidden/buried support tops (no flat leg caps peeking outside curved shells, no dangling rail ends or vertical steps)
   - Authentic material color, grain/weave scale, and shading tone
3. Fix **every** defect found, rebuild and reload the `.rfa` (updating the existing placed instance in-place without leaving duplicate instances), and re-capture all 5 angles until every angle is spotless.

---

## Phase 6: Final View Framing, Revit Report & User Summary

1. Frame the active 3D view nicely onto the placed instance in `Realistic` / `Fine` mode (e.g., via `revit_set_view_style` + `revit_set_view_orientation`).
2. Call `revit_report_task_result` **once** with `outcome: "completed"`, a concise summary of the created family, verified dimensions, parametric materials, and a clickable `[Family Name](revit:<placedInstanceId>)` link.
3. Present a concise summary to the user with:
   - Clickable file link to the saved `.rfa`
   - Placed instance Element ID, coordinates, and host level
   - Verified dimensions table (anchored to the user's reference dimension)
   - Parametric material parameter names, default materials, and live-swap verification status
   - Clickable links to the final verified studio capture PNGs
   - Reminder if the active Revit project document has unsaved changes.
