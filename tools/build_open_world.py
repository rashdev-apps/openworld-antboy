"""Build the original free-roam sectors, collision scenes, road graph and map atlases."""

from dataclasses import dataclass, field
import math
from pathlib import Path
import random
import struct
import sys
import zlib

import bpy

sys.path.insert(0, str(Path(__file__).resolve().parent))
from build_models import PALETTE, material  # noqa: E402
import build_outer_districts as districts  # noqa: E402

PROJECT = Path(__file__).resolve().parents[1]
MODELS = PROJECT / "assets" / "models" / "world"
SCENES = PROJECT / "src" / "world" / "chunks" / "free_roam"
MAPS = PROJECT / "assets" / "maps"
WORLD = PROJECT / "src" / "world" / "open_world"
CELL_SIZE = 256
FIRST = -2
LAST = 2
GENERATION = districts.settings(WORLD)
WEST = FIRST - int(GENERATION["westward_columns"])
NORTH = FIRST - int(GENERATION["boundary_rows"])
SOUTH = LAST + int(GENERATION["boundary_rows"])
MAP_WIDTH = (LAST - WEST + 1) * CELL_SIZE
MAP_HEIGHT = (SOUTH - NORTH + 1) * CELL_SIZE

PALETTE.update({
    "Road": ("2E3640", 0.02, 0.86), "Sidewalk": ("B4A997", 0.0, 0.88),
    "Paint": ("F2E4B8", 0.02, 0.55), "Marsh": ("5E7550", 0.0, 0.90),
    "Grass": ("6E8A52", 0.02, 0.86), "Leaf": ("3F6A45", 0.0, 0.84),
    "LeafLight": ("7FA35A", 0.0, 0.78), "Wood": ("6B5345", 0.0, 0.85),
    "GlassFront": ("223F4E", 0.30, 0.18), "GlassStripe": ("6FA0A6", 0.18, 0.35),
    "Stone": ("A79A87", 0.03, 0.82), "Sand": ("B0A583", 0.01, 0.86),
    "ConcreteWarm": ("A8A08D", 0.02, 0.78), "MetalBlue": ("425A68", 0.30, 0.45),
    "RoofRed": ("A86550", 0.05, 0.68), "CopperRust": ("A96A50", 0.15, 0.60),
    "CargoGreen": ("5A7565", 0.18, 0.56), "Water": ("4E7F92", 0.15, 0.22),
    "WaterEdge": ("8AB3B4", 0.08, 0.32), "Tunnel": ("6B6158", 0.0, 0.92),
    "Terracotta": ("A86A50", 0.0, .86), "Mullion": ("3D4C54", 0.18, .58),
    "GlazedTeal": ("4E828D", .22, .38), "GlassGold": ("A8915E", .18, .50),
    "Paver": ("B4ABA0", 0.0, .92), "PaverShade": ("A49C90", 0.0, .92),
    "TunnelFloor": ("8C8377", 0.0, 0.86), "TunnelRib": ("A88E72", 0.07, 0.76),
    "Curb": ("C6BDAC", 0.0, 0.90), "Gutter": ("232A31", 0.05, 0.82),
    "FoliageDeep": ("31513A", 0.0, 0.80), "FoliageMid": ("48734B", 0.0, 0.76),
    "FoliageLight": ("77925C", 0.0, 0.70), "FlowerWarm": ("E3A34A", 0.0, 0.70),
    "FlowerPink": ("D97E86", 0.0, 0.70), "AwningCoral": ("C0563F", 0.0, 0.80),
    "AwningTeal": ("2F6F6B", 0.0, 0.80), "AwningCream": ("D8C49A", 0.0, 0.82),
    "MetalDark": ("28323A", 0.40, 0.50), "HazardYellow": ("E7B33C", 0.10, 0.50),
    "WindowWarm": ("FFC46E", 0.0, 0.30), "WindowCool": ("9FD4E0", 0.10, 0.26),
    "BenchWood": ("8A6348", 0.0, 0.78), "TreeBark": ("6E4932", 0.0, 0.88), "SignGreen": ("2E6B55", 0.05, 0.55),
})
PALETTE.update(districts.PALETTE)
ZONE_ROWS = (
    ("park", "airbase", "airbase", "airbase", "airbase"),
    ("park", "city", "city", "city", "airbase"),
    ("park", "park", "city", "city", "docks"),
    ("park", "park", "park", "docks", "docks"),
    ("park", "park", "park", "docks", "docks"),
)
GROUND_COLORS = {"city": "777E7B", "airbase": "71786F", "park": "526A58", "docks": "707873"}
GROUND_COLORS.update({zone: values[1] for zone, values in districts.REGIONS.items()})
LANDMARKS = (
    ("station", "city", "Civic Plaza", "Downtown", (153, 0.15, 161), (115, -74), "E7BC81"),
    ("airfield", "airbase", "Airfield Gate", "Military Airbase", (128, 0, -359), (227, -410), "DAD09A"),
    ("park_gate", "park", "Garden Gate", "Backyard & Park", (-128, 0, 408), (-299, 295), "B0D69A"),
    ("freight", "docks", "Freight Quay", "Industrial Docks", (640, 0, 408), (555, 282), "94CFDD"),
    ("nest", "colony", "Main Chamber", "Ant Colony", (25, -10, 334), (48, 364), "E6B282"),
    ("lookout", "ridge", "Ridge Trailhead", "Pine Ridge", (-895, 0, -104), (-1102, -191), "BBD69A"),
    ("orchard_gate", "orchard", "Orchard Gate", "West Orchard", (-900, 0, 411), (-1110, 335), "AADA9E"),
    ("market_stop", "market", "West Market Stop", "West Market", (-638, 0, 154), (-771, 73), "F2BC82"),
)
NAV_ROWS = {(-1, 1): (153, 207), (0, 1): (53, 109)}


# Tile index and projected repeat size in metres. The atlas order matches build_world_atlas.py.
SURFACE_TILES = {
    **dict.fromkeys(("ConcreteWarm", "Sidewalk", "Curb", "Gutter", "Mullion", "IndustrialSlab"), (0, 4.0)),
    **dict.fromkeys(("Road", "Asphalt"), (1, 4.5)),
    **dict.fromkeys(("Stone", "Paver", "PaverShade", "TunnelFloor"), (2, 3.2)),
    **dict.fromkeys(("Terracotta", "CopperRust", "RedBrick", "Brick", "OldBrick"), (3, 5.0)),
    **dict.fromkeys(("Marsh", "Grass", "Leaf", "LeafLight"), (4, 6.5)),
    **dict.fromkeys(("ForestSoil", "FieldSoil", "MudTrack", "Sand", "RockFace", "GravelTrack"), (5, 6.0)),
    **dict.fromkeys(("Wood", "BenchWood"), (6, 2.4)),
    **dict.fromkeys(("MetalBlue", "MetalDark", "MetalSheet", "RoofSteel", "CargoGreen"), (7, 4.0)),
}


@dataclass
class Block:
    center: tuple
    size: tuple
    mat: str
    angle: float = 0.0
    solid: bool = False
    climb: bool = False
    far: bool = True
    map_footprint: bool = False
    occluder: bool = False
    yaw: float = 0.0
    render: bool = True


@dataclass
class Cell:
    x: int
    z: int
    zone: str
    blocks: list = field(default_factory=list)
    roofs: list = field(default_factory=list)
    grass: list = field(default_factory=list)
    trees: list = field(default_factory=list)
    lamps: list = field(default_factory=list)
    floor: list = field(default_factory=list)
    routes: list = field(default_factory=list)
    shortcuts: list = field(default_factory=list)
    signs: list = field(default_factory=list)
    disks: list = field(default_factory=list)
    slopes: list = field(default_factory=list)
    roundabout: bool = False

    @property
    def name(self):
        return f"sector_{self.x + 2}_{self.z + 2}".replace("-", "n")

    def box(self, x, y, z, w, h, d, mat, **settings):
        self.blocks.append(Block((x, y, z), (w, h, d), mat, **settings))

    def ground_patch(self, x0, z0, x1, z1, mat, depth=0.8, top=0.0):
        if x1 <= x0 or z1 <= z0:
            return
        dimensions = ((x0 + x1) * 0.5, top - depth * 0.5, (z0 + z1) * 0.5, x1 - x0, depth, z1 - z0)
        self.box(*dimensions, mat)
        self.floor.append(dimensions)


def floor_plan(cell):
    limit = 223 if cell.x == LAST and cell.zone == "docks" else CELL_SIZE
    core_materials = {"city": "ConcreteWarm", "park": "Marsh", "airbase": "Sand", "docks": "ConcreteWarm"}
    mat = core_materials.get(cell.zone) or districts.REGIONS[cell.zone][0]
    if cell.x == WEST:
        districts.canal_floor(cell, mat)
        return
    hole = NAV_ROWS.get((cell.x, cell.z))
    if hole:
        west, east = hole
        for limits in ((0, 0, west, 256), (east, 0, limit, 256), (west, 0, east, 71), (west, 85, east, 256)):
            cell.ground_patch(*limits, mat)
    else:
        cell.ground_patch(0, 0, limit, 256, mat)
    if limit < CELL_SIZE:
        cell.box(239.5, -0.56, 128, 33, 0.17, 256, "Water")
        cell.box(222.4, 0.19, 128, 1.1, 0.42, 256, "Stone", solid=True)
        for i in range(9):
            cell.box(225, -0.458, 10 + i * 27, 2.8, 0.013, 13, "WaterEdge", far=False)


