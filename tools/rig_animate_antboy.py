"""Author game-ready NLA clips for Antboy on the existing 16-bone rig.

The source GLB already contains the skinned mesh, bone names, and weights that
`src/player/antboy_pose.gd` depends on. This script imports it, adds looping
locomotion and one-shot action clips, pushes every clip to its own NLA track,
and re-exports a GLB that Godot imports as named `AnimationPlayer` animations.

Run:
    blender --background --factory-startup --python-exit-code 1 \
        --python tools/rig_animate_antboy.py
"""

import math
import shutil
import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Vector

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "assets" / "models" / "antboy.glb"
BACKUP = ROOT / ".tools" / "backup" / "antboy.static.glb"

FPS = 30
BONES = [
    "Hips", "Spine", "Head",
    "UpperArm.L", "Forearm.L", "Hand.L",
    "UpperArm.R", "Forearm.R", "Hand.R",
    "Thigh.L", "Shin.L", "Foot.L",
    "Thigh.R", "Shin.R", "Foot.R",
]


def clear_scene() -> None:
    if bpy.context.object and bpy.context.object.mode != "OBJECT":
        bpy.ops.object.mode_set(mode="OBJECT")
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete(use_global=False)
    for block in (bpy.data.meshes, bpy.data.armatures, bpy.data.actions,
                  bpy.data.materials, bpy.data.images):
        for item in list(block):
            if item.users == 0:
                block.remove(item)


def local_axis(arm: bpy.types.Object, bone: str, world: Vector) -> Vector:
    rest = arm.data.bones[bone].matrix_local.to_3x3()
    return (rest.inverted() @ world).normalized()


def bind_axes(arm: bpy.types.Object) -> dict[str, dict[str, Vector]]:
    axes = {}
    for name in BONES:
        axes[name] = {
            "x": local_axis(arm, name, Vector((1, 0, 0))),
            "y": local_axis(arm, name, Vector((0, 1, 0))),
            "z": local_axis(arm, name, Vector((0, 0, 1))),
        }
    return axes


def reset_pose(arm: bpy.types.Object) -> None:
    for pose_bone in arm.pose.bones:
        pose_bone.rotation_mode = "QUATERNION"
        pose_bone.rotation_quaternion = (1, 0, 0, 0)
        pose_bone.location = (0, 0, 0)
        pose_bone.scale = (1, 1, 1)


def set_pose(arm, axes, rotations, hips_offset=(0, 0, 0)):
    """rotations: {bone: (rx, ry, rz)} in radians around rest/armature axes."""
    reset_pose(arm)
    for name, angles in rotations.items():
        if name not in axes:
            continue
        pose_bone = arm.pose.bones[name]
        quat = Matrix.Identity(3).to_quaternion()
        for axis, angle in zip(("x", "y", "z"), angles):
            if abs(angle) > 1e-9:
                quat = quat @ Matrix.Rotation(angle, 3, axes[name][axis]).to_quaternion()
        pose_bone.rotation_quaternion = quat
    hips = arm.pose.bones["Hips"]
    rest = hips.bone.matrix_local.to_3x3()
    hips.location = rest.inverted() @ Vector(hips_offset)


def key_pose(arm, frame: int) -> None:
    for name in BONES:
        pose_bone = arm.pose.bones[name]
        pose_bone.keyframe_insert("rotation_quaternion", frame=frame, group=name)
    hips = arm.pose.bones["Hips"]
    hips.keyframe_insert("location", frame=frame, group="Hips")


def new_action(arm, name: str) -> bpy.types.Action:
    action = bpy.data.actions.new(name)
    action.use_fake_user = True
    arm.animation_data.action = action
    return action


def finish_action(arm, action: bpy.types.Action, start: int, end: int,
                  interpolation: str = "BEZIER") -> None:
    action.use_frame_range = True
    action.frame_start = start
    action.frame_end = end
    for fcurve in action.fcurves:
        for point in fcurve.keyframe_points:
            point.interpolation = interpolation
            point.handle_left_type = "AUTO_CLAMPED"
            point.handle_right_type = "AUTO_CLAMPED"
    track = arm.animation_data.nla_tracks.new()
    track.name = action.name
    strip = track.strips.new(action.name, start, action)
    strip.name = action.name
    strip.action_frame_start = start
    strip.action_frame_end = end
    arm.animation_data.action = None


