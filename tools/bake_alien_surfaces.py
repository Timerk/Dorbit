"""Bake wear, contact shade and plating detail for the runtime alien hulls.

blender --background --factory-startup --python-exit-code 1 --python tools/bake_alien_surfaces.py -- [Kind ...] [--compose]

Reads each `assets/aliens/<kind>.glb`, adds a second UV set in which every plate
owns its texels (the first set shares tiles between repeated fittings) and writes
`assets/aliens/<kind>-surface.png`, one 2K map that `alien_hull.gdshader` reads:

    R  ambient occlusion, wide and tight
    G  bare metal: paint worn off exposed edges, chips and scratches
    B  height: panel seams, dents and the step at a paint chip
    A  tone: per-plate variation, soot and streaks along the airflow, or the
       light inside Vashar crystal

Positions, normals, the first UV set, materials and embedded images are copied
byte for byte, so silhouettes, sizes and wreck effects do not change. Run it again
after `tools/export_aliens.py`. The raw Cycles passes stay in
`build/alien-surfaces`; `--compose` reuses them to retune the painted detail.
"""
import json
import math
import re
import struct
import sys
import time
import zlib
from pathlib import Path

import bpy
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree

ROOT = Path(__file__).resolve().parents[1]
ALIENS = ROOT / "assets" / "aliens"
RAW = ROOT / "build" / "alien-surfaces"
SIZE = 2048
COMPONENTS = {5123: "<u2", 5125: "<u4", 5126: "<f4"}
WIDTHS = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}
VASHAR = ("Shardling", "Spireguard", "Mothership")
KORRATH = ("Husk", "Bulwark", "Siegebreaker")


# GLB access -----------------------------------------------------------------

def read_glb(path: Path):
    data = path.read_bytes()
    length = struct.unpack_from("<I", data, 12)[0]
    document = json.loads(data[20:20 + length])
    return document, data[28 + length:]


def accessor(document, blob, index):
    entry = document["accessors"][index]
    view = document["bufferViews"][entry["bufferView"]]
    assert "byteStride" not in view, "Expected tightly packed export"
    start = view.get("byteOffset", 0) + entry.get("byteOffset", 0)
    width = WIDTHS[entry["type"]]
    return np.frombuffer(blob, COMPONENTS[entry["componentType"]], entry["count"] * width, start).reshape(-1, width)


def read_parts(document, blob):
    """Per primitive: triangle corners as rows of position, normal and first UV."""
    parts = []
    for primitive in document["meshes"][0]["primitives"]:
        attributes = primitive["attributes"]
        vertices = np.hstack([accessor(document, blob, attributes[name]) for name in ("POSITION", "NORMAL", "TEXCOORD_0")])
        parts.append(vertices[accessor(document, blob, primitive["indices"]).ravel()])
    return parts


def write_glb(path: Path, document, blob, parts, surface_uvs):
    """Replace the geometry with `parts` plus the second UV set; keep the images."""
    chunks, views, accessors = [], [], []
    size = 0

    def add(raw: bytes, **view):
        nonlocal size
        raw += b"\0" * (-len(raw) % 4)
        views.append({"buffer": 0, "byteOffset": size, "byteLength": len(raw), **view})
        chunks.append(raw)
        size += len(raw)
        return len(views) - 1

    def add_accessor(values, kind, component, target, bounds=False):
        entry = {"bufferView": add(values.tobytes(), target=target), "componentType": component,
                 "count": len(values), "type": kind}
        if bounds:
            entry["min"], entry["max"] = values.min(0).tolist(), values.max(0).tolist()
        accessors.append(entry)
        return len(accessors) - 1

    start = 0
    for primitive, corners in zip(document["meshes"][0]["primitives"], parts):
        rows = np.hstack([corners, surface_uvs[start:start + len(corners)]]).astype("<f4")
        start += len(corners)
        _, first, inverse = np.unique(rows.view("V%d" % (rows.shape[1] * 4)).ravel(), return_index=True, return_inverse=True)
        # Keep the authored vertex order; it is already friendly to the GPU cache.
        order = np.argsort(first)
        rank = np.empty_like(order)
        rank[order] = np.arange(len(order))
        rows = rows[first[order]]
        primitive["attributes"] = {
            "POSITION": add_accessor(rows[:, 0:3].copy(), "VEC3", 5126, 34962, True),
            "NORMAL": add_accessor(rows[:, 3:6].copy(), "VEC3", 5126, 34962),
            "TEXCOORD_0": add_accessor(rows[:, 6:8].copy(), "VEC2", 5126, 34962),
            "TEXCOORD_1": add_accessor(rows[:, 8:10].copy(), "VEC2", 5126, 34962),
        }
        primitive["indices"] = add_accessor(rank[inverse].astype("<u4").reshape(-1, 1), "SCALAR", 5125, 34963)
    for image in document["images"]:
        view = document["bufferViews"][image["bufferView"]]
        offset = view.get("byteOffset", 0)
        image["bufferView"] = add(blob[offset:offset + view["byteLength"]])
    document.update(accessors=accessors, bufferViews=views, buffers=[{"byteLength": size}])
    text = json.dumps(document, separators=(",", ":")).encode()
    text += b" " * (-len(text) % 4)
    path.write_bytes(struct.pack("<4sII", b"glTF", 2, 28 + len(text) + size)
                     + struct.pack("<I4s", len(text), b"JSON") + text
                     + struct.pack("<I4s", size, b"BIN\0") + b"".join(chunks))


