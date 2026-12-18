import { GITHUB_REPO_URL } from '../utils/starPrompt.js';

const TIP_SECTIONS = [
  {
    title: 'App & macOS integration',
    items: [
      {
        badge: '⌘B',
        heading: 'Keep an app’s native Touch Bar',
        body: 'Want Safari, Logic Pro, Xcode, or Final Cut Pro to keep Apple’s built-in Touch Bar? Focus that app, click the Studio waveform icon in the macOS menu bar, and choose Use native bar in current app (⌘B) — or add apps ahead of time in Settings → Apps that use Apple’s native Touch Bar.',
        actionLabel: 'Manage native bar apps',
        action: 'settings',
      },
      {
        badge: 'Sessions',
        heading: 'Start studying or working with one tap',
        body: 'In Studio, add Study mode or Work mode. Pick apps, paste links one per line and choose an Apple Shortcut. For quiet study time, create a shortcut with Set Focus, then choose Do Not Disturb and a duration. Use Review & run to try the combination before saving.',
        actionLabel: 'Open Studio',
        action: 'studio',
      },
      {
        badge: 'Per-app',
        heading: 'Give any app its own custom layout',
        body: 'Click Default bar in the top-left of Studio and choose + Add app layout… to pick any installed Mac app. Studio switches automatically when you focus that app, and you can toggle “Use when this app is active” without deleting the layout.',
        actionLabel: 'Open Studio',
        action: 'studio',
      },
      {
        badge: 'Control Strip',
        heading: 'Keep Apple’s expandable Control Strip',
        body: 'Toggle + macOS Control Strip above the preview (or in Settings) to keep Apple’s arrow on the right of every layout. To change which buttons appear when expanded, use Settings → Open Apple Keyboard settings…',
        actionLabel: 'Control Strip settings',
        action: 'settings',
      },
      {
        badge: 'Instant off',
        heading: 'Pause Studio without losing layouts',
        body: 'Click Touch Bar on in the top-right header (or in the menu bar) to immediately restore macOS’s default Touch Bar. Your layouts stay saved and return the moment you turn it back on.',
      },
    ],
  },
  {
    title: 'Hidden gestures & shortcuts',
    items: [
      {
        badge: 'Long press',
        heading: 'Focus timer press-and-hold for breaks',
        body: 'On the physical Touch Bar, tap Focus to start a work session and tap again to reset. Press and hold while idle to jump straight into a rest break. The timer keeps counting across app switches and sleep.',
      },
      {
        badge: '⌘F · Esc',
        heading: 'Instant widget & pack search',
        body: 'Press ⌘F anywhere in Studio or Browse to jump straight to the search box and filter widgets by name or keyword. Press Esc to clear the filter and show all packs again.',
        actionLabel: 'Browse packs',
        action: 'browse',
      },
      {
        badge: '⌘S · ⌘Z',
        heading: 'Keyboard editing shortcuts',
        body: 'Press ⌘S to Apply & Save your changes straight to the Touch Bar, ⌘Z to undo, and ⇧⌘Z to redo. In the preview, Tab to any widget and press Enter to open its Properties panel.',
      },
      {
        badge: 'Sliders',
        heading: 'Expand brightness & volume controls',
        body: 'Tap a Brightness or Volume slider icon on your physical Touch Bar to temporarily expand a full-width precision slider, then tap Back to return to your custom layout.',
      },
    ],
  },
  {
    title: 'Power editing & organization',
    items: [
      {
        badge: 'Custom keys',
        heading: 'Create shortcut buttons (Developer mode)',
        body: 'Turn on Settings → Developer mode to build reusable buttons for any Mac keyboard shortcut (like ⌘C Copy, ⌘V Paste, or ⇧⌘T Reopen Tab). Place them from Studio → My widgets — even if you turn Developer mode off again, buttons already on your bar keep working.',
        actionLabel: 'Open Developer mode',
        action: 'settings',
      },
      {
        badge: 'Submenus',
        heading: 'Nest extra buttons inside a Group',
        body: 'Running out of Touch Bar width? Add a Group widget from Navigation, then click it in the preview to step inside and add secondary widgets. Use ‹ Back in the toolbar to return to the top-level bar.',
      },
      {
        badge: 'Favorites',
        heading: 'Star favorites & hide unused packs',
        body: 'Hover any widget in Studio and click the star to pin it to Favorites. Click the eye icon beside a pack heading (or Hide in Studio in Browse) to tuck packs into More controls without removing widgets already on your bar.',
        actionLabel: 'Manage packs',
        action: 'browse',
      },
      {
        badge: 'Precision',
        heading: 'Auto-place evenly, Duplicate & Layout scale',
        body: 'Click Auto-place evenly to anchor the outer widgets and equalize spacing. Open Layout settings above the preview to resize the preview (50–100%), or select a widget to set exact X coordinates, width, custom colors, borders, or click Duplicate.',
      },
    ],
  },
  {
    title: 'Appearance, backups & fixes',
    items: [
      {
        badge: 'Look & feel',
        heading: 'Liquid Glass, custom colors & wallpapers',
        body: 'Switch between Liquid Glass and Solid panels, pick custom accent and background colors, or choose a custom background image in Settings → Appearance. Your physical Touch Bar always stays crisp black.',
        actionLabel: 'Appearance settings',
        action: 'settings',
      },
      {
        badge: 'JSON backup',
        heading: 'Export or move layouts to another Mac',
        body: 'Use Settings → Workspace backup → Export workspace to save all your layouts and appearance settings into one JSON file. Import it anytime to restore or transfer setups — your Mac’s Control Strip setting stays untouched.',
        actionLabel: 'Backup settings',
        action: 'settings',
      },
      {
        badge: 'Permissions',
        heading: 'Shortcuts stopped working after an update?',
        body: 'macOS ties Accessibility permissions to each app build. After updating, open Settings → Review Accessibility settings, remove the old Touch Bar Studio entry with (−), add the new copy, and click Recheck access.',
        actionLabel: 'Check permissions',
        action: 'settings',
      },
      {
        badge: 'Walkthrough',
        heading: 'Reopen the Quick Start Tutorial anytime',
        body: 'Need a quick refresher on building your bar, switching Liquid Glass/Solid, or enabling native app fallbacks? Click Tutorial in the top-right of Studio or open it right here.',
        actionLabel: 'Open Tutorial',
        action: 'tutorial',
      },
    ],
  },
];

