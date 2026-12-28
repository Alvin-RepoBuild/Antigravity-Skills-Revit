# Antigravity + Revit MCP Skills (Agentic BIM Workflows)

A collection of reusable `SKILL.md` workflows connecting **Google Antigravity** to **Autodesk Revit** through **[BIMwright `rvt-mcp`](https://github.com/bimwright/rvt-mcp)**, turning hand sketches and reference images into native Revit geometry, analyses, families, and 2D drafting views.

Instead of stopping at text-based answers, these skills instruct an AI agent to execute **Revit .NET API** operations locally via `rvt-mcp`, inspect its own generated views visually, and package repeatable AEC tasks into portable skill folders.

---

## Repository Structure

```text
.
├── sketch_to_revit_massing_and_analysis/
│   └── SKILL.md
├── image-to-revit-family/
│   └── SKILL.md
├── sketch-to-revit-drafting-view/
│   └── SKILL.md
└── README.md
```

*(If any skill folder includes supporting `references/`, `scripts/`, or `assets/` subfolders, keep them inside that same skill folder.)*

---

## The 3 AI-BIM Use Cases

### 1. Concept-to-Analysis (`sketch_to_revit_massing_and_analysis`)
Turns an architectural concept hand sketch into a 3D massing study inside Revit, followed by automated area quantification and solar shadow analysis.

* **Input:** A hand-drawn building/massing sketch plus target site dimensions, level counts, or floor-to-floor heights.
* **Step 1 — Sketch to Revit Massing:** Reads the sketch geometry and proportions, sets up project levels, defines the site boundary envelope, and builds a 3D Revit massing element (such as stepped podium and tower volumes) in a dedicated 3D view.
* **Step 2 — Automated Area Extraction per Level:** Computes and outputs a structured floor-by-floor GFA breakdown (level elevations, floor areas, podium vs. tower totals, site coverage, and gross plot ratio / FAR).
* **Step 3 — Sun Path & Solar Analysis:** Runs an hourly sunrise-to-sunset sun path study (typically 6:00 AM–6:00 PM), logs solar altitude, azimuth, and cast shadow area telemetry, captures hourly PNG view frames, and can compile them into a contact sheet grid, animated GIF, or MP4 study.
* **Output:** Native Revit levels and massing geometry, tabular area metrics, hourly shadow telemetry, and exported visual sun path studies.

### 2. Image-to-Family Automation (`image-to-revit-family`)
Accelerates Revit content creation by converting a single reference image or product photo into a loadable, parametric Revit family (`.rfa`).

* **Input:** A reference photo or product image (such as furniture, seating, or custom fixtures) and optional target dimensions or category.
* **Workflow:**
  1. Analyzes proportions, silhouette, parts, and visible material finishes from the reference image.
  2. Builds native 3D family geometry (such as extruded/FreeForm solids and support framing) in the Revit Family Editor via the .NET API.
  3. Sets up Type Parameters for materials and finishes (such as upholstery/fabric and timber/metal base materials with appearance assets).
  4. Captures multi-angle verification views (front, side, top, and shaded 3D perspectives) to inspect proportions and alignment before saving.
* **Output:** A native loadable Revit family (`.rfa`) with configurable material parameters, ready to review and load into a project.

### 3. Sketch-to-Drafting View Automation (`sketch-to-revit-drafting-view`)
Streamlines 2D construction documentation by converting hand-drawn detail sketches into scaled Revit Drafting Views—packaged as a reusable skill for repeatable use.

* **Input:** One or more hand-drawn architectural section, plan, or construction detail sketches.
* **Workflow:**
  1. Creates a new Drafting View (`ViewDrafting`) named and scaled to match the sketch (defaulting to `1:10` if unspecified).
  2. Works in millimeters (converting internally to Revit decimal feet: `mm / 304.8`) and reconstructs geometry using Detail Lines with graphic hierarchy—**Heavy** for cut outlines, **Medium** for primary edges, **Thin** for secondary/break lines, and **Hidden** for concealed elements or membranes.
  3. Creates Filled Regions with matching hatch patterns for sectioned materials (concrete, masonry/brick, timber, earth/rubble, plasterboard) and continuous Detail Line loops for batt insulation.
  4. Places Text Notes with clean, non-overlapping leaders preserving the sketch's wording, alongside linear dimensions, FFL/datum markers, and slope/fall arrows.
  5. Captures view screenshots to review alignment and overlapping annotations before finishing.
* **Output:** Scaled 2D Revit Drafting Views containing native Detail Lines, Filled Regions, Text Notes, Dimensions, and a summary of view names, scales, and element counts.

---

## Prerequisites

* **Operating System:** Windows 10/11 (required for Autodesk Revit desktop and `rvt-mcp`).
* **Autodesk Revit:** 2022–2027 *(tested in Revit 2026)*.
* **Google Antigravity:** Desktop App, IDE, or CLI with a multimodal model capable of vision and tool calling (such as Neon set to **High** or **Extra High**).
* **BIMwright `rvt-mcp`:** Local .NET MCP gateway for Revit (`https://github.com/bimwright/rvt-mcp`, Apache-2.0).
* **Optional (Use Case 1 animations):** Python `Pillow` and/or `ffmpeg` on `PATH` if stitching exported sun path PNGs into GIF/MP4 animations.

---

## Installation

### Step 1 — Install BIMwright `rvt-mcp`

Pick **one** method below:

* **Option A — Agent-Assisted Install (Easiest):** Paste this prompt into Antigravity (with local terminal access enabled):
  ```text
  Check the current version of Revit in this PC and install the BIMwright rvt-mcp latest release for me.
  ```
* **Option B — Windows Setup Installer (`.exe`, v2.6.1+):** Close Revit, download `RvtMcp.Setup-<version>-win-x64.exe` (and its `.sha256` checksum) from [BIMwright `rvt-mcp` Releases](https://github.com/bimwright/rvt-mcp/releases), run it, select your Revit version(s) and **Antigravity**, and click **Install**.
* **Option C — PowerShell Setup ZIP:** Follow the official [`rvt-mcp` install guide](https://github.com/bimwright/rvt-mcp/blob/master/docs/install.md).

**Verify the Connection:** Restart Antigravity, open a test model in Revit, confirm **Add-Ins → RvtMcp** is toggled **ON**, and ask Antigravity to run `revit_get_current_view_info`.

### Step 2 — Install These Skills in Antigravity

1. At the top of this GitHub repository, click the green **Code** button and select **Download ZIP** (or clone this repo with Git).
2. Extract the ZIP folder on your PC.
3. Copy the three individual skill folders (`sketch_to_revit_massing_and_analysis`, `image-to-revit-family`, and `sketch-to-revit-drafting-view`) directly into one of Antigravity's `skills` directories so each `SKILL.md` sits one level deep (`skills/<skill-folder>/SKILL.md`):

| Scope | Windows Path | macOS / Linux Path |
| --- | --- | --- |
| **Global (all workspaces)** | `%USERPROFILE%\.gemini\config\skills\<skill-folder>\` | `~/.gemini/config/skills/<skill-folder>/` |
| **Workspace (one project)** | `<workspace>\.agents\skills\<skill-folder>\` | `<workspace>/.agents/skills/<skill-folder>/` |

*(Do not nest the outer repository folder inside `skills/`.)*

### Step 3 — Verify Skills Are Loaded

Start a **new conversation** in Antigravity (or restart the app) and ask:

```text
What skills do you have?
```

Confirm all three skills appear with their names and descriptions.

---

## How to Use

Open a **blank or sandbox copy** of a Revit project or family, confirm **Add-Ins → RvtMcp** is **ON**, attach your sketch or image in Antigravity, and run a prompt like the examples below:

* **Concept-to-Analysis (`sketch_to_revit_massing_and_analysis`):**
  > Using the `sketch_to_revit_massing_and_analysis` skill, build a Revit massing element from this sketch on an 80m × 80m site boundary with 15 levels. Then extract the floor area per level and run an hourly sunrise-to-sunset sun path solar analysis with exported PNG frames and an MP4/GIF study.
* **Image-to-Family (`image-to-revit-family`):**
  > Using the `image-to-revit-family` skill, create a native parametric Revit furniture family (`.rfa`) from this reference image. Set up material type parameters and verify proportions using multi-angle captured views.
* **Sketch-to-Drafting View (`sketch-to-revit-drafting-view`):**
  > Using the `sketch-to-revit-drafting-view` skill, convert the attached sketch into a clean 2D Revit Drafting View matching the title and scale on the sketch, with appropriate line styles, filled regions, leaders, dimensions, and datum notes.

---

## Important Notes

* **Test on a copy first:** These workflows execute C# scripts locally inside Revit through `rvt-mcp`. Run them on a sandbox `.rvt`/`.rfa` file before touching live project models.
* **QA is still required:** Generated massing, families, dimensions, and annotations are first-pass drafts—verify geometry tolerances, material specs, hatch patterns, coordination, and local code compliance before issuing.
* **Template dependencies:** Line styles, fill patterns, text types, and dimension styles vary across Revit templates. Review outputs against your standard view templates.
* **Inspect before running:** Always review third-party `SKILL.md` files and bundled scripts before executing them on your workstation.

---

## Credits

* **MCP Gateway:** Powered by **[BIMwright `rvt-mcp`](https://github.com/bimwright/rvt-mcp)** (Apache-2.0 License).
* **Trademark Notice:** Autodesk and Revit are trademarks of Autodesk, Inc. Google Antigravity is a product of Google. This repository is an independent community workflow collection and is not affiliated with or endorsed by Autodesk, Google, or BIMwright.