# Unwrap and Cycles passes ---------------------------------------------------

def unwrap(name, corners, material_ids):
    """Welded copy of the hull with a unique unwrap. Returns the object and one UV per input corner."""
    mesh = bpy.data.meshes.new(name)
    triangles = len(corners) // 3
    mesh.from_pydata(corners[:, :3].tolist(), [], np.arange(triangles * 3).reshape(-1, 3).tolist())
    mesh.attributes.new("source", "INT", "FACE").data.foreach_set("value", np.arange(triangles, dtype=np.int32))
    mesh.polygons.foreach_set("material_index", material_ids)
    mesh.shade_flat()
    body = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(body)
    bpy.context.view_layer.objects.active = body
    body.select_set(True)
    mesh.uv_layers.new(name="Surface")
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.remove_doubles(threshold=1e-5)
    bpy.ops.uv.smart_project(angle_limit=math.radians(80), margin_method="FRACTION", island_margin=0.0005,
                             area_weight=0.0, correct_aspect=True, scale_to_bounds=False)
    bpy.ops.object.mode_set(mode="OBJECT")
    mesh = body.data
    shrink_hidden(mesh)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.select_all(action="SELECT")
    bpy.ops.uv.pack_islands(rotate=True, scale=True, margin_method="FRACTION", margin=0.0007, shape_method="CONCAVE")
    bpy.ops.object.mode_set(mode="OBJECT")
    mesh = body.data
    values = np.empty(len(mesh.loops) * 2, np.float32)
    mesh.uv_layers["Surface"].data.foreach_get("uv", values)
    source = np.empty(len(mesh.polygons), np.int32)
    mesh.attributes["source"].data.foreach_get("value", source)
    places = np.empty(len(mesh.vertices) * 3, np.float32)
    mesh.vertices.foreach_get("co", places)
    loops = np.empty(len(mesh.loops), np.int32)
    mesh.loops.foreach_get("vertex_index", loops)
    welded = places.reshape(-1, 3)[loops].reshape(-1, 3, 3)
    uv = np.zeros((triangles, 3, 2), np.float32)
    values = values.reshape(-1, 3, 2)
    # Welding may start a triangle at another corner; match corners by position.
    original = corners[:, :3].reshape(-1, 3, 3)[source]
    distance = np.linalg.norm(original[:, :, None] - welded[:, None], axis=3)
    match = distance.argmin(2)
    assert distance.min(2).max() < 1e-4, "Unwrapped corners no longer match the hull"
    uv[source] = np.take_along_axis(values, match[:, :, None], 1)
    uv[..., 1] = 1.0 - uv[..., 1] # glTF counts V downwards.
    return body, uv.reshape(-1, 2)


