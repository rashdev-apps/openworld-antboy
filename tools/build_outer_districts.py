"""Roads, parcels and surface dressing for the western districts."""

import math
import random
import re

CROSS = 128
CELL = 256
CANAL = (235, 249)
STREETS = (62, 194)
ROUNDABOUT_RADIUS = 14


def roundabout_ring():
    return [(128 + round(ROUNDABOUT_RADIUS * math.cos(n * math.pi / 4), 3),
             128 + round(ROUNDABOUT_RADIUS * math.sin(n * math.pi / 4), 3)) for n in range(8)]

REGIONS = {
    "ridge": ("Marsh", "596A52"),
    "forest": ("ForestSoil", "3F5950"),
    "residential": ("Grass", "78846C"),
    "market": ("ConcreteWarm", "847C6A"),
    "industrial": ("IndustrialSlab", "747B7E"),
    "orchard": ("Grass", "6F8455"),
    "farm": ("FieldSoil", "93805F"),
    "countryside": ("Grass", "718460"),
    "abandoned": ("GravelTrack", "6D675E"),
}

PALETTE = {
    "ForestSoil": ("4E6041", 0.0, 0.93), "RockFace": ("74776D", 0.0, 0.91),
    "FieldSoil": ("826B49", 0.0, 0.94), "CropGreen": ("778D42", 0.0, 0.91),
    "GravelTrack": ("A79A7D", 0.0, 0.91), "MudTrack": ("816D52", 0.0, 0.97),
    "IndustrialSlab": ("85898A", 0.04, 0.84), "SlateRoof": ("54636C", 0.12, 0.73),
    "HouseCream": ("CAB48E", 0.0, 0.87), "HouseSage": ("85977C", 0.0, 0.87),
    "HouseClay": ("A77363", 0.0, 0.84), "Shutter": ("6F7C81", 0.22, 0.62),
    "CanalBank": ("736F5F", 0.0, 0.94), "RailSteel": ("697479", 0.4, 0.42),
    "ParkingPaint": ("DDD8BF", 0.0, 0.85),
}


def settings(root):
    resource = root / "world_generation.tres"
    script = root / "world_generation_settings.gd"
    result = {}
    for line in (*script.read_text().splitlines(), *resource.read_text().splitlines()):
        match = re.search(r"(?:var )?([a-z_]+)(?:: \w+)?\s*=\s*(-?\d+(?:\.\d+)?)$", line)
        if match:
            key, number = match.groups()
            result[key] = float(number) if "." in number else int(number)
    return result


def region_at(x, z, region_count):
    if z <= -2:
        zone = "ridge" if x <= -4 else "forest"
    elif z == -1:
        zone = "ridge" if x == -4 else "forest" if x <= -5 else "residential"
    elif z == 0:
        zone = "market" if x == -3 else "residential" if x == -4 else "orchard"
    elif z == 1:
        zone = "industrial" if x == -3 else "orchard" if x == -4 else "farm"
    elif z == 2:
        zone = "industrial" if x == -3 else "farm"
    else:
        zone = "abandoned" if x <= -3 else "countryside"
    optional = ("residential", "industrial", "forest", "abandoned")
    if zone in optional[max(0, region_count - 5):]:
        return {"residential": "market", "industrial": "market",
                "forest": "ridge", "abandoned": "orchard"}[zone]
    return zone


def _line(cell, a, b, width, material, level=0.033, height=0.044, far=True):
    vx, vz = b[0] - a[0], b[1] - a[1]
    cell.box((a[0] + b[0]) / 2, level, (a[1] + b[1]) / 2,
             math.hypot(vx, vz) + .08, height, width, material,
             yaw=-math.atan2(vz, vx), far=far)


def canal_floor(cell, material):
    left, right = CANAL
    cell.ground_patch(0, 0, left, CELL, material)
    cell.ground_patch(right, 0, CELL, CELL, material)
    cell.ground_patch(left, 0, right, CELL, "CanalBank", top=-1.75)
    cell.box((left + right) / 2, -0.83, 128, right - left, .14, CELL, "Water")
    for z, width, deck in ((128, 22, "CanalBank"), (194, 5.2, "Wood")):
        cell.ground_patch(left, z - width / 2, right, z + width / 2, deck, depth=.33)
        for side in (-1, 1):
            gap = z + side * width * .5
            cell.box((left + right) / 2, .48, gap, right - left + .12, .96, .18,
                     "RailSteel" if z == 128 else "Wood", solid=True, far=False)
    for a, b in ((0, 117), (139, 191.4), (196.6, 256)):
        for x in (left, right):
            cell.box(x, -.53, (a + b) / 2, .55, 1.12, b - a, "CanalBank")
    for z in range(10, 246, 28):
        cell.box(left + 3.4, -.747, z, .54, .017, 8.5, "WaterEdge", far=False)


