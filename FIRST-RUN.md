[← Brim](README.md)　/　Getting started

# Build your first bar with Brim

Brim puts your widgets, files and controls in your Mac’s notch, or at the top of a display without one. It runs on macOS 13 or later (Apple Silicon and Intel), and this guide gets you set up in a few minutes.

Have a MacBook Pro with a Touch Bar? Brim supports it as **Touch Bar (beta)**: it works, but this version hasn’t been tested on a real Touch Bar Mac, so expect rough edges. See [Part 2](#part-2-using-brim-with-a-touch-bar-beta).

- [Install and first launch](#install-and-first-launch)
- [Part 1: Using Brim on a Notch Mac (or external display)](#part-1-using-brim-on-a-notch-mac-or-external-display)
- [Power Tools & Keyboard Shortcuts](#power-tools--keyboard-shortcuts)
- [Part 2: Using Brim with a Touch Bar (beta)](#part-2-using-brim-with-a-touch-bar-beta)
- [Switch modes or upgrade from Touch Bar to Notch](#switch-modes-or-upgrade-from-touch-bar-to-notch)
- [Start a Study or Work session](#start-a-study-or-work-session)
- [Customize palettes, widget packs & per-app layouts](#customize-palettes-widget-packs--per-app-layouts)
- [Create a custom shortcut widget](#create-a-custom-shortcut-widget)
- [Troubleshooting](#troubleshooting)

---

## Install and first launch

1. [Download Brim.dmg](https://github.com/Caylum-Hudson/brim/releases/latest/download/Brim.dmg) (universal `arm64` + `x86_64`, macOS 13+), or install with Homebrew:
   ```sh
   brew tap caylum-hudson/tap && brew install --cask brim
   ```
2. Open **Brim.dmg**, drag **Brim** onto **Applications**, and eject the disk image. Quit any older copy before replacing it — your saved layouts carry over automatically.
3. Launch **Brim** from **Applications**.
4. **Welcome to Brim** asks which Mac you have. Pick **Mac with a notch** or **Mac with a Touch Bar (beta)** and click **Continue**. If your Mac has a notch, then choose a look: **Glass**, **Dials**, **Color Blocks** or **Classic**. Your real notch shows each one as you pick it. Your notch starts with the **Everyday** widgets, and you can change them anytime. Ready-made setups are under **Browse**, and you can see the welcome screen again with **Replay Tutorial** under **Tips**.

![First launch asking which Mac you have: one with a notch or one with a Touch Bar](docs/screenshots/brim-tutorial.jpg)

> [!IMPORTANT]
> Brim is a free, ad-hoc signed open-source build and isn’t notarized through a paid Apple Developer account yet. If macOS says it can’t verify the developer, review [Apple’s first-open instructions](https://support.apple.com/en-us/102445). After the first launch attempt, open **System Settings → Privacy & Security** and choose **Open Anyway** beside Brim if you trust this download. Stop immediately if macOS warns of damage or malware.

---

## Part 1: Using Brim on a Notch Mac (or external display)

On MacBooks with a camera notch — or any external display using the top-edge drop-down or floating bar — Brim turns the space beside and below the camera into a live, 0%-idle-CPU command shelf.

![The open notch in Tide: layout name, pin and mirror on the left, music, timer and live readings in the middle, files, AirDrop and clipboard on the right](docs/screenshots/brim-tide.png)

### 1. Edit directly on your live Mac notch
While Brim is the app in front, it holds your real Mac notch open right above the window, on every page, and shifts the Brim window cleanly underneath it so no header text or controls are obscured.

While editing in Studio, the open notch is in **safe preview mode** — clicking widgets will **never** trigger live actions like Sleep, Mic Mute, or launching sessions:

- **Drag widgets IN:** Grab any of the **59 widgets** in Studio and drag straight up out of the window up to your notch. An outline shows where it will land while the other widgets move aside. Let go to drop it there. Or just click a widget to add it to its own section: sound on the left, files on the right, everything else in the middle.
- **Click to select + press Delete:** Single-click any placed widget on the open notch to highlight it with an accent ring, then press **Delete** / **Backspace** (or click **Remove** in its settings bubble) to remove it.
- **Drag OUT to remove:** Grab any widget directly on the open notch and drag it down off the notch until you see the disappearing-item cursor, then release (`⌘Z` undoes).
- **Drag ACROSS to reorder:** Drag any widget sideways on the open notch to reorder it or move it between the left, middle and right sections.
- **Double-click to configure:** Double-click any widget on the notch to open its settings in a bubble.
- Click **Apply** (`⌘S`) to save your changes. Leaving Studio without saving cleanly restores your previous saved bar.

![Brim Studio in Tide, with layouts at the top and the widget library below](docs/screenshots/brim-studio.jpg)

### 2. Everyday Notch gestures & single-popover focus
- **Upward-only hover:** Move your pointer **up** into the notch from below to spring Brim open. Crossing sideways across menu-bar icons or dragging a window titlebar up to tile leaves Brim closed. You can also press **`⌥⇧T`** anytime from the keyboard.
- **One popover at a time:** Opening any Notch popover automatically closes any other open popover, and collapsing the notch closes all popovers cleanly and stops checking system stats, music and Dock badges for **0% idle CPU**.

---

## Power Tools & Keyboard Shortcuts

- **File Shelf (`notchFileShelf`):** Drag files or screenshots straight to the top edge to park them while switching apps. Use the wand menu or Quick Look popover to **Convert to PNG / JPG / HEIC / WebP**, **Shrink & Strip EXIF/GPS**, **Merge PDFs**, **Zip**, **Peek Archive** contents without extracting, **Inline Rename** before AirDrop, **Grab Text (Vision OCR)**, run a **Custom Apple Shortcut**, or enable **Auto-Expire (24h)** and **Clear After Drag Out**.
- **Built-in Recent Tray (clock icon in File Shelf or standalone `notchRecentTray`):** Filter **All / Screenshots / Downloads**, pin frequent files to the top, one-click **Copy Image** or **OCR Copy**, and automatically ignore incomplete `.crdownload` / `.part` / temp downloads.
- **Clipboard (`notchClipboard`):** Search your last 100 copies (text, images, hex color swatches, links) with contextual smart actions (**Open URL**, **Strip `utm_*` tracking params**, **Copy HEX / RGB / HSL**, **Format JSON**), full keyboard navigation (`↑↓`, `↵` paste, `⇧↵` plain text, `⌘1`–`⌘9` quick-paste, `ESC`), per-app pause/ignore list, and ephemeral-by-default privacy (with opt-in **Keep Pinned Across Sleep/Quit**).
- **3-Pad Scratchpad (`notchScratchpad`):** Switch across 3 quick pads, toggle **Edit / Checklist** mode to click `- [ ]` markdown checkboxes directly, and export to Apple Notes, Reminders, or auto-timestamped append (`## YYYY-MM-DD HH:mm`) to any configurable `.md` file.
- **Meeting Mode (`notchMeetingMode`):** Pre-meeting countdown badge (`in 3m` / `Live`) with 1-click Zoom / Meet / Teams / Webex / FaceTime join from local macOS Calendar (zero accounts), crash-safe **Screen-Share Safe Mode** (persists backup state on disk so Desktop icons come back automatically even after a crash), optional auto-pause/resume for Spotify/Apple Music, and synced mic-mute state with opt-in **`⌥⇧M`** global hotkey.
- **App Mixer (`notchAppVolume`) & Sound Output (`audioOutput`):** Master + per-app sliders/mute (macOS 14.2+), one-click **Calls** / **Focus** / **Reset** scenes, **Duck −50%** toggle, active output routing badge, and low Bluetooth/AirPods battery alert pill (`< 20%`).
- **Color Picker (`notchColorPicker`) & Quick Convert (`notchConvert`):** Native screen loupe with 10-swatch history + **WCAG 2.1 AA/AAA** contrast checker (vs white, black, and previous pick); CSS **`px ↔ rem` / `em` / `pt`** converter (configurable root `px`), 6-city **World Clock**, and **offline-cached FX rates** with stale-rate badge and manual refresh.
- **Keep Awake (`notchKeepAwake`) & CPU Guard (`notchRunawayAlert`):** Prevent Mac sleep for 30m / 1h / 2h / ∞, auto-stop when unplugged battery hits **20%**, or stay awake **while a chosen app is open**; monitor thermal state, memory pressure, energy impact, and sustained CPU spikes (12s threshold) with a per-app allowlist.
- **Up Next (`upnext`), Window Snap (`windowSnap`) & Focus Timer (`pomodoro`):** Calendar events & Reminders clearly separated with 1-click meeting Join (`⇧`-click opens Calendar); thirds/two-thirds & Move to Next Display snapping; optional menu-bar countdown.

| Shortcut | What it does |
| --- | --- |
| `⌥⇧T` | Open or close Brim Notch from anywhere |
| `⌥⇧M` | Toggle system microphone mute (opt-in inside Meeting Mode) |
| `⌘S` | Apply layout changes in Studio |
| `⌘F` | Search widgets in Studio |
| `↑` `↓` `↵` `⇧↵` `⌘1`–`⌘9` `ESC` | Navigate, paste, paste plain text, or quick-paste inside Clipboard |

---

## Part 2: Using Brim with a Touch Bar (beta)

Brim started as a Touch Bar app built on [MTMR](https://github.com/Toxblh/MTMR). Touch Bar support is now a beta: it works, but this version hasn’t been tested on a real Touch Bar Mac, so expect rough edges. It uses private macOS APIs, so macOS updates can change how it behaves.

When you choose **Mac with a Touch Bar** during first launch (or in **Settings → Touch Bar**), Brim hides Notch-only widgets automatically so your workspace stays focused on your physical Touch Bar.

![Brim on a Touch Bar Mac, with a keyboard and Touch Bar to edit on and the widget library below](docs/screenshots/brim-touchbar.jpg)

### 1. Build your Touch Bar layout
- Open **Studio**. Your bar sits on a picture of your keyboard, where it is on your Mac.
- Click or drag any widget from **Sessions**, **Sound**, **Display**, **Time & Status**, or **Navigation** onto the bar.
- Click any placed widget in the preview to edit its label, width, color, or settings (like Focus timer work/break minutes or System Monitor readings), or press **Delete** / **Backspace** to remove it.
- Open the **Arrange** button at the top right to spread widgets evenly, place them precisely, or set an even gap.

### 2. Keep Apple’s macOS Control Strip
- Turn on **Settings → Touch Bar → Keep Apple’s Control Strip** to keep Apple’s expandable arrow on the right edge of every layout.
- To choose which Apple buttons appear when expanded, open the Keyboard settings from **Settings → Touch Bar** and choose Touch Bar customization.

### 3. Apply and use on your hardware Touch Bar
- Click **Apply** (`⌘S`) and make sure the switch in **Settings → Touch Bar** is on.
- Tap **Focus Timer** to start/stop a work timer, long-press for a break, or right-click to turn on the **menu-bar countdown**.
- Tap **Volume** or **Brightness** slider icons to temporarily expand a full-width precision slider, then tap **Back**.
- Tap **Window snap** for Left Half, Right Half, Maximize, or Center — or click the thirds icon / long-press any snap key for **Left ⅓**, **Center ⅓**, **Right ⅓**, **Left ⅔**, **Right ⅔**, and **Move to Next Display**.
- Turn that switch off anytime to hand the bar back to macOS without losing your saved layouts.

### 4. Keep an app’s native Apple Touch Bar
Love an app’s built-in Touch Bar (like Logic Pro, Safari, Xcode, or Final Cut Pro)? Tell Brim to step aside automatically for that app:
1. **Fastest way (from any app):** Focus the app, click the **Brim hat icon** in your macOS menu bar, and choose **Use Native Bar in Current App**.
2. **Manage your full list:** Open **Settings → Touch Bar → Apps that keep their own Touch Bar** and choose an app (or **Remove** to re-enable Brim in that app).

---

## Switch modes or upgrade from Touch Bar to Notch

Open **Settings → Touch Bar** anytime to:
- Switch between **Mac with a Notch** and **Mac with a Touch Bar**.
- Turn on **Show notch widgets** on a Touch Bar Mac if you want to try the notch or use Brim on an external display.
- **Upgrading from a Touch Bar Mac to a Notch Mac?** Use **Settings → Backup → Export** on your Touch Bar Mac, then **Import** on your new Notch MacBook. Every widget, Study/Work session, palette, custom shortcut, and per-app layout carries right over — and all Notch-only tools unlock in your notch.

![Settings in Iris, with palettes, the Liquid Glass slider and the notch looks](docs/screenshots/brim-settings.jpg)

---

## Start a Study or Work session

1. Under **Studio → Sessions**, add **Study Mode** or **Work Mode** and rename it for your class or project.
2. Click **+ Add app** to pick up to **12 Mac apps** (such as Notes and Calendar) and paste up to **20 websites** into **Websites**, one per line.
3. Optionally click **Choose from Shortcuts…** to run an Apple Shortcut (for example, enabling a timed Focus mode or Low Power Mode).
4. Optionally enable **Open on a new Desktop** to create a dedicated macOS Space via Mission Control (requires Accessibility access).
5. Click **Review & run…** to test your session, then **Apply** (`⌘S`). Brim asks for one-time local approval the first time you run each new combination on your Mac.

![Study Mode settings, with apps, websites, an optional Apple Shortcut and a new Desktop](docs/screenshots/brim-study.jpg)

---

## Customize palettes, widget packs & per-app layouts

- **Coordinated palettes:** Under **Settings → Appearance**, pick **Tide**, **Iris**, or **Daybreak** to color Studio and your notch together. Turn **Liquid Glass** off for solid panels.
- **Notch looks:** Under **Settings → Notch**, pick **Glass**, **Dials**, **Color Blocks** or **Classic**. Glass looks like Control Center, and the **Liquid Glass** slider under **Settings → Appearance** makes it clearer or more tinted. Dials and Color Blocks split the notch into three floating pieces, so you can see your screen between them.
- **Starter setups:** Click a setup in **Browse** to try it on your notch, then choose **Use** or **Keep Mine**.
- **Browse all 59 widgets:** Scroll the drawer at the bottom of **Studio**, or drag it taller. Turn a pack off in **Browse** to hide its widgets there. Widgets already on your bar stay.
- **Favorites & search:** Hover any widget in Studio and click the star to pin it first in its group, or press **`⌘F`** to filter widgets instantly.
- **Per-app layouts:** Click **Add a Layout for an App** under **Layouts** in Studio to give any installed Mac app its own custom Touch Bar or Notch layout. Brim switches automatically when you focus that app.
- **Workspace backup:** Use **Settings → Backup → Export** / **Import** to back up or move layouts between Macs.

![Browse, with four starter setups and five widget packs](docs/screenshots/brim-browse.jpg)

---

## Create a custom shortcut widget

Turn on **Settings → Permissions → Developer mode** to build reusable buttons for any Mac keyboard shortcut (no coding needed):

1. In **Settings**, toggle **Developer mode** on.
2. Enter a button name (up to 12 characters, such as **Copy** or **Reopen Tab**).
3. Select one or more modifiers (`⌘`, `⌥`, `⌃`, `⇧`) and a key, then click **Create widget**.
4. Return to **Studio → My Widgets**, place your button on the Touch Bar or notch, and click **Apply**.

Shortcuts require Accessibility access and use US keyboard positions. Turning Developer mode off hides **My Widgets** while keeping placed buttons working.

---

## Troubleshooting

| What you see | What to try |
| --- | --- |
| Keyboard, media, or Window snap shortcuts do nothing | Open **Settings → Permissions**, click **Open Accessibility Settings…**, turn on Brim in System Settings, then click **Check Again**. You may need to do this again after an update. Full Disk Access is never needed. |
| Notch-only widgets aren’t showing in Studio | You’re in Touch Bar mode. Open **Settings → Touch Bar** and turn on **Show notch widgets** (or select **Mac with a notch**). |
| Clicking the notch while in Studio doesn’t run actions | That’s intentional safe preview mode while you edit. Click to select (+ **Delete** to remove), drag off to remove, or double-click to edit. Switch away from Studio (or close Brim) for normal live clicks. |
| A widget won’t fit or looks cut off | Open **Arrange** in Studio and spread widgets evenly, make it narrower in its settings, or put a few inside a **Group**. A full notch offers **Make a Group** for you. |
| An app needs its own built-in Apple Touch Bar | Focus the app, click the **Brim hat** in the menu bar, and choose **Use Native Bar in Current App**, or add it in **Settings → Touch Bar → Apps that keep their own Touch Bar**. |
| A System Monitor reading shows `—` | Click the widget in Studio and uncheck any sensor your Mac model doesn’t expose. |
