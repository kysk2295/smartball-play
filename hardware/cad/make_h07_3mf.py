#!/usr/bin/env python3
"""Write ready-to-slice OrcaSlicer / Bambu Studio projects (.3mf) for the H0.7 prints.

The lattice is not drawn in the STL: the hemispheres are solid meshes and the slicer
fills them with sparse gyroid infill. The outer 4 mm skin is made denser by loading
modifier_skin_*.stl as a *modifier* part with its own infill. That setup is easy to get
wrong by hand, so it is written into the projects here:

  H07_TPU_shells.3mf    shell_top + shell_bottom (10 % gyroid, skin modifier 45 %), 3 plugs (100 %)
  H07_TPU_coupons.3mf   lattice cubes 10/15/20 %, skin plates 2/3/4 mm (+ 4 mm at 25 %), lock sectors (+ skin
                        modifiers), TPU fit block
  H07_PETG_parts.3mf    core, coil holder/cap, speaker cup, 3 screw posts, dock, PETG fit block

Printer/process/filament settings come from the H0.6 TPU project (generic 256 x 256 printer,
0.4 nozzle, 0.2 mm layers, tree supports on the plate); the PETG project changes the filament
and infill. Change the printer to the real one after opening. Check by slicing:
  /Applications/OrcaSlicer.app/Contents/MacOS/OrcaSlicer --slice 0 --outputdir <dir> <file.3mf>

.venv-cad/bin/python hardware/cad/make_h07_3mf.py
"""
import json
import struct
import uuid
import zipfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
EXPORT = HERE.parent / "exports" / "H0.7" / "print_stl"
TEMPLATE = HERE.parent / "exports" / "H0.6" / "print_stl" / "TPU_opal_shell" / "H06_shells_both.3mf"
BED = 256.0
SKIN_INFILL = "45%"


def read_stl(path):
    data = path.read_bytes()
    tris = []
    if data[:5] == b"solid" and b"facet" in data[:400]:
        pts = [tuple(map(float, l.split()[1:4])) for l in data.decode().splitlines() if l.strip().startswith("vertex")]
        tris = [pts[i:i + 3] for i in range(0, len(pts), 3)]
    else:
        n = struct.unpack("<I", data[80:84])[0]
        for i in range(n):
            v = struct.unpack("<12f", data[84 + i*50:84 + i*50 + 48])
            tris.append([v[3:6], v[6:9], v[9:12]])
    index, verts, faces = {}, [], []
    for t in tris:
        ids = []
        for p in t:
            k = (round(p[0], 5), round(p[1], 5), round(p[2], 5))
            if k not in index:
                index[k] = len(verts)
                verts.append(k)
            ids.append(index[k])
        if len(set(ids)) == 3:
            faces.append(ids)
    return verts, faces


def bbox(verts):
    xs, ys, zs = zip(*verts)
    return min(xs), max(xs), min(ys), max(ys), min(zs), max(zs)


def mesh_xml(oid, verts, faces):
    v = "".join(f'     <vertex x="{x:g}" y="{y:g}" z="{z:g}"/>\n' for x, y, z in verts)
    f = "".join(f'     <triangle v1="{a}" v2="{b}" v3="{c}"/>\n' for a, b, c in faces)
    return (f'  <object id="{oid}" p:UUID="{uuid.uuid4()}" type="model">\n   <mesh>\n    <vertices>\n{v}'
            f'    </vertices>\n    <triangles>\n{f}    </triangles>\n   </mesh>\n  </object>\n')


HEAD = ('<?xml version="1.0" encoding="UTF-8"?>\n<model unit="millimeter" xml:lang="en-US" '
        'xmlns="http://schemas.microsoft.com/3dmanufacturing/core/2015/02" '
        'xmlns:BambuStudio="http://schemas.bambulab.com/package/2021" '
        'xmlns:p="http://schemas.microsoft.com/3dmanufacturing/production/2015/06" requiredextensions="p">\n')
IDENT = "1 0 0 0 1 0 0 0 1 0 0 0"


