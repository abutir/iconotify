Install and set up Icon Notify, the `iconotify` command (https://github.com/abutir/iconotify) on this Mac, so that I get a macOS banner with my own icon and sound when you finish a task or need my input. Do every step yourself and stop to ask me only where it says so.

1. Check the system: run `sw_vers -productVersion` and stop if it is below 13.

2. Ask me, in one message, offering the defaults in brackets:
   - the default icon: a PNG/JPG file path or an http(s) URL [built-in robot icon]
   - the sound when you finish [Glass]
   - the sound when you need me [Ping]
   Valid sounds are the names in /System/Library/Sounds (Basso, Blow, Bottle, Frog, Funk, Glass, Hero, Morse, Ping, Pop, Purr, Sosumi, Submarine, Tink) or `none`.

3. Work out which AI tool you are: Claude Code, Codex, Gemini CLI, or something else. Only wire a tool whose command is found (`command -v claude`, `codex`, `gemini`); never create its config folder (`~/.claude`, `~/.codex`, `~/.gemini`) yourself.

4. Install, passing my answers (leave out `--icon` if I kept the built-in icon):
   ```sh
   curl -fsSL https://raw.githubusercontent.com/abutir/iconotify/main/install.sh | bash -s -- --yes --icon "<icon>" --done <sound> --action <sound> <tool flags>
   ```
   It installs a prebuilt release in a few seconds; no developer tools are needed.
   `<tool flags>` wires only your own tool: Claude Code `--no-codex --no-gemini`, Codex `--no-claude --no-gemini`, Gemini CLI `--no-claude --no-codex`, anything else `--no-claude --no-codex --no-gemini`. Setup backs up each config file before it changes it and merges into it instead of overwriting it. Show me the backup paths it prints. Setup also teaches your tool how to change Icon Notify later (a Claude Code skill, or a short block in `~/.codex/AGENTS.md` or `~/.gemini/GEMINI.md`).

5. If you are another tool, wire it yourself: back up its config file first, then add, without removing anything else, a hook or notify command that runs on "task finished" and on "needs input":
   ```sh
   iconotify notify --event done --source "<Tool name>" --message "<short summary>"
   iconotify notify --event action --source "<Tool name>" --message "<what you need>"
   ```
   If the tool can only run one command, use the `done` one. Also add to its instructions: "To change Icon Notify icons, sounds, muting or history, run `iconotify agent-guide` and follow it."

6. The install sends a test banner. Tell me: "macOS may ask whether Icon Notify may send notifications: click Allow." Then run `iconotify doctor` and fix or explain anything it reports.

7. Tell me that I can ask you to change it later (for example "use ~/logo.png as the notification icon for this project" or "mute notifications here"), and that `iconotify app` opens the Icon Notify app, where I can see which projects notified me and pick an icon and sounds per project, and that clicking a banner takes me back to the terminal the agent runs in (`iconotify config set click-action app` opens Icon Notify on that project instead).
