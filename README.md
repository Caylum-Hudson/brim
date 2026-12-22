<p align="center"><img src="docs/assets/studio.svg" width="84" alt="Ally, the Brim hat"></p>
<h1 align="center">Brim</h1>
<p align="center"><strong>For Touch Bar &amp; Notch Macs.</strong><br>Started as a native MacBook Touch Bar studio — now built for both physical Touch Bars and MacBook Notches.<br>Keep every Touch Bar widget and layout you love when you upgrade to a Notch MacBook, plus unlock Notch-only extras.</p>
<p align="center">Free and open source · MIT · macOS 13 or later · Apple silicon and Intel · 58 native Swift widgets · 0% idle CPU</p>
<p align="center"><a href="https://github.com/Caylum-Hudson/brim/releases/latest/download/Brim.dmg"><strong>Download Brim.dmg</strong></a>　·　<a href="https://caylum-hudson.github.io/brim/">Website</a>　·　<a href="FIRST-RUN.md">Setup guide</a>　·　<a href="CHANGELOG.md">Changelog</a></p>

### Native Touch Bar mode (physical Touch Bar Macs)
![Brim in Touch Bar mode showing Touch Bar on, physical Touch Bar preview, macOS Control Strip, and clean Touch Bar-only widget library](docs/screenshots/brim-touchbar.jpg)

### Live Notch Drop-Down mode (Notch Macs & external displays)
![Brim’s expanded notch with a file shelf, AirDrop, clipboard, media and system controls](docs/screenshots/brim-tide.png)

## Built for Touch Bar & Notch Macs — upgrade without starting over

