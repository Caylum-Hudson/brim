<p align="center"><img src="docs/assets/studio.svg" width="84" alt="Ally, the Brim hat"></p>
<h1 align="center">Brim</h1>
<p align="center"><strong>Widgets and files, right in your Mac’s notch.</strong><br>Move up into the notch for music, timers, File Shelf, AirDrop and your clipboard history.<br>No notch? Brim drops from the top of an external display, or floats above the Dock.</p>
<p align="center">Free and open source · MIT · macOS 13 or later · Apple silicon and Intel · 59 native Swift widgets + Study &amp; Work Sessions · 0% idle CPU while the notch is closed</p>
<p align="center"><a href="https://github.com/Caylum-Hudson/brim/releases/latest/download/Brim.dmg"><strong>Download Brim.dmg</strong></a>　·　<a href="https://caylum-hudson.github.io/brim/">Website &amp; Widget Demos</a>　·　<a href="FIRST-RUN.md">Setup guide</a>　·　<a href="CHANGELOG.md">Changelog</a></p>

![The open notch in Tide: layout name, pin and mirror on the left, music, timer and live readings in the middle, files, AirDrop and clipboard on the right](docs/screenshots/brim-tide.png)

## Build your bar right on your Mac

Choose from **59 native Swift widgets** + **Study & Work Sessions** in Studio. Your real Mac notch opens above Studio while you edit. Drag a widget straight to the top of your screen and drop it into any section of the notch for a live preview. Choose **Apply** to keep it.

![Brim Studio in Tide, with layouts at the top and the widget library below](docs/screenshots/brim-studio.jpg)

- **Move, inspect & transform files without leaving your workflow.** Drag files onto **File Shelf** to convert PNG/JPG/HEIC/WebP, shrink & strip EXIF/GPS, peek inside `.zip` archives without extracting, inline-rename before AirDrop, merge PDFs, run Vision OCR, or trigger a custom Apple Shortcut — plus optional **24h auto-expire** and **Clear After Drag Out**.
- **Keyboard-first Clipboard & 3-Pad Scratchpad.** Search your last 100 copies with one-click smart actions (*Open URL*, *Strip `utm_*`*, *Copy HEX/RGB/HSL*, *Format JSON*), navigate with **`↑↓` `↵` `⇧↵` `⌘1`–`⌘9` `ESC`**, ignore sensitive apps, and default to zero persistence across sleep/quit. Switch between **3 Scratchpad tabs**, click markdown **`- [ ]`** checkboxes directly, and append timestamped notes to any `.md` file.
- **Zero-idle Meeting & Call controls.** See pre-meeting countdown badges (`in 3m` / `Live`) with 1-click Zoom/Meet/Teams/Webex/FaceTime join from local macOS Calendar (zero accounts), crash-safe **Screen-Share Safe Mode** (brings your Desktop icons back even after a crash), optional auto-pause/resume for Spotify/Music, and synced mic-mute with opt-in **`⌥⇧M`** hotkey.
- **App Mixer, Color Picker & Quick Convert.** Switch **Calls / Focus / Reset** audio scenes, **Duck −50%**, see active output routing & low AirPods battery alerts (`< 20%`), inspect **WCAG 2.1 AA/AAA** color contrast across 10 recent picks, convert **CSS `px ↔ rem`**, compare 6 world timezones, and convert currencies with offline-cached rates (zero background network polling).
- **0% idle CPU & smart upward-only hover.** Move up into the notch to open Brim — crossing sideways or dragging a window up to tile leaves Brim closed. Only one popover opens at a time, and a closed notch shows nothing, animates nothing and stops checking system stats, music and Dock badges until you open it (with automatic Low Power Mode throttling). Press **`⌥⇧T`** anytime from the keyboard.
- **Pick a coordinated palette.** Under **Settings → Appearance**, try Tide, Iris or Daybreak. The editor and notch change together. Under **Settings → Notch**, choose the **Glass**, **Dials**, **Color Blocks** or **Classic** look.

