"""Build the original Antboy art in Blender and export the runtime GLB files."""

import math
from pathlib import Path

import bmesh
import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree

OUTPUT = Path(__file__).resolve().parents[1] / "assets" / "models"
# Stylised "copper beetle" art direction: warm oxidised metal against cool
# graphite undersuit, with amber optics that read at night. Values are authored
# in sRGB hex; `material()` converts them to linear for the glTF exporter.
PALETTE = {
    "Copper": ("9A4D27", 0.78, 0.34),
    "Steel": ("262F37", 0.76, 0.46),
    "Titanium": ("6B6153", 0.68, 0.44),
    "Visor": ("F29B28", 0.12, 0.16),
    "Ceramic": ("B8B6A8", 0.05, 0.48),
    "CarPaint": ("6E1814", 0.75, 0.32),
    "MilitaryGreen": ("34402C", 0.12, 0.80),
    "AircraftGray": ("2A3B47", 0.28, 0.64),
    "StopLamp": ("FF3B22", 0.10, 0.30),
    "WarmLight": ("FFC46E", 0.0, 0.35),
    "Wall": ("2B3742", 0.15, 0.68),
    "BlackSteel": ("1C2229", 0.55, 0.45),
    "ArmorAmber": ("B2432F", 0.60, 0.34),
    "Graphite": ("222931", 0.24, 0.58),
    "Rubber": ("101317", 0.02, 0.82),
    "Anodized": ("303840", 0.72, 0.44),
    "Glass": ("1B2D3A", 0.45, 0.14),
    "Optics": ("D4912A", 0.15, 0.20),
    "Lamp": ("FFF3D6", 0.0, 0.22),
    "Concrete": ("6A6E69", 0.03, 0.86),
    "Floor": ("2C343D", 0.10, 0.76),
    "RallyWheel": ("4A4F54", 0.82, 0.46),
    "TireEdge": ("1D2126", 0.02, 0.86),
    "ArmorDeep": ("52281B", 0.58, 0.44),
    "ChitinEdge": ("C7823F", 0.72, 0.32),
    "CeramicOlive": ("4A5340", 0.10, 0.56),
    "CeramicBlue": ("3F5660", 0.20, 0.46),
    "Lines": ("48545A", 0.20, 0.62),
    "WindowWarm": ("FFC46E", 0.0, 0.30),
    "WindowCool": ("9FD4E0", 0.10, 0.26),
    "NeonCyan": ("5FD3D8", 0.05, 0.25),
    "NeonOrange": ("FF9A4A", 0.05, 0.28),
}

# Base-colour driven emission so optics, lamps and lit windows glow in the
# mobile renderer without per-model overrides.
EMISSIVE = {
    "Visor": 0.65, "Optics": 0.32, "StopLamp": 1.30, "WarmLight": 1.50,
    "Lamp": 0.90, "WindowWarm": 1.20, "WindowCool": 0.60,
    "NeonCyan": 1.90, "NeonOrange": 1.90,
}


def linear(channel):
    c = channel / 255.0
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def material(key):
    existing = bpy.data.materials.get(key)
    if existing is not None:
        return existing
    rgb, metal, rough = PALETTE[key]
    color = tuple(linear(int(rgb[i:i + 2], 16)) for i in (0, 2, 4))
    mat = bpy.data.materials.new(key)
    mat.diffuse_color = (*color, 1)
    mat.use_nodes = True
    shader = mat.node_tree.nodes.get("Principled BSDF")
    shader.inputs["Base Color"].default_value = (*color, 1)
    shader.inputs["Metallic"].default_value = metal
    shader.inputs["Roughness"].default_value = rough
    if key in EMISSIVE:
        shader.inputs["Emission Color"].default_value = (*color, 1)
        shader.inputs["Emission Strength"].default_value = EMISSIVE[key]
    # Clearcoat gives painted metal, anodised trim and glass a crisp highlight.
    coat = {"CarPaint": 0.65, "Copper": 0.25, "ArmorAmber": 0.30,
            "Anodized": 0.35, "Glass": 0.20}.get(key)
    if coat is not None and "Coat Weight" in shader.inputs:
        shader.inputs["Coat Weight"].default_value = coat
        shader.inputs["Coat Roughness"].default_value = 0.08
    return mat


def finish(obj, name, mat, parent):
    obj.name = name
    obj.data.materials.append(material(mat))
    obj.parent = parent
    return obj


def pivot(name, where, parent=None):
    obj = bpy.data.objects.new(name, None)
    bpy.context.collection.objects.link(obj)
    obj.parent = parent
    obj.location = where
    return obj


def box(name, where, dimensions, mat, parent=None, bevel=0.0):
    bpy.ops.mesh.primitive_cube_add(size=1)
    obj = bpy.context.object
    obj.scale = dimensions
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    obj.location = where
    if bevel > 0:
        edge = obj.modifiers.new("MachinedEdges", "BEVEL")
        edge.width = bevel
        edge.segments = 1
        edge.affect = "EDGES"
        bpy.ops.object.modifier_apply(modifier=edge.name)
    return finish(obj, name, mat, parent)


def tube(name, start, end, radius, mat, parent=None, sides=12, top_radius=None):
    origin, tip = Vector(start), Vector(end)
    vector = tip - origin
    bpy.ops.mesh.primitive_cone_add(
        vertices=sides, radius1=radius, radius2=radius if top_radius is None else top_radius,
        depth=vector.length,
    )
    obj = bpy.context.object
    obj.rotation_euler = vector.to_track_quat("Z", "Y").to_euler()
    obj.location = (tip + origin) / 2
    for face in obj.data.polygons:
        face.use_smooth = len(face.vertices) == 4
    return finish(obj, name, mat, parent)


def panel(name, vertices, faces, mat, parent):
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(vertices, [], faces)
    topology = bmesh.new()
    topology.from_mesh(mesh)
    bmesh.ops.recalc_face_normals(topology, faces=list(topology.faces))
    topology.to_mesh(mesh)
    topology.free()
    mesh.update()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    return finish(obj, name, mat, parent)


def join_meshes(objects, name):
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objects:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]
    bpy.ops.object.join()
    result = bpy.context.object
    result.name = name
    return result


def batch_children(parent, name, excluded=()):
    pieces = [obj for obj in parent.children if obj.type == "MESH" and obj.name not in excluded]
    if pieces:
        return join_meshes(pieces, name)
    return None


def soften(obj, width, segments=2):
    edge = obj.modifiers.new("EdgeHighlights", "BEVEL")
    edge.width = width
    edge.segments = segments
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.modifier_apply(modifier=edge.name)
    return obj


def faced_plate(name, outline, inset, mat, parent=None, bevel=0.0, bevel_segments=2):
    count = len(outline)
    vertices = outline + [tuple(Vector(point) + Vector(inset)) for point in outline]
    faces = [tuple(range(count)), tuple(reversed(range(count, 2 * count)))]
    for index in range(count):
        next_index = (index + 1) % count
        faces.append((next_index, index, index + count, next_index + count))
    obj = panel(name, vertices, faces, mat, parent)
    return soften(obj, bevel, bevel_segments) if bevel > 0 else obj


def build_surface(obj):
    return BVHTree.FromPolygons(
        [vertex.co for vertex in obj.data.vertices], [face.vertices[:] for face in obj.data.polygons]
    )


def fit_front_plate(name, outline, underlay, clearance, thickness, mat):
    # Conform three rings of vertices to the undersuit to keep curved seams above it.
    boundary = []
    for index, point in enumerate(outline):
        start = Vector(point)
        end = Vector(outline[(index + 1) % len(outline)])
        boundary.extend((start, start.lerp(end, .5)))
    center = sum(boundary, Vector()) / len(boundary)

    def lift(point):
        contact, _, _, _ = underlay.ray_cast((point.x, .8, point.z), (0, -1, 0))
        depth = max(point.y, contact.y + clearance) if contact is not None else point.y
        return (point.x, depth, point.z)

    count = len(boundary)
    vertices = [lift(center.lerp(point, scale)) for scale in (1.0, .7, .36) for point in boundary]
    center_index = len(vertices)
    vertices.append(lift(center))
    front = []
    for index in range(count):
        next_index = (index + 1) % count
        for ring in (0, count):
            front.append((ring + index, ring + next_index, ring + next_index + count, ring + index + count))
        front.append((index + count * 2, next_index + count * 2, center_index))
    back_start = len(vertices)
    vertices.extend((x, y - thickness, z) for x, y, z in vertices[:count])
    faces = front + [tuple(reversed(range(back_start, back_start + count)))]
    for index in range(count):
        next_index = (index + 1) % count
        faces.append((next_index, index, back_start + index, back_start + next_index))
    obj = panel(name, vertices, faces, mat, None)
    for face in obj.data.polygons[:len(front)]:
        face.use_smooth = True
    return obj


def signed_power(value, exponent):
    return math.copysign(abs(value) ** exponent, value)


def loft(name, sections, mat, parent, sides, shape, axis, smooth):
    vertices = []
    for progression, cx, cy, rx, ry in sections:
        for side in range(sides):
            angle = math.tau * side / sides
            x = cx + rx * signed_power(math.cos(angle), shape)
            y = cy + ry * signed_power(math.sin(angle), shape)
            vertices.append((x, y, progression) if axis == "Z" else (x, progression, -y))
    faces = [tuple(reversed(range(sides)))]
    for section in range(len(sections) - 1):
        offset = section * sides
        for index in range(sides):
            current = offset + index
            following = offset + (index + 1) % sides
            faces.append((current, following, following + sides, current + sides))
    faces.append(tuple(range(len(vertices) - sides, len(vertices))))
    obj = panel(name, vertices, faces, mat, parent)
    if smooth:
        for face in obj.data.polygons[1:-1]:
            face.use_smooth = True
    return obj


