import AppKit
import Foundation
import Testing
@testable import DesignerRendering

/// Drafts, comments, variables, options, similar layers, stress tests and code: what agents and
/// the user build together.
@MainActor
struct AgentFirstTests {
    private final class Desk {
        let editor: Editor
        let undo = UndoManager()
        let agent = AgentParticipant()
        init(_ doc: DesignDocument = DesignDocument()) {
            editor = Editor(document: doc)
            editor.undoManager = undo
            agent.introduce(["name": "test-agent"])
        }

        func user(_ body: (inout DesignDocument) -> Void) {
            var copy = editor.document
            body(&copy)
            editor.inOwnUndoGroup { editor.perform("Edit") { $0 = copy } }
        }

        func content(_ name: String, _ args: JSONValue = [:], as other: AgentParticipant? = nil) async throws -> [JSONValue] {
            try await AgentTools.call(name, AgentArguments(args), on: editor, as: other ?? agent)
        }

        @discardableResult
        func call(_ name: String, _ args: JSONValue = [:], as other: AgentParticipant? = nil) async throws -> String {
            try await content(name, args, as: other).compactMap { $0["text"]?.stringValue }.joined(separator: "\n")
        }

        func build(_ nodes: JSONValue...) async throws { try await call("create_nodes", ["nodes": .array(nodes)]) }

        subscript(_ name: String) -> Node? { editor.document.nodes.values.first { $0.name == name } }
        func all(_ name: String) -> [Node] { editor.document.sortedByZ(editor.document.nodes.values.filter { $0.name == name }.map(\.id)).compactMap { editor.document.nodes[$0] } }
        func id(_ name: String) -> JSONValue { .string(self[name]!.id.uuidString) }
        func fill(_ name: String) -> String? { self[name]?.fills.first?.color.hex }
    }

    private static let card: JSONValue = ["type": "frame", "name": "Card", "x": 0, "y": 0, "width": 200, "height": 120, "fill": "#FFFFFF",
                                          "children": [["type": "text", "name": "Title", "text": "Hello", "x": 16, "y": 16, "color": "#111111"]]]

    // MARK: Components

    @Test func editingAMainReachesItsInstances() async throws {
        let d = Desk()
        try await d.build(["type": "component", "name": "Main", "width": 100, "height": 100, "children": [["type": "rectangle", "name": "R", "width": 10, "height": 10, "fill": "#000000"]]])
        try await d.build(["type": "instance", "name": "Use", "component": d.id("Main")])
        let r = d.editor.document.nodes[d["Main"]!.childIDs[0]]!
        try await d.call("update_nodes", ["updates": [["id": .string(r.id.uuidString), "fill": "#FF0000"]]])
        let copy = d.editor.document.nodes.values.first { $0.sourceID == r.id }!
        #expect(copy.fills[0].color.hex == "FF0000")
        #expect(copy.overrides?.isEmpty ?? true)
        try await d.call("undo")
        #expect(d.editor.document.nodes[copy.id]!.fills[0].color.hex == "000000")
        #expect(d.editor.document.nodes[copy.id]!.overrides?.isEmpty ?? true)
    }

    @Test func componentsCarryUsageAndCode() async throws {
        let d = Desk()
        try await d.build(["type": "component", "name": "Button", "width": 100, "height": 40])
        try await d.call("edit_component", ["action": "describe", "component": d.id("Button"), "usage": "One per screen", "code": ["path": "src/Button.tsx", "symbol": "Button"]])
        let list = try await d.call("get_components")
        #expect(list.contains("One per screen") && list.contains("src/Button.tsx"))
        let back = try JSONDecoder().decode(DesignDocument.self, from: JSONEncoder().encode(d.editor.document))
        #expect(back.nodes[d["Button"]!.id]?.codeLink?.symbol == "Button")
        try await d.call("edit_component", ["action": "describe", "component": d.id("Button"), "code": nil])
        #expect(d["Button"]?.codeLink == nil && d["Button"]?.usageNote == "One per screen")
    }

    @Test func agentsAreRecognisedByWhatTheyCallThemselves() {
        for (client, name, brand) in [("claude-code", "Claude Code", AgentBrand.claude), ("codex-mcp-client", "Codex", .codex), ("opencode", "OpenCode", .opencode), ("Open Code", "OpenCode", .opencode),
                                      ("grok-cli", "Grok", .grok), ("gemini-cli-mcp-client", "Gemini", .gemini), ("antigravity-client", "Antigravity", .antigravity)] {
            let a = AgentParticipant()
            a.introduce(["name": .string(client)])
            #expect(a.name == name && AgentBrand(a.name) == brand)
        }
        #expect(AgentBrand("Test Agent") == nil)
    }

    // MARK: Drafts

    @Test func draftLeavesTheDocumentAloneUntilAccepted() async throws {
        let d = Desk()
        try await d.build(Self.card)
        let version = d.editor.contentVersion
        try await d.call("drafts", ["action": "start", "name": "Red"])
        try await d.call("update_nodes", ["updates": [["id": d.id("Card"), "fill": "#FF0000"]]])
        #expect(d.editor.contentVersion == version && d.fill("Card") == "FFFFFF")
        #expect(try await d.call("get_nodes", ["ids": [d.id("Card")]]).contains("FF0000"))
        #expect(try await d.call("get_document").contains("your draft"))
        // The user works on meanwhile; the draft follows.
        d.user { $0.nodes[d["Title"]!.id]!.x += 5 }
        try await d.call("drafts", ["action": "submit", "note": "Bolder"])
        let draft = try #require(d.editor.readyDrafts.first)
        #expect(draft.changedRoots == [d["Card"]!.id])
        #expect(draft.document.nodes[d["Title"]!.id]?.x == d["Title"]!.x)
        // After submitting, edits are direct again.
        try await d.build(["type": "rectangle", "name": "Direct", "width": 10, "height": 10])
        #expect(d["Direct"] != nil)
        let kept = try d.editor.acceptDraft(draft)
        #expect(kept.isEmpty && d.fill("Card") == "FF0000" && d["Direct"] != nil && d.editor.drafts.isEmpty)
        #expect(try await d.call("get_tree").contains("accepted your draft"))
        d.undo.undo()
        #expect(d.fill("Card") == "FFFFFF" && d["Direct"] != nil)
    }

