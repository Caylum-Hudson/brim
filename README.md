<p align="center"><img src="docs/assets/studio.svg" width="64" alt=""></p>
<h1 align="center">Touch Bar Studio</h1>
<p align="center"><strong>One tap opens a fresh Mac Desktop with your apps, websites and Focus ready for study or work.</strong></p>
<p align="center"><a href="#install-on-your-mac"><strong>Download for Mac</strong></a>　·　<a href="FIRST-RUN.md#start-a-study-or-work-session">Set up a session</a>　·　<a href="https://caylum-hudson.github.io/touch-bar-studio/">Website</a>　·　<a href="CHANGELOG.md">What’s new</a></p>

## Turn one Touch Bar button into a study session

Tap **Study** before a lecture. Studio can create a new macOS Desktop, open Notes and Calendar, and bring up your course page and inbox in a fresh browser window. Add an Apple Shortcut to silence notifications until class ends.

**New in v0.18.0:** The library now includes **45 built-in widgets** — Window snap, Mic mute, Audio output switcher, Now Playing, zero-key Weather, Up next, Network speed, Dark mode, Night Shift, Do Not Disturb, Sleep, pinned App & App block launchers with unread badges, Quick Apple Shortcuts, and standalone CPU / Memory / GPU / Temperature widgets — with true editor-to-Touch-Bar width parity so widgets match their real physical size without overlapping. Included in the [Mac installer](#install-on-your-mac).

[![Study mode in Touch Bar Studio with Open on a new Desktop selected, Notes and Calendar, two university links and a Study button on the bar](docs/screenshots/study-session.jpg)](FIRST-RUN.md#start-a-study-or-work-session)

1. Add **Study mode** or **Work mode** under **Studio → Sessions**. Rename the button for a course or project.
2. Choose up to **12 apps** and paste up to **20 links**, one per line. Add an Apple Shortcut for Focus, music or a timer. A single link works too.
3. Enable **Open on a new Desktop** for a separate Space. Choose **Review & run…** to try it, then **Apply & Save**. Studio asks for approval the first time you run each combination on a Mac.

New Desktop uses Accessibility to control Mission Control. Window placement depends on the app. Studio may close and reopen existing windows in some single-window apps, including Spotify. [Read the setup guide](FIRST-RUN.md#start-a-study-or-work-session) for details.

**No physical Touch Bar?** Turn on [Settings → Touch Bar Simulator](FIRST-RUN.md#test-without-a-physical-touch-bar) to use your saved bar above the Dock. Click buttons, hold for a long press or drag sliders. These controls run real actions on your Mac.

## Customize your everyday Touch Bar

**MacBook Pro with a Touch Bar · macOS 13 or later · Intel and Apple silicon · v0.18.0**

Start with the clock, playback buttons and brightness and volume sliders. Drag an icon down to the preview, choose **Auto-place evenly**, then **Apply & Save**. Use the Touch Bar switch to return to Apple’s layout at any time.

## What’s new in v0.18.0

Touch Bar Studio now ships **45 built-in widgets** across four packs, with editor preview widths audited to match real physical Touch Bar widths so dynamic controls like Now Playing and Weather never expand over their neighbors.

![Liquid Glass Studio with 45 widgets including Now Playing, Window snap, Mic mute, Audio output, Weather, split CPU and Memory, and Dark mode on the Touch Bar preview](docs/screenshots/glass-Studio.jpg)

- **Window snapping, mic & audio controls.** Snap active windows (Left, Right, Maximize, Center) straight from the Touch Bar, mute your Mac microphone with a live red indicator, cycle Speakers / AirPods / HDMI with **Audio output**, and see Spotify or Apple Music tracks in **Now Playing**.
- **Pinned Apps, App blocks & Quick Shortcuts.** Pin any single Mac app (with optional label and unread Dock notification badge), group up to 12 apps in a compact **App block**, or trigger any Apple Shortcut with one tap.
- **Zero-key Weather, Up next & split Mac monitors.** Check live local or city weather via Open-Meteo with no API key, glance at your next Calendar event or live **Network speed**, toggle **Dark mode / Night Shift / Do Not Disturb / Sleep**, or split **System Monitor** into standalone **CPU**, **Memory**, **GPU**, and **Temperature** widgets.
- **Choose Glass or Solid.** The [first-run tutorial popup](docs/screenshots/glass-Setup.jpg) starts with Liquid Glass selected. Change it later in **Settings → Appearance → Liquid Glass**. Press **⌘F** in Studio or [Browse](docs/screenshots/glass-Browse.jpg) to search all 45 widgets by name.
- **First-run tutorial, Tips page & per-app native Touch Bar list.** A quick-start tutorial pops up on first install, a built-in **Tips** tab ([also on the web](https://caylum-hudson.github.io/touch-bar-studio/tips.html)) highlights harder-to-find gestures and shortcuts, and [Settings → Apps that use Apple’s native Touch Bar](docs/screenshots/settings-native-apps.jpg) lets you keep Apple’s built-in Touch Bar in specific apps (`⌘B`).

## What belongs on your bar?

| If you want to… | Try these widgets |
| --- | --- |
| Get to an app or window quickly | Window snap, App, App block, Dock, Spotlight, Mission Control, Shortcut |
| Run calls & audio effortlessly | Mic mute, Audio output, Now Playing, Volume slider, Play / pause |
| Keep track of your day | Up next, Weather (no API key), Focus timer, Clock, Date |
| Check your Mac at a glance | System Monitor, CPU, Memory, GPU, Temperature, Network speed, Battery |
| Switch display & focus modes | Dark mode, Night Shift, Do Not Disturb, Sleep, Brightness slider |
| Share just part of your screen | Capture area, Input source, Escape, Forward delete |

**Keep the familiar arrow.** Click **+ macOS Control Strip** above the preview. Apple’s own controls live on the right across all layouts. Tap the arrow on the physical bar to expand them. [See the expanded preview](docs/screenshots/everyday-expanded.png).

**Keep any app’s built-in Touch Bar.** Want Logic Pro, Safari, or another app to keep its default macOS Touch Bar? Click the Touch Bar Studio icon in the menu bar and choose **Use native bar in current app** (`⌘B`), or manage your list in **Settings → Apps that use Apple’s native Touch Bar**. Studio steps aside for those apps and returns automatically when you switch away. [See how it works](FIRST-RUN.md#5-keep-an-apps-native-touch-bar).

![Settings showing macOS Control Strip and Apps that use Apple’s native Touch Bar](docs/screenshots/settings-native-apps.jpg)

**Make space for what matters.** Star a widget to keep it in Favorites. The eye beside a heading moves the whole pack to More controls. Browse lets you bring packs back without rebuilding your bar.

## Create your own shortcuts

Turn on **Settings → Developer mode** to make a button for a keyboard shortcut. Try Copy, Paste or Undo. Add it from **Studio → My widgets** and choose **Apply & Save**. You can hide Developer mode again and keep your buttons.

[Create a Copy button step by step](FIRST-RUN.md#create-a-custom-widget)

## Install on your Mac

1. [Download Touch-Bar-Studio.dmg](https://github.com/Caylum-Hudson/touch-bar-studio/releases/latest/download/Touch-Bar-Studio.dmg) and open it in Finder.
2. Drag **Touch Bar Studio** onto **Applications**. If you’re updating, quit Studio first.
3. Eject the disk image. Open **Applications → Touch Bar Studio** and choose **Start editing**.

Or install with [Homebrew](https://brew.sh/):

```sh
brew tap caylum-hudson/tap && brew install --cask touch-bar-studio
```

You can install the app without Terminal, Node.js or developer tools. One download works on Intel and Apple silicon Macs with a Touch Bar.

> [!IMPORTANT]
> This build is ad-hoc signed and hasn’t been notarized by Apple. If macOS says it can’t verify the developer, review [Apple’s guidance](https://support.apple.com/en-us/102445). Only if you trust the download, use **System Settings → Privacy & Security → Open Anyway** after the first launch attempt. Stop if macOS reports damage or malware.

[Release notes and checksum](https://github.com/Caylum-Hudson/touch-bar-studio/releases/latest) · [Build from source](#build-from-source)

**Next step → [Build your first bar](FIRST-RUN.md)**

## Before you start

- Keyboard and media shortcuts need Accessibility access. Use **Settings → Review Accessibility settings** and then **Recheck access**. You can build a layout without granting this.
- The app uses private Mac Touch Bar APIs. macOS updates can change their behavior. Brightness, audio and sensor readings depend on your hardware.
- Upgrading from an older layout? Your regular app layouts still work. Specialist editing packs and automatic editor page switching have been retired. Older page layouts stay in the workspace as inactive data.

## Build from source

<details>
<summary>Optional developer instructions</summary>

Install Apple’s Command Line Tools, Python 3 and Node.js 22.12 or later with npm. Quit a running local copy before rebuilding.

```sh
git clone https://github.com/Caylum-Hudson/touch-bar-studio.git &&
cd touch-bar-studio &&
npm ci --ignore-scripts &&
./build-local.sh &&
open "../Touch Bar Studio.app"
```

For browser-only development, run `npm run dev`. Use `npm run build` followed by `npm start` to preview the production bundle. Mac integration is available inside the app. Run `npm run lint` and `npm test` for the cross-platform checks.

To produce a universal installer, run `./scripts/package-mac.sh` from the project directory after installing the dependencies. It builds in a temporary directory, verifies the disk image and writes the DMG and SHA-256 checksum to `local-build/release/`. The manual GitHub Actions workflow also produces these files as an artifact.

</details>

## Project

[Build and verification notes](VERIFICATION.md) · [Change history](CHANGELOG.md) · [Report a problem](https://github.com/Caylum-Hudson/touch-bar-studio/issues)

If Touch Bar Studio makes your Touch Bar useful again, consider giving the repo a ★ star!

Touch Bar Studio builds on [MTMR Designer](https://github.com/josmanvis/mtmr-designer) and the bundled [MTMR runtime](https://github.com/Toxblh/MTMR). See the [MIT license](LICENSE), [original documentation](docs/UPSTREAM-README.md), [MTMR license](mtmr-src/LICENSE) and individual source notices.
