# Revit NURBS Family API Patterns (`image-to-revit-family`)

Copy-ready C# patterns and empirically verified Revit 2022–2027 API rules for building smooth organic loadable `.rfa` families via `rvt-mcp` (`revit_send_code_to_revit`).

---

## 1. Dynamic Family Template Resolution (Null-Safe & Locale-Safe)

Never hardcode a single English-only path without checking `app.Application.FamilyTemplatePath` and metric/imperial fallbacks:

```csharp
static string ResolveFamilyTemplate(Autodesk.Revit.ApplicationServices.Application rvApp,
    bool isMetric, params string[] preferredNames)
{
    string root = rvApp.FamilyTemplatePath;
    if (string.IsNullOrEmpty(root) || !Directory.Exists(root))
        throw new InvalidOperationException("Revit FamilyTemplatePath is not configured or does not exist.");

    var allRfts = Directory.GetFiles(root, "*.rft", SearchOption.AllDirectories);
    foreach (string pattern in preferredNames)
    {
        var hit = allRfts.FirstOrDefault(p =>
        {
            string fn = Path.GetFileName(p);
            bool nameMatch = fn.IndexOf(pattern, StringComparison.OrdinalIgnoreCase) >= 0;
            bool unitMatch = isMetric
                ? fn.StartsWith("Metric ", StringComparison.OrdinalIgnoreCase)
                : !fn.StartsWith("Metric ", StringComparison.OrdinalIgnoreCase);
            return nameMatch && unitMatch;
        });
        if (hit != null) return hit;
    }

    // Fallback to Generic Model in matching unit system, then any .rft
    string gm = isMetric ? "Metric Generic Model.rft" : "Generic Model.rft";
    return allRfts.FirstOrDefault(p => Path.GetFileName(p).Equals(gm, StringComparison.OrdinalIgnoreCase))
        ?? allRfts.FirstOrDefault(p => Path.GetFileName(p).IndexOf("Generic Model", StringComparison.OrdinalIgnoreCase) >= 0)
        ?? throw new FileNotFoundException($"No suitable .rft family template found under {root}");
}
```

If a category-specific `.rft` is unavailable and you fall back to `Generic Model`, reassign the family category inside the family transaction:

```csharp
famDoc.OwnerFamily.FamilyCategoryId = new ElementId(BuiltInCategory.OST_Furniture);
```

---

## 2. Smooth NURBS Lofting Rules (`GeometryCreationUtilities.CreateLoftGeometry`)

### Critical API Gotchas
1. **Planar Profiles Only:** Every `CurveLoop` passed to `CreateLoftGeometry` must satisfy `curveLoop.HasPlane() == true`. Rotating/tilted planes (e.g., rotating around the X-axis from seat bowl to reclined backrest) work smoothly as long as adjacent planes do not intersect inside the profile cross-section.
2. **Never Pass Single Closed Periodic Splines:** `HermiteSpline.Create(pts, true)` in a 1-curve `CurveLoop` fails in `CreateLoftGeometry`. Always use 2-curve (`Arc`/`Ellipse`) or 4-curve (`[InnerSpline, RightArc, OuterSpline, LeftArc]`) loops.
3. **Never Pass `.Normalize()` Unit Vectors to `HermiteSplineTangents`:** Revit expects unnormalized derivative vectors in internal **feet** (`1.0 ft = 304.8 mm`). Passing unit-length tangents on millimeter-scale furniture profiles causes huge 300 mm end loops and self-intersection failures. Prefer natural `HermiteSpline.Create(pts, false)` without forced unit tangents.
4. **4-Curve Feature-Locked Loops Eliminate Centerline Seams:** Building thick shells and cushions as `[InnerFace, RightRimArc, OuterFace, LeftRimArc]` keeps inner faces lofting cleanly to inner faces, outer faces to outer faces, and rounded rim arcs to rounded rim arcs — with zero seam lines down the center of symmetry.

### 4-Curve Thick Organic Shell Slice (Tilted Plane)

