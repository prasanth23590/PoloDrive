"""Draws the app icon: a road that bends away, white on deep blue, with a dashed middle line."""
import pathlib
import numpy as np
from PIL import Image, ImageDraw
S = 4096; Y, X = np.mgrid[0:S, 0:S] / S
top, low = np.array([52, 104, 200]), np.array([16, 42, 104]); t = np.clip(Y * .85 + X * .15, 0, 1)[..., None]
im = Image.fromarray((top + (low - top) * t).astype("uint8")); d = ImageDraw.Draw(im)
def centre(s): return .5 + .17 * np.sin(s * 2 * np.pi * .92 + .35) * (1 - s * .55), .90 - s * .78     # s: 0 near, 1 far
def width(s): return .155 * (1 - s) ** 1.15 + .028
s = np.linspace(0, 1, 600); x, y = centre(s); w = width(s)
d.polygon([(a * S, b * S) for a, b in [*zip(x - w, y), *zip((x + w)[::-1], y[::-1])]], fill="white")
for a, b in [(.03, .15), (.24, .34), (.42, .50), (.57, .635), (.70, .755), (.82, .865)]:
    k = np.linspace(a, b, 60); x, y = centre(k); v = width(k) * .13
    d.polygon([(p * S, q * S) for p, q in [*zip(x - v, y), *zip((x + v)[::-1], y[::-1])]], fill=(29, 74, 160))
im.resize((1024, 1024), Image.LANCZOS).save(pathlib.Path(__file__).resolve().parents[1] / "App/Assets.xcassets/AppIcon.appiconset/icon-1024.png")
