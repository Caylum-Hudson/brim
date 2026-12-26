// Single source of truth for Brim's interactive landing-page Widget Explorer
// and the automated isolated screen-recording capture lineup.
// 59 native Swift widgets + Study Mode & Work Mode sessions = 61 interactive entries.
window.BRIM_WIDGET_CATALOG = [
  // ── Notch & Sessions (11) ──────────────────────────────────────────────────
  {
    slug: 'study-mode',
    pack: 'notch',
    icon: 'ic-book',
    name: 'Study Mode',
    mode: 'Notch & Touch Bar (beta)',
    status: 'Accessibility (for new Desktop)',
    shortcut: 'One-tap session',
    summary: 'Open apps, course links, Focus & a new macOS Desktop in one tap.',
    howItWorks: 'Configure a Study button with up to 12 Mac apps, 20 course or research URLs, an optional Apple Shortcut (such as enabling Study Focus), and Open on a new Desktop. One tap creates a fresh Mission Control Space, opens a clean browser window with your links, launches Notes or Calendar, and runs your Shortcut after one-time local SHA-256 approval.',
    highlights: [
      'Creates a dedicated macOS Desktop Space automatically',
      'Opens up to 12 apps and 20 URLs in a fresh browser window',
      'Runs an optional Apple Shortcut for Focus, music, or timers',
      'Local SHA-256 approval protects every session combination'
    ],
    video: 'assets/demos/widgets/study-mode.mp4',
    poster: 'assets/demos/widgets/study-mode.jpg',
    fallbackVideo: 'assets/demos/02-study.mp4',
    fallbackPoster: 'assets/demos/02-study.jpg'
  },
  {
    slug: 'work-mode',
    pack: 'notch',
    icon: 'ic-briefcase',
    name: 'Work Mode',
    mode: 'Notch & Touch Bar (beta)',
    status: 'Accessibility (for new Desktop)',
    shortcut: 'One-tap session',
    summary: 'Launch your editor, Terminal, project board & Work Focus in one tap.',
    howItWorks: 'Built on the same local session engine as Study Mode, Work Mode lets you spin up a clean workspace for coding, writing, or client work. Name buttons per project, attach your IDE, Terminal, browser URLs, and a Work Focus Shortcut, and switch into flow without manually arranging windows.',
    highlights: [
      'Create multiple custom project sessions with distinct labels',
      'Supports optional new Desktop Space separation',
      'Zero cloud accounts — everything runs locally on macOS',
      'Preview safely with Review & run… before saving'
    ],
    video: 'assets/demos/widgets/work-mode.mp4',
    poster: 'assets/demos/widgets/work-mode.jpg',
    fallbackVideo: 'assets/demos/02-study.mp4',
    fallbackPoster: 'assets/demos/02-study.jpg'
  },
  {
    slug: 'file-shelf',
    pack: 'notch',
    icon: 'ic-tray',
    name: 'File Shelf + Smart Actions',
    mode: 'Notch Only',
    status: 'Built in',
    shortcut: 'Drag to top edge',
    summary: 'Stage files, convert PNG/JPG/HEIC/WebP, peek ZIPs, inline-rename, OCR & run Shortcuts.',
    howItWorks: 'Drag files from Finder, Safari, or screenshots straight up to the top edge of your screen to park them beside the camera while you switch apps or Spaces. Click the wand menu or any staged item to convert image formats (PNG, JPG, HEIC, WebP), shrink & strip EXIF/GPS metadata, peek inside .zip/.jar/.epub archives without extracting, rename inline before AirDrop, merge PDFs, grab text with on-device Vision OCR, or run a custom Apple Shortcut.',
    highlights: [
      'Image format converter (PNG / JPG / HEIC / WebP) + Shrink & EXIF/GPS strip',
      'Archive peek preview (non-extracting) & inline rename before AirDrop',
      'Optional 24h auto-expiring shelf & Clear After Drag Out toggle',
      'Custom Drop Action slot runs any installed Apple Shortcut on staged files'
    ],
    video: 'assets/demos/widgets/file-shelf.mp4',
    poster: 'assets/demos/widgets/file-shelf.jpg',
    fallbackVideo: 'assets/demos/01-fileshelf.mp4',
    fallbackPoster: 'assets/demos/01-fileshelf.jpg'
  },
  {
    slug: 'meeting-mode',
    pack: 'notch',
    icon: 'ic-mirror',
    name: 'Meeting & Safe Mode',
    mode: 'Notch Only',
    status: 'Built in · Local Calendar',
    shortcut: '⌥⇧M (opt-in mic)',
    summary: 'Pre-meeting countdown, 1-click Join, crash-safe Desktop/DND hide & synced mic mute.',
    howItWorks: 'Reads upcoming Zoom, Google Meet, Microsoft Teams, Webex, and FaceTime links directly from your local macOS Calendar (zero account logins). Shows a compact "in 3m" or "Live" badge with a 1-click Join banner, monitors live CoreAudio mic/camera activity, optionally pauses/resumes Spotify or Apple Music during calls, and flips Screen-Share Safe Mode to hide Desktop icons and turn on DND with disk-persisted crash-safe auto-restore.',
    highlights: [
      'Pre-meeting countdown badge ("in 3m" / "Live") + 1-click Join banner',
      'Crash-safe Screen-Share Safe Mode restores Desktop icons & DND on relaunch',
      'Optional auto-pause & resume for Spotify and Apple Music',
      'Synced mic-mute state with Mic Mute widget + opt-in ⌥⇧M global hotkey'
    ],
    video: 'assets/demos/widgets/meeting-mode.mp4',
    poster: 'assets/demos/widgets/meeting-mode.jpg',
    fallbackVideo: 'assets/demos/06-safe-mode.mp4',
    fallbackPoster: 'assets/demos/06-safe-mode.jpg'
  },
  {
    slug: 'airdrop',
    pack: 'notch',
    icon: 'ic-airdrop',
    name: 'AirDrop Zone',
    mode: 'Notch Only',
    status: 'Built in',
    shortcut: 'Drop file onto AirDrop',
    summary: 'Drop dragged or staged files straight into macOS AirDrop without opening Finder.',
    howItWorks: 'Drag any file from Finder, a browser, or your File Shelf straight onto the AirDrop tile in the right wing. Brim invokes the native macOS NSSharingService(.sendViaAirDrop) sheet immediately so you can beam files to your iPhone, iPad, or nearby Mac in one motion.',
    highlights: [
      'Works directly with dragged Finder files or files already parked on File Shelf',
      'Uses native macOS AirDrop sharing service — no third-party daemon',
      'Pair with File Shelf inline rename & EXIF strip before sharing'
    ],
    video: 'assets/demos/widgets/airdrop.mp4',
    poster: 'assets/demos/widgets/airdrop.jpg',
    fallbackVideo: 'assets/demos/01-fileshelf.mp4',
    fallbackPoster: 'assets/demos/01-fileshelf.jpg'
  },
  {
    slug: 'clipboard',
    pack: 'notch',
    icon: 'ic-clip',
    name: 'Rich Clipboard (20)',
    mode: 'Notch Only',
    status: 'Built in',
    shortcut: '↑↓ · ↵ · ⇧↵ · ⌘1–9 · ESC',
    summary: 'Smart URL/JSON/Color actions, full keyboard nav, per-app ignore & ephemeral privacy.',
    howItWorks: 'Captures your last 20 clips (text, downscaled images, links, and hex color swatches) strictly on notch open with 0% background polling. Contextual smart actions let you open URLs, strip utm_*/tracking query parameters, copy hex colors as HEX/RGB/HSL, or pretty-print JSON. Navigate everything from the keyboard, ignore specific apps, and keep history ephemeral across sleep/quit by default (with opt-in pinned persistence).',
    highlights: [
      'Smart actions: Open URL, Strip utm_* tracking params, HEX/RGB/HSL, Format JSON',
      'Full keyboard navigation: ↑↓ select, ↵ paste, ⇧↵ plain text, ⌘1–9 quick paste, ESC close',
      'Per-app pause & ignore list + automatic skip for password managers',
      'Privacy-first default clears on sleep/quit (opt-in Keep Pinned toggle)'
    ],
    video: 'assets/demos/widgets/clipboard.mp4',
    poster: 'assets/demos/widgets/clipboard.jpg',
    fallbackVideo: 'assets/demos/03-clipboard.mp4',
    fallbackPoster: 'assets/demos/03-clipboard.jpg'
  },
  {
    slug: 'scratchpad',
    pack: 'notch',
    icon: 'ic-edit',
    name: '3-Pad Scratchpad',
    mode: 'Notch Only',
    status: 'Built in',
    shortcut: 'ESC to close',
    summary: '3 quick note tabs, clickable markdown checklists & timestamped .md / Notes / Reminders export.',
    howItWorks: 'Pop open a distraction-free notepad right under the camera with 3 independent quick pads. Switch between Edit mode and Checklist preview to click - [ ] markdown tasks directly without typing brackets, then export any pad to Apple Notes, Reminders, or auto-timestamped append (## YYYY-MM-DD HH:mm) to your chosen Markdown file.',
    highlights: [
      '3 persistent quick pads for separate meetings, code snippets, or to-dos',
      'Clickable Markdown checkboxes (- [ ] ↔ - [x]) in Checklist view',
      'Auto-timestamped append to any configurable .md file path',
      'One-click send to Apple Notes or Reminders'
    ],
    video: 'assets/demos/widgets/scratchpad.mp4',
    poster: 'assets/demos/widgets/scratchpad.jpg'
  },
  {
    slug: 'camera-mirror',
    pack: 'notch',
    icon: 'ic-mirror',
    name: 'Camera Mirror',
    mode: 'Notch Only',
    status: 'Camera (on demand)',
    shortcut: 'Click to preview',
    summary: 'Instant webcam check right below the camera with 0% idle camera usage.',
    howItWorks: 'Check your framing or lighting right before joining a video call. Brim allocates AVCaptureSession lazily the instant you open the Mirror popover and tears it down completely the moment you close it or collapse the notch — the green MacBook camera indicator light never stays on in the background.',
    highlights: [
      'Lazy AVCaptureSession: 0% CPU/GPU and zero camera light when closed',
      'Longer 8s auto-collapse grace while you check lighting',
      'Protected by approval hold during first-time macOS camera permission'
    ],
    video: 'assets/demos/widgets/camera-mirror.mp4',
    poster: 'assets/demos/widgets/camera-mirror.jpg'
  },
  {
    slug: 'pin-open',
    pack: 'notch',
    icon: 'ic-pin',
    name: 'Pin Open',
    mode: 'Notch Only',
    status: 'Built in',
    shortcut: 'Click to toggle pin',
    summary: 'Lock the Notch Drop-Down open while you monitor stats, drag files, or follow timers.',
    howItWorks: 'Tap the Pin button in the notch wing to keep Brim expanded continuously while you work across apps. Unpin anytime (or press ⌥⇧T) to return to context-aware auto-collapse.',
    highlights: [
      'Overrides auto-collapse until unpinned',
      'Great for long file staging, live CPU monitoring, or focus sessions',
      'Clean visual highlight shows pinned state at a glance'
    ],
    video: 'assets/demos/widgets/pin-open.mp4',
    poster: 'assets/demos/widgets/pin-open.jpg'
  },
  {
    slug: 'profile-pill',
    pack: 'notch',
    icon: 'ic-ally',
    name: 'Profile Pill',
    mode: 'Notch Only',
    status: 'Built in',
    shortcut: 'Click to switch bars',
    summary: 'Show your active bar profile and switch layouts or open Studio right from the left wing.',
    howItWorks: 'Shows the name of the layout in use, whether that is Default or one for the app you have open. Click it to switch between saved profiles manually or jump straight into Brim Studio.',
    highlights: [
      'Shows which global or per-app layout is currently active',
      'Quickly switch profiles without opening Studio',
      'Matches your chosen Tide, Iris, or Daybreak palette'
    ],
    video: 'assets/demos/widgets/profile-pill.mp4',
    poster: 'assets/demos/widgets/profile-pill.jpg'
  },
  {
    slug: 'mini-media',
    pack: 'notch',
    icon: 'ic-music',
    name: 'Mini Media',
    mode: 'Notch Only',
    status: 'Built in',
    shortcut: 'Wing media controls',
    summary: 'Compact play/pause and previous/next controls sized specifically for either notch wing.',
    howItWorks: 'Packs essential playback controls into a tight wing tile beside the camera so your main row stays free for sliders, timers, and system meters.',
    highlights: [
      'Fits cleanly in Left Wing or Right Wing beside the camera',
      'Single-click play/pause and track navigation',
      'Pairs cleanly with Now Playing or App Mixer'
    ],
    video: 'assets/demos/widgets/mini-media.mp4',
    poster: 'assets/demos/widgets/mini-media.jpg'
  },

  // ── Sound & Media (11) ─────────────────────────────────────────────────────
  {
    slug: 'app-mixer',
    pack: 'sound',
    icon: 'ic-vol',
    name: 'Per-App Volume Mixer',
    mode: 'Notch & Touch Bar (beta)',
    status: 'Hardware · macOS 14.2+ taps',
    shortcut: 'Click for live mixer',
    summary: 'Master & per-app sliders/mute, Calls/Focus scenes, Duck −50% & output route indicator.',
    howItWorks: 'Control Master volume alongside live sliders and mute toggles for Spotify, Apple Music, VLC, Firefox, Chrome, Discord, and other active audio apps via macOS 14.2+ CoreAudio Process Taps. Apply 1-click Calls, Focus, or Reset audio scenes, toggle Duck −50% to temporarily quiet everything, see your active output route, and remember per-app levels.',
    highlights: [
      'One-click Calls, Focus, and Reset audio preset scenes',
      'Duck −50% toggle halves active apps and restores exact levels cleanly',
      'Live default output routing badge updated via CoreAudio listeners',
      'Remembers per-app levels automatically when enabled'
    ],
    video: 'assets/demos/widgets/app-mixer.mp4',
    poster: 'assets/demos/widgets/app-mixer.jpg',
    fallbackVideo: 'assets/demos/07-mixer.mp4',
    fallbackPoster: 'assets/demos/07-mixer.jpg'
  },
  {
    slug: 'now-playing',
    pack: 'sound',
    icon: 'ic-music',
    name: 'Now Playing',
    mode: 'Notch & Touch Bar (beta)',
    status: 'Built in',
    shortcut: 'Click for popover · Double/Long skip',
    summary: '120fps GPU track marquee with event-driven updates & interactive scrub popover.',
    howItWorks: 'Displays the current artist and track from Spotify, Apple Music, VOX, or browser tabs with a smooth 120fps Core Animation marquee that pauses automatically when collapsed. Updates immediately via macOS DistributedNotificationCenter (0% polling when no player is running). On Notch Macs, click to open a rich Now Playing popover with artwork, timeline scrubber, and transport controls.',
    highlights: [
      'Instant updates via Spotify & Apple Music distributed notifications',
      'Zero background ScriptingBridge polling when idle or collapsed',
      'Interactive popover with seek bar, artwork, and Open Player button',
      'Double-tap previous track, long-press next track on Touch Bar'
    ],
    video: 'assets/demos/widgets/now-playing.mp4',
    poster: 'assets/demos/widgets/now-playing.jpg'
  },
  {
    slug: 'mic-mute',
    pack: 'sound',
    icon: 'ic-mic',
    name: 'Mic Mute',
    mode: 'Notch & Touch Bar (beta)',
    status: 'Hardware · CoreAudio',
    shortcut: 'Synced with ⌥⇧M',
    summary: 'Hardware CoreAudio microphone mute with live red indicator synced to Meeting Mode.',
    howItWorks: 'Mutes your active macOS default input device directly through CoreAudio (falling back to input gain scalar on USB mics without a mute bit). Lights up red whenever muted and stays in instant lockstep with Meeting Mode and the opt-in ⌥⇧M global hotkey.',
    highlights: [
      'Event-driven CoreAudio listeners — 0% polling',
      'Works with built-in mics, AirPods, and USB audio interfaces',
      'Instant visual sync with Meeting Mode & ⌥⇧M hotkey'
    ],
    video: 'assets/demos/widgets/mic-mute.mp4',
    poster: 'assets/demos/widgets/mic-mute.jpg'
  },
  {
    slug: 'audio-output',
    pack: 'sound',
    icon: 'ic-headphones',
    name: 'Audio Output + AirPods',
    mode: 'Notch & Touch Bar (beta)',
    status: 'Hardware · CoreAudio',
    shortcut: 'Click to switch output',
    summary: '1-click audio output switcher with Bluetooth/AirPods battery & <20% low-battery alert pill.',
    howItWorks: 'Shows your active output device (MacBook Speakers, AirPods, studio DAC, HDMI) and switches outputs in one click without digging into Control Center. Reads Bluetooth headset battery on demand via CoreAudio/IOKit and highlights a warning pill automatically whenever AirPods drop below 20%.',
    highlights: [
      'One-click switch across speakers, AirPods, USB DACs & monitors',
      'Low AirPods / Bluetooth battery warning pill (<20% orange, ≤10% red)',
      'Strictly event-driven on output change & notch open (0% idle CPU)'
    ],
    video: 'assets/demos/widgets/audio-output.mp4',
    poster: 'assets/demos/widgets/audio-output.jpg'
  },
  {
    slug: 'volume-slider',
    pack: 'sound',
    icon: 'ic-vol',
    name: 'Volume Slider',
    mode: 'Notch & Touch Bar (beta)',
    status: 'Hardware · CoreAudio',
    shortcut: 'Drag or tap to expand',
    summary: 'Smooth native macOS volume slider that expands full-width on Touch Bar.',
    howItWorks: 'Adjusts macOS system output volume directly via CoreAudio with zero lag. On compact layouts or physical Touch Bars, tap to expand into a full-width precision slider with quiet/loud endpoints and a Back button.',
    highlights: [
      'Direct CoreAudio volume read/write with hardware listeners',
      'Expands to a full-width precision slider on tap',
      'Accepts first-mouse dragging immediately in Notch popovers'
    ],
    video: 'assets/demos/widgets/volume-slider.mp4',
    poster: 'assets/demos/widgets/volume-slider.jpg'
  },
  {
    slug: 'mute-output',
    pack: 'sound',
    icon: 'ic-vol',
    name: 'Mute Output',
    mode: 'Notch & Touch Bar (beta)',
    status: 'Accessibility required',
    shortcut: 'One-tap mute',
    summary: 'Silence or unmute your Mac’s system audio output in one tap.',
    howItWorks: 'Toggles macOS system sound mute immediately using native system media events, updating its visual state to reflect whether audio is currently silenced.',
    highlights: [
      'Instant one-tap silence for speakers or headphones',
      'Compact icon-only key that fits any dense bar'
    ],
    video: 'assets/demos/widgets/mute-output.mp4',
    poster: 'assets/demos/widgets/mute-output.jpg'
  },
  {
    slug: 'volume-down',
    pack: 'sound',
    icon: 'ic-vol',
    name: 'Volume Down',
    mode: 'Notch & Touch Bar (beta)',
    status: 'Accessibility required',
    shortcut: 'Step volume down',
    summary: 'Lower system output volume one macOS step per tap.',
    howItWorks: 'Sends the native macOS Volume Down hardware media key event so you get the standard HUD feedback and exact step increments.',
    highlights: [
      'Triggers standard macOS volume step & HUD',
      'Compact single-key footprint alongside Volume Up'
    ],
    video: 'assets/demos/widgets/volume-down.mp4',
    poster: 'assets/demos/widgets/volume-down.jpg'
  },
  {
    slug: 'volume-up',
    pack: 'sound',
    icon: 'ic-vol',
    name: 'Volume Up',
    mode: 'Notch & Touch Bar (beta)',
    status: 'Accessibility required',
    shortcut: 'Step volume up',
    summary: 'Raise system output volume one macOS step per tap.',
    howItWorks: 'Sends the native macOS Volume Up hardware media key event with familiar macOS HUD feedback and repeatable step control.',
    highlights: [
      'Triggers standard macOS volume step & HUD',
      'Pairs with Volume Down and Mute for classic hardware controls'
    ],
    video: 'assets/demos/widgets/volume-up.mp4',
    poster: 'assets/demos/widgets/volume-up.jpg'
  },
  {
    slug: 'previous-track',
    pack: 'sound',
    icon: 'ic-prev',
    name: 'Previous Track',
    mode: 'Notch & Touch Bar (beta)',
    status: 'Accessibility required',
    shortcut: 'Media rewind',
    summary: 'Jump back to the start of the track or previous song in one tap.',
    howItWorks: 'Sends the system Previous Track media event to whichever player macOS currently targets (Spotify, Apple Music, YouTube, Podcasts, and more).',
    highlights: [
      'Works across Spotify, Apple Music, browsers & podcast apps',
      'Zero background polling'
    ],
    video: 'assets/demos/widgets/previous-track.mp4',
    poster: 'assets/demos/widgets/previous-track.jpg'
  },
  {
    slug: 'play-pause',
    pack: 'sound',
    icon: 'ic-play',
    name: 'Play / Pause',
    mode: 'Notch & Touch Bar (beta)',
    status: 'Accessibility required',
    shortcut: 'Media play/pause',
    summary: 'Pause or resume playback across Spotify, Apple Music, and browser media.',
    howItWorks: 'Sends the native macOS Play/Pause media key event so any active audio or video player responds immediately.',
    highlights: [
      'Universal media toggle for music, podcasts, and browser video',
      'Works identically on physical Touch Bars and Notch Drop-Down'
    ],
    video: 'assets/demos/widgets/play-pause.mp4',
    poster: 'assets/demos/widgets/play-pause.jpg'
  },
  {
    slug: 'next-track',
    pack: 'sound',
    icon: 'ic-next',
    name: 'Next Track',
    mode: 'Notch & Touch Bar (beta)',
    status: 'Accessibility required',
    shortcut: 'Media next',
    summary: 'Skip forward to the next song or chapter in one tap.',
    howItWorks: 'Sends the native macOS Next Track media key event to your active media player.',
    highlights: [
      'Works across Spotify, Apple Music, and browser players',
      'Clean compact media strip when grouped with Previous & Play/Pause'
    ],
    video: 'assets/demos/widgets/next-track.mp4',
    poster: 'assets/demos/widgets/next-track.jpg'
  },

  // ── Display & Power (11) ───────────────────────────────────────────────────
  {
    slug: 'keep-awake',
    pack: 'display',
    icon: 'ic-bolt',
    name: 'Keep Awake (Caffeine)',
    mode: 'Notch & Touch Bar (beta)',
    status: 'Built in · IOKit',
    shortcut: '30m · 1h · 2h · ∞',
    summary: 'Prevents Mac sleep, even after Brim closes, with 20% low-battery shutoff & while-app-open rule.',
    howItWorks: 'Runs macOS’s own caffeinate tool in a small separate process, so your Mac stays awake during builds, downloads, or presentations without installing a separate Caffeine app. Pick 30m, 1h, 2h, or Indefinite, optionally auto-stop if unplugged battery drops to 20%, or keep awake automatically while a chosen app is running.',
    highlights: [
      'Timed presets (30m / 1h / 2h / ∞) with live remaining countdown',
      '"Stop when battery hits 20%" safety shutoff, always on while Brim is closed',
      'Event-driven "Keep Awake while app is open" rule via NSWorkspace',
      'Carries on after Brim quits or updates, and still ends on time'
    ],
    video: 'assets/demos/widgets/keep-awake.mp4',
    poster: 'assets/demos/widgets/keep-awake.jpg'
  },
  {
    slug: 'color-picker',
    pack: 'display',
    icon: 'ic-sparkles',
    name: 'Color Picker + WCAG',
    mode: 'Notch & Touch Bar (beta)',
    status: 'Built in · NSColorSampler',
    shortcut: 'Pick · 10 swatches · WCAG',
    summary: 'Native macOS screen loupe with HEX/RGB/HSL copy, 10-swatch history & WCAG 2.1 AA/AAA checker.',
    howItWorks: 'Launches the native macOS NSColorSampler pixel loupe to sample any color on your display, stores your last 10 picks persistently, lets you copy HEX, RGB, or HSL in one click, and instantly computes exact WCAG 2.1 contrast ratios (AAA / AA / AA Large / Fail) against white, black, and your previously picked swatch.',
    highlights: [
      'Native pixel-accurate macOS loupe (zero screen-recording permission needed)',
      'Persistent 10-swatch history — click any swatch to inspect or copy',
      'Live WCAG 2.1 AA/AAA contrast checker vs #FFF, #000, and previous swatch',
      'One-click copy as HEX, RGB, or HSL'
    ],
    video: 'assets/demos/widgets/color-picker.mp4',
    poster: 'assets/demos/widgets/color-picker.jpg'
  },
  {
    slug: 'brightness-slider',
    pack: 'display',
    icon: 'ic-sun',
    name: 'Brightness Slider',
    mode: 'Notch & Touch Bar (beta)',
    status: 'Hardware · Built-in display',
    shortcut: 'Drag or tap to expand',
    summary: 'Smooth built-in display brightness scrubber gated by BrimActivityGate for 0% idle CPU.',
    howItWorks: 'Controls your MacBook’s built-in display brightness smoothly via DisplayServices, syncing automatically on notch open and display changes while pausing all reads when the notch is collapsed or the screen sleeps.',
    highlights: [
      'Precision slider with tap-to-expand full-width Touch Bar mode',
      'Paused automatically when collapsed/asleep (0% idle CPU)',
      'Adapts refresh cadence automatically in Low Power Mode'
    ],
    video: 'assets/demos/widgets/brightness-slider.mp4',
    poster: 'assets/demos/widgets/brightness-slider.jpg'
  },
  {
    slug: 'dark-mode',
    pack: 'display',
    icon: 'ic-moon',
    name: 'Dark Mode',
    mode: 'Notch & Touch Bar (beta)',
    status: 'Built in',
    shortcut: 'One-tap toggle',
    summary: 'Flip macOS between Light and Dark appearance in a single click.',
    howItWorks: 'Toggles the macOS system appearance immediately and listens for external appearance changes so the icon always stays accurate.',
    highlights: [
      'Instant Light ↔ Dark switch across macOS & native apps',
      'Event-driven icon sync with System Settings'
    ],
    video: 'assets/demos/widgets/dark-mode.mp4',
    poster: 'assets/demos/widgets/dark-mode.jpg'
  },
  {
    slug: 'night-shift',
    pack: 'display',
    icon: 'ic-sun',
    name: 'Night Shift',
    mode: 'Notch & Touch Bar (beta)',
    status: 'Hardware · CoreBrightness',
    shortcut: 'One-tap toggle',
    summary: 'Toggle warmer macOS Night Shift display colour temperature for evening work.',
    howItWorks: 'Connects directly to macOS CoreBrightness so you can switch Night Shift on or off from your bar without opening Display settings.',
    highlights: [
      'Direct CoreBrightness integration with live active state',
      'Great paired with Dark Mode and Brightness Slider'
    ],
    video: 'assets/demos/widgets/night-shift.mp4',
    poster: 'assets/demos/widgets/night-shift.jpg'
  },
  {
    slug: 'dnd',
    pack: 'display',
    icon: 'ic-moon',
    name: 'Do Not Disturb',
    mode: 'Notch & Touch Bar (beta)',
    status: 'Built in',
    shortcut: 'One-tap Focus',
    summary: 'Silence incoming macOS notifications directly from your Touch Bar or Notch.',
    howItWorks: 'Toggles Do Not Disturb status and updates its bell/bell.slash icon automatically on change, wake, and notch open.',
    highlights: [
      'Instant notification silencing from one button',
      'Also integrates with Focus Timer DND sync and Screen-Share Safe Mode'
    ],
    video: 'assets/demos/widgets/dnd.mp4',
    poster: 'assets/demos/widgets/dnd.jpg'
  },
  {
    slug: 'sleep-display',
    pack: 'display',
    icon: 'ic-laptop',
    name: 'Sleep Display',
    mode: 'Notch & Touch Bar (beta)',
    status: 'Built in · IOKit',
    shortcut: 'One-tap lock/sleep',
    summary: 'Put your Mac display to sleep instantly via native IOKit when stepping away.',
    howItWorks: 'Triggers native macOS display sleep immediately (never fires accidentally while editing in Studio safe preview mode).',
    highlights: [
      'Safe preview mode in Studio prevents accidental sleep while arranging keys',
      'Fast single-tap alternative to Apple menu → Sleep'
    ],
    video: 'assets/demos/widgets/sleep-display.mp4',
    poster: 'assets/demos/widgets/sleep-display.jpg'
  },
  {
    slug: 'dim-screen',
    pack: 'display',
    icon: 'ic-sun',
    name: 'Dim Screen',
    mode: 'Notch & Touch Bar (beta)',
    status: 'Accessibility · Hardware',
    shortcut: 'Step brightness down',
    summary: 'Step your Mac display brightness down one notch per tap.',
    howItWorks: 'Dispatches the native macOS brightness-down media key event for quick tactile step adjustments.',
    highlights: [
      'Standard macOS brightness step increments and HUD',
      'Compact icon-only tile'
    ],
    video: 'assets/demos/widgets/dim-screen.mp4',
    poster: 'assets/demos/widgets/dim-screen.jpg'
  },
  {
    slug: 'brighten-screen',
    pack: 'display',
    icon: 'ic-sun',
    name: 'Brighten Screen',
    mode: 'Notch & Touch Bar (beta)',
    status: 'Accessibility · Hardware',
    shortcut: 'Step brightness up',
    summary: 'Step your Mac display brightness up one notch per tap.',
    howItWorks: 'Dispatches the native macOS brightness-up media key event alongside Dim Screen.',
    highlights: [
      'Standard macOS brightness step increments and HUD',
      'Pairs with Dim Screen for classic hardware brightness keys'
    ],
    video: 'assets/demos/widgets/brighten-screen.mp4',
    poster: 'assets/demos/widgets/brighten-screen.jpg'
  },
  {
    slug: 'dim-keyboard',
    pack: 'display',
    icon: 'ic-keyboard',
    name: 'Dim Keyboard',
    mode: 'Notch & Touch Bar (beta)',
    status: 'Accessibility · Hardware',
    shortcut: 'Step backlight down',
    summary: 'Lower MacBook keyboard backlighting in crisp native steps.',
    howItWorks: 'Sends the macOS keyboard illumination-down event — especially handy on newer MacBooks that replaced physical keyboard backlight keys.',
    highlights: [
      'Brings back dedicated keyboard brightness control on modern MacBooks',
      'Shows standard macOS backlight HUD'
    ],
    video: 'assets/demos/widgets/dim-keyboard.mp4',
    poster: 'assets/demos/widgets/dim-keyboard.jpg'
  },
  {
    slug: 'brighten-keyboard',
    pack: 'display',
    icon: 'ic-keyboard',
    name: 'Brighten Keyboard',
    mode: 'Notch & Touch Bar (beta)',
    status: 'Accessibility · Hardware',
    shortcut: 'Step backlight up',
    summary: 'Raise MacBook keyboard backlighting in crisp native steps.',
    howItWorks: 'Sends the macOS keyboard illumination-up event for instant low-light typing adjustments.',
    highlights: [
      'Instant keyboard backlight control without opening Control Center',
      'Pairs cleanly with Dim Keyboard'
    ],
    video: 'assets/demos/widgets/brighten-keyboard.mp4',
    poster: 'assets/demos/widgets/brighten-keyboard.jpg'
  },

  // ── Time & Status (15) ─────────────────────────────────────────────────────
  {
    slug: 'cpu-guard',
    pack: 'status',
    icon: 'ic-activity',
    name: 'CPU Guard',
    mode: 'Notch & Touch Bar (beta)',
    status: 'Built in · Darwin proc_pidinfo',
    shortcut: 'Click to inspect & quit',
    summary: '12s sustained-spike detection, per-app allowlist, thermal/memory pressure & energy impact.',
    howItWorks: 'Samples top processes via native Darwin proc_pidinfo only when active (never idle-polling while collapsed). Tracks sustained CPU spikes (>=85% for >=12s with automatic reset across >30s idle gaps), shows macOS thermal state, memory pressure, and per-process energy impact, lets you allowlist expected heavy apps (like Xcode or Blender), and offers 1-click Quit or Option-click Force Quit.',
    highlights: [
      '12s sustained-spike threshold ignores harmless 1-second bursts',
      'Per-app Ignore allowlist hides known heavy apps from alerts',
      'System health strip: Thermal state, Memory pressure & Energy impact',
      '1-click Quit or ⌥-click Force Quit right from the popover'
    ],
    video: 'assets/demos/widgets/cpu-guard.mp4',
    poster: 'assets/demos/widgets/cpu-guard.jpg'
  },
  {
    slug: 'quick-convert',
    pack: 'status',
    icon: 'ic-globe',
    name: 'Quick Converter',
    mode: 'Notch & Touch Bar (beta)',
    status: 'Built in · Offline-first',
    shortcut: 'Type query · ↵ copy',
    summary: 'CSS px↔rem (custom root), 6-city World Clock, unit/math calc & offline-cached FX rates.',
    howItWorks: 'Type naturally — like "24px to rem", "3pm PST to NZST", "120 USD to EUR", "72F to C", or "(48 * 16) / 3" — and press Return to copy the result. Includes quick CSS root font-size buttons (10px / 14px / 16px / 18px), an instant 6-city World Clock grid (Local, UTC, NYC, London, Tokyo, Auckland) computed on open with zero timers, and offline-first FX rates with a clear freshness/stale badge and manual Refresh button.',
    highlights: [
      'CSS units: px ↔ rem / em / pt with configurable root font size (default 16px)',
      'Instant 6-city World Clock grid + natural timezone conversion',
      '31 currencies using offline-cached rates + stale-age badge (zero background polling)',
      'Safe arithmetic evaluator and length/weight/temp/data unit conversions'
    ],
    video: 'assets/demos/widgets/quick-convert.mp4',
    poster: 'assets/demos/widgets/quick-convert.jpg'
  },
  {
    slug: 'up-next',
    pack: 'status',
    icon: 'ic-calendar',
    name: 'Up Next (Calendar + Reminders)',
    mode: 'Notch & Touch Bar (beta)',
    status: 'Built in · Local EventKit',
    shortcut: 'Click to join · ⇧-click Calendar',
    summary: 'Distinguishes Calendar events vs Reminders visually with 1-click meeting Join.',
    howItWorks: 'Shows your upcoming macOS Calendar events and due Reminders side by side with clear visual badges (calendar vs indigo/orange task checklist). Whenever an event contains a Zoom, Meet, Teams, Webex, or FaceTime link, the tile highlights green with a video icon so a single click joins the call directly (hold Shift to open Calendar instead). EventKit is allocated lazily with zero unprompted popups on launch.',
    highlights: [
      'Visually separates Calendar events from due Reminders',
      'One-click Join when a meeting URL exists (⇧-click opens Calendar)',
      'Lazy EventKit — zero unprompted permission popups on launch'
    ],
    video: 'assets/demos/widgets/up-next.mp4',
    poster: 'assets/demos/widgets/up-next.jpg'
  },
  {
    slug: 'focus-timer',
    pack: 'status',
    icon: 'ic-clock',
    name: 'Focus Timer (Pomodoro)',
    mode: 'Notch & Touch Bar (beta)',
    status: 'Built in',
    shortcut: 'Tap Focus · Hold Rest · Right-click options',
    summary: 'Persistent Pomodoro timer with optional DND sync & subtle collapsed menu-bar countdown.',
    howItWorks: 'Tap to start or stop a Focus work block (default 25m), or long-press while idle to start a Rest break (default 5m). Deadlines persist across sleep, profile switches, and restarts. Right-click to toggle Do Not Disturb sync during Focus blocks and a subtle monospaced countdown right next to Brim’s menu bar icon whenever the notch is collapsed.',
    highlights: [
      'Subtle menu-bar countdown while notch is collapsed (auto-hides when notch opens)',
      'Optional Do Not Disturb sync turns DND on during Focus and off on Rest/stop',
      'Persists deadlines cleanly through Mac sleep and profile switches'
    ],
    video: 'assets/demos/widgets/focus-timer.mp4',
    poster: 'assets/demos/widgets/focus-timer.jpg'
  },
  {
    slug: 'weather',
    pack: 'status',
    icon: 'ic-cloud',
    name: 'Weather',
    mode: 'Notch & Touch Bar (beta)',
    status: 'Built in · No API key',
    summary: 'Live local or city temperature and conditions via Open-Meteo with zero API key setup.',
    howItWorks: 'Displays current conditions and temperature in °C or °F using Open-Meteo — no API key, no account, and no sign-up required. Configure a fixed city name or local coordinates right in Studio.',
    highlights: [
      'Zero API key or account required (Open-Meteo)',
      'Supports Celsius or Fahrenheit and custom city overrides'
    ],
    video: 'assets/demos/widgets/weather.mp4',
    poster: 'assets/demos/widgets/weather.jpg'
  },
  {
    slug: 'network-speed',
    pack: 'status',
    icon: 'ic-activity',
    name: 'Network Speed',
    mode: 'Notch & Touch Bar (beta)',
    status: 'Built in',
    summary: 'Live download and upload transfer throughput readout right on your bar.',
    howItWorks: 'Reads macOS network interface counters to show real-time download and upload throughput in KB/s or MB/s so you can spot active syncs or downloads immediately.',
    highlights: [
      'Shows live down/up throughput without a separate menu bar monitor',
      'Cleanly releases network monitor on profile switch'
    ],
    video: 'assets/demos/widgets/network-speed.mp4',
    poster: 'assets/demos/widgets/network-speed.jpg'
  },
  {
    slug: 'system-monitor',
    pack: 'status',
    icon: 'ic-cpu',
    name: 'System Monitor',
    mode: 'Notch & Touch Bar (beta)',
    status: 'Hardware · Shared sampler',
    summary: 'Combined CPU, GPU, Memory & AppleSMC Temperature tile backed by one shared 0%-idle sampler.',
    howItWorks: 'Pick any combination of CPU %, GPU %, RAM %, and Apple Silicon CPU Temperature in a single compact pill. All metric widgets share one coalesced sampler that pauses completely when the notch is collapsed or asleep and throttles automatically in Low Power Mode.',
    highlights: [
      'Choose CPU, GPU, Memory, and Temperature in one compact tile',
      'Shared SystemMetrics engine — zero duplicated hardware polling',
      'Pauses completely when collapsed/asleep; throttles in Low Power Mode'
    ],
    video: 'assets/demos/widgets/system-monitor.mp4',
    poster: 'assets/demos/widgets/system-monitor.jpg'
  },
  {
    slug: 'cpu-meter',
    pack: 'status',
    icon: 'ic-cpu',
    name: 'CPU Meter',
    mode: 'Notch & Touch Bar (beta)',
    status: 'Hardware · Shared sampler',
    summary: 'Standalone live CPU utilization badge with colour thresholds & tap-to-Activity Monitor.',
    howItWorks: 'Subscribes to Brim’s shared SystemMetrics feed (zero private timer), highlights yellow above 30% and high-contrast above 70%, and opens Activity Monitor’s CPU tab on click.',
    highlights: [
      'Zero redundant timers — shares SystemMetrics feed with other meters',
      'Visual load colour states (>30% / >70%)',
      'One-tap jump to Activity Monitor CPU tab'
    ],
    video: 'assets/demos/widgets/cpu-meter.mp4',
    poster: 'assets/demos/widgets/cpu-meter.jpg'
  },
  {
    slug: 'memory-meter',
    pack: 'status',
    icon: 'ic-cpu',
    name: 'Memory Meter',
    mode: 'Notch & Touch Bar (beta)',
    status: 'Hardware · Mach VM',
    summary: 'Live RAM usage percentage calculated from non-purgeable internal, wired & compressed pages.',
    howItWorks: 'Reads Mach host_statistics64 through the shared SystemMetrics engine to show accurate physical memory utilization and detailed GB breakdown on hover.',
    highlights: [
      'Shows non-purgeable + wired + compressed memory accurately',
      'Detailed used/total GB breakdown in tooltip'
    ],
    video: 'assets/demos/widgets/memory-meter.mp4',
    poster: 'assets/demos/widgets/memory-meter.jpg'
  },
  {
    slug: 'gpu-meter',
    pack: 'status',
    icon: 'ic-cpu',
    name: 'GPU Meter',
    mode: 'Notch & Touch Bar (beta)',
    status: 'Hardware · IOAccelerator',
    summary: 'Live Apple Silicon or discrete GPU device utilization readout.',
    howItWorks: 'Reads macOS IOAccelerator PerformanceStatistics via the shared SystemMetrics engine, showing the busiest GPU’s utilization percentage cleanly.',
    highlights: [
      'Native Apple Silicon & multi-GPU support',
      'Explicit unavailable fallback on unsupported virtualized GPUs'
    ],
    video: 'assets/demos/widgets/gpu-meter.mp4',
    poster: 'assets/demos/widgets/gpu-meter.jpg'
  },
  {
    slug: 'temperature',
    pack: 'status',
    icon: 'ic-activity',
    name: 'CPU Temperature',
    mode: 'Notch & Touch Bar (beta)',
    status: 'Hardware · AppleSMC',
    summary: 'Hottest AppleSMC CPU sensor temperature in °C using one-time sensor inventory.',
    howItWorks: 'Discovers Apple Silicon Tp/Te IEEE-float CPU temperature sensors once and reads them cleanly through the shared SystemMetrics sampler, closing the SMC handle automatically when removed.',
    highlights: [
      'Native AppleSMC sensor reading with zero helper daemon',
      'Closes IOKit connection automatically when no temperature tile is active'
    ],
    video: 'assets/demos/widgets/temperature.mp4',
    poster: 'assets/demos/widgets/temperature.jpg'
  },
  {
    slug: 'battery',
    pack: 'status',
    icon: 'ic-battery',
    name: 'Battery',
    mode: 'Notch & Touch Bar (beta)',
    status: 'Built in · IOKit',
    summary: 'Live charge percentage, charging state & tap-to-inspect battery health popover.',
    howItWorks: 'Displays current battery percentage and charging bolt using event-driven IOKit power notifications. Click in Notch mode to open a quick inspector showing health, cycles, wattage, and time remaining.',
    highlights: [
      'Event-driven IOKit power notifications (0% polling)',
      'Tap popover shows charge rate, cycles & estimated time remaining'
    ],
    video: 'assets/demos/widgets/battery.mp4',
    poster: 'assets/demos/widgets/battery.jpg'
  },
  {
    slug: 'clock',
    pack: 'status',
    icon: 'ic-clock',
    name: 'Clock',
    mode: 'Notch & Touch Bar (beta)',
    status: 'Built in',
    summary: 'Clean digital clock with customizable 12h/24h format template.',
    howItWorks: 'Renders crisp tabular numerals using any ICU date/time format string (such as HH:mm or h:mm a) configured right in Studio.',
    highlights: [
      'Customizable ICU format template (12-hour, 24-hour, seconds)',
      'Optional borderless or key-styled presentation'
    ],
    video: 'assets/demos/widgets/clock.mp4',
    poster: 'assets/demos/widgets/clock.jpg'
  },
  {
    slug: 'date',
    pack: 'status',
    icon: 'ic-calendar',
    name: 'Date',
    mode: 'Notch & Touch Bar (beta)',
    status: 'Built in',
    summary: 'Compact weekday and date pill (e.g. "Wed Dec 23") sized cleanly for your bar.',
    howItWorks: 'Displays today’s date with custom format strings and auto-measured intrinsic width so it never clips even on narrow layouts.',
    highlights: [
      'Auto-measured intrinsic width prevents awkward truncation',
      'Customizable format (e.g. EEE MMM d)'
    ],
    video: 'assets/demos/widgets/date.mp4',
    poster: 'assets/demos/widgets/date.jpg'
  },
  {
    slug: 'input-source',
    pack: 'status',
    icon: 'ic-globe',
    name: 'Input Source',
    mode: 'Notch & Touch Bar (beta)',
    status: 'Built in · Carbon TIS',
    summary: 'See and switch your active macOS keyboard layout or language input source.',
    howItWorks: 'Tracks the active macOS keyboard input source (US, ABC, Dvorak, Japanese, etc.) via Carbon Text Input Source notifications so multilingual typists always know which layout is live.',
    highlights: [
      'Instant event-driven updates when switching keyboard layouts',
      'Handy for multilingual and alternate keyboard layouts'
    ],
    video: 'assets/demos/widgets/input-source.mp4',
    poster: 'assets/demos/widgets/input-source.jpg'
  },

  // ── Apps & Window Navigation (13) ──────────────────────────────────────────
  {
    slug: 'window-snap',
    pack: 'nav',
    icon: 'ic-layout',
    name: 'Window Snap',
    mode: 'Notch & Touch Bar (beta)',
    status: 'Accessibility required',
    shortcut: 'Halves · ⅓ · ⅔ · Next Display',
    summary: 'Snap focused windows to Halves, Maximize, Center, Thirds (⅓), Two-Thirds (⅔) & Next Display.',
    howItWorks: 'Resizes and positions the frontmost window cleanly via macOS Accessibility APIs. The compact strip offers Left Half, Right Half, Maximize, Center, plus a dedicated Thirds & Displays button (or long-press any key) for zero-gap Left ⅓, Center ⅓, Right ⅓, Left ⅔, Right ⅔, and proportional Move to Next Display.',
    highlights: [
      'Halves, Maximize, Center + zero-gap Thirds (⅓) & Two-Thirds (⅔)',
      'Move to Next Display proportionally scales & clamps windows onto external monitors',
      'Use as a compact strip or pin any single preset as a standalone key'
    ],
    video: 'assets/demos/widgets/window-snap.mp4',
    poster: 'assets/demos/widgets/window-snap.jpg'
  },
  {
    slug: 'quick-shortcut',
    pack: 'nav',
    icon: 'ic-bolt',
    name: 'Quick Shortcut',
    mode: 'Notch & Touch Bar (beta)',
    status: 'Built in · Apple Shortcuts',
    shortcut: 'One-tap Shortcut',
    summary: 'Pin any Apple Shortcut as a one-tap button with local SHA-256 execution approval.',
    howItWorks: 'Pick any Shortcut from your Mac’s Shortcuts library right inside Studio and pin it to your Notch or Touch Bar. Brim executes it locally via /usr/bin/shortcuts after one-time approval so automation stays fast and safe.',
    highlights: [
      'Browse installed Apple Shortcuts directly in Studio',
      'Local SHA-256 approval guard protects every pinned Shortcut',
      'Great for smart home lights, Focus toggles, or dev scripts'
    ],
    video: 'assets/demos/widgets/quick-shortcut.mp4',
    poster: 'assets/demos/widgets/quick-shortcut.jpg'
  },
  {
    slug: 'pinned-app',
    pack: 'nav',
    icon: 'ic-sparkles',
    name: 'Pinned App',
    mode: 'Notch & Touch Bar (beta)',
    status: 'Built in',
    shortcut: 'One-tap launch/focus',
    summary: 'Pin any Mac app as its own button with real app icon and live unread Dock badges.',
    howItWorks: 'Choose any installed application to give it a dedicated launch/switch button with its native macOS icon and an optional live red unread badge (read on demand through DockBadgeReader with 0% collapsed idle CPU).',
    highlights: [
      'Real macOS app icon + live unread Dock notification badge',
      'Focuses an already-running app or launches it in one tap'
    ],
    video: 'assets/demos/widgets/pinned-app.mp4',
    poster: 'assets/demos/widgets/pinned-app.jpg'
  },
  {
    slug: 'app-block',
    pack: 'nav',
    icon: 'ic-grid',
    name: 'App Block',
    mode: 'Notch & Touch Bar (beta)',
    status: 'Built in',
    shortcut: 'Compact app strip',
    summary: 'Group up to 12 custom pinned Mac apps into one tidy horizontal launcher strip.',
    howItWorks: 'Instead of placing separate app keys one by one, bundle your daily apps (Browser, Mail, Notes, Terminal, Slack) into one compact App Block with shared spacing and unread badges.',
    highlights: [
      'Bundle up to 12 favorite apps in a single organized widget',
      'Shows live unread badges without cluttering the bar'
    ],
    video: 'assets/demos/widgets/app-block.mp4',
    poster: 'assets/demos/widgets/app-block.jpg'
  },
  {
    slug: 'dock-strip',
    pack: 'nav',
    icon: 'ic-laptop',
    name: 'Dock Strip',
    mode: 'Notch & Touch Bar (beta)',
    status: 'Built in',
    shortcut: 'Live running apps',
    summary: 'Live running & Dock applications strip with unread notification badges and auto-fit sizing.',
    howItWorks: 'Mirrors your macOS Dock right inside Brim so you can keep your desktop Dock auto-hidden and switch apps from the Touch Bar or Notch. Dynamically adapts icon sizing to available room and pauses badge reads when collapsed.',
    highlights: [
      'Auto-fits available width cleanly without clipping neighbors',
      'Displays live unread notification badges when active',
      'Lets you keep the macOS Dock hidden for extra screen space'
    ],
    video: 'assets/demos/widgets/dock-strip.mp4',
    poster: 'assets/demos/widgets/dock-strip.jpg'
  },
  {
    slug: 'spotlight',
    pack: 'nav',
    icon: 'ic-search',
    name: 'Spotlight',
    mode: 'Notch & Touch Bar (beta)',
    status: 'Accessibility required',
    shortcut: '⌘ Space',
    summary: 'Summon macOS Spotlight search in one tap.',
    howItWorks: 'Dispatches ⌘ Space to open macOS Spotlight immediately for launching apps, finding files, or running quick lookups.',
    highlights: [
      'One-tap Spotlight launch from Touch Bar or Notch',
      'Lightweight single-icon key'
    ],
    video: 'assets/demos/widgets/spotlight.mp4',
    poster: 'assets/demos/widgets/spotlight.jpg'
  },
  {
    slug: 'capture-area',
    pack: 'nav',
    icon: 'ic-scissors',
    name: 'Capture Area',
    mode: 'Notch & Touch Bar (beta)',
    status: 'Accessibility required',
    shortcut: '⇧⌘4',
    summary: 'Trigger interactive macOS screenshot selection — auto-staged straight into File Shelf.',
    howItWorks: 'Sends ⇧⌘4 to open macOS’s crosshair screen-capture tool. Any screenshot you snap automatically pops into File Shelf and Recent Tray so you can drag it straight out into Slack, Mail, or AirDrop.',
    highlights: [
      'Starts native macOS crosshair capture (⇧⌘4)',
      'Captured screenshots appear automatically in File Shelf & Recent Tray'
    ],
    video: 'assets/demos/widgets/capture-area.mp4',
    poster: 'assets/demos/widgets/capture-area.jpg'
  },
  {
    slug: 'mission-control',
    pack: 'nav',
    icon: 'ic-grid',
    name: 'Mission Control',
    mode: 'Notch & Touch Bar (beta)',
    status: 'Accessibility required',
    shortcut: '⌃↑',
    summary: 'View all Desktops, Spaces, and open windows in one tap.',
    howItWorks: 'Sends ⌃↑ to open macOS Mission Control so you can jump between Study, Work, and everyday Desktops effortlessly.',
    highlights: [
      'Fast overview of all Spaces and open windows',
      'Great companion to Study & Work new-Desktop sessions'
    ],
    video: 'assets/demos/widgets/mission-control.mp4',
    poster: 'assets/demos/widgets/mission-control.jpg'
  },
  {
    slug: 'app-windows',
    pack: 'nav',
    icon: 'ic-layout',
    name: 'App Windows',
    mode: 'Notch & Touch Bar (beta)',
    status: 'Accessibility required',
    shortcut: '⌃↓',
    summary: 'Expose every open window of the frontmost app with App Exposé.',
    howItWorks: 'Triggers macOS App Exposé (⌃↓) to fan out all windows belonging to your current application.',
    highlights: [
      'Quickly locate buried browser, Finder, or editor windows',
      'Native macOS App Exposé animation'
    ],
    video: 'assets/demos/widgets/app-windows.mp4',
    poster: 'assets/demos/widgets/app-windows.jpg'
  },
  {
    slug: 'group-submenu',
    pack: 'nav',
    icon: 'ic-folder',
    name: 'Group Submenu',
    mode: 'Notch & Touch Bar (beta)',
    status: 'Built in',
    shortcut: 'Tap to expand row',
    summary: 'Nest secondary widgets inside a collapsible second-row folder to keep your main bar clean.',
    howItWorks: 'Place any widgets inside a Group folder (for example, a Display or Audio drawer). Tapping the group swaps the bar cleanly to that nested row with a Back button, keeping your top-level layout minimal.',
    highlights: [
      'Keeps rarely used controls one tap away without crowding your bar',
      'Full drag-and-drop editing inside Studio with undo support'
    ],
    video: 'assets/demos/widgets/group-submenu.mp4',
    poster: 'assets/demos/widgets/group-submenu.jpg'
  },
  {
    slug: 'escape',
    pack: 'nav',
    icon: 'ic-keyboard',
    name: 'Escape',
    mode: 'Notch & Touch Bar (beta)',
    status: 'Accessibility required',
    shortcut: 'Esc',
    summary: 'Dedicated hardware Escape key — essential for Touch Bar MacBook Pros without a physical Esc.',
    howItWorks: 'Sends a clean Escape key press immediately, anchored cleanly on the left edge of Touch Bar layouts.',
    highlights: [
      'Essential for 2016–2019 Touch Bar MacBook Pros',
      'Customizable width and key styling'
    ],
    video: 'assets/demos/widgets/escape.mp4',
    poster: 'assets/demos/widgets/escape.jpg'
  },
  {
    slug: 'forward-delete',
    pack: 'nav',
    icon: 'ic-keyboard',
    name: 'Forward Delete',
    mode: 'Notch & Touch Bar (beta)',
    status: 'Accessibility required',
    shortcut: '⌦ (Fn+Delete)',
    summary: 'Delete the character ahead of the cursor without holding Fn + Backspace.',
    howItWorks: 'Sends a native Forward Delete key press so editing text or code on a MacBook keyboard feels effortless.',
    highlights: [
      'One-tap Forward Delete (⌦) without two-hand Fn chords',
      'Works in editors, browsers, and terminals'
    ],
    video: 'assets/demos/widgets/forward-delete.mp4',
    poster: 'assets/demos/widgets/forward-delete.jpg'
  },
  {
    slug: 'dismiss-bar',
    pack: 'nav',
    icon: 'ic-keyboard',
    name: 'Dismiss Bar',
    mode: 'Notch & Touch Bar (beta)',
    status: 'Built in',
    shortcut: 'Dismiss custom bar',
    summary: 'Temporarily dismiss Brim’s custom Touch Bar back to macOS native controls in one tap.',
    howItWorks: 'Lets physical Touch Bar users step out of their custom Brim layout back to the app’s native Touch Bar on demand, then re-enable anytime from the Control Strip.',
    highlights: [
      'Instant escape hatch on physical Touch Bar Macs',
      'Pairs with ⌘B per-app native Touch Bar rules'
    ],
    video: 'assets/demos/widgets/dismiss-bar.mp4',
    poster: 'assets/demos/widgets/dismiss-bar.jpg'
  }
];
