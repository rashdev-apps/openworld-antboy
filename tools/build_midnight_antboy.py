"""Build Antboy's tailored Midnight suit using shared skinned geometry and solid-color materials."""

from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))

import bmesh
import bpy
from mathutils import Matrix, Vector

from build_character_assets import MODELS, build_armature, ground_animation
from build_models import PALETTE, faced_plate, join_meshes, loft_z, material, panel, tube
import rig_animate_antboy as actions
from suit_geometry import glove_mesh, narrower_legs

PALETTE.update({
    "MidnightWool": ("20344B", .04, .87),
    "SatinNavy": ("102337", .12, .58),
    "ShirtIvory": ("E7DCC4", .0, .83),
    "AntChitin": ("934239", .07, .44),
    "AntDark": ("4C211F", .04, .55),
    "AntEye": ("222021", .16, .22),
    "AntEyeRim": ("4C2C29", .14, .37),
})

bpy.ops.wm.read_factory_settings(use_empty=True)
placement = Matrix.Diagonal((-2.13, -2.13, 2.13, 1))
placement.translation = (0, 0, .49 * 2.13)
rig = build_armature(lambda point: placement @ Vector(point), False)
pieces = []


def weight(obj, bone, transition=None):
    bpy.context.view_layer.update()
    transform = obj.matrix_world.copy()
    obj.data.transform(placement @ transform)
    obj.matrix_world = Matrix.Identity(4)
    main = obj.vertex_groups.new(name=bone)
    if transition is None:
        main.add(list(range(len(obj.data.vertices))), 1.0, "REPLACE")
    else:
        other, bottom, top = transition
        upper = obj.vertex_groups.new(name=other)
        for vertex in obj.data.vertices:
            z = vertex.co.z / 2.13 - .49
            t = min(1.0, max(0.0, (z-bottom)/(top-bottom)))
            t = t*t*(3-2*t)
            if t < 1.0:
                main.add([vertex.index], 1-t, "REPLACE")
            if t > 0.0:
                upper.add([vertex.index], t, "REPLACE")
    pieces.append(obj)


def oval(name, center, radii, paint, bone, yaw=0.0):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=14, ring_count=8, location=center)
    obj = bpy.context.object
    obj.name = name
    obj.scale = radii
    obj.rotation_euler.z = yaw
    obj.data.materials.append(material(paint))
    for polygon in obj.data.polygons:
        polygon.use_smooth = True
    weight(obj, bone)


def welt(name, points, paint, bone, bevel=.002):
    weight(faced_plate(name, points, (0, .008, 0), paint, bevel=bevel), bone)


weight(loft_z("Tailored jacket", [
    (-.102, 0, -.005, .109, .052), (-.049, 0, -.003, .102, .059),
    (.035, 0, -.010, .084, .057), (.132, 0, -.004, .101, .061),
    (.204, 0, .005, .119, .049), (.230, 0, .006, .097, .042),
    (.251, 0, .007, .040, .034),
], "MidnightWool", sides=18, shape=.85), "Hips", ("Spine", -.045, .060))
weight(loft_z("Shirt collar", [
    (.218, 0, .003, .049, .045), (.269, 0, -.002, .044, .037)
], "ShirtIvory"), "Spine")
welt("Shirt front", [(-.05,-.047,.231), (.05,-.047,.231),(.03,-.069,.138),(0,-.069,.067),
                          (-.03,-.069,.138)], "ShirtIvory", "Spine")
welt("Copper tie", [(-.012,-.059,.219),(.012,-.059,.219),(.013,-.072,.135),
                      (.002,-.075,.082),(-.015,-.073,.108)], "Copper", "Spine")
for sign, side in ((1,"L"),(-1,"R")):
    welt("Satin lapel", [(sign*x,y,z) for x,y,z in (
        (.031,-.053,.236), (.097,-.039,.202), (.072,-.066,.152),
        (.063,-.070,.169), (.019,-.073,.073), (.037,-.066,.169))],
        "SatinNavy", "Spine")
    for z in (.085,.050,.016):
        oval("Copper button", (sign*.041,-.064,z),(.0065,.005,.0065),"Copper","Spine")
    welt("Jacket pocket", [(sign*x,y,z) for x,y,z in (
        (.051,-.057,.044),(.091,-.042,.048),(.091,-.043,.034),(.052,-.058,.029))],
        "SatinNavy", "Spine")
    weight(loft_z("Tailored sleeve", [
        (-.030, sign*.151, -.009, .020, .023), (.014, sign*.143, .001, .022, .026),
        (.084, sign*.130, .028, .026, .029), (.110, sign*.129, .030, .027, .030),
        (.176, sign*.113, .024, .033, .036), (.223, sign*.100, .023, .033, .034),
    ], "MidnightWool", sides=12), "Forearm."+side, ("UpperArm."+side, .068,.109))
    knee = narrower_legs((.076,.006,-.242))[0]
    ankle = narrower_legs((.102,.033,-.424))[0]
    weight(loft_z("Tapered trousers", [
        (-.420,sign*ankle,.030,.031,.034),(-.357,sign*.068,.020,.035,.037),
        (-.260,sign*knee,.006,.039,.042),(-.221,sign*knee,.003,.039,.044),
        (-.143,sign*.062,-.007,.047,.049),(-.063,sign*.061,-.008,.052,.048),
    ], "MidnightWool", sides=12), "Shin."+side, ("Thigh."+side,-.277,-.213))
    weight(loft_z("Boot", [
        (-.490,sign*ankle,-.018,.043,.095),(-.475,sign*ankle,-.023,.044,.100),
        (-.452,sign*ankle,-.021,.043,.097),(-.426,sign*ankle,-.010,.039,.083),
        (-.392,sign*ankle,.026,.034,.039),(-.369,sign*ankle,.029,.033,.035),
    ], "SatinNavy", sides=14, shape=.86), "Foot."+side)

