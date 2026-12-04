"""Author cosmetic + mechanical NLA clips for the vehicle GLBs.

The vehicles are rigged as named pivot hierarchies (`MainRotor`, `TailRotor`,
`TankTurret`, `TankBarrel`, wheels, doors). Those names are used by the gameplay
scripts, so this script preserves the hierarchy and animates only:

  * body/hull meshes  -> idle_engine / move / fire
  * BladeArm*         -> move (rotor flap)
  * MainRotor/TailRotor -> rotor_spin (helicopter)
  * TankTurret/TankBarrel -> turret_aim (authoring reference)

Gameplay-critical wheel/turret motion stays procedural because it is driven by
player input at variable speed. Blender Z is Godot up; Blender -Y is Godot +Z.

Run:
    blender --background --factory-startup --python-exit-code 1 \
        --python tools/rig_animate_vehicles.py -- [car|tank|helicopter]
"""

import math
import shutil
import sys
from pathlib import Path

import bpy
from mathutils import Vector

ROOT = Path(__file__).resolve().parents[1]
MODELS = ROOT / "assets" / "models"
BACKUP = ROOT / ".tools" / "backup"
FPS = 30

VEHICLES = {
    "car": {
        "body": ["CarTrim", "Unibody-convcol"],
        "extras": {},
    },
    "tank": {
        "body": ["TankHullMesh"],
        "extras": {
            "move": ["LeftTrack", "RightTrack"],
        },
    },
    "helicopter": {
        "body": ["HelicopterHull"],
        "extras": {
            "move": ["BladeArm", "BladeArm.001", "BladeArm.002", "BladeArm.003"],
        },
    },
}


def clear_scene() -> None:
    if bpy.context.object and bpy.context.object.mode != "OBJECT":
        bpy.ops.object.mode_set(mode="OBJECT")
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete(use_global=False)
    for block in (bpy.data.meshes, bpy.data.actions, bpy.data.armatures,
                  bpy.data.materials, bpy.data.images, bpy.data.cameras,
                  bpy.data.lights):
        for item in list(block):
            if item.users == 0:
                block.remove(item)


def reset_animations() -> None:
    for obj in bpy.data.objects:
        if obj.animation_data is not None:
            obj.animation_data_clear()
    for action in list(bpy.data.actions):
        bpy.data.actions.remove(action)


def base_transform(obj):
    return obj.location.copy(), obj.rotation_euler.copy()


def push_action(obj, clip, action, start, end):
    action.use_frame_range = True
    action.frame_start = start
    action.frame_end = end
    for fcurve in action.fcurves:
        for point in fcurve.keyframe_points:
            point.interpolation = "BEZIER"
            point.handle_left_type = "AUTO_CLAMPED"
            point.handle_right_type = "AUTO_CLAMPED"
    data = obj.animation_data
    track = data.nla_tracks.new()
    track.name = clip
    strip = track.strips.new(clip, start, action)
    strip.name = clip
    data.action = None


def sample_object(obj, clip, frames, fn, step=1):
    obj.rotation_mode = "XYZ"
    base_loc, base_rot = base_transform(obj)
    action = bpy.data.actions.new(f"{obj.name}_{clip}")
    obj.animation_data_create()
    obj.animation_data.action = action
    for frame in range(frames[0], frames[1] + 1, step):
        t = (frame - frames[0]) / max(1, frames[1] - frames[0])
        loc_off, rot_off = fn(t)
        obj.location = base_loc + Vector(loc_off)
        obj.rotation_euler = (base_rot.x + rot_off[0], base_rot.y + rot_off[1],
                              base_rot.z + rot_off[2])
        obj.keyframe_insert("location", frame=frame)
        obj.keyframe_insert("rotation_euler", frame=frame)
    push_action(obj, clip, action, frames[0], frames[1])


def body_idle(t):
    phase = math.tau * 4.0 * t
    return (0.0, 0.0, 0.0028 * math.sin(phase)), (0.0012 * math.sin(phase + 0.7), 0.0, 0.0)


def body_move(t):
    phase = math.tau * 6.0 * t
    return (0.0, 0.0, 0.0060 * math.sin(phase)), (
        0.0040 * math.sin(phase + 0.5), 0.0, 0.0015 * math.sin(phase * 0.5))


