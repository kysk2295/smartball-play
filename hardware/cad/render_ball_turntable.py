import bpy, sys
from mathutils import Vector
EXP = "hardware/exports/H0.8"
OUT = sys.argv[sys.argv.index("--")+1]
bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene
sc.unit_settings.scale_length = 0.001
sc.render.engine = "CYCLES"; sc.cycles.samples = 128; sc.cycles.use_denoising = True
sc.cycles.seed = 7; sc.cycles.use_animated_seed = False
sc.cycles.device = "CPU"
sc.render.film_transparent = True
sc.render.resolution_x = sc.render.resolution_y = 440
sc.view_settings.look = "AgX - Base Contrast"
w = bpy.data.worlds.new("w"); sc.world = w; w.use_nodes = True
w.node_tree.nodes["Background"].inputs["Strength"].default_value = 0.6
w.node_tree.nodes["Background"].inputs["Color"].default_value = (0.8, 0.85, 1, 1)
m = bpy.data.materials.new("shell"); m.use_nodes = True
b = m.node_tree.nodes["Principled BSDF"]
b.inputs["Base Color"].default_value = (0.95, 0.95, 0.93, 1)
b.inputs["Roughness"].default_value = 0.45
b.inputs["Subsurface Weight"].default_value = 0.6
b.inputs["Subsurface Radius"].default_value = (6, 6, 6)
b.inputs["Subsurface Scale"].default_value = 3.0
for n in ("shell_top", "shell_bottom"):
    bpy.ops.wm.stl_import(filepath=f"{EXP}/{n}.stl")
    o = bpy.context.object; o.data.materials.append(m)
    for p in o.data.polygons: p.use_smooth = True
    o.modifiers.new("ws", "WEIGHTED_NORMAL")
# soft inner glow
li = bpy.data.lights.new("in", "POINT"); li.energy = 2500; li.shadow_soft_size = 20; li.color = (1, 0.97, 0.92)
lo = bpy.data.objects.new("in", li); sc.collection.objects.link(lo)
for name, loc, e, s in (("key", (160, -200, 220), 900000, 160), ("rim", (-180, 160, 120), 500000, 140)):
    d = bpy.data.lights.new(name, "AREA"); d.energy = e; d.size = s
    ob = bpy.data.objects.new(name, d); sc.collection.objects.link(ob); ob.location = loc
    ob.rotation_euler = (Vector((0, 0, 0)) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
bpy.ops.object.camera_add(location=(170, -250, 120))
cam = bpy.context.object; cam.data.type = "ORTHO"; cam.data.ortho_scale = 112
cam.rotation_euler = (Vector((0, 0, 0)) - cam.location).to_track_quat("-Z", "Y").to_euler()
sc.camera = cam
import math
parts=[o for o in sc.objects if o.type=="MESH"]
pivot=bpy.data.objects.new("pivot",None); sc.collection.objects.link(pivot)
for o in parts: o.parent=pivot
N=int(sys.argv[sys.argv.index("--")+2])
S=int(sys.argv[sys.argv.index("--")+3]) if len(sys.argv)>sys.argv.index("--")+3 else 0
for i in range(S, N):
    pivot.rotation_euler=(0,0,math.radians(i*360/N))
    sc.render.filepath=f"{OUT}/turn_{i:03d}.png"
    bpy.ops.render.render(write_still=True)
