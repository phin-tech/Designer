import Foundation

/// The tools the agent (MCP) server offers, and their dispatch. Descriptions are written for the
/// model on the other end: they are the only documentation it gets.
enum AgentTools {
    private static func tool(_ name: String, _ title: String, _ description: String,
                             _ properties: [String: JSONValue] = [:], required: [String] = [],
                             readOnly: Bool = false, destructive: Bool = false, idempotent: Bool = false) -> JSONValue {
        var props = properties
        props["document"] = ["type": "string", "description": "Design name, path or id (from list_documents), open or not. Defaults to the front-most open document; when Designer isn't running, to the one you opened or created last."]
        return [
            "name": .string(name),
            "title": .string(title),
            "description": .string(description),
            "inputSchema": [
                "type": "object",
                "properties": .object(props),
                "required": .array(required.map { .string($0) }),
            ],
            "annotations": [
                "title": .string(title),
                "readOnlyHint": .bool(readOnly),
                "destructiveHint": .bool(destructive),
                "idempotentHint": .bool(idempotent || readOnly),
                "openWorldHint": false,
            ],
        ]
    }

    private static let ids: JSONValue = ["type": "array", "items": ["type": "string"], "description": "Layer ids. Defaults to what the user has selected."]
    private static let nodeSpec: JSONValue = [
        "type": "object",
        "description": "A layer: {type, name?, x?, y?, width?, height?, …properties, children?}. See the server instructions or get_guide(\"properties\").",
        "additionalProperties": true,
    ]