def loft_z(name, sections, mat, parent=None, sides=12, shape=1.0, smooth=True):
    return loft(name, sections, mat, parent, sides, shape, "Z", smooth)


def loft_y(name, sections, mat, parent, sides=12, shape=1.0, smooth=True):
    flipped = [(y, x, -z, rx, rz) for y, x, z, rx, rz in sections]
    return loft(name, flipped, mat, parent, sides, shape, "Y", smooth)


def annulus(name, inner, outer, height, mat, parent, sides=64):
    vertices = []
    for index in range(sides):
        radians = math.tau * index / sides
        for radius in (inner, outer):
            vertices.append((radius * math.cos(radians), radius * math.sin(radians), height))
    faces = []
    for index in range(sides):
        start, end = 2 * index, 2 * ((index + 1) % sides)
        faces.append((start, start + 1, end + 1, end))
    return panel(name, vertices, faces, mat, parent)


def build_antboy():
    armature = bpy.data.armatures.new("AntboySkeleton")
    rig = bpy.data.objects.new("AntboyRig", armature)
    bpy.context.collection.objects.link(rig)
    bpy.context.view_layer.objects.active = rig
    rig.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    bones = {}

    def bone(name, start, end, parent=None):
        entry = armature.edit_bones.new(name)
        entry.head = start
        entry.tail = end
        if parent is not None:
            entry.parent = bones[parent]
        bones[name] = entry

    # Athletic human proportions (~1.88 m crown, ~2.04 m antenna tips, soles at z = 0).
    bone("Root", (0, 0, 0), (0, 0, .18))
    bone("Hips", (0, 0, .92), (0, 0, 1.10), "Root")
    bone("Spine", (0, 0, 1.10), (0, .010, 1.56), "Hips")
    bone("Head", (0, .012, 1.58), (0, .016, 1.88), "Spine")
    for suffix, side in (("L", -1), ("R", 1)):
        for name, start, end, parent in (
            ("UpperArm", (.215, .000, 1.485), (.285, -.018, 1.215), "Spine"),
            ("Forearm", (.285, -.018, 1.215), (.330, .035, .975), "UpperArm"),
            ("Hand", (.330, .035, .975), (.342, .052, .855), "Forearm"),
            ("Thigh", (.102, .000, .940), (.106, .012, .520), "Hips"),
            ("Shin", (.106, .012, .520), (.106, -.016, .100), "Thigh"),
            ("Foot", (.106, -.016, .100), (.106, .128, .032), "Shin"),
        ):
            attach = parent if parent in ("Spine", "Hips") else f"{parent}.{suffix}"
            bone(f"{name}.{suffix}", (side * start[0], *start[1:]), (side * end[0], *end[1:]), attach)
    bpy.ops.object.mode_set(mode="OBJECT")

    meshes = []
    skin_meshes = {}

    def skin_rigid(bone_name, obj):
        group = obj.vertex_groups.new(name=bone_name)
        group.add(list(range(len(obj.data.vertices))), 1.0, "REPLACE")
        meshes.append(obj)
        skin_meshes[obj.name] = obj

    def add_weight(obj, bone_name, index, weight):
        if weight <= 1e-4:
            return
        group = obj.vertex_groups.get(bone_name) or obj.vertex_groups.new(name=bone_name)
        group.add([index], weight, "ADD")

    def blend_by_z(obj, z_low, z_high, bone_low, bone_high):
        for vertex in obj.data.vertices:
            z = vertex.co.z
            if z <= z_low:
                add_weight(obj, bone_low, vertex.index, 1.0)
            elif z >= z_high:
                add_weight(obj, bone_high, vertex.index, 1.0)
            else:
                t = (z - z_low) / max(1e-4, z_high - z_low)
                s = t * t * (3.0 - 2.0 * t)
                add_weight(obj, bone_low, vertex.index, 1.0 - s)
                add_weight(obj, bone_high, vertex.index, s)
        meshes.append(obj)
        skin_meshes[obj.name] = obj

    # Continuous athletic human torso + pelvis undersuit (NO insect abdomen/tail!).
    torso = loft_z("HumanTorsoSuit", [
        (0.84, 0, -.010, .105, .095),
        (0.92, 0, -.010, .172, .112),
        (1.00, 0, -.004, .166, .116),
        (1.08, 0, .002, .148, .102),
        (1.18, 0, .004, .158, .108),
        (1.31, 0, .005, .186, .126),
        (1.42, 0, .004, .214, .128),
        (1.49, 0, .006, .192, .110),
        (1.54, 0, .010, .110, .084),
        (1.61, 0, .014, .068, .064),
    ], "Graphite", sides=22, shape=.82)
    blend_by_z(torso, 1.02, 1.15, "Hips", "Spine")
    for vert in torso.data.vertices:
        if vert.co.z > 1.545:
            t = max(0.0, min(1.0, (vert.co.z - 1.545) / 0.065))
            # Smoothly shift top of neck onto Head bone
            for grp in torso.vertex_groups:
                grp.remove([vert.index])
            add_weight(torso, "Spine", vert.index, 1.0 - t * 0.65)
            add_weight(torso, "Head", vert.index, t * 0.65)

    # Sculpted human pectoral armor, sternum line, subtle abs pads, and athletic human back plate.
    skin_rigid("Spine", loft_z("CollarRim", [
        (1.515, 0, .012, .126, .098),
        (1.555, 0, .014, .095, .082),
        (1.585, 0, .016, .080, .070),
    ], "BlackSteel", sides=18))
    skin_rigid("Spine", faced_plate("ChestSternum", [
        (0, .134, 1.44), (.038, .130, 1.40), (.032, .135, 1.29),
        (0, .138, 1.25), (-.032, .135, 1.29), (-.038, .130, 1.40),
    ], (0, -.035, 0), "BlackSteel", bevel=.007))
    skin_rigid("Spine", faced_plate("ChestCrest", [
        (-.018, .142, 1.40), (.018, .142, 1.40), (.014, .146, 1.34),
        (0, .150, 1.31), (-.014, .146, 1.34),
    ], (0, -.010, 0), "Optics", bevel=.002))

    # Abdominal muscular suit panels (human 6-pack tactical molding, clean & subtle).
    for row in range(3):
        z_top = 1.245 - row * 0.056
        w = 0.064 - row * 0.004
        for side in (-1, 1):
            skin_rigid("Spine", faced_plate("AbPanel", [
                (side * 0.012, .112, z_top),
                (side * w, .104, z_top - .006),
                (side * (w - 0.005), .104, z_top - .042),
                (side * 0.012, .114, z_top - .046),
            ], (0, -.020, 0), "BlackSteel", bevel=.005))

    # Human tactical utility belt + copper buckle + compact side pouches.
    skin_rigid("Hips", loft_z("UtilityBelt", [
        (0.958, 0, -.002, .174, .122),
        (1.016, 0, -.002, .172, .120),
    ], "BlackSteel", sides=22, shape=.82, smooth=False))
    skin_rigid("Hips", faced_plate("BeltBuckle", [
        (-.058, .124, 1.018), (.058, .124, 1.018), (.068, .120, .988),
        (.052, .124, .956), (-.052, .124, .956), (-.068, .120, .988),
    ], (0, -.024, 0), "Copper", bevel=.006))
    for side in (-1, 1):
        skin_rigid("Hips", box("BeltPouch", (.176 * side, .012, .986), (.042, .085, .078), "BlackSteel", bevel=.010))
        skin_rigid("Hips", box("BeltPouchSnap", (.196 * side, .012, 1.005), (.008, .036, .018), "ChitinEdge", bevel=.003))

    # Right thigh tactical holster strap (matches turnaround concept).
    skin_rigid("Thigh.R", loft_z("HolsterStrap", [
        (0.755, .103, .005, .092, .096),
        (0.790, .103, .005, .093, .097),
    ], "BlackSteel", sides=16, shape=.85))
    skin_rigid("Thigh.R", box("ThighHolster", (.196, .008, .775), (.042, .095, .135), "BlackSteel", bevel=.010))
    skin_rigid("Thigh.R", box("HolsterTrim", (.216, .008, .795), (.008, .055, .022), "Copper", bevel=.003))

    # === ANT-INSPIRED HELMET / FACE (only non-human element) ===
    skin_rigid("Head", loft_z("HelmetShell", [
        (1.590, 0, .018, .064, .080),
        (1.622, 0, .016, .092, .108),
        (1.678, 0, .015, .110, .118),
        (1.748, 0, .010, .112, .116),
        (1.815, 0, .006, .102, .106),
        (1.862, 0, .004, .068, .078),
        (1.884, 0, .002, .032, .042),
    ], "Copper", sides=22, shape=.84))
    skin_rigid("Head", faced_plate("HelmetCrest", [
        (0, .116, 1.865), (0, .060, 1.902), (0, -.030, 1.886), (0, .005, 1.855),
    ], (.010, 0, 0), "ChitinEdge", bevel=.003))
    skin_rigid("Head", faced_plate("HelmetCenterKeel", [
        (0, .116, 1.868), (.014, .128, 1.805), (.016, .132, 1.745),
        (0, .130, 1.695), (-.016, .132, 1.745), (-.014, .128, 1.805),
    ], (0, -.024, 0), "ArmorDeep", bevel=.003))
    skin_rigid("Head", faced_plate("JawBreather", [
        (-.044, .114, 1.692), (.044, .114, 1.692), (.058, .096, 1.646),
        (.026, .112, 1.608), (-.026, .112, 1.608), (-.058, .096, 1.646),
    ], (0, -.028, 0), "Graphite", bevel=.005))

    base_surfaces = {
        name: build_surface(skin_meshes[name]) for name in ("HelmetShell", "HumanTorsoSuit")
    }
    for suffix, side in (("L", -1), ("R", 1)):
        surfaces = base_surfaces.copy()
        front_plates = {
            "OpticsHousing": ("HelmetShell", .015),
            "RakedCompoundLens": ("OpticsHousing", .006),
            "CheekGuard": ("HelmetShell", .010),
            "PectoralPlate": ("HumanTorsoSuit", .016),
            "PectoralTrim": ("PectoralPlate", .004),
            "Gauntlet": ("ArmMesh", .010),
            "GauntletAccent": ("Gauntlet", .004),
            "KneeGuard": ("LegMesh", .012),
            "TibialGuard": ("LegMesh", .010),
        }

        def plate(bone_name, name, face, thickness, mat, bevel=.004):
            points = [(side * x, y, z) for x, y, z in face]
            if name in front_plates:
                target, clearance = front_plates[name]
                fitted = fit_front_plate(name, points, surfaces[target], clearance, abs(thickness[1]), mat)
                skin_rigid(bone_name, fitted)
                surfaces[name] = build_surface(fitted)
            else:
                skin_rigid(bone_name, faced_plate(name, points, thickness, mat, bevel=bevel))

        # Sleek recessed compound ant eyes + brow + armored mandible guard (no loose sticks or dots).
        plate("Head", "OpticsHousing", [
            (.018, .126, 1.758), (.042, .114, 1.800), (.084, .086, 1.808),
            (.110, .064, 1.782), (.115, .052, 1.742), (.098, .074, 1.710),
            (.064, .106, 1.696), (.032, .122, 1.712), (.020, .128, 1.734),
        ], (0, -.022, 0), "Graphite")
        plate("Head", "RakedCompoundLens", [
            (.028, .130, 1.756), (.048, .120, 1.788), (.082, .096, 1.794),
            (.101, .078, 1.772), (.103, .068, 1.744), (.088, .088, 1.720),
            (.060, .114, 1.708), (.036, .127, 1.720), (.028, .131, 1.738),
        ], (0, -.014, 0), "Visor", .002)
        plate("Head", "BrowRidge", [
            (.018, .124, 1.800), (.054, .112, 1.820), (.098, .084, 1.820),
            (.116, .060, 1.792), (.106, .074, 1.786), (.082, .100, 1.804),
            (.046, .122, 1.804), (.020, .128, 1.790),
        ], (0, -.015, 0), "ChitinEdge", .003)
        plate("Head", "CheekGuard", [
            (.046, .112, 1.694), (.098, .076, 1.708), (.110, .048, 1.682),
            (.086, .076, 1.646), (.050, .106, 1.630),
        ], (0, -.022, 0), "ChitinEdge")
        # Sculpted temple ear disc
        skin_rigid("Head", tube("HelmetEarDisc", (.104 * side, -.004, 1.740),
                                (.120 * side, -.004, 1.740), .028, "BlackSteel", sides=14))
        skin_rigid("Head", tube("HelmetEarCap", (.116 * side, -.004, 1.740),
                                (.124 * side, -.004, 1.740), .017, "Copper", sides=12))
        # Integrated sculpted copper mandible plates hugging the jaw
        plate("Head", "MandiblePlate", [
            (.026, .116, 1.662), (.062, .098, 1.652), (.056, .110, 1.622),
            (.028, .122, 1.608), (.020, .122, 1.628),
        ], (0, -.022, 0), "Copper", .004)
        # Articulated swept antennae
        base = (.054 * side, .036, 1.848)
        joint = (.096 * side, .016, 1.965)
        elbow = (.142 * side, .042, 2.040)
        tip = (.172 * side, .102, 2.046)
        skin_rigid("Head", tube("AntennaSocket", base, joint, .015, "Graphite", sides=10, top_radius=.010))
        skin_rigid("Head", tube("AntennaBlade", joint, elbow, .010, "Copper", sides=8, top_radius=.008))
        skin_rigid("Head", tube("AntennaTip", elbow, tip, .008, "ChitinEdge", sides=8, top_radius=.004))

        # Fitted athletic human chest plate + back shoulder yoke (no floating ribs/carapace).
        plate("Spine", "PectoralPlate", [
            (.018, .122, 1.430), (.072, .126, 1.482), (.148, .092, 1.486),
            (.196, .062, 1.448), (.192, .086, 1.375),
            (.134, .124, 1.320), (.062, .136, 1.298), (.018, .136, 1.340),
        ], (0, -.042, 0), "Copper", .007)
        plate("Spine", "PectoralTrim", [
            (.066, .130, 1.466), (.138, .102, 1.472), (.182, .074, 1.444),
            (.172, .088, 1.425), (.126, .114, 1.452),
        ], (0, -.016, 0), "ChitinEdge", .003)
        plate("Spine", "BackPlate", [
            (.004, -.136, 1.482), (.120, -.126, 1.478), (.182, -.094, 1.425),
            (.158, -.112, 1.320), (.078, -.132, 1.280), (.004, -.132, 1.312),
        ], (0, .028, 0), "Copper", .008)

        arm = f"UpperArm.{suffix}"
        fore = f"Forearm.{suffix}"
        hand = f"Hand.{suffix}"
        thigh = f"Thigh.{suffix}"
        shin = f"Shin.{suffix}"
        foot = f"Foot.{suffix}"

        # Continuous human arm mesh from shoulder to wrist (smoothly weighted at elbow).
        arm_mesh = loft_z("ArmMesh", [
            (0.975, .330 * side, .035, .036, .038),
            (1.060, .312 * side, .016, .048, .052),
            (1.150, .295 * side, -.005, .056, .058),
            (1.215, .285 * side, -.018, .052, .054),
            (1.300, .264 * side, -.012, .062, .065),
            (1.400, .236 * side, -.004, .072, .074),
            (1.485, .212 * side, .000, .076, .076),
        ], "Graphite", sides=16, shape=.86)
        blend_by_z(arm_mesh, 1.175, 1.255, fore, arm)
        surfaces["ArmMesh"] = build_surface(arm_mesh)

        # Rounded human shoulder pauldron hugging the deltoid without exposed flat caps.
        pauldron = loft_z("Pauldron", [
            (1.375, .258 * side, .000, .062, .074),
            (1.425, .248 * side, .000, .084, .090),
            (1.478, .228 * side, .002, .086, .088),
            (1.515, .200 * side, .004, .062, .068),
            (1.535, .178 * side, .004, .030, .038),
        ], "Copper", sides=16, shape=.84)
        skin_rigid(arm, pauldron)

        # Sleek forearm copper bracer.
        plate(fore, "Gauntlet", [
            (.306, .058, .992), (.360, .052, 1.000), (.350, .024, 1.115),
            (.325, .002, 1.185), (.276, -.004, 1.180), (.268, .020, 1.080),
        ], (0, -.032, 0), "Copper", .006)
        plate(fore, "GauntletAccent", [
            (.312, .056, 1.055), (.334, .048, 1.058), (.328, .034, 1.130), (.308, .042, 1.128),
        ], (0, -.010, 0), "ChitinEdge", .002)

        # Human gloved hand with copper knuckle guard and 5 proportional human fingers.
        skin_rigid(hand, loft_z("Palm", [
            (0.875, .338 * side, .046, .028, .044),
            (0.925, .334 * side, .042, .032, .048),
            (0.978, .330 * side, .036, .030, .040),
        ], "Graphite", sides=14, shape=.78))
        skin_rigid(hand, box("KnuckleGuard", (.354 * side, .046, .915), (.016, .072, .032), "Copper", bevel=.006))
        for digit in range(4):
            fy = .020 + digit * .017
            flen = .056 if digit in (1, 2) else (.048 if digit == 0 else .040)
            skin_rigid(hand, tube("GloveFinger",
                                  (.340 * side, fy, .882),
                                  (.314 * side, fy + .012, .882 - flen),
                                  .012, "Graphite", sides=8, top_radius=.009))
        skin_rigid(hand, tube("GloveThumb",
                              (.324 * side, .078, .942),
                              (.312 * side, .106, .898),
                              .013, "Graphite", sides=8, top_radius=.010))

        # Continuous human leg mesh from hip to ankle (smoothly weighted at knee).
        leg_mesh = loft_z("LegMesh", [
            (0.100, .106 * side, -.016, .048, .052),
            (0.220, .106 * side, -.020, .056, .060),
            (0.350, .106 * side, -.014, .068, .072),
            (0.470, .106 * side, .004, .062, .066),
            (0.520, .106 * side, .012, .064, .068),
            (0.660, .104 * side, .008, .078, .084),
            (0.820, .103 * side, .002, .090, .096),
            (0.945, .102 * side, .000, .092, .098),
        ], "Graphite", sides=18, shape=.86)
        blend_by_z(leg_mesh, 0.475, 0.565, shin, thigh)
        surfaces["LegMesh"] = build_surface(leg_mesh)

        # Compact copper knee pad and shin guard.
        plate(shin, "KneeGuard", [
            (.066, .078, .528), (.106, .090, .568), (.146, .078, .528),
            (.138, .086, .482), (.106, .092, .466), (.074, .086, .482),
        ], (0, -.024, 0), "Copper", .006)
        plate(shin, "TibialGuard", [
            (.076, .064, .448), (.106, .074, .462), (.136, .064, .442),
            (.142, .056, .280), (.128, .054, .210), (.084, .054, .210), (.070, .056, .310),
        ], (0, -.030, 0), "Copper", .006)

        # Well-proportioned human combat boots (soles strictly at z = 0.0).
        skin_rigid(foot, loft_z("BootSole", [
            (0.000, .106 * side, .040, .058, .132),
            (0.026, .106 * side, .042, .060, .134),
            (0.044, .106 * side, .040, .058, .128),
        ], "Rubber", sides=16, shape=.55))
        skin_rigid(foot, loft_z("BootShell", [
            (0.036, .106 * side, .038, .056, .124),
            (0.082, .106 * side, .022, .054, .104),
            (0.135, .106 * side, -.014, .054, .068),
            (0.215, .106 * side, -.018, .054, .062),
        ], "BlackSteel", sides=16, shape=.68))
        skin_rigid(foot, box("BootToeCap", (.106 * side, .134, .050), (.076, .056, .036), "Copper", bevel=.012))

    body = join_meshes(meshes, "AntboyBody")
    body.parent = rig
    modifier = body.modifiers.new("AntboySkin", "ARMATURE")
    modifier.object = rig


