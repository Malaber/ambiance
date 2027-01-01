"""Prepare and verify a paired iOS and tvOS TestFlight release."""
import argparse
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess as sp
import tempfile

import yaml

PLATFORMS = {"iOS": "iPhoneOS", "tvOS": "AppleTVOS"}
PARENT = "de.malaber.ambiance"
GROUP = "group." + PARENT
ENV = dict(os.environ, PATH="/usr/bin:/bin:/usr/sbin:/sbin")


def run(*cmd):
    sp.run(cmd, check=True, env=ENV)


def output(*cmd):
    return sp.check_output(cmd, env=ENV)


def plist(path):
    return plistlib.loads(path.read_bytes())


def identity(rights, team, bundle):
    return (rights.get("application-identifier") == f"{team}.{bundle}"
            and rights.get("com.apple.developer.team-identifier") == team
            and rights.get("get-task-allow") is False
            and rights.get("beta-reports-active") is True
            and GROUP in rights.get("com.apple.security.application-groups", []))


def bundles(app, platform):
    return [(app / "Extensions/Downloader.appex", f"{PARENT}.downloader-{platform}"),
            (app, PARENT)]


def profiles(platform, team):
    roots = ("Library/Developer/Xcode/UserData/Provisioning Profiles",
             "Library/MobileDevice/Provisioning Profiles")
    installed = []
    fingerprints = set(re.findall(r"\b([0-9A-F]{40})\b",
                                 output("security", "find-identity", "-v", "-p", "codesigning").decode()))
    if not fingerprints:
        raise ValueError("No valid signing identity in the current keychains")
    for root in roots:
        for path in (Path.home() / root).glob("*.mobileprovision"):
            result = sp.run(["security", "cms", "-D", "-i", path], capture_output=True)
            if result.returncode:
                continue
            data = plistlib.loads(result.stdout)
            if data["ExpirationDate"].replace(tzinfo=timezone.utc) <= datetime.now(timezone.utc):
                continue
            installed.append((path, data))
    for certificate in sorted(fingerprints):
        selected = {}
        for _, bundle in bundles(Path(), platform):
            candidates = [(path, data) for path, data in installed
                          if identity(data["Entitlements"], team, bundle)
                          and platform in data.get("Platform", [])
                          and any(hashlib.sha1(cert).hexdigest().upper() == certificate
                                  for cert in data["DeveloperCertificates"])]
            if candidates:
                selected[bundle] = max(candidates, key=lambda pair: pair[1]["ExpirationDate"])
        if len(selected) == 2:
            return certificate, selected
    raise ValueError(f"Install App Store distribution profiles with App Groups for {platform} and its downloader")


def verify(app, platform, team, version, build):
    run("codesign", "--verify", "--deep", "--strict", app)
    info = plist(app / "Info.plist")
    extension = plist(app / "Extensions/Downloader.appex/Info.plist")
    if (info.get("BAAppGroupID") != GROUP or info.get("BAHasManagedAssetPacks") is not True
            or info.get("BAUsesAppleHosting") is not True
            or info.get("ITSAppUsesNonExemptEncryption") is not False
            or not extension.get("CFBundleDisplayName")
            or "arm64" not in extension.get("UIRequiredDeviceCapabilities", [])
            or extension["EXAppExtensionAttributes"]["EXExtensionPointIdentifier"] !=
            "com.apple.background-asset-downloader-extension"):
        raise ValueError(f"Unexpected {platform} managed downloader settings")
    for path, bundle in bundles(app, platform):
        data = plist(path / "Info.plist")
        rights = plistlib.loads(output("codesign", "-d", "--entitlements", "-", "--xml", path))
        profile = plistlib.loads(output("security", "cms", "-D", "-i", path / "embedded.mobileprovision"))
        if (data.get("CFBundleIdentifier") != bundle
                or data.get("CFBundleSupportedPlatforms") != [PLATFORMS[platform]]
                or data.get("CFBundleVersion") != build or data.get("CFBundleShortVersionString") != version
                or not identity(rights, team, bundle) or not identity(profile["Entitlements"], team, bundle)
                or rights["com.apple.security.application-groups"] != [GROUP]):
            raise ValueError(f"Unexpected {platform} bundle metadata or distribution signing for {bundle}")
    catalog = json.loads((app / "catalog.json").read_text())
    if ({p.relative_to(app).as_posix() for p in app.rglob("*.mp4")} !=
            {item["path"] for item in catalog if "pack" not in item}
            or any(not (app / item["poster"]).is_file() for item in catalog)):
        raise ValueError(f"Unexpected {platform} media resources")
    for name in ("audio-check.mov", "audio-check.wav"):
        if digest(app / name) != digest(Path("app/Resources") / name):
            raise ValueError(f"Unexpected {platform} diagnostic audio resource {name}")
    if plist(app / "PrivacyInfo.xcprivacy") != plist(Path("app/Resources/PrivacyInfo.xcprivacy")):
        raise ValueError(f"Unexpected {platform} privacy manifest")


