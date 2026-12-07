"""Prepare the supplied character meshes for Godot using Blender.

blender --background --factory-startup --python-exit-code 1 \
    --python tools/build_character_assets.py -- "/path/to/new asset"
"""

import sys
from array import array
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector
from mathutils.kdtree import KDTree

sys.path.insert(0, str(Path(__file__).resolve().parent))
import rig_animate_antboy as hero_clips
import rig_animate_npcs as npc_clips
from suit_geometry import WRIST, glove_mesh, hand_layout, narrower_legs, remove_scan_hands


MODELS = Path(__file__).resolve().parents[1] / "assets" / "models"


def connected_islands(vertices, adjacent):
    pending = set(vertices)
    while pending:
        island = [pending.pop()]
        for vertex in island:
            for neighbor in adjacent(vertex):
                if neighbor in pending:
                    pending.remove(neighbor)
                    island.append(neighbor)
        yield island


def isolate_citizen(mesh):
    geometry = bmesh.new()
    geometry.from_mesh(mesh)
    bmesh.ops.delete(geometry, geom=[v for v in geometry.verts if v.co.y < 0.15],
                     context="VERTS")
    ghost_antennae = [
        vertex
        for island in connected_islands(
            geometry.verts, lambda v: (edge.other_vert(v) for edge in v.link_edges)
        )
        if all(v.co.y > 0.43 and v.co.z > 0.30 for v in island)
        for vertex in island
    ]
    bmesh.ops.delete(geometry, geom=ghost_antennae, context="VERTS")

    # The scan also duplicated the antennae above the front of the cap.
    # Sample their brown texture to keep the adjoining black cap intact.
    material = mesh.materials[0]
    shader = next(node for node in material.node_tree.nodes if node.type == "BSDF_PRINCIPLED")
    image = shader.inputs["Base Color"].links[0].from_node.image
    width, height = image.size
    pixels = array("f", [0]) * (width * height * 4)
    image.pixels.foreach_get(pixels)
    uv_layer = geometry.loops.layers.uv.active

    def is_front_antenna(vertex):
        x, y, z = vertex.co
        if not (z > 0.323 and y < 0.413 and abs(x) > 0.031):
            return False
        for loop in vertex.link_loops:
            u, v = loop[uv_layer].uv
            offset = 4 * (int(v * height) % height * width + int(u * width) % width)
            red, _, blue = pixels[offset:offset + 3]
            if red > 1.35 * blue + 0.028:
                return True
        return False

    bmesh.ops.delete(geometry, geom=[v for v in geometry.verts if is_front_antenna(v)],
                     context="VERTS")
    geometry.to_mesh(mesh)
    geometry.free()


def prepare_mesh(source, height, civilian, triangle_ratio, texture_size):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(source), merge_vertices=True)
    mesh = next(obj for obj in bpy.context.scene.objects if obj.type == "MESH")
    mesh.parent = None
    mesh.name = "CharacterMesh"

    # The turnaround has two characters separated by a backdrop. The rear
    # figure has a cleaner silhouette and both antennae intact.
    if civilian:
        isolate_citizen(mesh.data)

    bpy.context.view_layer.objects.active = mesh
    for obj in bpy.context.selected_objects:
        obj.select_set(False)
    mesh.select_set(True)
    mesh.data.validate(clean_customdata=False)
    decimate = mesh.modifiers.new("Gameplay triangle budget", "DECIMATE")
    decimate.ratio = triangle_ratio
    bpy.ops.object.modifier_apply(modifier=decimate.name)
    mesh.data.validate(clean_customdata=False)
    if not civilian:
        remove_scan_hands(mesh.data, suit_sleeves(mesh.data, lambda point: point))
        for vertex in mesh.data.vertices:
            if vertex.co.z < -0.145:
                vertex.co = narrower_legs(vertex.co)

    floor = min(vertex.co.z for vertex in mesh.data.vertices)
    top = max(vertex.co.z for vertex in mesh.data.vertices)
    depth_center = 0.408 if civilian else 0.0
    scale = height / (top - floor)
    placement = Matrix.Diagonal((-scale, -scale, scale, 1.0))
    placement.translation = (0.0, scale * depth_center, -scale * floor)

    def place(point):
        return placement @ Vector(point)

    mesh.data.transform(placement)
    mesh.data.update()

    for image in bpy.data.images:
        width, height = image.size
        if max(width, height) > texture_size:
            ratio = texture_size / max(width, height)
            image.scale(round(width * ratio), round(height * ratio))
    inverse = placement.inverted()
    return mesh, place, lambda point: inverse @ point


