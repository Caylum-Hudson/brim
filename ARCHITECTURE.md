# Touch Bar Studio

The supported macOS build starts at `./build-local.sh`. Install Node 22.12 or later, Python 3 and Apple’s Command Line Tools, then run `npm ci --ignore-scripts`. The build runs lint, Node tests, state and control checks, staging checks and Vite. It compiles a temporary native test app with `STUDIO_SELF_TEST` and runs the native, WebKit and control checks before compiling an optimized release app. Set `STUDIO_APP_PATH` to choose a separate output ending in .app.

## Editor and runtime

- React starts in `src/main.jsx`. StudioShell manages import, export and native status. AppContext connects React to the pure reducer in `src/context/appReducer.js`. Layout and serialization live under `src/utils/`.
- Vite serves a browser-only preview. The app embeds the production build in WebKit. DesignerWindowController restricts navigation and AppSchemeHandler serves the bundle and local API at `mtmr-app://app`. The app requires no HTTP server.
- StudioStore owns `~/Library/Application Support/TouchBarStudio/workspace.json`. It checks every layout before replacing a file atomically and preserves a previous copy. Archived page layouts are retained separately from active controls. TouchBarController selects the current app profile and constructs AppKit widgets.
- Native file dialogs require POST and cancel with their WebKit tasks. Profile choices return bundle identifiers and image choices return bounded PNG data. The editor has no generic path-opening or folder-scanning API.

## Distribution

`./scripts/package-mac.sh` builds a universal DMG and checksum under `local-build/release/`. Local builds use ad-hoc signing. Set `STUDIO_SIGNING_IDENTITY` to a Developer ID Application identity for timestamped signing. Optionally set `STUDIO_NOTARY_PROFILE` to a configured notarytool Keychain profile to submit, staple and validate the disk image. Publication is separate.

Pull requests and pushes run the Node checks and Vite on Linux. Manual macOS CI builds the universal installer. Physical Touch Bar input, hardware sensors, login behavior, permissions and installation still require device testing.