def shrink_hidden(mesh):
    """Interlocking parts bury about half their skin. Give that few texels."""
    corners = [Vector(v.co) for v in mesh.vertices]
    faces = [tuple(p.vertices) for p in mesh.polygons]
    tree = BVHTree.FromPolygons(corners, faces)
    reach = max(max(abs(c) for c in v) for v in corners) * 4.0
    rng = np.random.default_rng(7)
    directions = rng.normal(size=(20, 3))
    directions /= np.linalg.norm(directions, axis=1, keepdims=True)
    directions = [Vector(d) for d in directions]
    exposed = np.zeros(len(mesh.polygons), bool)
    for index, polygon in enumerate(mesh.polygons):
        start = polygon.center + polygon.normal * 1e-4
        for direction in directions:
            if direction.dot(polygon.normal) < 0:
                direction = -direction
            if tree.ray_cast(start, direction, reach)[0] is None:
                exposed[index] = True
                break
    layer = mesh.uv_layers["Surface"].data
    uv = np.empty(len(mesh.loops) * 2, np.float32)
    layer.foreach_get("uv", uv)
    uv = uv.reshape(-1, 3, 2)
    island = uv_islands(mesh, uv)
    visible = np.zeros(island.max() + 1, bool)
    np.logical_or.at(visible, island, exposed)
    hidden = ~visible[island]
    uv[hidden] *= 0.12
    layer.foreach_set("uv", uv.ravel())
    print("  hidden skin %.0f%%" % (100.0 * hidden.mean()))


