import AppKit
import Foundation

/// Tools for what a design is made of beyond its layers: variables, the brief, shared libraries,
/// and the code it is (or will be) built in.
extension AgentHandlers {
    // MARK: Variables

    func variables(_ args: AgentArguments) throws -> [JSONValue] {
        let lib = doc.variables, r = refs()
        func collection(_ s: String) throws -> VariableCollection {
            guard let c = lib.collections.first(where: { $0.name.caseInsensitiveCompare(s) == .orderedSame || $0.id == r.resolve(s) }) else {
                throw AgentError("No collection \"\(s)\". Collections: \(lib.collections.map(\.name).joined(separator: ", ")).")
            }
            return c
        }
        func variable(_ s: String) throws -> DesignVariable {
            guard let v = lib.named(s) ?? lib.variable(r.resolve(s)) else { throw AgentError("No variable \"\(s)\".") }
            return v
        }
        switch try args.string("action") {
        case "list":
            guard !lib.isEmpty else { return [.text("This document has no variables yet. variables {action:\"set\"} makes them; from_styles turns its colour styles into variables.")] }
            var uses: [UUID: Int] = [:]
            for n in doc.nodes.values { for v in Set((n.variableBindings ?? [:]).values) { uses[v, default: 0] += 1 } }
            return [.json(.array(lib.collections.map { c in
                ["collection": .string(c.name), "modes": .array(c.modes.map { .string($0.name) }),
                 "variables": .array(lib.variables.filter { $0.collectionID == c.id }.map { v in
                    JSONValue.compact([
                        "name": .string(v.name), "kind": .string(v.kind.rawValue), "note": .optional(v.note), "layers": .number(Double(uses[v.id] ?? 0)),
                        "values": .object(Dictionary(c.modes.compactMap { m in v.entry(in: m.id, of: c).map { (m.name, Self.json($0, in: lib)) } }, uniquingKeysWith: { a, _ in a })),
                    ])
                 })]
            }))]
        case "set":
            let list = try args.array("variables")
            var made = 0, changed = 0
            try transact("Agent: Set Variables") { d, _ in
                for (i, item) in list.enumerated() {
                    guard let o = item.objectValue, let name = o["name"]?.stringValue, !name.isEmpty else { throw AgentError("variables[\(i)] needs a name.") }
                    let given = o["collection"]?.stringValue ?? args.optionalString("collection")
                    let known = d.variables.variables.firstIndex { v in v.name.caseInsensitiveCompare(name) == .orderedSame && (given == nil || d.variables.collection(v.collectionID)?.name.caseInsensitiveCompare(given!) == .orderedSame) }
                    let raw = o["values"]?.objectValue ?? o["value"].map { ["": $0] } ?? [:]
                    var ci: Int
                    if let known, let at = d.variables.collections.firstIndex(where: { $0.id == d.variables.variables[known].collectionID }) { ci = at }
                    else if let at = d.variables.collections.firstIndex(where: { given == nil || $0.name.caseInsensitiveCompare(given!) == .orderedSame }) { ci = at }
                    else {
                        // Its modes are the ones the values name.
                        let modes = args.strings("modes") ?? raw.keys.filter { !$0.isEmpty }.sorted { !DesignTokens.isDark($0) && DesignTokens.isDark($1) }
                        d.variables.collections.append(VariableCollection(name: given ?? "Theme", modes: (modes.isEmpty ? ["Default"] : modes).map { VariableMode(name: $0) }))
                        ci = d.variables.collections.count - 1
                    }
                    let c = d.variables.collections[ci]
                    var values: [String: VariableValue] = [:]
                    for (mode, value) in raw {
                        guard let v = try Self.value(value, in: d.variables) else { throw AgentError("\"\(name)\": \(value.compactString) is neither a colour nor a number.") }
                        if mode.isEmpty {
                            // One value for all modes, or for the default of a variable that has others.
                            for m in known == nil ? c.modes : Array(c.modes.prefix(1)) { values[m.id.uuidString] = v }
                        } else {
                            guard let m = c.modes.first(where: { $0.name.caseInsensitiveCompare(mode) == .orderedSame }) else {
                                throw AgentError("\"\(c.name)\" has no mode \"\(mode)\". Modes: \(c.modes.map(\.name).joined(separator: ", ")). Add one with set_modes.")
                            }
                            values[m.id.uuidString] = v
                        }
                    }
                    if let known {
                        let kind = d.variables.variables[known].kind
                        guard values.values.allSatisfy({ d.variables.kind(of: $0) == kind }) else { throw AgentError("\"\(name)\" is a \(kind.rawValue).") }
                        for target in values.values.compactMap(\.alias) where !d.variables.canAlias(d.variables.variables[known].id, to: target) {
                            throw AgentError("\"\(name)\" can't follow \"\(d.variables.variable(target)?.name ?? "")\", which follows it.")
                        }
                        d.variables.variables[known].values.merge(values) { _, new in new }
                        if let rename = o["rename"]?.stringValue, !rename.isEmpty { d.variables.variables[known].name = rename }
                        if let note = o["note"] { d.variables.variables[known].note = note.stringValue }
                        changed += 1
                    } else {
                        guard let kind = values.values.first.flatMap({ d.variables.kind(of: $0) }), values.values.allSatisfy({ d.variables.kind(of: $0) == kind }) else { throw AgentError("\"\(name)\" needs a value (or values by mode), all colours or all numbers.") }
                        // The first mode is what the others fall back on.
                        if let first = c.modes.first, values[first.id.uuidString] == nil { values[first.id.uuidString] = values.values.first }
                        d.variables.variables.append(DesignVariable(name: name, collectionID: c.id, kind: kind, values: values, note: o["note"]?.stringValue))
                        made += 1
                    }
                }
            }
            return [.text("Made \(made) and changed \(changed) variable\(made + changed == 1 ? "" : "s"). Layers use them as \"$Name\", e.g. fill:\"$\(list[0]["name"]?.stringValue ?? "Name")\".")]
        case "set_modes":
            let name = try args.string("collection"), modes = args.strings("modes") ?? []
            guard !modes.isEmpty, Set(modes.map { $0.lowercased() }).count == modes.count else { throw AgentError("Give \"modes\": the mode names, the default first, each once.") }
            try transact("Agent: Set Modes") { d, _ in
                guard let i = d.variables.collections.firstIndex(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) else {
                    d.variables.collections.append(VariableCollection(name: name, modes: modes.map { VariableMode(name: $0) }))
                    return
                }
                let old = d.variables.collections[i]
                let new = modes.map { m in old.modes.first { $0.name.caseInsensitiveCompare(m) == .orderedSame } ?? VariableMode(name: m) }
                let ids = Set(new.map(\.id.uuidString)), first = new[0].id.uuidString
                d.variables.collections[i].modes = new
                for j in d.variables.variables.indices where d.variables.variables[j].collectionID == old.id {
                    let fallback = old.modes.first.flatMap { d.variables.variables[j].values[$0.id.uuidString] }
                    if d.variables.variables[j].values[first] == nil { d.variables.variables[j].values[first] = fallback }
                    d.variables.variables[j].values = d.variables.variables[j].values.filter { ids.contains($0.key) }
                }
            }
            return [.text("\"\(name)\" has the modes \(modes.joined(separator: ", ")). A mode without a value of its own uses the first mode's.")]
        case "set_page_mode":
            guard let pi = try page(args.optionalString("page"), refs: r) ?? Optional(editor.pageIndex), let chosen = args["modes"] else { throw AgentError("Give \"modes\", e.g. {\"Theme\": \"Dark\"}.") }
            try transact("Agent: Change Mode") { d, _ in d.pages[pi].variableModes = try AgentNodeCodec.modes(chosen, over: d.pages[pi].variableModes, in: d) }
            return [.text("Changed the mode of page \"\(doc.pages[pi].name)\".")]
        case "delete":
            let gone = try (args.strings("names") ?? []).map { try variable($0).id }
            let whole = try args.optionalString("collection").map { try collection($0).id }
            guard !gone.isEmpty || whole != nil else { throw AgentError("Give \"names\" of variables, or a \"collection\".") }
            try transact("Agent: Delete Variables") { d, _ in
                d.variables.variables.removeAll { gone.contains($0.id) || (gone.isEmpty && $0.collectionID == whole) }
                if gone.isEmpty { d.variables.collections.removeAll { $0.id == whole } }
            }
            return [.text("Deleted. Layers that followed them keep the values they had.")]
        case "from_styles":
            let count = try editor.convertColorStylesToVariables(collection: args.optionalString("collection").map { try collection($0).id })
            return [.text(count == 0 ? "This document has no colour styles of its own." : "Turned \(count) colour styles into variables, with the same names; the layers follow the variables now. Each has the same value in every mode until you set the others.")]
        case "export":
            guard let format = DesignTokens.Format(rawValue: args.optionalString("format") ?? "css") else { throw AgentError("format must be css, swift or json.") }
            return [.text(DesignTokens.export(doc, as: format))]
        case "import":
            let read = DesignTokens.readCSS(try args.string("css"))
            guard !read.tokens.isEmpty else { throw AgentError("Found no custom properties (--name: value) with a colour or number in that CSS.") }
            let name = args.optionalString("collection") ?? "Theme"
            try transact("Agent: Import Variables") { d, _ in
                let modes = read.modes.isEmpty ? ["Default"] : read.modes
                if !d.variables.collections.contains(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) { d.variables.collections.append(VariableCollection(name: name, modes: modes.map { VariableMode(name: $0) })) }
                let ci = d.variables.collections.firstIndex { $0.name.caseInsensitiveCompare(name) == .orderedSame }!
                for m in modes where !d.variables.collections[ci].modes.contains(where: { $0.name.caseInsensitiveCompare(m) == .orderedSame }) { d.variables.collections[ci].modes.append(VariableMode(name: m)) }
                let c = d.variables.collections[ci]
                for t in read.tokens {
                    var values: [String: VariableValue] = [:]
                    for (mode, v) in t.values { if let m = c.modes.first(where: { $0.name.caseInsensitiveCompare(mode) == .orderedSame }) ?? (mode.isEmpty ? c.modes.first : nil) { values[m.id.uuidString] = v } }
                    guard let kind = values.values.first?.kind else { continue }
                    if let i = d.variables.variables.firstIndex(where: { $0.collectionID == c.id && DesignTokens.cssName($0.name) == DesignTokens.cssName(t.name) && $0.kind == kind }) {
                        d.variables.variables[i].values.merge(values) { _, new in new }
                    } else {
                        if let first = c.modes.first, values[first.id.uuidString] == nil { values[first.id.uuidString] = values.values.first }
                        d.variables.variables.append(DesignVariable(name: t.name, collectionID: c.id, kind: kind, values: values))
                    }
                }
            }
            return [.text("Read \(read.tokens.count) variables into \"\(name)\"\(read.modes.count > 1 ? " with the modes \(read.modes.joined(separator: ", "))" : "").\(read.skipped.isEmpty ? "" : " Not a colour or number, so skipped: \(read.skipped.prefix(20).joined(separator: ", ")).")")]
        default: throw AgentError("action must be list, set, set_modes, set_page_mode, delete, from_styles, export or import.")
        }
    }

