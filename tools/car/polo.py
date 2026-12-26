"""blender --background --factory-startup --python polo.py -- <parts.npz> <out.png> <view> <samples> [percent] [clay] [dark]: loads what parts.py made, adds materials, wheels and light, renders.

With the view `turn`: ... -- <parts.npz> <folder> turn <samples> <percent> <first> <last> <count> [dark] writes the frames of a full turn, and skips those that exist."""
import sys, pathlib; sys.path.insert(0, str(pathlib.Path(__file__).parent)); sys.dont_write_bytecode = True
from core import *; from wheel import wheel, RADIUS; from paint import lapiz, srgb

VIEWS = dict(hero=((7.62, -5.30, 1.55), (1.31, 0, .64), 74, (1500, 1000)), side=((1.32, -14, 1.0), (1.32, 0, .72), 104, (1500, 640)), top=((1.31, 0, 16), (1.31, 0, 0), 128, (700, 1400)), rear=((-5.2, -5.5, 1.75), (1.28, 0, .64), 76, (1500, 1000)), face=((7.6, -1.6, .95), (3.0, 0, .55), 120, (1500, 900)))

def body_material(name, base):
    """The paint, and over it the regions of parts.py. Glass and openings let you see through."""
    m = base.copy(); m.name = name; nt = m.node_tree; N, K = nt.nodes.new, nt.links.new; out = nt.nodes["Material Output"]; last = nt.nodes["Principled BSDF"].outputs[0]
    def mask(attr, soft=.0007):
        a = N("ShaderNodeAttribute"); a.attribute_name = "r_" + attr; r = N("ShaderNodeMapRange"); r.inputs[1].default_value = -soft; r.inputs[2].default_value = soft; K(a.outputs["Fac"], r.inputs[0]); return r.outputs[0]
    def bsdf(color, rough, metal=0., coat=0.):
        b = N("ShaderNodeBsdfPrincipled"); b.inputs["Base Color"].default_value = (*color, 1); b.inputs["Roughness"].default_value = rough; b.inputs["Metallic"].default_value = metal; b.inputs["Coat Weight"].default_value = coat; return b.outputs[0]
    def pane(tint, thin=.10):   # a thin sheet of glass: see-through, with reflections that grow towards the edge
        f = N("ShaderNodeFresnel"); f.inputs[0].default_value = 1.52; t = N("ShaderNodeBsdfTransparent"); t.inputs[0].default_value = (*tint, 1); g = N("ShaderNodeBsdfGlossy"); g.inputs["Roughness"].default_value = .01; x = N("ShaderNodeMixShader"); K(f.outputs[0], x.inputs[0]); K(t.outputs[0], x.inputs[1]); K(g.outputs[0], x.inputs[2]); return x.outputs[0]
    def over(shader, attr, soft=.0007):
        nonlocal last; x = N("ShaderNodeMixShader"); K(mask(attr, soft), x.inputs[0]); K(last, x.inputs[1]); K(shader, x.inputs[2]); last = x.outputs[0]
    over(bsdf((.006, .006, .007), .20, coat=.5), 'black'); over(bsdf((.80, .80, .82), .25, .9), 'strip'); over(bsdf((.45, .01, .012), .22, coat=1.), 'reflector'); over(pane((.52, .56, .57)), 'glass'); over(pane((.95, .96, .97)), 'head'); over(pane((.80, .045, .05)), 'tail')
    hole = N("ShaderNodeBsdfTransparent"); over(hole.outputs[0], 'open')
    back = N("ShaderNodeNewGeometry"); dark = bsdf((.010, .010, .011), .8); x = N("ShaderNodeMixShader"); see = N("ShaderNodeMath"); see.operation = 'MAXIMUM'   # from inside the body is dark, its openings stay open
    k = N("ShaderNodeMath"); k.operation = 'MAXIMUM'; K(mask('glass'), see.inputs[0]); K(mask('open'), see.inputs[1]); K(see.outputs[0], k.inputs[0]); k.inputs[1].default_value = 0; inv = N("ShaderNodeMath"); inv.operation = 'SUBTRACT'; inv.inputs[0].default_value = 1; K(k.outputs[0], inv.inputs[1]); mul = N("ShaderNodeMath"); mul.operation = 'MULTIPLY'; K(back.outputs["Backfacing"], mul.inputs[0]); K(inv.outputs[0], mul.inputs[1])
    K(mul.outputs[0], x.inputs[0]); K(last, x.inputs[1]); K(dark, x.inputs[2]); K(x.outputs[0], out.inputs["Surface"]); return m