def build_car():
    root = pivot("Car", (0, 0, 0))
    stations = [
        (-2.14, .83, .73), (-2.08, .92, .85), (-1.86, .963, .93),
        (-1.7, 1.0, .965), (-1.6, 1.027, .975), (-1.42, 1.04, .985),
        (-1.23, 1.045, .984), (-1.044, 1.037, .953), (-.92, 1.025, .93),
        (-.66, .977, .865), (.16, .929, .825), (.64, .948, .841),
        (.956, .977, .863), (1.035, 1.005, .865), (1.202, 1.035, .861), (1.388, 1.047, .849),
        (1.573, 1.04, .76), (1.73, 1.007, .70), (1.812, .982, .65),
        (2.055, .928, .59), (2.17, .821, .52), (2.20, .725, .46),
    ]
    vertices = []
    for y, width, height in stations:
        arch = .31
        for wheel_y in (-1.42, 1.388):
            distance = abs(y - wheel_y)
            if distance < .36:
                arch = max(arch, min(height - .021, .345 + math.sqrt(.36 ** 2 - distance ** 2)))
        section = [
            (-.8 * width, arch - .09), (-width, arch), (-width, height - .105),
            (-.87 * width, height - .007), (-.47 * width, height + .012),
            (.47 * width, height + .012), (.87 * width, height - .007),
            (width, height - .105), (width, arch), (.8 * width, arch - .09),
        ]
        vertices.extend((x, y, z) for x, z in section)
    sides = 10
    faces = [tuple(range(sides))]
    for section in range(len(stations) - 1):
        start = section * sides
        for index in range(sides):
            a, b = start + index, start + (index + 1) % sides
            faces.append((a, b, b + sides, a + sides))
    faces.append(tuple(reversed(range(len(vertices) - sides, len(vertices)))))
    shell = panel("Unibody-convcol", vertices, faces, "CarPaint", root)
    for face in shell.data.polygons[1:-1]:
        face.use_smooth = True

    loft_y("Greenhouse", [
        (-1.46, 0, .93, .70, .025), (-1.07, 0, 1.00, .72, .10),
        (-.68, 0, 1.10, .68, .17), (-.23, 0, 1.14, .65, .17),
        (.22, 0, 1.12, .66, .13), (.6, 0, 1.01, .69, .12),
        (.951, 0, .925, .745, .06),
    ], "Glass", root, sides=12, shape=.48)
    loft_y("RoofSkin", [
        (-1.18, 0, .985, .50, .022), (-.66, 0, 1.19, .56, .030),
        (-.21, 0, 1.27, .58, .024), (.18, 0, 1.23, .575, .026),
        (.30, 0, 1.19, .55, .022),
    ], "CarPaint", root, sides=10, shape=.48)
    box("Sunroof", (0, -.27, 1.292), (.52, .72, .018), "Glass", root, .008)
    for side in (-1, 1):
        # A, B and C pillars turn the canopy into distinct windows.
        faced_plate("APillar", [
            (side * .690, .93, .925), (side * .675, .86, .975),
            (side * .585, .32, 1.180), (side * .565, .24, 1.175),
            (side * .635, .79, .945),
        ], (-side * .022, 0, 0), "BlackSteel", root, .006, 1)
        faced_plate("BPillar", [
            (side * .665, -.20, .945), (side * .660, -.28, .95),
            (side * .590, -.30, 1.178), (side * .584, -.22, 1.182),
        ], (-side * .022, 0, 0), "BlackSteel", root, .006, 1)
        faced_plate("CPillar", [
            (side * .692, -1.42, .93), (side * .680, -1.36, .965),
            (side * .620, -1.10, 1.145), (side * .602, -1.18, 1.150),
        ], (-side * .022, 0, 0), "BlackSteel", root, .006, 1)
        box("WindowSill", (side * .684, -.28, .940), (.024, 2.20, .032), "Steel", root, .006)
        box("RoofRail", (side * .572, -.35, 1.185), (.028, 1.48, .024), "BlackSteel", root, .005)
        box("DoorSeamFront", (side * 1.008, .865, .54), (.010, .012, .38), "BlackSteel", root)
        box("DoorSeamRear", (side * 1.008, -.965, .54), (.010, .012, .38), "BlackSteel", root)
        tube("FuelCap", (side * .985, -1.15, .82), (side * 1.005, -1.15, .82), .068, "Titanium", root, 16)
    faced_plate("SharkFin", [(0, -.98, 1.225), (0, -.78, 1.345), (0, -.64, 1.225)],
                (.016, 0, 0), "BlackSteel", root, .004)
    box("FrontPlate", (0, 2.312, .345), (.40, .022, .11), "Ceramic", root, .005)
    box("RearPlate", (0, -2.235, .44), (.40, .022, .11), "Ceramic", root, .005)
    for side in (-1, 1):
        tube("FogLamp", (side * .55, 2.255, .365), (side * .55, 2.275, .365), .046, "Lamp", root, 14)
        tube("ProjectorLow", (side * .56, 2.13, .545), (side * .56, 2.165, .545), .036, "Glass", root, 14)
        tube("ProjectorHigh", (side * .66, 2.10, .555), (side * .66, 2.135, .555), .032, "Steel", root, 14)
    for side in (-1, 1):
        box("MirrorGlass", (side * .824, .255, 1.111), (.17, .018, .062), "Glass", root, .006)
        box("DiffuserFin", (side * .45, -2.0, .40), (.035, .30, .18), "BlackSteel", root, .008)
    tube("ExhaustTipOuter", (.62, -2.20, .368), (.66, -2.27, .368), .072, "Titanium", root, 16)
    tube("ExhaustTipInner", (.63, -2.265, .368), (.66, -2.285, .368), .052, "BlackSteel", root, 16)
    loft_y("GraphiteBumper", [
        (1.94, 0, .402, .884, .169), (2.065, 0, .423, .928, .178),
        (2.220, 0, .418, .820, .150), (2.295, 0, .412, .660, .128),
    ], "CarPaint", root, sides=12, shape=.56)
    faced_plate("HexIntake", [
        (-.64, 2.175, .510), (-.51, 2.275, .555), (.51, 2.275, .555),
        (.64, 2.175, .510), (.45, 2.285, .325), (-.45, 2.285, .325),
    ], (0, -.045, 0), "Rubber", root, .018)
    for side in (-1, 1):
        shell = [(side * x, y, z) for x,y,z in [
            (.38, 2.195, .545), (.780, 2.045, .635), (.885, 1.945, .605),
            (.795, 2.065, .505), (.445, 2.175, .488),
        ]]
        faced_plate("LampPod", shell, (0, -.055, 0), "CarPaint", root, .014)
        lens = [(side * x, y, z) for x,y,z in [
            (.430, 2.198, .530), (.765, 2.088, .598), (.835, 2.035, .585),
            (.792, 2.068, .556), (.710, 2.112, .565), (.460, 2.198, .502),
        ]]
        lens_cx = sum(point[0] for point in lens) / len(lens)
        lens_cz = sum(point[2] for point in lens) / len(lens)
        lens = [(lens_cx + (x - lens_cx) * .90, y, lens_cz + (z - lens_cz) * .90)
                for x, y, z in lens]
        bezel = [(lens_cx + (x - lens_cx) * 1.05, y - .005, lens_cz + (z - lens_cz) * 1.05)
                 for x, y, z in lens]
        faced_plate("HeadlightBezel", bezel, (0, -.005, 0), "BlackSteel", root, .002)
        faced_plate("SteppedHeadlight", lens, (0, -.022, 0), "Lamp", root, .005)
    box("GrilleMesh", (0, 2.305, .432), (.98, .018, .155), "BlackSteel", root, .008)
    box("GrilleFrameTop", (0, 2.312, .515), (1.01, .012, .016), "Steel", root, .004)
    box("GrilleFrameBottom", (0, 2.312, .350), (1.01, .012, .016), "Steel", root, .004)
    for side in (-1, 1):
        box("GrilleFrameSide", (side * .505, 2.312, .432), (.016, .012, .18), "Steel", root, .004)
    box("HoodScoop", (0, 1.42, .775), (.46, .58, .075), "CarPaint", root, .025)
    box("ScoopIntake", (0, 1.69, .765), (.38, .03, .045), "BlackSteel", root, .008)
    box("FrontSplitter", (0, 2.19, .225), (1.52, .40, .035), "BlackSteel", root, .01)
    box("SkidPlate", (0, 2.147, .264), (1.39, .38, .103), "Anodized", root, .042)
    for side in (-1, 1):
        box("TowEye", (.324 * side, 2.316, .301), (.115, .079, .052), "ArmorAmber", root, .013)
    box("TailLampBarHousing", (0, -2.232, .71), (1.50, .025, .085), "BlackSteel", root, .008)
    box("TailLampBar", (0, -2.248, .71), (1.40, .015, .045), "StopLamp", root)
    for side in (-1, 1):
        tube("MirrorStalk", (side * .78, .42, 1.02), (side * .824, .35, 1.111),
             .022, "BlackSteel", root, 8)
    box("RearDiffuser", (0, -1.997, .335), (1.49, .29, .2), "BlackSteel", root, .034)
    for side, key in ((-1, "L"), (1, "R")):
        hinge = Vector((.945 * side, .819, .548))
        door = pivot(f"Door_{key}", hinge, root)

        def sideline(name, points, material_name, bevel=.01, parent=root):
            offset = hinge if parent == door else Vector((0, 0, 0))
            faced_plate(name, [tuple(Vector((side * x, y, z)) - offset) for x, y, z in points],
                         (-side * .022, 0, 0), material_name, parent, bevel, bevel_segments=1)

        sideline("SculptedDoor", [
            (1.014, -.957, .378), (.952, -.563, .345), (.947, .859, .371),
            (.957, .828, .591), (.972, .21, .636), (.995, -.768, .711),
        ], "CarPaint", parent=door)
        sideline("SideIntake", [
            (1.033, -.941, .473), (1.008, -.722, .466), (.973, -.216, .543),
            (1.004, -.72, .629), (1.027, -.916, .613),
        ], "Graphite", parent=door)
        sideline("RockerTrim", [
            (1.016, -1.02, .337), (.969, -.7, .287), (.954, .965, .286),
            (1.0, .99, .319), (.963, .31, .354), (.996, -.798, .349),
        ], "BlackSteel")
        sideline("TailLight", [
            (.282, -2.158, .691), (.774, -2.156, .691), (.881, -2.098, .731),
            (.901, -2.086, .699), (.813, -2.137, .66), (.282, -2.159, .654),
        ], "StopLamp", .003)
        box("FlushDoorHandle", Vector((.966 * side, -.12, .741)) - hinge,
            (.037, .221, .046), "BlackSteel", door, .008)
        batch_children(door, f"DoorMesh_{key}")
        mirror = box("Mirror", (.824 * side, .35, 1.111), (.238, .198, .09), "BlackSteel", root, .037)
        mirror.rotation_euler.z = -.2 * side
        tube("TailPipe", (.62 * side, -1.981, .368), (.64 * side, -2.223, .368),
             .053, "Titanium", root, 12)
        for axle, wheel_y in (("F", 1.388), ("R", -1.42)):
            # Each flared arch follows the wheel opening without covering the tire.
            for segment in range(7):
                theta0, theta1 = (angle * math.pi / 7 for angle in (segment, segment + 1))
                vertical = .345
                coords = []
                for theta, radius, x in ((theta0, .36, 1.11), (theta1, .36, 1.11),
                                          (theta1, .42, 1.06), (theta0, .42, 1.06)):
                    coords.append((side * x, wheel_y + math.cos(theta) * radius,
                                   vertical + math.sin(theta) * radius))
                faced_plate("WheelArch", coords, (-side * .058, 0, 0), "CarPaint", root, .009, 1)

            wheel = pivot(f"Wheel_{axle}{key}", (.92 * side, wheel_y, .345), root)
            tube("Tire", (-.14, 0, 0), (.14, 0, 0), .34, "Rubber", wheel, 24)
            for segment in range(14):
                angle = segment * math.tau / 14.0
                tread = box("TreadShoulder", (.09 * side, .328 * math.cos(angle), .328 * math.sin(angle)),
                            (.08, .028, .086), "TireEdge", wheel)
                tread.rotation_euler.x = angle
            tube("AlloyRim", (.105 * side, 0, 0), (.135 * side, 0, 0), .240, "Anodized", wheel, 20)
            tube("RimLip", (.135 * side, 0, 0), (.145 * side, 0, 0), .250, "Steel", wheel, 24)
            tube("BrakeDisc", (.105 * side, 0, 0), (.115 * side, 0, 0), .180, "BlackSteel", wheel, 16)
            box("BrakeCaliper", (.135 * side, -.12, .14), (.025, .08, .15), "ArmorAmber", wheel, .010)
            for spoke in range(5):
                angle = math.tau * spoke / 5
                start = (.135 * side, .06 * math.cos(angle), .06 * math.sin(angle))
                end_angle = angle + .18
                end = (.135 * side, .225 * math.cos(end_angle), .225 * math.sin(end_angle))
                tube("ForgedSpoke", start, end, .026, "Anodized", wheel, 5, .016)
            for lug in range(5):
                angle = math.tau * lug / 5 + .31
                tube("LugNut", (.136 * side, .040 * math.cos(angle), .040 * math.sin(angle)),
                     (.145 * side, .040 * math.cos(angle), .040 * math.sin(angle)),
                     .012, "BlackSteel", wheel, 6)
            tube("WheelCap", (.145 * side, 0, 0), (.158 * side, 0, 0), .055, "BlackSteel", wheel, 12)
            batch_children(wheel, f"WheelMesh_{axle}{key}")
    for side in (-1, 1):
        for index in range(3):
            box("HoodHeatExtractor", (.36 * side, 1.28 + index * .105, .76 - index * .022),
                (.27, .032, .017), "Graphite", root, .006)
        faced_plate("BonnetAccent", [
            (.10 * side, 1.74, .65), (.19 * side, 1.74, .65),
            (.24 * side, .77, .876), (.135 * side, .77, .876),
        ], (0, 0, -.017), "BlackSteel", root)
        box("RockGuard", (.879 * side, -.05, .238), (.22, 1.67, .10), "Graphite", root, .028)
    box("Ducktail", (0, -1.98, .895), (1.24, .17, .045), "CarPaint", root, .02)
    box("DucktailLip", (0, -2.065, .915), (1.24, .035, .022), "BlackSteel", root, .006)
    box("ThirdBrakeLight", (0, -2.07, .93), (.55, .02, .012), "StopLamp", root)
    batch_children(root, "CarTrim", ("Unibody-convcol",))


