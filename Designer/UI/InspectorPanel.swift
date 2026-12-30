import SwiftUI

/// Value shared by every node, or nil when they differ ("Mixed").
func common<T: Equatable>(_ nodes: [Node], _ value: (Node) -> T) -> T? {
    guard let first = nodes.first.map(value) else { return nil }
    return nodes.dropFirst().allSatisfy { value($0) == first } ? first : nil
}

struct InspectorPanel: View {
    @Bindable var editor: Editor

    var body: some View {
        let nodes = editor.selectedNodes
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                InspectorModePicker(editor: editor)
                if editor.inspectorMode == .prototype {
                    PrototypeInspector(editor: editor, nodes: nodes)
                } else if nodes.isEmpty {
                    if editor.tool == .frame {
                        FramePresetsSection(editor: editor)
                    }
                    PageSection(editor: editor)
                    BriefSection(editor: editor)
                    LocalVariablesSection(editor: editor)
                    LocalStylesSection(editor: editor)
                    if !editor.currentPage.rootIDs.isEmpty {
                        PageExportSection(editor: editor)
                    }
                } else {
                    if editor.editingPathID != nil, !editor.validSelectedPathPoints.isEmpty {
                        PathPointSection(editor: editor)
                    }
                    AlignSection(editor: editor, count: nodes.count)
                    SimilarSection(editor: editor)
                    OptionSection(editor: editor)
                    if editor.selectionIsComponent { ComponentSection(editor: editor, nodes: nodes) }
                    ComponentNotesSection(editor: editor)
                    LayoutSection(editor: editor, nodes: nodes)
                    if editor.selectionHasConstraints { ConstraintsSection(editor: editor, nodes: editor.constraintNodes) }
                    if nodes.allSatisfy({ $0.kind == .frame }) { AutoLayoutSection(editor: editor, nodes: nodes) }
                    if nodes.allSatisfy({ $0.kind == .frame }) { LayoutGridSection(editor: editor, nodes: nodes) }
                    if !editor.selectionIsComponent { ComponentSection(editor: editor, nodes: nodes) }
                    if editor.isScalePanelOpen { ScaleSection(editor: editor, nodes: nodes) }
                    BooleanSection(editor: editor, nodes: nodes)
                    if nodes.allSatisfy({ $0.kind == .polygon || $0.kind == .star }) { ShapeSection(editor: editor, nodes: nodes) }
                    if nodes.allSatisfy({ $0.kind == .ellipse }) { ArcSection(editor: editor, nodes: nodes) }
                    AppearanceSection(editor: editor, nodes: nodes)
                    if nodes.allSatisfy({ $0.kind == .text }) { TypographySection(editor: editor, nodes: nodes) }
                    VariableBindingsSection(editor: editor, nodes: nodes)
                    // Plain groups have no paint of their own; a boolean owns its fills and strokes.
                    if !nodes.contains(where: { $0.kind == .group && !$0.isBoolean }) {
                        FillSection(editor: editor, nodes: nodes)
                        StrokeSection(editor: editor, nodes: nodes)
                    }
                    if nodes.allSatisfy({ $0.isPathBased }) { MarkerSection(editor: editor, nodes: nodes) }
                    EffectsSection(editor: editor, nodes: nodes)
                    ExportSection(editor: editor, nodes: nodes)
                    if nodes.count == 1 {
                        CodeSection(editor: editor, node: nodes[0])
                    }
                }
            }
            .padding(.bottom, DS.xxl)
        }
        .scrollIndicators(.never)
        .background(DS.panel.ignoresSafeArea())
        .overlay(alignment: .leading) {
            Rectangle().fill(DS.hairline).frame(width: 0.5).ignoresSafeArea()
        }
    }
}

// MARK: - Page

private struct PageSection: View {
    @Bindable var editor: Editor
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let _ = editor.contentVersion
        let stored = editor.currentPage.background
        // Show the colour the canvas is drawn with: the default follows light/dark mode.
        let shown = CanvasView.displayedPageBackground(stored, dark: colorScheme == .dark)
        let isDefault = stored == CanvasView.defaultPageBackground
        InspectorSection("Page") {
            Columns {
                ColorField(color: shown) { c in
                    if c != shown { editor.setPageBackground(c) }
                }
                .span(isDefault ? 3 : 2)
                if !isDefault {
                    CellButton(symbol: "arrow.counterclockwise", help: "Reset to default (follows light and dark mode)") {
                        editor.setPageBackground(CanvasView.defaultPageBackground)
                    }
                }
            }
        }
    }
}

private struct PageExportSection: View {
    @Bindable var editor: Editor

    var body: some View {
        InspectorSection("Export") {
            Button {
                editor.isExportSheetPresented = true
            } label: {
                Label("Export Frames…", icon: "square.and.arrow.up")
            }
            .buttonStyle(PanelButtonStyle())
        }
    }
}

struct FramePreset: Identifiable {
    var id: String { name }
    let name: String
    let size: CGSize
    let symbol: String
}

let framePresets: [(String, [FramePreset])] = [
    ("Phone", [
        FramePreset(name: "iPhone 17 Pro", size: CGSize(width: 402, height: 874), symbol: "iphone"),
        FramePreset(name: "iPhone 17 Pro Max", size: CGSize(width: 440, height: 956), symbol: "iphone"),
        FramePreset(name: "iPhone SE", size: CGSize(width: 375, height: 667), symbol: "iphone.gen1"),
        FramePreset(name: "Android", size: CGSize(width: 412, height: 917), symbol: "smartphone"),
    ]),
    ("Tablet", [
        FramePreset(name: "iPad Pro 11\"", size: CGSize(width: 834, height: 1210), symbol: "ipad"),
        FramePreset(name: "iPad Pro 13\"", size: CGSize(width: 1032, height: 1376), symbol: "ipad"),
    ]),
    ("Desktop", [
        FramePreset(name: "MacBook Air", size: CGSize(width: 1280, height: 832), symbol: "laptopcomputer"),
        FramePreset(name: "MacBook Pro 16\"", size: CGSize(width: 1728, height: 1117), symbol: "laptopcomputer"),
        FramePreset(name: "Desktop", size: CGSize(width: 1440, height: 1024), symbol: "desktopcomputer"),
        FramePreset(name: "TV", size: CGSize(width: 1920, height: 1080), symbol: "tv"),
    ]),
    ("Social", [
        FramePreset(name: "Instagram Post", size: CGSize(width: 1080, height: 1350), symbol: "camera"),
        FramePreset(name: "Instagram Story", size: CGSize(width: 1080, height: 1920), symbol: "camera"),
        FramePreset(name: "X Post", size: CGSize(width: 1200, height: 675), symbol: "text.bubble"),
        FramePreset(name: "Open Graph", size: CGSize(width: 1200, height: 630), symbol: "link"),
    ]),
]

extension Editor {
    /// Creates a frame of `size` beside existing content (or centred in the viewport).
    func addFramePreset(_ preset: FramePreset) {
        var origin: CGPoint
        if let content = contentBounds() {
            origin = CGPoint(x: content.maxX + 80, y: content.minY)
        } else {
            let c = camera.toPage(CGPoint(x: viewportSize.width / 2, y: viewportSize.height / 2))
            origin = CGPoint(x: c.x - preset.size.width / 2, y: c.y - preset.size.height / 2)
        }
        var n = makeNode(.frame, rect: CGRect(origin: origin.rounded, size: preset.size))
        n.name = preset.name
        let pi = pageIndex
        perform("Add Frame") { doc in doc.insert(n, parent: nil, pageIndex: pi) }
        selection = [n.id]
        tool = .move
        zoomToSelection()
    }
}

private struct FramePresetsSection: View {
    @Bindable var editor: Editor

    var body: some View {
        InspectorSection("Frame") {
            VStack(alignment: .leading, spacing: DS.lg) {
                ForEach(framePresets, id: \.0) { group in
                    VStack(alignment: .leading, spacing: 0) {
                        Text(group.0.uppercased()).font(DS.captionFont.weight(.semibold)).tracking(0.4).foregroundStyle(DS.tertiary)
                            .padding(.horizontal, DS.md).padding(.bottom, DS.xs)
                        ForEach(group.1) { preset in PresetRow(preset: preset) { editor.addFramePreset(preset) } }
                    }
                }
            }
        }
    }

    private struct PresetRow: View {
        let preset: FramePreset
        let action: () -> Void
        @State private var hovering = false