def uv_islands(mesh, uv):
    loops = np.empty(len(mesh.loops), np.int64)
    mesh.loops.foreach_get("vertex_index", loops)
    parent = np.arange(len(mesh.polygons))

    def find(item):
        while parent[item] != item:
            parent[item] = parent[parent[item]]
            item = parent[item]
        return item

    seen = {}
    keys = np.round(uv.reshape(-1, 2) * 1e5).astype(np.int64)
    for corner in range(len(loops)):
        key = (loops[corner], keys[corner, 0], keys[corner, 1])
        a, b = find(corner // 3), find(seen.setdefault(key, corner // 3))
        if a != b:
            parent[a] = b
    roots = np.array([find(i) for i in range(len(parent))])
    return np.unique(roots, return_inverse=True)[1]


def bake(body, roles, diameter):
    """Cycles passes as float arrays, first row at V = 0 of the glTF map."""
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 6
    scene.cycles.use_denoising = False
    scene.render.bake.margin = 6
    scene.render.bake.margin_type = "EXTEND"
    image = bpy.data.images.new("pass", SIZE, SIZE, alpha=False, float_buffer=True)
    image.colorspace_settings.name = "Non-Color"
    inputs = []
    for index in range(len(roles)):
        material = bpy.data.materials.new("role%d" % index)
        material.use_nodes = True
        nodes, links = material.node_tree.nodes, material.node_tree.links
        nodes.clear()
        target = nodes.new("ShaderNodeTexImage")
        target.image = image
        nodes.active = target
        emission = nodes.new("ShaderNodeEmission")
        links.new(emission.outputs[0], nodes.new("ShaderNodeOutputMaterial").inputs[0])
        shade = nodes.new("ShaderNodeCombineXYZ")
        for axis, distance in enumerate([0.13, 0.02]):
            occlusion = nodes.new("ShaderNodeAmbientOcclusion")
            occlusion.samples = 16
            occlusion.inputs["Distance"].default_value = distance * diameter
            links.new(occlusion.outputs["AO"], shade.inputs[axis])
        geometry = nodes.new("ShaderNodeNewGeometry")
        # The angle to a rounded normal finds every corner, however thin the plate.
        bevel = nodes.new("ShaderNodeBevel")
        bevel.samples = 8
        bevel.inputs["Radius"].default_value = 0.0055 * diameter
        corner = nodes.new("ShaderNodeVectorMath")
        corner.operation = "DOT_PRODUCT"
        links.new(bevel.outputs[0], corner.inputs[0])
        links.new(geometry.outputs["True Normal"], corner.inputs[1])
        links.new(corner.outputs["Value"], shade.inputs[2])
        identity = nodes.new("ShaderNodeCombineXYZ")
        links.new(geometry.outputs["Random Per Island"], identity.inputs[0])
        identity.inputs[1].default_value = index
        inputs.append((links, emission, {"shade": shade.outputs[0], "position": geometry.outputs["Position"],
                                         "normal": geometry.outputs["Normal"], "identity": identity.outputs[0]}))
        body.data.materials.append(material)
    passes = {}
    for name in ("shade", "position", "normal", "identity"):
        for links, emission, sources in inputs:
            links.new(sources[name], emission.inputs[0])
        bpy.ops.object.bake(type="EMIT")
        pixels = np.empty(SIZE * SIZE * 4, np.float32)
        image.pixels.foreach_get(pixels)
        passes[name] = pixels.reshape(SIZE, SIZE, 4)[::-1, :, :3].copy()
    return passes


# Painted detail -------------------------------------------------------------

def hash01(*values):
    state = np.zeros(np.broadcast(*values).shape, np.uint32) + np.uint32(2166136261)
    for value in values:
        state = (state ^ np.asarray(value).astype(np.int64).astype(np.uint32)) * np.uint32(16777619)
        state ^= state >> np.uint32(13)
    state *= np.uint32(1274126177)
    return ((state ^ (state >> np.uint32(16))) & np.uint32(0xFFFFFF)).astype(np.float32) / 0xFFFFFF


def noise(points):
    """Smooth value noise over an (n, 3) array."""
    cell = np.floor(points).astype(np.int64)
    f = (points - cell).astype(np.float32)
    f = f * f * (3 - 2 * f)
    total = np.zeros(len(points), np.float32)
    for corner in range(8):
        bits = np.array([corner & 1, corner >> 1 & 1, corner >> 2 & 1])
        weight = np.prod(np.where(bits, f, 1 - f), axis=1)
        total += weight * hash01(*(cell + bits).T)
    return total


def fractal(points, octaves=3):
    total, gain = np.zeros(len(points), np.float32), 0.0
    for octave in range(octaves):
        total += noise(points * 2.03 ** octave + 17.1 * octave) * 0.5 ** octave
        gain += 0.5 ** octave
    return total / gain


def cell_edges(points):
    """Distance to the nearest border between jittered cells, and the cell's hash."""
    cell = np.floor(points).astype(np.int64)
    best, second = np.full(len(points), 9.0, np.float32), np.full(len(points), 9.0, np.float32)
    identity = np.zeros(len(points), np.float32)
    for x in (-1, 0, 1):
        for y in (-1, 0, 1):
            for z in (-1, 0, 1):
                near = cell + np.array([x, y, z])
                middle = near + np.stack([hash01(*near.T, np.int64(k)) for k in range(3)], 1)
                distance = np.linalg.norm(points - middle, axis=1)
                closer = distance < best
                second = np.where(closer, best, np.minimum(second, distance))
                identity = np.where(closer, hash01(*near.T, np.int64(9)), identity)
                best = np.where(closer, distance, best)
    return second - best, identity


def smooth(low, high, value):
    t = np.clip((value - low) / (high - low), 0, 1)
    return t * t * (3 - 2 * t)


def plating(points, normals, seed, length, groove):
    """Seam depth and per-panel hash of offset rows of panels on each plate's own grid."""
    axis = np.abs(normals).argmax(1)
    # Blender axes: X across, Y along the hull, Z up. Rows run along the hull.
    along = np.where(axis == 1, points[:, 0], points[:, 1]) + seed * 13.7
    across = np.where(axis == 2, points[:, 0], points[:, 2]) + seed * 7.9
    height = length * 0.52
    row = np.floor(across / height)
    along = along + hash01(row, np.floor(seed * 9973)) * length
    column = np.floor(along / length)
    split = hash01(row, column, np.floor(seed * 7919)) > 0.62
    place = along / length - column
    column = column * 2 + np.where(split & (place > 0.5), 1, 0)
    place = np.where(split, place * 2 % 1.0, place)
    width = np.where(split, length * 0.5, length)
    gap = np.minimum(np.minimum(place, 1 - place) * width, np.minimum(across / height - row, 1 - (across / height - row)) * height)
    # A fastener sits in every corner of a panel.
    inset = groove * 4.0
    corner = np.hypot(np.minimum(place, 1 - place) * width - inset,
                      np.minimum(across / height - row, 1 - (across / height - row)) * height - inset)
    return 1 - smooth(groove * 0.45, groove, gap), 1 - smooth(groove * 0.9, groove * 1.3, corner), hash01(row, column, axis, np.floor(seed * 6151))


def compose(kind, passes, roles, diameter, scale):
    covered = np.abs(passes["normal"]).sum(2).ravel() > 0.2
    shade = passes["shade"].reshape(-1, 3)[covered]
    points = passes["position"].reshape(-1, 3)[covered].astype(np.float64)
    normals = passes["normal"].reshape(-1, 3)[covered]
    seed = passes["identity"].reshape(-1, 3)[covered][:, 0]
    role = np.round(passes["identity"].reshape(-1, 3)[covered][:, 1]).astype(int)

    def is_role(*words):
        return np.isin(role, [i for i, name in enumerate(roles) if any(word in name for word in words)])

    metres = scale # Model units to metres in flight.
    steps = np.linalg.norm(np.diff(passes["position"][::8], axis=1), axis=2)
    texel = float(np.median(steps[steps > 0]))
    paint = is_role("coated armor", "copper armor")
    plate = paint | is_role("Graphite", "Gunmetal")
    metal = is_role("titanium")
    crystal = is_role("crystal")
    machine = is_role("Dark mechanical", "recess")
    # Metres on a fighter; damage and plating grow with the square root of a larger hull.
    fine = points * metres * (7.5 / (diameter * scale)) ** 0.55
    rough = fractal(fine * 6.5, 4)
    speck = fractal(fine * 34.0, 2)
    streak = fractal(fine * np.array([4.2, 0.45, 4.2]) + seed[:, None] * 31.0, 3)
    broad = fractal(points / diameter * 11.0, 3)

    occlusion = np.clip(shade[:, 0], 0, 1) ** 1.15 * (0.35 + 0.65 * np.clip(shade[:, 1] * 1.12, 0, 1))
    exposed = np.clip(shade[:, 1] * 1.15 - 0.15, 0, 1)
    edge = np.clip(np.arccos(np.clip(shade[:, 2], 0, 1)) * 2.2 - 0.12, 0, 1) * exposed

    length = 0.34 * (diameter * scale) ** 0.55 / metres
    groove = max(0.0085 * (diameter * scale) ** 0.42 / metres, texel * 1.6)
    if kind in KORRATH:
        # Riveted siege armour is laid like masonry, in smaller, heavier blocks.
        length *= 0.62
    seam, bolt, cell = plating(points, normals, seed, length, groove)
    if kind in VASHAR:
        gap, cell = cell_edges(points / (length * 0.9))
        seam, bolt = 1 - smooth(0.02, 0.07, gap), np.zeros_like(seam)
        seam *= smooth(0.35, 0.6, rough)
    structure = is_role("Dark mechanical")
    busy = (plate & (seed > (0.0 if kind in KORRATH else 0.18))) | structure
    seam, bolt = seam * busy, bolt * busy * (cell > 0.45)

    # Paint fails first on corners, then along seams, then where grit struck it.
    attack = edge * 1.15 + (rough - 0.5) * 1.0 + (speck - 0.5) * 0.7
    wear = smooth(0.46, 0.62, attack) * plate
    lip = np.clip(1 - np.abs(seam - 0.35) * 3, 0, 1) * smooth(0.52, 0.68, rough) * 0.75
    chips = smooth(0.69, 0.73, speck * 0.55 + rough * 0.35 + broad * 0.22) * exposed
    scratch = smooth(0.735, 0.765, noise(np.stack([fine[:, 0] * 26 + seed * 91, fine[:, 1] * 2.2 + fine[:, 0] * 5, fine[:, 2] * 26], 1))) * smooth(0.5, 0.65, broad)
    wear = np.maximum.reduce([wear, lip * (plate | structure), chips * plate * 0.9, scratch * plate * 0.55, bolt * 0.8 * paint])
    wear = np.where(metal, smooth(0.2, 0.9, edge + (rough - 0.4)), wear)
    wear = np.where(machine, np.maximum(smooth(0.35, 0.8, edge * 1.2 + (rough - 0.5) * 0.8) * 0.8, wear * 0.7), wear)

    height = 0.62 - 0.5 * seam + 0.18 * bolt - 0.10 * np.where(paint, smooth(0.3, 0.6, wear), 0) * (1 - bolt)
    height += (broad - 0.5) * 0.16 * plate + (speck - 0.5) * 0.05

    grime = (1 - np.clip(shade[:, 1], 0, 1)) * 0.5 + smooth(0.5, 0.85, streak) * 0.45
    aft = smooth(0.1, 0.5, points[:, 1] / diameter) # Soot collects toward the drives.
    tone = 0.62 + (cell - 0.5) * 0.26 * busy + (seed - 0.5) * 0.16 - grime * (0.45 + 0.35 * aft) + (rough - 0.5) * 0.12
    tone -= 0.22 * seam
    if crystal.any():
        near, _ = cell_edges(points[crystal] / diameter * 13.0 + (noise(points[crystal] / diameter * 21.0)[:, None] - 0.5) * 0.9)
        veins = (1 - smooth(0.0, 0.075, near)) * smooth(0.32, 0.6, fractal(points[crystal] / diameter * 9.0 + 40.0, 2))
        tone[crystal] = np.clip(veins + edge[crystal] * 0.5, 0, 1)
        height[crystal], wear[crystal] = 0.62, 0
        occlusion[crystal] = 0.45 + 0.55 * occlusion[crystal]

    result = np.zeros((SIZE * SIZE, 4), np.float32)
    result[:] = (1, 0, 0.62, 0.62)
    result[covered] = np.stack([occlusion, wear, height, tone], 1)
    # Sixty-four steps are below the block compression's own error and halve the file.
    return np.round(np.clip(result, 0, 1) * 63) / 63


def write_png(path: Path, pixels):
    rows = (pixels.reshape(SIZE, SIZE, 4) * 255 + 0.5).astype(np.uint8)
    flat = rows.reshape(SIZE, -1).astype(np.int16)
    up = np.vstack([flat[:1], np.diff(flat, axis=0)]).astype(np.uint8)
    raw = np.hstack([np.full((SIZE, 1), 2, np.uint8), up]).tobytes()

    def chunk(tag, body):
        return struct.pack(">I", len(body)) + tag + body + struct.pack(">I", zlib.crc32(tag + body))

    path.write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", SIZE, SIZE, 8, 6, 0, 0, 0))
                     + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))


