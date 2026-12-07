"""Generate the low-poly utility truck and delivery van."""

from pathlib import Path
import sys

import bpy

sys.path.insert(0, str(Path(__file__).resolve().parent))
from build_models import PALETTE, batch_children, box, export_model, join_meshes, pivot, tube

PALETTE.update({
    "TrafficPickup": ("436461", 0.26, 0.43),
    "TrafficVan": ("C59A59", 0.14, 0.48),
    "TrafficUtilityTrim": ("2D3640", 0.14, 0.64),
    "TrafficUtilityGlass": ("283D4C", 0.16, 0.30),
    "TrafficUtilityDeck": ("414A4D", 0.13, 0.68),
})


def utility(van, traffic=False):
    root = pivot("DeliveryVan" if van else "UtilityTruck", (0, 0, 0))
    body = "TrafficVan" if van else "TrafficPickup"
    trim = "TrafficUtilityTrim"
    glass = "TrafficUtilityGlass"
    box("Chassis", (0, -.02, .57), (1.84, 4.49, .41), body, root, .11)
    box("FrontBumper", (0, 2.19, .52), (1.96, .28, .24), trim, root, .075)
    box("RearBumper", (0, -2.23, .51), (1.95, .21, .23), trim, root, .049)
    box("Hood", (0, 1.65, .85), (1.83, 1.02, .30), body, root, .072)
    box("Grille", (0, 2.178, .79), (1.16, .067, .26), trim, root, .025)
    for height in (.72, .79, .86):
        box("GrilleSlat", (0, 2.213, height), (1.05, .029, .016), "Steel", root)
    box("Cab", (0, .48, 1.14), (1.67, 1.66, .71), body, root, .078)
    box("Roof", (0, .44, 1.53), (1.76, 1.76, .12), body, root, .052)
    box("Windshield", (0, 1.313, 1.22), (1.40, .028, .39), glass, root, .045)
    box("RearWindow", (0, -.358, 1.22), (1.30, .02, .30), glass, root, .036)
    if van:
        box("CargoPod", (0, -1.28, 1.12), (1.83, 1.95, 1.18), body, root, .09)
        box("CargoRoof", (0, -1.26, 1.73), (1.84, 1.90, .10), body, root, .036)
        box("CargoDoorSeam", (0, -2.256, 1.13), (.019, .025, .97), trim, root)
        box("CargoHandle", (.19, -2.271, 1.07), (.21, .046, .052), trim, root, .013)
        for side in (-1, 1):
            box("CargoStripe", (side * .916, -1.31, 1.09), (.025, 1.56, .08), trim, root)
    else:
        box("BedDeck", (0, -1.29, .78), (1.77, 1.96, .18), "TrafficUtilityDeck", root, .033)
        box("Tailgate", (0, -2.21, .97), (1.77, .14, .37), body, root, .042)
        for side in (-1, 1):
            box("BedRail", (side * .84, -1.28, 1.025), (.19, 1.94, .34), body, root, .035)
        for index in range(-4, 5):
            box("DeckRib", (index * .15, -1.25, .885), (.025, 1.8, .025), trim, root)
    for sign, letter in ((-1, "L"), (1, "R")):
        box("Headlamp", (sign * .746, 2.16, .83), (.29, .085, .17), "Lamp", root, .027)
        box("Taillamp", (sign * .81, -2.29, .93), (.15, .065, .29), "StopLamp", root, .026)
        box("SideStep", (sign * .96, .47, .47), (.23, 1.57, .09), trim, root, .036)
        door = pivot(f"Door_{letter}", (sign * .85, 1.13, 0), root)
        box("DoorPanel", (sign * .014, -.62, .91), (.09, 1.25, .40), body, door, .021)
        box("DoorGlass", (sign * .026, -.63, 1.22), (.077, 1.16, .33), glass, door, .035)
        box("DoorHandle", (sign * .065, -1.02, 1.03), (.037, .23, .046), trim, door, .013)
        box("Mirror", (sign * .13, -.15, 1.17), (.22, .22, .127), trim, door, .029)
        batch_children(door, f"DoorPanel_{letter}")
        for axle, y in (("F", 1.388), ("R", -1.42)):
            wheel = pivot(f"Wheel_{axle}{letter}", (sign * .916, y, .36), root)
            tube("Tire", (-.14, 0, 0), (.14, 0, 0), .36, "Rubber", wheel, 14)
            tube("Hub", (sign * .12, 0, 0), (sign * .154, 0, 0), .175, "Steel", wheel, 10)
            batch_children(wheel, f"WheelMesh_{axle}{letter}")
    if traffic:
        parts = [obj for obj in root.children_recursive if obj.type == "MESH"]
        for mesh in parts:
            transform = mesh.matrix_world.copy()
            mesh.parent = root
            mesh.matrix_world = transform
        proxy = join_meshes(parts, "TrafficUtility")
        # Inactive traffic uses static wheels and doors and fewer surface submissions.
        trim_material = bpy.data.materials[trim]
        for index, material in enumerate(proxy.data.materials):
            if material.name in {"TrafficUtilityDeck", "Steel"}:
                proxy.data.materials[index] = trim_material
        bpy.context.view_layer.objects.active = proxy
        bpy.ops.object.material_slot_remove_unused()
    else:
        batch_children(root, "UtilityBody")


export_model("utility_truck", lambda: utility(False))
export_model("delivery_van", lambda: utility(True))

export_model("traffic_pickup", lambda: utility(False, traffic=True))
export_model("traffic_van", lambda: utility(True, traffic=True))