        var body: some View {
            Button(action: action) {
                HStack(spacing: DS.md) {
                    Image(icon: preset.symbol).font(.system(size: 11)).foregroundStyle(DS.secondary).frame(width: 16)
                    Text(preset.name).font(DS.bodyFont)
                    Spacer()
                    Text("\(Int(preset.size.width))×\(Int(preset.size.height))").font(DS.captionFont.monospacedDigit()).foregroundStyle(DS.tertiary)
                }
                .padding(.horizontal, DS.md)
                .frame(height: 30)
                .background(RoundedRectangle(cornerRadius: DS.fieldRadius, style: .continuous).fill(hovering ? DS.hoverFill : .clear))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
        }
    }
}

// MARK: - Align

private struct AlignSection: View {
    @Bindable var editor: Editor
    let count: Int

    var body: some View {
        // Eight evenly spread icons, no trays, no boxes. The outer two sit on the fields' edges.
        HStack(spacing: 0) {
            IconButton(symbol: "align.horizontal.left", help: "Align Left (⌥A)") { editor.align(.left) }
            Spacer(minLength: 0)
            IconButton(symbol: "align.horizontal.center", help: "Align Horizontal Centers (⌥H)") { editor.align(.hCenter) }
            Spacer(minLength: 0)
            IconButton(symbol: "align.horizontal.right", help: "Align Right (⌥D)") { editor.align(.right) }
            Spacer(minLength: 0)
            IconButton(symbol: "align.vertical.top", help: "Align Top (⌥W)") { editor.align(.top) }
            Spacer(minLength: 0)
            IconButton(symbol: "align.vertical.center", help: "Align Vertical Centers (⌥V)") { editor.align(.vCenter) }
            Spacer(minLength: 0)
            IconButton(symbol: "align.vertical.bottom", help: "Align Bottom (⌥S)") { editor.align(.bottom) }
            Spacer(minLength: 0)
            IconButton(symbol: "distribute.horizontal.center", help: "Distribute Horizontally (⌥⇧H)") { editor.distribute(.horizontal) }
                .opacity(count > 2 ? 1 : 0.35).disabled(count <= 2)
            Spacer(minLength: 0)
            IconButton(symbol: "distribute.vertical.center", help: "Distribute Vertically (⌥⇧V)") { editor.distribute(.vertical) }
                .opacity(count > 2 ? 1 : 0.35).disabled(count <= 2)
        }
        .padding(.horizontal, DS.gutter - (DS.iconButton - 13) / 2)
        .padding(.top, DS.sm)
        .padding(.bottom, DS.xxs)
    }
}

// MARK: - Layout

private struct LayoutSection: View {
    @Bindable var editor: Editor
    let nodes: [Node]

    var body: some View {
        let single = nodes.count == 1 ? nodes.first : nil
        let box = CGRect.union(nodes.map(\.aabb)) ?? .zero
        let x = single?.x ?? box.minX, y = single?.y ?? box.minY
        let w = single?.width ?? box.width, h = single?.height ?? box.height
        let isGroup = single?.kind == .group
        let rotationDisabled = single == nil || isGroup
        let locked = single?.lockAspect ?? false

        InspectorSection(single.map { $0.kind.displayName } ?? "\(nodes.count) Layers") {
            HStack(spacing: DS.xxs) {
                HeaderIconButton(symbol: "arrow.left.and.right.righttriangle.left.righttriangle.right", help: "Flip Horizontal (⇧H)") { editor.flip(.horizontal) }
                HeaderIconButton(symbol: "arrow.up.and.down.righttriangle.up.righttriangle.down", help: "Flip Vertical (⇧V)") { editor.flip(.vertical) }
                HeaderIconButton(symbol: "arrow.up.left.and.arrow.down.right", help: "Scale (K)", isOn: editor.isScalePanelOpen) {
                    editor.isScalePanelOpen.toggle()
                }
            }
        } content: {
            VStack(spacing: DS.rowGap) {
                Columns {
                    NumberField(label: "X", value: x) { editor.setPosition(x: $0, y: nil) }
                    NumberField(label: "Y", value: y) { editor.setPosition(x: nil, y: $0) }
                    NumberField(icon: "angle", value: single?.rotation ?? (nodes.count > 1 ? nil : 0), decimals: 1, suffix: "°") { editor.setRotation($0) }
                        .disabled(rotationDisabled)
                        .opacity(rotationDisabled ? 0.45 : 1)
                        .help("Rotation")
                }
                Columns {
                    NumberField(label: "W", value: w, range: 0.01...100_000) { editor.setSize(width: $0, height: nil) }
                    NumberField(label: "H", value: h, range: 0.01...100_000) { editor.setSize(width: nil, height: $0) }
                    CellButton(symbol: locked ? "lock.fill" : "lock.open", help: "Constrain Proportions", isOn: locked) {
                        editor.updateSelection(key: "", name: "Constrain Proportions") { $0.lockAspect.toggle() }
                    }
                }
                let isFrame = nodes.allSatisfy { $0.kind == .frame }
                // Hug and Fixed need a third cell beside them, which clipping takes.
                let sizesItself = isFrame && nodes.allSatisfy { $0.autoLayout != nil } && !nodes.contains { LayoutSizingRow.hasLayoutParent($0, editor.document) }
                LayoutSizingRow(editor: editor, nodes: nodes, sizesItself: sizesItself)
                if isFrame { FrameRow(editor: editor, nodes: nodes, hasClip: !sizesItself) }
            }
        }
    }
}

// MARK: - Boolean

/// Boolean operations on the selection, the operation of a selected boolean, and the two
/// commands that turn live geometry into plain vectors (Flatten, Outline Stroke).
private struct BooleanSection: View {
    @Bindable var editor: Editor
    let nodes: [Node]