    static var definitions: [JSONValue] {
        [
            // MARK: Documents
            tool("list_documents", "List documents",
                 "Lists open Designer documents with their ids, titles, file paths and pages (front-most first; tools default to it), and the saved designs in ~/Documents/Designer that aren't open. Tools work on both: a design that isn't open is read, changed and saved as a file, without opening Designer.",
                 readOnly: true),
            tool("get_document", "Get document overview",
                 "The design brief if there is one, the current page, every page with its top-level frames, the selection, the visible area, prototype flows, variables, open comments, and counts of styles and components. Start here.",
                 readOnly: true),
            tool("create_document", "New document", "Makes a new, empty design and returns its id. It opens in a window if Designer is running; otherwise it is only a file in ~/Documents/Designer.",
                 ["name": ["type": "string", "description": "The file's name, e.g. \"Login screen\"."],
                  "show": ["type": "boolean", "description": "true opens it for the user, starting Designer if it isn't running: only when they want to see it. false never opens a window."]]),
            tool("open_document", "Open document",
                 "Opens a .design file: one listed by list_documents, or any file in ~/Documents/Designer or ~/Downloads. Not needed before working on a design: every tool takes one as \"document\". It opens in a window if Designer is running; otherwise only for you.",
                 ["path": ["type": "string", "description": "Path or name."],
                  "show": ["type": "boolean", "description": "true shows it to the user, starting Designer if it isn't running: only when they want to see it."]], required: ["path"]),
            tool("save_document", "Save document",
                 "Saves the document. An untitled one shows the Save dialog for the user to pick a place."),

            // MARK: Reading
            tool("get_tree", "Get layer tree",
                 "A compact outline of the layer tree, one layer per line: type, name, [id], position and size (x,y relative to the parent frame), auto layout, fills, text and flags. Cheaper than get_nodes; use it to find ids and check structure after edits.",
                 [
                    "root": ["type": "string", "description": "A layer id to outline from. Defaults to the whole page."],
                    "page": ["type": "string", "description": "Page id or name. Defaults to the current page."],
                    "depth": ["type": "integer", "description": "Levels to show below the root. Defaults to 8."],
                 ], readOnly: true),
            tool("get_nodes", "Get layers",
                 "Full properties of layers as JSON, in the same shape update_nodes and create_nodes accept. Defaults (no shadow, opacity 1, …) are left out.",
                 ["ids": ids, "depth": ["type": "integer", "description": "Levels of children to include in full. Defaults to 0 (children listed by id)."]],
                 readOnly: true),
            tool("find_nodes", "Find layers",
                 "Finds layers by name or text content (case-insensitive substring) and/or type. Returns ids, names, types and their path in the tree.",
                 [
                    "query": ["type": "string"],
                    "types": ["type": "array", "items": ["type": "string", "enum": .array(LayerTypeFilter.allCases.map { .string($0.rawValue) })]],
                    "allPages": ["type": "boolean", "description": "Search every page. Defaults to the current page."],
                    "limit": ["type": "integer", "description": "Defaults to 100."],
                 ], readOnly: true),
            tool("get_screenshot", "Screenshot",
                 "Renders layers (or the whole current page) to a PNG you can look at. Use it to check your work visually after changes.",
                 [
                    "ids": ["type": "array", "items": ["type": "string"], "description": "Layers to render. Defaults to the selection, or the whole page when nothing is selected."],
                    "page": ["type": "string", "description": "Render this whole page instead."],
                    "scale": ["type": "number", "description": "Pixels per point. Defaults to 1 (2 for small layers); lowered to fit maxSize."],
                    "maxSize": ["type": "integer", "description": "Longest side in pixels. Defaults to 1568."],
                 ], readOnly: true),
            tool("export", "Export",
                 "Exports layers as PNG, JPG, HEIC, TIFF, PDF or SVG. Without a path, SVG comes back as text and pictures as images. With a path the file is written there (paths under ~/Documents/Designer or ~/Downloads); a folder path writes one file per layer named after it.",
                 [
                    "ids": ids,
                    "format": ["type": "string", "enum": .array(ExportFormat.allCases.map { .string($0.rawValue) })],
                    "scale": ["type": "number", "description": "Defaults to 1."],
                    "path": ["type": "string", "description": "A file or folder, e.g. ~/Documents/Designer/Exports/icons/."],
                 ], required: ["format"], readOnly: true),
            tool("get_changes", "See what others changed",
                 "What the user (or another agent) changed in the document since you last asked: layers, pages and styles added, removed or changed, with each property's value before and after. Your own edits aren't listed. Edits to layers you made are feedback: carry the same change over to similar work. Reading the list clears it.",
                 readOnly: true),
            tool("check_design", "Check design",
                 "Looks for mistakes that are hard to see in a screenshot: text cut off or outside its frame, children overflowing auto layout, overlapping text or frames, low contrast (WCAG AA), layers a point or two out of line, spacing off the file's 4-pt steps, and colours that match or nearly match a style without using it. Editing tools already report new problems in what they changed; use this for a whole screen or page.",
                 [
                    "ids": ["type": "array", "items": ["type": "string"], "description": "Layers to check, with everything in them. Defaults to the user's selection, or the whole current page."],
                    "page": ["type": "string", "description": "Check this whole page instead."],
                    "limit": ["type": "integer", "description": "Most lines to list. Defaults to 40."],
                 ], readOnly: true),
            tool("get_styles", "Get styles",
                 "The document's colour, text and effect styles with their ids and values. Prefer applying these over raw values.",
                 readOnly: true),
            tool("get_components", "Get components",
                 "Main components and component sets (variants) with their ids, when to use them, the code they are built from, variant properties and values, and component properties. Use the ids with create_nodes {type: \"instance\"}.",
                 readOnly: true),

            // MARK: Writing
            tool("create_nodes", "Create layers",
                 "Creates layers from nested specs in one undoable step: whole screens at once. Types: frame, component, group, rectangle, ellipse, polygon, star, line, arrow, vector (pathData), text, image (data/src), svg (markup), instance (component). Children's x/y are relative to their parent frame; in an auto-layout frame they're placed for you. Top-level layers without x/y go to the right of existing content. Returns the new ids. All or nothing: an error leaves the document unchanged.",
                 [
                    "nodes": ["type": "array", "items": nodeSpec],
                    "parent": ["type": "string", "description": "A frame or group to add to. Defaults to the page."],
                    "index": ["type": "integer", "description": "Position among the parent's children, 0 = bottom. Defaults to the top."],
                    "page": ["type": "string", "description": "Page id or name when adding to a page. Defaults to the current page."],
                    "select": ["type": "boolean", "description": "Select the new layers in the user's window, turning to their page. Defaults to false."],
                 ], required: ["nodes"]),
            tool("update_nodes", "Update layers",
                 "Changes properties of layers in one undoable step. Each update is {id, …properties}; give only what changes. Nested objects merge (autoLayout: {gap: 8} keeps the padding); arrays such as fills replace. null resets a property. Or pass ids plus properties to change many layers the same way. All or nothing.",
                 [
                    "updates": ["type": "array", "items": ["type": "object", "additionalProperties": true]],
                    "ids": ["type": "array", "items": ["type": "string"]],
                    "properties": ["type": "object", "additionalProperties": true, "description": "Applied to every layer in ids."],
                 ], idempotent: true),
            tool("delete_nodes", "Delete layers", "Deletes layers and everything in them. Undoable.",
                 ["ids": ids], destructive: true),
            tool("move_nodes", "Move layers in the tree",
                 "Moves layers into another frame or group, to the page's top level, or to another page, keeping where they are on the page (except in auto layout, which places them). Use update_nodes x/y to move on the canvas.",
                 [
                    "ids": ["type": "array", "items": ["type": "string"]],
                    "parent": ["type": "string", "description": "The new parent's id. Omit (or null) for the page's top level."],
                    "index": ["type": "integer", "description": "Position among the new siblings, 0 = bottom. Defaults to the top."],
                    "page": ["type": "string", "description": "Move to this page (top level)."],
                 ], required: ["ids"]),
            tool("duplicate_nodes", "Duplicate layers",
                 "Duplicates layers the way ⌘D does (instances stay linked, copies sit beside or on top of the originals) . Returns the copies' ids.",
                 ["ids": ids]),
            tool("run_command", "Run command",
                 "Runs one of Designer's menu commands on layers, exactly as the user would: grouping, booleans, auto layout, components, masks, alignment, ordering, flipping, zoom and Present. Acts on ids (defaults to the user's selection) and returns the resulting selection, e.g. the new group or component. The user's own selection and page don't change, except for zoom and view commands, which act on their window.",
                 [
                    "command": ["type": "string", "enum": .array(AgentCommands.all.map { .string($0) })],
                    "ids": ids,
                 ], required: ["command"]),
            tool("select_nodes", "Select layers",
                 "Selects layers in the window (switching page if needed), so the user sees what you mean. zoom: true also zooms the canvas to them.",
                 ["ids": ["type": "array", "items": ["type": "string"]], "zoom": ["type": "boolean"]], required: ["ids"], idempotent: true),
            tool("undo", "Undo", "Undoes your own last steps in this document, even if the user has worked on since; their edits stay. Refused where it would delete something they changed.",
                 ["steps": ["type": "integer", "description": "Defaults to 1."]]),
            tool("redo", "Redo", "Redoes steps you undid.", ["steps": ["type": "integer", "description": "Defaults to 1."]]),
            tool("manage_pages", "Manage pages",
                 "Adds, renames, deletes or duplicates a page, sets its background colour, or (select) turns the user's window to it. New pages open in the background: pass their id as page to create_nodes.",
                 [
                    "action": ["type": "string", "enum": ["create", "rename", "delete", "duplicate", "select", "set_background"]],
                    "page": ["type": "string", "description": "Page id or name (not needed for create)."],
                    "name": ["type": "string"],
                    "color": ["type": "string", "description": "#RRGGBB for set_background."],
                 ], required: ["action"]),

            // MARK: Styles and components
            tool("set_style", "Create or update style",
                 "Creates a shared style, or updates one when id is given; layers using it update everywhere. color: {color}. text: {fontFamily, fontSize, weight, lineHeight, letterSpacing, paragraphSpacing, textCase}. effect: {shadows, layerBlur, backgroundBlur}. Returns the style id.",
                 [
                    "kind": ["type": "string", "enum": ["color", "text", "effect"]],
                    "id": ["type": "string"],
                    "name": ["type": "string", "description": "Use / to group, e.g. \"Brand/Primary\"."],
                    "value": ["type": "object", "additionalProperties": true],
                 ], required: ["kind"]),
            tool("delete_style", "Delete style", "Deletes a style. Layers keep its look but stop following it.",
                 ["id": ["type": "string"]], required: ["id"], destructive: true),
            tool("apply_style", "Apply style",
                 "Links layers to a style: a colour style to a fill (or stroke), a text style to text layers, an effect style to any layer. detach: true unlinks instead.",
                 [
                    "style": ["type": "string", "description": "Style id or name."],
                    "ids": ids,
                    "target": ["type": "string", "enum": ["fill", "stroke"], "description": "For colour styles. Defaults to fill."],
                    "index": ["type": "integer", "description": "Which fill or stroke. Defaults to 0."],
                    "detach": ["type": "boolean"],
                 ]),
            tool("edit_component", "Edit component",
                 "Variant and component property definitions. Actions: add_variant_property {set, name}, rename_variant_property {set, from, to}, remove_variant_property {set, name}, set_variant_values {variant, values}, add_variant {set, values}, create_property {component, kind (boolean|text|instanceSwap), name, default, layer?}, update_property {component, property, name?, default?}, delete_property {component, property}, describe {component, usage? (when to use it and when not), code? ({path, symbol} of its source, or null)}, bind {layer, property|null}. Combine variants with run_command combine_as_variants.",
                 [
                    "action": ["type": "string", "enum": ["add_variant_property", "rename_variant_property", "remove_variant_property", "set_variant_values", "add_variant", "create_property", "update_property", "delete_property", "bind", "describe"]],
                    "usage": ["type": "string"],
                    "code": ["type": ["object", "null"], "properties": ["path": ["type": "string"], "symbol": ["type": "string"]]],
                    "set": ["type": "string"], "variant": ["type": "string"], "component": ["type": "string"],
                    "property": ["type": ["string", "null"]], "layer": ["type": "string"],
                    "name": ["type": "string"], "from": ["type": "string"], "to": ["type": "string"],
                    "kind": ["type": "string", "enum": ["boolean", "text", "instanceSwap"]],
                    "default": ["type": ["string", "boolean"]],
                    "values": ["type": "object", "additionalProperties": ["type": "string"]],
                 ], required: ["action"]),
            tool("set_instance", "Configure instance",
                 "Sets an instance's variant (by property name → value) and component properties (by name or id → value), swaps it to another component, resets what it changes, pushes that to its main component, or detaches it.",
                 [
                    "instance": ["type": "string"],
                    "variant": ["type": "object", "additionalProperties": ["type": "string"]],
                    "properties": ["type": "object", "additionalProperties": true],
                    "swapTo": ["type": "string", "description": "Component id."],
                    "reset": ["type": "array", "items": ["type": "string", "enum": .array(OverrideKey.allCases.map { .string($0.rawValue) })],
                              "description": "Overrides to put back to the main's, in the whole instance."],
                    "resetOverrides": ["type": "boolean", "description": "Puts all of them back, and the instance's size."],
                    "push": ["type": "boolean", "description": "Makes the instance's overrides its main component's own, so every instance gets them."],
                    "detach": ["type": "boolean"],
                 ], required: ["instance"]),
            tool("replace_text", "Find and replace text",
                 "Replaces text inside text layers, keeping each layer's styling. Returns how many were replaced.",
                 [
                    "find": ["type": "string"], "replace": ["type": "string"],
                    "matchCase": ["type": "boolean"], "wholeWord": ["type": "boolean"], "allPages": ["type": "boolean"],
                 ], required: ["find", "replace"]),
            tool("versions", "Version history",
                 "Lists saved versions, saves a named version (a checkpoint you can return to), or restores one (undoable).",
                 [
                    "action": ["type": "string", "enum": ["list", "save", "restore"]],
                    "name": ["type": "string"], "id": ["type": "string"],
                 ], required: ["action"]),

            // MARK: Design system
            tool("variables", "Variables",
                 "Named colours and numbers (spacing, radius, font size) with a value per mode, such as Light and Dark. Layers follow one when a property is set to \"$Name\" (fill:\"$Surface\", gap:\"$Space/M\"), and take the mode of the nearest layer around them that sets one with modes:{Theme:\"Dark\"}. Prefer them over raw values. Actions: list; set {variables:[{name, value | values:{Light:…, Dark:…}, note?, collection?, rename?}]} makes or changes, and a value can be another variable (\"$Gray/50\"); set_modes {collection, modes:[names, default first]}; set_page_mode {page?, modes:{collection:mode}}; delete {names | collection}; from_styles turns colour styles into variables; export {format: css|swift|json}; import {css} reads custom properties, with .dark and prefers-color-scheme as modes.",
                 [
                    "action": ["type": "string", "enum": ["list", "set", "set_modes", "set_page_mode", "delete", "from_styles", "export", "import"]],
                    "variables": ["type": "array", "items": ["type": "object", "additionalProperties": true]],
                    "collection": ["type": "string"], "names": ["type": "array", "items": ["type": "string"]],
                    "modes": ["description": "Mode names, or for set_page_mode {collection: mode or null}."],
                    "page": ["type": "string"], "format": ["type": "string", "enum": ["css", "swift", "json"]], "css": ["type": "string"],
                 ], required: ["action"]),
            tool("set_brief", "Set design brief",
                 "Writes the document's design brief, which every agent reads first: who it is for, the tone, rules to keep (e.g. \"one primary button per screen\"). Short. Change it only when the user asks or agrees; read the current one with get_document and send the whole text.",
                 ["text": ["type": "string", "description": "Empty removes it."]], required: ["text"], idempotent: true),
            tool("libraries", "Shared libraries",
                 "Components and styles published from other documents. list; search {query} finds components in all of them, with usage notes and ids for create_nodes {type:\"instance\"}; enable / disable {library} for this document.",
                 ["action": ["type": "string", "enum": ["list", "search", "enable", "disable"]], "query": ["type": "string"], "library": ["type": "string", "description": "Id or name."]],
                 required: ["action"]),

            // MARK: Working with the user
            tool("drafts", "Drafts",
                 "Propose changes instead of making them. start {name, comment?}: from then on your edits, screenshots and reads are of a draft beside the document. submit {note} hands it to the user, who sees before and after and accepts, discards or asks for changes. open {draft} returns to one, discard, list. Use a draft for anything the user should decide on: a redesign, an answer to a comment, a change to a component used in many places.",
                 [
                    "action": ["type": "string", "enum": ["start", "submit", "open", "discard", "list"]],
                    "name": ["type": "string", "description": "What it proposes, in a few words."],
                    "note": ["type": "string", "description": "For the user: what changed and why, in a sentence or two."],
                    "draft": ["type": "string"], "comment": ["type": "string", "description": "The comment it answers; accepting the draft resolves it."],
                 ], required: ["action"]),
            tool("comments", "Comments",
                 "Notes pinned to layers. The user's open comments are tasks for you: list, look at the layer, fix it in a draft started with that comment, submit. reply {comment, text} to ask something; resolve {comment, text?} when you did it directly; add {text, id?, x?, y?} to point something out.",
                 [
                    "action": ["type": "string", "enum": ["list", "add", "reply", "resolve"]],
                    "comment": ["type": "string"], "text": ["type": "string"], "id": ["type": "string", "description": "The layer a new comment is about."],
                    "x": ["type": "number", "description": "From the layer's left edge (or on the page)."], "y": ["type": "number"], "page": ["type": "string"],
                    "resolved": ["type": "boolean", "description": "List resolved ones too."],
                 ], required: ["action"]),
            tool("wait_for_user", "Wait for the user",
                 "Waits until the user comments, replies, or decides on a draft, and returns what they said. The user sees that an agent is listening. Use it for the decision on a draft or the answer to a question, then finish; go on waiting after that only if the user asked you to keep listening. Returns empty-handed after the timeout. Not needed if you subscribed to the user.feedback event.",
                 ["timeout": ["type": "number", "description": "Seconds, up to 600. Defaults to 50, which every client allows."]], readOnly: true),
            tool("explore", "Explore directions",
                 "Several directions for one design side by side. start {id, options:[\"Calm\", \"Bold\"]} puts a copy per option next to the original for you to redesign. take {layer, into, replacing?} copies a part of one option into another, over the layer in the same role: \"the header of A with the list of B\". keep {option} puts it in the original's place and removes the rest; discard {option}; list. Let the user choose before you keep.",
                 [
                    "action": ["type": "string", "enum": ["start", "list", "take", "keep", "discard"]],
                    "id": ["type": "string"], "options": ["type": "array", "items": ["type": "string"], "description": "A name for each direction."],
                    "option": ["type": "string"], "layer": ["type": "string"], "into": ["type": "string"], "replacing": ["type": "string"],
                 ], required: ["action"]),
            tool("apply_to_similar", "Apply to similar layers",
                 "Repeats an edit on everything like it: edit one card, then call this for the rest of the list. Without arguments it takes the last edit, the user's or yours. Values that were different before stay. With id and properties it copies those properties of that layer to its counterparts, whatever they had.",
                 [
                    "id": ["type": "string"], "properties": ["type": "array", "items": ["type": "string"], "description": "E.g. [\"fill\", \"cornerRadius\", \"autoLayout\"]."],
                    "dryRun": ["type": "boolean", "description": "Only say what would change."],
                 ]),
            tool("stress_test", "Stress-test a design",
                 "Tries a design with what real use brings and shows only what breaks: text twice as long, a longer language, larger text, empty lists and missing pictures, dark mode, a narrow screen. Works on a copy. Run it before calling a screen done.",
                 [
                    "id": ["type": "string", "description": "A screen or component. Defaults to the user's selection."],
                    "cases": ["type": "array", "items": ["type": "string", "enum": .array(StressTest.Case.allCases.map { .string($0.rawValue) })]],
                    "screenshots": ["type": "boolean", "description": "Show the cases that break. Defaults to true."],
                 ], readOnly: true),

            // MARK: Code
            tool("get_code", "Get code",
                 "A layer as React with CSS, Svelte 5, or SwiftUI: a starting point with the exact values. Components linked to source (edit_component describe) come out as uses of that source, variables and styles as the names variables export gives them.",
                 ["id": ["type": "string", "description": "Defaults to the user's selection."], "framework": ["type": "string", "enum": ["react", "svelte", "swiftui"]]], readOnly: true),
            tool("compare_with_screenshot", "Compare with the running app",
                 "Lays a screenshot of the built screen over the design and lists where they differ, largest first, with the layer each is about and a side-by-side picture. The screenshot should show the same content as the frame.",
                 [
                    "id": ["type": "string", "description": "The frame it was built from. Defaults to the user's selection."],
                    "src": ["type": "string", "description": "A picture in ~/Downloads or ~/Documents/Designer."], "data": ["type": "string", "description": "The picture as base64, from anywhere."],
                    "scale": ["type": "number", "description": "The screenshot's pixels per point. Defaults to matching the frame's width."],
                 ], readOnly: true),
            tool("code_sync", "Design and code in sync",
                 "mark {note?} when design and code agree. changes lists what the design does differently since, grouped by the source file its component is linked to, so you know what to change in the code.",
                 ["action": ["type": "string", "enum": ["mark", "changes"]], "note": ["type": "string", "description": "E.g. the commit."]], required: ["action"]),

            // MARK: Scripting and help
            tool("run_script", "Run script",
                 "Runs JavaScript with a `designer` object whose methods are these tools (designer.getTree({}), designer.createNodes({nodes}), designer.updateNodes({updates}), …), taking and returning plain objects. For loops, computed layouts and bulk edits in one call. All changes are one undo step. Return a value or console.log to report back. See get_guide(\"scripting\").",
                 ["code": ["type": "string"]], required: ["code"]),
            tool("get_guide", "Get guide",
                 "Reference for agents: properties (every layer property and shorthand), layout (auto layout and constraints), components, prototyping, scripting, workflow, teamwork (drafts, comments, options), variables, code (designing with and for a codebase).",
                 ["topic": ["type": "string", "enum": .array(AgentGuide.topics.map { .string($0) })]], required: ["topic"], readOnly: true),
        ]
    }

