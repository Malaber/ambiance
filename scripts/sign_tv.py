"""Apply the app group before Xcode's distribution export on Macs without paired TVs."""
import plistlib
from pathlib import Path
import shutil
import subprocess as sp
import sys
import tempfile

archive = Path(sys.argv[1])
export = Path(sys.argv[2])
team = "VWKG94374J"
parent = "de.malaber.ambiance"
group = "group." + parent
app = archive / "Products/Applications/Ambiance.app"
summary = plistlib.loads((export/"DistributionSummary.plist").read_bytes())["Ambiance.ipa"][0]
for path, bundle, info in [(app/"Extensions/Downloader.appex", parent+".downloader-tvOS",
                            summary["embeddedBinaries"][0]), (app, parent, summary)]:
    plist = plistlib.loads((path/"Info.plist").read_bytes())
    if plist["CFBundleIdentifier"] != bundle or info["team"]["id"] != team:
        raise ValueError(f"Unexpected identifier or team for {bundle}")
    profile = (Path.home()/"Library/Developer/Xcode/UserData/Provisioning Profiles"/
               (info["profile"]["UUID"]+".mobileprovision"))
    data = plistlib.loads(sp.check_output(["security", "cms", "-D", "-i", profile]))
    rights = data["Entitlements"]
    if (rights["application-identifier"] != team+"."+bundle or
            group not in rights["com.apple.security.application-groups"] or
            rights["get-task-allow"] or not rights["beta-reports-active"]):
        raise ValueError(f"Incompatible distribution profile for {bundle}")
    shutil.copyfile(profile, path/"embedded.mobileprovision")
    entitlements = dict(info["entitlements"])
    entitlements["com.apple.security.application-groups"] = [group]
    with tempfile.NamedTemporaryFile() as temp:
        temp.write(plistlib.dumps(entitlements))
        temp.flush()
        sp.run(["codesign", "--force", "--sign", info["certificate"]["SHA1"],
                "--entitlements", temp.name, "--generate-entitlement-der", path], check=True)

sp.run(["codesign", "--verify", "--strict", "--deep", app], check=True)
