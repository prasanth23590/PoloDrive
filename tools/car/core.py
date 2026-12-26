"""Building blocks for the car in Blender, taken over from the bike app (KTMConnect, tools/bikes/core.py).
x forward, y left, z up, metres; the rear axle is at x=0."""
import bpy, bmesh, math
import numpy as np
from mathutils import Vector, Matrix

MATS = {}
PARENT = {}; DECALS = {}

def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    MATS.clear(); PARENT.clear(); DECALS.clear()

def mat(name, color=(.5, .5, .5), rough=.5, metal=0., coat=0., grain=0., trans=0., emit=0., alpha=1., flake=0.):
    if name in MATS: return MATS[name]
    m = bpy.data.materials.new(name); m.use_nodes = True
    nt = m.node_tree; b = nt.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*color, 1); b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal; b.inputs["Coat Weight"].default_value = coat; b.inputs["Coat Roughness"].default_value = .04
    b.inputs["Transmission Weight"].default_value = trans; b.inputs["Alpha"].default_value = alpha
    if trans: b.inputs["IOR"].default_value = 1.2
    if emit: b.inputs["Emission Color"].default_value = (*color, 1); b.inputs["Emission Strength"].default_value = emit
    if grain:   # moulded plastic, cast metal
        n = nt.nodes.new("ShaderNodeTexNoise"); n.inputs["Scale"].default_value = 900; n.inputs["Detail"].default_value = 3
        c = nt.nodes.new("ShaderNodeTexCoord"); nt.links.new(c.outputs["Object"], n.inputs["Vector"])
        u = nt.nodes.new("ShaderNodeBump"); u.inputs["Strength"].default_value = grain; u.inputs["Distance"].default_value = .0006
        nt.links.new(n.outputs["Fac"], u.inputs["Height"]); nt.links.new(u.outputs["Normal"], b.inputs["Normal"])
    MATS[name] = m; return m

def link(ob, m, smooth=None):
    bpy.context.scene.collection.objects.link(ob)
    if m is not None: ob.data.materials.append(m)
    if smooth is not None and ob.type == 'MESH':
        ob.data.polygons.foreach_set("use_smooth", [True] * len(ob.data.polygons))
        if smooth: ob.data.set_sharp_from_angle(angle=math.radians(smooth))
    return ob

def mesh(name, verts, faces, m, smooth=40):
    me = bpy.data.meshes.new(name); me.from_pydata([tuple(map(float, v)) for v in verts], [], faces); me.update()
    return link(bpy.data.objects.new(name, me), m, smooth)

def bevel(ob, w=.002, seg=2, angle=35):
    b = ob.modifiers.new("b", 'BEVEL'); b.width = w; b.segments = seg; b.limit_method = 'ANGLE'; b.angle_limit = math.radians(angle)
    return ob

def smooth_poly(p, r=.25, it=3):
    """Rounds the corners a little; points marked with a third value keep their corner."""
    pts = [(q[0], q[1], len(q) > 2) for q in p]
    for _ in range(it):
        out = []
        for i, a in enumerate(pts):
            if a[2]: out.append(a); continue
            q, n = pts[i - 1], pts[(i + 1) % len(pts)]
            out += [(a[0] + (q[0] - a[0]) * r, a[1] + (q[1] - a[1]) * r, False), (a[0] + (n[0] - a[0]) * r, a[1] + (n[1] - a[1]) * r, False)]
        pts = out
    return np.array([(q[0], q[1]) for q in pts])

def resample(p, h):
    out = []
    for i in range(len(p)):
        a, b = p[i], p[(i + 1) % len(p)]; n = max(1, int(np.hypot(*(b - a)) / h))
        out += [a + (b - a) * k / n for k in range(n)]
    out = np.array(out); keep = np.hypot(*(out - np.roll(out, 1, 0)).T) > h * .15
    return out[keep]