def body_fire(t):
    # Fast backward kick, slower settle.
    kick = math.sin(math.pi * min(1.0, t / 0.42)) if t < 0.42 else 0.0
    settle = math.exp(-5.0 * max(0.0, t - 0.42)) * math.sin(18.0 * max(0.0, t - 0.42))
    amount = kick + 0.25 * settle
    return (0.0, -0.045 * amount, 0.012 * abs(amount)), (-0.030 * amount, 0.0, 0.0)


def track_move(t):
    phase = math.tau * 8.0 * t
    return (0.0, 0.0, 0.0018 * math.sin(phase)), (0.0, 0.0, 0.0)


def blade_flap(index):
    def fn(t):
        phase = math.tau * 3.0 * t + index * math.pi * 0.5
        return (0.0, 0.0, 0.0), (0.035 * math.sin(phase), 0.0, 0.0)
    return fn


def rotor_spin(main, tail):
    def main_fn(t):
        return (0.0, 0.0, 0.0), (0.0, 0.0, math.tau * t)

    def tail_fn(t):
        return (0.0, 0.0, 0.0), (math.tau * 1.8 * t, 0.0, 0.0)

    sample_object(main, "rotor_spin", (1, 31), main_fn, step=1)
    sample_object(tail, "rotor_spin", (1, 31), tail_fn, step=1)


def turret_aim(turret, barrel):
    def turret_fn(t):
        return (0.0, 0.0, 0.0), (0.0, 0.0, 0.36 * math.sin(math.tau * t))

    def barrel_fn(t):
        return (0.0, 0.0, 0.0), (0.08 * (0.5 + 0.5 * math.sin(math.tau * t)), 0.0, 0.0)

    sample_object(turret, "turret_aim", (1, 61), turret_fn, step=2)
    sample_object(barrel, "turret_aim", (1, 61), barrel_fn, step=2)


def build(name: str) -> None:
    spec = VEHICLES[name]
    source = MODELS / f"{name}.glb"
    clear_scene()
    bpy.ops.import_scene.gltf(filepath=str(source))
    reset_animations()
    bpy.context.scene.render.fps = FPS

    body_objects = [bpy.data.objects[o] for o in spec["body"] if bpy.data.objects.get(o)]
    if not body_objects:
        raise SystemExit(f"{name}: no body objects found")

    for clip, fn in (("idle_engine", body_idle), ("move", body_move), ("fire", body_fire)):
        for obj in body_objects:
            sample_object(obj, clip, (1, 61) if clip == "idle_engine" else
                         (1, 31) if clip == "move" else (1, 13), fn, step=1)

    for obj_name in spec["extras"].get("move", []):
        obj = bpy.data.objects.get(obj_name)
        if obj is None:
            continue
        if obj_name.startswith("BladeArm"):
            index = "".join(ch for ch in obj_name if ch.isdigit())
            sample_object(obj, "move", (1, 31), blade_flap(int(index or 0)), step=2)
        else:
            sample_object(obj, "move", (1, 31), track_move, step=2)

    if name == "helicopter":
        rotor_spin(bpy.data.objects["MainRotor"], bpy.data.objects["TailRotor"])
    if name == "tank":
        turret_aim(bpy.data.objects["TankTurret"], bpy.data.objects["TankBarrel"])

    # Mute every track before export. The glTF NLA exporter unmutes only the
    # track being baked for the current object; leaving tracks live causes other
    # objects' clips (tracks, turret, rotors) to bleed into every animation.
    for obj in bpy.data.objects:
        data = obj.animation_data
        if data is None:
            continue
        data.use_nla = True
        for track in data.nla_tracks:
            track.mute = True

    bpy.ops.object.select_all(action="SELECT")
    BACKUP.mkdir(parents=True, exist_ok=True)
    backup = BACKUP / f"{name}.static.glb"
    if not backup.exists():
        # The on-disk GLB may already be animated; keep the original once.
        shutil.copy2(source, backup)

    bpy.ops.export_scene.gltf(
        filepath=str(source),
        export_format="GLB",
        use_selection=True,
        export_yup=True,
        export_apply=True,
        export_materials="EXPORT",
        export_animations=True,
        export_animation_mode="NLA_TRACKS",
        export_merge_animation="NLA_TRACK",
        export_nla_strips=True,
        export_force_sampling=True,
        export_optimize_animation_size=True,
        export_anim_slide_to_zero=True,
    )
    print("Exported", source)


def main() -> None:
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    targets = args if args else list(VEHICLES)
    for target in targets:
        if target not in VEHICLES:
            raise SystemExit(f"unknown vehicle {target}")
        build(target)


if __name__ == "__main__":
    main()