```csharp
const double MM = 1.0 / 304.8;

static CurveLoop BuildShellSlice(double yc, double zc, double angDeg,
    double w1, double w2, double w3, double s3, double thCenter, double thRim, double creaseDip)
{
    double rad = angDeg * Math.PI / 180.0;
    double uy = -Math.Sin(rad), uz = Math.Cos(rad);
    double s1 = 1.5, s2 = s3 * 0.23;
    double hHalfC = thCenter * 0.5, hHalfR = thRim * 0.5;
    double[] uHalf = { 0.0, 0.18, 0.36, 0.54, 0.72, 0.88, 1.0 };

    Func<double, (double x, double s, double nx, double ns, double tx, double ts)> evalMid = u =>
    {
        double om = 1.0 - u;
        double x = 3 * om * om * u * w1 + 3 * om * u * u * w2 + u * u * u * w3;
        double s = 3 * om * om * u * s1 + 3 * om * u * u * s2 + u * u * u * s3;
        double dx = 3 * om * om * w1 + 6 * om * u * (w2 - w1) + 3 * u * u * (w3 - w2);
        double ds = 3 * om * om * s1 + 6 * om * u * (s2 - s1) + 3 * u * u * (s3 - s2);
        double len = Math.Sqrt(dx * dx + ds * ds);
        return (x, s, -ds / len, dx / len, dx / len, ds / len);
    };
    Func<double, double, XYZ> P = (x, s) => new XYZ(x * MM, (yc + uy * s) * MM, (zc + uz * s) * MM);

    var innerPts = new List<XYZ>();
    var outerPts = new List<XYZ>();

    // Fade surface creases smoothly to 0 at edges so outer silhouette stays bump-free
    for (int i = uHalf.Length - 1; i >= 1; i--)
    {
        double u = uHalf[i]; var m = evalMid(u);
        double fade = Math.Pow(Math.Max(0.0, 1.0 - u * u), 1.4);
        double h = Math.Max(4.0, hHalfC + (hHalfR - hHalfC) * u * u - creaseDip * fade);
        innerPts.Add(P(-(m.x + m.nx * h), m.s + m.ns * h));
    }
    for (int i = 0; i < uHalf.Length; i++)
    {
        double u = uHalf[i]; var m = evalMid(u);
        double fade = Math.Pow(Math.Max(0.0, 1.0 - u * u), 1.4);
        double h = Math.Max(4.0, hHalfC + (hHalfR - hHalfC) * u * u - creaseDip * fade);
        innerPts.Add(P(i == 0 ? 0.0 : m.x + m.nx * h, m.s + m.ns * h));
    }
    for (int i = uHalf.Length - 1; i >= 0; i--)
    {
        double u = uHalf[i]; var m = evalMid(u);
        double h = hHalfC + (hHalfR - hHalfC) * u * u;
        outerPts.Add(P(i == 0 ? 0.0 : m.x - m.nx * h, m.s - m.ns * h));
    }
    for (int i = 1; i < uHalf.Length; i++)
    {
        double u = uHalf[i]; var m = evalMid(u);
        double h = hHalfC + (hHalfR - hHalfC) * u * u;
        outerPts.Add(P(-(m.x - m.nx * h), m.s - m.ns * h));
    }

    var m1 = evalMid(1.0);
    var cIn = HermiteSpline.Create(innerPts, false);
    var cOut = HermiteSpline.Create(outerPts, false);
    var cR = Arc.Create(innerPts.Last(), outerPts.First(), P(m1.x + m1.tx * hHalfR * 0.95, m1.s + m1.ts * hHalfR * 0.95));
    var cL = Arc.Create(outerPts.Last(), innerPts.First(), P(-(m1.x + m1.tx * hHalfR * 0.95), m1.s + m1.ts * hHalfR * 0.95));

    var cl = new CurveLoop();
    cl.Append(cIn); cl.Append(cR); cl.Append(cOut); cl.Append(cL);
    return cl;
}
```

### Horizontal-Sliced Tapered Splayed Leg (Flush Floor Foot at `Z = 0`)

```csharp
static CurveLoop MakeHorizontalEllipseLoop(double cx, double cy, double z, double rx, double ry)
{
    XYZ c = new XYZ(cx * MM, cy * MM, z * MM);
    var cl = new CurveLoop();
    if (Math.Abs(rx - ry) < 0.05)
    {
        cl.Append(Arc.Create(c, rx * MM, 0, Math.PI, XYZ.BasisX, XYZ.BasisY));
        cl.Append(Arc.Create(c, rx * MM, Math.PI, 2 * Math.PI, XYZ.BasisX, XYZ.BasisY));
    }
    else
    {
        cl.Append(Ellipse.CreateCurve(c, rx * MM, ry * MM, XYZ.BasisX, XYZ.BasisY, 0, Math.PI));
        cl.Append(Ellipse.CreateCurve(c, rx * MM, ry * MM, XYZ.BasisX, XYZ.BasisY, Math.PI, 2 * Math.PI));
    }
    return cl;
}
```

### Coaxial Rounded-Pill Rail Section (Flush Haunch Merge into Splayed Legs)

Tilt `axisV` smoothly into alignment with the splayed leg axis projected onto the plane perpendicular to `axisU`, and scale `halfV = halfH / axisV.Z` so vertical rail depth is preserved while both top and bottom ends terminate dead-on the splayed leg centerline:

```csharp
static CurveLoop MakePillLoop(XYZ center, XYZ axisU, XYZ axisV, double halfU, double halfV)
{
    double r = Math.Min(halfU * 0.92, halfV * 0.42);
    double straightV = Math.Max(2.0, halfV - r);
    double uInset = halfU - r * 0.25;
    XYZ P(double u, double v) => center + axisU * (u * MM) + axisV * (v * MM);

    var cl = new CurveLoop();
    cl.Append(Arc.Create(P(-uInset, straightV), P(uInset, straightV), P(0, halfV)));
    cl.Append(Arc.Create(P(uInset, straightV), P(uInset, -straightV), P(halfU, 0)));
    cl.Append(Arc.Create(P(uInset, -straightV), P(-uInset, -straightV), P(0, -halfV)));
    cl.Append(Arc.Create(P(-uInset, -straightV), P(-uInset, straightV), P(-halfU, 0)));
    return cl;
}
```

