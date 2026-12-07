"""Build the lightweight field-armor player from the original game rig."""

from pathlib import Path
import sys

import bpy

sys.path.insert(0, str(Path(__file__).resolve().parent))
from build_character_assets import ground_animation
import rig_animate_antboy as actions


MODELS = Path(__file__).resolve().parents[1] / "assets" / "models"
PALETTE = {
    "Graphite": ((0.035, 0.051, 0.059), 0.78, 0.06),
    "BlackSteel": ((0.021, 0.038, 0.044), 0.52, 0.13),
    "Copper": ((0.43, 0.108, 0.047), 0.43, 0.34),
    "ChitinEdge": ((0.61, 0.25, 0.080), 0.54, 0.19),
    "ArmorDeep": ((0.105, 0.164, 0.170), 0.48, 0.23),
    "Optics": ((0.91, 0.48, 0.105), 0.31, 0.10),
    "Visor": ((0.049, 0.091, 0.106), 0.29, 0.22),
    "Rubber": ((0.026, 0.034, 0.037), 0.88, 0.0),
}

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=str(MODELS / "antboy.glb"))
rig = next(obj for obj in bpy.context.scene.objects if obj.type == "ARMATURE")
mesh = next(obj for obj in bpy.context.scene.objects if obj.type == "MESH")
mesh.name = "CharacterMesh"
for material in mesh.data.materials:
    name = material.name
    color, roughness, metallic = PALETTE[name]
    material.name = f"Hero{name}"
    shader = material.node_tree.nodes.get("Principled BSDF")
    shader.inputs["Base Color"].default_value = (*color, 1.0)
    shader.inputs["Roughness"].default_value = roughness
    shader.inputs["Metallic"].default_value = metallic
    shader.inputs["Coat Weight"].default_value = 0.0
    shader.inputs["Emission Strength"].default_value = 0.16 if name == "Optics" else 0.0
    if name == "Optics":
        shader.inputs["Emission Color"].default_value = (0.76, 0.30, 0.055, 1.0)

actions.animate_character(rig, ground_animation(mesh, rig, actions))
bpy.ops.export_scene.gltf(filepath=str(MODELS / "antboy_armored.glb"), export_format="GLB",
                          export_animation_mode="NLA_TRACKS", export_merge_animation="NLA_TRACK",
                          export_optimize_animation_size=True, export_anim_slide_to_zero=True)
