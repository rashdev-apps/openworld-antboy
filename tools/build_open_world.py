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

PROJECT = Path(__file__).resolve().parents[1]
MODELS = PROJECT / "assets" / "models" / "world"
SCENES = PROJECT / "src" / "world" / "chunks" / "free_roam"
MAPS = PROJECT / "assets" / "maps"
WORLD = PROJECT / "src" / "world" / "open_world"
CELL_SIZE = 256
FIRST = -2
LAST = 2
MAP_PIXELS = 1280

PALETTE.update({
    "Road": ("303843", 0.02, 0.83), "Sidewalk": ("8E8174", 0.0, 0.85),
    "Paint": ("E7D9AA", 0.02, 0.57), "Marsh": ("607352", 0.0, 0.89),
    "Grass": ("708355", 0.02, 0.84), "Leaf": ("47664B", 0.0, 0.84),
    "LeafLight": ("72905A", 0.0, 0.78), "Wood": ("655145", 0.0, 0.83),
    "GlassFront": ("304F60", 0.23, 0.48), "GlassStripe": ("739A9E", 0.16, 0.55),
    "Stone": ("9D9283", 0.03, 0.82), "Sand": ("A49C80", 0.01, 0.84),
    "ConcreteWarm": ("999482", 0.02, 0.75), "MetalBlue": ("4A626E", 0.23, 0.51),
    "RoofRed": ("9A6654", 0.05, 0.68), "CopperRust": ("9F6650", 0.12, 0.61),
    "CargoGreen": ("5F7465", 0.15, 0.58), "Water": ("547E8E", 0.13, 0.31),
    "WaterEdge": ("7EA3A4", 0.08, 0.39), "Tunnel": ("635D56", 0.0, 0.92),
    "Terracotta": ("976952", 0.0, .86), "Mullion": ("455359", 0.12, .65),
    "GlazedTeal": ("537E87", .17, .49), "GlassGold": ("98895E", .16, .62),
    "Paver": ("AD9C87", 0.0, .91), "PaverShade": ("998C7B", 0.0, .91),
    "TunnelFloor": ("888075", 0.0, 0.85), "TunnelRib": ("9F886F", 0.07, 0.74),
})
ZONE_ROWS = (
    ("park", "airbase", "airbase", "airbase", "airbase"),
    ("park", "city", "city", "city", "airbase"),
    ("park", "park", "city", "city", "docks"),
    ("park", "park", "park", "docks", "docks"),
    ("park", "park", "park", "docks", "docks"),
)
GROUND_COLORS = {"city": "777E7B", "airbase": "71786F", "park": "526A58", "docks": "707873"}
LANDMARKS = (
    ("station", "city", "Civic Plaza", "Downtown", (153, 0.15, 161), (115, -74), "E7BC81"),
    ("airfield", "airbase", "Airfield Gate", "Military Airbase", (128, 0, -359), (227, -410), "DAD09A"),
    ("park_gate", "park", "Garden Gate", "Backyard & Park", (-128, 0, 408), (-299, 295), "B0D69A"),
    ("freight", "docks", "Freight Quay", "Industrial Docks", (640, 0, 408), (555, 282), "94CFDD"),
    ("nest", "colony", "Main Chamber", "Ant Colony", (25, -10, 334), (48, 364), "E6B282"),
)
NAV_ROWS = {(-1, 1): (153, 207), (0, 1): (53, 109)}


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

    @property
    def name(self):
        return f"sector_{self.x + 2}_{self.z + 2}"

    def box(self, x, y, z, w, h, d, mat, **settings):
        self.blocks.append(Block((x, y, z), (w, h, d), mat, **settings))

    def ground_patch(self, x0, z0, x1, z1, mat, depth=0.8):
        if x1 <= x0 or z1 <= z0:
            return
        dimensions = ((x0 + x1) * 0.5, -depth * 0.5, (z0 + z1) * 0.5, x1 - x0, depth, z1 - z0)
        self.box(*dimensions, mat)
        self.floor.append(dimensions)


