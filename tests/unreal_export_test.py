"""Check the binaries produced by Unreal/Tools/export_scene.gd before UE import."""
from array import array
from collections import defaultdict
import json
import math
from pathlib import Path
import struct
import sys
import unittest


ROOT = Path(__file__).resolve().parents[1]
SCENE = ROOT / "build/ue59/scene"


def read_array(stream, kind, count):
    data = array(kind)
    data.fromfile(stream, count)
    if sys.byteorder != "little":
        data.byteswap()
    return data


@unittest.skipUnless(SCENE.is_dir(), "Run the headless Unreal scene export first")
class UnrealExportTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.manifest = json.loads((SCENE / "materials.json").read_text(encoding="utf-8"))
        cls.world = json.loads((SCENE / "map1.json").read_text(encoding="utf-8"))
        cls.groups = defaultdict(list)
        for group in cls.world["groups"]:
            cls.groups[group["kind"]].append(group)

    def test_source_textures(self):
        for stem, source in [("Waymark", "ships/liberator.glb"), ("Sentinel", "aliens/sentinel.glb"),
                             ("Scout", "aliens/scout.glb"), ("Heavy", "aliens/heavy.glb")]:
            glb = (ROOT / "assets" / source).read_bytes()
            end = 20 + struct.unpack_from("<I", glb, 12)[0]
            doc = json.loads(glb[20:end])
            for image in doc["images"]:
                view = doc["bufferViews"][image["bufferView"]]
                start = end + 8 + view.get("byteOffset", 0)
                name = f"{stem}-{image['name']}.png"
                self.assertEqual((SCENE / name).read_bytes(), glb[start:start + view["byteLength"]])
                for material in self.manifest[stem]:
                    self.assertEqual(material[image["name"]], name)
        images = {"vapour.png"}
        for stem, surfaces in self.manifest.items():
            for material in surfaces:
                images.update(value for value in material.values() if isinstance(value, str) and value.endswith(".png"))
                if stem.startswith("Basalt"):
                    self.assertEqual(material["style"], "basalt")
                    for channel in ("albedo", "normal", "orm"):
                        self.assertEqual(material[channel], f"basalt-{channel}.png")
                    for field in ("relief", "wear"):
                        self.assertEqual(field in material, not stem.endswith("Far"))
        for name in images:
            package = Path(name).stem.replace("-", "_").casefold()
            self.assertNotIn(package, {stem.casefold() for stem in self.manifest})
            with (SCENE / name).open("rb") as stream:
                self.assertEqual(stream.read(8), b"\x89PNG\r\n\x1a\n")
        lights = [m for m in self.manifest["Waymark"] if m.get("emissive") == m["albedo"]]
        self.assertEqual(sorted(m["glow"][0] for m in lights), [1.25, 1.5])

    def test_sections_and_placement(self):
        expected = {"Waymark": 15, "Sentinel": 7, "Scout": 7, "Heavy": 7, "Outpost": 2,
                    "Frigate": 4, "TransitGate": 5, "Gantry": 4, "Derelict": 2, "OrbitalDebris": 3}
        for name, count in expected.items():
            self.assertEqual(len(self.manifest[name]), count)
        for name, materials in self.manifest.items():
            with self.subTest(mesh=name), (SCENE / f"{name}.mesh").open("rb") as stream:
                self.assertEqual(struct.unpack("<II", stream.read(8)), (0x44524232, len(materials)))
                for section, material in enumerate(materials):
                    count, size = struct.unpack("<II", stream.read(8))
                    self.assertGreater(count, 0)
                    self.assertGreater(size, 0)
                    self.assertEqual(size % 3, 0)
                    vertices = read_array(stream, "f", 14 * count)
                    indices = read_array(stream, "I", size)
                    self.assertLess(max(indices), count)
                    self.assertTrue(all(map(math.isfinite, vertices)))
                    for i in range(0, count, max(1, count // 100)):
                        self.assertAlmostEqual(math.hypot(*vertices[i * 14 + 3:i * 14 + 6]), 1, places=5)
                    if name == "Outpost":
                        self.assertEqual(material, {})
                        self.check_docks(section, vertices)
                    if name == "Frigate" or name.endswith("Far"):
                        self.assertFalse(any(vertices[6::14]) or any(vertices[7::14]))
                    if name in ("Derelict", "Gantry") and material["style"] == "panel":
                        self.assertGreater(max(vertices[8::14]) - min(vertices[8::14]), 0.4)
                    if name == "BasaltCliff":
                        self.assertGreater(count, 20000)
                self.assertFalse(stream.read(1))

    def check_docks(self, section, vertices):
        if section == 1:
            self.assertGreater(max(vertices[12::14]), 1.0)
            # The current workshop bake only uses the warm channel.
            self.assertFalse(any(vertices[13::14]))
        if section == 0:
            # The structural frame includes the beacon, metal tags and lamp power.
            self.assertAlmostEqual(min(vertices[0::14]), -235, places=2)
            self.assertAlmostEqual(min(vertices[2::14]), -321.984, places=2)
            self.assertGreater(max(vertices[6::14]), 10)
            self.assertAlmostEqual(vertices[8], 73 / 255, places=6)
            self.assertAlmostEqual(vertices[11], 168 / 255, places=6)

    def test_map_instances(self):
        counts = {kind: sum(len(g["instances"]) for g in groups) for kind, groups in self.groups.items()}
        self.assertEqual(counts, {"lane": 151, "rubble": 1416, "physical": 24, "belt": 480,
                                  "wreck": 1, "derelict": 2, "debris": 3, "gantry": 1, "gate": 1,
                                  "hub": 2377, "terrain": 522, "survey": 1105, "relay": 630,
                                  "parked": 12, "freight": 10, "markings": 1})
        placed = {g["mesh"] for g in self.world["groups"]}
        self.assertEqual(set(self.manifest), placed | {"Waymark", "Scout", "Sentinel", "Heavy", "Outpost",
                                                       "HullFin", "HullWedge", "HullKeel"})
        for group in self.world["groups"]:
            self.assertTrue(group["instances"])
            for pose in group["instances"]:
                self.assertEqual(len(pose), 12)
                self.assertTrue(all(map(math.isfinite, pose)))
                axes = [pose[i:i + 3] for i in (3, 6, 9)]
                for a, b in zip(axes, axes[1:] + axes[:1]):
                    self.assertGreater(math.hypot(*a), 0)
                    self.assertAlmostEqual(sum(x*y for x, y in zip(a, b)) / math.hypot(*a) / math.hypot(*b), 0, places=4)
        poses = {g["mesh"]: g["instances"][0] for g in self.world["groups"]}
        self.assertEqual(poses["Frigate"][:3], [196, 18, -742])
        self.assertEqual(poses["TransitGate"][:3], [0, 120, -900])
        self.assertEqual(poses["DockMarkings"][:3], [-38, -14, -282])
        self.assertEqual([round(x, 1) for x in poses["OrbitalDebris"][:3]], [-6333.3, 3500, -11333.3])
        self.assertEqual([round(x, 1) for x in poses["Reflector"][:3]], [-220, 18.2, 440])
        self.assertEqual([round(x, 3) for x in poses["BasaltCliff"]],
                         [-79.4, 5.6, -492.3, 58.556, -9.895, -8.558, 13.359, 83.767, -5.448, 8.162, 2.167, 53.336])

    def test_fragment_material_masks(self):
        for name in ("HullFin", "HullWedge", "HullKeel"):
            self.assertEqual(self.manifest[name][0]["style"], "spall")
            with self.subTest(mesh=name), (SCENE / f"{name}.mesh").open("rb") as stream:
                _, sections, count, _ = struct.unpack("<4I", stream.read(16))
                self.assertEqual(sections, 1)
                vertices = read_array(stream, "f", 14 * count)
                masks = set(zip(vertices[8::14], vertices[9::14], vertices[10::14]))
                self.assertEqual(masks, {(1, 0, 0), (0, 1, 0), (0, 0, 1), (0, 0, 0)})

    def test_rock_placements(self):
        lane = {g["mesh"] for g in self.groups["lane"]}
        self.assertEqual(len(lane), 7)
        self.assertFalse(any(name.endswith("Far") for name in lane))
        for group in self.groups["physical"]:
            self.assertIn(group["mesh"], lane)
            self.assertEqual(len(group["instances"]), len(group["radii"]))
            for pose, radius in zip(group["instances"], group["radii"]):
                self.assertTrue(4 <= radius <= 16)
                for i in (3, 6, 9):
                    self.assertAlmostEqual(math.hypot(*pose[i:i+3]), radius, places=4)
        self.assertEqual(len(self.groups["belt"]), 3)
        for group in self.groups["belt"]:
            self.assertEqual(len(group["instances"]), 160)
            self.assertEqual(len(group["shades"]), 160)
            for pose in group["instances"]:
                self.assertTrue(6500 <= math.hypot(pose[0], pose[2]) <= 8667)
        # The last rock also catches a changed draw sequence in earlier layers.
        last = self.groups["belt"][-1]["instances"][-1]
        self.assertEqual([round(x, 1) for x in last[:3]], [8342.9, -1685.7, 1008.7])

    def test_nanite_replacements_fit_the_exported_rock_placements(self):
        def bounds(stem):
            with (SCENE / f"{stem}.mesh").open("rb") as stream:
                magic, sections, count, _ = struct.unpack("<4I", stream.read(16))
                self.assertEqual((magic, sections), (0x44524232, 1))
                vertices = read_array(stream, "f", 14 * count)
            return [(min(vertices[i::14]), max(vertices[i::14])) for i in range(3)]

        # UE reuses the transforms and per-instance shades from the proxy
        # groups. A shifted pivot or a mesh in different units breaks the belt.
        proxies = {g["mesh"] for g in self.groups["belt"] + self.groups["rubble"]}
        self.assertTrue(proxies)
        for proxy in proxies:
            with self.subTest(mesh=proxy):
                detail = proxy.removesuffix("Far")
                self.assertIn("relief", self.manifest[detail][0])
                for coarse, fine in zip(bounds(proxy), bounds(detail)):
                    for a, b in zip(coarse, fine):
                        self.assertAlmostEqual(a, b, delta=.06)

    def test_site_collision(self):
        self.assertEqual(len(self.world["boxes"]), 54)
        self.assertIn({"position": [1800, 628, -1850], "size": [56, 70, 80]}, self.world["boxes"])
        self.assertEqual(len(self.world["spheres"]), 5)
        self.assertIn({"position": [-1316, 356, -1430], "radius": 11}, self.world["spheres"])

    def test_cloud_volumes(self):
        banks = self.world["clouds"]
        self.assertEqual(len(banks), 49)
        self.assertEqual(banks[0]["position"], [-190, 10, -1080])
        for bank in banks:
            self.assertTrue(all(size > 0 for size in bank["radius"]))
            self.assertTrue(0 < bank["density"] <= 1)
        for bank in banks[9:]:
            self.assertTrue(1166 <= math.hypot(*bank["position"]) <= 5001)

    def test_sled_dispatch(self):
        parked = [pose[:3] for g in self.groups["parked"] for pose in g["instances"]]
        self.assertEqual(len(set(map(tuple, parked))), 12)
        self.assertAlmostEqual(min(p[2] for p in parked), -241.2, places=4)
        for group in self.groups["freight"]:
            self.assertEqual(len(group["runs"]), len(group["instances"]))
            for pose, (start, end, seconds, offset, phase) in zip(group["instances"], group["runs"]):
                self.assertIn(round(pose[0], 2), (-44.12, -51.72))
                self.assertEqual(pose[1], -14)
                self.assertAlmostEqual(start, 0.4 * phase - 282, places=4)
                leg = seconds + 1.6
                u = min(1, (offset % leg) / seconds)
                travel = u*u*(3 - 2*u)
                self.assertAlmostEqual(pose[2], start + (end - start) * (travel if offset < leg else 1 - travel), places=4)


if __name__ == "__main__":
    unittest.main()
