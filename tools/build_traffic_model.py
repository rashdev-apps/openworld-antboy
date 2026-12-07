"""Build the instanced traffic coupe from the drivable coupe's geometry."""

from pathlib import Path

import bpy


models = Path(__file__).resolve().parents[1] / "assets" / "models"
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=str(models / "car.glb"))
meshes = [obj for obj in bpy.context.scene.objects if obj.type == "MESH"]
def paint(name, color, roughness, metallic):
    resource = bpy.data.materials.new(name)
    resource.use_nodes = True
    shader = resource.node_tree.nodes.get("Principled BSDF")
    shader.inputs["Base Color"].default_value = (*color, 1.0)
    shader.inputs["Roughness"].default_value = roughness
    shader.inputs["Metallic"].default_value = metallic
    return resource


palette = [
    paint("TrafficPaint", (.20, .047, .034), .38, .31),
    paint("TrafficGlass", (.022, .038, .048), .21, .19),
    paint("TrafficRubber", (.036, .038, .042), .89, .0),
    paint("TrafficTrim", (.15, .17, .18), .43, .30),
    paint("TrafficTail", (.36, .041, .026), .34, .0),
]
slots = {"CarPaint": 0, "Glass": 1, "Rubber": 2, "TireEdge": 2, "StopLamp": 4}

bpy.ops.object.select_all(action="DESELECT")
for obj in meshes:
    matrix = obj.matrix_world.copy()
    obj.parent = None
    obj.matrix_world = matrix
    assignments = []
    for face in obj.data.polygons:
        material = obj.data.materials[face.material_index]
        assignments.append(slots.get(material.name, 3))
    obj.data.materials.clear()
    for material in palette:
        obj.data.materials.append(material)
    for face, index in zip(obj.data.polygons, assignments):
        face.material_index = index
    obj.select_set(True)

bpy.context.view_layer.objects.active = meshes[0]
bpy.ops.object.join()
car = bpy.context.object
car.name = "TrafficCoupe"
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
ground = min(vertex.co.z for vertex in car.data.vertices)
for vertex in car.data.vertices:
    vertex.co.z -= ground
car.animation_data_clear()
decimate = car.modifiers.new("Traffic geometry", "DECIMATE")
decimate.ratio = 0.26
bpy.ops.object.modifier_apply(modifier=decimate.name)
car.data.validate()
bpy.ops.export_scene.gltf(filepath=str(models / "traffic_coupe.glb"), export_format="GLB",
                          use_selection=True, export_animations=False)
