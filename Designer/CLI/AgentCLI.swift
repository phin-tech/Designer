import AppKit
import Darwin
import Foundation

/// `designer …`: Designer's tools as commands. One command is one tool call. While Designer is
/// running it goes to the app, so the user sees it happen; otherwise this process works on the
/// file (see AgentHeadless) and exits. Commands, flags and help all come from `AgentTools`, so
/// they can't fall behind the tools.
@MainActor
enum AgentCLI {
    nonisolated static let argument = "cli"
    nonisolated static var isRequested: Bool { CommandLine.arguments.dropFirst().first == argument }

    enum Status: Int32 {
        case done = 0
        /// The tool answered with an error.
        case failed = 1
        /// The command was written wrong; nothing ran.
        case usage = 2
        /// Designer couldn't be reached, or quit.
        case unavailable = 3
    }

    nonisolated struct Usage: Error { let message: String; init(_ message: String) { self.message = message } }

    nonisolated static func run() -> Never {
        let arguments = Array(CommandLine.arguments.dropFirst(2))
        if arguments.first == "mcp" { AgentRelay.run() }
        Task { @MainActor in exit(await main(arguments).rawValue) }
        while true { RunLoop.main.run(mode: .default, before: .distantFuture) }
    }

    private static func main(_ arguments: [String]) async -> Status {
        do {
            switch try parse(arguments, read: Input.read) {
            case .print(let text):
                write(text, to: STDOUT_FILENO)
                return .done
            case .call(let call): return await perform(call)
            }
        } catch let error as Usage {
            write("designer: \(error.message)", to: STDERR_FILENO)
            return .usage
        } catch {
            write("designer: \(error.localizedDescription)", to: STDERR_FILENO)
            return .failed
        }
    }

    // MARK: Commands

    /// A command, the tool it calls, and what its bare words mean, in order. The last takes all
    /// that are left if it is a list. Every tool that isn't here goes by its own name.
    struct Command {
        var name: String, tool: String
        var words: [String] = []
        var fixed: [String: JSONValue] = [:]
        var summary: String?
    }