def write_3mf(out, objects, settings):
    """objects: [{name, settings{}, parts:[(stl_path, subtype, settings{})]}]; placed on a shelf layout."""
    loaded = []
    for o in objects:
        parts = [(read_stl(p), sub, st, p.name) for p, sub, st in o["parts"]]
        allv = [v for (vv, _), sub, _, _ in parts if sub == "normal_part" for v in vv]
        loaded.append((o, parts, bbox(allv)))
    # Shelf packing on the bed with 15 mm gaps (room for brims, tree supports and the skirt).
    x, y, row_h, gap, place = 15.0, 15.0, 0.0, 15.0, []
    for o, parts, (x0, x1, y0, y1, z0, z1) in loaded:
        w, d = x1 - x0, y1 - y0
        if x + w > BED - 15:
            x, y, row_h = 15.0, y + row_h + gap, 0.0
        if y + d > BED - 15:
            raise ValueError(f"{out.name}: objects do not fit on one {BED:g} mm plate")
        place.append((x - x0, y - y0, -z0))
        x += w + gap
        row_h = max(row_h, d)

    files, rels, res, build, cfg = {}, [], [], [], []
    oid, pid = 1, 1
    for k, ((o, parts, _), (tx, ty, tz)) in enumerate(zip(loaded, place), 1):
        fname = f"3D/Objects/object_{k}.model"
        body, comps = [], []
        cfg.append(f'  <object id="{1000 + k}">\n    <metadata key="name" value="{o["name"]}"/>\n'
                   f'    <metadata key="extruder" value="1"/>\n')
        for key, val in o.get("settings", {}).items():
            cfg.append(f'    <metadata key="{key}" value="{val}"/>\n')
        for (verts, faces), sub, st, nm in parts:
            body.append(mesh_xml(oid, verts, faces))
            comps.append(f'    <component p:path="/{fname}" objectid="{oid}" p:UUID="{uuid.uuid4()}" transform="{IDENT}"/>\n')
            cfg.append(f'    <part id="{oid}" subtype="{sub}">\n      <metadata key="name" value="{nm}"/>\n'
                       f'      <metadata key="matrix" value="1 0 0 0 0 1 0 0 0 0 1 0 0 0 0 1"/>\n')
            for key, val in st.items():
                cfg.append(f'      <metadata key="{key}" value="{val}"/>\n')
            cfg.append('    </part>\n')
            oid += 1
        cfg.append('  </object>\n')
        files[fname] = HEAD + ' <metadata name="BambuStudio:3mfVersion">1</metadata>\n <resources>\n' + "".join(body) + ' </resources>\n <build/>\n</model>\n'
        rels.append(f' <Relationship Target="/{fname}" Id="rel-{k}" Type="http://schemas.microsoft.com/3dmanufacturing/2013/01/3dmodel"/>\n')
        res.append(f'  <object id="{1000 + k}" p:UUID="{uuid.uuid4()}" type="model">\n   <components>\n{"".join(comps)}   </components>\n  </object>\n')
        build.append(f'  <item objectid="{1000 + k}" p:UUID="{uuid.uuid4()}" transform="1 0 0 0 1 0 0 0 1 {tx:.4f} {ty:.4f} {tz:.4f}" printable="1"/>\n')
    files["3D/3dmodel.model"] = (HEAD + ' <metadata name="Application">BambuStudio-02.08.01.55</metadata>\n'
                                 ' <metadata name="OrcaSlicer">2.5.0</metadata>\n'
                                 ' <metadata name="BambuStudio:3mfVersion">1</metadata>\n <resources>\n' + "".join(res) +
                                 f' </resources>\n <build p:UUID="{uuid.uuid4()}">\n' + "".join(build) + ' </build>\n</model>\n')
    files["3D/_rels/3dmodel.model.rels"] = ('<?xml version="1.0" encoding="UTF-8"?>\n<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">\n'
                                            + "".join(rels) + '</Relationships>')
    inst = "".join(f'    <model_instance>\n      <metadata key="object_id" value="{1000 + k}"/>\n      <metadata key="instance_id" value="0"/>\n'
                   f'      <metadata key="identify_id" value="{100 + k}"/>\n    </model_instance>\n' for k in range(1, len(loaded) + 1))
    files["Metadata/model_settings.config"] = ('<?xml version="1.0" encoding="UTF-8"?>\n<config>\n' + "".join(cfg) +
                                               '  <plate>\n    <metadata key="plater_id" value="1"/>\n    <metadata key="plater_name" value=""/>\n'
                                               '    <metadata key="locked" value="false"/>\n' + inst + '  </plate>\n  <assemble>\n  </assemble>\n</config>\n')
    files["Metadata/project_settings.config"] = json.dumps(settings, indent=4, ensure_ascii=False)
    with zipfile.ZipFile(TEMPLATE) as z:
        files["[Content_Types].xml"] = z.read("[Content_Types].xml").decode()
        files["_rels/.rels"] = z.read("_rels/.rels").decode()
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
        for name, text in files.items():
            z.writestr(name, text)
    print(out.name, len(loaded), "objects")


