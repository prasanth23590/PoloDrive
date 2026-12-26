"""blender --background --factory-startup --python tools/car/preview_wheel.py -- <file> <samples>: the wheel in a piece of front wing, for a look at shape and paint."""
import sys, pathlib; sys.path.insert(0, str(pathlib.Path(__file__).parent)); sys.dont_write_bytecode = True
from core import *; from wheel import *; from paint import *
out, n = sys.argv[sys.argv.index("--") + 1:][:2]; reset(); wheel((0, 0, RADIUS), 1)
# a curved panel with a wheel arch: columns run from the arch to the outer edge
R = RADIUS + .042; A = np.linspace(math.radians(-14), math.radians(194), 120); V = []; k = 26
for a in A:
    d = np.array([math.cos(a), math.sin(a)]); far = min(.62 / max(abs(d[0]), 1e-6), (.60 if d[1] > 0 else .115) / max(abs(d[1]), 1e-6))
    for j in range(k + 2):
        if j < 2: r, y = R + (.012 if j == 0 else 0), .060 + .045 * j
        else: s = (j - 1) / k; r = R + (max(far, R + .02) - R) * s; y = .105 + .012 * math.exp(-((r - R) / .035) ** 2) - .012 * s - .30 * max(0, r * d[1] - .22) ** 2
        V.append((r * d[0], y, RADIUS + r * d[1]))
m = k + 2; F = [(i * m + j, (i + 1) * m + j, (i + 1) * m + j + 1, i * m + j + 1) for i in range(len(A) - 1) for j in range(m - 1)]
ob = mesh("wing", V, F, lapiz(), 60); fix(ob)
if ob.data.polygons[len(ob.data.polygons) // 2].normal.y < 0: ob.data.flip_normals()
liner = mat("liner", (.006, .006, .006), .9); revolve("liner", [(R + .005, .07), (R + .005, -.25), (R + .012, -.25), (R + .012, .07)], (0, RADIUS), liner, 90)
studio((1.05, 3.1, .78), (0, 0, .37), 95, (1100, 880), int(n)); render(out)
