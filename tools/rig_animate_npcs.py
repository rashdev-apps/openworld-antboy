"""Rig the pivot-based NPC GLBs and author humanoid NLA clips.

The source assets are simple blocky civilians with named limb pivots
(`Arm_L`, `Arm_R`, `Leg_L`, `Leg_R`) and separate limb meshes. This script adds
a humanoid armature, automatically weights each mesh to the relevant bones,
keeps the original pivots for script/fallback compatibility, then exports
`idle`, `walk`, `run`, and `attack` clips as named glTF animations.

Run:
    blender --background --factory-startup --python-exit-code 1 \
        --python tools/rig_animate_npcs.py -- [name ...]
"""

import math
import shutil
import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Vector

ROOT = Path(__file__).resolve().parents[1]
MODELS = ROOT / "assets" / "models"
BACKUP = ROOT / ".tools" / "backup"
FPS = 30

MODELS_TO_RIG = ["civilian_teal", "civilian_brick", "plaza_raider", "plaza_officer"]

TORSO_BONES = ["Hips", "Spine", "Chest", "Neck", "Head"]
BONES = [
    "Root", *TORSO_BONES,
    "Shoulder.L", "UpperArm.L", "Forearm.L", "Hand.L",
    "Shoulder.R", "UpperArm.R", "Forearm.R", "Hand.R",
    "Thigh.L", "Shin.L", "Foot.L",
    "Thigh.R", "Shin.R", "Foot.R",
]

# Bone heads/tails in Blender space (Z up, +Y forward). The mesh is authored
# from z=0 (feet) to z=1.82 (head), with limb pivots at +/-0.179 and z=1.438.
BONE_SHAPES = {
    "Root": ((0.0, 0.0, 0.0), (0.0, 0.0, 0.16), None, False),
    "Hips": ((0.0, 0.0, 0.92), (0.0, 0.0, 1.02), "Root", False),
    "Spine": ((0.0, 0.0, 1.02), (0.0, 0.0, 1.42), "Hips", True),
    "Chest": ((0.0, 0.0, 1.42), (0.0, 0.0, 1.58), "Spine", True),
    "Neck": ((0.0, 0.0, 1.58), (0.0, 0.0, 1.66), "Chest", True),
    "Head": ((0.0, 0.0, 1.66), (0.0, 0.0, 1.86), "Neck", True),
    "Shoulder.L": ((0.0, 0.0, 1.52), (-0.179, 0.0, 1.438), "Chest", False),
    "UpperArm.L": ((-0.179, 0.0, 1.438), (-0.187, 0.0, 1.20), "Shoulder.L", True),
    "Forearm.L": ((-0.187, 0.0, 1.20), (-0.187, 0.0, 0.98), "UpperArm.L", True),
    "Hand.L": ((-0.187, 0.0, 0.98), (-0.187, 0.0, 0.925), "Forearm.L", True),
    "Shoulder.R": ((0.0, 0.0, 1.52), (0.179, 0.0, 1.438), "Chest", False),
    "UpperArm.R": ((0.179, 0.0, 1.438), (0.187, 0.0, 1.20), "Shoulder.R", True),
    "Forearm.R": ((0.187, 0.0, 1.20), (0.187, 0.0, 0.98), "UpperArm.R", True),
    "Hand.R": ((0.187, 0.0, 0.98), (0.187, 0.0, 0.925), "Forearm.R", True),
    "Thigh.L": ((-0.083, 0.0, 0.92), (-0.083, 0.0, 0.49), "Hips", False),
    "Shin.L": ((-0.083, 0.0, 0.49), (-0.083, 0.0, 0.09), "Thigh.L", True),
    "Foot.L": ((-0.083, 0.0, 0.09), (-0.083, 0.16, 0.035), "Shin.L", True),
    "Thigh.R": ((0.083, 0.0, 0.92), (0.083, 0.0, 0.49), "Hips", False),
    "Shin.R": ((0.083, 0.0, 0.49), (0.083, 0.0, 0.09), "Thigh.R", True),
    "Foot.R": ((0.083, 0.0, 0.09), (0.083, 0.16, 0.035), "Shin.R", True),
}