def fix(ob):
    bm = bmesh.new(); bm.from_mesh(ob.data); bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context='VERTS')
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces); bm.to_mesh(ob.data); bm.free(); ob.data.update()
    ob.data.polygons.foreach_set("use_smooth", [True] * len(ob.data.polygons)); ob.data.set_sharp_from_angle(angle=math.radians(50))

def plate(name, polys, y, t, m, bev=.002, round=.2, sides=(1,), res=2):
    """Flat part standing in the plane of the wheels, holes allowed. y: its middle, t: thickness."""
    if not isinstance(polys[0][0], (tuple, list, np.ndarray)): polys = [polys]
    for s in sides:
        cu = bpy.data.curves.new(name, 'CURVE'); cu.dimensions = '2D'; cu.fill_mode = 'BOTH'
        cu.extrude = max(t / 2 - bev, .0002); cu.bevel_depth = bev; cu.bevel_resolution = res; cu.offset = -bev
        for poly in polys:
            q = smooth_poly(poly, round) if round else np.array([p[:2] for p in poly])
            sp = cu.splines.new('POLY'); sp.points.add(len(q) - 1); sp.use_cyclic_u = True
            for a, b in zip(sp.points, q): a.co = (b[0], b[1], 0, 1)
        ob = link(bpy.data.objects.new(name, cu), m)
        ob.matrix_world = Matrix.Translation((0, s * y, 0)) @ Matrix(((1, 0, 0, 0), (0, 0, -1, 0), (0, 1, 0, 0), (0, 0, 0, 1)))
    return ob

def circle(c, r, n=48, a0=0): return [(c[0] + r * math.cos(a0 + 2 * math.pi * i / n), c[1] + r * math.sin(a0 + 2 * math.pi * i / n)) for i in range(n)]

def tube(name, pts, r, m, smooth=True, mirror=False, radii=None, cyclic=False, caps=True):
    for s in ((1, -1) if mirror else (1,)):
        cu = bpy.data.curves.new(name, 'CURVE'); cu.dimensions = '3D'; cu.bevel_depth = r; cu.bevel_resolution = 5; cu.use_fill_caps = caps; cu.resolution_u = 14
        sp = cu.splines.new('BEZIER' if smooth else 'POLY')
        P = sp.bezier_points if smooth else sp.points; P.add(len(pts) - 1); sp.use_cyclic_u = cyclic
        for i, (a, q) in enumerate(zip(P, pts)):
            q = (q[0], s * q[1], q[2])
            if smooth: a.co = q; a.handle_left_type = a.handle_right_type = 'AUTO'
            else: a.co = (*q, 1)
            if radii: a.radius = radii[i]
        ob = link(bpy.data.objects.new(name, cu), m)
    return ob

def cyl(name, a, b, r, m, r2=None, n=40, bev=.0015, mirror=False):
    for s in ((1, -1) if mirror else (1,)):
        A, B = Vector((a[0], s * a[1], a[2])), Vector((b[0], s * b[1], b[2])); d = B - A
        bm = bmesh.new(); bmesh.ops.create_cone(bm, cap_ends=True, segments=n, radius1=r, radius2=r if r2 is None else r2, depth=d.length)
        me = bpy.data.meshes.new(name); bm.to_mesh(me); bm.free()
        ob = link(bpy.data.objects.new(name, me), m, 35); ob.matrix_world = Matrix.Translation((A + B) / 2) @ d.to_track_quat('Z', 'Y').to_matrix().to_4x4()
        if bev: bevel(ob, bev)
    return ob

def box(name, c, size, m, rot=(0, 0, 0), bev=.003, mirror=False, seg=3):
    for s in ((1, -1) if mirror else (1,)):
        bm = bmesh.new(); bmesh.ops.create_cube(bm, size=1); bmesh.ops.scale(bm, vec=size, verts=bm.verts); me = bpy.data.meshes.new(name); bm.to_mesh(me); bm.free()
        ob = link(bpy.data.objects.new(name, me), m, 35); ob.location = (c[0], s * c[1], c[2]); ob.rotation_euler = (s * rot[0], rot[1], s * rot[2])
        if bev: bevel(ob, bev, seg)
    return ob

