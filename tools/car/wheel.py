"""The 16-inch "Portago" wheel with a 195/55 R16 tyre. Alloy and logo are painted black on the owner's car. Shape from Volkswagen India's brochure of January 2021, page 10."""
from core import *

RIM = 16 * .0254 / 2; WIDTH = .195; RADIUS = RIM + WIDTH * .55      # 310 mm

def materials():
    return dict(black=mat("wheel black", (.006, .006, .007), .16, coat=1.), rubber=mat("rubber", (.012, .012, .013), .62), steel=mat("disc", (.42, .42, .43), .32, 1.),
                cast=mat("caliper", (.18, .18, .19), .5, .8), dark=mat("inside", (.004, .004, .004), .8), emblem=mat("emblem", (.030, .030, .032), .30, coat=.6))

def place(obs, c, side):
    """The wheel is built around the origin with its face towards +y. All four are the same part, so the other side is turned, not mirrored."""
    M = Matrix.Translation(c) @ Matrix.Rotation(0 if side > 0 else math.pi, 4, 'Z')
    for o in obs: o.matrix_world = M @ o.matrix_world
    return obs

def emblem(r, y, m):
    """The V over the W, as raised bars inside a ring."""
    revolve("emblem ring", [(r, y), (r, y + .0012), (r * .90, y + .0012), (r * .90, y)], (0, 0), m, 72)
    def bar(a, b, w=.115):
        a, b = np.array(a) * r, np.array(b) * r; d = (b - a) / np.hypot(*(b - a)); q = np.array([-d[1], d[0]]) * w * r / 2
        plate("bar", [tuple(a + q), tuple(b + q), tuple(b - q), tuple(a - q)], -(y + .0006), .0012, m, .0002, 0, sides=(-1,), res=1)
    for s in (1, -1):
        bar((s * .36, .84), (s * .03, .12)); bar((s * .76, .50), (s * .36, -.78)); bar((s * .36, -.78), (s * .03, -.04))

def wheel(c=(0, 0, 0), side=1, spin=0.):
    before = set(bpy.data.objects); M = materials(); w = .0825; ri = RIM - .004
    t = tyre((0, 0), RADIUS, RIM, WIDTH, M["rubber"], 'road')
    # rim: a rounded edge, then a deep well
    revolve("rim", [(RIM + .011, w), (RIM + .011, w - .004), (RIM + .001, w - .009), (ri - .004, w * .45), (ri - .010, 0), (ri - .010, -w), (ri - .016, -w), (ri - .016, 0), (ri - .009, w * .55), (RIM + .002, w + .0015), (RIM + .008, w + .0025)],
            (0, 0), M["black"], 200, 35)
    face = lambda r: w - .003 - .016 * (1 - np.clip((r - .03) / (ri - .03), 0, 1)) ** 1.3     # slightly dished
    # r, face from, face to, foot from, foot to, depth: + is the clockwise side, where the step is cut
    S = [(.024, -.0045, .0030, -.0130, .0125, .030), (.060, -.0062, .0040, -.0160, .0150, .032), (.100, -.0082, .0050, -.0160, .0150, .030), (.1335, -.0100, .0060, -.0155, .0150, .027), (.1435, -.0108, .0118, -.0150, .0156, .026),
         (.175, -.0122, .0128, -.0150, .0156, .024), (ri - .002, -.0140, .0142, -.0165, .0168, .022)]
    for i in range(10):
        a = math.radians(90 + 18 + 36 * i) + spin; u = np.array([math.cos(a), math.sin(a)]); q = np.array([-u[1], u[0]]); rings = []   # clockwise as seen from outside
        for r, f0, f1, g0, g1, d in S:
            y = float(face(r)); at = lambda s, yy: (*(u * r + q * s), yy)
            P = [at(f0, y), at(f1, y), at(g1, y - .010), at(g1 * .9, y - d), at(g0 * .9, y - d), at(g0, y - .010)]
            rings.append([(p[0], p[2], p[1]) for p in P])
        loft("spoke", rings, M["black"], 25, bev=.0010)
    y = float(face(.03))
    revolve("hub", [(.0675, y - .016), (.0600, y - .0115), (.0300, y - .0075), (.0285, y - .001), (.0270, y), (.0265, y - .003), (.0010, y - .003), (.0010, y - .040), (.0700, y - .040)], (0, 0), M["black"], 120, 25)
    revolve("cap", [(.0001, y - .0012), (.0255, y - .0018), (.0262, y - .004), (.0001, y - .004)], (0, 0), M["black"], 72); emblem(.0235, y - .0018, M["emblem"])
    for i in range(5):
        a = math.radians(270 + 72 * i) + spin; x, z = .050 * math.cos(a), .050 * math.sin(a)
        revolve("seat", [(.0105, y - .008), (.0115, y - .006), (.0125, y - .008), (.0125, y - .012), (.0105, y - .012)], (x, z), M["black"], 40)
        cyl("dark", (x, y - .0100, z), (x, y - .0088, z), .0105, M["dark"], bev=0); cyl("bolt", (x, y - .012, z), (x, y - .0035, z), .0082, M["black"], n=6, bev=.0008)
    revolve("disc", [(.128, .012), (.128, .002), (.060, .002), (.060, .012)], (0, 0), M["steel"], 120); revolve("bell", [(.062, .016), (.066, .012), (.066, .0), (.0, .0), (.0, .016)], (0, 0), M["cast"], 80)
    box("caliper", (.112, .004, .030), (.052, .050, .105), M["cast"], bev=.010); revolve("barrel", [(ri - .020, -.02), (.02, -.03), (.02, -.05), (ri - .020, -.05)], (0, 0), M["dark"], 80)
    return place([o for o in bpy.data.objects if o not in before], c, side)
