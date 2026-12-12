"""Build the Outpost 01 hero mesh and its portable Godot export.

Blender --background --python tools/build_station.py
Author in Godot metres (Y up, docking approach from +Z). The origin is the
lowest hangar's service point, not the visual bounding-box centre.
"""
import json
import math
import os
from pathlib import Path

import bpy
import numpy as np
from mathutils import Vector

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'assets/sector'
REVIEW = Path(os.environ.get('DORBIT_STATION_ART_OUT', ROOT / 'art/station-review'))
COLLISION_MANIFEST = OUT / 'outpost-01-collision.json'
MATERIALS = {}
PARTS = []


def point(p):
    return Vector((p[0], -p[2], p[1]))


def image(name, pixels, color=True):
    height, width, _ = pixels.shape
    result = bpy.data.images.new(name, width=width, height=height, alpha=True)
    result.colorspace_settings.name = 'sRGB' if color else 'Non-Color'
    result.pixels.foreach_set(pixels.astype(np.float32).ravel())
    result.filepath_raw = str(REVIEW / 'textures' / (name + '.png'))
    result.file_format = 'PNG'
    result.save()
    return result


def surfaces():
    rng = np.random.default_rng(831)
    size = 512
    y, x = np.indices((size, size))
    tau = math.tau / size
    grain = rng.normal(0, .009, (size, size))
    mottling = (.5 + .21 * np.sin(tau * (3*x + y))
                + .17 * np.sin(tau * (x - 5*y))
                + .09 * np.cos(tau * (11*x + 7*y)))
    stagger = (y // 128 % 2) * 64
    sx, sy = (x + stagger) % 256, y % 128
    seams = (sx < 3) | (sy < 3)
    edges = (sx == 3) | (sx == 255) | (sy == 3) | (sy == 127)
    fasteners = ((np.minimum(abs(sx - 12), abs(sx - 246)) ** 2
                  + np.minimum(abs(sy - 11), abs(sy - 117)) ** 2) < 11)
    scuffs = (mottling > .76) & (np.sin(tau * (x + 29*y)) > .82)
    runoff = np.exp(-sy / (8 + 14*mottling)) * (.34 + .6*mottling)
    height = .57 + grain/3 - seams * .24 + edges * .08 - fasteners * .09
    dx = (np.roll(height, -1, 1) - np.roll(height, 1, 1)) * .9
    dy = (np.roll(height, -1, 0) - np.roll(height, 1, 0)) * .9
    normals = np.stack((-dx, -dy, np.ones_like(dx)), axis=-1)
    normals /= np.linalg.norm(normals, axis=-1)[:, :, None]
    pixels = np.ones((size, size, 4))
    pixels[:, :, :3] = normals * .5 + .5
    normal = image('normal', pixels, False)
    pixels[:, :, 0] = 1  # Unique recess AO is baked on a separate UV set.
    pixels[:, :, 1] = np.clip(.54 + .23*mottling + .17*seams - .19*scuffs, 0, 1)
    pixels[:, :, 2] = .25 + .16*fasteners + .30*scuffs
    finish = image('finish', pixels, False)
    cell_x, cell_y = x % 96, y % 64
    cell_gaps = (cell_x < 3) | (cell_y < 3)
    cell_bus = (cell_x == 33) | (cell_x == 65)
    pixels[:, :, 1] = np.where(cell_gaps, .64, .26 + .055*mottling)
    pixels[:, :, 2] = .41
    solar_finish = image('solar-finish', pixels, False)
    palette = {
        'Pearl ceramic armor': ((.67, .69, .65), 0),
        'Slate service armor': ((.21, .29, .41), 0),
        'Titanium trim': ((.43, .46, .45), 0),
        'Graphite machinery': ((.12, .15, .16), 0),
        'Solar laminate': ((.075, .14, .30), 0),
        'Hazard markings': ((.87, .53, .16), 0),
        'Cyan guidance': ((.025, .48, .72), 2.4),
        'Habitat windows': ((.92, .63, .28), 2.0),
        'Amber navigation': ((1, .21, .045), 3.2),
    }
    for name, (color, glow) in palette.items():
        mat = bpy.data.materials.new(name)
        mat.use_nodes = True
        mat.diffuse_color = (*color, 1)
        nodes, links = mat.node_tree.nodes, mat.node_tree.links
        shader = nodes.get('Principled BSDF')
        shader.inputs['Base Color'].default_value = (*color, 1)
        if glow:
            shader.inputs['Emission Color'].default_value = (*color, 1)
            shader.inputs['Emission Strength'].default_value = glow
        else:
            variation = .82 + mottling * .17 + grain - .26*runoff - .17*seams
            paint = np.asarray(color) * variation[:, :, None]
            paint[scuffs | fasteners] = np.array((.41, .40, .37)) * variation[scuffs | fasteners, None]
            if name == 'Hazard markings':
                black_stripes = (x + y) % 128 < 64
                paint[black_stripes] *= (.20, .28, .49)
            if name == 'Solar laminate':
                paint = np.asarray(color) * (.79 + .18*mottling + .05*((x//96+y//64) % 3))[:, :, None]
                paint[cell_gaps] = (.037, .058, .079)
                paint[cell_bus] = (.32, .36, .43)
            pixels[:, :, :3] = np.clip(paint, 0, 1)
            tex = nodes.new('ShaderNodeTexImage')
            tex.image = image(name.split()[0].lower(), pixels)
            links.new(tex.outputs['Color'], shader.inputs['Base Color'])
            tex = nodes.new('ShaderNodeTexImage')
            tex.image = normal
            mapping = nodes.new('ShaderNodeNormalMap')
            mapping.inputs['Strength'].default_value = .18 if name == 'Solar laminate' else .7
            links.new(tex.outputs['Color'], mapping.inputs['Color'])
            links.new(mapping.outputs['Normal'], shader.inputs['Normal'])
            tex = nodes.new('ShaderNodeTexImage')
            tex.image = solar_finish if name == 'Solar laminate' else finish
            channels = nodes.new('ShaderNodeSeparateColor')
            links.new(tex.outputs['Color'], channels.inputs['Color'])
            links.new(channels.outputs['Green'], shader.inputs['Roughness'])
            links.new(channels.outputs['Blue'], shader.inputs['Metallic'])
        MATERIALS[name] = mat


def mesh(name, vertices, faces, material):
    data = bpy.data.meshes.new(name)
    data.from_pydata([point(v) for v in vertices], [], faces)
    data.update()
    data.materials.append(MATERIALS[material])
    # Per-face metric mapping keeps panel grain the same scale on large/small parts.
    uv = data.uv_layers.new(name='Metric panel mapping')
    for poly in data.polygons:
        axis = max(range(3), key=lambda a: abs(poly.normal[a]))
        axes = [a for a in range(3) if a != axis]
        direction = 1 if poly.normal[axis] * (-1 if axis == 1 else 1) >= 0 else -1
        for loop_index in poly.loop_indices:
            co = data.vertices[data.loops[loop_index].vertex_index].co
            uv.data[loop_index].uv = (direction * co[axes[0]] / 8, co[axes[1]] / 8)
    obj = bpy.data.objects.new(name, data)
    bpy.context.scene.collection.objects.link(obj)
    PARTS.append(obj)
    return obj


def box(name, center, size, material='Graphite machinery', bevel=0):
    x, y, z = center
    sx, sy, sz = (d / 2 for d in size)
    b = min(bevel, sx * .35, sy * .35, sz * .35)
    if b:
        outline = [(-sx+b, -sy), (sx-b, -sy), (sx, -sy+b), (sx, sy-b),
                   (sx-b, sy), (-sx+b, sy), (-sx, sy-b), (-sx, -sy+b)]
        vertices = []
        for depth, inset in [(-sz, b), (-sz+b, 0), (sz-b, 0), (sz, b)]:
            vertices.extend((x + px * (1-inset/sx), y + py * (1-inset/sy), z + depth)
                            for px, py in outline)
        faces = [tuple(reversed(range(8))), tuple(range(24, 32))]
        for ring in range(3):
            for i in range(8):
                j = (i + 1) % 8
                faces.append((ring*8+i, ring*8+j, (ring+1)*8+j, (ring+1)*8+i))
    else:
        vertices = [(x+px*sx, y+py*sy, z+pz*sz)
                    for pz in (-1, 1) for py in (-1, 1) for px in (-1, 1)]
        faces = [(0, 2, 3, 1), (4, 5, 7, 6), (0, 1, 5, 4),
                 (2, 6, 7, 3), (0, 4, 6, 2), (1, 3, 7, 5)]
    return mesh(name, vertices, faces, material)


def beam(name, start, finish, width=.35, material='Titanium trim'):
    a, b = Vector(start), Vector(finish)
    direction = (b-a).normalized()
    side = direction.cross(Vector((0, 0, 1)))
    if side.length < .1:
        side = direction.cross(Vector((0, 1, 0)))
    side.normalize()
    up = direction.cross(side).normalized()
    vertices = [tuple(p + (side*math.cos(i*math.tau/6) + up*math.sin(i*math.tau/6))*width/2)
                for p in (a, b) for i in range(6)]
    faces = [tuple(reversed(range(6))), tuple(range(6, 12))]
    faces.extend((i, (i+1)%6, (i+1)%6+6, i+6) for i in range(6))
    return mesh(name, vertices, faces, material)


PEARL = 'Pearl ceramic armor'
SLATE = 'Slate service armor'
SOLAR = 'Solar laminate'
ALLOY = 'Titanium trim'
DARK = 'Graphite machinery'
HAZARD = 'Hazard markings'
GUIDE = 'Cyan guidance'
WINDOW = 'Habitat windows'
BEACON = 'Amber navigation'


def hull(name, center, profile, sides, material, aspect=(1, 1)):
    """Horizontal rings defined by (height, radius), bottom to top."""
    x, y, z = center
    vertices = []
    for height, radius in profile:
        for i in range(sides):
            angle = (i + .5) * math.tau / sides
            vertices.append((x + math.sin(angle)*radius*aspect[0], y + height,
                             z + math.cos(angle)*radius*aspect[1]))
    end = len(vertices) - sides
    faces = [tuple(reversed(range(sides))), tuple(range(end, end+sides))]
    for start in range(0, end, sides):
        for i in range(sides):
            j = (i + 1) % sides
            faces.append((start+i, start+j, start+sides+j, start+sides+i))
    return mesh(name, vertices, faces, material)


def stencil(number, y, z, pixel):
    digits = {
        '0': ('01110', '11011', '11011', '11011', '11011', '11011', '01110'),
        '1': ('00100', '01100', '11100', '00100', '00100', '00100', '01110'),
    }
    for digit, symbol in enumerate(number):
        for row, line in enumerate(digits[symbol]):
            for column, filled in enumerate(line):
                if filled == '1':
                    box('Outpost hull identification', ((digit * 6 + column - 5)*pixel,
                        y + (3-row)*pixel, z), (pixel, pixel, .035), DARK)


def service_bay(y):
    # The floor, ceiling, and jambs follow the only open bay visible in flight.
    for side in (-1, 1):
        height = y + side*10
        box('Dock structural deck', (0, height, 0), (31, 2, 29), ALLOY, .18)
        box('Dock threshold beam', (0, height, 14.14), (30.7, 1.65, .9), PEARL, .24)
        box('Striped approach sill', (0, height+.5, 14.61), (24, .55, .08), HAZARD)
    box('Hangar rear pressure wall', (0, y, -12.5), (26, 18, 3), DARK, .12)
    box('Inner pressure hatch', (0, y-1, -11.12), (6.8, 11, .38), SLATE, .12)
    box('Hatch safety threshold', (0, y-6.1, -10.92), (6.3, .7, .07), HAZARD)
    box('Hatch split seal', (0, y-1, -10.9), (.16, 10.1, .06), DARK)
    for side in (-1, 1):
        x = side*14
        box('Hangar jamb', (x, y, 0), (2, 22, 29), SLATE, .12)
        box('Dock entrance armor', (x, y, 14.13), (2.12, 21, .92), PEARL, .24)
        box('Dock mouth diffuser', (x, y-2.0, 14.60), (.54, 7.8, .10), GUIDE, .02)
        for offset in (-7.15, 7.15):
            box('Jamb buffer', (x, y+offset, 14.58), (1.45, 1.8, .13), SLATE, .04)
            box('Jamb aim point', (x, y+offset, 14.68), (.8, .27, .09), GUIDE)
        for z in (-8.5, -4, 1.5, 7.5, 12.5):
            box('Hangar wall rib', (side*13.005, y, z), (.27, 17.45, .55), ALLOY, .075)
            box('Tie-down rail', (side*7.2, y-9.035, z), (2, .16, 3.2), DARK, .03)
            box('Deck approach lights', (side*7.2, y-8.94, z), (.22, .06, 2.5), GUIDE)
            box('Hangar work lamps', (side*8.6, y+8.985, z), (2.3, .24, .45), WINDOW)
        for k in range(3):
            load_x = side*(7.8+k*1.52)
            box('Flush cargo services', (load_x, y-7+k*.25, -11.69),
                (1.4, 2.7 + k*.5, 1.64), SLATE, .18)
            box('Cargo services locking bar', (load_x, y-7+k*.25, -10.86),
                (.14, 1.6, .055), ALLOY)
        box('Service strip', (side*9.65, y-8.985, 8), (1.4, .11, 11.6), HAZARD)
        # A channel back and two lips lock the segmented diffusers into the wall.
        box('Guide channel back', (side*13.035, y-1, 1), (.17, .87, 22), DARK, .04)
        for offset in (-.38, .38):
            box('Guide channel trim', (side*12.98, y-1+offset, 1),
                (.23, .13, 22), ALLOY, .04)
        for z in (-8, -4.4, -.8, 2.8, 6.4, 10):
            box('Recessed wall guide diffuser', (side*12.938, y-1, z), (.06, .24, 3.36), GUIDE)
        box('Recessed hangar work light', (side*5, y+3.1, -10.95), (1.8, .4, .08), WINDOW)
    box('Main dock identification plate', (0, 10, 14.53), (9.4, 1.65, .24), PEARL, .08)
    stencil('01', 10, 14.67, .20)
    for x in (-9.1, 9.1):
        box('Dock crown light recess', (x, 9.8, 14.49), (5.2, 1.02, .26), DARK, .085)
        box('Dock mouth diffuser', (x, 9.8, 14.63), (4.72, .62, .095), GUIDE, .02)


def occupied_deck(y, shell, bands, windows):
    """Face a solid rear collider with armor, keeping the open volume ahead clear."""
    width = 25.9 if y < 70 else 23.9
    box('Occupied pressure bulkhead', (0, y, -12.5), (width, 15.92, 3), shell, .1)
    for x, offset, w, h, material in bands:
        box('Habitat armor panel', (x, y+offset, -11.10), (w, h, .41), material, .13)
        for sign in (-1, 1):
            box('Habitat armor closure', (x, y+offset+sign*(h/2-.31), -10.88),
                (w-.46, .26, .08), ALLOY)
    for x, offset, count, spacing in windows:
        recess = count*spacing+.15
        box('Cabin glazing recess', (x, y+offset, -10.86), (recess, 2.05, .10), DARK, .035)
        for i in range(count):
            px = x+(i-(count-1)*.5)*spacing
            box('Occupied cabin', (px, y+offset, -10.79), (spacing*.77, 1.36, .08), WINDOW)
    for x in (-width/2+1.9, width/2-1.9):
        for offset in (-4.2, -3.4, -2.6):
            box('Habitat return vent', (x, y+offset, -10.91), (2.3, .26, .14), DARK)


def dock_stack():
    service_bay(0)
    # The transfer deck stays open, with dark framing and a recessed cargo wall.
    for x in (-14, 14):
        box('Transfer deck pillars', (x, 28, 0), (2, 20, 28.9), DARK, .25)
    for y in (19, 37):
        box('Transfer deck deckplate', (0, y, 0), (30.9, 2, 29), DARK, .19)
        box('Transfer deck fascia', (0, y, 14.12), (29, 1.13, .88), SLATE, .17)
    box('Transfer deck cargo wall', (0, 28, -12.5), (26, 16, 3), DARK, .14)
    box('Cargo pressure shutter', (2.4, 27, -11.04), (17, 12, .28), SLATE, .08)
    for offset in (-5, -3.25, -1.5, .25, 2.0, 3.75, 5.5):
        box('Cargo shutter louver', (2.4, 27+offset, -10.88), (16.5, .25, .085), ALLOY)
    box('Cargo shutter warning band', (2.4, 24.7, -10.89), (16.6, .92, .085), HAZARD)
    # Occupied decks share the back wall plane, with independent panel widths and light clusters.
    occupied_deck(54, SLATE, ((-3.4, .4, 15.8, 13.3, PEARL), (8, -1.8, 6.3, 8.3, DARK)),
                  ((-6.7, 2.75, 4, 1.55), (2.6, 2.75, 3, 1.4), (7.2, -2.3, 2, 1.35)))
    occupied_deck(80, PEARL, ((0, 1.55, 22.8, 7.9, SLATE), (-5.35, -4.1, 10.5, 3.8, SLATE)),
                  ((-6.9, 2.3, 3, 1.6), (3.4, 2.3, 5, 1.48)))
    occupied_deck(106, DARK, ((-4.9, -1.15, 11.8, 11.7, SLATE), (5.9, .8, 9.0, 13.0, PEARL)),
                  ((-5.8, -.7, 4, 1.2), (5.3, 3.8, 3, 1.62), (7.2, 1.4, 2, 1.62)))
    occupied_deck(132, SLATE, ((.7, -.1, 21.3, 11.1, PEARL), (-.55, 2.3, 18.1, 4.1, DARK)),
                  ((-6.7, 2.6, 3, 1.52), (.6, 2.6, 5, 1.42), (7.6, 2.6, 2, 1.35)))
    # Dark, narrow service edges denote the upper collider shapes without repeating a bright frame.
    for y, left_depth, right_depth, brow_x, brow_width in (
            (54, 18.5, 20.5, 0, 27), (80, 12, 8, 3.2, 21.5),
            (106, 17.5, 11, -2.35, 23.8), (132, 8, 10.2, .5, 27)):
        side_x = 14 if y == 54 else 13
        for sign, depth in ((-1, left_depth), (1, right_depth)):
            box('Inset service edge', (sign*side_x, y, -14.42+depth/2),
                (1.85, 19.8, depth), DARK, .17)
        if y != 80:
            deck_width = 30.9 if y == 54 else 28.9
            depth = max(left_depth, right_depth)+1.2
            box('Upper maintenance floor', (0, y-9, -14.42+depth/2),
                (deck_width, 1.82, depth), DARK, .14)
        depth = max(left_depth, right_depth)+.42
        box('Bulkhead brow', (brow_x, y+9, -14.42+depth/2),
            (brow_width, 1.85, depth), SLATE, .16)
    for side, tanks in ((-1, ((5, 49), (65, 65))), (1, ((-5, 36), (46, 44), (86, 39)))):
        x = side*23.5
        for y, length in tanks:
            hull('Offset pressure tank', (x, y, 1), [(-length/2, 2.1), (-length/2+3.7, 3.4),
                 (length/2-3.8, 3.4), (length/2, 2.0)], 12, SLATE, (.94, 2.51))
            for offset in (-length*.31, length*.33):
                hull('Pressure tank collar', (x, y+offset, 1), [(-.7, 3.02), (-.36, 3.35),
                     (.36, 3.35), (.7, 3.02)], 12, ALLOY, (.99, 2.62))
            box('Tank data plate', (x, y-length*.17, 9.58), (4.4, 7.6, .74), PEARL, .23)
            for z in (-7, 7):
                beam('Tank service feed', (x+side*2.7, y-length*.42, z), (x+side*2.7, y+length*.42, z),
                     .72, ALLOY)
        for y, length in ((44, 20), (96, 12)):
            box('Maintenance pier deck', (side*(24+length/2), y, -2), (length, 2.1, 6.85), SLATE, .35)
            box('Pier armored nose', (side*(23.8+length), y, -2), (.62, 1.8, 6.68), PEARL, .20)
            box('Pier approach lamp', (side*(23.9+length), y, .97), (.30, .65, .37), GUIDE)
            box('Pier navigation lamp', (side*(23.7+length), y+.96, -2), (.48, .47, .61), BEACON)
    # An offset radiator tower gives the port and starboard profiles different outlines.
    box('Vertical radiator manifold', (23.55, 72.6, 5.85), (6.2, 48, 7.6), DARK, .85)
    for i in range(13):
        y = 51.1+i*3.35
        box('Vertical heat exchanger fin', (23.53, y, 5.93), (6.54, 1.01, 7.97), ALLOY, .23)
        if i in (0, 3, 6, 7, 10, 12):
            box('Vertical radiator hot edge', (23.53, y, 9.99), (5.12, .44, .13), WINDOW)


def habitat():
    hull('Habitat pressure vessel', (0, 0, 0), [(144, 9.8), (147, 13), (151, 15.9),
         (159.5, 15.9), (164.5, 13.1)], 12, SLATE, (1, .87))
    hull('Habitat observation belt', (0, 0, .05), [(151.8, 15.55), (152.4, 16.3),
         (157.4, 16.3), (158, 15.55)], 12, DARK, (1, .85))
    for face, count in enumerate((5, 2, 3, 0, 4, 2, 4, 0, 3, 2, 0, 3)):
        angle = face*math.tau/12
        def facade(u, y):
            return (math.sin(angle)*15.74 + math.cos(angle)*u, y,
                    (math.cos(angle)*15.74 - math.sin(angle)*u)*.85)
        for i in range(count):
            u = (i-(count-1)*.5)*1.31
            beam('Habitat observation window', facade(u-.49, 155.2), facade(u+.49, 155.2), .88, WINDOW)
    hull('Ceramic command cap', (0, 0, 0), [(159.6, 15.75), (160.4, 15.87),
         (164.6, 13.22)], 12, PEARL, (1, .87))
    hull('Aft command tower', (2.9, 0, -6.8), [(162.5, 10.1), (165.3, 10.45),
         (175.8, 8.45), (179.9, 6.78)], 10, PEARL, (1, .61))
    # A canted reflector fits in an exposed pocket on the forward command deck.
    start = len(PARTS)
    hull('Canted communications dish', (0, 0, 0), [(-1.82, 1.2), (-.65, 6.8),
         (0, 8.5), (.7, 8.9), (.7, 7.75), (-.09, 6.6), (-1.25, 1.1)], 20, ALLOY)
    hull('Dark dish rim', (0, 0, 0), [(.3, 8.85), (.67, 8.92), (.93, 8.74)], 20, DARK)
    beam('Dish focal receiver', (0, -1.3, 0), (0, 3.65, 0), 1.25, SLATE)
    for angle in (0, math.tau/3, 2*math.tau/3):
        beam('Dish feed support', (math.sin(angle)*6.8, .05, math.cos(angle)*6.8), (0, 3.45, 0), .28, DARK)
    # Rotate toward +Z around X, then offset toward port.
    tilt = math.radians(64)
    transform_parts(start, lambda x, y, z: (x-4.2, 170+y*math.cos(tilt)-z*math.sin(tilt),
                                              6.4+y*math.sin(tilt)+z*math.cos(tilt)))
    box('Main comms mast foot', (4, 179, -10), (2, 2, 2), DARK, .25)
    beam('Long-range communications mast', (4, 181.9, -10), (4, 207.8, -10), .89, ALLOY)
    for y in (186.5, 193, 199.7):
        box('Mast antenna collar', (4, y, -10), (1.8, 1.42, 1.8), DARK, .24)
    box('Navigation lamp', (4, 207.75, -10), (1.26, .75, 1.26), BEACON, .17)


def transform_parts(first, transform):
    # Move the geometry and preserve its original local UV mapping.
    for obj in PARTS[first:]:
        for vertex in obj.data.vertices:
            co = vertex.co
            vertex.co = point(transform(co.x, co.z, -co.y))
        obj.data.update()


def power_deck():
    hull('Lower power hub', (0, 0, 0), [(-41, 12.2), (-38, 16.5), (-23, 16.7),
         (-16, 15.2), (-13, 13)], 12, SLATE)
    hull('Power hub ceramic collar', (0, 0, 0), [(-34, 16.38), (-32, 16.95),
         (-26.5, 16.95), (-24.1, 16.7)], 12, PEARL)
    for side in (-1, 1):
        box('Coolant exchange housing', (side*8.4, -23.8, 15.1), (9.5, 7.4, 3.42), DARK, .65)
        for k in range(6):
            box('Exchange louver', (side*8.4, -26.15+k*.9, 16.9), (7.4, .32, .40), ALLOY, .065)
    for arm in range(4):
        angle = arm*math.pi/2
        beginning = len(PARTS)
        wing(arm in (0, 2))
        transform_parts(beginning, lambda x, y, z: (x*math.cos(angle)-z*math.sin(angle), y,
                                                    x*math.sin(angle)+z*math.cos(angle)))
    hull('Reactor pressure shell', (0, 0, 0), [(-56, 4.26), (-53, 9.6),
         (-42, 9.6), (-40, 8.5)], 12, SLATE)
    hull('Reactor skirt', (0, 0, 0), [(-76, 2.0), (-72, 3.5), (-60, 4.28), (-53, 4.42)], 12, ALLOY)
    for i in range(6):
        angle = i*math.tau/6
        x, z = math.sin(angle), math.cos(angle)
        beam('Reactor radial structural pipe', (x*4.25, -67, z*4.25), (x*4.25, -57.2, z*4.25), .40, DARK)
    box('Keel navigation lamp', (0, -76.75, 0), (1.5, .51, 1.5), BEACON, .13)


def wing(radiator):
    # Three tapered pressure boxes are the collision footprint of each wing.
    for start, end, center_y, height, width in ((14, 50, -29.5, 12, 14),
                                                 (50, 72, -28, 9, 10),
                                                 (72, 86, -27.2, 6.5, 7)):
        x = (start+end)/2
        length = end-start
        box('Wing panel bank shell', (x, center_y, 0), (length-.04, height-.16, width-.18), DARK, .78)
        for sign in (-1, 1):
            z = sign*(width/2-.29)
            box('Wing armored spar', (x, center_y-height*.36, z), (length-.35, .72, .68), ALLOY, .16)
            box('Wing side panel bank', (x, center_y+.4, z), (length-2.4, height*.50, .64),
                SLATE if radiator else SOLAR)
            if radiator:
                box('Radiator heat rail', (x, center_y+.1, z+sign*.325),
                    (length-4.6, height*.15, .12), WINDOW, .035)
        count = 4 if length > 25 else 2
        deck = center_y+height/2-.235
        for i in range(count):
            block = (length-2.25)/count
            px = x + (i-(count-1)*.5)*block
            box('Wing panel bank face', (px, deck, 0), (block-.48, .43, width-1.6),
                SLATE if radiator else SOLAR)
            if radiator:
                for z in (-width*.26, 0, width*.26):
                    box('Radiator heat fin', (px, deck+.225, z), (block-1.05, .34, .71), WINDOW, .10)
            else:
                box('Solar cell busbar', (px, deck+.23, 0), (block-.81, .10, .45), ALLOY, .03)
    box('Wing end cap', (84.4, -27.15, 0), (3.15, 5.7, 6.8), SLATE, .40)
    box('Wing proximity light', (85.96, -27.2, 0), (.17, .85, 4.9), GUIDE, .055)
    box('Wing navigation lamp', (84.1, -24.24, 0), (1.39, .75, 1.0), BEACON, .18)


DISTANT_PARTS = (
    'Dock structural deck', 'Dock threshold beam', 'Dock mouth diffuser', 'Striped approach sill',
    'Hangar jamb', 'Hangar rear pressure wall', 'Dock entrance armor', 'Jamb aim point',
    'Transfer deck', 'Transfer deck cargo wall', 'Cargo pressure shutter', 'Occupied pressure bulkhead',
    'Habitat armor panel', 'Occupied cabin', 'Inset service edge', 'Bulkhead brow',
    'Offset pressure tank', 'Tank data plate', 'Maintenance pier deck',
    'Pier armored nose', 'Pier navigation lamp', 'Vertical radiator manifold', 'Vertical heat exchanger fin',
    'Vertical radiator hot edge', 'Main dock identification plate', 'Habitat pressure vessel',
    'Habitat observation', 'Ceramic command cap', 'Aft command tower', 'Canted communications dish', 'Dark dish rim',
    'Dish focal receiver', 'Long-range communications mast', 'Lower power hub', 'Power hub ceramic collar',
    'Wing panel bank', 'Radiator heat rail', 'Wing end cap',
    'Wing proximity light', 'Reactor pressure shell', 'Reactor skirt', 'Navigation lamp',
    'Wing navigation lamp', 'Keel navigation lamp',
)


def lod_membership(obj):
    far = obj.name.startswith(DISTANT_PARTS)
    longest, width, _ = sorted(obj.dimensions, reverse=True)
    mid = far or (longest >= 4 and width >= .75) or obj.data.materials[0] == MATERIALS[WINDOW]
    return mid, far


def check_collision_envelope(boxes):
    """Keep the geometry of each part within one physical box and its trim clearance."""
    centers = np.array([box['position'] for box in boxes])
    half_sizes = np.array([box['size'] for box in boxes]) / 2
    low, high = centers - half_sizes, centers + half_sizes
    largest = 0.0
    outside = []
    for obj in PARTS:
        coords = np.array([(v.co.x, v.co.z, -v.co.y) for v in obj.data.vertices])
        excess = np.maximum(low - coords.min(axis=0), coords.max(axis=0) - high)
        allowance = max(0.0, float(excess.max(axis=1).min()))
        if allowance > .28:
            outside.append(f'{obj.name}: {allowance:.2f} m')
        largest = max(largest, allowance)
    if outside:
        raise ValueError('Station parts outside trim clearance:\n' + '\n'.join(outside))
    return largest


def export():
    # Keep the named authoring parts and assemble a single runtime mesh.
    boxes = json.loads(COLLISION_MANIFEST.read_text())
    trim_clearance = check_collision_envelope(boxes)
    bpy.ops.object.select_all(action='DESELECT')
    bpy.context.scene.unit_settings.system = 'METRIC'
    bpy.context.scene.world.color = (.18, .18, .18)
    for area in bpy.context.screen.areas:
        if area.type == 'VIEW_3D':
            area.spaces.active.region_3d.view_distance = 350
            area.spaces.active.region_3d.view_location = point((0, 60, 0))
    bpy.context.view_layer.update()
    vertices, faces, indices, uvs, lod_colors = [], [], [], [], []
    lod_triangles = [0, 0]
    materials = list(MATERIALS.values())
    for obj in PARTS:
        offset = len(vertices)
        data = obj.data
        vertices.extend(v.co[:] for v in data.vertices)
        mid, far = lod_membership(obj)
        # Near-white RGB membership markers survive glTF and barely tint generic viewers.
        lod_colors.extend([1 if mid else .94, 1 if far else .94, 1, 1] * len(data.vertices))
        data.calc_loop_triangles()
        lod_triangles[0] += len(data.loop_triangles) * mid
        lod_triangles[1] += len(data.loop_triangles) * far
        uvs.extend(loop.uv[:] for loop in data.uv_layers.active.data)
        material_index = materials.index(data.materials[0])
        for poly in data.polygons:
            faces.append([offset+i for i in poly.vertices])
            indices.append(material_index)
    if lod_triangles[0] > 30_000 or lod_triangles[1] > 10_000:
        raise ValueError(f'Station LODs exceed the medium/far budgets: {lod_triangles}')
    data = bpy.data.meshes.new('Outpost 01 export')
    data.from_pydata(vertices, [], faces)
    data.update()
    for mat in materials:
        data.materials.append(mat.copy())
    for poly, index in zip(data.polygons, indices):
        poly.material_index = index
    layer = data.uv_layers.new(name='Metric panel mapping')
    for loop, uv in zip(layer.data, uvs):
        loop.uv = uv
    color_name = 'LOD membership'
    color = data.color_attributes.new(name=color_name, type='FLOAT_COLOR', domain='POINT')
    color.data.foreach_set('color', lod_colors)
    obj = bpy.data.objects.new('Outpost01', data)
    bpy.context.scene.collection.objects.link(obj)
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bake_occlusion(obj)
    bpy.ops.export_scene.gltf(filepath=str(OUT / 'outpost-01.glb'), export_format='GLB',
                             use_selection=True, export_yup=True,
                             export_vertex_color='NAME', export_vertex_color_name=color_name,
                             export_cameras=False, export_lights=False, export_animations=False)
    data.calc_loop_triangles()
    low = [min(v[a] for v in vertices) for a in range(3)]
    high = [max(v[a] for v in vertices) for a in range(3)]
    report = {'triangles': len(data.loop_triangles), 'lod_triangles': lod_triangles,
              'materials': len(materials),
              'editable_parts': len(PARTS), 'collision_boxes': len(boxes),
              'max_trim_clearance_m': round(trim_clearance, 3),
              'godot_dimensions_m': [high[0]-low[0], high[2]-low[2], high[1]-low[1]],
              'glb_bytes': (OUT / 'outpost-01.glb').stat().st_size,
              'service_origin': 'Lowest main hangar; approach from +Z',
              'source': 'tools/build_station.py'}
    runtime = bpy.data.collections.new('Runtime export')
    bpy.context.scene.collection.children.link(runtime)
    bpy.context.scene.collection.objects.unlink(obj)
    runtime.objects.link(obj)
    obj.select_set(False)
    runtime.hide_viewport = True
    runtime.hide_render = True
    for img in bpy.data.images:
        if img.source == 'FILE' or img == bpy.data.images.get('occlusion'):
            img.pack()
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=str(REVIEW / 'outpost-01.blend'))
    (REVIEW / 'model-stats.json').write_text(json.dumps(report, indent=2)+'\n')
    print('STATION EXPORTED', report, flush=True)


def bake_occlusion(obj):
    """Portable geometry-derived recess shading, independent of runtime shadows.

    A separate UV set preserves metric surface mapping. Only ambient occlusion
    is baked: no sun direction, highlights, cyan glow or environment lighting.
    """
    print('Baking station recess occlusion', flush=True)
    obj.data.uv_layers.new(name='Occlusion')
    obj.data.uv_layers.active_index = 1
    bpy.ops.object.mode_set(mode='EDIT')
    bpy.ops.mesh.select_all(action='SELECT')
    bpy.ops.uv.smart_project(angle_limit=1.15, island_margin=.002)
    bpy.ops.object.mode_set(mode='OBJECT')
    ao = bpy.data.images.new('occlusion', width=2048, height=2048, alpha=False)
    ao.colorspace_settings.name = 'Non-Color'
    saved = []
    for mat in obj.data.materials:
        nodes, links = mat.node_tree.nodes, mat.node_tree.links
        target = nodes.new('ShaderNodeTexImage')
        target.image = ao
        nodes.active = target
        ambient = nodes.new('ShaderNodeAmbientOcclusion')
        ambient.inputs['Distance'].default_value = 6
        ambient.samples = 8
        emit = nodes.new('ShaderNodeEmission')
        links.new(ambient.outputs['Color'], emit.inputs['Color'])
        output = nodes.get('Material Output')
        original = output.inputs['Surface'].links[0].from_socket
        links.new(emit.outputs[0], output.inputs['Surface'])
        saved.append((mat, original, ambient, emit, target))
    for part in PARTS:
        part.hide_render = True
    scene = bpy.context.scene
    scene.render.engine = 'CYCLES'
    scene.cycles.samples = 4
    scene.render.threads_mode = 'FIXED'
    scene.render.threads = 8
    scene.render.bake.margin = 5
    bpy.ops.object.bake(type='EMIT')
    ao.filepath_raw = str(REVIEW / 'textures/occlusion.png')
    ao.file_format = 'PNG'
    ao.save()
    group = bpy.data.node_groups.new('glTF Material Output', 'ShaderNodeTree')
    group.interface.new_socket(name='Occlusion', in_out='INPUT', socket_type='NodeSocketFloat')
    for mat, original, ambient, emit, target in saved:
        nodes, links = mat.node_tree.nodes, mat.node_tree.links
        links.new(original, nodes.get('Material Output').inputs['Surface'])
        nodes.remove(ambient)
        nodes.remove(emit)
        uv = nodes.new('ShaderNodeUVMap')
        uv.uv_map = 'Occlusion'
        links.new(uv.outputs['UV'], target.inputs['Vector'])
        export_group = nodes.new('ShaderNodeGroup')
        export_group.node_tree = group
        links.new(target.outputs['Color'], export_group.inputs['Occlusion'])
    obj.data.uv_layers.active_index = 0
    for part in PARTS:
        part.hide_render = False


def build():
    OUT.mkdir(parents=True, exist_ok=True)
    REVIEW.mkdir(parents=True, exist_ok=True)
    (REVIEW / 'textures').mkdir(parents=True, exist_ok=True)
    bpy.ops.object.select_all(action='SELECT')
    bpy.ops.object.delete(use_global=False)
    surfaces()
    scene = bpy.context.scene.collection
    for label, build_section in (('Cargo decks and hangars', dock_stack),
                                 ('Habitat and comms', habitat),
                                 ('Power deck and wings', power_deck)):
        first = len(PARTS)
        build_section()
        section = bpy.data.collections.new(label)
        scene.children.link(section)
        for obj in PARTS[first:]:
            section.objects.link(obj)
            scene.objects.unlink(obj)
    export()


if __name__ == '__main__':
    build()