def _parking(cell, x, z, slots=4):
    cell.box(x, .026, z, slots * 3.1 + 1, .042, 6.1, "IndustrialSlab")
    for n in range(slots + 1):
        cell.box(x + (n - slots / 2) * 3.1, .053, z, .085, .014, 5.3,
                 "ParkingPaint", far=False)


def _building(cell, rng, x, z, front, kind):
    bounds = {
        "house": (9, 14, 9, 12, (1, 2)), "townhouse": (12, 17, 11, 14, (2, 3)),
        "apartment": (17, 25, 13, 18, (3, 4, 5)), "store": (10, 14, 10, 15, (1, 2)),
        "cafe": (11, 15, 10, 14, (1, 2)), "office": (17, 26, 12, 19, (3, 4)),
        "warehouse": (22, 30, 17, 22, (2,)), "factory": (24, 32, 20, 26, (3,)),
        "garage": (14, 23, 13, 18, (1, 2)), "abandoned": (16, 27, 13, 19, (2, 3)),
        "farmhouse": (10, 16, 9, 14, (1, 2)),
    }
    min_w, max_w, min_d, max_d, options = bounds[kind]
    w, d = rng.uniform(min_w, max_w), rng.uniform(min_d, max_d)
    stories = rng.choice(options)
    floor = rng.uniform(2.72, 3.27)
    h = stories * floor
    wall = rng.choice(("HouseCream", "HouseSage", "HouseClay", "ConcreteWarm"))
    if kind in ("warehouse", "factory", "garage", "abandoned"):
        wall = rng.choice(("IndustrialSlab", "Stone", "MetalBlue", "ConcreteWarm"))
    if kind == "office":
        wall = rng.choice(("MetalBlue", "ConcreteWarm"))
    cell.box(x, h * .5, z, w, h, d, wall, solid=True, climb=True, occluder=h > 5, map_footprint=True)
    face = z + front * (d / 2 + .085)
    roof = rng.choice(("RoofRed", "SlateRoof", "CopperRust", "MetalBlue"))
    if kind in ("house", "townhouse", "farmhouse", "warehouse") and rng.random() < .78:
        cell.roofs.append((x, h, z, w + .66, rng.uniform(1.4, 2.8), d + .67, roof))
    else:
        cell.box(x, h + .2, z, w + .54, .4, d + .54, roof, solid=True, climb=True)
        if stories > 1:
            cell.box(x + w * .29, h + .67, z + d * .23, 2.0, .95, 1.6, "MetalDark", far=False)
            cell.box(x - w * .22, h + 1.45, z, .12, 2.25, .12, "RailSteel", far=False)
            cell.box(x - w * .22, h + 2.25, z, 1.8, .095, .14, "RailSteel", far=False)
    storefront = kind in ("store", "cafe")
    shutter = kind in ("garage", "warehouse", "factory")
    entry_width = 4.2 if shutter else 1.6
    entry_height = 3.2 if shutter else 2.32
    cell.box(x, entry_height / 2, face, entry_width, entry_height, .20,
             "Shutter" if shutter else "Wood", far=False)
    cell.box(x, .10, face + front * .73, entry_width + .9, .20, 1.42, "Stone", far=False)
    cols = max(2, int((w - 2) / 4.5))
    for story in range(stories):
        for column in range(cols):
            local_x = (column - (cols - 1) / 2) * (w - 1.5) / cols
            if story == 0 and abs(local_x) < entry_width * .7:
                continue
            if kind == "abandoned" and rng.random() < .58:
                glass = rng.choice(("MetalDark", "Wood"))
            else:
                glass = rng.choice(("GlassStripe", "GlassFront", "GlazedTeal"))
            sill = story * floor + (1.63 if storefront and story == 0 else 1.83)
            pane_w = 2.8 if storefront and story == 0 else rng.uniform(1.26, 2.35)
            cell.box(x + local_x, sill, face, pane_w, rng.uniform(1.17, 1.58), .14, glass, far=False)
            cell.box(x + local_x, sill - .74, face + front * .1, pane_w + .24, .11, .30, "Stone", far=False)
            if story and kind in ("apartment", "townhouse") and (column + story) % 3 == 0:
                cell.box(x + local_x, sill - 1.04, face + front * .66, pane_w + .78, .2, 1.36, "Stone", far=False)
                cell.box(x + local_x, sill - .56, face + front * 1.32, pane_w + .70, .10, .11, "RailSteel", far=False)
        if story:
            cell.box(x, story * floor, face, w, .11, .15, "Stone", far=False)
    if storefront or shutter:
        shade = rng.choice(("AwningCoral", "AwningTeal", "AwningCream"))
        span = w - 1.0 if storefront else min(w - 1.0, 8.0)
        cell.box(x, 3.0 if storefront else 3.83, face + front * .64, span, .25, 1.42,
                 shade if storefront else "MetalDark", far=False)
        signs = {"store": ("GROCER", "SUPPLY", "BAKERY"), "cafe": ("ORCHARD CAFÉ", "THE DEPOT"),
                 "garage": ("AUTO REPAIR", "WEST GARAGE"), "factory": ("WEST WORKS",),
                 "warehouse": ("FREIGHT", "DEPOT")}
        if len(cell.signs) < 8:
            cell.signs.append((x, 3.28 if storefront else 4.13, face + front * 1.38,
                               front, rng.choice(signs[kind])))
    if kind == "cafe":
        for offset in (-3.4, 3.4):
            cell.box(x + offset, .39, face + front * 3.6, .92, .77, .92, "Wood", far=False)
    if kind in ("apartment", "office", "garage", "warehouse", "factory"):
        _parking(cell, x, face + front * 5.25)
    if kind in ("house", "townhouse", "farmhouse"):
        cell.trees.append((x + w * .55 + 2.0, 0, face + front * 2.5, rng.uniform(.5, .74)))
        cell.box(x - w * .5, .37, face + front * 3.4, .14, .75, 5.6, "Wood", far=False)
        cell.box(x - w * .38, .042, face + front * 3.8, w * .38, .10, 3.6, "PaverShade", far=False)