MESH_BONES = {
    "CivilianBody": TORSO_BONES,
    "RaidArmor": TORSO_BONES,
    "PatrolGear": TORSO_BONES,
    "SleeveAndHand": ["Shoulder.L", "UpperArm.L", "Forearm.L", "Hand.L"],
    "SleeveAndHand.001": ["Shoulder.R", "UpperArm.R", "Forearm.R", "Hand.R"],
    "TrouserAndSneaker": ["Thigh.L", "Shin.L", "Foot.L"],
    "TrouserAndSneaker.001": ["Thigh.R", "Shin.R", "Foot.R"],
}


def clear_scene() -> None:
    if bpy.context.object and bpy.context.object.mode != "OBJECT":
        bpy.ops.object.mode_set(mode="OBJECT")
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete(use_global=False)
    # Actions are kept alive by fake users/NLA strips, so remove them
    # unconditionally or later models get idle.001/walk.001 names.
    for action in list(bpy.data.actions):
        bpy.data.actions.remove(action)
    for block in (bpy.data.meshes, bpy.data.armatures,
                  bpy.data.materials, bpy.data.images):
        for item in list(block):
            if item.users == 0:
                block.remove(item)


def build_armature(root: bpy.types.Object | None) -> bpy.types.Object:
    data = bpy.data.armatures.new("NPC_Skeleton")
    armature = bpy.data.objects.new("Armature", data)
    bpy.context.collection.objects.link(armature)
    if root is not None:
        armature.parent = root
        armature.matrix_parent_inverse = root.matrix_world.inverted()
    bpy.context.view_layer.objects.active = armature
    bpy.ops.object.mode_set(mode="EDIT")
    for name, (head, tail, parent, connected) in BONE_SHAPES.items():
        edit_bone = data.edit_bones.new(name)
        edit_bone.head = Vector(head)
        edit_bone.tail = Vector(tail)
        if parent is not None:
            edit_bone.parent = data.edit_bones[parent]
            edit_bone.use_connect = connected
    bpy.ops.object.mode_set(mode="OBJECT")
    return armature


def point_segment_distance(point: Vector, start: Vector, end: Vector) -> float:
    segment = end - start
    length_squared = segment.length_squared
    if length_squared <= 1e-9:
        return (point - start).length
    t = max(0.0, min(1.0, (point - start).dot(segment) / length_squared))
    return (point - (start + segment * t)).length


def nearest_bone(armature: bpy.types.Object, point: Vector, allowed: list[str]) -> str:
    best = allowed[0]
    best_distance = float("inf")
    for name in allowed:
        bone = armature.data.bones.get(name)
        if bone is None:
            continue
        distance = point_segment_distance(point, bone.head_local, bone.tail_local)
        if distance < best_distance:
            best_distance = distance
            best = name
    return best


def normalize_weights(mesh: bpy.types.Object, armature: bpy.types.Object,
                      allowed: list[str]) -> tuple[int, int]:
    group_names = {group.index: group.name for group in mesh.vertex_groups}
    fixed = 0
    unweighted = 0
    for vertex in mesh.data.vertices:
        entries = []
        for element in vertex.groups:
            name = group_names.get(element.group)
            if name in allowed and element.weight > 1e-6:
                entries.append((element.group, element.weight))
        total = sum(weight for _, weight in entries)
        if total <= 1e-6:
            unweighted += 1
            name = nearest_bone(armature, vertex.co, allowed)
            group = mesh.vertex_groups.get(name) or mesh.vertex_groups.new(name=name)
            group.add([vertex.index], 1.0, "REPLACE")
            fixed += 1
            continue
        for group_index, weight in entries:
            mesh.vertex_groups[group_index].add([vertex.index], weight / total, "REPLACE")
    return fixed, unweighted


def auto_weight(armature: bpy.types.Object, mesh: bpy.types.Object,
                allowed: list[str]) -> None:
    old_parent = mesh.parent
    old_world = mesh.matrix_world.copy()
    bpy.ops.object.select_all(action="DESELECT")
    mesh.select_set(True)
    armature.select_set(True)
    bpy.context.view_layer.objects.active = armature
    bpy.ops.object.parent_set(type="ARMATURE_AUTO")

    for group in list(mesh.vertex_groups):
        if group.name not in allowed:
            mesh.vertex_groups.remove(group)
    fixed, unweighted = normalize_weights(mesh, armature, allowed)
    print(f"  {mesh.name:24s} fixed={fixed:3d} unweighted={unweighted:3d}")

    # Restore the original pivot parent so the scripts' procedural fallback and
    # node names keep working; the armature modifier and weights stay intact.
    mesh.parent = old_parent
    if old_parent is not None:
        mesh.matrix_parent_inverse = old_parent.matrix_world.inverted()
    mesh.matrix_world = old_world


