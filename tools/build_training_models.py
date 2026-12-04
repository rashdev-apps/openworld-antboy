"""Author the original Phase 2 training meshes and export them as GLB files."""

import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from build_models import (
    PALETTE, batch_children, box, export_model,
    loft_y, loft_z, panel, pivot, tube,
)

PALETTE.update({
    "Asphalt": ("3B444A", 0.03, 0.86),
    "Sandstone": ("7B8076", 0.08, 0.71),
    "CobaltPanel": ("385665", 0.24, 0.61),
    "CreamMarking": ("D1C7A6", 0.02, 0.75),
    "RockShadow": ("475D68", 0.0, 1.0),
    "RockFar": ("627680", 0.0, 1.0),
    "AntShell": ("754331", 0.21, 0.43),
})


def godot_box(name, x, y, z, width, height, depth, material, root, bevel=0.0):
    return box(name, (x, -z, y), (width, depth, height), material, root, bevel)


def build_course():
    root = pivot("TrainingCourse", (0, 0, 0))
    place = lambda name, x, y, z, width, height, depth, material, bevel=0.0: godot_box(
        name, x, y, z, width, height, depth, material, root, bevel
    )
    place("YardSlab", 0, -.33, 0, 40, .66, 44, "Asphalt", .16)
    place("WestRetainingWall", -19.8, 1.0, 0, .48, 2.0, 44, "Sandstone", .07)
    place("EastRetainingWall", 19.8, 1.0, 0, .48, 2.0, 44, "Sandstone", .07)
    place("NorthRetainingWall", 0, 1.0, -21.75, 40, 2.0, .5, "Sandstone", .07)
    place("SouthRetainingWall", 0, .55, 21.75, 40, 1.1, .5, "Sandstone", .07)
    place("ClimbTower", -7, 5.75, -10, 8, 11.5, 6, "CobaltPanel", .035)
    for level in range(1, 8):
        height = float(level) * 1.42
        place("TowerSeam", -7, height, -6.997, 7.97, .031, .017, "BlackSteel")
        place("TowerSeam", -2.997, height, -10, .017, .031, 5.97, "BlackSteel")
    for side in (-1, 1):
        place("TowerCornerStrip", -7 + side * 3.7, 5.75, -6.967, .13, 11.36, .055, "ArmorAmber", .014)
        place("TowerCornerStrip", -2.957, 5.75, -10 + side * 2.67, .081, 11.36, .13, "ArmorAmber", .014)
    place("TowerRoofMark", -7, 11.508, -10, 4.8, .016, .16, "CreamMarking")
    for x in (-10.33, -3.67):
        place("TowerRib", x, 5.15, -6.951, .165, 9.55, .075, "BlackSteel", .017)
    for level in (1.32, 5.59, 9.84):
        place("TowerServicePlate", -7, level, -6.967, 3.77, .32, .074, "BlackSteel", .023)
    for x in (-10.55, -3.45):
        place("TowerFootprint", x, .006, -5.52, .053, .014, 2.48, "CreamMarking")
    place("CanopyBackWall", 6.5, 1.9, -12.75, 6.0, 3.8, .5, "Sandstone", .018)
    place("CanopyRoof", 6.5, 3.93, -10.15, 6.0, .42, 5.7, "CobaltPanel", .026)
    place("RoofLip", 6.5, 3.88, -7.279, 5.91, .145, .06, "ArmorAmber", .012)
    for x in (4.0, 6.5, 9.0):
        place("CeilingLamp", x, 3.704, -9.67, 1.05, .018, .115, "Lamp", .008)
    place("PassageRoof", 8.0, 1.21, 3.5, 4.2, .52, 6.0, "CobaltPanel", .023)
    place("PassageLeft", 6.14, .49, 3.5, .48, .98, 6.0, "Sandstone", .023)
    place("PassageRight", 9.86, .49, 3.5, .48, .98, 6.0, "Sandstone", .023)
    for index in range(8):
        x = 6.226 + index * .505
        stripe = place("PassageStripe", x, 1.218, 6.515, .215, .34, .023, "ArmorAmber", .006)
        stripe.rotation_euler.y = -.39
    place("StepSample", -5.0, .097, 3.5, 2.75, .194, 1.35, "Sandstone", .01)
    place("StepEdge", -5.0, .199, 3.86, 2.64, .011, .058, "CreamMarking")
    for side in (-1, 1):
        for index in range(9):
            z = 16.0 - index * 3.1
            place("LaneMarker", side * 2.1, .006, z, .042, .01, 1.28, "CreamMarking")
    for x in (-11.8, 11.8):
        for i in range(3):
            z = 2.0 - i * 5.25
            place("AirfieldLight", x, .12, z, .23, .24, .23, "BlackSteel", .023)
            place("Lens", x, .258, z, .19, .06, .19, "WarmLight", .01)
    batch_children(root, "CourseMesh")
    ridges = [
        ("FarRidge", -88.0, "RockFar",
         [(-110, 10), (-83, 19), (-67, 24), (-44, 14), (-25, 27), (0, 18), (23, 25), (52, 14), (79, 24), (109, 12)]),
        ("NearRidge", -48.0, "RockShadow",
         [(-69, 9), (-50, 15), (-33, 13), (-23, 7), (-10, 9), (-2, 6), (16, 11), (34, 14), (52, 8), (68, 11)]),
    ]
    for name, z, mat, peaks in ridges:
        vertices = []
        faces = []
        for index, (x, height) in enumerate(peaks):
            vertices.extend(((x, -z, -5.0), (x, -z + (index % 3) * 1.3, height)))
            if index > 0:
                base = (index - 1) * 2
                faces.append((base, base + 2, base + 3, base + 1))
        panel(name, vertices, faces, mat, root)