    static let commands: [Command] = [
        Command(name: "list", tool: "list_documents", summary: "Designs, open and saved"),
        Command(name: "new", tool: "create_document", words: ["name"], fixed: ["show": false], summary: "Make an empty design (a file; --show opens it)"),
        Command(name: "open", tool: "open_document", words: ["path"], fixed: ["show": true], summary: "Show a design in Designer, starting the app"),
        Command(name: "info", tool: "get_document", words: ["document"], summary: "Brief, pages, frames, styles and comments"),
        Command(name: "tree", tool: "get_tree", words: ["document", "root"], summary: "The layers with their ids"),
        Command(name: "nodes", tool: "get_nodes", words: ["document", "ids"], summary: "Every property of layers"),
        Command(name: "find", tool: "find_nodes", words: ["document", "query"], summary: "Find layers by name or text"),
        Command(name: "screenshot", tool: "get_screenshot", words: ["document", "ids"], summary: "A PNG of layers or the page"),
        Command(name: "export", tool: "export", words: ["document", "ids"], summary: "PNG, JPG, HEIC, TIFF, PDF or SVG"),
        Command(name: "create", tool: "create_nodes", words: ["document", "nodes"], summary: "Create layers from JSON"),
        Command(name: "update", tool: "update_nodes", words: ["document", "updates"], summary: "Change layers"),
        Command(name: "delete", tool: "delete_nodes", words: ["document", "ids"], summary: "Delete layers"),
        Command(name: "move", tool: "move_nodes", words: ["document", "ids"], summary: "Move layers in the tree"),
        Command(name: "duplicate", tool: "duplicate_nodes", words: ["document", "ids"], summary: "Duplicate layers"),
        Command(name: "run", tool: "run_command", words: ["document", "command", "ids"], summary: "A menu command: group, align, create_component…"),
        Command(name: "script", tool: "run_script", words: ["document", "code"], summary: "JavaScript over all of these tools"),
        Command(name: "undo", tool: "undo", words: ["document", "steps"], summary: "Take back your own last steps"),
        Command(name: "redo", tool: "redo", words: ["document", "steps"], summary: "Redo them"),
        Command(name: "pages", tool: "manage_pages", words: ["document", "action", "page"], summary: "Add, rename, delete or duplicate pages"),
        Command(name: "replace-text", tool: "replace_text", words: ["document", "find", "replace"], summary: "Find and replace text"),
        Command(name: "styles", tool: "get_styles", words: ["document"], summary: "Colour, text and effect styles"),
        Command(name: "set-style", tool: "set_style", words: ["document", "kind", "name"], summary: "Make or change a style"),
        Command(name: "apply-style", tool: "apply_style", words: ["document", "style", "ids"], summary: "Use a style on layers"),
        Command(name: "delete-style", tool: "delete_style", words: ["document", "id"]),
        Command(name: "variables", tool: "variables", words: ["document", "action"], summary: "Colours and numbers with modes"),
        Command(name: "components", tool: "get_components", words: ["document"], summary: "Main components and variants"),
        Command(name: "edit-component", tool: "edit_component", words: ["document", "action"], summary: "Variants and component properties"),
        Command(name: "set-instance", tool: "set_instance", words: ["document", "instance"], summary: "Change an instance's variant, text or parts"),
        Command(name: "libraries", tool: "libraries", words: ["document", "action"], summary: "Shared components and styles"),
        Command(name: "brief", tool: "set_brief", words: ["document", "text"], summary: "Write the design brief"),
        Command(name: "check", tool: "check_design", words: ["document", "ids"], summary: "Find cut-off text, low contrast, misalignment…"),
        Command(name: "stress", tool: "stress_test", words: ["document", "id"], summary: "Try long text, dark mode, narrow screens…"),
        Command(name: "code", tool: "get_code", words: ["document", "id"], summary: "A layer as React, Svelte or SwiftUI"),
        Command(name: "compare", tool: "compare_with_screenshot", words: ["document", "id", "src"], summary: "Compare with a picture of the built screen"),
        Command(name: "code-sync", tool: "code_sync", words: ["document", "action"], summary: "What changed since design and code agreed"),
        Command(name: "versions", tool: "versions", words: ["document", "action", "id"], summary: "List, save or restore versions"),
        Command(name: "comments", tool: "comments", words: ["document", "action", "comment"], summary: "Read, add, answer and resolve comments"),
        Command(name: "explore", tool: "explore", words: ["document", "action", "id"], summary: "Several directions side by side"),
        Command(name: "apply-to-similar", tool: "apply_to_similar", words: ["document", "id"], summary: "Repeat an edit on layers like it"),
        Command(name: "drafts", tool: "drafts", words: ["document", "action"], summary: "Propose changes (while the design is open)"),
        Command(name: "changes", tool: "get_changes", words: ["document"], summary: "What the user changed (while it is open)"),
        Command(name: "select", tool: "select_nodes", words: ["document", "ids"], summary: "Select layers for the user (while it is open)"),
        Command(name: "wait", tool: "wait_for_user", words: ["document"], summary: "Wait for the user's answer (while it is open)"),
        Command(name: "save", tool: "save_document", words: ["document"]),
        Command(name: "guide", tool: "get_guide", words: ["topic"], summary: "Reference: \(AgentGuide.topics.joined(separator: ", "))"),
    ]

    /// How `designer help` lays the commands out. The ones left out are found with `help <command>`.
    static let groups: [(title: String, names: [String])] = [
        ("Designs", ["list", "new", "open", "info", "brief", "pages", "versions"]),
        ("Look", ["tree", "find", "nodes", "screenshot", "changes"]),
        ("Draw", ["create", "update", "delete", "move", "duplicate", "replace-text", "run", "script", "undo", "redo"]),
        ("Reuse", ["styles", "set-style", "apply-style", "variables", "components", "edit-component", "set-instance", "apply-to-similar", "libraries"]),
        ("Judge", ["check", "stress", "compare"]),
        ("Hand over", ["export", "code", "code-sync"]),
        ("With the user", ["explore", "comments", "drafts", "select", "wait"]),
    ]

    static func command(_ word: String) -> Command? {
        let key = plain(word)
        return commands.first { plain($0.name) == key } ?? commands.first { plain($0.tool) == key }
    }

