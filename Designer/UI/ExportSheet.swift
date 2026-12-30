import SwiftUI

/// Quick export for the selection, or every root frame when nothing is selected.
///
/// A calm layout: a file list (only when exporting several files) that also picks what the
/// preview shows, a clean preview stage, and two matching selectors for format and scale.
struct ExportSheet: View {
    let editor: Editor
    @Environment(\.dismiss) private var dismiss
    @AppStorage("export.format") private var format: ExportFormat = .png
    @AppStorage("export.scale") private var scale: Double = 2
    @AppStorage("export.backdrop") private var backdrop: Backdrop = .checker

    @State private var focus = 0
    @State private var preview: NSImage?
    @State private var thumbnails: [Int: NSImage] = [:]
    @State private var estimate: Int?

    static let scales: [Double] = [0.5, 1, 2, 3, 4]

    // MARK: Targets

    private var targets: [UUID] {
        let sel = editor.topLevelSelection
        if !sel.isEmpty { return editor.document.sortedByZ(sel) }
        let frames = editor.currentPage.rootIDs.filter { editor.document.nodes[$0]?.kind == .frame }
        return frames.isEmpty ? editor.currentPage.rootIDs : frames
    }

    private var separateFiles: Bool { editor.topLevelSelection.isEmpty && targets.count > 1 }

    /// One entry per file that will be written.
    private var files: [[UUID]] { separateFiles ? targets.map { [$0] } : (targets.isEmpty ? [] : [targets]) }

    private var setting: ExportSetting { ExportSetting(scale: format.isRaster ? scale : 1, format: format) }

    private func node(for file: [UUID]) -> Node? { file.count == 1 ? editor.document.nodes[file[0]] : nil }

    private func fileName(_ file: [UUID]) -> String { Exporter.fileName(for: node(for: file), setting: setting) }

    private func pixelSize(_ file: [UUID]) -> CGSize? {
        guard let b = Exporter.bounds(file, in: editor.document) else { return nil }
        let s = format.isRaster ? scale : 1
        return CGSize(width: ceil(b.width * s), height: ceil(b.height * s))
    }

    private func sizeText(_ file: [UUID]) -> String {
        guard let s = pixelSize(file) else { return "—" }
        return "\(Int(s.width)) × \(Int(s.height))" + (format.isRaster ? " px" : " pt")
    }