def build_target():
    root = pivot("TargetDrone", (0, 0, 0))
    tube("Stand", (0, 0, .005), (0, 0, .15), .43, "BlackSteel", root, 16, .35)
    tube("Support", (0, 0, .14), (0, 0, 1.63), .097, "Anodized", root, 12)
    loft_z("SensorHousing", [
        (.64, 0, 0, .168, .15), (.782, 0, 0, .349, .189),
        (1.38, 0, 0, .318, .171), (1.601, 0, 0, .202, .121),
    ], "CobaltPanel", root, sides=12, shape=.63, smooth=False)
    tube("TargetRing", (0, -.171, 1.085), (0, -.223, 1.085), .241, "ArmorAmber", root, 22)
    tube("SensorLens", (0, -.211, 1.085), (0, -.243, 1.085), .184, "BlackSteel", root, 20)
    tube("TargetCenter", (0, -.24, 1.085), (0, -.265, 1.085), .096, "Lamp", root, 16)
    for side in (-1, 1):
        box("Bumper", (.323 * side, 0, 1.072), (.11, .255, .54), "Titanium", root, .038)
    for side in (-1, 1):
        box("IndicatorSlot", (.25 * side, -.174, 1.402), (.084, .062, .061), "Optics", root, .011)
    batch_children(root, "TargetMesh")


def build_crate():
    root = pivot("CargoCrate", (0, 0, 0))
    box("SteelBody", (0, 0, 0), (.81, .81, .81), "CobaltPanel", root, .046)
    for side in (-1, 1):
        box("EdgeFrame", (0, 0, .357 * side), (.9, .9, .115), "BlackSteel", root, .029)
        for x in (-.353, .353):
            box("CornerGuard", (x, .412 * side, 0), (.115, .09, .742), "ArmorAmber", root, .026)
        box("CarryHandle", (0, .418 * side, .095), (.28, .064, .093), "Titanium", root, .023)
    for side in (-1, 1):
        for row in range(3):
            box("StackingRib", (0, .412 * side, -.234 + row * .096),
                (.53, .052, .028), "BlackSteel", root, .008)
    batch_children(root, "CargoMesh")


def build_barrel():
    root = pivot("TrainingBarrel", (0, 0, 0))
    loft_z("DrumShell", [
        (-.48, 0, 0, .345, .345), (-.45, 0, 0, .396, .396),
        (-.31, 0, 0, .399, .399), (.31, 0, 0, .399, .399),
        (.45, 0, 0, .396, .396), (.48, 0, 0, .36, .36),
    ], "CobaltPanel", root, sides=20)
    for z in (-.43, -.195, .195, .43):
        tube("ReinforcementBand", (0, 0, z - .017), (0, 0, z + .017), .421,
             "BlackSteel", root, sides=20)
    tube("HighVisibilityBand", (0, 0, -.06), (0, 0, .065), .402, "ArmorAmber", root, sides=20)
    tube("Cap", (.103, .09, .477), (.103, .09, .505), .055, "Titanium", root, sides=12)
    batch_children(root, "DrumMesh")


def build_ant():
    root = pivot("SoldierAnt", (0, 0, 0))
    loft_y("Head", [
        (.07, 0, .121, .055, .052), (.13, 0, .126, .077, .067), (.208, 0, .128, .037, .039),
    ], "AntShell", root, 10, .88)
    loft_y("Thorax", [
        (-.153, 0, .144, .081, .062), (-.065, 0, .119, .062, .065),
        (.025, 0, .123, .062, .064), (.091, 0, .127, .05, .048),
    ], "AntShell", root, 10)
    loft_y("Gaster", [
        (-.31, 0, .133, .025, .036), (-.255, 0, .148, .085, .079),
        (-.182, 0, .121, .084, .076), (-.12, 0, .119, .041, .043),
    ], "BlackSteel", root, 10)
    for side in (-1, 1):
        tube("Antenna", (.048 * side, .16, .166), (.094 * side, .226, .23),
             .008, "Titanium", root, 6, .005)
        tube("Mandible", (.03 * side, .171, .113), (.061 * side, .221, .09),
             .015, "ArmorAmber", root, 8, .007)
        for index, y in enumerate((-.092, -.026, .047)):
            knee_y = y + (index - 1) * .061
            tube("UpperLeg", (.037 * side, y, .129), (.108 * side, knee_y, .149),
                 .018, "AntShell", root, 7, .011)
            tube("LowerLeg", (.107 * side, knee_y, .148), (.161 * side, knee_y - .035, .015),
                 .011, "Titanium", root, 7, .006)
    batch_children(root, "AntMesh")


def build_pulse():
    root = pivot("BioPulse", (0, 0, 0))
    loft_y("PulseCore", [
        (-.405, 0, 0, .012, .012), (-.114, 0, 0, .084, .084),
        (.054, 0, 0, .132, .132), (.188, 0, 0, .026, .026),
    ], "Lamp", root, sides=10)
    for index in range(3):
        angle = math.tau * index / 3.0
        x, z = math.cos(angle), math.sin(angle)
        tube("PulseRib", (x * .037, -.327, z * .037), (x * .122, .081, z * .122),
             .025, "WarmLight", root, 7, .009)
    batch_children(root, "PulseMesh")


if __name__ == "__main__":
    for model, build in (
        ("training_course", build_course), ("practice_target", build_target),
        ("cargo_crate", build_crate), ("training_barrel", build_barrel),
        ("soldier_ant", build_ant), ("bio_pulse", build_pulse),
    ):
        export_model(model, build)
