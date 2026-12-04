"""Build the original armored plaza raider using the shared pedestrian pivots."""

import sys
from pathlib import Path

import bpy

sys.path.insert(0, str(Path(__file__).resolve().parent))
from build_civilians import build_civilian
from build_models import PALETTE, batch_children, export_model, loft_z, tube

PALETTE["RaidShell"] = ("544651", 0.19, 0.5)
PALETTE["PatrolNavy"] = ("263B54", 0.22, 0.57)

def build():
    build_civilian("RaidShell")
    root = bpy.data.objects["Civilian"]
    loft_z("RaidHelmet", [
        (1.51, 0, .027, .065, .074), (1.59, 0, .018, .111, .111),
        (1.71, 0, .009, .118, .112), (1.80, 0, -.009, .09, .085),
        (1.85, 0, -.005, .036, .048),
    ], "Graphite", root, sides=12, shape=.69)
    for side in (-1, 1):
        tube("Eye", (.047 * side, .127, 1.668), (.097 * side, .104, 1.694),
             .024, "Optics", root, 7, .016)
        tube("Antenna", (.046 * side, .004, 1.81), (.141 * side, .032, 1.985),
             .013, "ChitinEdge", root, 7, .006)
        tube("ShoulderShell", (.158 * side, -.012, 1.36), (.241 * side, -.033, 1.5),
             .086, "ArmorDeep", root, 9, .061)
    batch_children(root, "RaidArmor", ("CivilianBody",))


def build_officer():
    build_civilian("PatrolNavy")
    root = bpy.data.objects["Civilian"]
    loft_z("PatrolVest", [
        (1.04, 0, .015, .168, .123), (1.19, 0, .015, .176, .124),
        (1.42, 0, .018, .177, .129), (1.48, 0, .013, .106, .087),
    ], "Graphite", root, sides=10, shape=.69)
    loft_z("PatrolCap", [
        (1.724, 0, .019, .106, .106), (1.747, 0, .012, .110, .095),
        (1.803, 0, -.007, .079, .077),
    ], "PatrolNavy", root, sides=10, shape=.79)
    tube("Badge", (.105, .134, 1.37), (.105, .147, 1.37),
         .034, "ChitinEdge", root, 6)
    batch_children(root, "PatrolGear", ("CivilianBody",))

if __name__ == "__main__":
    export_model("plaza_raider", build)
    export_model("plaza_officer", build_officer)
