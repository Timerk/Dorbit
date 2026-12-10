"""Build original sector art with Blender in background mode.

Use -- --render for archive turntable stills, or -- --station to rebuild the
separate station source and its existing obstacle manifest.
"""
from pathlib import Path
import math
import random
import sys

import bpy
import numpy as np
from mathutils import Vector, noise

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "assets" / "sector"
ARCHIVE = ROOT / "art" / "environment-upgrade"
OUT.mkdir(parents=True, exist_ok=True)


def texture(name, pixels, color):
    h, w, _ = pixels.shape
    img = bpy.data.images.new(name, width=w, height=h, alpha=False, is_data=not color)
    rgba = np.ones((h, w, 4), dtype=np.float32)
    rgba[:, :, :3] = pixels
    img.pixels.foreach_set(rgba.ravel())
    img.filepath_raw = str(OUT / (name + ".png"))
    img.file_format = "PNG"
    img.save()
    return img


def periodic_field(rng, size, cells_y, cells_x):
    """Sample a wrapped lattice with smooth interpolation."""
    grid = rng.random((cells_y, cells_x), dtype=np.float32)
    y = np.arange(size, dtype=np.float32) * cells_y / size
    x = np.arange(size, dtype=np.float32) * cells_x / size
    iy, ix = y.astype(int), x.astype(int)
    fy, fx = y - iy, x - ix
    fy = (fy * fy * (3 - 2 * fy))[:, None]
    fx = (fx * fx * (3 - 2 * fx))[None, :]
    next_y, next_x = (iy + 1) % cells_y, (ix + 1) % cells_x
    upper = grid[np.ix_(iy, ix)] * (1 - fx) + grid[np.ix_(iy, next_x)] * fx
    lower = grid[np.ix_(next_y, ix)] * (1 - fx) + grid[np.ix_(next_y, next_x)] * fx
    return upper * (1 - fy) + lower * fy


def stone_textures():
    rng = np.random.default_rng(7301)
    size = 512
    strata = periodic_field(rng, size, 22, 6)
    breccia = periodic_field(rng, size, 27, 24)
    grain = periodic_field(rng, size, 92, 92)
    pores = periodic_field(rng, size, 128, 128)
    fissures = np.clip(1 - np.abs(strata + .22 * breccia - .58) * 55, 0, 1)
    veins = np.clip(1 - np.abs(strata + .27 * breccia - .79) * 15, 0, 1)
    veins *= np.clip((breccia - .20) * 1.5, 0, 1)
    cavity = np.clip((pores - .67) * 3, 0, 1)
    light = np.clip(.27 + breccia * .22 + grain * .09 - fissures * .16 - cavity * .07, .09, 1)
    albedo = light[:, :, None] * np.array([.91, .86, .81]) + veins[:, :, None] * [.16, .13, .095]
    height = .5 * strata + .25 * breccia + .11 * grain - .14 * fissures - .12 * cavity
    dx = np.roll(height, 1, 1) - np.roll(height, -1, 1)
    dy = np.roll(height, 1, 0) - np.roll(height, -1, 0)
    normal = np.stack((dx * 4, dy * 4, np.ones_like(dx)), axis=-1)
    normal /= np.linalg.norm(normal, axis=-1)[:, :, None]
    occlusion = np.clip(1 - .41 * fissures - .30 * cavity, 0, 1)
    roughness = np.clip(.89 - .30 * veins + .08 * cavity, 0, 1)
    return (texture("rock-albedo", albedo, True),
            texture("rock-normal", normal * .5 + .5, False),
            texture("rock-orm", np.stack((occlusion, roughness, np.zeros_like(occlusion)), axis=-1), False))


def clear():
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete(use_global=False)
    bpy.data.orphans_purge(do_recursive=True)


def material(name, color, metallic=0, emission=0):
    mat = bpy.data.materials.new(name)
    mat.diffuse_color = (*color, 1)
    mat.use_nodes = True
    p = mat.node_tree.nodes.get("Principled BSDF")
    p.inputs["Base Color"].default_value = (*color, 1)
    p.inputs["Metallic"].default_value = metallic
    p.inputs["Roughness"].default_value = .64
    if emission:
        p.inputs["Emission Color"].default_value = (*color, 1)
        p.inputs["Emission Strength"].default_value = emission
    return mat


