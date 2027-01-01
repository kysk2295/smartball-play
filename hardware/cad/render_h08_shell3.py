#!/usr/bin/env python3
"""Closing steps of shell 3. blender -b -P hardware/cad/render_h08_shell3.py -- hardware/exports/H0.8_shell3 <out dir>"""
src = open('hardware/cad/render_h08_dock2.py').read().split('TX = (')[0]
exec(src)
def stl(name, col, rot=0.0, dz=0.0):
    bpy.ops.wm.stl_import(filepath=str(EXP/'preview_only'/f'{name}.stl')); o = bpy.context.object
    o.location = (0, 0, -50 + dz); o.rotation_euler = (0, 0, math.radians(rot))
    m = bpy.data.materials.new('m'); m.use_nodes = True; b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*col, 1); b.inputs["Roughness"].default_value = .5
    o.data.materials.clear(); o.data.materials.append(m)
def mark(az, z0, z1, w, dz=0.0, dot=False):
    a = math.radians(az); r = 49.7 if not dot else 49.5
    if dot: bpy.ops.mesh.primitive_uv_sphere_add(radius=1.5, location=(r*math.cos(a), r*math.sin(a), -50 + dz + 3.5))
    else:
        bpy.ops.mesh.primitive_cube_add(size=1, location=(r*math.cos(a), r*math.sin(a), -50 + dz + (z0 + z1)/2)); bpy.context.object.scale = (.9, w, z1 - z0)
        bpy.context.object.rotation_euler = (0, 0, a)
    m = bpy.data.materials.new('k'); m.use_nodes = True; m.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (.75, .03, .03, 1)
    bpy.context.object.data.materials.append(m)
LOW, UP = (.6, .72, .8), (.93, .8, .55)
for name, rot, dz in (("1", 20, 26), ("2", 20, 0), ("3", 0, 0)):
    s = scene(); s.cycles.samples = 16; s.render.resolution_x = s.render.resolution_y = 800
    stl('lower', LOW); stl('upper', UP, rot, dz)
    mark(90, -6, -.2, 1.2); mark(90 + rot, .2, 6, 1.2, dz); mark(70 + rot, 0, 0, 0, dz, True)
    shot(s, name, (-40, 260, 45), (0, 0, -46 + dz*.35), 66)
