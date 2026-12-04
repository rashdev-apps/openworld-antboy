"""Build the original Antboy art in Blender and export the runtime GLB files."""

import math
from pathlib import Path

import bmesh
import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree

OUTPUT = Path(__file__).resolve().parents[1] / "assets" / "models"
PALETTE = {
    "Copper": ("8C432E", 0.38, 0.43),
    "Steel": ("34434D", 0.32, 0.55),
    "Titanium": ("997A54", 0.38, 0.48),
    "Visor": ("E79036", 0.17, 0.32),
    "Ceramic": ("CFD0BF", 0.24, 0.36),
    "CarPaint": ("AC502F", 0.35, 0.36),
    "MilitaryGreen": ("49594F", 0.18, 0.55),
    "AircraftGray": ("425867", 0.32, 0.43),
    "StopLamp": ("F53B25", 0.15, 0.38),
    "WarmLight": ("ED9B55", 0.0, 0.42),
    "Wall": ("29333E", 0.15, 0.7),
    "BlackSteel": ("242A31", 0.4, 0.45),
    "ArmorAmber": ("C87924", 0.52, 0.32),
    "Graphite": ("242F37", 0.08, 0.65),
    "Rubber": ("12161C", 0.10, 0.68),
    "Anodized": ("4D5961", 0.72, 0.33),
    "Glass": ("263D48", 0.55, 0.20),
    "Optics": ("EDA942", 0.32, 0.28),
    "Lamp": ("C9ECE4", 0.14, 0.26),
    "Concrete": ("414947", 0.05, 0.83),
    "Floor": ("20262C", 0.12, 0.77),
    "RallyWheel": ("9B7250", 0.48, 0.42),
    "TireEdge": ("25282B", 0.03, 0.86),
    "ArmorDeep": ("5E2F26", 0.28, 0.47),
    "ChitinEdge": ("C88959", 0.28, 0.47),
    "CeramicOlive": ("788168", 0.12, 0.57),
    "CeramicBlue": ("6E8991", 0.19, 0.5),
    "Lines": ("434C4D", 0.24, 0.68),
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
    if key in ("Optics", "Lamp", "Visor", "StopLamp", "WarmLight"):
        shader.inputs["Emission Color"].default_value = (*color, 1)
        shader.inputs["Emission Strength"].default_value = {"Visor": .16, "Optics": .32, "StopLamp": .32}.get(key, .85)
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

    bone("Root", (0, 0, 0), (0, 0, .18))
    bone("Hips", (0, 0, .91), (0, 0, 1.12), "Root")
    bone("Spine", (0, 0, 1.12), (0, .025, 1.58), "Hips")
    bone("Head", (0, .027, 1.58), (0, .023, 1.89), "Spine")
    for suffix, side in (("L", -1), ("R", 1)):
        for name, start, end, parent in (
            ("UpperArm", (.244, .011, 1.489), (.348, -.032, 1.215), "Spine"),
            ("Forearm", (.348, -.032, 1.215), (.405, .067, .974), "UpperArm"),
            ("Hand", (.405, .067, .974), (.422, .081, .855), "Forearm"),
            ("Thigh", (.122, -.006, .956), (.146, .023, .548), "Hips"),
            ("Shin", (.146, .023, .548), (.177, -.035, .194), "Thigh"),
            ("Foot", (.177, -.035, .194), (.175, .128, .075), "Shin"),
        ):
            attach = parent if parent in ("Spine", "Hips") else f"{parent}.{suffix}"
            bone(f"{name}.{suffix}", (side * start[0], *start[1:]), (side * end[0], *end[1:]), attach)
    bpy.ops.object.mode_set(mode="OBJECT")

    meshes = []
    skin_meshes = {}

    def skin(bone_name, obj):
        group = obj.vertex_groups.new(name=bone_name)
        group.add(list(range(len(obj.data.vertices))), 1.0, "REPLACE")
        meshes.append(obj)
        skin_meshes[obj.name] = obj

    skin("Hips", loft_z("HipHarness", [
        (.867, 0, -.008, .112, .099), (.931, 0, -.015, .217, .124),
        (1.005, 0, -.006, .213, .142), (1.088, 0, .004, .171, .116),
        (1.14, 0, .011, .168, .111)], "Graphite", sides=20, shape=.84))
    skin("Spine", loft_z("ArmoredUndersuit", [
        (1.01, 0, .008, .146, .107), (1.116, 0, -.008, .168, .116),
        (1.255, 0, -.009, .202, .139), (1.389, 0, -.013, .253, .149),
        (1.466, 0, -.018, .245, .121), (1.527, 0, .002, .137, .095),
        (1.584, 0, .027, .086, .078)], "Graphite", sides=20, shape=.8))
    skin("Spine", loft_z("BandedCollar", [
        (1.52, 0, .021, .143, .11), (1.566, 0, .025, .107, .094),
        (1.606, 0, .026, .09, .074)], "Steel", sides=16))
    skin("Hips", faced_plate("BeltBuckle", [
        (-.083, .132, 1.035), (.083, .132, 1.035), (.112, .111, .981),
        (.068, .133, .936), (-.068, .133, .936), (-.112, .111, .981),
    ], (0, -.03, 0), "Titanium", bevel=.009))
    for index in range(4):
        height = .984 - index * .087
        width = (.15, .158, .128, .069)[index]
        center = -.129 - .021 * index
        skin("Hips", loft_z("AbdomenScute", [
            (height - .107, 0, center, width * .53, .053),
            (height - .057, 0, center - .019, width, .085),
            (height + .014, 0, center, width * .91, .057),
        ], "Copper" if index < 3 else "ChitinEdge", sides=16, shape=.87))
    skin("Spine", faced_plate("SternumGuard", [
        (0, .167, 1.436), (.058, .157, 1.39), (.048, .17, 1.285),
        (0, .177, 1.233), (-.048, .17, 1.285), (-.058, .157, 1.39),
    ], (0, -.052, 0), "Graphite", bevel=.009))
    skin("Spine", faced_plate("ChestMarker", [
        (-.021, .184, 1.352), (.021, .184, 1.352), (.016, .186, 1.304),
        (0, .192, 1.281), (-.016, .186, 1.304),
    ], (0, -.011, 0), "Optics", bevel=.002))

    skin("Head", loft_z("HelmetShell", [
        (1.596, 0, .033, .076, .098), (1.625, 0, .024, .102, .125),
        (1.679, 0, .023, .136, .133), (1.752, 0, .015, .146, .134),
        (1.821, 0, .013, .139, .123), (1.881, 0, .01, .098, .097),
        (1.91, 0, .002, .049, .057),
    ], "Copper", sides=20, shape=.82))
    skin("Head", faced_plate("JawBreather", [
        (-.061, .135, 1.687), (.061, .135, 1.687), (.08, .111, 1.639),
        (.04, .127, 1.615), (-.04, .127, 1.615), (-.08, .111, 1.639),
    ], (0, -.035, 0), "Graphite", bevel=.005))
    skin("Head", faced_plate("HelmetKeel", [
        (0, .136, 1.898), (.023, .153, 1.833), (.028, .162, 1.761),
        (0, .164, 1.702), (-.028, .162, 1.761), (-.023, .153, 1.833),
    ], (0, -.035, 0), "Graphite", bevel=.004))

    base_surfaces = {
        name: build_surface(skin_meshes[name]) for name in ("HelmetShell", "ArmoredUndersuit")
    }
    for suffix, side in (("L", -1), ("R", 1)):
        surfaces = base_surfaces.copy()
        front_plates = {
            "OpticsHousing": ("HelmetShell", .026), "RakedCompoundLens": ("OpticsHousing", .006),
            "CheekGuard": ("HelmetShell", .014), "PectoralPlate": ("ArmoredUndersuit", .023),
            "ChestShoulderRib": ("PectoralPlate", .006), "FloatingRib": ("ArmoredUndersuit", .011),
            "ShoulderStripe": ("MantleArmor", .005), "Gauntlet": ("ElbowSleeve", .013),
            "GauntletLight": ("Gauntlet", .006), "ThighPlate": ("ThighSuit", .014),
            "KneeGuard": ("ShinSuit", .016), "TibialGuard": ("ShinSuit", .012),
        }

        def plate(bone_name, name, face, thickness, mat, bevel=.004):
            points = [(side * x, y, z) for x, y, z in face]
            if name in front_plates:
                target, clearance = front_plates[name]
                fitted = fit_front_plate(name, points, surfaces[target], clearance, abs(thickness[1]), mat)
                skin(bone_name, fitted)
                surfaces[name] = build_surface(fitted)
            else:
                skin(bone_name, faced_plate(name, points, thickness, mat, bevel=bevel))

        def segment(bone_name, name, sections, mat, sides=14, shape=.82):
            obj = loft_z(name, [(z, side * x, y, rx, ry) for z, x, y, rx, ry in sections],
                         mat, sides=sides, shape=shape)
            skin(bone_name, obj)
            surfaces[name] = build_surface(obj)

        plate("Head", "OpticsHousing", [
            (.022, .16, 1.771), (.05, .14, 1.821), (.098, .103, 1.832),
            (.134, .083, 1.806), (.149, .058, 1.759), (.134, .076, 1.714),
            (.092, .134, 1.688), (.05, .16, 1.705), (.028, .167, 1.738),
        ], (0, -.03, 0), "Graphite")
        plate("Head", "RakedCompoundLens", [
            (.034, .168, 1.771), (.058, .158, 1.809), (.097, .125, 1.820),
            (.129, .104, 1.794), (.139, .092, 1.755), (.124, .112, 1.723),
            (.091, .151, 1.703), (.056, .17, 1.716), (.038, .176, 1.741),
        ], (0, -.018, 0), "Visor", .003)
        plate("Head", "CheekGuard", [
            (.057, .14, 1.695), (.126, .087, 1.717), (.138, .054, 1.694),
            (.105, .09, 1.652), (.068, .127, 1.633),
        ], (0, -.028, 0), "ChitinEdge")
        base = (.075 * side, .034, 1.873)
        joint = (.121 * side, .005, 2.005)
        elbow = (.173 * side, .031, 2.093)
        tip = (.212 * side, .109, 2.112)
        skin("Head", tube("AntennaSocket", base, joint, .018, "Graphite", sides=10, top_radius=.011))
        skin("Head", tube("AntennaBlade", joint, elbow, .012, "Copper", sides=8, top_radius=.009))
        skin("Head", tube("AntennaTip", elbow, tip, .009, "Titanium", sides=8, top_radius=.005))

        plate("Spine", "PectoralPlate", [
            (.012, .164, 1.402), (.062, .168, 1.455), (.156, .129, 1.477),
            (.216, .092, 1.444), (.213, .115, 1.382),
            (.141, .158, 1.35), (.061, .175, 1.306), (.012, .181, 1.34),
        ], (0, -.055, 0), "Copper", .008)
        plate("Spine", "ChestShoulderRib", [
            (.083, .160, 1.449), (.155, .135, 1.465), (.208, .100, 1.44),
            (.196, .118, 1.419), (.142, .149, 1.443),
        ], (0, -.02, 0), "ChitinEdge", .003)
        for index in range(3):
            z = 1.28 - .058 * index
            plate("Spine", "FloatingRib", [
                (.053, .141, z), (.168, .124, z + .027), (.193, .096, z + .014),
                (.159, .114, z - .023), (.078, .134, z - .035)
            ], (0, -.035, 0), "Copper" if index == 0 else "ArmorDeep")
        for index in range(3):
            z = 1.46 - index * .109
            width = (0.201, 0.181, 0.143)[index]
            plate("Spine", "OverlappingCarapace", [
                (.014, -.163 - index * .014, z), (.102, -.172, z + .027),
                (width, -.105, z - .026), (width * .93, -.122, z - .092),
                (.092, -.202, z - .109), (.015, -.187 - index * .013, z - .072),
            ], (0, .072, 0), "Copper" if index < 2 else "ChitinEdge", .013)

        arm = f"UpperArm.{suffix}"
        fore = f"Forearm.{suffix}"
        hand = f"Hand.{suffix}"
        thigh = f"Thigh.{suffix}"
        shin = f"Shin.{suffix}"
        foot = f"Foot.{suffix}"
        segment(arm, "UpperSleeve", [
            (1.16, .345, -.032, .052, .054), (1.24, .325, -.018, .064, .069),
            (1.36, .283, .005, .082, .084), (1.462, .246, .014, .087, .089),
        ], "Graphite")
        segment(arm, "MantleArmor", [
            (1.283, .33, .006, .047, .063), (1.354, .318, .01, .079, .093),
            (1.463, .279, .018, .099, .103), (1.498, .26, .019, .08, .089),
        ], "Copper")
        for j in range(2):
            z = 1.379 - j * .049
            plate(arm, "ShoulderStripe", [
                (.31, .103, z + .026), (.363, .084, z + .04), (.38, .065, z + .021),
                (.354, .091, z + .002), (.319, .103, z),
            ], (0, -.023, 0), "Titanium", .002)
        segment(fore, "ElbowSleeve", [
            (.956, .404, .064, .043, .046), (1.032, .393, .044, .056, .061),
            (1.108, .373, .01, .066, .064), (1.183, .353, -.026, .06, .063),
            (1.241, .337, -.033, .046, .049),
        ], "Graphite")
        plate(fore, "Gauntlet", [
            (.366, .107, .972), (.435, .101, .984), (.441, .083, 1.058),
            (.414, .071, 1.153), (.341, .06, 1.156), (.325, .049, 1.10),
        ], (0, -.05, 0), "Titanium", .009)
        plate(fore, "GauntletLight", [
            (.371, .108, 1.04), (.389, .111, 1.042), (.394, .093, 1.10), (.374, .09, 1.104),
        ], (0, -.012, 0), "Visor", .002)
        segment(hand, "Palm", [
            (.867, .42, .082, .042, .036), (.924, .412, .079, .053, .039),
            (.981, .407, .065, .04, .036),
        ], "Graphite", sides=12)
        for digit in range(4):
            x = .378 + digit * .024
            z = .894 + .021 * (digit == 3)
            skin(hand, tube("GloveFinger", (side * x, .086, z), (side * (x + .005), .113, z - .049),
                            .013, "Graphite", sides=8, top_radius=.011))
            skin(hand, tube("GloveKnuckle", (side * x, .058, z + .004), (side * x, .072, z - .02),
                            .0135, "Titanium", sides=8, top_radius=.011))
        skin(hand, tube("GloveThumb", (.378 * side, .095, .948), (.362 * side, .127, .904),
                        .02, "Graphite", sides=10, top_radius=.014))
        segment(thigh, "ThighSuit", [
            (.511, .146, .022, .057, .06), (.617, .145, .013, .074, .084),
            (.75, .135, -.009, .094, .105), (.886, .13, -.012, .11, .117),
            (.975, .121, -.008, .092, .097),
        ], "Graphite")
        plate(thigh, "ThighPlate", [
            (.053, .084, .845), (.13, .103, .912), (.214, .068, .862),
            (.224, .063, .686), (.159, .104, .636), (.082, .082, .692),
        ], (0, -.049, 0), "Copper", .008)
        segment(shin, "ShinSuit", [
            (.152, .177, -.033, .054, .067), (.254, .168, -.031, .068, .066),
            (.366, .157, -.021, .084, .087), (.485, .147, .013, .064, .079),
            (.579, .145, .019, .059, .065),
        ], "Graphite")
        plate(shin, "KneeGuard", [
            (.083, .078, .557), (.147, .103, .609), (.211, .072, .567),
            (.197, .095, .509), (.149, .121, .48), (.098, .097, .513),
        ], (0, -.037, 0), "Titanium", .009)
        plate(shin, "TibialGuard", [
            (.099, .048, .445), (.157, .069, .469), (.223, .043, .408),
            (.231, .028, .313), (.203, .032, .21), (.15, .04, .217), (.105, .038, .345),
        ], (0, -.058, 0), "Copper", .008)
        segment(foot, "BootSole", [
            (.003, .176, .038, .083, .161), (.041, .176, .042, .086, .162),
            (.063, .176, .042, .083, .156),
        ], "Graphite", shape=.43)
        segment(foot, "BootShell", [
            (.051, .176, .048, .082, .153), (.104, .176, .046, .078, .146),
            (.158, .177, -.014, .077, .097), (.209, .176, -.032, .063, .079),
        ], "Steel", shape=.6)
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
        (1.573, 1.04, .819), (1.73, 1.007, .776), (1.812, .982, .741),
        (2.055, .928, .688), (2.17, .821, .594), (2.20, .725, .52),
    ]
    vertices = []
    for y, width, height in stations:
        arch = .31
        for wheel_y in (-1.42, 1.388):
            distance = abs(y - wheel_y)
            if distance < .454:
                arch = max(arch, min(height - .021, .414 + math.sqrt(.454 ** 2 - distance ** 2)))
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
        (-1.46, 0, .931, .704, .029), (-1.07, 0, 1.039, .727, .117),
        (-.68, 0, 1.174, .682, .198), (-.23, 0, 1.235, .655, .206),
        (.22, 0, 1.214, .661, .15), (.6, 0, 1.074, .692, .136),
        (.951, 0, .928, .745, .063),
    ], "Glass", root, sides=12, shape=.48)
    loft_y("RoofSkin", [
        (-1.16, 0, 1.098, .51, .023), (-.65, 0, 1.344, .568, .036),
        (-.21, 0, 1.426, .59, .026), (.18, 0, 1.379, .588, .028),
        (.285, 0, 1.343, .567, .024),
    ], "BlackSteel", root, sides=10, shape=.48)
    loft_y("GraphiteBumper", [
        (1.94, 0, .402, .884, .169), (2.065, 0, .423, .948, .181),
        (2.241, 0, .418, .845, .155), (2.315, 0, .415, .677, .132),
    ], "BlackSteel", root, sides=12, shape=.56)
    faced_plate("HexIntake", [
        (-.69, 2.211, .537), (-.55, 2.318, .586), (.55, 2.318, .586),
        (.69, 2.211, .537), (.47, 2.325, .331), (-.47, 2.325, .331),
    ], (0, -.049, 0), "Rubber", root, .021)
    for row in range(3):
        box("GrilleVane", (0, 2.335, .375 + row * .056),
            (1.025 + .068 * row, .027, .022), "Graphite", root, .006)
    for side in (-1, 1):
        shell = [(side * x, y, z) for x,y,z in [
            (.37, 2.318, .611), (.829, 2.153, .718), (.958, 2.017, .673),
            (.845, 2.167, .552), (.445, 2.282, .529),
        ]]
        faced_plate("LampPod", shell, (0, -.075, 0), "Graphite", root, .018)
        lens = [(side * x, y, z) for x,y,z in [
            (.427, 2.317, .589), (.806, 2.204, .667), (.887, 2.151, .651),
            (.838, 2.184, .616), (.747, 2.231, .627), (.462, 2.320, .546),
        ]]
        faced_plate("SteppedHeadlight", lens, (0, -.03, 0), "Lamp", root, .006)
    box("SkidPlate", (0, 2.147, .264), (1.39, .38, .103), "Anodized", root, .042)
    for side in (-1, 1):
        box("TowEye", (.324 * side, 2.316, .301), (.115, .079, .052), "ArmorAmber", root, .013)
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
                vertical = .414
                coords = []
                for theta, radius, x in ((theta0, .445, 1.119), (theta1, .445, 1.119),
                                          (theta1, .527, 1.063), (theta0, .527, 1.063)):
                    coords.append((side * x, wheel_y + math.cos(theta) * radius,
                                   vertical + math.sin(theta) * radius))
                faced_plate("WheelArch", coords, (-side * .058, 0, 0), "BlackSteel", root, .009, 1)

            wheel = pivot(f"Wheel_{axle}{key}", (.916 * side, wheel_y, .414), root)
            tube("Tire", (-.199, 0, 0), (.199, 0, 0), .408, "Rubber", wheel, 20)
            for segment in range(12):
                angle = segment * math.tau / 12.0
                tread = box("TreadShoulder", (.122 * side, .397 * math.cos(angle), .397 * math.sin(angle)),
                            (.167, .025, .080), "TireEdge", wheel)
                tread.rotation_euler.x = angle
            tube("AlloyRim", (.162 * side, 0, 0), (.185 * side, 0, 0), .256, "RallyWheel", wheel, 16)
            tube("BrakeDisc", (.184 * side, 0, 0), (.195 * side, 0, 0), .181, "Titanium", wheel, 12)
            for spoke in range(5):
                angle = math.tau * spoke / 5
                start = (.201 * side, .054 * math.cos(angle), .054 * math.sin(angle))
                end_angle = angle + .25
                end = (.201 * side, .23 * math.cos(end_angle), .23 * math.sin(end_angle))
                tube("ForgedSpoke", start, end, .024, "RallyWheel", wheel, 4, .014)
            tube("WheelCap", (.198 * side, 0, 0), (.213 * side, 0, 0), .062, "BlackSteel", wheel, 10)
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
    for side in (-1, 1):
        box("WingStanchion", (.53 * side, -1.75, .994), (.122, .34, .28), "Graphite", root, .036)
        box("WingEndPlate", (.757 * side, -1.87, 1.18), (.057, .51, .188), "CarPaint", root, .033)
    box("RearAerofoil", (0, -1.86, 1.198), (1.53, .37, .086), "BlackSteel", root, .045)
    batch_children(root, "CarTrim", ("Unibody-convcol",))