def floor_plan(cell):
    limit = 223 if cell.x == LAST and cell.zone == "docks" else CELL_SIZE
    mat = {"city": "ConcreteWarm", "park": "Marsh", "airbase": "Sand", "docks": "ConcreteWarm"}[cell.zone]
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
    width = 14
    end = 223 if cell.x == LAST and cell.zone == "docks" else 256
    cell.box(128, 0.008, 128, width, 0.015, 256, "Road")
    cell.box(end * 0.5, 0.014, 128, end, 0.014, width, "Road")
    for side in (-1, 1):
        cell.box(128 + side * 8.3, 0.028, 128, 2.3, 0.045, 256, "Sidewalk")
        cell.box(end * 0.5, 0.039, 128 + side * 8.3, end, 0.038, 2.3, "Sidewalk")
    for at in range(12, 250, 15):
        if abs(at - 128) > 13:
            cell.box(128, 0.026, at, 0.13, 0.01, 6, "Paint", far=False)
            if at < end - 2:
                cell.box(at, 0.027, 128, 6, 0.01, 0.13, "Paint", far=False)
    for side in (-1, 1):
        for offset in (-5.3, -3.55, -1.8, -0.05, 1.7, 3.45, 5.2):
            cell.box(128 + offset, 0.027, 128 + side * 10, 0.48, 0.014, 2.7, "Paint", far=False)
    if cell.zone == "city":
        cell.box(67, 0.009, 176, 7.5, 0.016, 96, "Road")
        cell.box(97.5, 0.014, 224, 61, 0.014, 7.5, "Road")
    positions = (34, 82, 145, 173, 223) if cell.zone == "city" else (56, 146, 198)
    for at in positions:
        cell.lamps.append((119, 0.055, at, -math.pi / 2))
        cell.lamps.append((min(at, end - 8), 0.055, 137, 0))


def skyline_tower(cell, x, z, w, h, d, skin, generation):
    cell.box(x, h * 0.5, z, w, h, d, skin, solid=True, climb=True, map_footprint=True, occluder=True)
    cell.box(x, 1.85, z, w + 0.44, 3.7, d + 0.44, "Terracotta", far=False)
    cell.box(x, h + 0.42, z, w + 0.4, 0.84, d + 0.4, "Mullion", far=False)
    cell.box(x - w * 0.12, h + 1.55, z + 1.03, w * 0.4, 2.3, d * 0.45, "MetalBlue")
    step = 4.8 + generation.uniform(0.0, 1.3)
    for floor in range(1, int(h / step)):
        y = floor * step - 0.65
        if y + 2 > h:
            break
        for side in (-1, 1):
            cell.box(x, y - 1.13, z + side * (d / 2 + .08), w * .9, .22, .34, "Mullion", far=False)
            cell.box(x + side * (w / 2 + .08), y - 1.13, z, .34, .22, d * .87, "Mullion", far=False)
            for bay in range(5):
                lateral = (bay - 2) * .174
                pattern = (floor * 7 + bay * 3 + side + round(x)) % 11
                tint = "GlassGold" if pattern == 1 else ("GlazedTeal" if pattern < 6 else "GlassFront")
                cell.box(x + w * lateral, y, z + side * (d / 2 + .022), w * .153, 2.33, .096, tint, far=False)
                cell.box(x + side * (w / 2 + .022), y, z + d * lateral, .096, 2.33, d * .149, tint, far=False)
    for side in (-1, 1):
        for t in (-.443, -.091, .091, .443):
            cell.box(x + w * t, h * .5, z + side * (d / 2 + .073), .31, h, .15, "Stone", far=False)
        cell.box(x, 3.38, z + side * (d / 2 + .28), w * .74, .27, 1.12, "Mullion", far=False)
        for t in (-.285, -.14, 0.0, .14, .285):
            cell.box(x + w * t, 1.59, z + side * (d / 2 + .23), w * .117, 2.82, .11, "GlassFront", far=False)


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

        cell.box(171, 0.22, 167, 12, 0.42, 11, "Stone", solid=True, map_footprint=True)
        cell.box(171, 0.45, 167, 9.8, 0.14, 8.8, "Water")
        cell.box(171, 1.13, 167, 1.8, 2.25, 1.8, "Stone", solid=True, climb=True)
        for x, z in ((155, 151), (187, 151), (155, 191), (187, 191)):
            cell.box(x, 0.25, z, 6.4, 0.47, 6.4, "Stone", solid=True)
            cell.box(x, 0.51, z, 5.4, 0.12, 5.4, "Grass")
            cell.trees.append((x, 0.56, z, 1.2))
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
    cell = Cell(x, z, ZONE_ROWS[z - FIRST][x - FIRST])
    rng = random.Random(2719 + (x + 2) * 71 + (z + 2) * 587)
    floor_plan(cell)
    roads(cell)
    {"city": downtown, "park": park, "airbase": airbase, "docks": docks}[cell.zone](cell, rng)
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

    def conical(self, x, y, z, radius, height, tip, count, mat):
        corners = [(x + math.cos(math.tau * i / count) * ring, y + offset,
                    z + math.sin(math.tau * i / count) * ring)
                   for ring, offset in ((radius, 0.0), (tip, height)) for i in range(count)]
        faces = [tuple(range(count)), tuple(reversed(range(count, 2 * count)))]
        for i in range(count):
            following = (i + 1) % count
            faces.append((i, i + count, following + count, following))
        self.add(corners, faces, mat)

    def make_mesh(self, name):
        if not self.faces:
            return
        mesh = bpy.data.meshes.new(name)
        mesh.from_pydata(self.vertices, [], self.faces)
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
        if not proxy or block.far:
            if block.mat in ("GlassFront", "GlassGold", "GlazedTeal") and min(block.size[0], block.size[2]) <= .11:
                model.facade_glass(block)
            else:
                model.add_box(block)
    if not proxy:
        for roof in cell.roofs:
            model.gabled_roof(*roof)
    model.make_mesh("ProxyGeometry" if proxy else "DetailedGeometry")
    write_glb(cell.name + ("_proxy" if proxy else ""))