def build_tank():
    root = pivot("Tank", (0, 0, 0))
    loft_y("WeldedHull", [
        (-2.81, 0, .979, 1.44, .32), (-2.55, 0, 1.022, 1.56, .424),
        (-1.75, 0, 1.077, 1.61, .435), (1.54, 0, 1.071, 1.57, .443),
        (2.19, 0, .97, 1.535, .325), (2.73, 0, .773, 1.424, .255),
        (2.96, 0, .659, 1.268, .132),
    ], "MilitaryGreen", root, sides=12, shape=.37, smooth=False)
    for y in (-1.70, -.40, .90):
        box("HullSeam", (0, y, 1.515), (1.80, .018, .014), "BlackSteel", root, .002)
    faced_plate("GlacisArmor", [
        (-1.36, 1.57, 1.46), (1.36, 1.57, 1.46), (1.44, 2.1, 1.21),
        (1.264, 2.799, .972), (-1.264, 2.799, .972), (-1.44, 2.1, 1.21),
    ], (0, 0, -.13), "MilitaryGreen", root, .035)
    for side in (-1, 1):
        x = 1.513 * side
        track = []
        # Profiled outer caterpillar track loop leaving all 7 roadwheels clearly exposed.
        track.append(box("TrackTopRun", (x + .12 * side, 0, .975), (.62, 5.15, .075), "Rubber", root, .015))
        track.append(box("TrackBottomRun", (x + .12 * side, 0, .105), (.62, 4.45, .065), "Rubber", root, .015))
        for end_sign in (-1, 1):
            slope = box("TrackSlope", (x + .12 * side, end_sign * 2.40, .34), (.62, .62, .070), "Rubber", root, .015)
            slope.rotation_euler.x = -0.68 * end_sign
            track.append(slope)
            wrap = box("TrackWrap", (x + .12 * side, end_sign * 2.74, .74), (.62, .52, .070), "Rubber", root, .015)
            wrap.rotation_euler.x = 0.65 * end_sign
            track.append(wrap)
        track.append(box("TrackSpine", (x - .15 * side, 0, .555), (.16, 4.80, .86), "BlackSteel", root, .04))
        for slot in range(7):
            y = -2.15 + .715 * slot
            track.append(tube("Roadwheel", (x, y, .476), (x + .346 * side, y, .476),
                              .329, "Rubber", root, 18))
            track.append(tube("Rim", (x + .342 * side, y, .476), (x + .365 * side, y, .476),
                              .229, "Steel", root, 16))
            track.append(tube("Hub", (x + .364 * side, y, .476), (x + .391 * side, y, .476),
                              .108, "BlackSteel", root, 12))
            track.append(tube("HubCap", (x + .392 * side, y, .476), (x + .402 * side, y, .476),
                              .062, "Steel", root, 12))
            for bolt in range(6):
                angle = math.tau * bolt / 6.0
                track.append(tube("WheelBolt",
                                  (x + .392 * side, y + .14 * math.cos(angle), .476 + .14 * math.sin(angle)),
                                  (x + .410 * side, y + .14 * math.cos(angle), .476 + .14 * math.sin(angle)),
                                  .022, "Titanium", root, 6))
        for pad in range(20):
            y = -2.38 + .25 * pad
            track.append(box("TrackCleat", (x, y, .087), (.678, .091, .116), "Anodized", root, .011))
            track.append(box("TrackPad", (x, y, .032), (.60, .074, .035), "Rubber", root, .006))
        for center in (-2.29, 2.29):
            for angle in (-.9, -.49, 0.0, .49, .9):
                cleat = box("EndCleat", (x, center + math.copysign(.43 * math.cos(angle), center),
                                         .573 + .43 * math.sin(angle)),
                            (.674, .096, .127), "Anodized", root, .012)
                cleat.rotation_euler.x = angle if center > 0 else -angle
                track.append(cleat)
        join_meshes(track, "LeftTrack" if side < 0 else "RightTrack")
        for index in range(5):
            y = -2.2 + index * .943
            coords = [(1.868 * side, y, 1.252), (1.868 * side, y + .925, 1.258),
                      (1.885 * side, y + .911, .826), (1.838 * side, y + .647, .755),
                      (1.838 * side, y + .112, .787)]
            faced_plate("SideArmorTile", coords, (-.213 * side, 0, 0), "MilitaryGreen", root, .025)
            box("TileMount", (1.887 * side, y + .205, 1.096), (.05, .11, .083), "Anodized", root, .011)
        box("RunningLight", (1.29 * side, 2.638, .978), (.209, .135, .088), "Lamp", root, .014)
        box("LightCage", (1.28 * side, 2.591, 1.032), (.269, .21, .045), "BlackSteel", root, .01)
        box("RecoveryLug", (1.003 * side, 2.797, .708), (.154, .135, .169), "Anodized", root, .022)
        box("RearGrille", (.918 * side, -2.816, .964), (.67, .11, .301), "BlackSteel", root, .024)
        for row in range(4):
            box("GrilleSlat", (.918 * side, -2.878, .886 + row * .052), (.54, .048, .02), "Anodized", root)
        for y in (-1.75, -.65, 1.35, 2.25):
            box("FenderSupport", (1.78 * side, y, 1.105), (.075, .055, .14), "MilitaryGreen", root, .01)
    turret = pivot("TankTurret", (0, -.34, 1.451), root)
    for y in (-1.02, .18):
        box("TurretSeam", (0, y, 1.862), (1.30, .018, .014), "BlackSteel", turret, .002)
    for side in (-1, 1):
        for y in (-.55, .45):
            tube("LiftingEye", (side * .62, y, 1.83), (side * .62, y, 1.89),
                 .045, "Steel", turret, 10)
    loft_z("TurretCasting", [
        (.01, 0, -.036, .948, 1.102), (.232, 0, -.051, 1.263, 1.428),
        (.464, 0, -.059, 1.207, 1.386), (.659, 0, -.255, .912, 1.095),
    ], "MilitaryGreen", turret, sides=12, shape=.35, smooth=False)
    for side in (-1, 1):
        faced_plate("SlopedCheek", [(side * x, y, z) for x, y, z in [
            (.292, 1.42, .33), (.808, 1.292, .434), (1.207, .587, .46),
            (1.307, .485, .271), (1.076, .789, .128), (.46, 1.359, .157),
        ]], (0, -.21, 0), "MilitaryGreen", turret, .037)
        for slot in range(2):
            box("StowageCase", (side * 1.083, -.374 - .462 * slot, .354),
                (.35, .429, .32), "BlackSteel", turret, .042)
        box("IdentificationTile", (side * 1.274, -.48, .425), (.028, .35, .11), "Ceramic", turret, .015)
    tube("HatchRim", (-.501, -.393, .579), (-.501, -.393, .718), .337, "BlackSteel", turret, 20)
    tube("HatchLid", (-.501, -.393, .71), (-.501, -.393, .769), .301, "MilitaryGreen", turret, 20)
    box("HatchHandle", (-.426, -.404, .787), (.206, .038, .055), "Titanium", turret, .012)
    box("OpticalBlock", (.56, .34, .66), (.373, .533, .238), "BlackSteel", turret, .043)
    box("OpticalGlass", (.56, .615, .664), (.224, .03, .103), "Glass", turret, .012)
    tube("Aerial", (.868, -.892, .532), (1.023, -1.031, 1.7), .02, "Anodized", turret, 8, .009)
    barrel = pivot("TankBarrel", (0, 1.052, .325), turret)
    box("Mantlet", (0, .027, 0), (.748, .542, .487), "BlackSteel", barrel, .092)
    tube("RecoilShroud", (0, .29, 0), (0, .936, 0), .178, "MilitaryGreen", barrel, 20, .142)
    tube("Sleeve", (0, .88, 0), (0, 1.946, 0), .13, "MilitaryGreen", barrel, 20, .113)
    tube("Barrel", (0, 1.886, 0), (0, 2.891, 0), .102, "Anodized", barrel, 20, .088)
    tube("BarrelCollar", (0, 2.583, 0), (0, 2.627, 0), .108, "Titanium", barrel, 20)
    box("MuzzleBrake", (0, 2.86, 0), (.30, .20, .30), "BlackSteel", barrel, .03)
    box("MuzzleSlot", (0, 2.86, 0), (.32, .06, .12), "Graphite", barrel, .01)
    tube("MuzzleSleeve", (0, 2.79, 0), (0, 2.927, 0), .123, "BlackSteel", barrel, 20)
    tube("BoreInset", (0, 2.924, 0), (0, 2.931, 0), .072, "Rubber", barrel, 20)
    pivot("MuzzleSocket", (0, 2.96, 0), barrel)
    for side in (-1, 1):
        faced_plate("CamouflageGlacis", [
            (.31 * side, 1.60, 1.466), (1.25 * side, 1.60, 1.466),
            (1.18 * side, 2.11, 1.212), (.87 * side, 2.28, 1.151),
        ], (0, 0, -.018), "CeramicOlive", root)
        for index in range(3):
            box("MaintenancePanel", (side * .92, -.67 - index * .23, 1.497),
                (.44, .16, .035), "BlackSteel", root, .021)
    for side in (-1, 1):
        box("Fender", (1.79 * side, 0, 1.18), (.45, 5.55, .06), "MilitaryGreen", root, .02)
        for y in (-2.0, -0.7, 0.7, 2.0):
            box("FenderSupport", (1.79 * side, y, 1.12), (.08, .12, .12), "BlackSteel", root, .01)
        box("MudFlapFront", (1.79 * side, 2.79, .98), (.45, .06, .36), "Rubber", root, .01)
        box("MudFlapRear", (1.79 * side, -2.79, .98), (.45, .06, .36), "Rubber", root, .01)
        for y in (-1.65, 0, 1.65):
            tube("ReturnRoller", (1.64 * side, y, 1.00), (1.82 * side, y, 1.00),
                 .10, "Anodized", root, 12)
        tube("DriveSprocket", (1.62 * side, 2.56, .55), (1.84 * side, 2.56, .55),
             .36, "Anodized", root, 16)
        tube("IdlerWheel", (1.62 * side, -2.56, .55), (1.84 * side, -2.56, .55),
             .36, "Anodized", root, 16)
        tube("TowCable", (1.91 * side, -2.45, 1.20), (1.91 * side, 2.45, 1.20),
             .035, "Steel", root, 8)
        for y in (-2.0, -1.0, 0, 1.0, 2.0):
            box("CableClamp", (1.91 * side, y, 1.20), (.08, .06, .08), "BlackSteel", root, .005)
        tube("ShovelHandle", (1.90 * side, -1.55, 1.26), (1.90 * side, -2.15, 1.26),
             .022, "Titanium", root, 8)
        box("ShovelBlade", (1.90 * side, -2.32, 1.26), (.06, .30, .16), "Steel", root, .01)
        box("TailLight", (.918 * side, -2.85, 1.02), (.18, .05, .10), "StopLamp", root, .01)

    for side in (-1, 1):
        for index in range(3):
            box("SpareTrack", (1.18 * side, -.75 - index * .16, .62), (.05, .13, .22),
                "Anodized", turret, .01)
            tube("SmokeLauncher", (1.20 * side, .02 + index * .09, .58),
                 (1.27 * side, .26 + index * .09, .66), .055, "BlackSteel", turret, 10)
    for dx, dy in ((-.15, -.15), (.15, -.15), (-.15, .15), (.15, .15)):
        box("Periscope", (-.501 + dx, -.393 + dy, .80), (.10, .06, .08),
            "BlackSteel", turret, .01)
    box("MGmount", (.55, -.55, .82), (.22, .30, .18), "BlackSteel", turret, .02)
    box("MGReceiver", (.55, -.38, .95), (.14, .42, .16), "Graphite", turret, .02)
    tube("MGBarrel", (.55, -.18, .96), (.55, .55, .96), .035, "BlackSteel", turret, 10, .025)
    box("AmmoBox", (.55, -.62, .92), (.16, .20, .14), "MilitaryGreen", turret, .02)
    box("StowageBasket", (0, -1.02, .54), (1.40, .35, .25), "BlackSteel", turret, .02)
    box("BasketLid", (0, -1.02, .68), (1.44, .39, .04), "MilitaryGreen", turret, .01)

    tube("DriverHatchRim", (-.48, 1.75, 1.49), (-.48, 1.75, 1.52), .28, "BlackSteel", root, 20)
    tube("DriverHatch", (-.48, 1.75, 1.51), (-.48, 1.75, 1.54), .25, "MilitaryGreen", root, 20)
    for side in (-1, 1):
        box("EngineGrille", (side * .55, -1.55, 1.49), (.55, .95, .03), "BlackSteel", root, .01)
        for row in range(5):
            box("EngineSlat", (side * .55, -1.95 + row * .18, 1.51), (.50, .03, .02),
                "Anodized", root)
        box("FenderEdge", (1.98 * side, 0, 1.19), (.03, 5.55, .07), "BlackSteel", root, .01)
    faced_plate("TurretCamo", [
        (.22, .12, .66), (.72, .02, .67), (.62, -.28, .65), (.18, -.18, .66),
    ], (0, 0, .008), "CeramicOlive", turret, .004)
    faced_plate("TurretCamo", [
        (-.20, .30, .66), (-.65, .15, .67), (-.55, -.10, .65), (-.15, -.05, .66),
    ], (0, 0, .008), "CeramicOlive", turret, .004)

    box("CollisionGuide-noimp", (0, 0, .81), (3.76, 5.65, 1.52), "Graphite", root)
    batch_children(turret, "TurretMesh")
    batch_children(barrel, "BarrelMesh")
    batch_children(root, "TankHullMesh", ("CollisionGuide-noimp", "LeftTrack", "RightTrack"))


