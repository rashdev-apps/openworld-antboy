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


def sample_clip(arm, axes, name, frames, pose_fn, step=1):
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


def catmull_rom_periodic(values, t):
    """Evaluate a smooth periodic Catmull-Rom spline over evenly spaced samples."""
    count = len(values)
    scaled = (t % 1.0) * count
    idx = int(math.floor(scaled))
    u = scaled - idx
    p0 = values[(idx - 1) % count]
    p1 = values[idx % count]
    p2 = values[(idx + 1) % count]
    p3 = values[(idx + 2) % count]
    u2 = u * u
    u3 = u2 * u
    return 0.5 * (
        (2.0 * p1)
        + (-p0 + p2) * u
        + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * u2
        + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * u3
    )


def idle(t):
    phase = math.tau * t
    breathe = math.sin(phase)
    sway = math.sin(phase + 0.7)
    rotations = {
        "Hips": (0.0, 0.0, 0.025 * sway),
        "Spine": (-0.022 - 0.014 * breathe, 0.0, -0.020 * sway),
        "Head": (0.020 + 0.014 * breathe, 0.0, 0.045 * math.sin(phase * 0.5 + 0.4)),
        "UpperArm.L": (0.03 + 0.025 * breathe, 0.055, -0.02),
        "UpperArm.R": (0.03 + 0.025 * math.sin(phase + 0.35), -0.055, 0.02),
        "Forearm.L": (0.24 + 0.03 * breathe, 0.0, 0.0),
        "Forearm.R": (0.24 + 0.03 * breathe, 0.0, 0.0),
        "Thigh.L": (0.04 + 0.012 * sway, 0.025, 0.0),
        "Thigh.R": (0.02 - 0.012 * sway, -0.025, 0.0),
        "Shin.L": (-0.07 - 0.01 * sway, 0.0, 0.0),
        "Shin.R": (-0.05 + 0.01 * sway, 0.0, 0.0),
        "Foot.L": (0.03, 0.0, 0.0),
        "Foot.R": (0.03, 0.0, 0.0),
    }
    return rotations, (0.010 * sway, 0.0, 0.007 * breathe - 0.004)


def walk(t):
    # 8-phase biomechanical walk cycle (t=0: Left heel strike, t=0.5: Right heel strike).
    phase = math.tau * t
    t_r = (t + 0.5) % 1.0

    # Thigh pitch (+ = forward, - = backward): smooth extension & forward reach.
    thigh_curve = (0.46, 0.25, 0.00, -0.24, -0.38, -0.18, 0.14, 0.40)
    # Knee flexion (<= 0 = bends backward): shock-absorption at loading, deep flex on swing pass.
    shin_curve = (-0.08, -0.24, -0.08, -0.16, -0.40, -0.82, -0.90, -0.28)
    # Desired world pitch of the foot (+ = heel down / toes up, - = toes down push-off).
    foot_world_curve = (0.20, 0.00, 0.00, -0.16, -0.34, -0.12, 0.03, 0.16)
    # Pelvis vertical bounce (lowest at double support 0.0/0.5, highest at mid-stance 0.25/0.75).
    hip_z_curve = (-0.028, -0.016, 0.020, 0.002, -0.028, -0.016, 0.020, 0.002)
    # Lateral weight shift toward stance foot (-X = Left stance, +X = Right stance).
    hip_x_curve = (0.000, -0.016, -0.022, -0.008, 0.000, 0.016, 0.022, 0.008)

    thigh_l = catmull_rom_periodic(thigh_curve, t)
    thigh_r = catmull_rom_periodic(thigh_curve, t_r)
    shin_l = min(-0.04, catmull_rom_periodic(shin_curve, t))
    shin_r = min(-0.04, catmull_rom_periodic(shin_curve, t_r))
    foot_l = catmull_rom_periodic(foot_world_curve, t) - (thigh_l + shin_l)
    foot_r = catmull_rom_periodic(foot_world_curve, t_r) - (thigh_r + shin_r)

    # Contralateral arm counter-swing: Left arm swings BACK when Left leg is FORWARD.
    cos_p = math.cos(phase)
    sin_2p = math.sin(2.0 * phase)
    arm_l = -0.42 * cos_p + 0.02
    arm_r = 0.42 * cos_p + 0.02
    fore_l = 0.46 - 0.18 * cos_p
    fore_r = 0.46 + 0.18 * cos_p

    # Spine leans slightly forward (-rx) and counter-rotates (+rz) against pelvic twist (-rz).
    hips_rz = -0.075 * cos_p
    spine_rz = 0.105 * cos_p

    rotations = {
        "Hips": (-0.02, 0.035 * math.sin(phase), hips_rz),
        "Spine": (-0.060 + 0.012 * sin_2p, -0.025 * math.sin(phase), spine_rz),
        "Head": (0.045 - 0.008 * sin_2p, 0.0, -0.035 * cos_p),
        "UpperArm.L": (arm_l, 0.055, -0.03 * cos_p),
        "UpperArm.R": (arm_r, -0.055, -0.03 * cos_p),
        "Forearm.L": (fore_l, 0.0, 0.0),
        "Forearm.R": (fore_r, 0.0, 0.0),
        "Thigh.L": (thigh_l, 0.015, 0.0),
        "Thigh.R": (thigh_r, -0.015, 0.0),
        "Shin.L": (shin_l, 0.0, 0.0),
        "Shin.R": (shin_r, 0.0, 0.0),
        "Foot.L": (foot_l, 0.0, 0.0),
        "Foot.R": (foot_r, 0.0, 0.0),
    }
    return rotations, (
        catmull_rom_periodic(hip_x_curve, t),
        0.0,
        catmull_rom_periodic(hip_z_curve, t),
    )