def build_armature(place, civilian):
    # Landmarks are measured on the two source meshes in Blender coordinates.
    if civilian:
        pelvis, waist, chest, neck, head, crown = [
            (0, 0.408, z) for z in (-0.04, 0.025, 0.13, 0.177, 0.205, 0.367)
        ]
        shoulder = (0.080, 0.413, 0.145)
        elbow = (0.106, 0.436, 0.060)
        wrist = (0.118, 0.429, -0.019)
        fingers = (0.123, 0.424, -0.082)
        hip = (0.044, 0.412, -0.045)
        knee = (0.048, 0.426, -0.178)
        ankle = (0.067, 0.425, -0.309)
        toe = (0.078, 0.352, -0.359)
    else:
        pelvis, waist, chest, neck, head, crown = [
            (0, y, z) for y, z in (
                (-0.009, -0.045), (0.001, 0.020), (0.004, 0.199),
                (0.003, 0.249), (-0.004, 0.274), (-0.003, 0.455),
            )
        ]
        shoulder = (0.103, 0.024, 0.211)
        elbow = (0.130, 0.030, 0.090)
        wrist = WRIST
        fingers = (0.151, -0.028, -0.137)
        hip = (0.064, -0.009, -0.053)
        knee = (0.076, 0.006, -0.242)
        ankle = (0.102, 0.033, -0.424)
        toe = (0.110, -0.073, -0.475)
        knee, ankle, toe = (narrower_legs(point) for point in (knee, ankle, toe))

    data = bpy.data.armatures.new("CharacterSkeleton")
    rig = bpy.data.objects.new("CharacterRig", data)
    bpy.context.collection.objects.link(rig)
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.mode_set(mode="EDIT")

    def bone(name, start, end, parent=None):
        edit = data.edit_bones.new(name)
        edit.head = place(start)
        edit.tail = place(end)
        if parent:
            edit.parent = data.edit_bones[parent]
            edit.use_connect = (edit.head - edit.parent.tail).length_squared < 1e-8
        return edit

    root = bone("Root", toe, ankle)
    root.head = (0, 0, 0)
    root.tail = (0, 0, 0.12)
    root.use_deform = False
    bone("Hips", pelvis, waist, "Root")
    if civilian:
        bone("Spine", waist, chest, "Hips")
        bone("Chest", chest, neck, "Spine")
        bone("Neck", neck, head, "Chest")
        bone("Head", head, crown, "Neck")
    else:
        bone("Spine", waist, head, "Hips")
        bone("Head", head, crown, "Spine")

    for side, sign in (("L", 1), ("R", -1)):
        shoulder_pos, elbow_pos, wrist_pos, finger_pos, hip_pos, knee_pos, ankle_pos, toe_pos = (
            (point[0] * sign, *point[1:])
            for point in (shoulder, elbow, wrist, fingers, hip, knee, ankle, toe)
        )
        arm_parent = "Spine"
        if civilian:
            arm_parent = f"Shoulder.{side}"
            bone(arm_parent, chest, shoulder_pos, "Chest")
        bone(f"UpperArm.{side}", shoulder_pos, elbow_pos, arm_parent)
        bone(f"Forearm.{side}", elbow_pos, wrist_pos, f"UpperArm.{side}")
        bone(f"Hand.{side}", wrist_pos, finger_pos, f"Forearm.{side}")
        if not civilian:
            for digit, start, middle, end, _ in hand_layout(sign):
                bone(f"{digit}.{side}", start, middle, f"Hand.{side}")
                bone(f"{digit}Tip.{side}", middle, end, f"{digit}.{side}")
        bone(f"Thigh.{side}", hip_pos, knee_pos, "Hips")
        bone(f"Shin.{side}", knee_pos, ankle_pos, f"Thigh.{side}")
        bone(f"Foot.{side}", ankle_pos, toe_pos, f"Shin.{side}")

    bpy.ops.object.mode_set(mode="OBJECT")
    return rig