def export(name, objects):
    groups = {}
    for obj in objects:
        if obj.type == "MESH":
            groups.setdefault(obj.data.materials[0].name, []).append(obj)
    merged = []
    for group in groups.values():
        bpy.ops.object.select_all(action="DESELECT")
        for obj in group:
            obj.select_set(True)
        bpy.context.view_layer.objects.active = group[0]
        if len(group) > 1:
            bpy.ops.object.join()
        merged.append(group[0])
    bpy.ops.object.select_all(action="DESELECT")
    for obj in merged:
        obj.select_set(True)
    bpy.ops.export_scene.gltf(filepath=str(OUT / (name + ".glb")), export_format="GLB",
                              use_selection=True, export_yup=True, export_cameras=False,
                              export_lights=False)


def bake_panel_palette(objects, lamp):
    """Keep hull colors while sharing one lit draw across the opaque panels."""
    finish = material("Painted freight panels", (1, 1, 1), .48)
    nodes, links = finish.node_tree.nodes, finish.node_tree.links
    colors = nodes.new("ShaderNodeVertexColor")
    colors.layer_name = "Panel paint"
    links.new(colors.outputs["Color"], nodes.get("Principled BSDF").inputs["Base Color"])
    for obj in objects:
        original = obj.data.materials[0]
        if original == lamp:
            continue
        paint = obj.data.color_attributes.new(name=colors.layer_name, type="FLOAT_COLOR", domain="CORNER")
        paint.data.foreach_set("color", original.diffuse_color[:] * len(paint.data))
        obj.data.color_attributes.render_color_index = 0
        obj.data.materials[0] = finish


def box(name, position, size, mat, bevel=.08):
    # Author in Godot coordinates, converting Y-up to Blender Z-up.
    x, y, z = position
    sx, sy, sz = size
    bpy.ops.mesh.primitive_cube_add(size=1, location=(x, -z, y))
    obj = bpy.context.object
    obj.name = name
    obj.scale = (sx, sz, sy)
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    obj.data.materials.append(mat)
    if bevel:
        mod = obj.modifiers.new("Machined edges", "BEVEL")
        mod.width = bevel
        mod.segments = 1
        bpy.ops.object.modifier_apply(modifier=mod.name)
        obj.modifiers.new("Weighted panel normals", "WEIGHTED_NORMAL")
        bpy.ops.object.modifier_apply(modifier=obj.modifiers[-1].name)
    return obj


def station():
    # The concept study is the single source of the runtime station and collision.
    sys.path.insert(0, str(ROOT / 'tools'))
    from build_station import build
    build()


def aim(obj, target):
    obj.rotation_euler = (Vector(target) - obj.location).to_track_quat("-Z", "Y").to_euler()


def save_source(name, view, target, width):
    scene = bpy.context.scene
    scene.world = bpy.data.worlds.new("Review backdrop")
    scene.world.color = (.055, .055, .055)
    bpy.ops.object.camera_add(location=view)
    camera = bpy.context.object
    camera.data.type = "ORTHO"
    camera.data.ortho_scale = width
    camera.data.clip_end = width * 10
    aim(camera, target)
    scene.camera = camera
    for location, color, energy in [
        ((-width, -width, width), (1, .84, .66), 65),
        ((width, width * .4, width * .3), (.39, .66, 1), 32),
    ]:
        bpy.ops.object.light_add(type="AREA", location=location)
        light = bpy.context.object
        light.data.energy = energy * width**2
        light.data.color = color
        light.data.shape = "DISK"
        light.data.size = width * .48
        aim(light, target)
    scene.render.engine = "BLENDER_EEVEE"
    scene.eevee.taa_render_samples = 12
    scene.render.resolution_x = 1440
    scene.render.resolution_y = 900
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.render.filepath = str(ARCHIVE / f"{name}.png")
    bpy.ops.file.pack_all()
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=str(ARCHIVE / f"{name}.blend"))
    if "--render" in sys.argv:
        bpy.ops.render.render(write_still=True)


def direction(rng):
    z = rng.uniform(-1, 1)
    angle = rng.uniform(0, math.tau)
    side = math.sqrt(1 - z * z)
    return Vector((side * math.cos(angle), side * math.sin(angle), z))


