"""Importa el .glb exportado y renderiza una imagen fija.

Sirve para dos cosas: comprobar que el .glb se importa bien (sin depender de la
escena que lo creó) y generar la imagen que la app muestra si el visor 3D falla.

    blender --background --factory-startup --python blender/render_fallback.py -- \
        mobile/assets/models/car.glb mobile/assets/images/car_fallback.png
"""

import sys

import bpy
from mathutils import Vector

glb, png = sys.argv[sys.argv.index("--") + 1:][:2]

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
bpy.ops.import_scene.gltf(filepath=glb)

meshes = [o for o in scene.objects if o.type == "MESH"]
corners = [o.matrix_world @ Vector(c) for o in meshes for c in o.bound_box]
lo = Vector(min(c[i] for c in corners) for i in range(3))
hi = Vector(max(c[i] for c in corners) for i in range(3))
print(f"IMPORTED meshes={len(meshes)} size={tuple(round(v, 2) for v in hi - lo)}")
center = (lo + hi) / 2

# Fondo y suelo neutros, como una foto de estudio.
world = bpy.data.worlds.new("World")
world.use_nodes = True
world.node_tree.nodes["Background"].inputs[0].default_value = (0.93, 0.94, 0.96, 1)
world.node_tree.nodes["Background"].inputs[1].default_value = 0.8
scene.world = world
bpy.ops.mesh.primitive_plane_add(size=60, location=(0, 0, lo.z))
floor = bpy.data.materials.new("Floor")
floor.use_nodes = True
floor.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.85, 0.86, 0.88, 1)
bpy.context.active_object.data.materials.append(floor)

for name, loc, energy in (("Key", (4, -5, 6), 1500), ("Rim", (-5, 4, 4), 900)):
    light = bpy.data.objects.new(name, bpy.data.lights.new(name, "AREA"))
    light.data.energy = energy
    light.data.size = 5
    light.location = loc
    light.rotation_euler = (center - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
    scene.collection.objects.link(light)

cam = bpy.data.objects.new("Camera", bpy.data.cameras.new("Camera"))
cam.data.lens = 50
scene.collection.objects.link(cam)
scene.camera = cam
direction = Vector((1.0, -1.0, 0.45)).normalized()  # el glTF importado conserva Z arriba en Blender
cam.location = center + direction * 9.0
cam.rotation_euler = (center - cam.location).to_track_quat("-Z", "Y").to_euler()

scene.render.engine = "BLENDER_EEVEE"
scene.render.resolution_x, scene.render.resolution_y = 960, 540
scene.render.filepath = png
bpy.ops.render.render(write_still=True)
print(f"RENDERED {png}")
