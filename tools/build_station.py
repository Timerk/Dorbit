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
    palette = {
        'Pearl ceramic armor': ((.67, .69, .65), 0),
        'Slate service armor': ((.27, .36, .44), 0),
        'Titanium trim': ((.43, .46, .45), 0),
        'Graphite machinery': ((.12, .15, .16), 0),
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
            pixels[:, :, :3] = np.clip(paint, 0, 1)
            tex = nodes.new('ShaderNodeTexImage')
            tex.image = image(name.split()[0].lower(), pixels)
            links.new(tex.outputs['Color'], shader.inputs['Base Color'])
            tex = nodes.new('ShaderNodeTexImage')
            tex.image = normal
            mapping = nodes.new('ShaderNodeNormalMap')
            mapping.inputs['Strength'].default_value = .7
            links.new(tex.outputs['Color'], mapping.inputs['Color'])
            links.new(mapping.outputs['Normal'], shader.inputs['Normal'])
            tex = nodes.new('ShaderNodeTexImage')
            tex.image = finish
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


def service_bay(y, index):
    # The visible air gap follows the manifest's floors, ceilings and jambs.
    half_width = 13 if index < 3 else 12
    half_height = 9 if index == 0 else 8
    for side in (-1, 1):
        height = y + side * (half_height + 1)
        box('Dock structural deck', (0, height, 0), (2*half_width+5, 2, 29), ALLOY, .18)
        material = PEARL if index in (0, 3) else SLATE
        box('Dock threshold beam', (0, height, 14.45), (2*half_width+5, 1.65, 1.3), material, .24)
        if index == 0:
            box('Striped approach sill', (0, height+.5, 15.16),
                (2*half_width-2, .55, .13), HAZARD)
    box('Hangar rear pressure wall', (0, y, -12.5),
        (2*half_width, 2*half_height, 3), DARK, .3)
    box('Inner pressure hatch', (0, y-1, -10.8), (6.8, 11, .65), SLATE, .32)
    box('Hatch safety threshold', (0, y-6.1, -10.41), (6.3, .7, .15), HAZARD)
    box('Hatch split seal', (0, y-1, -10.45), (.16, 10.1, .2), DARK)
    for side in (-1, 1):
        x = side * (half_width+1)
        box('Hangar jamb', (x, y, 0), (2, 2*half_height+4, 29), DARK, .24)
        box('Dock entrance armor', (x, y, 14.2), (2.65, 2*half_height+3, 2.4), PEARL, .5)
        for offset in (-half_height+1.4, half_height-1.4):
            box('Jamb buffer', (x, y+offset, 15.5), (1.45, 2.1, .35), SLATE, .17)
            box('Jamb aim point', (x, y+offset, 15.7), (.8, .26, .12), GUIDE)
        for z in (-8.5, -4, 1.5, 7.5, 12.5):
            beam('Hangar rib', (side*(half_width-.24), y-half_height+.25, z),
                 (side*(half_width-.24), y+half_height-.25, z), .65, ALLOY)
            beam('Rib haunch', (side*(half_width-2), y+half_height-.35, z),
                 (side*(half_width-.24), y+half_height-2.3, z), .36, ALLOY)
            box('Tie-down rail', (side*7.2, y-half_height+.02, z), (2.0, .1, 3.2), DARK, .03)
            box('Deck approach lights', (side*7.2, y-half_height+.09, z),
                (.22, .08, 2.5), GUIDE)
            box('Hangar work lamps', (side*8.6, y+half_height-.16, z), (2.3, .16, .45), WINDOW)
        for k in range(3 if index == 0 else 2):
            box('Cargo handling locker', (side*(7.8+k*1.52), y-half_height+1.35, -8.6),
                (1.4, 2.7 + k*.5, 3), SLATE, .2)
            box('Locking bar', (side*(7.8+k*1.52), y-half_height+1.5, -7.05),
                (.12, 1.55, .16), ALLOY)
        for z in (-5.5, 6):
            box('Dock wall service trunk', (side*(half_width-.28), y-2, z), (.48, 1.1, 5), SLATE, .15)
    if index == 0:
        for side in (-1, 1):
            box('Service strip', (side*9.65, y-half_height+.04, 8),
                (1.4, .11, 11.6), HAZARD)
            box('Hangar wall photoluminescent strip', (side*(half_width-.59), y-1, 1),
                (.18, .45, 22), GUIDE)
            box('Recessed hangar work light', (side*5, y+3.1, -10.88), (1.8, .4, .18), WINDOW)
    else:
        for x in (-5.7, 5.7):
            box('Cargo hatch actuator', (x, y+1, -10.65), (1, 6, 1), ALLOY, .18)
        if index in (2, 4):
            # The sealed cargo mechanism lies against the rear collision wall.
            box('Cargo freight shutter', (0, y, -10.32), (19, 13, .52), SLATE, .18)
            for offset in (-4.2, -2.35, -.5, 1.35, 3.2, 5.05):
                box('Freight shutter slat', (0, y+offset, -9.98), (17.9, .18, .24), ALLOY)
            box('Shutter safety band', (0, y-2, -9.93), (17.7, 1, .2), HAZARD)


def dock_stack():
    levels = (0, 28, 54, 80, 106, 132)
    for index, y in enumerate(levels):
        service_bay(y, index)
    hull('Rear pressure spine', (0, 0, -14), [(-13, 9), (3, 11), (135, 11),
         (148, 9)], 12, SLATE, (1.35, .27))
    for side in (-1, 1):
        # Continuous flanking pipes tie the cargo decks into the power deck.
        for z, width in ((-7, 1.9), (5, 1.2)):
            beam('Long coolant riser', (side*19, -20, z), (side*19, 146, z), width, ALLOY)
        for level, length, depth in ((-9, 22, 16), (20, 26, 13), (47, 22, 17),
                                    (74, 25, 16), (99, 21, 12)):
            hull('Cargo flank pressure vessel', (side*23.4, level, 1),
                 [(-length/2, 3), (-length/2+2, 4), (length/2-2, 4),
                  (length/2, 2.8)], 8, SLATE, (.83, depth/8))
            box('Armored service facade', (side*23.4, level+1, 1+depth*.46),
                (5, length-6, 1.5), PEARL, .42)
            box('Recessed vertical service panel', (side*23.4, level+1, 2+depth*.46),
                (2.15, length-10, .45), DARK, .17)
            for k in range(5):
                box('Service panel vent', (side*23.4, level-4.5+k*1.15, 2.27+depth*.46),
                    (1.7, .36, .25), ALLOY, .04)
            for k in range(3 if level % 2 else 4):
                box('Occupied cabin', (side*26.53, level+4, -2.4+k*.93),
                    (.14, .55, .65), WINDOW)
            for sign in (-1, 1):
                beam('Flank lattice brace', (side*16.1, level-sign*length*.4, -7),
                     (side*22.2, level+sign*length*.4, -7), .65, DARK)
                beam('Open front support', (side*16.1, level+sign*length*.39, 7),
                     (side*22.5, level+sign*length*.33, 7), .8, ALLOY)
            for y in (level-length*.40, level+length*.40):
                beam('Coolant riser saddle', (side*17, y, -7), (side*22, y, -7), 2.15, SLATE)
        for y, length in ((44, 20), (96, 12)):
            box('Maintenance pier deck', (side*(24+length/2), y, -2),
                (length, 2.1, 6.85), SLATE, .35)
            for z in (-5.2, 1.2):
                beam('Pier edge rail', (side*25, y+1.1, z), (side*(24+length), y+1.1, z), .28, ALLOY)
                beam('Pier underbrace', (side*25, y-4, z), (side*(23+length), y-.7, z), .52, ALLOY)
            box('Pier approach lamp', (side*(23.5+length), y, 1.48), (.77, .44, .12), GUIDE)
    # One side carries the dock gantry power feed and the other a heat exchanger.
    for z in (-6.5, 6):
        beam('Dock gantry raked support', (-22, -19, z), (-26, 43, z), 1.5, SLATE)
        beam('Dock gantry tension rail', (-25, 16, z), (-20, 52, z), .74, ALLOY)
    for y in range(77, 104, 3):
        beam('Vertical heat exchanger blade', (26.45, y-.8, -8),
             (26.45, y+.8, 7.5), 1.15, DARK)
        beam('Heat exchanger trailing edge', (26.8, y-.8, -8),
             (26.8, y+.8, 7.5), .32, ALLOY)
    box('Main dock identification plate', (0, 13, 13), (17, 4.1, 2.35), PEARL, .38)
    stencil('01', 13.15, 14.2, .45)


def habitat():
    hull('Habitat pressure vessel', (0, 0, -1), [(142, 11.5), (147, 16),
         (150, 16.7), (163, 16.7), (166, 15.6), (176, 12), (181, 9.2)], 12, PEARL, (1.14, .79))
    hull('Habitat observation belt', (0, 0, -1), [(153, 16.5), (154, 17.4),
         (158.5, 17.4), (159.5, 16.5)], 12, DARK, (1.14, .79))
    for face, count in enumerate((5, 2, 3, 0, 4, 2, 4, 0, 3, 2, 0, 3)):
        angle = face * math.tau / 12
        def facade(u, y, radius):
            return ((math.sin(angle)*radius + math.cos(angle)*u)*1.14, y,
                    -1+(math.cos(angle)*radius - math.sin(angle)*u)*.79)
        for i in range(count):
            u = (i-(count-1)*.5)*1.19
            y = 156.3 + .16*(face % 3)
            beam('Habitat observation window', facade(u-.46, y, 17.12),
                 facade(u+.46, y, 17.12), .78, WINDOW)
            if (i + face) % 4 == 0:
                beam('Lower occupied cabin', facade(u-.26, y-1.45, 17), facade(u+.26, y-1.45, 17), .37, WINDOW)
        beam('Observation belt divider', facade(4.2, 153.7, 17), facade(4.2, 159.05, 17), .35, ALLOY)
    for y, radius, material in ((149.5, 17, SLATE), (160.2, 17.35, ALLOY), (172.7, 13.8, SLATE)):
        hull('Machined habitat collar', (0, y, -1), [(-.5, radius-.3),
             (-.25, radius), (.24, radius), (.5, radius-.3)], 12, material, (1.14, .79))
    for side, y, width in ((-1, 163, 9.3), (1, 147, 6.8)):
        hull('Separate life-support module', (side*20.8, y, -1),
             [(-5.3, 2), (-4, 4.7), (3, 4.7), (5.2, 3.25)], 8, SLATE, (width/9.3, 1.43))
        for z in (-4, 3):
            beam('Habitat module foundation', (side*14, y-5.8, z),
                 (side*22.5, y-4.2, z), 1.55, ALLOY)
        for x in (side*19.6, side*21, side*22.4):
            box('Life-support sight glass', (x, y, 5.31), (.82, 1.15, .16), WINDOW)
    hull('Radar drum', (0, 0, -7), [(179, 6.8), (182, 6.8), (184.2, 4.2)], 12, DARK)
    hull('Shallow radar dish', (-5, 0, -6), [(183.6, 1.2), (185, 4.9),
         (186, 5.4), (185.45, 4.1), (184.92, 1.15)], 16, ALLOY)
    beam('Radar receiver', (-5, 185, -6), (-5, 190, -6), .55, DARK)
    for x, z, top in ((4, -10, 208), (-9, -8, 198), (9, -7, 190)):
        box('Array mast root', (x, 182, z), (2.5, 5, 2.5), SLATE, .36)
        beam('Long-range communications mast', (x, 183, z), (x, top, z), .6, ALLOY)
        for offset in (3, 6.5):
            beam('Antenna dipole', (x-2.5, top-offset, z),
                 (x+2.5, top-offset, z), .22, ALLOY)
        box('Navigation lamp', (x, top, z), (.62, .65, .62), BEACON)


def power_deck():
    hull('Lower power hub', (0, 0, 0), [(-42, 13), (-39, 17),
         (-22, 17.5), (-15, 16), (-12, 13)], 12, PEARL)
    for y, radius in ((-37, 17.5), (-32, 17.7), (-25, 18), (-16, 16.7)):
        hull('Power hub structural collar', (0, y, 0), [(-.62, radius-.6),
             (-.34, radius), (.34, radius), (.62, radius-.6)], 12, SLATE)
    for side in (-1, 1):
        box('Coolant exchange housing', (side*8.4, -27.8, 15.4), (9.5, 11.4, 2.55), DARK, .65)
        for k in range(7):
            box('Exchange louver', (side*8.4, -31.6+k*1.12, 16.78), (7.4, .44, .65), ALLOY, .12)
        beam('Exposed feed line', (side*12, -43, 7), (side*12, -35, 14), 1.25, SLATE)
    for arm in range(4):
        angle = arm*math.pi/2
        beginning = len(PARTS)
        wing(arm in (0, 2))
        # Transform geometry after UV assignment to keep the panel pattern oriented.
        for obj in PARTS[beginning:]:
            for vertex in obj.data.vertices:
                x, y, z = vertex.co.x, vertex.co.z, -vertex.co.y
                vertex.co = point((x*math.cos(angle)-z*math.sin(angle), y,
                                   x*math.sin(angle)+z*math.cos(angle)))
            obj.data.update()
    hull('Reactor pressure shell', (0, 0, 0), [(-55, 6.5), (-53, 9.7),
         (-43, 13), (-40.5, 13)], 16, SLATE)
    hull('Reactor skirt', (0, 0, 0), [(-69, 3.2), (-64, 5), (-56, 7.5), (-53, 7.5)], 12, ALLOY)
    for i in range(8):
        angle = i*math.tau/8
        x, z = math.sin(angle), math.cos(angle)
        beam('Reactor radial structural pipe', (x*5, -65, z*5), (x*11, -47, z*11), .8, DARK)
        beam('Reactor telemetry slit', (x*9.6, -52.8, z*9.6), (x*11, -48, z*11), .37, GUIDE)
    beam('Keel sensor boom', (0, -85, 0), (0, -64, 0), .63, ALLOY)
    box('Keel navigation lamp', (0, -85, 0), (.56, .6, .56), BEACON)


def wing(radiator):
    for side in (-1, 1):
        beam('Wing upper truss spar', (14, -24, side*6.9), (84.5, -25, side*2.9), .93, ALLOY)
        beam('Wing lower truss spar', (14, -35, side*6.9), (84.5, -29, side*2.9), .93, SLATE)
        for x in range(17, 76, 8):
            z = side*(6.9-(x-14)*.057)
            bottom = -35+(x-14)*.084
            beam('Wing web diagonal', (x, bottom, z), (x+7, -24.5, z-.4*side), .66, ALLOY)
            beam('Wing web frame', (x, bottom, z), (x, -24.5, z), .66, PEARL)
    box('Wing root actuator', (21, -28, 0), (14, 8, 11), DARK, .55)
    box('Wing root shield', (20, -23.8, 0), (11, 1.4, 11.3), PEARL, .36)
    for x in (34, 48, 61, 74):
        width = 13.5-(x-14)*.115
        length = 11 if x < 60 else 9.5
        box('Panel bank enclosure', (x, -24.4, 0), (length, 1.5, width), ALLOY, .33)
        box('Panel bank absorber', (x, -23.61, 0), (length-.85, .28, width-.74), DARK, .09)
        if radiator:
            for i in range(9):
                box('Radiator heat pipe', (x+(i-4)*(length-.85)/9, -23.35, 0),
                    (.36, .44, width-.92), PEARL, .09)
        else:
            for side in (-1, 1):
                box('Blue photovoltaic cells', (x, -23.4, side*width*.24),
                    (length-1, .18, width*.4), SLATE, .05)
                for i in range(5):
                    box('Photovoltaic bus bar', (x+(i-2)*(length-.9)/5, -23.27, side*width*.24),
                        (.13, .1, width*.4), ALLOY)
        box('Coolant exchange coupler', (x, -26.6, 0), (3.15, 3.1, 3.5), SLATE, .35)
        beam('Underwing coolant line', (x-4, -27.6, 0), (x+4, -27.6, 0), .88, ALLOY)
    box('Wing end cap', (83, -26.65, 0), (4.1, 3.4, 6), PEARL, .42)
    box('Wing proximity light', (85.05, -26.6, 0), (.22, .55, 4.9), GUIDE)
    box('Wing navigation lamp', (82.5, -24.7, 0), (.66, .75, .66), BEACON)


DISTANT_PARTS = (
    'Dock structural deck', 'Dock threshold beam', 'Striped approach sill',
    'Hangar jamb', 'Dock entrance armor', 'Jamb aim point',
    'Rear pressure spine', 'Cargo flank pressure vessel',
    'Long coolant riser', 'Maintenance pier deck',
    'Main dock identification plate', 'Habitat pressure vessel', 'Habitat observation',
    'Separate life-support module',
    'Life-support sight glass', 'Radar drum', 'Shallow radar dish', 'Long-range communications',
    'Lower power hub', 'Coolant exchange housing',
    'Wing upper truss spar', 'Wing lower truss spar', 'Wing web diagonal',
    'Panel bank enclosure', 'Blue photovoltaic cells',
    'Wing end cap', 'Wing proximity light', 'Reactor pressure shell', 'Reactor skirt',
    'Keel sensor boom', 'Navigation lamp', 'Wing navigation lamp', 'Keel navigation lamp',
)


def lod_membership(obj):
    far = obj.name.startswith(DISTANT_PARTS)
    longest, width, _ = sorted(obj.dimensions, reverse=True)
    mid = far or (longest >= 4 and width >= .75) or obj.data.materials[0] == MATERIALS[WINDOW]
    return mid, far


def export():
    # Keep the named authoring parts and assemble a single eight-surface runtime mesh.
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
              'editable_parts': len(PARTS), 'collision_boxes': len(json.loads(COLLISION_MANIFEST.read_text())),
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