def fast_mesh(name, v, sizes, f, m, normals=None):
    me = bpy.data.meshes.new(name); me.vertices.add(len(v)); me.vertices.foreach_set("co", np.asarray(v, 'f4').ravel()); me.loops.add(len(f)); me.loops.foreach_set("vertex_index", np.asarray(f, 'i4')); me.polygons.add(len(sizes))
    me.polygons.foreach_set("loop_start", np.r_[0, np.cumsum(sizes)[:-1]].astype('i4')); me.update(calc_edges=True); me.validate(); ob = bpy.data.objects.new(name, me); bpy.context.scene.collection.objects.link(ob); me.materials.append(m)
    if normals is not None: me.polygons.foreach_set("use_smooth", [True] * len(me.polygons)); me.normals_split_custom_set_from_vertices(normals.tolist())
    return ob

def car(file, clay=False):
    d = np.load(file); base = mat("clay", (.35, .36, .40), .35, coat=.6) if clay else lapiz()
    M = dict(paint=base, gap=mat("gap", (.002, .002, .003), .8), hole=mat("hole", (.004, .004, .004), .85), mesh=mat("mesh", (.012, .012, .013), .30, coat=.4), tray=mat("tray", (.11, .112, .12), .30, .3, coat=.5), chrome=mat("chrome", (.90, .91, .92), .24, .85, emit=.16), silver=mat("silver", (.85, .86, .87), .32, .1, emit=.42), redlight=mat("red light", (1., .10, .08), .3, emit=.55), bulb=mat("bulb", (.95, .95, .92), .1, emit=.25), clear=mat("clear", (1, 1, 1), .02, trans=1.),
             tailtray=mat("tail tray", (.85, .30, .30), .30, .2, emit=.05), logo=mat("logo black", (.012, .012, .013), .16, coat=1.), plate=mat("plate", (.80, .80, .79), .45), platerim=mat("plate rim", (.015, .015, .015), .4), gloss=mat("gloss black", (.006, .006, .007), .10, coat=1.), rubber=mat("black plastic", (.012, .012, .012), .5), seat=mat("inside grey", (.10, .10, .108), .8))
    for s in (1, -1):
        f = d['f'][:, ::-1] if s > 0 else d['f']; ob = fast_mesh("body", d['v'] * [1, s, 1], np.full(len(f), 3), f.ravel(), body_material(f"body {s}", base), d['n'] * [1, s, 1])
        for k in d.files:
            if k.startswith('r_'): a = ob.data.attributes.new(k, 'FLOAT', 'POINT'); a.data.foreach_set("value", d[k])
    for k in [k[:-5] for k in d.files if k.endswith('_name')]:
        name, material, smooth = d[k + '_name']; ob = fast_mesh(str(name), d[k + '_v'], d[k + '_n'], d[k + '_f'], M[str(material)])
        if smooth == '1': fix(ob)
    for x in (0, 2.47):
        for s in (1, -1): wheel((x, s * .728, RADIUS - .010), s, .35 * x + .2 * s)
    h = mat("hole", (.004, .004, .004)); box("under", (1.3, 0, .36), (2.0, 1.36, .20), h); [box("well", (x, 0, .48), (.80, 1.0, .56), h, bev=.05) for x in (0, 2.47)]