    var body: some View {
        let _ = editor.contentVersion
        let combining = editor.canCreateBoolean
        let isBoolean = editor.selectionIsBoolean
        let flatten = editor.canFlatten, outline = editor.canOutlineStroke
        if combining || isBoolean || flatten || outline {
            // One plain layer has nothing to combine, only Flatten and Outline.
            InspectorSection(combining || isBoolean ? "Boolean" : "Shape") {
                VStack(spacing: DS.rowGap) {
                    if combining || isBoolean {
                        // Combining several layers has no current operation to show.
                        IconSegments(options: BooleanOp.allCases.map { ($0, $0.symbol, "\($0.title) (\($0.shortcut))") },
                                     selection: combining ? nil : common(nodes) { $0.booleanOp }.flatMap { $0 }) { editor.applyBoolean($0) }
                    }
                    if flatten || outline {
                        Columns(count: 2) {
                            Button { editor.flattenSelection() } label: { Label("Flatten", icon: "object.flatten") }
                                .buttonStyle(PanelButtonStyle())
                                .disabled(!flatten).opacity(flatten ? 1 : 0.45)
                                .help("Flatten (⌘E)")
                            Button { editor.outlineStroke() } label: { Label("Outline", icon: "object.outlineStroke") }
                                .buttonStyle(PanelButtonStyle())
                                .disabled(!outline).opacity(outline ? 1 : 0.45)
                                .help("Outline Stroke (⌥⌘O)")
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Scale

/// Uniform scaling (K): width, height and a scale factor that also scale strokes, corner radii,
/// effects and text, plus the point the scale pivots around.
private struct ScaleSection: View {
    @Bindable var editor: Editor
    let nodes: [Node]

    static let presets: [Double] = [0.25, 0.5, 0.75, 1, 1.5, 2, 3, 4]

    var body: some View {
        let _ = editor.contentVersion
        let box = editor.selectionBounds ?? .zero
        InspectorSection("Scale") {
            CloseButton { editor.isScalePanelOpen = false }
        } content: {
            VStack(alignment: .leading, spacing: DS.rowGap) {
                Columns(count: 2) {
                    NumberField(label: "W", value: box.width, range: 0.01...100_000) { editor.setScaledSize(width: $0, height: nil) }
                    NumberField(label: "H", value: box.height, range: 0.01...100_000) { editor.setScaledSize(width: nil, height: $0) }
                }
                HStack(alignment: .top, spacing: DS.column) {
                    VStack(alignment: .leading, spacing: DS.xs) {
                        Text("Scale").font(DS.labelFont).foregroundStyle(DS.secondary)
                        HStack(spacing: DS.xs) {
                            NumberField(icon: "arrow.up.left.and.arrow.down.right", value: editor.scaleFactor, decimals: 2, suffix: "x", range: 0.01...1000, step: 0.1) {
                                editor.setScaleFactor($0)
                            }
                            Menu {
                                ForEach(Self.presets, id: \.self) { f in
                                    Button(formatNumber(f, decimals: 2) + "x") { editor.setScaleFactor(f) }
                                }
                            } label: {
                                Image(icon: "chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(DS.secondary)
                                    .frame(width: 24, height: DS.fieldHeight)
                                    .fieldChrome()
                                    .contentShape(Rectangle())
                            }
                            .menuStyle(.button)
                            .buttonStyle(.plain)
                            .menuIndicator(.hidden)
                            .fixedSize()
                            .help("Scale presets")
                        }
                    }
                    .frame(maxWidth: .infinity)
                    VStack(alignment: .leading, spacing: DS.xs) {
                        Text("Anchor").font(DS.labelFont).foregroundStyle(DS.secondary)
                        AnchorGrid(anchor: editor.scaleAnchor) { editor.scaleAnchor = $0 }
                    }
                    .frame(width: 84)
                }
                Text("Scales strokes, corners, effects and text with the layers.")
                    .font(DS.captionFont)
                    .foregroundStyle(DS.tertiary)
            }
        }
    }
}

private struct CloseButton: View {
    let action: () -> Void
    var body: some View { HeaderIconButton(symbol: "xmark", help: "Close Scale (K)", action: action) }
}

/// An action in a section header.
struct HeaderIconButton: View {
    let symbol: String
    let help: String
    var isOn = false
    let action: () -> Void
    var body: some View {
        Button(action: action) { HeaderIcon(symbol: symbol, isOn: isOn) }
            .buttonStyle(.plain)
            .help(help)
    }
}

/// A 3×3 grid of points to pick the scale pivot.
private struct AnchorGrid: View {
    var anchor: CGPoint
    var onSelect: (CGPoint) -> Void

    private static let names = [["top left", "top", "top right"], ["left", "centre", "right"], ["bottom left", "bottom", "bottom right"]]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<3, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(0..<3, id: \.self) { col in
                        let p = CGPoint(x: Double(col) / 2, y: Double(row) / 2)
                        let on = abs(anchor.x - p.x) < 0.01 && abs(anchor.y - p.y) < 0.01
                        Button { onSelect(p) } label: {
                            ZStack {
                                if on {
                                    RoundedRectangle(cornerRadius: 2.5, style: .continuous).fill(Color.accentColor).frame(width: 9, height: 9)
                                } else {
                                    Circle().fill(DS.tertiary).frame(width: 3, height: 3)
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("Scale from \(Self.names[row][col])")
                    }
                }
            }
        }
        .padding(4)
        .frame(height: 66)
        .background(RoundedRectangle(cornerRadius: DS.fieldRadius, style: .continuous).fill(DS.fieldFill))
        .animation(.snappy(duration: 0.15), value: anchor)
    }
}

// MARK: - Vector points

/// The selected anchors of the path being edited: position and handle mirroring.
private struct PathPointSection: View {
    @Bindable var editor: Editor

    var body: some View {
        let count = editor.validSelectedPathPoints.count
        let box = editor.selectedPathPointBounds ?? .zero
        let mirror = editor.selectedPathPointMirror
        InspectorSection(count == 1 ? "Point" : "\(count) Points") {
            VStack(spacing: DS.rowGap) {
                Columns {
                    NumberField(label: "X", value: box.minX) { editor.setPathPointPosition(x: $0, y: nil) }
                    NumberField(label: "Y", value: box.minY) { editor.setPathPointPosition(x: nil, y: $0) }
                    if editor.editingPathNode?.kind == .path {
                        NumberField(icon: "square.dashed", value: editor.selectedPathPointRadius, range: 0...10_000) { editor.setPathPointRadius($0) }
                            .help("Corner radius")
                    } else {
                        Color.clear
                    }
                }
                Columns {
                    FieldMenu(title: mirror?.title ?? "Mixed", icon: "arrow.left.and.right",
                              options: PathMirror.allCases.map { ($0, $0.title) }, selection: mirror) { m in
                        editor.setPathPointMirror(m)
                    }
                    .span(3)
                    .help("How a point's two handles follow each other")
                }
            }
        }
    }
}

// MARK: - Frame

/// Frame-only row inside the Layout section: resize-to-preset plus the clip toggle.
private struct FrameRow: View {
    @Bindable var editor: Editor
    let nodes: [Node]
    var hasClip = true

    var body: some View {
        let size = common(nodes) { CGSize(width: $0.width, height: $0.height) }
        let current = framePresets.flatMap(\.1).first { $0.size == size }
        Columns {
            Menu {
                ForEach(framePresets, id: \.0) { group in
                    Section(group.0) {
                        ForEach(group.1) { preset in
                            Button("\(preset.name)  \(Int(preset.size.width))×\(Int(preset.size.height))") {
                                editor.setSize(width: preset.size.width, height: preset.size.height)
                            }
                        }
                    }
                }
            } label: {
                MenuFieldLabel(title: current?.name ?? "Custom size", icon: "rectangle.portrait")
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .help("Resize to a preset")
            .span(hasClip ? 2 : 3)
            if hasClip { ClipButton(editor: editor, nodes: nodes) }
        }
    }
}

/// Whether frames cut off what reaches past their edges.
struct ClipButton: View {
    @Bindable var editor: Editor
    let nodes: [Node]

    var body: some View {
        let clips = common(nodes) { $0.clipsContent }
        CellButton(symbol: "crop", help: clips == false ? "Clip Content: Off" : "Clip Content: On", isOn: clips ?? true) {
            let v = !(clips ?? true)
            editor.updateSelection(key: "", name: "Clip Content") { $0.clipsContent = v }
        }
    }
}

// MARK: - Shape

private struct ShapeSection: View {
    @Bindable var editor: Editor
    let nodes: [Node]

    var body: some View {
        let isStar = nodes.allSatisfy { $0.kind == .star }
        InspectorSection(isStar ? "Star" : "Polygon") {
            Columns {
                NumberField(icon: isStar ? "star" : "triangle", value: common(nodes) { Double($0.sides) }, decimals: 0, range: 3...60) { v in
                    editor.updateSelection(key: "sides", name: "Points") { $0.sides = Int(v) }
                }
                .help(isStar ? "Points" : "Sides")
                if isStar {
                    NumberField(icon: "circle.dotted", value: common(nodes) { $0.innerRadius * 100 }, decimals: 0, suffix: "%", range: 5...100) { v in
                        editor.updateSelection(key: "inner", name: "Ratio") { $0.innerRadius = v / 100 }
                    }
                    .help("Inner radius")
                }
            }
        }
    }
}

/// Ellipse arc: start angle, sweep and inner ratio — the same values the canvas handles edit.
private struct ArcSection: View {
    @Bindable var editor: Editor
    let nodes: [Node]

    private func update(_ key: String, _ name: String, _ body: @escaping (inout EllipseArc) -> Void) {
        editor.updateSelection(key: "arc" + key, name: name) { n in
            var arc = n.arc ?? EllipseArc()
            body(&arc)
            n.arc = arc.isFullEllipse && arc.start == 0 ? nil : arc
        }
    }

    var body: some View {
        InspectorSection("Arc") {
            Columns {
                NumberField(icon: "angle", value: common(nodes) { $0.arc?.start ?? 0 }, decimals: 1, suffix: "°", range: -360...360) { v in
                    update("start", "Arc Start") { $0.start = v }
                }
                .help("Start angle")
                NumberField(icon: "circle.lefthalf.filled", value: common(nodes) { ($0.arc?.sweep ?? 1) * 100 }, decimals: 1, suffix: "%", range: 0.1...100) { v in
                    update("sweep", "Arc Sweep") { $0.sweep = v / 100 }
                }
                .help("Sweep")
                NumberField(icon: "circle.circle", value: common(nodes) { ($0.arc?.ratio ?? 0) * 100 }, decimals: 1, suffix: "%", range: 0...99.9) { v in
                    update("ratio", "Arc Ratio") { $0.ratio = v / 100 }
                }
                .help("Inner radius ratio")
            }
        }
    }
}

// MARK: - Appearance

/// Opacity, blend mode and corners, like Figma's Appearance section. Rectangles, frames and
/// images can open the four corners and tune their smoothing.
private struct AppearanceSection: View {
    @Bindable var editor: Editor
    let nodes: [Node]
    /// Whether the four corner fields are open; nil follows the selection (open when any layer has unequal corners).
    @State private var independentCorners: Bool?
    @State private var showSmoothing = false

    var body: some View {
        let _ = editor.contentVersion
        let hasRadius = nodes.allSatisfy { $0.kind.supportsCornerRadius }
        let canSplit = nodes.allSatisfy { $0.kind.supportsIndependentCorners }
        let split = canSplit && (independentCorners ?? nodes.contains { $0.hasIndependentCorners })
        let visible = common(nodes) { $0.isVisible }
        let blend = common(nodes) { $0.blendMode }
        InspectorSection("Appearance") {
            HStack(spacing: DS.xxs) {
                HeaderIconButton(symbol: visible == false ? "eye.slash" : "eye", help: visible == false ? "Show (⇧⌘H)" : "Hide (⇧⌘H)") {
                    editor.toggleVisibility()
                }
                BlendModeMenu(selection: blend) { mode in
                    editor.updateSelection(key: "", name: "Blend Mode") { $0.blendMode = mode }
                }
            }
        } content: {
            VStack(spacing: DS.rowGap) {
                Columns {
                    NumberField(icon: "drop", value: common(nodes) { ($0.opacity * 100).rounded() }, decimals: 0, suffix: "%", range: 0...100) { v in
                        editor.updateSelection(key: "opacity", name: "Opacity") { $0.opacity = v / 100 }
                    }
                    .help("Opacity")
                    if hasRadius {
                        NumberField(icon: "square.dashed", value: common(nodes) { $0.hasMixedCorners ? nil : $0.cornerRadius }.flatMap { $0 },
                                    range: 0...10_000) { r in
                            editor.updateSelection(key: "radius", name: "Corner Radius") { $0.setCornerRadius(r) }
                        }
                        .help("Corner radius")
                    }
                    if canSplit {
                        // Only shows or hides the fields; closing them keeps each corner's radius
                        // (the radius field reads "Mixed"), as in Figma.
                        CellButton(symbol: "viewfinder", help: "Individual corners", isOn: split) {
                            independentCorners = !split
                        }
                    }
                }
                if split {
                    CornerFields(editor: editor, nodes: nodes, showSmoothing: $showSmoothing)
                }
            }
        }
        .onChange(of: editor.selection) { independentCorners = nil; showSmoothing = false }
    }
}

/// Blend mode as a header icon that opens a menu.
private struct BlendModeMenu: View {
    let selection: BlendMode?
    let onSelect: (BlendMode) -> Void

    var body: some View {
        let changed = selection != nil && selection != .normal
        Menu {
            ForEach(BlendMode.allCases, id: \.self) { mode in
                Toggle(mode.title, isOn: Binding(get: { selection == mode }, set: { _ in onSelect(mode) }))
            }
        } label: {
            HeaderIcon(symbol: "circle.lefthalf.filled", isOn: changed)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Blend mode: \(selection?.title ?? "Mixed")")
    }
}

/// The four corner radii of rectangles, frames and images, laid out like the corners they set,
/// with corner smoothing beside the bottom row.
private struct CornerFields: View {
    @Bindable var editor: Editor
    let nodes: [Node]
    @Binding var showSmoothing: Bool

    private func field(_ corner: CornerGlyph.Corner, _ help: String, _ key: String, _ get: @escaping (CornerRadii) -> Double,
                       _ set: @escaping (inout CornerRadii, Double) -> Void) -> some View {
        NumberField(glyph: AnyView(CornerGlyph(corner: corner)), value: common(nodes) { get($0.radii) }, range: 0...10_000) { v in
            editor.updateSelection(key: "radius" + key, name: "Corner Radius") { n in
                var r = n.radii
                set(&r, v)
                n.setCornerRadii(r)
            }
        }
        .help(help)
    }

    var body: some View {
        let smoothing = common(nodes) { $0.smoothing }
        VStack(spacing: DS.rowGap) {
            Columns {
                field(.topLeft, "Top left radius", "TL", { $0.topLeft }) { $0.topLeft = $1 }
                field(.topRight, "Top right radius", "TR", { $0.topRight }) { $0.topRight = $1 }
                Color.clear
            }
            Columns {
                field(.bottomLeft, "Bottom left radius", "BL", { $0.bottomLeft }) { $0.bottomLeft = $1 }
                field(.bottomRight, "Bottom right radius", "BR", { $0.bottomRight }) { $0.bottomRight = $1 }
                CellButton(symbol: "slider.vertical.3", help: "Corner smoothing", isOn: showSmoothing) { showSmoothing.toggle() }
                    .popover(isPresented: $showSmoothing, arrowEdge: .leading) {
                        CornerSmoothingPopover(value: smoothing, close: { showSmoothing = false }) { v in
                            editor.updateSelection(key: "smoothing", name: "Corner Smoothing") { $0.setCornerSmoothing(v) }
                        }
                    }
            }
        }
    }
}

/// One corner of a rounded square, for the corner radius fields.
struct CornerGlyph: View {
    enum Corner { case topLeft, topRight, bottomRight, bottomLeft }
    let corner: Corner

    private struct Arc: Shape {
        func path(in rect: CGRect) -> Path {
            var p = Path()
            p.move(to: CGPoint(x: rect.minX, y: rect.maxY))
            p.addLine(to: CGPoint(x: rect.minX, y: rect.minY + rect.height * 0.45))
            p.addQuadCurve(to: CGPoint(x: rect.minX + rect.width * 0.45, y: rect.minY), control: CGPoint(x: rect.minX, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
            return p
        }
    }

    var body: some View {
        Arc()
            .stroke(style: StrokeStyle(lineWidth: 1.3, lineCap: .round, lineJoin: .round))
            .frame(width: 8, height: 8)
            .scaleEffect(x: corner == .topRight || corner == .bottomRight ? -1 : 1,
                         y: corner == .bottomLeft || corner == .bottomRight ? -1 : 1)
    }
}

/// Figma's corner smoothing: a 0–100% slider with a detent at the iOS value, and the number.
private struct CornerSmoothingPopover: View {
    /// 0–1, nil when the selection differs.
    let value: Double?
    let close: () -> Void
    let onChange: (Double) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Corner smoothing").font(DS.sectionFont)
                Spacer(minLength: 0)
                HeaderIconButton(symbol: "xmark", help: "Close", action: close)
            }
            .padding(.horizontal, DS.lg)
            .padding(.vertical, DS.md)
            Divider()
            HStack(alignment: .top, spacing: DS.md) {
                SmoothingSlider(value: value ?? CornerRadii.iOSSmoothing, onChange: onChange)
                NumberField(value: value.map { ($0 * 100).rounded() }, decimals: 0, suffix: "%", range: 0...100, labelWidth: 0) { v in
                    onChange(v / 100)
                }
                .frame(width: 64)
                .help("Corner smoothing")
            }
            .padding(DS.lg)
        }
        .frame(width: 260)
    }
}

/// A slider that snaps to the iOS mark when dragged near it.
private struct SmoothingSlider: View {
    let value: Double
    let onChange: (Double) -> Void
    @State private var dragging = false

    private let knob: CGFloat = 18

    var body: some View {
        VStack(spacing: DS.xs) {
            GeometryReader { geo in
                let travel = geo.size.width - knob
                let mark = knob / 2 + travel * CornerRadii.iOSSmoothing
                ZStack(alignment: .leading) {
                    Capsule().fill(DS.fieldFill)
                        .overlay(Capsule().strokeBorder(DS.fieldStroke, lineWidth: 0.5))
                        .frame(height: knob)
                    Capsule().fill(Color.accentColor.opacity(0.18))
                        .frame(width: knob + travel * value, height: knob)
                    Circle().fill(DS.tertiary).frame(width: 3, height: 3)
                        .offset(x: mark - 1.5)
                    Circle().fill(Color.white)
                        .overlay(Circle().strokeBorder(Color.black.opacity(0.18), lineWidth: 0.5))
                        .shadow(color: .black.opacity(dragging ? 0.22 : 0.14), radius: dragging ? 2 : 1, y: 0.5)
                        .frame(width: knob, height: knob)
                        .offset(x: travel * value)
                }
                .frame(height: DS.fieldHeight)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        dragging = true
                        var v = min(max((g.location.x - knob / 2) / max(travel, 1), 0), 1)
                        if abs(v - CornerRadii.iOSSmoothing) < 0.04 { v = CornerRadii.iOSSmoothing }
                        onChange((v * 100).rounded() / 100)
                    }
                    .onEnded { _ in dragging = false })
                .overlay(alignment: .topLeading) {
                    Text("iOS").font(DS.captionFont).foregroundStyle(DS.tertiary)
                        .fixedSize()
                        .alignmentGuide(.leading) { d in d.width / 2 - mark }
                        .offset(y: DS.fieldHeight + 2)
                }
            }
            .frame(height: DS.fieldHeight)
            Color.clear.frame(height: 12)
        }
        .help("Drag to set corner smoothing; it snaps to the iOS curve")
    }
}

// MARK: - Typography

private struct TypographySection: View {
    @Bindable var editor: Editor
    let nodes: [Node]
    @State private var showDetails = false

    private func update(_ name: String, key: String = "", _ body: @escaping (inout TextStyle) -> Void) {
        editor.updateSelection(key: key, name: name) { n in
            var s = n.textStyle ?? TextStyle()
            body(&s)
            n.textStyle = s
            // Choosing Auto Width ends Fill width in an auto-layout parent.
            if s.sizing == .autoWidth, n.layoutSizing?.horizontal == .fill { n.layoutSizing?.horizontal = .hug }
        }
    }

    private func uniform<T: Equatable>(_ runs: [ResolvedRun], _ f: (ResolvedRun) -> T) -> T? {
        guard let first = runs.first.map(f) else { return nil }
        return runs.allSatisfy { f($0) == first } ? first : nil
    }

    var body: some View {
        let style = { (f: (TextStyle) -> AnyHashable) in common(nodes) { f($0.textStyle ?? TextStyle()) } }
        // Properties that runs can override are read from the resolved runs under the selection
        // (or highlighted range), so a range that varies reads "Mixed".
        let runs = editor.resolvedTextRuns(for: nodes)
        let family = uniform(runs) { $0.fontFamily }
        let weight = uniform(runs) { $0.weight }
        let size = uniform(runs) { $0.fontSize }
        let lineHeight = style { $0.lineHeight } as? Double
        let spacing = uniform(runs) { $0.letterSpacing }
        let align = style { $0.align } as? TextAlign
        let sizing = style { $0.sizing } as? TextSizing

        let _ = editor.contentVersion
        let linked = common(nodes) { $0.textStyleID }.flatMap { $0 }.flatMap { editor.styles.text($0) }
        let toggles = IconToggles(items: [
            (uniform(runs) { $0.italic } == true, "italic", "Italic (⌘I)", { editor.toggleTextProp(.italic, name: "Italic") }),
            (uniform(runs) { $0.underline } == true, "underline", "Underline (⌘U)", { editor.toggleTextProp(.underline, name: "Underline") }),
            (uniform(runs) { $0.strikethrough } == true, "strikethrough", "Strikethrough (⇧⌘X)", { editor.toggleTextProp(.strikethrough, name: "Strikethrough") }),
        ])

        InspectorSection("Typography") {
            StylesButton(config: editor.typeStylePicker(selected: linked?.id, canCreate: true))
        } content: {
            VStack(spacing: DS.rowGap) {
                if let linked {
                    // A linked layer shows its style; family, weight, size, line height and
                    // letter spacing come from it until it is detached.
                    Columns {
                        LinkedStyleField(name: linked.name, preview: .text(linked), config: editor.typeStylePicker(selected: linked.id, canCreate: false)) {
                            editor.detachTypeStyle()
                        }
                        .span(3)
                    }
                    Columns { toggles.span(3) }
                } else {
                    Columns {
                        FontFamilyMenu(family: family) { f in editor.setTextProp(.family(f), name: "Font") }.span(3)
                    }
                    Columns {
                        FieldMenu(title: weight.map { TextLayout.weightName($0) } ?? "Mixed", options: TextLayout.weights, selection: weight) { w in
                            editor.setTextProp(.weight(w), name: "Font Weight")
                        }
                        .span(2)
                        NumberField(icon: "textformat.size", value: size, range: 1...2000) { v in editor.setTextProp(.size(v), name: "Font Size", key: "fs") }
                            .help("Font size")
                    }
                    Columns {
                        NumberField(icon: "arrow.up.and.down.text.horizontal", value: lineHeight.map { $0 == 0 ? 0 : $0 * 100 }, decimals: 0, suffix: lineHeight == 0 ? "" : "%", range: 0...1000) { v in
                            update("Line Height", key: "lh") { $0.lineHeight = v / 100 }
                        }
                        .help("Line height (0 = auto)")
                        NumberField(icon: "character.cursor.ibeam", value: spacing, decimals: 2, range: -100...1000, step: 0.1) { v in
                            editor.setTextProp(.letterSpacing(v), name: "Letter Spacing", key: "ls")
                        }
                        .help("Letter spacing")
                        toggles
                    }
                }
                Columns {
                    IconSegments(options: [(TextAlign.left, "text.alignleft", "Align Left"), (.center, "text.aligncenter", "Align Center"), (.right, "text.alignright", "Align Right")],
                                 selection: align) { a in update("Text Alignment") { $0.align = a } }
                        .span(2)
                    CellButton(symbol: "ellipsis", help: "Type details", isOn: showDetails) { showDetails.toggle() }
                        .popover(isPresented: $showDetails, arrowEdge: .leading) {
                            TextDetailsPopover(editor: editor, linked: linked != nil) {
                                showDetails = false
                                DispatchQueue.main.async { editor.onFocusText?() }
                            }
                        }
                }
                Columns {
                    IconSegments(options: [(TextSizing.autoWidth, "arrow.left.and.right.text.vertical", "Auto Width"), (.fixedWidth, "text.justify.left", "Fixed Width"),
                                           (.fixedSize, "rectangle.dashed", "Fixed Size")],
                                 selection: sizing) { s in update("Text Sizing") { $0.sizing = s } }
                        .span(3)
                }
            }
        }
    }
}

private struct FontFamilyMenu: View {
    var family: String?
    var onSelect: (String) -> Void

    var body: some View {
        Menu {
            Button(TextStyle.systemFamily) { onSelect(TextStyle.systemFamily) }
            Divider()
            ForEach(TextLayout.availableFamilies.dropFirst(), id: \.self) { name in
                Button(name) { onSelect(name) }
            }
        } label: {
            MenuFieldLabel(title: family == TextStyle.systemFamily ? "SF Pro (System)" : family ?? "Mixed", icon: "textformat")
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
    }
}

// MARK: - Fill

private struct FillSection: View {
    @Bindable var editor: Editor
    let nodes: [Node]

    var body: some View {
        if let override = editor.textColorOverride(for: nodes) {
            // A highlighted range, or text whose runs carry their own colours: one colour for
            // what's under the selection, "Mixed" when it varies.
            InspectorSection("Text color") {
                Columns {
                    ColorField(color: override) { c in editor.setTextProp(.color(c), name: "Text Color", key: "textcolor") }
                        .span(2)
                }
            }
        } else {
            layerFills
        }
    }

    @ViewBuilder private var layerFills: some View {
        let fills = common(nodes) { $0.fills.map { Paint.Key($0) } } != nil ? nodes.first?.fills ?? [] : nil
        InspectorSection(nodes.allSatisfy({ $0.kind == .text }) ? "Text color" : "Fill", isEmpty: fills?.isEmpty ?? false) {
            SectionAddButton(help: "Add Fill") {
                editor.updateSelection(key: "", name: "Add Fill") { n in
                    let isText = n.kind == .text
                    n.fills.append(Paint(n.fills.isEmpty ? (isText ? .black : .shapeDefault) : RGBA(white: 1, 0.6)))
                }
            }
        } content: {
            if let fills {
                if !fills.isEmpty {
                    VStack(spacing: DS.lg) {
                        ForEach(Array(fills.enumerated()).reversed(), id: \.element.id) { i, paint in
                            PaintRow(editor: editor, index: i, paint: paint)
                        }
                    }
                }
            } else {
                let colors = SelectionColor.collect(nodes)
                if colors.isEmpty {
                    MixedRow(title: "Mixed fills") {
                        let first = nodes.first?.fills ?? []
                        editor.updateSelection(key: "", name: "Fill") { $0.fills = first }
                    }
                } else {
                    // Fills differ: list each distinct solid colour instead of "Mixed". Rows are
                    // identified by position so an open picker survives the colour changing.
                    VStack(spacing: DS.rowGap) {
                        ForEach(Array(colors.enumerated()), id: \.offset) { i, entry in
                            ColorField(color: entry.color) { c in
                                let uses = entry.uses
                                editor.updateSelection(key: "selcolor\(i)", name: "Fill Color") { n in
                                    for f in uses[n.id] ?? [] where f < n.fills.count { n.fills[f].color = c; n.fills[f].styleID = nil }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

/// One distinct solid fill colour in a mixed selection, and every fill that uses it.
private struct SelectionColor {
    var color: RGBA
    /// Node id → indices of its fills with this colour.
    var uses: [UUID: [Int]]

    /// Distinct colours in order of first appearance, so rows keep their place while edited.
    static func collect(_ nodes: [Node]) -> [SelectionColor] {
        var out: [SelectionColor] = []
        for n in nodes {
            for (f, paint) in n.fills.enumerated() where paint.kind == .solid {
                let key = paint.color.quantized
                if let i = out.firstIndex(where: { $0.color.quantized == key }) {
                    out[i].uses[n.id, default: []].append(f)
                } else {
                    out.append(SelectionColor(color: paint.color, uses: [n.id: [f]]))
                }
            }
        }
        return out
    }
}

extension Paint {
    /// Equatable projection without identity, for "are these fills the same" checks.
    struct Key: Equatable {
        let kind: PaintKind, color: RGBA, stops: [GradientStop], angle: Double, enabled: Bool
        let image: UUID?, mode: ImageFillMode?, scale: Double?, style: UUID?
        let handles: GradientHandles?, adjust: ImageAdjustments?, opacity: Double?, rotation: Int?
        init(_ p: Paint) {
            style = p.styleID
            kind = p.kind; color = p.color; stops = p.stops; angle = p.angle; enabled = p.isEnabled
            image = p.imageRef; mode = p.imageMode; scale = p.imageScale
            handles = p.handles; adjust = p.imageAdjust; opacity = p.imageOpacity; rotation = p.imageRotation
        }
    }
}

private struct MixedRow: View {
    let title: String
    let action: () -> Void
    var body: some View {
        HStack {
            Text(title).font(DS.bodyFont).foregroundStyle(DS.secondary)
            Spacer()
            Button("Unify", action: action).font(DS.captionFont).buttonStyle(.link)
        }
        .frame(height: DS.fieldHeight)
    }
}

/// Show/hide + remove, sharing one grid cell at the end of a fill, stroke or shadow row.
private func rowActions(isEnabled: Bool, kind: String, leading: AnyView? = nil, toggle: @escaping () -> Void, remove: @escaping () -> Void) -> CellButtonGroup {
    CellButtonGroup(items: [
        (isEnabled ? "eye" : "eye.slash", isEnabled ? "Hide \(kind)" : "Show \(kind)", toggle),
        ("minus", "Remove \(kind)", remove),
    ], leading: leading)
}

private struct PaintRow: View {
    @Bindable var editor: Editor
    let index: Int
    let paint: Paint

    private func update(_ name: String, key: String = "", _ body: @escaping (inout Paint) -> Void) {
        let i = index
        editor.updateSelection(key: key.isEmpty ? "" : "fill\(i)\(key)", name: name) { n in
            guard i < n.fills.count else { return }
            body(&n.fills[i])
        }
    }

    static func icon(_ kind: PaintKind) -> String {
        switch kind {
        case .solid: "square.fill"
        case .linear: "square.bottomhalf.filled"
        case .radial: "circle.circle"
        case .angular: "safari"
        case .diamond: "diamond"
        case .image: "photo"
        }
    }

    private func typeMenu(_ label: AnyView) -> some View {
        Menu {
            ForEach(PaintKind.allCases.filter { $0 != .image || !editor.selectedNodes.contains { $0.kind == .text } }, id: \.self) { kind in
                Button {
                    // An image fill with no picture yet asks for one first.
                    if kind == .image && paint.imageRef == nil { editor.chooseImageFill(index: index); return }
                    update("Fill Type") { p in
                        p.kind = kind
                        p.handles = nil
                        if kind != .solid { p.styleID = nil }
                        if kind != .solid && kind != .image && p.stops.count < 2 {
                            p.stops = [GradientStop(position: 0, color: p.color.withAlpha(1)), GradientStop(position: 1, color: p.color.withAlpha(0))]
                        }
                    }
                } label: {
                    if kind == paint.kind { Label(kind.title, icon: "checkmark") } else { Text(kind.title) }
                }
            }
            Divider()
            // How this fill composites over the fills beneath it.
            Menu("Blend Mode") {
                ForEach(BlendMode.allCases, id: \.self) { mode in
                    Toggle(mode.title, isOn: Binding(get: { (paint.blendMode ?? .normal) == mode },
                                                     set: { _ in update("Fill Blend Mode") { $0.blendMode = mode == .normal ? nil : mode } }))
                }
            }
        } label: { label }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .help(paint.blendMode.map { "Fill type · \($0.title)" } ?? "Fill type")
    }

    var body: some View {
        let _ = editor.contentVersion
        VStack(spacing: DS.rowGap) {
            Columns {
                Group {
                    if paint.kind == .solid {
                        if let v = editor.boundVariable(.fill(index), in: editor.selectedNodes) {
                            LinkedStyleField(name: v.name, preview: .color(paint.color), config: editor.fillStylePicker(index, selected: v.id)) {
                                editor.bindSelection([.fill(index)], to: nil)
                            }
                        } else if let style = editor.styles.color(paint.styleID) {
                            LinkedStyleField(name: style.name, preview: .color(style.color), config: editor.fillStylePicker(index, selected: style.id)) {
                                editor.detachFillStyle(index)
                            }
                        } else {
                            ColorField(color: paint.color, onChange: { c in update("Fill Color", key: "c") { $0.color = c } },
                                       accessory: AnyView(StylesButton(config: editor.fillStylePicker(index, selected: nil))))
                        }
                    } else if paint.kind == .image {
                        ImageFillField(editor: editor, paint: paint, index: index)
                    } else {
                        GradientFieldRow(editor: editor, index: index, paint: paint)
                    }
                }
                .opacity(paint.isEnabled ? 1 : 0.5)
                .span(2)
                rowActions(isEnabled: paint.isEnabled, kind: "Fill",
                           leading: paint.kind == .solid ? AnyView(typeMenu(AnyView(FillTypeIcon(changed: paint.blendMode != nil)))) : nil,
                           toggle: { update(paint.isEnabled ? "Hide Fill" : "Show Fill") { $0.isEnabled.toggle() } },
                           remove: {
                               let i = index
                               editor.updateSelection(key: "", name: "Remove Fill") { n in if i < n.fills.count { n.fills.remove(at: i) } }
                           })
            }
            // A solid fill says all there is to say in one row.
            if paint.kind != .solid {
                Columns {
                    typeMenu(AnyView(MenuFieldLabel(title: paint.blendMode.map { "\(paint.kind.title) · \($0.title)" } ?? paint.kind.title, icon: Self.icon(paint.kind))))
                        .span(paint.kind == .linear ? 2 : 3)
                    if paint.kind == .linear {
                        NumberField(icon: "arrow.up.right", value: paint.angle, decimals: 0, suffix: "°", range: -360...360) { a in
                            update("Gradient Angle", key: "a") { $0.angle = a; $0.handles = nil }
                        }
                        .help("Angle")
                    }
                }
                .opacity(paint.isEnabled ? 1 : 0.5)
            }
            if paint.kind == .image {
                ImageFillOptions(editor: editor, index: index, paint: paint)
                    .opacity(paint.isEnabled ? 1 : 0.5)
            }
        }
    }
}

/// What kind of fill it is, as an icon in the row's last cell.
private struct FillTypeIcon: View {
    let changed: Bool
    @State private var hovering = false
    var body: some View {
        Image(icon: "paintbrush").font(.system(size: 13))
            .foregroundStyle(changed ? Color.accentColor : hovering ? Color.primary : DS.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
    }
}

// MARK: - Stroke

private struct StrokeSection: View {
    @Bindable var editor: Editor
    let nodes: [Node]

    var body: some View {
        let strokes = nodes.first?.strokes ?? []
        let isPath = nodes.allSatisfy { $0.isPathBased }
        InspectorSection("Stroke", isEmpty: strokes.isEmpty) {
            SectionAddButton(help: "Add Stroke") {
                editor.updateSelection(key: "", name: "Add Stroke") { n in
                    n.strokes.append(Stroke(color: .black, width: 1, align: n.isPathBased ? .center : .inside))
                }
            }
        } content: {
            if !strokes.isEmpty {
                VStack(spacing: DS.rowGap) {
                    VStack(spacing: DS.lg) {
                        ForEach(Array(strokes.enumerated()).reversed(), id: \.element.id) { i, stroke in
                            StrokeRow(editor: editor, index: i, stroke: stroke, isPath: isPath)
                        }
                    }
                    if nodes.allSatisfy({ $0.kind.supportsIndependentCorners }) { StrokeSidesRow(editor: editor, nodes: nodes) }
                }
            }
        }
    }
}

private struct StrokeRow: View {
    @Bindable var editor: Editor
    let index: Int
    let stroke: Stroke
    let isPath: Bool

    private func update(_ name: String, key: String = "", _ body: @escaping (inout Stroke) -> Void) {
        let i = index
        editor.updateSelection(key: key.isEmpty ? "" : "stroke\(i)\(key)", name: name) { n in
            guard i < n.strokes.count else { return }
            body(&n.strokes[i])
        }
    }

    var body: some View {
        let _ = editor.contentVersion
        VStack(spacing: DS.rowGap) {
            Columns {
                Group {
                    if let paint = stroke.paint, paint.kind.isGradient {
                        GradientFieldRow(editor: editor, index: index, paint: paint, stroke: true)
                    } else if let v = editor.boundVariable(.stroke(index), in: editor.selectedNodes) {
                        LinkedStyleField(name: v.name, preview: .color(stroke.color), config: editor.strokeStylePicker(index, selected: v.id)) {
                            editor.bindSelection([.stroke(index)], to: nil)
                        }
                    } else if let style = editor.styles.color(stroke.styleID) {
                        LinkedStyleField(name: style.name, preview: .color(style.color), config: editor.strokeStylePicker(index, selected: style.id)) {
                            editor.detachStrokeStyle(index)
                        }
                    } else {
                        ColorField(color: stroke.color, onChange: { c in update("Stroke Color", key: "c") { $0.color = c } },
                                   accessory: AnyView(StylesButton(config: editor.strokeStylePicker(index, selected: nil))))
                    }
                }
                    .opacity(stroke.isEnabled ? 1 : 0.5)
                    .span(2)
                rowActions(isEnabled: stroke.isEnabled, kind: "Stroke",
                           toggle: { update("Toggle Stroke") { $0.isEnabled.toggle() } },
                           remove: {
                               let i = index
                               editor.updateSelection(key: "", name: "Remove Stroke") { n in if i < n.strokes.count { n.strokes.remove(at: i) } }
                           })
            }
            Columns {
                NumberField(icon: "line.3.horizontal", value: stroke.width, range: 0...1000, step: 0.5) { w in
                    let i = index
                    editor.updateSelection(key: "stroke\(i)w", name: "Stroke Width") { n in
                        guard i < n.strokes.count else { return }
                        // With per-side widths the weight sets every side that is on.
                        if let sides = n.activeStrokeSides { n.setStrokeSides(sides.withActiveWidth(w)) } else { n.strokes[i].width = w }
                    }
                }
                .help("Weight")
                if !isPath {
                    FieldMenu(title: stroke.align.title, options: StrokeAlign.allCases.map { ($0, $0.title) }, selection: stroke.align) { a in
                        update("Stroke Position") { $0.align = a }
                    }
                }
                NumberField(icon: "circle.dashed", value: stroke.dash, range: 0...1000) { d in update("Dash", key: "d") { $0.dash = d } }
                    .help("Dash length (0 = solid)")
            }
            .opacity(stroke.isEnabled ? 1 : 0.5)
            Columns(count: isPath ? 3 : 2) {
                let kind = stroke.paint?.kind ?? .solid
                FieldMenu(title: kind.title, icon: PaintRow.icon(kind),
                          options: PaintKind.allCases.filter { $0 != .image }.map { ($0, $0.title) }, selection: kind) { k in
                    update("Stroke Type") { s in
                        guard k != .solid else {
                            if let p = s.paint { s.color = p.sortedStops.first?.color ?? s.color }
                            s.paint = nil
                            return
                        }
                        var p = s.paint ?? Paint(s.color)
                        p.kind = k
                        p.handles = nil
                        if p.stops.count < 2 {
                            p.stops = [GradientStop(position: 0, color: s.color.withAlpha(1)), GradientStop(position: 1, color: s.color.withAlpha(0))]
                        }
                        s.paint = p
                        s.styleID = nil
                    }
                }
                .help("Stroke paint")
                if isPath {
                    let cap = stroke.resolvedCap(pathBased: true)
                    FieldMenu(title: cap.title, icon: cap.icon, options: StrokeCap.allCases.map { ($0, $0.title) }, selection: cap) { c in
                        update("Stroke Cap") { $0.cap = c }
                    }
                    .help("End caps of open paths")
                }
                let join = stroke.resolvedJoin(pathBased: isPath)
                FieldMenu(title: join.title, icon: join.icon, options: StrokeJoin.allCases.map { ($0, $0.title) }, selection: join) { j in
                    update("Stroke Join") { $0.join = j }
                }
                .help("Corner joins")
            }
            .opacity(stroke.isEnabled ? 1 : 0.5)
        }
    }
}

/// Which sides of a rectangle, frame or image carry the stroke, with a width for each when custom.
private struct StrokeSidesRow: View {
    @Bindable var editor: Editor
    let nodes: [Node]
    /// Custom stays open even while the four widths happen to be equal.
    @State private var customOpen = false

    private func sides(_ n: Node) -> StrokeSides { n.activeStrokeSides ?? StrokeSides(n.strokes.first?.width ?? 0) }

    var body: some View {
        let _ = editor.contentVersion
        let current = common(nodes) { sides($0) }
        let preset = current?.preset
        let showFields = customOpen || preset == .custom || current == nil
        VStack(spacing: DS.rowGap) {
            Columns {
                FieldMenu(title: customOpen ? "Custom" : preset?.title ?? "Mixed", icon: "square",
                          options: StrokeSides.Preset.allCases.map { ($0, $0.title) }, selection: customOpen ? .custom : preset) { p in
                    customOpen = p == .custom
                    editor.updateSelection(key: "", name: "Stroke Sides") { n in
                        let s = sides(n)
                        let w = s.maxValue > 0 ? s.maxValue : (n.strokes.first?.width ?? 0) > 0 ? n.strokes[0].width : 1
                        n.setStrokeSides(p == .custom ? s : .preset(p, width: w))
                    }
                }
                .help("Stroke sides")
                .span(3)
            }
            if showFields {
                Columns(count: 4) {
                    field("T", "Top stroke width", "T", { $0.top }) { $0.top = $1 }
                    field("R", "Right stroke width", "R", { $0.right }) { $0.right = $1 }
                    field("B", "Bottom stroke width", "B", { $0.bottom }) { $0.bottom = $1 }
                    field("L", "Left stroke width", "L", { $0.left }) { $0.left = $1 }
                }
            }
        }
        .onChange(of: editor.selection) { customOpen = false }
    }

    private func field(_ label: String, _ help: String, _ key: String, _ get: @escaping (StrokeSides) -> Double,
                       _ set: @escaping (inout StrokeSides, Double) -> Void) -> some View {
        NumberField(label: label, value: common(nodes) { get(sides($0)) }, range: 0...1000, step: 0.5) { v in
            editor.updateSelection(key: "strokeSide" + key, name: "Stroke Width") { n in
                var s = sides(n)
                set(&s, v)
                n.setStrokeSides(s)
            }
        }
        .help(help)
    }
}

// MARK: - Markers

private struct MarkerSection: View {
    @Bindable var editor: Editor
    let nodes: [Node]

    var body: some View {
        let open = nodes.allSatisfy { !($0.path?.closed ?? false) }
        if open {
            InspectorSection("Endpoints") {
                Columns(count: 2) {
                    FieldMenu(title: common(nodes) { $0.startMarker }?.title ?? "Mixed", icon: "arrow.left.to.line",
                              options: Marker.allCases.map { ($0, $0.title) }, selection: common(nodes) { $0.startMarker }) { m in
                        editor.updateSelection(key: "", name: "Start Point") { $0.startMarker = m }
                    }
                    FieldMenu(title: common(nodes) { $0.endMarker }?.title ?? "Mixed", icon: "arrow.right.to.line",
                              options: Marker.allCases.map { ($0, $0.title) }, selection: common(nodes) { $0.endMarker }) { m in
                        editor.updateSelection(key: "", name: "End Point") { $0.endMarker = m }
                    }
                }
            }
        }
    }
}

// MARK: - Effects

private struct EffectsSection: View {
    @Bindable var editor: Editor
    let nodes: [Node]

    var body: some View {
        let shadows = nodes.first?.shadows ?? []
        let layerBlur = nodes.first?.layerBlur, backgroundBlur = nodes.first?.backgroundBlur
        let _ = editor.contentVersion
        let linked = common(nodes) { $0.effectStyleID }.flatMap { $0 }.flatMap { editor.styles.effect($0) }
        let surface = nodes.first?.surfaceEffects
        let hasEffects = !shadows.isEmpty || layerBlur != nil || backgroundBlur != nil || surface != nil
        InspectorSection("Effects", isEmpty: !hasEffects && linked == nil) {
            HStack(spacing: DS.xs) {
                StylesButton(config: editor.effectStylePicker(selected: linked?.id, canCreate: hasEffects && linked == nil))
                if linked == nil {
                    Menu {
                        Button("Drop Shadow") { editor.updateSelection(key: "", name: "Add Shadow") { $0.shadows.append(Shadow()) } }
                        Button("Inner Shadow") { editor.updateSelection(key: "", name: "Add Shadow") { $0.shadows.append(Shadow(x: 0, y: 2, blur: 4, isInner: true)) } }
                        Divider()
                        // A layer carries one of each blur, so a kind that is already there is unavailable.
                        Button("Layer Blur") { editor.updateSelection(key: "", name: "Add Layer Blur") { $0.layerBlur = Blur() } }
                            .disabled(layerBlur != nil)
                        Button("Background Blur") { editor.updateSelection(key: "", name: "Add Background Blur") { $0.backgroundBlur = Blur() } }
                            .disabled(backgroundBlur != nil || nodes.first?.supportsBackgroundBlur == false)
                        Button("Progressive Blur") {
                            editor.updateSelection(key: "", name: "Add Progressive Blur") { $0.layerBlur = Blur(radius: 0, ramp: BlurRamp()) }
                        }
                        .disabled(layerBlur != nil)
                        Divider()
                        Button("Noise") { editor.updateSelection(key: "", name: "Add Noise") { $0.surfaceEffects.edit { $0.noise = NoiseEffect() } } }
                            .disabled(surface?.noise != nil || nodes.first?.supportsNoise == false)
                        Button("Texture") { editor.updateSelection(key: "", name: "Add Texture") { $0.surfaceEffects.edit { $0.texture = TextureEffect() } } }
                            .disabled(surface?.texture != nil)
                    } label: {
                        HeaderIcon()
                    }
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .menuIndicator(.hidden)
                    .help("Add Effect")
                }
            }
        } content: {
            if let linked {
                LinkedStyleField(name: linked.name, preview: .effect(linked), config: editor.effectStylePicker(selected: linked.id, canCreate: false)) {
                    editor.detachEffectStyle()
                }
            } else if hasEffects {
                VStack(spacing: DS.lg) {
                    ForEach(Array(shadows.enumerated()), id: \.element.id) { i, shadow in
                        ShadowRow(editor: editor, index: i, shadow: shadow)
                    }
                    if let layerBlur {
                        BlurRow(editor: editor, background: false, blur: layerBlur, other: backgroundBlur != nil,
                                canSwitch: nodes.first?.supportsBackgroundBlur ?? false)
                    }
                    if let backgroundBlur {
                        BlurRow(editor: editor, background: true, blur: backgroundBlur, other: layerBlur != nil, canSwitch: true)
                    }
                    if let noise = surface?.noise {
                        NoiseEffectRow(noise: noise, update: { name, key, body in
                            editor.updateSelection(key: key.isEmpty ? "" : "noise\(key)", name: name) { n in n.surfaceEffects.edit { if $0.noise != nil { body(&$0.noise!) } } }
                        }, remove: {
                            editor.updateSelection(key: "", name: "Remove Noise") { $0.surfaceEffects.edit { $0.noise = nil } }
                        })
                    }
                    if let texture = surface?.texture {
                        TextureEffectRow(texture: texture, update: { name, key, body in
                            editor.updateSelection(key: key.isEmpty ? "" : "texture\(key)", name: name) { n in n.surfaceEffects.edit { if $0.texture != nil { body(&$0.texture!) } } }
                        }, remove: {
                            editor.updateSelection(key: "", name: "Remove Texture") { $0.surfaceEffects.edit { $0.texture = nil } }
                        })
                    }
                }
            }
        }
    }
}

private struct ShadowRow: View {
    @Bindable var editor: Editor
    let index: Int
    let shadow: Shadow

    private func update(_ name: String, key: String = "", _ body: @escaping (inout Shadow) -> Void) {
        let i = index
        editor.updateSelection(key: key.isEmpty ? "" : "shadow\(i)\(key)", name: name) { n in
            guard i < n.shadows.count else { return }
            body(&n.shadows[i])
        }
    }

    var body: some View {
        VStack(spacing: DS.rowGap) {
            Columns {
                FieldMenu(title: shadow.isInner ? "Inner Shadow" : "Drop Shadow", icon: shadow.isInner ? "square.inset.filled" : "square.on.square",
                          options: [(false, "Drop Shadow"), (true, "Inner Shadow")], selection: shadow.isInner) { v in
                    update("Shadow Type") { $0.isInner = v }
                }
                .span(2)
                rowActions(isEnabled: shadow.isEnabled, kind: "Shadow",
                           toggle: { update("Toggle Shadow") { $0.isEnabled.toggle() } },
                           remove: {
                               let i = index
                               editor.updateSelection(key: "", name: "Remove Shadow") { n in if i < n.shadows.count { n.shadows.remove(at: i) } }
                           })
            }
            Group {
                Columns {
                    NumberField(label: "X", value: shadow.x) { v in update("Shadow", key: "x") { $0.x = v } }
                    NumberField(label: "Y", value: shadow.y) { v in update("Shadow", key: "y") { $0.y = v } }
                    NumberField(label: "B", value: shadow.blur, range: 0...500) { v in update("Shadow", key: "b") { $0.blur = v } }
                        .help("Blur")
                }
                Columns {
                    ColorField(color: shadow.color) { c in update("Shadow Color", key: "c") { $0.color = c } }.span(2)
                    NumberField(label: "S", value: shadow.spread ?? 0, range: -500...500) { v in update("Shadow", key: "s") { $0.spread = v == 0 ? nil : v } }
                        .help("Spread")
                }
            }
            .opacity(shadow.isEnabled ? 1 : 0.5)
        }
    }
}

/// A layer blur or background blur. The type menu switches a blur to the other kind when the
/// layer doesn't already have one.
private struct BlurRow: View {
    @Bindable var editor: Editor
    let background: Bool
    let blur: Blur
    /// The layer already has the other kind of blur.
    let other: Bool
    let canSwitch: Bool

    private var title: String { background ? "Background Blur" : "Layer Blur" }

    private func update(_ name: String, key: String = "", _ body: @escaping (inout Blur) -> Void) {
        let background = background
        editor.updateSelection(key: key.isEmpty ? "" : "blur\(background)\(key)", name: name) { n in
            if background { if n.backgroundBlur != nil { body(&n.backgroundBlur!) } }
            else if n.layerBlur != nil { body(&n.layerBlur!) }
        }
    }

    private func switchType(to background: Bool) {
        editor.updateSelection(key: "", name: "Blur Type") { n in
            if background { guard n.backgroundBlur == nil, let b = n.layerBlur else { return }; n.backgroundBlur = b; n.layerBlur = nil }
            else { guard n.layerBlur == nil, let b = n.backgroundBlur else { return }; n.layerBlur = b; n.backgroundBlur = nil }
        }
    }

    var body: some View {
        let options = other || !canSwitch
            ? [(background, title)]
            : [(false, "Layer Blur"), (true, "Background Blur")]
        VStack(spacing: DS.rowGap) {
            Columns {
                FieldMenu(title: blur.isProgressive ? "Progressive \(title)" : title, icon: "drop", options: options, selection: background) { switchType(to: $0) }
                    .span(2)
                rowActions(isEnabled: blur.isEnabled, kind: "Blur",
                           toggle: { update("Toggle Blur") { $0.isEnabled.toggle() } },
                           remove: {
                               let background = background
                               editor.updateSelection(key: "", name: "Remove Blur") { n in
                                   if background { n.backgroundBlur = nil } else { n.layerBlur = nil }
                               }
                           })
            }
            BlurAmountRows(blur: blur, isEnabled: blur.isEnabled) { name, key, body in update(name, key: key, body) }
        }
    }
}

// MARK: - Export

private struct ExportSection: View {
    @Bindable var editor: Editor
    let nodes: [Node]

    var body: some View {
        let settings = nodes.first?.exports ?? []
        InspectorSection("Export") {
            SectionAddButton(help: "Add Export Size") {
                editor.updateSelection(key: "", name: "Add Export") { n in
                    let next: Double = n.exports.isEmpty ? 1 : (n.exports.map(\.scale).max() ?? 1) + 1
                    n.exports.append(ExportSetting(scale: next, format: n.exports.last?.format ?? .png))
                }
            }
        } content: {
            VStack(spacing: DS.rowGap) {
                ForEach(Array(settings.enumerated()), id: \.element.id) { i, s in
                    Columns {
                        FieldMenu(title: "\(formatNumber(s.scale))×", options: [0.5, 1, 1.5, 2, 3, 4].map { ($0, "\(formatNumber($0))×") }, selection: s.scale) { v in
                            editor.updateSelection(key: "", name: "Export Scale") { n in if i < n.exports.count { n.exports[i].scale = v } }
                        }
                        .opacity(s.format.isRaster ? 1 : 0.4)
                        FieldMenu(title: s.format.title, options: ExportFormat.allCases.map { ($0, $0.title) }, selection: s.format) { f in
                            editor.updateSelection(key: "", name: "Export Format") { n in if i < n.exports.count { n.exports[i].format = f } }
                        }
                        CellButton(symbol: "minus", help: "Remove Export Size") {
                            editor.updateSelection(key: "", name: "Remove Export") { n in if i < n.exports.count { n.exports.remove(at: i) } }
                        }
                    }
                }
                Button {
                    exportNow()
                } label: {
                    Label(nodes.count == 1 ? "Export \(nodes[0].name)" : "Export \(nodes.count) Layers", icon: "square.and.arrow.up")
                        .lineLimit(1)
                        .padding(.horizontal, DS.md)
                }
                .buttonStyle(PanelButtonStyle())
                .padding(.top, settings.isEmpty ? 0 : DS.xs)
            }
        }
    }

    private func exportNow() {
        var jobs: [Exporter.Job] = []
        for n in nodes {
            let settings = n.exports.isEmpty ? [ExportSetting()] : n.exports
            for s in settings { jobs.append(Exporter.Job(ids: [n.id], node: n, setting: s)) }
        }
        Exporter.run(jobs, document: editor.document, editor: editor, window: NSApp.keyWindow)
    }
}