def main():
    arguments = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    source = (ROOT / "scripts/alien.gd").read_text(encoding="utf-8")

    def table(name):
        body = source.split("const %s := {" % name, 1)[1].split("}", 1)[0]
        return {kind: float(value) for kind, value in re.findall(r'"(\w+)": ([0-9.]+),', body)}

    diameters, scales = table("VISUAL_DIAMETERS"), table("VISUAL_SCALE")
    kinds = [name for name in arguments if not name.startswith("--")] or list(diameters)
    RAW.mkdir(parents=True, exist_ok=True)
    for kind in kinds:
        path = ALIENS / (kind.lower() + ".glb")
        cache = RAW / (kind.lower() + ".npz")
        document, blob = read_glb(path)
        roles = [document["materials"][p["material"]]["name"] for p in document["meshes"][0]["primitives"]]
        if "--compose" in arguments:
            passes = dict(np.load(cache))
        else:
            bpy.ops.wm.read_factory_settings(use_empty=True)
            parts = read_parts(document, blob)
            corners = np.vstack(parts).copy()
            # glTF is Y up; the painted detail below thinks in Blender's Z up.
            corners[:, :3] = np.stack([corners[:, 0], -corners[:, 2], corners[:, 1]], 1)
            ids = np.concatenate([np.full(len(p) // 3, i, np.int32) for i, p in enumerate(parts)])
            body, uv = unwrap(kind, corners, ids)
            passes = bake(body, roles, diameters[kind])
            np.savez(cache, **passes)
            write_glb(path, document, blob, parts, uv)
        target = ALIENS / (kind.lower() + "-surface.png")
        started = time.time()
        write_png(target, compose(kind, passes, roles, diameters[kind], scales[kind]))
        print("SURFACE %s %d KB, composed in %d s" % (kind, target.stat().st_size // 1024, time.time() - started), flush=True)


if __name__ == "__main__":
    main()