def prepare(work, platform, options, version, build, signing):
    team = options["teamID"]
    certificate, selected = signing
    archive = work / "Ambiance.xcarchive"
    app = archive / "Products/Applications/Ambiance.app"
    run("xcodebuild", "-project", "app/Ambiance.xcodeproj", "-scheme", f"Ambiance_{platform}",
        "-derivedDataPath", "build/Derived", "-destination", f"generic/platform={platform}",
        "-configuration", "Release", "-archivePath", archive, "CODE_SIGNING_ALLOWED=NO",
        f"CURRENT_PROJECT_VERSION={build}", f"MARKETING_VERSION={version}", "archive")
    config = work / "ExportOptions.plist"
    if platform == "iOS":
        options = dict(options, signingStyle="manual", signingCertificate=certificate,
                       provisioningProfiles={bundle: data["UUID"] for bundle, (_, data) in selected.items()})
    config.write_bytes(plistlib.dumps(options))
    for path, bundle in bundles(app, platform):
        profile, data = selected[bundle]
        shutil.copyfile(profile, path / "embedded.mobileprovision")
        rights = data["Entitlements"]
        entitlements = {key: rights[key] for key in ("application-identifier",
            "com.apple.developer.team-identifier", "get-task-allow", "beta-reports-active")}
        entitlements["com.apple.security.application-groups"] = [GROUP]
        with tempfile.NamedTemporaryFile() as temp:
            temp.write(plistlib.dumps(entitlements))
            temp.flush()
            run("codesign", "--force", "--sign", certificate, "--entitlements", temp.name,
                "--generate-entitlement-der", path)
    verify(app, platform, team, version, build)
    run("xcodebuild", "-exportArchive", "-archivePath", archive, "-exportOptionsPlist",
        config, "-exportPath", work / "verified",
        *(["-allowProvisioningUpdates"] if platform == "tvOS" else []))
    ipa = work / "verified/Ambiance.ipa"
    with tempfile.TemporaryDirectory(dir=work) as inspection:
        run("unzip", "-q", ipa, "-d", inspection)
        verify(Path(inspection) / "Payload/Ambiance.app", platform, team, version, build)
    return ipa


def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def source_commit():
    if output("git", "status", "--porcelain"):
        raise ValueError("Paired releases require a clean Git checkout")
    return output("git", "rev-parse", "HEAD").decode().strip()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("build", type=int)
    parser.add_argument("--platform", choices=PLATFORMS, help="Local single-platform archive")
    args = parser.parse_args()
    if args.build < 1:
        parser.error("Use a new positive build number")
    commit = None if args.platform else source_commit()
    targets = (args.platform,) if args.platform else PLATFORMS
    options = plist(Path("app/ExportOptions.plist"))
    version = yaml.safe_load(Path("app/project.yml").read_text())["settings"]["base"]["MARKETING_VERSION"]
    signing = {platform: profiles(platform, options["teamID"]) for platform in targets}
    work = Path(tempfile.mkdtemp(prefix=f"release-{args.build}-", dir="build")).resolve()
    print(f"Release directory {work}", flush=True)
    hashes = {}
    for platform in targets:
        folder = work / platform
        folder.mkdir()
        ipa = prepare(folder, platform, options, version, str(args.build), signing[platform])
        hashes[platform] = digest(ipa)
    if commit:
        if source_commit() != commit:
            raise ValueError("The source commit changed during the release")
        (work / "release.json").write_text(json.dumps(
            dict(commit=commit, version=version, build=args.build, sha256=hashes), indent=2) + "\n")
    print(f"Verified {', '.join(targets)} {version} ({args.build}) in {work}", flush=True)


if __name__ == "__main__":
    try:
        main()
    except (ValueError, KeyError, OSError, sp.CalledProcessError) as error:
        raise SystemExit(f"Release preparation failed: {error}") from None
