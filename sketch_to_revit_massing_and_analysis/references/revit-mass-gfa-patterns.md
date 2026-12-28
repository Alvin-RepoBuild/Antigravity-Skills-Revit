# Revit API Patterns: Massing, Levels, Site Boundary & Exact GFA (`rvt-mcp`)

Copy-ready C# helpers and verified Revit 2022–2027 API gotchas for `revit_send_code_to_revit`.

---

## Critical Revit API Gotchas

1. **Always attach `SafeFailuresPreprocessor` on writes:**
   ```csharp
   var fho = tx.GetFailureHandlingOptions();
   fho.SetFailuresPreprocessor(new RvtMcp.Plugin.SafeFailuresPreprocessor());
   tx.SetFailureHandlingOptions(fho);
   ```
2. **Avoid `Newtonsoft.Json` in `revit_send_code_to_revit` scripts:**
   Third-party plugins (e.g., ArgusPlugin) can bundle conflicting `Newtonsoft.Json` assemblies (`CS0433`). Use `System.Text.Json.JsonSerializer` instead.
3. **Revit 2024–2027 `BuiltInParameter` underlying type is `long` (`Int64`):**
   Use `ElementId.Value` (`long`) and cast `(BuiltInParameter)id` with `long`, never `(int)id`.
4. **No public `PropertyLine.Create(...)` in Revit API:**
   Create a custom `OST_Lines` subcategory (`Site Boundary`, `Dash dot dot` pattern, lineweight `5`, `RGB(0, 128, 64)`) and draw closed `ModelCurve` lines on Level 1 (`Z = 0`).
5. **Show Mass visibility requires BOTH document override and view category:**
   - Global: `doc.MassDisplayTemporaryOverride = MassDisplayTemporaryOverrideType.ShowMassFormAndFloors;`
   - View-local: `view3d.SetCategoryHidden(new ElementId(BuiltInCategory.OST_Mass), false);`
6. **Prevent Boolean Union tangency failures on touching solids:**
   - Overlap internal junctions by `0.15–0.25 m` inside the core.
   - Avoid razor-sharp zero-thickness triangular tips meeting another face; give tapered wedge ends a `0.20–0.25 m` minimum thickness.
   - Always check `merged != null && merged.Volume > 1e-6` and log any fallback solids.
7. **Reuse existing `DirectShape` on refinement runs:**
   Query by `Name` and call `ds.SetShape(...)` in-place to preserve the element's `ElementId` across visual QA iterations.

---

## Reusable C# Helpers

### Unit Conversion & Solid Builders
```csharp
double M(double meters) => UnitUtils.ConvertToInternalUnits(meters, UnitTypeId.Meters);
double FromFt(double ft) => UnitUtils.ConvertFromInternalUnits(ft, UnitTypeId.Meters);

CurveLoop MakeXYLoop(params (double x, double y)[] pts)
{
    var loop = new CurveLoop();
    for (int i = 0; i < pts.Length; i++)
    {
        var a = pts[i];
        var b = pts[(i + 1) % pts.Length];
        loop.Append(Line.CreateBound(new XYZ(M(a.x), M(a.y), 0), new XYZ(M(b.x), M(b.y), 0)));
    }
    return loop;
}

Solid ExtrudeZ(IList<CurveLoop> loopsAtZero, double z0, double z1, SolidOptions opts)
{
    var shifted = new List<CurveLoop>();
    var tr = Transform.CreateTranslation(new XYZ(0, 0, M(z0)));
    foreach (var l in loopsAtZero) shifted.Add(CurveLoop.CreateViaTransform(l, tr));
    return GeometryCreationUtilities.CreateExtrusionGeometry(shifted, XYZ.BasisZ, M(z1 - z0), opts);
}

Solid Box(double x0, double x1, double y0, double y1, double z0, double z1, SolidOptions opts)
    => ExtrudeZ(new List<CurveLoop> { MakeXYLoop((x0, y0), (x1, y0), (x1, y1), (x0, y1)) }, z0, z1, opts);

// Ideal for chamfers, cantilevers, and mono-pitch roofs extruded along Y:
Solid ExtrudeY_XZProfile(double y0, double y1, SolidOptions opts, params (double x, double z)[] pts)
{
    var loop = new CurveLoop();
    for (int i = 0; i < pts.Length; i++)
    {
        var a = pts[i];
        var b = pts[(i + 1) % pts.Length];
        loop.Append(Line.CreateBound(new XYZ(M(a.x), M(y0), M(a.z)), new XYZ(M(b.x), M(y0), M(b.z))));
    }
    return GeometryCreationUtilities.CreateExtrusionGeometry(new List<CurveLoop> { loop }, XYZ.BasisY, M(y1 - y0), opts);
}

// Ideal for roofs sloping in Y extruded along X (e.g., angled pavilion cutter):
Solid ExtrudeX_YZProfile(double x0, double x1, SolidOptions opts, params (double y, double z)[] pts)
{
    var loop = new CurveLoop();
    for (int i = 0; i < pts.Length; i++)
    {
        var a = pts[i];
        var b = pts[(i + 1) % pts.Length];
        loop.Append(Line.CreateBound(new XYZ(M(x0), M(a.y), M(a.z)), new XYZ(M(x0), M(b.y), M(b.z))));
    }
    return GeometryCreationUtilities.CreateExtrusionGeometry(new List<CurveLoop> { loop }, XYZ.BasisX, M(x1 - x0), opts);
}
```

