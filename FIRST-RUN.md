[← Brim](README.md)　/　Getting started

# Build your first bar

This walkthrough adds a focus timer, a shortcut for finding apps, and Apple’s expandable controls. If you already have a layout you like, choose **Settings → Export workspace** first.

## Install and open Studio

1. [Download the Mac installer](https://github.com/Caylum-Hudson/touch-bar-studio/releases/latest/download/Touch-Bar-Studio.dmg) on a MacBook Pro with a Touch Bar running macOS 13 or newer. The same file works with Intel and Apple silicon.
2. Double-click **Touch-Bar-Studio.dmg**. Drag the app to the **Applications** folder in the window. Quit an older copy before replacing it.
3. Eject the disk image in Finder. Launch Studio from **Applications**.
4. The **Quick start tutorial** pops up automatically on first launch. Pick **Liquid Glass** or **Solid**, optionally select **Open Accessibility settings** for keyboard and media buttons, then choose **Start editing**. You can reopen the tutorial anytime by clicking **Tutorial** in the top-right toolbar.

![Quick start tutorial popup on first launch highlighting native per-app Touch Bar fallback](docs/screenshots/glass-Setup.jpg)

This download hasn’t been notarized by Apple. If macOS can’t verify the developer, [read Apple’s first-open instructions](https://support.apple.com/en-us/102445). After attempting to open it, you can choose **System Settings → Privacy & Security → Open Anyway** if you trust this copy. If you see a damage or malware warning, stop.

The pictures show the editor with sample data. In the Mac app, the top right has a Touch Bar switch in place of **Browser preview**.

## 1. Start with the Default bar

Open **Studio**. The button at the top left tells you which layout you're editing. Choose **Default bar**. The thin black strip along the bottom is your preview. It stays in view as you scroll.

Find **Focus timer** under **Time & status**. Click **+** or drag the icon down into the preview. Set **Work Time** to **25** and **Rest Time** to **5**. Both fields use minutes. Click **Done**.

![Focus timer settings with a 25 minute work period and 5 minute rest period](docs/screenshots/everyday-timer.png)

## 2. Add a shortcut and arrange the buttons

Type **Spotlight** into **Search widgets**. Drag the magnifying glass down next to the timer. Clear the search field to see all your packs again.

Click **Auto-place evenly**. The first and last widgets meet the edges of the available space. Studio divides the remaining space between them. If they won't fit, select a widget in the preview and click **Remove widget**, then try again. **Undo** restores your previous placement.

![Nine widgets arranged across the bar with the native strip reserved on the right](docs/screenshots/everyday-arranged.png)

## 3. Keep Apple’s controls

Click **+ macOS Control Strip** above the preview or drag it to the far right. A check mark means it’s already on. This takes effect immediately for every layout. You can also change it in **Settings**.

Click the preview arrow to see the expanded layout and **×** to return. This is a visual example. The physical Touch Bar uses your Mac’s own controls. To change which Apple buttons appear, use **Settings → Open Apple Keyboard settings…** and look for Touch Bar customization.

![Expanded Control Strip example with brightness, playback and volume buttons](docs/screenshots/everyday-expanded.png)

## 4. Try it on your Mac

Choose **Apply & Save**. If the switch reads **Touch Bar off**, click it once to turn it on. On the physical Touch Bar, try these actions.

- Tap **Focus** to start work. Tap again to reset. Press and hold while idle to start a break. The timer keeps counting across app changes and sleep.
- Tap **Spotlight** and type an app name. Press Escape to close the search.
- Tap the arrow on the right to expand Apple’s controls. Close them to return to your widgets.
- Tap a volume or brightness slider icon for a larger adjustment, then **Back**.

Click **Touch Bar on** in Studio whenever you want macOS to take over again. Your saved layouts stay in place.

## 5. Keep an app’s native Touch Bar

> [!TIP]
> **Love an app’s built-in Touch Bar?** You don’t have to turn Studio off. Tell Studio to step aside automatically for specific apps—like Logic Pro, Safari, Final Cut Pro, or Xcode—so their native Apple Touch Bar always appears when you switch to them, and your Studio bar returns the instant you switch away.

You can set this up in two ways (both stay in sync):

1. **Fastest way (from any app):** Switch to the app you want to keep native, click the **Brim hat icon** in your macOS menu bar, and choose **Use native bar in current app** (`⌘B`).
2. **Manage your full list in Settings:** Open **Studio → Settings → Apps that use Apple’s native Touch Bar**. Click **+ Choose app…** to add apps ahead of time, or click **Remove** to bring Studio back for that app.

![Settings showing Apps that use Apple’s native Touch Bar](docs/screenshots/settings-native-apps.jpg)

## 6. Make the library yours

Hover over a widget and click the star to pin it to **Favorites**. Click the eye beside a group to send it to **More controls**. Open that section and click the eye again to bring it back.

**Browse** searches pack names and the widgets inside them. Sort by name, when you added the pack, or widget count. Removing a pack from the library leaves widgets already on your bar in place.

![Browse showing the four included widget packs and their icons](docs/screenshots/everyday-browse.png)

### Give one app its own layout

Open **Default bar → + Add app layout…** and select an app. You’ll start with a copy of your default widgets. Edit it, choose **Apply & Save**, then switch to that app. The top-left picker shows what you’re editing. **Active now** appears if the physical bar is using a different layout.

### Back up or restore

**Settings → Export workspace** saves your layouts and appearance to a JSON file. **Import workspace** loads a backup for review. Choose **Apply & Save** to activate it. Your current Control Strip preference stays in effect. Favorites and hidden packs stay on this Mac. Keep backups private if they contain personal app links or paths.

## Test without a physical Touch Bar

On macOS 13 or later, open **Settings → Touch Bar Simulator**. Choose the drop-down at the top of your screen or a floating bar above the Dock. Both work without a physical Touch Bar or a camera notch. Press **⌥⇧T** to show the drop-down.

In the **Brim source build**, hover opens the bar only when you move up into the notch from below. You can cross it sideways at any speed. The **Touch Bar Studio v0.19.0** download still opens on hover from any direction.

Click **Apply & Save** after editing your layout. The simulator uses your saved controls, including app-specific profiles and submenus.

Right-click the bar to switch between 1,085 and 1,004 point widths or stress-test an 861 point bar. With the compact strip enabled, that last preset leaves 685 points for widgets. Check **Settings → Touch Bar Simulator** for the current renderer and widget width.

Click for a tap, hold for at least 0.4 seconds and release for a long press, or drag an expanded slider. These actions are live. For example, the volume slider changes your Mac’s volume. The expandable strip is a simulation of common controls. Apple’s own app-specific bars, haptics and multi-finger gestures require hardware. To hide the panel, use the Brim menu or right-click anywhere on the bar.

## Start a study or work session

Available in the current development build. The public v0.16.0 installer predates this feature.

1. Under **Studio → Sessions**, add **Study mode** or **Work mode**. Rename it for a course or project if you like.
2. Click **+ Add app** for each Mac app you want, such as Notes and Calendar. Paste full website addresses into **Websites**, one per line. For example, use `https://learn.canterbury.ac.nz` and `https://outlook.office.com`. A session can launch up to 12 apps and 20 websites. A single destination works too.
3. To silence notifications, open **Shortcuts** and create **Study time**. Add **Set Focus**, select **Do Not Disturb** or your own Focus, and choose when it should end. Configure exceptions under **System Settings → Focus**. If your Mac offers **Set Low Power Mode**, you can add that action too. Run the shortcut once to review permissions.
4. In Studio, click **Choose from Shortcuts…** and select **Study time**. The Shortcut starts alongside the apps and links. If it fails, the other destinations can still open.
5. Optionally enable **Open on a new Desktop**. Studio needs Accessibility access to open Mission Control and select a new Space on the main display. Leave everything else blank to create a dedicated Desktop button. Studio requests a fresh browser window for your links. For some apps such as Spotify, it may close and reopen an existing window. Save your work first. App-specific window rules can still bring you back to a previous Space.
6. **Review & run…** launches the session after you approve it. **Apply & Save** puts the button on your Touch Bar. The first run of each new combination asks for approval on this Mac.

Each tap opens the listed links in your default browser and may create duplicate tabs. Session names, shortcut names, app identifiers and links are included in workspace exports. Avoid links containing private access tokens. Tapping again starts the session again. To end it, use a timed Focus or add a separate **Finish** button with a Shortcut that turns off your chosen settings.

## Create a custom widget

Developer mode is optional and starts off. It lets you create buttons that send keyboard shortcuts to the active app. No code or administrator account is needed to create a button.

1. In **Settings**, turn on **Developer mode**.
2. Enter **Copy** as the button name. Names must be unique and can contain up to 12 characters.
3. Select **⌘ command** and **C**. Choose **Create widget**. Copy appears in the list below.

![Developer mode with Command and C selected and Copy saved](docs/screenshots/developer-mode.png)

4. Return to **Studio → My widgets**. Click **+** beside Copy or drag the button onto the preview. If needed, choose **Auto-place evenly**.
5. Choose **Apply & Save**. With the Touch Bar on, select some text in another app, tap Copy and paste into a blank note to test it.

![Copy in the widget library and placed on the preview](docs/screenshots/my-widgets.png)

Try ⌘ V for Paste, ⌘ Z for Undo or ⇧ ⌘ T to reopen a closed browser tab. Select at least one modifier. Shortcuts use US keyboard positions and require Accessibility access. The active app determines what each shortcut does.

Turning off Developer mode hides My widgets. Removing a template from the library leaves existing buttons on your layouts. To remove one from the bar, select it in the preview and choose **Remove widget**, then **Apply & Save**. Templates stay on this Mac. Workspace exports include placed buttons.

## Troubleshooting

| What you see | What to try |
| --- | --- |
| Shortcuts do nothing | In Settings, check **Keyboard access**. Select **Review Accessibility settings**, enable the copy you’re running, then **Recheck access**. After a rebuild, macOS may require removing the old app entry and adding the current copy again. Full Disk Access doesn't grant keyboard control. |
| A shortcut opens something else | Try the key combination below on your keyboard. If it behaves differently there too, check your Mac’s Keyboard Shortcuts settings. |
| A widget is missing | Clear search, expand the pack heading, check **More controls**, then check **Browse**. |
| A widget is cut off | Try **Auto-place evenly**. Remove a widget or put several in a Group if you need more space. The native strip reserves the right edge. |
| A reading is unavailable | In System Monitor, uncheck readings your Mac doesn't expose. Some Macs lack a supported GPU or temperature sensor. |
| The bar looks unchanged | Check **Touch Bar on**, the selected app layout and **Apply & Save**. Browser preview cannot drive hardware. |
| An app needs its own built-in Touch Bar | Focus the app, open the **Brim** menu bar icon and click **Use native bar in current app** (`⌘B`), or add it in **Settings → Apps that use Apple’s native Touch Bar**. |

The four shortcut widgets send fixed keyboard shortcuts. **Spotlight** sends ⌘ Space, **Capture area** sends ⇧ ⌘ 4, **Mission Control** sends ⌃ ↑ and **App windows** sends ⌃ ↓. See Apple’s [Mac keyboard shortcuts](https://support.apple.com/en-us/102650) and [screenshot guide](https://support.apple.com/en-ie/102646).
