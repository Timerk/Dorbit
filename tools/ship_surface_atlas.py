"""Deterministic ship PBR atlases, authored per editable Blender component.

Run through export_ships.py inside Blender. Box-projected UVs keep every fitted
part in its own padded tile, with wear, markings and cavities baked into it.
"""
import hashlib
import json
import math
import struct
import zlib
from pathlib import Path

import bpy
from mathutils import Vector
import numpy as np

SIZE = 2048
PAINT_MATERIALS = {'Blue grey armor', 'Muted green grey armor', 'Cobalt enamel',
                   'Aegis green enamel', 'Defcom green enamel', 'Phoenix red enamel'}
PADDING = 8
COAT_WEIGHT = .10
COAT_ROUGHNESS = .55
METALS = {'Brushed titanium', 'Satin silver armor', 'Pale metal details',
          'Gunmetal', 'Muted copper fittings'}
DRIVE_LENSES = {'Ion blue', 'Green reactor lens'}
# Dorsal livery positions in normalized hull coordinates, chosen for the
# individual deck layouts. Blender points toward -Y and has +Z up.
REGISTRY = {
    'liberator': ('01', .50, .865, .154, .107, .45),
    'phoenix': ('02', .50, .10, .45, .13, .38),
    'piranha': ('03', .50, .34, .23, .15, .66),
    'yamato': ('04', .49, .85, .22, .15, .68),
    'defcom': ('05', .75, .48, .19, .14, .62),
    'nostromo': ('06', .65, .56, .19, .17, .41),
    'bigboy': ('07', .64, .48, .21, .17, .30),
    'leonov': ('08', .75, .50, .19, .16, .64),
    'vengeance': ('09', .66, .32, .19, .15, .67),
    'spearhead': ('10', .50, .80, .17, .19, .56),
    'goliath': ('11', .73, .68, .18, .16, .40),
    'aegis': ('12', .64, .83, .26, .15, .68),
}
DIGITS = {
    '0': ('111', '101', '101', '101', '111'),
    '1': ('010', '110', '010', '010', '111'),
    '2': ('111', '001', '111', '100', '111'),
    '3': ('111', '001', '011', '001', '111'),
    '4': ('101', '101', '111', '001', '001'),
    '5': ('111', '100', '111', '001', '111'),
    '6': ('111', '100', '111', '101', '111'),
    '7': ('111', '001', '010', '010', '010'),
    '8': ('111', '101', '111', '101', '111'),
    '9': ('111', '101', '111', '001', '111'),
}


def stencil(u, v, serial):
    """Rasterize two block-stencil digits in unit coordinates."""
    digits = np.zeros_like(u, dtype=bool)
    for column, digit in enumerate(serial):
        for row, pattern in enumerate(DIGITS[digit]):
            for stroke, active in enumerate(pattern):
                if active == '1':
                    x = .04 + column * .48 + stroke * .125
                    y = .82 - row * .182
                    digits |= (u >= x) & (u < x + .127) & (v >= y) & (v < y + .183)
    return digits


def write_manifest(path: Path, manifest: dict) -> None:
    """Keep each component on one line so surface settings are easy to review."""
    metadata = {key: value for key, value in manifest.items() if key != 'parts'}
    header = json.dumps(metadata, indent=2).removesuffix('\n}')
    parts = ',\n'.join('    ' + json.dumps(part) for part in manifest['parts'])
    path.write_text(header + ',\n  "parts": [\n' + parts + '\n  ]\n}\n',
                    encoding='utf-8', newline='\n')


def write_png(path: Path, pixels: np.ndarray) -> None:
    """Write exact channel values without color transforms on data maps."""
    data = np.round(np.clip(pixels[:, :, :3], 0, 1) * 255).astype(np.uint8)
    def chunk(kind: bytes, content: bytes) -> bytes:
        return struct.pack('>I', len(content)) + kind + content + struct.pack('>I', zlib.crc32(kind + content))
    data = data[::-1]
    # PNG's lossless byte predictors reduce smooth masks and flat tile padding.
    left = data.copy()
    left[:, 1:] -= data[:, :-1]
    up = data.copy()
    up[1:] -= data[:-1]
    filters = (data, left, up)
    cost = [np.abs(np.ascontiguousarray(filtered).view(np.int8).astype(np.int16)).sum(axis=(1, 2))
            for filtered in filters]
    # Filter type 2 compares a row with the previous row in the output image.
    chosen = np.argmin(cost, axis=0)
    scanlines = b''.join(bytes([kind]) + filters[kind][row].tobytes()
                         for row, kind in enumerate(chosen))
    path.write_bytes(b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', SIZE, SIZE, 8, 2, 0, 0, 0))
                     + chunk(b'IDAT', zlib.compress(scanlines, 9)) + chunk(b'IEND', b''))


