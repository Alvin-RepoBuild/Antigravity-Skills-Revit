# Revit API Patterns & Gotchas for 2D Drafting Views (`rvt-mcp`)

Reference C# helpers for `revit_send_code_to_revit` when constructing millimeter Drafting Views in Revit 2022–2027.

---

## Critical Revit API Gotchas

1. **`TextNote.Create` width is in PAPER (sheet) feet, not model feet**
   - Passing `modelWidthMm / 304.8` makes the text box `view.Scale` times too wide, causing `TNLT_STRAIGHT_R` leaders to anchor far off to the right and shoot back across the drawing.
   - Always convert model width to paper feet: `(modelWidthMm / (double)view.Scale) * MM`, or omit the `width` overload for single-line / manually wrapped text.
2. **Misspelled enum `LeaderAtachement` (single `t`)**
   - Use `LeaderAtachement.TopLine` / `LeaderAtachement.Midpoint` (not `LeaderAttachment`).
3. **No `Math.Hypot` in .NET Framework / Revit scripting context**
   - Use `Math.Sqrt((x2 - x1) * (x2 - x1) + (y2 - y1) * (y2 - y1))`.
4. **Dimension tick pen parameter name**
   - Use `BuiltInParameter.TICK_MARK_PEN` (not `DIM_STYLE_TICK_MARK_PEN`) and `BuiltInParameter.LINE_PEN`.
5. **Deleting an active Drafting View fails**
   - Revit throws `ElementId cannot be deleted` if a script deletes the currently active view. Always call `revit_activate_view` on a different view before replacing an existing view by name.
6. **Short concealed elements look solid with default `Hidden` pattern**
   - At `1:20`, default `Hidden` dash lengths (~3 mm on sheet = 60 mm model) make a `100 mm` embedment look almost solid. Create a custom `Hidden - Fine` `LinePattern` (`1.5 mm` Dash / `1.0 mm` Space on sheet) and assign it to the `Hidden` line style.
7. **Always attach `SafeFailuresPreprocessor`**
   - Wrap all writes in a `Transaction` with `fho.SetFailuresPreprocessor(new RvtMcp.Plugin.SafeFailuresPreprocessor())`.

---

## Reusable Helper Snippets

### Millimeter Coordinate Helper
```csharp
const double MM = 1.0 / 304.8;
Func<double, double, XYZ> P = (x, y) => new XYZ(x * MM, y * MM, 0);
```

### Ensure Custom Line Style + Fine Hidden Pattern
```csharp
Func<string, int, ElementId, Color, GraphicsStyle> EnsureLineStyle = (name, weight, patternId, color) => {
    var linesCat = doc.Settings.Categories.get_Item(BuiltInCategory.OST_Lines);
    Category sub = null;
    foreach (Category c in linesCat.SubCategories)
        if (c.Name == name) { sub = c; break; }
    if (sub == null)
        sub = doc.Settings.Categories.NewSubcategory(linesCat, name);
    sub.SetLineWeight(weight, GraphicsStyleType.Projection);
    sub.LineColor = color;
    sub.SetLinePatternId(
        patternId != null && patternId != ElementId.InvalidElementId
            ? patternId
            : LinePatternElement.GetSolidPatternId(),
        GraphicsStyleType.Projection);
    return sub.GetGraphicsStyle(GraphicsStyleType.Projection);
};

// Fine hidden dash pattern (1.5mm dash / 1.0mm space on sheet)
var fineHiddenPat = new FilteredElementCollector(doc)
    .OfClass(typeof(LinePatternElement)).Cast<LinePatternElement>()
    .FirstOrDefault(p => p.Name == "Hidden - Fine");
if (fineHiddenPat == null)
{
    var lp = new LinePattern("Hidden - Fine");
    lp.SetSegments(new List<LinePatternSegment> {
        new LinePatternSegment(LinePatternSegmentType.Dash, 1.5 * MM),
        new LinePatternSegment(LinePatternSegmentType.Space, 1.0 * MM)
    });
    fineHiddenPat = LinePatternElement.Create(doc, lp);
}
```

### Ensure FilledRegionType
```csharp
Func<string, ElementId, Color, bool, FilledRegionType> EnsureFilledRegionType = (name, patternId, color, isMasking) => {
    var existing = new FilteredElementCollector(doc)
        .OfClass(typeof(FilledRegionType)).Cast<FilledRegionType>()
        .FirstOrDefault(f => f.Name == name);
    if (existing != null) return existing;
    var baseType = new FilteredElementCollector(doc)
        .OfClass(typeof(FilledRegionType)).Cast<FilledRegionType>().First();
    var dup = baseType.Duplicate(name) as FilledRegionType;
    dup.ForegroundPatternId = patternId;
    dup.ForegroundPatternColor = color;
    dup.BackgroundPatternId = ElementId.InvalidElementId;
    dup.IsMasking = isMasking;
    return dup;
};
```

