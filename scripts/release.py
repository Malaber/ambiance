"""Produce a verified tvOS App Store archive, optionally upload via Xcode."""
import argparse
import json
import os
from pathlib import Path
import plistlib
import subprocess as sp
import sys
import tempfile

parser = argparse.ArgumentParser()
parser.add_argument("build", type=int)
parser.add_argument("--upload", action="store_true")
args = parser.parse_args()
if args.build < 1:
    parser.error("Use a new positive build number")

work = Path(tempfile.mkdtemp(prefix=f"tv-{args.build}-", dir="build")).resolve()
archive = work/"Ambiance.xcarchive"
environment = dict(os.environ, PATH="/usr/bin:/bin:/usr/sbin:/sbin")
options = plistlib.loads(Path("app/ExportOptions.plist").read_bytes())
group = "group.de.malaber.ambiance"


def run(*cmd):
    sp.run(cmd, check=True, env=environment)


def export(name):
    config = work/(name+".plist")
    config.write_bytes(plistlib.dumps(options))
    run("xcodebuild", "-exportArchive", "-archivePath", archive, "-exportOptionsPlist",
        config, "-exportPath", work/name, "-allowProvisioningUpdates")


def verify(app):
    run("codesign", "--verify", "--deep", "--strict", app)
    info = plistlib.loads((app/"Info.plist").read_bytes())
    extension = app/"Extensions/Downloader.appex"
    ext = plistlib.loads((extension/"Info.plist").read_bytes())
    if not ext.get("CFBundleDisplayName") or "arm64" not in ext.get("UIRequiredDeviceCapabilities", []):
        raise ValueError("Missing TV downloader display name or required arm64 capability")
    if (info["BAAppGroupID"] != group or info["BAHasManagedAssetPacks"] is not True or
        info["BAUsesAppleHosting"] is not True or info["ITSAppUsesNonExemptEncryption"] is not False or
        ext["EXAppExtensionAttributes"]["EXExtensionPointIdentifier"] !=
            "com.apple.background-asset-downloader-extension"):
        raise ValueError("Check managed downloader settings")
    for path, plist in [(app, info), (extension, ext)]:
        entitlements = plistlib.loads(sp.check_output(["codesign", "-d", "--entitlements", "-", "--xml", path]))
        if (entitlements.get("com.apple.security.application-groups") != [group] or
            entitlements["application-identifier"] != options["teamID"]+"."+plist["CFBundleIdentifier"] or
            entitlements["get-task-allow"] or plist["CFBundleVersion"] != str(args.build)):
            raise ValueError(f"Check signed entitlements and version for {path.name}")
    catalog = json.loads((app/"catalog.json").read_text())
    if {p.relative_to(app).as_posix() for p in app.rglob("*.mp4")} != {
            item["path"] for item in catalog if "pack" not in item}:
        raise ValueError("Unexpected video resources")
    if not (app/"PrivacyInfo.xcprivacy").is_file():
        raise ValueError("Missing privacy manifest")


print("Release directory", work, flush=True)
run("xcodebuild", "-project", "app/Ambiance.xcodeproj", "-scheme", "Ambiance_tvOS",
    "-derivedDataPath", "build/Derived", "-destination", "generic/platform=tvOS",
    "-configuration", "Release", "-archivePath", archive, "CODE_SIGNING_ALLOWED=NO",
    f"CURRENT_PROJECT_VERSION={args.build}", "archive")
# The first local export provisions distribution profiles even without a paired TV.
# It lacks the app group, so never upload this preliminary export.
export("profiles")
run(sys.executable, "scripts/sign_tv.py", archive, work/"profiles")
verify(archive/"Products/Applications/Ambiance.app")
export("verified")
run("unzip", "-q", work/"verified/Ambiance.ipa", "-d", work/"inspection")
verify(work/"inspection/Payload/Ambiance.app")
print("Signed and verified", archive, flush=True)
if args.upload:
    options["destination"] = "upload"
    export("upload")