def run(t):
    phase = math.tau * t
    t_r = (t + 0.5) % 1.0

    thigh_curve = (0.76, 0.35, -0.15, -0.62, -0.48, 0.08, 0.68, 0.88)
    shin_curve = (-0.22, -0.52, -0.26, -0.45, -1.05, -1.40, -1.10, -0.38)
    foot_world_curve = (0.14, -0.02, -0.08, -0.42, -0.46, -0.18, 0.06, 0.16)
    # Run peaks during flight (push-off 0.375 / 0.875) and dips at mid-stance absorption (0.125 / 0.625).
    hip_z_curve = (-0.015, -0.048, -0.005, 0.042, -0.015, -0.048, -0.005, 0.042)

    thigh_l = catmull_rom_periodic(thigh_curve, t)
    thigh_r = catmull_rom_periodic(thigh_curve, t_r)
    shin_l = min(-0.08, catmull_rom_periodic(shin_curve, t))
    shin_r = min(-0.08, catmull_rom_periodic(shin_curve, t_r))
    foot_l = catmull_rom_periodic(foot_world_curve, t) - (thigh_l + shin_l)
    foot_r = catmull_rom_periodic(foot_world_curve, t_r) - (thigh_r + shin_r)

    cos_p = math.cos(phase)
    arm_l = -0.82 * cos_p + 0.10
    arm_r = 0.82 * cos_p + 0.10
    fore_l = 1.32 - 0.18 * cos_p
    fore_r = 1.32 + 0.18 * cos_p

    rotations = {
        "Hips": (-0.06, 0.04 * math.sin(phase), -0.105 * cos_p),
        "Spine": (-0.22 + 0.025 * math.cos(2.0 * phase), 0.0, 0.155 * cos_p),
        "Head": (0.16 - 0.015 * math.cos(2.0 * phase), 0.0, -0.055 * cos_p),
        "UpperArm.L": (arm_l, 0.075, -0.06 * cos_p),
        "UpperArm.R": (arm_r, -0.075, -0.06 * cos_p),
        "Forearm.L": (fore_l, 0.0, 0.0),
        "Forearm.R": (fore_r, 0.0, 0.0),
        "Thigh.L": (thigh_l, 0.02, 0.0),
        "Thigh.R": (thigh_r, -0.02, 0.0),
        "Shin.L": (shin_l, 0.0, 0.0),
        "Shin.R": (shin_r, 0.0, 0.0),
        "Foot.L": (foot_l, 0.0, 0.0),
        "Foot.R": (foot_r, 0.0, 0.0),
    }
    return rotations, (0.0, 0.0, catmull_rom_periodic(hip_z_curve, t))


def climb(t):
    phase = math.tau * t
    reach = math.sin(phase)
    rotations = {
        "Hips": (-0.05, 0.0, 0.06 * reach),
        "Spine": (-0.12, 0.0, -0.08 * reach),
        "Head": (0.10, 0.0, 0.04 * reach),
        "UpperArm.L": (2.45 + 0.32 * reach, 0.12, 0.0),
        "UpperArm.R": (2.45 - 0.32 * reach, -0.12, 0.0),
        "Forearm.L": (0.42 + 0.16 * reach, 0.0, 0.0),
        "Forearm.R": (0.42 - 0.16 * reach, 0.0, 0.0),
        "Thigh.L": (0.72 - 0.34 * reach, 0.04, 0.0),
        "Thigh.R": (0.72 + 0.34 * reach, -0.04, 0.0),
        "Shin.L": (-1.05 + 0.22 * reach, 0.0, 0.0),
        "Shin.R": (-1.05 - 0.22 * reach, 0.0, 0.0),
        "Foot.L": (0.20, 0.0, 0.0),
        "Foot.R": (0.20, 0.0, 0.0),
    }
    return rotations, (0.0, 0.0, 0.022 * math.sin(phase * 2.0))