    @Test func changesCanBeRequestedOnADraft() async throws {
        let d = Desk()
        try await d.build(Self.card)
        try await d.call("drafts", ["action": "start", "name": "Red"])
        try await d.call("update_nodes", ["updates": [["id": d.id("Card"), "fill": "#FF0000"]]])
        try await d.call("drafts", ["action": "submit"])
        d.editor.requestChanges(d.editor.drafts[0], "Less red")
        #expect(d.editor.readyDrafts.isEmpty)
        #expect(try await d.call("wait_for_user", ["timeout": 5]).contains("Less red"))
        try await d.call("update_nodes", ["updates": [["id": d.id("Card"), "fill": "#FFEEEE"]]])
        #expect(d.fill("Card") == "FFFFFF")
        try await d.call("drafts", ["action": "submit"])
        try d.editor.acceptDraft(d.editor.readyDrafts[0])
        #expect(d.fill("Card") == "FFEEEE")
    }

    @Test func editsMeantForADiscardedDraftDontLandInTheDocument() async throws {
        let d = Desk()
        try await d.build(Self.card)
        try await d.call("drafts", ["action": "start", "name": "Red"])
        try await d.call("update_nodes", ["updates": [["id": d.id("Card"), "fill": "#FF0000"]]])
        d.editor.rejectDraft(d.editor.drafts[0], reason: "No red")
        await #expect(throws: AgentError.self) { try await d.call("update_nodes", ["updates": [["id": d.id("Card"), "opacity": 0.5]]]) }
        #expect(d["Card"]!.opacity == 1)
        try await d.call("update_nodes", ["updates": [["id": d.id("Card"), "opacity": 0.5]]])
        #expect(d["Card"]!.opacity == 0.5)
    }

    @Test func undoInADraftAndScriptsStayInIt() async throws {
        let d = Desk()
        try await d.build(Self.card)
        try await d.call("drafts", ["action": "start", "name": "Try"])
        try await d.call("run_script", ["code": .string("designer.updateNodes({updates:[{id:'\(d["Card"]!.id.uuidString)', fill:'#00FF00'}]})")])
        #expect(d.fill("Card") == "FFFFFF")
        #expect(d.editor.drafts[0].document.nodes[d["Card"]!.id]?.fills[0].color.hex == "00FF00")
        try await d.call("undo")
        #expect(d.editor.drafts[0].isEmpty)
        await #expect(throws: AgentError.self) { try await d.call("drafts", ["action": "submit"]) }
        try await d.call("drafts", ["action": "discard"])
        #expect(d.editor.drafts.isEmpty)
    }

    @Test func aDraftOutlivesItsAgentAndAnotherTakesOver() async throws {
        let d = Desk()
        try await d.build(Self.card)
        try await d.call("drafts", ["action": "start", "name": "Red"])
        try await d.call("update_nodes", ["updates": [["id": d.id("Card"), "fill": "#FF0000"]]])
        let other = AgentParticipant()
        await #expect(throws: AgentError.self) { try await d.call("drafts", ["action": "open", "draft": "Red"], as: other) }
        d.editor.agentStates[d.agent.id] = nil
        try await d.call("drafts", ["action": "open", "draft": "Red"], as: other)
        try await d.call("drafts", ["action": "submit"], as: other)
        #expect(d.editor.readyDrafts.count == 1)
    }

    @Test func aDraftCanAddAndRemoveScreens() async throws {
        let d = Desk()
        try await d.build(Self.card)
        try await d.build(["type": "frame", "name": "Old", "width": 50, "height": 50])
        try await d.call("drafts", ["action": "start", "name": "Swap"])
        try await d.build(["type": "frame", "name": "New", "width": 50, "height": 50])
        try await d.call("delete_nodes", ["ids": [d.id("Old")]])
        try await d.call("drafts", ["action": "submit"])
        let draft = d.editor.drafts[0]
        #expect(draft.changedRoots.count == 2 && draft.changedRoots.last == d["Old"]!.id)
        try d.editor.acceptDraft(draft)
        #expect(d["New"] != nil && d["Old"] == nil && d["Card"] != nil)
    }

    // MARK: Comments

    @Test func aCommentIsATaskAnsweredByADraft() async throws {
        let d = Desk()
        try await d.build(Self.card)
        _ = try await d.call("get_document")
        d.editor.beginComment(at: CGPoint(x: 20, y: 20), on: d["Title"]!.id)
        d.editor.postComment("Make this bolder")
        let c = try #require(d.editor.openComments.first)
        let short = JSONValue.string(String(c.id.uuidString.prefix(8)))
        #expect(d.editor.commentPins.count == 1)
        #expect(try await d.call("wait_for_user", ["timeout": 5]).contains("Make this bolder"))
        #expect(try await d.call("comments", ["action": "list"]).contains("\"Title\""))
        try await d.call("comments", ["action": "reply", "comment": short, "text": "On it"])
        #expect(d.editor.openComments[0].replies?.first?.agent == "Test Agent")
        try await d.call("drafts", ["action": "start", "comment": short])
        try await d.call("update_nodes", ["updates": [["id": d.id("Title"), "fontWeight": 700]]])
        try await d.call("drafts", ["action": "submit"])
        try d.editor.acceptDraft(d.editor.readyDrafts[0])
        #expect(d.editor.openComments.isEmpty && d["Title"]!.textStyle!.weight == 700)
        // A reply opens it again.
        d.editor.reply(to: c.id, "Too bold")
        #expect(d.editor.openComments.count == 1)
        try await d.call("comments", ["action": "resolve", "comment": short, "text": "Fine"])
        #expect(d.editor.openComments.isEmpty && d.editor.document.comments[0].replies?.count == 3)
        let back = try JSONDecoder().decode(DesignDocument.self, from: JSONEncoder().encode(d.editor.document))
        #expect(back.comments == d.editor.document.comments)
    }

