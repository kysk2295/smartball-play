#!/usr/bin/env python3
"""Section in dock 4 and the coil stack. blender -b -P hardware/cad/render_h08_shell4.py -- <folder with preview_only/> <out dir> <a|b|c>"""
exec(open('hardware/cad/render_h08_dock2.py').read().split('TX = (')[0])
def stl(name, col, dz=0.0, rough=.55, dy=0.0, dx=0.0, alpha=1.0):
    bpy.ops.wm.stl_import(filepath=str(EXP/'preview_only'/f'{name}.stl')); o = bpy.context.object
    o.location = (dx, dy, dz); m = bpy.data.materials.new('m'); m.use_nodes = True; b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*col, 1); b.inputs["Roughness"].default_value = rough
    o.data.materials.clear(); o.data.materials.append(m)
SH, UP, W, CU, FE, FOAM, PR, GR, TX, DK = (.42, .6, .78), (.62, .75, .85), (.78, .78, .75), (.8, .3, .06), (.015, .017, .02), (.95, .78, .2), (.55, .8, .6), (.03, .35, .13), (.45, .3, .75), (.8, .8, .78)
s = scene(); k = sys.argv[sys.argv.index("--") + 3]; s.cycles.samples = 16
if k in "ab":
    for n, c in (("lower", SH), ("upper", UP), ("core", W), ("press", PR), ("cu", CU), ("fe", FE), ("foam", FOAM), ("rxboard", GR), ("dock2_base", DK), ("dock2_seat", W), ("tx_ferrite", FE), ("tx_winding", TX), ("tx_board", GR)): stl(n + "_cut", c)
    if k == "a": s.render.resolution_x, s.render.resolution_y = 760, 900; shot(s, k, (400, 0, 12), (0, 0, -6), ortho=126)
    else: s.render.resolution_x, s.render.resolution_y = 1100, 900; shot(s, k, (400, 0, -44), (0, 0, -46.5), ortho=52)
else:
    s.render.resolution_x, s.render.resolution_y = 760, 1000
    stl("lower", SH)
    for n, c, dz in (("cu", CU, 62), ("fe", FE, 62.0), ("foam", FOAM, 70), ("press", PR, 78), ("rxboard", GR, 122)): stl(n, c, dz)
    shot(s, k, (150, -230, 175), (0, 0, 14), 62)