### Progressive Greedy Boolean Union (Safe Fallback)

```csharp
static List<Solid> TryUnifySolids(IList<Solid> parts)
{
    var result = new List<Solid>();
    Solid acc = parts[0];
    for (int i = 1; i < parts.Count; i++)
    {
        try { acc = BooleanOperationsUtils.ExecuteBooleanOperation(acc, parts[i], BooleanOperationsType.Union); }
        catch { result.Add(parts[i]); }
    }
    result.Insert(0, acc);
    return result;
}
```

---

## 3. Parametric Materials & Appearance Asset Customization

### Binding `FreeFormElement` to Family Material Parameters

```csharp
var fm = famDoc.FamilyManager;
if (fm.Types.Size == 0) fm.NewType("Standard");

FamilyParameter pMat = fm.AddParameter(
    "Primary Material",
    GroupTypeId.Materials,
    SpecTypeId.Reference.Material,
    isInstance: false);
fm.Set(pMat, material.Id);

var ffe = FreeFormElement.Create(famDoc, solid);
fm.AssociateElementParameterToFamilyParameter(
    ffe.get_Parameter(BuiltInParameter.MATERIAL_ID_PARAM),
    pMat);
```

### Customizing Installed Autodesk Appearance Assets (Null-Safe)

```csharp
static void SetBitmapScaleInches(Asset parentAsset, string propName, double scaleInches)
{
    var p = parentAsset.FindByName(propName);
    if (p != null && p.NumberOfConnectedProperties > 0)
    {
        if (p.GetConnectedProperty(0) is Asset bmp)
        {
            if (bmp.FindByName("texture_RealWorldScaleX") is AssetPropertyDistance sx) sx.Value = scaleInches;
            if (bmp.FindByName("texture_RealWorldScaleY") is AssetPropertyDistance sy) sy.Value = scaleInches;
        }
    }
}
```

Tips for realistic rendering in Revit:
- **Woven Fabric:** Duplicate a `GenericSchema` linen/tweed/canvas library asset (e.g., `Fabric-010`, `Fabric-009`, or `Fabric-004` discovered dynamically), blend `generic_diffuse` color with `generic_diffuse_image_fade` (`0.22–0.35`), enable `common_Tint_toggle` + `common_Tint_color`, keep `generic_glossiness` very low (`0.02–0.05`), and set `generic_bump_amount` (`0.45–0.70`) with `8 in` real-world weave scale.
- **Natural Timber / Oak:** Prefer fine carpentry straight-grain assets (e.g., `ACADGen-397` / Finish Carpentry White Oak discovered via keyword) over flooring-plank `HardwoodSchema` textures that can look blotchy on curved narrow legs; set `generic_glossiness` (`0.15–0.22`), light bump (`0.15–0.20`), and `16 in` scale.
- **Dual-Mode Shaded + Realistic:** Always set `mat.Color`, `mat.Shininess`, `mat.Smoothness`, and `mat.UseRenderAppearanceForShading = false` when you want predictable crisp colors in Shaded views alongside rich PBR textures in Realistic views.

---

## 4. Rolled-Back 5-Angle Studio Capture & Live Material Swap Test

### Rolled-Back 5-Angle Visual QA

Create temporary perspective/isometric `View3D` views inside a `Transaction`, hide `OST_Levels`, set `ViewDetailLevel.Fine`, orient via `ViewOrientation3D(eye, up, fwd)` (using `right = fwd.CrossProduct(XYZ.BasisZ).Normalize()`, `up = right.CrossProduct(fwd).Normalize()`), tighten perspective crop box (`~40%` width x `~66%` height), export via `doc.ExportImage(imgOpts)` to `<Artifact Directory Path>/scratch/`, and call **`tx.RollBack()`** so no temporary views remain in the project.

### Rolled-Back Live Parametric Material Verification

```csharp
using (var tx = new Transaction(activeDoc, "Verify Parametric Material Binding"))
{
    tx.Start();
    var inst = (FamilyInstance)activeDoc.GetElement(placedId);
    var sym = inst.Symbol;
    var testMat = new FilteredElementCollector(activeDoc).OfClass(typeof(Material)).Cast<Material>().First();
    foreach (string pname in new[] { "Seat Fabric Material", "Base Material" })
    {
        var p = sym.LookupParameter(pname);
        if (p == null || p.IsReadOnly || !p.Set(testMat.Id))
            throw new Exception($"Material parameter '{pname}' is not writable.");
    }
    activeDoc.Regenerate();

    var faceMats = new HashSet<long>();
    foreach (var obj in inst.get_Geometry(new Options()))
        if (obj is GeometryInstance gi)
            foreach (var g in gi.GetInstanceGeometry())
                if (g is Solid s && s.Volume > 1e-6)
                    foreach (Face f in s.Faces) faceMats.Add(f.MaterialElementId.Value);

    bool allUpdated = faceMats.Count == 1 && faceMats.Contains(testMat.Id.Value);
    tx.RollBack();
}
```
