"""Gate manual delivery of verified pairs and report their TestFlight status."""
import argparse
import json
import os
from pathlib import Path
import time
from urllib.error import HTTPError, URLError
from urllib.parse import urlencode, urlsplit
from urllib.request import Request, urlopen

from release import digest

APP_ID = "6853259706"
APP = f"/v1/apps/{APP_ID}"
API = "https://api.appstoreconnect.apple.com"
PLATFORMS = {"iOS": "IOS", "tvOS": "TV_OS"}


def api_pages(path, **filters):
    import jwt

    key_id = os.environ["ASC_KEY_ID"]
    key = Path(os.environ["ASC_KEY_PATH"]).read_bytes()
    claims = {"aud": "appstoreconnect-v1", "exp": int(time.time()) + 300}
    if issuer := os.environ.get("ASC_ISSUER_ID"):
        claims["iss"] = issuer
    else:
        claims["sub"] = "user"
    token = jwt.encode(claims, key, algorithm="ES256", headers={"kid": key_id})
    url = API + path + "?" + urlencode({"limit": 200, **filters})
    while url:
        if urlsplit(url).netloc != urlsplit(API).netloc or urlsplit(url).scheme != "https":
            raise ValueError("Unexpected App Store Connect pagination URL")
        request = Request(url, headers={"Authorization": f"Bearer {token}"})
        with urlopen(request, timeout=30) as response:
            page = json.load(response)
        yield page
        url = page.get("links", {}).get("next")


def records(path, **filters):
    return [item for page in api_pages(path, **filters) for item in page["data"]]


def load_pair(work):
    manifest = json.loads((work / "release.json").read_text())
    if set(manifest["sha256"]) != set(PLATFORMS):
        raise ValueError("A verified pair is required")
    for platform, expected in manifest["sha256"].items():
        if digest(ipa(work, platform)) != expected:
            raise ValueError(f"{platform} IPA differs from the verified export")
    return manifest


def ipa(work, platform):
    return work / platform / "verified/Ambiance.ipa"


def build_records():
    builds = []
    for page in api_pages("/v1/builds", include="preReleaseVersion", **{"filter[app]": APP_ID}):
        versions = {item["id"]: item["attributes"] for item in page.get("included", [])
                    if item["type"] == "preReleaseVersions"}
        for item in page["data"]:
            version = versions[item["relationships"]["preReleaseVersion"]["data"]["id"]]
            builds.append((version["platform"], version["version"], item))
    return builds


def build_number(value):
    # Legacy dotted build numbers reserve their leading component too.
    return int(value.split(".")[0])


def check(work, preflight):
    manifest = load_pair(work)
    build = manifest["build"]
    version = manifest["version"]
    group_id = os.environ["ASC_INTERNAL_GROUP_ID"]
    groups = records(APP + "/betaGroups")
    if not any(group["id"] == group_id and group["attributes"]["isInternalGroup"] for group in groups):
        raise ValueError("The configured beta group must be internal and belong to Ambiance")
    receipt = work / "delivery.json"
    builds = [item for item in build_records() if item[0] in PLATFORMS.values()]
    uploads = [item["attributes"] for item in records(APP + "/buildUploads")
               if item["attributes"]["platform"] in PLATFORMS.values()]
    print(f"TestFlight pair {version} ({build}), commit {manifest['commit']}", flush=True)

    if preflight:
        if any(group["id"] != group_id and group["attributes"].get("hasAccessToAllBuilds") for group in groups):
            raise ValueError("Another beta group receives all builds. Resolve its distribution settings before delivery.")
        maximum = max([0] + [build_number(item["attributes"]["version"]) for _, _, item in builds]
                      + [build_number(item["cfBundleVersion"]) for item in uploads])
        if build <= maximum:
            raise ValueError(f"Build {build} must exceed the iOS/tvOS upload history ({maximum})")
        with receipt.open("x") as stream:
            json.dump({"release": manifest, "group": group_id}, stream)
        for platform in PLATFORMS:
            archive = work / platform / "Ambiance.xcarchive"
            print(f"Distribute {platform} with Xcode TestFlight Internal Only: {archive}")
        return True

    if json.loads(receipt.read_text()) != {"release": manifest, "group": group_id}:
        raise ValueError("The delivery receipt must match the verified pair and internal group")
    group_builds = {
        group["id"]: {item["id"] for item in records(f"/v1/betaGroups/{group['id']}/relationships/builds")}
        for group in groups
    }
    ready = True
    for platform, api_platform in PLATFORMS.items():
        matches = [item for sdk, release, item in builds if sdk == api_platform and release == version
                   and item["attributes"]["version"] == str(build)]
        deliveries = [item for item in uploads if item["platform"] == api_platform
                      and item["cfBundleShortVersionString"] == version
                      and item["cfBundleVersion"] == str(build)]
        available = False
        if matches:
            if len(matches) != 1:
                raise ValueError(f"Multiple App Store Connect records for {platform}")
            match = matches[0]
            build_id = match["id"]
            metadata = match["attributes"]
            state = metadata["processingState"]
            audience = metadata.get("buildAudienceType", "unknown audience")
            assigned = {group for group, members in group_builds.items() if build_id in members}
            assignment = "assigned only to the configured group" if assigned == {group_id} else (
                "assigned to another group" if assigned - {group_id} else "awaiting internal group assignment")
            available = state == "VALID" and audience == "INTERNAL_ONLY" and assigned == {group_id} and not metadata["expired"]
            status = f"{state}, {audience}, {assignment}, build ID {build_id}"
            if metadata["expired"]:
                status += ", expired"
        elif deliveries:
            states = ", ".join(sorted({item["state"]["state"] for item in deliveries}))
            status = f"upload recorded ({states}), inspect delivery in App Store Connect"
        else:
            status = f"no upload visible, confirm Xcode delivery history before distributing the original archive"
        print(f"{platform}: {status}")
        ready &= available
    return ready


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    parser.add_argument("--preflight", action="store_true", help="Check and record a fresh paired delivery")
    args = parser.parse_args()
    try:
        if not check(args.directory, args.preflight):
            raise SystemExit(1)
    except HTTPError as error:
        raise SystemExit(f"App Store Connect request failed (HTTP {error.code})") from None
    except (URLError, ValueError, KeyError, OSError, ImportError) as error:
        raise SystemExit(f"TestFlight check failed: {error}") from None
