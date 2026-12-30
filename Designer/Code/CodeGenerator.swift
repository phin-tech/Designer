import CoreGraphics
import Foundation

/// Turns layers into code to start from: SwiftUI, React with a stylesheet, or Svelte 5. Components
/// linked to source are used rather than rebuilt, and variables and styles come out under the names
/// `DesignTokens` exports them with.
nonisolated struct CodeGenerator {
    enum Framework: String, CaseIterable { case react, svelte, swiftui }

    let doc: DesignDocument
    /// Linked components used, for imports.
    private var imports: [String: String] = [:]
    /// Type-only imports (e.g. `Snippet` from `svelte`).
    private var typeImports: Set<String> = []
    /// Component properties bound by layers while emitting a Svelte main component or variant set.
    private var propVars: [UUID: String] = [:]
    private var rootClassOverride: String?
    private var isVariantSetExport = false
    private(set) var notes: [String] = []
    private var classes: [String: Int] = [:]
    private var css: [String] = []
    private var written: [String: String] = [:]

    static func generate(_ id: UUID, in doc: DesignDocument, as framework: Framework) throws -> (code: String, css: String?, notes: [String]) {
        guard let n = doc.nodes[id] else { throw AgentError("That layer is gone.") }
        var g = CodeGenerator(doc: doc)
        let name = Self.typeName(n)
        switch framework {
        case .react:
            let body = g.jsx(id, parent: nil, indent: 2)
            let imports = g.imports.sorted { $0.key < $1.key }.map { "import { \($0.key) } from \"\($0.value)\";\n" }.joined()
            let code = "\(imports)import \"./\(name).css\";\n\nexport function \(name)() {\n  return (\n\(body)\n  );\n}\n"
            return (code, g.css.joined(separator: "\n"), g.notes)
        case .svelte:
            return (g.svelteFile(id, node: n), nil, g.notes)
        case .swiftui:
            let body = g.swift(id, parent: nil, indent: 2)
            let used = g.imports.isEmpty ? "" : "// Uses " + g.imports.sorted { $0.key < $1.key }.map { "\($0.key) (\($0.value))" }.joined(separator: ", ") + "\n"
            return ("import SwiftUI\n\n\(used)struct \(name): View {\n    var body: some View {\n\(body)\n    }\n}\n", nil, g.notes)
        }
    }

    private init(doc: DesignDocument) { self.doc = doc }

    // MARK: Shared

    static func typeName(_ n: Node) -> String {
        typeName(n.name)
    }

    static func typeName(_ raw: String) -> String {
        let words = raw.split { !$0.isLetter && !$0.isNumber }.map { $0.prefix(1).uppercased() + $0.dropFirst() }
        let s = words.joined().filter(\.isASCII)
        return s.isEmpty || s.first!.isNumber ? "Design" + s : s
    }

    private func f(_ v: Double) -> String { DesignTokens.number((v * 100).rounded() / 100) }
    private func pad(_ level: Int) -> String { String(repeating: "  ", count: level) }

    private mutating func note(_ s: String) { if !notes.contains(s) { notes.append(s) } }

    /// The source a component instance stands for, and what it is set to.
    private func linked(_ n: Node) -> (link: CodeLink, symbol: String, settings: [(name: String, kind: ComponentPropertyKind?, value: String)])? {
        guard let main = n.componentID, let m = doc.nodes[main] else { return nil }
        let set = Components.setContaining(main, in: doc)
        guard let link = m.codeLink ?? set.flatMap({ doc.nodes[$0]?.codeLink }) else { return nil }
        var settings: [(String, ComponentPropertyKind?, String)] = (m.variantValues ?? [:]).sorted { $0.key < $1.key }.map { ($0.key, nil, $0.value) }
        for p in Components.instanceProperties(of: n.id, doc: doc) {
            let value = p.kind == .instanceSwap ? UUID(uuidString: p.value).flatMap { doc.nodes[$0]?.name } ?? p.value : p.value
            settings.append((p.name, p.kind, value))
        }
        return (link, link.symbol ?? Self.typeName(set.flatMap { doc.nodes[$0] } ?? m), settings)
    }

    /// Artwork: something drawn, with no text or layout in it.
    private func isArtwork(_ n: Node) -> Bool {
        if n.isPathBased || n.isBoolean { return true }
        if [.polygon, .star].contains(n.kind) || n.arc?.isFullEllipse == false { return true }
        guard n.kind == .group || (n.kind == .frame && n.autoLayout == nil && max(n.width, n.height) <= 64), !n.childIDs.isEmpty else { return false }
        let inside = doc.descendants(of: n.id).compactMap { doc.nodes[$0] }
        return inside.contains { $0.isPathBased || $0.isBoolean } && !inside.contains { $0.kind == .text || $0.kind == .image || $0.autoLayout != nil }
    }

    private func visibleChildren(_ n: Node) -> [Node] { n.childIDs.compactMap { doc.nodes[$0] }.filter(\.isVisible) }

    private func token(_ slot: VariableSlot, _ n: Node, style: UUID? = nil) -> String? {
        n.variable(for: slot).flatMap { doc.variables.variable($0)?.name } ?? doc.styles.color(style)?.name
    }

    private func shown(_ n: Node) -> String {
        let t = n.text ?? ""
        return switch n.textStyle?.textCase {
        case .upper: t.uppercased()
        case .lower: t.lowercased()
        case .title: t.capitalized
        default: t
        }
    }

    // MARK: React

    /// Layers that look the same share a class.
    private mutating func write(_ rules: [(String, String)], for n: Node, path: String? = nil) -> String {
        let body = rules.map { "  \($0.0): \($0.1);\n" }.joined()
        let key = (isVariantSetExport, path).0 ? "\(path ?? "")\n\(n.name)\n\(body)" : n.name + "\n" + body
        if let known = written[key] { return known }
        let name = className(n)
        written[key] = name
        css.append(".\(name) {\n\(body)}")
        return name
    }

    private mutating func className(_ n: Node) -> String {
        let base = DesignTokens.cssName(String((n.kind == .text && n.name == n.text ? "text" : n.name).prefix(32)).filter(\.isASCII))
        let count = classes[base, default: 0] + 1
        classes[base] = count
        let name = count == 1 ? base : "\(base)-\(count)"
        return name.first!.isNumber ? "n\(name)" : name
    }

    private func cssColor(_ c: RGBA, _ slot: VariableSlot, _ n: Node, style: UUID?) -> String {
        token(slot, n, style: style).map { "var(--\(DesignTokens.cssName($0)))" } ?? c.css.lowercased()
    }

    private func cssNumber(_ v: Double, _ slot: VariableSlot, _ n: Node) -> String {
        n.variable(for: slot).flatMap { doc.variables.variable($0) }.map { "var(--\(DesignTokens.cssName($0.name)))" } ?? (v == 0 ? "0" : f(v) + "px")
    }

    private mutating func rules(_ n: Node, parent: Node?) -> [(String, String)] {
        var r: [(String, String)] = []
        let sizing = n.layoutSizing ?? LayoutSizing()
        let inFlow = parent?.autoLayout != nil && !sizing.absolute
        if let parent, !inFlow {
            r += [("position", "absolute"), ("left", f(n.x - parent.x) + "px"), ("top", f(n.y - parent.y) + "px")]
        } else if n.kind == .frame, n.autoLayout == nil || n.childIDs.contains(where: { doc.nodes[$0]?.layoutSizing?.absolute == true }) { r.append(("position", "relative")) }
        func size(_ property: String, _ mode: LayoutSizeMode, _ v: Double, along: Bool, hugs: Bool) {
            switch mode {
            case .fill where inFlow: r.append(along ? ("flex", "1 1 0") : ("align-self", "stretch"))
                if along { r.append(("min-\(property)", "0")) }
            case .hug: break
            default: if !hugs { r.append((property, f(v) + "px")); if inFlow, along { r.append(("flex-shrink", "0")) } }
            }
        }
        let row = parent?.autoLayout?.direction != .vertical
        let text = n.kind == .text ? n.textStyle ?? TextStyle() : nil
        size("width", sizing.horizontal, n.width, along: row, hugs: text?.sizing == .autoWidth)
        size("height", sizing.vertical, n.height, along: !row, hugs: text.map { $0.sizing != .fixedSize } ?? false)
        for (k, v) in [("min-width", sizing.minWidth), ("max-width", sizing.maxWidth), ("min-height", sizing.minHeight), ("max-height", sizing.maxHeight)] { if let v { r.append((k, f(v) + "px")) } }

        if let l = n.autoLayout {
            r += [("display", "flex"), ("flex-direction", l.direction == .vertical ? "column" : "row")]
            if l.gap != 0, !l.spaceBetween { r.append(("gap", cssNumber(l.gap, .gap, n))) }
            let p = [cssNumber(l.paddingTop, .paddingTop, n), cssNumber(l.paddingRight, .paddingRight, n), cssNumber(l.paddingBottom, .paddingBottom, n), cssNumber(l.paddingLeft, .paddingLeft, n)]
            if p.contains(where: { $0 != "0" }) { r.append(("padding", Set(p).count == 1 ? p[0] : p[0] == p[2] && p[1] == p[3] ? "\(p[0]) \(p[1])" : p.joined(separator: " "))) }
            func css(_ a: LayoutAlign) -> String { switch a { case .start: "flex-start"; case .center: "center"; case .end: "flex-end" } }
            if l.spaceBetween { r.append(("justify-content", "space-between")) } else if l.primary != .start { r.append(("justify-content", css(l.primary))) }
            r.append(("align-items", l.alignBaseline ? "baseline" : css(l.counter)))
            if l.wrap { r.append(("flex-wrap", "wrap")) }
        }

        let paints = n.fills.enumerated().filter { $1.isEnabled }
        if let text {
            if let (i, p) = paints.last { r.append(("color", cssColor(p.color, .fill(i), n, style: p.styleID))) }
            if text.fontFamily != TextStyle.systemFamily { r.append(("font-family", "\"\(text.fontFamily)\"")) }
            r.append(("font-size", cssNumber(text.fontSize, .fontSize, n)))
            r.append(("font-weight", String(text.weight)))
            if text.lineHeight > 0 { r.append(("line-height", f(text.lineHeight))) }
            if text.letterSpacing != 0 { r.append(("letter-spacing", f(text.letterSpacing) + "px")) }
            if text.align != .left { r.append(("text-align", text.align.rawValue)) }
            if text.italic { r.append(("font-style", "italic")) }
            if text.underline { r.append(("text-decoration", "underline")) }
            if text.strikethrough == true { r.append(("text-decoration", "line-through")) }
            r += [("margin", "0"), ("white-space", text.sizing.wraps ? "pre-wrap" : "pre")]
        } else if !paints.isEmpty {
            let solid = paints.count == 1 && paints[0].element.kind == .solid
            if solid, let (i, p) = paints.first { r.append(("background", cssColor(p.color, .fill(i), n, style: p.styleID))) } else {
                r.append(("background", paints.reversed().map { i, p in background(p, i, n) }.joined(separator: ", ")))
            }
        }
        if n.kind == .ellipse { r.append(("border-radius", "50%")) } else if let c = n.cornerRadii {
            r.append(("border-radius", "\(f(c.topLeft))px \(f(c.topRight))px \(f(c.bottomRight))px \(f(c.bottomLeft))px"))
        } else if n.cornerRadius > 0 { r.append(("border-radius", cssNumber(n.cornerRadius, .cornerRadius, n))) }
        var shadows = n.shadows.filter { $0.isEnabled && !n.shadowsFollowContent }.map { s in "\(s.isInner ? "inset " : "")\(f(s.x))px \(f(s.y))px \(f(s.blur))px\(s.spread.map { " \(f($0))px" } ?? "") \(s.color.css.lowercased())" }
        for (i, s) in n.strokes.enumerated() where s.isEnabled && s.width > 0 && n.kind != .text {
            let color = cssColor(s.color, .stroke(i), n, style: s.styleID)
            if let sides = n.strokeSides {
                for (side, w) in [("top", sides.top), ("right", sides.right), ("bottom", sides.bottom), ("left", sides.left)] where w > 0 { r.append(("border-\(side)", "\(f(w))px solid \(color)")) }
            } else if s.dash > 0 { r.append(("border", "\(f(s.width))px dashed \(color)")) } else {
                // A stroke takes no room in the design, so neither does this.
                shadows.append("\(s.align == .inside ? "inset " : "")0 0 0 \(cssNumber(s.width, .strokeWidth(i), n)) \(color)")
            }
        }
        // Cast by the content, so by whatever the element paints rather than by its box.
        let casts = n.shadowsFollowContent ? n.shadows.filter { $0.isEnabled && !$0.isInner } : []
        if !shadows.isEmpty { r.append((n.kind == .text ? "text-shadow" : "box-shadow", shadows.joined(separator: ", "))) }
        if n.opacity < 1 { r.append(("opacity", f(n.opacity))) }
        if n.rotation != 0 { r.append(("transform", "rotate(\(f(n.rotation))deg)")) }
        if n.blendMode != .normal { r.append(("mix-blend-mode", n.blendMode.css)) }
        let filters = casts.map { "drop-shadow(\(f($0.x))px \(f($0.y))px \(f($0.blur / 2))px \($0.color.css.lowercased()))" }
            + (n.layerBlur.map { $0.isEnabled ? ["blur(\(f($0.radius / 2))px)"] : [] } ?? [])
        if !filters.isEmpty { r.append(("filter", filters.joined(separator: " "))) }
        if let b = n.backgroundBlur, b.isEnabled { r.append(("backdrop-filter", "blur(\(f(b.radius / 2))px)")) }
        if n.kind == .frame, n.clipsContent, !n.childIDs.isEmpty { r.append(("overflow", "hidden")) }
        return r
    }

    private mutating func background(_ p: Paint, _ i: Int, _ n: Node) -> String {
        let stops = p.ringStops.map { "\($0.color.css.lowercased()) \(f($0.position * 100))%" }.joined(separator: ", ")
        switch p.kind {
        case .solid:
            let c = cssColor(p.color, .fill(i), n, style: p.styleID)
            return "linear-gradient(\(c), \(c))"
        case .linear: return "linear-gradient(\(f(p.angle + 90))deg, \(stops))"
        case .radial, .diamond: return "radial-gradient(\(stops))"
        case .angular: return "conic-gradient(\(stops))"
        case .image:
            note("Picture fills are written as url(\"…\"): export the pictures and put their paths in.")
            return "url(\"\(DesignTokens.cssName(n.name)).png\") center / \(p.imageMode == .fit ? "contain" : "cover") no-repeat"
        }
    }

    private static func escape(_ s: String) -> String {
        var out = ""
        for c in s {
            switch c {
            case "{": out += "&#123;"
            case "}": out += "&#125;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "&": out += "&amp;"
            default: out.append(c)
            }
        }
        return out
    }

    private mutating func jsx(_ id: UUID, parent: Node?, indent: Int) -> String {
        guard let n = doc.nodes[id] else { return "" }
        let space = pad(indent)
        var rules = rules(n, parent: parent)

        if let code = linked(n) {
            imports[code.symbol] = code.link.path
            let props = code.settings.map { p -> String in
                let key = DesignTokens.swiftName(p.name).trimmingCharacters(in: ["`"])
                if p.kind == .boolean { return p.value == "true" ? key : "\(key)={false}" }
                return p.kind == nil ? "\(key)=\"\(p.value)\"" : "\(key)={\(JSONValue.string(p.value).compactString)}"
            }
            let place = rules.filter { ["position", "left", "top", "flex", "align-self"].contains($0.0) }
            let use = "<\(code.symbol)\(props.isEmpty ? "" : " " + props.joined(separator: " ")) />"
            if place.isEmpty { return space + use }
            let name = write(place, for: n)
            return "\(space)<div className=\"\(name)\">\(use)</div>"
        }
        if isArtwork(n) {
            // The SVG draws the look, so only its place is left for CSS.
            let looks: Set<String> = ["background", "border-radius", "box-shadow", "transform", "opacity", "filter", "border", "overflow", "mix-blend-mode"]
            rules = rules.filter { !looks.contains($0.0) }
            let svg = SVGExporter.svg(ids: [id], document: doc).replacingOccurrences(of: #"<\?xml[^>]*\?>\s*"#, with: "", options: .regularExpression)
            let name = write(rules, for: n)
            if svg.utf8.count <= 6000 {
                return "\(space)<span className=\"\(name)\" dangerouslySetInnerHTML={{ __html: \(JSONValue.string(svg.trimmingCharacters(in: .whitespacesAndNewlines)).compactString) }} />"
            }
            note("\"\(n.name)\" is detailed artwork: export it as SVG and point the img at it.")
            return "\(space)<img className=\"\(name)\" src=\"\(name).svg\" alt=\"\(Self.escape(n.name))\" />"
        }
        let name = write(rules, for: n)
        switch n.kind {
        case .text:
            let size = n.textStyle?.fontSize ?? 16
            let tag = size >= 28 ? "h1" : size >= 20 ? "h2" : "p"
            let text = shown(n)
            // Runs of their own look become spans.
            guard let runs = n.textRuns, runs.count > 1 else { return "\(space)<\(tag) className=\"\(name)\">\(Self.escape(text))</\(tag)>" }
            let u = text as NSString
            var at = 0, parts = ""
            for r in runs where at < u.length {
                let piece = Self.escape(u.substring(with: NSRange(location: at, length: min(r.length, u.length - at))))
                at += r.length
                var style: [String] = []
                if let c = r.style.color { style.append("color: \"\(c.css.lowercased())\"") }
                if let w = r.style.weight { style.append("fontWeight: \(w)") }
                if let s = r.style.fontSize { style.append("fontSize: \(f(s))") }
                if r.style.italic == true { style.append("fontStyle: \"italic\"") }
                if r.style.underline == true { style.append("textDecoration: \"underline\"") }
                parts += style.isEmpty ? piece : "<span style={{ \(style.joined(separator: ", ")) }}>\(piece)</span>"
            }
            return "\(space)<\(tag) className=\"\(name)\">\(parts)</\(tag)>"
        case .image:
            note("Pictures point at files named after their layers: export them, or use the real sources.")
            return "\(space)<img className=\"\(name)\" src=\"\(name).png\" alt=\"\(Self.escape(n.name))\" />"
        default:
            let kids = visibleChildren(n)
            if kids.isEmpty { return "\(space)<div className=\"\(name)\" />" }
            return "\(space)<div className=\"\(name)\">\n" + kids.map { jsx($0.id, parent: n, indent: indent + 1) }.joined(separator: "\n") + "\n\(space)</div>"
        }
    }

    // MARK: Svelte 5

    private static func escapeAttr(_ s: String) -> String {
        escape(s).replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static func escapeCSSString(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "<", with: "\\3c ")
            .replacingOccurrences(of: "\r", with: "\\d ")
            .replacingOccurrences(of: "\n", with: "\\a ")
    }

    private func tsIdent(_ raw: String) -> String {
        let base = DesignTokens.swiftName(raw).trimmingCharacters(in: ["`"])
        let reserved: Set<String> = [
            "arguments", "await", "break", "case", "catch", "class", "const", "continue", "debugger", "default",
            "delete", "do", "else", "enum", "eval", "export", "extends", "false", "finally", "for", "function",
            "if", "implements", "import", "in", "instanceof", "interface", "let", "new", "null", "package",
            "private", "protected", "public", "return", "static", "super", "switch", "this", "throw", "true",
            "try", "typeof", "var", "void", "while", "with", "yield"
        ]
        return reserved.contains(base) ? "\(base)Prop" : base
    }

    private func uniqueIdent(_ raw: String, used: inout Set<String>) -> String {
        let base = tsIdent(raw)
        if used.insert(base).inserted { return base }
        var n = 2
        while !used.insert("\(base)\(n)").inserted { n += 1 }
        return "\(base)\(n)"
    }

    private func tsStringLiteral(_ s: String) -> String {
        JSONValue.string(s).compactString.replacingOccurrences(of: "</", with: "<\\/")
    }

    private func svelteChildren(of n: Node) -> [Node] {
        n.childIDs.compactMap { doc.nodes[$0] }.filter { kid in
            if kid.isVisible { return true }
            if let boundID = kid.boundProps?[PropertyBinding.visible.rawValue], propVars[boundID] != nil {
                return true
            }
            return false
        }
    }

    private func svelteChildEntries(of n: Node, parentPath: String) -> [(node: Node, path: String)] {
        var counts: [String: Int] = [:]
        return svelteChildren(of: n).map { kid in
            let safeName = kid.name.replacingOccurrences(of: "\u{1F}", with: " ")
            let index = counts[safeName, default: 0]
            counts[safeName] = index + 1
            let segment = index == 0 ? safeName : "\(safeName)#\(index)"
            let path = parentPath.isEmpty ? segment : "\(parentPath)\u{1F}\(segment)"
            return (kid, path)
        }
    }

    private static let artworkStrippedProperties: Set<String> = [
        "background", "border-radius", "box-shadow", "transform", "opacity", "filter", "border", "overflow", "mix-blend-mode"
    ]

    private static let placementProperties: Set<String> = ["position", "left", "top", "flex", "align-self"]

    private static func cssResetValue(for property: String) -> String? {
        switch property {
        case "background": return "transparent"
        case "box-shadow", "text-shadow", "transform", "filter", "backdrop-filter", "max-width", "max-height", "text-decoration": return "none"
        case "padding", "gap", "border-radius": return "0"
        case "opacity", "flex-shrink": return "1"
        case "mix-blend-mode", "letter-spacing", "line-height", "font-style": return "normal"
        case "overflow": return "visible"
        case "flex": return "0 1 auto"
        case "align-self", "width", "height", "min-width", "min-height", "left", "top": return "auto"
        case "justify-content": return "flex-start"
        case "flex-wrap": return "nowrap"
        case "position": return "static"
        case "text-align": return "left"
        case "font-family": return "inherit"
        default:
            if property.hasPrefix("border") { return "none" }
            return nil
        }
    }

    private mutating func svelteFile(_ id: UUID, node n: Node) -> String {
        var interfaceLines: [String] = []
        var destructureEntries: [String] = []
        var rootDataAttrs: [(attr: String, ident: String)] = []
        var propAttrNames: [String: String] = [:]
        var usedIdents: Set<String> = []
        var usedAttrs: Set<String> = []
        var variantSetID: UUID?
        var rootID = id
        var propOwnerID: UUID?

        if n.isVariantSet {
            let variants = Components.variants(of: id, in: doc)
            if let defaultID = variants.first, let defaultNode = doc.nodes[defaultID] {
                variantSetID = id
                isVariantSetExport = true
                rootID = defaultID
                propOwnerID = id
                rootClassOverride = n.name
                let defaults = defaultNode.variantValues ?? [:]
                for propName in Components.variantPropertyNames(of: id, in: doc) {
                    let values = Components.values(of: propName, in: id, doc: doc)
                    guard !values.isEmpty else { continue }
                    let ident = uniqueIdent(propName, used: &usedIdents)
                    var attr = "data-\(DesignTokens.cssName(propName))"
                    if !usedAttrs.insert(attr).inserted {
                        var suffix = 2
                        while !usedAttrs.insert("\(attr)-\(suffix)").inserted { suffix += 1 }
                        attr = "\(attr)-\(suffix)"
                    }
                    let union = values.map { tsStringLiteral($0) }.joined(separator: " | ")
                    let fallback = defaults[propName] ?? values[0]
                    interfaceLines.append("    \(ident)?: \(union);")
                    destructureEntries.append("\(ident) = \(tsStringLiteral(fallback))")
                    rootDataAttrs.append((attr, ident))
                    propAttrNames[propName] = attr
                }
            }
        } else if n.isMainComponent {
            propOwnerID = Components.propertyOwner(ofMain: id, in: doc)
        }

        if let ownerID = propOwnerID {
            let props = doc.nodes[ownerID]?.componentProps ?? []
            for prop in props {
                let ident = uniqueIdent(prop.name, used: &usedIdents)
                propVars[prop.id] = ident
                let defaultValue = Components.defaultValue(of: prop, owner: ownerID, doc: doc)
                switch prop.kind {
                case .boolean:
                    let fallback = defaultValue == "true" ? "true" : "false"
                    interfaceLines.append("    \(ident)?: boolean;")
                    destructureEntries.append("\(ident) = \(fallback)")
                case .text:
                    interfaceLines.append("    \(ident)?: string;")
                    destructureEntries.append("\(ident) = \(tsStringLiteral(defaultValue))")
                case .instanceSwap:
                    typeImports.insert("Snippet")
                    interfaceLines.append("    \(ident)?: Snippet;")
                    destructureEntries.append(ident)
                }
            }
        }

        var pathToClass: [String: String] = [:]
        var rootClass: String?
        let body = svelteNode(rootID, parent: nil, indent: 0, path: "", rootAttrs: rootDataAttrs, rootClass: &rootClass, pathToClass: &pathToClass)

        if let setID = variantSetID, let baseClass = rootClass {
            svelteAppendVariantCSS(setID: setID, defaultID: rootID, baseClass: baseClass, propAttrNames: propAttrNames, pathToClass: pathToClass)
        }

        var scriptLines: [String] = []
        if !typeImports.isEmpty {
            let types = typeImports.sorted().joined(separator: ", ")
            scriptLines.append("  import type { \(types) } from \"svelte\";")
        }
        for (symbol, path) in imports.sorted(by: { $0.key < $1.key }) {
            scriptLines.append("  import \(symbol) from \(tsStringLiteral(path));")
        }
        if !interfaceLines.isEmpty {
            if !scriptLines.isEmpty { scriptLines.append("") }
            scriptLines.append("  interface Props {")
            scriptLines += interfaceLines
            scriptLines.append("  }")
            scriptLines.append("")
            scriptLines.append("  let { \(destructureEntries.joined(separator: ", ")) }: Props = $props();")
        }

        var sections: [String] = []
        if !scriptLines.isEmpty {
            sections.append("<script lang=\"ts\">\n\(scriptLines.joined(separator: "\n"))\n</script>")
        }
        sections.append(body)
        if !css.isEmpty {
            sections.append("<style>\n\(css.joined(separator: "\n"))\n</style>")
        }
        return sections.joined(separator: "\n\n") + "\n"
    }

    private mutating func svelteNode(
        _ id: UUID,
        parent: Node?,
        indent: Int,
        path: String,
        rootAttrs: [(attr: String, ident: String)],
        rootClass: inout String?,
        pathToClass: inout [String: String]
    ) -> String {
        guard let n = doc.nodes[id] else { return "" }
        let space = pad(indent)
        let extraAttrs = rootAttrs.map { " \($0.attr)={\($0.ident)}" }.joined()
        let boundVisible = n.boundProps?[PropertyBinding.visible.rawValue].flatMap { propVars[$0] }
        let boundText = n.boundProps?[PropertyBinding.text.rawValue].flatMap { propVars[$0] }
        let boundSwap = n.boundProps?[PropertyBinding.component.rawValue].flatMap { propVars[$0] }
        let innerIndent = boundVisible == nil ? indent : indent + 1
        let innerSpace = pad(innerIndent)

        func wrapVisible(_ markup: String) -> String {
            guard let cond = boundVisible else { return markup }
            return "\(space){#if \(cond)}\n\(markup)\n\(space){/if}"
        }

        var nodeRules = rules(n, parent: parent)

        if let swapVar = boundSwap {
            let place = nodeRules.filter { Self.placementProperties.contains($0.0) }
            if place.isEmpty && extraAttrs.isEmpty {
                return wrapVisible("\(innerSpace){@render \(swapVar)?.()}")
            }
            let name = write(place, for: n, path: path)
            if parent == nil { rootClass = name }
            pathToClass[path] = name
            return wrapVisible("\(innerSpace)<div class=\"\(name)\"\(extraAttrs)>{@render \(swapVar)?.()}</div>")
        }

        if let code = linked(n) {
            imports[code.symbol] = code.link.path
            let props = code.settings.map { p -> String in
                let key = tsIdent(p.name)
                if p.kind == .boolean { return p.value == "true" ? key : "\(key)={false}" }
                return p.kind == nil ? "\(key)=\"\(Self.escapeAttr(p.value))\"" : "\(key)={\(tsStringLiteral(p.value))}"
            }
            let place = nodeRules.filter { Self.placementProperties.contains($0.0) }
            let use = "<\(code.symbol)\(props.isEmpty ? "" : " " + props.joined(separator: " ")) />"
            if place.isEmpty && extraAttrs.isEmpty { return wrapVisible(innerSpace + use) }
            let name = write(place, for: n, path: path)
            if parent == nil { rootClass = name }
            pathToClass[path] = name
            return wrapVisible("\(innerSpace)<div class=\"\(name)\"\(extraAttrs)>\(use)</div>")
        }

        if isArtwork(n) {
            nodeRules = nodeRules.filter { !Self.artworkStrippedProperties.contains($0.0) }
            if parent == nil { nodeRules.insert(("display", "inline-block"), at: 0) }
            let svg = SVGExporter.svg(ids: [id], document: doc).replacingOccurrences(of: #"<\?xml[^>]*\?>\s*"#, with: "", options: .regularExpression)
            var classNode = n
            if parent == nil, let override = rootClassOverride { classNode.name = override }
            let name = write(nodeRules, for: classNode, path: path)
            if parent == nil { rootClass = name }
            pathToClass[path] = name
            if svg.utf8.count <= 6000 {
                return wrapVisible("\(innerSpace)<span class=\"\(name)\"\(extraAttrs) aria-hidden=\"true\">{@html \(tsStringLiteral(svg.trimmingCharacters(in: .whitespacesAndNewlines)))}</span>")
            }
            note("\"\(n.name)\" is detailed artwork: export it as SVG and point the img at it.")
            return wrapVisible("\(innerSpace)<img class=\"\(name)\"\(extraAttrs) src=\"\(name).svg\" alt=\"\(Self.escapeAttr(n.name))\" />")
        }

        var classNode = n
        if parent == nil, let override = rootClassOverride { classNode.name = override }
        let name = write(nodeRules, for: classNode, path: path)
        if parent == nil { rootClass = name }
        pathToClass[path] = name

        switch n.kind {
        case .text:
            let size = n.textStyle?.fontSize ?? 16
            let tag = size >= 28 ? "h1" : size >= 20 ? "h2" : "p"
            if let textVar = boundText {
                return wrapVisible("\(innerSpace)<\(tag) class=\"\(name)\"\(extraAttrs)>{\(textVar)}</\(tag)>")
            }
            let text = shown(n)
            guard let runs = n.textRuns, runs.count > 1 else {
                return wrapVisible("\(innerSpace)<\(tag) class=\"\(name)\"\(extraAttrs)>\(Self.escape(text))</\(tag)>")
            }
            let u = text as NSString
            var at = 0, parts = ""
            for r in runs where at < u.length {
                let piece = Self.escape(u.substring(with: NSRange(location: at, length: min(r.length, u.length - at))))
                at += r.length
                var style: [String] = []
                if let c = r.style.color { style.append("color: \(c.css.lowercased())") }
                if let w = r.style.weight { style.append("font-weight: \(w)") }
                if let s = r.style.fontSize { style.append("font-size: \(f(s))px") }
                if r.style.italic == true { style.append("font-style: italic") }
                if r.style.underline == true { style.append("text-decoration: underline") }
                parts += style.isEmpty ? piece : "<span style=\"\(style.joined(separator: "; "))\">\(piece)</span>"
            }
            return wrapVisible("\(innerSpace)<\(tag) class=\"\(name)\"\(extraAttrs)>\(parts)</\(tag)>")
        case .image:
            note("Pictures point at files named after their layers: export them, or use the real sources.")
            return wrapVisible("\(innerSpace)<img class=\"\(name)\"\(extraAttrs) src=\"\(name).png\" alt=\"\(Self.escapeAttr(n.name))\" />")
        default:
            let entries = svelteChildEntries(of: n, parentPath: path)
            if entries.isEmpty { return wrapVisible("\(innerSpace)<div class=\"\(name)\"\(extraAttrs)></div>") }
            var noRoot: String?
            let childMarkup = entries.map { entry in
                svelteNode(entry.node.id, parent: n, indent: innerIndent + 1, path: entry.path, rootAttrs: [], rootClass: &noRoot, pathToClass: &pathToClass)
            }.joined(separator: "\n")
            return wrapVisible("\(innerSpace)<div class=\"\(name)\"\(extraAttrs)>\n\(childMarkup)\n\(innerSpace)</div>")
        }
    }

    private mutating func collectRulesByPath(_ id: UUID, parent: Node?, path: String, into map: inout [String: [(String, String)]]) {
        guard let n = doc.nodes[id] else { return }
        var nodeRules = rules(n, parent: parent)
        let boundSwap = n.boundProps?[PropertyBinding.component.rawValue].flatMap { propVars[$0] }
        if boundSwap != nil || linked(n) != nil {
            map[path] = nodeRules.filter { Self.placementProperties.contains($0.0) }
            return
        }
        if isArtwork(n) {
            nodeRules = nodeRules.filter { !Self.artworkStrippedProperties.contains($0.0) }
            if parent == nil { nodeRules.insert(("display", "inline-block"), at: 0) }
            map[path] = nodeRules
            return
        }
        map[path] = nodeRules
        if n.kind == .text || n.kind == .image { return }
        for entry in svelteChildEntries(of: n, parentPath: path) {
            collectRulesByPath(entry.node.id, parent: n, path: entry.path, into: &map)
        }
    }

    private mutating func svelteAppendVariantCSS(
        setID: UUID,
        defaultID: UUID,
        baseClass: String,
        propAttrNames: [String: String],
        pathToClass: [String: String]
    ) {
        let variants = Components.variants(of: setID, in: doc)
        guard variants.count > 1, let defaultNode = doc.nodes[defaultID] else { return }
        let propOrder = Components.variantPropertyNames(of: setID, in: doc)
        let defaultValues = defaultNode.variantValues ?? [:]

        var scratch = CodeGenerator(doc: doc)
        scratch.propVars = propVars
        var baseMap: [String: [(String, String)]] = [:]
        scratch.collectRulesByPath(defaultID, parent: nil, path: "", into: &baseMap)

        var emittedBlocks = Set<String>()
        for variantID in variants.dropFirst() {
            guard let variantNode = doc.nodes[variantID] else { continue }
            let vals = variantNode.variantValues ?? [:]
            // On multi-axis sets, scope by every axis so overrides never bleed across axes.
            let axes: [(String, String)] = propOrder.count > 1
                ? propOrder.compactMap { prop in vals[prop].map { (prop, $0) } }
                : propOrder.compactMap { prop in
                    guard let v = vals[prop], v != defaultValues[prop] else { return nil }
                    return (prop, v)
                }
            guard !axes.isEmpty else { continue }
            let attrSelector = axes.map { prop, value in
                let attr = propAttrNames[prop] ?? "data-\(DesignTokens.cssName(prop))"
                return "[\(attr)=\"\(Self.escapeCSSString(value))\"]"
            }.joined()

            var variantMap: [String: [(String, String)]] = [:]
            scratch.collectRulesByPath(variantID, parent: nil, path: "", into: &variantMap)

            for (path, vRules) in variantMap.sorted(by: { $0.key < $1.key }) {
                guard let bRules = baseMap[path], let targetClass = pathToClass[path] else { continue }
                let baseDict = Dictionary(bRules, uniquingKeysWith: { _, last in last })
                let variantDict = Dictionary(vRules, uniquingKeysWith: { _, last in last })
                var changed = vRules.filter { baseDict[$0.0] != $0.1 }
                for (prop, _) in bRules where variantDict[prop] == nil {
                    if let reset = Self.cssResetValue(for: prop) {
                        changed.append((prop, reset))
                    }
                }
                guard !changed.isEmpty else { continue }
                let selector = path.isEmpty ? ".\(baseClass)\(attrSelector)" : ".\(baseClass)\(attrSelector) .\(targetClass)"
                let body = changed.map { "  \($0.0): \($0.1);\n" }.joined()
                let block = "\(selector) {\n\(body)}"
                if emittedBlocks.insert(block).inserted {
                    css.append(block)
                }
            }
            for path in baseMap.keys.sorted() where variantMap[path] == nil {
                guard !path.isEmpty, let targetClass = pathToClass[path] else { continue }
                let block = ".\(baseClass)\(attrSelector) .\(targetClass) {\n  display: none;\n}"
                if emittedBlocks.insert(block).inserted {
                    css.append(block)
                }
            }
        }
        for n in scratch.notes { note(n) }
    }

    // MARK: SwiftUI

    private func swiftColor(_ c: RGBA, _ slot: VariableSlot, _ n: Node, style: UUID?) -> String {
        if let name = token(slot, n, style: style) { return "Color.\(DesignTokens.swiftName(name))" }
        if c == .white { return "Color.white" }
        if c == .black { return "Color.black" }
        return "Color(.sRGB, red: \(DesignTokens.number(c.r)), green: \(DesignTokens.number(c.g)), blue: \(DesignTokens.number(c.b))\(c.a < 0.999 ? ", opacity: \(DesignTokens.number(c.a))" : ""))"
    }

    private func swiftNumber(_ v: Double, _ slot: VariableSlot, _ n: Node) -> String {
        n.variable(for: slot).flatMap { doc.variables.variable($0) }.map { "Metrics.\(DesignTokens.swiftName($0.name))" } ?? f(v)
    }

    private func swiftShape(_ n: Node) -> String {
        if n.kind == .ellipse { return abs(n.width - n.height) < 0.5 ? "Circle()" : "Ellipse()" }
        if let c = n.cornerRadii { return "UnevenRoundedRectangle(topLeadingRadius: \(f(c.topLeft)), bottomLeadingRadius: \(f(c.bottomLeft)), bottomTrailingRadius: \(f(c.bottomRight)), topTrailingRadius: \(f(c.topRight)))" }
        return n.cornerRadius > 0 ? "RoundedRectangle(cornerRadius: \(swiftNumber(n.cornerRadius, .cornerRadius, n)))" : "Rectangle()"
    }

    private mutating func swiftFill(_ p: Paint, _ i: Int, _ n: Node) -> String {
        let stops = "stops: [" + p.ringStops.map { ".init(color: \(swiftColor($0.color, .opacity, Node(kind: .rectangle, name: "", rect: .zero), style: nil)), location: \(DesignTokens.number($0.position)))" }.joined(separator: ", ") + "]"
        switch p.kind {
        case .solid: return swiftColor(p.color, .fill(i), n, style: p.styleID)
        case .linear:
            let a = p.angle * .pi / 180
            func point(_ s: Double) -> String { "UnitPoint(x: \(DesignTokens.number(0.5 + s * cos(a) / 2)), y: \(DesignTokens.number(0.5 + s * sin(a) / 2)))" }
            return "LinearGradient(\(stops), startPoint: \(point(-1)), endPoint: \(point(1)))"
        case .radial, .diamond: return "RadialGradient(\(stops), center: .center, startRadius: 0, endRadius: \(f(max(n.width, n.height) / 2)))"
        case .angular: return "AngularGradient(\(stops), center: .center)"
        case .image:
            note("Picture fills are written as Color.gray: put your pictures there.")
            return "Color.gray"
        }
    }

    private mutating func swift(_ id: UUID, parent: Node?, indent: Int) -> String {
        guard let n = doc.nodes[id] else { return "" }
        let space = String(repeating: "    ", count: indent), step = space + "    "
        var out: String, mods: [String] = []
        let sizing = n.layoutSizing ?? LayoutSizing()
        let inFlow = parent?.autoLayout != nil && !sizing.absolute
        var isDrawn = false, isPlain = false

        if let code = linked(n) {
            imports[code.symbol] = code.link.path
            let args = code.settings.map { p -> String in
                let key = DesignTokens.swiftName(p.name)
                return p.kind == .boolean ? "\(key): \(p.value)" : p.kind == nil ? "\(key): .\(DesignTokens.swiftName(p.value))" : "\(key): \(JSONValue.string(p.value).compactString)"
            }
            out = "\(space)\(code.symbol)(\(args.joined(separator: ", ")))"
            isPlain = true
        } else if isArtwork(n) {
            note("Artwork is written as Image(\"name\"): export it as SVG or PDF into the asset catalog.")
            out = "\(space)Image(\"\(n.name)\")"
            mods.append(".frame(width: \(f(n.width)), height: \(f(n.height)))")
            isPlain = true
        } else if n.kind == .text {
            let s = n.textStyle ?? TextStyle()
            out = "\(space)Text(\(JSONValue.string(shown(n)).compactString))"
            if let t = doc.styles.text(n.textStyleID) { mods.append(".font(.\(DesignTokens.swiftName(t.name)))") } else {
                mods.append(".font(\(DesignTokens.swiftFont(family: s.fontFamily, size: swiftNumber(s.fontSize, .fontSize, n), weight: s.weight).replacingOccurrences(of: "Font.", with: ".")))")
            }
            if s.italic { mods.append(".italic()") }
            if s.underline { mods.append(".underline()") }
            if s.strikethrough == true { mods.append(".strikethrough()") }
            if s.letterSpacing != 0 { mods.append(".tracking(\(f(s.letterSpacing)))") }
            if s.lineHeight > 0, s.sizing.wraps { mods.append(".lineSpacing(\(f(max(0, (s.lineHeight - 1.2) * s.fontSize))))") }
            if let (i, p) = n.fills.enumerated().last(where: { $1.isEnabled }) { mods.append(".foregroundStyle(\(swiftFill(p, i, n)))") }
            if s.align != .left { mods.append(".multilineTextAlignment(\(s.align == .center ? ".center" : ".trailing"))") }
            if let m = s.maxLines { mods.append(".lineLimit(\(m))") }
        } else if n.kind == .image {
            note("Pictures are written as Image(\"name\"): put them in the asset catalog.")
            out = "\(space)Image(\"\(n.name)\")"
            mods += [".resizable()", ".scaledToFill()"]
        } else if visibleChildren(n).isEmpty {
            out = space + swiftShape(n)
            if let (i, p) = n.fills.enumerated().last(where: { $1.isEnabled }) { mods.append(".fill(\(swiftFill(p, i, n)))") } else { mods.append(".fill(.clear)") }
            isDrawn = true
        } else {
            let kids = visibleChildren(n)
            var open = "ZStack(alignment: .topLeading)"
            if let l = n.autoLayout {
                let row = l.direction == .horizontal
                let align = row ? (l.alignBaseline ? ".firstTextBaseline" : [LayoutAlign.start: ".top", .center: ".center", .end: ".bottom"][l.counter]!)
                    : [LayoutAlign.start: ".leading", .center: ".center", .end: ".trailing"][l.counter]!
                open = "\(row ? "HStack" : "VStack")(alignment: \(align), spacing: \(l.spaceBetween ? "0" : swiftNumber(l.gap, .gap, n)))"
                if l.wrap { note("\"\(n.name)\" wraps, which HStack can't: use a grid or a Layout of your own.") }
            }
            let parts = kids.map { swift($0.id, parent: n, indent: indent + 1) }
            out = "\(space)\(open) {\n" + parts.joined(separator: n.autoLayout?.spaceBetween == true ? "\n\(step)Spacer(minLength: 0)\n" : "\n") + "\n\(space)}"
            if let l = n.autoLayout {
                let sides = [(".top", l.paddingTop, VariableSlot.paddingTop), (".trailing", l.paddingRight, .paddingRight), (".bottom", l.paddingBottom, .paddingBottom), (".leading", l.paddingLeft, .paddingLeft)]
                    .map { ($0.0, swiftNumber($0.1, $0.2, n)) }
                if Set(sides.map(\.1)).count == 1 { if sides[0].1 != "0" { mods.append(".padding(\(sides[0].1))") } }
                else if sides[0].1 == sides[2].1, sides[1].1 == sides[3].1 {
                    if sides[0].1 != "0" { mods.append(".padding(.vertical, \(sides[0].1))") }
                    if sides[1].1 != "0" { mods.append(".padding(.horizontal, \(sides[1].1))") }
                } else { mods += sides.filter { $0.1 != "0" }.map { ".padding(\($0.0), \($0.1))" } }
            }
        }

        if !isPlain {
            // Size.
            let text = n.kind == .text ? n.textStyle ?? TextStyle() : nil
            let fillW = sizing.horizontal == .fill && inFlow, fillH = sizing.vertical == .fill && inFlow
            let fixedW = sizing.horizontal == .fixed && text?.sizing != .autoWidth, fixedH = sizing.vertical == .fixed && (text.map { $0.sizing == .fixedSize } ?? true)
            let alignment = frameAlignment(n)
            if fixedW || fixedH { mods.append(".frame(" + [fixedW ? "width: \(f(n.width))" : nil, fixedH ? "height: \(f(n.height))" : nil, alignment].compactMap { $0 }.joined(separator: ", ") + ")") }
            if fillW || fillH { mods.append(".frame(" + [fillW ? "maxWidth: .infinity" : nil, fillH ? "maxHeight: .infinity" : nil, alignment].compactMap { $0 }.joined(separator: ", ") + ")") }
            // Look.
            if !isDrawn, n.kind != .text {
                if let (i, p) = n.fills.enumerated().last(where: { $1.isEnabled }), n.kind != .image { mods.append(".background(\(swiftFill(p, i, n)), in: \(swiftShape(n)))") }
                if n.cornerRadius > 0 || n.kind == .image || (n.clipsContent && n.autoLayout == nil && n.kind == .frame) { mods.append(".clipShape(\(swiftShape(n)))") }
            }
            if n.kind != .text { for (i, s) in n.strokes.enumerated() where s.isEnabled && s.width > 0 {
                mods.append(".overlay { \(swiftShape(n)).stroke\(s.align == .inside ? "Border" : "")(\(swiftColor(s.color, .stroke(i), n, style: s.styleID)), lineWidth: \(swiftNumber(s.width, .strokeWidth(i), n))) }")
            } }
            for s in n.shadows where s.isEnabled && !s.isInner {
                mods.append(".shadow(color: \(swiftColor(s.color, .opacity, Node(kind: .rectangle, name: "", rect: .zero), style: nil)), radius: \(f(s.blur / 2)), x: \(f(s.x)), y: \(f(s.y)))")
            }
        }
        if let b = n.layerBlur, b.isEnabled { mods.append(".blur(radius: \(f(b.radius / 2)))") }
        if n.opacity < 1 { mods.append(".opacity(\(f(n.opacity)))") }
        if n.rotation != 0, !isPlain { mods.append(".rotationEffect(.degrees(\(f(n.rotation))))") }
        if let parent, !inFlow { mods.append(".offset(x: \(f(n.x - parent.x)), y: \(f(n.y - parent.y)))") }
        let lead = out.hasSuffix("}") ? space : step
        return out + mods.map { "\n\(lead)\($0)" }.joined()
    }

    /// Where a container's content sits when the container is larger.
    private func frameAlignment(_ n: Node) -> String? {
        if n.kind == .text {
            return switch n.textStyle?.align ?? .left { case .left: "alignment: .leading"; case .center: nil; case .right: "alignment: .trailing" }
        }
        guard n.kind == .frame, !n.childIDs.isEmpty else { return nil }
        guard let l = n.autoLayout else { return "alignment: .topLeading" }
        let row = l.direction == .horizontal
        let x = row ? l.primary : l.counter, y = row ? l.counter : l.primary
        let names: [[String]] = [["topLeading", "top", "topTrailing"], ["leading", "center", "trailing"], ["bottomLeading", "bottom", "bottomTrailing"]]
        func i(_ a: LayoutAlign) -> Int { switch a { case .start: 0; case .center: 1; case .end: 2 } }
        let name = names[i(y)][i(x)]
        return name == "center" ? nil : "alignment: .\(name)"
    }
}