def roads(cell):
    outer = cell.zone in districts.REGIONS
    width = GENERATION["road_width"] if outer else 14
    edge = width * .5
    end = 223 if cell.x == LAST and cell.zone == "docks" else 256
    if cell.roundabout:
        cell.disks.extend(((128, .068, 128, 18.0, .018, "Road"), (128, .088, 128, 10.5, .065, "Curb"),
                           (128, .132, 128, 9.9, .045, "Grass")))
        cell.box(128, .35, 128, 13.8, .7, 13.8, "Marsh", solid=True, far=False)
        cell.trees.append((128, .68, 128, 1.45))
    cell.box(128, 0.008, 128, width, 0.015, 256, "Road")
    cell.box(end * 0.5, 0.014, 128, end, 0.014, width, "Road")
    for side in (-1, 1):
        cell.box(128 + side * (edge + 1.3), 0.028, 128, 2.3, 0.045, 256, "Sidewalk")
        cell.box(end * 0.5, 0.039, 128 + side * (edge + 1.3), end, 0.038, 2.3, "Sidewalk")
    for at in range(12, 250, 15):
        if abs(at - 128) > (22 if cell.roundabout else 13):
            cell.box(128, 0.026, at, 0.13, 0.01, 6, "Paint", far=False)
            if at < end - 2:
                cell.box(at, 0.027, 128, 6, 0.01, 0.13, "Paint", far=False)
    for side in (-1, 1):
        for offset in (-5.3, -3.55, -1.8, -0.05, 1.7, 3.45, 5.2):
            cell.box(128 + offset, 0.027, 128 + side * 10, 0.48, 0.014, 2.7, "Paint", far=False)
    if cell.zone == "city":
        cell.box(67, 0.009, 176, 7.5, 0.016, 96, "Road")
        cell.box(97.5, 0.014, 224, 61, 0.014, 7.5, "Road")
    # Raised kerbs and a dark gutter line frame every carriageway.
    for side in (-1, 1):
        if not cell.roundabout:
            cell.box(128 + side * (edge + .02), 0.070, 128, 0.18, 0.13, end, "Curb", far=False)
            cell.box(128, 0.070, 128 + side * (edge + .02), end, 0.13, 0.18, "Curb", far=False)
        cell.box(128 + side * (edge - .26), 0.023, 128, 0.32, 0.014, end, "Gutter", far=False)
        cell.box(128, 0.023, 128 + side * (edge - .26), end, 0.014, 0.32, "Gutter", far=False)
    # Zebra crossings and stop bars at the central junction.
    for cross_z in (122.6, 133.4):
        for i in range(8):
            cell.box(121.9 + i * 1.72, 0.034, cross_z, 0.72, 0.016, 3.2, "Paint", far=False)
    for cross_x in (122.6, 133.4):
        for i in range(8):
            cell.box(cross_x, 0.034, 121.9 + i * 1.72, 3.2, 0.016, 0.72, "Paint", far=False)
    for side in (-1, 1):
        cell.box(128, 0.034, 128 + side * 18.0, 13.2, 0.016, 0.55, "Paint", far=False)
        cell.box(128 + side * 18.0, 0.034, 128, 0.55, 0.016, 13.2, "Paint", far=False)
    for at in range(22, 242, 36):
        for side in (-1, 1):
            cell.box(128 + side * 6.32, 0.030, at, 0.46, 0.012, 0.86, "MetalDark", far=False)
    positions = (34, 82, 145, 173, 223) if cell.zone == "city" else (56, 146, 198)
    for at in positions:
        cell.lamps.append((119, 0.055, at, -math.pi / 2))
        cell.lamps.append((min(at, end - 8), 0.055, 137, 0))


def bench(cell, x, z, along="z", back=-1):
    if along == "z":
        cell.box(x, 0.46, z, 0.66, 0.10, 1.90, "BenchWood", far=False, solid=True)
        cell.box(x + back * 0.30, 0.76, z, 0.12, 0.60, 1.90, "BenchWood", far=False)
        for dz in (-0.72, 0.72):
            cell.box(x, 0.24, z + dz, 0.56, 0.48, 0.12, "BlackSteel", far=False)
    else:
        cell.box(x, 0.46, z, 1.90, 0.10, 0.66, "BenchWood", far=False, solid=True)
        cell.box(x, 0.76, z + back * 0.30, 1.90, 0.60, 0.12, "BenchWood", far=False)
        for dx in (-0.72, 0.72):
            cell.box(x + dx, 0.24, z, 0.12, 0.48, 0.56, "BlackSteel", far=False)


def market_stall(cell, x, z, awning="AwningCoral"):
    cell.box(x, 0.45, z, 3.40, 0.90, 1.10, "BenchWood", far=False, solid=True)
    cell.box(x, 0.94, z - 0.58, 3.40, 0.08, 1.20, "Wood", far=False)
    for dx in (-1.55, 1.55):
        for dz in (-1.05, 1.05):
            cell.box(x + dx, 1.35, z + dz, 0.10, 2.70, 0.10, "MetalDark", far=False, solid=True)
    for index in range(6):
        cell.box(x - 1.50 + index * 0.60, 2.72, z, 0.60, 0.12, 2.30,
                 awning if index % 2 else "AwningCream", far=False)
    for index in range(3):
        cell.box(x - 1.00 + index * 1.00, 1.06, z - 0.10, 0.60, 0.25, 0.50,
                 "FlowerWarm" if index % 2 else "CargoGreen", far=False)
    cell.box(x, 2.18, z + 1.14, 2.00, 0.50, 0.06, "SignGreen", far=False)


def cafe_table(cell, x, z):
    cell.box(x, 0.74, z, 0.90, 0.08, 0.90, "BenchWood", far=False)
    cell.box(x, 0.37, z, 0.12, 0.74, 0.12, "MetalDark", far=False, solid=True)
    for dx, dz in ((-0.78, 0.0), (0.78, 0.0), (0.0, -0.78), (0.0, 0.78)):
        cell.box(x + dx, 0.45, z + dz, 0.44, 0.08, 0.44, "BenchWood", far=False)
        cell.box(x + dx, 0.22, z + dz, 0.40, 0.44, 0.08, "MetalDark", far=False)
    cell.box(x, 2.30, z, 0.12, 3.10, 0.12, "MetalDark", far=False)
    cell.box(x, 3.80, z, 2.20, 0.10, 2.20, "AwningCream", far=False)


def banner_pole(cell, x, z, flip=1):
    cell.box(x, 2.10, z, 0.12, 4.20, 0.12, "MetalDark", far=False, solid=True)
    cell.box(x + flip * 0.48, 3.35, z, 1.10, 1.80, 0.04, "AwningCoral", far=False)
    cell.box(x + flip * 0.48, 4.30, z, 1.20, 0.08, 0.08, "MetalDark", far=False)


def litter_bin(cell, x, z):
    cell.box(x, 0.42, z, 0.42, 0.84, 0.42, "MetalDark", far=False, solid=True)
    cell.box(x, 0.90, z, 0.50, 0.12, 0.50, "MetalBlue", far=False)


def planter(cell, x, z, radius=0.9):
    cell.box(x, 0.22, z, radius * 2.0, 0.44, radius * 2.0, "Terracotta", far=False, solid=True)
    cell.box(x, 0.47, z, radius * 1.7, 0.10, radius * 1.7, "Grass", far=False)


def bollard(cell, x, z):
    cell.box(x, 0.50, z, 0.14, 1.00, 0.14, "MetalDark", far=False, solid=True)
    cell.box(x, 0.98, z, 0.18, 0.08, 0.18, "HazardYellow", far=False)


def street_sign(cell, x, z):
    cell.box(x, 0.95, z, 0.08, 1.90, 0.08, "MetalDark", far=False)
    cell.box(x, 1.90, z, 0.72, 0.50, 0.06, "SignGreen", far=False)


def bus_shelter(cell, x, z):
    for dz in (-1.40, 1.40):
        for dx in (-0.55, 0.55):
            cell.box(x + dx, 1.20, z + dz, 0.10, 2.40, 0.10, "MetalDark", far=False, solid=True)
    cell.box(x, 2.46, z, 1.50, 0.12, 3.10, "MetalBlue", far=False)
    cell.box(x - 0.55, 1.25, z, 0.06, 2.20, 2.80, "GlassFront", far=False)
    cell.box(x, 0.48, z, 1.00, 0.10, 0.55, "BenchWood", far=False)
    cell.box(x + 0.55, 2.05, z, 0.07, 0.55, 0.90, "HazardYellow", far=False)


def furnish(cell, rng):
    if cell.zone == "city":
        for index, z in enumerate(range(18, 242, 30)):
            if abs(z - 128) < 18:
                continue
            side = 1 if index % 2 == 0 else -1
            x = 128 + side * 9.2
            bench(cell, x, z)
            litter_bin(cell, x, z + 2.35)
        for z in range(26, 240, 44):
            street_sign(cell, 136.3, z)
        if abs(cell.x) <= 1 and abs(cell.z) <= 1:
            bus_shelter(cell, 119.9, 104)
        plaza_corners = {(155, 151), (187, 151), (155, 191), (187, 191)}
        for tx, _, tz, scale in cell.trees:
            if (tx, tz) in plaza_corners:
                continue
            if abs(tx - 128) < 15 or abs(tz - 128) < 15:
                continue
            planter(cell, tx, tz, 1.05 * scale + 0.35)
    if cell.zone == "park":
        for x, z in ((70, 70), (180, 80), (80, 180), (190, 190)):
            if rng.random() < 0.72:
                bench(cell, x, z, "x")
        for x, z in ((110, 44), (150, 208), (44, 150), (208, 110)):
            planter(cell, x, z, 1.25)
            for i in range(4):
                cell.box(x + (i - 1.5) * 0.48, 0.63, z, 0.34, 0.20, 0.34,
                         "FlowerWarm" if i % 2 else "FlowerPink", far=False)
    if cell.zone == "docks":
        for x, z in ((60, 112), (150, 66), (100, 204), (200, 150)):
            if rng.random() < 0.7:
                cell.box(x, 0.16, z, 1.50, 0.32, 1.15, "Wood", far=False, solid=True)
                cell.box(x, 0.57, z + 0.10, 1.05, 0.50, 0.85, "CargoGreen", far=False)
    if cell.zone == "airbase":
        for at in range(150, 241, 12):
            for dx in (-34, 34):
                cell.box(71 + dx, 0.060, at, 0.18, 0.12, 0.18, "HazardYellow", far=False)
        for x, z in ((43, 45), (91, 45), (176, 45), (223, 45)):
            if rng.random() < 0.65:
                cell.box(x + 16, 0.60, z + 14, 2.20, 1.20, 1.60, "CargoGreen", far=False, solid=True)
    if cell.zone in ("market", "residential", "industrial"):
        bus_shelter(cell, 115.4, 138)
        bench(cell, 143.8, 138)
        litter_bin(cell, 145.5, 138)


