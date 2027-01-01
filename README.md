# Ambiance

A native nature player for Apple TV, iPhone, iPad and Mac. Northern Lake plays offline on first launch. Gentle Rain is an explicit Apple-hosted download. Scenes loop until paused or closed. Favorites, mute, view mode and display wake preferences stay on the device.

## Development

Use Xcode 27.1, XcodeGen 2.46, Python 3.13 and FFmpeg with libx265. All targets require OS 27.0. Xcode projects, masters and distribution outputs stay local.

```sh
python3 -m venv .venv
.venv/bin/pip install -r requirements.txt
.venv/bin/inv core catalog
.venv/bin/inv build
.venv/bin/inv ui --platform=tvOS
.venv/bin/inv ui --platform=iOS
.venv/bin/inv ui --platform=macOS
.venv/bin/inv loops
```

Override the simulator with `--destination="platform=tvOS Simulator,id=…"`. The UI suite passes `--ui-testing` to a Debug build and uses a deterministic provider. The loop check plays a short muted fixture on Mac, counts 30 actual AVPlayerLooper boundaries and exercises 20 additional start/stop cycles. Results go to `build/Derived/Logs/Test` and `build/coverage`.

## Media

Edit [scenes.yml](content/scenes.yml), add both localizations and document rights. Run `.venv/bin/inv package --render` for the two original renders or `.venv/bin/inv package` with prepared masters. Review the regenerated catalog, starter, posters and private build index. Preserve pack IDs and relative paths when replacing content. Run `.venv/bin/python scripts/brand.py` to regenerate the app artwork.

For real local downloads, use a development-signed build with access to the shared App Group. Start `xcrun ba-serve --host your-trusted-host.local build/GentleRain.aar` with a trusted server identity. Configure the reported HTTPS URL under Developer settings, then clear the override before TestFlight. Download, force quit, disconnect networking, reopen, play, close, remove and download again. Repeat using TestFlight to validate Apple hosting.

## TestFlight

[Ambiance Nature Loops](https://appstoreconnect.apple.com/apps/6853259706) ships iOS and tvOS to internal TestFlight as one release. Both apps and their downloader extensions must share a Git commit, marketing version and build number. Use a single release operator and finish any partial delivery before starting another pair.

1. Check CI for the exact release commit and confirm Apple has processed the reviewed managed asset pack and made it available to internal testers. Check existing pack versions before delivery.
2. On a clean checkout, install the project's Python requirements, the Apple Distribution identity and App Store distribution profiles with App Groups for both apps and both downloader IDs. The shared app ID is `de.malaber.ambiance`. The downloader IDs end in `.downloader-iOS` and `.downloader-tvOS`. All use `group.de.malaber.ambiance`. Distribution profiles can be created in the Apple Developer portal without registering a device.
3. Run `.venv/bin/inv testflight --build-number=5`, replacing `5` with an integer greater than every previous iOS and tvOS build, including in-flight uploads. The task prepares both archives, signs and verifies both exports, then writes a release manifest with the exact commit, version, number and IPA checksums. `--platform=iOS` or `--platform=tvOS` is for local archive inspection.
4. Set `ASC_KEY_ID`, `ASC_KEY_PATH` (an API key file stored outside the repository), `ASC_ISSUER_ID` (for a team key) and `ASC_INTERNAL_GROUP_ID` (the existing internal group containing Daniel). Run `.venv/bin/inv testflight-status --directory=<release-directory> --preflight` immediately before delivery. This checks both platforms' upload history and verifies the checksums of both IPAs. Distribute both corresponding verified archives using Xcode's **TestFlight Internal Only** option with automatic build-number management disabled. Retain the release directory and delivery receipts.
5. Run `.venv/bin/inv testflight-status --directory=<release-directory>` after processing. If needed, assign the builds to the existing internal group in App Store Connect without changing its membership. The status task succeeds once both exact builds are valid, unexpired and assigned exclusively to the configured internal group. Test both on real hardware. Record OS, build, pack version, offline results, interruptions and a two-hour unattended TV session. Confirm remote focus, the screen saver setting, loop seams and stable memory.

If a delivery is partial, keep the same release directory, commit, version and build number. Inspect Xcode delivery history and rerun the status command before acting. Apple's API can lag after an accepted transfer. If a platform was never accepted, distribute its original verified archive using the same options. If an accepted build is invalid or needs a binary fix, resolve the cause and prepare and deliver a new pair with a higher shared build number. Use the existing internal group for both builds.

Prepare support and privacy URLs and localized metadata before App Review. Submit the first pack alongside the first app version.

```sh
xcrun altool --list-asset-packs --apple-id 6853259706 --api-key "$KEY_ID" --api-issuer "$ISSUER_ID"
xcrun altool --upload-asset-pack build/GentleRain.aar --apple-id 6853259706 --api-key "$KEY_ID" --api-issuer "$ISSUER_ID"
```

**Review notes** — Select Northern Lake to play immediately. Choose Gentle Rain to download it. Select it again to play. On Apple TV, Play/Pause controls playback, Select reveals the controls and Back returns to the gallery. Use Downloads to remove a saved scene. No login, tracking, ads or purchases are involved.

See the [implementation plan](implementation-plan.md) for the architecture and remaining device checks.

## Audio diagnostics

On iPhone or Apple TV, open **Settings → Audio diagnostics**. Leave your usual audio output and volume selected. Run the tests once with **Default** and once with **Movie playback**, then mark each test **Heard** or **Not heard**. Download **Gentle Rain** first to compare its embedded track directly and through the scene loop. The scene loop test follows the app’s scene mute setting.

Under **Show results**, copy the report on iPhone or photograph it on Apple TV. Results stay on the device until you share them, and leaving diagnostics stops the test. The route report uses port types and channel counts without device names.