def render_props():
    clear_blender()
    tree = Geometry()
    tree.conical(0, 0, 0, .33, 4.85, .13, 9, "Wood")
    for cx, cy, cz, sx, sy, sz, shade in (
        (0, 4.55, 0, 1.82, 1.72, 1.57, "Leaf"),
        (-1.15, 4.02, .45, 1.37, 1.23, 1.37, "Leaf"),
        (1.27, 4.28, -.4, 1.38, 1.32, 1.22, "Leaf"),
        (.23, 5.32, .28, 1.5, 1.33, 1.39, "LeafLight"),
        (-.46, 5.55, -.32, 1.27, 1.33, 1.15, "Leaf"),
    ):
        corners = []
        sides = 9
        for band, height in enumerate((-.88, -.58, .10, .67, .96)):
            radius = math.sqrt(1.0 - height * height)
            for k in range(sides):
                angle = math.tau * k / sides + band * .17
                uneven = 1.0 + .13 * math.sin(7 * angle + cy * 3)
                corners.append((cx + sx * radius * uneven * math.cos(angle), cy + sy * height,
                                cz + sz * radius * uneven * math.sin(angle)))
        faces = [tuple(range(sides)), tuple(reversed(range(4 * sides, 5 * sides)))]
        for band in range(4):
            for k in range(sides):
                a = band * sides + k
                b = band * sides + (k + 1) % sides
                faces.extend(((a, a + sides, b), (b, a + sides, b + sides)))
        tree.add(corners, faces, shade)
    tree.make_mesh("Tree")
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
        nodes.append('[node name="Collision" type="Node3D" parent="."]')
        for index, box in enumerate(box for box in cell.blocks if box.solid):
            shape = f'C{index}'
            resources.append(f'[sub_resource type="BoxShape3D" id="{shape}"]\nsize = {vector(box.size)}')
            group = ' groups=["climb_surface"]' if box.climb else ''
            path = f'Collision/{shape}'
            nodes.append(f'[node name="{shape}" type="StaticBody3D" parent="Collision"{group}]\n'
                         f'position = {vector(box.center)}\n'
                         f'rotation = {vector((0, 0, box.angle))}\ncollision_mask = 0')
            nodes.append(f'[node name="Shape" type="CollisionShape3D" parent="{path}"]\nshape = SubResource("{shape}")')
            if box.occluder:
                occluder = f'O{index}'
                resources.append(f'[sub_resource type="BoxOccluder3D" id="{occluder}"]\nsize = '
                                 + vector(tuple(value * 0.96 for value in box.size)))
                nodes.append(f'[node name="{occluder}" type="OccluderInstance3D" parent="{path}"]\n'
                             f'occluder = SubResource("{occluder}")')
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
    for cell in cells:
        for i, (x, y, z, w, h, d) in enumerate(cell.floor):
            name = f'{cell.name}_{i}'
            resources.append(f'[sub_resource type="BoxShape3D" id="{name}"]\nsize = {vector((w, h, d))}')
            at = (cell.x * CELL_SIZE + x, y, cell.z * CELL_SIZE + z)
            nodes.append(f'[node name="{name}" type="CollisionShape3D" parent="."]\n'
                         f'position = {vector(at)}\nshape = SubResource("{name}")')
    lower = FIRST * CELL_SIZE
    upper = (LAST + 1) * CELL_SIZE
    middle = (lower + upper) * 0.5
    length = upper - lower
    for name, center, shape in (
        ("North", (middle, 5, lower - 0.75), (length + 2, 25, 1.5)),
        ("South", (middle, 5, upper + 0.75), (length + 2, 25, 1.5)),
        ("West", (lower - 0.75, 5, middle), (1.5, 25, length + 2)),
        ("East", (upper + 0.75, 5, middle), (1.5, 25, length + 2)),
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
        add_path([(ox + x, 0, oz + 128) for x in xs])
        add_path([(ox + 128, 0, oz + z) for z in zs])
        if cell.zone == "city":
            add_path([(ox + 67, 0, oz + 128), (ox + 67, 0, oz + 224), (ox + 128, 0, oz + 224)])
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
    def __init__(self, pixels=MAP_PIXELS):
        self.width = pixels
        self.pixels = bytearray(pixels * pixels * 3)

    @staticmethod
    def channels(hex_color):
        return tuple(int(hex_color[i:i + 2], 16) for i in (0, 2, 4))

    def block(self, x, z, w, d, hex_color):
        left = max(0, round(x))
        top = max(0, round(z))
        right = min(self.width, round(x + w))
        bottom = min(self.width, round(z + d))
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
        scanlines = bytes().join(b"\0" + self.pixels[3 * size * row:3 * size * (row + 1)] for row in range(size))
        header = struct.pack(">IIBBBBB", size, size, 8, 2, 0, 0, 0)
        path.write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) +
                         chunk(b"IDAT", zlib.compress(scanlines, 9)) + chunk(b"IEND", b""))


