import Foundation

extension AgentGuide {
    /// The line that lets `designer setup` tell its own skill from one somebody wrote.
    static let skillMark = "<!-- Installed by `designer setup`, which replaces this file. -->"

    /// Where the command is in this copy of the app, for agents whose PATH doesn't have it.
    private static var scriptPath: String {
        Bundle.main.url(forResource: "designer", withExtension: nil)?.path ?? "/Applications/Designer.app/Contents/Resources/designer"
    }

    /// The skill for agents that use the command. It is short on purpose, and sends them to the
    /// guides for the rest: those come from the app, so they are never older than it.
    static var skill: String { """
    ---
    name: designer
    description: Design user interfaces in Designer, a native Mac design tool, with the `designer` command. Use it when the user asks to design, mock up, wireframe, redesign or lay out a screen, page, component, icon set or design system; to look at, change, review or export a .design file; to turn a design into code or check code against one; or mentions Designer. It draws real, editable layers and works without opening the app.
    ---
    \(skillMark)

    # Designer

    `designer` reads and draws designs kept in ~/Documents/Designer. It works on the files and opens nothing. If the user \
    has Designer running, the same commands act on what they have open, and they watch it happen. \
    Not on the PATH? It is at `\(scriptPath)`.

    ## Do this

    1. **Look first.** `designer list`, then `designer info "Login"` for its brief, pages, styles and components. \
    For a new one: `designer new "Login"`.
    2. **Read the guides once**, before you draw: `designer guide design` (how to make it look right) and \
    `designer guide properties` (what a layer can have).
    3. **Draw a screen per call**, as nested JSON with auto layout: `designer create "Login" @login.json`.
    4. **Look at it.** `designer screenshot "Login" <id>` prints the path of a PNG. Open that picture, say what is weakest, \
    fix it, and look again. The first version is never the finished one.
    5. **Check it.** `designer check "Login"`, then `designer stress "Login" <id>`.

    ## Commands

    ```sh
    designer tree "Login"                       # layers with their ids
    designer find "Login" "Sign in"             # layers by name or text
    designer update "Login" '[{"id":"1A2B3C4D","fill":"#0A84FF"}]'
    designer script "Login" @edit.js            # many edits in one step
    designer undo "Login"                       # your own last step
    designer export "Login" 1A2B3C4D --format svg -o icon.svg
    designer code "Login" 1A2B3C4D --framework svelte  # react, svelte or swiftui
    designer compare "Login" 1A2B3C4D @shot.png # the built screen against the design
    ```

    `designer help` lists all of them, and `designer help <command>` the flags of one. A value can come from a file \
    (`@spec.json`) or standard input (`-`).

    ```json
    {"type":"frame","name":"Card","width":320,"autoLayout":{"direction":"column","gap":12,"padding":24},
     "fill":"#FFFFFF","cornerRadius":16,"children":[
       {"type":"text","text":"Title","fontSize":20,"fontWeight":600},
       {"type":"rectangle","width":"fill","height":120,"fill":"#E5E7EB"}]}
    ```

    ## Good to know

    - Every call is saved. An error changes nothing and says what to fix.
    - Pictures you place must be in ~/Downloads or ~/Documents/Designer.
    - `designer open "Login"` starts the app and shows the design. Only when the user wants to see it; otherwise \
    show them a screenshot. Drafts, waiting for an answer and seeing what the user changed need it open.
    - If you also have Designer's MCP tools, they do the same to the same files. Use either.
    - More guides: \(topics.joined(separator: ", ")).
    """ }

    static let design = """
    # Designing well

    The tools draw what you ask for. This is how to ask for something good.

    **Decide before you draw.** In a line or two: who is this for, what is the one thing they do on this screen, and what \
    should it feel like? Follow the brief, styles, variables and components in the document, and in the user's project if there \
    is one. If there are none, choose them now and write them down with set_brief. The brief and the user's words beat anything below.

    **One idea per screen.** One thing is the most important: make it the largest, the heaviest or the only coloured one. \
    Everything else steps back. Squint at the screenshot: if two things compete, quieten one. One primary button per view.

    **Real content.** Write the words that would really be there: plausible names, prices, dates and messages of uneven length. \
    No lorem ipsum, "Title" or "Card 1". Buttons say what they do ("Send invoice", not "Submit"). \
    A screen without its content can't be judged. Leave out anything you can't say the purpose of.

    **Type does most of the work.** One family, at most two. Few sizes, clearly apart (e.g. 13, 15, 20, 32), and two or three weights. \
    Body text 15–17 on phones, 13–16 on desktop, line height about 1.4–1.5; large titles tighter, about 1.1, with slightly negative letter spacing. \
    Secondary text is a quieter colour, not a smaller size every time. Keep lines under about 70 characters.

    **Space shows what belongs together.** Use one scale (4, 8, 12, 16, 24, 32, 48). Things that belong together sit closer than \
    things that don't: 4–8 in a label and its value, 12–16 between items, 32 or more between sections. \
    Reach for space before a line, and a line before a box. Keep the same side margin all the way down.

    **Colour is scarce.** Neutrals, slightly tinted towards the accent, for nearly everything; one accent for what can be acted on or \
    is selected; red, green and amber only for what they mean. Text needs 4.5:1 contrast, large text 3:1. Dark mode isn't inverted: \
    raised surfaces are lighter and shadows matter less. Make them variables when there is more than one screen.

    **Depth and corners agree.** One light source, soft low shadows, and only on what floats. A corner inside another is \
    rounder by less: inner radius = outer radius − padding. Borders on light surfaces are barely there.

    **Look out for the look of nobody deciding.** Purple-blue gradients, everything in a card, cards in cards, three equal \
    feature boxes, an icon in a tinted square above every heading, emoji as icons, pills everywhere, everything centred. \
    Any of these can be right when the subject asks for it. None is right as a default.

    **Icons and pictures.** Icons are vectors from one set with one stroke width ({type:"svg"}), and optically aligned with \
    their text. Use pictures the user has, or a plain placeholder that says what goes there. Don't draw people or logos from shapes.

    **Platform.** Phones: 390×844 or 402×874, targets of at least 44, content clear of the status bar (about 60 at the top) and home indicator \
    (34 at the bottom), main actions within reach of a thumb. Desktop: 1440×900, targets of at least 28, denser, and use the width: \
    not a phone screen made wide. Use the patterns people know from the platform.

    **Build it to last.** Auto layout for everything that stacks, "fill" and "hug" instead of guessed sizes, width "fill" on any text \
    that could get longer (so it wraps instead of being cut off), names that say what a \
    layer is ("Invoice row", not "Frame 12"). What appears three times is a component.

    **States.** If the screen has a list, a form or loading, it also has an empty, an error and a busy state. Say so, and offer to draw them.

    ## Then look, and look again

    Take a screenshot of the whole frame and really look. Ask:
    1. What do I see first? Is it what matters most?
    2. Is anything cut off, cramped, floating or almost aligned?
    3. Are the gaps deliberate, or all the same?
    4. What could go? Take it out.
    5. Could this be any app? What makes it this one?

    Fix the weakest thing and look again: twice at least for something new. Zoom into a detail by taking a screenshot of its id. \
    Then check_design, and stress_test for long text and dark mode. Finish by telling the user what you decided and why, in a few lines.
    """
}
