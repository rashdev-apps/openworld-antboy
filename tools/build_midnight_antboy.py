"""Build Antboy's tailored Midnight suit using shared skinned geometry and solid-color materials."""

from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))

import bpy
from mathutils import Matrix, Vector

from build_character_assets import MODELS, build_armature, ground_animation
from build_models import PALETTE, faced_plate, join_meshes, loft_z, material, tube
import rig_animate_antboy as actions
from suit_geometry import glove_mesh, narrower_legs

PALETTE.update({
    "MidnightWool": ("20344B", .04, .87),
    "SatinNavy": ("102337", .12, .58),
    "ShirtIvory": ("E7DCC4", .0, .83),
    "AntChitin": ("A33C30", .08, .48),
    "AntDark": ("53221E", .07, .66),
    "AntEye": ("F4B34E", .28, .24),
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

oval("Chitin cranium",(0,.008,.338),(.101,.073,.079),"AntChitin","Head")
oval("Facial plate",(0,-.040,.312),(.067,.067,.052),"AntDark","Head")
oval("Pronounced brow",(0,-.046,.355),(.078,.035,.025),"AntChitin","Head")
for sign in (-1,1):
    oval("Eye socket",(sign*.063,-.049,.345),(.045,.038,.049),"SatinNavy","Head",sign*.34)
    oval("Amber compound eye",(sign*.066,-.071,.346),(.035,.025,.037),"AntEye","Head",sign*.38)
    welt("Mandible", [(sign*.041,-.088,.320),(sign*.073,-.075,.299),
                      (sign*.044,-.109,.272),(sign*.010,-.117,.276),
                      (sign*.036,-.115,.292)],"AntChitin","Head",.003)
    joint = (sign*.082,-.008,.466)
    nodes = [(sign*.038,.002,.399), joint, (sign*.126,-.066,.445)]
    for (start,end), radius, tip in zip(zip(nodes,nodes[1:]), (.013,.011), (.010,.004)):
        weight(tube("Elbowed antenna",start,end,radius,"AntChitin",sides=9,top_radius=tip),"Head")
    oval("Antenna hinge",joint,(.011,.011,.011),"Copper","Head")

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