    private static func json(_ v: VariableValue, in lib: VariableLibrary) -> JSONValue {
        switch v {
        case .color(let c): .string(c.css)
        case .number(let n): .rounded(n)
        case .alias(let id): .string("$" + (lib.variable(id)?.name ?? ""))
        }
    }

    private static func value(_ v: JSONValue, in lib: VariableLibrary) throws -> VariableValue? {
        if let d = v.doubleValue { return .number(d) }
        if let s = v.stringValue, s.hasPrefix("$") {
            guard let target = lib.named(String(s.dropFirst())) else { throw AgentError("No variable \"\(s.dropFirst())\" to follow. Make it first.") }
            return .alias(target.id)
        }
        return v.stringValue.flatMap { DesignTokens.parse($0) }
    }

    // MARK: Brief

    func setBrief(_ args: AgentArguments) throws -> [JSONValue] {
        guard let text = args.raw["text"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) else { throw AgentError("Missing \"text\".") }
        guard text.count <= 8000 else { throw AgentError("Keep the brief under 8000 characters: it is read at the start of every job.") }
        try transact("Agent: Edit Brief") { d, _ in d.brief = text.isEmpty ? nil : text }
        return [.text(text.isEmpty ? "Removed the brief." : "Saved the brief in the document. The user sees it when nothing is selected, and every agent gets it with get_document.")]
    }

