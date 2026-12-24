<p align="center"><img src="docs/assets/studio.svg" width="84" alt="Ally, the Brim hat"></p>
<h1 align="center">Brim</h1>
<p align="center"><strong>For Touch Bar &amp; Notch Macs.</strong><br>Started as a native MacBook Touch Bar studio — now built for both physical Touch Bars and MacBook Notches.<br>Keep every Touch Bar widget and layout you love when you upgrade to a Notch MacBook, plus unlock Notch-only extras.</p>
<p align="center">Free and open source · MIT · macOS 13 or later · Apple silicon and Intel · 59 native Swift widgets + Study &amp; Work Sessions · 0% idle CPU</p>
<p align="center"><a href="https://github.com/Caylum-Hudson/brim/releases/latest/download/Brim.dmg"><strong>Download Brim.dmg</strong></a>　·　<a href="https://caylum-hudson.github.io/brim/">Website &amp; Widget Demos</a>　·　<a href="FIRST-RUN.md">Setup guide</a>　·　<a href="CHANGELOG.md">Changelog</a></p>

### Native Touch Bar mode (physical Touch Bar Macs)
![Brim in Touch Bar mode showing Touch Bar on, physical Touch Bar preview, macOS Control Strip, and clean Touch Bar-only widget library](docs/screenshots/brim-touchbar.jpg)

### Live Notch Drop-Down mode (Notch Macs & external displays)
![Brim’s expanded notch with a file shelf, AirDrop, clipboard, media and system controls](docs/screenshots/brim-tide.png)

## Built for Touch Bar & Notch Macs — upgrade without starting over

