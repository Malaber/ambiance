# Ambiance · Implementation plan

**Revised 28 December 2026 · Agent handoff · Proposed design**

Build a free, native Apple app for looping nature scenes. A person on the sofa can start a fireplace with the remote, put the remote down and see only the fire for the rest of the evening.

**First milestone** — Run one short local loop on every target. Immediately follow it with one managed download on a physical Apple TV. Kill the app after the download, disconnect the network, reopen it and play the downloaded scene. Resolve failures here before investing in a large catalog or release automation.

## 1. Decisions and boundaries

| Area | Decision |
|---|---|
| Platforms | One iOS app for iPhone, iPhone Duo and iPad, one native tvOS app, one native macOS app. Use three XcodeGen app targets sharing the same sources. |
| Versions | Retain deployment targets of 27.0 across platforms. Build with Xcode 27.1 or later for Duo, pin a tested Xcode version in CI and guard newer APIs at runtime. Supporting OS 26 is a separate reach decision. |
| Experience | One adaptive gallery with All, Favorites and Downloads filters. One immersive player. Keep download management inside Downloads and preferences in a small menu. |
| First use | Proposed default is one real, rights-cleared loop bundled with the app, capped at 8 MiB. It plays immediately, even offline. Every other scene is an explicit download. Skip the starter if the only way to fit it is a visibly poor or distracting loop. |
| Delivery | Apple-Hosted Background Assets, one nonlocalized on-demand pack per downloadable scene, shared across platforms. Mac distribution via the Mac App Store and TestFlight. |
| Playback | One local MP4 with sound, one active player session per app, indefinite looping. User chooses Play. Download completion never starts audio. |
| Cost and privacy | Use hosting included in the Apple Developer Program. No separate media host, custom downloader, accounts, tracking, ads, streaming, web player or StoreKit purchases. Downloads and favorites are per device. |