    // MARK: Libraries

    func libraries(_ args: AgentArguments) throws -> [JSONValue] {
        let catalog = editor.libraryCatalog
        catalog.refreshNow()
        let own = doc.documentID
        func library() throws -> LibraryInfo {
            let s = try args.string("library")
            guard let l = catalog.libraries.first(where: { $0.manifest.id.uuidString.hasPrefix(s.uppercased()) || $0.manifest.name.caseInsensitiveCompare(s) == .orderedSame }) else { throw AgentError("No library \"\(s)\".") }
            return l
        }
        func isOn(_ id: UUID) -> Bool { doc.libraryUse.enabled.contains { $0.id == id } }
        switch try args.string("action") {
        case "list":
            let list = catalog.libraries.filter { $0.manifest.id != own }
            guard !list.isEmpty else { return [.text("No shared libraries on this Mac. The user publishes one from a document with File › Publish Library….")] }
            return [.json(.array(list.map { l in
                let m = l.manifest
                return ["id": .string(Self.short(m.id)), "name": .string(m.name), "isEnabled": .bool(isOn(m.id)), "components": .number(Double(m.listedComponents.count)),
                        "styles": .number(Double(m.styles.colors.count + m.styles.texts.count + m.styles.effects.count))]
            }))]
        case "search":
            let words = (args.optionalString("query") ?? "").lowercased().split(separator: " ")
            var hits: [JSONValue] = []
            for l in catalog.libraries where l.manifest.id != own {
                let snapshot = catalog.snapshot(for: l.manifest.id)
                for c in l.manifest.listedComponents {
                    let note = snapshot?.nodes(of: c.id)?.first?.usageNote
                    let text = (c.name + " " + (note ?? "")).lowercased()
                    guard words.allSatisfy({ text.contains($0) }), hits.count < 80 else { continue }
                    hits.append(JSONValue.compact(["component": .string(c.id.uuidString), "name": .string(c.name), "library": .string(l.manifest.name),
                                                   "isEnabled": .bool(isOn(l.manifest.id)), "variants": c.isSet ? .array(c.variants.map { .string($0.name) }) : .null, "usage": .optional(note)]))
                }
            }
            return [hits.isEmpty ? .text("No library component matches.") : .json(.array(hits))]
        case "enable", "disable":
            let l = try library(), on = args.optionalString("action") == "enable"
            guard l.manifest.id != own else { throw AgentError("That library is published from this document.") }
            editor.setLibrary(l.manifest.id, enabled: on)
            return [.text(on ? "\"\(l.manifest.name)\" is on: its styles are in get_styles, and create_nodes {type:\"instance\", component:\"<id>\"} takes its components." : "\"\(l.manifest.name)\" is off. What the document uses of it stays.")]
        default: throw AgentError("action must be list, search, enable or disable.")
        }
    }