    /// Words people and agents try first, and the command that does it.
    private static let meant = ["add": "create", "draw": "create", "insert": "create", "edit": "update", "set": "update", "remove": "delete", "rm": "delete",
                                "ls": "list", "show": "open", "read": "info", "get": "info", "render": "screenshot", "image": "screenshot", "preview": "screenshot",
                                "search": "find", "lint": "check", "layers": "tree", "react": "code", "svelte": "code", "swiftui": "code", "tokens": "variables", "docs": "guide"]

    static func unknown(_ word: String) -> String {
        let key = plain(word)
        let near = meant[key] ?? (key.count < 3 ? nil : commands.first { plain($0.name).hasPrefix(key) || key.hasPrefix(plain($0.name)) }?.name)
        return "no command \"\(word)\"." + (near.map { " Did you mean `designer \($0)`?" } ?? "") + " `designer help` lists them."
    }

    /// `--max-size`, `--maxSize` and `--max_size` are the same flag.
    private static func plain(_ s: String) -> String { s.lowercased().filter { $0 != "-" && $0 != "_" } }

    // MARK: Reading a command

    struct Call: Equatable {
        var tool: String
        var arguments: [String: JSONValue]
        var isRaw = false
        var agent: String?
        var out: String?
    }

    enum Request: Equatable { case print(String), call(Call) }

