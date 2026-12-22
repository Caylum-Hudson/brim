[← Brim](README.md)　/　Getting started

# Build your first bar with Brim

Brim is a native **Touch Bar & Notch** studio for macOS 13 or later (Apple Silicon and Intel). Whether you're customizing a **physical MacBook Pro Touch Bar** or turning a **MacBook Notch (or external display)** into a 57-widget command shelf, this guide walks you through setup in a few minutes.

- [Install and first launch](#install-and-first-launch)
- [Part 1: Using Brim on a Touch Bar Mac](#part-1-using-brim-on-a-touch-bar-mac)
- [Part 2: Using Brim on a Notch Mac (or external display)](#part-2-using-brim-on-a-notch-mac-or-external-display)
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
4. The **Welcome to Brim** setup modal appears automatically on first launch. Pick **Mac with a Notch** or **Mac with a Touch Bar**, choose **Liquid Glass** or **Solid**, and click **Start editing**. You can reopen this guide anytime via **Tutorial** in the Studio toolbar.

![Welcome to Brim first-launch modal with Mac with a Notch vs Mac with a Touch Bar chooser](docs/screenshots/brim-tutorial.jpg)

> [!IMPORTANT]
> Brim is a free, ad-hoc signed open-source build and isn’t notarized through a paid Apple Developer account yet. If macOS says it can’t verify the developer, review [Apple’s first-open instructions](https://support.apple.com/en-us/102445). After the first launch attempt, open **System Settings → Privacy & Security** and choose **Open Anyway** beside Brim if you trust this download. Stop immediately if macOS warns of damage or malware.

---

## Part 1: Using Brim on a Touch Bar Mac

Brim started as a native MacBook Pro Touch Bar app, and physical Touch Bar support remains a first-class core of the app.

When you choose **Mac with a Touch Bar** during first launch (or in **Settings → Your Mac & Notch features**), Brim hides Notch-only widgets and wings automatically so your workspace stays focused on your physical Touch Bar.

![Brim in dedicated Touch Bar mode showing Touch Bar on, bottom Touch Bar preview, macOS Control Strip, and clean widget library](docs/screenshots/brim-touchbar.jpg)

### 1. Build your Touch Bar layout
- Open **Studio**. Your live hardware preview stays anchored along the bottom of the window.
- Click **`+`** or drag any widget from **Sessions**, **Sound & media**, **Display & keyboard**, **Time & status**, or **Navigation** into the bottom preview.
- Click any placed widget in the preview to edit its label, width, colour, or settings (like Focus timer work/rest minutes or System Monitor readings), or press **Delete** / **Backspace** to remove it.
- Click **Auto-place evenly** to anchor the outer controls and divide remaining space evenly, or open **Layout settings** to switch between **Automatic** alignment and **Precise placement** with consistent spacing.

### 2. Keep Apple’s macOS Control Strip
- Click **+ macOS Control Strip** above the Touch Bar preview (or enable it in **Settings → macOS Control Strip**) to keep Apple’s expandable arrow on the right edge of every layout.
- To choose which Apple buttons appear when expanded, click **Settings → Open Apple Keyboard settings…** and open Touch Bar customization.

### 3. Apply and use on your hardware Touch Bar
- Click **Apply & Save** (`⌘S`) and make sure the top-right switch reads **Touch Bar on**.
- Tap **Focus** to start a work timer, tap again to reset, or press and hold while idle to start a break.
- Tap **Volume** or **Brightness** slider icons to temporarily expand a full-width precision slider, then tap **Back**.
- Toggle **Touch Bar on** off anytime to hand the bar back to macOS without losing your saved layouts.

### 4. Keep an app’s native Apple Touch Bar (`⌘B`)
Love an app’s built-in Touch Bar (like Logic Pro, Safari, Xcode, or Final Cut Pro)? Tell Brim to step aside automatically for that app:
1. **Fastest way (from any app):** Focus the app, click the **Brim hat icon** in your macOS menu bar, and choose **Use native bar in current app** (`⌘B`).
2. **Manage your full list:** Open **Settings → Apps that use Apple’s native Touch Bar** and click **+ Choose app…** (or **Remove** to re-enable Brim in that app).

---

## Part 2: Using Brim on a Notch Mac (or external display)

On MacBooks with a camera notch — or any external display using the top-edge drop-down or floating bar — Brim turns the space beside and below the camera into a live, 0%-idle-CPU command shelf.

![Brim expanded Notch Drop-Down in Tide palette showing File Shelf, AirDrop, Clipboard, Study mode, and media controls](docs/screenshots/brim-tide.png)

### 1. Edit directly on your live Mac notch
When you open the **Studio** tab in Notch mode, Brim automatically opens your real Mac notch right above the window and shifts the Brim window cleanly underneath it so no header text or controls are obscured.

While editing in Studio, the open notch is in **safe preview mode** — clicking widgets will **never** trigger live actions like Sleep, Mic Mute, or launching sessions:

- **Drag widgets IN:** Grab any of the **57 widgets** in Studio and drag straight up out of the window into the **Left Wing**, **Right Wing**, or **Main Row** — glowing drop guides show exactly where it will land.
- **Click to select + press Delete:** Single-click any placed widget on the open notch to highlight it with an accent ring, then press **Delete** / **Backspace** (or click **Remove ⌫** in the toolbar) to remove it.
- **Drag OUT to remove:** Grab any widget directly on the open notch and drag it down off the notch until you see the disappearing-item cursor, then release (`⌘Z` undoes).
- **Drag ACROSS to reorder:** Drag any widget sideways on the open notch to reorder it or move it between Left Wing, Right Wing, and Main Row.
- **Double-click to configure:** Double-click any widget on the notch (or click **Edit** in the selection bar) to open its properties sheet.
- Click **Apply & Save** (`⌘S`) to save your changes. Leaving Studio without saving cleanly restores your previous saved bar.

![Brim Studio in Notch mode with live notch layout toolbar and 57-widget library](docs/screenshots/brim-studio.jpg)

### 2. Everyday Notch gestures & power tools
- **Upward-only hover:** Move your pointer **up** into the notch from below to spring Brim open. Crossing sideways across menu-bar icons or dragging a window titlebar up to tile leaves Brim closed. You can also press **`⌥⇧T`** anytime from the keyboard.
- **File Shelf + Smart Drop Actions (`notchFileShelf`):** Drag files or screenshots straight up to the top edge to park them while you switch apps, then drag them out into Mail, Slack, or Discord. Click the **wand button** (or right-click) to **Shrink & Strip EXIF/GPS**, **Merge PDFs**, **Zip & Share**, or **Grab Text (Vision OCR)**.
- **Built-in Recent Files (inside File Shelf):** Click the clock icon beside the clipboard button in `Drop files` to view thumbnails of your 6 newest Screenshots & Downloads on demand (0% idle CPU) with direct drag-out, stage-to-shelf, Copy, OCR, AirDrop, and Move to Trash.
- **Meeting & Screen-Share Mode (`notchMeetingMode`):** 1-click Zoom / Meet / Teams / Webex / FaceTime join from your local macOS Calendar (zero account logins), live CoreAudio mic/camera call status + instant mute, and 1-click **Screen-Share Safe Mode** (hides Desktop icons + turns on DND, and restores them cleanly when toggled off).
- **Per-App Volume Mixer (`notchAppVolume`) & Audio Output Picker (`audioOutput`):** Adjust Master volume, live sliders & mute for Spotify, Music, VLC, Firefox, Chrome, Discord, and any other audio app (macOS 14.2+), see Bluetooth/AirPods battery, and switch outputs in one click.
- **Rich 20-Item Clipboard (`notchClipboard`) & Scratchpad (`notchScratchpad`):** Search 20 clips (images, hex colour swatches, links), pin snippets, paste plain text (password managers are always skipped), and send Scratchpad notes straight to **Apple Notes**, **Reminders**, or **Daily Markdown** (`~/Documents/Brim Notes/YYYY-MM-DD.md`).
- **Keep Awake (`notchKeepAwake`) & CPU Guard (`notchRunawayAlert`):** Keep your Mac awake for 30m / 1h / 2h / indefinitely with native `IOPMAssertion`, and spot runaway CPU apps (>85% CPU) on open with 1-click Quit or Option-click Force Quit.

---

## Switch modes or upgrade from Touch Bar to Notch

Open **Settings → Your Mac & Notch features** anytime to:
- Switch between **Mac with a Notch** and **Mac with a Touch Bar**.
- Flip **Show Notch features & widgets** on even on a Touch Bar Mac if you want to try Notch Drop-Down or use Brim on an external display.
- **Upgrading from a Touch Bar Mac to a Notch Mac?** Use **Settings → Workspace backup → Export workspace** on your Touch Bar Mac, then **Import workspace** on your new Notch MacBook. Every widget, Study/Work session, palette, custom shortcut, and per-app layout carries right over — and all Notch-only tools unlock beside the camera.

![Brim Settings showing Tide, Iris, and Daybreak palettes plus Your Mac and Notch features selector](docs/screenshots/brim-settings.jpg)

---

## Start a Study or Work session

1. Under **Studio → Sessions** (or **Sessions & notch**), add **Study mode** or **Work mode** and rename it for your class or project.
2. Click **+ Add app** to pick up to **12 Mac apps** (such as Notes and Calendar) and paste up to **20 websites** into **Websites**, one per line.
3. Optionally click **Choose from Shortcuts…** to run an Apple Shortcut (for example, enabling a timed Focus mode or Low Power Mode).
4. Optionally enable **Open on a new Desktop** to create a dedicated macOS Space via Mission Control (requires Accessibility access).
5. Click **Review & run…** to test your session, then **Apply & Save** (`⌘S`). Brim asks for one-time local approval the first time you run each new combination on your Mac.

![Study session editor configured with apps, websites, Apple Shortcut, and Open on a new Desktop](docs/screenshots/brim-study.jpg)

---

## Customize palettes, widget packs & per-app layouts

- **Coordinated palettes:** Under **Settings → Appearance**, pick **Tide**, **Iris**, or **Daybreak** to theme both Brim Studio and the live Notch Drop-Down together (individual widget colours remain customizable). Toggle **Liquid Glass** or **Solid** to match your preference.
- **Browse all 57 widgets:** Open **Browse** to search across all 5 packs (**Notch & Shelf**, **Sound & media**, **Display & keyboard**, **Time & status**, and **Navigation**), hide unused packs, or remove packs from the library without removing widgets already on your bar.
- **Favorites & search:** Hover any widget in Studio and click the star to pin it first in its group, or press **`⌘F`** to filter widgets instantly.
- **Per-app layouts:** Click **Default bar → + Add app layout…** in the top-left of Studio to give any installed Mac app its own custom Touch Bar or Notch layout. Brim switches automatically when you focus that app.
- **Workspace backup:** Use **Settings → Workspace backup → Export workspace** / **Import workspace** to back up or move layouts between Macs.

![Browse view showing all 5 widget packs covering 57 native widgets](docs/screenshots/brim-browse.jpg)

---

## Create a custom shortcut widget

Turn on **Settings → Developer mode** to build reusable buttons for any Mac keyboard shortcut (no coding needed):

1. In **Settings**, toggle **Developer mode** on.
2. Enter a button name (up to 12 characters, such as **Copy** or **Reopen Tab**).
3. Select one or more modifiers (`⌘`, `⌥`, `⌃`, `⇧`) and a key, then click **Create widget**.
4. Return to **Studio → My widgets**, place your button on the Touch Bar or Notch, and click **Apply & Save**.

Shortcuts require Accessibility access and use US keyboard positions. Turning Developer mode off hides **My widgets** while keeping placed buttons working.

---

## Troubleshooting

| What you see | What to try |
| --- | --- |
| Keyboard, media, or Window snap shortcuts do nothing | Open **Settings → Keyboard access**, click **Review Accessibility settings**, enable the copy of Brim you’re running, then click **Recheck access**. After replacing `Brim.app`, macOS may require removing the old entry and re-adding Brim. Full Disk Access is never needed. |
| Notch-only widgets aren’t showing in Studio | You’re in Touch Bar mode. Open **Settings → Your Mac & Notch features** and turn on **Show Notch features & widgets** (or select **Mac with a Notch**). |
| Clicking the notch while in Studio doesn’t run actions | That’s intentional safe preview mode while you edit. Click to select (+ **Delete** to remove), drag off to remove, or double-click to edit. Switch away from Studio (or close Brim) for normal live clicks. |
| A widget won’t fit or looks cut off | Click **Auto-place evenly**, shorten its width in Properties, or group secondary controls inside a **Group** submenu. |
| An app needs its own built-in Apple Touch Bar | Focus the app, click the **Brim hat** in the menu bar, and choose **Use native bar in current app** (`⌘B`), or add it in **Settings → Apps that use Apple’s native Touch Bar**. |
| A System Monitor reading shows `—` | Click the widget in Studio and uncheck any sensor your Mac model doesn’t expose. |
