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
DIGITS = ("Index", "Middle", "Ring", "Little", "Thumb")
DIGIT_BONES = tuple(
    f"{digit}{segment}.{side}"
    for side in ("L", "R") for digit in DIGITS for segment in ("", "Tip")
)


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
    for name in (*BONES, "Fingers.L", "Fingers.R", *DIGIT_BONES):
        if name not in arm.data.bones:
            continue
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
    for side, sign in (("L", -1), ("R", 1)):
        grip = min(1.0, abs(rotations.get(f"Fingers.{side}", (0, 0, 0))[1]) / 0.74)
        for digit in DIGITS:
            for segment, relaxed, closed in (("", 0.12, 0.84), ("Tip", 0.16, 1.05)):
                name = f"{digit}{segment}.{side}"
                if name in axes:
                    thumb = 0.64 if digit == "Thumb" else 1.0
                    bend = sign * thumb * (relaxed + (closed - relaxed) * grip)
                    arm.pose.bones[name].rotation_quaternion = Matrix.Rotation(bend, 3, axes[name]["y"]).to_quaternion()
    hips = arm.pose.bones["Hips"]
    rest = hips.bone.matrix_local.to_3x3()
    hips.location = rest.inverted() @ Vector(hips_offset)


def key_pose(arm, frame: int) -> None:
    for name in (*BONES, "Fingers.L", "Fingers.R", *DIGIT_BONES):
        if name not in arm.pose.bones:
            continue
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
    track.mute = True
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


