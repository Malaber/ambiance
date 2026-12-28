"""Draw the Ambiance moon and overlapping waves at each native pixel size."""
from pathlib import Path
import json
import math
from PIL import Image, ImageDraw

root = Path("app/Assets.xcassets")
brand = root/"Brand.brandassets"
icon = root/"AppIcon.appiconset"


def contents(folder, **props):
    folder.mkdir(exist_ok=True, parents=True)
    (folder/"Contents.json").write_text(json.dumps(
        dict(info=dict(author="xcode", version=1), **props), indent=2)+"\n")


def draw(w, h, layer="all"):
    w, h = w*2, h*2
    canvas = Image.new("RGBA", (w, h))
    pen = ImageDraw.Draw(canvas)
    if layer in ("all", "Sky"):
        for y in range(h):
            mix = math.sin(y/h*math.pi*.88)**2
            color = tuple(int(a+(b-a)*mix) for a,b in zip((6,13,51),(76,87,172)))
            pen.line((0,y,w,y), fill=color)
    if layer in ("all", "Moon"):
        r = int(h*.225)
        cx, cy = w//2, int(.435*h)
        pen.ellipse((cx-r,cy-r,cx+r,cy+r), fill="#ffeac1")
        for x,y,r in [(-.29,.29,.036),(.31,.38,.023),(.22,.15,.014)]:
            pen.polygon([(cx+h*(x+a*r),h*(y+b*r)) for a,b in
                         [(0,-1),(.26,-.26),(.86,0),(.26,.26),(0,1),(-.26,.26),(-.86,0),(-.26,-.26)]], fill="#fff5da")
    if layer in ("all", "Lake"):
        for j,c in enumerate(["#7ce4d9","#249aa9","#105978","#0a284e"]):
            pen.polygon([(x,h*(.54+.088*j+.056*math.sin(6*(x-w/2)/h+2.3*j))) for x in range(w)]
                        + [(w,h),(0,h)], fill=c)
    return canvas.resize((w//2,h//2), Image.Resampling.LANCZOS)


contents(root)
icons = [dict(idiom="universal", platform="ios", size="1024x1024", filename="icon.png")]
contents(icon)
draw(1024,1024).convert("RGB").save(icon/"icon.png")
for n in [16,32,128,256,512]:
    for s in (1,2):
        file = f"mac{n}-{s}.png"
        icons.append(dict(idiom="mac", size=f"{n}x{n}", scale=f"{s}x", filename=file))
        draw(n*s,n*s).convert("RGB").save(icon/file)
contents(icon, images=icons)
assets = []
for role,w,h,name in [("primary-app-icon",400,240,"Small.imagestack"),
                       ("primary-app-icon",1280,768,"Large.imagestack"),
                       ("top-shelf-image",1920,720,"Shelf.imageset"),
                       ("top-shelf-image-wide",2320,720,"Wide.imageset")]:
    assets.append(dict(idiom="tv",role=role,size=f"{w}x{h}",filename=name))
    folder = brand/name
    layers = ["Lake","Moon","Sky"] if name.endswith("imagestack") else ["all"]
    if len(layers)>1:
        contents(folder, layers=[dict(filename=k+".imagestacklayer") for k in layers])
    for layer in layers:
        target = folder
        if layer!="all":
            target = folder/(layer+".imagestacklayer")
            contents(target)
            target = target/"Content.imageset"
        contents(target)
        images=[]
        for scale in ([1] if w==1280 else [1,2]):
            filename=f"{scale}x.png"
            images.append(dict(idiom="tv",scale=f"{scale}x",filename=filename))
            result = draw(w*scale,h*scale,layer)
            if layer in ("Sky","all"):
                result=result.convert("RGB")
            result.save(target/filename)
        contents(target,images=images)
contents(brand,assets=assets)