    @Test func commentsMoveWithTheirLayerAndOutliveIt() async throws {
        let d = Desk()
        try await d.build(Self.card)
        try await d.call("comments", ["action": "add", "id": d.id("Card"), "x": 10, "y": 10, "text": "Hm"])
        d.user { $0.translate(d["Card"]!.id, dx: 100, dy: 0) }
        #expect(d.editor.commentPins[0].point == CGPoint(x: 110, y: 10))
        d.user { $0.delete(d["Card"]!.id) }
        #expect(d.editor.commentPins[0].point == CGPoint(x: 10, y: 10))
    }

    @Test func waitingEndsWhenTheUserSaysNothing() async throws {
        let d = Desk()
        #expect(try await d.call("wait_for_user", ["timeout": 1]).contains("Nothing from the user"))
        #expect(d.editor.listeningAgents == 0)
        let task = Task { try await d.call("wait_for_user", ["timeout": 60]) }
        try await Task.sleep(for: .milliseconds(200))
        #expect(d.editor.listeningAgents == 1)
        task.cancel()
        _ = try? await task.value
        #expect(d.editor.listeningAgents == 0)
    }

    // MARK: Variables

    private static let theme: JSONValue = ["action": "set", "collection": "Theme", "variables": [
        ["name": "Surface", "values": ["Light": "#FFFFFF", "Dark": "#111113"], "note": "Cards"],
        ["name": "Text/Primary", "values": ["Light": "#111113", "Dark": "#F5F5F7"]],
        ["name": "Space/M", "value": 16],
    ]]

    @Test func variablesFollowModes() async throws {
        let d = Desk()
        try await d.call("variables", Self.theme)
        #expect(d.editor.variables.collections.map { $0.modes.map(\.name) } == [["Light", "Dark"]])
        try await d.build(["type": "frame", "name": "Screen", "width": 300, "height": 300, "fill": "$Surface", "autoLayout": ["direction": "column", "gap": "$Space/M", "padding": "$Space/M"],
                           "children": [["type": "text", "name": "T", "text": "Hi", "color": "$Text/Primary"]]])
        #expect(d.fill("Screen") == "FFFFFF" && d["Screen"]!.autoLayout!.gap == 16 && d["Screen"]!.autoLayout!.paddingLeft == 16)
        try await d.call("update_nodes", ["updates": [["id": d.id("Screen"), "modes": ["Theme": "Dark"]]]])
        #expect(d.fill("Screen") == "111113" && d.fill("T") == "F5F5F7")
        try await d.call("variables", ["action": "set", "variables": [["name": "Text/Primary", "values": ["Dark": "#ABCDEF"]], ["name": "Space/M", "values": ["Dark": 20]]]])
        #expect(d.fill("T") == "ABCDEF" && d["Screen"]!.autoLayout!.gap == 20)
        #expect(d["T"]!.x == d["Screen"]!.x + 20)
        // A value set by hand lets go; everything else still follows.
        try await d.call("update_nodes", ["updates": [["id": d.id("T"), "color": "#FF0000"]]])
        try await d.call("update_nodes", ["updates": [["id": d.id("Screen"), "modes": ["Theme": nil]]]])
        #expect(d.fill("T") == "FF0000" && d.fill("Screen") == "FFFFFF")
        let read = try await d.call("get_nodes", ["ids": [d.id("Screen")]])
        #expect(read.contains("$Surface"))
        // The page's mode reaches what sets none.
        try await d.call("variables", ["action": "set_page_mode", "modes": ["Theme": "Dark"]])
        #expect(d.fill("Screen") == "111113")
        // Deleting keeps the look.
        try await d.call("variables", ["action": "delete", "names": ["Surface"]])
        #expect(d.fill("Screen") == "111113" && d["Screen"]!.variable(for: .fill(0)) == nil)
        d.undo.undo()
        #expect(d["Screen"]!.variable(for: .fill(0)) != nil)
    }

    @Test func variablesCanFollowOtherVariables() async throws {
        let d = Desk()
        try await d.call("variables", ["action": "set", "collection": "Palette", "variables": [["name": "Gray/50", "value": "#FAFAFA"], ["name": "Gray/900", "value": "#111111"]]])
        try await d.call("variables", ["action": "set_modes", "collection": "Theme", "modes": ["Light", "Dark"]])
        try await d.call("variables", ["action": "set", "collection": "Theme", "variables": [["name": "Surface", "values": ["Light": "$Gray/50", "Dark": "$Gray/900"]]]])
        try await d.build(["type": "frame", "name": "Day", "width": 10, "height": 10, "fill": "$Surface"])
        try await d.build(["type": "frame", "name": "Night", "width": 10, "height": 10, "fill": "$Surface", "modes": ["Theme": "Dark"]])
        #expect(d.fill("Day") == "FAFAFA" && d.fill("Night") == "111111")
        // The palette reaches the layers through the name they use.
        try await d.call("variables", ["action": "set", "variables": [["name": "Gray/900", "value": "#000022"]]])
        #expect(d.fill("Day") == "FAFAFA" && d.fill("Night") == "000022")
        #expect(try await d.call("variables", ["action": "list"]).replacingOccurrences(of: "\\/", with: "/").contains("$Gray/900"))
        let css = try await d.call("variables", ["action": "export", "format": "css"])
        #expect(css.contains("--surface: var(--gray-50);") && css.contains("--surface: var(--gray-900);"))
        #expect(try await d.call("variables", ["action": "export", "format": "swift"]).contains("static let surface = Color.dynamic("))
        let data = try JSONEncoder().encode(d.editor.document)
        #expect(try JSONDecoder().decode(DesignDocument.self, from: data).variables == d.editor.variables)
        // Never in circles, and never a number for a colour.
        await #expect(throws: AgentError.self) { try await d.call("variables", ["action": "set", "variables": [["name": "Gray/50", "value": "$Surface"]]]) }
        try await d.call("variables", ["action": "set", "variables": [["name": "Space", "value": 4]]])
        await #expect(throws: AgentError.self) { try await d.call("variables", ["action": "set", "variables": [["name": "Space", "value": "$Gray/50"]]]) }
        // Deleting what it follows leaves the value.
        try await d.call("variables", ["action": "delete", "names": ["Gray/900"]])
        let c = d.editor.variables.collections.first { $0.name == "Theme" }!
        #expect(d.editor.variables.named("Surface")!.entry(in: c.modes[1].id, of: c)?.color?.hex == "000022" && d.fill("Night") == "000022")
    }