def local_axis(armature: bpy.types.Object, bone: str, world: Vector) -> Vector:
    rest = armature.data.bones[bone].matrix_local.to_3x3()
    return (rest.inverted() @ world).normalized()


def bind_axes(armature: bpy.types.Object) -> dict[str, dict[str, Vector]]:
    return {
        name: {
            "x": local_axis(armature, name, Vector((1, 0, 0))),
            "y": local_axis(armature, name, Vector((0, 1, 0))),
            "z": local_axis(armature, name, Vector((0, 0, 1))),
        }
        for name in BONES
    }


def reset_pose(armature: bpy.types.Object) -> None:
    for pose_bone in armature.pose.bones:
        pose_bone.rotation_mode = "QUATERNION"
        pose_bone.rotation_quaternion = (1, 0, 0, 0)
        pose_bone.location = (0, 0, 0)
        pose_bone.scale = (1, 1, 1)


def set_pose(armature, axes, rotations, hips_offset=(0, 0, 0)) -> None:
    reset_pose(armature)
    for name, angles in rotations.items():
        if name not in axes:
            continue
        pose_bone = armature.pose.bones[name]
        quat = Matrix.Identity(3).to_quaternion()
        for axis, angle in zip(("x", "y", "z"), angles):
            if abs(angle) > 1e-9:
                quat = quat @ Matrix.Rotation(angle, 3, axes[name][axis]).to_quaternion()
        pose_bone.rotation_quaternion = quat
    hips = armature.pose.bones["Hips"]
    rest = hips.bone.matrix_local.to_3x3()
    hips.location = rest.inverted() @ Vector(hips_offset)


def key_pose(armature, frame: int) -> None:
    for name in BONES:
        armature.pose.bones[name].keyframe_insert(
            "rotation_quaternion", frame=frame, group=name)
    armature.pose.bones["Hips"].keyframe_insert(
        "location", frame=frame, group="Hips")


def new_action(armature, name: str) -> bpy.types.Action:
    action = bpy.data.actions.new(name)
    action.use_fake_user = True
    armature.animation_data.action = action
    return action


def finish_action(armature, action, start: int, end: int,
                  interpolation: str = "BEZIER") -> None:
    action.use_frame_range = True
    action.frame_start = start
    action.frame_end = end
    for fcurve in action.fcurves:
        for point in fcurve.keyframe_points:
            point.interpolation = interpolation
            point.handle_left_type = "AUTO_CLAMPED"
            point.handle_right_type = "AUTO_CLAMPED"
    track = armature.animation_data.nla_tracks.new()
    track.name = action.name
    track.mute = True
    strip = track.strips.new(action.name, start, action)
    strip.name = action.name
    strip.action_frame_start = start
    strip.action_frame_end = end
    armature.animation_data.action = None


def sample_clip(armature, axes, name, frames, pose_fn, step=2) -> None:
    action = new_action(armature, name)
    for frame in range(frames[0], frames[1] + 1, step):
        t = (frame - frames[0]) / max(1, frames[1] - frames[0])
        rotations, offset = pose_fn(t)
        set_pose(armature, axes, rotations, offset)
        key_pose(armature, frame)
    final_rot, final_offset = pose_fn(1.0)
    set_pose(armature, axes, final_rot, final_offset)
    key_pose(armature, frames[1])
    finish_action(armature, action, frames[0], frames[1])


def keyed_clip(armature, axes, name, keys, interpolation="BEZIER") -> None:
    action = new_action(armature, name)
    for frame, rotations, offset in keys:
        set_pose(armature, axes, rotations, offset)
        key_pose(armature, frame)
    finish_action(armature, action, keys[0][0], keys[-1][0], interpolation)


