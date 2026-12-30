<div align="center">

<img src=".github/images/icon.png" width="112" alt="Designer app icon">

# Designer

**An agent-first design tool for the Mac that works along with you.**

[Download](https://github.com/fayazara/Designer/releases/latest) · [Connect your agent](#connect-your-agent) · [Agent tools](#agent-tools) · [Architecture](#architecture)

</div>

![Designer with a dashboard open: pages, components and layers on the left, the canvas in the middle, the inspector on the right](.github/images/designer.webp)

Designer is a native macOS app for designing interfaces: frames, auto layout, components, variables, prototypes. You can use it entirely by hand. You can also connect Claude Code, Codex or any other MCP client, and it works in the same document you have open.

The agent edits real layers on your canvas, live, while you keep working. It has its own undo, so taking back its changes leaves yours alone. It can propose a redesign as a draft for you to accept or discard, and you can leave it a comment on a layer as you would a colleague.

## Install

Designer needs a Mac with **Apple silicon** and **macOS 26** or later.

1. Download `Designer.dmg` from the [latest release](https://github.com/fayazara/Designer/releases/latest).
2. Drag Designer to your Applications folder and open it.

Or with Homebrew:

```sh
brew install --cask fayazara/tap/designer
```

It's signed and notarized, and updates itself from **Designer → Check for Updates…**

This is an early release. Expect rough edges, and please [open an issue](https://github.com/fayazara/Designer/issues) when you find one.

## Features

**Design**

- Frames, shapes, text, images, and a pen tool with full path editing
- Auto layout with wrapping, plus constraints and layout grids
- Boolean operations, masks, gradients, blend modes, shadows, blurs, noise and texture
- Rich text with mixed styles in one layer
- Rulers, guides, snapping, outline and pixel preview modes

**Design systems**

- Components, variants, component properties and per-property overrides
- Variables for colours and numbers, with modes such as Light and Dark
- Shared colour, text and effect styles
- Libraries you can publish and use across documents

**Prototype**

- Interactions, overlays and flows, played in a Present window
- Smart animate between matching layers

**Import and export**

- Import Figma `.fig` files as editable designs, along with SVG, PDF and images
- Export PNG, JPG, HEIC, TIFF, PDF and SVG
- Get a layer as React with CSS, Svelte 5, or SwiftUI

**Your files**

- Designs are ordinary `.design` files in `~/Documents/Designer`
- Version history, with named versions you can return to

## Working with an agent

- **You share a canvas, not a cursor.** An agent's edits don't move your selection or switch your page. If you both change a layer, the edits are merged property by property.
- **Drafts.** For anything you should decide on, the agent prepares a draft beside the document. You see before and after, then accept it, discard it or ask for changes.
- **Comments are tasks.** Pin a comment to a layer. The agent reads it, makes the change and submits it for review in that same comment.
- **Directions.** Ask for a few takes on a screen, compare them side by side, and mix the header of one with the list of another.
- **It learns from your corrections.** The agent can see what you changed since it last looked, and carry the same fix over to similar layers.
- **It checks its own work.** Edits are checked for cut-off text, low contrast, overlaps and near-miss alignment. A stress test tries a screen with longer text, larger type, empty lists, dark mode and a narrow window.

Some things to try:

> Design a settings screen for a podcast app. Use the styles already in this file.

> Give me three directions for the selected frame.

> Go through my open comments and send me drafts.

> Build the selected frame in this repo, then compare a screenshot of it with the design.

## Command line

`designer` reads, draws, checks and exports designs from a terminal or an agent, without opening the app.

```sh
designer new "Login screen"
designer create "Login screen" @spec.json
designer screenshot "Login screen" -o login.png
designer export "Login screen" 1A2B3C4D --format svg -o icon.svg
```

Set it up once:

```sh
/Applications/Designer.app/Contents/Resources/designer setup
```

That puts `designer` on your PATH and installs a skill for Claude Code, Codex and other agents that read `~/.agents/skills`, so asking one to "design a settings screen" is enough. It leaves files it didn't make alone, and `designer setup --remove` takes it all back. Homebrew puts the command on your PATH for you; run `designer setup` for the skill.

- **Headless.** Each command loads the design, runs, saves and exits. Only `designer open` (or `--show`) starts Designer.
- **Live when you want it.** If Designer is already running, commands go to it and you watch the changes on your canvas.
- **Safe together.** Commands on one design take turns, a save replaces the file whole or not at all, and `designer undo` takes back an agent's own steps.
- `designer help` lists the commands, and `designer help <command>` the flags of one. Any value can come from a file (`@spec.json`) or standard input (`-`).

Designs are read from `~/Documents/Designer` and `~/Downloads`. `designer guide design` is what agents read before they draw.

## Connect your agent over MCP

MCP does the same work as the command line, also without opening the app. Use it for agents that can't run commands, or if you want Claude Code to answer your comments by itself.

Designer includes a local [MCP](https://modelcontextprotocol.io) server, and there is nothing else to install. **Settings → Agents** has these commands ready to copy, with the right path for your copy of the app.

**Claude Code**

```sh
claude mcp add --scope user designer -- /Applications/Designer.app/Contents/MacOS/Designer --mcp
```

**Codex**

```sh
codex mcp add designer -- /Applications/Designer.app/Contents/MacOS/Designer --mcp
```

**Any other MCP client** that can launch a stdio server:

```json
{
  "mcpServers": {
    "designer": {
      "command": "/Applications/Designer.app/Contents/MacOS/Designer",
      "args": ["--mcp"]
    }
  }
}
```

Start a new agent session and ask it to design something. Connecting never opens Designer: if it isn't running, the agent works on the saved files, and opens the app only when you ask to see a design.

### Let the agent answer your comments

An agent normally sees your comments the next time it uses Designer. You can also ask it to keep listening, and it will wait for your next comment or decision.

Designer can push comments to clients that support MCP events, so an idle agent picks them up by itself. In Claude Code this is experimental:

```sh
CLAUDE_CODE_EXPERIMENTAL_MCP_EVENTS=1 claude
```

### Privacy

The server is a Unix socket on your Mac, not a network port. Connected agents can read and change your open documents, and what they read goes to whichever model provider they use. Turn off **Allow AI agents** in **Settings → Agents** to close it; the `designer` command and MCP then refuse to touch your designs too.

## Agent tools

Agents don't need to be taught these. Each tool describes itself, and `get_guide` has a reference for properties, layout, components, prototyping, variables, scripting and code.

| For | Tools |
| --- | --- |
| Documents | `list_documents` `get_document` `create_document` `open_document` `save_document` `manage_pages` `versions` |
| Reading | `get_tree` `get_nodes` `find_nodes` `get_screenshot` `get_changes` |
| Editing | `create_nodes` `update_nodes` `delete_nodes` `move_nodes` `duplicate_nodes` `replace_text` `select_nodes` `run_command` `undo` `redo` |
| Design systems | `get_styles` `set_style` `apply_style` `delete_style` `variables` `get_components` `edit_component` `set_instance` `libraries` `set_brief` |
| Working with you | `drafts` `comments` `explore` `apply_to_similar` `wait_for_user` |
| Checking | `check_design` `stress_test` |
| Code and export | `get_code` `compare_with_screenshot` `code_sync` `export` |
| Scripting and help | `run_script` `get_guide` |

A few worth knowing about:

- **`create_nodes`** builds a whole screen from one nested description.
- **`run_script`** runs JavaScript against the other tools, for loops and bulk edits. The whole script is one undo step.
- **`set_brief`** stores a short brief in the document (audience, tone, rules to keep) that every agent reads first.
- **`compare_with_screenshot`** lays a screenshot of your built screen over the design and lists where they differ.
- **`code_sync`** tracks what changed in the design since it last matched the code.

A `create_nodes` call looks like this:

```json
{
  "nodes": [{
    "type": "frame",
    "name": "Card",
    "width": 320,
    "autoLayout": { "direction": "column", "gap": 12, "padding": 24 },
    "fill": "#FFFFFF",
    "cornerRadius": 16,
    "children": [
      { "type": "text", "text": "Title", "fontSize": 20, "fontWeight": 600 },
      { "type": "rectangle", "width": "fill", "height": 120, "fill": "#E5E7EB" }
    ]
  }]
}
```

## Architecture

Designer is written in Swift with SwiftUI, AppKit and Metal. [Sparkle](https://sparkle-project.org), for updates, is the only dependency.

```mermaid
flowchart LR
    agent["Your agent"] <-->|"MCP over stdio"| relay["Designer --mcp"]
    relay <-->|"Unix socket"| server["Agent server"]
    subgraph app["Designer.app"]
        server --> editor["Editor"]
        ui["Canvas and panels"] <--> editor
        editor --> document["Document"]
        document --> renderer["Renderer"]
        renderer --> ui
        document --> files[".design files"]
    end
```

- **One editor for both of you.** Menus, the canvas and agent tools all go through the same `Editor`, so a command does the same thing whoever runs it.
- **The document is a value.** It's a tree of pages and layers in a copy-on-write table. Snapshots are nearly free, and undo, saving, drafts, version history and background rendering all rely on that.
- **Agents work on a copy.** Each change is prepared on a snapshot, then merged into the live document as one undo step. If you changed the same property in the meantime, your value stays.
- **Rendering.** Quartz draws the page into tiles off the main thread, and Metal composites them. After an edit, a scene diff finds the area that changed and only that is redrawn. During a drag, layers are held as textures and moved on the GPU.
- **The relay.** `Designer --mcp` is the app's own binary running without a UI. It passes JSON-RPC between the agent and the app, and reconnects if Designer restarts.
- **Files.** A `.design` file is a package: a manifest, LZ4-compressed JSON and the original images. Saving only rewrites the groups of layers that changed.

| Folder | What's in it |
| --- | --- |
| [`Designer/Model`](Designer/Model) | Document, layers, layout, components, variables, prototypes |
| [`Designer/Editor`](Designer/Editor) | Editing commands, files, version history, libraries |
| [`Designer/Canvas`](Designer/Canvas) | The canvas view, drawing tools, snapping |
| [`Designer/Render`](Designer/Render) | Quartz and Metal rendering |
| [`Designer/Agent`](Designer/Agent) | MCP server, relay, tools, drafts, merging, checks |
| [`Designer/Code`](Designer/Code) | React, Svelte 5 and SwiftUI output, design tokens, screenshot comparison |
| [`Designer/Import`](Designer/Import), [`Export`](Designer/Export) | Figma and SVG import, image, PDF and SVG export |
| [`Designer/Present`](Designer/Present) | Prototype playback |
| [`Designer/UI`](Designer/UI) | Panels, inspector, settings |

## Build from source

You need Xcode 27.

```sh
git clone https://github.com/fayazara/Designer.git
cd Designer
open Designer.xcodeproj
```

Choose your own team under **Signing & Capabilities**, then run the `Designer` scheme.

To run the tests:

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test
```

[TESTING.md](TESTING.md) covers the rendering tests, the benchmarks and the `.design` file format.

## Contributing

Bug reports, ideas and pull requests are welcome. For anything large, open an issue first so we can agree on the approach.

## Credits

Icons by [Hugeicons](https://hugeicons.com) (MIT). Updates by [Sparkle](https://sparkle-project.org).

## License

[MIT](LICENSE)
