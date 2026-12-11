<p align="center">
  <img src="docs/icon.png" width="96" alt="">
</p>

<h1 align="center">Perch</h1>

<p align="center">
  A Mac notch app built around Claude Code.<br>
  Answer permission prompts, watch every session, and keep an eye on your Mac without leaving what you're doing.
</p>

<p align="center">
  <img src="docs/home.png" width="880" alt="Perch expanded 6-column notch dashboard: Now Playing, Calendar, Quick Launch, Quick Note, Focus Timer, and Mirror">
</p>

<p align="center">
  <img src="docs/approval-diff.png" width="880" alt="A Claude Code edit request shown in the notch with the lines it removes and adds">
</p>

## What it does

👉 **New to Perch?** Read the [User Guide & Tutorials](docs/GUIDE.md) for the 6-column notch dashboard (Now Playing, Calendar, Quick Launch, Quick Note, Focus Timer, Mirror) and setup tips.

**For Claude Code**

- **Approvals in the notch.** Permission prompts appear in the notch with Allow, Deny and "Answer in terminal". Edits show the lines they remove and add. "Always" remembers one exact shell command.
- **Every session at a glance.** Working, needs you, done or stopped, for each session from the last 12 hours. The notch pops out with a sound when a long task finishes.
- **Project status.** Branch, changed files, pull request checks and running dev servers for the selected session.
- **Ask Claude.** Type a quick question and read the answer in the notch. It runs through the `claude` command-line tool on your Mac.
- **Usage and cost.** Tokens for today and for the current 5-hour session, with what they would cost at API list prices.

**For the rest of your day**

- **Now Playing** for Spotify and Apple Music, with artwork and controls.
- **Timer and Pomodoro**, with the countdown beside the notch.
- **File shelf.** Drag files onto the notch to park them, drag them back out anywhere.
- **Clipboard history** with search and pins.
- **Volume and brightness** as a slim bar under the notch instead of the system overlay.
- **Temperature and system.** CPU and GPU temperature, load on every core, memory, disk, fans, power draw and battery health. No admin password needed.
- **Next calendar event** with a countdown.

<p align="center">
  <img src="docs/system.png" width="760" alt="The system tab: CPU and GPU temperature, memory, disk, fans, power and battery">
</p>

## Requirements

- macOS 14 Sonoma or later. Designed for MacBooks with a notch; on other displays it shows as a pill at the top of the screen.
- Xcode command-line tools (Swift 5.9 or later), only if you build from source.
- [Claude Code](https://claude.com/claude-code) for the Claude features. Everything else works without it.

Perch has been built and run on an Apple Silicon MacBook Pro. The release also contains an Intel build, which has not been tested.

## Install

With Homebrew:

```bash
brew install --cask rollenasistores/tap/perch
```

Or download `Perch-0.1.0.zip` from the [latest release](https://github.com/rollenasistores/perch/releases/latest), unzip it and move Perch to Applications.

Perch is not notarized by Apple yet. If you download the zip yourself, macOS will refuse to open it the first time: open **System Settings › Privacy & Security** and choose **Open Anyway**, or run `xattr -dr com.apple.quarantine /Applications/Perch.app`. The Homebrew install does this step for you.

## Build from source

```bash
git clone https://github.com/rollenasistores/perch.git
cd perch
scripts/build.sh --run
```

This builds `build/Perch.app`, signs it ad hoc and starts it. `scripts/release.sh` builds the universal zip used for releases.

## Claude Code approvals

To send Claude Code permission prompts to the notch, open Perch's settings (the gear in the open notch) and turn on **Answer permission prompts from the notch**. That adds a `PermissionRequest` hook to `~/.claude/settings.json` and saves a backup beside it. Turning it off removes the hook. If Perch is closed, or you don't answer within a minute, the prompt appears in the terminal as usual.

## Permissions

Perch asks only for what a feature needs, when you first use it:

| Permission | Used for |
| --- | --- |
| Automation (Spotify, Music) | Reading the current track and sending play, pause and skip |
| Calendar | Showing your next event |
| Accessibility | Only if you replace the system volume and brightness overlay |

Because the app is signed ad hoc, macOS forgets the Accessibility grant each time you rebuild or update.

## Privacy

Perch has no account, no analytics and no server. It reads Claude Code's transcripts and settings from `~/.claude` on your Mac and keeps its own files in `~/.perch`. The only network use is what you start yourself: "Ask Claude" through the `claude` tool, and pull request checks through `gh` if you have it installed.

## Good to know

- Session status comes from the transcripts Claude Code saves, so it shows whether Claude is working or has finished, not whether the terminal is still open.
- Dollar figures are API list prices for the tokens used. A Claude subscription is not billed that way.
- Apple does not document which temperature sensor is which. Perch reads the sensors the system names as CPU cores and GPU.

## Repository layout

```
Sources/Perch/   the app (Swift, SwiftUI and AppKit)
Resources/       Info.plist and the icon
scripts/         build.sh and the icon generator
web/             the landing page (Next.js)
```

Perch is an independent project and is not affiliated with Anthropic.