    static func parse(_ words: [String], folder: String = FileManager.default.currentDirectoryPath,
                      environment: [String: String] = ProcessInfo.processInfo.environment,
                      read: (Source) throws -> Data) throws -> Request {
        guard let first = words.first, first != "help", first != "--help", first != "-h" else {
            guard words.count > 1 else { return .print(overview) }
            return .print(try help(words[1]))
        }
        switch first {
        case "--version", "version": return .print("designer \(AgentProtocol.serverInfo["version"]?.stringValue ?? "")")
        case "skill": return .print(AgentGuide.skill)
        case "setup": throw Usage("setup is done by the script in Designer.app/Contents/Resources/designer. Run that.")
        case "tools": return .print(JSONValue.array(AgentTools.definitions).compactString)
        default: break
        }
        guard let command = command(first) else { throw Usage(unknown(first)) }
        let schema = schema(of: command.tool)
        guard let properties = schema["properties"]?.objectValue else { throw Usage("no command \"\(first)\".") }
        func property(_ flag: String) -> String? { properties.keys.first { plain($0) == plain(flag) } ?? (["doc", "d"].contains(flag) ? "document" : nil) }

        var call = Call(tool: command.tool, arguments: command.fixed)
        var given: [String: JSONValue] = [:], bare: [String] = []
        call.out = environment["DESIGNER_CLI_OUT"].flatMap { $0.isEmpty ? nil : $0 }
        var stdin: Data?
        func content(_ source: Source) throws -> Data {
            guard case .standardInput = source else { return try read(source) }
            if stdin != nil { throw Usage("standard input (-) can be used once.") }
            let data = try read(source)
            stdin = data
            return data
        }
        /// What a word stands for: itself, or the contents of a file or of standard input.
        func text(_ word: String, for key: String) throws -> String {
            if word == "-" { return try utf8(content(.standardInput), "standard input") }
            if word.hasPrefix("@@") { return String(word.dropFirst()) }
            guard word.hasPrefix("@"), word.count > 1 else { return word }
            let path = String(word.dropFirst())
            // A picture is passed on by its path.
            if key == "src" { return absolute(path, in: folder) }
            return try utf8(content(.file(absolute(path, in: folder))), path)
        }
        func set(_ key: String, _ word: String) throws {
            let value = try value(try text(word, for: key), for: key, schema: properties[key] ?? [:], command: command)
            if case .object(let whole) = value, properties[key]?["type"]?.stringValue == "array" {
                // The tool's own arguments, {"nodes": […], "parent": …}, where only the list was asked for.
                if whole[key] != nil { given.merge(whole) { _, new in new }; return }
                given[key] = .array((given[key]?.arrayValue ?? []) + [value])
            } else if let more = value.arrayValue, let list = given[key]?.arrayValue {
                given[key] = .array(list + more)
            } else {
                given[key] = value
            }
        }

        var rest = Array(words.dropFirst()), onlyWords = false
        while !rest.isEmpty {
            let word = rest.removeFirst()
            if onlyWords || word == "-" || !word.hasPrefix("-") || Double(word) != nil { bare.append(word); continue }
            if word == "--" { onlyWords = true; continue }
            let parts = word.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            let flag = String(parts[0].drop { $0 == "-" }), inline = parts.count > 1 ? parts[1] : nil
            func next() throws -> String {
                if let inline { return inline }
                guard !rest.isEmpty else { throw Usage("--\(flag) needs a value.") }
                return rest.removeFirst()
            }
            switch flag {
            case "h", "help": return .print(try help(first))
            case "raw": call.isRaw = true
            case "as": call.agent = try next()
            case "o", "out": call.out = absolute(try next(), in: folder)
            case "json":
                let json = try next()
                guard let object = try parseJSON(text(json, for: "json"), "--json").objectValue else { throw Usage("--json takes an object with the tool's arguments.") }
                for key in object.keys where properties[key] == nil { throw Usage("\"\(key)\" isn't an argument of \(command.name). \(known(properties))") }
                given.merge(object) { _, new in new }
            default:
                if let key = property(flag) {
                    if properties[key]?["type"]?.stringValue == "boolean" {
                        guard let on = inline.map({ ["true": true, "yes": true, "1": true, "false": false, "no": false, "0": false][$0.lowercased()] }) ?? true else { throw Usage("--\(flag) is true or false.") }
                        given[key] = .bool(on)
                    } else { try set(key, next()) }
                } else if flag.hasPrefix("no-"), inline == nil, let key = property(String(flag.dropFirst(3))), properties[key]?["type"]?.stringValue == "boolean" {
                    given[key] = false
                } else {
                    throw Usage("\(command.name) has no \(parts[0]). \(known(properties))")
                }
            }
        }

        // Bare words fill what no flag did.
        var slots = command.words.filter { given[$0] == nil }
        while !bare.isEmpty {
            guard let slot = slots.first else { throw Usage("too many words for \(command.name): \"\(bare[0])\". Usage: \(usage(command))") }
            let isList = properties[slot]?["type"]?.stringValue == "array"
            try set(slot, bare.removeFirst())
            if !(isList && slots.count == 1) { slots.removeFirst() }
        }
        call.arguments.merge(given) { _, new in new }

        // Paths are from where the command was typed; Designer runs elsewhere.
        if let d = call.arguments["document"]?.stringValue, d.contains("/") { call.arguments["document"] = .string(absolute(d, in: folder)) }
        if let p = call.arguments["path"]?.stringValue, command.tool == "export" || p.contains("/") {
            call.arguments["path"] = .string(absolute(p, in: folder) + (p.hasSuffix("/") ? "/" : ""))
        }
        if let s = call.arguments["src"]?.stringValue { call.arguments["src"] = .string(absolute(s, in: folder)) }
        for key in schema["required"]?.arrayValue?.compactMap(\.stringValue) ?? [] where call.arguments[key] == nil {
            throw Usage("\(command.name) needs \(flagName(key)). Usage: \(usage(command))")
        }
        return .call(call)
    }

    private static func value(_ text: String, for key: String, schema: JSONValue, command: Command) throws -> JSONValue {
        func allowed(_ s: String, _ schema: JSONValue?) throws -> JSONValue {
            if let options = schema?["enum"]?.arrayValue?.compactMap(\.stringValue), !options.contains(s) {
                // `create-component` for create_component.
                if let near = options.first(where: { plain($0) == plain(s) }) { return .string(near) }
                throw Usage("\(flagName(key)) can't be \"\(s)\". It is one of: \(options.joined(separator: ", ")).")
            }
            return .string(s)
        }
        switch schema["type"]?.stringValue {
        case "string": return try allowed(text, schema)
        case "number", "integer":
            guard let n = Double(text), n.isFinite, schema["type"]?.stringValue == "number" || (n == n.rounded() && abs(n) < 1e9) else {
                throw Usage("\(flagName(key)) takes a\(schema["type"]?.stringValue == "integer" ? " whole" : "") number, not \"\(text)\".")
            }
            return .number(n)
        case "boolean":
            guard let on = Bool(text.lowercased()) else { throw Usage("\(flagName(key)) is true or false.") }
            return .bool(on)
        case "array":
            if schema["items"]?["type"]?.stringValue == "string" {
                if text.hasPrefix("["), let list = try? parseJSON(text, key).arrayValue { return .array(list) }
                return .array(try text.split(whereSeparator: { $0 == "," || $0.isNewline }).map { try allowed($0.trimmingCharacters(in: .whitespaces), schema["items"]) })
            }
            return try parseJSON(text, flagName(key))
        case "object":
            let value = try parseJSON(text, flagName(key))
            guard value.objectValue != nil else { throw Usage("\(flagName(key)) takes a JSON object.") }
            return value
        default:
            // Takes several types: JSON if it is, or the text.
            return (try? JSONValue.decoder.decode(JSONValue.self, from: Data(text.utf8))) ?? .string(text)
        }
    }

