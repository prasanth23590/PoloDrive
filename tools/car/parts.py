"""Everything on and behind the body: python3 parts.py <out.npz> [voxel in mm]. Writes the body with its regions, and the parts as meshes, for polo.py.

A region (window, lamp, grille, seam) is an outline drawn from one side. Each body point stores how far inside the outline it lies, so the edges stay sharp
however coarse the mesh is. Outlines were traced on the photos and projected on the shape."""
import json, pathlib, sys
import numpy as np
from shape import *

# --- outlines, right half mirrored to the left -------------------------------------------------------------------
# side: (x, z). front, rear: (y, z). nose corner: (|y| - x + 2.9, z). tail corner: (|y| + x + .5, z). Both run around the corner of the car.
DLO = [(0, 1.152), (.033, 1.118), (.105, 1.088), (.193, 1.066), (.608, 1.032), (1.015, 1.005), (1.368, .985), (1.565, .971), (1.806, .950), (1.97, .930), (2.055, .924), (2.105, .934), (2.128, .955), (2.083, .987), (1.971, 1.054), (1.832, 1.136),
       (1.694, 1.211), (1.567, 1.272), (1.428, 1.325), (1.23, 1.365), (1.013, 1.386), (.872, 1.390), (.589, 1.385), (.318, 1.368), (.215, 1.342), (.097, 1.254), (.008, 1.166)]
BAR = [(.170, 1.06), (.334, 1.38)]; B1 = [(.925, 1.0), (.919, 1.40)]; B2 = [(1.098, .98), (1.026, 1.40)]; TRI = [(1.80, .93), (1.785, 1.18)]
SCREEN = [(-.1, 1.402), (.30, 1.398), (.47, 1.386), (.535, 1.362), (.672, 1.045), (.650, 1.028), (.34, 1.034), (-.1, 1.040)]
BACK = [(-.1, 1.080), (.30, 1.078), (.585, 1.070), (.607, 1.085), (.604, 1.18), (.575, 1.30), (.50, 1.372), (-.1, 1.385)]
HEAD = [(.872, .787), (.80, .797), (.716, .797), (.546, .785), (.347, .754), (.232, .724), (.142, .646), (.150, .640), (.239, .609), (.464, .616), (.773, .635), (.800, .650), (.823, .697), (.860, .760)]
TAILLAMP = [(.522, 1.016), (.614, 1.027), (.970, 1.012), (.978, 1.000), (.969, .924), (.884, .782), (.868, .772), (.560, .771), (.478, .775), (.470, .783), (.480, .88)]
GRILLE = [(-.1, .742), (.30, .740), (.445, .733), (.470, .700), (.428, .660), (-.1, .662)]
STRIP = [(-.1, .658), (.430, .656), (.424, .647), (-.1, .648)]
LOWER = [(-.1, .431), (.375, .431), (.397, .424), (.556, .287), (.545, .279), (-.1, .280)]
FOG = [(.660, .446), (.255, .443), (.165, .437), (.450, .283), (.480, .280), (.800, .283), (.810, .292), (.729, .369)]
FOGLAMP = [(.655, .430), (.598, .436), (.300, .432), (.270, .420), (.262, .380), (.290, .374), (.655, .374), (.690, .390)]
REFLECTOR = [(.459, .364), (.744, .360), (.742, .332), (.445, .337)]
RECESS = [(-.1, .642), (.30, .640), (.435, .602), (.43, .50), (.33, .462), (-.1, .462)]
DIFFUSER = [(-.1, .412), (.25, .402), (.37, .388), (.47, .338), (1.2, .318), (1.2, 0), (-.1, 0)]
SEAMS = dict(side=[[(1.018, 1.01), (1.035, .90), (1.048, .736), (1.045, .50), (1.036, .327)], [(.178, 1.075), (.150, 1.03), (.133, .985), (.136, .93), (.156, .858), (.235, .708), (.358, .544), (.431, .407), (.48, .356), (.555, .337), (1.036, .327), (2.030, .306)],
                   [(2.030, .306), (2.047, .454), (2.049, .724), (2.03, .86), (2.005, .930)], [(2.84, .640), (2.78, .634), (2.70, .634)], [(-.36, .770), (-.316, .758), (-.22, .706), (-.10, .640)]],
             top=[[(2.139, .656), (2.354, .657), (2.641, .687), (2.829, .681), (2.93, .664)], [(2.972, .624), (3.07, .523), (3.112, .455), (3.150, .147), (3.156, 0)]],
             rear=[[(.612, 1.345), (.638, 1.20), (.640, 1.07), (.545, 1.035), (.505, 1.018), (.490, .88), (.486, .78), (.480, .725), (.462, .706), (.42, .702), (-.1, .702)]])

