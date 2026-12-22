"""Construye el monoplaza ficticio y lo exporta a glTF binario (.glb).

Uso (sin abrir la interfaz de Blender):

    blender --background --factory-startup --python blender/build_car.py -- mobile/assets/models/car.glb

Blender solo produce el archivo; la app no ejecuta Blender. Los materiales son
Principled BSDF simples (color, metálico, rugosidad) porque es lo que glTF
conserva; los nodos procedurales no se exportarían.

Ejes: el coche se modela con el morro hacia +X y Z arriba. El exportador glTF
convierte a Y arriba. Escala real en metros (5,63 x 2,00 x 1,03 m).
"""

import math
import sys

import bmesh
import bpy
from mathutils import Vector

OUT = sys.argv[sys.argv.index("--") + 1] if "--" in sys.argv else "car.glb"

# ---------- escena vacía ----------
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene


def mat(name, color, metal=0.0, rough=0.5, emit=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    b.inputs["Base Color"].default_value = (*color, 1)
    b.inputs["Metallic"].default_value = metal
    b.inputs["Roughness"].default_value = rough
    if emit:
        b.inputs["Emission Color"].default_value = (*color, 1)
        b.inputs["Emission Strength"].default_value = emit
    return m


RED = mat("MAT_Paint_Red", (0.42, 0.004, 0.006), 0.1, 0.3)
WHITE = mat("MAT_Paint_White", (0.82, 0.82, 0.82), 0.0, 0.35)
YEL = mat("MAT_Paint_Yellow", (0.85, 0.60, 0.02), 0.0, 0.35)
CARB = mat("MAT_Carbon", (0.02, 0.02, 0.022), 0.0, 0.35)
RUB = mat("MAT_Rubber_Tyre", (0.022, 0.022, 0.022), 0.0, 0.8)
RIM = mat("MAT_Metal_Rim", (0.55, 0.55, 0.57), 1.0, 0.3)
VISOR = mat("MAT_Visor", (0.01, 0.01, 0.015), 0.5, 0.05)
LAMP = mat("MAT_Emissive_RainLight", (1.0, 0.02, 0.02), 0.0, 0.4, emit=5.0)

CUTTERS = []


def put(o, m=None, smooth=True):
    if o.name not in scene.collection.objects:
        for c in o.users_collection:
            c.objects.unlink(o)
        scene.collection.objects.link(o)
    if m is not None and hasattr(o.data, "materials"):
        o.data.materials.clear()
        o.data.materials.append(m)
    if smooth and o.type == "MESH":
        for p in o.data.polygons:
            p.use_smooth = True
    return o


def bridge(bm, rings):
    n = len(rings[0])
    for a, b in zip(rings, rings[1:]):
        for i in range(n):
            j = (i + 1) % n
            bm.faces.new((a[i], a[j], b[j], b[i]))
    bm.faces.new(rings[0])
    bm.faces.new(list(reversed(rings[-1])))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)


def loft(name, secs, m, n=24, power=4.0, sub=1):
    """Sólido a partir de secciones de rectángulo redondeado (x, y_centro, semiancho, z_abajo, z_arriba)."""
    me = bpy.data.meshes.new(name)
    bm = bmesh.new()
    rings = []
    for x, yc, hw, zb, zt in secs:
        zc, hh = (zb + zt) / 2, (zt - zb) / 2
        ring = []
        for i in range(n):
            t = 2 * math.pi * i / n
            c, s = math.cos(t), math.sin(t)
            ring.append(bm.verts.new((
                x,
                yc + hw * math.copysign(abs(c) ** (2 / power), c),
                zc + hh * math.copysign(abs(s) ** (2 / power), s),
            )))
        rings.append(ring)
    bridge(bm, rings)
    bm.to_mesh(me)
    bm.free()
    o = put(bpy.data.objects.new(name, me), m)
    if sub:
        mod = o.modifiers.new("Subsurf", "SUBSURF")
        mod.levels = mod.render_levels = sub
    return o