def asteroid(variant, subdivisions, mat):
    rng = random.Random(7301 + variant)
    bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=subdivisions, radius=1)
    obj = bpy.context.object
    obj.name = ["Breccia", "Ironstone", "Basalt shard"][variant]
    axes = Vector([(1, .90, .77), (.83, 1, .83), (1, .73, .66)][variant])
    craters = [(direction(rng), rng.uniform(.13, .39), rng.uniform(.055, .15)) for _ in range(14)]
    faces = [(direction(rng), rng.uniform(.56, .74)) for _ in range(6)]
    seed = Vector((variant * 7, 2, 8))
    for vertex in obj.data.vertices:
        d = vertex.co.normalized()
        r = .88 + noise.fractal(d * 2.7 + seed, 1, 2, 3) * .21
        for plane, offset in faces:
            facing = d.dot(plane)
            if facing > .4:
                # Smooth minimum bevels the transition into a planar fracture.
                flat = offset / facing
                blend = max(.08 - abs(r - flat), 0.0) / .08
                r = min(r, flat) - blend * blend * .02
        for center, width, depth in craters:
            dist = (d - center).length / width
            r -= depth * math.exp(-dist**4 * 2.3)
            r += depth * .35 * math.exp(-((dist - .95) / .18)**2)
        r += noise.fractal(d * 13 + seed, 1, 2, 2) * .041
        vertex.co = Vector((d.x * axes.x, d.y * axes.y, d.z * axes.z)) * r
    scale = .98 / max(vertex.co.length for vertex in obj.data.vertices)
    for vertex in obj.data.vertices:
        vertex.co *= scale
    for polygon in obj.data.polygons:
        polygon.use_smooth = True
    if subdivisions == 5:
        simplify = obj.modifiers.new("Close mesh triangle budget", "DECIMATE")
        simplify.ratio = .9375
        bpy.ops.object.modifier_apply(modifier=simplify.name)
    obj.data.materials.append(mat)
    return obj


def rocks():
    mat = material("Asteroid substrate", (.34, .31, .27))
    close = []
    for variant in range(3):
        body = asteroid(variant, 5, mat)
        export(f"asteroid-{variant}", [body])
        close.append(body)
        distant = asteroid(variant, 3, mat)
        export(f"asteroid-belt-{variant}", [distant])
        distant.hide_render = True
        distant.location.y = 4
    for index, body in enumerate(close):
        body.location.x = (index - 1) * 2.2
        body.rotation_euler = (index * .37, index * .71, index * .47)

    albedo, normal, packed = stone_textures()
    nodes, links = mat.node_tree.nodes, mat.node_tree.links
    coords = nodes.new("ShaderNodeTexCoord")
    shader = nodes.get("Principled BSDF")
    inputs = []
    for baked in (albedo, normal, packed):
        node = nodes.new("ShaderNodeTexImage")
        node.image = baked
        node.projection = "BOX"
        node.projection_blend = .2
        links.new(coords.outputs["Object"], node.inputs["Vector"])
        inputs.append(node.outputs["Color"])
    links.new(inputs[0], shader.inputs["Base Color"])
    split = nodes.new("ShaderNodeSeparateColor")
    links.new(inputs[2], split.inputs["Color"])
    links.new(split.outputs["Green"], shader.inputs["Roughness"])
    bump = nodes.new("ShaderNodeBump")
    links.new(split.outputs["Red"], bump.inputs["Height"])
    bump.inputs["Distance"].default_value = .035
    links.new(bump.outputs["Normal"], shader.inputs["Normal"])
    save_source("asteroid-families", (3, -9, 4), (0, 0, 0), 7.3)