def sample_clip(arm, axes, name, frames, pose_fn, step=2):
    action = new_action(arm, name)
    for frame in range(frames[0], frames[1] + 1, step):
        t = (frame - frames[0]) / max(1, frames[1] - frames[0])
        rotations, offset = pose_fn(t)
        set_pose(arm, axes, rotations, offset)
        key_pose(arm, frame)
    # Guarantee an exact final key so loops close cleanly.
    final_rot, final_offset = pose_fn(1.0)
    set_pose(arm, axes, final_rot, final_offset)
    key_pose(arm, frames[1])
    finish_action(arm, action, frames[0], frames[1])


def keyed_clip(arm, axes, name, keys, interpolation="BEZIER"):
    """keys: [(frame, rotations, hips_offset), ...]"""
    action = new_action(arm, name)
    for frame, rotations, offset in keys:
        set_pose(arm, axes, rotations, offset)
        key_pose(arm, frame)
    finish_action(arm, action, keys[0][0], keys[-1][0], interpolation)


def idle(t):
    phase = math.tau * t
    breathe = math.sin(phase)
    sway = math.sin(phase + 0.6)
    rotations = {
        "Spine": (0.028 + 0.014 * breathe, 0.0, 0.018 * sway),
        "Head": (-0.018 * breathe, 0.02 * sway, -0.02 * sway),
        "UpperArm.L": (0.035 + 0.03 * breathe, 0.0, -0.06),
        "UpperArm.R": (0.035 + 0.03 * math.sin(phase + 0.35), 0.0, 0.06),
        "Forearm.L": (-0.05 - 0.02 * breathe, 0.0, 0.0),
        "Forearm.R": (-0.05 - 0.02 * breathe, 0.0, 0.0),
        "Thigh.L": (0.01 * sway, 0.0, 0.0),
        "Thigh.R": (-0.01 * sway, 0.0, 0.0),
    }
    return rotations, (0.0, 0.0, 0.008 * breathe - 0.004)


def walk(t):
    phase = math.tau * t
    stride = math.sin(phase)
    bounce = math.cos(phase * 2.0)
    lift_l = max(0.0, -stride)
    lift_r = max(0.0, stride)
    rotations = {
        "Hips": (0.02, 0.0, 0.04 * stride),
        "Spine": (0.065 + 0.018 * bounce, 0.0, -0.06 * stride),
        "Head": (-0.02 * bounce, 0.0, 0.03 * stride),
        "UpperArm.L": (0.52 * stride, 0.0, -0.05),
        "UpperArm.R": (-0.52 * stride, 0.0, 0.05),
        "Forearm.L": (0.22 + 0.20 * abs(stride), 0.0, 0.0),
        "Forearm.R": (0.22 + 0.20 * abs(stride), 0.0, 0.0),
        "Thigh.L": (0.55 * stride, 0.0, 0.0),
        "Thigh.R": (-0.55 * stride, 0.0, 0.0),
        "Shin.L": (-0.15 - 0.60 * lift_l, 0.0, 0.0),
        "Shin.R": (-0.15 - 0.60 * lift_r, 0.0, 0.0),
        "Foot.L": (0.10 + 0.15 * lift_l, 0.0, 0.0),
        "Foot.R": (0.10 + 0.15 * lift_r, 0.0, 0.0),
    }
    return rotations, (0.0, 0.0, 0.018 * bounce)


def run(t):
    phase = math.tau * t
    stride = math.sin(phase)
    bounce = math.cos(phase * 2.0)
    lift_l = max(0.0, -stride)
    lift_r = max(0.0, stride)
    rotations = {
        "Hips": (0.05, 0.0, 0.08 * stride),
        "Spine": (0.18 + 0.03 * bounce, 0.0, -0.10 * stride),
        "Head": (-0.08 - 0.02 * bounce, 0.0, 0.05 * stride),
        "UpperArm.L": (0.90 * stride - 0.10, 0.0, -0.04),
        "UpperArm.R": (-0.90 * stride - 0.10, 0.0, 0.04),
        "Forearm.L": (0.95 + 0.15 * abs(stride), 0.0, 0.0),
        "Forearm.R": (0.95 + 0.15 * abs(stride), 0.0, 0.0),
        "Thigh.L": (0.85 * stride - 0.05, 0.0, 0.0),
        "Thigh.R": (-0.85 * stride - 0.05, 0.0, 0.0),
        "Shin.L": (-0.30 - 1.00 * lift_l, 0.0, 0.0),
        "Shin.R": (-0.30 - 1.00 * lift_r, 0.0, 0.0),
        "Foot.L": (0.15 + 0.25 * lift_l, 0.0, 0.0),
        "Foot.R": (0.15 + 0.25 * lift_r, 0.0, 0.0),
    }
    return rotations, (0.0, 0.0, 0.040 * bounce + 0.010)


