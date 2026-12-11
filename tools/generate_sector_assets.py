"""Build original sector art with Blender in background mode.

Use -- --render for archive stills, -- --supply-stage for the gantry alone,
or -- --station to rebuild the station and its obstacle manifest.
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
    strata = periodic_field(rng, size, 15, 5)
    breccia = periodic_field(rng, size, 19, 17)
    dust = np.clip((periodic_field(rng, size, 7, 8) + .30 * breccia - .44) * 2.3, 0, 1)
    grain = periodic_field(rng, size, 92, 92)
    pores = periodic_field(rng, size, 128, 128)
    seam = strata + .24 * breccia
    fissures = np.clip(1 - np.abs(seam - .58) * 39, 0, 1)
    veins = np.clip(1 - np.abs(seam - .82) * 18, 0, 1)
    veins *= np.clip((breccia - .41) * 2.5, 0, 1)
    cavity = np.clip((pores - .67) * 3, 0, 1)
    light = np.clip(.16 + breccia * .19 + grain * .07 - fissures * .19 - cavity * .07, .055, 1)
    basalt = light[:, :, None] * [.83, .91, 1.0]
    albedo = basalt + dust[:, :, None] * [.22, .185, .147] + veins[:, :, None] * [.40, .38, .36]
    height = .36 * strata + .41 * breccia + .09 * grain - .21 * fissures - .12 * cavity
    dx = np.roll(height, 1, 1) - np.roll(height, -1, 1)
    dy = np.roll(height, 1, 0) - np.roll(height, -1, 0)
    normal = np.stack((dx * 5, dy * 5, np.ones_like(dx)), axis=-1)
    normal /= np.linalg.norm(normal, axis=-1)[:, :, None]
    occlusion = np.clip(1 - .41 * fissures - .30 * cavity, 0, 1)
    roughness = np.clip(.73 + .22 * dust - .54 * veins + .12 * cavity, .19, 1)
    return (texture("rock-albedo", albedo, True),
            texture("rock-normal", normal * .5 + .5, False),
            texture("rock-orm", np.stack((occlusion, roughness, veins), axis=-1), False))


def hull_texture():
    rng = np.random.default_rng(4113)
    size = 512
    y, x = np.indices((size, size))
    panel_y = y // 128
    offset_x = (x + (panel_y % 2) * 64) % size
    seam = (offset_x % 128 < 2) | (y % 128 < 2)
    edge = (offset_x % 128 == 3) | (y % 128 == 3)
    panel_value = rng.uniform(.53, .93, (4, 4))[panel_y, offset_x // 128]
    grain = periodic_field(rng, size, 79, 83)
    stains = periodic_field(rng, size, 12, 31) * periodic_field(rng, size, 8, 10)
    streaks = (1 - y % 128 / 128) ** 3 * stains
    rivet = ((offset_x % 32 - 7) ** 2 + (y % 128 - 8) ** 2) < 5
    tone = np.clip(panel_value + (grain - .5) * .19 - .36 * stains - .28 * streaks, .20, 1)
    tone[edge | rivet] = .94
    tone[seam] = .13
    rgb = tone[:, :, None] * np.array([.89, .93, .97]) + stains[:, :, None] * [.12, .052, .017]
    return texture("freighter-panel-albedo", rgb, True)


def gantry_weathering():
    rng = np.random.default_rng(59104)
    size = 512
    y, x = np.indices((size, size))
    grain = periodic_field(rng, size, 106, 98)
    scuffs = periodic_field(rng, size, 23, 72)
    grime = periodic_field(rng, size, 17, 7) * periodic_field(rng, size, 5, 11)
    tone = np.empty((size, size))
    edge_distance = np.empty_like(tone)
    for top, bottom, divisions in (
        (0, 157, (0, 208, 512)),
        (157, 241, (0, 328, 512)),
        (241, 391, (0, 125, 380, 512)),
        (391, 512, (0, 270, 512)),
    ):
        for left, right in zip(divisions[:-1], divisions[1:]):
            area = np.s_[top:bottom, left:right]
            edge_distance[area] = np.minimum.reduce([
                x[area] - left, right - 1 - x[area], y[area] - top, bottom - 1 - y[area],
            ])
            runoff = 1 - (y[area] - top) / (bottom - top)
            tone[area] = rng.uniform(.72, .87) - .13 * grime[area] * (1 + runoff)

    chipped = (edge_distance >= 1) & (edge_distance < 1.5 + scuffs * 4.0)
    wear = chipped * np.clip((scuffs * .7 + grain * .3 - .42) * 2.2, 0, 1)
    seam = edge_distance == 0
    tone = np.clip(tone + (grain - .5) * .10 + wear * .19, .40, 1)
    tone[seam] *= .66
    rgb = tone[:, :, None] * np.array([.94, .96, .98])
    rgb += wear[:, :, None] * [.13, .095, .046]
    roughness = np.clip(.45 + .22 * grime + .16 * grain - .26 * wear + .14 * seam, .24, .89)
    return np.clip(rgb, 0, 1), roughness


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


def bake_panel_palette(objects, *lamps):
    """Keep hull colors while sharing one lit draw across the opaque panels."""
    finish = material("Painted freight panels", (1, 1, 1), .48)
    nodes, links = finish.node_tree.nodes, finish.node_tree.links
    colors = nodes.new("ShaderNodeVertexColor")
    colors.layer_name = "Panel paint"
    links.new(colors.outputs["Color"], nodes.get("Principled BSDF").inputs["Base Color"])
    for obj in objects:
        original = obj.data.materials[0]
        if original in lamps:
            continue
        paint = obj.data.color_attributes.new(name=colors.layer_name, type="FLOAT_COLOR", domain="CORNER")
        paint.data.foreach_set("color", original.diffuse_color[:] * len(paint.data))
        obj.data.color_attributes.render_color_index = 0
        obj.data.materials[0] = finish
    return finish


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
    axes = Vector([(1, .91, .87), (.76, 1, .74), (1, .57, .70)][variant])
    craters = [(direction(rng), rng.uniform(.13, .40), rng.uniform(.075, .19)) for _ in range(12)]
    craters.insert(0, (Vector((.29, -.83, .47)).normalized(), .43, .22))
    faces = [(direction(rng), rng.uniform(.48, .70)) for _ in range(7)]
    seed = Vector((variant * 7, 2, 8))
    for vertex in obj.data.vertices:
        d = vertex.co.normalized()
        r = .90 + noise.fractal(d * 2.6 + seed, 1, 2, 3) * .26
        for plane, offset in faces:
            facing = d.dot(plane)
            if facing > .4:
                # Smooth minimum bevels the transition into a planar fracture.
                flat = offset / facing
                blend = max(.055 - abs(r - flat), 0.0) / .055
                r = min(r, flat) - blend * blend * .01375
        for center, width, depth in craters:
            dist = (d - center).length / width
            r -= depth * math.exp(-dist**4 * 2.3)
            r += depth * .42 * math.exp(-((dist - .94) / .16)**2)
        r += noise.fractal(d * 15 + seed, 1, 2, 2) * .046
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
    hull = material("Derelict hull", (.12, .17, .22), .45)
    metal = material("Exposed frame", (.27, .23, .19), .6)
    dark = material("Scorched machinery", (.035, .045, .05), .2)
    ember = material("Emergency lights", (.95, .31, .075), emission=1.5)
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
    box("Aft bulkhead", (0, 1, 36), (23, 18, 6), hull, 1.5)
    box("Command deck", (0, 11, 25), (15, 5, 15), hull, 1.5)
    box("Armored bridge crown", (0, 14, 27), (10.5, 3, 10), metal, 1.05)
    box("Recessed bridge glazing", (0, 12, 17.45), (9.5, 1.9, .45), dark, .15)
    box("Split bow armor", (0, -2, -34), (10, 6.2, 8.5), hull, 1.6)
    for x in (-3.5, -2.05, 2.25, 3.65):
        box("Porthole frame", (x, 12, 17.1), (1.1, 1.2, .28), hull, .08)
        if x != 2.25:
            box("Bridge emergency window", (x, 12, 16.94), (.68, .40, .1), ember, 0)
    for side in (-1, 1):
        for z in (-25, -14, 9, 21, 31):
            box("Navigation light recess", (side*11.05, 3.8, z), (.6, 1.35, 2.2), dark, .12)
            if z in (-25, 9, 31):
                box("Running light", (side*11.38, 3.8, z), (.12, .46, 1.35), ember, 0)
        for z in (10, 22, 30):
            box("Raised service panel", (side*11.8, -3.1, z), (.6, 3.25, 3.6), metal, .28)
        box("Drive pylon", (side*15, -3, 22), (12, 4, 6), metal)
        box("Drive housing", (side*19, -3, 24), (9, 11, 25), hull, .3)
        box("Dead drive nozzle", (side*19, -3, 37), (7, 9, 1), dark)
        box("Outboard marker", (side*23.58, 1.15, 30), (.18, .46, 2.8), ember, 0)
        box("Aft service light", (side*17, 1.9, 36.57), (2.1, .49, .18), ember, 0)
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
        box("Aft ladder light", (x, 6.7, 39.05), (1.55, .4, .14), ember, 0)
    parts = list(bpy.context.scene.objects)
    finish = bake_panel_palette(parts, ember)
    export("derelict", parts)
    # Godot applies the same world-scale tile to the exported color-bearing surface.
    nodes, links = finish.node_tree.nodes, finish.node_tree.links
    panel = nodes.new("ShaderNodeTexImage")
    panel.image = hull_texture()
    panel.projection = "BOX"
    panel.projection_blend = .14
    coords = nodes.new("ShaderNodeTexCoord")
    convert = nodes.new("ShaderNodeVectorMath")
    convert.operation = "SCALE"
    convert.inputs["Scale"].default_value = .060
    links.new(coords.outputs["Object"], convert.inputs[0])
    links.new(convert.outputs["Vector"], panel.inputs["Vector"])
    tint = nodes.new("ShaderNodeMixRGB")
    tint.blend_type = "MULTIPLY"
    tint.inputs[0].default_value = 1.0
    paint = next(node for node in nodes if node.bl_idname == "ShaderNodeVertexColor")
    links.new(paint.outputs["Color"], tint.inputs[1])
    links.new(panel.outputs["Color"], tint.inputs[2])
    links.new(tint.outputs["Color"], nodes.get("Principled BSDF").inputs["Base Color"])
    save_source("derelict-freighter", (75, -115, 64), (0, 0, 0), 127)


def supply_stage():
    clear()
    armor = material("Cobalt enamel", (.044, .105, .173))
    alloy = material("Worn titanium", (.18, .22, .24))
    steel = material("Graphite steel", (.057, .074, .089))
    shadow = material("Exposed machinery", (.023, .033, .039))
    cargo = material("Weathered red oxide", (.26, .095, .057))
    stripe = material("Safety ochre", (.68, .36, .053))
    work = material("Cool work lamps", (.42, .73, .94), emission=2.2)
    port = material("Port marker", (.90, .10, .045), emission=2.8)
    starboard = material("Starboard marker", (.10, .68, .32), emission=2.8)

    box("Transfer spine", (0, 77, -8), (178, 23, 45), steel, 4)
    box("Rear service deck", (0, 34, -22), (148, 79, 18), armor, 5)
    box("Loading sill", (0, -47, -3), (161, 17, 48), steel, 3.2)
    box("Suspended crane rail", (0, 63, 23), (153, 7, 7), alloy, 1)
    box("Transfer trolley", (19, 58, 25), (29, 15, 20), armor, 2.8)
    for x in (11, 27):
        box("Crane guide rod", (x, 43, 26), (3, 24, 3), alloy, .45)
    box("Cargo grip", (19, 30, 26), (24, 7, 17), steel, 1.1)
    box("Cargo pod in transfer", (19, 18, 26), (23, 17, 24), cargo, 1.6)
    for z in (16, 36):
        box("Load restraint", (19, 18, z), (24, 18, 2), alloy, .3)
    for x, width in ((-48, 21), (-19, 34), (11, 20), (43, 41)):
        box("Spine access cover", (x, 80, 14.8), (width, 12, 2.6), armor, .9)
    for x, width in ((-42, 34), (-7, 26), (31, 45)):
        box("Sill access cover", (x, -47, 21), (width, 8, 2), armor, .6)
    for x in (-47, 43):
        box("Recessed lamp housing", (x, 64.8, 26), (15, 5, 5), shadow, .7)
        box("Loading floodlight", (x, 64.8, 28.6), (10, 1.4, .45), work, .15)

    for side in (-1, 1):
        x = side * 68
        box("Side tower", (x, 12, 1), (32, 140, 50), steel, 4.5)
        box("Outboard shoulder", (side * 82, 45, -1), (34, 52, 54), armor, 6.5)
        box("Armored base", (x, -39, 3), (38, 29, 54), armor, 4.2)
        box("Front equipment plate", (x, 28, 27), (24, 53, 5), armor, 2)
        box("Vented machinery recess", (x, 22, 30), (16, 25, 1.5), shadow, 1)
        for y in range(13, 33, 4):
            box("Recessed heat sink fin", (x, y, 31), (13, 1.25, 1.8), alloy, .2)
        box("Safety stripe backing", (x, -11, 26.5), (26, 9.5, 2), shadow, .8)
        for offset in (-8, -4, 0, 4, 8):
            bar = box("Diagonal hazard stripe", (x + offset, -11, 27.6), (2.1, 8.7, .3), stripe, 0)
            bar.rotation_euler.y = side * .52
        box("Running light socket", (side * 89, 61, 26), (10, 6, 5), shadow, .9)
        box("Navigation marker", (side * 89, 61, 28.7), (6.2, 2.4, .8),
            port if side < 0 else starboard, .2)
        box("Cargo cassette", (side * 91, -15, -3), (27, 38, 45), steel, 3)
        for y in (-25, -5):
            box("Cargo cassette skin", (side * 91, y, 20), (23, 15, 3), cargo, 1.4)
            box("Cassette latch", (side * 91, y, 22), (8, 3, 1.3), alloy, .4)
        box("Rear power bus", (side * 54, 25, -33), (5, 67, 6), alloy, .9)
    box("Control cabin", (-68, 87, -4), (43, 19, 35), armor, 4)
    box("Recessed observation glazing", (-68, 87, 14), (26, 6, 2), shadow, .8)
    for x in (-77, -68, -59):
        box("Cabin work light", (x, 87, 15.1), (5, 1.2, .4), work, .12)
    box("Power module outrigger", (106, 20, -8), (31, 16, 23), steel, 2.8)
    box("External power module", (119, 17, -8), (18, 30, 27), armor, 3.2)
    for y in (9, 15, 21):
        box("Power module heat sink", (122, y, 5.6), (11, 2, 1.8), alloy, .3)

    parts = list(bpy.context.scene.objects)
    finish = bake_panel_palette(parts, work, port, starboard)
    export("outpost-supply-stage", parts)
    # Godot uses the same triplanar tile and scale for the joined opaque surface.
    rgb, roughness = gantry_weathering()
    paint = texture("gantry-panel-albedo", rgb, True)
    roughness_map = texture("gantry-roughness", np.repeat(roughness[:, :, None], 3, axis=2), False)
    nodes, links = finish.node_tree.nodes, finish.node_tree.links
    shader = nodes.get("Principled BSDF")
    shader.inputs["Metallic"].default_value = .28
    coords = nodes.new("ShaderNodeTexCoord")
    scale = nodes.new("ShaderNodeVectorMath")
    scale.operation = "SCALE"
    scale.inputs["Scale"].default_value = .014
    links.new(coords.outputs["Object"], scale.inputs[0])
    for image in (paint, roughness_map):
        tile = nodes.new("ShaderNodeTexImage")
        tile.image = image
        tile.projection = "BOX"
        tile.projection_blend = .14
        links.new(scale.outputs["Vector"], tile.inputs["Vector"])
        if image == roughness_map:
            links.new(tile.outputs["Color"], shader.inputs["Roughness"])
        else:
            tint = nodes.new("ShaderNodeMixRGB")
            tint.blend_type = "MULTIPLY"
            tint.inputs[0].default_value = 1.0
            links.new(shader.inputs["Base Color"].links[0].from_socket, tint.inputs[1])
            links.new(tile.outputs["Color"], tint.inputs[2])
            links.new(tint.outputs["Color"], shader.inputs["Base Color"])
    save_source("outpost-supply-stage", (142, -265, 123), (0, 0, 24), 266)


if "--station" in sys.argv:
    station()
else:
    ARCHIVE.mkdir(parents=True, exist_ok=True)
    (ARCHIVE.parent / ".gdignore").touch()
    if "--supply-stage" not in sys.argv:
        clear()
        rocks()
        derelict()
    supply_stage()
print("Original sector assets generated in", OUT)