def lights(view, dark=False):
    """The bike app's studio, scaled up to a car: a broad light from above, two strips along the sides, one from the front, a dark floor line for the reflections."""
    sc = bpy.context.scene; sc.render.engine = 'CYCLES'; sc.cycles.use_denoising = True; sc.cycles.device = 'CPU'; sc.cycles.max_bounces = 10; sc.cycles.transparent_max_bounces = 24; sc.render.film_transparent = True; sc.view_settings.view_transform = 'Khronos PBR Neutral'; sc.view_settings.exposure = .25
    w = bpy.data.worlds.new("w"); sc.world = w; w.use_nodes = True; nt = w.node_tree; bg = nt.nodes["Background"]; g, co, mp, ramp = [nt.nodes.new(n) for n in ("ShaderNodeTexGradient", "ShaderNodeTexCoord", "ShaderNodeMapping", "ShaderNodeValToRGB")]
    mp.inputs["Rotation"].default_value = (0, math.radians(90), 0); e = ramp.color_ramp.elements; e[0].color, e[1].color = (.20, .20, .21, 1), (.85, .88, .95, 1); e[0].position, e[1].position = .38, .9
    nt.links.new(co.outputs["Generated"], mp.inputs["Vector"]); nt.links.new(mp.outputs["Vector"], g.inputs["Vector"]); nt.links.new(g.outputs["Fac"], ramp.inputs["Fac"]); nt.links.new(ramp.outputs["Color"], bg.inputs["Color"]); bg.inputs["Strength"].default_value = .12 if dark else .30
    def area(loc, size, power, at=(1.3, 0, .6), col=(1, 1, 1), shine=False):
        l = bpy.data.lights.new("a", 'AREA'); l.shape = 'RECTANGLE'; l.size, l.size_y = size; l.energy = power * (.62 if dark and not shine else 1); l.color = col; o = bpy.data.objects.new("a", l); sc.collection.objects.link(o); o.location = loc; o.rotation_euler = (Vector(at) - Vector(loc)).to_track_quat('-Z', 'Y').to_euler(); o.visible_camera = False; o.visible_glossy = shine; o.visible_diffuse = not shine; return o
    def card(loc, size, bright, at=(1.3, 0, .6)): area(loc, size, bright * math.pi * size[0] * size[1], at, shine=True)     # seen only as a reflection
    area((1.3, -.6, 5.4), (6.0, 2.4), 520); area((1.0, -7.5, 4.6), (9.0, 2.0), 520); area((8.5, -1.0, 2.6), (3.4, 1.6), 260); area((-5.5, -2.0, 3.2), (3.2, 1.8), 220, col=(.92, .95, 1)); area((1.3, 7.0, 3.6), (8, 1.8), 260, col=(.92, .95, 1))
    k = 1.5 if dark else 1; card((1.2, -.4, 5.4), (5.4, 2.0), 1.5 * k); card((1.2, -8.0, 3.0), (9.0, 1.1), 1.3 * k); card((8.8, -.5, 2.2), (3.6, .9), 1.5 * k); card((-6.5, -.8, 2.6), (3.6, 1.0), 1.1 * k); card((1.2, 8.0, 3.0), (9.0, 1.2), 1.1 * k)

def frame(view, percent):
    """Camera and floor for one of the VIEWS."""
    sc = bpy.context.scene; c, a, l, size = VIEWS[view]; sc.render.resolution_x, sc.render.resolution_y = size; sc.render.resolution_percentage = percent
    bpy.ops.mesh.primitive_plane_add(size=30, location=(1.3, 0, 0)); bpy.context.object.is_shadow_catcher = True
    k = bpy.data.cameras.new("c"); k.lens = l; o = bpy.data.objects.new("c", k); sc.collection.objects.link(o); o.location = c; o.rotation_euler = (Vector(a) - Vector(c)).to_track_quat('-Z', 'Y').to_euler(); sc.camera = o
    if view == 'top': o.rotation_euler = (0, 0, -math.pi / 2)     # the nose points up, as a marker on a map should

def turntable(folder, first, last, count):
    """The hero view from all around: camera and lights go around the car together, so the light in the paint moves as if the car were turning."""
    sc = bpy.context.scene; sc.render.use_persistent_data = True; sc.cycles.adaptive_threshold = .05; sc.cycles.adaptive_min_samples = 8; sc.cycles.max_bounces = 6; sc.cycles.transparent_max_bounces = 12; stage = [o for o in bpy.data.objects if o.type in ('LIGHT', 'CAMERA')]; bpy.context.view_layer.update(); start = {o: o.matrix_world.copy() for o in stage}; P = Matrix.Translation((1.31, 0, 0))
    for i in range(first, last):
        path = pathlib.Path(folder) / f"{i:02}.png"
        if path.exists(): continue
        for o, m in start.items(): o.matrix_world = P @ Matrix.Rotation(2 * math.pi * i / count, 4, 'Z') @ P.inverted() @ m
        render(str(path))

if __name__ == "__main__":
    args = sys.argv[sys.argv.index("--") + 1:]; file, out, view, n = args[:4]; more = args[4:]; numbers = [int(a) for a in more if a.isdigit()]; reset(); car(file, 'clay' in more); lights(view, 'dark' in more); bpy.context.scene.cycles.samples = int(n)
    if view == 'turn': frame('hero', numbers[0]); turntable(out, *numbers[1:4])
    else: frame(view, numbers[0] if numbers else 100); render(out)