def climb(t):
    phase = math.tau * t
    reach = math.sin(phase)
    rotations = {
        "Hips": (0.06, 0.0, 0.06 * reach),
        "Spine": (0.14, 0.0, -0.08 * reach),
        "Head": (-0.10, 0.0, 0.04 * reach),
        "UpperArm.L": (2.55 + 0.30 * reach, 0.0, -0.15),
        "UpperArm.R": (2.55 - 0.30 * reach, 0.0, 0.15),
        "Forearm.L": (0.25 + 0.10 * reach, 0.0, 0.0),
        "Forearm.R": (0.25 - 0.10 * reach, 0.0, 0.0),
        "Thigh.L": (0.75 + 0.35 * reach, 0.0, 0.0),
        "Thigh.R": (0.75 - 0.35 * reach, 0.0, 0.0),
        "Shin.L": (-1.05 - 0.20 * reach, 0.0, 0.0),
        "Shin.R": (-1.05 + 0.20 * reach, 0.0, 0.0),
        "Foot.L": (0.15, 0.0, 0.0),
        "Foot.R": (0.15, 0.0, 0.0),
    }
    return rotations, (0.0, 0.0, 0.02 * math.sin(phase * 2.0))


def carry(t):
    phase = math.tau * t
    breathe = math.sin(phase)
    rotations = {
        "Spine": (0.09 + 0.012 * breathe, 0.0, 0.0),
        "Head": (-0.03 + 0.015 * breathe, 0.0, 0.0),
        "UpperArm.L": (1.15 + 0.035 * breathe, 0.0, -0.22),
        "UpperArm.R": (1.15 + 0.035 * breathe, 0.0, 0.22),
        "Forearm.L": (0.85 + 0.025 * breathe, 0.0, 0.0),
        "Forearm.R": (0.85 + 0.025 * breathe, 0.0, 0.0),
        "Thigh.L": (0.02 + 0.015 * breathe, 0.0, 0.0),
        "Thigh.R": (-0.02 - 0.015 * breathe, 0.0, 0.0),
    }
    return rotations, (0.0, 0.0, 0.006 * breathe - 0.003)