def airfoil(name, x_le, y0, y1, z, chord, aoa_deg, m, th=0.11, camber=0.07, tip_rise=0.0, ny=6, n=10):
    """Ala invertida (genera carga) con perfil NACA de 4 dígitos extruido a lo largo de Y."""
    a = math.radians(aoa_deg)
    me = bpy.data.meshes.new(name)
    bm = bmesh.new()
    us = [(1 - math.cos(math.pi * i / n)) / 2 for i in range(n + 1)]
    prof = []
    for side, seq in ((1, us), (-1, list(reversed(us))[1:-1])):
        for u in seq:
            t = th * chord * 5 * (0.2969 * math.sqrt(u) - 0.126 * u - 0.3516 * u * u
                                  + 0.2843 * u ** 3 - 0.1036 * u ** 4)
            cz = -camber * chord * 4 * u * (1 - u)
            dx, dz = -u * chord, cz + side * t
            prof.append((dx * math.cos(a) - dz * math.sin(a), -dx * math.sin(a) + dz * math.cos(a)))
    ymid, half = (y0 + y1) / 2, abs(y1 - y0) / 2
    rings = []
    for k in range(ny + 1):
        y = y0 + (y1 - y0) * k / ny
        if y0 < 0 < y1:
            rise = tip_rise * (abs(y - ymid) / half) ** 2
        else:
            rise = tip_rise * ((abs(y) - min(abs(y0), abs(y1))) / (2 * half)) ** 2
        rings.append([bm.verts.new((x_le + px, y, z + pz + rise)) for px, pz in prof])
    bridge(bm, rings)
    bm.to_mesh(me)
    bm.free()
    return put(bpy.data.objects.new(name, me), m)


def box(name, loc, size, m, rot=(0, 0, 0), bevel=0.01, seg=2):
    bpy.ops.mesh.primitive_cube_add(location=loc, rotation=rot)
    o = bpy.context.active_object
    o.name = name
    o.scale = (size[0] / 2, size[1] / 2, size[2] / 2)
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    if bevel:
        b = o.modifiers.new("Bevel", "BEVEL")
        b.width = bevel
        b.segments = seg
    return put(o, m, smooth=bool(bevel))


def rod(name, p1, p2, r, m):
    p1, p2 = Vector(p1), Vector(p2)
    d = p2 - p1
    bpy.ops.mesh.primitive_cylinder_add(vertices=10, radius=r, depth=d.length, location=(p1 + p2) / 2)
    o = bpy.context.active_object
    o.name = name
    o.rotation_euler = d.to_track_quat("Z", "Y").to_euler()
    return put(o, m)


def cut(target, name, loc, size, bevel=0.04):
    k = box(name, loc, size, CARB, bevel=bevel)
    mod = target.modifiers.new(name, "BOOLEAN")
    mod.object = k
    mod.operation = "DIFFERENCE"
    mod.solver = "EXACT"
    mod.material_mode = "TRANSFER"
    CUTTERS.append(k)


def taper_nose(o, x0=2.3, x1=3.08, d=0.20):
    """Acorta el voladizo delantero 20 cm sin deformar el resto del chasis."""
    for v in o.data.vertices:
        if v.co.x > x0:
            v.co.x -= d * (v.co.x - x0) / (x1 - x0)


# ---------- carrocería ----------
chassis = loft("Chassis", [
    (3.08, 0, 0.04, 0.235, 0.29), (2.85, 0, 0.09, 0.21, 0.35), (2.4, 0, 0.13, 0.18, 0.44),
    (1.8, 0, 0.19, 0.15, 0.54), (1.0, 0, 0.29, 0.10, 0.66), (0.4, 0, 0.37, 0.08, 0.71),
    (-0.4, 0, 0.39, 0.08, 0.72), (-0.9, 0, 0.33, 0.08, 0.97), (-1.3, 0, 0.26, 0.09, 0.90),
    (-1.9, 0, 0.16, 0.10, 0.60), (-2.35, 0, 0.08, 0.14, 0.40), (-2.47, 0, 0.03, 0.18, 0.30)], RED, sub=2)