def main():
    with zipfile.ZipFile(TEMPLATE) as z:
        tpu = json.loads(z.read("Metadata/project_settings.config"))
    tpu["print_settings_id"] = "SmartBall H0.7 TPU lattice + support"
    tpu["sparse_infill_density"], tpu["sparse_infill_pattern"] = "10%", "gyroid"

    petg = json.loads(json.dumps(tpu))
    petg.update({"print_settings_id": "SmartBall H0.7 PETG parts", "filament_settings_id": ["SmartBall PETG white"],
                 "filament_type": ["PETG"], "nozzle_temperature": ["240"], "nozzle_temperature_initial_layer": ["240"],
                 "hot_plate_temp": ["70"], "hot_plate_temp_initial_layer": ["70"],
                 "filament_max_volumetric_speed": ["10"], "sparse_infill_density": "40%",
                 "sparse_infill_pattern": "gyroid", "wall_loops": "3", "top_shell_layers": "4", "bottom_shell_layers": "4"})
    for k in ("textured_plate_temp", "textured_plate_temp_initial_layer", "cool_plate_temp", "cool_plate_temp_initial_layer",
              "eng_plate_temp", "eng_plate_temp_initial_layer"):
        if k in petg:
            petg[k] = ["70"]

    S, C = EXPORT / "TPU_opal_shell", EXPORT / "test_coupons"
    skin = lambda p: (p, "modifier_part", {"sparse_infill_density": SKIN_INFILL, "sparse_infill_pattern": "gyroid"})
    out = EXPORT
    write_3mf(out / "TPU_opal_shell" / "H07_TPU_shells.3mf", [
        {"name": "shell_top", "parts": [(S / "shell_top.stl", "normal_part", {}), skin(S / "modifier_skin_top.stl")]},
        {"name": "shell_bottom", "parts": [(S / "shell_bottom.stl", "normal_part", {}), skin(S / "modifier_skin_bottom.stl")]},
        *[{"name": f"screw_plug_{i}", "settings": {"sparse_infill_density": "100%"},
           "parts": [(S / "screw_plug.stl", "normal_part", {})]} for i in (1, 2, 3)],
    ], tpu)
    write_3mf(out / "test_coupons" / "H07_TPU_coupons.3mf", [
        *[{"name": f"lattice_cube_{d}", "settings": {"sparse_infill_density": f"{d}%"},
           "parts": [(C / "TPU" / "lattice_cube_40x40x20.stl", "normal_part", {})]} for d in (10, 15, 20)],
        *[{"name": f"skin_plate_{t}mm", "settings": {"sparse_infill_density": SKIN_INFILL},
           "parts": [(C / "TPU" / f"skin_plate_40x40x{t}.stl", "normal_part", {})]} for t in (2, 3, 4)],
        # Same 4 mm skin at a lighter infill: the 45 % skin makes the shells about 150 g (sliced).
        {"name": "skin_plate_4mm_25pct", "settings": {"sparse_infill_density": "25%"},
         "parts": [(C / "TPU" / "skin_plate_40x40x4.stl", "normal_part", {})]},
        {"name": "lock_sector_top", "parts": [(C / "TPU" / "lock_sector_top.stl", "normal_part", {}), skin(C / "TPU" / "lock_sector_skin_top.stl")]},
        {"name": "lock_sector_bottom", "parts": [(C / "TPU" / "lock_sector_bottom.stl", "normal_part", {}), skin(C / "TPU" / "lock_sector_skin_bottom.stl")]},
        {"name": "fit_block_tpu", "settings": {"sparse_infill_density": SKIN_INFILL}, "parts": [(C / "TPU" / "fit_block_tpu.stl", "normal_part", {})]},
        {"name": "screw_plug_test", "settings": {"sparse_infill_density": "100%"}, "parts": [(S / "screw_plug.stl", "normal_part", {})]},
    ], tpu)
    R = EXPORT / "rigid_PETG"
    post = {"wall_loops": "4"}   # solid walls round the M2 pilot so the thread bites
    write_3mf(out / "rigid_PETG" / "H07_PETG_parts.3mf", [
        *[{"name": n, "parts": [(R / f"{n}.stl", "normal_part", {})]}
          for n in ("dock_body", "dock_bottom", "base", "coil_holder", "lid", "shelf", "speaker_cup", "coil_cap")],
        *[{"name": f"screw_post_{i}", "settings": post, "parts": [(R / "screw_post.stl", "normal_part", {})]} for i in (1, 2, 3)],
        {"name": "fit_block_petg", "parts": [(C / "PETG" / "fit_block_petg.stl", "normal_part", {})]},
    ], petg)


if __name__ == "__main__":
    main()
