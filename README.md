<p align="center">
  <img src="docs/icon.png" width="128" alt="Headroom icon">
</p>

<h1 align="center">Headroom</h1>

<p align="center">Your Claude and Codex usage limits, always visible in the macOS menu bar.</p>

---

Headroom shows how much of your **session** (5-hour) and **weekly** limits you have used on your
Claude and Codex subscriptions, for example `42% · 18%`. Click it for progress bars, reset times
and a per-model breakdown.

## Install

### Homebrew

```sh
brew install --cask dominik-glaetzle/tap/headroom
```

If Homebrew says the tap is untrusted, run `brew trust dominik-glaetzle/tap` and try again.

### Manual

1. Download `Headroom.zip` from the [latest release](../../releases/latest) and unzip it.
2. Move `Headroom.app` to `/Applications`.
3. The app is not notarized, so the first time you open it, right-click it and choose **Open**
   (or run `xattr -dr com.apple.quarantine /Applications/Headroom.app`).

Requires macOS 14 or later.

## Connect your accounts

Headroom reads the login of the official command-line tools, so it uses your own account
and never asks for a password.

| Service | What you need | How to connect |
| --- | --- | --- |
| Claude (Pro / Max) | [Claude Code](https://docs.anthropic.com/en/docs/claude-code/setup) | `claude auth login` |
| Codex (ChatGPT plan) | [Codex CLI](https://github.com/openai/codex#installation) | `codex login` |

You can also click **Connect** next to a service in the Headroom menu. That opens Terminal with
the login command, and Headroom picks up the new login automatically once you're signed in.

The first time Headroom reads the Claude Code login, macOS asks whether `security` may access the
`Claude Code-credentials` Keychain item. Choose **Always Allow**.

If a login expires, open Claude Code or Codex once (they refresh their own tokens) or use
**Reconnect** in the settings menu.

## Settings

The gear menu lets you:

- turn Claude or Codex on or off
- show only the session percentage in the menu bar, or session and weekly
- launch Headroom at login

## Privacy

- Tokens are read on your Mac from the Keychain (`Claude Code-credentials`), `~/.claude/.credentials.json`
  or `~/.codex/auth.json`. Headroom never writes, stores or refreshes them.
- They are sent only to the services they belong to: `api.anthropic.com` for Claude and
  `chatgpt.com` for Codex. There are no analytics and no other network requests.
- Usage is refreshed every 5 minutes and whenever you open the menu.

Headroom uses the same undocumented usage endpoints the official apps use. They may change without notice.

## Build from source

```sh
git clone https://github.com/dominik-glaetzle/headroom.git
cd headroom
open Headroom.xcodeproj   # then Product ▸ Run
```

or from the terminal:

```sh
xcodebuild -project Headroom.xcodeproj -scheme Headroom -configuration Release -derivedDataPath build build
cp -R build/Build/Products/Release/Headroom.app /Applications/
```

Building needs Xcode 26 or later, because the app icon is an Icon Composer file (`Headroom/AppIcon.icon`).
The Xcode project is generated from `project.yml` with [XcodeGen](https://github.com/yonaskolb/XcodeGen).
After adding files, run `xcodegen generate`.

To publish a release, push a tag such as `v1.0.0`. The GitHub workflow builds the app and attaches `Headroom.zip`.

## Disclaimer

Headroom is an independent project, not affiliated with Anthropic or OpenAI. Claude and Codex
are trademarks of their respective owners.

## License

[MIT](LICENSE)