# --- traced outlines replace the first guesses above ----------------------------------------------------------------
_file = pathlib.Path(__file__).with_name("outlines.json"); LOGO_F, LOGO_R, PLATE_F, PLATE_R = .695, .938, .527, .537; LINE = [(-.1, .446), (.24, .446), (.23, .436), (-.1, .436)]; FLAP = (-.160, .912, .078); TOW = (.484, .491, .026); HANDLES = [(.313, .906, .095), (1.148, .857, .095)]
BOWLS = [(.665, .713, .054), (.395, .702, .037)]; FOOT = ([(.80, .652), (.60, .650), (.42, .650), (.30, .668), (.19, .655)], [(.78, .642), (.60, .634), (.42, .626), (.28, .622), (.17, .642)]); BROW = ([(.855, .780), (.716, .789), (.546, .777), (.347, .746), (.24, .718)], [(.850, .764), (.716, .774), (.546, .763), (.347, .733), (.25, .703)])
TAIL_BAR = [(.52, .87), (.80, .87), (.80, .85), (.52, .85)]; TAIL_FOOT = [(.50, .81), (.75, .80), (.75, .785), (.55, .785)]; TAIL_SPLIT = [(.80, 1.01), (.78, .85), (.86, .78)]
if _file.exists():
    o = json.loads(_file.read_text()); mid = lambda z: (-.1, z); HEAD, FOG, FOGLAMP, TAILLAMP, DLO, BAR, B1, B2, TRI, REFLECTOR, TAIL_BAR, TAIL_FOOT, TAIL_SPLIT = [o[k] for k in "HEAD FOG FOGLAMP TAILLAMP DLO BAR B1 B2 TRI REFLECTOR TAIL_BAR TAIL_FOOT TAIL_SPLIT".split()]
    g = o['GRILLE_PTS']; GRILLE = [mid(g[11][1]), g[10], g[0], g[1], g[3], mid(g[12][1] + .004)]; STRIP = [mid(g[12][1] + .005), g[3], g[1], (g[6][0], g[6][1]), g[4], mid(g[12][1] - .005)]
    l = o['LOWER']; LOWER = [mid(l[5][1]), l[4], l[3], l[2], l[1], l[0], l[7], mid(l[6][1])]; l = o['LINE']; LINE = [mid(l[1][1]), l[0], l[3], mid(l[2][1])]
    s = o['SCREEN']; SCREEN = [mid(s[6][1]), s[0], s[1], s[2], s[3], s[4], mid(s[5][1])]; b = o['BACK']; BACK = [mid(b[0][1] + .002), b[0], b[1], b[2], b[3], (b[3][0] - .045, b[3][1] + .115), (b[3][0] - .10, 1.372), mid(1.385)]
    r = o['RECESS']; RECESS = [mid(r[0][1]), r[0], r[1], r[2], r[3], r[4], mid(r[4][1])]; d = o['DIFFUSER']; DIFFUSER = [mid(d[0][1])] + d + [(1.2, d[-1][1] - .008), (1.2, 0), (-.1, 0)]
    a = max(o['HEAD'], key=lambda p: p[0]); w = np.array(o['BOWLS']); size = lambda q: float(np.hypot((q[2][0] - q[1][0]) / 2 / np.sqrt(2) * .5, 0) + (q[3][1] - q[4][1]) / 4); BOWLS = [(*w[0], size(w[:5])), (*w[5], size(w[5:]))]; FOOT = (o['FOOT_TOP'], o['FOOT_LOW']); top = np.array(o['HEAD'])[1:8]; BROW = (np.stack([top[:, 0], top[:, 1] - .003], 1), o['BROW_LOW'])
    f = o['FLAP']; FLAP = (f[0][0], f[0][1], (f[1][0] - f[0][0] + f[2][1] - f[0][1]) / 2); t = o['TOW']; TOW = (*t[0], abs(t[1][0] - t[0][0])); HANDLES = [((h[0][0] + h[1][0]) / 2, (h[0][1] + h[1][1]) / 2, (h[1][0] - h[0][0]) / 2) for h in (o['HANDLE_R'], o['HANDLE_F'])]; LOGO_F, LOGO_R = o['LOGOS'][0][1], o['LOGOS'][1][1]; PLATE_R = float(np.mean([p[1] for p in o['PLATE_REAR']]))
    low = [o['DOOR_REAR'][-1], o['DOOR_MID'][-1], o['DOOR_FRONT'][-1]]; gate = [p for p in o['GATE']][::-1]
    SEAMS = dict(side=[o['DOOR_MID'], o['DOOR_REAR'] + low[1:], o['DOOR_FRONT'][::-1], o['NOSE_SEAM'], o['REAR_SEAM']], top=[o['BONNET']], front=[[(g[0][0] + .012, g[0][1] + .006), (g[10][0], g[10][1] + .006), (-.02, g[11][1] + .006)]], rear=[gate + [mid(gate[-1][1])], [(b[1][0] - .012, b[1][1] - .012), (b[1][0] - .035, b[1][1] - .030), (.545, 1.012)]])