    static let names: Set<String> = Set(definitions.compactMap { $0["name"]?.stringValue })
    static let readOnlyNames: Set<String> = Set(definitions.compactMap {
        $0["annotations"]?["readOnlyHint"]?.boolValue == true ? $0["name"]?.stringValue : nil
    })

    /// Runs a tool for an agent. Returns MCP content blocks.
    static func call(_ name: String, _ args: AgentArguments, as agent: AgentParticipant = AgentParticipant()) async throws -> [JSONValue] {
        try Task.checkCancellation()
        if AgentHeadless.isAlone, name != "get_guide", !AgentPreferences.isEnabled {
            throw AgentError("The user turned agents off in Designer ▸ Settings ▸ Agents, so designs can't be read or changed. Ask them to turn on \"Allow AI agents\".")
        }
        if name == "list_documents" { return AgentHandlers.listDocuments() }
        if name == "create_document" { return try await AgentHandlers.createDocument(args) }
        if name == "open_document" { return try await AgentHandlers.openDocument(args) }
        if name == "get_guide" { return [.text(AgentGuide.text(args.optionalString("topic") ?? "workflow"))] }
        let reference = args.optionalString("document")
        if let file = try AgentHeadless.file(for: reference) { return try await AgentHeadless.call(name, args, at: file, as: agent) }
        let editor = try await AgentWorkspace.shared.resolve(reference)
        return try await call(name, args, on: editor, as: agent)
    }

