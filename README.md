# Icon Notify

macOS notifications for your AI coding agents, with a different icon and sound for every project.

<img src="Resources/icon.jpg" alt="Icon Notify robot icon" width="128">

## See it

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/app-dark.gif">
  <img src="docs/images/app-light.gif" alt="The Icon Notify app: projects with their own icons, picking an icon and a sound" width="880">
</picture>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/guide-dark.gif">
  <img src="docs/images/guide-light.gif" alt="The setup guide, step by step" width="880">
</picture>

## Install

```sh
curl -fsSL https://raw.githubusercontent.com/abutir/iconotify/main/install.sh | bash
```

This downloads the latest release, installs the `iconotify` command and the Icon Notify app, connects the AI tools it finds and opens the app on its setup guide. No developer tools needed.

When the first banner arrives, macOS asks whether "Icon Notify" may send notifications. Click **Allow**.

## How it works

- When an agent finishes or needs you, a banner shows up with that project's own icon and sound.
- Click the banner to jump back to the terminal (or editor) the agent runs in.
- Works with Claude Code, Codex and Gemini CLI, and with any script through `iconotify notify`.
- The Icon Notify app lists your projects with their recent notifications, icons and sounds.

## Customize

```sh
# Icon for the project in the current folder (a PNG or JPG file, or an https link)
iconotify icon set ~/Pictures/logo.png --project .

# Sound when the agent finishes, and when it needs you
iconotify sound set done Hero
iconotify sound set action Ping

# Open the app to change everything with clicks
iconotify app
```

## Let your AI agent set it up

```sh
iconotify agent-prompt --copy
```

Paste the copied prompt into Claude Code, Codex, Gemini CLI or any other coding agent. Once connected, you can also just ask your agent things like "use the Hero sound when you finish in this repo".

## Uninstall

```sh
iconotify uninstall
```

It lists what it will remove and asks first. Your other settings are kept, and every tool config it edits is backed up.

## Requirements

macOS 13 or later, on Apple silicon or Intel.

## More

All commands, config keys, hook details, how it works, building from source and releasing: [docs/REFERENCE.md](docs/REFERENCE.md).

## License

MIT, see [LICENSE](LICENSE). Demo photos: [image credits](docs/images/CREDITS.md).
