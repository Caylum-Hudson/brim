[← Brim](README.md)

# Set up Brim

- [Install and first launch](#install-and-first-launch)
- [Use your notch](#use-your-notch)
- [Make it yours](#make-it-yours)
- [Get more from your widgets](#get-more-from-your-widgets)
- [Start a Study or Work session](#start-a-study-or-work-session)
- [Create a custom shortcut widget](#create-a-custom-shortcut-widget)
- [Keyboard shortcuts](#keyboard-shortcuts)
- [Use Brim with a Touch Bar (beta)](#part-2-using-brim-with-a-touch-bar-beta)
- [Back up or move to another Mac](#back-up-or-move-to-another-mac)
- [Troubleshooting](#troubleshooting)

## Install and first launch

Brim works on macOS 13 or later.

1. [Download Brim](https://github.com/Caylum-Hudson/brim/releases/latest/download/Brim.dmg), open it and drag **Brim** onto **Applications**. If you’re updating, quit Brim first. Your layouts carry over.
2. Open **Brim** from Applications. macOS will say it can’t check the app.
3. Go to **System Settings → Privacy & Security** and choose **Open Anyway**.

Step 3 is needed because Brim isn’t notarized, which means Apple hasn’t checked it. Only continue if you trust this download, and stop if macOS says it’s damaged or contains malware. [Apple explains more here](https://support.apple.com/en-us/102445).

You can also install it with [Homebrew](https://brew.sh/):

```sh
brew tap caylum-hudson/tap && brew install --cask brim
```

Brim then asks which Mac you have.

![Welcome to Brim, asking whether your Mac has a notch or a Touch Bar](docs/screenshots/brim-tutorial.jpg)

If you choose a notch, pick a look next. Your real notch shows each one.

![Choosing between the Glass, Dials, Color Blocks and Classic looks](docs/screenshots/brim-look.jpg)

### Use a notch you made on the website

1. Install Brim and open it once.
2. On [the website](https://caylum-hudson.github.io/brim/), use the same browser you made your notch in and choose **Put this on my Mac**. The **Use my website notch** link on Brim’s first screen takes you there too.
3. Choose **Send to Brim**, and let your browser open Brim.
4. Your notch shows it straight away. Choose **Use It** to keep it, or **Not Now** to leave things as they are.

**Use It** replaces your current layout. Choose **Undo** before your next change to get the old one back. Your own scripts, web links, keyboard shortcuts and pictures don’t come across, and Brim tells you how many it left out.

To see the welcome screens again, choose **Replay Tutorial** in **Tips**.

## Use your notch

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/brim-notch-dark.jpg">
  <img src="docs/screenshots/brim-notch-light.jpg" alt="Brim open under the notch with the Everyday widgets">
</picture>

- **Open it.** Move your pointer up into the notch, or press `⌥⇧T`. Moving across it sideways won’t open it.
- **Close it.** Move away, or press `Esc`. The first press closes a pop-up and the next closes the notch.
- **Hold files.** Drag one or many up to the notch and drop them on **File Shelf**. Files you drop together make a pile. Drag the pile to take them all out, or click it to pick just a few.

You start with the **Everyday** widgets. A few need one click first:

- **Weather:** click **Set city**. After that, click it for today’s forecast.
- **Music:** click it to connect Spotify or Apple Music.
- **Up Next:** click it to connect your calendar.
- **Clipboard:** open it once. It saves nothing you copy until then.
- **Mirror:** click it to turn on the camera.

**No notch?** Brim drops down from the top of your screen. To use a bar above the Dock instead, change **Show widgets** in **Settings → Notch**.

## Make it yours

Open Brim and your real notch stays open above the window. That’s where you edit it.

![Studio, with your layouts at the top and every widget below](docs/screenshots/brim-studio.jpg)

| To do this | Do this |
| --- | --- |
| Add a widget | Click it in **Studio**, or drag it up to your notch |
| Move a widget | Drag it along your notch |
| Change its settings | Click it on your notch |
| Remove a widget | Drag it off your notch |
| Undo | Press `⌘Z` |
| Keep your changes | Choose **Apply**, or press `⌘S` |

While Brim’s window is in front, clicking a widget only opens its settings, so you can’t set anything off by accident.

### Start from a setup

**Browse** has five. Click one to try it on your notch, then keep it or choose **Keep Mine** to go back. You can also turn off widget packs you don’t need, which hides them in Studio.

![Browse, with five starter setups above the widget packs](docs/screenshots/brim-browse.jpg)

### Change the look

![Settings, with colors, the Liquid Glass slider and the four notch looks](docs/screenshots/brim-settings.jpg)

- **Look:** choose **Glass**, **Dials**, **Color Blocks** or **Classic** in **Settings → Notch**. Glass looks best on macOS 26 or later. Earlier versions show a simpler frosted panel.
- **Colors:** choose **Tide**, **Iris** or **Daybreak** in **Settings → Appearance**.
- **Liquid Glass:** move the slider from clear to tinted, or choose **Match macOS**.

### Give an app its own widgets

Choose **Add a Layout for an App** in Studio. Your notch switches to it whenever you use that app.

## Get more from your widgets

- **File Shelf:** convert or shrink images, merge PDFs, zip files, rename them, or copy the text in a picture. It can also clear old files after 24 hours.
- **Clipboard:** search your last 100 copies, pin the ones you use often and leave out apps you choose. Your copies are cleared when you quit Brim or your Mac sleeps, unless you choose to keep pinned items.
- **Scratchpad:** keep three notes with checklists, and send them to Notes, Reminders or a text file.
- **Meeting Mode:** join your next call from Calendar, mute your mic and hide Desktop icons before you share your screen.
- **App Mixer:** set the volume of each app. Most apps need macOS 14.2 or later.
- **Focus Timer:** click to start or stop. Hold it while it’s stopped to start a break.
- **Keep Awake:** stop your Mac from sleeping for a set time, or while an app is open.
- **Window Snap:** move the front window to a half or third of the screen, or to your next display.
- **Quick Convert:** convert units, currencies and time zones.

[See every widget](https://caylum-hudson.github.io/brim/widgets.html)

## Start a Study or Work session

One click can open everything you need for a class or project.

![Study Mode settings, with apps, websites and a new Desktop](docs/screenshots/brim-study.jpg)

1. In **Studio → Sessions**, add **Study Mode** or **Work Mode**, then click it on your notch.
2. Add up to 12 apps and 20 websites, one link per line.
3. If you like, add an Apple Shortcut, or turn on **Open on a new Desktop**. A new Desktop needs Accessibility access.
4. Choose **Review & run…** to try it, then **Apply**.

Brim asks you to approve each new session the first time it runs. Some apps with only one window, such as Spotify, may close and reopen.

## Create a custom shortcut widget

Turn any keyboard shortcut into a button.

1. Go to **Settings → Permissions** and turn on **Developer mode**.
2. Name your button, choose its keys, then choose **Create**.
3. Add it from **Studio → My Widgets** and choose **Apply**.

It needs Accessibility access and uses US key positions. If you turn Developer mode off, buttons you’ve already placed keep working.

## Keyboard shortcuts

| Press | To |
| --- | --- |
| `⌥⇧T` | Open or close the notch. Change it in **Settings → Notch** |
| `⌥⇧M` | Mute your mic, once you turn this on in Meeting Mode |
| `⌘F` | Search widgets in Studio |
| `⌘S` | Apply your changes |
| `⌘Z` | Undo |

In Clipboard, use `↑` and `↓` to move, `↵` to paste, `⇧↵` to paste as plain text and `⌘1` to `⌘9` to paste an item directly.

## Part 2: Using Brim with a Touch Bar (beta)

This version hasn’t been tested on a real Touch Bar Mac, so expect rough edges. It uses parts of macOS that Apple doesn’t document, so macOS updates can change how it works.

![Studio on a Touch Bar Mac, with your bar shown above the keyboard](docs/screenshots/brim-touchbar.jpg)

1. Choose **Mac with a Touch Bar** when you first open Brim, or later in **Settings → Touch Bar**.
2. In **Studio**, click a widget or drag it onto the bar. Click one on the bar to change it.
3. Choose **Apply**.

- **Space things out.** The **Arrange** button at the top right spreads widgets evenly or lets you place them anywhere.
- **Keep Apple’s controls.** Turn on **Keep Apple’s Control Strip** in **Settings → Touch Bar**.
- **Keep an app’s own Touch Bar.** Open the app, click the Brim hat in the menu bar and choose **Use Native Bar in Current App**. See the full list in **Settings → Touch Bar**.
- **Get a bigger slider.** Tap Volume or Brightness for a wide one, then tap **Back**.
- **Try the notch too.** Turn on **Show notch widgets** in **Settings → Touch Bar**.
- **Go back to Apple’s Touch Bar.** Turn off the switch in **Settings → Touch Bar**. Your layouts are kept.

## Back up or move to another Mac

Choose **Export** in **Settings → Backup**, then **Import** on the other Mac. It includes your layouts, colors and notch look, and works between Touch Bar and notch Macs. Starred widgets and hidden packs stay on the old Mac. Choose **Apply** after importing to keep the backup.

## Troubleshooting

| What you see | What to do |
| --- | --- |
| Shortcut, media or Window Snap buttons do nothing | Go to **Settings → Permissions** and choose **Open Accessibility Settings…**. Turn on Brim in System Settings, then choose **Check Again**. You may need to do this again after an update. |
| Clicking a widget opens its settings instead of using it | That’s how it works while Brim’s window is in front. Close the window or switch to another app. |
| A widget doesn’t fit | Remove one, or put a few in a **Group**. If the notch is full, Brim offers to make one for you. |
| Notch widgets are missing from Studio | Choose **Mac with a notch** in **Settings → Touch Bar**, or turn on **Show notch widgets** there. |
| System Monitor shows `—` | Your Mac doesn’t share that reading. Click the widget in Studio and turn it off. |

Still stuck? [Report a problem](https://github.com/Caylum-Hudson/brim/issues).
