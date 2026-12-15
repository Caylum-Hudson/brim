# Touch Bar Studio development

Read [ARCHITECTURE.md](ARCHITECTURE.md) for the runtime and build flow. Use npm with package-lock.json. Run `npm run lint`, `npm test` and `npm run build`. For native or bridge changes run `STUDIO_APP_PATH="$PWD/local-build/Review.app" ./build-local.sh` on macOS. Keep generated bundles out of source control and use temporary workspaces for destructive test cases. Preserve disabled legacy layouts when updating the editor.
