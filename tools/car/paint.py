"""Lapiz Blue: a deep metallic blue under a clear coat."""
from core import *

def srgb(h): return tuple(((v / 12.92) if v <= .04045 else ((v + .055) / 1.055) ** 2.4) for v in (int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)))

def lapiz(name="lapiz", deep="070F38", bright="16297F"):
    if name in MATS: return MATS[name]
    m = bpy.data.materials.new(name); m.use_nodes = True; nt = m.node_tree; b = nt.nodes["Principled BSDF"]; N = nt.nodes.new; K = nt.links.new
    # metallic paint is brighter where it faces the eye and darker towards the edges
    lw = N("ShaderNodeLayerWeight"); lw.inputs["Blend"].default_value = .45; mix = N("ShaderNodeMix"); mix.data_type = 'RGBA'
    mix.inputs[6].default_value = (*srgb(bright), 1); mix.inputs[7].default_value = (*srgb(deep), 1); K(lw.outputs["Facing"], mix.inputs[0]); K(mix.outputs[2], b.inputs["Base Color"])
    # flakes: tiny cells that each lean a little differently
    c = N("ShaderNodeTexCoord"); v = N("ShaderNodeTexVoronoi"); v.inputs["Scale"].default_value = 2600; K(c.outputs["Object"], v.inputs["Vector"])
    n = N("ShaderNodeBump"); n.inputs["Strength"].default_value = .05; n.inputs["Distance"].default_value = .0003; K(v.outputs["Color"], n.inputs["Height"]); K(n.outputs["Normal"], b.inputs["Normal"])
    b.inputs["Metallic"].default_value = .70; b.inputs["Roughness"].default_value = .38; b.inputs["Coat Weight"].default_value = 1; b.inputs["Coat Roughness"].default_value = .015; b.inputs["Coat IOR"].default_value = 1.55
    MATS[name] = m; return m
