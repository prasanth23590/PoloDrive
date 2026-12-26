"""Writes Tests/TripCoreTests/Fixtures/known-track.gpx: a made-up drive whose true length and speeds are known.

Positions come from Vincenty's direct formula on the WGS84 ellipsoid, which the app does not use, so the test compares two methods.
The start is a public park in Bengaluru, not anyone's home. Position noise wanders slowly by a few metres, as real GPS noise does."""
import math, pathlib, random
from datetime import datetime, timedelta, timezone

A, F = 6378137.0, 1 / 298.257223563
B = A * (1 - F)

def direct(lat, lon, heading, dist):
    a1, p1 = math.radians(heading), math.radians(lat)
    tu = (1 - F) * math.tan(p1); cu = 1 / math.hypot(1, tu); su = tu * cu
    s1 = math.atan2(tu, math.cos(a1)); sa = cu * math.sin(a1); c2a = 1 - sa * sa
    u2 = c2a * (A * A - B * B) / (B * B)
    AA = 1 + u2 / 16384 * (4096 + u2 * (-768 + u2 * (320 - 175 * u2))); BB = u2 / 1024 * (256 + u2 * (-128 + u2 * (74 - 47 * u2)))
    s = dist / (B * AA)
    for _ in range(50):
        c2m = math.cos(2 * s1 + s); ss, cs = math.sin(s), math.cos(s)
        ds = BB * ss * (c2m + BB / 4 * (cs * (-1 + 2 * c2m**2) - BB / 6 * c2m * (-3 + 4 * ss * ss) * (-3 + 4 * c2m**2)))
        s, old = dist / (B * AA) + ds, s
        if abs(s - old) < 1e-14: break
    ss, cs, c2m = math.sin(s), math.cos(s), math.cos(2 * s1 + s)
    p2 = math.atan2(su * cs + cu * ss * math.cos(a1), (1 - F) * math.hypot(sa, su * ss - cu * cs * math.cos(a1)))
    lam = math.atan2(ss * math.sin(a1), cu * cs - su * ss * math.cos(a1)); C = F / 16 * c2a * (4 + F * (4 - 3 * c2a))
    L = lam - (1 - C) * F * sa * (s + C * ss * (c2m + C * cs * (-1 + 2 * c2m**2)))
    return math.degrees(p2), lon + math.degrees(L)

# seconds, speed at the end of the stretch (m/s), turn over the stretch (degrees)
plan = [(20, 0, 0), (10, 12, 0), (60, 12, 0), (8, 5, 0), (6, 5, 90), (12, 16, 0), (90, 16, 0), (30, 16, 60), (12, 0, 0), (45, 0, 0), (15, 20, 0), (120, 20, -40),
        (10, 24, 0), (20, 24, 0), (15, 8, 0), (8, 6, -90), (60, 6, 0), (10, 14, 0), (60, 14, 200), (12, 0, 0), (20, 0, 0)]
random.seed(4)
lat, lon, heading, v, t, length = 12.9763, 77.5929, 90.0, 0.0, 0, 0.0
nx = ny = 0.0; start = datetime(2026, 1, 1, 4, 0, tzinfo=timezone.utc); rows = []
def note():
    a, b = direct(lat, lon, 0, 1), direct(lat, lon, 90, 1)
    rows.append((lat + nx * (a[0] - lat), lon + ny * (b[1] - lon), t, v))
note()
for seconds, target, turn in plan:
    v0 = v
    for i in range(seconds):
        for k in range(10):   # ten small steps a second follow the curve
            now = v0 + (target - v0) * (i + (k + .5) / 10) / seconds; heading += turn / seconds / 10
            if now > 0: lat, lon = direct(lat, lon, heading % 360, now / 10); length += now / 10
        v = v0 + (target - v0) * (i + 1) / seconds; t += 1
        nx += random.gauss(0, .15) - nx * .02; ny += random.gauss(0, .15) - ny * .02
        note()
out = ['<?xml version="1.0" encoding="UTF-8"?>', '<gpx version="1.1" creator="make_known_track.py" xmlns="http://www.topografix.com/GPX/1/1">',
       f'<metadata><desc>metres={length:.1f} seconds={t} top={max(r[3] for r in rows):.1f}</desc></metadata>', '<trk><trkseg>']
out += [f'<trkpt lat="{a:.7f}" lon="{b:.7f}"><time>{(start + timedelta(seconds=s)):%Y-%m-%dT%H:%M:%SZ}</time><extensions><speed>{x:.2f}</speed></extensions></trkpt>' for a, b, s, x in rows]
path = pathlib.Path(__file__).resolve().parents[1] / "Tests/TripCoreTests/Fixtures/known-track.gpx"
path.write_text("\n".join(out + ["</trkseg></trk></gpx>"]) + "\n"); print(out[2], len(rows), "points")
# Reference distances for GeoPointTests: 1000 m north and east in Bengaluru and Delhi.
for la, lo in ((12.9763, 77.5929), (28.6139, 77.2090)): print(la, lo, *(tuple(round(x, 9) for x in direct(la, lo, h, 1000)) for h in (0, 90, 45)))