Brim began as a native **Touch Bar** app (built on [MTMR](https://github.com/Toxblh/MTMR)) and physical Touch Bar support remains a first-class core of the app. When you first open Brim, you pick **Mac with a Touch Bar** or **Mac with a Notch**:

- **On a Touch Bar Mac:** Get a clean, dedicated physical Touch Bar studio (`Touch Bar on`). Notch-only widgets and wings stay hidden out of your way — and you can still turn them on anytime under **Settings → Your Mac & Notch features**. Keep Apple’s native Touch Bar per app with **⌘B**, keep Apple’s **macOS Control Strip** on the right, and arrange keys with **Auto-place evenly** or precise pixel placement.
- **On a Notch Mac (or external display):** Your real Mac notch automatically opens above Studio while you edit, and gives you **File Shelf** (PNG/JPG/HEIC/WebP conversion, EXIF strip, Zip peek, inline rename, Merge PDFs, Vision OCR, Custom Shortcuts, 24h TTL), **Recent Tray** (All/Screenshots/Downloads filters, Copy Img, OCR, pins), **AirDrop**, **Rich 20-Item Clipboard** (smart actions, full keyboard nav, per-app ignore, ephemeral privacy), **3-Pad Scratchpad** (clickable markdown checklists & timestamped `.md` append), **Camera Mirror**, and **Meeting & Screen-Share Mode**.
- **Upgrading from a Touch Bar Mac to a Notch Mac?** Bring your exact workspace over — every widget, Study/Work session, palette, custom shortcut, and per-app layout you already love stays intact, and all the Notch-only tools unlock right beside the camera.

## Build your bar right on your Mac

Choose from **59 native Swift widgets** + **Study & Work Sessions** in Studio. On a Notch Mac, drag one straight to the top of your screen and drop it beside the camera or in the row below for a live preview. On a Touch Bar Mac, drop it right onto the hardware preview. Choose **Apply & Save** to keep it.

![Brim in Tide with the notch wings, layout preview and widget library](docs/screenshots/brim-studio.jpg)

- **Move, inspect & transform files without leaving your workflow.** Drag files onto **File Shelf** to convert PNG/JPG/HEIC/WebP, shrink & strip EXIF/GPS, peek inside `.zip` archives without extracting, inline-rename before AirDrop, merge PDFs, run Vision OCR, or trigger a custom Apple Shortcut — plus optional **24h auto-expire** and **Clear After Drag Out**.
- **Keyboard-first Clipboard & 3-Pad Scratchpad.** Search 20 clips with one-click smart actions (*Open URL*, *Strip `utm_*`*, *Copy HEX/RGB/HSL*, *Format JSON*), navigate with **`↑↓` `↵` `⇧↵` `⌘1`–`⌘9` `ESC`**, ignore sensitive apps, and default to zero persistence across sleep/quit. Switch between **3 Scratchpad tabs**, click markdown **`- [ ]`** checkboxes directly, and append timestamped notes to any `.md` file.
- **Zero-idle Meeting & Call controls.** See pre-meeting countdown badges (`in 3m` / `Live`) with 1-click Zoom/Meet/Teams/Webex/FaceTime join from local macOS Calendar (zero accounts), crash-safe **Screen-Share Safe Mode** (auto-restores Desktop icons & DND even after a crash), optional auto-pause/resume for Spotify/Music, and synced mic-mute with opt-in **`⌥⇧M`** hotkey.
- **Per-App Volume Mixer, Color Picker & Quick Converter.** Switch **Calls / Focus / Reset** audio scenes, **Duck −50%**, see active output routing & low AirPods battery alerts (`< 20%`), inspect **WCAG 2.1 AA/AAA** color contrast across 10 recent picks, convert **CSS `px ↔ rem`**, compare 6 world timezones, and convert currencies with offline-cached rates (zero background network polling).
- **0% idle CPU & smart upward-only hover.** Move up into the notch to open Brim — crossing sideways or dragging a window up to tile leaves Brim closed. Only one popover opens at a time, and every polling timer & GPU layer pauses completely when collapsed or asleep (with automatic Low Power Mode throttling). Press **`⌥⇧T`** anytime from the keyboard.
- **Pick a coordinated palette.** Under **Settings → Appearance**, try Tide, Iris or Daybreak. The editor and drop-down change together while keeping individual widget colours editable.

[Click any widget on the website for live demos](https://caylum-hudson.github.io/brim/#widgets) · [Compare the three palettes](https://caylum-hudson.github.io/brim/#palettes) · [See the 3-step tutorial](docs/screenshots/brim-tutorial.jpg)

## Open your study setup with one button

Tap **Study** before a lecture. Brim can create a new macOS Desktop, open Notes and Calendar, and bring up your course page and inbox in a fresh browser window. Add an Apple Shortcut to silence notifications until class ends.

[![Configure a Study button with apps, websites and an optional Shortcut](docs/screenshots/brim-study.jpg)](FIRST-RUN.md#start-a-study-or-work-session)

1. Add **Study mode** or **Work mode** under **Studio → Sessions & notch**. Rename the button for a course or project.
2. Choose up to **12 apps** and paste up to **20 links**, one per line. Add an Apple Shortcut for Focus, music, or a timer.
3. Enable **Open on a new Desktop** for a separate Space. Choose **Review & run…** to try it, then **Apply & Save**. Brim asks for approval the first time you run each combination on a Mac.

New Desktop uses Accessibility to control Mission Control. Window placement depends on the app. Brim may close and reopen existing windows in some single-window apps, including Spotify. [Read the setup guide](FIRST-RUN.md#start-a-study-or-work-session) for details.

## What belongs on your bar?

**macOS 13 or later · Intel and Apple silicon · 59 native Swift widgets + Sessions · v0.22.0**

Explore interactive descriptions and screen recordings for every widget on the [Brim website](https://caylum-hudson.github.io/brim/#widgets):

| If you want to… | Try these widgets |
| --- | --- |
| Turn your Mac notch into a workspace | **File Shelf** (PNG/JPG/HEIC/WebP convert, EXIF strip, Zip peek, inline rename, Merge PDFs, Vision OCR, Custom Shortcut, 24h TTL), **Recent Tray** (All/Screenshots/Downloads filters, Copy Img, OCR, pins), **AirDrop Zone**, **Rich 20-Item Clipboard** (smart actions, keyboard nav, app ignore, privacy toggle), **3-Pad Scratchpad** (clickable checklists, `.md` append), **Meeting & Screen-Share Mode** (countdown, crash-safe restore, `⌥⇧M`), **Camera Mirror**, **Pin Open**, **Active Profile Pill**, **Mini Media** |
| Get to an app or window quickly | **Window snap** (halves, thirds `⅓`, two-thirds `⅔`, maximize, center & Move to Next Display), **App**, **App block**, **Dock**, **Spotlight**, **Mission Control**, **App windows**, **Group**, **Shortcut** |
| Run calls & audio effortlessly | **Per-App Volume Mixer** (Master + per-app sliders/mute, Calls/Focus scenes, Duck −50%, output route), **Audio Output Picker** (low AirPods battery alert pill), **Mic mute** (synced with Meeting Mode), **Now Playing** (event-driven + popover scrub), **Volume slider**, **Play / pause**, **Previous / Next** |
| Keep track of your day & convert fast | **Up next** (Calendar events vs Reminders + 1-click meeting Join), **Weather** (no API key), **Focus timer** (Pomodoro + DND sync + collapsed menu-bar countdown), **Quick convert** (CSS `px ↔ rem`, 6-city World Clock, offline-cached FX), **Clock**, **Date** |
| Check your Mac & catch CPU hogs | **CPU Guard** (12s sustained-spike threshold, per-app allowlist, thermal/memory pressure & energy impact), **System Monitor**, **CPU**, **Memory**, **GPU**, **Temperature**, **Network speed**, **Battery** |
| Switch display, colour & power modes | **Keep Awake** (30m/1h/2h/∞ + auto-stop at 20% battery + while-app-open rule), **Color picker** (native loupe, 10-swatch history, WCAG 2.1 AA/AAA contrast checker), **Dark mode**, **Night Shift**, **Do Not Disturb**, **Sleep**, **Brightness slider** |
| Share screen or send quick keys | **Capture area**, **Input source**, **Escape**, **Forward delete**, **Dismiss bar** |

![Browse view showing Brim widgets across Notch & Shelf, Display & keyboard, Navigation, Sound & media, and Time & status](docs/screenshots/brim-browse.jpg)

**Keep Apple's controls & per-app defaults.** Click **+ macOS Control Strip** in the layout toolbar to keep Apple's expandable controls on the right, or click the Brim hat icon in the menu bar and choose **Use native bar in current app** (`⌘B`) so apps like Logic Pro or Safari keep their built-in Touch Bar.

![Iris selected in Appearance with the on-screen bar settings below](docs/screenshots/brim-settings.jpg)

## Create your own shortcuts

Turn on **Settings → Developer mode** to make a button for any keyboard shortcut (Copy, Paste, Undo, or app-specific hotkeys). Add it from **Studio → My widgets** and choose **Apply & Save**. [Create a custom button step by step](FIRST-RUN.md#create-a-custom-widget).

## Install on your Mac

1. [Download Brim.dmg](https://github.com/Caylum-Hudson/brim/releases/latest/download/Brim.dmg) and open it in Finder.
2. Drag **Brim** onto **Applications**. Quit any running copy before replacing it. Your saved layouts carry over.
3. Eject the disk image. Open **Applications → Brim** and walk through the 3-step **Welcome to Brim** tutorial.

Or install with [Homebrew](https://brew.sh/):

```sh
brew tap caylum-hudson/tap && brew install --cask brim
```

No Terminal, Node.js, or developer tools required. One universal download works on both Apple Silicon and Intel Macs (macOS 13+).

> [!IMPORTANT]
> This build is ad-hoc signed and hasn’t been notarized by Apple. If macOS says it can’t verify the developer, review [Apple’s guidance](https://support.apple.com/en-us/102445). Only if you trust the download, use **System Settings → Privacy & Security → Open Anyway** after the first launch attempt. Stop if macOS reports damage or malware.

[Release notes and checksum](https://github.com/Caylum-Hudson/brim/releases/latest) · [Tips & hidden settings](https://caylum-hudson.github.io/brim/tips.html) · [Build from source](#build-from-source)

**Next step → [Build your first bar](FIRST-RUN.md)**

## Before you start

- Keyboard, media, and Window snap shortcuts need Accessibility access. Use **Settings → Review Accessibility settings** and then **Recheck access**. You can build layouts and use Notch Drop-Down (`⌥⇧T`) without granting this.
- Physical Touch Bar integration uses private macOS Touch Bar APIs; macOS updates can change their behavior.

## Build from source

<details>
<summary>Optional developer instructions</summary>

Install Apple’s Command Line Tools, Python 3, and Node.js 22.12 or later with npm. Quit a running local copy before rebuilding.

```sh
git clone https://github.com/Caylum-Hudson/brim.git &&
cd brim &&
npm ci --ignore-scripts &&
./build-local.sh &&
open "../Brim.app"
```

For browser-only development, run `npm run dev`. Use `npm run build` followed by `npm start` to preview the production bundle. Run `npm run lint` and `npm test` for cross-platform checks.

To produce a universal installer, run `./scripts/package-mac.sh`. It builds in a temporary directory, verifies the disk image, and writes `Brim.dmg` and `SHA256SUMS.txt` to `local-build/release/`.

</details>

## Project

Licensed under the [MIT License](LICENSE). Built on [MTMR Designer](https://github.com/josmanvis/mtmr-designer) and [MTMR](https://github.com/Toxblh/MTMR).

[Build and verification notes](VERIFICATION.md) · [Change history](CHANGELOG.md) · [Report a problem](https://github.com/Caylum-Hudson/brim/issues)