def inside(u, v, poly):
    """Distance to an outline: above 0 inside."""
    P = np.array(poly, float); d = np.full(u.shape, 1e9); s = np.zeros(u.shape, bool)
    for a, b in zip(P, np.roll(P, -1, 0)):
        e = b - a; t = np.clip(((u - a[0]) * e[0] + (v - a[1]) * e[1]) / max(e @ e, 1e-12), 0, 1); d = np.minimum(d, np.hypot(u - a[0] - t * e[0], v - a[1] - t * e[1]))
        c = (a[1] > v) != (b[1] > v); s ^= c & (u < (b[0] - a[0]) * (v - a[1]) / (b[1] - a[1] + 1e-15) + a[0])
    return np.where(s, d, -d)
def along(u, v, line):
    P = np.array(line, float); d = np.full(u.shape, 1e9)
    for a, b in zip(P, P[1:]): e = b - a; t = np.clip(((u - a[0]) * e[0] + (v - a[1]) * e[1]) / (e @ e), 0, 1); d = np.minimum(d, np.hypot(u - a[0] - t * e[0], v - a[1] - t * e[1]))
    return d
def beside(x, z, L, s):
    """Distance from a slanting line, above 0 on the side s (-1 behind it, 1 in front)."""
    k = (L[1][0] - L[0][0]) / (L[1][1] - L[0][1]); return s * (x - L[0][0] - (z - L[0][1]) * k) / np.sqrt(1 + k * k)
def smooth(poly, it=2, r=.22):
    P = np.array(poly, float)
    for _ in range(it): A, C = np.roll(P, 1, 0), np.roll(P, -1, 0); P = np.stack([P + (A - P) * r, P + (C - P) * r], 1).reshape(-1, 2)
    return P

def regions(v):
    """Signed distances for every point of the body (left half)."""
    x, y, z = v.T; out = {}; far = -1.
    side = (y > .45) & (x > -.4) & (x < 2.35); nose, tail = x > 2.55, x < .15; a, b = y - x + 2.9, y + x + .5
    only = lambda ok, d: np.where(ok, d, far)
    dlo = inside(x, z, smooth(DLO, 1)); pillars = np.minimum.reduce([along(x, z, BAR) - .020, np.maximum(beside(x, z, B1, -1), beside(x, z, B2, 1)), along(x, z, TRI) - .011])
    panes = only(side, np.minimum(dlo - .014, pillars)); screen = only((x > 1.25) & (x < 2.4) & (z > .98), inside(y, z, smooth(SCREEN))); back = only(tail & (z > .98), inside(y, z, smooth(BACK)))
    out['glass'] = np.maximum.reduce([panes, screen - .022, back - .026])
    sill = only((x > .30) & (x < 2.15), .272 - z); lip = only(x > 2.5, .222 - z); diff = only(x < -.12, inside(y, z, DIFFUSER))
    cowl = only((x > 1.9) & (x < 2.4) & (z > .95) & (y < .67), np.minimum(1.047 - z, .012 + x - 2.205 + .15 * y * y))
    out['black'] = np.maximum.reduce([only(side, dlo), screen, back, sill, lip, diff, cowl])
    out['head'] = only(nose, inside(a, z, smooth(HEAD, 1, .15))); fog = only(nose, inside(a, z, smooth(FOG, 1, .12)))
    low = only(nose, inside(y, z, smooth(LOWER, 1, .12))); gr = only(nose, inside(y, z, smooth(GRILLE, 1, .08))); out['open'] = np.maximum.reduce([fog, low, gr]) - .004; out['black'] = np.maximum.reduce([out['black'], out['open'] + .008, only(nose, inside(y, z, LINE))])
    out['strip'] = only(nose, inside(y, z, STRIP)); out['tail'] = only(tail, inside(b, z, smooth(TAILLAMP, 1, .15))); out['reflector'] = only(tail, inside(b, z, REFLECTOR))
    return out