def main() -> None:
    clear_scene()
    bpy.ops.import_scene.gltf(filepath=str(SOURCE))

    armature = next((o for o in bpy.data.objects if o.type == "ARMATURE"), None)
    if armature is None:
        raise SystemExit("No armature found in antboy.glb")
    # Idempotent: drop any clips from a previous run before authoring fresh ones.
    if armature.animation_data is not None:
        armature.animation_data_clear()
    for stale in list(bpy.data.actions):
        bpy.data.actions.remove(stale)
    armature.animation_data_create()
    axes = bind_axes(armature)

    bpy.context.scene.render.fps = FPS

    sample_clip(armature, axes, "idle", (1, 91), idle)
    sample_clip(armature, axes, "walk", (1, 31), walk)
    sample_clip(armature, axes, "run", (1, 21), run)
    sample_clip(armature, axes, "climb", (1, 41), climb)
    sample_clip(armature, axes, "carry", (1, 61), carry)

    N = (0.0, 0.0, 0.0)
    jump_keys = [
        (1, {}, N),
        (5, {"Thigh.L": (0.55, 0, 0), "Thigh.R": (0.55, 0, 0),
             "Shin.L": (-1.10, 0, 0), "Shin.R": (-1.10, 0, 0),
             "Foot.L": (0.45, 0, 0), "Foot.R": (0.45, 0, 0),
             "Spine": (0.28, 0, 0), "Head": (-0.12, 0, 0),
             "UpperArm.L": (-0.65, 0, -0.06), "UpperArm.R": (-0.65, 0, 0.06),
             "Forearm.L": (0.35, 0, 0), "Forearm.R": (0.35, 0, 0)},
         (0, 0, -0.12)),
        (9, {"Thigh.L": (0.05, 0, 0), "Thigh.R": (0.05, 0, 0),
             "Shin.L": (-0.10, 0, 0), "Shin.R": (-0.10, 0, 0),
             "Foot.L": (-0.35, 0, 0), "Foot.R": (-0.35, 0, 0),
             "Spine": (-0.08, 0, 0), "Head": (0.05, 0, 0),
             "UpperArm.L": (2.35, 0, -0.12), "UpperArm.R": (2.35, 0, 0.12),
             "Forearm.L": (0.15, 0, 0), "Forearm.R": (0.15, 0, 0)},
         (0, 0, 0.12)),
        (16, {"Thigh.L": (0.90, 0, 0), "Thigh.R": (0.62, 0, 0),
              "Shin.L": (-1.45, 0, 0), "Shin.R": (-1.10, 0, 0),
              "Foot.L": (0.25, 0, 0), "Foot.R": (0.25, 0, 0),
              "Spine": (0.16, 0, 0), "Head": (-0.08, 0, 0),
              "UpperArm.L": (1.55, 0, -0.22), "UpperArm.R": (1.55, 0, 0.22),
              "Forearm.L": (0.45, 0, 0), "Forearm.R": (0.45, 0, 0)},
         (0, 0, 0.03)),
        (24, {"Thigh.L": (0.35, 0, 0), "Thigh.R": (0.35, 0, 0),
              "Shin.L": (-0.65, 0, 0), "Shin.R": (-0.65, 0, 0),
              "Foot.L": (0.20, 0, 0), "Foot.R": (0.20, 0, 0),
              "Spine": (0.10, 0, 0),
              "UpperArm.L": (0.90, 0, -0.10), "UpperArm.R": (0.90, 0, 0.10),
              "Forearm.L": (0.30, 0, 0), "Forearm.R": (0.30, 0, 0)},
         (0, 0, -0.02)),
        (28, {"Thigh.L": (0.62, 0, 0), "Thigh.R": (0.62, 0, 0),
              "Shin.L": (-1.25, 0, 0), "Shin.R": (-1.25, 0, 0),
              "Foot.L": (0.50, 0, 0), "Foot.R": (0.50, 0, 0),
              "Spine": (0.32, 0, 0), "Head": (-0.16, 0, 0),
              "UpperArm.L": (0.50, 0, -0.05), "UpperArm.R": (0.50, 0, 0.05),
              "Forearm.L": (0.40, 0, 0), "Forearm.R": (0.40, 0, 0)},
         (0, 0, -0.14)),
        (34, {}, N),
    ]
    keyed_clip(armature, axes, "jump", jump_keys)

    attack_keys = [
        (1, {}, N),
        (5, {"Spine": (0.06, 0.0, 0.35), "Head": (0.0, 0.0, -0.12),
             "UpperArm.R": (-0.75, 0, 0.10), "Forearm.R": (1.15, 0, 0),
             "UpperArm.L": (0.35, 0, -0.08), "Forearm.L": (0.55, 0, 0),
             "Thigh.L": (0.15, 0, 0), "Thigh.R": (-0.15, 0, 0)},
         (0, 0, -0.03)),
        (9, {"Spine": (0.10, 0.0, -0.42), "Head": (-0.04, 0.0, 0.18),
             "UpperArm.R": (1.65, 0.0, -0.15), "Forearm.R": (0.10, 0, 0),
             "Hand.R": (0.10, 0, 0),
             "UpperArm.L": (-0.45, 0, -0.05), "Forearm.L": (0.65, 0, 0),
             "Thigh.L": (0.22, 0, 0), "Thigh.R": (-0.18, 0, 0),
             "Shin.L": (0.15, 0, 0)},
         (0, 0, -0.02)),
        (14, {"Spine": (0.06, 0.0, -0.20), "Head": (-0.02, 0.0, 0.08),
              "UpperArm.R": (1.05, 0, -0.08), "Forearm.R": (0.45, 0, 0),
              "UpperArm.L": (-0.20, 0, -0.05), "Forearm.L": (0.55, 0, 0)},
         (0, 0, 0)),
        (21, {}, N),
    ]
    keyed_clip(armature, axes, "attack", attack_keys)

    # Remove helper/default objects and export only the rig + skinned mesh.
    bpy.ops.object.select_all(action="DESELECT")
    armature.select_set(True)
    for child in armature.children:
        child.select_set(True)
    bpy.context.view_layer.objects.active = armature

    BACKUP.parent.mkdir(parents=True, exist_ok=True)
    if not BACKUP.exists():
        shutil.copy2(SOURCE, BACKUP)

    bpy.ops.export_scene.gltf(
        filepath=str(SOURCE),
        export_format="GLB",
        use_selection=True,
        export_yup=True,
        export_apply=True,
        export_materials="EXPORT",
        export_skins=True,
        export_animations=True,
        export_animation_mode="NLA_TRACKS",
        export_merge_animation="NLA_TRACK",
        export_nla_strips=True,
        export_force_sampling=True,
        export_optimize_animation_size=True,
        export_anim_slide_to_zero=True,
        export_rest_position_armature=True,
    )
    print("Exported", SOURCE)


if __name__ == "__main__":
    main()
