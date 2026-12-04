"""Build editable meshes beside the packed concept views used to trace them."""

import sys
from pathlib import Path

import bpy

sys.path.insert(0, str(Path(__file__).resolve().parent))
from build_models import build_antboy, build_car

ART = Path(__file__).resolve().parents[1] / "docs" / "art"

# Pixel bounds were measured from the individual silhouettes in the turnaround.
VIEWS = {
    "antboy": [(101, 362, 390, 974), (656, 363, 858, 974), (1145, 362, 1438, 974)],
    "coupe": [(34, 43, 418, 331), (451, 50, 1100, 333), (1145, 46, 1510, 331)],
}


def reference_material(image):
    mat = bpy.data.materials.new("Packed concept sheet")
    mat.use_nodes = True
    nodes = mat.node_tree.nodes
    nodes.clear()
    texture = nodes.new("ShaderNodeTexImage")
    texture.image = image
    emissive = nodes.new("ShaderNodeEmission")
    port = nodes.new("ShaderNodeOutputMaterial")
    mat.node_tree.links.new(texture.outputs["Color"], emissive.inputs["Color"])
    mat.node_tree.links.new(emissive.outputs[0], port.inputs["Surface"])
    return mat


def add_panel(name, vertices, bounds, image, material, collection):
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(vertices, [], [(0, 1, 2, 3)])
    data = mesh.uv_layers.new().data
    left, top, right, bottom = bounds
    width, height = image.size
    for index, (x, y) in enumerate(((left, bottom), (right, bottom), (right, top), (left, top))):
        data[index].uv = (x / width, 1 - y / height)
    obj = bpy.data.objects.new(name, mesh)
    collection.objects.link(obj)
    mesh.materials.append(material)
    obj.hide_render = True
    obj.hide_select = True


def save_source(name, build, height, side_width, front_width):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    build()
    image = bpy.data.images.load(str(ART / "antboy-coupe-turnaround.png"))
    image.pack()
    collection = bpy.data.collections.new("Concept tracing views")
    bpy.context.scene.collection.children.link(collection)
    material = reference_material(image)
    front, side, rear = VIEWS[name]
    width = front_width / 2
    length = side_width / 2
    depth = length + .65
    flank = width + .65
    add_panel("Front concept", [(width, -depth, 0), (-width, -depth, 0), (-width, -depth, height),
                               (width, -depth, height)], front, image, material, collection)
    add_panel("Left profile concept", [(flank, length, 0), (flank, -length, 0), (flank, -length, height),
                                      (flank, length, height)], side, image, material, collection)
    add_panel("Rear concept", [(-width, depth, 0), (width, depth, 0), (width, depth, height),
                              (-width, depth, height)], rear, image, material, collection)
    collection.hide_viewport = True
    for workspace in bpy.data.workspaces:
        for screen in workspace.screens:
            for area in screen.areas:
                if area.type == "VIEW_3D":
                    area.spaces.active.shading.type = "MATERIAL"
                    area.spaces.active.region_3d.view_distance = 4 if name == "antboy" else 7
    bpy.ops.wm.save_as_mainfile(filepath=str(ART / f"{name}-with-turnaround.blend"), compress=True)


if __name__ == "__main__":
    save_source("antboy", build_antboy, 2.12, .7, 1.04)
    save_source("coupe", build_car, 1.46, 4.58, 2.22)
