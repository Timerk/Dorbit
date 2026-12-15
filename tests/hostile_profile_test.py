"""Sample the actual light alien meshes head-on, before flight presentation scaling."""
import json
import math
from pathlib import Path
import struct
import unittest


ALIENS = Path(__file__).resolve().parents[1] / "assets" / "aliens"
SAMPLES_PER_METRE = 48


def front_view(kind):
    data = (ALIENS / f"{kind.lower()}.glb").read_bytes()
    end = 20 + struct.unpack_from("<I", data, 12)[0]
    doc = json.loads(data[20:end])

    def read(index, fmt):
        accessor = doc["accessors"][index]
        view = doc["bufferViews"][accessor["bufferView"]]
        offset = end + 8 + view.get("byteOffset", 0) + accessor.get("byteOffset", 0)
        stride = view.get("byteStride", struct.calcsize(fmt))
        return [struct.unpack_from(fmt, data, offset + i * stride) for i in range(accessor["count"])]

    # Sample both sides of each triangle. Looking down +Z, the lowest Z wins.
    visible = {}
    for part in doc["meshes"][0]["primitives"]:
        material = doc["materials"][part["material"]]["name"]
        vertices = [(x * SAMPLES_PER_METRE, y * SAMPLES_PER_METRE, z)
                    for x, y, z in read(part["attributes"]["POSITION"], "<fff")]
        index_type = doc["accessors"][part["indices"]]["componentType"]
        indices = read(part["indices"], {5123: "<H", 5125: "<I"}[index_type])
        for offset in range(0, len(indices), 3):
            (i,), (j,), (k,) = indices[offset:offset + 3]
            x, y, z = vertices[i]
            bx, by, bz = vertices[j]
            cx, cy, cz = vertices[k]
            det = (bx - x) * (cy - y) - (by - y) * (cx - x)
            if det == 0:
                continue
            for px in range(math.ceil(min(x, bx, cx)), math.floor(max(x, bx, cx)) + 1):
                for py in range(math.ceil(min(y, by, cy)), math.floor(max(y, by, cy)) + 1):
                    u = ((px - x) * (cy - y) - (py - y) * (cx - x)) / det
                    v = ((py - y) * (bx - x) - (px - x) * (by - y)) / det
                    if u >= 0 and v >= 0 and u + v <= 1:
                        depth = z + u * (bz - z) + v * (cz - z)
                        if (px, py) not in visible or depth < visible[px, py][0]:
                            visible[px, py] = depth, material
    return visible


class HostileProfileTest(unittest.TestCase):
    def check_profile(self, kind, minimum_area, solid, gaps):
        visible = front_view(kind)
        self.assertGreater(len(visible) / SAMPLES_PER_METRE**2, minimum_area)
        coated = sum(material == f"{kind} coated armor" for _, material in visible.values())
        self.assertGreater(coated / len(visible), .24)

        # Check small patches on both flanks so isolated vertices cannot pass.
        for points, filled in [(solid, True), (gaps, False)]:
            for x, y in points:
                for side in (-1, 1):
                    px = round(side * x * SAMPLES_PER_METRE)
                    py = round(y * SAMPLES_PER_METRE)
                    count = sum((px + i, py + j) in visible
                                for i in range(-2, 3) for j in range(-2, 3))
                    with self.subTest(kind=kind, x=side * x, y=y, filled=filled):
                        if filled:
                            self.assertGreaterEqual(count, 20)
                        else:
                            self.assertLessEqual(count, 5)

    def test_scout_hooks_wrap_inward(self):
        self.check_profile("Scout", 6.0,
                           solid=[(2.06, .95), (1.52, 1.35), (1.34, -1.27)],
                           gaps=[(1.34, .94), (1.18, -.82)])

    def test_sentinel_fins_frame_the_center_and_clear_the_talons(self):
        self.check_profile("Sentinel", 12.0,
                           solid=[(1.6, 1.50), (2.43, .60), (.40, -.98), (2.6, -1.48)],
                           gaps=[(.72, 1.28), (2.55, 1.14), (1.45, -1.03)])


if __name__ == "__main__":
    unittest.main()