    static func call(_ name: String, _ args: AgentArguments, on editor: Editor, as agent: AgentParticipant) async throws -> [JSONValue] {
        agent.catchUp(editor)
        let state = agent.state(for: editor)
        // Waiting for the user isn't work.
        if name == "wait_for_user" { editor.presence.left(agent.id) } else { editor.presence.began(agent) }
        defer { editor.presence.ended(agent.id) }
        var reply = try await run(name, args, editor, agent)
        if let news = state.others.notice() { reply.append(.text(news)) }
        // An agent that stopped waiting for this reply hasn't heard anything.
        guard !Task.isCancelled else { return reply }
        return reply + state.takeNews(in: editor, for: agent).map { .text($0) }
    }

    /// What a tool with several actions does without changing anything.
    private static let readingActions: [String: Set<String>] = [
        "comments": ["list"], "variables": ["list", "export"], "libraries": ["list", "search"], "explore": ["list"],
    ]

    private static func run(_ name: String, _ args: AgentArguments, _ editor: Editor, _ agent: AgentParticipant) async throws -> [JSONValue] {
        // Between an agent and the user, or about the window: these are never about a draft's contents.
        switch name {
        case "drafts": return try AgentHandlers.drafts(args, on: editor, as: agent)
        case "wait_for_user": return try await AgentHandlers.wait(args, on: editor, as: agent)
        case "comments":
            if args.optionalString("action") == "list" { return try AgentHandlers(editor: editor).comments(args, as: agent) }
            return try await agent.edit(editor) { try $0.comments(args, as: agent) }
        case "code_sync": return try await AgentHandlers.codeSync(args, on: editor, as: agent)
        case "get_changes": return AgentHandlers(editor: editor).getChanges(agent.state(for: editor))
        case "select_nodes": return try AgentHandlers(editor: editor).selectNodes(args)
        case "save_document": return AgentHandlers(editor: editor).saveDocument()
        case "versions":
            let restores = args.optionalString("action") == "restore"
            if restores { try await AgentParticipant.waitForUser(editor) }
            let reply = try await AgentHandlers(editor: editor).versions(args)
            if restores { agent.absorb(editor) }
            return reply
        case "run_command" where AgentCommands.viewing.contains(args.optionalString("command") ?? ""):
            return try AgentHandlers(editor: editor).runCommand(args)
        default: break
        }
        let isReading = readOnlyNames.contains(name) || readingActions[name]?.contains(args.optionalString("action") ?? "") == true
        if !isReading { try agent.state(for: editor).refuseIfLost() }
        let editor = agent.workplace(editor)
        let h = AgentHandlers(editor: editor)
        func direct() throws -> [JSONValue] {
            guard let content = try dispatch(name, args, h) else { throw AgentError("Unknown tool \(name).") }
            return content
        }
        switch name {
        case "undo", "redo": return try await agent.undo(editor, steps: args.int("steps", default: 1), redo: name == "redo")
        case "run_script": return try await AgentScript.run(args.string("code"), editor: editor, as: agent)
        // Worked out in the background: the user may be working while an agent looks.
        case "get_screenshot", "export", "check_design", "stress_test", "get_code", "compare_with_screenshot":
            let work = switch name {
            case "export": try h.export(args)
            case "check_design": try h.checkDesign(args)
            case "stress_test": try h.stressTest(args)
            case "get_code": try h.getCode(args)
            case "compare_with_screenshot": try h.compareWithScreenshot(args)
            default: try h.screenshot(args)
            }
            return try await Task.detached(priority: .userInitiated) { try work() }.value
        default:
            if isReading { return try direct() }
            return try await agent.edit(editor) { h in
                guard let content = try dispatch(name, args, h) else { throw AgentError("Unknown tool \(name).") }
                return content
            }
        }
    }