Brim began as a native **Touch Bar** app (built on [MTMR](https://github.com/Toxblh/MTMR)) and physical Touch Bar support remains a first-class core of the app. When you first open Brim, you pick **Mac with a Touch Bar** or **Mac with a Notch**:

- **On a Touch Bar Mac:** Get a clean, dedicated physical Touch Bar studio (`Touch Bar on`). Notch-only widgets and wings stay hidden out of your way — and you can still turn them on anytime under **Settings → Your Mac & Notch features**. Keep Apple’s native Touch Bar per app with **⌘B**, keep Apple’s **macOS Control Strip** on the right, and arrange keys with **Auto-place evenly** or precise pixel placement.
- **On a Notch Mac (or external display):** Your real Mac notch automatically opens above Studio while you edit, and gives you **File Shelf** (Shrink/EXIF strip, Merge PDFs, Zip, Vision OCR), **Recent Screenshots & Downloads Tray**, **AirDrop**, **Rich 20-Item Clipboard**, **Camera Mirror**, and **Meeting & Screen-Share Mode**.
- **Upgrading from a Touch Bar Mac to a Notch Mac?** Bring your exact workspace over — every widget, Study/Work session, palette, custom shortcut, and per-app layout you already love stays intact, and all the Notch-only tools unlock right beside the camera.

## Build your bar right on your Mac

Choose from **58 native Swift widgets** in Studio. On a Notch Mac, drag one straight to the top of your screen and drop it beside the camera or in the row below for a 3-second live preview. On a Touch Bar Mac, drop it right onto the hardware preview. Choose **Apply & Save** to keep it.

![Brim in Tide with the notch wings, layout preview and widget library](docs/screenshots/brim-studio.jpg)

- **Move & transform files without opening another app.** Drag files onto **File Shelf** to stage them, shrink & strip EXIF/GPS, merge PDFs, zip & share, or grab text with on-device Vision OCR — or pull your latest screenshots & Downloads straight out of **Recent Tray**.
- **Zero-idle Meeting & Call controls.** See upcoming Zoom/Meet/Teams calls from local macOS Calendar (no account logins), get live mic/camera status, and flip **Screen-Share Safe Mode** (hides Desktop icons + enables DND) in one tap.
- **Keep the menu bar clear.** Move up into the notch to open Brim. Crossing sideways or dragging a window up to tile it leaves Brim closed. Press **⌥⇧T** to open it from the keyboard.
- **Pick a palette.** Under **Settings → Appearance**, try Tide, Iris or Daybreak. The editor and drop-down change together. You can still customize individual widgets.
- **Use any display.** Power a built-in physical Touch Bar, use the top-edge drop-down on a Notch Mac or external display, or float the bar above the Dock.

[Compare the three palettes](https://caylum-hudson.github.io/brim/#palettes) · [See the first-launch tutorial](docs/screenshots/brim-tutorial.jpg)

## Open your study setup with one button

Tap **Study** before a lecture. Brim can create a new macOS Desktop, open Notes and Calendar, and bring up your course page and inbox in a fresh browser window. Add an Apple Shortcut to silence notifications until class ends.

[![Configure a Study button with apps, websites and an optional Shortcut](docs/screenshots/brim-study.jpg)](FIRST-RUN.md#start-a-study-or-work-session)

1. Add **Study mode** or **Work mode** under **Studio → Sessions & notch**. Rename the button for a course or project.
2. Choose up to **12 apps** and paste up to **20 links**, one per line. Add an Apple Shortcut for Focus, music, or a timer.
3. Enable **Open on a new Desktop** for a separate Space. Choose **Review & run…** to try it, then **Apply & Save**. Brim asks for approval the first time you run each combination on a Mac.

New Desktop uses Accessibility to control Mission Control. Window placement depends on the app. Brim may close and reopen existing windows in some single-window apps, including Spotify. [Read the setup guide](FIRST-RUN.md#start-a-study-or-work-session) for details.

## What belongs on your bar?

**macOS 13 or later · Intel and Apple silicon · v0.22.0**

| If you want to… | Try these widgets |
| --- | --- |
| Turn your Mac notch into a workspace | File Shelf (with Shrink/EXIF Strip, Merge PDFs, Zip & Vision OCR), Recent Screenshots & Downloads Tray, AirDrop Zone, Rich 20-Item Clipboard (images, hex colors, pinned snippets), Quick Scratchpad (send to Notes / Reminders / Daily `.md`), Meeting & Screen-Share Mode, Camera Mirror, Pin Open, Active Profile Pill, Mini Media |
| Get to an app or window quickly | Window snap, App, App block, Dock, Spotlight, Mission Control, Shortcut |
| Run calls & audio effortlessly | Per-App Volume Mixer (Master + Spotify/Music/VLC + per-app mute), Audio Output Picker & AirPods battery, Mic mute, Now Playing, Volume slider, Play / pause |
| Keep track of your day | Up next, Weather (no API key), Focus timer, Clock, Date |
| Check your Mac & catch CPU hogs | CPU Guard (on-demand runaway-app monitor + Quit/Force Quit), System Monitor, CPU, Memory, GPU, Temperature, Network speed, Battery |
| Switch display, sleep & focus modes | Keep Awake (native Caffeine 30m/1h/2h/∞), Dark mode, Night Shift, Do Not Disturb, Sleep, Brightness slider |
| Share just part of your screen | Capture area, Input source, Escape, Forward delete |

![Browse view showing Brim widgets across Notch & Shelf, Display & keyboard, Navigation, Sound & media, and Time & status](docs/screenshots/brim-browse.jpg)

**Keep Apple's controls & per-app defaults.** Click **+ macOS Control Strip** in the layout toolbar to keep Apple's expandable controls on the right, or click the Brim hat icon in the menu bar and choose **Use native bar in current app** (`⌘B`) so apps like Logic Pro or Safari keep their built-in Touch Bar.

![Iris selected in Appearance with the on-screen bar settings below](docs/screenshots/brim-settings.jpg)

## Create your own shortcuts

Turn on **Settings → Developer mode** to make a button for any keyboard shortcut (Copy, Paste, Undo, or app-specific hotkeys). Add it from **Studio → My widgets** and choose **Apply & Save**. [Create a custom button step by step](FIRST-RUN.md#create-a-custom-widget).

## Install on your Mac

1. [Download Brim.dmg](https://github.com/Caylum-Hudson/brim/releases/latest/download/Brim.dmg) and open it in Finder.
2. Drag **Brim** onto **Applications**. Quit any running copy before replacing it. Your saved layouts carry over.
3. Eject the disk image. Open **Applications → Brim** and choose **Start editing**.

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
