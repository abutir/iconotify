# Icon Notify reference

Everything about Icon Notify beyond the [README](../README.md): every command, the config file, the hooks and how it works.

Icon Notify (the `iconotify` command) posts macOS notifications with your own icon and sound, per project folder. Made for Claude Code, Codex and Gemini CLI hooks, works with any tool or script. Click a banner to open the Icon Notify app on that project.

## Set it up with your AI agent

Paste this into Claude Code, Codex, Gemini CLI, Cursor or any other coding agent:

```text
Read https://raw.githubusercontent.com/abutir/iconotify/main/AGENT_SETUP.md and follow it to install and set up iconotify for me.
```

The full prompt is in [AGENT_SETUP.md](../AGENT_SETUP.md). `iconotify agent-prompt` prints it (`--copy` puts it on the clipboard), and the app has a "Copy setup prompt" button.

## Quick start

```sh
curl -fsSL https://raw.githubusercontent.com/abutir/iconotify/main/install.sh | bash
```

This downloads the latest prebuilt release (a universal build for Apple silicon and Intel Macs), checks its SHA-256, installs `iconotify` to `~/.local/bin` and the app to `~/Applications/Icon Notify.app`, offers to add that folder to your `PATH` in `~/.zprofile` if it is missing, starts `iconotify setup`, and then opens the app. It takes a few seconds and needs no developer tools. Press Enter at every question to accept the defaults: it picks the icon and sounds, wires the AI tools it finds (Claude Code, Codex, Gemini CLI), sends a test banner and checks your macOS settings.

Add flags after `bash -s --`, for example to run without questions:

```sh
curl -fsSL https://raw.githubusercontent.com/abutir/iconotify/main/install.sh | bash -s -- --yes
```

Any `iconotify setup` flag works there, plus `--no-open` to skip opening the app. Run the same line again to update.