export default function TipsPage({ onNavigate, onOpenTutorial }) {
  const handleAction = action => {
    if (action === 'tutorial') onOpenTutorial();
    else if (action === 'settings') onNavigate('Settings');
    else if (action === 'browse') onNavigate('Browse');
    else onNavigate('Studio');
  };

  return (
    <main className="tips-page">
      <div className="tips-heading">
        <div>
          <h1>Tips &amp; hidden settings</h1>
          <p>Harder-to-find controls, keyboard shortcuts, and Touch Bar gestures built into Studio.</p>
        </div>
        <div className="tips-heading-actions">
          <button type="button" onClick={onOpenTutorial}>Open tutorial</button>
          <a href={`${GITHUB_REPO_URL}/blob/main/FIRST-RUN.md`}>Full picture guide ↗</a>
        </div>
      </div>

      {TIP_SECTIONS.map(section => (
        <section className="tips-section" key={section.title}>
          <h2>{section.title}</h2>
          <div className="tips-grid">
            {section.items.map(item => (
              <article className="tip-card" key={item.heading}>
                <div className="tip-card-top">
                  <span className="tip-badge">{item.badge}</span>
                  <h3>{item.heading}</h3>
                </div>
                <p>{item.body}</p>
                {item.action && (
                  <button type="button" className="tip-action" onClick={() => handleAction(item.action)}>
                    {item.actionLabel} →
                  </button>
                )}
              </article>
            ))}
          </div>
        </section>
      ))}
    </main>
  );
}
