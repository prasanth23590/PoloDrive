"""The Polo's body as one smooth shape: python3 shape.py <out.npz> [voxel in mm]. Needs numpy, scipy and scikit-image; polo.py then loads the file into Blender.

Metres: x forward from the rear axle, y to the left, z up. The body is what lies inside four surfaces: the sides, the top, the nose and the tail. Where two of
them meet, the edge is rounded. The numbers were measured from a straight side view and Volkswagen India's brochure pictures, and scaled to the official
length 3971, width 1682, height 1469 and wheelbase 2470 mm."""
import json, os, pathlib, sys
import numpy as np
from scipy.interpolate import PchipInterpolator as Curve, CubicSpline

WB = 2.470
SOFT = dict(TOP=.050, PLAN=.070, BELT=.060, FLOOR=.050, NOSE=.012, TAIL=.012, LEAN=.007)
def soften():
    """Rounds the joints of the curves off, each by the distance in SOFT. Reflections in the paint show every kink that the eye would not find."""
    for n, w in SOFT.items():
        c = globals()[n]; x = np.linspace(c.x[0], c.x[-1], 1200); h = x[1] - x[0]; k = np.exp(-.5 * (np.arange(-int(4 * w / h), int(4 * w / h) + 1) * h / w) ** 2); m = len(k) // 2
        y = np.convolve(np.r_[2 * c(x[0]) - c(x[m:0:-1]), c(x), 2 * c(x[-1]) - c(x[-2:-m - 2:-1])], k / k.sum(), 'valid'); globals()[n] = s = CubicSpline(x, y); s.y = c.y; s.knots = c.x
def curve(*p): p = np.array(list(p), float); c = Curve(p[:, 0], p[:, 1], extrapolate=True); c.y = p[:, 1]; return c
def step(a, b, x): t = np.clip((x - a) / (b - a), 0, 1); return t ** 3 * (t * (6 * t - 15) + 10)     # no kink in the curvature, which paint would show
def smin(a, b, k): h = np.maximum(k - np.abs(a - b), 0) / k; return np.minimum(a, b) - h * h * h * k / 6

# top line along the middle of the car: roof, windscreen, bonnet
TOP = curve((-.70, 1.30), (-.36, 1.396), (-.20, 1.424), (-.066, 1.440), (.21, 1.458), (.493, 1.467), (.774, 1.469), (1.054, 1.464), (1.30, 1.446), (1.42, 1.425), (1.55, 1.380), (1.688, 1.312), (1.826, 1.238),
            (1.964, 1.161), (2.101, 1.084), (2.19, 1.036), (2.27, 1.012), (2.367, 1.002), (2.502, .984), (2.638, .957), (2.773, .921), (2.908, .873), (3.042, .812), (3.15, .748), (3.25, .67), (3.45, .45))
# half the width at the widest height, seen from above
PLAN = curve((-.80, .60), (-.60, .742), (-.40, .800), (-.20, .826), (0, .836), (.5, .841), (1.5, .841), (2.2, .839), (2.47, .836), (2.70, .818), (2.90, .785), (3.05, .742), (3.20, .67), (3.40, .52))
# how far the side leans in, by height; heights around the window line follow BELT
LEAN = curve((.10, .070), (.22, .040), (.29, .022), (.36, .021), (.418, .0055), (.430, .0015), (.55, 0), (.70, .003), (.80, .010), (.90, .018), (.928, .0215), (.938, .0275), (.955, .045), (.985, .060), (1.05, .088), (1.15, .134), (1.25, .184), (1.35, .240), (1.42, .285), (1.60, .42))
BELT = curve((-.6, 1.075), (-.1, 1.082), (.193, 1.066), (.608, 1.032), (1.015, 1.005), (1.368, .985), (1.806, .954), (2.1, .930), (2.6, .900), (3.2, .86))
# nose and tail in the middle of the car, by height
NOSE = curve((.10, 3.02), (.175, 3.17), (.215, 3.275), (.245, 3.303), (.275, 3.285), (.32, 3.268), (.40, 3.278), (.474, 3.297), (.542, 3.300), (.59, 3.290), (.625, 3.262), (.66, 3.245), (.72, 3.215), (.78, 3.170), (.90, 3.05), (1.2, 2.75))
TAIL = curve((.10, -.40), (.20, -.50), (.27, -.575), (.32, -.615), (.42, -.655), (.55, -.669), (.64, -.662), (.675, -.630), (.70, -.590), (.80, -.590), (.90, -.584), (.96, -.572), (1.02, -.548), (1.08, -.500), (1.20, -.418), (1.30, -.350), (1.40, -.284), (1.50, -.21))

# underside
FLOOR = curve((-.70, .315), (-.50, .290), (-.36, .270), (.36, .247), (2.03, .232), (2.85, .188), (3.35, .195))

# how the top and the ends curve across the car, and how round the edges are
K = dict(glass_bend=.15, bonnet_bend=.16, roof_bend=-.10, roof_crown=.115, glass_crown=.050, bonnet_crown=.070, nose_a=.20, nose_b=1.15, tail_a=.20, tail_b=1.5, narrow=.055, edge=.075, bonnet_edge=.095, nose_edge=.10, tail_edge=.10)

CURVES = ("TOP", "PLAN", "LEAN", "NOSE", "TAIL", "FLOOR")
def use(values):
    """Replaces the numbers above by fitted ones (shape.json)."""
    for n in CURVES:
        if n in values: globals()[n] = curve(*zip(globals()[n].x, values[n]))
    K.update(values.get("K", {}))