def _parcels(cell, rng, density):
    groups = {
        "residential": ("house", "house", "townhouse", "apartment", "house", "townhouse"),
        "market": ("store", "cafe", "store", "office", "garage", "apartment"),
        "industrial": ("warehouse", "garage", "factory", "warehouse", "factory", "office"),
        "abandoned": ("abandoned", "warehouse", "abandoned", "garage"),
    }
    kinds = groups[cell.zone]
    count = 0
    for lane in STREETS:
        for side in (-1, 1):
            for x in (39, 82, 173, 216):
                kind = kinds[count % len(kinds)]
                count += 1
                if rng.random() > density:
                    continue
                z = lane + side * (29 if kind in ("warehouse", "factory") else 23)
                _building(cell, rng, x + rng.uniform(-1.35, 1.35), z, -side, kind)
        if cell.zone == "market":
            for x in (17, 107, 147, 233):
                cell.box(x, .44, lane + 6.5, 1.44, .88, .72, "ConcreteWarm", far=False)
                cell.box(x, .92, lane + 6.5, 1.32, .24, .66, "FoliageMid", far=False)


def _fields(cell, rng, density):
    for x in (55, 199):
        for z in (39, 218):
            if cell.zone in ("farm", "orchard"):
                cell.box(x, .019, z, 70, .04, 42, "FieldSoil")
                if cell.zone == "orchard":
                    for col in range(-30, 31, 10):
                        for row in (-15, -5, 5, 15):
                            if rng.random() < density * .87:
                                cell.trees.append((x + col + rng.uniform(-.7, .7), 0,
                                                   z + row + rng.uniform(-.7, .7), rng.uniform(.49, .76)))
                else:
                    for row in range(-17, 18, 4):
                        cell.box(x, .095, z + row, 65, .18, 1.45, "CropGreen")
            for side in (-1, 1):
                cell.box(x, .47, z + side * 22, 69, .94, .33, "Stone", far=False)
    if cell.zone == "farm":
        _building(cell, rng, 79, 89, -1, "farmhouse")
        _building(cell, rng, 169, 161, 1, "farmhouse")
    elif cell.zone == "countryside":
        cell.box(79, .019, 52, 49, .032, 25, "FieldSoil")
        _building(cell, rng, 70, 81, -1, "farmhouse")


