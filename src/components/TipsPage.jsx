import { GITHUB_REPO_URL } from '../utils/starPrompt.js';

function DisclosureChevron() {
  return (
    <svg className="disclosure-chevron" width="12" height="12" viewBox="0 0 12 12" fill="none" aria-hidden="true">
      <path d="M4.5 2.5 8 6l-3.5 3.5" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round"/>
    </svg>
  );
}

const TIP_SECTIONS = [
  {
    title: 'App & macOS integration',
    items: [
      {
        badge: 'Notch',
        only: 'notch',
        heading: 'Edit directly on your live Mac notch',
        body: 'Drag widgets straight up into the open notch to place them. Click a tile and press Delete to remove, drag sideways to reorder, double-click to edit, and click Apply & Save.',
        actionLabel: 'Open Studio',
        action: 'studio',
      },
      {
        badge: '⌘B',
        only: 'touchbar',
        heading: 'Keep an app’s native Touch Bar',
        body: 'Focus an app and press ⌘B (or choose Use native bar in current app from the menu bar). Manage saved apps in Settings.',
        actionLabel: 'Manage native bar apps',
        action: 'settings',
      },
      {
        badge: 'Sessions',
        heading: 'Start studying or working with one tap',
        body: 'Add Study mode or Work mode in Studio, pick apps, links, and an optional Apple Shortcut. Use Review & run to test before saving.',
        actionLabel: 'Open Studio',
        action: 'studio',
      },
      {
        badge: 'Per-app',
        heading: 'Give any app its own custom layout',
        body: 'Open the layout picker in Studio and choose + Add app layout… to pick a Mac app. Brim switches automatically when that app is focused.',
        actionLabel: 'Open Studio',
        action: 'studio',
      },
      {
        badge: 'Control Strip',
        only: 'touchbar',
        heading: 'Keep Apple’s expandable Control Strip',
        body: 'Enable Control Strip in the Layout menu or Settings to keep Apple’s arrow on the right. Customize its buttons in Apple Keyboard settings.',
        actionLabel: 'Control Strip settings',
        action: 'settings',
      },
      {
        badge: 'Instant off',
        heading: 'Pause Brim without losing layouts',
        body: 'Toggle the status switch beside Apply & Save to turn Brim off. Your saved layouts return as soon as you switch it back on.',
      },
    ],
  },
  {
    title: 'Hidden gestures & shortcuts',
    items: [
      {
        badge: 'Long press',
        heading: 'Focus timer press-and-hold for breaks',
        body: 'Tap Focus to start or reset a work session. Press and hold while idle to jump straight into a rest break.',
      },
      {
        badge: '⌘F · Esc',
        heading: 'Instant widget & pack search',
        body: 'Press ⌘F in Studio or Browse to filter by name or keyword. Press Esc to clear the search.',
        actionLabel: 'Browse packs',
        action: 'browse',
      },
      {
        badge: '⌘S · ⌘Z',
        heading: 'Keyboard editing shortcuts',
        body: 'Press ⌘S to Apply & Save, ⌘Z to undo, and ⇧⌘Z to redo. Tab to a widget and press Enter to open Properties.',
      },
      {
        badge: 'Sliders',
        only: 'touchbar',
        heading: 'Expand brightness & volume controls',
        body: 'Tap a Brightness or Volume slider on the Touch Bar to expand a full-width slider, then tap Back to return.',
      },
    ],
  },
  {
    title: 'Power editing & organization',
    items: [
      {
        badge: 'Custom keys',
        heading: 'Create shortcut buttons (Developer mode)',
        body: 'Enable Developer mode in Settings to build reusable Mac keyboard shortcut buttons. Existing buttons keep working if you turn it off.',
        actionLabel: 'Open Developer mode',
        action: 'settings',
      },
      {
        badge: 'Submenus',
        heading: 'Nest extra buttons inside a Group',
        body: 'Add a Group widget from Navigation, then click it to add secondary widgets inside. Use ‹ Back to return to the main bar.',
      },
      {
        badge: 'Favorites',
        heading: 'Star favorites & hide unused packs',
        body: 'Click a widget’s star to pin it to the top of its pack. Use the eye icon or Browse visibility toggle to tuck unused packs away.',
        actionLabel: 'Manage packs',
        action: 'browse',
      },
      {
        badge: 'Precision',
        heading: 'Auto-place evenly, Duplicate & scale',
        body: 'Open the Layout menu to run Auto-place evenly, Reset wings, or adjust preview width. Select any widget to set exact X position, width, or Duplicate.',
      },
    ],
  },
  {
    title: 'Appearance, backups & fixes',
    items: [
      {
        badge: 'Look & feel',
        heading: 'Match the notch to your editor',
        body: 'Pick Tide, Iris, or Daybreak in Settings → Appearance to preview live, then click Apply & Save. Liquid Glass adds translucent editor panels.',
        actionLabel: 'Appearance settings',
        action: 'settings',
      },
      {
        badge: 'JSON backup',
        heading: 'Export or move layouts to another Mac',
        body: 'Use Settings → Workspace backup to export or import all layouts and appearance settings as a single JSON file.',
        actionLabel: 'Backup settings',
        action: 'settings',
      },
      {
        badge: 'Permissions',
        heading: 'Shortcuts stopped working after an update?',
        body: 'Open Settings → Review Accessibility settings, remove the old Brim entry with (−), add the new copy, and click Recheck access.',
        actionLabel: 'Check permissions',
        action: 'settings',
      },
      {
        badge: 'Walkthrough',
        heading: 'Reopen the Quick Start Tutorial anytime',
        body: 'Click ? beside the Studio search box or launch it directly here to switch Mac type or load a starter bar.',
        actionLabel: 'Open Tutorial',
        action: 'tutorial',
      },
    ],
  },
];

export default function TipsPage({ deviceMode = 'notch', onNavigate, onOpenTutorial }) {
  const handleAction = action => {
    if (action === 'tutorial') onOpenTutorial();
    else if (action === 'settings') onNavigate('Settings');
    else if (action === 'browse') onNavigate('Browse');
    else onNavigate('Studio');
  };

  return (
    <main className="tips-page">
      <div className="tips-heading">
        <h1>Tips &amp; shortcuts</h1>
        <div className="tips-heading-actions">
          <button type="button" onClick={onOpenTutorial}>Open tutorial</button>
          <a href={`${GITHUB_REPO_URL}/blob/main/FIRST-RUN.md`}>Full picture guide ↗</a>
        </div>
      </div>

      {TIP_SECTIONS.map(section => {
        const visibleItems = section.items.filter(item => !item.only || item.only === deviceMode);
        if (!visibleItems.length) return null;
        return (
        <section className="tips-section" key={section.title}>
          <h2 className="tips-group-heading">{section.title}</h2>
          <div className="tips-grid">
            {visibleItems.map(item => (
              <details className="tip-entry" key={item.heading} open={item.badge==='Notch'}>
                <summary>
                  <DisclosureChevron />
                  <span className="tip-badge">{item.badge}</span>
                  <strong>{item.heading}</strong>
                </summary>
                <p>{item.body}</p>
                {item.action && (
                  <button type="button" className="tip-action" onClick={() => handleAction(item.action)}>
                    {item.actionLabel} →
                  </button>
                )}
              </details>
            ))}
          </div>
        </section>
        );
      })}
    </main>
  );
}