def deduplicate_textures(path: Path) -> None:
    """Share identical atlas samplers across material surfaces in the GLB.

    Blender emits one texture entry per material node even for the same image
    and sampler. Godot can otherwise create redundant GPU texture resources.
    """
    original = path.read_bytes()
    magic, version, total, json_size, json_type = struct.unpack_from('<5I', original)
    assert magic == 0x46546C67 and version == 2 and total == len(original) and json_type == 0x4E4F534A
    document = json.loads(original[20:20 + json_size])
    unique, mapping, keys = [], {}, {}
    for index, texture in enumerate(document['textures']):
        key = json.dumps(texture, sort_keys=True)
        if key not in keys:
            keys[key] = len(unique)
            unique.append(texture)
        mapping[index] = keys[key]
    def remap(value: dict) -> None:
        for key, child in value.items():
            if isinstance(child, dict):
                if key.endswith('Texture') and 'index' in child:
                    child['index'] = mapping[child['index']]
                remap(child)
    for material in document['materials']:
        remap(material)
    document['textures'] = unique
    encoded = json.dumps(document, separators=(',', ':')).encode()
    encoded += b' ' * (-len(encoded) % 4)
    remaining = original[20 + json_size:]
    path.write_bytes(struct.pack('<5I', magic, version, 20 + len(encoded) + len(remaining), len(encoded), json_type)
                     + encoded + remaining)