### Site Boundary Line Style & Rectangle on Level 1
```csharp
Category linesCat = doc.Settings.Categories.get_Item(BuiltInCategory.OST_Lines);
Category siteSubCat = linesCat.SubCategories.Contains("Site Boundary")
    ? linesCat.SubCategories.get_Item("Site Boundary")
    : doc.Settings.Categories.NewSubcategory(linesCat, "Site Boundary");
siteSubCat.LineColor = new Color(0, 128, 64);
siteSubCat.SetLineWeight(5, GraphicsStyleType.Projection);

var pat = new FilteredElementCollector(doc).OfClass(typeof(LinePatternElement)).Cast<LinePatternElement>()
    .FirstOrDefault(lp => lp.Name == "Dash dot dot" || lp.Name == "Dash dot");
if (pat != null) siteSubCat.SetLinePatternId(pat.Id, GraphicsStyleType.Projection);
GraphicsStyle siteStyle = siteSubCat.GetGraphicsStyle(GraphicsStyleType.Projection);

var sketchPlane = SketchPlane.Create(doc, Plane.CreateByNormalAndOrigin(XYZ.BasisZ, XYZ.Zero));
// Create 4 ModelCurves from (x0,y0,0) -> (x0+W,y0,0) -> (x0+W,y0+D,0) -> (x0,y0+D,0) and assign mc.LineStyle = siteStyle;
```

### Exact Non-Overlapping Per-Level GFA Slicer (Read-Only, Zero Transaction Needed)
```csharp
// 1. Collect all non-empty solids from the OST_Mass DirectShape and union in memory (zero double-counting)
var solids = new List<Solid>();
foreach (GeometryObject obj in ds.get_Geometry(new Options { DetailLevel = ViewDetailLevel.Fine }))
    if (obj is Solid s && s.Volume > 1e-6) solids.Add(s);

Solid unionSolid = solids[0];
for (int i = 1; i < solids.Count; i++)
    unionSolid = BooleanOperationsUtils.ExecuteBooleanOperation(unionSolid, solids[i], BooleanOperationsType.Union);

// 2. For each level L1..LN, intersect with a 4mm horizontal wafer at Z_level + 2mm:
double epsM = 0.002, dhM = 0.004;
double zBotFt = lvl.Elevation + M(epsM);
Solid wafer = GeometryCreationUtilities.CreateExtrusionGeometry(
    new List<CurveLoop> { MakeSliceLoop(minX - 5, maxX + 5, minY - 5, maxY + 5, zBotFt) },
    XYZ.BasisZ, M(dhM));
Solid inter = BooleanOperationsUtils.ExecuteBooleanOperation(unionSolid, wafer, BooleanOperationsType.Intersect);

// 3. Sum exact bottom planar face area (normal ≈ -Z at zBotFt) & cross-check against inter.Volume / dhM:
double faceAreaSqM = 0.0;
if (inter != null && inter.Volume > 1e-12)
{
    foreach (Face f in inter.Faces)
    {
        if (f is PlanarFace pf && pf.FaceNormal.IsAlmostEqualTo(-XYZ.BasisZ, 1e-4)
            && Math.Abs(pf.Origin.Z - zBotFt) < M(0.0005))
        {
            faceAreaSqM += UnitUtils.ConvertFromInternalUnits(pf.Area, UnitTypeId.SquareMeters);
        }
    }
}
// Also sample at lvl.Elevation + M(1.5) to detect sloped roofs / reduced-headroom zones!
```