def catmull_rom_periodic(values, t):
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
    sway = math.sin(phase + 0.6)
    rotations = {
        "Hips": (0.0, 0.0, 0.02 * sway),
        "Spine": (-0.020 - 0.015 * breathe, 0.0, -0.020 * sway),
        "Chest": (-0.012 - 0.010 * breathe, 0.0, 0.010 * sway),
        "Head": (0.020 + 0.015 * breathe, 0.0, 0.040 * math.sin(phase * 0.5 + 0.3)),
        "UpperArm.L": (0.03 + 0.025 * breathe, 0.05, 0.0),
        "UpperArm.R": (0.03 + 0.025 * math.sin(phase + 0.35), -0.05, 0.0),
        "Forearm.L": (0.20 + 0.03 * breathe, 0.0, 0.0),
        "Forearm.R": (0.20 + 0.03 * breathe, 0.0, 0.0),
        "Thigh.L": (0.03 + 0.012 * sway, 0.02, 0.0),
        "Thigh.R": (0.01 - 0.012 * sway, -0.02, 0.0),
        "Shin.L": (-0.05, 0.0, 0.0),
        "Shin.R": (-0.04, 0.0, 0.0),
    }
    return rotations, (0.008 * sway, 0.0, 0.007 * breathe - 0.004)


def walk(t):
    phase = math.tau * t
    t_r = (t + 0.5) % 1.0
    thigh_curve = (0.42, 0.22, 0.00, -0.22, -0.34, -0.16, 0.14, 0.38)
    shin_curve = (-0.06, -0.20, -0.06, -0.14, -0.36, -0.76, -0.84, -0.24)
    foot_world_curve = (0.18, 0.00, 0.00, -0.14, -0.30, -0.10, 0.02, 0.14)
    hip_z_curve = (-0.024, -0.014, 0.018, 0.002, -0.024, -0.014, 0.018, 0.002)

    thigh_l = catmull_rom_periodic(thigh_curve, t)
    thigh_r = catmull_rom_periodic(thigh_curve, t_r)
    shin_l = min(-0.04, catmull_rom_periodic(shin_curve, t))
    shin_r = min(-0.04, catmull_rom_periodic(shin_curve, t_r))
    foot_l = catmull_rom_periodic(foot_world_curve, t) - (thigh_l + shin_l)
    foot_r = catmull_rom_periodic(foot_world_curve, t_r) - (thigh_r + shin_r)

    cos_p = math.cos(phase)
    rotations = {
        "Hips": (-0.02, 0.025 * math.sin(phase), -0.065 * cos_p),
        "Spine": (-0.050 + 0.010 * math.sin(2.0 * phase), 0.0, 0.090 * cos_p),
        "Head": (0.040, 0.0, -0.030 * cos_p),
        "UpperArm.L": (-0.38 * cos_p + 0.02, 0.05, 0.0),
        "UpperArm.R": (0.38 * cos_p + 0.02, -0.05, 0.0),
        "Forearm.L": (0.38 - 0.14 * cos_p, 0.0, 0.0),
        "Forearm.R": (0.38 + 0.14 * cos_p, 0.0, 0.0),
        "Thigh.L": (thigh_l, 0.015, 0.0),
        "Thigh.R": (thigh_r, -0.015, 0.0),
        "Shin.L": (shin_l, 0.0, 0.0),
        "Shin.R": (shin_r, 0.0, 0.0),
        "Foot.L": (foot_l, 0.0, 0.0),
        "Foot.R": (foot_r, 0.0, 0.0),
    }
    return rotations, (0.0, 0.0, catmull_rom_periodic(hip_z_curve, t))


def run(t):
    phase = math.tau * t
    t_r = (t + 0.5) % 1.0
    thigh_curve = (0.72, 0.32, -0.14, -0.58, -0.45, 0.08, 0.64, 0.82)
    shin_curve = (-0.20, -0.48, -0.24, -0.42, -1.00, -1.32, -1.04, -0.35)
    foot_world_curve = (0.14, -0.02, -0.06, -0.38, -0.42, -0.16, 0.05, 0.14)
    hip_z_curve = (-0.014, -0.042, -0.004, 0.036, -0.014, -0.042, -0.004, 0.036)

    thigh_l = catmull_rom_periodic(thigh_curve, t)
    thigh_r = catmull_rom_periodic(thigh_curve, t_r)
    shin_l = min(-0.06, catmull_rom_periodic(shin_curve, t))
    shin_r = min(-0.06, catmull_rom_periodic(shin_curve, t_r))
    foot_l = catmull_rom_periodic(foot_world_curve, t) - (thigh_l + shin_l)
    foot_r = catmull_rom_periodic(foot_world_curve, t_r) - (thigh_r + shin_r)

    cos_p = math.cos(phase)
    rotations = {
        "Hips": (-0.05, 0.03 * math.sin(phase), -0.090 * cos_p),
        "Spine": (-0.19 + 0.022 * math.cos(2.0 * phase), 0.0, 0.135 * cos_p),
        "Head": (0.14, 0.0, -0.050 * cos_p),
        "UpperArm.L": (-0.75 * cos_p + 0.08, 0.07, 0.0),
        "UpperArm.R": (0.75 * cos_p + 0.08, -0.07, 0.0),
        "Forearm.L": (1.20 - 0.16 * cos_p, 0.0, 0.0),
        "Forearm.R": (1.20 + 0.16 * cos_p, 0.0, 0.0),
        "Thigh.L": (thigh_l, 0.02, 0.0),
        "Thigh.R": (thigh_r, -0.02, 0.0),
        "Shin.L": (shin_l, 0.0, 0.0),
        "Shin.R": (shin_r, 0.0, 0.0),
        "Foot.L": (foot_l, 0.0, 0.0),
        "Foot.R": (foot_r, 0.0, 0.0),
    }
    return rotations, (0.0, 0.0, catmull_rom_periodic(hip_z_curve, t))


