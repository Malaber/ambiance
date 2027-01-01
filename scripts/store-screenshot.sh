#!/bin/bash
set -euo pipefail

platform="${1:?Use iOS or tvOS}"
device="${2:?Supply a simulator UUID}"
output="${3:?Supply an output PNG path}"
case "$platform" in
  iOS) sdk=iphonesimulator ;;
  tvOS) sdk=appletvsimulator ;;
  *) exit 2 ;;
esac
export PATH="/usr/bin:/bin:/usr/sbin:/sbin"
xcodebuild -project app/Ambiance.xcodeproj -scheme "Ambiance_$platform" \
  -derivedDataPath build/StoreScreenshots -destination "id=$device" \
  -configuration Release CODE_SIGNING_ALLOWED=NO build
xcrun simctl bootstatus "$device" -b
xcrun simctl status_bar "$device" override --time "9:41" || true
xcrun simctl install "$device" "build/StoreScreenshots/Build/Products/Release-$sdk/Ambiance.app"
xcrun simctl launch "$device" de.malaber.ambiance
sleep 3
xcrun simctl io "$device" screenshot "$output"