    @Test func instancesTakeTheModeOfWhereTheyAre() async throws {
        let d = Desk()
        try await d.call("variables", Self.theme)
        try await d.build(["type": "component", "name": "Chip", "width": 50, "height": 20, "fill": "$Surface"])
        try await d.build(["type": "frame", "name": "Night", "width": 300, "height": 300, "modes": ["Theme": "Dark"], "children": [["type": "instance", "name": "In", "component": d.id("Chip")]]])
        #expect(d.fill("Chip") == "FFFFFF" && d.fill("In") == "111113")
        try await d.call("variables", ["action": "set", "variables": [["name": "Surface", "values": ["Dark": "#222222"]]]])
        #expect(d.fill("In") == "222222" && d["In"]!.overrides == [.name])
        // An edit to the main that touches the bound property is taken over with its variable.
        try await d.call("update_nodes", ["updates": [["id": d.id("Chip"), "fill": "$Text/Primary"]]])
        #expect(d.fill("In") == "F5F5F7")
    }

    @Test func variablesSurviveSavingAndOldFilesStillOpen() async throws {
        let d = Desk()
        try await d.call("variables", Self.theme)
        try await d.build(["type": "frame", "name": "S", "width": 10, "height": 10, "fill": "$Surface", "modes": ["Theme": "Dark"]])
        let data = try JSONEncoder().encode(d.editor.document)
        #expect(try JSONDecoder().decode(DesignDocument.self, from: data).hasSameContent(as: d.editor.document))
        var old = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(DesignDocument())) as? [String: Any])
        for k in ["variables", "comments", "brief", "codeSync"] { old[k] = nil }
        let opened = try JSONDecoder().decode(DesignDocument.self, from: JSONSerialization.data(withJSONObject: old))
        #expect(opened.variables.isEmpty && opened.comments.isEmpty)
    }

    @Test func colourStylesBecomeVariables() async throws {
        let d = Desk()
        try await d.call("set_style", ["kind": "color", "name": "Brand/Primary", "value": ["color": "#3366FF"]])
        try await d.build(["type": "rectangle", "name": "R", "width": 10, "height": 10])
        try await d.call("apply_style", ["style": "Brand/Primary", "ids": [d.id("R")]])
        try await d.call("variables", ["action": "from_styles"])
        #expect(d.editor.document.styles.colors.isEmpty && d.fill("R") == "3366FF" && d["R"]!.fills[0].styleID == nil)
        try await d.call("variables", ["action": "set", "variables": [["name": "Brand/Primary", "values": ["Light": "#112233"]]]])
        #expect(d.fill("R") == "112233")
    }

    @Test func tokensGoToCodeAndBack() async throws {
        let d = Desk()
        try await d.call("variables", Self.theme)
        let css = try await d.call("variables", ["action": "export", "format": "css"])
        #expect(css.contains("--surface: #ffffff") || css.contains("--surface: #FFFFFF"))
        #expect(css.contains("--space-m: 16px"))
        let other = Desk()
        try await other.call("variables", ["action": "import", "css": .string(css)])
        let v = try #require(other.editor.variables.variables.first { DesignTokens.cssName($0.name) == "surface" })
        let c = other.editor.variables.collections[0]
        let dark = try #require(c.modes.first { DesignTokens.isDark($0.name) })
        #expect(c.modes.count == 2 && v.entry(in: dark.id, of: c)?.color?.hex == "111113" && v.entry(in: c.modes[0].id, of: c)?.color?.hex == "FFFFFF")
        #expect(try await d.call("variables", ["action": "export", "format": "swift"]).contains("static let surface"))
        // shadcn's bare HSL channels and oklch.
        try await other.call("variables", ["action": "import", "collection": "UI", "css": ":root { --primary: 0 100% 50%; --bg: oklch(1 0 0); --r: 0.5rem; --font: Inter } .dark { --bg: oklch(0 0 0) }"])
        let ui = other.editor.variables
        #expect(ui.named("primary")?.values.values.first?.color?.hex == "FF0000")
        #expect(ui.named("r")?.values.values.first?.number == 8)
    }

    @Test func whiteOnAButtonIsNotToldToFollowSurface() async throws {
        let d = Desk()
        try await d.call("variables", Self.theme)
        let reply = try await d.call("create_nodes", ["nodes": [["type": "rectangle", "name": "W", "width": 40, "height": 40, "fill": "#FFFFFF"], ["type": "rectangle", "name": "T", "x": 80, "width": 40, "height": 40, "fill": "#F5F5F7"]]])
        #expect(!reply.contains("$Surface"))
    }

    @Test func modesCanBeAddedAndReordered() async throws {
        let d = Desk()
        try await d.call("variables", Self.theme)
        try await d.call("variables", ["action": "set_modes", "collection": "Theme", "modes": ["Dark", "Light", "Sepia"]])
        let c = d.editor.variables.collections[0], v = d.editor.variables.named("Surface")!
        #expect(v.entry(in: c.modes[2].id, of: c)?.color?.hex == "111113")
        await #expect(throws: AgentError.self) { try await d.call("variables", ["action": "set", "variables": [["name": "Surface", "values": ["Nope": "#000000"]]]]) }
        await #expect(throws: AgentError.self) { try await d.call("variables", ["action": "set", "variables": [["name": "Surface", "value": 3]]]) }
    }

    // MARK: Brief and libraries

    @Test func theBriefTravelsWithTheDocument() async throws {
        let d = Desk()
        try await d.call("set_brief", ["text": "For nurses on night shift."])
        #expect(try await d.call("get_document").contains("night shift"))
        try await d.call("set_brief", ["text": ""])
        #expect(d.editor.document.brief == nil)
    }

    // MARK: Options

    @Test func optionsAreMadeMixedAndKept() async throws {
        let d = Desk()
        try await d.build(["type": "frame", "name": "Home", "x": 0, "y": 0, "width": 200, "height": 200, "children": [
            ["type": "frame", "name": "Header", "x": 0, "y": 0, "width": 200, "height": 40, "fill": "#EEEEEE"],
            ["type": "frame", "name": "List", "x": 0, "y": 40, "width": 200, "height": 160, "fill": "#DDDDDD"]]])
        let home = d["Home"]!.id
        try await d.call("explore", ["action": "start", "id": d.id("Home"), "options": ["A", "B"]])
        let options = Exploration.options(of: home, in: d.editor.document)
        #expect(options.count == 2)
        let boxes = [home] + options
        for (a, b) in zip(boxes, boxes.dropFirst()) { #expect(d.editor.document.nodes[a]!.aabb.maxX < d.editor.document.nodes[b]!.x) }
        func child(_ o: UUID, _ name: String) -> Node { d.editor.document.nodes[o]!.childIDs.compactMap { d.editor.document.nodes[$0] }.first { $0.name == name }! }
        let headerA = child(options[0], "Header").id
        try await d.call("update_nodes", ["updates": [["id": .string(headerA.uuidString), "fill": "#FF0000"], ["id": .string(child(options[1], "List").id.uuidString), "fill": "#00FF00"]]])
        try await d.call("explore", ["action": "take", "layer": .string(headerA.uuidString), "into": .string(options[1].uuidString)])
        #expect(child(options[1], "Header").fills[0].color.hex == "FF0000" && d.editor.document.nodes[options[1]]!.childIDs.count == 2)
        try await d.call("explore", ["action": "keep", "option": .string(options[1].uuidString)])
        let now = d.editor.document
        #expect(now.nodes[home]?.name == "Home" && now.pages[0].rootIDs == [home])
        #expect(child(home, "Header").fills[0].color.hex == "FF0000" && child(home, "List").fills[0].color.hex == "00FF00")
        #expect(child(home, "Header").x == 0)
        #expect(Exploration.family(of: home, in: now) == nil)
    }

    // MARK: Similar layers

    private static func cards(_ n: Int) -> JSONValue {
        ["type": "frame", "name": "List", "x": 0, "y": 0, "width": 200, "height": 600, "children": .array((1...n).map { i in
            ["type": "frame", "name": .string("Card \(i)"), "x": 0, "y": .number(Double(i) * 100), "width": 200, "height": 80, "fill": i == n ? "#000000" : "#FFFFFF", "children": [
                ["type": "text", "name": "Title", "text": .string("Item \(i)"), "x": 10, "y": 10], ["type": "rectangle", "name": "Dot", "x": 150, "y": 10, "width": 10, "height": 10, "fill": "#CCCCCC"]]]
        })]
    }

    @Test func anEditCarriesOverToTheOtherCards() async throws {
        let d = Desk()
        try await d.build(Self.cards(4))
        let card = d["Card 1"]!.id, dot = d["Card 1"]!.childIDs[1]
        d.user { $0.nodes[card]!.cornerRadius = 12 }
        d.user { $0.nodes[dot]!.fills = [Paint(RGBA(hex: "FF0000")!)] }
        d.user { $0.nodes[card]!.fills = [Paint(RGBA(hex: "EEEEFF")!)] }
        #expect(try await d.call("apply_to_similar", ["dryRun": true]).contains("wouldChange"))
        #expect(d["Card 2"]!.cornerRadius == 0)
        let reply = try await d.call("apply_to_similar")
        #expect(d["Card 2"]!.cornerRadius == 12 && d["Card 4"]!.cornerRadius == 12)
        #expect(d.fill("Card 3") == "EEEEFF" && d.fill("Card 4") == "000000", "one that was different stays")
        #expect(reply.contains("Card 4"))
        #expect(d.all("Dot").allSatisfy { $0.fills[0].color.hex == "FF0000" })
        #expect(Set(d.all("Title").compactMap(\.text)).count == 4)
        d.undo.undo()
        #expect(d["Card 2"]!.cornerRadius == 0 && d["Card 1"]!.cornerRadius == 12)
    }

    @Test func namedPropertiesCopyWhateverTheOthersHad() async throws {
        let d = Desk()
        try await d.call("variables", Self.theme)
        try await d.build(Self.cards(3))
        try await d.call("update_nodes", ["updates": [["id": d.id("Card 1"), "fill": "$Surface"]]])
        try await d.call("apply_to_similar", ["id": d.id("Card 1"), "properties": ["fill"]])
        #expect(d.fill("Card 3") == "FFFFFF" && d["Card 3"]!.variable(for: .fill(0)) == d["Card 1"]!.variable(for: .fill(0)))
        #expect(d["Card 3"]!.variable(for: .fill(0)) != nil)
        await #expect(throws: AgentError.self) { try await d.call("apply_to_similar", ["id": d.id("Card 1"), "properties": ["nonsense"]]) }
    }

    // MARK: Stress test

    @Test func stressTestShowsOnlyWhatBreaks() async throws {
        let d = Desk()
        try await d.call("variables", Self.theme)
        try await d.build(["type": "frame", "name": "Phone", "x": 0, "y": 0, "width": 390, "height": 300, "fill": "$Surface", "clipsContent": true, "children": [
            ["type": "text", "name": "Fixed", "text": "Checkout now", "x": 20, "y": 20, "width": 110, "height": 20, "textSizing": "fixedSize", "color": "$Text/Primary"]]])
        let before = d.editor.document
        let out = try await d.content("stress_test", ["id": d.id("Phone")])
        let text = out.compactMap { $0["text"]?.stringValue }.joined(separator: "\n")
        #expect(text.contains("long-text") && text.contains("Fixed"))
        #expect(out.contains { $0["type"]?.stringValue == "image" })
        #expect(d.editor.document.hasSameContent(as: before))
        #expect(text.contains("dark: holds up."), "\(text)")
    }

    // MARK: Code

    @Test func codeUsesComponentsAndTokens() async throws {
        let d = Desk()
        try await d.call("variables", Self.theme)
        try await d.build(["type": "component", "name": "Button", "width": 100, "height": 40, "fill": "#3366FF"])
        try await d.call("edit_component", ["action": "describe", "component": d.id("Button"), "code": ["path": "@/components/button", "symbol": "Button"]])
        try await d.build(["type": "frame", "name": "Sign in", "width": 390, "fill": "$Surface", "autoLayout": ["direction": "column", "gap": "$Space/M", "padding": 24], "children": [
            ["type": "text", "text": "Save {50%} & go", "fontSize": 28, "color": "$Text/Primary"],
            ["type": "rectangle", "name": "Line", "width": "fill", "height": 1, "fill": "#E5E7EB"],
            ["type": "instance", "component": d.id("Button")]]])
        let react = try await d.call("get_code", ["id": d.id("Sign in"), "framework": "react"])
        #expect(react.contains("import { Button } from \"@/components/button\"") && react.contains("<Button"))
        #expect(react.contains("export function SignIn()") && react.contains("var(--surface)") && react.contains("gap: var(--space-m)") && react.contains("padding: 24px"))
        #expect(react.contains("Save &#123;50%&#125; &amp; go"))
        #expect(!react.contains("position: absolute"))
        try await d.build(Self.cards(2))
        let list = try await d.call("get_code", ["id": d.id("List")])
        #expect(!list.contains("title-2"), "layers that look the same share a class")
        let swift = try await d.call("get_code", ["id": d.id("Sign in"), "framework": "swiftui"])
        #expect(swift.contains("VStack(alignment: .leading, spacing: Metrics.spaceM)") && swift.contains("Color.surface") && swift.contains("Button()"))
        let svelte = try await d.call("get_code", ["id": d.id("Sign in"), "framework": "svelte"])
        #expect(svelte.contains("<script lang=\"ts\">") && svelte.contains("import Button from \"@/components/button\";"))
        #expect(svelte.contains("<Button") && svelte.contains("class=") && !svelte.contains("className"))
        #expect(svelte.contains("<style>") && svelte.contains("var(--surface)") && svelte.contains("gap: var(--space-m)"))
        #expect(svelte.contains("Save &#123;50%&#125; &amp; go"))
    }

    @Test func svelteExportsRunesAndVariants() async throws {
        let d = Desk()
        try await d.build(["type": "component", "name": "Icon", "width": 16, "height": 16, "fill": "#000000"])
        try await d.build(["type": "component", "name": "Card", "width": 240, "height": 80, "fill": "#FFFFFF",
                           "autoLayout": ["direction": "row", "gap": 8, "padding": 16],
                           "children": [
                               ["type": "instance", "name": "Lead", "component": d.id("Icon")],
                               ["type": "text", "name": "Title", "text": "Hello", "fontSize": 16, "color": "#111111"]
                           ]])
        let cardID = d["Card"]!.id
        let leadID = d["Lead"]!.id
        let titleID = d["Title"]!.id
        d.user { doc in
            Components.createProperty(.boolean, name: "Show Icon", owner: cardID, bindingLayer: leadID, in: &doc)
            Components.createProperty(.text, name: "Label", owner: cardID, bindingLayer: titleID, in: &doc)
            Components.createProperty(.instanceSwap, name: "Icon Slot", owner: cardID, bindingLayer: leadID, in: &doc)
        }
        let svelte = try await d.call("get_code", ["id": d.id("Card"), "framework": "svelte"])
        #expect(svelte.contains("import type { Snippet } from \"svelte\";"), "\(svelte)")
        #expect(svelte.contains("showIcon?: boolean;") && svelte.contains("label?: string;") && svelte.contains("iconSlot?: Snippet;"), "\(svelte)")
        #expect(svelte.contains("= $props();"), "\(svelte)")
        #expect(svelte.contains("{#if showIcon}") && svelte.contains("{@render iconSlot?.()}") && svelte.contains("{label}"), "\(svelte)")

        // Tier 2: variant set produces union types, data attributes, and diffed override CSS.
        try await d.build(["type": "component", "name": "Badge", "width": 80, "height": 28, "fill": "#EEEEEE",
                           "autoLayout": ["direction": "row", "padding": 8],
                           "children": [["type": "text", "name": "Label", "text": "New", "fontSize": 12, "color": "#111111"]]])
        var setID = UUID()
        d.user { doc in
            let small = d["Badge"]!.id
            setID = Components.combineAsVariants([small], in: &doc, pageIndex: 0)!
            _ = Components.cloneVariant(small, in: &doc, pageIndex: 0)
            let variants = Components.variants(of: setID, in: doc)
            Components.renameVariantProperty(setID, from: "Property 1", to: "Size", in: &doc)
            Components.setVariantValue(variants[0], "Size", to: "Small", in: &doc)
            Components.setVariantValue(variants[1], "Size", to: "Large", in: &doc)
            doc.nodes[variants[1]]?.fills = [Paint(RGBA(hex: "3366FF")!)]
            doc.nodes[variants[1]]?.autoLayout?.paddingTop = 16
            doc.nodes[variants[1]]?.autoLayout?.paddingBottom = 16
            doc.nodes[variants[1]]?.autoLayout?.paddingLeft = 16
            doc.nodes[variants[1]]?.autoLayout?.paddingRight = 16
        }
        let badgeSvelte = try await d.call("get_code", ["id": .string(setID.uuidString), "framework": "svelte"])
        #expect(badgeSvelte.contains("size?: \"Small\" | \"Large\";"), "\(badgeSvelte)")
        #expect(badgeSvelte.contains("let { size = \"Small\" }: Props = $props();"), "\(badgeSvelte)")
        #expect(badgeSvelte.contains("data-size={size}"), "\(badgeSvelte)")
        #expect(badgeSvelte.contains(".badge[data-size=\"Large\"]"), "\(badgeSvelte)")
        #expect(badgeSvelte.contains("padding: 16px"), "\(badgeSvelte)")
        #expect(badgeSvelte.contains("background: #3366ff"), "\(badgeSvelte)")

        // Hidden boolean-bound layer still emits {#if ...}, and removed fill resets to transparent.
        d.user { doc in
            doc.nodes[leadID]?.isVisible = false
            let variants = Components.variants(of: setID, in: doc)
            doc.nodes[variants[1]]?.fills = []
        }
        let cardHidden = try await d.call("get_code", ["id": d.id("Card"), "framework": "svelte"])
        #expect(cardHidden.contains("showIcon = false") && cardHidden.contains("{#if showIcon}"), "\(cardHidden)")
        let badgeTransparent = try await d.call("get_code", ["id": .string(setID.uuidString), "framework": "svelte"])
        #expect(badgeTransparent.contains("background: transparent"), "\(badgeTransparent)")

        // Unbound layer hidden in a variant emits display: none.
        d.user { doc in
            let variants = Components.variants(of: setID, in: doc)
            if let labelChild = doc.nodes[variants[1]]?.childIDs.first {
                doc.nodes[labelChild]?.isVisible = false
            }
        }
        let badgeHiddenChild = try await d.call("get_code", ["id": .string(setID.uuidString), "framework": "svelte"])
        #expect(badgeHiddenChild.contains("display: none;"), "\(badgeHiddenChild)")

        // Multi-axis variant set scopes selectors by all axes to prevent bleed-through.
        var multiSetID = UUID()
        d.user { doc in
            let v0 = Components.variants(of: setID, in: doc)[0]
            multiSetID = setID
            Components.addVariantProperty(setID, in: &doc)
            Components.renameVariantProperty(setID, from: "Property 2", to: "Tone", in: &doc)
            let v1 = Components.variants(of: setID, in: doc)[1]
            Components.setVariantValue(v0, "Tone", to: "Neutral", in: &doc)
            Components.setVariantValue(v1, "Tone", to: "Accent", in: &doc)
        }
        let multiSvelte = try await d.call("get_code", ["id": .string(multiSetID.uuidString), "framework": "svelte"])
        #expect(multiSvelte.contains("tone?: \"Neutral\" | \"Accent\";"), "\(multiSvelte)")
        #expect(multiSvelte.contains("[data-size=\"Large\"][data-tone=\"Accent\"]"), "\(multiSvelte)")

        // Duplicate sibling names and reserved prop names are disambiguated cleanly.
        try await d.build(["type": "component", "name": "Dup", "width": 120, "height": 40,
                           "autoLayout": ["direction": "row", "gap": 4],
                           "children": [
                               ["type": "text", "name": "Item", "text": "A", "fontSize": 14, "color": "#111111"],
                               ["type": "text", "name": "Item", "text": "B", "fontSize": 14, "color": "#111111"]
                           ]])
        let dupID = d["Dup"]!.id
        d.user { doc in
            Components.createProperty(.text, name: "class", owner: dupID, bindingLayer: doc.nodes[dupID]?.childIDs[0], in: &doc)
            Components.createProperty(.text, name: "eval", owner: dupID, bindingLayer: doc.nodes[dupID]?.childIDs[1], in: &doc)
        }
        let dupSvelte = try await d.call("get_code", ["id": .string(dupID.uuidString), "framework": "svelte"])
        #expect(dupSvelte.contains("classProp?: string;") && dupSvelte.contains("evalProp?: string;"), "\(dupSvelte)")
    }

    @Test func comparisonFindsWhatDiffers() async throws {
        let d = Desk()
        try await d.build(["type": "frame", "name": "S", "x": 40, "y": 40, "width": 300, "height": 200, "fill": "#FFFFFF", "children": [
            ["type": "rectangle", "name": "Blue", "x": 20, "y": 20, "width": 80, "height": 40, "fill": "#3366FF"], ["type": "rectangle", "name": "Grey", "x": 180, "y": 120, "width": 80, "height": 40, "fill": "#999999"]]])
        func shot() throws -> JSONValue {
            let image = try #require(Exporter.image(ids: [d["S"]!.id], document: d.editor.document, scale: 2, background: .white))
            return .string(try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])).base64EncodedString())
        }
        #expect(try await d.call("compare_with_screenshot", ["id": d.id("S"), "data": try shot()]).contains("100.0%"))
        let built = try shot()
        d.user { $0.nodes[d["Blue"]!.id]!.fills = [Paint(RGBA(hex: "FF3366")!)] }
        let out = try await d.content("compare_with_screenshot", ["id": d.id("S"), "data": built])
        let text = out.compactMap { $0["text"]?.stringValue }.joined(separator: "\n")
        #expect(text.contains("1. \"Blue\"") && !text.contains("Grey"), "\(text)")
        #expect(out.contains { $0["type"]?.stringValue == "image" })
    }

    // MARK: The user's side

    @Test func theUserMakesAndKeepsOptions() async throws {
        let d = Desk()
        try await d.build(Self.card)
        let card = d["Card"]!.id
        d.editor.selection = [card]
        d.editor.duplicateAsOption()
        let option = try #require(d.editor.selectedOption)
        d.editor.duplicateAsOption()
        #expect(Exploration.options(of: card, in: d.editor.document).count == 2)
        let title = d.editor.document.nodes[option]!.childIDs[0]
        d.editor.selection = [title]
        #expect(d.editor.optionTargets.count == 2)
        d.editor.update([title], key: "", name: "Edit") { $0.text = "New" }
        d.editor.useSelection(in: card)
        #expect(d.editor.document.nodes[d.editor.document.nodes[card]!.childIDs[0]]?.text == "New")
        d.editor.selection = [option]
        d.editor.keepSelectedOption()
        #expect(d.editor.selection == [card] && d.editor.document.pages[0].rootIDs == [card])
    }

    @Test func theUserRepeatsAChange() async throws {
        let d = Desk()
        try await d.build(Self.cards(3))
        d.editor.selection = [d["Card 2"]!.id]
        d.editor.updateSelection(key: "", name: "Radius") { $0.setCornerRadius(9) }
        d.editor.applyLastChangeToSimilar()
        #expect(d["Card 1"]!.cornerRadius == 9 && d["Card 3"]!.cornerRadius == 9)
        d.editor.applyLastChangeToSimilar()
        #expect(d.editor.notice?.message == "Nothing similar to change")
    }

    @Test func theUserBindsVariables() async throws {
        let d = Desk()
        try await d.call("variables", Self.theme)
        try await d.build(Self.card)
        d.editor.selection = [d["Card"]!.id]
        let surface = d.editor.variables.named("Surface")!, space = d.editor.variables.named("Space/M")!
        d.editor.bindSelection([.fill(0)], to: surface.id)
        d.editor.bindSelection([.cornerRadius], to: space.id)
        #expect(d["Card"]!.cornerRadius == 16)
        let collection = d.editor.variables.collections[0]
        d.editor.setMode(collection.modes[1].id, of: collection.id)
        #expect(d.fill("Card") == "111113" && d.editor.colorEntries.contains { $0.id == surface.id })
        // Setting a colour by hand detaches it.
        d.editor.updateSelection(key: "", name: "Fill") { $0.fills[0].color = .white }
        #expect(d["Card"]!.variable(for: .fill(0)) == nil)
        d.editor.setMode(nil, of: collection.id)
        #expect(d["Card"]!.variableModes == nil)
    }

    @Test func pinsAreClickedOnTheCanvas() async throws {
        let d = Desk()
        try await d.build(Self.card)
        let view = CanvasView(editor: d.editor)
        view.frame = CGRect(x: 0, y: 0, width: 600, height: 400)
        d.editor.commentOnSelection()
        #expect(d.editor.tool == .comment, "with nothing selected it asks where")
        d.editor.selection = [d["Card"]!.id]
        d.editor.commentOnSelection()
        #expect(d.editor.commentDraft?.nodeID == d["Card"]!.id && d.editor.tool == .move)
        d.editor.postComment("  Wider  ")
        d.editor.closeComment()
        let c = d.editor.openComments[0]
        #expect(c.text == "Wider")
        let p = d.editor.camera.toScreen(CGPoint(x: 200, y: 0))
        #expect(view.commentPin(at: CGPoint(x: p.x + 12, y: p.y - 12)) == c.id && view.commentPin(at: CGPoint(x: p.x - 20, y: p.y)) == nil)
        d.editor.setCommentResolved(c.id, true)
        #expect(view.commentPin(at: CGPoint(x: p.x + 12, y: p.y - 12)) == nil)
    }

    @Test func changesReadAsSomeoneWouldSayThem() async throws {
        let d = Desk()
        try await d.build(Self.card)
        try await d.call("drafts", ["action": "start", "name": "Louder"])
        try await d.call("update_nodes", ["updates": [["id": d.id("Title"), "text": "Good evening, everyone", "fontSize": 30], ["id": d.id("Card"), "fill": "#FF0000"]]])
        let changes = d.editor.drafts[0].changes
        let title = ChangeLine.lines(try #require(changes.first { $0.name == "Title" }))
        #expect(title.contains(ChangeLine(label: "Text", from: .text("Hello"), to: .text("Good evening, everyone"))))
        #expect(title.first { $0.label == "Font size" }?.to == .text("30"))
        #expect(title.first { $0.label == "Text" }?.isLong == true && title.first { $0.label == "Font size" }?.isLong == false)
        let card = ChangeLine.lines(try #require(changes.first { $0.name == "Card" }))
        #expect(card == [ChangeLine(label: "Fill", from: .color(.white), to: .color(RGBA(hex: "FF0000")!))])
    }

    // MARK: Libraries and code

    @Test func aLibraryComponentIsFoundTurnedOnAndUsed() async throws {
        let kit = SharedLibraryTests(), root = kit.tempRoot(), lib = SharedLibraryTests.Library()
        defer { try? FileManager.default.removeItem(at: root) }
        lib.editor.perform("Note") { $0.nodes[lib.main]!.usageNote = "One per screen" }
        _ = kit.publish(lib, root: root)
        let d = Desk()
        d.editor.sharedLibraries.catalog = LibraryCatalog(root: root)
        #expect(try await d.call("libraries", ["action": "list"]).contains("Kit"))
        let found = try await d.call("libraries", ["action": "search", "query": "per screen"])
        #expect(found.contains(lib.main.uuidString) && found.contains("One per screen"))
        let button: JSONValue = ["type": "instance", "name": "Buy", "component": .string(lib.main.uuidString)]
        await #expect(throws: AgentError.self) { try await d.build(button) }
        try await d.call("libraries", ["action": "enable", "library": "Kit"])
        try await d.build(button)
        let made = try #require(d["Buy"])
        #expect(made.componentID != nil && d.editor.document.descendants(of: made.id).count == 3)
        #expect(d.editor.document.nodes[made.id]?.width == 120)
        await #expect(throws: AgentError.self) { try await d.call("libraries", ["action": "enable", "library": "Nope"]) }
    }

    @Test func codeSyncListsWhatChangedByItsSourceFile() async throws {
        let root = SharedLibraryTests().tempRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let d = Desk()
        d.editor.versionHistory.root = root
        try await d.build(["type": "component", "name": "Button", "width": 100, "height": 40, "fill": "#0000FF"], Self.card)
        try await d.call("edit_component", ["action": "describe", "component": d.id("Button"), "code": ["path": "src/Button.tsx", "symbol": "Button"]])
        await #expect(throws: AgentError.self) { try await d.call("code_sync", ["action": "changes"]) }
        try await d.call("code_sync", ["action": "mark", "note": "abc123"])
        #expect(try await d.call("code_sync", ["action": "changes"]).contains("hasn't changed"))
        let button = d["Button"]!.id, title = d["Title"]!.id
        d.user { $0.nodes[button]!.fills[0].color = RGBA(hex: "FF0000")!; $0.nodes[title]!.text = "Bye" }
        let list = try JSONDecoder().decode(JSONValue.self, from: Data((try await d.content("code_sync", ["action": "changes"]).first?["text"]?.stringValue ?? "").utf8))
        #expect(list["note"]?.stringValue == "abc123")
        #expect(list["changes"]?["src/Button.tsx (Button)"]?.arrayValue?.count == 1)
        #expect(list["changes"]?["not linked to code"]?.arrayValue?.first?["name"]?.stringValue == "Title")
    }

    // MARK: The server's list

    @Test func everyToolAnswers() async throws {
        let d = Desk()
        for t in AgentGuide.topics { #expect(!AgentGuide.text(t).isEmpty) }
        for name in AgentTools.names.subtracting(["list_documents", "create_document", "open_document"]) {
            do { _ = try await d.call(name, name == "wait_for_user" ? ["timeout": 1] : [:]) } catch let e as AgentError {
                #expect(!e.message.hasPrefix("Unknown tool"), "\(name)")
            }
        }
    }
}
