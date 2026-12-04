"""Headless Blender probe: inspect an imported GLB rig before authoring clips.

Run:
    blender --background --factory-startup --python tools/probe_glb.py -- <path.glb>
"""

import sys
from pathlib import Path

import bpy
from mathutils import Vector

argv = sys.argv
path = argv[argv.index("--") + 1] if "--" in argv else ""
if not path:
    raise SystemExit("usage: probe_glb.py -- <path.glb>")

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=path)

print("=== OBJECTS ===")
for ob in bpy.data.objects:
    print(f"{ob.name:28s} type={ob.type:10s} parent={ob.parent.name if ob.parent else '-'}")
    if ob.type == "ARMATURE":
        print("  bones:")
        for b in ob.data.bones:
            local = b.matrix_local
            head = local.translation
            tail = head + local.to_3x3() @ Vector((0, b.length, 0))
            print(f"    {b.name:14s} parent={b.parent.name if b.parent else '-':12s}"
                  f" head=({head.x:.3f},{head.y:.3f},{head.z:.3f})"
                  f" tail=({tail.x:.3f},{tail.y:.3f},{tail.z:.3f})"
                  f" roll_axis_x={tuple(round(v,3) for v in (local.to_3x3().inverted() @ Vector((1,0,0))))}")
    if ob.type == "MESH":
        groups = [g.name for g in ob.vertex_groups]
        print(f"  verts={len(ob.data.vertices)} groups={groups}")
        mods = [(m.name, m.type) for m in ob.modifiers]
        print(f"  modifiers={mods}")

print("=== ACTIONS ===")
for a in bpy.data.actions:
    print(a.name, a.frame_range[:])
