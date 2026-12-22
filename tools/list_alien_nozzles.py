"""Print the emitters at the rear of alien GLBs, to fill AlienDrive.NOZZLES.

python tools/list_alien_nozzles.py Scout [Raider ...]

Each line is one connected emissive piece: its center and size in the GLB's own
units (-Z is the nose). Take the center of a nozzle's largest piece, move z out to the
cowl's rim, which ends near the printed hull bound, and use about half the opening's
width as the radius.
"""
import json
import struct
import sys
from pathlib import Path

ALIENS = Path(__file__).resolve().parents[1] / "assets" / "aliens"
FORMATS = {5123: "H", 5125: "I", 5126: "f"}


def rear_emitters(kind: str) -> tuple[float, list[tuple[list[float], list[float]]]]:
    data = (ALIENS / f"{kind.lower()}.glb").read_bytes()
    end = 20 + struct.unpack_from("<I", data, 12)[0]
    document = json.loads(data[20:end])

    def read(index: int, width: int) -> list[tuple]:
        entry = document["accessors"][index]
        view = document["bufferViews"][entry["bufferView"]]
        start = end + 8 + view.get("byteOffset", 0) + entry.get("byteOffset", 0)
        values = struct.unpack_from(f"<{entry['count'] * width}{FORMATS[entry['componentType']]}", data, start)
        return list(zip(*[iter(values)] * width))

    aft, pieces = -1e9, []
    for primitive in document["meshes"][0]["primitives"]:
        points = read(primitive["attributes"]["POSITION"], 3)
        aft = max(aft, max(point[2] for point in points))
        if not document["materials"][primitive["material"]]["name"].endswith("emission"):
            continue
        parent: dict[tuple, tuple] = {}

        def root(point: tuple) -> tuple:
            while parent.setdefault(point, point) != point:
                point = parent[point]
            return point

        places = [tuple(round(value, 4) for value in point) for point in points]
        indices = [index for (index,) in read(primitive["indices"], 1)]
        for a, b, c in zip(*[iter(indices)] * 3):
            parent[root(places[b])] = root(places[a])
            parent[root(places[c])] = root(places[a])
        groups: dict[tuple, list[tuple]] = {}
        for place in parent:
            groups.setdefault(root(place), []).append(place)
        for group in groups.values():
            low, high = [min(axis) for axis in zip(*group)], [max(axis) for axis in zip(*group)]
            pieces.append(([(a + b) / 2 for a, b in zip(low, high)], [b - a for a, b in zip(low, high)]))
    rear = [piece for piece in pieces if piece[0][2] > aft * 0.6]
    return aft, sorted(rear, key=lambda piece: -piece[0][2])


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    for name in sys.argv[1:]:
        bound, emitters = rear_emitters(name)
        print(f"{name}: hull ends at z={bound:.3f}")
        for center, size in emitters:
            print("  center", [round(v, 3) for v in center], "size", [round(v, 3) for v in size])
