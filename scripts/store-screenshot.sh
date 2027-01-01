#!/bin/bash
set -euo pipefail

platform="${1:?Use iOS or tvOS}"
device="${2:?Supply a simulator UUID}"
output="${3:?Supply an output PNG path}"
case "$platform" in
  iOS|tvOS) ;;
  *) exit 2 ;;
esac
export PATH="/usr/bin:/bin:/usr/sbin:/sbin"
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
xcrun simctl bootstatus "$device" -b
xcrun simctl status_bar "$device" override --time "9:41" || true
TEST_RUNNER_AMBIANCE_STORE_SCREENSHOTS=1 xcodebuild \
  -project app/Ambiance.xcodeproj -scheme "Ambiance_$platform" \
  -derivedDataPath build/StoreScreenshots -destination "id=$device" \
  -configuration Release CODE_SIGNING_ALLOWED=NO -parallel-testing-enabled NO -collect-test-diagnostics never \
  "-only-testing:AmbianceUITests_$platform/SceneTests/testStoreScreenshot" \
  -resultBundlePath "$scratch/Store.xcresult" test
xcrun xcresulttool export attachments --filter 'Store gallery*' --path "$scratch/Store.xcresult" \
  --output-path "$scratch/images"
shopt -s nullglob
images=("$scratch/images/"*.png)
[[ ${#images[@]} -eq 1 ]]
cp "${images[0]}" "$output"