    // MARK: Code

    func getCode(_ args: AgentArguments) throws -> Drawing {
        let id = try nodes(args, key: "id", refs: refs())[0], doc = doc
        guard let framework = CodeGenerator.Framework(rawValue: args.optionalString("framework")?.lowercased() ?? "react") else { throw AgentError("framework must be react, svelte or swiftui.") }
        return {
            let made = try CodeGenerator.generate(id, in: doc, as: framework)
            var out: [JSONValue] = [.text(made.code)]
            if let css = made.css { out.append(.text(css)) }
            if !made.notes.isEmpty { out.append(.text(made.notes.joined(separator: "\n"))) }
            return out
        }
    }

    func compareWithScreenshot(_ args: AgentArguments) throws -> Drawing {
        let r = refs(), id = try nodes(args, key: "id", refs: r)[0], doc = doc
        let data = args.optionalString("data"), src = args.optionalString("src"), scale = args.double("scale")
        guard data != nil || src != nil else { throw AgentError("Give the screenshot as \"src\" (a file in ~/Downloads or ~/Documents/Designer) or \"data\" (base64).") }
        let picture = try AgentBuilder.imageData(data: data, src: src)
        return {
            let report = try DesignCompare.run(id, in: doc, screenshot: picture, scale: scale)
            var lines = ["\(String(format: "%.1f", report.match * 100))% of the area matches."]
            lines += report.notes
            let origin = doc.nodes[id].map { CGPoint(x: $0.x, y: $0.y) } ?? .zero
            for (i, d) in report.regions.enumerated() {
                let name = d.layer.flatMap { doc.nodes[$0] }.map { "\"\($0.name)\" [\(r.short($0.id))]" } ?? "background"
                let same = zip([d.design.r, d.design.g, d.design.b], [d.actual.r, d.actual.g, d.actual.b]).allSatisfy { abs($0 - $1) < 0.03 }
                lines.append("\(i + 1). \(name) at \(Int(d.rect.minX - origin.x)),\(Int(d.rect.minY - origin.y)) \(Int(d.rect.width))×\(Int(d.rect.height))" + (same ? ": same colours on average, so probably shape, text or position" : ": design averages #\(d.design.hex), app #\(d.actual.hex)"))
            }
            if report.regions.isEmpty { lines.append("No visible differences.") }
            var out: [JSONValue] = [.text(lines.joined(separator: "\n"))]
            if !report.regions.isEmpty, let p = report.picture, let png = NSBitmapImageRep(cgImage: p).representation(using: .png, properties: [:]) {
                out += [.image(png), .text("Design on the left, the app on the right.")]
            }
            return out
        }
    }

