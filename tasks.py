"""Invoke entry points for local work and pull request validation."""
import os
from pathlib import Path
import subprocess as sp
import sys
from invoke import task

platforms = ("tvOS", "iOS", "macOS")
build_dir = Path("build")
build_dir.mkdir(exist_ok=True)


def run(*args, **kwargs):
    sp.run(args, check=True, **kwargs)


@task
def generate(c):
    run("xcodegen", "generate", "--spec", "app/project.yml")


@task
def core(c):
    run(sys.executable, "scripts/coverage.py")


@task
def catalog(c):
    run(sys.executable, "scripts/catalog.py")


@task
def package(c, render=False):
    if render:
        run(sys.executable, "scripts/render.py")
    run(sys.executable, "scripts/catalog.py", "--package")


def xcode(platform, destination, *args):
    if platform not in platforms:
        raise ValueError(platform)
    run("xcodebuild", "-project", "app/Ambiance.xcodeproj", "-scheme", "Ambiance_"+platform,
        "-derivedDataPath", "build/Derived", "-destination", destination, *args,
        env={**os.environ, "PATH": "/usr/bin:/bin:/usr/sbin:/sbin"})


@task(pre=[generate])
def build(c, platform="all"):
    for target in platforms if platform == "all" else (platform,):
        xcode(target, "generic/platform="+target, "CODE_SIGNING_ALLOWED=NO", "build")


@task(pre=[generate])
def ui(c, platform="tvOS", destination=None, only_testing=None, skip_testing=None):
    target = destination or {
        "tvOS": "platform=tvOS Simulator,name=Apple TV 4K (3rd generation),OS=27.0",
        "iOS": "platform=iOS Simulator,name=iPhone Duo,OS=27.1",
        "macOS": "platform=macOS",
    }[platform]
    signing = (["CODE_SIGN_IDENTITY=-", "CODE_SIGN_ENTITLEMENTS=", "CODE_SIGN_STYLE=Manual"]
               if platform == "macOS" else ["CODE_SIGNING_ALLOWED=NO"])
    selection = [f"-{flag}:{test}" for flag, test in
                 (("only-testing", only_testing), ("skip-testing", skip_testing)) if test]
    xcode(platform, target, *signing, "-parallel-testing-enabled", "NO", *selection, "test")


@task
def loops(c):
    run("ffmpeg", "-v", "error", "-y", "-i", "app/Resources/northern-lake.mp4",
        "-t", "0.8", "-vf", "scale=480:270", "-c:v", "libx264", "-c:a", "aac", "build/short.mp4")
    run("swiftc", "-parse-as-library", "scripts/LoopCheck.swift", "-o", "build/loop-check")
    run("build/loop-check", "build/short.mp4")


@task
def testflight(c, build_number, platform=None):
    """Prepare verified iOS and tvOS IPAs. Use --platform for a local single-platform archive."""
    catalog(c)
    generate(c)
    run(sys.executable, "scripts/release.py", str(build_number),
        *(["--platform", platform] if platform else []))


@task
def testflight_status(c, directory, preflight=False):
    """Check a verified pair before manual delivery or report App Store Connect status."""
    run(sys.executable, "scripts/testflight_status.py", directory, *(["--preflight"] if preflight else []))