    private static func parseJSON(_ text: String, _ what: String) throws -> JSONValue {
        do { return try JSONValue.decoder.decode(JSONValue.self, from: Data(text.utf8)) } catch {
            var reason = "it isn't valid JSON"
            if case DecodingError.dataCorrupted(let context) = error, let detail = (context.underlyingError as NSError?)?.userInfo[NSDebugDescriptionErrorKey] as? String { reason = detail }
            throw Usage("couldn't read \(what): \(reason)")
        }
    }

    private static func utf8(_ data: Data, _ name: String) throws -> String {
        guard let text = String(data: data, encoding: .utf8) else { throw Usage("\(name) isn't text.") }
        return text
    }

    private static func absolute(_ path: String, in folder: String) -> String {
        let path = AgentFiles.expand(path)
        return (path.hasPrefix("/") ? URL(fileURLWithPath: path) : URL(fileURLWithPath: folder).appending(path: path)).standardizedFileURL.path
    }

    nonisolated enum Source: Equatable { case standardInput, file(String) }

    private nonisolated enum Input {
        static func read(_ source: Source) throws -> Data {
            switch source {
            case .standardInput:
                if isatty(STDIN_FILENO) != 0 { throw Usage("- reads standard input, but nothing is piped in.") }
                return FileHandle.standardInput.readDataToEndOfFile()
            case .file(let path):
                do { return try Data(contentsOf: URL(fileURLWithPath: path)) } catch { throw Usage("couldn't read \(path): \(error.localizedDescription) (A value that starts with @ is written @@.)") }
            }
        }
    }

    // MARK: Help

    private static func schema(of tool: String) -> JSONValue {
        definition(tool)?["inputSchema"] ?? [:]
    }
    private static func definition(_ tool: String) -> JSONValue? { AgentTools.definitions.first { $0["name"]?.stringValue == tool } }

    static func flagName(_ key: String) -> String {
        "--" + key.reduce(into: "") { $0 += $1.isUppercase ? "-" + $1.lowercased() : String($1) }
    }
    private static func known(_ properties: [String: JSONValue]) -> String { "It takes: \(properties.keys.sorted().map(flagName).joined(separator: ", "))." }

    private static func usage(_ c: Command) -> String {
        let schema = schema(of: c.tool), required = Set(schema["required"]?.arrayValue?.compactMap(\.stringValue) ?? [])
        return (["designer", c.name] + c.words.map { word in
            let name = word == "document" ? "design" : word
            let list = schema["properties"]?[word]?["type"]?.stringValue == "array" && schema["properties"]?[word]?["items"]?["type"]?.stringValue == "string"
            return (required.contains(word) || word == "document" ? "<\(name)>" : "[\(name)]") + (list ? "…" : "")
        } + ["[flags]"]).joined(separator: " ")
    }