    /// What changed in the design since it last agreed with the code, by the source file it belongs to.
    static func codeSync(_ args: AgentArguments, on editor: Editor, as agent: AgentParticipant) async throws -> [JSONValue] {
        let history = editor.versionHistory
        guard history.store != nil else { throw AgentError("Version history isn't available for this document yet.") }
        switch try args.string("action") {
        case "mark":
            let note = args.optionalString("note")
            try await AgentParticipant.waitForUser(editor)
            guard let entry = await history.checkpoint(.named, name: "In sync with code\(note.map { ": \($0)" } ?? "")") else { throw AgentError("Couldn't save a version.") }
            _ = try await agent.edit(editor) { h in
                try h.transact("Agent: Mark as in Sync with Code") { d, _ in d.codeSync = CodeSyncPoint(version: entry.id, note: note) }
                return []
            }
            return [.text("Marked. code_sync changes lists what the design does differently from here on.")]
        case "changes":
            let doc = editor.document
            guard let point = doc.codeSync else { throw AgentError("The design was never marked as in sync with code. Bring them together, then call code_sync {action:\"mark\"}.") }
            guard let store = history.store, let old = try? await store.load(point.version) else { throw AgentError("The version it was marked at is gone. Mark it again once design and code agree.") }
            var omitted = 0
            let changes = AgentChangeLog.diff(from: old, to: doc, by: .user, limit: AgentChangeLog.limit, omitted: &omitted)
            guard !changes.isEmpty else { return [.text("The design hasn't changed since it was marked on \(point.date.formatted(.iso8601)).")] }
            let refs = AgentRefs(doc)
            func link(_ id: UUID, _ d: DesignDocument) -> CodeLink? {
                for a in [id] + d.ancestors(of: id) {
                    if let l = d.nodes[a]?.codeLink { return l }
                    if let m = d.nodes[a]?.componentID, let l = d.nodes[m]?.codeLink ?? Components.setContaining(m, in: d).flatMap({ d.nodes[$0]?.codeLink }) { return l }
                }
                return nil
            }
            var groups: [(key: String, items: [JSONValue])] = []
            for c in changes {
                let l = doc.nodes.contains(c.id) ? link(c.id, doc) : link(c.id, old)
                let key = l.map { $0.path + ($0.symbol.map { " (\($0))" } ?? "") } ?? (c.type.contains("variable") || c.type.contains("style") ? "tokens" : "not linked to code")
                if let i = groups.firstIndex(where: { $0.key == key }) { groups[i].items.append(describe(c, refs: refs)) } else { groups.append((key, [describe(c, refs: refs)])) }
            }
            return [.json(JSONValue.compact(["since": .string(point.date.formatted(.iso8601)), "note": .optional(point.note),
                                             "changes": .object(Dictionary(uniqueKeysWithValues: groups.map { ($0.key, .array($0.items)) })),
                                             "notListed": omitted > 0 ? .number(Double(omitted)) : .null]))]
        default: throw AgentError("action must be mark or changes.")
        }
    }

    static func describe(_ c: AgentChange, refs r: AgentRefs) -> JSONValue {
        var o: [String: JSONValue] = ["id": .string(r.short(c.id)), "change": .string(c.kind.rawValue), "type": .string(c.type), "name": .string(c.name)]
        if !c.path.isEmpty { o["in"] = .string(c.path) }
        if c.by == .agent { o["by"] = "another agent" }
        if !c.properties.isEmpty { o["properties"] = .object(c.properties.mapValues { ["from": $0.from, "to": $0.to] }) }
        return .object(o)
    }
}
