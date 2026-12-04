"""Export the original Downtown pedestrian models with pivoted limbs."""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from build_models import PALETTE, batch_children, box, export_model, loft_z, pivot

PALETTE.update({
    "PedestrianSkin": ("B57A58", 0.0, 0.79),
    "PedestrianHair": ("2A2326", 0.0, 0.89),
    "PedestrianBag": ("6B4A3C", 0.0, 0.80),
    "TealJacket": ("3C7C74", 0.0, 0.82),
    "BrickJacket": ("B4674D", 0.0, 0.86),
    "PedestrianPants": ("33465A", 0.0, 0.87),
})


def build_civilian(jacket, bag_side=0):
    root = pivot("Civilian", (0, 0, 0))
    loft_z("Jacket", [
        (.87, 0, 0, .149, .107), (1.0, 0, 0, .168, .115),
        (1.31, 0, 0, .145, .113), (1.46, 0, 0, .183, .109),
        (1.51, 0, 0, .107, .086),
    ], jacket, root, sides=12, shape=.84)
    loft_z("Shirt", [(1.45, 0, .032, .087, .077), (1.55, 0, 0, .077, .076)],
           "Ceramic", root, sides=10)
    loft_z("Head", [
        (1.50, 0, 0, .055, .054), (1.56, 0, .016, .069, .072),
        (1.64, 0, .011, .094, .083), (1.74, 0, 0, .091, .082),
        (1.80, 0, 0, .052, .046),
    ], "PedestrianSkin", root, sides=12)
    loft_z("Hair", [(1.718, 0, -.015, .093, .078), (1.779, 0, -.012, .083, .077),
                    (1.819, 0, 0, .045, .042)], "PedestrianHair", root, sides=12)
    if bag_side:
        x = .19 * bag_side
        box("Satchel", (x, .015, 1.02), (.12, .22, .28), "PedestrianBag", root, .022)
        box("SatchelFlap", (x, .015, 1.16), (.125, .23, .06), "PedestrianHair", root, .014)
        box("SatchelClasp", (x, .132, 1.10), (.035, .03, .035), "Titanium", root, .006)
    for suffix, side in (("L", -1), ("R", 1)):
        arm = pivot(f"Arm_{suffix}", (.179 * side, 0, 1.438), root)
        loft_z("Sleeve", [(-.414, .017 * side, .016, .047, .046),
                          (-.24, .01 * side, -.01, .049, .052),
                          (-.07, .009 * side, 0, .064, .068),
                          (.022, 0, 0, .056, .06)], jacket, arm, sides=10)
        loft_z("Hand", [(-.49, .015 * side, .022, .025, .024), (-.43, .017 * side, .018, .038, .035),
                        (-.405, .018 * side, .016, .034, .03)], "PedestrianSkin", arm, sides=8)
        leg = pivot(f"Leg_{suffix}", (.083 * side, 0, .92), root)
        loft_z("Trouser", [(-.835, .012 * side, 0, .047, .044), (-.53, .01 * side, .004, .057, .053),
                           (-.23, 0, 0, .068, .066), (.045, 0, 0, .073, .077)],
               "PedestrianPants", leg, sides=10)
        loft_z("Sneaker", [(-.92, .014 * side, .047, .052, .105),
                           (-.859, .014 * side, .046, .053, .103),
                           (-.803, .014 * side, .021, .048, .07)],
               "BlackSteel", leg, sides=10, shape=.58)
        batch_children(arm, "SleeveAndHand")
        batch_children(leg, "TrouserAndSneaker")
    batch_children(root, "CivilianBody")


if __name__ == "__main__":
    export_model("civilian_teal", lambda: build_civilian("TealJacket", -1))
    export_model("civilian_brick", lambda: build_civilian("BrickJacket", 1))
