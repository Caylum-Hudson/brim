<p align="center"><img src="docs/assets/studio.svg" width="64" alt=""></p>
<h1 align="center">Touch Bar Studio</h1>
<p align="center">Put your favorite Mac shortcuts on the Touch Bar. Keep Apple’s controls a tap away.</p>
<p align="center"><a href="#install-on-your-mac">Install</a>　·　<a href="FIRST-RUN.md">Picture tutorial</a>　·　<a href="FIRST-RUN.md#troubleshooting">Troubleshooting</a>　·　<a href="CHANGELOG.md">What’s new</a></p>

![Studio with four widget groups above a Touch Bar containing media buttons, a focus timer, Spotlight and Apple’s Control Strip](docs/screenshots/everyday-arranged.png)

**MacBook Pro with a Touch Bar · macOS 13 or later · v0.14.0 source build**

Start with the clock, playback buttons and brightness and volume sliders. Drag an icon down to the preview, choose **Auto-place evenly**, then **Apply & Save**. The Mac app adds an on/off switch where the screenshots say **Browser preview**.

## What belongs on your bar?

| If you want to… | Try these widgets |
| --- | --- |
| Get to a file or window quickly | Spotlight, Mission Control, App windows, Dock |
| Share just part of your screen | Capture area |
| Keep track of a study session | Focus timer, Clock, Date |
| Check your Mac at a glance | Battery, System Monitor, Input source |
| Listen while you work | Play / pause, Previous track, Next track, Volume slider |
| Get comfortable in low light | Brightness slider, Dim keyboard, Brighten keyboard |

**Keep the familiar arrow.** Click **+ macOS Control Strip** above the preview. Apple’s own controls live on the right across all layouts. Tap the arrow on the physical bar to expand them. [See the expanded preview](docs/screenshots/everyday-expanded.png).

**Make space for what matters.** Star a widget to keep it in Favorites. The eye beside a heading moves the whole pack to More controls. Browse lets you bring packs back without rebuilding your bar.

## Install on your Mac

This version builds from source. You'll need Apple's Command Line Tools, Python 3, Node.js 22.12 or later and npm. If you already have Studio, export your workspace in Settings and quit the app first.

Open Terminal and run these commands from the folder where you want the app to live.

```sh
git clone https://github.com/Caylum-Hudson/touch-bar-studio.git
cd touch-bar-studio
npm ci --ignore-scripts
./build-local.sh
open "../Touch Bar Studio.app"
```

The build runs checks and creates **Touch Bar Studio.app** beside the project folder. It is signed locally and has no Apple notarization. Once built, the app runs on its own.

**Next step → [Build your first bar](FIRST-RUN.md)**

## Before you start

- Keyboard and media shortcuts need Accessibility access. Use **Settings → Review Accessibility settings** and then **Recheck access**. You can build a layout without granting this.
- The app uses private Mac Touch Bar APIs. macOS updates can change their behavior. Brightness, audio and sensor readings depend on your hardware.
- Upgrading from an older layout? Your regular app layouts still work. Specialist editing packs and automatic editor page switching have been retired. Older page layouts stay in the workspace as inactive data.

## Project

[Build and verification notes](VERIFICATION.md) · [Change history](CHANGELOG.md) · [Report a problem](https://github.com/Caylum-Hudson/touch-bar-studio/issues)

Touch Bar Studio builds on [MTMR Designer](https://github.com/josmanvis/mtmr-designer) and the bundled [MTMR runtime](https://github.com/Toxblh/MTMR). See the [original documentation](docs/UPSTREAM-README.md), [MTMR license](mtmr-src/LICENSE) and individual source notices, including the inherited GPL and LaunchAtLogin notices.