def revolve(name, prof, c, m, n=120, sm=40):
    """prof: (radius, y) around an axle at c=(x, z)."""
    k = len(prof); V, F = [], []
    for i in range(n):
        a = 2 * math.pi * i / n
        for r, y in prof: V.append((c[0] + r * math.cos(a), y, c[1] + r * math.sin(a)))
    for i in range(n):
        for j in range(k):
            a, b = i * k + j, i * k + (j + 1) % k; e, f = ((i + 1) % n) * k + j, ((i + 1) % n) * k + (j + 1) % k; F.append((a, e, f, b))
    ob = mesh(name, V, F, m, sm); fix(ob); return ob

def tyre(c, R, rim, width, m, kind):
    na, k = (1800, 72); A = np.linspace(0, 2 * np.pi, na, endpoint=False); u = np.linspace(-1, 1, k); hw = width / 2; H = R - rim
    crown = {'road': 1.0, 'adv': .8, 'knob': .62}[kind]
    # a carcass: from bead to bead, round over the top
    th = u * math.pi * .60; y = hw * np.sign(np.sin(th)) * np.abs(np.sin(th)) ** .92 * 1.0; prof = np.cos(th)
    rr = R - H * (1 - (prof - prof.min()) / (1 - prof.min())) ** (1.0 if kind == 'road' else 1.18)
    lat = y / hw; tread = np.abs(u) < .60
    AA, L = np.meshgrid(A, u, indexing='ij'); arc = AA * R
    def lines(v, period, w): f = np.abs((v / period) % 1 - .5) * 2; return np.clip((f - (1 - w / period)) * period / .0022, 0, 1)
    if kind == 'road':
        g = np.maximum(lines(arc + np.abs(L) * .16 + (L > 0) * .05, .105, .0055) * (np.abs(L) > .14) * (np.abs(L) < .50), lines(arc + np.abs(L) * .16 + (L > 0) * .05 + .045, .105, .0045) * (np.abs(L) > .30) * (np.abs(L) < .50)); depth = .0045
    elif kind == 'adv':
        g = np.maximum.reduce([lines(arc + np.abs(L) * .075, .062, .012) * (np.abs(L) > .05), (np.abs(np.abs(L) - .27) < .022) * 1., (np.abs(L) < .016) * 1.]); depth = .0085
    else:
        row = np.floor((L + .6) / .24); g = np.maximum(lines(arc + (row % 2) * .021, .042, .015), (np.abs(((L + .6) / .24) % 1 - .5) > .39) * 1.); depth = .011
    fade = np.clip((.61 - np.abs(L)) / .02, 0, 1) if kind != 'road' else np.clip((.54 - np.abs(L)) / .05, 0, 1)
    r = rr[None] - g * fade * depth
    if kind != 'road': r = r + (1 - g) * fade * .001
    V = np.stack([c[0] + r * np.cos(AA), np.broadcast_to(y, r.shape), c[1] + r * np.sin(AA)], 2).reshape(-1, 3)
    i, j = np.meshgrid(np.arange(na), np.arange(k - 1), indexing='ij'); a = i * k + j; b = ((i + 1) % na) * k + j
    F = np.stack([a, b, b + 1, a + 1], 2).reshape(-1, 4)
    ob = mesh("tyre", V, F.tolist(), m, 30)
    # moulded rings on the side wall
    for s in (1, -1):
        for f, w in ((.42, .0011), (.70, .0009)):
            rad = rim + H * f; yy = float(np.interp(rad, np.sort(rr[k // 2:]), np.abs(y[k // 2:])[np.argsort(rr[k // 2:])]))
            revolve("ring", [(rad - .002, s * (yy - .002)), (rad, s * (yy + w)), (rad + .002, s * (yy - .002))], c, m, 160)
    return ob

def loft(name, rings, m, smooth=30, cap=(True, True), bev=0.):
    k = len(rings[0]); V = [p for r in rings for p in r]; F = [(i * k + j, i * k + (j + 1) % k, (i + 1) * k + (j + 1) % k, (i + 1) * k + j) for i in range(len(rings) - 1) for j in range(k)]
    if cap[0]: F.append(tuple(reversed(range(k))))
    if cap[1]: F.append(tuple(range((len(rings) - 1) * k, len(rings) * k)))
    ob = mesh(name, V, F, m, smooth); fix(ob); ob.data.set_sharp_from_angle(angle=math.radians(smooth))
    return bevel(ob, bev, 2, 20) if bev else ob

def studio(cam, target, lens=85, size=(1500, 1100), samples=96, shadow=True):
    sc = bpy.context.scene; sc.render.engine = 'CYCLES'; sc.cycles.samples = samples; sc.cycles.use_denoising = True; sc.cycles.device = 'CPU'; sc.cycles.max_bounces = 7
    sc.render.resolution_x, sc.render.resolution_y = size; sc.render.film_transparent = True; sc.view_settings.view_transform = 'Khronos PBR Neutral'; sc.view_settings.exposure = .25
    w = bpy.data.worlds.new("w"); sc.world = w; w.use_nodes = True; nt = w.node_tree; bg = nt.nodes["Background"]
    g = nt.nodes.new("ShaderNodeTexGradient"); co = nt.nodes.new("ShaderNodeTexCoord"); mp = nt.nodes.new("ShaderNodeMapping"); mp.inputs["Rotation"].default_value = (0, math.radians(90), 0); ramp = nt.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].color = (.26, .26, .27, 1); ramp.color_ramp.elements[1].color = (.85, .88, .95, 1); ramp.color_ramp.elements[0].position = .35; ramp.color_ramp.elements[1].position = .9
    nt.links.new(co.outputs["Generated"], mp.inputs["Vector"]); nt.links.new(mp.outputs["Vector"], g.inputs["Vector"]); nt.links.new(g.outputs["Fac"], ramp.inputs["Fac"]); nt.links.new(ramp.outputs["Color"], bg.inputs["Color"]); bg.inputs["Strength"].default_value = .24
    def area(loc, sizexy, power, at=target, col=(1, 1, 1)):
        l = bpy.data.lights.new("a", 'AREA'); l.shape = 'RECTANGLE'; l.size, l.size_y = sizexy; l.energy = power; l.color = col; o = bpy.data.objects.new("a", l); sc.collection.objects.link(o); o.location = loc
        o.rotation_euler = (Vector(at) - Vector(loc)).to_track_quat('-Z', 'Y').to_euler(); o.visible_camera = False
    side = 1 if cam[1] > 0 else -1
    area((.7, side * .4, 3.4), (3.6, 1.2), 100); area((2.9, side * 2.7, 1.7), (.7, 2.6), 66); area((-1.9, side * 2.9, 1.5), (.9, 2.4), 56); area((-1.5, -side * 2.4, 2.2), (.6, 2.6), 95, col=(.9, .95, 1)); area((.7, side * 3.6, .35), (3.6, .9), 36); area((4.6, 0, 1.2), (2.4, 1.6), 40)
    if shadow:
        bpy.context.view_layer.update(); low = min(((ob.matrix_world @ Vector(c)).z for ob in bpy.data.objects if ob.type == 'MESH' and ob.name.startswith('tyre') for c in ob.bound_box), default=0); bpy.ops.mesh.primitive_plane_add(size=14, location=(.7, 0, low + .001)); bpy.context.object.is_shadow_catcher = True
    c = bpy.data.cameras.new("c"); c.lens = lens; o = bpy.data.objects.new("c", c); sc.collection.objects.link(o); o.location = cam; o.rotation_euler = (Vector(target) - Vector(cam)).to_track_quat('-Z', 'Y').to_euler(); sc.camera = o

def render(path):
    bpy.context.scene.render.filepath = path; bpy.context.scene.render.image_settings.file_format = 'PNG'; bpy.context.scene.render.image_settings.color_mode = 'RGBA'; bpy.ops.render.render(write_still=True)