_file = pathlib.Path(__file__).with_name("shape.json")
if _file.exists() and not os.environ.get('UNFITTED'): use(json.loads(_file.read_text()))

if not os.environ.get('UNFITTED'): soften()

def arch(x, z):
    """Distance from the nearer wheel's middle, as a share of the wheel arch's radius."""
    front = np.hypot((x - WB) / .352, (z - .300) / .376); rear = np.hypot(x / .358, (z - .300) / .392); return np.minimum(front, rear)

def half_width(x, z):
    """From the middle of the car to its side."""
    h = z - (BELT(x) - 1.0) * step(.62, .90, z); s = PLAN(x) - LEAN(h) - .014 * (2 - step(.45, .75, np.abs(x)) - step(.45, .75, np.abs(x - WB)))
    s = s - K['narrow'] * (1 - step(-.35, .75, x)) * step(.92, 1.15, z)            # the glasshouse narrows towards the back
    # a fold low in the doors: the panel draws in down to it, then turns out again
    doors = step(.36, .56, x) * (1 - step(1.93, 2.09, x)); s = s - .0095 * doors * np.where(z > .418, 1 - step(.418, .66, z) ** .6, step(.345, .418, z) ** 1.3)
    for u, w in ((.299, .876), (1.149, .821)): s = s - .011 * np.exp(-((x - u) / .048) ** 2 - ((z - w) / .033) ** 2)     # hollows behind the door handles
    a = arch(x, z); return s + (.010 * (1 - step(1.115, 1.165, a)) + .007 * (1 - step(1.15, 1.75, a))) * step(.24, .32, z), h, a   # a raised rim around the wheels

def field(x, y, z):
    """Above 0 inside the car. About the distance to the surface, in metres."""
    y = np.abs(y)
    # sides
    s, h, a = half_width(x, z)
    side = (s - y) / np.sqrt(1 + ((LEAN(h + .01) - LEAN(h - .01)) / .02) ** 2)
    # top: bent back towards the sides, and falling away to them
    glass = step(1.35, 1.75, x) * (1 - step(2.6, 3.1, x)); q = K['glass_bend'] * glass + K['bonnet_bend'] * step(2.6, 3.1, x) + K['roof_bend'] * (1 - step(-.4, .3, x)); u = x + q * y * y
    crown = K['roof_crown'] * (1 - step(1.2, 1.7, x)) + K['glass_crown'] * step(1.2, 1.7, x) * (1 - step(2.1, 2.4, x)) + K['bonnet_crown'] * step(2.1, 2.4, x)
    top = TOP(u) - crown * y * y; slope = (TOP(u + .01) - TOP(u - .01)) / .02; t = (top - z) / np.sqrt(1 + slope ** 2)
    nose = NOSE(z) - K['nose_a'] * y ** 2 - K['nose_b'] * np.maximum(y - .30, 0) ** 3 / .5; ns = (NOSE(z + .01) - NOSE(z - .01)) / .02; n = (nose - x) / np.sqrt(1 + ns ** 2 + (.34 * y) ** 2)
    tail = TAIL(z) + K['tail_a'] * y ** 2 + K['tail_b'] * np.maximum(y - .35, 0) ** 3 / .5; ts = (TAIL(z + .01) - TAIL(z - .01)) / .02; r = (x - tail) / np.sqrt(1 + ts ** 2 + (.40 * y) ** 2)
    d = smin(side, t, K['edge'] + (K['bonnet_edge'] - K['edge']) * step(2.2, 2.6, x)); d = smin(d, n, K['nose_edge']); d = smin(d, r, K['tail_edge'])
    d = smin(d, z - FLOOR(x), .03)                                               # floor
    well = np.minimum((1 - a) * .365, y - .50); return smin(d, -well, .012)  # wheel arches

def build(voxel=.010):
    from skimage.measure import marching_cubes
    X, Y, Z = np.arange(-.78, 3.42, voxel, 'f4'), np.arange(-voxel * 2, .90, voxel, 'f4'), np.arange(.14, 1.50, voxel, 'f4'); V = np.empty((len(X), len(Y), len(Z)), 'f4')
    for i in range(0, len(X), 40): x, y, z = np.meshgrid(X[i:i + 40], Y, Z, indexing='ij'); V[i:i + 40] = field(x, y, z)
    v, f, _, _ = marching_cubes(V, 0); v = v * voxel + [X[0], Y[0], Z[0]]
    return v, f

def normals(v, e=.0015):
    g = np.stack([field(*(v + np.eye(3)[i] * e).T) - field(*(v - np.eye(3)[i] * e).T) for i in range(3)], 1); return -g / np.linalg.norm(g, axis=1, keepdims=True)

if __name__ == "__main__":
    v, f = build(float(sys.argv[2]) / 1000 if len(sys.argv) > 2 else .006); y = v[:, 1]
    keep = (y[f] > -1e-4).all(1); f = f[keep]; used = np.unique(f); m = np.full(len(v), -1); m[used] = np.arange(len(used)); v, f = v[used], m[f]; n = normals(v)
    np.savez(sys.argv[1], v=v.astype('f4'), f=f.astype('i4'), n=n.astype('f4'))
    print(len(v), 'points, length', round(float(np.ptp(v[:, 0])), 3), 'width', round(2 * float(v[:, 1].max()), 3), 'height', round(float(v[:, 2].max()), 3))
