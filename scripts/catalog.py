"""Validate release media and build a public catalog plus private delivery artifacts."""
import hashlib
import json
from pathlib import Path
import re
import shutil
import subprocess as sp
import sys
import yaml

root = Path("content")
dest = Path("app/Resources")
build = Path("build")
build.mkdir(exist_ok=True)
release = "--package" in sys.argv
seen = set()
index, catalog = [], []


def require(condition, reason):
    if not condition:
        raise ValueError(reason)


def unique(namespace, value):
    key = namespace, value.casefold()
    require(key not in seen, f"Duplicate {namespace} {value}")
    seen.add(key)


def safe(path):
    require(re.fullmatch(r"[a-zA-Z0-9._/-]+", path) and
            not any(part in ("", ".", "..") for part in path.split("/")), path)
    return path


def probe(path):
    streams = json.loads(sp.check_output(["ffprobe", "-v", "error", "-show_streams",
                                         "-of", "json", path]))["streams"]
    video, audio = [next(s for s in streams if s["codec_type"] == kind)
                    for kind in ("video", "audio")]
    require((video["codec_tag_string"], video["profile"], video["color_space"],
             video["width"], video["height"]) == ("hvc1", "Main", "bt709", 1920, 1080)
            and video["r_frame_rate"] in ("24/1", "30/1"), path)
    require((audio["codec_name"], audio["channels"], audio["sample_rate"]) ==
            ("aac", 2, "48000"), path)
    require(abs(float(video["duration"]) - float(audio["duration"])) < 0.03, path)
    sp.run(["ffmpeg", "-v", "error", "-xerror", "-i", path, "-f", "null", "-"], check=True)
    return dict(duration=float(video["duration"]), bytes=path.stat().st_size)


def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def write(path, data):
    path.write_text(json.dumps(data, indent=2) + "\n")


previous = {s["id"]: s for s in json.loads((dest/"catalog.json").read_text())}
review_packs = [s for s in previous.values() if s.get("pack", "").startswith("AmbianceReview")]
for row in sorted(yaml.safe_load((root/"scenes.yml").read_text()), key=lambda r: r["order"]):
    item = {key: row[key] for key in ("id", "category", "title", "detail", "poster")}
    name = item["id"]
    item.update({key: previous.get(name, {})[key] for key in ("subjects", "origin") if key in previous.get(name, {})})
    require(re.fullmatch("[a-z0-9-]+", name), name)
    unique("id", name)
    unique("path", safe(row["poster"]))
    require("/" not in row["poster"] and row["poster"].endswith(".jpg"), name)
    require((root/safe(row["rights"])).read_text().strip(), "Missing rights")
    for lang in ("en", "de"):
        strings = (dest/(lang+".lproj")/"Localizable.strings").read_text()
        for key in (row["title"], row["detail"]):
            require(f'"{key}" = "' in strings, key)
    hosted = row["delivery"] == "hosted"
    require(hosted or row["delivery"] == "bundle", name)
    path = f"Scenes/{name}/loop.mp4" if hosted else f"{name}.mp4"
    item["path"] = path
    unique("path", path)
    if hosted:
        pack = row["pack"]
        require(re.fullmatch("[A-Za-z0-9-]+", pack), pack)
        unique("pack", pack)
        item["pack"] = pack
    source = root/safe(row["media"])
    poster = dest/row["poster"]
    if release:
        item.update(probe(source))
        record = dict(id=name, sha256=digest(source))
        sp.run(["ffmpeg", "-v", "error", "-y", "-i", source, "-frames:v", "1",
                "-vf", "scale=1280:720", "-q:v", "2", poster], check=True)
        if hosted:
            stage = (build/pack).resolve()
            (stage/path).parent.mkdir(exist_ok=True, parents=True)
            shutil.copyfile(source, stage/path)
            manifest = dict(assetPackID=pack, downloadPolicy={"onDemand": {}},
                            fileSelectors=[{"file": path}], platforms=["iOS", "macOS", "tvOS"])
            write(stage/"Manifest.json", manifest)
            archive = stage.with_suffix(".aar")
            sp.run(["xcrun", "ba-package", "Manifest.json", "-o", archive], cwd=stage, check=True)
            record.update(archiveBytes=archive.stat().st_size, archiveSHA256=digest(archive))
        else:
            if name == "northern-lake":
                sp.run(["ffmpeg", "-v", "error", "-y", "-i", source, "-map", "0:v", "-map", "0:a",
                        "-c:v", "copy", "-af", "volume=8dB", "-c:a", "aac", "-b:a", "192k",
                        "-movflags", "+faststart", dest/path], check=True)
                item.update(probe(dest/path))
            else:
                shutil.copyfile(source, dest/path)
        index.append(record)
    else:
        item.update({k: previous[name][k] for k in ("bytes", "duration")} if hosted else probe(dest/path))
    require(poster.stat().st_size > 0, name)
    require(hosted or item["bytes"] <= 8*1024**2, "Starter exceeds 8 MiB")
    catalog.append(item)

for item in review_packs:
    require(item["pack"].startswith("AmbianceReview") and item["credits"] and item["bytes"] > 0, item["id"])
    require((dest / safe(item["poster"])).stat().st_size > 0 and item["subjects"] and item["origin"], item["id"])
    unique("id", item["id"])
    unique("pack", item["pack"])
    unique("path", item["path"])
    catalog.append(item)

require({p.name for p in dest.glob("*.mp4")} == {s["path"] for s in catalog if "pack" not in s},
        "Unexpected bundled video")
if release:
    write(build/"index.json", dict(media=index, encoder=sp.check_output(
        ["ffmpeg", "-version"], text=True).splitlines()[0],
        sources={s: digest(Path("scripts")/s) for s in ("landscape.cpp", "render.py")}))
    write(dest/"catalog.json", catalog)
else:
    require(list(previous.values()) == catalog, "Regenerate catalog")