taper_nose(chassis)
cut(chassis, "CUT_Cockpit", (0.0, 0, 0.92), (0.95, 0.52, 0.45), bevel=0.15)
cut(chassis, "CUT_Airbox", (-0.58, 0, 0.86), (0.12, 0.16, 0.16), bevel=0.06)
taper_nose(loft("NoseTip", [(3.14, 0, 0.02, 0.245, 0.28), (3.02, 0, 0.055, 0.228, 0.30),
                            (2.88, 0, 0.08, 0.212, 0.33)], WHITE))
loft("EngineFin", [(-1.0, 0, 0.012, 0.86, 0.99), (-1.8, 0, 0.012, 0.55, 0.93),
                   (-2.3, 0, 0.008, 0.40, 0.87)], RED, n=12, sub=0)
box("TCam", (-0.86, 0, 1.0), (0.12, 0.07, 0.05), CARB, bevel=0.015)

for s, sd in ((1, "L"), (-1, "R")):
    pod = loft(f"Sidepod_{sd}", [
        (0.86, s * 0.64, 0.10, 0.37, 0.50), (0.72, s * 0.64, 0.24, 0.28, 0.58),
        (0.35, s * 0.63, 0.27, 0.16, 0.60), (-0.2, s * 0.58, 0.25, 0.10, 0.55),
        (-0.8, s * 0.48, 0.18, 0.10, 0.42), (-1.35, s * 0.36, 0.10, 0.11, 0.30),
        (-1.65, s * 0.30, 0.04, 0.13, 0.22)], RED)
    cut(pod, f"CUT_Inlet_{sd}", (0.82, s * 0.64, 0.45), (0.30, 0.36, 0.15), bevel=0.05)
    rod(f"MirrorStalk_{sd}", (0.55, s * 0.38, 0.66), (0.50, s * 0.55, 0.77), 0.012, CARB)
    box(f"Mirror_{sd}", (0.50, s * 0.58, 0.79), (0.05, 0.14, 0.07), RED, bevel=0.02)

# suelo con su contorno, extruido
outline = [(1.25, 0.30), (1.05, 0.72), (0.40, 0.92), (-1.30, 0.92), (-1.45, 0.58), (-2.05, 0.56), (-2.38, 0.50)]
pts = outline + [(x, -y) for x, y in reversed(outline)]
me = bpy.data.meshes.new("Floor")
bm = bmesh.new()
face = bm.faces.new([bm.verts.new((x, y, 0.045)) for x, y in pts])
for v in bmesh.ops.extrude_face_region(bm, geom=[face])["geom"]:
    if isinstance(v, bmesh.types.BMVert):
        v.co.z += 0.025
bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
bm.to_mesh(me)
bm.free()
put(bpy.data.objects.new("Floor", me), CARB, smooth=False)
box("Diffuser", (-2.2, 0, 0.135), (0.42, 1.0, 0.012), CARB, rot=(0, -0.28, 0), bevel=0)
for i, y in enumerate((-0.42, -0.14, 0.14, 0.42)):
    box(f"DiffuserStrake_{i + 1:02d}", (-2.18, y, 0.13), (0.42, 0.012, 0.15), CARB, rot=(0, -0.28, 0), bevel=0)

