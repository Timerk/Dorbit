"""Build assets/sector/broken-world.glb, the forge world over Korrath Bastion.

Needs only Python and numpy: python tools/build_broken_world.py

The crust is a thick shell split into warped Voronoi cells and polygonised as an
unbroken planet of radius 1. Every vertex carries the direction of its own plate,
so shaders/broken_world.gdshader decides how far each plate has been thrown.

COLOR_0     plate direction * 0.5 + 0.5, random value per plate
TEXCOORD_0  distance to the nearest fracture / 0.1, plate angle from the breach / PI
"""
import json
import struct
from pathlib import Path

import numpy as np

OUTPUT = Path(__file__).parents[1] / "assets/sector/broken-world.glb"
# Planet-space directions. ArenaScenery.BREACH must match the first one.
BREACH = np.array([-0.62, 0.30, 0.725])
BREACH /= np.linalg.norm(BREACH)
# From the planet towards the arena. Plates facing away are never seen.
VIEW = np.array([-0.463, -0.244, 0.852])
rng = np.random.default_rng(5150)
LATTICE = rng.random((32, 32, 32)) * 2 - 1


def noise(p):
    base = np.floor(p).astype(int)
    f = p - base
    f = f * f * (3 - 2 * f)
    result = 0
    for dx in (0, 1):
        for dy in (0, 1):
            for dz in (0, 1):
                corner = LATTICE[(base[..., 0] + dx) & 31, (base[..., 1] + dy) & 31, (base[..., 2] + dz) & 31]
                weight = (f[..., 0] if dx else 1 - f[..., 0]) * (f[..., 1] if dy else 1 - f[..., 1]) \
                    * (f[..., 2] if dz else 1 - f[..., 2])
                result = result + corner * weight
    return result


def plates():
    count = 230
    index = np.arange(count) + 0.5
    height = 1 - 2 * index / count
    turn = np.pi * (1 + 5 ** 0.5) * index
    ring = np.sqrt(1 - height ** 2)
    spread = np.stack([np.cos(turn) * ring, height, np.sin(turn) * ring], 1) + rng.normal(0, 0.06, (count, 3))
    # Plates shatter into smaller pieces around the breach.
    burst = BREACH + rng.normal(0, 0.42, (700, 3))
    points = np.concatenate([burst, spread])
    points /= np.linalg.norm(points, axis=1, keepdims=True)
    kept = []
    for point in points:
        angle = np.arccos(np.clip(point @ BREACH, -1, 1))
        spacing = 0.115 + 0.23 * np.clip((angle - 0.22) / 0.9, 0, 1)
        if all(np.linalg.norm(point - other) > spacing for other in kept):
            kept.append(point)
    return np.array(kept)


def fields(p, own, others):
    """Distance outside this plate's own shell, and outside its fractures."""
    warp = np.stack([noise(p * 3.7 + shift) for shift in (0.0, 9.1, 17.3)], -1) * 0.036
    warp += np.stack([noise(p * 11.0 + shift) for shift in (3.0, 12.7, 23.9)], -1) * 0.013
    q = p + warp
    cut = np.full(p.shape[:-1], -9.0)
    near = ((q - own) ** 2).sum(-1)
    for other in others:
        cut = np.maximum(cut, (near - ((q - other) ** 2).sum(-1)) / (2 * np.linalg.norm(other - own)))
    cut += 0.003 + 0.010 * np.abs(noise(p * 21.0))
    radius = np.linalg.norm(p, axis=-1)
    surface = 1 + 0.006 * noise(p * 7.0) + 0.003 * noise(p * 19.0)
    floor = 0.80 + 0.055 * noise(p * 4.3 + 5.0) + 0.030 * noise(p * 15.0)
    return np.maximum(radius - surface, floor - radius), cut


def surface_net(field, origin, step):
    """Dual contouring without the solve: one vertex per sign-changing cell."""
    inside = field < 0
    corners = [(x, y, z) for x in (0, 1) for y in (0, 1) for z in (0, 1)]
    size = np.array(field.shape) - 1

    def at(volume, c):
        return volume[c[0]:c[0] + size[0], c[1]:c[1] + size[1], c[2]:c[2] + size[2]]

    total = sum(at(inside, c).astype(int) for c in corners)
    active = (total > 0) & (total < 8)
    ids = np.full(active.shape, -1)
    ids[active] = np.arange(active.sum())
    weight = np.zeros(active.sum())
    place = np.zeros((active.sum(), 3))
    for a in corners:
        for axis in range(3):
            if a[axis]:
                continue
            b = tuple(1 if k == axis else a[k] for k in range(3))
            va, vb = at(field, a)[active], at(field, b)[active]
            crossing = (va < 0) != (vb < 0)
            t = np.where(crossing, va / np.where(crossing, va - vb, 1), 0)
            point = np.tile(np.array(a, float), (len(va), 1))
            point[:, axis] = t
            place += point * crossing[:, None]
            weight += crossing
    cells = np.argwhere(active)
    vertices = origin + (cells + place / weight[:, None]) * step
    faces = []
    for axis in range(3):
        u, v = (axis + 1) % 3, (axis + 2) % 3
        low = [slice(1, -1)] * 3
        low[axis] = slice(0, -1)
        high = list(low)
        high[axis] = slice(1, None)
        a, b = inside[tuple(low)], inside[tuple(high)]
        edges = np.argwhere(a != b)
        if not len(edges):
            continue
        outward = a[tuple(edges.T)]
        cell = edges.copy()
        cell[:, u] += 1
        cell[:, v] += 1
        quad = []
        for du, dv in ((1, 1), (0, 1), (0, 0), (1, 0)):
            corner = cell.copy()
            corner[:, u] -= du
            corner[:, v] -= dv
            quad.append(ids[tuple(corner.T)])
        quad = np.stack(quad, 1)
        # glTF front faces are counter-clockwise.
        quad = np.where(outward[:, None], quad, quad[:, ::-1])
        faces += [quad[:, [0, 1, 2]], quad[:, [0, 2, 3]]]
    return vertices, np.concatenate(faces)


