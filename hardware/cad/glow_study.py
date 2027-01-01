#!/usr/bin/env python3
"""Glow-uniformity study for the translucent TPU ball (H0.5 geometry).

blender -b -P glow_study.py -- <config> <density> <view> <out_dir>

Renders the ball alone (no dock), in the dark, lit only by its LEDs, from a fixed
view, then measures how even the brightness is over the ball's silhouette.
Total LED power is the same for every config, so the comparison is about
evenness, not brightness. The TPU lattice is modelled as a uniform scattering
volume of the given density (1/mm); real lattice scattering is unknown and must
be measured with printed coupons. Prints one JSON line with the metrics.

configs: A4 (current 4 pods out), B6 (+ -X and +X walls), C14 (ring of 12 around
the X-Y perimeter + top/bottom), D4in (4 pods turned to face the white case),
E_core (translucent case lit from inside), F14frost (C14 + more diffusing skin)
views: front (dock front, faces a side LED), diag (45 deg between LEDs), top
"""
import json
import math
import sys
from pathlib import Path

import bpy
import numpy as np
from mathutils import Matrix, Vector

ROOT = Path(__file__).resolve().parents[1]
argv = sys.argv[sys.argv.index("--") + 1:]
CONFIG, DENSITY, VIEW, OUT = argv[0], float(argv[1]), argv[2], Path(argv[3])
FROST = CONFIG.endswith("frost")                 # diffusing skin variant of any config
OPAL = CONFIG.endswith("opal")                   # opal (milky) shell like a globe lamp, clear liner
BASE = {"F14": "C14"}.get(CONFIG[:-5], CONFIG[:-5]) if FROST else (CONFIG[:-4] if OPAL else CONFIG)
OPAL_DENSITY = float(argv[4]) if len(argv) > 4 else 0.8
LAMBERT = (argv[5] == "lambert") if len(argv) > 5 else False   # realistic LED beam
import os
EXPORT = ROOT / "exports" / os.environ.get("SB_EXPORT", "H0.5")
OUT.mkdir(parents=True, exist_ok=True)
TOTAL_W = 100000.0
RED = (1.0, 0.12, 0.08)

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.unit_settings.scale_length = 0.001
scene.render.engine = "CYCLES"
scene.cycles.samples = 96
scene.cycles.use_denoising = True
scene.cycles.volume_bounces = 6
scene.cycles.max_bounces = 12
scene.render.resolution_x = scene.render.resolution_y = 420
scene.render.film_transparent = True
scene.view_settings.view_transform = "Standard"     # near-linear for measuring
scene.render.image_settings.color_mode = "RGBA"
w = bpy.data.worlds.new("w")
scene.world = w
w.use_nodes = True
w.node_tree.nodes["Background"].inputs["Strength"].default_value = 0.0


def principled(name, color, rough, **inputs):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*color, 1)
    b.inputs["Roughness"].default_value = rough
    for k, v in inputs.items():
        b.inputs[k].default_value = v
    return m


def volume(name, density):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.remove(nt.nodes["Principled BSDF"])
    v = nt.nodes.new("ShaderNodeVolumePrincipled")
    v.inputs["Density"].default_value = density
    v.inputs["Color"].default_value = (0.98, 0.98, 1.0, 1)
    v.inputs["Anisotropy"].default_value = 0.3
    nt.links.new(v.outputs[0], nt.nodes["Material Output"].inputs["Volume"])
    return m


def imp(name, mat):
    bpy.ops.wm.stl_import(filepath=str(EXPORT / f"{name}.stl"))
    o = bpy.context.object
    o.data.materials.append(mat)
    return o


frost = FROST
skin = principled("skin", (0.95, 0.96, 0.98), 0.6, **{
    "Transmission Weight": 0.35 if frost else 0.6, "Subsurface Weight": 0.8 if frost else 0.5,
    "Subsurface Radius": (6.0, 6.0, 6.0) if frost else (3.0, 3.0, 3.0), "IOR": 1.5})
if OPAL:
    skin = volume("opal", OPAL_DENSITY)          # milky shell: strong scattering inside 4 mm
for n in ("skin_top", "skin_bottom"):
    imp(n, skin)
lat = volume("lattice", DENSITY)
for n in ("liner_top", "liner_bottom"):
    imp(n, lat)
if BASE == "E_core":
    case = principled("case", (0.97, 0.97, 0.97), 0.6, **{"Transmission Weight": 0.6,
                                                         "Subsurface Weight": 0.5})