    // MARK: Body

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            HStack(alignment: .top, spacing: 16) {
                if separateFiles { fileList.frame(width: 196) }
                VStack(spacing: 14) {
                    stage
                    controls
                }
            }
            .frame(height: 452)
            .padding(.horizontal, 20)
            footer
        }
        .frame(width: separateFiles ? 760 : 560)
        .task { await renderThumbnails() }
        .task(id: RenderKey(format: format, scale: scale, focus: focus)) { await refresh() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Export").font(.system(size: 15, weight: .semibold))
            Text(subtitle).font(DS.bodyFont).foregroundStyle(DS.secondary).lineLimit(1)
        }
        .padding(.horizontal, 20)
        .padding(.top, 18)
        .padding(.bottom, 14)
    }

    private var subtitle: String {
        if !editor.topLevelSelection.isEmpty {
            return targets.count == 1 ? (editor.document.nodes[targets[0]]?.name ?? "Selection") : "\(targets.count) layers"
        }
        return targets.count == 1 ? (editor.document.nodes[targets[0]]?.name ?? "Page") : "\(targets.count) frames on \(editor.currentPage.name)"
    }

    // MARK: File list

    private var fileList: some View {
        ScrollView {
            VStack(spacing: 2) {
                ForEach(Array(files.enumerated()), id: \.offset) { i, file in
                    FileRow(thumbnail: thumbnails[i], name: fileName(file), detail: sizeText(file), isSelected: i == focus) {
                        focus = i
                    }
                }
            }
            .padding(4)
        }
        .scrollIndicators(.never)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(DS.fieldFill))
    }

    // MARK: Preview

    private var stage: some View {
        VStack(spacing: 10) {
            ZStack {
                backdrop.background
                if let preview {
                    Image(nsImage: preview)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .padding(28)
                } else if files.isEmpty {
                    Text("Nothing to export").font(DS.bodyFont).foregroundStyle(DS.secondary)
                } else {
                    ProgressView().controlSize(.small)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.07), lineWidth: 1))
            .overlay(alignment: .topTrailing) { BackdropPicker(selection: $backdrop).padding(8) }

            if let file = files[safe: focus] {
                HStack(spacing: 6) {
                    Text(fileName(file)).font(.system(size: 12, weight: .medium)).lineLimit(1).truncationMode(.middle)
                    Text("·").foregroundStyle(DS.tertiary)
                    Text(sizeText(file)).foregroundStyle(DS.secondary)
                    if let estimate {
                        Text("·").foregroundStyle(DS.tertiary)
                        Text(ByteCountFormatter.string(fromByteCount: Int64(estimate), countStyle: .file))
                            .foregroundStyle(DS.secondary)
                    }
                }
                .font(.system(size: 12).monospacedDigit())
                .frame(maxWidth: .infinity)
            }
        }
    }

    // MARK: Controls

    private var controls: some View {
        VStack(spacing: 10) {
            controlRow("Format") {
                SlidingPicker(options: ExportFormat.allCases.map { ($0, $0.title) }, selection: $format)
            }
            controlRow("Scale") {
                SlidingPicker(options: Self.scales.map { ($0, formatNumber($0) + "×") }, selection: $scale)
                    .disabled(!format.isRaster)
                    .opacity(format.isRaster ? 1 : 0.4)
                    .help(format.isRaster ? "" : "\(format.title) is vector and stays sharp at any size")
            }
        }
    }

    private func controlRow<C: View>(_ title: String, @ViewBuilder content: () -> C) -> some View {
        HStack(spacing: 12) {
            Text(title).font(DS.bodyFont).foregroundStyle(DS.secondary).frame(width: 46, alignment: .leading)
            content()
        }
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 10) {
            Text(separateFiles ? "Each frame is saved as its own file." : "")
                .font(DS.captionFont)
                .foregroundStyle(DS.tertiary)
            Spacer()
            Button("Cancel") { dismiss() }
                .keyboardShortcut(.cancelAction)
                .controlSize(.large)
            Button(separateFiles ? "Export \(files.count) Files…" : "Export…") { export() }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.glassProminent)
                .controlSize(.large)
                .disabled(files.isEmpty)
        }
        .padding(20)
    }

    // MARK: Rendering

    private func render(_ ids: [UUID], fitting side: CGFloat) async -> NSImage? {
        let doc = editor.document
        // JPG has no transparency: preview it flattened on white, like the file will be.
        let bg: RGBA? = format == .jpg ? .white : nil
        let image = await Task.detached(priority: .userInitiated) { () -> CGImage? in
            guard let b = Exporter.bounds(ids, in: doc) else { return nil }
            return Exporter.image(ids: ids, document: doc, scale: min(2, side / max(b.width, b.height, 1)), background: bg)
        }.value
        guard let cg = image else { return nil }
        return NSImage(cgImage: cg, size: CGSize(width: CGFloat(cg.width) / 2, height: CGFloat(cg.height) / 2))
    }

    private func renderThumbnails() async {
        guard separateFiles else { return }
        for (i, file) in files.prefix(60).enumerated() where !Task.isCancelled { thumbnails[i] = await render(file, fitting: 96) }
    }

    private func refresh() async {
        guard let file = files[safe: focus] else { return }
        estimate = nil
        let image = await render(file, fitting: 1000)
        guard !Task.isCancelled else { return }
        preview = image
        // Let rapid clicks settle before encoding the real file to measure it.
        try? await Task.sleep(for: .milliseconds(180))
        guard !Task.isCancelled else { return }
        if let px = pixelSize(file), format.isRaster, px.width * px.height > 24_000_000 { return }
        let doc = editor.document, format = format, scale = format.isRaster ? scale : 1
        let size = await Task.detached(priority: .utility) { Exporter.data(ids: file, document: doc, format: format, scale: scale)?.count }.value
        if !Task.isCancelled { estimate = size }
    }

    private func export() {
        let setting = self.setting
        let doc = editor.document, editor = editor
        let jobs = files.map { Exporter.Job(ids: $0, node: node(for: $0), setting: setting) }
        dismiss()
        DispatchQueue.main.async { Exporter.run(jobs, document: doc, editor: editor, window: NSApp.keyWindow) }
    }

    private struct RenderKey: Equatable {
        let format: ExportFormat, scale: Double, focus: Int
    }
}