def smoothstep(value, low, high):
    t = max(0.0, min(1.0, (value - low) / (high - low)))
    return t * t * (3.0 - 2.0 * t)


ARM_ISLAND_TOP = 0.130


def suit_sleeves(mesh, source_point):
    # Below the armpits the sleeves are separate from the torso. Follow the
    # edges to classify them, including inner sleeve surfaces close to the coat.
    points = [source_point(v.co) for v in mesh.vertices]
    band = {i for i, point in enumerate(points) if -0.174 < point.z < ARM_ISLAND_TOP}
    neighbors = {i: [] for i in band}
    for a, b in (edge.vertices for edge in mesh.edges):
        if a in band and b in band:
            neighbors[a].append(b)
            neighbors[b].append(a)
    # Use the three main islands to also classify disconnected buttons and
    # folds, which need to move with the fabric underneath them.
    primary = sorted(connected_islands(band, neighbors.__getitem__), key=len, reverse=True)[:3]
    labels = {}
    tree = KDTree(sum(len(island) for island in primary))
    for island in primary:
        center = sum(points[i].x for i in island) / len(island)
        sleeve = float(abs(center) > 0.105)
        for index in island:
            labels[index] = sleeve
            tree.insert(points[index], index)
    tree.balance()
    for index in band - labels.keys():
        _, closest, _ = tree.find(points[index])
        labels[index] = labels[closest]
    return labels


def suit_weights(point, sleeve):
    x, _, z = point
    side = "L" if x >= 0 else "R"
    width = abs(x)

    # Blend through the suit at the shoulders and hips. Below the armpits
    # the arms and coat are separate, so keep each on its own limb chain.
    shoulder = smoothstep(z, 0.12, 0.22)
    arm_edge = 0.119 - 0.036 * shoulder
    arm_blend = 0.005 + 0.028 * shoulder
    arm = smoothstep(width, arm_edge - arm_blend, arm_edge + arm_blend)
    arm *= 1 - smoothstep(z, 0.216, 0.263)
    arm *= smoothstep(z, -0.174, -0.158)
    if sleeve is not None:
        shoulder_mix = smoothstep(z, 0.103, ARM_ISLAND_TOP)
        arm = sleeve * (1 - shoulder_mix) + arm * shoulder_mix
    upper_arm = smoothstep(z, 0.055, 0.125)
    hand = 1 - smoothstep(z, -0.085, -0.036)

    leg = (1 - smoothstep(z, -0.148, -0.031)) * smoothstep(width, 0, 0.057)
    # The inseam terminates below the coat. Keep feet, knees and lower
    # thighs entirely independent once the legs are separated.
    leg = max(leg, 1 - smoothstep(z, -0.162, -0.113))
    thigh = smoothstep(z, -0.282, -0.206)
    foot = 1 - smoothstep(z, -0.450, -0.399)
    trunk = (1 - arm) * (1 - leg)
    hips = 1 - smoothstep(z, -0.051, 0.076)
    head = smoothstep(z, 0.249, 0.290)

    return {
        "Hips": trunk * hips,
        "Spine": trunk * (1 - hips) * (1 - head),
        "Head": trunk * head,
        f"UpperArm.{side}": arm * upper_arm,
        f"Forearm.{side}": arm * (1 - upper_arm) * (1 - hand),
        f"Hand.{side}": arm * hand,
        f"Thigh.{side}": (1 - arm) * leg * thigh,
        f"Shin.{side}": (1 - arm) * leg * (1 - thigh) * (1 - foot),
        f"Foot.{side}": (1 - arm) * leg * foot,
    }