else:
    case = principled("case", (0.92, 0.93, 0.94), 0.7)      # white PETG
for n in ("base", "lid", "shelf", "coil_holder"):
    imp(n, case)

# Case outer box in ball coordinates (from the H0.5 CAD report).
rep = json.loads((EXPORT / "validation.json").read_text())
L, W, H = rep["fit"].get("closed_case_mm", [46, 46, 23.8])


def centre(name):
    bpy.ops.wm.stl_import(filepath=str(EXPORT / f"{name}.stl"))
    o = bpy.context.object
    c = sum((v.co for v in o.data.vertices), Vector()) / len(o.data.vertices)
    bpy.data.objects.remove(o)
    return c


pods = {} if BASE == "H6" else {"top": (centre("led_top_dummy"), Vector((0, 0, 1))),
        "bottom": (centre("led_bottom_dummy"), Vector((0, 0, -1))),
        "side+": (centre("led_side_pos_dummy"), Vector((0, 1, 0))),
        "side-": (centre("led_side_neg_dummy"), Vector((0, -1, 0)))}
leds = []                                   # (position, direction, kind)
if BASE in ("A4", "B6"):
    leds = [(p + d*1.5, d, "out") for p, d in pods.values()]
if BASE == "B6":
    leds += [(Vector((-L/2 - 1.5, 0, 0)), Vector((-1, 0, 0)), "out"),
             (Vector((L/2 + 1.5, 0, 0)), Vector((1, 0, 0)), "out")]
if BASE in ("C14", "G16"):
    per = 2*(L + W)
    for k in range(12):                     # evenly along the X-Y rectangle perimeter, mid-height
        s = (k + 0.5)*per/12
        if s < L:
            pos, d = Vector((-L/2 + s, W/2, 0)), Vector((0, 1, 0))
        elif s < L + W:
            pos, d = Vector((L/2, W/2 - (s - L), 0)), Vector((1, 0, 0))
        elif s < 2*L + W:
            pos, d = Vector((L/2 - (s - L - W), -W/2, 0)), Vector((0, -1, 0))
        else:
            pos, d = Vector((-L/2, -W/2 + (s - 2*L - W), 0)), Vector((-1, 0, 0))
        leds.append((pos + d*1.0, d, "out"))
    leds += [(pods["top"][0] + Vector((0, 0, 1.5)), Vector((0, 0, 1)), "out"),
             (pods["bottom"][0] + Vector((0, 0, -1.5)), Vector((0, 0, -1)), "out")]
if BASE == "G16":                           # C14 + the two end walls: light leaves the core every way
    leds += [(Vector((-L/2 - 1.5, 0, 0)), Vector((-1, 0, 0)), "out"),
             (Vector((L/2 + 1.5, 0, 0)), Vector((1, 0, 0)), "out")]
if BASE == "G24":                           # "bulb": every face of the core lit, several LEDs per face
    leds = []
    per = 2*(L + W)
    for k in range(12):
        t = (k + 0.5)*per/12
        if t < L:
            pos, dd = Vector((-L/2 + t, W/2, 0)), Vector((0, 1, 0))
        elif t < L + W:
            pos, dd = Vector((L/2, W/2 - (t - L), 0)), Vector((1, 0, 0))
        elif t < 2*L + W:
            pos, dd = Vector((L/2 - (t - L - W), -W/2, 0)), Vector((0, -1, 0))
        else:
            pos, dd = Vector((-L/2, -W/2 + (t - 2*L - W), 0)), Vector((-1, 0, 0))
        leds.append((pos + dd*1.0, dd, "out"))
    for sz in (1, -1):                          # 6 LEDs on each of the big top / bottom faces
        for x in (-L/3, 0, L/3):
            for y in (-W/4, W/4):
                leds.append((Vector((x, y, sz*(H/2 + 2.5))), Vector((0, 0, sz)), "out"))
if BASE == "GPT8":                          # GPT concept: 8 LEDs on a disc, all facing one way (up)
    leds = [(Vector((16*math.cos(k*math.pi/4), 16*math.sin(k*math.pi/4), H/2 + 2.5)),
             Vector((0, 0, 1)), "out") for k in range(8)]