def _ridge(cell, elevation):
    for x, z in ((50, 43), (199, 218)):
        h = 13 * elevation
        run = 33.0
        pitch = math.atan2(h, run)
        length = math.hypot(h, run)
        for side in (-1, 1):
            cell.box(x + side * (12 + run / 2), h * .5 - .18, z, length, .62, 15, "RockFace",
                     angle=-side * pitch, solid=True, render=False)
            cell.slopes.append((x + side * (12 + run), x + side * 12, z, 7.5, h + .105, "RockFace"))
        cell.box(x, h - .25, z, 24, .68, 18, "Marsh", solid=True)
        cell.box(x, (h - .59) * .5, z, 24, h - .59, 18, "RockFace", solid=True, climb=True)
        for step in range(3):
            cell.box(x, h * (step + .5) / 3, z - 8.5, 21 - step * 3, h / 3, 2.6,
                     "RockFace", solid=True)
    # A walkable cut with real clearance under the stone span.
    for x in (62, 87):
        cell.box(x, 3.6, 174, 13, 7.2, 21, "RockFace", solid=True)
    cell.box(74.5, 6.3, 174, 13.4, 1.8, 21, "RockFace", solid=True)
    for z in (163.6, 184.4):
        cell.box(74.5, 5.15, z, 12.7, .55, .4, "Tunnel", far=False)


def _vegetation(cell, rng, density):
    for side in (-1, 1):
        for at in range(24, 236, 25):
            if abs(at - 128) < 22 or abs(at - 62) < 15 or abs(at - 194) < 15:
                continue
            if rng.random() <= density * .74:
                cell.trees.append((128 + side * 12.2, 0, at, rng.uniform(.82, 1.27)))
    if cell.zone not in ("ridge", "forest", "countryside", "orchard", "farm"):
        return
    for quadrant in ((45, 48), (201, 48), (45, 212), (201, 212)):
        x, z = quadrant
        count = int((23 if cell.zone == "forest" else 12) * density)
        for n in range(count):
            tx, tz = x + rng.uniform(-26, 23), z + rng.uniform(-20, 21)
            if any(abs(tz - lane) < 8 for lane in STREETS):
                continue
            if cell.zone in ("farm", "orchard") and abs(tx - x) < 19:
                continue
            if cell.zone == "ridge" and ((17 < tx < 97 and 29 < tz < 55) or
                                         (151 < tx < 244 and 206 < tz < 232)):
                continue
            if any((tx - px)**2 + (tz - pz)**2 < 13 for px, _, pz, _ in cell.trees):
                continue
            cell.trees.append((tx, 0, tz, rng.uniform(.76, 1.49)))
            for _ in range(2):
                cell.grass.append((tx + rng.uniform(-2.3, 2.3), .02, tz + rng.uniform(-2.3, 2.3),
                                   rng.uniform(.62, 1.43)))
            if n % 6 == 0:
                cell.box(tx - 1.6, .20, tz - .5, 1.10, .40, .66,
                         rng.choice(("Stone", "Wood", "FoliageDeep")), yaw=rng.random(), far=False)