### Ensure Transparent TextNoteType & Fine Diagonal DimensionType
```csharp
Func<string, double, bool, ElementId, TextNoteType> EnsureTextNoteType = (name, sizeMm, bold, arrowId) => {
    var existing = new FilteredElementCollector(doc)
        .OfClass(typeof(TextNoteType)).Cast<TextNoteType>()
        .FirstOrDefault(t => t.Name == name);
    if (existing != null) return existing;
    var baseType = new FilteredElementCollector(doc)
        .OfClass(typeof(TextNoteType)).Cast<TextNoteType>().First();
    var dup = baseType.Duplicate(name) as TextNoteType;
    dup.get_Parameter(BuiltInParameter.TEXT_SIZE)?.Set(sizeMm * MM);
    dup.get_Parameter(BuiltInParameter.TEXT_FONT)?.Set("Arial");
    dup.get_Parameter(BuiltInParameter.TEXT_STYLE_BOLD)?.Set(bold ? 1 : 0);
    dup.get_Parameter(BuiltInParameter.TEXT_BACKGROUND)?.Set(1); // Transparent
    if (arrowId != null && arrowId != ElementId.InvalidElementId)
        dup.get_Parameter(BuiltInParameter.LEADER_ARROWHEAD)?.Set(arrowId);
    dup.get_Parameter(BuiltInParameter.LEADER_OFFSET_SHEET)?.Set(1.5 * MM);
    return dup;
};

var dimType = new FilteredElementCollector(doc)
    .OfClass(typeof(DimensionType)).Cast<DimensionType>()
    .FirstOrDefault(d => d.StyleType == DimensionStyleType.Linear && d.Name == "Diagonal - Fine");
if (dimType == null)
{
    var baseDim = new FilteredElementCollector(doc)
        .OfClass(typeof(DimensionType)).Cast<DimensionType>()
        .FirstOrDefault(d => d.StyleType == DimensionStyleType.Linear && d.Name == "Diagonal")
        ?? new FilteredElementCollector(doc).OfClass(typeof(DimensionType)).Cast<DimensionType>()
            .First(d => d.StyleType == DimensionStyleType.Linear);
    dimType = baseDim.Duplicate("Diagonal - Fine") as DimensionType;
    dimType.get_Parameter(BuiltInParameter.TICK_MARK_PEN)?.Set(2);
    dimType.get_Parameter(BuiltInParameter.LINE_PEN)?.Set(1);
    dimType.get_Parameter(BuiltInParameter.TEXT_SIZE)?.Set(2.5 * MM);
    dimType.get_Parameter(BuiltInParameter.TEXT_BACKGROUND)?.Set(1);
}
```

### Continuous Batt Insulation Loops (Horizontal Cavity)
```csharp
Action<double, double, double, double, double> DrawBattInsulation = (xStart, xEnd, yBottom, height, pitch) => {
    double r = pitch / 4.0;
    double yLowCenter = yBottom + r;
    double yHighCenter = yBottom + height - r;
    double x = xStart + r;
    bool goingUp = true;
    while (x + r <= xEnd + 0.5)
    {
        if (goingUp)
        {
            AddLine(x - r, yLowCenter, x - r, yHighCenter, stThin);
            AddArc(x, yHighCenter, r, 180, 0, stThin);
            AddLine(x + r, yHighCenter, x + r, yLowCenter, stThin);
        }
        else
        {
            AddArc(x, yLowCenter, r, 180, 360, stThin);
        }
        x += 2.0 * r;
        goingUp = !goingUp;
    }
};
```

### TextNote with Paper-Space Width & Non-Overlapping Leader
```csharp
double scale = view.Scale;
Func<string, double, double, double, TextNoteType, HorizontalTextAlignment, TextNote> AddText =
    (text, x, y, modelWidthMm, tType, align) => {
        var opts = new TextNoteOptions(tType.Id) { HorizontalAlignment = align };
        return modelWidthMm > 0
            ? TextNote.Create(doc, view.Id, P(x, y), (modelWidthMm / scale) * MM, text, opts)
            : TextNote.Create(doc, view.Id, P(x, y), text, opts);
    };

Action<TextNote, bool, double, double, double, double> AttachLeader =
    (tn, onRight, elbowX, elbowY, endX, endY) => {
        var leader = tn.AddLeader(onRight
            ? TextNoteLeaderTypes.TNLT_STRAIGHT_R
            : TextNoteLeaderTypes.TNLT_STRAIGHT_L);
        if (onRight) tn.LeaderRightAttachment = LeaderAtachement.TopLine;
        else tn.LeaderLeftAttachment = LeaderAtachement.TopLine;
        leader.Elbow = P(elbowX, elbowY);
        leader.End = P(endX, endY);
    };
```

### Associative Millimeter Dimension Between Two Parallel Reference Detail Lines
```csharp
var refA = AddLine(x1, yStart, x1, yEnd, stThin);
var refB = AddLine(x2, yStart, x2, yEnd, stThin);
var ra = new ReferenceArray();
ra.Append(refA.GeometryCurve.Reference);
ra.Append(refB.GeometryCurve.Reference);
doc.Create.NewDimension(view, Line.CreateBound(P(x1, yDim), P(x2, yDim)), ra, dimType);
```

### Level Datum Triangle & Slope Arrow
```csharp
// Filled inverted triangle touching datum at (tx, ty)
Action<double, double> AddLevelTriangle = (tx, ty) => {
    double h = 42.0 * (scale / 20.0);
    double hw = 36.0 * (scale / 20.0);
    AddRegion(new[] {
        new[] { tx, ty },
        new[] { tx - hw, ty + h },
        new[] { tx + hw, ty + h }
    }, frSolidBlack, stThin);
};

// Directional slope arrow from (x1, y1) to (x2, y2) with open V head
Action<double, double, double, double, GraphicsStyle> AddSlopeArrow = (x1, y1, x2, y2, style) => {
    AddLine(x1, y1, x2, y2, style);
    double ang = Math.Atan2(y2 - y1, x2 - x1);
    double headLen = 35.0 * (scale / 10.0);
    double spread = 25.0 * Math.PI / 180.0;
    AddLine(x2, y2, x2 - headLen * Math.Cos(ang - spread), y2 - headLen * Math.Sin(ang - spread), style);
    AddLine(x2, y2, x2 - headLen * Math.Cos(ang + spread), y2 - headLen * Math.Sin(ang + spread), style);
};
```