def main():
    seeds = plates()
    batches = []
    first = 0
    for index, own in enumerate(seeds):
        angle = np.arccos(np.clip(own @ BREACH, -1, 1))
        if angle < 0.15 or own @ VIEW < -0.32:
            continue  # Vaporised at the point of impact, or behind the planet.
        others = np.delete(seeds, index, 0)
        others = others[np.argsort(((others - own) ** 2).sum(1))[:22]]
        step = 0.0105 if angle < 0.62 else (0.0155 if angle < 1.1 else 0.028)
        reach = min(np.linalg.norm(others - own, axis=1).max(), 0.62)
        low = np.maximum(own * 0.88 - reach, -1.03)
        high = np.minimum(own * 0.88 + reach, 1.03)
        axes = [np.arange(a, b + step, step) for a, b in zip(low, high)]
        grid = np.stack(np.meshgrid(*axes, indexing="ij"), -1)
        shell, cut = fields(grid, own * 0.88, others * 0.88)
        field = np.maximum(shell, cut)
        # Close the mesh where the box clips it.
        for axis in range(3):
            edge = [slice(None)] * 3
            for end in (0, -1):
                edge[axis] = end
                field[tuple(edge)] = np.maximum(field[tuple(edge)], step)
        if not (field < 0).any():
            continue
        vertices, triangles = surface_net(field, low, step)
        a, b, c = (vertices[triangles[:, k]] for k in range(3))
        flat = np.cross(b - a, c - a)
        normals = np.zeros_like(vertices)
        for k in range(3):
            np.add.at(normals, triangles[:, k], flat)
        normals /= np.maximum(np.linalg.norm(normals, axis=1, keepdims=True), 1e-9)
        fracture = -fields(vertices, own * 0.88, others * 0.88)[1]
        color = np.concatenate([own * 0.5 + 0.5, [rng.random()]])
        batches.append((vertices, normals, np.tile(np.round(color * 255).astype(np.uint8), (len(vertices), 1)),
                        np.stack([np.clip(fracture / 0.1, 0, 1), np.full(len(vertices), angle / np.pi)], 1),
                        triangles + first))
        first += len(vertices)
    positions, normals, colors, uvs, triangles = (np.concatenate(part) for part in zip(*batches))
    write(positions.astype("<f4"), normals.astype("<f4"), colors, uvs.astype("<f4"), triangles.astype("<u4").ravel())
    print(f"{len(batches)} plates, {len(positions)} vertices, {len(triangles)} triangles, {OUTPUT.stat().st_size} bytes")


def write(positions, normals, colors, uvs, indices):
    views, accessors, blob = [], [], b""
    for data, kind, component, target in ((positions, "VEC3", 5126, 34962), (normals, "VEC3", 5126, 34962),
                                          (colors, "VEC4", 5121, 34962), (uvs, "VEC2", 5126, 34962),
                                          (indices, "SCALAR", 5125, 34963)):
        raw = data.tobytes()
        views.append({"buffer": 0, "byteOffset": len(blob), "byteLength": len(raw), "target": target})
        accessor = {"bufferView": len(views) - 1, "componentType": component, "count": len(data), "type": kind}
        if len(accessors) == 0:
            accessor.update(min=data.min(0).tolist(), max=data.max(0).tolist())
        if component == 5121:
            accessor["normalized"] = True
        accessors.append(accessor)
        blob += raw
    scene = {"asset": {"version": "2.0", "generator": "Dorbit build_broken_world.py"}, "scene": 0,
             "scenes": [{"nodes": [0]}], "nodes": [{"name": "Crust", "mesh": 0}],
             "meshes": [{"name": "Crust", "primitives": [{"indices": 4, "attributes": {
                 "POSITION": 0, "NORMAL": 1, "COLOR_0": 2, "TEXCOORD_0": 3}}]}],
             "accessors": accessors, "bufferViews": views, "buffers": [{"byteLength": len(blob)}]}
    text = json.dumps(scene, separators=(",", ":")).encode()
    text += b" " * (-len(text) % 4)
    OUTPUT.write_bytes(struct.pack("<4sII", b"glTF", 2, 28 + len(text) + len(blob))
                       + struct.pack("<I4s", len(text), b"JSON") + text
                       + struct.pack("<I4s", len(blob), b"BIN\0") + blob)


if __name__ == "__main__":
    main()