def skyline_tower(cell, x, z, w, h, d, skin, generation):
    accent = generation.choice(("AwningCoral", "AwningTeal", "AwningCream"))
    cell.box(x, h * 0.5, z, w, h, d, skin, solid=True, climb=True, map_footprint=True, occluder=True)
    # Podium: warm stone base, lit shopfronts and a projecting entrance canopy.
    cell.box(x, 1.85, z, w + 0.44, 3.7, d + 0.44, "Terracotta", far=False)
    for side in (-1, 1):
        for bay in range(3):
            bx = x + (bay - 1) * w * 0.29
            cell.box(bx, 1.92, z + side * (d / 2 + 0.27), w * 0.25, 2.5, 0.10,
                     "WindowWarm" if bay == 1 else "WindowCool", far=False)
            cell.box(bx, 2.02, z + side * (d / 2 + 0.66), w * 0.27, 0.09, 1.0,
                     "WindowWarm" if bay == 1 else "WindowCool", far=False)
        cell.box(x, 3.08, z + side * (d / 2 + 0.92), w * 0.44, 0.24, 1.8, accent, far=False)
    # Corner pilasters and floor bands break the flat box silhouette.
    for side in (-1, 1):
        for along in (-1, 1):
            cell.box(x + side * (w / 2 - 0.18), h * 0.5, z + along * (d / 2 - 0.18),
                     0.52, h, 0.52, "Stone", far=False)
    for level in (3.72, h * 0.5, h + 0.5):
        cell.box(x, level, z, w + 0.62, 0.26, d + 0.62, "Mullion", far=False)
    # Parapet.
    cell.box(x, h + 0.92, z, w + 0.5, 0.84, d + 0.5, "Stone", far=False)
    style = (round(x) + round(z)) % 3
    if style == 0:
        # Copper fins on art-deco corner buildings.
        for side in (-1, 1):
            for strip in (-.36, 0.0, .36):
                cell.box(x + w * strip, h*.51, z + side*(d*.5 + .12),
                         .41, h*.86, .37, "CopperRust", far=False)
    elif style == 1:
        # A recessed glass crown gives offices a different silhouette at a distance.
        cell.box(x, h+1.5, z, w*.73, 2.2, d*.66, "GlazedTeal")
    else:
        for height in (h*.38, h*.69):
            cell.box(x, height, z, w+.4, .31, d+.4, "ConcreteWarm", far=False)
    step = 5.2 + generation.uniform(0.0, 1.3)
    for floor in range(1, int(h / step)):
        y = floor * step - 0.65
        if y + 2 > h:
            break
        for side in (-1, 1):
            cell.box(x, y - 1.13, z + side * (d / 2 + .08), w * .9, .22, .34, "Mullion", far=False)
            cell.box(x + side * (w / 2 + .08), y - 1.13, z, .34, .22, d * .87, "Mullion", far=False)
            bays = 3 if style == 1 else 5
            for bay in range(bays):
                lateral = (bay - (bays-1)*.5) * (.275 if style == 1 else .174)
                pattern = (floor * 7 + bay * 3 + side + round(x)) % 11
                if pattern == 1:
                    tint = "WindowWarm"
                elif pattern < 4:
                    tint = "WindowCool"
                elif pattern < 7:
                    tint = "GlazedTeal"
                else:
                    tint = "GlassFront"
                cell.box(x + w * lateral, y, z + side * (d / 2 + .022), w * (.239 if style == 1 else .153), 2.33, .096, tint, far=False)
                cell.box(x + side * (w / 2 + .022), y, z + d * lateral, .096, 2.33, d * (.234 if style == 1 else .149), tint, far=False)
        # Balcony every fourth floor with a slim guard rail.
        if floor % 4 == 2:
            for side in (-1, 1):
                cell.box(x, y - 0.55, z + side * (d / 2 + 0.52), w * 0.66, 0.16, 1.05, "Stone", far=False)
                cell.box(x, y + 0.32, z + side * (d / 2 + 1.02), w * 0.66, 0.78, 0.07, "Mullion", far=False)
    # Rooftop plant, antenna and an occasional stepped crown for a varied skyline.
    if generation.random() < 0.78:
        cell.box(x - w * 0.16, h + 2.35, z + d * 0.12, w * 0.38, 2.0, d * 0.32, "ConcreteWarm")
        cell.box(x + w * 0.2, h + 1.7, z - d * 0.18, 1.25, 1.3, 1.25, "MetalDark")
        cell.box(x - w * 0.3, h + 3.6, z - d * 0.24, 0.14, 5.0, 0.14, "MetalDark")
        cell.box(x - w * 0.3, h + 6.1, z - d * 0.24, 0.9, 0.16, 0.16, "StopLamp")
    if generation.random() < 0.4:
        cell.box(x, h + 3.1, z, w * 0.62, 4.0, d * 0.62, skin)


def downtown(cell, rng):
    hub = (cell.x, cell.z) == (0, 0)
    for x in (37, 92, 169, 217):
        for z in (47, 89, 171, 209):
            if (x, z) in ((92, 209), (92, 171)) or (hub and (x, z) in ((169, 171), (169, 209), (37, 171))):
                continue
            w = rng.uniform(21, 31)
            d = rng.uniform(17, 26)
            height = rng.uniform(19, 53)
            if hub and (x, z) in ((92, 89), (169, 89), (217, 171)):
                height += 24
            skin = rng.choice(["Stone", "GlazedTeal", "Terracotta", "MetalBlue"])
            skyline_tower(cell, x, z, w, height, d, skin, rng)
    for x in (104, 150):
        for z in (35, 67, 99, 164, 196, 229):
            if hub and x == 150 and 146 <= z <= 200:
                continue
            cell.trees.append((x, 0.04, z, rng.uniform(0.8, 1.3)))
    if hub:
        cell.lamps.append((148.1, 0.051, 153, -math.pi * 0.25))
        cell.lamps.append((149.7, 0.15, 180, -math.pi / 2))
        cell.box(173, 0.076, 172, 49, 0.15, 49, "Sidewalk")
        for row in range(17):
            for col in range(17):
                tx, tz = 149.96 + col * 2.88, 148.96 + row * 2.88
                paint = "PaverShade" if (row * 13 + col * 11) % 7 < 2 else "Paver"
                # Each slab has an open joint at the existing sidewalk height.
                cell.box(tx, .154, tz, 2.84, .009, 2.84, paint, far=False)
        for x in (163.4, 178.6):
            cell.box(x, .164, 166.5, .17, .009, 29.4, "Mullion", far=False)
        for x, z in ((150.6, 161), (162, 155.7), (183.6, 162), (174.5, 176.7)):
            cell.box(x, .54, z, 1.95, .18, .55, "Wood", far=False)
            for side in (-1, 1):
                cell.box(x + side * .69, .302, z, .14, .36, .38, "Mullion", far=False)

        # Tiered fountain with a copper beacon at the centre.
        cell.box(171, 0.16, 167, 13.0, 0.32, 12.0, "Stone", solid=True, map_footprint=True)
        cell.box(171, 0.38, 167, 11.6, 0.18, 10.6, "Stone", solid=True)
        cell.box(171, 0.42, 167, 10.0, 0.08, 9.0, "Water")
        for index in range(10):
            angle = index * math.tau / 10.0
            cell.box(171 + 5.25 * math.cos(angle), 0.62, 167 + 4.75 * math.sin(angle),
                     1.15, 0.52, 1.15, "Stone", far=False, solid=True)
        cell.box(171, 1.00, 167, 2.10, 1.40, 2.10, "Stone", solid=True, climb=True)
        cell.box(171, 1.74, 167, 1.55, 0.12, 1.55, "WaterEdge", far=False)
        cell.box(171, 2.45, 167, 0.70, 1.40, 0.70, "Titanium", solid=True)
        cell.box(171, 3.24, 167, 1.05, 0.18, 1.05, "Copper", far=False)
        cell.box(171, 3.44, 167, 0.40, 0.34, 0.40, "Optics", far=False)
        for dx, dz in ((-3.4, 0.0), (3.4, 0.0), (0.0, -3.4), (0.0, 3.4)):
            cell.box(171 + dx, 1.08, 167 + dz, 0.10, 1.25, 0.10, "WaterEdge", far=False)
            cell.box(171 + dx, 1.60, 167 + dz, 0.42, 0.10, 0.42, "WaterEdge", far=False)
        # Seats face the water from all four sides.
        bench(cell, 158.6, 167, "z", -1)
        bench(cell, 183.4, 167, "z", 1)
        bench(cell, 171, 157.8, "x", -1)
        bench(cell, 171, 176.2, "x", 1)
        # Market edge, cafe terrace and banner poles.
        market_stall(cell, 159.6, 184.0, "AwningCoral")
        market_stall(cell, 182.4, 184.0, "AwningTeal")
        for x, z in ((157.6, 177.4), (184.4, 177.4), (171.0, 182.2)):
            cafe_table(cell, x, z)
        for x, z, flip in ((149.4, 159.0, 1), (149.4, 175.0, 1),
                           (192.6, 159.0, -1), (192.6, 175.0, -1)):
            banner_pole(cell, x, z, flip)
        cell.lamps.append((192.6, 0.051, 167, math.pi / 2))
        cell.lamps.append((156.0, 0.18, 167, -math.pi / 2))
        # A planted border fills the setback between the avenue and the plaza.
        # Leave the east sidewalk and the gaps between beds clear.
        for z in (152.0, 167.0, 186.0):
            cell.box(142.0, .16, z, 3.15, .32, 9.1, "Stone", solid=True)
            cell.box(142.0, .365, z, 2.89, .10, 8.84, "Grass")
            for offset in (-3.2, -1.8, 1.8, 3.2):
                cell.box(142.0, .54, z + offset, 1.60, .32, .88, "FoliageDeep", far=False)
                cell.box(141.8, .72, z + offset, 1.24, .16, .69, "FoliageMid", far=False)
            cell.trees.append((142.0, .41, z, .96))
        for x, z in ((155, 151), (187, 151), (155, 191), (187, 191)):
            cell.box(x, 0.25, z, 6.4, 0.47, 6.4, "Stone", solid=True)
            cell.box(x, 0.51, z, 5.4, 0.12, 5.4, "Grass")
            cell.trees.append((x, 0.56, z, 1.2))
        for x, z in ((162, 151), (180, 151), (162, 190), (180, 190)):
            cell.trees.append((x, 0.04, z, 1.05))
        for x, z in ((163.0, 153.2), (179.0, 153.2), (163.0, 175.0), (179.0, 175.0)):
            cell.lamps.append((x, 0.051, z, math.pi / 2))
        for x, z in ((155, 151), (187, 151), (155, 191), (187, 191)):
            for shift in (-1.65, 0, 1.65):
                for side in (-1, 1):
                    cell.box(x + shift, .61, z + side * 1.94, 1.08, .12, .42, "FoliageDeep", far=False)
                    for petal in (-.29, .19):
                        cell.box(x + shift + petal, .73, z + side * 1.93, .13, .16, .14,
                                 "FlowerWarm" if side > 0 else "FlowerPink", far=False)
        cell.box(171, 0.031, 149, 24, 0.035, 0.18, "Paint", far=False)


