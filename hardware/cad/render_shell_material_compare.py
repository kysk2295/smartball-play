#!/usr/bin/env python3
"""Expected look of the shell in white PLA and in clear PETG, LED off and on (a drawing, not a measurement).
blender -b -t 4 -P hardware/cad/render_shell_material_compare.py -- <shell4 export dir> <out dir> <pla|petg> <off|on>"""
import math, sys
from pathlib import Path
import bpy
from mathutils import Vector
A = sys.argv[sys.argv.index("--") + 1:]; EXP, OUT, MAT, LED = Path(A[0]), Path(A[1]), A[2], A[3]; ON = LED == "on"; OUT.mkdir(parents=True, exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True); s = bpy.context.scene
s.render.engine = "CYCLES"; s.cycles.samples = 72; s.cycles.use_denoising = True; s.cycles.max_bounces = 14; s.cycles.transmission_bounces = 12; s.cycles.sample_clamp_indirect = 6
s.render.resolution_x = s.render.resolution_y = 620; s.view_settings.view_transform = "AgX"
w = bpy.data.worlds.new("w"); s.world = w; w.use_nodes = True; bg = w.node_tree.nodes["Background"]; bg.inputs[0].default_value = (.75, .82, .92, 1); bg.inputs[1].default_value = .025 if ON else .55
for loc, e, size in (((150, -160, 220), 6e5, 110), ((-180, 40, 160), 2.2e5, 170)):
    l = bpy.data.lights.new("a", "AREA"); l.energy = e*(.02 if ON else 1); l.size = size; o = bpy.data.objects.new("a", l); o.location = loc
    o.rotation_euler = (Vector((0, 0, 0)) - o.location).to_track_quat("-Z", "Y").to_euler(); s.collection.objects.link(o)
def mat(name, col, rough=.55, emit=None):
    m = bpy.data.materials.new(name); m.use_nodes = True; b = m.node_tree.nodes["Principled BSDF"]; b.inputs["Base Color"].default_value = (*col, 1); b.inputs["Roughness"].default_value = rough
    if emit: b.inputs["Emission Color"].default_value = (*emit[0], 1); b.inputs["Emission Strength"].default_value = emit[1]
    return m
def shell():
    m = bpy.data.materials.new("shell"); m.use_nodes = True; n, k = m.node_tree.nodes, m.node_tree.links; out = n["Material Output"]; b = n["Principled BSDF"]; t = n.new("ShaderNodeBsdfTranslucent"); x = n.new("ShaderNodeMixShader")
    if MAT == "pla": b.inputs["Base Color"].default_value = (.9, .9, .88, 1); b.inputs["Roughness"].default_value = .5; t.inputs[0].default_value = (.85, .83, .78, 1); x.inputs[0].default_value = .16
    else:
        b.inputs["Base Color"].default_value = (.95, .97, .975, 1); b.inputs["Roughness"].default_value = .36; b.inputs["Transmission Weight"].default_value = .88; b.inputs["IOR"].default_value = 1.22
        t.inputs[0].default_value = (.92, .94, .95, 1); x.inputs[0].default_value = .22
    g = n.new("ShaderNodeTexWave"); g.wave_type = "BANDS"; g.bands_direction = "Z"; g.inputs["Scale"].default_value = .55; c = n.new("ShaderNodeTexCoord"); k.new(c.outputs["Object"], g.inputs["Vector"])
    p = n.new("ShaderNodeBump"); p.inputs["Strength"].default_value = .12; p.inputs["Distance"].default_value = .1; k.new(g.outputs["Color"], p.inputs["Height"]); k.new(p.outputs[0], b.inputs["Normal"])
    k.new(b.outputs[0], x.inputs[1]); k.new(t.outputs[0], x.inputs[2]); k.new(x.outputs[0], out.inputs["Surface"]); return m
def stl(n, m):
    bpy.ops.wm.stl_import(filepath=str(EXP/"preview_only"/f"{n}.stl")); o = bpy.context.object; o.data.materials.clear(); o.data.materials.append(m); return o
S = shell(); stl("lower", S); stl("upper", S)
W, DK, GR = mat("w", (.82, .82, .8)), mat("d", (.03, .035, .04)), mat("g", (.04, .3, .13))
for n in ("base", "lid", "shelf"): stl("part_" + n, W)
for n in ("speaker_cup", "speaker_dummy", "coil"): stl("part_" + n, DK)
for n in ("switch_board", "receiver_board"): stl("part_" + n, GR)
stl("part_amp_board", mat("b", (.05, .12, .45))); stl("part_press", mat("p", (.8, .85, .83)))
E = mat("led", (.95, .95, .9), .4, ((.08, .32, 1.0), 95) if ON else None)
for i in range(13):
    a = 2*math.pi*(i + .5)/13; bpy.ops.mesh.primitive_cube_add(size=1, location=(23.6*math.cos(a), 23.6*math.sin(a), -4.5), rotation=(0, 0, a)); o = bpy.context.object; o.scale = (1.4, 3.8, 3.8); o.data.materials.append(E)
import random; random.seed(3)
for (a0, z0, z1), col in {(45, 4, -8): (.7, .04, .03), (50, 4, -8): (.02, .02, .02), (225, 4, -14): (.6, .25, .02), (232, 4, -14): (.7, .7, .7), (16, 3, -36): (.7, .04, .03), (20, 3, -36): (.02, .02, .02)}.items():
    c = bpy.data.curves.new("c", "CURVE"); c.dimensions = "3D"; c.bevel_depth = .6; sp = c.splines.new("NURBS"); P = [(24 + 6*math.sin(math.pi*u) - (12*u if z1 < -30 else 0), a0 + u*(105 if a0 < 60 and z1 > -10 else 40), z0 + (z1 - z0)*u) for u in (0, .25, .5, .75, 1)]
    sp.points.add(4); [setattr(q, "co", (r*math.cos(math.radians(a)), r*math.sin(math.radians(a)), z, 1)) for q, (r, a, z) in zip(sp.points, P)]; sp.use_endpoint_u = True; o = bpy.data.objects.new("c", c); o.data.materials.append(mat("wire", col)); s.collection.objects.link(o)
bpy.ops.mesh.primitive_plane_add(size=1600, location=(0, 0, -48.05)); bpy.context.object.data.materials.append(mat("floor", (.5, .52, .55) if not ON else (.32, .33, .36), .6))
c = bpy.data.cameras.new("c"); c.lens = 70; o = bpy.data.objects.new("c", c); o.location = (90, -300, 105); o.rotation_euler = (Vector((0, 0, -4)) - o.location).to_track_quat("-Z", "Y").to_euler(); s.collection.objects.link(o); s.camera = o
s.render.filepath = str(OUT/f"{MAT}_{LED}.png"); bpy.ops.render.render(write_still=True)