    static var overview: String {
        let width = 18
        func row(_ name: String, _ summary: String) -> String { "  " + name.padding(toLength: width, withPad: " ", startingAt: 0) + summary }
        let listed = groups.map { group in
            ([group.title] + group.names.compactMap { name in commands.first { $0.name == name }.map { row(name, $0.summary ?? "") } }).joined(separator: "\n")
        }.joined(separator: "\n\n")
        return """
        designer: read, draw and check Designer designs from the command line.

        Works on the files in ~/Documents/Designer without opening the app. If Designer is
        running, commands go to it and show up live. Only `open` (and --show) starts it.

        Start with:
          designer info "Login"             What is in it, its brief and its styles
          designer guide design             How to make it look right
          designer create "Login" @s.json   Build a screen from nested JSON
          designer screenshot "Login"       Look at it

        \(listed)

        Agents
        \(row("setup", "Put this command on your PATH and teach it to your agents"))
        \(row("guide", "Reference: design, workflow, properties, layout…"))
        \(row("skill", "Print the skill file that setup installs"))
        \(row("tools", "Every tool with its JSON schema"))
        \(row("mcp", "Serve the same tools over MCP"))

        A <design> is a name, a path or an id. Values can come from a file (@spec.json) or
        standard input (-). `designer help <command>` has the flags of each.

        Everywhere:
          --json <object>   The tool's arguments as JSON (or @file, or -)
          -o, --out <file>  Write the picture, or the text, to a file
          --raw             Print the tool's reply as JSON
          --as <name>       Who is working, for the user and for undo

        Exit status: 0 done, 1 the tool refused, 2 wrong usage, 3 Designer unreachable.
        """
    }

    static func help(_ word: String) throws -> String {
        guard let c = command(word), let tool = definition(c.tool) else { throw Usage(unknown(word)) }
        let required = Set(tool["inputSchema"]?["required"]?.arrayValue?.compactMap(\.stringValue) ?? [])
        let flags = (tool["inputSchema"]?["properties"]?.objectValue ?? [:]).filter { $0.key != "document" }.sorted { $0.key < $1.key }.map { key, p in
            let type = p["type"]?.stringValue ?? "value"
            let kind = type == "array" ? (p["items"]?["type"]?.stringValue == "string" ? "a,b,…" : "json") : type == "object" ? "json" : type == "boolean" ? "" : type
            let options = (p["enum"] ?? p["items"]?["enum"])?.arrayValue?.compactMap(\.stringValue).joined(separator: "|")
            let notes = [required.contains(key) ? "Required." : nil, p["description"]?.stringValue, options.map { "One of \($0)" }].compactMap { $0 }.joined(separator: " ")
            return "  \(flagName(key))\(kind.isEmpty ? "" : " <\(kind)>")" + (notes.isEmpty ? "" : "\n      \(notes)")
        }
        return "Usage: \(usage(c))\n\n\(tool["description"]?.stringValue ?? "")" + (flags.isEmpty ? "" : "\n\n" + flags.joined(separator: "\n"))
    }

    // MARK: Running

    static func agentName(_ given: String?, environment: [String: String] = ProcessInfo.processInfo.environment) -> String {
        if let given, !given.isEmpty { return given }
        if environment["CLAUDECODE"] != nil { return "claude-code" }
        if environment.keys.contains(where: { $0.hasPrefix("CODEX_") }) { return "codex" }
        if environment["CURSOR_AGENT"] != nil { return "cursor" }
        return "Command Line"
    }

    private static func perform(_ call: Call) async -> Status {
        let client: JSONValue = ["name": .string(agentName(call.agent)), AgentParticipant.passingKey: true]
        // Never worth a word with the app.
        let isLocal = call.tool == "get_guide"
        let reach: AgentApp.Reach = isLocal ? .closed : await Task.detached { AgentApp.reach() }.value
        let result: JSONValue
        switch reach {
        case .unreachable:
            write("designer: \(AgentApp.unreachable)", to: STDERR_FILENO)
            return .unavailable
        case .live(let fd):
            let request: JSONValue = ["jsonrpc": "2.0", "id": 1, "method": "tools/call",
                                      "params": ["name": .string(call.tool), "arguments": .object(call.arguments), "clientInfo": client]]
            guard let reply = await Task.detached(operation: { ask(fd, request) }).value else {
                write("designer: Designer quit before it answered, so this may or may not have been done. Look before trying again.", to: STDERR_FILENO)
                return .unavailable
            }
            if let message = reply["error"]?["message"]?.stringValue {
                write("designer: \(message)", to: STDERR_FILENO)
                return .failed
            }
            result = reply["result"] ?? [:]
        case .closed:
            AgentHeadless.isAlone = true
            let agent = AgentParticipant()
            agent.introduce(client)
            result = await AgentProtocol.callTool(call.tool, arguments: .object(call.arguments), as: agent)
        }
        return report(result, for: call)
    }