def park(cell, rng):
    hole = NAV_ROWS.get((cell.x, cell.z))

    def over_entrance(x, z):
        return hole is not None and hole[0] - 2 < x < hole[1] + 2 and 69 < z < 87

    for x, z in ((36, 39), (85, 52), (192, 44), (222, 181), (103, 197), (63, 222)):
        if hole is not None and hole[0] - 14 < x < hole[1] + 14 and 55 < z < 92:
            continue
        w = rng.uniform(14, 22)
        d = rng.uniform(13, 18)
        cell.box(x, 2.37, z, w, 4.74, d, rng.choice(("Stone", "Sand", "ConcreteWarm")),
                 solid=True, climb=True, map_footprint=True)
        cell.roofs.append((x, 4.62, z, w + 1.65, 3.0, d + 1.55, rng.choice(("RoofRed", "MetalBlue"))))
        cell.box(x, 1.45, z + d / 2 + 0.066, 2.8, 2.9, 0.13, "Wood", far=False)
        for side in (-1, 1):
            cell.box(x + side * w * 0.28, 2.59, z + d / 2 + 0.064, 3.2, 1.72, 0.13, "GlassFront", far=False)
    for center_x, center_z in ((32, 93), (97, 95), (173, 107), (172, 192), (34, 180), (216, 239)):
        for _ in range(10):
            x = center_x + rng.uniform(-19, 19)
            z = center_z + rng.uniform(-16, 16)
            if not over_entrance(x, z):
                cell.trees.append((x, 0, z, rng.uniform(0.7, 1.42)))
        for _ in range(54):
            x = center_x + rng.uniform(-22, 22)
            z = center_z + rng.uniform(-17, 17)
            if abs(x - 128) > 12 and abs(z - 128) > 12 and not over_entrance(x, z):
                cell.grass.append((x, 0.012, z, rng.uniform(0.9, 2.3)))
    if (cell.x, cell.z) == (-1, 1):
        for dx in (-16, -7, 2, 11, 20):
            cell.box(179 + dx, 0.37, 170, 6, 0.72, 9.0, "Wood", solid=True, climb=True)
            cell.box(179 + dx, 0.76, 170, 5.4, 0.12, 8.4, "Grass", far=False)
        cell.box(182, 2.49, 183, 13, 0.54, 8.5, "Wood", solid=True, climb=True)
        for dx in (-5.3, 5.3):
            for dz in (-3.3, 3.3):
                cell.box(182 + dx, 1.2, 183 + dz, 0.61, 2.47, 0.61, "Wood", solid=True, climb=True)


def airbase(cell, rng):
    for x, z in ((43, 62), (91, 62), (176, 68), (223, 68)):
        cell.box(x, 5.89, z, 36, 11.78, 34, "MetalBlue", solid=True, climb=True, map_footprint=True, occluder=True)
        cell.roofs.append((x, 11.52, z, 37.5, 3.4, 35.5, "Stone"))
        cell.box(x, 4.45, z + 17.07, 27, 8.2, 0.22, "BlackSteel", far=False)
        for i in range(7):
            cell.box(x - 12.6 + i * 4.2, 4.45, z + 17.24, 0.22, 8.05, 0.18, "MetalBlue", far=False)
    cell.box(71, 0.025, 195, 88, 0.04, 92, "Road")
    for at in range(150, 241, 13):
        cell.box(71, 0.051, at, 0.22, 0.013, 7, "Paint", far=False)
    for dx in (-31, -25, -19, -13, 13, 19, 25, 31):
        cell.box(71 + dx, 0.052, 154, 1.16, 0.013, 9, "Paint", far=False)
    for x, z in ((182, 163), (211, 212)):
        cell.box(x, 0.1, z, 25, 0.19, 24, "BlackSteel")
        for dx in (-3.55, 3.55):
            cell.box(x + dx, 0.208, z, 0.87, 0.022, 7.6, "Paint", far=False)
        cell.box(x, 0.211, z, 7.5, 0.023, 0.83, "Paint", far=False)
    if cell.x == 0 and cell.z == -2:
        cell.box(164, 9.8, 98, 9, 19.6, 9, "Stone", solid=True, climb=True, map_footprint=True)
        cell.box(164, 20.5, 98, 16, 3.0, 14, "GlassFront", solid=True, climb=True)
        cell.box(164, 22.2, 98, 16.4, 0.68, 14.4, "Stone")
        cell.box(164, 26, 98, 0.57, 7.4, 0.57, "BlackSteel")
        for dx in (-4.3, 4.3):
            cell.box(164 + dx, 28.2, 98, 8.4, 1.2, 1.4, "MetalBlue", angle=0.27 if dx < 0 else -0.27)