    /// Tools that run synchronously against one document (and so can be called from scripts).
    static func dispatch(_ name: String, _ args: AgentArguments, _ h: AgentHandlers) throws -> [JSONValue]? {
        switch name {
        case "get_guide": return [.text(AgentGuide.text(args.optionalString("topic") ?? "workflow"))]
        case "get_document": return h.getDocument()
        case "save_document": return h.saveDocument()
        case "get_tree": return try h.getTree(args)
        case "get_nodes": return try h.getNodes(args)
        case "find_nodes": return h.findNodes(args)
        case "get_screenshot": return try h.screenshot(args)()
        case "export": return try h.export(args)()
        case "check_design": return try h.checkDesign(args)()
        case "stress_test": return try h.stressTest(args)()
        case "get_code": return try h.getCode(args)()
        case "compare_with_screenshot": return try h.compareWithScreenshot(args)()
        case "explore": return try h.explore(args)
        case "apply_to_similar": return try h.applyToSimilar(args)
        case "variables": return try h.variables(args)
        case "set_brief": return try h.setBrief(args)
        case "libraries": return try h.libraries(args)
        case "get_styles": return h.getStyles()
        case "get_components": return h.getComponents()
        case "create_nodes": return try h.createNodes(args)
        case "update_nodes": return try h.updateNodes(args)
        case "delete_nodes": return try h.deleteNodes(args)
        case "move_nodes": return try h.moveNodes(args)
        case "duplicate_nodes": return try h.duplicateNodes(args)
        case "run_command": return try h.runCommand(args)
        case "select_nodes": return try h.selectNodes(args)
        case "manage_pages": return try h.managePages(args)
        case "set_style": return try h.setStyle(args)
        case "delete_style": return try h.deleteStyle(args)
        case "apply_style": return try h.applyStyle(args)
        case "edit_component": return try h.editComponent(args)
        case "set_instance": return try h.setInstance(args)
        case "replace_text": return try h.replaceText(args)
        default: return nil
        }
    }
}

nonisolated extension JSONValue {
    static func text(_ s: String) -> JSONValue { ["type": "text", "text": .string(s)] }
    static func json(_ v: JSONValue) -> JSONValue { .text(v.compactString) }
    static func image(_ png: Data, mimeType: String = "image/png") -> JSONValue {
        ["type": "image", "data": .string(png.base64EncodedString()), "mimeType": .string(mimeType)]
    }
}
