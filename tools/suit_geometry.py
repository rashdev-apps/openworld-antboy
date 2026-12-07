"""Tailor Antboy's trouser stance and build articulated replacement gloves."""

from math import cos, sin, tau

import bmesh
import bpy
from mathutils import Vector

WRIST = (0.154, -0.014, -0.060)
FINGERS = ("Index", "Middle", "Ring", "Little", "Thumb")


def _smooth(value, lo, hi):
    t = min(1.0, max(0.0, (value - lo) / (hi - lo)))
    return t * t * (3.0 - 2.0 * t)


def narrower_legs(point):
    x, y, z = point
    width = abs(x)
    # Ease the alteration in below the coat and keep the inseam on its own side.
    inset = 0.012 * (1.0 - _smooth(z, -0.23, -0.145))
    inset += 0.027 * (1.0 - _smooth(z, -0.43, -0.204))
    inset *= 1.0 - _smooth(width, 0.120, 0.145) * _smooth(z, -0.181, -0.155)
    fit = max(width * 0.45, width - inset)
    return (fit if x >= 0 else -fit, y, z)


def remove_scan_hands(mesh, sleeves):
    geometry = bmesh.new()
    geometry.from_mesh(mesh)
    geometry.verts.ensure_lookup_table()
    to_remove = [
        vertex for vertex in geometry.verts
        if (vertex.co.z < -0.029 and abs(vertex.co.x) > 0.099 and
            sleeves.get(vertex.index, 0.0) > 0.5)
    ]
    bmesh.ops.delete(geometry, geom=to_remove, context="VERTS")
    geometry.to_mesh(mesh)
    geometry.free()


def hand_layout(sign):
    for digit, offset, length, width in zip(
        FINGERS[:4], (-0.016, -0.005, 0.007, 0.018),
        (0.040, 0.044, 0.041, 0.033), (0.0066, 0.0068, 0.0065, 0.0056),
    ):
        start = Vector((sign * 0.155, -0.016 + offset, -0.101 + abs(offset) * 0.10))
        middle = start + Vector((-sign * 0.002, offset * 0.06, -length * 0.55))
        end = start + Vector((-sign * 0.008, offset * 0.11, -length))
        yield digit, start, middle, end, width
    start = Vector((sign * 0.148, -0.036, -0.084))
    middle = Vector((sign * 0.139, -0.043, -0.098))
    end = Vector((sign * 0.133, -0.041, -0.111))
    yield "Thumb", start, middle, end, 0.0076


def glove_mesh(rig, place):
    verts, weights, faces, material_ids = [], [], [], []

    def tube(rings, facing, material_index):
        # Rings use one shared skin weight per vertex around that section.
        sections = 10
        start = len(verts)
        for center, width, depth, skin in rings:
            for index in range(sections):
                angle = tau * index / sections
                offset = facing[0] * (width * cos(angle)) + facing[1] * (depth * sin(angle))
                verts.append(place(center + offset))
                weights.append(skin)
        faces.append(tuple(start + index for index in reversed(range(sections))))
        material_ids.append(material_index)
        for row in range(len(rings) - 1):
            ring = start + row * sections
            for i in range(sections):
                j = (i + 1) % sections
                faces.append((ring + i, ring + j, ring + sections + j, ring + sections + i))
                material_ids.append(material_index)
        end = start + (len(rings) - 1) * sections
        faces.append(tuple(end + index for index in range(sections)))
        material_ids.append(material_index)

    horizontal = (Vector((0, 1, 0)), Vector((1, 0, 0)))
    for side, sign in (("L", 1), ("R", -1)):
        palm = f"Hand.{side}"
        forearm = f"Forearm.{side}"
        tube([
            (Vector((sign * 0.152, -0.011, -0.022)), 0.025, 0.019, {forearm: 1.0}),
            (Vector((sign * 0.153, -0.013, -0.061)), 0.022, 0.016, {forearm: 1.0}),
        ], horizontal, 2)
        tube([
            (Vector((sign * 0.153, -0.013, -0.059)), 0.021, 0.015, {forearm: 1.0}),
            (Vector((sign * 0.154, -0.014, -0.071)), 0.020, 0.014, {forearm: 1.0}),
        ], horizontal, 1)
        tube([
            (Vector((sign * 0.154, -0.014, -0.064)), 0.017, 0.012, {palm: 1.0}),
            (Vector((sign * 0.154, -0.015, -0.081)), 0.023, 0.015, {palm: 1.0}),
            (Vector((sign * 0.154, -0.016, -0.095)), 0.026, 0.014, {palm: 1.0}),
            (Vector((sign * 0.154, -0.016, -0.106)), 0.023, 0.010, {palm: 1.0}),
        ], horizontal, 0)
        for digit, start, middle, end, radius in hand_layout(sign):
            first, tip = f"{digit}.{side}", f"{digit}Tip.{side}"
            along = (end - start).normalized()
            tangent = Vector((0, 1, 0)).cross(along).normalized()
            axis = (tangent, along.cross(tangent).normalized())
            tube([
                (start.lerp(middle, -0.20), radius * 0.84, radius * 0.80, {palm: 1.0}),
                (start.lerp(middle, 0.24), radius, radius * 0.88, {first: 1.0}),
                (start.lerp(middle, 0.78), radius * 0.91, radius * 0.84, {first: 0.87, tip: 0.13}),
                (middle.lerp(end, 0.18), radius * 0.81, radius * 0.79, {first: 0.18, tip: 0.82}),
                (middle.lerp(end, 0.78), radius * 0.72, radius * 0.72, {tip: 1.0}),
                (end, radius * 0.30, radius * 0.30, {tip: 1.0}),
            ], axis, 0)

    mesh = bpy.data.meshes.new("Suit gloves")
    mesh.from_pydata(verts, [], faces)
    for name, tint, roughness in (
        ("HeroGlove", (0.46, 0.024, 0.009, 1), 0.67),
        ("HeroCuff", (0.74, 0.71, 0.64, 1), 0.81),
        ("HeroSleeve", (0.021, 0.024, 0.032, 1), 0.89),
    ):
        material = bpy.data.materials.new(name)
        material.use_nodes = True
        shader = material.node_tree.nodes.get("Principled BSDF")
        shader.inputs["Base Color"].default_value = tint
        shader.inputs["Roughness"].default_value = roughness
        mesh.materials.append(material)
    for face, material_index in zip(mesh.polygons, material_ids):
        face.material_index = material_index
        face.use_smooth = True
    geometry = bmesh.new()
    geometry.from_mesh(mesh)
    bmesh.ops.recalc_face_normals(geometry, faces=list(geometry.faces))
    geometry.to_mesh(mesh)
    geometry.free()
    gloves = bpy.data.objects.new("SuitGloves", mesh)
    bpy.context.collection.objects.link(gloves)
    gloves.parent = rig
    modifier = gloves.modifiers.new("Glove skin", "ARMATURE")
    modifier.object = rig
    groups = {}
    for index, skin in enumerate(weights):
        for bone, weight in skin.items():
            if bone not in groups:
                groups[bone] = gloves.vertex_groups.new(name=bone)
            groups[bone].add([index], weight, "REPLACE")
    gloves.select_set(True)
    return gloves
