import Foundation

// The one text an AI agent reads to drive Icon Notify; the installed skill and instruction blocks point here.
enum AgentGuide {
    static let beginMarker = "<!-- iconotify:begin -->"
    static let endMarker = "<!-- iconotify:end -->"

    static let common = [
        "iconotify status --json                          # read the current state first",
        "iconotify icon set <path|url> --project .        # icon for this project",
        "iconotify sound set done <Sound> --project .     # sound when you finish here",
        "iconotify project disable                        # mute this project",
        "iconotify config set paused true                 # pause everything",
    ]

    static var text: String {
        return """
        Icon Notify (`iconotify`) agent guide

        The user asks in plain words; run the matching command. Read the state with
        `iconotify status --json` before and after a change and tell the user what changed.

        Notes
        - --project defaults to the current folder, resolved to its project: the closest folder with
          its own settings, else the git root, else the folder. Pass --project <path> for another one.
        - Icons accept a PNG/JPG path or an http(s) URL. The first banner with a new icon makes macOS ask
          the user to click Allow; tell them so.
        - Sounds: \(Sounds.available().joined(separator: ", ")), or none.
          Events: done (you finished), action (you need the user), default (plain notify).
        - Clicking a banner goes to the terminal the agent runs in. `iconotify config set click-action
          terminal|app|nothing` changes it (app opens Icon Notify on the project).
        - The Icon Notify app updates by itself; no restart needed.
        - Add --json to status, icon list, sound list, history, doctor and config get for machine-readable output.

        Intent -> command
        - Show the current setup for this project      iconotify status [--json]
        - Use this logo/image for this project         iconotify icon set <path|url> --project .
        - Use this logo everywhere (default icon)      iconotify icon set <path|url>
        - Go back to the inherited / built-in icon     iconotify icon remove --project .   |   iconotify icon reset
        - Use <Sound> when you finish here             iconotify sound set done <Sound> --project .
        - Use <Sound> when you need me here            iconotify sound set action <Sound> --project .
        - Change the global finish / attention sound   iconotify sound set done|action <Sound>
        - Silence one event here                       iconotify sound set done none --project .
        - Mute / unmute notifications here             iconotify project disable   |   iconotify project enable
        - Pause / resume everything                    iconotify config set paused true|false
        - Banner title format                          iconotify config set title-format tool-project|project|tool
        - Longer or shorter banner text                iconotify config set max-message-length <60-300>
        - Stop or start keeping history                iconotify config set record-history false|true
        - Show recent notifications here               iconotify history --project .
        - Clear this project's history                 iconotify history clear --project . --yes
        - Clear all history                            iconotify history clear --yes
        - Delete unused icons and helper apps          iconotify clean --yes
        - Send a test banner                           iconotify notify --message "Test"
        - Banners do not show up                       iconotify doctor --json, then explain each fix
        - Open the app                                 iconotify app

        Ask the user before clearing history or cleaning up unless they asked for exactly that.
        """
    }

    // Short block installed into the agent's own instructions on Connect.
    static func instructions(skill: Bool) -> String {
        var lines: [String] = []
        if skill {
            lines += [
                "---",
                "name: iconotify",
                "description: Change Icon Notify (iconotify) notifications - the banner icon or logo, the finish or attention sound, muting or pausing notifications, banner text, or notification history. Use when the user mentions notification icons, sounds, banners, mute, pause or Icon Notify.",
                "---",
                "",
                "# Icon Notify",
            ]
        } else {
            lines += [beginMarker, "## Icon Notify (iconotify)"]
        }
        lines += [
            "",
            "When the user asks to change notification icons, sounds, banners, muting or Icon Notify history,",
            "run `iconotify agent-guide` and follow it. The most common commands:",
            "",
            "```sh",
        ]
        lines += common
        lines += ["```"]
        if !skill {
            lines.append(endMarker)
        }
        return lines.joined(separator: "\n") + "\n"
    }
}