def docks(cell, rng):
    for x, z in ((54, 60), (97, 92), (174, 67), (170, 197), (70, 201)):
        cell.box(x, 4.95, z, 37, 9.9, 30, rng.choice(("MetalBlue", "ConcreteWarm")),
                 solid=True, climb=True, map_footprint=True, occluder=True)
        cell.roofs.append((x, 9.72, z, 38, 2.74, 31.5, "MetalBlue"))
        cell.box(x, 3.25, z + 15.09, 17.3, 6.5, 0.18, "BlackSteel", far=False)
        for track in range(1, 5):
            cell.box(x - 8.75 + track * 3.5, 3.23, z + 15.21, 0.14, 6.32, 0.18, "Stone", far=False)
    for center_x, center_z in ((47, 100), (103, 42), (189, 108), (97, 169), (197, 227)):
        for slot in range(5):
            stack_x = center_x + (slot % 3) * 5.8 - 5.8
            stack_z = center_z + (slot // 3) * 9.2 - 4.6
            layers = rng.randint(1, 3)
            for tier in range(layers):
                mat = rng.choice(("CopperRust", "CargoGreen", "MetalBlue", "ArmorAmber"))
                cell.box(stack_x, 1.23 + tier * 2.46, stack_z, 3.8, 2.46, 7.1, mat,
                         solid=True, climb=True, map_footprint=True)
                cell.box(stack_x, 2.4 + tier * 2.46, stack_z, 3.85, 0.14, 7.13, "BlackSteel", far=False)
    if cell.x == LAST:
        for z in (55, 196):
            for dx in (-6, 6):
                cell.box(204 + dx, 8.5, z, 1.22, 17, 1.74, "ArmorAmber", solid=True, climb=True)
            cell.box(204, 16.2, z, 13.4, 1.4, 1.77, "ArmorAmber")
            cell.box(220, 17.15, z, 41, 1.0, 1.6, "ArmorAmber")
            cell.box(234, 13.15, z, 0.11, 7.4, 0.11, "BlackSteel", far=False)
            cell.box(234, 9.41, z, 0.67, 0.52, 0.57, "BlackSteel", far=False)


def colony(cell):
    west, east = NAV_ROWS[(cell.x, cell.z)]
    west_side = cell.x == -1
    start, end = (west, east) if west_side else (east, west)
    length = abs(start - end)
    incline = math.atan2(-10 if west_side else 10, length)
    midpoint = (start + end) * 0.5
    floor_length = math.hypot(length + 0.04, 10)
    cell.box(midpoint, -5.21, 78, floor_length, 0.42, 13.97, "TunnelFloor",
             angle=incline, solid=True, far=False)
    for side in (-1, 1):
        cell.box(midpoint, -4.07, 78 + side * 7.28, floor_length, 2.7, 0.53, "TunnelRib",
                 angle=incline, solid=True, far=False)
    left, right = (east, 256) if west_side else (0, west)
    span = right - left
    center = (right + left) * 0.5
    cell.box(center, -10.24, 78, span + 0.02, 0.47, 15, "TunnelFloor", solid=True, far=False)
    cell.box(center, -6.64, 70.53, span + 0.02, 6.64, 0.75, "Tunnel", solid=True, climb=True, far=False)
    if west_side:
        cell.box(center, -6.64, 85.47, span + 0.02, 6.64, 0.75, "Tunnel", solid=True, climb=True, far=False)
    else:
        for a, b in ((0, 12), (39, west)):
            cell.box((a + b) * 0.5, -6.64, 85.47, b - a, 6.64, 0.75, "Tunnel",
                     solid=True, climb=True, far=False)
        cell.box(25.5, -10.235, 95.74, 27.05, .47, 20.54, "TunnelFloor", solid=True, far=False)
        cell.box(25.5, -3.37, 95.58, 27.7, .72, 20.1, "Tunnel", solid=True, climb=True, far=False)
        cell.box(25.5, -6.64, 105.77, 27.7, 6.64, .7, "Tunnel", solid=True, climb=True, far=False)
        for x in (11.67, 39.33):
            cell.box(x, -6.64, 95.58, .68, 6.64, 20.1, "Tunnel", solid=True, climb=True, far=False)
        for x in (15.6, 35.4):
            for z in (89.7, 98.8):
                cell.box(x, -7.1, z, 1.4, 5.8, 1.4, "TunnelRib", solid=True, climb=True, far=False)
                cell.box(x, -4.35, z, 1.66, 0.28, 1.66, "WarmLight", far=False)
    cell.box(center, -3.37, 78, span + 0.02, 0.72, 15.68, "Tunnel", solid=True, climb=True, far=False)
    for at in range(left + 5, right, 11):
        for side in (-1, 1):
            cell.box(at, -6.81, 78 + side * 6.95, 0.62, 6.2, 0.31, "TunnelRib", far=False)
            cell.box(at, -4.12, 78 + side * 6.72, 1.75, 0.12, 0.23, "WarmLight", far=False)
        cell.box(at, -3.83, 78, 0.62, 0.31, 14.0, "TunnelRib", far=False)
    approach = (128, start) if west_side else (start, 128)
    a, b = approach
    cell.box((a + b) * 0.5, 0.016, 78, b - a, 0.03, 8.4, "Road")
    for at in (west - 1.8, east + 1.8):
        for side in (-1, 1):
            cell.box(at, 1.28, 78 + side * 7.12, 0.37, 2.56, 0.37, "Stone", solid=True)
            cell.box(at, 2.44, 78 + side * 7.12, 0.43, 0.26, 0.43, "WarmLight")
    cell.box(start, 0.021, 78, 1.17, 0.03, 12.55, "Paint", far=False)


def build_cell(x, z):
    old_sector = FIRST <= x <= LAST and FIRST <= z <= LAST
    zone = ZONE_ROWS[z - FIRST][x - FIRST] if old_sector else districts.region_at(x, z, GENERATION["outer_region_count"])
    cell = Cell(x, z, zone)
    cell.roundabout = (x, z) == (WEST, 2)
    rng = random.Random((2719 if old_sector else GENERATION["seed"]) + (x + 2) * 71 + (z + 2) * 587)
    floor_plan(cell)
    roads(cell)
    if old_sector:
        {"city": downtown, "park": park, "airbase": airbase, "docks": docks}[cell.zone](cell, rng)
    else:
        districts.build_district(cell, rng, GENERATION, canal=x == WEST, beside_canal=x == WEST + 1)
    furnish(cell, rng)
    if (x, z) in NAV_ROWS:
        colony(cell)
    return cell


class Geometry:
    def __init__(self):
        self.vertices = []
        self.faces = []
        self.face_mats = []

    def add(self, vertices, faces, mat):
        start = len(self.vertices)
        self.vertices.extend((x, -z, y) for x, y, z in vertices)
        self.faces.extend(tuple(start + index for index in face) for face in faces)
        self.face_mats.extend([mat] * len(faces))

    def add_box(self, block):
        x, y, z = block.center
        w, h, d = (value * 0.5 for value in block.size)
        c, s = math.cos(block.angle), math.sin(block.angle)
        corners = [(-w, -h, -d), (w, -h, -d), (w, h, -d), (-w, h, -d),
                   (-w, -h, d), (w, -h, d), (w, h, d), (-w, h, d)]
        vertices = [(x + px * c - py * s, y + px * s + py * c, z + pz) for px, py, pz in corners]
        if block.yaw:
            c, s = math.cos(block.yaw), math.sin(block.yaw)
            vertices = [(x + (px - x) * c + (pz - z) * s, py, z - (px - x) * s + (pz - z) * c)
                        for px, py, pz in vertices]
        faces = [(3, 2, 1, 0), (4, 5, 6, 7), (0, 1, 5, 4),
                 (3, 7, 6, 2), (0, 4, 7, 3), (1, 2, 6, 5)]
        self.add(vertices, faces, block.mat)

    def facade_glass(self, block):
        x, y, z = block.center
        w, h, d = (value * .5 for value in block.size)
        if w < d:
            vertices = [(x + side * w, y + dy, z + dz)
                        for side in (-1, 1) for dy, dz in ((-h, d), (-h, -d), (h, -d), (h, d))]
        else:
            vertices = [(x + dx, y + dy, z + side * d)
                        for side in (-1, 1) for dx, dy in ((-w, -h), (w, -h), (w, h), (-w, h))]
        self.add(vertices, [(3, 2, 1, 0), (4, 5, 6, 7)], block.mat)

    def gabled_roof(self, x, y, z, w, h, d, mat):
        vertices = [(x - w / 2, y, z - d / 2), (x + w / 2, y, z - d / 2), (x, y + h, z - d / 2),
                    (x - w / 2, y, z + d / 2), (x + w / 2, y, z + d / 2), (x, y + h, z + d / 2)]
        self.add(vertices, [(2, 1, 0), (3, 4, 5), (0, 1, 4, 3), (1, 2, 5, 4), (0, 3, 5, 2)], mat)

    def hillside(self, low, high, z, half_depth, height, mat):
        # Close the volume beneath the driveable ramp.
        a, b = min(low, high), max(low, high)
        left, right = (0.04, height) if low < high else (height, 0.04)
        vertices = [(a, -.06, z - half_depth), (b, -.06, z - half_depth),
                    (b, right, z - half_depth), (a, left, z - half_depth),
                    (a, -.06, z + half_depth), (b, -.06, z + half_depth),
                    (b, right, z + half_depth), (a, left, z + half_depth)]
        self.add(vertices, [(3, 2, 1, 0), (4, 5, 6, 7), (0, 1, 5, 4),
                            (3, 7, 6, 2), (0, 4, 7, 3), (1, 2, 6, 5)], mat)

    def conical(self, x, y, z, radius, height, tip, count, mat):
        corners = [(x + math.cos(math.tau * i / count) * ring, y + offset,
                    z + math.sin(math.tau * i / count) * ring)
                   for ring, offset in ((radius, 0.0), (tip, height)) for i in range(count)]
        faces = [tuple(range(count)), tuple(reversed(range(count, 2 * count)))]
        for i in range(count):
            following = (i + 1) % count
            faces.append((i, i + count, following + count, following))
        self.add(corners, faces, mat)

    def branch(self, p0, p1, r0, r1, sides, mat):
        x0, y0, z0 = p0
        x1, y1, z1 = p1
        dx, dy, dz = x1 - x0, y1 - y0, z1 - z0
        length = math.sqrt(dx * dx + dy * dy + dz * dz)
        if length < 1e-4:
            return
        ux, uy, uz = dx / length, dy / length, dz / length
        rx, ry, rz = (1.0, 0.0, 0.0) if abs(uy) > 0.9 else (0.0, 1.0, 0.0)
        # bx = u x ref
        bx, by, bz = uy * rz - uz * ry, uz * rx - ux * rz, ux * ry - uy * rx
        bl = math.sqrt(bx * bx + by * by + bz * bz) or 1.0
        bx, by, bz = bx / bl, by / bl, bz / bl
        nx, ny, nz = by * uz - bz * uy, bz * ux - bx * uz, bx * uy - by * ux
        verts = []
        for c, rad in (((x0, y0, z0), r0), ((x1, y1, z1), r1)):
            for i in range(sides):
                a = math.tau * i / sides
                ca, sa = math.cos(a) * rad, math.sin(a) * rad
                verts.append((c[0] + bx * ca + nx * sa, c[1] + by * ca + ny * sa, c[2] + bz * ca + nz * sa))
        faces = [tuple(range(sides)), tuple(reversed(range(sides, 2 * sides)))]
        for i in range(sides):
            j = (i + 1) % sides
            faces.append((i, i + sides, j + sides, j))
        self.add(verts, faces, mat)

    def puff(self, cx, cy, cz, rx, ry, rz, mat, seed=0.0):
        # Geodesic icosahedron (12 verts, 20 crisp faceted triangles) with organic jitter.
        phi = (1.0 + math.sqrt(5.0)) * 0.5
        raw = [
            (-1, phi, 0), (1, phi, 0), (-1, -phi, 0), (1, -phi, 0),
            (0, -1, phi), (0, 1, phi), (0, -1, -phi), (0, 1, -phi),
            (phi, 0, -1), (phi, 0, 1), (-phi, 0, -1), (-phi, 0, 1),
        ]
        norm = math.sqrt(1.0 + phi * phi)
        verts = []
        for idx, (vx, vy, vz) in enumerate(raw):
            n = 1.0 + 0.11 * math.sin(seed * 3.7 + idx * 1.9)
            verts.append((cx + (vx / norm) * rx * n, cy + (vy / norm) * ry * n, cz + (vz / norm) * rz * n))
        faces = [
            (0, 11, 5), (0, 5, 1), (0, 1, 7), (0, 7, 10), (0, 10, 11),
            (1, 5, 9), (5, 11, 4), (11, 10, 2), (10, 7, 6), (7, 1, 8),
            (3, 9, 4), (3, 4, 2), (3, 2, 6), (3, 6, 8), (3, 8, 9),
            (4, 9, 5), (2, 4, 11), (6, 2, 10), (8, 6, 7), (9, 8, 1),
        ]
        self.add(verts, faces, mat)

    def leaf_tier(self, cx, cy, cz, rx, ry, rz, sides, mat, seed=0.0):
        # Layered broadleaf crown with scalloped drooping leaf points along the bottom edge.
        verts = [(cx, cy + ry, cz)]
        for ring_y, scale_r, droop in ((0.42, 0.72, 0.0), (-0.18, 1.0, 0.14), (-0.62, 0.74, 0.0)):
            for k in range(sides):
                a = math.tau * k / sides + seed
                scallop = 1.0 + (0.14 if k % 2 == 0 else -0.06)
                y_off = ring_y * ry - (droop * ry if k % 2 == 0 else 0.0)
                verts.append((cx + rx * scale_r * scallop * math.cos(a),
                              cy + y_off,
                              cz + rz * scale_r * scallop * math.sin(a)))
        verts.append((cx, cy - ry * 0.72, cz))
        bot_idx = len(verts) - 1
        faces = []
        for k in range(sides):
            nxt = (k + 1) % sides
            faces.append((0, 1 + nxt, 1 + k))
            for band in range(2):
                r0 = 1 + band * sides
                r1 = r0 + sides
                faces.append((r0 + k, r0 + nxt, r1 + nxt, r1 + k))
            faces.append((bot_idx, 1 + 2 * sides + k, 1 + 2 * sides + nxt))
        self.add(verts, faces, mat)

    def make_mesh(self, name, batch_palette=False):
        if not self.faces:
            return
        mesh = bpy.data.meshes.new(name)
        mesh.from_pydata(self.vertices, [], self.faces)
        if batch_palette:
            mesh.update()
            mesh.uv_layers.new(name="SurfaceUV")
            mesh.uv_layers.new(name="MaterialTile")
            mesh.color_attributes.new(name="FacadeColor", type="BYTE_COLOR", domain="CORNER")
            texture_uv = mesh.uv_layers["SurfaceUV"].uv
            tile_uv = mesh.uv_layers["MaterialTile"].uv
            colors = mesh.color_attributes["FacadeColor"]
            shader_slots = {}
            for polygon, key in zip(mesh.polygons, self.face_mats):
                source = material(key)
                shader = source.node_tree.nodes.get("Principled BSDF")
                _, _, roughness = PALETTE[key]
                if shader.inputs["Emission Strength"].default_value > 0 or key in ("Water", "WaterEdge", "WindowWarm", "WindowCool"):
                    slot = key
                else:
                    slot = "FacadePaint" if roughness >= .57 else ("FacadeGlass" if roughness < .37 else "FacadeMetal")
                if slot not in shader_slots:
                    shader_slots[slot] = len(mesh.materials)
                    if slot == key:
                        mesh.materials.append(source)
                    else:
                        batch = bpy.data.materials.get(slot)
                        if batch is None:
                            batch = bpy.data.materials.new(slot)
                            batch.use_nodes = True
                            target = batch.node_tree.nodes.get("Principled BSDF")
                            target.inputs["Base Color"].default_value = (1, 1, 1, 1)
                            target.inputs["Roughness"].default_value = {"FacadePaint": .80, "FacadeGlass": .30, "FacadeMetal": .48}[slot]
                            target.inputs["Metallic"].default_value = 0.0 if slot == "FacadePaint" else .20
                            attribute = batch.node_tree.nodes.new("ShaderNodeVertexColor")
                            attribute.layer_name = "FacadeColor"
                            batch.node_tree.links.new(attribute.outputs["Color"], target.inputs["Base Color"])
                        mesh.materials.append(batch)
                polygon.material_index = shader_slots[slot]
                tint = source.diffuse_color if slot != key else (1, 1, 1, 1)
                normal = polygon.normal
                axes = (0, 1) if abs(normal.z) > .48 else ((0, 2) if abs(normal.y) > abs(normal.x) else (1, 2))
                tile, repeat = SURFACE_TILES.get(key, (0, 4.0) if slot == "FacadePaint" else (7, 3.6))
                # Lower-facing surfaces and recesses receive a small baked ambient-darkening term.
                shade = .90 + .10 * max(0.0, normal.z) if slot != key else 1.0
                for corner in polygon.loop_indices:
                    point = mesh.vertices[mesh.loops[corner].vertex_index].co
                    texture_uv[corner].vector = (point[axes[0]] / repeat, point[axes[1]] / repeat)
                    tile_uv[corner].vector = ((tile % 4 + .5) / 4, 1 - (tile // 4 + .5) / 2)
                    colors.data[corner].color = (*[channel * shade for channel in tint[:3]], 1.0)
        else:
            slots = list(dict.fromkeys(self.face_mats))
            for key in slots:
                mesh.materials.append(material(key))
            for polygon, key in zip(mesh.polygons, self.face_mats):
                polygon.material_index = slots.index(key)
        mesh.update()
        obj = bpy.data.objects.new(name, mesh)
        bpy.context.collection.objects.link(obj)


def clear_blender():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def write_glb(name):
    bpy.ops.export_scene.gltf(filepath=str(MODELS / f"{name}.glb"), export_format="GLB",
                             export_materials="EXPORT", export_animations=False, export_yup=True)


def render_sector(cell, proxy):
    clear_blender()
    model = Geometry()
    for block in cell.blocks:
        if block.render and (not proxy or block.far):
            if block.mat in ("GlassFront", "GlassGold", "GlazedTeal") and min(block.size[0], block.size[2]) <= .11:
                model.facade_glass(block)
            else:
                model.add_box(block)
    for roof in cell.roofs:
        model.gabled_roof(*roof)
    for slope in cell.slopes:
        model.hillside(*slope)
    for x, y, z, radius, height, mat in cell.disks:
        model.conical(x, y, z, radius, height, radius, 32, mat)
    model.make_mesh("ProxyGeometry" if proxy else "DetailedGeometry", batch_palette=True)
    write_glb(cell.name + ("_proxy" if proxy else ""))


def render_props():
    clear_blender()
    # Variant 1: Urban Broadleaf (root buttresses, curved trunk, forked boughs, tiered scalloped leaf crowns).
    broad = Geometry()
    for a_idx in range(4):
        ang = a_idx * math.tau / 4.0 + 0.3
        broad.branch((math.cos(ang) * 0.40, 0.02, math.sin(ang) * 0.40), (0.0, 0.55, 0.0), 0.14, 0.18, 6, "TreeBark")
    broad.branch((0.0, 0.0, 0.0), (0.08, 1.65, -0.04), 0.28, 0.20, 9, "TreeBark")
    broad.branch((0.08, 1.65, -0.04), (-0.04, 3.25, 0.06), 0.20, 0.13, 8, "TreeBark")
    for bx, by, bz, r0, r1 in (
        (-0.95, 3.75, 0.42, 0.12, 0.05),
        (1.05, 3.85, -0.32, 0.12, 0.05),
        (0.18, 4.15, 0.92, 0.10, 0.04),
        (-0.22, 4.45, -0.78, 0.10, 0.04),
    ):
        broad.branch((0.02, 2.75, 0.02), (bx, by, bz), r0, r1, 7, "TreeBark")
    broad.leaf_tier(-0.98, 3.85, 0.45, 1.48, 0.85, 1.42, 10, "FoliageDeep", 0.2)
    broad.leaf_tier(1.08, 3.95, -0.35, 1.46, 0.85, 1.38, 10, "FoliageDeep", 1.1)
    broad.leaf_tier(0.22, 4.30, 0.92, 1.35, 0.82, 1.35, 10, "FoliageMid", 2.0)
    broad.leaf_tier(-0.20, 4.55, -0.72, 1.32, 0.82, 1.28, 10, "FoliageMid", 2.8)
    broad.leaf_tier(0.0, 5.25, 0.05, 1.55, 0.95, 1.52, 10, "FoliageLight", 0.6)
    broad.make_mesh("TreeBroad")

    # Variant 2: Full Park Shade Oak (wide split trunk, forked boughs, faceted geodesic canopy puffs).
    oak = Geometry()
    for a_idx in range(4):
        ang = a_idx * math.tau / 4.0 + 0.7
        oak.branch((math.cos(ang) * 0.46, 0.02, math.sin(ang) * 0.46), (0.0, 0.62, 0.0), 0.16, 0.22, 6, "TreeBark")
    oak.branch((0.0, 0.0, 0.0), (0.0, 1.95, 0.0), 0.32, 0.24, 9, "TreeBark")
    oak.branch((0.0, 1.90, 0.0), (-0.75, 3.35, 0.35), 0.18, 0.09, 7, "TreeBark")
    oak.branch((0.0, 1.90, 0.0), (0.80, 3.45, -0.25), 0.18, 0.09, 7, "TreeBark")
    oak.branch((0.0, 2.05, 0.0), (0.10, 3.70, 0.78), 0.15, 0.08, 7, "TreeBark")
    oak.branch((-0.75, 3.35, 0.35), (-1.55, 4.10, 0.65), 0.09, 0.04, 6, "TreeBark")
    oak.branch((0.80, 3.45, -0.25), (1.60, 4.15, -0.55), 0.09, 0.04, 6, "TreeBark")
    oak.branch((0.10, 3.70, 0.78), (0.15, 4.85, 0.15), 0.09, 0.04, 6, "TreeBark")
    for px, py, pz, rx, ry, rz, shade, sd in (
        (-1.55, 4.10, 0.68, 1.15, 0.92, 1.10, "FoliageDeep", 1.1),
        (1.62, 4.18, -0.52, 1.18, 0.94, 1.12, "FoliageDeep", 2.3),
        (-0.35, 3.85, -1.15, 1.12, 0.88, 1.08, "FoliageDeep", 3.4),
        (0.25, 3.92, 1.25, 1.15, 0.90, 1.10, "FoliageDeep", 4.1),
        (-0.85, 4.85, 0.15, 1.25, 1.05, 1.20, "FoliageMid", 0.5),
        (0.85, 4.92, 0.10, 1.22, 1.02, 1.18, "FoliageMid", 1.8),
        (0.05, 4.65, -0.78, 1.12, 0.96, 1.08, "FoliageMid", 2.9),
        (0.10, 4.72, 0.85, 1.10, 0.95, 1.10, "FoliageMid", 3.7),
        (0.05, 5.65, 0.05, 1.28, 1.08, 1.24, "FoliageLight", 0.9),
        (-0.68, 5.42, -0.22, 0.95, 0.86, 0.95, "FoliageLight", 4.5),
        (0.72, 5.48, 0.24, 0.95, 0.86, 0.95, "FoliageLight", 5.2),
    ):
        oak.puff(px, py, pz, rx, ry, rz, shade, sd)
    oak.make_mesh("TreeOak")

    # Variant 3: Tall Boulevard Tree (slender branching trunk, airy multi-level sprays).
    tall = Geometry()
    tall.branch((0.0, 0.0, 0.0), (0.06, 2.20, 0.02), 0.24, 0.15, 8, "TreeBark")
    tall.branch((0.06, 2.20, 0.02), (-0.05, 4.45, -0.04), 0.15, 0.09, 7, "TreeBark")
    tall.branch((-0.05, 4.45, -0.04), (0.04, 5.95, 0.02), 0.09, 0.04, 6, "TreeBark")
    for p0, p1, shade, sd in (
        ((0.04, 2.55, 0.01), (-0.98, 3.65, 0.45), "FoliageDeep", 0.4),
        ((0.03, 2.95, 0.01), (1.02, 4.05, -0.35), "FoliageDeep", 1.7),
        ((-0.02, 3.85, -0.02), (-0.88, 4.95, -0.62), "FoliageMid", 2.6),
        ((-0.03, 4.15, -0.03), (0.85, 5.15, 0.65), "FoliageMid", 3.2),
        ((0.00, 4.95, 0.00), (-0.52, 5.85, 0.42), "FoliageLight", 4.0),
        ((0.04, 5.65, 0.02), (0.08, 6.45, -0.05), "FoliageLight", 5.1),
    ):
        tall.branch(p0, p1, 0.08, 0.035, 6, "TreeBark")
        tall.leaf_tier(p1[0], p1[1] + 0.18, p1[2], 1.12, 0.58, 1.08, 9, shade, sd)
    tall.make_mesh("TreeTall")
    write_glb("park_tree")

    clear_blender()
    grass = Geometry()
    for x, z, height, tilt in ((0, 0, 0.73, 0.21), (-0.2, 0.17, 0.55, -0.18),
                                (0.14, -0.19, 0.68, 0.12), (0.2, 0.23, 0.44, 0.18)):
        leaf = [(x - 0.12, 0, z), (x + 0.12, 0, z), (x + tilt, height, z + 0.13)]
        grass.add(leaf, [(0, 1, 2), (2, 1, 0)], "LeafLight")
        grass.add([(p[2], p[1], p[0]) for p in leaf], [(0, 1, 2), (2, 1, 0)], "Grass")
    grass.make_mesh("Grass")
    write_glb("park_grass")

    clear_blender()
    pole = Geometry()
    pole.conical(0, 0, 0, 0.25, 0.34, 0.14, 8, "MetalBlue")
    pole.conical(0, 0.34, 0, 0.14, 5.35, 0.08, 8, "BlackSteel")
    pole.add_box(Block((0, 5.66, -0.89), (0.15, 0.14, 1.8), "BlackSteel"))
    pole.add_box(Block((0, 5.61, -1.92), (0.52, 0.27, 0.62), "MetalBlue"))
    pole.make_mesh("LampPole")
    cap = Geometry()
    cap.add_box(Block((0, 5.463, -1.92), (0.36, 0.034, 0.47), "WarmLight"))
    cap.make_mesh("LampLens")
    write_glb("streetlamp")

    clear_blender()
    beacon = Geometry()
    beacon.conical(0, 0, 0, 2.55, 0.11, 2.55, 30, "BlackSteel")
    beacon.conical(0, 0.11, 0, 2.32, 0.11, 2.32, 30, "MetalBlue")
    for n in range(8):
        angle = n * math.tau / 8.0
        beacon.add_box(Block((1.91 * math.cos(angle), 0.23, 1.91 * math.sin(angle)),
                             (0.34, 0.034, 0.36), "WarmLight"))
    beacon.make_mesh("TravelPad")
    write_glb("travel_pad")


def render_regional_vegetation():
    clear_blender()
    pine = Geometry()
    pine.branch((0, 0, 0), (0, 6.7, 0), .26, .052, 7, "TreeBark")
    for y, r, h, shade in ((2.55, 1.53, 2.15, "FoliageDeep"), (3.65, 1.31, 2.14, "FoliageMid"),
                            (4.66, 1.01, 2.05, "FoliageDeep"), (5.67, .67, 1.68, "FoliageMid")):
        pine.conical(0, y, 0, r, h, .03, 8, shade)
    pine.make_mesh("TreePine")
    palm = Geometry()
    palm.branch((0, 0, 0), (.13, 2.72, .04), .24, .19, 7, "TreeBark")
    palm.branch((.13, 2.72, .04), (.45, 5.22, .16), .19, .1, 7, "Wood")
    for index in range(7):
        angle = math.tau * index / 7
        dx, dz = math.cos(angle), math.sin(angle)
        cx, cz = .45, .16
        verts = [(cx, 5.20, cz), (cx + dx * .99 - dz * .37, 5.64, cz + dz * .99 + dx * .37),
                 (cx + dx * 2.25, 4.7, cz + dz * 2.25),
                 (cx + dx * .99 + dz * .37, 5.64, cz + dz * .99 - dx * .37),
                 (cx + dx * 1.10, 5.83, cz + dz * 1.10)]
        palm.add(verts, [(0, 1, 4), (1, 2, 4), (2, 3, 4), (3, 0, 4)],
                 "FoliageLight" if index % 3 == 0 else "FoliageMid")
    palm.make_mesh("TreePalm")
    write_glb("regional_trees")


def vector(values):
    return "Vector3(" + ", ".join(f"{value:.5f}" for value in values) + ")"


def packed(values, kind):
    return f"Packed{kind}Array(" + ", ".join(str(round(value, 5)) for value in values) + ")"


def flatten(values):
    return (value for item in values for value in item)


def write_sector(cell, proxy):
    stem = cell.name + ("_proxy" if proxy else "")
    model = f'res://assets/models/world/{stem}.glb'
    header = [f'[ext_resource type="PackedScene" path="{model}" id="1"]']
    resources = []
    root = f'[node name="{stem}" type="Node3D"]'
    nodes = ['[node name="Geometry" parent="." instance=ExtResource("1")]']
    if not proxy:
        header.append('[ext_resource type="Script" path="res://src/world/open_world/world_chunk.gd" id="2"]')
        root += '\nscript = ExtResource("2")'
        root += '\ntree_layout = ' + packed(flatten(cell.trees), "Vector4")
        root += '\ngrass_layout = ' + packed(flatten(cell.grass), "Vector4")
        root += '\nlamp_layout = ' + packed(flatten(cell.lamps), "Vector4")
        if cell.zone in districts.REGIONS:
            root += f'\nvegetation_profile = &"{cell.zone}"'
        for index, (x, y, z, front, title) in enumerate(cell.signs):
            nodes.append(f'[node name="ShopSign{index}" type="Label3D" parent="."]\n'
                         f'position = {vector((x, y, z))}\nrotation = Vector3(0, {0 if front > 0 else math.pi}, 0)\n'
                         f'text = "{title}"\nfont_size = 44\npixel_size = 0.011\noutline_size = 8\n'
                         'modulate = Color(0.98, 0.92, 0.7, 1)\nvisibility_range_end = 58.0')
        nodes.append('[node name="Collision" type="Node3D" parent="."]')
        batched = True
        if batched:
            nodes.extend((
                '[node name="GroundProps" type="StaticBody3D" parent="Collision"]\ncollision_mask = 0',
                '[node name="Climbable" type="StaticBody3D" parent="Collision" groups=["climb_surface"]]\ncollision_mask = 0',
            ))
        for index, box in enumerate(box for box in cell.blocks if box.solid):
            shape = f'C{index}'
            resources.append(f'[sub_resource type="BoxShape3D" id="{shape}"]\nsize = {vector(box.size)}')
            group = ' groups=["climb_surface"]' if box.climb else ''
            path = f'Collision/{shape}'
            transform_lines = f'position = {vector(box.center)}\nrotation = {vector((0, box.yaw, box.angle))}'
            if batched:
                path = "Collision/" + ("Climbable" if box.climb else "GroundProps")
                nodes.append(f'[node name="{shape}" type="CollisionShape3D" parent="{path}"]\n'
                             f'{transform_lines}\nshape = SubResource("{shape}")')
            else:
                nodes.append(f'[node name="{shape}" type="StaticBody3D" parent="Collision"{group}]\n'
                             f'{transform_lines}\ncollision_mask = 0')
                nodes.append(f'[node name="Shape" type="CollisionShape3D" parent="{path}"]\nshape = SubResource("{shape}")')
            if box.occluder:
                occluder = f'O{index}'
                resources.append(f'[sub_resource type="BoxOccluder3D" id="{occluder}"]\nsize = '
                                 + vector(tuple(value * 0.96 for value in box.size)))
                nodes.append(f'[node name="{occluder}" type="OccluderInstance3D" parent="{path}"]\n'
                             + (transform_lines + '\n' if batched else '')
                             + f'occluder = SubResource("{occluder}")')
        if (cell.x, cell.z) in NAV_ROWS:
            for i, at in enumerate((215, 234, 251) if cell.x == -1 else (8, 26, 46)):
                nodes.append(f'[node name="ColonyLight{i}" type="OmniLight3D" parent="."]\n'
                             f'position = Vector3({at}, -4.6, 78)\n'
                             'light_color = Color(1, 0.7, 0.43, 1)\nlight_energy = 2.8\nomni_range = 17.0')
            if cell.x == 0:
                nodes.append('[node name="ChamberLight" type="OmniLight3D" parent="."]\n'
                             'position = Vector3(25.5, -4.6, 95.5)\n'
                             'light_color = Color(1, 0.72, 0.43, 1)\nlight_energy = 3.1\nomni_range = 19.0')
        if cell.zone == "city":
            header.append('[ext_resource type="PackedScene" path="res://src/world/open_world/plaza_breakable.tscn" id="4"]')
            nodes.append('[node name="BreakableCrate" parent="." instance=ExtResource("4")]\n'
                         f'position = Vector3(125, 0.46, 137)\npersistence_id = &"{cell.name}_utility_case"')
            nodes.append('[node name="ServiceCrate" parent="." instance=ExtResource("4")]\n'
                         f'position = Vector3(137, 0.50, 112)\npersistence_id = &"{cell.name}_service_case"')
        if (cell.x, cell.z) == (0, 0):
            header.append('[ext_resource type="PackedScene" path="res://src/world/training/cargo_crate.tscn" id="3"]')
            for i, (x, z) in enumerate(((149, 172), (147, 148), (179, 152))):
                nodes.append(f'[node name="PlazaCrate{i}" parent="." instance=ExtResource("3")]\n'
                             f'position = Vector3({x}, 0.47, {z})')
            header.append('[ext_resource type="PackedScene" path="res://src/world/open_world/parked_coupe.tscn" id="5"]')
            nodes.append('[node name="ParkedCoupe" parent="." instance=ExtResource("5")]\n'
                         'position = Vector3(136.1, 0.54, 166)')
    count = 1 + len(header) + len(resources)
    (SCENES / f"{stem}.tscn").write_text("\n\n".join([f"[gd_scene load_steps={count} format=3]",
                                                         "\n".join(header), *resources, root, *nodes]) + "\n")


def write_foundation(cells):
    resources, nodes = [], []
    strips = {}
    for cell in cells:
        for x, y, z, w, h, d in cell.floor:
            left = cell.x * CELL_SIZE + x - w * .5
            strips.setdefault((y, cell.z * CELL_SIZE + z, h, d), []).append((left, left + w))
    def join_spans(spans):
        merged = []
        for low, high in sorted(spans):
            if merged and abs(merged[-1][1] - low) < 0.0001:
                merged[-1] = (merged[-1][0], high)
            else:
                merged.append((low, high))
        return merged

    columns = {}
    for (y, z, h, d), spans in strips.items():
        for left, right in join_spans(spans):
            columns.setdefault(((left + right) * .5, y, right - left, h), []).append((z - d * .5, z + d * .5))
    index = 0
    for (x, y, w, h), spans in columns.items():
        for near, far in join_spans(spans):
            name = f"Ground{index}"
            index += 1
            resources.append(f'[sub_resource type="BoxShape3D" id="{name}"]\nsize = {vector((w, h, far - near))}')
            nodes.append(f'[node name="{name}" type="CollisionShape3D" parent="."]\n'
                         f'position = {vector((x, y, (near + far) * .5))}\nshape = SubResource("{name}")')
    lower = WEST * CELL_SIZE
    upper = (LAST + 1) * CELL_SIZE
    north, south = NORTH * CELL_SIZE, (SOUTH + 1) * CELL_SIZE
    middle = (lower + upper) * 0.5
    length = upper - lower
    for name, center, shape in (
        ("North", (middle, 5, north - 0.75), (length + 2, 25, 1.5)),
        ("South", (middle, 5, south + 0.75), (length + 2, 25, 1.5)),
        ("West", (lower - 0.75, 5, (north + south) * .5), (1.5, 25, south - north + 2)),
        ("East", (upper + 0.75, 5, (north + south) * .5), (1.5, 25, south - north + 2)),
    ):
        resources.append(f'[sub_resource type="BoxShape3D" id="{name}"]\nsize = {vector(shape)}')
        nodes.append(f'[node name="{name}" type="CollisionShape3D" parent="."]\n'
                     f'position = {vector(center)}\nshape = SubResource("{name}")')
    root = '[node name="SurfaceFoundation" type="StaticBody3D"]\ncollision_mask = 0'
    data = [f'[gd_scene load_steps={1 + len(resources)} format=3]', *resources, root, *nodes]
    (WORLD / "surface_foundation.tscn").write_text("\n\n".join(data) + "\n")


def road_network(cells):
    points, edges = [], []
    indices = {}

    def add_path(path):
        identifiers = []
        for point in path:
            if point not in indices:
                indices[point] = len(points)
                points.append(point)
            identifiers.append(indices[point])
        for a, b in zip(identifiers, identifiers[1:]):
            if a != b:
                edges.extend((a, b))

    for cell in cells:
        ox = cell.x * CELL_SIZE
        oz = cell.z * CELL_SIZE
        right = 223 if cell.x == LAST and cell.zone == "docks" else 256
        xs = [0, 67, 128, right] if cell.zone == "city" else [0, 128, right]
        zs = [0, 128, 224, 256] if cell.zone == "city" else [0, 128, 256]
        hole = NAV_ROWS.get((cell.x, cell.z))
        if hole:
            zs.insert(1, 78)
        if cell.routes:
            zs = sorted(set(zs + [path[1][1] for path in cell.routes]))
        if cell.roundabout:
            ring = districts.roundabout_ring()
            add_path([(ox + x, 0, oz + z) for x, z in (*ring, ring[0])])
            add_path([(ox + value, 0, oz + 128) for value in (0, 114)])
            add_path([(ox + value, 0, oz + 128) for value in (142, right)])
            add_path([(ox + 128, 0, oz + value) for value in zs if value < 128] + [(ox + 128, 0, oz + 114)])
            add_path([(ox + 128, 0, oz + 142)] + [(ox + 128, 0, oz + value) for value in zs if value > 128])
        else:
            add_path([(ox + x, 0, oz + 128) for x in xs])
            add_path([(ox + 128, 0, oz + z) for z in zs])
        if cell.zone == "city":
            add_path([(ox + 67, 0, oz + 128), (ox + 67, 0, oz + 224), (ox + 128, 0, oz + 224)])
        for path in cell.routes:
            add_path([(ox + x, 0, oz + z) for x, z in path])
        if hole:
            a, b = hole
            west = cell.x == -1
            corridor = [
                (ox + 128, 0, oz + 78),
                (ox + (a if west else b), 0, oz + 78),
                (ox + (b if west else a), -10, oz + 78),
            ]
            if not west:
                corridor.append((25, -10, oz + 78))
                add_path([(25, -10, oz + 78), (25, -10, oz + 96)])
            corridor.append((0, -10, oz + 78))
            add_path(corridor)
    return points, edges


class Raster:
    def __init__(self):
        self.width, self.height = MAP_WIDTH, MAP_HEIGHT
        self.pixels = bytearray(self.width * self.height * 3)

    @staticmethod
    def channels(hex_color):
        return tuple(int(hex_color[i:i + 2], 16) for i in (0, 2, 4))

    def block(self, x, z, w, d, hex_color):
        left = max(0, round(x))
        top = max(0, round(z))
        right = min(self.width, round(x + w))
        bottom = min(self.height, round(z + d))
        if right <= left or bottom <= top:
            return
        line = bytes(self.channels(hex_color)) * (right - left)
        for row in range(top, bottom):
            start = (row * self.width + left) * 3
            self.pixels[start:start + len(line)] = line

    def write_png(self, path):
        def chunk(key, data):
            return struct.pack(">I", len(data)) + key + data + struct.pack(">I", zlib.crc32(key + data))
        size = self.width
        scanlines = bytes().join(b"\0" + self.pixels[3 * size * row:3 * size * (row + 1)] for row in range(self.height))
        header = struct.pack(">IIBBBBB", size, self.height, 8, 2, 0, 0, 0)
        path.write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) +
                         chunk(b"IDAT", zlib.compress(scanlines, 9)) + chunk(b"IEND", b""))


def paint_atlases(cells):
    surface, below = Raster(), Raster()
    below.block(0, 0, MAP_WIDTH, MAP_HEIGHT, "203039")
    for cell in cells:
        x = (cell.x - WEST) * CELL_SIZE
        z = (cell.z - NORTH) * CELL_SIZE
        surface.block(x, z, 256, 256, GROUND_COLORS[cell.zone])
        below.block(x, z, 256, 1, "34464D")
        below.block(x, z, 1, 256, "34464D")
        for box in cell.blocks:
            bx, by, bz = box.center
            w, h, d = box.size
            color = ""
            if box.map_footprint:
                color = "ADAF9E" if cell.zone != "docks" else "B3A292"
            elif box.mat in ("Road", "Water", "GravelTrack") and (by >= 0 or box.mat == "Water"):
                color = {"Road": "B8B49E", "Water": "446876", "GravelTrack": "9B9479"}[box.mat]
                if box.yaw and abs(box.yaw) > .001:
                    continue
            if color:
                surface.block(x + bx - w / 2, z + bz - d / 2, w, d, color)
        for tx, _, tz, _ in cell.trees:
            surface.block(x + tx - 1, z + tz - 1, 3, 3, "344F43")
        if cell.roundabout:
            for color, radius in (("B8B49E", 18), ("70815E", 10)):
                for dz in range(-radius, radius + 1):
                    dx = int(math.sqrt(radius * radius - dz * dz))
                    surface.block(x + 128 - dx, z + 128 + dz, dx * 2 + 1, 1, color)
        if (cell.x, cell.z) in NAV_ROWS:
            a, b = NAV_ROWS[(cell.x, cell.z)]
            lo, hi = (a, 256) if cell.x == -1 else (0, b)
            below.block(x + lo, z + 68, hi - lo, 20, "755D51")
            below.block(x + lo, z + 74, hi - lo, 8, "B29776")
            below.block(x + a, z + 66, b - a, 24, "856D59")
            below.block(x + a, z + 75, b - a, 6, "C9B091")
            if cell.x == 0:
                below.block(x + 12, z + 84, 27, 22, "755D51")
                below.block(x + 15, z + 84, 21, 18, "8E735D")
    surface.write_png(MAPS / "antboy_surface.png")
    below.write_png(MAPS / "antboy_colony.png")


def color_value(hex_color):
    return "Color(" + ", ".join(f"{n / 255:.5f}" for n in Raster.channels(hex_color)) + ", 1)"


def write_layout(cells):
    points, edges = road_network(cells)
    files = [
        '[ext_resource type="Script" path="res://src/world/open_world/world_layout.gd" id="1"]',
        '[ext_resource type="Script" path="res://src/world/chunk_definition.gd" id="2"]',
        '[ext_resource type="Script" path="res://src/world/open_world/world_landmark.gd" id="3"]',
        '[ext_resource type="Texture2D" path="res://assets/maps/antboy_surface.png" id="4"]',
        '[ext_resource type="Texture2D" path="res://assets/maps/antboy_colony.png" id="5"]',
        '[ext_resource type="Resource" path="res://src/world/open_world/world_generation.tres" id="6"]',
        '[ext_resource type="Script" path="res://src/world/open_world/world_shortcut.gd" id="7"]',
    ]
    resources = []
    shortcuts = []
    for cell in cells:
        path = f'res://src/world/chunks/free_roam/{cell.name}'
        resources.append(f'[sub_resource type="Resource" id="{cell.name}"]\nscript = ExtResource("2")\n'
                         f'coordinate = Vector2i({cell.x}, {cell.z})\nzone_id = &"{cell.zone}"\n'
                         f'detail_scene = "{path}.tscn"\nproxy_scene = "{path}_proxy.tscn"')
        for index, (path, width) in enumerate(cell.shortcuts):
            code = f"shortcut_{cell.name}_{index}"
            shortcuts.append(f'SubResource("{code}")')
            points3d = [(cell.x * CELL_SIZE + x, 0, cell.z * CELL_SIZE + z) for x, z in path]
            midpoint = points3d[len(points3d) // 2]
            resources.append(f'[sub_resource type="Resource" id="{code}"]\nscript = ExtResource("7")\n'
                             f'id = "{code}"\npoints = {packed(flatten(points3d), "Vector3")}\n'
                             f'discovery_point = {vector(midpoint)}\nwidth = {width}')
    for name, zone, title, zone_title, arrival, label, accent in LANDMARKS:
        resources.append(f'[sub_resource type="Resource" id="{name}"]\nscript = ExtResource("3")\n'
                         f'id = &"{name}"\nzone = &"{zone}"\ntitle = "{title}"\nzone_title = "{zone_title}"\n'
                         f'arrival = {vector(arrival)}\nlabel_position = Vector2({label[0]}, {label[1]})\n'
                         f'accent = {color_value(accent)}')
    chunks = ", ".join(f'SubResource("{cell.name}")' for cell in cells)
    landmarks = ", ".join(f'SubResource("{entry[0]}")' for entry in LANDMARKS)
    root = ('[resource]\nscript = ExtResource("1")\n'
            f'bounds = Rect2({WEST * CELL_SIZE}, {NORTH * CELL_SIZE}, {MAP_WIDTH}, {MAP_HEIGHT})\n'
            f'surface_atlas = ExtResource("4")\ncolony_atlas = ExtResource("5")\n'
            f'chunks = Array[ExtResource("2")]([{chunks}])\nlandmarks = Array[ExtResource("3")]([{landmarks}])\n'
            f'road_points = {packed(flatten(points), "Vector3")}\nroad_edges = {packed(edges, "Int32")}\n'
            f'generation = ExtResource("6")\nshortcuts = Array[ExtResource("7")]([{", ".join(shortcuts)}])\n'
            'spawn = Vector3(153, 0.15, 161)')
    data = [f'[gd_resource type="Resource" script_class="WorldLayout" load_steps={1 + len(files) + len(resources)} format=3]',
            "\n".join(files), *resources, root]
    (WORLD / "world_layout.tres").write_text("\n\n".join(data) + "\n")


if __name__ == "__main__":
    for directory in (MODELS, SCENES, MAPS, WORLD):
        directory.mkdir(parents=True, exist_ok=True)
    new_only = "--new-sectors" in sys.argv
    plaza_only = "--civic-plaza" in sys.argv
    sectors_only = plaza_only or "--sectors-only" in sys.argv
    props_only = "--props-only" in sys.argv
    if props_only:
        render_props()
        render_regional_vegetation()
        sys.exit(0)
    cells = [build_cell(0, 0)] if plaza_only else [
        build_cell(x, z) for z in range(NORTH, SOUTH + 1) for x in range(WEST, LAST + 1)
    ]
    for sector in cells:
        if new_only and FIRST <= sector.x <= LAST and FIRST <= sector.z <= LAST:
            continue
        for is_proxy in (False, True):
            render_sector(sector, is_proxy)
            write_sector(sector, is_proxy)
    if sectors_only:
        sys.exit(0)
    if "--vegetation" in sys.argv:
        render_regional_vegetation()
    if not new_only:
        render_props()
        if "--vegetation" not in sys.argv:
            render_regional_vegetation()
    write_foundation(cells)
    paint_atlases(cells)
    write_layout(cells)