def build_helicopter():
    root = pivot("Helicopter", (0, 0, 0))
    loft_y("Cabin", [
        (-2.0, 0, 1.204, .293, .275), (-1.49, 0, 1.12, .585, .469),
        (-.722, 0, 1.033, .741, .623), (.08, 0, 1.016, .708, .574),
        (.915, 0, .965, .654, .541), (1.673, 0, .87, .525, .41),
        (2.207, 0, .805, .399, .268), (2.658, 0, .79, .204, .156),
        (2.804, 0, .786, .096, .079),
    ], "AircraftGray", root, sides=20, shape=.71)
    loft_y("TailBoom", [
        (-5.68, 0, 1.457, .116, .149), (-4.812, 0, 1.433, .169, .175),
        (-3.698, 0, 1.392, .223, .208), (-2.445, 0, 1.28, .31, .261),
        (-1.582, 0, 1.12, .494, .358),
    ], "AircraftGray", root, sides=14, shape=.64)
    loft_y("TransmissionCowling", [
        (-1.653, 0, 1.421, .337, .142), (-1.141, 0, 1.617, .449, .245),
        (-.541, 0, 1.723, .464, .283), (.201, 0, 1.629, .39, .247),
        (.471, 0, 1.536, .274, .156),
    ], "AircraftGray", root, sides=18, shape=.7)
    loft_y("TandemGlazing", [
        (-.61, 0, 1.422, .475, .171), (-.195, 0, 1.516, .526, .283),
        (.291, 0, 1.525, .517, .314), (.756, 0, 1.444, .473, .294),
        (1.179, 0, 1.297, .405, .262), (1.641, 0, 1.137, .376, .219),
        (2.016, 0, 1.052, .31, .147), (2.281, 0, .944, .21, .095),
    ], "Glass", root, sides=16, shape=.65)
    loft_y("CanopyDivider", [
        (.726, 0, 1.45, .476, .301), (.775, 0, 1.44, .473, .301),
        (.809, 0, 1.425, .462, .294),
    ], "BlackSteel", root, sides=16, shape=.65)
    for side in (-1, 1):
        def fuselage_panel(name, points, mat, bevel=.005):
            faced_plate(name, [(x * side, y, z) for x, y, z in points],
                         (-side * .067, 0, -.032), mat, root, bevel)

        fuselage_panel("DoorArmor", [
            (.696, -.639, 1.179), (.718, -.08, 1.118), (.669, .699, 1.057),
            (.621, .95, .752), (.575, .515, .613), (.665, -.569, .668),
            (.752, -.836, .892),
        ], "AircraftGray", .015)
        fuselage_panel("RescueMark", [
            (.721, -.59, 1.049), (.731, -.378, 1.026), (.724, -.197, .87),
            (.73, -.405, .905),
        ], "Ceramic")
        fuselage_panel("SweptPylon", [
            (.568, .458, .894), (1.34, -.124, .815), (1.627, -.518, .771),
            (1.457, -.727, .769), (.677, -.549, .762),
        ], "AircraftGray", .041)
        box("HeatExhaust", (.471 * side, -1.069, 1.643), (.294, .343, .2), "BlackSteel", root, .052)
        tube("ExhaustPipe", (.471 * side, -1.22, 1.64), (.471 * side, -1.55, 1.68),
             .09, "BlackSteel", root, 12)
        tube("ExhaustRing", (.471 * side, -1.53, 1.68), (.471 * side, -1.56, 1.68),
             .10, "BlackSteel", root, 12)
        for slot in range(4):
            box("RadiatorLouver", (.543 * side, -.94 + slot * .145, 1.648),
                (.067, .085, .108), "BlackSteel", root, .009)
        tube("Skid", (1.002 * side, -1.423, .09), (1.002 * side, 1.362, .09),
             .058, "BlackSteel", root, 14)
        tube("SkidNose", (1.002 * side, 1.332, .09), (1.007 * side, 1.8, .33),
             .057, "Titanium", root, 14, .039)
        for y in (-.88, .97):
            tube("SkidSupport", (.521 * side, y, .575), (1.002 * side, y - .101, .09),
                 .062, "AircraftGray", root, 14, .049)
        tube("EquipmentPod", (1.382 * side, -.791, .667), (1.382 * side, .229, .667),
             .161, "BlackSteel", root, 20, .138)
        tube("PodBand", (1.382 * side, .09, .667), (1.382 * side, .131, .667),
             .15, "Ceramic", root, 20)
        tube("PodFront", (1.382 * side, .218, .667), (1.382 * side, .282, .667),
             .138, "Titanium", root, 20, .115)
        for port in range(5):
            angle = math.tau * port / 5
            x = 1.382 * side + .071 * math.cos(angle)
            z = .667 + .071 * math.sin(angle)
            tube("PodInset", (x, .282, z), (x, .293, z), .023, "Rubber", root, 9)
        box("NavigationLight", (1.535 * side, -.54, .802), (.143, .158, .064),
            "StopLamp" if side < 0 else "Lamp", root, .015)
    faced_plate("SweptTailFin", [
        (0, -4.729, 1.486), (0, -5.1, 2.072), (0, -5.594, 2.538),
        (0, -5.869, 2.49), (0, -5.657, 1.014), (0, -5.246, .991),
    ], (.103, 0, 0), "AircraftGray", root, .038)
    faced_plate("FinPanel", [
        (.109, -5.268, 1.994), (.109, -5.596, 2.416), (.109, -5.745, 2.405),
        (.109, -5.562, 1.477), (.109, -5.449, 1.509),
    ], (-.016, 0, 0), "Ceramic", root, .005)
    box("Tailplane", (0, -4.57, 1.432), (1.692, .611, .085), "AircraftGray", root, .031)
    loft_y("ChinSensor", [
        (1.803, 0, .556, .232, .134), (2.155, 0, .541, .261, .207),
        (2.342, 0, .552, .179, .142),
    ], "BlackSteel", root, sides=20, shape=.85)
    tube("SensorLens", (0, 2.314, .547), (0, 2.365, .547), .096, "Visor", root, 20, .088)
    rotor = pivot("MainRotor", (0, -.465, 2.135), root)
    tube("Mast", (0, 0, -.235), (0, 0, .097), .093, "Titanium", rotor, 16)
    tube("RotorHub", (0, 0, -.054), (0, 0, .069), .211, "BlackSteel", rotor, 20)
    annulus("Swashplate", .18, .30, .022, "Titanium", rotor)
    tube("RotorCap", (0, 0, .065), (0, 0, .135), .155, "Titanium", rotor, 20, .105)
    for index in range(4):
        angle = math.pi * index / 2
        tube("PitchLink", (.16 * math.cos(angle), .16 * math.sin(angle), .025),
             (.225 * math.cos(angle), .225 * math.sin(angle), .10), .018, "Titanium", rotor, 8)
    for index in range(4):
        angle = math.pi * index / 2
        blade_root = pivot("BladeArm", (0, 0, 0), rotor)
        blade_root.rotation_euler.z = angle
        box("BladeGrip", (.30, 0, .025), (.26, .11, .085), "BlackSteel", blade_root, .02)
        faced_plate("TaperedRotor", [
            (.195, -.081, .03), (.913, -.174, .052), (3.798, -.212, .038),
            (4.788, -.067, .012), (4.669, .068, .03), (1.142, .129, .066),
        ], (0, 0, -.031), "BlackSteel", blade_root, .007)
        faced_plate("RotorFlash", [(4.039, -.174, .042), (4.366, -.127, .032),
                                   (4.331, .082, .041), (4.03, .093, .046)],
                    (0, 0, -.006), "Ceramic", blade_root, .001)
        box("BladeTipCap", (4.70, 0, .035), (.18, .16, .055), "Ceramic", blade_root, .012)
        batch_children(blade_root, "BladeMesh")
    tail = pivot("TailRotor", (.117, -5.484, 1.999), root)
    box("TailGearbox", (-.09, 0, 0), (.18, .30, .26), "AircraftGray", tail, .03)
    tube("TailHub", (0, 0, 0), (.235, 0, 0), .13, "BlackSteel", tail, 16)
    for index in range(4):
        angle = math.tau * index / 4
        blade = box("TailBlade", (.21, math.cos(angle) * .379, math.sin(angle) * .379),
                    (.031, .61, .122), "AircraftGray", tail, .011)
        blade.rotation_euler.x = angle + .09
    batch_children(tail, "TailRotorMesh")
    # Cockpit structure: frames, sills and hinges read as real doors and glass.
    for side in (-1, 1):
        box("CockpitFrameFront", (side * .735, .93, 1.06), (.05, .05, .72), "AircraftGray", root, .008)
        box("CockpitFrameRear", (side * .735, -.62, 1.04), (.05, .05, .78), "AircraftGray", root, .008)
        box("CockpitSill", (side * .73, .15, .76), (.05, 1.62, .06), "AircraftGray", root, .008)
        box("CockpitHeader", (side * .70, .15, 1.46), (.05, 1.62, .05), "AircraftGray", root, .008)
        box("WindowDivider", (side * .735, .18, 1.10), (.05, .04, .68), "AircraftGray", root, .006)
        for y in (-.58, .86):
            box("DoorHinge", (side * .755, y, .95), (.03, .07, .10), "BlackSteel", root, .006)
        # Engine intakes and heat shields above the cabin.
        box("EngineIntake", (side * .46, -.82, 1.58), (.24, .42, .22), "BlackSteel", root, .03)
        box("IntakeLip", (side * .47, -.62, 1.58), (.20, .03, .18), "Titanium", root, .01)
        for index in range(3):
            box("IntakeSlat", (side * .46, -.64 + index * .07, 1.58), (.18, .012, .012), "Graphite", root)
        box("HeatShield", (side * .50, -1.07, 1.78), (.35, .40, .04), "Titanium", root, .01)
        # Tail boom panel breaks and a unit stripe sized cleanly to the tapered boom.
        for index in range(3):
            box("TailPanelLine", (side * .16, -3.0 - index * .62, 1.38), (.014, .016, .18), "BlackSteel", root)
        for index, (band_y, band_z, band_r) in enumerate(((-2.9, 1.32, .258), (-3.8, 1.39, .218), (-4.6, 1.43, .178))):
            tube("TailBand", (0, band_y, band_z), (0, band_y + .016, band_z),
                 band_r, "BlackSteel", root, 16)
        box("UnitMarkBorder", (side * .28, -3.05, 1.33), (.012, .34, .18), "BlackSteel", root, .004)
        box("UnitMark", (side * .288, -3.05, 1.33), (.006, .30, .14), "Ceramic", root)
        box("FuselageSeamH", (side * .708, .05, .94), (.012, 1.45, .016), "BlackSteel", root, .002)
        for seam_y in (-0.52, -0.05, 0.42):
            box("FuselageSeamV", (side * .708, seam_y, .98), (.012, .016, .42), "BlackSteel", root, .002)
        faced_plate("TailStripe", [
            (side * .155, -4.75, 1.46), (side * .155, -2.55, 1.35),
            (side * .155, -2.55, 1.29), (side * .155, -4.75, 1.40),
        ], (side * .008, 0, 0), "CeramicBlue", root)
        box("TailplaneEndplate", (side * .846, -4.57, 1.50), (.035, .61, .18), "AircraftGray", root, .01)
        tube("NosePitot", (side * .38, 2.02, .82), (side * .38, 2.34, .82), .015, "Titanium", root, 8)
    # Belly antenna, searchlight and rescue hoist.
    tube("BellyAntenna", (0, -3.1, .98), (0, -3.55, .46), .012, "BlackSteel", root, 8)
    tube("Searchlight", (.28, 2.20, .48), (.28, 2.26, .48), .062, "Lamp", root, 16)
    tube("ChinGunMount", (0, 2.12, .40), (0, 2.12, .30), .08, "BlackSteel", root, 12)
    box("ChinGunBody", (0, 2.16, .34), (.16, .22, .12), "Graphite", root, .02)
    tube("ChinGunBarrel", (0, 2.30, .35), (0, 2.62, .35), .025, "BlackSteel", root, 8)
    tube("HoistArm", (.72, -.20, 1.14), (1.02, -.20, 1.14), .05, "AircraftGray", root, 12)
    tube("HoistCable", (1.02, -.20, 1.14), (1.02, -.20, .72), .018, "BlackSteel", root, 8)
    box("SkidStep", (.998, .20, .14), (.18, .30, .04), "BlackSteel", root, .01)
    box("SkidStep", (.998, -.80, .14), (.18, .30, .04), "BlackSteel", root, .01)
    tube("TailSkid", (0, -4.85, .92), (0, -5.15, .55), .028, "BlackSteel", root, 8)
    for side in (-1, 1):
        box("SkidWear", (side * .86, .05, .035), (.09, 2.5, .018), "Steel", root, .004)
    tube("Wiper", (-.26, 1.96, 1.13), (.26, 1.96, 1.13), .012, "BlackSteel", root, 8)
    box("WindshieldPost", (0, 2.02, 1.02), (.04, .05, .16), "AircraftGray", root, .006)
    for side in (-1, 1):
        box("DoorOutline", (side * .742, -.60, 1.05), (.012, .012, .62), "BlackSteel", root)
        box("DoorOutline", (side * .742, .90, 1.06), (.012, .012, .58), "BlackSteel", root)
        box("CabinStep", (side * .70, -.10, .62), (.18, .35, .04), "BlackSteel", root, .008)
    faced_plate("TailAntenna", [
        (0, -3.40, 1.52), (0, -3.55, 1.72), (0, -3.62, 1.72), (0, -3.48, 1.52),
    ], (.008, 0, 0), "BlackSteel", root)
    box("UnitMarkBorder", (0, -3.20, 1.505), (.16, .44, .018), "BlackSteel", root, .004)
    box("UnitMark", (0, -3.20, 1.516), (.12, .38, .008), "Ceramic", root)

    for side in (-1, 1):
        faced_plate("CrewDoorAccent", [
            (.706 * side, -.62, .76), (.758 * side, -.36, .86),
            (.748 * side, .36, .92), (.697 * side, .61, .85),
            (.685 * side, .49, .76), (.695 * side, -.53, .70),
        ], (-side * .04, 0, 0), "CeramicBlue", root, .015)
        box("RescueHandle", (.752 * side, -.53, 1.033), (.037, .22, .033), "ChitinEdge", root, .007)
    batch_children(root, "HelicopterHull")



