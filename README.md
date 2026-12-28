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

[Ambiance Nature Loops](https://appstoreconnect.apple.com/apps/6853259706) uses SKU `ambiance-tvos`, parent `de.malaber.ambiance` and group `group.de.malaber.ambiance`. Each downloader has one suffix component. Use Xcode automatic provisioning to register the identifiers with App Groups enabled. A development profile for a TV needs a registered device. The tvOS distribution task can obtain App Store profiles without one.

1. Check the exact release commit, CI and media index. Upload the reviewed pack through Transporter or Apple's CLI. Check existing versions first to avoid duplicate deliveries. Keep API keys outside the repository.
2. Confirm Apple has processed the correct pack and made it available to internal testers. Never ship a catalog pointing to an unavailable pack.
3. Run `.venv/bin/inv testflight --build-number=1` with a fresh build number. This prepares a local archive, obtains profiles, signs both bundles with their App Group, re-exports, and verifies the signed binaries and bundled media. Only the verified export is suitable for testing. Append `--upload` to prepare and deliver through Xcode.
4. Verify processing in TestFlight, then test on real hardware. Record OS, build, pack version, offline results, interruptions and a two-hour unattended TV session. Confirm remote focus, the screen saver setting, loop seams and stable memory. Prepare support and privacy URLs and localized metadata before App Review. Submit the first pack alongside the first app version.

```sh
xcrun altool --list-asset-packs --apple-id 6853259706 --api-key "$KEY_ID" --api-issuer "$ISSUER_ID"
xcrun altool --upload-asset-pack build/GentleRain.aar --apple-id 6853259706 --api-key "$KEY_ID" --api-issuer "$ISSUER_ID"
```

**Review notes** — Select Northern Lake to play immediately. Choose Gentle Rain to download it. Select it again to play. On Apple TV, Play/Pause controls playback, Select reveals the controls and Back returns to the gallery. Use Downloads to remove a saved scene. No login, tracking, ads or purchases are involved.

See the [implementation plan](implementation-plan.md) for the architecture and remaining device checks.