# --- points on the surface ----------------------------------------------------------------------------------------
def surface(kind, u, z, deep=0.):
    """Where the line through (u, z) of an outline meets the body, moved `deep` metres inwards along that line."""
    u, z = np.broadcast_arrays(np.asarray(u, float), np.asarray(z, float)); o, q = np.zeros_like(u), np.ones_like(u); h = np.sqrt(.5)
    O, D = dict(front=((o + 3.6, u, z), (-q, o, o)), rear=((o - 1.1, u, z), (q, o, o)), side=((u, o + 1.2, z), (o, -q, o)), top=((u, z, o + 1.7), (o, o, -q)),
                nose=((o + 3.8, u + .9, z), (-q * h, -q * h, o)), tail=((o - 1.1, u + .6, z), (q * h, -q * h, o)))[kind]
    O, D = np.stack(O, -1), np.stack(D, -1); lo, hi = np.zeros(u.shape), np.full(u.shape, np.nan)
    for t in np.arange(0, 1.9, .01):
        f = field(*np.moveaxis(O + D * t, -1, 0)); new = np.isnan(hi) & (f > 0); hi = np.where(new, t, hi); lo = np.where(np.isnan(hi), t, lo)
    hi = np.where(np.isnan(hi), 1.0, hi)
    for _ in range(18): m = (lo + hi) / 2; ok = field(*np.moveaxis(O + D * m[..., None], -1, 0)) > 0; hi = np.where(ok, m, hi); lo = np.where(ok, lo, m)
    return O + D * (hi + deep)[..., None]

def ribbon(name, kind, line, w=.0040, mirror=True, closed=False, curl=2):
    """A gap between two panels, as a thin dark line lying on the body."""
    P = np.array(line, float)
    if closed: P = np.vstack([P, P[:1]])
    for _ in range(0 if closed else curl): P = np.vstack([P[:1], np.stack([P[:-1] * .75 + P[1:] * .25, P[:-1] * .25 + P[1:] * .75], 1).reshape(-1, 2), P[-1:]])
    s = np.r_[0, np.cumsum(np.hypot(*np.diff(P, axis=0).T))]; t = np.linspace(0, s[-1], max(8, int(s[-1] / .008))); P = np.stack([np.interp(t, s, P[:, i]) for i in (0, 1)], 1); T = np.gradient(P, axis=0); T /= np.hypot(*T.T)[:, None]; Q = np.stack([-T[:, 1], T[:, 0]], 1) * w / 2
    sheet(name, 'gap', np.stack([surface(kind, *(P - Q).T, -.0007), surface(kind, *(P + Q).T, -.0007)]), mirror)

MESHES = []
def add(name, material, v, f, mirror=True, smooth=True):
    v = np.asarray(v, 'f4').reshape(-1, 3); f = [tuple(int(i) for i in q) for q in f]; MESHES.append((name, material, v, f, smooth))
    if mirror: MESHES.append((name, material, v * [1, -1, 1], [q[::-1] for q in f], smooth))
def sheet(name, material, G, mirror=True, closed=False, smooth=True):
    """A grid of points, rows by columns."""
    n, m = G.shape[:2]; f = [(i * m + j, i * m + (j + 1) % m, (i + 1) * m + (j + 1) % m, (i + 1) * m + j) for i in range(n - 1) for j in range(m if closed else m - 1)]; add(name, material, G.reshape(-1, 3), f, mirror, smooth)
