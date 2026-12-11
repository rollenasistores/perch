# Perch User Guide & Tutorials

Welcome to **Perch** — a native macOS notch dashboard that turns the area around your MacBook notch into a fast, glanceable workspace for media, calendar, quick launch, notes, focus sessions, and developer tools.

---

## 1. Installation & Permissions

1. Download `Perch-<version>.zip` from [GitHub Releases](https://github.com/rollenasistores/perch/releases/latest).
2. Unzip and drag **Perch.app** into `/Applications`, then open it.
3. Hover your cursor over the notch (or top-center pill on non-notch displays) to open the expanded dashboard.

### Optional Permissions (Only Asked When You Use Them)
- **Calendar:** Shows your next upcoming event inside the Calendar column.
- **Automation (Spotify / Music):** Displays Now Playing artwork, track progress, and playback controls.
- **Camera:** Enables the live **Mirror** preview widget inside the notch.

---

## 2. The 6-Column Notch Dashboard (Home Tab)

Hovering the notch opens Perch's 6-column OLED dashboard:

1. **Now Playing:** Live album art, track title/artist, real-time scrubber, and previous / play-pause / next controls for Spotify and Apple Music.
2. **Calendar:** Current month, `+` shortcut to Calendar.app, your next upcoming event, and a 3-day date strip (Yesterday / Today / Tomorrow).
3. **Quick Launch:** A 2×3 grid of native macOS app icons (Terminal, Safari, Finder, Notes, Calendar) plus a `+` button for Settings.
4. **Quick Note:** Click *"What's on your mind?"* to jot down a persistent note that saves automatically with a relative timestamp.
5. **Focus / Pomodoro Timer:** Built-in 25-minute Pomodoro focus timer with reset, play/pause, and 5-minute break controls. When running, the closed notch shows a live countdown beside the physical notch.
6. **Mirror:** Click to toggle a quick front-camera preview right inside the notch — handy before joining a call.

---

## 3. Extra Tabs

Use the icon strip along the top of the open notch to switch tabs:
- **Agents:** Monitor live Claude Code sessions and answer permission prompts without switching back to your terminal.
- **Ask:** Quick prompt bar to ask Claude from anywhere.
- **Shelf:** Drag and drop files onto the notch to hold them temporarily while switching windows or spaces.
- **Clipboard:** Quick access to recent clipboard history.
- **Usage:** Track AI usage at a glance.
- **System:** Live CPU, temperature, and battery stats.

---

## 4. Tips & Troubleshooting

- **Resize the notch:** Open **Settings** (gear icon in the top-right of the open notch) to adjust the notch scale (`Small`, `Medium`, `Large`), theme colors, and visible tabs.
- **Build from source:**
  ```bash
  git clone https://github.com/rollenasistores/perch.git
  cd perch
  scripts/build.sh --run
  ```