def carry(t):
    phase = math.tau * t
    breathe = math.sin(phase)
    rotations = {
        "Spine": (0.05 + 0.012 * breathe, 0.0, 0.0),
        "Head": (-0.03 + 0.012 * breathe, 0.0, 0.0),
        "UpperArm.L": (1.02 + 0.030 * breathe, 0.12, -0.14),
        "UpperArm.R": (1.02 + 0.030 * breathe, -0.12, 0.14),
        "Forearm.L": (0.82 + 0.025 * breathe, 0.0, 0.0),
        "Forearm.R": (0.82 + 0.025 * breathe, 0.0, 0.0),
        "Thigh.L": (0.04 + 0.012 * breathe, 0.02, 0.0),
        "Thigh.R": (0.02 - 0.012 * breathe, -0.02, 0.0),
        "Shin.L": (-0.06, 0.0, 0.0),
        "Shin.R": (-0.06, 0.0, 0.0),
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
        (5, {"Thigh.L": (0.48, 0.02, 0), "Thigh.R": (0.48, -0.02, 0),
             "Shin.L": (-0.98, 0, 0), "Shin.R": (-0.98, 0, 0),
             "Foot.L": (0.38, 0, 0), "Foot.R": (0.38, 0, 0),
             "Spine": (-0.22, 0, 0), "Head": (0.14, 0, 0),
             "UpperArm.L": (-0.55, 0.08, 0), "UpperArm.R": (-0.55, -0.08, 0),
             "Forearm.L": (0.45, 0, 0), "Forearm.R": (0.45, 0, 0)},
         (0, 0, -0.10)),
        (10, {"Thigh.L": (0.18, 0.02, 0), "Thigh.R": (-0.08, -0.02, 0),
              "Shin.L": (-0.30, 0, 0), "Shin.R": (-0.18, 0, 0),
              "Foot.L": (-0.25, 0, 0), "Foot.R": (-0.28, 0, 0),
              "Spine": (0.04, 0, 0), "Head": (-0.04, 0, 0),
              "UpperArm.L": (2.05, 0.16, 0), "UpperArm.R": (2.05, -0.16, 0),
              "Forearm.L": (0.35, 0, 0), "Forearm.R": (0.35, 0, 0)},
         (0, 0, 0.09)),
        (18, {"Thigh.L": (0.82, 0.04, 0), "Thigh.R": (0.46, -0.04, 0),
              "Shin.L": (-1.35, 0, 0), "Shin.R": (-0.88, 0, 0),
              "Foot.L": (0.20, 0, 0), "Foot.R": (-0.10, 0, 0),
              "Spine": (-0.14, 0, 0), "Head": (0.08, 0, 0),
              "UpperArm.L": (1.25, 0.22, 0), "UpperArm.R": (1.25, -0.22, 0),
              "Forearm.L": (0.65, 0, 0), "Forearm.R": (0.65, 0, 0)},
         (0, 0, 0.04)),
        (34, {"Thigh.L": (0.46, 0.03, 0), "Thigh.R": (0.22, -0.03, 0),
              "Shin.L": (-0.80, 0, 0), "Shin.R": (-0.52, 0, 0),
              "Foot.L": (-0.10, 0, 0), "Foot.R": (-0.16, 0, 0),
              "Spine": (-0.10, 0, 0), "Head": (0.06, 0, 0),
              "UpperArm.L": (0.85, 0.24, 0), "UpperArm.R": (0.85, -0.24, 0),
              "Forearm.L": (0.55, 0, 0), "Forearm.R": (0.55, 0, 0)},
         (0, 0, 0.01)),
    ]
    keyed_clip(armature, axes, "jump", jump_keys)

    attack_keys = [
        (1, {}, N),
        (5, {"Spine": (-0.08, 0.0, -0.34), "Head": (0.05, 0.0, 0.16),
             "UpperArm.R": (-0.65, -0.12, 0), "Forearm.R": (1.25, 0, 0),
             "UpperArm.L": (0.45, 0.10, 0), "Forearm.L": (1.10, 0, 0),
             "Thigh.L": (0.18, 0, 0), "Thigh.R": (-0.16, 0, 0),
             "Shin.L": (-0.18, 0, 0), "Shin.R": (-0.12, 0, 0)},
         (0, 0, -0.03)),
        (9, {"Spine": (-0.14, 0.0, 0.44), "Head": (0.08, 0.0, -0.22),
             "UpperArm.R": (1.58, -0.08, 0.10), "Forearm.R": (0.12, 0, 0),
             "Hand.R": (0.08, 0, 0),
             "UpperArm.L": (-0.35, 0.12, 0), "Forearm.L": (1.20, 0, 0),
             "Thigh.L": (0.30, 0, 0), "Thigh.R": (-0.26, 0, 0),
             "Shin.L": (-0.26, 0, 0), "Shin.R": (-0.14, 0, 0)},
         (0, 0, -0.03)),
        (14, {"Spine": (-0.08, 0.0, 0.20), "Head": (0.04, 0.0, -0.10),
              "UpperArm.R": (0.95, -0.06, 0), "Forearm.R": (0.52, 0, 0),
              "UpperArm.L": (0.10, 0.08, 0), "Forearm.L": (0.80, 0, 0)},
         (0, 0, -0.01)),
        (21, {}, N),
    ]
    keyed_clip(armature, axes, "attack", attack_keys)

    # Remove helper/default objects and export only the rig + skinned mesh.
    bpy.ops.object.select_all(action="DESELECT")
    armature.select_set(True)
    for child in armature.children:
        child.select_set(True)
    bpy.context.view_layer.objects.active = armature

    # Refresh backup with the current static mesh before exporting NLA clips.
    BACKUP.parent.mkdir(parents=True, exist_ok=True)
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
