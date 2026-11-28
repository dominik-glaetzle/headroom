<p align="center">
  <img src="docs/icon.png" width="128" alt="Headroom icon">
</p>

<h1 align="center">Headroom</h1>

<p align="center">Your Claude, Codex and Antigravity usage limits, always visible in the macOS menu bar.</p>

---

Headroom shows how much of your **session** (5-hour) and **weekly** limits you have used on your
Claude, Codex and Antigravity subscriptions, for example `42% · 18%`. Click it for progress bars, reset times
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
| Antigravity (Google account) | [Antigravity CLI](https://antigravity.google) (`agy`) | run `agy` and sign in |

You can also click **Connect** next to a service in the Headroom menu. That opens Terminal with
the login command, and Headroom picks up the new login automatically once you're signed in.

The first time Headroom reads a login from the Keychain, macOS asks whether `security` may access it
(`Claude Code-credentials` for Claude, `gemini` for Antigravity). Choose **Always Allow**.

For Antigravity, the menu shows one row per model family (Gemini Pro, Gemini Flash, Claude & GPT),
and the menu bar shows the family closest to its limit.

Antigravity logins expire after an hour. When that happens, Headroom runs `agy models` in the background,
which lets the CLI refresh its own login.

If a Claude or Codex login expires, open Claude Code or Codex once (they refresh their own tokens) or use
**Reconnect** in the settings menu.

## Settings

The gear menu lets you:

- turn Claude, Codex or Antigravity on or off
- show only the session percentage in the menu bar, or session and weekly
- launch Headroom at login

## Privacy

- Tokens are read on your Mac from the Keychain (`Claude Code-credentials`, and `gemini` / `antigravity`
  for Antigravity), `~/.claude/.credentials.json` or `~/.codex/auth.json`. Headroom never writes, stores or refreshes them.
- They are sent only to the services they belong to: `api.anthropic.com` for Claude,
  `chatgpt.com` for Codex and `daily-cloudcode-pa.googleapis.com` for Antigravity. There are no analytics and no other network requests.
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

Headroom is an independent project, not affiliated with Anthropic, OpenAI or Google. Claude, Codex
and Antigravity are trademarks of their respective owners.

## License

[MIT](LICENSE)