def build_motor_pool():
    root = pivot("CivicMotorPool", (0, 0, 0))
    for center_x, center_y, width, depth in [(0, 0, 6.2, 9.0), (21, -2, 7.8, 10.0), (34, -3, 10.6, 11.0)]:
        for side in (-1, 1):
            line_x = center_x + side * width * .5
            for cap in (-1, 1):
                line_y = center_y + cap * depth * .5
                box("BayEdge", (line_x, line_y - cap * .62, 0), (.13, 1.35, .016), "ArmorAmber", root)
                box("BayEdge", (line_x - side * .70, line_y, 0), (1.39, .13, .016), "ArmorAmber", root)
        for index in range(5):
            x = center_x + (index - 2) * .61
            mark = box("ClearanceMark", (x, center_y + depth * .47, 0), (.31, .61, .016), "BlackSteel", root)
            mark.rotation_euler.z = -.47
    box("PadMark", (32.85, -3, 0), (.31, 3.35, .016), "Lines", root)
    box("PadMark", (35.15, -3, 0), (.31, 3.35, .016), "Lines", root)
    box("PadMark", (34, -3, 0), (2.32, .31, .016), "Lines", root)
    batch_children(root, "PaintedVehicleBays")

def build_barrier():
    root = pivot("RoadBarrier", (0, 0, 0))
    profile = [
        (0, 0, 0, 1.184, .316), (.15, 0, 0, 1.184, .307),
        (.385, 0, 0, 1.108, .207), (.689, 0, 0, 1.081, .148), (.779, 0, 0, 1.023, .125),
    ]
    loft_z("ConcreteCasting-col", profile, "Concrete", root, sides=12, shape=.38, smooth=False)
    for side in (-1, 1):
        for index in range(3):
            x = -.73 + index * .49
            faced_plate("ReflectiveStrip", [
                (x - .091, side * .164, .58), (x + .071, side * .164, .58),
                (x + .225, side * .215, .292), (x + .063, side * .218, .292),
            ], (0, -.01 * side, 0), "ArmorAmber", root, .003)
    batch_children(root, "RoadBarrierMarkings", ("ConcreteCasting-col",))


