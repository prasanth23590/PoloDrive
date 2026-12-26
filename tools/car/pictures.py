"""pictures.py <folder with <view>-light.png and <view>-dark.png>: cuts the renders to size and puts them into the app at 2x and 3x."""
import json, pathlib, sys
import numpy as np
from PIL import Image
SIZE = dict(hero=(344, 'width'), side=(300, 'width'), top=(46, 'height'))     # points on the screen
folder = pathlib.Path(__file__).resolve().parents[2] / "App/Assets.xcassets/Car"; folder.mkdir(exist_ok=True); info = {"author": "xcode", "version": 1}
(folder / "Contents.json").write_text(json.dumps({"info": info, "properties": {"provides-namespace": True}}, indent=2) + "\n")
def fade(im):
    """The floor's shadow reaches the edges of the render: let it run out there, or its rectangle shows. The car itself stays solid."""
    al = np.asarray(im.getchannel("A")).astype(float); h, w = al.shape; y, x = np.mgrid[0:h, 0:w]; e = np.minimum(np.minimum(x, w - 1 - x) / (w * .12), np.minimum(y, h - 1 - y) / (h * .12)).clip(0, 1); e = e * e * (3 - 2 * e)
    im.putalpha(Image.fromarray(np.where(al > 235, al, np.clip((al / 255 - .05) / .95, 0, 1) * 255 * e).round().astype("uint8"))); return im
for view, (points, side) in SIZE.items():
    ims = {m: fade(Image.open(pathlib.Path(sys.argv[1]) / f"{view}-{m}.png").convert("RGBA")) for m in ("light", "dark")}
    a = np.asarray(ims["light"].getchannel("A")); solid = Image.fromarray(np.where(a > 235, 255, 0).astype("uint8")).getbbox(); w, h = ims["light"].size
    mx, my = (0, 0) if view == 'top' else (int((solid[2] - solid[0]) * .035), int((solid[3] - solid[1]) * .05)); box = (max(solid[0] - mx, 0), max(solid[1] - my, 0), min(solid[2] + mx, w), min(solid[3] + my * 2, h))
    d = folder / f"{view}.imageset"; d.mkdir(exist_ok=True); images = []
    for m, im in ims.items():
        im = im.crop(box)
        if view == 'top': al = np.asarray(im.getchannel("A")); im.putalpha(Image.fromarray(np.where(al > 235, al, 0).astype("uint8")))     # no shadow on the map
        for scale in (2, 3):
            k = points * scale / (im.width if side == 'width' else im.height); out = im.resize((round(im.width * k), round(im.height * k)), Image.LANCZOS); file = f"{view}-{m}@{scale}x.png"; out.save(d / file, optimize=True)
            images.append({"filename": file, "idiom": "universal", "scale": f"{scale}x"} | ({"appearances": [{"appearance": "luminosity", "value": "dark"}]} if m == "dark" else {})); print(file, out.size, (d / file).stat().st_size // 1024, "KB")
    (d / "Contents.json").write_text(json.dumps({"images": images, "info": info}, indent=2) + "\n")
