# Notch Status

Your Claude Code sessions, live in the MacBook notch.

- **Working:** an orange dot spinner beside the notch, a pie of finished steps, and a soft glow.
- **Needs you:** the notch pulses yellow, with a soft sound, when a session asks a question or waits for permission.
- **Done:** a green check, and a green flash as it finishes.

Hover over the notch to open the panel. It lists each session with its title, what it's doing, and its
steps. Click a session to jump to it in Claude. When a session asks for permission, **Allow** and **Deny**
buttons appear right in the notch.

Works with Claude Code in the Claude desktop app and in the terminal. On a Mac without a notch, it sits
at the top center of the screen.

## Install

1. Download `NotchStatus-1.0.0.dmg`, open it, and drag **Notch Status** onto **Applications**.
2. Open Notch Status from Applications. macOS will say it can't verify the app, because this build isn't
   notarized by Apple. Click **Done**, then go to **System Settings → Privacy & Security**, scroll down,
   and click **Open Anyway** next to Notch Status. You only do this once.
3. Notch Status asks to **connect to Claude Code**. Click **Connect**. This adds a few hooks to
   `~/.claude/settings.json` (backed up first to `settings.json.bak-notchstatus`).
4. Start or continue a Claude Code session. Sessions that were already running may need a restart to pick
   up the hooks.

You don't need to keep it running or add it to Login Items. Claude Code's hooks start Notch Status when a
session is active, and it quits itself after 5 idle minutes.

Requires macOS 14 or later and Claude Code. Runs on Apple Silicon and Intel Macs.

## Settings

Right-click the notch while the panel is open:

- **Sound when Claude needs you:** on or off.
- **Connect / Disconnect from Claude Code:** adds or removes its hooks.
- **Quit Notch Status.**

## How it works

Claude Code runs a small helper (`~/.notch-status/bin/notch-hook`) on each session event: a prompt, a
tool call, a permission request, the end of a turn. The helper writes a small status file per session to
`~/.notch-status/sessions/`, and the app reads those files. For a permission prompt, the helper waits up
to 25 seconds for an Allow or Deny click in the notch; without a click, Claude's own dialog takes over.

For sessions in the Claude desktop app, Notch Status also reads the app's own session records, to show
their titles and open them when clicked.

Everything stays on your Mac. Notch Status makes no network requests.

## Uninstall

Right-click the notch, choose **Disconnect from Claude Code**, then quit it and move it to the Trash.
To also delete its data, remove the `~/.notch-status` folder.

## Build from source

```bash
./build.sh dmg
```

This builds a universal app into `build/` and a DMG into `dist/`. It needs the Xcode command line tools.
To sign and notarize, set `SIGN_ID` to your "Developer ID Application" identity and `NOTARY_PROFILE` to a
`notarytool` keychain profile, then run the same command.

## License

MIT. See [LICENSE](LICENSE).