def build_stage():
    root = pivot("InspectionBay", (0, 0, 0))
    box("Deck-col", (0, 0, -.58), (44, 44, .61), "Floor", root, .05)
    tube("TurntableFoundation", (0, 0, -.3), (0, 0, -.083), 4.63, "BlackSteel", root, 64)
    tube("TurntableSurface", (0, 0, -.083), (0, 0, -.014), 4.44, "Floor", root, 64)
    annulus("TurntableRim", 4.43, 4.55, -.078, "Anodized", root)
    annulus("InsetSafetyLine", 4.15, 4.174, -.011, "Lines", root)
    for i in range(8):
        angle = math.tau * i / 8 + math.pi / 8
        marker = box("Locator", (4.285 * math.cos(angle), 4.285 * math.sin(angle), -.01),
                     (.18, .085, .006), "WarmLight", root, .004)
        marker.rotation_euler.z = angle
    for side in (-1, 1):
        for y in (-5.75, 5.5):
            box("GuideChannel", (side * 5.195, y, -.258), (.076, 8.24, .019), "BlackSteel", root)
        for y in (-2.99, 0.0, 2.99):
            box("GuideLight", (side * 5.195, y, -.243), (.058, .423, .014), "Lamp", root, .004)
    box("RearBulkhead", (0, -8.32, 3.25), (27.4, .4, 7.4), "Wall", root, .039)
    box("LeftBulkhead", (-12.91, .98, 3.2), (.332, 18.3, 7.26), "Wall", root, .049)
    box("WallKickPlate", (0, -8.087, .321), (25.85, .23, 1.21), "BlackSteel", root, .035)
    box("OverheadRail", (0, -7.948, 5.7), (25.85, .49, .48), "BlackSteel", root, .035)
    box("OverheadLight", (0, -7.756, 5.464), (25.45, .034, .044), "Lamp", root)
    for bay in range(-3, 4):
        x = bay * 3.65
        box("ServicePanel", (x, -8.084, 2.996), (3.319, .103, 3.98), "Wall", root, .05)
        box("PanelRib", (x - 1.827, -7.93, 2.84), (.191, .396, 5.736), "BlackSteel", root, .035)
        faced_plate("PanelBrace", [
            (x - 1.54, -7.981, 1.181), (x - 1.4, -7.981, 1.16), (x + 1.531, -7.981, 4.73),
            (x + 1.355, -7.981, 4.743),
        ], (0, -.023, 0), "BlackSteel", root)
        if bay in (-2, 0, 2):
            box("VerticalLamp", (x - 1.818, -7.713, 2.68), (.072, .057, 2.91),
                "WarmLight", root, .008)
    for x in (-8.84, 8.84):
        box("EdgeLightHousing", (x, -6.03, -.043), (.19, 2.58, .363), "BlackSteel", root, .027)
        box("EdgeLight", (x, -6.03, .147), (.055, 2.47, .029), "WarmLight", root, .008)
    bay = batch_children(root, "BayArchitecture", ("Deck-col",))
    if bay is not None:
        bpy.context.view_layer.objects.active = bay
        bpy.ops.object.transform_apply(location=True, rotation=False, scale=False)


def export_model(name, build):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    build()
    path = OUTPUT / f"{name}.glb"
    bpy.ops.export_scene.gltf(
        filepath=str(path), export_format="GLB", export_animations=False,
        export_materials="EXPORT", export_yup=True, export_apply=True,
    )


if __name__ == "__main__":
    OUTPUT.mkdir(parents=True, exist_ok=True)
    for model, builder in (
        ("antboy", build_antboy), ("car", build_car), ("tank", build_tank),
        ("helicopter", build_helicopter), ("road_barrier", build_barrier),
        ("inspection_bay", build_stage), ("civic_motor_pool", build_motor_pool),
    ):
        export_model(model, builder)
