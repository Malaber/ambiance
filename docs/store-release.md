# Ambiance Store release

## Build and audience

The iPhone and Apple TV archives use the same source commit and build number. Run the existing paired release preparation before uploading. For a build that will go to external TestFlight or App Review, use Xcode's App Store Connect distribution with automatic build-number management disabled. Check both platforms in App Store Connect before resuming a partial delivery.

## Listing copy

**Description**  
Bring the northern lights, rainfall and quiet landscapes into the room. Play Northern Lake straight away or download more scenes for offline playback. Save favorites, choose how the picture fits your screen and set downloaded scenes to shuffle.

**Keywords**  
ambience,nature,rain,aurora,scenery,relax,offline,loops

**Support and privacy**  
https://ambiance.malaber.de/support/  
https://ambiance.malaber.de/privacy/

## Review steps

The app works without an account. Select Northern Lake to play the included scene. Select Gentle Rain to download it. Once the card shows Play, select it again. On Apple TV, move right from Search to reach Settings and open Audio diagnostics. Manage downloads from the Downloads filter.

## Simulator screenshots

Generate the Xcode project with `.venv/bin/inv generate`. Run `bash scripts/store-screenshot.sh iOS SIMULATOR_UUID output.png` on a supported iPhone or 13-inch iPad and use `tvOS` for Apple TV. The script runs a Release-build UI test and exports its screenshot after the gallery is visible. Use an English simulator for en-US metadata. Verify the pixel dimensions against Apple’s current screenshot specifications.

## Build 9 submission checklist

The validated build 9 binaries are version 0.1.0. The iOS build ID is `036efa0a-dbde-4e03-ae8d-7e9525fa8f65` and the tvOS build ID is `53cc672e-e826-492e-9bee-e9a65d2c64a8`. The iOS and tvOS storefront drafts are both set to 0.1.0 with their corresponding build 9 selected.

- Set the existing external group `extern` on both builds, complete the beta reviewer contact and TestFlight app information, and submit both for beta review.
- Verify the custom domain and HTTPS. Set the support URL and the iOS privacy policy URL. Enter the full published policy in the tvOS Privacy Policy Text field. [Apple privacy fields](https://developer.apple.com/help/app-store-connect/manage-app-information/manage-app-privacy/)
- Upload the unmodified gallery captures in `Malaber/ambiance-site/assets`. The iPhone capture is 1206 × 2622, the iPad capture is 2064 × 2752, and the Apple TV capture is 3840 × 2160.
- Confirm the release territories, free pricing, third-party content rights, public provider information, privacy answers, age rating and private review contact under a role authorized for those fields.
- Keep both first-release drafts on manual release until the listing, required disclosures and distribution readiness of every required hosted pack are verified.

## Apple-hosted Background Assets

[Build 9 asset inventory](store-asset-inventory.md) records the exact pack versions and their observed availability.

Inventory the video and separate audio pack identifiers from the catalog inside both signed app archives. Match each identifier to its exact version and confirm it targets iOS and tvOS. Include shared dependencies such as the Natural Sound Beds pack. Check the rights evidence for each version, including separate sound, and confirm the planned territories before submitting.

- **Internal TestFlight.** Apple's latest processed pack version is automatically used for internal testing. A successful internal download is evidence for that version on the tested device.
- **External TestFlight.** After submitting both binaries for beta review, separately submit every required pack version for external beta review. Verify every version is Ready for Testing before treating the catalog as externally testable. [Apple external asset pack review](https://developer.apple.com/help/app-store-connect/test-a-beta-version/test-apple-hosted-asset-packs/)
- **App Store.** Submit the required pack versions for separate App Review with the first app version. Apple permits up to ten packs per submission. Plan the app-version submission and any additional pack submissions together, and verify every pack required by the launch catalog can be distributed before releasing either platform. If the launch catalog must be reduced to the packs that can ship, prepare a new paired build and repeat the catalog, screenshot and review checks. Check Ready for Distribution for every required version after approval. [Apple production asset pack review](https://developer.apple.com/help/app-store-connect/manage-submissions-to-app-review/submit-apple-hosted-asset-packs/)
- **External download smoke test.** After approval, use the existing external group on a physical iPhone and Apple TV. Start with a scene and its separate sound bed that have never been downloaded on those test devices, such as Two Cups in the Rain. Play it from the gallery after download and confirm picture and sound. Repeat offline and record the device, app build, scene and pack versions. Use the existing tester accounts.