    /// One request over a connection of its own.
    nonisolated static func ask(_ fd: Int32, _ request: JSONValue) -> JSONValue? {
        defer { close(fd) }
        guard let line = try? request.encodedLine(), AgentSocket.writeAll(line, to: fd) else { return nil }
        var buffer = Data(), chunk = [UInt8](repeating: 0, count: 256 * 1024)
        while true {
            let count = read(fd, &chunk, chunk.count)
            if count < 0, errno == EINTR { continue }
            guard count > 0 else { return nil }
            let new = chunk[0..<count]
            buffer.append(contentsOf: new)
            guard new.contains(0x0A) else { continue }
            while let end = buffer.firstIndex(of: 0x0A) {
                let message = try? JSONValue.decoder.decode(JSONValue.self, from: Data(buffer[..<end]))
                buffer = Data(buffer[buffer.index(after: end)...])
                if let message, message["id"]?.intValue == 1 { return message }
            }
        }
    }

    // MARK: Answering

    private static func report(_ result: JSONValue, for call: Call) -> Status {
        let failed = result["isError"]?.boolValue == true
        if call.isRaw {
            write(result.compactString, to: STDOUT_FILENO)
            return failed ? .failed : .done
        }
        var texts: [String] = [], files: [(data: Data, type: String)] = []
        for block in result["content"]?.arrayValue ?? [] {
            if let text = block["text"]?.stringValue { texts.append(text); continue }
            let blob = block["data"]?.stringValue ?? block["resource"]?["blob"]?.stringValue
            let type = block["mimeType"]?.stringValue ?? block["resource"]?["mimeType"]?.stringValue ?? ""
            if let data = blob.flatMap({ Data(base64Encoded: $0) }) { files.append((data, type)) }
        }
        if failed {
            write("designer: " + texts.joined(separator: "\n"), to: STDERR_FILENO)
            return .failed
        }
        do {
            if let out = call.out {
                if files.isEmpty {
                    try Data((texts.joined(separator: "\n") + "\n").utf8).write(to: URL(fileURLWithPath: out), options: .atomic)
                    texts = []
                }
                for (i, file) in files.enumerated() { try file.data.write(to: numbered(out, i), options: .atomic) }
            } else if !files.isEmpty {
                for file in files { texts.append(try Pictures.keep(file.data, type: file.type).path) }
            }
        } catch {
            write("designer: couldn't write the result: \(error.localizedDescription)", to: STDERR_FILENO)
            return .failed
        }
        if !texts.isEmpty { write(texts.joined(separator: "\n"), to: STDOUT_FILENO) }
        return .done
    }

    /// shot.png, shot-2.png, …
    static func numbered(_ path: String, _ index: Int) -> URL {
        let url = URL(fileURLWithPath: path)
        guard index > 0 else { return url }
        let name = "\(url.deletingPathExtension().lastPathComponent)-\(index + 1)"
        return url.deletingLastPathComponent().appending(path: url.pathExtension.isEmpty ? name : "\(name).\(url.pathExtension)")
    }

    /// Pictures nobody named a file for: kept for a day where agents can read them.
    private enum Pictures {
        static var folder: URL {
            URL(fileURLWithPath: AgentFiles.realHome).appending(path: "Library/Caches/com.fayazahmed.Designer.cli/pictures", directoryHint: .isDirectory)
        }

        static func keep(_ data: Data, type: String) throws -> URL {
            let manager = FileManager.default
            try manager.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            for old in (try? manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] {
                if let date = try? old.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, date.timeIntervalSinceNow < -86_400 { try? manager.removeItem(at: old) }
            }
            let kind = ["image/png": "png", "image/jpeg": "jpg", "image/heic": "heic", "image/tiff": "tiff", "application/pdf": "pdf"][type] ?? "bin"
            let url = folder.appending(path: "\(UUID().uuidString.prefix(8)).\(kind)")
            try data.write(to: url, options: .atomic)
            return url
        }
    }

    private nonisolated static func write(_ text: String, to fd: Int32) {
        AgentSocket.writeAll(Data((text + "\n").utf8), to: fd)
    }
}

