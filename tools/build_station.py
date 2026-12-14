"""Build the Outpost 01 hero mesh and its portable Godot export.

Blender -b --factory-startup --python tools/build_station.py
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
REVIEW = Path(os.environ.get('DORBIT_STATION_ART_OUT', ROOT / 'art/station-hero-landmark'))
COLLISION_MANIFEST = OUT / 'outpost-01-collision.json'
MATERIALS = {}
PARTS = []
HUB_TIES = set()
FINISH_REPEAT_METERS = 23.0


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


def panel_finish(x, y):
    """Meter-scale access panels with stepped joints and captive fasteners."""
    # The same joint field drives paint, roughness and normal relief. Broad
    # unbroken areas keep it from turning into a grid at approach distance.
    relief = np.zeros_like(x, dtype=float)
    tint = np.ones_like(relief)
    for left, bottom, right, top, notch, tone in (
            (7, 26, 132, 205, 18, .94), (141, 27, 207, 204, 6, 1.07),
            (225, 28, 477, 103, 13, .98), (268, 115, 478, 325, 29, 1.06),
            (7, 223, 199, 470, 24, 1.03), (228, 352, 342, 466, 15, .90),
            (352, 352, 478, 466, 8, .97)):
        u, v = x-left, y-bottom
        w, h = right-left, top-bottom
        joint = np.minimum.reduce((u, v, w-u, h-v, u+h-v-notch, w-u+v-notch))
        tint[joint > 0] = tone
        tint[abs(joint) <= 1] *= .63
        tint[joint == 3] *= 1.13
        relief[abs(joint) <= 1] = -.16
        relief[joint == 3] = .06
        for cx, cy in ((7, 7), (w-7, h-7)):
            bolt = (u-cx)**2+(v-cy)**2
            tint[bolt <= 7] = .48
            tint[bolt <= 1] = 1.23
            relief[bolt <= 7] = -.2
    return relief, tint


def cabin_glass():
    """Lit office glazing, with a solid strip reserved for non-window indicators."""
    y, x = np.indices((128, 512))
    pixels = np.ones((*x.shape, 4))
    u, v = (x % 112)/112, y/128
    color = np.array(((.99, .78, .54), (.70, .83, .91), (1, .84, .64), (.97, .68, .38)))
    pane = np.minimum(x//112, 3)
    light = .51+.39*v+.12*np.cos(5*u+pane)
    light[(v < .2) | (v > .91)] *= .41
    light[(v > .77) & (v < .86) & (u > .18) & (u < .82)] = 1.3
    light[(u < .06) | (u > .94) | (abs(u-.32) < .017)] *= .16
    light[(v < .42) & (u > .59) & (u < .82)] *= .22
    pixels[:, :, :3] = np.clip(color[pane]*light[:, :, None], 0, 1)
    pixels[x >= 448, :3] = (.95, .67, .44)
    return image('cabin-glass', pixels)


def surfaces():
    rng = np.random.default_rng(831)
    size = 512
    y, x = np.indices((size, size))
    tau = math.tau / size
    grain = rng.normal(0, .016, (size, size))
    mottling = (.5 + .18 * np.sin(tau * (2*x + y))
                + .13 * np.sin(tau * (x - 3*y))
                + .10 * np.cos(tau * (7*x + 4*y))
                + .06 * np.sin(tau * (11*x - 9*y)))
    streaks = (.5 + .5 * np.sin(tau * (37*x + y))) ** 5
    runoff = (.5 + .5 * np.cos(tau * (5*x - 2*y))) ** 3 * streaks * mottling
    chipped = (grain > .031) & (mottling > .61)
    relief, tint = panel_finish(x, y)
    height = grain * .8 + .09*mottling - .08*runoff + relief
    dx = (np.roll(height, -1, 1) - np.roll(height, 1, 1)) * 1.4
    dy = (np.roll(height, -1, 0) - np.roll(height, 1, 0)) * 1.4
    normals = np.stack((-dx, -dy, np.ones_like(dx)), axis=-1)
    normals /= np.linalg.norm(normals, axis=-1)[:, :, None]
    pixels = np.ones((size, size, 4))
    pixels[:, :, :3] = normals * .5 + .5
    normal = image('normal', pixels, False)
    # glTF uses the separately baked UV2 for AO and UV1 for roughness/metal.
    pixels[:, :, 0] = 1
    pixels[:, :, 1] = np.clip(.41 + .29*mottling + .13*runoff - .23*chipped - relief, 0, 1)
    pixels[:, :, 2] = .25 + .42*chipped
    finish = image('finish', pixels, False)
    cell_x, cell_y = x % 96, y % 64
    cell_gaps = (cell_x < 3) | (cell_y < 3)
    cell_bus = (cell_x == 33) | (cell_x == 65)
    pixels[:, :, 1] = np.where(cell_gaps, .64, .26 + .055*mottling)
    pixels[:, :, 2] = .41
    solar_finish = image('solar-finish', pixels, False)
    palette = {
        'Pearl ceramic armor': ((.60, .65, .66), 0),
        'Slate service armor': ((.27, .36, .46), 0),
        'Cobalt enamel': ((.063, .21, .46), 0),
        'Titanium trim': ((.46, .50, .51), 0),
        'Graphite machinery': ((.22, .27, .29), 0),
        'Solar laminate': ((.075, .14, .30), 0),
        'Hazard markings': ((.87, .53, .16), 0),
        'Cyan guidance': ((.065, .60, .85), 2.45),
        'Habitat windows': ((.73, .40, .16), .75),
        'Amber navigation': ((1, .21, .045), 3.2),
        'Hull stencil': ((.025, .042, .059), 0),
        'Warm diffuser': ((.89, .57, .25), 1.15),
    }
    # Layered diffusion survives without bloom: a bright tube rolls off into a
    # dark gasket, with opaque ends and a fine segmented lens.
    u, v = (x + .5) / size, (y + .5) / size
    spread = np.exp(-((v - .5) / .24) ** 2)
    end_fade = np.clip(np.minimum(u, 1-u) * 24, 0, 1)
    lens_ribs = .87 + .13 * np.sin(28 * math.tau * u) ** 2
    lens = (.035 + .965 * spread * end_fade * lens_ribs)[:, :, None]
    for name, (color, glow) in palette.items():
        mat = bpy.data.materials.new(name)
        mat.use_nodes = True
        mat.diffuse_color = (*color, 1)
        nodes, links = mat.node_tree.nodes, mat.node_tree.links
        shader = nodes.get('Principled BSDF')
        shader.inputs['Base Color'].default_value = (*color, 1)
        if name in ('Cyan guidance', 'Warm diffuser'):
            pixels[:, :, :3] = np.asarray(color) * lens
            tex = nodes.new('ShaderNodeTexImage')
            tex.image = image(name.split()[0].lower() + '-lens', pixels)
            tex.extension = 'EXTEND'
            links.new(tex.outputs['Color'], shader.inputs['Base Color'])
            links.new(tex.outputs['Color'], shader.inputs['Emission Color'])
            shader.inputs['Emission Strength'].default_value = glow
            shader.inputs['Roughness'].default_value = .38
            shader.inputs['Metallic'].default_value = 0
        elif name == WINDOW:
            tex = nodes.new('ShaderNodeTexImage')
            tex.image = cabin_glass()
            links.new(tex.outputs['Color'], shader.inputs['Base Color'])
            links.new(tex.outputs['Color'], shader.inputs['Emission Color'])
            shader.inputs['Emission Strength'].default_value = 1.18
            shader.inputs['Roughness'].default_value = .27
        elif glow:
            shader.inputs['Emission Color'].default_value = (*color, 1)
            shader.inputs['Emission Strength'].default_value = glow
        elif name == 'Hull stencil':
            shader.inputs['Roughness'].default_value = .72
            shader.inputs['Metallic'].default_value = 0
        else:
            variation = (.82 + mottling * .24 + grain - .26*runoff) * tint
            paint = np.asarray(color) * variation[:, :, None]
            paint[chipped] = .80 * np.asarray(color) + np.array((.10, .10, .09))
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
            mapping.inputs['Strength'].default_value = .12 if name == 'Solar laminate' else .85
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
    # Keep weathering vertical on walls. Phase offsets break up matching
    # assemblies, while warning and solar trim retain a finer projection.
    repeat = 6.4 if material in (HAZARD, SOLAR) else FINISH_REPEAT_METERS
    phase = (sum(ord(char) for char in name) % 101) / 101
    uv = data.uv_layers.new(name='Metric panel mapping')
    for poly in data.polygons:
        reference = Vector((0, 0, 1)) if abs(poly.normal.z) < .75 else Vector((0, 1, 0))
        u = reference.cross(poly.normal).normalized()
        v = poly.normal.cross(u)
        for loop_index in poly.loop_indices:
            co = data.vertices[data.loops[loop_index].vertex_index].co
            uv.data[loop_index].uv = (co.dot(u) / repeat + phase, co.dot(v) / repeat)
    if material == WINDOW:
        if name in ('Dispatch window', 'Freight gallery', 'Drum observation glazing',
                    'Spine cabin light', 'Gallery aft light', 'Aft spine cabin light'):
            pane = (len(PARTS)*7+int(vertices[0][1])) % 4
            for poly in data.polygons:
                # Normalize the planar mapping across each pane, including
                # angled glazing on the eight facets of the habitat.
                coords = [uv.data[i].uv.copy() for i in poly.loop_indices]
                low = Vector((min(p.x for p in coords), min(p.y for p in coords)))
                high = Vector((max(p.x for p in coords), max(p.y for p in coords)))
                for i, p in zip(poly.loop_indices, coords):
                    u = (p.x-low.x)/(high.x-low.x)
                    v = (p.y-low.y)/(high.y-low.y)
                    uv.data[i].uv = ((112*pane+3+106*u)/512, .02+.96*v)
        else:
            for loop in uv.data:
                loop.uv = (.94, .5)
    obj = bpy.data.objects.new(name, data)
    bpy.context.scene.collection.objects.link(obj)
    PARTS.append(obj)
    return obj


def bay_surfaces():
    """Paint the bay across its full width and depth at a fixed UV scale."""
    size = 1024
    y, x = np.indices((size, size), dtype=np.float32)
    u, v = (x + .5) / size, (y + .5) / size
    rng = np.random.default_rng(413)
    noise = rng.normal(0, .011, u.shape).astype(np.float32)
    cloud = (.47*np.sin(8*u + 5*v) + .28*np.cos(19*u - 13*v)
             + .15*np.sin(38*u + 21*v) + .10*np.cos(63*u - 28*v))
    for deck in (False, True):
        layout = (
            [(0, .18, [.17, .41, .70, .83]), (.18, .63, [.19, .81]),
             (.63, .80, [.19, .48, .81]), (.80, 1, [.15, .34, .57, .81])]
            if deck else
            [(0, .20, [.18, .32, .54, .74, .91]), (.20, .43, [.14, .49, .69, .88]),
             (.43, .83, [.24, .58, .86]), (.83, 1, [.10, .42, .69, .80])]
        )
        distance = np.empty_like(u)
        tone = np.empty_like(u)
        for bottom, top, cuts in layout:
            for left, right in zip([0, *cuts], [*cuts, 1]):
                region = (u >= left) & (u < right) & (v >= bottom) & (v < top)
                edge = np.minimum.reduce((u-left, right-u, v-bottom, top-v))
                distance[region] = edge[region]
                tone[region] = rng.uniform(-.135, .12)

        seam = distance < .0016
        edge = (distance >= .0016) & (distance < .006)
        scuffs = edge & (cloud + .19*np.sin(164*u + 212*v) + noise > .22)
        pitting = .5 + .5*np.sin(173*u + 61*v) * np.cos(138*v - 34*u)
        grime = np.exp(-distance/.017) * (.44 + .35*cloud) * pitting
        if not deck:
            for center, source in ((.17, .46), (.35, .76), (.596, .64), (.757, .64), (.88, .40)):
                drip = np.exp(-((u-center)/.026)**2) * np.exp(-np.maximum(source-v, 0)*7)
                strands = .27 + .73*np.sin(890*u + 19*v)**4
                grime += drip * strands * (v < source) * .68

        # Baked corner contacts and fixture spill are tied to the room, so
        # they also read on Compatibility with graphics options at default.
        corners = np.minimum(u, 1-u)
        near_floor = np.minimum(v, 1-v)
        occlusion = .94 - .34*np.exp(-corners/.052) - .36*np.exp(-near_floor/.082)
        base = np.array((.36, .38, .36) if deck else (.22, .31, .40), dtype=np.float32)
        diffuse = (.91 + tone + .20*cloud + noise - .40*grime - .53*seam) * occlusion
        paint = diffuse[:, :, None] * base
        paint[scuffs] += (.14, .14, .12)
        if deck:
            pool = np.exp(-((u-.50)/.22)**2 - ((v-.33)/.22)**2)
            paint += pool[:, :, None] * np.array((.12, .13, .12))
            pad = (abs(u-.50) > .198) & (abs(u-.50) < .209)
            pad &= ((v > .20) & (v < .32)) | ((v > .54) & (v < .63))
            hazard = (abs(u-.50) > .365) & (abs(u-.50) < .405) & (v < .20)
            paint[pad] = (.45, .47, .41)
            paint[hazard & ((u*13+v*15) % 1 < .52)] = (.54, .34, .09)
            stencil_mark(paint, u, v, "LZ", (.477, .61), (.0043, .0070))
            # Resurfaced center lane, worn stop bars and retractable lift covers.
            lane = abs(u-.50) < .155
            paint[lane] *= (.78, .82, .83)
            bars = (abs(u-.5) < .18) & ((abs(v-.19) < .008) | (abs(v-.70) < .006))
            chevrons = (abs(u-.5) < .075) & (abs((v-.25) % .085 - abs(u-.5)*.8) < .009) & (v > .25) & (v < .50)
            worn_paint = (bars | chevrons) & (cloud + .23*noise*40 > -.43)
            paint[worn_paint] = .27*paint[worn_paint] + (.51, .38, .20)
            wheel_tracks = np.exp(-((abs(u-.5)-.082)/.019)**2)
            paint *= (1 - .27*wheel_tracks*(.58+.42*np.cos(14*v)**2))[:, :, None]
            for center, depth, width in ((.17, .72, .077), (.82, .4, .10), (.18, .37, .055)):
                hatch = np.maximum(abs(u-center)/width, abs(v-depth)/.075)
                paint[(hatch < 1) & (hatch > .93)] *= .34
                paint[hatch <= .93] *= (.74, .82, .85)
                paint[(hatch < .86) & (hatch > .70) & ((u*177) % 1 < .48)] += (.06, .06, .055)
        else:
            # Match the wall guide run and the warmer overhead lamps. These
            # pools carry through deep shadow even without indirect lighting.
            spill = np.exp(-((v-.444)/.138)**2) * (.72 + .28*np.cos(22*u)**2)
            warm = np.exp(-((v-.81)/.26)**2) * (.35 + .65*np.sin(9*u+.4)**4)
            paint += spill[:, :, None] * np.array((.014, .062, .087))
            paint += warm[:, :, None] * np.array((.078, .056, .031))
            stencil_mark(paint, u, v, "A1", (.61, .65), (.0055, .012))
            stencil_mark(paint, u, v, "L1", (.31, .29), (.0025, .005))

        height = np.clip(distance/.007, 0, 1)*.43 - seam*.12 + noise*.12 - grime*.03
        dy, dx = np.gradient(height)
        normals = np.stack((-dx*2.7, -dy*2.7, np.ones_like(dx)), axis=-1)
        normals /= np.linalg.norm(normals, axis=-1)[:, :, None]
        pixels = np.ones((*u.shape, 4), dtype=np.float32)
        pixels[:, :, :3] = np.clip(paint, 0, 1)
        suffix = 'deck' if deck else 'wall'
        albedo = image(f'bay-{suffix}', pixels)
        pixels[:, :, :3] = normals*.5+.5
        normal = image(f'bay-{suffix}-normal', pixels, False)
        pixels[:, :, 0] = 1
        pixels[:, :, 1] = np.clip(.70 + .15*cloud + .26*tone + .16*grime - .23*scuffs, 0, 1)
        pixels[:, :, 2] = .21 + .30*scuffs
        finish = image(f'bay-{suffix}-finish', pixels, False)

        name = 'Bay deck' if deck else 'Bay cladding'
        mat = bpy.data.materials.new(name)
        mat.use_nodes = True
        nodes, links = mat.node_tree.nodes, mat.node_tree.links
        shader = nodes.get('Principled BSDF')
        color_tex = nodes.new('ShaderNodeTexImage')
        color_tex.image = albedo
        links.new(color_tex.outputs['Color'], shader.inputs['Base Color'])
        if not deck:
            links.new(color_tex.outputs['Color'], shader.inputs['Emission Color'])
            shader.inputs['Emission Strength'].default_value = .22
        normal_tex = nodes.new('ShaderNodeTexImage')
        normal_tex.image = normal
        mapping = nodes.new('ShaderNodeNormalMap')
        links.new(normal_tex.outputs['Color'], mapping.inputs['Color'])
        links.new(mapping.outputs['Normal'], shader.inputs['Normal'])
        finish_tex = nodes.new('ShaderNodeTexImage')
        finish_tex.image = finish
        channels = nodes.new('ShaderNodeSeparateColor')
        links.new(finish_tex.outputs['Color'], channels.inputs['Color'])
        links.new(channels.outputs['Green'], shader.inputs['Roughness'])
        links.new(channels.outputs['Blue'], shader.inputs['Metallic'])
        MATERIALS[name] = mat


def frame_surface():
    """Paint unique wear across the port and starboard jambs and their nameplate."""
    y, x = np.indices((1024, 512), dtype=np.float32)
    column = np.floor(x * 3 / 512)
    u, v = (x + .5) * 3 / 512 - column, (y + .5) / 1024
    rng = np.random.default_rng(108)
    grain = rng.normal(0, .009, v.shape)
    cloud = .51*np.sin(12*u+25*v+2*column) + .29*np.cos(29*u-74*v) + .20*np.sin(81*u+31*v)
    oil = np.exp(-((u-.24-.26*column)/.24)**2) * (.5+.5*np.cos(66*u+8*v))**4
    oil *= .36 + .64*np.sin(v*18+column)**4
    edge = np.exp(-np.minimum(u, 1-u)/.09)
    bare = (edge > .42) & (cloud+grain*18 > .19)
    scratches = (np.cos(365*u+37*v) > .975) & (cloud > .34)
    shade = .91 + .14*cloud + grain - .43*oil - .27*edge
    shade[column == 2] = .94 + .09*cloud[column == 2] + grain[column == 2]
    paint = shade[:, :, None] * np.array((.54, .58, .54))
    paint[bare & (column != 2)] += (.24, .24, .21)
    paint[scratches] += (.11, .13, .12)
    pixels = np.ones((*v.shape, 4), dtype=np.float32)
    pixels[:, :, :3] = np.clip(paint, 0, 1)
    mat = bpy.data.materials.new(FRAME)
    mat.use_nodes = True
    nodes, links = mat.node_tree.nodes, mat.node_tree.links
    shader = nodes.get('Principled BSDF')
    tex = nodes.new('ShaderNodeTexImage')
    tex.image = image('bay-frame', pixels)
    tex.extension = 'EXTEND'
    links.new(tex.outputs['Color'], shader.inputs['Base Color'])
    shader.inputs['Roughness'].default_value = .68
    shader.inputs['Metallic'].default_value = .19
    MATERIALS[FRAME] = mat


def stencil_mark(paint, u, v, text, origin, scale):
    glyphs = {
        'A': ('01110', '11011', '11011', '11011', '11111', '11011', '11011'),
        '1': ('00110', '01110', '00110', '00110', '00110', '00110', '01111'),
        'L': ('11000', '11000', '11000', '11000', '11000', '11000', '11111'),
        'Z': ('11111', '00011', '00110', '01100', '11000', '11000', '11111'),
    }
    x, y = origin
    width, height = scale
    for index, character in enumerate(text):
        for row, pattern in enumerate(reversed(glyphs[character])):
            for col, cell in enumerate(pattern):
                if cell == '1':
                    left = x + (index*6 + col)*width
                    bottom = y + row*height
                    mask = (u >= left) & (u < left+width) & (v >= bottom) & (v < bottom+height)
                    paint[mask] = .25*paint[mask] + (.39, .41, .36)


def bay_skin(name, center, across, up, material):
    center, across, up = Vector(center), Vector(across), Vector(up)
    corners = ((0, 0), (1, 0), (1, 1), (0, 1))
    panel = mesh(name, [tuple(center + (u-.5)*across + (v-.5)*up) for u, v in corners],
                 [(0, 1, 2, 3)], material)
    for loop, uv in zip(panel.data.uv_layers.active.data, corners):
        loop.uv = uv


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
COBALT = 'Cobalt enamel'
SLATE = 'Slate service armor'
SOLAR = 'Solar laminate'
ALLOY = 'Titanium trim'
DARK = 'Graphite machinery'
HAZARD = 'Hazard markings'
GUIDE = 'Cyan guidance'
WINDOW = 'Habitat windows'
BEACON = 'Amber navigation'
STENCIL = 'Hull stencil'
WORK = 'Warm diffuser'
FRAME = 'Bay frame enamel'


def frame_plate(name, center, size, bevel, column, bay_y):
    part = box(name, center, size, FRAME, bevel)
    for loop in part.data.loops:
        x, _, y = part.data.vertices[loop.vertex_index].co
        u = (x-center[0])/size[0] + .5
        v = (y-center[1])/size[1] + .5 if column == 2 else (y-bay_y)/21 + .5
        part.data.uv_layers.active.data[loop.index].uv = ((column+.025+.95*u)/3, .025+.95*v)


def hull(name, center, profile, sides, material, aspect=(1, 1), smooth=False):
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
    obj = mesh(name, vertices, faces, material)
    if smooth:
        # UV distance follows the elliptical cross-section. Round the number
        # of repeats so the wrap seam is phase-aligned on opposite sides.
        largest_ring = max(range(len(profile)), key=lambda ring: profile[ring][1]) * sides
        xy = [Vector((vx-x, vz-z)) for vx, _, vz in vertices[largest_ring:largest_ring+sides]]
        distances = [0.0]
        for a, b in zip(xy, xy[1:] + xy[:1]):
            distances.append(distances[-1] + (b-a).length)
        ratio = max(1, round(distances[-1] / FINISH_REPEAT_METERS)) / distances[-1]
        axial = [(y + x*.57 + z*.21) / FINISH_REPEAT_METERS]
        mean_aspect = sum(aspect) / 2
        for (start_y, start_r), (end_y, end_r) in zip(profile, profile[1:]):
            length = math.hypot(end_y-start_y, (end_r-start_r)*mean_aspect)
            axial.append(axial[-1] + length / FINISH_REPEAT_METERS)
        uv = obj.data.uv_layers.active.data
        for poly in list(obj.data.polygons)[2:]:
            poly.use_smooth = True
            i = poly.vertices[0] % sides
            for corner, (loop, vertex) in enumerate(zip(poly.loop_indices, poly.vertices)):
                u = distances[i + (corner in (0, 3))] * ratio
                uv[loop].uv = (u, axial[vertex // sides])
    return obj


def stencil(y, z, scale):
    # Export both glyphs as geometry so their counters stay crisp at any
    # megapixel count. Keep the zero closed at small screen sizes.
    outer = [(-1.02, -.50), (-.54, -.50), (-.38, -.34), (-.38, .34),
             (-.54, .50), (-1.02, .50), (-1.18, .34), (-1.18, -.34)]
    inner = [(-.93, -.28), (-.63, -.28), (-.60, -.25), (-.60, .25),
             (-.63, .28), (-.93, .28), (-.96, .25), (-.96, -.25)]
    vertices = outer + inner
    faces = [(i, (i+1)%8, (i+1)%8+8, i+8) for i in range(8)]
    start = len(vertices)
    vertices.extend([(-.31, -.50), (.53, -.50), (.53, -.32), (.25, -.32),
                     (.25, .50), (.05, .50), (-.26, .26), (-.15, .11),
                     (.05, .27), (.05, -.32), (-.31, -.32)])
    faces.append(tuple(range(start, len(vertices))))
    mesh('Outpost hull identification', [(scale*(x+.325), y+scale*h, z) for x, h in vertices],
         faces, STENCIL)


def fixture(name, center, length, width, axis, normal, material=GUIDE):
    """Recess a UV-mapped lens between the lips of a beveled metal housing."""
    origin = Vector(center)
    u, n = Vector(axis), Vector(normal)
    v = n.cross(u)

    def housing(suffix, h, depth, long, wide, thick, finish, bevel):
        size = abs_vector(u)*long + abs_vector(v)*wide + abs_vector(n)*thick
        box(name + suffix, tuple(origin+v*h+n*depth), size, finish, bevel)

    housing(' housing', 0, 0, length, width, .16, DARK, .045)
    for side in (-1, 1):
        housing(' lip', side*width*.43, .065, length*.97, width*.14, .14, ALLOY, .012)
    for side in (-1, 1):
        end = origin + u*(length*.47*side) + n*.068
        size = abs_vector(u)*(length*.06) + abs_vector(v)*width*.8 + abs_vector(n)*.12
        box(name + ' end cap', tuple(end), size, ALLOY)
    lens = mesh(name + ' lens', [tuple(origin+n*.086 + u*(s*length*.44) + v*(t*width*.36))
                                 for s, t in ((-1, -1), (1, -1), (1, 1), (-1, 1))],
                [(0, 1, 2, 3)], material)
    for loop, uv in zip(lens.data.uv_layers.active.data, ((0, 0), (1, 0), (1, 1), (0, 1))):
        loop.uv = uv


def abs_vector(vector):
    return Vector(tuple(abs(component) for component in vector))


def conduit(name, points, width, material):
    """Run a low-sided tube through bends with shared mitered rings."""
    path = [Vector(p) for p in points]
    segments = [(end-start).normalized() for start, end in zip(path, path[1:])]
    axis = segments[0].cross(segments[1]).normalized()
    tangents = [segments[0], *((a+b).normalized() for a, b in zip(segments, segments[1:])), segments[-1]]
    sides = 8
    vertices = []
    for p, tangent in zip(path, tangents):
        across = tangent.cross(axis).normalized()
        normal = across.cross(tangent)
        vertices.extend(tuple(p + width/2*(normal*math.cos(i*math.tau/sides)
                                           + across*math.sin(i*math.tau/sides)))
                        for i in range(sides))
    faces = [tuple(reversed(range(sides))), tuple(range(len(vertices)-sides, len(vertices)))]
    for ring in range(len(path)-1):
        faces.extend((ring*sides+i, ring*sides+(i+1)%sides,
                      (ring+1)*sides+(i+1)%sides, (ring+1)*sides+i) for i in range(sides))
    return mesh(name, vertices, faces, material)


def dock_hardware(y):
    """Docking hardware lives on the jambs and parking edges of the service lane."""
    for side, bay_z in ((-1, 2.4), (1, -3.2)):
        box('Docking clamp cradle', (side*13.39, y-4.1, bay_z),
            (1.13, 2.35, 3.34), DARK, .15)
        for offset in (-1.05, 1.05):
            z = bay_z+offset
            beam('Docking clamp jaw', (side*13.55, y-5.0, z-.47),
                 (side*12.98, y-3.35, z+.32), .47, ALLOY)
            box('Docking clamp shoe', (side*12.93, y-3.18, z+.39), (.37, .44, .68), HAZARD)
        box('Clamp locked indicator', (side*12.78, y-4.24, bay_z), (.12, .29, .42), BEACON)
        for h, stop in ((2.20, 7.3), (2.92, 3.85), (3.51, 10.1)):
            conduit('Hangar cable run', [(side*13.22, y+h-1.6, -9.6), (side*12.93, y+h-.6, -9.6),
                                          (side*12.93, y+h, -8.78), (side*12.93, y+h, stop)],
                    .20, ALLOY if h < 3 else HAZARD)
        for z in (-6.5, -.8, 4.5):
            box('Cable saddle', (side*13.04, y+2.86, z), (.48, 1.78, .35), DARK)
        for x, z, width, depth in ((side*10.4, bay_z-2.0, 1.35, 1.67),
                                   (side*11.55, bay_z+2.4, 1.16, 2.44)):
            box('Berth tie-down recess', (x, y-8.945, z), (width+.24, .08, depth+.24), DARK)
            box('Berth access hatch', (x, y-8.85, z), (width, .13, depth), SLATE, .02)
            for dx in (-.34, .34):
                box('Berth hatch pull', (x+dx*width, y-8.765, z), (.13, .07, .42), ALLOY)


def flight_line():
    """Recessed pad tracks, dispatch gallery and human-scale berth fittings."""
    for side in (-1, 1):
        # A service race along the exposed outer jamb. Leave the docking
        # clearance unchanged by sinking it into the original wall plane.
        for z, height, finish in ((-10.5, 14.5, SLATE), (-5.8, 17.2, COBALT),
                                  (4.8, 13.5, SLATE), (10.3, 17.8, PEARL)):
            box('Bay outrigger', (side*15.01, -.64, z), (.25, height, 4.15), finish)
            box('Bay outrigger vent', (side*15.16, height*.28, z), (.09, 3.15, 2.92), DARK)
            for h in range(5):
                box('Bay outrigger louver', (side*15.22, height*.28+(h-2)*.55, z),
                    (.085, .26, 2.41), ALLOY)
            box('Bay outrigger ticket', (side*15.16, -height*.31, z), (.065, .59, 2.38), HAZARD)
        for z in (-1.88, -.84, 1.24):
            beam('Cargo supply trunk', (side*15.02, -8.95, z), (side*15.02, 8.95, z),
                 .45, ALLOY if z < 0 else COBALT)
        for h in (-8.3, -3.2, 1.2, 7.8):
            box('Cargo trunk clamp', (side*15.06, h, -.28), (.43, .48, 4.88), DARK)
        x = side*4.68
        box('Lift rail channel', (x, -8.97, 1.8), (.86, .07, 24.9), DARK)
        for dx in (-.34, .34):
            box('Lift running edge', (x+dx, -8.92, 1.8), (.065, .065, 24.9), ALLOY)
        for i in range(12):
            z = -9.48+i*2.03
            box('Lift runner insert', (x, -8.92, z), (.40, .085, 1.68), SLATE)
            box('Rail alignment tab', (x, -8.89, z+.85), (.57, .09, .12),
                WINDOW if i % 3 == 2 else ALLOY)
        # A narrow, sealed dispatch booth in each jamb. The two sides have
        # different working levels. All fittings stay in the wall envelope.
        height = 1.84 if side > 0 else 3.18
        box('Dispatch glazing gasket', (side*12.86, height, 8.67), (.17, 2.26, 9.84), STENCIL)
        for i in range(7):
            z = 4.68+i*1.32
            box('Dispatch window', (side*12.76, height, z), (.04, 1.15, 1.14),
                WINDOW if (i+side) % 5 else SLATE)
            box('Dispatch sill', (side*12.76, height-.79, z), (.06, .16, 1.28), ALLOY)
            box('Dispatch sun shade', (side*12.76, height+.82, z), (.08, .27, 1.28), COBALT)
        for z in (4.11, 6.75, 12.02):
            beam('Dispatch brace', (side*12.80, height-1.10, z-.38),
                 (side*12.80, height+1.10, z+.14), .14, DARK)
        for z in (-4.2, 4.9, 10.1):
            box('Deck utility gutter', (side*10.4, -8.955, z), (2.65, .082, 1.66), DARK)
            for slot in range(7):
                box('Deck utility grate', (side*10.4, -8.89, z+(slot-3)*.214), (2.46, .10, .086), ALLOY)
        # Twin flush traffic lights and stacked dog locks at the mouth.
        for y in (-5.85, 5.86):
            box('Docking interlock', (side*13.97, y, 14.66), (1.36, 1.60, .12), DARK)
            for slot in range(3):
                box('Docking interlock blade', (side*13.97, y+(slot-1)*.39, 14.74),
                    (.98, .16, .055), ALLOY if slot else WINDOW)
        for x in (4.2, 6.4):
            box('Sill latch', (side*x, -10.06, 14.682), (1.49, .85, .09), DARK)
            box('Sill latch cap', (side*x, -10.03, 14.73), (1.18, .51, .062), SLATE)
        # Separate the upper cargo berth visually from the departure lane.
        for i in range(4):
            y = 21.68 + i*4.13
            box('Freight lift tread', (side*14.03, y, 14.53), (1.80, 3.73, .19),
                HAZARD if i == 0 else SLATE)
            box('Freight lift guide', (side*14.38, y, 14.65), (.45, 2.62, .13), ALLOY)
            box('Freight lift signal', (side*13.68, y, 14.66), (.16, 2.31, .12), WINDOW)
        for i in range(5):
            x = side*(1.1 + i*2.27)
            box('Freight gallery gasket', (x, 32.6, -10.90), (2.25, 2.15, .16), STENCIL)
            box('Freight gallery', (x, 32.6, -10.78), (1.78, 1.21, .075),
                WINDOW if (i+side) % 4 else COBALT)


def dock_roof(y):
    """Keep the exposed roof legible from the launch camera and high approaches."""
    for x, z, width, depth in ((-9.2, 4.7, 7.8, 11.6), (7.2, 2.8, 10.1, 15.4),
                                (-3.4, -7.3, 9.5, 6.4), (7.8, -8.8, 5.3, 4.6)):
        box('Dock roof service recess', (x, y+11.028, z), (width, .065, depth), DARK)
        box('Dock roof access cover', (x, y+11.086, z), (width-.33, .10, depth-.37), SLATE, .02)
        for side in (-1, 1):
            box('Dock roof cover latch', (x+side*(width*.5-.48), y+11.16, z),
                (.42, .08, min(depth*.55, 3.2)), ALLOY)
    for x in (-10.9, 8.6):
        box('Dock roof service marking', (x, y+11.035, 11.1), (6.6, .060, .69), HAZARD)
    for x in (-12.6, 12.6):
        fixture('Dock roof position light', (x, y+11.05, 12.6),
                1.65, .49, (1, 0, 0), (0, 1, 0), WORK)


def service_bay(y):
    # The floor, ceiling, and jambs follow the only open bay visible in flight.
    for side in (-1, 1):
        height = y + side*10
        box('Dock structural deck', (0, height, 0), (31, 2, 29), ALLOY, .18)
        box('Dock threshold beam', (0, height, 14.14), (30.7, 1.65, .9), SLATE, .24)
        for x in (-11, 11):
            box('Striped approach sill', (x, height+.5, 14.60), (5, .42, .08), HAZARD)
        for x in (-7.6, 0, 7.6):
            box('Dock threshold closure', (x, height, 14.59), (6.6, 1.18, .18), ALLOY, .07)
    box('Hangar rear pressure wall', (0, y, -12.5), (26, 18, 3), DARK, .12)
    bay_skin('Hangar rear skin', (0, y, -10.97), (26, 0, 0), (0, 18, 0), 'Bay cladding')
    bay_skin('Hangar deck skin', (0, y-8.97, 1.75), (26, 0, 0), (0, 0, -25.5), 'Bay deck')
    box('Inner pressure hatch', (0, y-1, -11.12), (6.8, 11, .38), SLATE, .12)
    box('Hatch safety threshold', (0, y-6.1, -10.92), (6.3, .7, .07), HAZARD)
    box('Hatch split seal', (0, y-1, -10.9), (.16, 10.1, .06), DARK)
    box('Hatch lintel', (0, y+5, -11.01), (9.25, .71, .35), ALLOY, .087)
    fixture('Hatch overhead work light', (0, y+5.73, -10.93),
            4.65, .61, (1, 0, 0), (0, 0, 1), WORK)
    for side in (-1, 1):
        box('Hatch latch post', (side*3.86, y-.75, -11.02), (.77, 11.7, .34), ALLOY, .12)
        for offset in (-4.65, 2.9):
            box('Hatch locking dog', (side*3.33, y+offset, -10.83),
                (1.34, .68, .18), PEARL, .065)
        box('Air return plenum', (side*7.9, y+.1, -11.08), (4.72, 3.1, .30), SLATE, .10)
        for offset in (-.87, -.29, .29, .87):
            box('Air return recessed louver', (side*7.9, y+.1+offset, -10.9),
                (4.06, .25, .18), DARK, .04)
        x = side*14
        box('Hangar jamb', (x, y, 0), (2, 22, 29), SLATE, .12)
        box('Dock entrance armor', (x, y, 14.04), (2.12, 21, .92), SLATE, .24)
        bay_skin('Hangar full wall skin', (side*12.964, y, 1.75),
                 (0, 0, side*25.5), (0, 18, 0), 'Bay cladding')
        vent_z = -4.8 if side == -1 else 4.2
        box('Bay side extraction grille', (side*12.92, y+3.45, vent_z),
            (.25, 2.05, 4.3), DARK, .075)
        for offset in (-.64, -.21, .21, .64):
            box('Bay side grille slat', (side*12.81, y+3.45+offset, vent_z),
                (.13, .17, 3.8), ALLOY, .023)
        box('Bay wall utility enclosure', (side*12.92, y-4.9, -5.5),
            (.18, 3.9, 3.55), ALLOY, .07)
        box('Bay utility recessed face', (side*12.818, y-4.9, -5.5),
            (.05, 3.5, 3.14), DARK, .017)
        box('Bay utility hazard tag', (side*12.78, y-3.68, -5.5),
            (.045, .34, 1.75), HAZARD)
        column = int(side > 0)
        for bottom, top, width in ((-9.2, -6.7, 1.76), (-6.5, -2.1, 1.48),
                                   (-1.9, 3.2, 1.24), (3.4, 6.9, 1.51), (7.1, 9.2, 1.82)):
            height = top-bottom
            center = (x-side*(1.82-width)*.33, y+(top+bottom)/2, 14.31)
            frame_plate('Chamfered jamb armor', center, (width, height, .68), .21, column, y)
            box('Recessed jamb catch', (x+side*.67, y+bottom+.42, 14.57),
                (.24, .45, .23), DARK, .068)
        # Two long amber jamb lights identify the service entrance even when
        # the deck is edge-on. The cyan header still matches the lane inside.
        fixture('Dock approach beacon', (x-side*.12, y, 14.64),
                7.72, 1.14, (0, 1, 0), (0, 0, 1), BEACON)
        for offset in (-7.88, 7.89):
            fixture('Jamb aim point', (x, y+offset, 14.64), 1.20, .43, (1, 0, 0), (0, 0, 1), WORK)
        for z in (-8.8, -1.6, 5.7, 11.6):
            box('Hangar wall rib', (side*12.98, y, z), (.44, 17.62, .83), ALLOY, .14)
            for h in (-7.3, 5.9):
                box('Hangar rib shoe', (side*12.97, y+h, z), (.49, 2.02, 1.40), SLATE, .16)
        for z in (-5.7, 2.0, 8.8):
            box('Hangar recessed panel surround', (side*12.96, y+2.35, z),
                (.28, 4.68, 3.42), SLATE, .086)
            box('Hangar recessed panel insert', (side*12.81, y+2.37, z),
                (.045, 3.48, 2.70), DARK)
        for z in (-8.5, -3.4, 3.5, 8.4, 12.5):
            box('Tie-down rail', (side*7.2, y-9.035, z), (1.68, .16, 3.2), DARK, .03)
            fixture('Deck approach lights', (side*7.2, y-8.95, z), 2.78, .60, (0, 0, 1), (0, 1, 0))
            fixture('Hangar work lamps', (side*8.6, y+8.91, z), 2.7, .58, (1, 0, 0), (0, -1, 0), WORK)
        for z, depth in ((-7.5, 6.35), (1.25, 10.63), (10.7, 7.5)):
            box('Overhead fire partition', (side*5.25, y+9.01, z),
                (10.12, .28, depth), SLATE, .10)
        for k in range(3):
            load_x = side*(7.8+k*1.52)
            box('Flush cargo services', (load_x, y-7+k*.25, -11.69),
                (1.4, 2.7 + k*.5, 1.64), SLATE, .18)
            box('Cargo services locking bar', (load_x, y-7+k*.25, -10.86),
                (.14, 1.6, .055), ALLOY)
        for z in (-8, -4.4, -.8, 2.8, 6.4, 10):
            fixture('Recessed wall guide diffuser', (side*12.86, y-1, z),
                    3.42, .76, (0, 0, 1), (-side, 0, 0))
        fixture('Recessed hangar work light', (side*5, y+3.1, -10.95),
                2.15, .55, (1, 0, 0), (0, 0, 1), WORK)
    frame_plate('Main dock identification plate', (0, y+10, 14.53),
                (5.2, 1.81, .39), .12, 2, y)
    stencil(y+10, 14.756, 1.46)
    for x in (-9.1, 9.1):
        fixture('Dock mouth diffuser', (x, y+9.8, 14.64), 5.2, 1.02, (1, 0, 0), (0, 0, 1))
    dock_hardware(y)
    dock_roof(y)


def transfer_facade():
    y = 28
    box('Gallery aft shield', (0, y, -13.35), (25.78, 15.6, 1.24), COBALT, .42)
    box('Gallery aft chase', (0, y+2.55, -14.02), (25, 3.2, .23), DARK, .07)
    for side in (-1, 1):
        for row in (-1.42, -.5, .52, 1.4):
            box('Aft duct louver', (side*9.2, y-5.0+row, -14.19), (3.76, .25, .13), ALLOY)
        box('Aft duct recess', (side*9.2, y-5.0, -14.05), (4.4, 4.3, .24), DARK, .07)
        for i in range(3 + side % 3):
            box('Gallery aft light', (side*(1.9+i*1.72), y+2.55, -14.17),
                (1.22, .72, .10), WINDOW)
        beam('Gallery aft rib', (side*3, y-7, -14.02), (side*12, y-.25, -14.02), .38)
        x = side*14
        box('Spine fairing', (x, y, -8.6), (2.12, 19.7, 11.6), COBALT, .55)
        outer = x+side*1.04
        for index, z in enumerate((-11.4, -7.6, -5.8)):
            span = 4.1+index*1.12
            offset = -2 if index % 2 else 1.2
            box('Transfer equipment cassette', (outer-side*.055, y+offset, z),
                (.49, span, 1.25), (ALLOY, DARK, PEARL)[index])
            box('Transfer cassette inspection latch', (outer+side*.16, y+offset+span*.23, z),
                (.12, .44, .72), SLATE)
        conduit('Transfer service bypass', [(outer, y-8.1, -12.6), (outer, y-8.1, -8.5),
                (outer, y-7.15, -7.55), (outer, y+5.9, -7.55), (outer, y+7.05, -6.4),
                (outer, y+7.05, -4.1)], .39, HAZARD)
        fixture('Transfer side lamp', (x, y, 14.54), 9.2, .96,
                (0, 1, 0), (0, 0, 1), WORK)
        for z in (-6, 1, 8):
            box('Transfer lane', (side*9, y-7.94, z), (.35, .09, 5.2), WINDOW)
            box('Transfer service rail', (side*12.81, y+1.6, z),
                (.12, .39, 5.7), WINDOW)


def cheek(name, outline, back, front, side, finish):
    """Mirrored, cut-to-profile armour on the forward face of a deck."""
    n = len(outline)
    vertices = [(side*x, y, z) for z in (back, front) for x, y in outline]
    faces = [tuple(reversed(range(n))), tuple(range(n, 2*n))]
    faces.extend((i, (i+1)%n, (i+1)%n+n, i+n) for i in range(n))
    if side < 0:
        faces = [tuple(reversed(f)) for f in faces]
    mesh(name, vertices, faces, finish)


def launch_fascia():
    """Reinforce the sill above the cradle and flank the 01 plate."""
    for side in (-1, 1):
        cheek('Sill load plate', [(7.61, -9.43), (9.13, -10.96), (14.33, -10.96),
              (15.22, -10.07), (15.22, -9.39), (13.98, -9.39), (13.39, -9.81),
              (10.13, -9.81), (9.64, -9.43)], 14.42, 14.71, side, COBALT)
        cheek('Sill corner insert', [(9.62, -10.05), (10.21, -10.72), (13.76, -10.72),
              (14.43, -10.05)], 14.64, 14.76, side, ALLOY)
        for x in (10.58, 11.14, 11.7):
            box('Sill bolt recess', (side*x, -10.39, 14.76), (.27, .27, .039), DARK)
        cheek('Identification bracket', [(2.63, 9.16), (4.21, 9.16), (6.21, 10.69),
              (6.21, 10.97), (3.31, 10.97), (2.63, 10.34)], 14.48, 14.73, side, COBALT)
        cheek('Identification inlay', [(3.12, 9.47), (3.96, 9.47), (5.52, 10.68),
              (4.68, 10.68)], 14.68, 14.76, side, PEARL)
        for x in (2.94, 3.39):
            box('Identification telltale', (side*x, 10.14, 14.75), (.18, .24, .047), WINDOW)


def clearance_marks():
    """Mark the edges of the through-passages, keeping their centres dark."""
    for side in (-1, 1):
        # Matching stops turn around the forward corners onto the roof
        # and soffit. Repeat them at the aft exit of the through-slot.
        for y in (11.025, 17.97):
            for z in (-13.72, 13.72):
                box('Slot clearance stripe', (side*14.14, y, z), (1.84, .08, 1.12), HAZARD)
        for y in (10.45, 18.93):
            box('Slot corner stripe', (side*14.14, y, 14.60), (1.84, .76, .34), HAZARD)
        # Wrap the stripe onto the jamb and lift faces beside each side slot.
        for y in (0, 28):
            box('Side clearance stripe', (side*15.17, y, 10.3), (.10, 2.45, 3.24), HAZARD)
        for y in (-7.45, 7.45, 22.3, 34.7):
            box('Flange clearance stripe', (side*20.08, y, 6.7), (.10, 2.45, 4.12), HAZARD)


def freight_sign():
    """Backlit parcel with a split lid on the shutter below the dispatch gallery."""
    box('Freight sign backplate', (2.4, 28.36, -10.83), (6.6, 6.02, .14), STENCIL)
    # Leave dark gutters between the faces of the carton. The constant
    # indicator swatch in the windows atlas stays readable in deep shadow.
    for outline in (
            [(.16, -2.60), (2.38, -1.49), (2.38, 1.01), (.16, -.10)],
            [(-2.38, -1.49), (-.16, -2.60), (-.16, -.10), (-2.38, 1.01)],
            [(0, .18), (.92, .64), (-1.28, 1.74), (-2.20, 1.28)],
            [(1.28, .82), (2.20, 1.28), (0, 2.38), (-.92, 1.92)]):
        mesh('Freight sign glyph', [(2.4+x, 28.36+y, -10.73) for x, y in outline],
             [(0, 1, 2, 3)], WINDOW)


def freight_apron():
    """Leave the through-slot open. Expose the guideways and freight hoists above it."""
    for side in (-1, 1):
        # A long sloping lip and a shorter counterweight break the straight
        # sill. Keep the lip clear of the cargo floor at y=20.
        cheek('Freight apron spar', [(2.8, 19.56), (4.2, 18.18), (12.8, 17.86),
              (15.24, 18.47), (15.24, 19.89), (3.18, 19.89)], 13.82, 14.62, side, COBALT)
        cheek('Freight apron blade', [(4.28, 19.36), (5.26, 18.51), (11.64, 18.24),
              (12.86, 19.36)], 14.55, 14.71, side, PEARL)
        cheek('Hoist corner shoe', [(12.17, 18.14), (13.27, 18.14),
              (15.18, 18.66), (15.18, 19.83), (13.68, 19.83)], 14.59, 14.74, side, ALLOY)
        for i in range(3):
            x = side*(6.18+i*.56)
            beam('Hoist cooling slot', (x, 18.66, 14.72), (x+side*.36, 19.16, 14.72), .11, DARK)
        fixture('Freight limit light', (side*1.52, 18.98, 14.56),
                2.26, .55, (1, 0, 0), (0, 0, 1), WORK)
        # The underside is in shadow on departure. Give each rail a pair of
        # flush work lamps and carry its striped stops around the leading edge.
        for z, span in ((11.9, 3.8), (2, 14.8), (-9.8, 7.6)):
            box('Hoist guide bed', (side*9.68, 17.84, z), (2.64, .18, span), DARK)
            for dx in (-1.12, 1.12):
                box('Hoist running rail', (side*(9.68+dx), 17.77, z), (.16, .08, span), ALLOY)
        for z in (11.9, -3.2):
            # A flat lens set into the bed avoids stacking another housing
            # below the soffit's trim allowance.
            bay_skin('Hoist work strip', (side*9.68, 17.721, z),
                     (0, 0, 3.1), (-.54, 0, 0), WORK)
        box('Hoist stop', (side*9.68, 18.03, 14.48), (2.01, .43, .48), HAZARD)
        for x in (4.2, 12.96):
            box('Roof guide socket', (side*x, 11.09, 13.8), (1.25, .17, .85), DARK)
            box('Roof position strip', (side*x, 11.18, 13.81), (.82, .09, .28), WINDOW)
        # Deep, faceted jambs tied into the lower deck and upper spine.
        for y in (20, 36):
            flip = 1 if y == 20 else -1
            outline = [(12.89, y-.34*flip), (15.14, y-.34*flip), (15.14, y+4.72*flip),
                       (14.69, y+4.72*flip), (12.89, y+.96*flip)]
            cheek('Freight lift knuckle', outline[::flip], 12.36, 14.74, side, SLATE)
        for z, height in ((5.9, 13.5), (10.4, 17.7)):
            box('Freight lift casing', (side*15.02, 28.1, z), (.31, height, 3.91), COBALT)
            for h in (22.65, 33.55):
                box('Lift inspection cover', (side*15.18, h, z), (.14, 1.34, 3.31), ALLOY)
        for z in (-1.85, -.82):
            beam('Lift supply trunk', (side*15.02, 19.3, z), (side*15.02, 37, z), .46, ALLOY)


def tank_foundations():
    """Seat the two long pressure columns on the wing roots."""
    for side in (-1, 1):
        x = side*23.5
        box('Tank plinth', (x, -23.02, 0), (6.48, 1.23, 12.65), DARK, .38)
        box('Tank plinth seat', (x, -22.27, 0), (6.42, .61, 11.58), ALLOY)
        for sign in (-1, 1):
            z = sign*4.85
            box('Tank plinth pier', (x, -20.53, z), (4.35, 4.26, 1.38), COBALT)
            for dx in (-2.72, 2.72):
                beam('Tank plinth stay', (x+dx, -22.85, z+sign*.82),
                     (x+dx*.53, -16.22, z), .79, ALLOY)
            box('Tank pedestal inset', (x, -21.17, z+sign*.71), (3.63, 1.1, .2), DARK)
            box('Tank pedestal lamp', (x, -21.17, z+sign*.84), (2.42, .21, .14), WINDOW)
        # A recessed vertical flange behind the ladder catches the silhouette
        # at the narrowest part of the tank, between the two pressure vessels.
        for base, top in ((-21.7, -9.45), (-9.13, 9.18), (9.54, 20.05), (20.36, 38.8)):
            h = top-base
            box('Tank inboard flange', (side*20.97, base+h*.5, 5.61),
                (1.73, h, 6.93), SLATE, .29)
            box('Flange leading edge', (side*20.37, base+h*.5, 9.01),
                (.61, h-.5, .47), ALLOY)
            for y in (base+.77, top-.77):
                box('Flange shear key', (side*20.99, y, 9.27), (1.75, .57, .41), DARK)
                box('Shear key warning', (side*20.51, y, 9.5), (.61, .26, .09), HAZARD)
        # A circular inspection hatch between each ladder and its outboard
        # riser. Stagger them to follow the different pressure vessel lengths.
        center = side*23.65
        level = 11.6 if side < 0 else .7
        box('Tank hatch backing', (center, level, 8.29), (2.62, 3.35, 3.21), COBALT, .35)
        first = len(PARTS)
        hull('Tank hatch rim', (0, 0, 0), [(9.72, 1.26), (10.08, 1.26), (10.2, 1.13)], 20, ALLOY)
        hull('Tank hatch seal', (0, 0, 0), [(10.17, .99), (10.23, .99)], 20, DARK)
        hull('Tank hatch cover', (0, 0, 0), [(10.21, .83), (10.26, .78)], 20, SLATE)
        transform_parts(first, lambda x, y, z: (center+x, level-z, y))
        for i in range(8):
            angle = math.tau*i/8
            box('Hatch locking pin', (center+1.06*math.cos(angle), level+1.06*math.sin(angle), 10.22),
                (.13, .13, .1), HAZARD if i % 2 else DARK)
        box('Hatch state indicator', (center, level+1.43, 9.91), (.82, .13, .13), WINDOW)


def bay_cradle():
    """Splayed steel ties run from the circular hub to the rectangular deck."""
    for side in (-1, 1):
        for fore in (-1, 1):
            # Keep the outer trusses near the sill. Inboard of this the deck
            # hides their full height when looking down on the departure.
            for x, z, dx, dz in ((8.1, 13.05, 2.1, .84), (12.2, 3.4, 1.15, .55)):
                foot = (side*x, -13.1, fore*z)
                head = (side*(x+dx), -10.97, fore*(z+dz))
                box('Cradle deck socket', head, (3.93, .46, 1.52), DARK)
                cheek('Cradle hub shoe', [(x-1.6, -16.26), (x+1.24, -16.26),
                      (x+1.94, -15.36), (x+1.94, -13.07), (x-1.94, -13.07), (x-1.94, -15.8)],
                      foot[2]-1.8, foot[2]+1.8, side, COBALT)
                box('Cradle lower flange', foot, (3.87, .32, 3.59), ALLOY)
                for offset, spread, finish in ((-.62, -1.52, PEARL), (.62, 1.52, PEARL),
                                                (0, 0, ALLOY)):
                    start = (foot[0]+side*offset, foot[1], foot[2])
                    end = (head[0]+side*spread, head[1], head[2])
                    HUB_TIES.add(beam('Cradle tie', start, end, .54, finish))
                box('Cradle socket lamp', (head[0], -11.11, head[2]+fore*.78),
                    (1.49, .16, .08), WINDOW)
                if z > 10:
                    for offset in (-1.47, 1.47):
                        beam('Cradle gusset', (foot[0]+offset, -15.26, fore*14.64),
                             (foot[0]+offset, -17.48, fore*12.69), .47, ALLOY)
                box('Cradle service cover', (foot[0], -14.52, foot[2]+fore*1.8),
                    (2.45, 1.71, .31), SLATE, .09)
                for y in (-14.86, -14.34):
                    box('Cradle service slot', (foot[0], y, foot[2]+fore*1.97),
                        (1.91, .21, .11), DARK)


def cargo_module(x, y, z, width, material):
    """Container in the cargo wall recess, with deep ribs and lifting eyes."""
    box('Transfer cargo container', (x, y, z), (width, 3.4, 1.65), material, .20)
    for dx in (-.43, -.17, .17, .43):
        box('Transfer container rib', (x+dx*width, y, z+.78), (.13, 3.12, .23), ALLOY)
    for dy in (-1.32, 1.32):
        box('Transfer container lifting socket', (x, y+dy, z+.84), (width*.35, .29, .16), DARK)
    box('Transfer container ID tag', (x-width*.27, y+.55, z+.87), (.46, .40, .12), HAZARD)


def maintenance_pier(side, y, length):
    # Drop the grating into the frame so the edge guards fit under the collider top.
    x = side*(24+length/2)
    box('Maintenance pier deck', (x, y-.34, -2), (length, 1.42, 6.85), SLATE, .35)
    box('Pier armored nose', (side*(23.8+length), y, -2), (.62, 1.8, 6.68), PEARL, .20)
    fixture('Pier approach lamp', (side*(23.88+length), y, .97),
            .62, .42, (0, 0, 1), (side, 0, 0))
    box('Pier navigation lamp', (side*(23.7+length), y+.96, -2), (.48, .47, .61), BEACON)
    for z in (-5.1, 1.1):
        box('Pier handrail', (x, y+1.12, z), (length-2.1, .14, .14), ALLOY)
        for offset in (-.42, -.24, .12, .34):
            box('Pier handrail post', (x+length*offset, y+.72, z), (.16, .86, .16), ALLOY)
        for offset, span in ((-.29, .26), (.22, .39)):
            box('Pier cable tray', (x+length*offset, y-.47, z), (length*span, .42, .61), DARK)
    for i in range(7):
        box('Pier antiskid grid', (x+(i-3)*length*.115, y+.377, -2), (.20, .06, 3.5), ALLOY)


def tank_service_shield(x, y, length, side):
    """Split crossover armor follows the tank wall around the pressure feeds."""
    for angle, arc, offset, rise, material in (
            (.13, .52, .11, .26, DARK), (.18, .44, .12, .23, ALLOY),
            (.70, .29, .17, .11, PEARL), (2.54, .38, -.10, .20, COBALT)):
        base = y + offset*length
        top = base + rise*length
        angles = [angle+arc*i/4 for i in range(5)]
        if side > 0:
            angles = [-a for a in reversed(angles)]
        radius = 3.48 if material == DARK else 3.51
        vertices = [(x+math.sin(a)*radius*.99, h, 1+math.cos(a)*radius*2.65)
                    for h in (base, top) for a in angles]
        mesh('Tank crossover armor', vertices,
             [(i, i+1, i+6, i+5) for i in range(4)], material)
    for depth in (-5.85, 7.6):
        x_outer = x+side*2.91
        bottom, top = y+length*.04, y+length*.29
        box('Tank feed housing', (x_outer, (bottom+top)/2, depth),
            (.98, top-bottom, 1.33), SLATE, .19)
        for offset in (.08, .58, .86):
            box('Tank feed coupling', (x_outer+side*.37, bottom+(top-bottom)*offset, depth),
                (.24, .65, 1.48), ALLOY)
        box('Tank feed status beacon', (x_outer+side*.49, bottom+(top-bottom)*.24, depth),
            (.21, .29, .56), BEACON)


def dock_stack():
    service_bay(0)
    transfer_facade()
    flight_line()
    # The transfer deck stays open, with dark framing and a recessed cargo wall.
    for x in (-14, 14):
        box('Transfer deck pillars', (x, 28, 0), (2, 20, 28.9), DARK, .25)
        direction = 1 if x > 0 else -1
        for z in (-7.35, -1.05, 5.25, 11.55):
            box('Transfer deck wall cassette', (x-direction*.98, 30, z),
                (.24, 12.15, 5.58), SLATE, .10)
            box('Transfer deck sill', (x-direction, 23.86, z),
                (.37, .82, 5.52), ALLOY, .075)
    for y in (19, 37):
        box('Transfer deck deckplate', (0, y, 0), (30.9, 2, 29), DARK, .19)
        if y == 37:
            box('Transfer deck fascia', (0, y, 14.12), (29, 1.13, .88), SLATE, .17)
        for x in (-10.9, -5.45, 0, 5.45, 10.9):
            box('Transfer soffit cassette', (x, y-1, -.44), (5.1, .34, 27.1), SLATE, .13)
            for z in (-8.2, 1.2, 10.6):
                box('Transfer soffit seam cover', (x, y-1.12, z), (4.55, .21, .53), ALLOY, .05)
    for x, z, length in ((-4.9, -6.7, 5.6), (5.7, 2.6, 3.8)):
        fixture('Transfer overhead work light', (x, 35.88, z), length, .62,
                (1, 0, 0), (0, -1, 0), WORK)
    for offset in (0, .51):
        x = -6.63 + offset
        conduit('Transfer soffit cable feed', [(x, 35.83, -12.7), (x, 35.83, -7.3),
                (x-1.6, 35.83, -5.7), (x-1.6, 35.83, 9.3)], .17, ALLOY)
    box('Transfer deck cargo wall', (0, 28, -12.12), (26, 16, 2.24), DARK, .14)
    box('Cargo pressure shutter', (2.4, 27, -11.04), (17, 12, .28), SLATE, .08)
    for offset in (-5, -3.25, -1.5, .25, 2.0, 3.75, 5.5):
        box('Cargo shutter louver', (2.4, 27+offset, -10.88), (16.5, .25, .085), ALLOY)
    box('Cargo shutter warning band', (2.4, 24.7, -10.89), (16.6, .92, .085), HAZARD)
    for x, y, width, material in ((-9.75, 22.7, 4.65, COBALT), (-9.3, 26.1, 4.14, ALLOY),
                                   (10.12, 21.74, 3.2, SLATE)):
        cargo_module(x, y, -11.74, width, material)
    for x, z, span in ((-6.1, -2.5, 11.6), (7.4, 1.8, 15.4), (0, 8.75, 5.2)):
        box('Transfer deck recessed tracks', (x, 20.045, z), (.76, .12, span), SLATE)
        box('Transfer deck inset track', (x, 20.12, z), (.32, .047, span-.68), DARK)
        for dz in (-.41, .40):
            box('Transfer deck walk markings', (x, 20.065, z+span*dz), (2.42, .032, .23), HAZARD)
    for side, tanks in ((-1, ((5, 49), (65, 65))), (1, ((-5, 36), (46, 44), (86, 39)))):
        x = side*23.5
        # A continuous aft feed and alternating insulation jackets join
        # the separate tank lobes into two vertical spines.
        box('Tank backbone', (x, 43, -6.1), (5.7, 131.5, 3.5), COBALT, .73)
        for base, length in ((-19, 13), (13, 16), (42, 8), (74, 20)):
            hull('Tank insulation', (x, base, 1), [(0, 2.95), (1.3, 3.4),
                 (length-1, 3.4), (length, 3.1)], 20, COBALT, (.99, 2.65), smooth=True)
            hull('Tank safety band', (x, base+2, 1), [(0, 3.44), (1.24, 3.44)],
                 20, PEARL, (.99, 2.65), smooth=True)
        for y, length in tanks:
            half = length/2
            hull('Offset pressure tank', (x, y, 1), [(-half, 1.85), (-half+.62, 2.49),
                 (-half+1.88, 3.01), (-half+3.7, 3.32), (-half+5.25, 3.4),
                 (half-5.2, 3.4), (half-3.5, 3.29), (half-1.74, 2.99),
                  (half-.58, 2.43), (half, 1.8)], 24, SLATE, (.94, 2.51), smooth=True)
            for offset in (-length*.31, length*.33):
                hull('Pressure tank collar', (x, y+offset, 1), [(-.7, 3.09), (-.36, 3.35),
                     (.36, 3.35), (.7, 3.09)], 32, ALLOY, (.99, 2.62), smooth=True)
            box('Tank data plate', (x, y-length*.17, 9.45), (4.4, 7.6, .72), ALLOY, .23)
            for offset in (-2.05, 0, 2.05):
                box('Tank diagnostics panel', (x, y-length*.17+offset, 9.81),
                    (3.15, 1.55, .16), SLATE, .075)
                box('Tank diagnostics latch', (x-side*.9, y-length*.17+offset, 9.9),
                    (.38, 1.06, .08), PEARL, .023)
            for z in (-7, 7):
                beam('Tank service feed', (x+side*2.7, y-length*.42, z), (x+side*2.7, y+length*.42, z),
                     .72, ALLOY)
            for z, sign in ((-6.9, -1), (8.3, 1)):
                outer = x+side*2.6
                conduit('Tank pressure manifold', [(x, y-length*.24, z), (outer-side*.72, y-length*.24, z),
                       (outer, y-length*.20, z+sign*.44), (outer, y+length*.21, z+sign*.44),
                       (outer-side*.69, y+length*.25, z), (x, y+length*.25, z)],
                        .55, COBALT if sign < 0 else ALLOY)
                for h in (-.17, .08, .19):
                    box('Tank manifold bracket', (outer, y+h*length, z), (.89, .78, 1.33), DARK, .16)
            tank_service_shield(x, y, length, side)
        for y, length in ((44, 20), (96, 12)):
            maintenance_pier(side, y, length)
    # Offset stacks form broad lobes in profile and leave gaps between modules.
    for x, y, z, height in ((23.55, 60.2, 5.3, 22), (23.55, 88.8, 4.9, 24),
                            (-23.55, 25.8, -3.2, 21), (-23.55, 92.4, 4.4, 27)):
        box('Vertical radiator manifold', (x, y, z), (6.45, height, 8.9), DARK, .89)
        for offset in (-.37, -.22, -.07, .08, .23, .38):
            box('Vertical heat exchanger fin', (x, y+offset*height, z-.12),
                (6.67, 1.07, 9.38), ALLOY, .28)
        for offset in (-.40, .40):
            fixture('Vertical radiator hot edge', (x, y+offset*height, z+4.68),
                    5.12, .66, (1, 0, 0), (0, 0, 1), WORK)


def tank_plumbing(x, side):
    """Split feed, exposed flanges and service ladders along the tank fronts."""
    for base, top in ((-15, -3), (6, 22), (32, 46), (73, 91)):
        for i, width in enumerate((.52, .28)):
            outer = x+side*(2.68-i*.64)
            conduit('Tank riser', [(x+side*.62, base, 9.94), (outer-side*.58, base, 9.94),
                    (outer, base+.87, 9.94), (outer, top-.86, 9.94),
                    (outer-side*.58, top, 9.94), (x+side*.62, top, 9.94)],
                    width, ALLOY if i == 0 else COBALT)
        for h in (base+1.6, top-1.6, (base+top)/2):
            box('Tank riser clamp', (x+side*2.35, h, 7.24), (1.55, .50, 6.03), DARK)
            box('Tank ladder hanger', (x-side*1.88, h, 7.01), (1.40, .26, 5.40), SLATE)
            box('Tank riser tag', (x+side*2.35, h, 10.27), (.95, .18, .018), HAZARD)
        for dx in (-2.44, -1.32):
            beam('Tank ladder stringer', (x+side*dx, base, 9.62), (x+side*dx, top, 9.62), .14, DARK)
        for i in range(int((top-base)/.64)):
            box('Tank ladder tread', (x-1.88*side, base+.27+i*.64, 9.64), (1.28, .10, .16), ALLOY)
        for h in (base+.42, top-.42):
            box('Tank inspection port', (x-side*1.88, h, 7.22), (1.6, .48, 5.72), DARK)
            box('Tank inspection light', (x-side*1.88, h, 10.12), (1.18, .18, .10), WINDOW)


def forward_services():
    """Armour islands on either side of the inset utility chase."""
    for x, width, spans, finish in (
            (-12.3, 7.7, [(46, 61), (64, 88), (92, 113)], PEARL),
            (-5.85, 4.1, [(50, 71), (77, 95), (97, 114)], SLATE),
            (7.2, 10.3, [(44, 58), (61, 82), (87, 104), (106, 115)], COBALT)):
        for bottom, top in spans:
            y = (bottom+top)/2
            box('Spine frontal armor ribbon', (x, y, 17.45), (width, top-bottom, 3.95), finish, .66)
            box('Spine access recess', (x, bottom+2.35, 19.44), (width*.72, 2.45, .13), DARK)
            for i in range(4):
                box('Spine intake fin', (x, bottom+1.6+i*.48, 19.54), (width*.65, .21, .11), ALLOY)
            box('Spine corner patch', (x-width*.26, top-1.21, 19.45), (width*.28, .74, .10), HAZARD)
    for x, diameter, finish in ((-2.22, 1.38, ALLOY), (-.81, .78, COBALT), (.39, .87, PEARL)):
        beam('Utility trunk', (x, 43, 18.39), (x, 115, 18.39), diameter, finish)
        for y in range(47, 115, 8):
            box('Utility flange', (x, y, 18.45), (diameter+.30, .65, diameter+.35), SLATE)
    for y, start, count in ((62.5, -15.6, 4), (74, -7.5, 2), (90, -15.6, 4),
                            (59.5, 2.85, 5), (84.5, 2.85, 5)):
        box('Spine cabin recess', (start+count*.93, y, 17.75), (count*1.86, 2.89, 2.8), STENCIL)
        for i in range(count):
            box('Spine cabin light', (start+.85+i*1.86, y, 19.18), (1.45, 1.05, .14),
                WINDOW if (i+int(y)) % 5 else SLATE)
    for side in (-1, 1):
        x = side*18.6
        for y in (46, 61, 76, 91, 106):
            beam('Spine crossbrace', (x-1.66, y, 15.92), (x+1.66, y+7, 15.92), .66, ALLOY)
            beam('Spine return brace', (x+1.66, y+7, 15.92), (x-1.66, y+14, 15.92), .66, ALLOY)


def pressure_hull():
    """Solid service hull and contrasting machinery shoulders above the transfer bay."""
    box('Main pressure spine', (0, 82.4, -3), (42, 89.2, 38), COBALT, 3.2)
    box('Forward spine armor', (-2, 80, 12.9), (32, 75.6, 7.6), DARK, 1.3)
    forward_services()
    for side in (-1, 1):
        tank_plumbing(side*23.5, side)
    for side, center_y, depth in ((-1, 68, 28), (1, 62, 33)):
        x = side*19
        box('Machinery shoulder', (x, center_y, -5), (31, 37, depth), COBALT, 3.6)
        face = -5+depth/2
        box('Shoulder relief panel', (x+side*5, center_y-2, face-.25),
            (14.5, 23, .9), PEARL, .13)
        box('Shoulder heat shield', (x+side*6.4, center_y+4, face+.04),
            (11.4, 12.2, .28), DARK)
        for offset in (-4.2, -2.2, 0, 2.2, 4.2):
            box('Shoulder radiator rib', (x+side*6.4, center_y+4+offset, face+.14),
                (9.72, .48, .24), ALLOY)
        for z in (-14, 3.1):
            box('Shoulder position beacon', (side*34.54, center_y-8, z),
                (.32, 1.50, 1.22), BEACON)
    for side in (-1, 1):
        for y, rail_height in ((56, 3.25), (78, 5), (103, 7)):
            box('Aft spine armor cassette', (side*9.5, y, -21.87), (15.5, 8.3, .64), SLATE)
            if y != 56:
                for x in (-5.4, -2.7, 0, 2.7, 5.4):
                    box('Aft spine cabin light', (side*9.5+x, y, -22.23),
                        (1.55, .81, .065), WINDOW)
            beam('Aft spine running rail', (side*17, y-2, -22.03),
                 (side*17, y-2+rail_height, -22.03), .37, WINDOW)


DRUM_CENTER_Z = -4
DRUM_OUTLINE = ((-32, 31), (32, 31), (46, 21), (46, -21),
                (32, -31), (-32, -31), (-46, -21), (-46, 21))


def drum_band(name, profile, finish, cap_bottom=False, cap_top=False):
    """Octagonal habitat deck with broad armor lands and beveled corners."""
    sides = len(DRUM_OUTLINE)
    vertices = [(x*scale, y, DRUM_CENTER_Z+z*scale)
                for y, scale in profile for x, z in DRUM_OUTLINE]
    faces = [(ring*sides+i, ring*sides+(i+1)%sides,
              (ring+1)*sides+(i+1)%sides, (ring+1)*sides+i)
             for ring in range(len(profile)-1) for i in range(sides)]
    if cap_bottom:
        faces.append(tuple(reversed(range(sides))))
    if cap_top:
        faces.append(tuple(range(len(vertices)-sides, len(vertices))))
    mesh(name, vertices, faces, finish)


def drum_facade():
    """Break the observation belt into lit berths and a few parked dark sections."""
    width_per_face = (57, 14, 34, 14, 57, 14, 34, 14)
    for face, ((ax, az), (bx, bz)) in enumerate(zip(DRUM_OUTLINE, DRUM_OUTLINE[1:]+DRUM_OUTLINE[:1])):
        along = Vector((bx-ax, 0, bz-az)).normalized()
        normal = Vector((-along.z, 0, along.x))
        center = Vector(((ax+bx)/2, 0, DRUM_CENTER_Z+(az+bz)/2))
        span = width_per_face[face]

        def strip(name, offset, y, width, height, depth, finish):
            origin = center + along*offset + Vector((0, y, 0)) + normal*depth
            quad = [tuple(origin+along*(u*width/2)+Vector((0, v*height/2, 0)))
                    for u, v in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
            mesh(name, quad, [(0, 1, 2, 3)], finish)

        # Two recessed decks, with a projecting maintenance belt between them.
        # The glazing follows the inner octagon, leaving the outer corners
        # at the collision envelope for the structural uprights.
        depth = -.043 * (center-Vector((0, 0, DRUM_CENTER_Z))).dot(normal)
        count = round(span/2.5)
        for y, shift in ((132.1, -.25), (139.0, .35)):
            strip('Drum recessed observation band', 0, y, span, 3.45, depth+.025, STENCIL)
            for i in range(count):
                if (i*3 + face + int(y)) % 11 in (0, 1, 4):
                    continue
                offset = (i-(count-1)*.5)*span/count+shift
                strip('Drum observation glazing', offset, y, span/count*.79,
                      1.42 if i % 4 else 1.06, depth+.068, WINDOW)
                strip('Drum mullion', offset+.38, y, .115, 1.55, depth+.096, DARK)
        bays = max(2, round(span/8))
        for i in range(bays+1):
            first = len(PARTS)
            offset = (i/bays-.5)*span
            box('Drum rib', (offset, 136.5, depth*.5), (.89, 15.6, .20-depth), SLATE)
            box('Drum rib foot', (offset, 129.6, -.24), (1.82, 3.65, .95), ALLOY)
            box('Drum wayfinding light', (offset, 135.55, .14), (.39, 1.32, .16), WINDOW)
            transform_parts(first, lambda x, y, z: center+along*x+Vector((0, y, 0))+normal*z)
        strip('Drum titanium fascia', 0, 135.55, span+1.0, .45, .042, ALLOY)
        for offset in (-span*.42, span*.42):
            strip('Drum amber marker', offset, 144.3, 1.23, .93, .052, BEACON)
        if face in (0, 2, 4, 6):
            strip('Drum cobalt flank stripe', -span*.34, 147.1, span*.16, 5.35, .049, COBALT)

    stencil(147.1, DRUM_CENTER_Z+31.10, 7.3)


def habitat():
    box('Habitat keel', (0, 121, -4), (58, 12, 42), SLATE, 2.2)
    drum_band('Habitat drum lower armor', [(123, .87), (126, 1), (130, 1)], PEARL, cap_bottom=True)
    drum_band('Habitat drum pressure belt', [(130, 1), (130.4, .957), (134.0, .957),
              (134.7, 1), (136.4, 1), (137.1, .957), (141.15, .957), (142.6, 1), (143, 1)], COBALT)
    drum_band('Habitat drum livery band', [(143, 1), (151, 1)], PEARL)
    drum_band('Habitat drum upper chamfer', [(151, 1), (154, .87)], ALLOY, cap_top=True)
    drum_facade()
    box('Command pedestal', (0, 157.3, -4), (48, 9, 33), COBALT, 1.5)
    box('Command crown', (0, 162.8, -1.6), (33, 7.2, 27), PEARL, 1.22)
    hull('Aft command tower', (2.9, 0, -6.8), [(162.5, 10.1), (165.3, 10.45),
         (175.8, 8.45), (178.8, 7.43), (179.9, 6.78)], 28, PEARL, (1, .61), smooth=True)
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
    for x, z, height in ((-6.7, -9.0, 5.2), (-2.5, -12.3, 3.3), (10.4, -7.3, 6.7)):
        base = 179.85-height
        box('Telemetry pedestal', (x, base, z), (1.72, .9, 1.62), COBALT, .14)
        beam('Telemetry aerial', (x, base, z), (x+.52, 179.65, z), .30, ALLOY)
        for offset in (.72, 1.28):
            beam('Telemetry cross element', (x-.72, 179.65-offset, z),
                 (x+1.12, 179.65-offset, z), .15, ALLOY)
        box('Telemetry beacon', (x+.52, 179.79, z), (.32, .25, .31), BEACON)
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
    hull('Power hub neck', (0, 0, 0), [(-21.8, 16.35), (-20, 16.6),
         (-17.5, 16.12), (-16.3, 15.78)], 32, COBALT, smooth=True)
    hull('Power hub status belt', (0, 0, 0), [(-18.7, 16.52), (-18.18, 16.52)],
         32, WINDOW)
    hull('Lower power hub', (0, 0, 0), [(-41, 12.2), (-38, 16.5), (-23, 16.7),
         (-16, 15.2), (-13, 13)], 32, PEARL, smooth=True)
    hull('Power hub ceramic collar', (0, 0, 0), [(-34, 16.38), (-32, 16.95),
         (-26.5, 16.95), (-24.1, 16.7)], 32, PEARL, smooth=True)
    # Indexed locking dogs cross the status belt and divide the collar
    # into bays. The taper follows the shoulder below the flight deck.
    for i in range(24):
        angle = math.tau*i/24
        first = len(PARTS)
        box('Collar separator', (0, -19.27, 16.46), (1.33, 5.57, .81), DARK, .12)
        box('Collar locking dog', (0, -19.27, 16.9), (.76, 3.54, .38), ALLOY, .06)
        box('Collar telltale', (0, -18.52, 17.12), (.52, .26, .08), GUIDE if i % 3 else BEACON)
        beam('Collar return', (0, -16.85, 15.92), (0, -13.6, 13.84), .75, DARK)
        if i % 3 == 1:
            beam('Collar bypass', (.88, -16.85, 15.88), (.88, -13.60, 13.91), .32, ALLOY)
        transform_parts(first, lambda x, y, z: (x*math.cos(angle)-z*math.sin(angle), y,
                                                x*math.sin(angle)+z*math.cos(angle)))
    for side in (-1, 1):
        box('Coolant exchange housing', (side*8.4, -23.8, 15.1), (9.5, 7.4, 3.42), PEARL, .65)
        for k in range(6):
            box('Exchange louver', (side*8.4, -26.15+k*.9, 16.9), (7.4, .32, .40), DARK, .065)
        for offset, stop in ((0, -31.3), (.97, -39.3)):
            x = side*(8.1+offset)
            conduit('Power hub return pipe', [(x, -23.6, -12.8), (x, -24.8, -15.1),
                     (x, -27.6, -15.1), (x, -28.35, -14.35), (x, stop, -14.35)],
                    .56, HAZARD if offset else ALLOY)
    for arm in range(4):
        angle = arm*math.pi/2
        beginning = len(PARTS)
        wing(arm in (0, 2))
        transform_parts(beginning, lambda x, y, z: (x*math.cos(angle)-z*math.sin(angle), y,
                                                    x*math.sin(angle)+z*math.cos(angle)))
    hull('Reactor pressure shell', (0, 0, 0), [(-56, 4.26), (-53, 9.6),
         (-42, 9.6), (-40, 8.5)], 28, SLATE, smooth=True)
    hull('Reactor skirt', (0, 0, 0), [(-76, 2.0), (-72, 3.5), (-60, 4.28), (-53, 4.42)],
         24, ALLOY, smooth=True)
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
        box('Wing panel bank shell', (x, center_y, 0), (length-.04, height-.16, width-1.6), DARK, .78)
        for sign in (-1, 1):
            z = sign*(width/2-.29)
            box('Wing armored spar', (x, center_y-height*.36, z), (length-.35, .72, .68), ALLOY, .16)
            for position, span, finish in ((-.32, .21, DARK), (-.03, .29, SLATE),
                                           (.28, .18, COBALT)):
                px = x+length*position
                # Continue the drum's ceramic belt out from the collar on all
                # four arms. Retain the cobalt ends and exposed heat rails.
                root = start == 14 and position < 0
                box('Wing root armor' if root else 'Wing side panel bank', (px, center_y+.4, z-sign*.33),
                    (length*span, height*(.76 if root else .50), 1.30), PEARL if root else finish)
                box('Wing bank inspection seam', (px, center_y-height*.13, z+sign*.25),
                    (length*span-.9, .18, .16), ALLOY)
            for i in range(5):
                px = start+.67+i*(length-1.34)/4
                box('Wing load rib', (px, center_y, z-sign*.21),
                    (.58, height*.95, 1.32), ALLOY if i in (0, 4) else SLATE)
                box('Wing service hatch', (px, center_y+height*.31, z+sign*.46),
                    (.45, .86, .14), HAZARD)
            if radiator:
                count = 3 if length > 25 else 2
                span = (length-4.0)/count
                for i in range(count):
                    px = x + (i-(count-1)*.5)*span
                    fixture('Radiator heat rail', (px, center_y+.1, z+sign*.31),
                            span-.45, .78, (1, 0, 0), (0, 0, sign), WORK)
        count = 4 if length > 25 else 2
        deck = center_y+height/2-.235
        sections = (.20, .30, .20, .30) if count == 4 else (.57, .43)
        edge = start+1.12
        for i, section in enumerate(sections):
            block = (length-2.25)*section
            px = edge+block*.5
            edge += block
            bank_width = width-(1.4 if i % 2 else 2.4)
            finish = SLATE if i % 2 == 0 else COBALT
            if start == 14 and i < 2:
                finish = PEARL
            box('Wing panel bank face', (px, deck, 0), (block-.48, .43, bank_width),
                finish if radiator else SOLAR)
            if radiator:
                for z in (-bank_width*.31, -.12, bank_width*.32):
                    box('Radiator raised cooling fin', (px, deck+.30, z),
                        (block-.77, .31, .48), ALLOY)
                z = bank_width * (.14 if i % 2 else -.16)
                fixture('Radiator heat fin', (px, deck+.21, z), block-1.2, .54,
                        (1, 0, 0), (0, 1, 0), WORK)
            else:
                box('Solar cell busbar', (px, deck+.23, 0), (block-.81, .10, .45), ALLOY, .03)
    box('Wing end cap', (84.4, -27.15, 0), (3.15, 5.7, 6.8), SLATE, .40)
    fixture('Wing proximity light', (85.91, -27.2, 0), 4.75, .83, (0, 0, 1), (1, 0, 0))
    box('Wing navigation lamp', (84.1, -24.24, 0), (1.39, .75, 1.0), BEACON, .18)


DISTANT_PARTS = (
    'Cradle tie', 'Cradle hub shoe', 'Tank plinth', 'Freight apron spar',
    'Main pressure spine', 'Forward spine armor', 'Machinery shoulder', 'Shoulder relief panel',
    'Spine frontal armor ribbon', 'Spine cabin light', 'Aft spine cabin light', 'Tank backbone',
    'Dock structural deck', 'Dock threshold beam', 'Dock mouth diffuser', 'Dock approach beacon',
    'Hangar jamb', 'Hangar rear pressure wall', 'Hangar rear skin', 'Hangar full wall skin',
    'Hangar deck skin', 'Dock entrance armor',
    'Transfer deck pillars', 'Transfer deck deckplate', 'Transfer deck fascia',
    'Transfer deck cargo wall', 'Cargo pressure shutter',
    'Offset pressure tank', 'Maintenance pier deck',
    'Pier navigation lamp', 'Vertical radiator manifold',
    'Vertical radiator hot edge', 'Main dock identification plate',
    'Outpost hull identification',
    'Habitat drum', 'Habitat keel', 'Drum ', 'Command pedestal', 'Command crown',
    'Aft command tower', 'Canted communications dish', 'Dark dish rim',
    'Dish focal receiver', 'Long-range communications mast', 'Lower power hub', 'Power hub ceramic collar',
    'Wing panel bank', 'Wing root armor', 'Radiator heat rail', 'Wing end cap',
    'Wing proximity light', 'Reactor pressure shell', 'Reactor skirt', 'Navigation lamp',
    'Wing navigation lamp', 'Keel navigation lamp',
    'Tank crossover armor',
)


def lod_membership(obj):
    name = obj.name.split('.')[0]
    if name in ('Dock approach beacon housing', 'Flange clearance stripe'):
        return False, False
    if name.startswith(('Freight lift casing', 'Flange leading edge', 'Hoist guide bed',
                        'Tank inboard flange', 'Cradle socket lamp', 'Roof position strip',
                        'Tank pedestal lamp', 'Identification telltale')):
        return False, False
    if name.startswith(('Drum mullion', 'Drum wayfinding', 'Drum rib foot', 'Tank ladder',
                        'Wing load rib', 'Collar ', 'Bay outrigger', 'Cargo trunk clamp')):
        return False, False
    if name == 'Drum rib':
        return True, False
    # The unbroken tank shells already carry the silhouette. Drop their
    # jackets and inset aft fittings once the paint bands go subpixel.
    if name.startswith(('Tank insulation', 'Tank safety band', 'Gallery aft ', 'Power hub neck')):
        return False, False
    far = name.startswith(DISTANT_PARTS) and not name.endswith((' lip', ' end cap', ' housing'))
    longest, width, _ = sorted(obj.dimensions, reverse=True)
    mid = far or (longest >= 4 and width >= .75) or obj.data.materials[0] == MATERIALS[WINDOW]
    return mid, far


def check_hub_tie(coords, low, high):
    """Only thin, straight ties can occupy the trapped seam below the deck."""
    hub, deck = 32, 0
    gap = low[deck, 1] - high[hub, 1]
    if coords.shape != (12, 3) or not 0 < gap <= 2:
        raise ValueError('Expected a hexagonal tie in the 2 m hub seam')
    rings = coords.reshape(2, 6, 3)
    centers = rings.mean(axis=1)
    radius = np.linalg.norm(rings - centers[:, None], axis=2).max()
    if radius > .28 or centers[0, 1] > high[hub, 1] or centers[1, 1] < low[deck, 1]:
        raise ValueError('Cradle tie must be trim-sized and land inside both colliders')
    # A 2.2 m ship sphere grazing both box edges can reach at most
    # 2.2 - sqrt(2.2**2 - (gap/2)**2) < .25 m into their shared footprint.
    # Keep the entire convex prism inset from that edge, including its caps.
    lower = np.maximum(low[hub], low[deck]) + .28
    upper = np.minimum(high[hub], high[deck]) - .28
    lower[1], upper[1] = high[hub, 1]-.5, low[deck, 1]+.5
    if (coords < lower).any() or (coords > upper).any():
        raise ValueError('Cradle tie outside protected hub footprint')
    return gap / 2


def check_collision_envelope(boxes):
    """Check individual parts, the stepped drum and the enclosed hub seam."""
    centers = np.array([box['position'] for box in boxes])
    half_sizes = np.array([box['size'] for box in boxes]) / 2
    low, high = centers - half_sizes, centers + half_sizes
    largest = 0.0
    outside = []
    for obj in PARTS:
        coords = np.array([(v.co.x, v.co.z, -v.co.y) for v in obj.data.vertices])
        if obj in HUB_TIES:
            largest = max(largest, check_hub_tie(coords, low, high))
            continue
        if obj.name.startswith(('Habitat drum ', 'Drum ')):
            # Sample the triangulated facets as well as their corners. A long
            # chamfer crosses several independent axis-aligned collision boxes.
            obj.data.calc_loop_triangles()
            triangles = coords[np.array([tri.vertices[:] for tri in obj.data.loop_triangles])]
            weights = np.array([(i, j, 16-i-j) for i in range(17) for j in range(17-i)]) / 16
            samples = (weights @ triangles).reshape(-1, 3)
            excess = np.maximum(low - samples[:, None, :], samples[:, None, :] - high)
            allowance = max(0.0, float(excess.max(axis=2).min(axis=1).max()))
            limit = 2.0
        else:
            excess = np.maximum(low - coords.min(axis=0), coords.max(axis=0) - high)
            allowance = max(0.0, float(excess.max(axis=1).min()))
            limit = .28
        if allowance > limit:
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
    vertices, faces, indices, uvs, lod_colors, smooth_faces = [], [], [], [], [], []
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
            smooth_faces.append(poly.use_smooth)
    if lod_triangles[0] > 30_000 or lod_triangles[1] > 11_000:
        raise ValueError(f'Station LODs exceed the medium/far budgets: {lod_triangles}')
    data = bpy.data.meshes.new('Outpost 01 export')
    data.from_pydata(vertices, [], faces)
    data.update()
    for mat in materials:
        data.materials.append(mat.copy())
    for poly, index, smooth in zip(data.polygons, indices, smooth_faces):
        poly.material_index = index
        poly.use_smooth = smooth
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
    scene.render.threads = 6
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
    bay_surfaces()
    frame_surface()
    scene = bpy.context.scene.collection
    for label, build_section in (('Cargo decks and hangars', dock_stack),
                                 ('Pressure hull and shoulders', pressure_hull),
                                 ('Habitat and comms', habitat),
                                 ('Power deck and wings', power_deck),
                                 ('Launch fascia', launch_fascia),
                                 ('Cargo hoists', freight_apron),
                                 ('Pressure column foundations', tank_foundations),
                                 ('Launch cradle', bay_cradle),
                                 ('Passage markings', clearance_marks),
                                 ('Cargo identification', freight_sign)):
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