def attack_keys():
    zero = (0.0, 0.0, 0.0)
    return [
        (1, {}, zero),
        (5, {"Spine": (-0.06, 0.0, -0.30), "Head": (0.04, 0.0, 0.12),
             "UpperArm.R": (-0.65, -0.10, 0.0), "Forearm.R": (1.10, 0.0, 0.0),
             "UpperArm.L": (0.35, 0.08, 0.0), "Forearm.L": (0.85, 0.0, 0.0),
             "Thigh.L": (0.14, 0.0, 0.0), "Thigh.R": (-0.14, 0.0, 0.0)},
         (0.0, 0.0, -0.02)),
        (9, {"Spine": (-0.11, 0.0, 0.38), "Head": (0.06, 0.0, -0.18),
             "UpperArm.R": (1.50, -0.08, 0.08), "Forearm.R": (0.12, 0.0, 0.0),
             "Hand.R": (0.08, 0.0, 0.0),
             "UpperArm.L": (-0.35, 0.08, 0.0), "Forearm.L": (0.95, 0.0, 0.0),
             "Thigh.L": (0.24, 0.0, 0.0), "Thigh.R": (-0.20, 0.0, 0.0),
             "Shin.L": (-0.18, 0.0, 0.0)},
         (0.0, 0.0, -0.02)),
        (14, {"Spine": (-0.06, 0.0, 0.18), "Head": (0.03, 0.0, -0.08),
              "UpperArm.R": (0.90, -0.05, 0.0), "Forearm.R": (0.45, 0.0, 0.0),
              "UpperArm.L": (0.08, 0.06, 0.0), "Forearm.L": (0.65, 0.0, 0.0)},
         zero),
        (21, {}, zero),
    ]


def rig_model(name: str) -> None:
    source = MODELS / f"{name}.glb"
    backup = BACKUP / f"{name}.static.glb"
    load_path = backup if backup.exists() else source
    if not load_path.exists():
        raise SystemExit(f"missing {source}")
    clear_scene()
    bpy.ops.import_scene.gltf(filepath=str(load_path))
    bpy.context.scene.render.fps = FPS

    root = bpy.data.objects.get("Civilian")
    if root is None:
        root = next((o for o in bpy.data.objects if o.type == "EMPTY"), None)
    armature = build_armature(root)

    for mesh_name, allowed in MESH_BONES.items():
        mesh = bpy.data.objects.get(mesh_name)
        if mesh is None:
            continue
        print(f"rigging {name}/{mesh_name}")
        auto_weight(armature, mesh, allowed)

    armature.animation_data_create()
    axes = bind_axes(armature)

    sample_clip(armature, axes, "idle", (1, 91), idle, step=2)
    sample_clip(armature, axes, "walk", (1, 31), walk, step=1)
    sample_clip(armature, axes, "run", (1, 21), run, step=1)
    keyed_clip(armature, axes, "attack", attack_keys())

    for track in armature.animation_data.nla_tracks:
        track.mute = True

    bpy.ops.object.select_all(action="SELECT")
    BACKUP.mkdir(parents=True, exist_ok=True)
    if not backup.exists():
        shutil.copy2(source, backup)

    bpy.ops.export_scene.gltf(
        filepath=str(source),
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
    print("Exported", source)


def main() -> None:
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    for name in args or MODELS_TO_RIG:
        rig_model(name)


if __name__ == "__main__":
    main()