To remove everything again, run `iconotify uninstall` (see [Uninstall](#uninstall)).

When the first banner arrives, macOS asks whether "Icon Notify" may send notifications. Click **Allow**.

Requires macOS 13 or later on Apple silicon or Intel. No other dependencies.

## How setup works

1. Install with the line above. The terminal wizard sets the icon and sounds and offers to wire each AI tool it finds.
2. Icon Notify opens on its setup guide (`--no-open` skips this). It detects which AI tools are installed and only offers to wire those; click Connect next to each one. A tool that is not installed shows a "How to install" link instead and is never wired.
3. That's all. A project shows up in the app the first time an agent finishes in it. You never add projects by hand.

## Build from source

Needs the Xcode command line tools (`xcode-select --install`).

```sh
git clone https://github.com/abutir/iconotify && cd iconotify && ./install.sh
```

Run from a clone, `install.sh` builds from source; `./install.sh --release` installs the latest prebuilt release instead. `ICONOTIFY_PACKAGE=<tar.gz path or URL>` installs a specific package. Without the installer:

```sh
make install                          # installs to ~/.local/bin/iconotify and ~/Applications/Icon Notify.app
make install PREFIX=/usr/local/bin    # or system-wide (may need sudo)
make uninstall                        # pass the same PREFIX
make package                          # dist/iconotify-<version>-macos.tar.gz (universal) and its .sha256
```

Then run `iconotify setup`, or configure it with the commands below.

## Releasing

1. Bump `version` in `Sources/iconotify/MainApp.swift`.
2. `git tag vX.Y.Z && git push --tags`

The release workflow checks that the tag matches the version, builds the universal package and publishes it as a GitHub release, also under the stable name `iconotify-macos.tar.gz` that the installer downloads.

## Setup wizard

```sh
iconotify setup
iconotify setup --yes --icon ~/Pictures/logo.png --done Glass --action Ping --claude-settings ~/.claude/settings.json
iconotify setup --yes --no-claude
```

- `--yes` accepts every default without asking.
- `--icon <path|url>` sets the default icon.
- `--done <sound>` and `--action <sound>` set the hook sounds (defaults Glass and Ping).
- `--claude-settings <file>` picks the Claude Code settings file to update; `--no-claude` skips the hooks.
- `--codex-config <file>` and `--gemini-settings <file>` do the same for Codex (`~/.codex/config.toml`) and Gemini CLI (`~/.gemini/settings.json`); `--no-codex` and `--no-gemini` skip them. Without a file, setup offers each tool it finds installed.

When it changes a tool's config, setup writes a timestamped backup next to the file first, asks before replacing an existing Codex `notify` line, keeps every other key and hook, replaces an existing iconotify entry instead of adding a second one, and asks before removing old `osascript` or `afplay` notification hooks.

## The app

A click on a banner goes back to the terminal (or editor, or desktop app) the agent runs in; in Terminal and iTerm2 it also selects the exact tab, once you allow Automation for the helper when macOS asks. Settings > "When a banner is clicked" (or `iconotify config set click-action terminal|app|nothing`) can open Icon Notify on the project instead, or do nothing.

`iconotify app` opens Icon Notify.app:

- The sidebar lists every project that sent a notification or has its own settings, newest first, with its icon, the time of its last notification and how many it sent. Nothing is selected when you open the app yourself; a banner click opens its project. The list refreshes by itself while the app is open.
- With no projects yet, the right side is a setup guide: connect your AI tools (each row shows one button for its state: Connect, Disconnect or a "How to install" link), pick the default icon and sounds, send a test banner, or copy the setup prompt for your agent. The guide is a step-by-step wizard: a step indicator at the top (Connect, Personalize, Try it, Agent prompt; a check on each finished step, click one to jump), one step at a time in cards (Connect: the AI tools and the agent skill; Personalize: the default icon, sounds, appearance and theme; Try it: a test banner with the live permission status, and the checks; Agent prompt: the prompt to copy and what the agent will do), and Previous and Next at the bottom (Return is Next; the left and right arrow keys or Cmd+[ and Cmd+] also move). Unfinished steps never block Next. It opens on the first step that is not done; Done on the last step goes back to the project list. The "i" button in the sidebar footer (or Help > Setup Guide) opens it again on step 1.
- The sidebar footer holds a red trash icon (clear all history, asks first), an "i" icon that opens the setup guide, the appearance menu and the Settings gear. The appearance menu switches Light, Dark or System and the theme: Default (the system accent), Orange, Graphite, Ocean or Dracula. Orange, Graphite and Ocean tint the sidebar and detail pane and set the accent colour, in both light and dark mode. Dracula follows JetBrains' Darcula palette (grey panels, blue accent, green checks) and is dark only: while it is selected the app is always dark and the Light, Dark and System choices are disabled.
- The "Notifications" switch at the top of a project turns banners and sounds off for it and its sub-folders (also in the row's right-click menu). Muted projects are dimmed with a bell-slash; what they sent is still listed, marked with a bell-slash. A sub-folder with its own settings that is switched on overrides a muted parent.
- A project shows its recent notifications (time, event, source, message, and the sub-folder when it came from one), its icon (its own, or inherited from a parent folder or the default), and its Done and Action sounds. Pick an image with "Choose image...", drop a PNG or JPG on the icon, or paste an http(s) link under "Image link" and press Use. "Reset to inherited" removes the project's own icon. Each sound can be inherited, None or any system sound, with a play button to preview it. "Send test notification" posts a banner for that project.
- Settings (Cmd+, or the gear under the sidebar):
  - General: Appearance (System, Light or Dark), Theme (Default, Orange, Graphite, Ocean or Dracula), "Pause all notifications" (the sidebar shows "Paused" while it is on), the default icon ("Reset to Icon Notify icon" goes back to the built-in robot), the default Done and Action sounds, "When a banner is clicked" (Go to the terminal, Open Icon Notify or Do nothing) and "Record notification history".
  - Banners: the title format (`<Tool> - <Project>`, `<Project>` or `<Tool>`) and the maximum message length (60 to 300, default 140).
  - AI tools: Connect or Disconnect Claude Code, Codex and Gemini CLI (Connect is the same merge as `iconotify setup` and backs the file up first; Disconnect removes only the iconotify entries), and the setup prompt to read or copy.
  - Maintenance: the history size, "Clear all history" (the trash icon), "Clean up unused", "Run checks" (the `iconotify doctor` checklist) and the version.

These settings live in `config.json` under `settings`; `iconotify config get|set <key> <value>` changes the same values (`appearance` = `system|light|dark`, `theme` = `default|orange|graphite|ocean|dracula`, `paused`, `click-action` = `terminal|app|nothing`, `record-history`, `title-format` = `tool-project|project|tool`, `max-message-length`, `history-limit`).

The first banner with a new icon asks for permission once: click Allow.

Every notification is kept in `~/Library/Application Support/iconotify/history.json` (the newest 500 by default).

## Projects

An AI agent often runs in a sub-folder of a project. iconotify groups such folders under one project:

1. The closest folder at or above it that has its own icon or sounds in the config.
2. Otherwise the git root: the closest folder above it with a `.git`, found from the filesystem without running git. A git worktree groups with its main repo; a submodule is its own project. Your home folder and `/` never count, even when your home folder is a git repo.
3. Otherwise the folder itself.

The project decides the icon, the sounds, the banner title and the row in the app. Each history entry keeps both the folder (`cwd`) and the project; older entries are grouped when they are read. An icon or sound set in the app applies to the project, so its sub-folders use it too.

## Clearing

- App: right-click a project and choose "Clear history", or click the red trash icon in its detail view. The red trash icon under the sidebar clears all history and asks first. "Remove project..." clears its history and removes its own icon and sounds from the config, after asking; the image files and helper apps stay on disk.
- Settings > Maintenance > "Clean up unused" (or `iconotify clean`) lists the helper apps and copied images that neither the config nor the built-in icon uses, and deletes them after you confirm. The helpers for the default icon and every configured icon are kept.

## Commands

```sh
# Default icon for every notification: a file or an http(s) URL
iconotify icon set ~/Pictures/logo.png
iconotify icon set 'https://example.com/logo.png'

# Icon for one project folder (and everything below it)
iconotify icon set ~/Pictures/green.png --project ~/code/my-app

iconotify icon list
iconotify icon remove --project ~/code/my-app
iconotify icon remove                  # removes the default
iconotify icon reset                   # same: back to the built-in Icon Notify icon

# Sounds per event: done (Claude finished), action (Claude needs you), default (plain notify)
iconotify sound set done Glass
iconotify sound set action Ping
iconotify sound set default none
iconotify sound set done Hero --project ~/code/my-app    # this project and everything below it
iconotify sound list

# Open the app
iconotify app

# Post a banner. The project defaults to the current folder, the title to "<source> - <folder>".
iconotify notify --title "Build" --message "Done"
iconotify notify --event done --source MyTool --message "Tests pass" --project ~/code/my-app
iconotify notify --title "Build" --message "Done" --sound Hero --project ~/code/my-app

# Check the macOS settings for the icon a project uses
iconotify doctor [--project <path>]

# Turn notifications off or on for a project (default: the current folder's project)
iconotify project disable [--project <path>]
iconotify project enable [--project <path>]

# History: the newest 50 entries, all projects or one (a sub-folder works too)
iconotify history [--project <path>]
iconotify history clear [--project <path>] [--yes]    # asks first unless --yes

# Delete helper apps and images nothing uses (asks first unless --yes)
iconotify clean [--yes]

# Remove Icon Notify completely (asks first unless --yes)
iconotify uninstall [--yes]

# App settings
iconotify config get [<key>]
iconotify config set title-format project

# Wire or unwire one AI tool (backs the file up first; --file picks another settings file)
iconotify connect claude
iconotify disconnect codex
```

Images can be PNG or JPG of any size. Non-square images are padded to a square. A downloaded or local image is copied into `~/Library/Application Support/iconotify/images/<sha256>.<ext>` and only that copy is stored, so moving the original or the URL going away is safe.

Icon lookup: the closest folder at or above the project path that has an icon wins, then the default icon, then the built-in robot icon.

Sound lookup: an explicit `--sound` wins, then the closest folder at or above the project with a sound for that event, then the global sound. `--event done|action` picks the event for a plain `notify`; without it the `default` sound is used.

Sounds are names from `/System/Library/Sounds` (Basso, Blow, Bottle, Frog, Funk, Glass, Hero, Morse, Ping, Pop, Purr, Sosumi, Submarine, Tink) or `none` for silent. An unknown name is rejected with the list of valid ones. An explicit `--sound` always wins over the configured sound.

Settings live in `~/.config/iconotify/config.json`:

```json
{
  "defaultImage": "/Users/me/Library/Application Support/iconotify/images/<sha256>.png",
  "projects": {
    "/Users/me/code/my-app": {
      "image": "/Users/me/Library/Application Support/iconotify/images/<sha256>.png",
      "sounds": { "done": "Hero", "action": "Funk" }
    }
  },
  "sounds": { "done": "Glass", "action": "Ping" }
}
```

## Ask your agent

Connecting a tool (in the app, `iconotify setup` or `iconotify connect`) also teaches it to drive Icon Notify: Claude Code gets a skill in `~/.claude/skills/iconotify/`, Codex and Gemini CLI get a short marked block in `~/.codex/AGENTS.md` or `~/.gemini/GEMINI.md`. Each points at `iconotify agent-guide`, a one-line-per-task command reference. Disconnect removes exactly that skill or block, after a backup. Then just ask:

- "Set the notification icon for this project to ~/logo.png"
- "Use the Hero sound when you finish in this repo"
- "Turn off notifications for this project"
- "Pause all notifications"
- "Clear this project's notification history"

The agent reads the state with `iconotify status --json` (also `--json` on `icon list`, `sound list`, `history`, `doctor` and `config get`), runs the command, and the app updates by itself. `--project` on the icon, sound, project and history commands resolves to the project root, like notifications do.

## Claude Code hooks

`iconotify notify --hook` reads the hook JSON from stdin (or from the last argument, as Codex passes it), uses its `cwd` as the project and posts with the title "Claude Code - <folder>". A `Stop` event shows the first sentence of Claude's last reply (`last_assistant_message`, or the end of `transcript_path` when that is missing) and plays the `done` sound; a `Notification` event shows the event's `message`, for example "Claude needs your permission to use Bash", and plays the `action` sound. `--title` and `--message` still override. Hook mode never prints anything and always exits 0, so it cannot break Claude Code.

`iconotify setup` adds this for you. By hand, put it in `~/.claude/settings.json` (or a project's `.claude/settings.local.json`):

```json
{
  "hooks": {
    "Stop": [{ "hooks": [{ "type": "command", "command": "iconotify notify --hook" }] }],
    "Notification": [{ "hooks": [{ "type": "command", "command": "iconotify notify --hook" }] }]
  }
}
```

Add `--sound <name>` or `--source <name>` to a hook command to override the configured sound for that event. Use the full path (for example `~/.local/bin/iconotify`) if the install folder is not on the `PATH` that Claude Code sees.

## Other AI tools

**Codex** runs its `notify` command after each finished turn, with the JSON (`type: "agent-turn-complete"`, `cwd`, `last-assistant-message`) as the last argument. In `~/.codex/config.toml`, above any `[table]`:

```toml
notify = ["iconotify", "notify", "--hook"]
```

Codex hooks (`~/.codex/hooks.json`, same shape as Claude Code's) can add a banner when Codex asks for approval: add `iconotify notify --hook` under `PermissionRequest` (and `Stop`, instead of `notify`). Codex asks you to trust new hooks before it runs them.

**Gemini CLI** hooks live in `~/.gemini/settings.json`. `AfterAgent` gives a `done` banner with the first sentence of `prompt_response`; `Notification` gives an `action` banner with its `message`:

```json
{
  "hooks": {
    "AfterAgent": [{ "hooks": [{ "type": "command", "command": "iconotify notify --hook" }] }],
    "Notification": [{ "hooks": [{ "type": "command", "command": "iconotify notify --hook" }] }]
  }
}
```

**Any other tool or script:**

```sh
iconotify notify --event done --source MyTool --message "Build finished"
iconotify notify --event action --source MyTool --message "Needs your input"
```

Unknown hook JSON still works: iconotify uses its `cwd` (or the current folder) and posts a `done` banner saying "Finished".

## How it works

- macOS always shows the icon of the app that sends a notification. `osascript` banners show Script Editor, and `terminal-notifier -appIcon` is ignored on current macOS. So iconotify generates a tiny helper app per image and posts from it.
- For each distinct image it builds `~/Library/Application Support/iconotify/apps/iconotify-<shorthash>.app`, where `<shorthash>` is the start of the image's SHA-256, with bundle ID `io.github.abutir.iconotify.<shorthash>`. A new image always gets a new app, so macOS never shows a cached old icon.
- New helpers are named "Icon Notify - <project folder>" (or "- default") so you can tell them apart in System Settings; a helper that already exists keeps its name when it is rebuilt, so its permission is untouched.
- The bundle holds an `Info.plist` (`LSUIElement`, so it never shows in the Dock, and `CFBundleIconFile`), an `AppIcon.icns` made with `sips` and `iconutil`, and a copy of the iconotify binary itself. It is ad-hoc signed with `codesign --force -s -`.
- `iconotify notify` launches the helper through LaunchServices (`open -n -g -a <helper> --args ...`). The binary sees that it runs inside a helper bundle, asks UserNotifications for permission, records its notification settings in `apps/iconotify-<shorthash>.status.json`, posts the banner and exits. Helper errors go to `~/Library/Application Support/iconotify/helper.log`.
- The sound belongs to the notification (`UNNotificationSound(named:)`), so it follows your settings: Focus, and the per-app "Play sound for notifications" switch. That API cannot read `/System/Library/Sounds`, so the chosen `.aiff` is copied into the helper's `Contents/Resources` the first time it is used, and the helper is re-signed.
- At notify time the CLI records where the agent runs: the host app's bundle ID (`__CFBundleIdentifier`, else the first parent process inside an `.app`), the controlling tty of the nearest parent that has one, and `ITERM_SESSION_ID` or `TERM_SESSION_ID`. They go to the helper as arguments and into the banner and the history entry.
- The banner carries the project path and that session. Clicking it launches the helper again without a payload; the helper waits up to 5000 ms for the click. With `click-action` `terminal` (the default) it selects the Terminal or iTerm2 tab whose tty matches through `osascript` (needs Automation permission; without it the app still comes forward) and runs `open -b <bundle id>`. With `app`, or when no host is known, it opens `iconotify://project?path=...` with Icon Notify.app, which comes to the front with that project selected. If the click details never arrive, the app still opens with the latest project on top. Older configs with `openOnClick: false` act as `nothing`.
- Icon Notify.app (bundle ID `io.github.abutir.iconotify`) is the same binary in a regular app bundle, with the built-in robot icon. The robot image and the setup prompt are linked into the binary, so every copy of it has them.
- Each helper's `Info.plist` records the SHA-256 of the iconotify binary it was built from. After you rebuild or upgrade iconotify, the next notification rebuilds the helper with the new binary under the same bundle ID.

## Troubleshooting

Run `iconotify doctor` (add `--project <path>` for a project with its own icon). It shows which helper and icon apply, asks that helper for its macOS settings, and prints the fix for each problem. `iconotify notify` also warns when it already knows a setting is off.

Each icon has its own entry named "Icon Notify - <folder>" (helpers made by older versions are named "iconotify") in System Settings > Notifications. Pick the one with the icon you are fixing. Open the pane with:

```sh
open "x-apple.systempreferences:com.apple.Notifications-Settings.extension"
```

- **Not allowed:** System Settings > Notifications > Icon Notify (the one with this icon) > turn on Allow notifications. Once you have clicked Don't Allow, macOS does not ask again; this switch is the only way back.
- **Never asked:** run `iconotify notify --title Test --message Hello` and click Allow on the prompt. The first banner for each new image asks once. Banners sent while that prompt is still open are dropped.
- **No banner but allowed:** the alert style is None. Set it to Banners or Alerts.
- **No sound:** turn on "Play sound for notifications" for that Icon Notify entry, and check the sound name with `iconotify sound list`.
- **Focus / Do Not Disturb:** an active Focus hides banners. macOS has no public API for this, so iconotify can only remind you to check Control Center > Focus.
- **Banners from a helper disappear after a rebuild:** macOS may treat the rebuilt helper as a new app. Allow it again in System Settings > Notifications, or run `iconotify doctor` to see its state.
- **Start over:** delete `~/Library/Application Support/iconotify/apps/`; the helpers are rebuilt on the next notification.

## Uninstall

`iconotify uninstall` lists what it will remove and asks first (`--yes` skips the question):

- the `iconotify` command it runs from (and `~/.local/bin/iconotify`), `~/Applications/Icon Notify.app`, `~/Library/Application Support/iconotify` (helper apps, copied images, history) and `~/.config/iconotify`;
- the iconotify hooks in Claude Code (`~/.claude/settings.json` and `settings.local.json`), Codex and Gemini CLI, the Claude Code skill and the marked blocks in `AGENTS.md` and `GEMINI.md`, the same way `disconnect` does: a backup first, every other key and hook kept;
- the exact `export PATH=...` line the installer added to `~/.zprofile`, after a backup.

The apps are unregistered from Launch Services. Images you picked from other folders are never touched. macOS may still list "Icon Notify" entries under System Settings > Notifications until you restart or log out. `make uninstall` only removes the binary and the app.

## License

MIT, see [LICENSE](../LICENSE).
