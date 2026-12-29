<p align="center"><img src="docs/assets/studio.svg" width="76" alt="The Brim hat"></p>
<h1 align="center">Brim</h1>
<p align="center"><strong>The useful notch.</strong><br>Move up to your Mac’s notch for your music, timer, files and more. Move away and it’s gone.</p>
<p align="center"><a href="https://github.com/Caylum-Hudson/brim/releases/latest/download/Brim.dmg"><strong>Download for Mac</strong></a>　·　<a href="https://caylum-hudson.github.io/brim/">Try it on the website</a>　·　<a href="FIRST-RUN.md">Setup guide</a></p>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/brim-notch-dark.jpg">
  <img src="docs/screenshots/brim-notch-light.jpg" alt="A MacBook with Brim open under the notch: music, your next event, a focus timer, weather, Dark Mode, mirror, File Shelf, Keep Awake and Clipboard">
</picture>

<p align="center"><strong>Free and open source · macOS 13 or later · v0.27.0</strong></p>

## What it does

- **Holds your files.** Drag a file up to the notch and **File Shelf** keeps it until you need it. Files you drop together stay in one pile, so they come back out in one drag. It can also shrink images, merge PDFs, zip files and copy the text in a picture.
- **Plays your music.** See what’s on in Spotify or Apple Music, and pause or skip it without opening the app.
- **Keeps you on time.** See your next event, and start a focus timer with one click.
- **Remembers what you copied.** **Clipboard** finds your last 100 copies. Pin the ones you use often.
- **Sets up your work.** One click on **Study Mode** or **Work Mode** opens the apps and websites you chose.
- **Gets out of the way.** A closed notch shows nothing and uses 0% CPU.

There are 57 widgets for your notch. [See them all](https://caylum-hudson.github.io/brim/widgets.html).

## Install

1. [Download Brim](https://github.com/Caylum-Hudson/brim/releases/latest/download/Brim.dmg), open it and drag **Brim** onto **Applications**.
2. Open **Brim** from Applications. macOS will say it can’t check the app.
3. Go to **System Settings → Privacy & Security** and choose **Open Anyway**.

Step 3 is needed because Brim isn’t notarized, which means Apple hasn’t checked it. Only continue if you trust this download, and stop if macOS says it’s damaged or contains malware. [Apple explains more here](https://support.apple.com/en-us/102445).

Prefer Homebrew?

```sh
brew tap caylum-hudson/tap && brew install --cask brim
```

## Your first minute

1. Choose **Mac with a notch**, then pick a look. Your real notch shows each one.
2. Move your pointer up into the notch, or press <kbd>⌥</kbd><kbd>⇧</kbd><kbd>T</kbd>. You start with the **Everyday** widgets pictured above, and can swap them for any you like.
3. Click **Weather** to set your city, **Music** to connect your player and **Up Next** to connect your calendar. Open **Clipboard** once to start saving what you copy.

No notch? Brim can drop down from the top of your screen or float above the Dock.

## Make it yours

![Studio, where you pick widgets for your notch](docs/screenshots/brim-studio.jpg)

- **Add widgets.** Click one in **Studio**, or drag it up to your real notch. Choose **Apply** to keep your changes.
- **Start from a setup.** **Browse** has five ready-made ones.
- **Make it on the website first.** [Try Brim in your browser](https://caylum-hudson.github.io/brim/), then choose **Put this on my Mac** to use that notch in Brim.
- **Change the look.** Pick **Glass**, **Dials**, **Color Blocks** or **Classic** in **Settings → Notch**. Glass looks best on macOS 26 or later. Earlier versions show a simpler frosted panel.
- **Give an app its own widgets.** Your notch switches when you open that app.
- **Make your own button** from any [keyboard shortcut](FIRST-RUN.md#create-a-custom-shortcut-widget).

## Private by default

Brim has no account, no ads and no tracking. Your files, notes and clipboard stay on your Mac. It only goes online for weather, currency rates and Spotify album covers. [Read the details](https://caylum-hudson.github.io/brim/privacy.html).

Some widgets need permission from macOS, such as Accessibility for snapping windows. Brim asks when you use them.

## Touch Bar (beta)

Brim started on the Touch Bar and still works there. This version hasn’t been tested on a real Touch Bar Mac, so expect rough edges. [Set it up](FIRST-RUN.md#part-2-using-brim-with-a-touch-bar-beta), and please [tell us how it went](https://github.com/Caylum-Hudson/brim/issues).

## Help and feedback

[Setup guide](FIRST-RUN.md) · [Tips](https://caylum-hudson.github.io/brim/tips.html) · [Fix a problem](FIRST-RUN.md#troubleshooting) · [What’s new](CHANGELOG.md) · [Report a bug or share an idea](https://github.com/Caylum-Hudson/brim/issues)

If Brim is useful to you, a star helps other people find it.

<details>
<summary><strong>Build it yourself</strong></summary>

<br>

You need Apple’s Command Line Tools, Python 3 and Node.js 22.12 or later. Quit Brim first.

```sh
git clone https://github.com/Caylum-Hudson/brim.git &&
cd brim &&
npm ci --ignore-scripts &&
./build-local.sh &&
open "../Brim.app"
```

- `npm run dev` opens the editor in your browser.
- `npm run lint` and `npm test` run the checks.
- `./scripts/package-mac.sh` makes the installer in `local-build/release/`.
- `node scripts/build-widgets-page.mjs` updates the website’s widget list.

[How each version is checked](VERIFICATION.md)

</details>

## License

[MIT](LICENSE). Built on [MTMR Designer](https://github.com/josmanvis/mtmr-designer) and [MTMR](https://github.com/Toxblh/MTMR).