if BASE == "R8":                            # same 8 LEDs turned sideways around the core (side-view LEDs)
    leds = []
    per = 2*(L + W)
    for k in range(8):
        t = (k + 0.5)*per/8
        if t < L:
            pos, dd = Vector((-L/2 + t, W/2, 0)), Vector((0, 1, 0))
        elif t < L + W:
            pos, dd = Vector((L/2, W/2 - (t - L), 0)), Vector((1, 0, 0))
        elif t < 2*L + W:
            pos, dd = Vector((L/2 - (t - L - W), -W/2, 0)), Vector((0, -1, 0))
        else:
            pos, dd = Vector((-L/2, -W/2 + (t - 2*L - W), 0)), Vector((-1, 0, 0))
        leds.append((pos + dd*1.0, dd, "out"))
if BASE == "H6":                            # H0.6 cylinder core: strip round the wall + strip pieces on lid/floor
    fit = rep["fit"]
    ro, hc = fit["core_cylinder_mm"]["diameter"]/2, fit["core_cylinder_mm"]["height"]
    leds = []
    for k in range(12):
        a = 2*math.pi*(k + 0.5)/12
        d = Vector((math.cos(a), math.sin(a), 0))
        leds.append((d*(ro + 0.8) + Vector((0, 0, -4.5)), d, "out"))
    for sz in (1, -1):
        for x in (-10, 0, 10):
            for y in (-7.5, 7.5):
                leds.append((Vector((x, y, sz*(hc/2 + 1.0))), Vector((0, 0, sz)), "out"))
if BASE == "D4in":
    leds = [(p + d*5.0, -d, "in") for p, d in pods.values()]
if BASE == "E_core":
    leds = [(Vector((x, y, 0)), Vector((0, 0, 1)), "point")
            for x in (-L/4, L/4) for y in (-W/4, W/4)]

for i, (pos, d, kind) in enumerate(leds):
    if kind == "point":
        data = bpy.data.lights.new(f"led{i}", "POINT")
    else:
        data = bpy.data.lights.new(f"led{i}", "SPOT")
        # A surface-mount LED is close to Lambertian: brightest straight out, fading to zero
        # at 90 deg (half intensity at 60 deg). A 180 deg spot with full blend approximates that.
        data.spot_size = math.radians(180 if LAMBERT else (150 if kind == "in" else 120))
        data.spot_blend = 1.0 if LAMBERT else 0.6
    data.energy = TOTAL_W/len(leds)
    data.color = RED
    data.shadow_soft_size = 1.0
    o = bpy.data.objects.new(f"led{i}", data)
    scene.collection.objects.link(o)
    o.location = pos
    o.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()

# Views in ball coordinates. Docked: ball -X is up, ball -Y faces the viewer.
up = Vector((-1, 0, 0))
dirs = {"front": Vector((0, -1, 0)), "diag": Vector((0, -1, 1)).normalized(),
        "top": Vector((-1, 0, 0))}
d = dirs[VIEW]
if VIEW == "top":
    up = Vector((0, 1, 0))
cd = bpy.data.cameras.new("cam")
cd.type = "ORTHO"
cd.ortho_scale = 108
cam = bpy.data.objects.new("cam", cd)
scene.collection.objects.link(cam)
cam.location = d*400
zc = d.normalized()
xc = up.cross(zc).normalized()
yc = zc.cross(xc)
cam.rotation_euler = Matrix((xc, yc, zc)).transposed().to_euler()
scene.camera = cam

name = f"{CONFIG}{'' if not OPAL else f'{OPAL_DENSITY:g}'}_d{DENSITY:g}_{VIEW}"
path = OUT / f"{name}.png"
scene.render.filepath = str(OUT / name)
bpy.ops.render.render(write_still=True)

img = bpy.data.images.load(str(path))
px = np.array(img.pixels[:], dtype=np.float32).reshape(img.size[1], img.size[0], 4)
alpha = px[..., 3]
lum = 0.2126*px[..., 0] + 0.7152*px[..., 1] + 0.0722*px[..., 2]
mask = alpha > 0.995
# Drop a 6 % rim so the silhouette edge does not dominate.
yy, xx = np.mgrid[0:alpha.shape[0], 0:alpha.shape[1]]
cy, cx = np.argwhere(mask).mean(axis=0)
r = np.sqrt((yy - cy)**2 + (xx - cx)**2)
mask &= r < 0.94*np.sqrt(mask.sum()/math.pi)
v = lum[mask]
res = {"config": CONFIG, "density": DENSITY, "view": VIEW, "leds": len(leds),
       "mean": round(float(v.mean()), 4), "cv": round(float(v.std()/v.mean()), 3),
       "p5_p95": round(float(np.percentile(v, 5)/np.percentile(v, 95)), 3)}
print("GLOW " + json.dumps(res))
