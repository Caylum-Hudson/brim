<p align="center"><img src="docs/assets/studio.svg" width="84" alt="Ally, the Brim hat"></p>
<h1 align="center">Brim</h1>
<p align="center"><strong>Free, open-source Dynamic Island &amp; Notch shelf + customizable shortcut bar for any Mac.</strong><br>Drop files into your notch, manage clipboard history, launch one-tap Study Sessions, and arrange 53 native widgets — on Apple Silicon Notch Macs, floating above the Dock, or on a physical Touch Bar.</p>
<p align="center"><strong>100% Free · Open Source (MIT License) · macOS 13+ · Intel &amp; Apple Silicon</strong></p>
<p align="center"><a href="#install-on-your-mac"><strong>Download Brim.dmg</strong></a>　·　<a href="https://caylum-hudson.github.io/brim/">Website</a>　·　<a href="FIRST-RUN.md#start-a-study-or-work-session">Setup Guide</a>　·　<a href="CHANGELOG.md">Changelog</a></p>

![Brim Liquid Glass Studio with customizable Notch Wings (File Shelf, AirDrop, Clipboard, Pin), Study mode, Now Playing, Window snap, Mic mute, Audio output, Weather, and Focus](docs/screenshots/glass-Studio.jpg)

## Why Brim?

Most Mac notch apps charge $15–$25 or a monthly subscription just to drop files and show media controls. **Brim is completely free, MIT-licensed, and built natively in Swift/AppKit** — combining a full Dynamic Island–style notch shelf with a 53-widget visual layout studio and physical Touch Bar support.

| Feature | Brim (MIT Open Source) | Paid Notch Apps (NotchNook, Alcove, DynamicLake) |
| --- | --- | --- |
| **Price & License** | **Free forever · MIT Open Source** | $15–$25+ one-time or subscription · Closed source |
| **Drag-and-drop File Shelf & AirDrop** | Included (drag files to top edge) | Paid |
| **Clipboard History & Scratchpad** | Included (skips password managers) | Paid / not included |
| **Customizable Notch Wings** | Drag any of 53 widgets into Left/Right Wings | Fixed presets |
| **One-tap Study / Work Sessions** | Opens apps, links & Focus on a fresh Desktop | Not included |
| **Upward-only Notch Hover** | Cross menu bar sideways without triggering | Often triggers accidentally |
| **Idle CPU / GPU** | 0% at rest (animations & timers pause) | Varies |
| **Physical Touch Bar & Floating Bar** | Full support on Intel & Apple Silicon Macs | Notch only |

## Headline Features

- **Notch Drop-Down Mode & Customizable Wings.** Drag and drop **File Shelf**, **AirDrop Zone**, **Clipboard History**, **Quick Scratchpad**, **Camera Mirror** (zero camera/CPU usage when closed), **Pin Open**, **Active Profile Pill**, or **Mini Media** directly into the **Left Wing**, **Right Wing**, or **Main Bar**.
- **Upward-only hover — no accidental popups.** Move your pointer up into the notch from below to open Brim. Cross sideways across the menu bar at any speed (even pausing over the camera) and Brim stays tucked away. You can still click the notch, drag files to the top edge, or press **⌥⇧T** (works without Accessibility access).
- **One-tap Study & Work Sessions.** Tap **Study** before a lecture to create a fresh macOS Desktop, open up to 12 apps and 20 links in a clean browser window, and trigger an Apple Shortcut for Focus or music.
- **53 built-in widgets across five packs.** Includes **Window snap** (Left / Right / Maximize / Center), **Mic mute** with live red indicator, **Audio output** switcher (AirPods / Speakers / HDMI), 120fps GPU **Now Playing** marquee, zero-API-key **Weather**, **Up next** Calendar, **Network speed**, **Pinned Apps** with unread Dock badges, **Quick Shortcuts**, **Dark mode / Night Shift / DND / Sleep**, and split **CPU / Memory / GPU / Temperature** monitors.
- **Liquid Glass or Solid + Per-App Layouts.** Give specific apps their own custom bar, or press **⌘B** from the menu bar to keep Apple's native Touch Bar in apps like Logic Pro or Safari.
- **0% Idle CPU & GPU.** Collapsed notch wings and animations pause completely at rest with zero background polling timers.

## Open your study setup with one button

Tap **Study** before a lecture. Brim can create a new macOS Desktop, open Notes and Calendar, and bring up your course page and inbox in a fresh browser window. Add an Apple Shortcut to silence notifications until class ends.

[![Study mode in Brim with Open on a new Desktop, apps, course links, and Study button on the bar](docs/screenshots/study-session.jpg)](FIRST-RUN.md#start-a-study-or-work-session)

1. Add **Study mode** or **Work mode** under **Studio → Sessions**. Rename the button for a course or project.
2. Choose up to **12 apps** and paste up to **20 links**, one per line. Add an Apple Shortcut for Focus, music, or a timer.
3. Enable **Open on a new Desktop** for a separate Space. Choose **Review & run…** to try it, then **Apply & Save**. Brim asks for approval the first time you run each combination on a Mac.

New Desktop uses Accessibility to control Mission Control. Window placement depends on the app. Brim may close and reopen existing windows in some single-window apps, including Spotify. [Read the setup guide](FIRST-RUN.md#start-a-study-or-work-session) for details.

## What belongs on your bar?

**macOS 13 or later · Intel and Apple silicon · v0.20.0**

| If you want to… | Try these widgets |
| --- | --- |
| Turn your Mac notch into a shelf | File Shelf, AirDrop Zone, Clipboard History, Quick Scratchpad, Camera Mirror, Pin Open, Active Profile Pill, Mini Media |
| Get to an app or window quickly | Window snap, App, App block, Dock, Spotlight, Mission Control, Shortcut |
| Run calls & audio effortlessly | Mic mute, Audio output, Now Playing, Volume slider, Play / pause |
| Keep track of your day | Up next, Weather (no API key), Focus timer, Clock, Date |
| Check your Mac at a glance | System Monitor, CPU, Memory, GPU, Temperature, Network speed, Battery |
| Switch display & focus modes | Dark mode, Night Shift, Do Not Disturb, Sleep, Brightness slider |
| Share just part of your screen | Capture area, Input source, Escape, Forward delete |

![Browse view showing all 53 widgets across Notch & Shelf, Display & keyboard, Navigation, Sound & media, and Time & status](docs/screenshots/glass-Browse.jpg)

**Keep Apple's controls & per-app defaults.** Click **+ macOS Control Strip** above the preview to keep Apple's expandable controls on the right, or click the Brim hat icon in the menu bar and choose **Use native bar in current app** (`⌘B`) so apps like Logic Pro or Safari keep their built-in Touch Bar.

![Settings showing macOS Control Strip, Apps that use Apple’s native Touch Bar, and Liquid Glass appearance](docs/screenshots/settings-native-apps.jpg)

## Create your own shortcuts

Turn on **Settings → Developer mode** to make a button for any keyboard shortcut (Copy, Paste, Undo, or app-specific hotkeys). Add it from **Studio → My widgets** and choose **Apply & Save**. [Create a custom button step by step](FIRST-RUN.md#create-a-custom-widget).

## Install on your Mac

1. [Download Brim.dmg](https://github.com/Caylum-Hudson/brim/releases/latest/download/Brim.dmg) and open it in Finder.
2. Drag **Brim** onto **Applications**. If you’re updating from Touch Bar Studio, quit the old app first (all your saved layouts carry over automatically).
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