def derelict():
    clear()
    hull = material("Derelict hull", (.13, .17, .21), .45)
    metal = material("Exposed frame", (.30, .31, .29), .6)
    dark = material("Scorched machinery", (.035, .045, .05), .2)
    ember = material("Emergency lights", (.7, .24, .06), emission=.7)
    ceramic = material("Oxidized safety panels", (.46, .22, .095), .35)
    box("Freighter keel", (0, -4, 4), (11, 6, 80), hull, .6)
    box("Armored stern spine", (0, 7, 23), (15, 5, 29), hull, .9)
    for z in range(-30, 35, 12):
        box("Cargo rib", (0, 3, z), (22, 3, 2), metal)
        for side in (-1, 1):
            box("Cargo strut", (side*10, 0, z), (2, 15, 2), metal)
            # The upper forward hull is stripped back to its supporting frame.
            if z > -10:
                box("Cargo plating", (side*11, 0, z+5), (1.3, 15, 9), hull, .35)
                box("Load limit stripe", (side*11.8, 3, z+5), (.22, 1.8, 8), ceramic)
            if z < 22:
                brace = box("Diagonal rib", (side*10, 0, z+5), (1, 16, 1), metal)
                brace.rotation_euler.x = side * .53
    box("Aft bulkhead", (0, 1, 36), (23, 18, 6), hull, .3)
    bridge = box("Damaged bridge", (0, 12, 25), (14, 8, 15), hull, .2)
    bridge.rotation_euler.y = .12
    box("Unpowered bridge glazing", (0, 13, 16.8), (10, 3, .3), dark)
    for side in (-1, 1):
        box("Drive pylon", (side*15, -3, 22), (12, 4, 6), metal)
        box("Drive housing", (side*19, -3, 24), (9, 11, 25), hull, .3)
        box("Dead drive nozzle", (side*19, -3, 37), (7, 9, 1), dark)
        wing_length = 32 if side == 1 else 13
        wing_center = side * (13 + wing_length * .5)
        box("Sheared radiator", (wing_center, 0, 3), (wing_length, 1, 16), metal, .3)
        for z in range(-3, 10, 3):
            box("Radiator fins", (wing_center, .6, z), (wing_length - 1, .4, .6), dark, 0)
        for index in range(5):
            box("Drive feeder", (side*(15+index*2), -8, 22), (1.2, 1.4, 19), metal)
        for index in range(6):
            panel = box("Buckled hull fragment", (side*(17+index*4), index-2, -33-index*2),
                        (6-index*.6, .6, 4-index*.35), ceramic if index == 1 else hull)
            panel.rotation_euler = (index*.48, side*index*.32, .2+index*.8)
    for x in (-7, 7):
        box("Sparse emergency lamp", (x, 9.3, 36), (.7, .2, .8), ember, 0)
    parts = list(bpy.context.scene.objects)
    bake_panel_palette(parts, ember)
    export("derelict", parts)
    save_source("derelict-freighter", (75, -115, 64), (0, 0, 0), 127)


def supply_stage():
    clear()
    armor = material("Cobalt enamel", (.052, .10, .17), .58)
    steel = material("Trestle steel", (.22, .27, .32), .72)
    cargo = material("Ceramic cargo shells", (.52, .35, .19), .35)
    light = material("Running lamps", (.12, .58, .85), emission=1.6)
    for side in (-1, 1):
        x = side * 72
        box("Trestle upright", (x, 18, 0), (12, 144, 16), steel, 1.2)
        box("Winch housing", (x, 40, 4), (29, 61, 40), armor, 2.4)
        box("Navigation strip", (x, 51, 25), (2, 30, 1), light)
        for row in range(3):
            box("Container", (x + side*29, row*22-16, 0), (25, 16, 39), cargo, 1.8)
            for z in (-12, 0, 12):
                box("Container band", (x + side*29, row*22-16, z), (26, 17, 1.6), armor)
    for level in (-42, 3, 52, 94):
        box("Open dock cross-member", (0, level, -10), (151, 6, 12), steel, .65)
    box("Transfer gantry", (0, 100, -5), (181, 16, 30), armor, 2.2)
    for x in range(-64, 65, 16):
        box("Gantry running lamp", (x, 96, 11), (4, 2, 1), light, 0)
    parts = list(bpy.context.scene.objects)
    bake_panel_palette(parts, light)
    export("outpost-supply-stage", parts)
    save_source("outpost-supply-stage", (170, -240, 145), (0, 0, 22), 272)


if "--station" in sys.argv:
    station()
else:
    ARCHIVE.mkdir(parents=True, exist_ok=True)
    (ARCHIVE.parent / ".gdignore").touch()
    clear()
    rocks()
    derelict()
    supply_stage()
print("Original sector assets generated in", OUT)