# The crown, cheeks and tapered lower face form one continuous shell.
weight(loft_z("Chitin head shell", [
    (.267, 0, -.014, .033, .037), (.277, 0, -.014, .050, .053),
    (.297, 0, -.007, .074, .064), (.323, 0, .003, .089, .071),
    (.354, 0, .009, .096, .075), (.380, 0, .012, .089, .068),
    (.403, 0, .015, .067, .050), (.419, 0, .019, .032, .027),
    (.423, 0, .020, .009, .010),
], "AntChitin", sides=24, shape=.92), "Head")
welt("Clypeus", [
    (-.028, -.074, .330), (0, -.086, .351), (.028, -.074, .330),
    (.033, -.075, .302), (.020, -.086, .285), (0, -.090, .280),
    (-.020, -.086, .285), (-.033, -.075, .302),
], "AntDark", "Head", .003)

# Curved lens nests into the side of the shell, with no raised pupil or light source.
eye_outline = (
    (.034,-.069,.354),(.040,-.068,.371),(.056,-.060,.379),(.082,-.035,.373),
    (.092,-.024,.359),(.093,-.026,.341),(.080,-.046,.321),(.059,-.065,.318),
    (.045,-.073,.328),(.036,-.074,.341),
)
for sign in (-1, 1):
    rim = [(sign*x,y+.003,z) for x,y,z in eye_outline]
    center = Vector((sign*.066,-.054,.351))
    lens = [tuple(center + (Vector(point) - center) * .87 + Vector((0,-.002,0))) for point in rim]
    vertices = [*rim, *lens, (sign*.066,-.072,.354)]
    count = len(rim)
    faces = []
    for index in range(count):
        after = (index+1) % count
        faces += [(index,after,after+count,index+count),(index+count,after+count,count*2)]
    eye = panel("Inset compound lens", vertices, faces, "AntEyeRim", None)
    if sign > 0:
        geometry = bmesh.new()
        geometry.from_mesh(eye.data)
        bmesh.ops.reverse_faces(geometry, faces=list(geometry.faces))
        geometry.to_mesh(eye.data)
        geometry.free()
    eye.data.materials.append(material("AntEye"))
    for face in eye.data.polygons:
        face.material_index = 1 if len(face.vertices) == 3 else 0
        face.use_smooth = True
    weight(eye, "Head")
    welt("Mandible", [(sign*x,y,z) for x,y,z in (
        (.045,-.064,.305),(.057,-.038,.295),(.043,-.058,.270),
        (.020,-.084,.261),(.007,-.092,.269),(.026,-.093,.281),(.033,-.080,.300),
    )], "AntDark", "Head", .004)
    roots = [(.039,-.023,.392),(.049,-.032,.427),(.069,-.039,.462),
             (.083,-.065,.475),(.105,-.103,.465),(.115,-.126,.447)]
    antenna = [Vector((sign*x,y,z)) for x,y,z in roots]
    radii = [.010,.009,.0075,.0065,.005,.0027]
    for index, (start,end) in enumerate(zip(antenna,antenna[1:])):
        tint = "AntChitin" if index < 3 else "AntDark"
        weight(tube("Tapered antenna",start,end,radii[index],tint,sides=10,top_radius=radii[index+1]),"Head")
    oval("Antenna base", tuple(antenna[0]), (.014,.013,.010), "AntDark", "Head")

mesh = join_meshes(pieces, "MidnightSuit")
mesh.parent = rig
armature = mesh.modifiers.new("Suit skin", "ARMATURE")
armature.object = rig
gloves = glove_mesh(rig, lambda point: placement @ Vector(point))
for slot, name in enumerate(("SatinNavy","ShirtIvory","MidnightWool")):
    gloves.data.materials[slot] = material(name)
mesh = join_meshes([mesh, gloves], "MidnightAntboy")
actions.animate_character(rig, ground_animation(mesh, rig, actions))
bpy.ops.export_scene.gltf(
    filepath=str(MODELS / "antboy_midnight.glb"), export_format="GLB",
    export_animation_mode="NLA_TRACKS", export_merge_animation="NLA_TRACK",
    export_optimize_animation_size=True, export_anim_slide_to_zero=True,
)
