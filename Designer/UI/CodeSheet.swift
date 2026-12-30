import AppKit
import SwiftUI
import UniformTypeIdentifiers

extension CodeGenerator.Framework {
    var title: String {
        switch self {
        case .react: "React"
        case .svelte: "Svelte"
        case .swiftui: "SwiftUI"
        }
    }

    var fileExtension: String {
        switch self {
        case .react: "tsx"
        case .svelte: "svelte"
        case .swiftui: "swift"
        }
    }
}

/// Inspector section for copying or inspecting a selected layer as React, Svelte 5, or SwiftUI.
struct CodeSection: View {
    @Bindable var editor: Editor
    let node: Node

    @AppStorage("export.codeFramework") private var framework: CodeGenerator.Framework = .svelte
    @State private var isSheetPresented = false
    @State private var copied = false
    @State private var copyTask: Task<Void, Never>?

    var body: some View {
        let _ = editor.contentVersion
        InspectorSection("Code") {
            VStack(spacing: DS.rowGap) {
                SlidingPicker(
                    options: CodeGenerator.Framework.allCases.map { ($0, $0.title) },
                    selection: $framework
                )
                HStack(spacing: DS.sm) {
                    Button {
                        copyCode()
                    } label: {
                        Label(copied ? "Copied" : (framework == .react ? "Copy TSX" : "Copy"), icon: copied ? "checkmark" : "square.on.square")
                            .lineLimit(1)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PanelButtonStyle())

                    Button {
                        isSheetPresented = true
                    } label: {
                        Label("View…", icon: "chevron.left.forwardslash.chevron.right")
                            .lineLimit(1)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PanelButtonStyle())
                }
            }
        }
        .onChange(of: framework) { _, _ in resetCopied() }
        .onChange(of: node.id) { _, _ in resetCopied() }
        .onDisappear { copyTask?.cancel() }
        .sheet(isPresented: $isSheetPresented) {
            CodeSheet(editor: editor, nodeID: node.id, framework: $framework)
        }
    }

    private func resetCopied() {
        copyTask?.cancel()
        copyTask = nil
        copied = false
    }

    private func copyCode() {
        guard let made = try? CodeGenerator.generate(node.id, in: editor.document, as: framework) else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(made.code, forType: .string)
        copied = true
        copyTask?.cancel()
        copyTask = Task {
            try? await Task.sleep(for: .seconds(1.2))
            if !Task.isCancelled { copied = false }
        }
    }
}

/// Modal preview for generated code with framework switching, React CSS tab, copy, and save.
struct CodeSheet: View {
    @Bindable var editor: Editor
    let nodeID: UUID
    @Binding var framework: CodeGenerator.Framework
    @Environment(\.dismiss) private var dismiss

    enum Tab: String, CaseIterable {
        case component, css
        var title: String {
            switch self {
            case .component: "Component"
            case .css: "CSS"
            }
        }
    }

    @State private var tab: Tab = .component
    @State private var copied = false
    @State private var copyTask: Task<Void, Never>?
    @State private var generated: (code: String, css: String?, notes: [String])?

    init(editor: Editor, nodeID: UUID, framework: Binding<CodeGenerator.Framework>) {
        self.editor = editor
        self.nodeID = nodeID
        self._framework = framework
        self._generated = State(initialValue: try? CodeGenerator.generate(nodeID, in: editor.document, as: framework.wrappedValue))
    }

    private var node: Node? { editor.document.nodes[nodeID] }

    private var hasCSS: Bool { !(generated?.css?.isEmpty ?? true) }

    private var activeText: String {
        guard let generated else { return "" }
        if tab == .css, let css = generated.css, !css.isEmpty { return css }
        return generated.code
    }

    private var suggestedFileName: String {
        let base = node.map(CodeGenerator.typeName) ?? "Component"
        let ext = (tab == .css && hasCSS) ? "css" : framework.fileExtension
        return "\(base).\(ext)"
    }

    var body: some View {
        let _ = editor.contentVersion
        VStack(alignment: .leading, spacing: 0) {
            header
            VStack(spacing: 12) {
                HStack(spacing: 12) {
                    SlidingPicker(
                        options: CodeGenerator.Framework.allCases.map { ($0, $0.title) },
                        selection: $framework
                    )
                    if hasCSS {
                        SlidingPicker(
                            options: Tab.allCases.map { ($0, $0.title) },
                            selection: $tab
                        )
                        .frame(width: 180)
                    }
                }
                codeStage
                if let notes = generated?.notes, !notes.isEmpty {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 3) {
                            ForEach(notes, id: \.self) { note in
                                Text(note)
                                    .font(DS.captionFont)
                                    .foregroundStyle(DS.secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                    .frame(maxHeight: 72)
                }
            }
            .padding(.horizontal, 20)
            footer
        }
        .frame(width: 680, height: 540)
        .task(id: RefreshKey(nodeID: nodeID, framework: framework, version: editor.contentVersion)) {
            generated = try? CodeGenerator.generate(nodeID, in: editor.document, as: framework)
            if !hasCSS { tab = .component }
        }
        .onChange(of: framework) { _, _ in resetCopied() }
        .onChange(of: tab) { _, _ in resetCopied() }
        .onDisappear { copyTask?.cancel() }
    }

    private struct RefreshKey: Equatable {
        let nodeID: UUID
        let framework: CodeGenerator.Framework
        let version: Int
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Code").font(.system(size: 15, weight: .semibold))
            Text(node?.name ?? "Selection").font(DS.bodyFont).foregroundStyle(DS.secondary).lineLimit(1)
        }
        .padding(.horizontal, 20)
        .padding(.top, 18)
        .padding(.bottom, 14)
    }

    private var codeStage: some View {
        ScrollView([.vertical, .horizontal]) {
            Text(activeText)
                .font(.system(size: 11.5, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(14)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(DS.fieldFill))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.07), lineWidth: 1))
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Text(suggestedFileName)
                .font(.system(size: 12))
                .foregroundStyle(DS.tertiary)
                .lineLimit(1)
            Spacer()
            Button("Done") { dismiss() }
                .keyboardShortcut(.cancelAction)
                .controlSize(.large)
            Button(copied ? "Copied" : "Copy") { copy() }
                .controlSize(.large)
                .disabled(activeText.isEmpty)
            Button("Save…") { save() }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.glassProminent)
                .controlSize(.large)
                .disabled(activeText.isEmpty)
        }
        .padding(20)
    }

    private func resetCopied() {
        copyTask?.cancel()
        copyTask = nil
        copied = false
    }

    private func copy() {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(activeText, forType: .string)
        copied = true
        copyTask?.cancel()
        copyTask = Task {
            try? await Task.sleep(for: .seconds(1.2))
            if !Task.isCancelled { copied = false }
        }
    }

    private func save() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = suggestedFileName
        let ext = (tab == .css && hasCSS) ? "css" : framework.fileExtension
        if let type = UTType(filenameExtension: ext) {
            panel.allowedContentTypes = [type]
        }
        let text = activeText
        let writeFile: (URL) -> Void = { url in
            do {
                try text.write(to: url, atomically: true, encoding: .utf8)
            } catch {
                NSApp.presentError(error)
            }
        }
        if let window = NSApp.keyWindow {
            panel.beginSheetModal(for: window) { response in
                if response == .OK, let url = panel.url { writeFile(url) }
            }
        } else if panel.runModal() == .OK, let url = panel.url {
            writeFile(url)
        }
    }
}