def resample(P, n):
    P = np.vstack([P, P[:1]]); s = np.r_[0, np.cumsum(np.hypot(*np.diff(P, axis=0).T))]; t = np.linspace(0, s[-1], n, endpoint=False); return np.stack([np.interp(t, s, P[:, i]) for i in (0, 1)], 1)
def well(name, kind, poly, depth, material, floor=None, grow=.003):
    """The walls and the floor of an opening."""
    P = resample(np.asarray(poly, float), 140); c = P.mean(0); Q = P + (P - c) / np.maximum(np.hypot(*(P - c).T), .02)[:, None] * grow
    A, B = surface(kind, *Q.T, .001), surface(kind, *Q.T, depth); sheet(name, material, np.stack([A, B]), closed=True)
    rings = [B] + [surface(kind, *(c + (Q - c) * k).T, depth) for k in (.75, .5, .25, .01)]; sheet(name, floor or material, np.stack(rings), closed=True)
def tube(P, r, n=10):
    P = np.asarray(P, float); T = np.gradient(P, axis=0); T /= np.linalg.norm(T, axis=1, keepdims=True); up = np.array([0, 0, 1.]) if abs(T[0][2]) < .9 else np.array([1., 0, 0])
    A = np.cross(T, up); A /= np.linalg.norm(A, axis=1, keepdims=True); B = np.cross(T, A); a = np.linspace(0, 2 * np.pi, n, endpoint=False); r = np.broadcast_to(r, len(P))
    return P[:, None] + (A[:, None] * np.cos(a)[None, :, None] + B[:, None] * np.sin(a)[None, :, None]) * r[:, None, None]
def blob(c, s, p=2.6, n=28, m=44):
    """A rounded box: centre, half sizes, squareness."""
    t, a = np.linspace(-np.pi / 2, np.pi / 2, n), np.linspace(0, 2 * np.pi, m, endpoint=False); g = lambda w: np.sign(w) * np.abs(w) ** (2 / p)
    return np.stack([c[0] + s[0] * np.outer(g(np.cos(t)), g(np.cos(a))), c[1] + s[1] * np.outer(g(np.cos(t)), g(np.sin(a))), c[2] + s[2] * np.outer(g(np.sin(t)), np.ones(m))], -1)

def honeycomb(name, kind, poly, w=.060, h=.0285, bar=.0036, depth=.016, u0=0.):
    """Flat hexagons, as in the grille: every edge is a thin bar standing on the surface behind the opening."""
    P = np.asarray(poly, float); lo, hi = P.min(0) - w, P.max(0) + h; edges = set(); s = w * .30
    for i in range(int((hi[0] - lo[0]) / (w * .74)) + 2):
        for j in range(int((hi[1] - lo[1]) / h) + 2):
            c = (u0 + (i + round((lo[0] - u0) / (w * .74))) * w * .74, lo[1] + (j + ((i + round((lo[0] - u0) / (w * .74))) % 2) / 2) * h)
            k = [(c[0] + dx, c[1] + dz) for dx, dz in ((-w / 2, 0), (-w / 2 + s * .8, h / 2), (w / 2 - s * .8, h / 2), (w / 2, 0), (w / 2 - s * .8, -h / 2), (-w / 2 + s * .8, -h / 2))]
            for a, b in zip(k, k[1:] + k[:1]): edges.add(tuple(sorted((tuple(np.round(a, 4)), tuple(np.round(b, 4))))))
    E = np.array(sorted(edges)); mid = E.mean(1); E = E[inside(mid[:, 0], mid[:, 1], poly) > -.012]
    if not len(E): return
    d = E[:, 1] - E[:, 0]; q = np.stack([-d[:, 1], d[:, 0]], 1) / np.hypot(*d.T)[:, None] * bar / 2; C = np.stack([E[:, 0] - q, E[:, 0] + q, E[:, 1] + q, E[:, 1] - q], 1)
    top, low = surface(kind, C[..., 0], C[..., 1], depth), surface(kind, C[..., 0], C[..., 1], depth + .016); V = np.concatenate([top, low], 1).reshape(-1, 3)
    F = [tuple(8 * i + k for k in q) for i in range(len(E)) for q in ((0, 1, 2, 3), (0, 4, 5, 1), (1, 5, 6, 2), (2, 6, 7, 3), (3, 7, 4, 0))]; add(name, 'mesh', V, F, smooth=False)

