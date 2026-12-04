"""Render workbench contact-sheet frames for an arbitrary rigged GLB.

Run:
    blender --background --factory-startup --python-exit-code 1 \
        --python tools/render_clip_preview.py -- <source.glb> <out_dir>
"""

import sys
from pathlib import Path

import bpy
from mathutils import Vector

CLIPS = {
    "idle": [1, 23, 46, 68],
    "walk": [1, 8, 16, 24],
    "run": [1, 6, 11, 16],
    "attack": [1, 5, 9, 14],
    "jump": [5, 9, 16, 28],
    "climb": [1, 11, 21, 31],
    "carry": [1, 16, 31, 46],
}


def main() -> None:
    args = sys.argv[sys.argv.index("--") + 1:]
    source = Path(args[0])
    out = Path(args[1])
    out.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(source))

    armature = next(o for o in bpy.data.objects if o.type == "ARMATURE")
    if armature.animation_data is not None:
        for track in armature.animation_data.nla_tracks:
            track.mute = True

    scene = bpy.context.scene
    scene.render.engine = "BLENDER_WORKBENCH"
    scene.display.shading.light = "STUDIO"
    scene.display.shading.color_type = "MATERIAL"
    scene.display.shading.show_shadows = True
    scene.display.shading.show_cavity = True
    scene.render.resolution_x = 360
    scene.render.resolution_y = 480
    scene.render.film_transparent = False
    scene.world = bpy.data.worlds.new("QAWorld")
    scene.world.color = (0.045, 0.05, 0.06)

    camera_data = bpy.data.cameras.new("QACam")
    camera = bpy.data.objects.new("QACam", camera_data)
    scene.collection.objects.link(camera)
    camera.location = (3.1, -4.4, 2.4)
    target = Vector((0.0, 0.0, 1.02))
    camera.rotation_euler = (target - camera.location).to_track_quat("-Z", "Y").to_euler()
    camera_data.lens = 62
    scene.camera = camera

    for clip, frames in CLIPS.items():
        action = bpy.data.actions.get(clip)
        if action is None:
            print("missing", clip)
            continue
        armature.animation_data.action = action
        for frame in frames:
            scene.frame_set(frame)
            path = out / f"{clip}_{frame:03d}.png"
            scene.render.filepath = str(path)
            bpy.ops.render.render(write_still=True)
            print("wrote", path)


if __name__ == "__main__":
    main()