def paint_atlases(cells):
    surface, below = Raster(), Raster()
    below.block(0, 0, MAP_PIXELS, MAP_PIXELS, "203039")
    for cell in cells:
        x = (cell.x - FIRST) * CELL_SIZE
        z = (cell.z - FIRST) * CELL_SIZE
        surface.block(x, z, 256, 256, GROUND_COLORS[cell.zone])
        below.block(x, z, 256, 1, "34464D")
        below.block(x, z, 1, 256, "34464D")
        for box in cell.blocks:
            bx, by, bz = box.center
            w, h, d = box.size
            color = ""
            if box.map_footprint:
                color = "ADAF9E" if cell.zone != "docks" else "B3A292"
            elif box.mat in ("Road", "Water"):
                color = "B8B49E" if box.mat == "Road" else "446876"
            if color:
                surface.block(x + bx - w / 2, z + bz - d / 2, w, d, color)
        for tx, _, tz, _ in cell.trees:
            surface.block(x + tx - 1, z + tz - 1, 3, 3, "344F43")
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
    ]
    resources = []
    for cell in cells:
        path = f'res://src/world/chunks/free_roam/{cell.name}'
        resources.append(f'[sub_resource type="Resource" id="{cell.name}"]\nscript = ExtResource("2")\n'
                         f'coordinate = Vector2i({cell.x}, {cell.z})\nzone_id = &"{cell.zone}"\n'
                         f'detail_scene = "{path}.tscn"\nproxy_scene = "{path}_proxy.tscn"')
    for name, zone, title, zone_title, arrival, label, accent in LANDMARKS:
        resources.append(f'[sub_resource type="Resource" id="{name}"]\nscript = ExtResource("3")\n'
                         f'id = &"{name}"\nzone = &"{zone}"\ntitle = "{title}"\nzone_title = "{zone_title}"\n'
                         f'arrival = {vector(arrival)}\nlabel_position = Vector2({label[0]}, {label[1]})\n'
                         f'accent = {color_value(accent)}')
    chunks = ", ".join(f'SubResource("{cell.name}")' for cell in cells)
    landmarks = ", ".join(f'SubResource("{entry[0]}")' for entry in LANDMARKS)
    root = ('[resource]\nscript = ExtResource("1")\nbounds = Rect2(-512, -512, 1280, 1280)\n'
            f'surface_atlas = ExtResource("4")\ncolony_atlas = ExtResource("5")\n'
            f'chunks = Array[ExtResource("2")]([{chunks}])\nlandmarks = Array[ExtResource("3")]([{landmarks}])\n'
            f'road_points = {packed(flatten(points), "Vector3")}\nroad_edges = {packed(edges, "Int32")}\n'
            'spawn = Vector3(153, 0.15, 161)')
    data = [f'[gd_resource type="Resource" script_class="WorldLayout" load_steps={1 + len(files) + len(resources)} format=3]',
            "\n".join(files), *resources, root]
    (WORLD / "world_layout.tres").write_text("\n\n".join(data) + "\n")


if __name__ == "__main__":
    for directory in (MODELS, SCENES, MAPS, WORLD):
        directory.mkdir(parents=True, exist_ok=True)
    cells = [build_cell(x, z) for z in range(FIRST, LAST + 1) for x in range(FIRST, LAST + 1)]
    for sector in cells:
        for is_proxy in (False, True):
            render_sector(sector, is_proxy)
            write_sector(sector, is_proxy)
    render_props()
    write_foundation(cells)
    paint_atlases(cells)
    write_layout(cells)