def build_district(cell, rng, cfg, *, canal=False, beside_canal=False):
    urban = cell.zone in ("residential", "market", "industrial", "abandoned")
    extent = 229 if canal else 242
    width = {"market": 9.5, "industrial": 10.0, "residential": 6.8,
             "abandoned": 6.0}.get(cell.zone, 7.0)
    surface = "Road" if urban else "GravelTrack"
    for lane in STREETS:
        start = 0 if beside_canal and lane == 194 else 18
        end = extent if not (canal and lane == 194) else 256
        _line(cell, (start, lane), (min(end, CANAL[0]) if canal else end, lane), width, surface)
        if canal and lane == 194:
            _line(cell, (CANAL[1], lane), (end, lane), 5.2, surface)
        cell.routes.append([(start, lane), (128, lane), (end, lane)])
        if urban and cell.zone != "abandoned":
            for side in (-1, 1):
                _line(cell, (18, lane + side * (width * .5 + 1.1)), (extent, lane + side * (width * .5 + 1.1)),
                      1.9, "Paver", level=.054)
            for x in range(25, extent - 3, 16):
                if abs(x - 128) > 17:
                    cell.box(x, .062, lane, 4.2, .014, .12, "Paint", far=False)
    if urban:
        _parcels(cell, rng, cfg["building_density"])
    if cell.zone == "ridge":
        _ridge(cell, cfg["terrain_elevation"])
    if cell.zone in ("orchard", "farm", "countryside"):
        _fields(cell, rng, min(1.2, cfg["tree_density"]))
    plants = random.Random(cfg["seed"] + cfg["vegetation_seed_offset"] + cell.x * 71 + cell.z * 587)
    _vegetation(cell, plants, min(1.5, cfg["tree_density"]))
    if cell.zone in ("industrial", "abandoned"):
        for z in (108.3, 109.9):
            cell.box(125, .105, z, 213, .10, .12, "RailSteel", far=False)
        for x in range(22, 230, 3):
            if abs(x - 128) > 9:
                cell.box(x, .043, 109.1, .23, .085, 2.35, "Wood", far=False)
    if cell.zone in ("market", "residential", "industrial"):
        _roadside(cell)
    _activity_terrain(cell)
    if rng.random() <= cfg["shortcut_frequency"]:
        width = 4.1 if cell.zone in ("market", "industrial") else 3.25
        if cell.zone == "ridge":
            points = [(74.5, 194), (74.5, 163), (88, 151), (106, 139), (116, 128)]
        else:
            points = [(108, 62), (108, 78), (112, 103), (103, 128)]
        for a, b in zip(points, points[1:]):
            _line(cell, a, b, width, "MudTrack" if not urban else "PaverShade")
        midpoint = points[len(points) // 2]
        cell.shortcuts.append((points, width))
        if urban:
            for dx in (-1, 1):
                cell.box(midpoint[0] + dx * (width * .5 + .15), .53, midpoint[1], .29, 1.06, .29,
                         "HazardYellow", solid=True, far=False)
        for tx, _, tz, _ in cell.trees[:]:
            if any(_distance_to_segment((tx, tz), a, b) < width * .5 + 1.15
                   for a, b in zip(points, points[1:])):
                cell.trees = [entry for entry in cell.trees if (entry[0], entry[2]) != (tx, tz)]


def _distance_to_segment(p, a, b):
    vx, vz = b[0] - a[0], b[1] - a[1]
    t = max(0, min(1, ((p[0] - a[0]) * vx + (p[1] - a[1]) * vz) / (vx * vx + vz * vz)))
    return math.hypot(p[0] - a[0] - vx * t, p[1] - a[1] - vz * t)


def _activity_terrain(cell):
    if (cell.x, cell.z) == (-3, 1):
        _parking(cell, 108, 205, 1)
    if (cell.x, cell.z) == (-4, 0):
        # Low public observation deck with stairs, between the north lots and the main road.
        cell.box(58, 2.42, 104, 23, 4.84, 13, "IndustrialSlab", solid=True, climb=True,
                 occluder=True, map_footprint=True)
        for i in range(12):
            cell.box(44 - i * .90, (12 - i) * .20, 104, .96, (12 - i) * .40, 3.2,
                     "Stone", solid=True)
        cell.box(58, 5.22, 97.7, 22.8, .74, .16, "RailSteel", solid=True, far=False)
    if (cell.x, cell.z) == (-3, 3):
        # One workshop shell with an open entrance and a walkable interior.
        for x in (61, 92):
            cell.box(x, 3.0, 103, .7, 6.0, 23, "IndustrialSlab", solid=True, climb=True)
        cell.box(76.5, 3.0, 91.5, 31, 6.0, .7, "IndustrialSlab", solid=True, climb=True)
        cell.box(76.5, 5.9, 103, 32, .48, 24, "MetalBlue", solid=True, climb=True)
        cell.box(76.5, .14, 103, 30.8, .28, 22.4, "IndustrialSlab", map_footprint=True)
        for x, z in ((64, 96), (89, 111), (66, 109)):
            cell.box(x, .64, z, 1.8, 1.28, 1.55, "Wood", solid=True, far=False)
    if (cell.x, cell.z) == (-4, 2):
        cell.box(128, .10, 95, 26, .20, 30, "GravelTrack")
        cell.box(124, 1.08, 86, 4.40, .44, 9.4, "IndustrialSlab", angle=0, solid=True)
        # A gradual take-off, isolated on the east side of the practice field.
        run, rise = 14.0, 2.85
        for x, y, z, w, d, tilt in ((168, rise * .5, 108, math.hypot(run, rise), 5.8, math.atan2(rise, run)),):
            cell.box(x, y - .19, z, w, .42, d, "IndustrialSlab", angle=tilt, solid=True)
        cell.box(191, .027, 108, 22, .05, 9.0, "GravelTrack")


def _roadside(cell):
    for x in (113.7, 142.5):
        cell.box(x, 1.55, 120.0, .18, 3.1, .18, "MetalDark", far=False)
        cell.box(x, 3.05, 120.0, .39, .75, .32, "MetalDark", far=False)
        for n, light in enumerate(("AwningCoral", "HazardYellow", "SignGreen")):
            cell.box(x, 3.30 - n * .23, 119.82, .18, .16, .07, light, far=False)
    cell.box(144.5, 1.08, 151, 2.1, 2.16, 1.3, "MetalBlue", solid=True, far=False)
    cell.box(144.5, 1.48, 150.33, .34, .30, .08, "HazardYellow", far=False)
    cell.box(109, .47, 209, .54, .94, .58, "MetalDark", far=False)