def keyed_clip(arm, axes, name, keys, interpolation="BEZIER", ground_pose=None):
    """keys: [(frame, rotations, hips_offset), ...]"""
    action = new_action(arm, name)
    for frame, rotations, offset in keys:
        if ground_pose:
            rotations, offset = ground_pose(lambda _: (rotations, offset))(0)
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
    thigh_curve = (0.36, 0.21, 0.00, -0.18, -0.30, -0.10, 0.14, 0.32)
    # Knee flexion (<= 0 = bends backward): shock-absorption at loading, deep flex on swing pass.
    shin_curve = (-0.05, -0.15, -0.06, -0.09, -0.29, -0.54, -0.50, -0.17)
    # Desired world pitch of the foot (+ = heel down / toes up, - = toes down push-off).
    foot_world_curve = (0.20, 0.00, 0.00, -0.16, -0.34, -0.12, 0.03, 0.16)
    # Pelvis vertical bounce (lowest at double support 0.0/0.5, highest at mid-stance 0.25/0.75).
    hip_z_curve = (-0.028, -0.016, 0.020, 0.002, -0.028, -0.016, 0.020, 0.002)
    # Lateral weight shift toward stance foot (-X = Left stance, +X = Right stance).
    hip_x_curve = (0.000, -0.009, -0.013, -0.005, 0.000, 0.009, 0.013, 0.005)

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
        "Fingers.L": (0.0, -0.72, 0.0),
        "Fingers.R": (0.0, 0.72, 0.0),
        "Thigh.L": (thigh_l, -0.016, 0.0),
        "Thigh.R": (thigh_r, 0.016, 0.0),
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

    thigh_curve = (0.68, 0.29, -0.12, -0.49, -0.41, 0.08, 0.58, 0.75)
    shin_curve = (-0.10, -0.21, -0.11, -0.12, -0.65, -0.86, -0.61, -0.24)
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
    arm_l = -0.73 * cos_p + 0.08
    arm_r = 0.73 * cos_p + 0.08
    fore_l = 1.16 - 0.18 * cos_p
    fore_r = 1.16 + 0.18 * cos_p

    rotations = {
        "Hips": (-0.06, 0.04 * math.sin(phase), -0.105 * cos_p),
        "Spine": (-0.22 + 0.025 * math.cos(2.0 * phase), 0.0, 0.155 * cos_p),
        "Head": (0.16 - 0.015 * math.cos(2.0 * phase), 0.0, -0.055 * cos_p),
        "UpperArm.L": (arm_l, 0.075, -0.06 * cos_p),
        "UpperArm.R": (arm_r, -0.075, -0.06 * cos_p),
        "Forearm.L": (fore_l, 0.0, 0.0),
        "Forearm.R": (fore_r, 0.0, 0.0),
        "Hand.L": (-0.12, 0.04, 0.0),
        "Hand.R": (-0.12, -0.04, 0.0),
        "Fingers.L": (0.0, -0.74, 0.0),
        "Fingers.R": (0.0, 0.74, 0.0),
        "Thigh.L": (thigh_l, -0.012, 0.0),
        "Thigh.R": (thigh_r, 0.012, 0.0),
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


def animate_character(armature: bpy.types.Object, ground_pose=None) -> None:
    # Idempotent: drop any clips from a previous run before authoring fresh ones.
    if armature.animation_data is not None:
        armature.animation_data_clear()
    for stale in list(bpy.data.actions):
        bpy.data.actions.remove(stale)
    armature.animation_data_create()
    axes = bind_axes(armature)

    bpy.context.scene.render.fps = FPS

    for name, end, pose in (("idle", 91, idle), ("walk", 31, walk), ("run", 21, run)):
        sample_clip(armature, axes, name, (1, end), ground_pose(pose) if ground_pose else pose)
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
    for _, rotations, _ in attack_keys[1:-1]:
        rotations["Fingers.L"] = (0, -0.74, 0)
        rotations["Fingers.R"] = (0, 0.74, 0)
    keyed_clip(armature, axes, "attack", attack_keys, ground_pose=ground_pose)
    fists = {"Fingers.L": (0, -0.74, 0), "Fingers.R": (0, 0.74, 0)}
    keyed_clip(armature, axes, "attack_left", [
        (1, {}, N),
        (5, {**fists, "Spine": (-.10, .03, .55), "Head": (.02, 0, -.28),
             "UpperArm.L": (.56, .78, -.38), "Forearm.L": (1.20, 0, 0),
             "UpperArm.R": (.56, -.15, 0), "Forearm.R": (1.37, 0, 0),
             "Thigh.L": (.16, 0, 0), "Shin.L": (-.22, 0, 0)}, (-.021, 0, -.025)),
        (10, {**fists, "Spine": (-.18, -.10, -.62), "Head": (.12, 0, .33),
              "UpperArm.L": (1.22, -.35, .50), "Forearm.L": (.87, 0, 0),
              "UpperArm.R": (.51, -.14, .08), "Forearm.R": (1.28, 0, 0),
              "Thigh.R": (.26, 0, 0), "Shin.R": (-.22, 0, 0)}, (.019, -.02, -.015)),
        (15, {**fists, "Spine": (-.08, 0, -.34),
              "UpperArm.L": (.86, -.22, .34), "Forearm.L": (1.02, 0, 0)}, N),
        (21, {}, N),
    ], ground_pose=ground_pose)
    keyed_clip(armature, axes, "attack_rush", [
        (1, {**fists, "Spine": (-.24, 0, -.19), "Thigh.L": (.44, 0, 0),
             "Thigh.R": (-.27, 0, 0), "Shin.R": (-.52, 0, 0)}, N),
        (5, {**fists, "Spine": (-.33, .07, -.46), "Head": (.21, 0, .22),
             "UpperArm.R": (-.48, -.29, 0), "Forearm.R": (1.24, 0, 0),
             "UpperArm.L": (.64, .18, 0), "Forearm.L": (1.41, 0, 0),
             "Thigh.L": (.38, 0, 0), "Shin.L": (-.25, 0, 0)}, (0, 0, -.04)),
        (9, {**fists, "Spine": (-.39, -.08, .62), "Head": (.25, 0, -.20),
             "UpperArm.R": (1.58, -.12, .10), "Forearm.R": (.20, 0, 0),
             "UpperArm.L": (-.57, .16, 0), "Forearm.L": (1.08, 0, 0),
             "Thigh.L": (.40, 0, 0), "Shin.L": (-.23, 0, 0),
             "Thigh.R": (-.31, 0, 0)}, (0, -.045, -.035)),
        (15, {**fists, "Spine": (-.18, 0, .31), "UpperArm.R": (.61, 0, 0),
              "Forearm.R": (.74, 0, 0), "Thigh.R": (.37, 0, 0), "Shin.R": (-.41, 0, 0)}, N),
        (21, {}, N),
    ], ground_pose=ground_pose)
    keyed_clip(armature, axes, "attack_heavy", [
        (1, {}, N),
        (6, {**fists, "Spine": (0.07, 0, -0.49), "Head": (0.03, 0, 0.37),
             "Thigh.R": (0.82, 0.08, -0.18), "Shin.R": (-1.18, 0, 0),
             "Thigh.L": (0.04, 0, 0.02), "Shin.L": (-0.08, 0, 0),
             "UpperArm.L": (0.62, 0.29, 0.22), "Forearm.L": (1.19, 0, 0),
             "UpperArm.R": (0.45, -0.35, -0.34), "Forearm.R": (1.0, 0, 0)},
         (0.025, 0, -0.012)),
        (11, {**fists, "Spine": (0.14, -0.19, 0.88), "Head": (0.06, 0.03, -0.36),
              "Thigh.R": (1.44, -0.22, 0.38), "Shin.R": (-0.13, 0, 0),
              "Foot.R": (0.30, 0, 0), "Thigh.L": (0.07, 0, 0.04), "Shin.L": (-0.12, 0, 0),
              "UpperArm.L": (0.55, 0.30, 0.20), "Forearm.L": (1.15, 0, 0),
              "UpperArm.R": (-0.44, -0.64, 0.23), "Forearm.R": (0.72, 0, 0)},
         (0.038, 0, -0.012)),
        (15, {**fists, "Spine": (0.10, -0.12, 0.55), "Head": (0, 0, -0.25),
              "Thigh.R": (0.68, -0.09, 0.30), "Shin.R": (-0.98, 0, 0),
              "Thigh.L": (0.03, 0, 0.02), "Shin.L": (-0.06, 0, 0),
              "UpperArm.L": (0.44, 0.12, 0), "Forearm.L": (0.90, 0, 0),
              "UpperArm.R": (0.28, -0.27, 0), "Forearm.R": (0.85, 0, 0)},
         (0.022, 0, -0.008)),
        (21, {}, N),
    ], ground_pose=ground_pose)
    keyed_clip(armature, axes, "dash", [
        (1, {"Spine": (-0.47, 0, 0), "UpperArm.L": (-0.65, 0, 0),
             "UpperArm.R": (-0.65, 0, 0), "Thigh.L": (0.48, 0, 0), "Shin.L": (-0.44, 0, 0)}, N),
        (8, {"Spine": (-0.36, 0, 0), "UpperArm.L": (-0.58, 0, 0),
             "UpperArm.R": (-0.58, 0, 0)}, N),
    ])
    fall = {
        "Spine": (-0.12, 0, 0), "UpperArm.L": (0.42, 0, -0.18), "UpperArm.R": (0.42, 0, 0.18),
        "Forearm.L": (0.47, 0, 0), "Forearm.R": (0.47, 0, 0),
        "Thigh.L": (0.13, 0, 0), "Thigh.R": (0.22, 0, 0),
        "Shin.L": (-0.25, 0, 0), "Shin.R": (-0.39, 0, 0),
    }
    keyed_clip(armature, axes, "fall", [(1, fall, N), (15, fall, N)])
    keyed_clip(armature, axes, "talk", [
        (1, {}, N),
        (13, {"Head": (0.11, 0, -0.07), "UpperArm.R": (0.55, -0.07, 0),
              "Forearm.R": (1.01, 0, 0), "Hand.R": (0.16, 0, 0)}, N),
        (23, {"Head": (-0.08, 0, 0.07), "UpperArm.R": (0.51, 0.02, 0), "Forearm.R": (0.68, 0, 0)}, N),
        (39, {}, N),
    ])
    guard = {"Spine": (-0.11, 0, 0), "Head": (0.10, 0, 0),
             "UpperArm.L": (1.03, 0.05, -0.19), "UpperArm.R": (1.03, -0.05, 0.19),
             "Forearm.L": (1.4, 0, 0), "Forearm.R": (1.4, 0, 0)}
    keyed_clip(armature, axes, "guard", [(1, guard, N), (24, guard, N)])


def main() -> None:
    clear_scene()
    bpy.ops.import_scene.gltf(filepath=str(SOURCE))

    armature = next((o for o in bpy.data.objects if o.type == "ARMATURE"), None)
    if armature is None:
        raise SystemExit("No armature found in antboy.glb")
    animate_character(armature)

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