Keep the proposed app name and identifiers configurable. Work in a new local project. Use [HiInterval](https://github.com/Malaber/hiinterval) for engineering conventions. Leave its code, product settings, signing identifiers and release permissions alone. No remote creation, push, upload, distribution or paid-service activation without authorization for this project.

## 2. Build in four increments

| Order | Implement | Evidence to collect |
|---|---|---|
| 1 · Local player | Generate all three targets. Show a poster, play a short development MP4, expose pause, mute and close. Add a fake media provider and smoke tests now. | All targets build. Observe 30 loop boundaries with a short clip. Rotate, resize, fold and unfold mid-loop. The same player session survives. |
| 2 · Real media delivery | Add a single hosted rain scene alongside the local scene. Package it, install matching downloader extensions, use Apple's local test server and exercise the real adapter. Prioritize Apple TV, then iOS and Mac. | On each target, download, force-quit, disconnect, cold-launch, play, remove and download again. Try a failed download while the local scene remains playable. Repeat through internal TestFlight once authorized. |
| 3 · Usable release | Finish the gallery, downloads, favorites, fit/fill, accessibility, English and German strings, native controls and a small set of distinctive, licensed scenes. Run device checks below. | Every requested form factor passes its interaction checks. Repeated starts, interruptions, pauses and exits leave no competing audio or stuck controls. |
| 4 · Repeatable releases | Generate and validate all media metadata and packs. Verify signed archives and rehearse a compatible pack update. Prepare review instructions and a manual release procedure. | A new scene needs media, artwork, rights evidence, translations and one manifest entry, with zero Swift edits. Old and new clients can play a replacement pack. |

A bundled fixture tests playback. A real pack served by `ba-serve` tests the integration. A TestFlight download tests Apple distribution. Report those three results separately. If a device or signing is unavailable, continue independent work and leave that check marked pending.

## 3. Keep the code small

Follow HiInterval's [separation of concerns](https://github.com/Malaber/hiinterval/blob/main/docs/architecture.md) and [test workflow](https://github.com/Malaber/hiinterval/blob/main/docs/delivery.md). Use Swift 6 with strict concurrency, SwiftUI, SwiftPM, XcodeGen, XCTest, XCUITest and Python Invoke. Generate the Xcode project from `app/project.yml`. Keep generated projects out of Git.

| Location | Ownership |
|---|---|
| `app/Sources/AmbianceCore/` | Portable SwiftPM library with `AmbienceScene`, catalog validation, preferences, migrations and pure state rules. Keep Apple UI and playback frameworks in the app. |
| `app/App/` | Shared `@MainActor @Observable` store, gallery, player view, `PlaybackSession` and thin adapters for platform input, video surfaces and lifecycle. |
| `app/App/Media/` | One `MediaLibrary` interface with local lookup, download, cancel, remove and state updates. Production resolves the bundle or managed packs. Tests inject deterministic results. |
| `app/Downloader/` | Minimal Apple-hosted extension source compiled for each platform and embedded in its matching app. |
| `content/`, `scripts/` | Scene definitions, rights references, generation and verification. Keep masters, staging directories and archives outside Git. |

Use one main window for v1. The root owns the session above any adaptive navigation. Present the player once, outside compact and expanded gallery branches. A view rebuild must never own the download or call Play. Use a single versioned Codable payload in app-local preferences for favorite IDs, last played ID, mute, fit/fill and keep-awake. Recover safely from corrupt data. Never persist URLs, progress, an authoritative download flag or a request to resume automatically.

## 4. Make offline playback verifiable

Keep three independent facts per pack. Local media may be usable while an update is in progress.

| Fact | Values | Rule |
|---|---|---|
| Local availability | checking, absent, ready, unreadable | Only a verified local file can enable Play. |
| Transfer | idle, queued, downloading, paused, removing, failed | Expose real progress when known. A failed update must leave a usable copy playable. |
| Player | idle, preparing, playing, paused, failed | The player may hold a pack during preparation and pause. Block removal until release. |

### On launch, foreground and Play

1. Show the bundled catalog and posters immediately. Resolve the starter with the app bundle. For hosted scenes use `AssetPackManager.shared.localStatus(ofAssetPackWithID:)` to reconcile local state and in-flight work. An empty local status cannot tell you whether the server knows that ID.
2. On Play, take a fresh local reading. Use `assetPackIsAvailableLocally(withID:)` for the availability check, then `url(for: FilePath(relativePath))` with `System` imported. Confirm a readable, nonempty file. A constructed URL alone proves nothing. Resolve it again after relaunch or replacement.
3. Pass the file URL directly to AVFoundation. Do no server lookup, reachability check, pack update, secondary copy or whole-file read in this path. Test this by making the fake fail the test on any network-dependent call.
4. If the file vanished, recheck once and offer Download. If present but unplayable, explain the problem and offer Retry or confirmed Remove and download again. Keep the rest of the catalog usable.

### Only after an explicit download request

1. Show the estimated size before the user chooses **Download**. Look up `assetPack(withID:)` only on this path. Subscribe to `statusUpdates(forAssetPackWithID:)` before starting the transfer.
2. Call `ensureLocalAvailability(of:requireLatestVersion:)` with `false`. On completion repeat local verification. Change the action to **Play**. Do not steal focus or interrupt another scene.
3. Keep one task and status listener per active pack, owned by the shared library. Coalesce double taps. Reconcile on return from background. Leaving a screen only detaches its UI. Cancel a cancellable download via its reported `Progress`, then reconcile. Finish listeners on terminal states.
4. Serialize removal and download for the same pack. Call `remove(assetPackWithID:)` only after releasing playback and resolving in-flight transfers. Confirm removal from local state. Keep favorites and keep the built-in starter out of removable storage totals.
5. On cancellation, low storage, offline errors or unavailable packs, clear busy state and offer an appropriate action. Use a request generation per pack to ignore stale callbacks after cancellation or retry. Never delete another scene automatically.

See Apple's [offline status API](https://developer.apple.com/documentation/backgroundassets/assetpackmanager/localstatus%28ofassetpackwithid%3A%29), [local URL contract](https://developer.apple.com/documentation/backgroundassets/assetpackmanager/url%28for%3A%29) and [download API](https://developer.apple.com/documentation/backgroundassets/assetpackmanager/ensurelocalavailability%28of%3Arequirelatestversion%3A%29).

## 5. Make the loop disappear

- Prepare a local `AVURLAsset`. Asynchronously load playability, video tracks and finite positive duration. Keep the poster visible until `AVPlayerLayer.isReadyForDisplay`. Discard stale preparation results if the user closed the player or selected another scene.
- Give an empty `AVQueuePlayer` and template `AVPlayerItem` to a strongly retained [AVPlayerLooper](https://developer.apple.com/documentation/avfoundation/avplayerlooper). Observe the looper, queue and current item for failures. The looper creates replicas. Never seek manually at the boundary or append items to its queue.
- Use one `AVPlayerLayer` inside a UIKit view on iOS and tvOS or an AppKit view on Mac. Resize the layer and update gravity without rebuilding the player. A fit/fill toggle changes only the presentation. Start with Fill for center-safe footage and offer Fit in the player.
- Apply `AVPlayer.preventsDisplaySleepDuringVideoPlayback` explicitly while playing, default on. The [platform defaults differ](https://developer.apple.com/documentation/avfoundation/avplayer/preventsdisplaysleepduringvideoplayback). Clear it on pause, failure or exit. Avoid a global idle-timer override.
- On iOS and tvOS configure the playback audio session at playback time. Honor system volume. Pause on an interruption or loss of the active headphone route and require explicit resume. Release audio on exit. Never request background audio for v1.
- Treat resizing, rotation, fold changes, a temporary inactive transition and losing Mac key-window focus separately from leaving playback. Preserve the session through transient changes. Pause when genuinely backgrounded, locked, hidden or minimized. Returning shows paused controls. A visible Mac window should keep playing while the user works elsewhere.
- On stop or replacement, invalidate pending preparation, pause, disable looping, detach observers and layer, empty the queue, release the looper and unlock the pack. Verify no sound after closing and no duplicate observers after 20 open/close cycles.

## 6. Native interaction

Give every card one obvious primary action. Never autoplay thumbnails. Hide controls after about three seconds of uninterrupted playback. Keep controls accessible when paused or being operated. A tap, click or Select reveals them without also activating an unseen button. No scrubber, persistent labels, prompts or promotions during playback.

| Surface | Interaction and acceptance test |
|---|---|
| iPhone | Portrait and landscape. Edge-to-edge video with safe controls. Rotate during download, playback and pause. Preserve the user's state. |
| iPhone Duo | Use current container bounds. On iOS 27.1+ inspect SwiftUI reserved regions for active divisions and occlusions. With a horizontal fold, show the scene above and controls below. With a vertical division keep controls together on one side. Fully open uses the full canvas. Test closed, open, partially folded, rotated and side-by-side. |
| iPad | Reflow the grid as the window changes size. Test narrow and wide windows and full screen. Returning to the gallery restores the selected card. |
| Apple TV | Use focusable native cards, Play/Pause on the remote, Select to reveal, Back to exit and restore focus. On idle hide the overlay and move focus to the playback surface. Avoid leaving an invisible focused button. Validate on a real TV with its screen saver enabled. |
| Mac | Native resizable window and system full screen. Space toggles playback when transport owns input. Escape exits full screen first, then the player. Test typing in a second app while the movie remains visible. |

Support VoiceOver, Reduce Motion and enlarged text where applicable. Keep focus stable as progress changes. Exercise [Apple's Duo guidance](https://developer.apple.com/iphone-duo/prepare/) including new toolbar placement. Use simulator poses for layout and physical hardware for delivery and interruption checks.

**Optional after the above passes** — Add an off-by-default 15/30/60-minute timer if useful. Use one cancellable deadline per session, pause on expiry and release display wake. Defer playlists, audio mixing, 4K variants, sync and paid streaming.

## 7. Configure and package one scene

Use [one App Store Connect record](https://developer.apple.com/help/app-store-connect/create-an-app-record/add-platforms/) with the same parent bundle ID across platforms, proposed `de.malaber.ambiance`. Use a separate extension identifier for each matching target. Check the actual team and available IDs before signing.

1. Reproduce the Xcode **Background Download → Apple-Hosted, Managed** template in XcodeGen. Use `StoreKit.StoreDownloaderExtension` with its system implementation. Enable App Groups for each app and its extension. Verify the signed group matches `BAAppGroupID`, proposed `group.de.malaber.ambiance`. Configure the native Mac sandbox and verify both targets can access the group.
2. In each parent app's Info.plist set `BAAppGroupID` to that group, `BAHasManagedAssetPacks` and `BAUsesAppleHosting` to Boolean true. Omit other Background Assets keys. Inspect the built app and embedded extension. See [Apple's setup](https://developer.apple.com/documentation/backgroundassets/downloading-apple-hosted-asset-packs).
3. Make `content/scenes.yml` the only hand-edited scene list. Store scene ID, category, sort order, title and description keys, poster, delivery type, stable pack ID if hosted, media reference and rights reference. Derive hosted paths as `Scenes/<scene-id>/loop.mp4`. Generate bundled `catalog.json`, manifests and a private build index. Get duration and bytes from finished files. Use estimates for display, never as a runtime equality check after an independent update.
4. Reject duplicate IDs, case-insensitive path collisions, invalid relative paths, missing localizations, posters, audio or rights evidence. Validate that all hosted paths are unique across the shared namespace. Keep sample files and real production scenes distinct.

Example generated `Manifest.json` for the downloadable rain scene, using [Apple's manifest fields and platform names](https://developer.apple.com/videos/play/wwdc2025/325/?time=506).

```json
{
  "assetPackID": "GentleRain",
  "downloadPolicy": { "onDemand": {} },
  "fileSelectors": [{ "file": "Scenes/gentle-rain/loop.mp4" }],
  "platforms": ["iOS", "macOS", "tvOS"]
}
```

From the staging directory containing both the manifest and `Scenes/`, with a trusted development certificate for the test Mac's reachable hostname, run the following. Substitute the host matching the certificate.

```bash
xcrun ba-package Manifest.json -o GentleRain.aar
xcrun ba-serve --host media-test.local GentleRain.aar
```

Configure the [development override](https://developer.apple.com/documentation/backgroundassets/testing-asset-packs-locally) using the reported HTTPS base URL in Developer settings on iOS, iPadOS and tvOS or `xcrun ba-serve url-override` with that URL on Mac. Clear overrides before TestFlight. Keep all test configuration out of the release build.

### Quality control

- Start at 1080p SDR Rec. 709, HEVC Main with an `hvc1` tag, 24 or 30 fps matching the source and stereo AAC at 48 kHz. Try 45–180 seconds and 2–5 Mbps for downloadable clips. Adjust each encode after seeing fine rain, smoke, waves and low-light gradients on a big screen. Keep the starter within its separate size budget.
- Author the join in the source edit. Check the first and last frames, avoid duplicating the first frame at the end and listen across the encoded audio join. Use `ffprobe` for stream properties, a full decode for file errors and real playback for perceptual quality. A looper cannot fix a bad edit.
- Keep a rights record for video, audio and artwork, including redistribution, regions and attribution. Record the encoder version, source and output digests and package sizes privately for releases. Ensure a fresh checkout can build and run tests using tiny rights-cleared fixtures without the production masters.

## 8. Tests and release

**Every pull request** — Provide Invoke tasks for generation, portable core tests, fixture catalog validation, platform builds and serial UI tests. Use HiInterval's 99% line-coverage target for the small portable core. Run core tests under Linux and builds plus UI tests on compatible Macs. Use `--ui-testing` with deterministic fixtures, accessibility IDs and observable state waits. Keep screenshots, logs and xcresults. No production downloads or publishing in pull requests.

**Failure tests** — Cover an absent pack offline, a file missing despite a valid URL, an interrupted download, duplicate taps, cancellation followed by retry, low storage, a failed update with a playable old copy, removal while paused, app restart during download, and selecting scene B while A is still preparing. Assert that an old callback cannot start audio or reset newer state.

**Device release checks** — Record device, OS, build, pack version and result per surface. Run a 30-minute real-scene session on each platform and a two-hour Apple TV session with the remote untouched. Check the encoded seam, screen saver, stable memory after warm-up, no persistent overlays, responsive remote and no repeated network dependency. Repeat offline after a cold launch. Confirm the release bundle contains only the approved starter, posters and metadata as scene assets.

**Publishing procedure, once authorized**

1. Verify app and extension signatures, App Groups, privacy manifest, support and privacy URLs, content credits and localized store metadata. Explain the offline loop, download management and native controls in review notes. Show download sizes and let users choose. See [App Review Guidelines 4.2 and 4.2.3](https://developer.apple.com/app-store/review/guidelines/#minimum-functionality).
2. Upload the archives independently from the app builds. Verify internal TestFlight availability on all platforms. [Submit initial packs with the first app version](https://developer.apple.com/help/app-store-connect/manage-submissions-to-app-review/submit-apple-hosted-asset-packs). Never publish a catalog referencing an unavailable pack.
3. For compatible replacements preserve the pack ID, path and playable format. Approved changes reach older app builds too. Test the previous released client against the replacement. For breaking changes introduce a new ID and a new path and retain old media for supported clients. Keep the last known good file available to resubmit as a new version.
4. New scenes ship with a catalog update. Track [Apple's shared allowance](https://developer.apple.com/help/app-store-connect/reference/app-uploads/apple-hosted-asset-pack-size-limits/) of 200 packs and 200 GB. Revisit grouping near 150 packs. A local size estimate is only a forecast. App Store Connect counts the largest eligible version of each pack.

**Handoff evidence** — Report what ran with fixtures, what ran through the local server, what ran through TestFlight and which hardware checks remain. This document specifies tests and release steps. It records no completed app builds, device tests or uploads.