def build_parts():
    # openings
    well('grille', 'front', smooth(GRILLE, 1, .08), .060, 'hole'); honeycomb('grille', 'front', [(0 if u < 0 else u, z) for u, z in GRILLE])
    well('lower', 'front', smooth(LOWER, 1, .12), .070, 'hole'); honeycomb('lower', 'front', [(0 if u < 0 else u, z) for u, z in LOWER], .066, .033)
    well('fog', 'nose', smooth(FOG, 1, .12), .055, 'hole'); honeycomb('fog', 'nose', [(.62, .368), (.33, .368), (.46, .283), (.80, .283)], .090, .033, u0=.5)
    # lamps: a dark tray with two bowls, a bright brow and a bright foot
    well('head', 'nose', smooth(HEAD, 1, .15), .085, 'tray')
    def bowl(u, z, r, kind='nose', deep=.050, mat='chrome'):
        t, a = np.linspace(0, 1, 12), np.linspace(0, 2 * np.pi, 48, endpoint=False); k = np.sqrt(2) if kind == 'nose' else 1
        G = np.stack([surface(kind, u + r * q * np.cos(a) * k, z + r * q * np.sin(a), .018 + deep * (1 - q * q)) for q in t]); sheet('bowl', mat, G, closed=True)
        c = surface(kind, np.array([u]), np.array([z]), .030)[0]; sheet('bulb', 'bulb', blob(c, (.011, .011, .011), 2), closed=True); R = surface(kind, u + r * 1.03 * np.cos(a) * k, z + r * 1.03 * np.sin(a), .017); sheet('ring', 'chrome', tube(np.vstack([R, R[:1]]), .0028, 6), closed=True)
    [bowl(*b) for b in BOWLS]
    foot = [np.array(p) for p in FOOT]; q = np.linspace(0, 1, 30)
    line = lambda L: np.stack([np.interp(q, np.linspace(0, 1, len(L)), L[:, i]) for i in (0, 1)], 1)
    sheet('foot', 'silver', np.stack([surface('nose', *line(foot[0]).T, .016), surface('nose', *line(foot[1]).T, .005)]))
    brow = [np.array(p) for p in BROW]
    sheet('brow', 'silver', np.stack([surface('nose', *line(brow[0]).T, .004), surface('nose', *line(brow[1]).T, .014)]))
    well('foglamp', 'nose', smooth(FOGLAMP, 2), .040, 'chrome'); P = resample(smooth(FOGLAMP, 2), 90); c = P.mean(0); sheet('fogglass', 'clear', np.stack([surface('nose', *(c + (P - c) * k).T, .010 - .004 * (1 - k)) for k in (1, .7, .4, .01)]), closed=True); fx, fz = np.mean(FOGLAMP, 0); bowl(fx - .10, fz, .022, deep=.018); bowl(fx + .10, fz, .020, deep=.018)
    well('tail', 'tail', smooth(TAILLAMP, 1, .15), .045, 'tailtray')
    def patch(name, mat, P, deep): P = np.array(P, float); n = 24; q = np.linspace(0, 1, n)[:, None]; sheet(name, mat, np.stack([surface('tail', *(P[0] + (P[1] - P[0]) * q).T, deep), surface('tail', *(P[3] + (P[2] - P[3]) * q).T, deep)]))
    patch('tail bar', 'redlight', TAIL_BAR, .012); patch('tail foot', 'silver', TAIL_FOOT, .010); c = np.mean(TAILLAMP, 0); P = resample(np.array(TAILLAMP), 90); sheet('tail ring', 'tailtray', tube(surface('tail', *(c + (P - c) * .80).T, .016), .004, 6), closed=False)
    t = np.linspace(0, 1, 24); L = np.array(TAIL_SPLIT); sheet('tail split', 'hole', tube(surface('tail', *np.stack([np.interp(t, [0, .6, 1], L[:, i]) for i in (0, 1)]), .012), .0028, 6))
    # gaps between the panels
    for l in SEAMS['side']: ribbon('gap', 'side', l)
    for l in SEAMS['top']: ribbon('gap', 'top', l)
    for l in SEAMS['rear']: ribbon('gap', 'rear', l)
    for l in SEAMS.get('front', []): ribbon('gap', 'front', l)
    a = np.linspace(0, 2 * np.pi, 80, endpoint=False); before = len(MESHES); ribbon('flap', 'side', np.stack([FLAP[0] + FLAP[2] * np.cos(a), FLAP[1] + FLAP[2] * np.sin(a)], 1), .003, True, True); del MESHES[before]   # only on the right
    ribbon('tow', 'front', np.stack([TOW[0] + TOW[2] * np.cos(a), TOW[1] + TOW[2] * np.sin(a)], 1), .0022, True, True); del MESHES[-2]
    # logos: ring and letters, standing on the grille and on the tailgate
    def logo(kind, z0, r, deep, mat):
        a = np.linspace(0, 2 * np.pi, 97); base = float(surface(kind, np.array([0.]), np.array([z0]), deep)[0][0]); s = 1 if kind == 'front' else -1; slope = .30 if kind == 'front' else -.10
        at = lambda u, w, h: np.stack([base + s * h - w * slope * 1., u * 1., z0 + w], -1); disc = [np.stack([at(r * k * np.cos(a[:-1]), r * k * np.sin(a[:-1]), .006 * np.ones(96)) for k in (1, .01)])]
        sheet('logo back', 'hole', disc[0], False, True); R = at(r * .95 * np.cos(a), r * .95 * np.sin(a), .010 * np.ones(97)); sheet('logo', mat, tube(R, r * .062, 10), False, True)
        for m in (1, -1):
            for A, B in (((.37, .83), (.02, .10)), ((.78, .46), (.38, -.79)), ((.38, -.79), (.02, -.06))):
                A, B = np.array(A) * r, np.array(B) * r; d = (B - A) / np.hypot(*(B - A)); n = np.array([-d[1], d[0]]) * r * .068; K = [A + n, B + n, B - n, A - n]; V = [at(np.array(m * k[0]), np.array(k[1]), np.array(h)) for h in (.013, .005) for k in K]
                add('letter', mat, V, [(0, 1, 2, 3), (0, 4, 5, 1), (1, 5, 6, 2), (2, 6, 7, 3), (3, 7, 4, 0)], False, False)
    logo('front', LOGO_F, .0590, -.006, 'logo'); logo('rear', LOGO_R, .0500, -.002, 'logo')
    # plates, left blank
    for kind, z0 in (('front', PLATE_F), ('rear', PLATE_R)):
        u, w = np.meshgrid(np.linspace(-.25, .25, 17), np.linspace(-.058, .058, 5)); s = 1 if kind == 'front' else -1; on = s * surface(kind, np.abs(u), z0 + w)[..., 0]
        lean = np.polyfit(w[:, 8], on[:, 8], 1)[0]; bent = on[2, 8] + lean * w + .55 * (on[2] - on[2, 8])[None]; x = s * (bent + (on - bent).max() + .004)     # leans and bends with the body, touching it
        for gu, gw, m, h in ((1, 1, 'platerim', 0), (.985, .92, 'plate', .0015)):     # the white field lies in the plane of its frame
            X = s * (on[2, 8] + lean * w * gw + .55 * (on[2] - on[2, 8])[None] + (on - bent).max() + .004) + s * h; sheet('plate', m, np.stack([X, u * gu, z0 + w * gw], -1), False)
    # handles
    for x0, z0, w in HANDLES:
        X = np.linspace(-w, w, 24); S = surface('side', x0 + X, np.full(24, z0 - .025 * X), 0); S[:, 1] = np.interp(X, [-w, w], S[[0, -1], 1]) - .004 + .021 * (1 - (np.abs(X) / w) ** 4); r = .0135 * (1 - .35 * (np.abs(X) / w) ** 3); G = tube(S, r, 14); G[..., 1] = S[:, None, 1] + (G[..., 1] - S[:, None, 1]) * .7; sheet('handle', 'paint', G, closed=True)
    # mirrors
    G = blob((1.872, .955, 1.012), (.062, .112, .066), 2.7); G[..., 0] += (G[..., 1] - .955) * -.18; G[..., 2] += np.maximum(0, G[..., 0] - 1.872) * -.25; sheet('mirror', 'gloss', G, closed=True); sheet('foot', 'gloss', tube([(1.905, .770, .945), (1.90, .82, .950), (1.885, .875, .962), (1.875, .90, .975)], (.030, .024, .022, .024), 14), closed=True)
    # roof spoiler: a wedge that carries the roof line on over the window. Seen from above it curves forward to the sides
    u = np.r_[np.linspace(0, .47, 40), np.linspace(.48, .535, 14)]; rows = []
    for y in u:
        e = np.clip((y - .47) / .065, 0, 1); trail = -.418 + .90 * y * y + .05 * e ** 2; lead = trail + .150 + .03 * e; z = 1.428 - .125 * y * y - .012 * e ** 2; k = 1 - .25 * e ** 3
        L = [(lead + .10, z - .012), (lead, z + .001), (trail + .06, z + .002), (trail + .008, z), (trail, z - .006), (trail + .002, z - .016 * k), (trail + .05, z - .040 * k), (trail + .14, z - .078 * k), (lead + .10, z - .080 * k)]; L = np.array(L)
        t = np.linspace(0, len(L), 60, endpoint=False); P = np.vstack([L, L[:1]]); rows.append(np.stack([np.interp(t, np.arange(len(P)), P[:, 0]), np.full(60, y), np.interp(t, np.arange(len(P)), P[:, 1])], 1))
    c = rows[-1].mean(0); rows += [c + (rows[-1] - c) * [k, 1, k] + [0, (1 - k) * .006, 0] for k in (.8, .4, .01)]
    sheet('spoiler', 'gloss', np.stack(rows), closed=True)
    # aerial, wipers
    sheet('aerial', 'rubber', tube([(-.10, 0, 1.43), (-.125, 0, 1.455), (-.165, 0, 1.50), (-.27, 0, 1.615)], (.016, .009, .0035, .0025), 8), False, True)
    for a, b in (((.52, 1.045), (.02, 1.078)), ((-.10, 1.045), (-.52, 1.090))): t = np.linspace(0, 1, 16); S = surface('front', a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, -.008); sheet('wiper', 'rubber', tube(S, .0055, 6), False, True)
    t = np.linspace(0, 1, 16); sheet('wiper', 'rubber', tube(surface('rear', .02 - .36 * t, 1.098 - .012 * t, -.010), .006, 6), False, True)
    # inside: seats, dashboard, steering wheel on the right
    for x0, y0 in ((1.16, .36), (.30, .36)):
        sheet('seat', 'seat', blob((x0 - .10, y0, .86), (.075, .235, .33), 3.2), closed=True); sheet('headrest', 'seat', blob((x0 - .17, y0, 1.235), (.045, .125, .080), 3), closed=True); sheet('cushion', 'seat', blob((x0 + .18, y0, .58), (.27, .24, .09), 3), closed=True)
    sheet('dash', 'seat', blob((1.93, 0, .88), (.22, .70, .105), 4), False, True); a = np.linspace(0, 2 * np.pi, 49); sheet('wheel', 'seat', tube(np.stack([1.60 + .07 * np.sin(a), -.36 + .18 * np.cos(a), .955 + .165 * np.sin(a)], 1), .016, 10), False, True)
    sheet('floor', 'hole', np.array([[(-.45, -.70, .42), (-.45, .70, .42)], [(2.6, -.70, .42), (2.6, .70, .42)]]), False)

if __name__ == "__main__":
    v, f = build(float(sys.argv[2]) / 1000 if len(sys.argv) > 2 else .006); y = v[:, 1]; f = f[(y[f] > -1e-4).all(1)]; used = np.unique(f); m = np.full(len(v), -1); m[used] = np.arange(len(used)); v, f = v[used], m[f]
    data = dict(v=v.astype('f4'), f=f.astype('i4'), n=normals(v).astype('f4')); data |= {'r_' + k: d.astype('f4') for k, d in regions(v).items()}; build_parts()
    for i, (name, material, V, F, sm) in enumerate(MESHES): data |= {f'p{i:03}_name': np.array([name, material, str(int(sm))]), f'p{i:03}_v': V, f'p{i:03}_n': np.array([len(q) for q in F], 'i4'), f'p{i:03}_f': np.concatenate([np.array(q, 'i4') for q in F])}
    np.savez(sys.argv[1], **data); print(len(v), 'body points,', len(MESHES), 'parts')