# ---------- aerodinámica ----------
FW = -0.20  # voladizo delantero ya acortado
airfoil("FrontWing_Main", 3.08 + FW, -0.95, 0.95, 0.075, 0.42, 4, CARB, tip_rise=0.02)
airfoil("FrontWing_Flap1", 2.76 + FW, -0.95, 0.95, 0.125, 0.25, 18, RED, tip_rise=0.03)
for s, sd in ((1, "L"), (-1, "R")):
    airfoil(f"FrontWing_Flap2_{sd}", 2.62 + FW, s * 0.22, s * 0.95, 0.19, 0.18, 32, RED, tip_rise=0.05)
    airfoil(f"FrontWing_Flap3_{sd}", 2.52 + FW, s * 0.32, s * 0.95, 0.25, 0.14, 45, WHITE, tip_rise=0.06)
    box(f"FrontWing_Endplate_{sd}", (2.78 + FW, s * 0.96, 0.18), (0.62, 0.015, 0.24), RED, bevel=0.05, seg=3)
    rod(f"FrontWing_Pylon_{sd}", (2.92 + FW, s * 0.09, 0.09), (2.86 + FW, s * 0.06, 0.24), 0.012, CARB)

RX, RZ = 0.08, -0.08  # alerón trasero adelantado y bajado a medida reglamentaria
airfoil("RearWing_Main", -2.24 + RX, -0.5, 0.5, 0.88 + RZ, 0.36, 8, CARB, th=0.12, camber=0.08)
airfoil("RearWing_DRSFlap", -2.53 + RX, -0.5, 0.5, 0.985 + RZ, 0.22, 35, RED, th=0.10)
airfoil("BeamWing", -2.30, -0.45, 0.45, 0.42, 0.20, 10, CARB)
for s, sd in ((1, "L"), (-1, "R")):
    box(f"RearWing_Endplate_{sd}", (-2.48 + RX, s * 0.51, 0.80 + RZ), (0.62, 0.015, 0.52), RED, bevel=0.07, seg=3)
box("RearWing_Pylon", (-2.38 + RX, 0, 0.62 + RZ), (0.16, 0.03, 0.56), CARB, rot=(0, -0.15, 0), bevel=0.005)
box("RainLight", (-2.49, 0, 0.29), (0.02, 0.12, 0.05), LAMP, bevel=0)

# ---------- ruedas (un vacío por rueda para poder girarlas) ----------
def wheel(tag, x, y, w):
    r = 0.36
    pivot = bpy.data.objects.new(f"Wheel_{tag}", None)
    pivot.location = (x, y, r)
    scene.collection.objects.link(pivot)
    parts = []
    specs = (("Tyre", r, w, RUB, 48), ("Rim", 0.235, w + 0.004, RIM, 32),
             ("Cover", 0.20, w + 0.02, CARB, 32), ("Nut", 0.04, w + 0.012, YEL, 6))
    for part, rad, depth, m, verts in specs:
        bpy.ops.mesh.primitive_cylinder_add(vertices=verts, radius=rad, depth=depth,
                                            location=(x, y, r), rotation=(math.pi / 2, 0, 0))
        o = put(bpy.context.active_object, m, smooth=part != "Nut")
        o.name = f"Wheel_{tag}_{part}"
        if part == "Tyre":
            b = o.modifiers.new("Bevel", "BEVEL")
            b.width = 0.075
            b.segments = 4
            b.limit_method = "ANGLE"
        parts.append(o)
    for side in (1, -1):
        bpy.ops.mesh.primitive_torus_add(major_radius=0.305, minor_radius=0.008, major_segments=48,
                                         minor_segments=6, location=(x, y + side * (w / 2 + 0.001), r),
                                         rotation=(math.pi / 2, 0, 0))
        o = put(bpy.context.active_object, YEL)
        o.name = f"Wheel_{tag}_Band_{'A' if side > 0 else 'B'}"
        parts.append(o)
    for o in parts:
        o.parent = pivot
        o.matrix_parent_inverse = pivot.matrix_world.inverted()


wheel("FL", 1.8, 0.83, 0.305)
wheel("FR", 1.8, -0.83, 0.305)
wheel("RL", -1.8, 0.788, 0.405)
wheel("RR", -1.8, -0.788, 0.405)

