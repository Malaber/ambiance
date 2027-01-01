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

The validated build 9 binaries are version 0.1.0. The iOS build ID is `036efa0a-dbde-4e03-ae8d-7e9525fa8f65` and the tvOS build ID is `53cc672e-e826-492e-9bee-e9a65d2c64a8`. The current storefront drafts use version 1.0. Align the drafts with the binary version before selecting the builds.

- Set the existing external group `extern` on both builds, complete the beta reviewer contact and TestFlight app information, and submit both for beta review.
- Verify the custom domain and HTTPS. Set the support and privacy URLs and enter the policy text in the tvOS privacy field.
- Upload the unmodified gallery captures in `Malaber/ambiance-site/assets`. The iPhone capture is 1206 × 2622, the iPad capture is 2064 × 2752, and the Apple TV capture is 3840 × 2160.
- Confirm the release territories, free pricing, third-party content rights, public provider information, privacy answers, age rating and private review contact under a role authorized for those fields. Verify the scene packs intended for the public catalog are available for App Review and publication.
- Select automatic release after approval once the listing and required disclosures are complete.