def build_tank():
    root = pivot("Tank", (0, 0, 0))
    loft_y("WeldedHull", [
        (-2.81, 0, .979, 1.44, .32), (-2.55, 0, 1.022, 1.56, .424),
        (-1.75, 0, 1.077, 1.61, .435), (1.54, 0, 1.071, 1.57, .443),
        (2.19, 0, .97, 1.535, .325), (2.73, 0, .773, 1.424, .255),
        (2.96, 0, .659, 1.268, .132),
    ], "MilitaryGreen", root, sides=12, shape=.37, smooth=False)
    faced_plate("GlacisArmor", [
        (-1.36, 1.57, 1.46), (1.36, 1.57, 1.46), (1.44, 2.1, 1.21),
        (1.264, 2.799, .972), (-1.264, 2.799, .972), (-1.44, 2.1, 1.21),
    ], (0, 0, -.13), "MilitaryGreen", root, .035)
    for side in (-1, 1):
        x = 1.513 * side
        track = []
        track.append(box("TrackBelt", (x, 0, .555), (.66, 5.51, 1.04), "Rubber", root, .34))
        for slot in range(7):
            y = -2.15 + .715 * slot
            track.append(tube("Roadwheel", (x, y, .476), (x + .346 * side, y, .476),
                              .329, "Graphite", root, 18))
            track.append(tube("Rim", (x + .342 * side, y, .476), (x + .365 * side, y, .476),
                              .229, "Anodized", root, 16))
            track.append(tube("Hub", (x + .364 * side, y, .476), (x + .391 * side, y, .476),
                              .108, "MilitaryGreen", root, 12))
        for pad in range(20):
            y = -2.38 + .25 * pad
            track.append(box("TrackCleat", (x, y, .087), (.678, .091, .116), "Anodized", root, .011))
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
    turret = pivot("TankTurret", (0, -.34, 1.451), root)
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
        box("IdentificationTile", (side * 1.274, -.48, .425), (.028, .35, .11), "ChitinEdge", turret, .015)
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
    for index in range(4):
        angle = math.pi * index / 2
        blade_root = pivot("BladeArm", (0, 0, 0), rotor)
        blade_root.rotation_euler.z = angle
        faced_plate("TaperedRotor", [
            (.195, -.081, .03), (.913, -.174, .052), (3.798, -.212, .038),
            (4.788, -.067, .012), (4.669, .068, .03), (1.142, .129, .066),
        ], (0, 0, -.031), "BlackSteel", blade_root, .007)
        faced_plate("RotorFlash", [(4.039, -.174, .042), (4.366, -.127, .032),
                                   (4.331, .082, .041), (4.03, .093, .046)],
                    (0, 0, -.006), "Ceramic", blade_root, .001)
        batch_children(blade_root, "BladeMesh")
    tail = pivot("TailRotor", (.117, -5.484, 1.999), root)
    tube("TailHub", (0, 0, 0), (.235, 0, 0), .13, "BlackSteel", tail, 16)
    for index in range(4):
        angle = math.tau * index / 4
        blade = box("TailBlade", (.21, math.cos(angle) * .379, math.sin(angle) * .379),
                    (.031, .61, .122), "AircraftGray", tail, .011)
        blade.rotation_euler.x = angle + .09
    batch_children(tail, "TailRotorMesh")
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
    batch_children(root, "BayArchitecture", ("Deck-col",))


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