def bind_mesh(mesh, rig, source_point, civilian):
    bpy.ops.object.select_all(action="DESELECT")
    mesh.select_set(True)
    rig.select_set(True)
    bpy.context.view_layer.objects.active = rig
    deform_bones = [bone.name for bone in rig.data.bones if bone.use_deform]
    if civilian:
        bpy.ops.object.parent_set(type="ARMATURE_AUTO")
    else:
        mesh.parent = rig
        skin = mesh.modifiers.new("Character skin", "ARMATURE")
        skin.object = rig

    groups = {
        name: mesh.vertex_groups.get(name) or mesh.vertex_groups.new(name=name)
        for name in deform_bones
    }
    sleeves = {} if civilian else suit_sleeves(mesh.data, source_point)
    for vertex in mesh.data.vertices:
        if civilian:
            weights = {mesh.vertex_groups[g.group].name: g.weight for g in vertex.groups}
            for name in weights:
                mesh.vertex_groups[name].remove([vertex.index])
            # The antenna tips are disconnected in the source scan. Bind
            # them with the rest of the head so they follow its motion.
            head = smoothstep(source_point(vertex.co).z, 0.173, 0.224)
            weights = {name: weight * (1 - head) for name, weight in weights.items()}
            weights["Head"] = weights.get("Head", 0.0) + head
        else:
            weights = suit_weights(source_point(vertex.co), sleeves.get(vertex.index))
        strongest = sorted(
            ((name, weight) for name, weight in weights.items() if weight > 1e-5),
            key=lambda item: item[1], reverse=True,
        )[:4]
        if not strongest:
            closest = npc_clips.nearest_bone(rig, vertex.co, deform_bones)
            strongest = [(closest, 1.0)]
        total = sum(weight for _, weight in strongest)
        for name, weight in strongest:
            groups[name].add([vertex.index], weight / total, "REPLACE")


def ground_animation(mesh, rig, clips):
    axes = clips.bind_axes(rig)
    soles = [vertex.index for vertex in mesh.data.vertices if vertex.co.z < 0.11]

    def wrap(pose):
        def grounded(time):
            rotations, offset = pose(time)
            clips.set_pose(rig, axes, rotations, offset)
            bpy.context.view_layer.update()
            evaluated = mesh.evaluated_get(bpy.context.evaluated_depsgraph_get())
            lowest = min(evaluated.data.vertices[index].co.z for index in soles)
            # Keep a small clearance for interpolation between baked samples.
            return rotations, (offset[0], offset[1], offset[2] - lowest + 0.012)

        return grounded

    return wrap


def animate_npc(rig, ground_pose):
    rig.animation_data_create()
    axes = npc_clips.bind_axes(rig)
    bpy.context.scene.render.fps = npc_clips.FPS
    npc_clips.sample_clip(rig, axes, "idle", (1, 91), ground_pose(npc_clips.idle), step=2)
    npc_clips.sample_clip(rig, axes, "walk", (1, 31), ground_pose(npc_clips.walk), step=1)
    npc_clips.sample_clip(rig, axes, "run", (1, 21), ground_pose(npc_clips.run), step=1)
    npc_clips.keyed_clip(rig, axes, "attack", npc_clips.attack_keys())
    for track in rig.animation_data.nla_tracks:
        track.mute = True


def build(source, output, *, civilian, height, triangle_ratio, texture_size):
    mesh, place, source_point = prepare_mesh(source, height, civilian, triangle_ratio, texture_size)
    rig = build_armature(place, civilian)
    bind_mesh(mesh, rig, source_point, civilian)
    if civilian:
        animate_npc(rig, ground_animation(mesh, rig, npc_clips))
    else:
        glove_mesh(rig, place)
        hero_clips.animate_character(rig, ground_animation(mesh, rig, hero_clips))

    bpy.ops.export_scene.gltf(
        filepath=str(output),
        export_format="GLB",
        export_image_format="JPEG",
        use_selection=True,
        export_animation_mode="NLA_TRACKS",
        export_merge_animation="NLA_TRACK",
        export_optimize_animation_size=True,
        export_anim_slide_to_zero=True,
    )


if __name__ == "__main__":
    source_dir = Path(sys.argv[sys.argv.index("--") + 1]).resolve()
    build(source_dir / "main character.glb", MODELS / "antboy_suit.glb",
          civilian=False, height=2.08, triangle_ratio=0.19, texture_size=1536)
    if "--hero-only" not in sys.argv:
        build(source_dir / "npc but refine required.glb", MODELS / "ant_citizen.glb",
              civilian=True, height=1.84, triangle_ratio=0.20, texture_size=768)