# ---------- suspensión ----------
for s, sd in ((1, "L"), (-1, "R")):
    for lvl, (z1, z2) in (("Upper", (0.42, 0.50)), ("Lower", (0.20, 0.24))):
        rod(f"Susp_F{sd}_{lvl}_A", (2.1, s * 0.16, z1), (1.8, s * 0.68, z2), 0.014, CARB)
        rod(f"Susp_F{sd}_{lvl}_B", (1.55, s * 0.18, z1), (1.8, s * 0.68, z2), 0.014, CARB)
        rod(f"Susp_R{sd}_{lvl}_A", (-1.55, s * 0.20, z1), (-1.8, s * 0.58, z2), 0.014, CARB)
        rod(f"Susp_R{sd}_{lvl}_B", (-2.05, s * 0.18, z1), (-1.8, s * 0.58, z2), 0.014, CARB)
    rod(f"Susp_F{sd}_Pushrod", (1.8, s * 0.66, 0.25), (1.72, s * 0.2, 0.50), 0.012, CARB)
    rod(f"Susp_R{sd}_Pullrod", (-1.8, s * 0.56, 0.49), (-1.7, s * 0.2, 0.22), 0.012, CARB)

# ---------- cabina ----------
curve = bpy.data.curves.new("Halo", "CURVE")
curve.dimensions = "3D"
curve.bevel_depth = 0.028
curve.bevel_resolution = 3
curve.resolution_u = 10
spline = curve.splines.new("NURBS")
halo_pts = [(-0.55, 0.34, 0.72), (-0.45, 0.36, 0.93), (-0.1, 0.36, 0.98), (0.25, 0.24, 0.98), (0.36, 0, 0.98),
            (0.25, -0.24, 0.98), (-0.1, -0.36, 0.98), (-0.45, -0.36, 0.93), (-0.55, -0.34, 0.72)]
spline.points.add(len(halo_pts) - 1)
for p, co in zip(spline.points, halo_pts):
    p.co = (*co, 1)
spline.order_u = 3
spline.use_endpoint_u = True
curve.materials.append(CARB)
halo = bpy.data.objects.new("Halo", curve)
scene.collection.objects.link(halo)
rod("HaloStrut", (0.34, 0, 0.97), (0.62, 0, 0.70), 0.03, CARB)

bpy.ops.mesh.primitive_uv_sphere_add(segments=24, ring_count=12, radius=0.14, location=(-0.12, 0, 0.80))
helmet = put(bpy.context.active_object, YEL)
helmet.name = "Driver_Helmet"
helmet.scale = (1.1, 0.95, 1)
box("Driver_Visor", (0.01, 0, 0.82), (0.04, 0.2, 0.06), VISOR, bevel=0.015)

# ---------- preparar la exportación ----------
# Se aplican modificadores y booleanas y se borran los cortadores, para que el
# .glb contenga solo la geometría final.
bpy.ops.object.select_all(action="DESELECT")
halo.select_set(True)
bpy.context.view_layer.objects.active = halo
bpy.ops.object.convert(target="MESH")
for o in list(scene.objects):
    if o.type == "MESH" and o not in CUTTERS:
        bpy.context.view_layer.objects.active = o
        for m in list(o.modifiers):
            bpy.ops.object.modifier_apply(modifier=m.name)
for k in CUTTERS:
    bpy.data.objects.remove(k, do_unlink=True)

# Raíz única, con el pivote en el suelo y centrada, para que el visor la encuadre bien.
root = bpy.data.objects.new("F1_Car", None)
scene.collection.objects.link(root)
for o in scene.objects:
    if o is not root and o.parent is None:
        o.parent = root

bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", export_apply=True, export_yup=True)

tris = 0
for o in scene.objects:
    if o.type == "MESH":
        o.data.calc_loop_triangles()
        tris += len(o.data.loop_triangles)
print(f"EXPORTED {OUT} objects={len(scene.objects)} tris={tris}")