[Click any widget on the website for live demos](https://caylum-hudson.github.io/brim/#widgets) · [Compare the three palettes](https://caylum-hudson.github.io/brim/#palettes)

## Make it Liquid Glass

New in 0.25.0: the **Glass** look makes your notch look like Control Center. It’s clear glass, mostly black and white, with a little color where it means something. All your widgets work in it, and their pop-ups match.

![The Glass look open below the camera: music, Do Not Disturb, contrast, sound, File Shelf, AirDrop and battery on clear glass, with notes showing through](docs/screenshots/brim-glass.png)

- **Turn it on.** Choose **Settings → Notch → Look → Glass**. If you’re new to Brim, you can pick it the first time you open it.
- **Clear or tinted.** The **Liquid Glass** slider under **Settings → Appearance** changes the notch, its pop-ups and the Brim window together. **Match macOS** follows your Mac’s own setting.
- **Works best on macOS 26 or later.** Earlier versions show a simpler frosted panel.

## Open your study setup with one button

Tap **Study** before a lecture. Brim can create a new macOS Desktop, open Notes and Calendar, and bring up your course page and inbox in a fresh browser window. Add an Apple Shortcut to silence notifications until class ends.

[![Study Mode settings, with apps, websites, an optional Apple Shortcut and a new Desktop](docs/screenshots/brim-study.jpg)](FIRST-RUN.md#start-a-study-or-work-session)

1. Add **Study Mode** or **Work Mode** under **Studio → Sessions**. Rename the button for a course or project.
2. Choose up to **12 apps** and paste up to **20 links**, one per line. Add an Apple Shortcut for Focus, music, or a timer.
3. Enable **Open on a new Desktop** for a separate Space. Choose **Review & run…** to try it, then **Apply**. Brim asks for approval the first time you run each combination on a Mac.

New Desktop uses Accessibility to control Mission Control. Window placement depends on the app. Brim may close and reopen existing windows in some single-window apps, including Spotify. [Read the setup guide](FIRST-RUN.md#start-a-study-or-work-session) for details.

## What belongs on your bar?

**macOS 13 or later · Intel and Apple silicon · 59 native Swift widgets + Sessions · v0.25.1**

Explore interactive descriptions and screen recordings for every widget on the [Brim website](https://caylum-hudson.github.io/brim/#widgets):

| If you want to… | Try these widgets |
| --- | --- |
| Turn your Mac notch into a workspace | **File Shelf** (PNG/JPG/HEIC/WebP convert, EXIF strip, Zip peek, inline rename, Merge PDFs, Vision OCR, Custom Shortcut, 24h TTL), **Recent Files** (All/Screenshots/Downloads filters, Copy Img, OCR, pins), **AirDrop**, **Clipboard** (last 100 copies) (smart actions, keyboard nav, app ignore, privacy toggle), **3-Pad Scratchpad** (clickable checklists, `.md` append), **Meeting Mode** (countdown, crash-safe restore, `⌥⇧M`), **Camera Mirror**, **Pin Notch**, **Profile**, **Mini Media** |
| Get to an app or window quickly | **Window snap** (halves, thirds `⅓`, two-thirds `⅔`, maximize, center & Move to Next Display), **App**, **App block**, **Dock**, **Spotlight**, **Mission Control**, **App windows**, **Group**, **Shortcut** |
| Run calls & audio effortlessly | **App Mixer** (Master + per-app sliders/mute, Calls/Focus scenes, Duck −50%, output route), **Sound Output** (low AirPods battery alert pill), **Mic mute** (synced with Meeting Mode), **Now Playing** (event-driven + popover scrub), **Volume slider**, **Play / pause**, **Previous / Next** |
| Keep track of your day & convert fast | **Up Next** (Calendar events vs Reminders + 1-click meeting Join), **Weather** (no API key), **Focus Timer** (work and break timer + menu-bar countdown), **Quick Convert** (CSS `px ↔ rem`, 6-city World Clock, offline-cached FX), **Clock**, **Date** |
| Check your Mac & catch CPU hogs | **CPU Guard** (12s sustained-spike threshold, per-app allowlist, thermal/memory pressure & energy impact), **System Monitor**, **CPU**, **Memory**, **GPU**, **Temperature**, **Network speed**, **Battery** |
| Switch display, color & power modes | **Keep Awake** (30m/1h/2h/∞ + auto-stop at 20% battery + while-app-open rule), **Color Picker** (native loupe, 10-swatch history, WCAG 2.1 AA/AAA contrast checker), **Dark mode**, **Night Shift**, **Do Not Disturb** (opens Focus settings), **Sleep**, **Brightness slider** |
| Share screen or send quick keys | **Capture area**, **Input source**, **Escape**, **Forward delete**, **Dismiss bar** |

![Browse, with four starter setups and five widget packs](docs/screenshots/brim-browse.jpg)

![Settings in Iris, with palettes, the Liquid Glass slider and the notch looks](docs/screenshots/brim-settings.jpg)

## Create your own shortcuts

Turn on **Settings → Permissions → Developer mode** to make a button for any keyboard shortcut (Copy, Paste, Undo, or app-specific hotkeys). Add it from **Studio → My Widgets** and choose **Apply**. [Create a custom button step by step](FIRST-RUN.md#create-a-custom-shortcut-widget).

## Touch Bar (beta)

Brim started as a Touch Bar app built on [MTMR](https://github.com/Toxblh/MTMR), and it still works on MacBook Pros with a Touch Bar. Beta means it works, but this version hasn’t been tested on a real Touch Bar Mac, so expect rough edges.

![Brim on a Touch Bar Mac, with a keyboard and Touch Bar to edit on and the widget library below](docs/screenshots/brim-touchbar.jpg)

- **Set it up.** Choose **Mac with a Touch Bar** on first launch, or later under **Settings → Touch Bar**. Drag widgets onto the keyboard, spread them evenly or place them precisely, then choose **Apply**. Notch-only widgets stay hidden until you turn on **Show notch widgets**.
- **Keep Apple’s controls.** Turn on **Settings → Touch Bar → Keep Apple’s Control Strip** to keep Apple’s expandable controls on the right. To let apps like Logic Pro or Safari keep their own Touch Bar, click the Brim hat icon in the menu bar and choose **Use Native Bar in Current App**.
- **Moving to a notch Mac.** Use **Settings → Backup → Export** on the old Mac and **Import** on the new one, then choose **Apply**. Your layouts, widgets, Study/Work sessions, colors and per-app layouts come with you.
- **One limit.** Touch Bar support uses private macOS APIs, so macOS updates can change how it behaves.

[Full Touch Bar instructions](FIRST-RUN.md#part-2-using-brim-with-a-touch-bar-beta)

## Install on your Mac

1. [Download Brim.dmg](https://github.com/Caylum-Hudson/brim/releases/latest/download/Brim.dmg) and open it in Finder.
2. Drag **Brim** onto **Applications**. Quit any running copy before replacing it. Your saved layouts carry over.
3. Eject the disk image. Open **Applications → Brim** and choose which Mac you have, then a look for your notch.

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