// MARK: - Backdrop

enum Backdrop: String, CaseIterable {
    case checker, light, dark

    @ViewBuilder var background: some View {
        switch self {
        case .checker: SoftChecker()
        case .light: Color(white: 0.98)
        case .dark: Color(white: 0.12)
        }
    }

    var symbol: String {
        switch self {
        case .checker: "checkerboard.rectangle"
        case .light: "sun.max"
        case .dark: "moon"
        }
    }

    var help: String {
        switch self {
        case .checker: "Transparent"
        case .light: "Light background"
        case .dark: "Dark background"
        }
    }
}

/// A low-contrast checkerboard, so transparency reads without fighting the artwork.
private struct SoftChecker: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        Canvas { ctx, size in
            let s: CGFloat = 8
            let dark = scheme == .dark
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(white: dark ? 0.14 : 0.985)))
            var path = Path()
            var y: CGFloat = 0, row = 0
            while y < size.height {
                var x: CGFloat = row % 2 == 0 ? 0 : s
                while x < size.width {
                    path.addRect(CGRect(x: x, y: y, width: s, height: s))
                    x += s * 2
                }
                y += s; row += 1
            }
            ctx.fill(path, with: .color(Color(white: dark ? 0.17 : 0.95)))
        }
    }
}

private struct BackdropPicker: View {
    @Binding var selection: Backdrop

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Backdrop.allCases, id: \.self) { b in
                Button { selection = b } label: {
                    Image(systemName: b.symbol)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(selection == b ? Color.primary : DS.tertiary)
                        .frame(width: 26, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(b.help)
            }
        }
        .padding(2)
        .glassEffect(.regular, in: .capsule)
    }
}

// MARK: - Pieces

private struct FileRow: View {
    let thumbnail: NSImage?
    let name: String
    let detail: String
    let isSelected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                ZStack {
                    SoftChecker()
                    if let thumbnail {
                        Image(nsImage: thumbnail).resizable().interpolation(.high).aspectRatio(contentMode: .fit).padding(3)
                    }
                }
                .frame(width: 40, height: 30)
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
                VStack(alignment: .leading, spacing: 1) {
                    Text(name).font(.system(size: 12, weight: .medium)).lineLimit(1).truncationMode(.middle)
                    Text(detail).font(.system(size: 10.5).monospacedDigit()).foregroundStyle(DS.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(6)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSelected ? Color.accentColor.opacity(0.14) : hovering ? Color.primary.opacity(0.04) : .clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(name)
    }
}

/// A segmented control whose selection is a raised thumb that slides between options.
struct SlidingPicker<Value: Hashable>: View {
    let options: [(Value, String)]
    @Binding var selection: Value
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.0) { value, title in
                let on = value == selection
                Button {
                    withAnimation(.snappy(duration: 0.22)) { selection = value }
                } label: {
                    Text(title)
                        .font(.system(size: 12, weight: on ? .semibold : .regular).monospacedDigit())
                        .foregroundStyle(on ? Color.primary : DS.secondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 26)
                        .background {
                            if on {
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(DS.panel)
                                    .shadow(color: .black.opacity(0.1), radius: 1.5, y: 0.5)
                                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5))
                                    .matchedGeometryEffect(id: "thumb", in: ns)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(DS.fieldFill))
    }
}