class SurfaceAtlas:
    def __init__(self, objects: list, directory: Path):
        self.directory = directory
        directory.mkdir(parents=True, exist_ok=True)
        self.objects = sorted(objects, key=lambda obj: obj.name)
        source_points = [tuple(obj.matrix_world @ Vector(corner))
                         for obj in self.objects for corner in obj.bound_box]
        self.low = np.min(source_points, axis=0)
        self.span = np.maximum(np.ptp(source_points, axis=0), 1e-6)
        self.registry = REGISTRY[directory.name]
        # Older studies predate the fitted covers. Baking one would silently
        # remove the only remaining hull ID.
        covers = [obj['hero_serial'] for obj in self.objects if obj.get('hero_serial')]
        if covers != [self.registry[0]]:
            raise ValueError(f'{directory.name}: expected one service cover numbered {self.registry[0]}, got {covers}')
        self.bounds = {}
        charts = []
        for obj in self.objects:
            charts.append((obj.name, False))
            if self.has_dorsal_chart(obj):
                charts.append((obj.name, True))
        self.slots = {chart: index for index, chart in enumerate(charts)}
        self.grid = math.ceil(math.sqrt(len(charts)))
        self.cell = SIZE // self.grid

    def has_dorsal_chart(self, obj) -> bool:
        if obj.get('hero_serial'):
            return True
        mat = obj.data.materials[0]
        if mat.name not in PAINT_MATERIALS | METALS:
            return False
        points = np.array([tuple(obj.matrix_world @ Vector(corner)) for corner in obj.bound_box])
        return bool(np.max(np.ptp(points, axis=0)[:2] / self.span[:2]) > .024)

    def coordinates(self, obj, mesh) -> list[tuple[float, float]]:
        points = np.array([tuple(obj.matrix_world @ vertex.co) for vertex in mesh.vertices])
        low = points.min(axis=0)
        span = np.maximum(np.ptp(points, axis=0), 1e-6)
        self.bounds[obj.name] = (low, span)
        normal_matrix = obj.matrix_world.to_3x3().inverted().transposed()
        axial_lens = obj.get('aft_lens', False)
        uv = []
        for polygon in mesh.polygons:
            normal = (normal_matrix @ polygon.normal).normalized()
            dorsal = normal.z > .42 and (obj.name, True) in self.slots
            # Keep the whole throat, including its bevel, on one axial projection.
            if axial_lens:
                dominant = 1
            else:
                dominant = 2 if dorsal else max(range(3), key=lambda axis: abs(normal[axis]))
            axes = [axis for axis in range(3) if axis != dominant]
            row, col = divmod(self.slots[obj.name, dorsal], self.grid)
            for index in polygon.vertices:
                u, v = [(points[index, axis] - low[axis]) / span[axis] for axis in axes]
                uv.append(((col * self.cell + PADDING + u * (self.cell - 2 * PADDING)) / SIZE,
                           (row * self.cell + PADDING + v * (self.cell - 2 * PADDING)) / SIZE))
        return uv

    def paint_livery(self, tile, roughness, metallic, u, v, obj, wear) -> None:
        _, cx, cy, width, length, stripe_y = self.registry
        low, span = self.bounds[obj.name]
        x = (low[0] + u * span[0] - self.low[0]) / self.span[0]
        y = (low[1] + v * span[1] - self.low[1]) / self.span[1]
        su = (x - cx) / width + .5
        sv = (y - cy) / length + .5
        # A paired noseward chevron tolerates clipping across curved armor.
        # Reserve lettering for the separate, flat service cover.
        offset = abs(su - .5)
        sweep = sv - .82 * offset
        lead = (offset < .43) & (sweep > .04) & (sweep < .27)
        trail = (offset < .33) & (sweep > .38) & (sweep < .50)
        # Safety bars cross individual plates at the same physical station.
        angled = y - .10 * (abs(x - .5) - .25) - stripe_y
        bars = ((abs(angled) < .024) | ((angled > .038) & (angled < .052))) & (abs(x - .5) > .070)
        plate = (offset < .50) & (sweep > -.08) & (sweep < .64 - .30 * offset)
        hazard = (bars & ~plate) | trail
        tile[plate] = np.array((.015, .034, .065)) * (1 - .23 * wear[plate, None])
        tile[hazard] = np.array((.60, .26, .048)) * (1 - .42 * wear[hazard, None])
        tile[lead] = np.array((.57, .61, .58)) * (1 - .34 * wear[lead, None])
        marked = plate | hazard
        roughness[marked] = .57
        metallic[marked] = .06

    def bake(self) -> None:
        albedo = np.ones((SIZE, SIZE, 3), dtype=np.float32)
        orm = np.ones_like(albedo)
        normal = np.empty_like(albedo)
        normal[:] = (.5, .5, 1)
        records = []
        y, x = np.mgrid[0:self.cell, 0:self.cell]
        u = np.clip((x - PADDING) / (self.cell - 2 * PADDING), 0, 1)
        v = np.clip((y - PADDING) / (self.cell - 2 * PADDING), 0, 1)
        edge_u = np.minimum(u, 1 - u)
        edge_v = np.minimum(v, 1 - v)
        edge = np.minimum(edge_u, edge_v)
        for obj in self.objects:
            mat = obj.data.materials[0]
            bsdf = mat.node_tree.nodes.get('Principled BSDF')
            seed = int.from_bytes(hashlib.sha256(obj.name.encode()).digest()[:8], 'little')
            rng = np.random.default_rng(seed)
            painted = mat.name in PAINT_MATERIALS or obj.get('hero_surface') == 'serial'
            metal = mat.name in METALS
            glass = 'glass' in mat.name.lower() or 'glazing' in mat.name.lower()
            emissive = bsdf.inputs['Emission Strength'].default_value > 0
            color = np.asarray(bsdf.inputs['Base Color'].default_value[:3])
            if glass:
                color *= min(1.0, .020 / max(float(color.max()), 1e-6))
            if painted:
                color = .86 * (.84 * color + .16 * np.dot(color, (.2126, .7152, .0722)))
            elif metal:
                color *= .74 if mat.name in {'Satin silver armor', 'Pale metal details'} else .86
            trim = obj.get('aft_trim')
            if trim:
                color = np.array(trim)
            finish = rng.uniform(.86, 1.14)
            metallic = .06 if painted else (.82 if metal else .25)
            roughness = (.52 if painted else .47 if metal else .64) + rng.uniform(-.10, .10)
            if glass or emissive:
                metallic, roughness = .0, .12 if glass else .42

            for dorsal in (False, True) if (obj.name, True) in self.slots else (False,):
                slot = self.slots[obj.name, dorsal]
                row, col = divmod(slot, self.grid)
                region = np.s_[row * self.cell:(row + 1) * self.cell,
                               col * self.cell:(col + 1) * self.cell]
                phase = rng.uniform(0, math.tau, 4)
                if glass or emissive:
                    albedo[region] = color
                    if glass:
                        # Low cabin glow with two instrument strips behind the canopy.
                        bar = (abs(u - .19) < .045) | (abs(u - .81) < .045)
                        strip = bar & (v > .24) & (v < .76)
                        indicators = strip & (np.sin(55 * v) > -.32)
                        albedo[region][strip] = color + np.array((.004, .022, .042))
                        albedo[region][indicators] = color + np.array((.014, .080, .11))
                    elif obj.get('aft_lens'):
                        # The dark outside edge separates the lens from the housing.
                        # An inner annulus sits between it and the hot core.
                        radius = 2 * np.hypot(u - .5, v - .5)
                        core = np.clip(1 - radius / .72, 0, 1) ** 1.4
                        ring = np.exp(-((radius - .57) / .16) ** 2)
                        albedo[region] = color * (.025 + .78 * core + .24 * ring)[..., None]
                        albedo[region] += (.27 * core ** 2)[..., None]
                    elif mat.name in DRIVE_LENSES:
                        albedo[region] = .55 * color
                    orm[region] = (1, roughness, metallic)
                    continue

                name = obj.name.lower()
                recess = obj.get('hero_surface') == 'recess' or any(
                    part in name for part in ('recess', 'well', 'groove', 'gasket', 'vent', 'louver'))
                engine = any(part in name for part in ('nozzle', 'drive', 'exhaust', 'emitter', 'throat'))
                large = max(self.bounds[obj.name][1][:2] / self.span[:2]) > .048
                clouds = .5 + .5 * np.sin(12 * u + 7 * v + phase[0]) * np.cos(11 * v - 4 * u + phase[1])
                grain = np.sin(51 * u + 8 * v + phase[2]) * np.sin(49 * v - 7 * u + phase[3])
                runoff = ((1 + np.sin(73 * u + 2.4 * np.sin(4 * v + phase[0]))) * .5) ** 4
                grime = np.exp(-edge * 16) * (.24 + .36 * clouds)
                grime += runoff * (.17 + .29 * (recess or engine)) * v ** 2
                if engine:
                    grime += .19 * clouds + .26 * np.exp(-edge_v * 16)
                if recess:
                    grime += .21
                if not large:
                    grime *= .63
                seams = np.zeros_like(u)
                rivets = np.zeros_like(u)
                if large and (painted or (metal and dorsal)):
                    # Inset access seams with radiused ends and captive fasteners.
                    rim = np.maximum(abs(u - .5) / .385, abs(v - .49) / .36)
                    seams = np.exp(-((rim - 1) / .042) ** 2)
                    seams = np.maximum(seams, np.exp(-((v - .67) / .017) ** 2) * (abs(u - .5) < .39))
                    for rx, ry in ((.17, .21), (.83, .21), (.17, .78), (.83, .78)):
                        rivets = np.maximum(rivets, np.exp(-((u-rx)**2+(v-ry)**2) / .00036))
                shade = np.clip(finish - .60 * grime - .35 * seams + .023 * grain, .24, 1.14)
                tile = shade[..., None] * color
                r = np.clip(roughness + .20 * grime + .07 * clouds + .04 * grain, .35, .71)
                m = np.full_like(r, metallic)
                relief = .08 * grain - .60 * seams + .24 * rivets - .20 * grime
                if painted or (metal and large):
                    # Broad broken edges read against both colored armor and bare alloys.
                    breaks = np.sin(54 * u + 39 * v + phase[2]) * np.cos(42 * v - 31 * u + phase[3])
                    scuff = np.clip(.55 + .60 * clouds + .30 * breaks - edge * 10, 0, 1)
                    scuff *= np.clip(.65 + .85 * breaks, 0, 1)
                    primer = scuff * .79
                    bare = np.clip((scuff - .52) * 2.0, 0, .75)
                    tile = tile * (1 - primer[..., None]) + np.array((.043, .048, .050)) * primer[..., None]
                    tile = tile * (1 - bare[..., None]) + np.array((.34, .35, .34)) * bare[..., None]
                    r = r * (1 - bare) + .43 * bare
                    m = m * (1 - bare) + .79 * bare
                    relief -= .25 * primer
                if dorsal and (serial := obj.get('hero_serial')):
                    # The exporter rotates the nose 180 degrees for Godot.
                    mask = stencil(1 - u, 1 - v, serial)
                    tile[mask] = (.39, .38, .32)
                    r[mask] = .62
                elif dorsal:
                    self.paint_livery(tile, r, m, u, v, obj, grime)
                dy, dx = np.gradient(relief)
                n = np.stack((-dx, -dy, np.ones_like(dx)), axis=2)
                n /= np.linalg.norm(n, axis=2, keepdims=True)
                albedo[region] = tile
                orm[region][:, :, 0] = np.clip(1 - .52 * grime - .28 * seams, .35, 1)
                orm[region][:, :, 1] = r
                orm[region][:, :, 2] = m
                normal[region] = np.round((n * .5 + .5) * 64) / 64
            records.append({'part': obj.name, 'tile': self.slots[obj.name, False], 'material': mat.name,
                            'role': 'glass' if glass else 'emissive' if emissive else 'paint' if painted else 'metal' if metal else 'structure',
                            'base_color_linear': [round(float(value), 6) for value in color],
                            'metallic': metallic, 'roughness': round(roughness, 4)})

        self.images = {}
        for name, pixels in [('albedo', albedo), ('orm', orm), ('normal', normal)]:
            if name == 'albedo':
                pixels = np.where(pixels <= .0031308, pixels * 12.92, 1.055 * np.maximum(pixels, 0) ** (1 / 2.4) - .055)
                pixels = np.round(pixels * 100) / 100
            elif name == 'orm':
                pixels = np.round(pixels * 32) / 32
            path = self.directory / (name + '.png')
            write_png(path, pixels)
            image = bpy.data.images.load(str(path))
            image.colorspace_settings.name = 'sRGB' if name == 'albedo' else 'Non-Color'
            self.images[name] = image
        write_manifest(self.directory / 'manifest.json', {
            'size': SIZE, 'grid': self.grid, 'padding_pixels': PADDING,
            'source': 'tools/ship_surface_atlas.py; deterministic per-component finish',
            'registry': self.registry[0],
            'channels': {'albedo': 'sRGB livery, primer, exposed alloy and registration ink',
                         'orm': 'R: cavity occlusion, G: roughness, B: metallic',
                         'normal': 'tangent-space +Y panel seams, fasteners and chips'},
            'parts': records})

    def apply_material(self, material) -> None:
        nodes = material.node_tree.nodes
        links = material.node_tree.links
        bsdf = nodes.get('Principled BSDF')
        for link in list(bsdf.inputs['Normal'].links):
            links.remove(link)
        textures = {}
        for name, image in self.images.items():
            node = nodes.new('ShaderNodeTexImage')
            node.image = image
            node.extension = 'EXTEND'
            textures[name] = node
        links.new(textures['albedo'].outputs['Color'], bsdf.inputs['Base Color'])
        name = material.name.lower()
        if 'glass' in name or 'glazing' in name or material.name in DRIVE_LENSES:
            links.new(textures['albedo'].outputs['Color'], bsdf.inputs['Emission Color'])
        channels = nodes.new('ShaderNodeSeparateColor')
        links.new(textures['orm'].outputs['Color'], channels.inputs[0])
        links.new(channels.outputs['Green'], bsdf.inputs['Roughness'])
        links.new(channels.outputs['Blue'], bsdf.inputs['Metallic'])
        settings = bpy.data.node_groups.get('glTF Material Output')
        if settings is None:
            settings = bpy.data.node_groups.new('glTF Material Output', 'ShaderNodeTree')
            settings.interface.new_socket('Occlusion', socket_type='NodeSocketFloat', in_out='INPUT')
        output = nodes.new('ShaderNodeGroup')
        output.node_tree = settings
        links.new(channels.outputs['Red'], output.inputs['Occlusion'])
        normal = nodes.new('ShaderNodeNormalMap')
        links.new(textures['normal'].outputs['Color'], normal.inputs['Color'])
        links.new(normal.outputs['Normal'], bsdf.inputs['Normal'])
        bsdf.inputs['Coat Weight'].default_value = COAT_WEIGHT if material.name in PAINT_MATERIALS else 0
        bsdf.inputs['Coat Roughness'].default_value = COAT_ROUGHNESS
