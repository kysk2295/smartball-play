#!/usr/bin/env python3
"""Assembly steps of core 2, wires still soldered.
blender -b -P hardware/cad/render_h08_core2.py -- <folder with preview_only/> <out dir> [step ...]"""
src = open('hardware/cad/render_h08_dock2.py').read().split('TX = (')[0]
exec(src)
STEPS = sys.argv[sys.argv.index("--") + 3:] or list("12345")
Z0 = -50


def mat(col, rough=.55):
    m = bpy.data.materials.new('m'); m.use_nodes = True; b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*col, 1); b.inputs["Roughness"].default_value = rough
    return m


def stl(name, col, dz=0.0):
    bpy.ops.wm.stl_import(filepath=str(EXP/'preview_only'/f'{name}.stl')); o = bpy.context.object
    o.location = (0, 0, Z0 + dz); o.data.materials.clear(); o.data.materials.append(mat(col))


def wire(pts, col, r=.62):
    c = bpy.data.curves.new('w', 'CURVE'); c.dimensions = '3D'; c.bevel_depth = r; c.bevel_resolution = 4; c.resolution_u = 16
    sp = c.splines.new('BEZIER'); sp.bezier_points.add(len(pts) - 1)
    for b, p in zip(sp.bezier_points, pts):
        b.co = (p[0], p[1], p[2] + Z0); b.handle_left_type = b.handle_right_type = 'AUTO'
    o = bpy.data.objects.new('w', c); bpy.context.scene.collection.objects.link(o); c.materials.append(mat(col, .4))


def pol(a, r, t, z):
    a = math.radians(a); return (r*math.cos(a) - t*math.sin(a), r*math.sin(a) + t*math.cos(a), z)


WHITE, SHELF, RED, BLK, YEL, GRN, BLU = (.78, .78, .76), (.42, .6, .8), (.7, .03, .03), (.02, .02, .025), (.85, .6, .03), (.05, .45, .12), (.05, .2, .7)
LED = [(-.9, 0, RED), (.9, 0, BLK), (-.9, 1.5, YEL), (.9, 1.5, WHITE)]
COIL = [(-.8, 0, RED), (.8, 0, BLK)]
SPK = [(-1.6, 0, RED), (0, 0, BLK), (1.6, 0, YEL), (-1.6, 1.5, GRN), (0, 1.5, BLU), (1.6, 1.5, WHITE)]


def loose():                                            # still outside, over the rim
    for t, k, c in LED[:2]:
        wire([(2 + 3*t, 13.5, -7), pol(45, 17.4, t, -3), pol(45, 17.6, t, 6), pol(45, 21, t, 17), pol(45, 33, t, 19), pol(45, 42, t, 12)], c)


def laid(start_z=3):                                    # down in the open slots
    for t, k, c in LED: wire([pol(45, 14, t, start_z), pol(45, 19, t, 2.4 + k), pol(45, 24, t, 2.4 + k), pol(45, 32, t, 1 + k), pol(45, 40, t, -4 + k)], c)
    for t, k, c in COIL: wire([pol(16, 14, t, start_z), pol(16, 19, t, 2.4), pol(16, 24, t, 2.4), pol(16, 33, t, 2), pol(16, 41, t, 0)], c)
    for t, k, c in SPK: wire([pol(225, 14, t, start_z), pol(225, 19, t, 2.4 + k), pol(225, 24, t, 2.4 + k), pol(225, 34, t, 1 + k), pol(225, 42, t, -3 + k)], c)


def low():
    stl('base', WHITE); stl('part_battery', (.45, .5, .56)); stl('part_power_hub', (.04, .32, .14))


def high():
    stl('part_XIAO', (.03, .1, .3)); stl('part_battery_connector', (.85, .82, .7)); stl('part_motor', (.5, .52, .56))


def cut(a, z0, z1):
    x, y, _ = pol(a, 23.05, 0, 0); bpy.ops.mesh.primitive_cube_add(size=1, location=(x, y, Z0 + (z0 + z1)/2))
    o = bpy.context.object; o.scale = (.5, 1.1, z1 - z0); o.rotation_euler = (0, 0, math.radians(a)); o.data.materials.append(mat((.85, .02, .02)))
    x, y, _ = pol(a, 21.8, 0, 0); bpy.ops.mesh.primitive_cube_add(size=1, location=(x, y, Z0 + z1 + .1))
    o = bpy.context.object; o.scale = (2.6, 1.1, .4); o.rotation_euler = (0, 0, math.radians(a)); o.data.materials.append(mat((.85, .02, .02)))


def arrow(z):                                           # paint in the engraved triangle (points to the coil)
    me = bpy.data.meshes.new('t'); me.from_pydata([(21, 0, z + Z0), (10, 2.6, z + Z0), (10, -2.6, z + Z0)], [], [(0, 1, 2)])
    o = bpy.data.objects.new('t', me); bpy.context.scene.collection.objects.link(o); me.materials.append(mat((.75, .03, .03)))


for n in STEPS:
    s = scene(); s.cycles.samples = 16; s.render.resolution_x = s.render.resolution_y = 760
    at = (0, 0, Z0 + 3)
    if n == "1": low(); loose()
    if n == "2": low(); stl('shelf', SHELF, 13); loose(); at = (0, 0, Z0 + 5)
    if n == "3": low(); stl('shelf', SHELF); high(); laid()
    if n == "4": low(); stl('shelf', SHELF); high(); laid(); stl('part_led_strip', (.95, .85, .45)); stl('lid', WHITE, 15); arrow(13.6 + 15); at = (0, 0, Z0 + 8)
    if n == "5": stl('old_base', (.6, .64, .68)); cut(45, -4.5, 11.1); cut(15.5, 4.9, 11.1); cut(225, 4.9, 11.1)
    shot(s, n, (165, 95, 125), at, 128)
