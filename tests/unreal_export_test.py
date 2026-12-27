"""Check the binaries produced by Unreal/Tools/export_scene.gd before UE import."""
from array import array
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
    def test_source_textures(self):
        manifest = json.loads((SCENE / "materials.json").read_text(encoding="utf-8"))
        for stem, source in [("Waymark", "ships/liberator.glb"), ("Sentinel", "aliens/sentinel.glb")]:
            glb = (ROOT / "assets" / source).read_bytes()
            end = 20 + struct.unpack_from("<I", glb, 12)[0]
            doc = json.loads(glb[20:end])
            for image in doc["images"]:
                view = doc["bufferViews"][image["bufferView"]]
                start = end + 8 + view.get("byteOffset", 0)
                name = f"{stem}-{image['name']}.png"
                self.assertEqual((SCENE / name).read_bytes(), glb[start:start + view["byteLength"]])
                for material in manifest[stem]:
                    self.assertEqual(material[image["name"]], name)
        for channel in ("albedo", "normal", "orm"):
            name = f"rock-{channel}.png"
            self.assertEqual((SCENE / name).read_bytes(), (ROOT / "assets/sector" / name).read_bytes())
            for i in range(3):
                self.assertEqual(manifest[f"Rock{i}"][0][channel], name)
        lights = [m for m in manifest["Waymark"] if m.get("emissive") == m["albedo"]]
        self.assertEqual(sorted(m["glow"][0] for m in lights), [1.25, 1.5])

    def test_sections_and_placement(self):
        manifest = json.loads((SCENE / "materials.json").read_text(encoding="utf-8"))
        expected = {"Waymark": 15, "Sentinel": 7, "Rock0": 1, "Rock1": 1, "Rock2": 1, "Outpost": 3}
        self.assertEqual({name: len(items) for name, items in manifest.items()}, expected)
        for name, materials in manifest.items():
            with self.subTest(mesh=name), (SCENE / f"{name}.mesh").open("rb") as stream:
                self.assertEqual(struct.unpack("<II", stream.read(8)), (0x44524231, len(materials)))
                for section, material in enumerate(materials):
                    count, size = struct.unpack("<II", stream.read(8))
                    self.assertGreater(count, 0)
                    self.assertGreater(size, 0)
                    self.assertEqual(size % 3, 0)
                    vertices = read_array(stream, "f", 12 * count)
                    indices = read_array(stream, "I", size)
                    self.assertLess(max(indices), count)
                    self.assertTrue(all(map(math.isfinite, vertices)))
                    for i in range(0, count, max(1, count // 100)):
                        self.assertAlmostEqual(math.hypot(*vertices[i * 12 + 3:i * 12 + 6]), 1, places=5)
                    if name == "Outpost":
                        self.assertEqual(material, {})
                        self.check_docks(section, vertices)
                self.assertFalse(stream.read(1))

    def check_docks(self, section, vertices):
        if section == 0:
            # The structural frame includes the beacon, metal tags and lamp power.
            self.assertAlmostEqual(min(vertices[0::12]), -235, places=2)
            self.assertAlmostEqual(min(vertices[2::12]), -321.984, places=2)
            self.assertGreater(max(vertices[6::12]), 10)
            self.assertAlmostEqual(vertices[8], 73 / 255, places=6)
            self.assertAlmostEqual(vertices[11], 168 / 255, places=6)
        if section == 2:
            # Headless get_instance_transform() can silently stack all sleds
            # at the origin. Both ends of the apron must have parked freight.
            self.assertEqual(len(vertices) // 12, 135672)
            self.assertAlmostEqual(min(vertices[2::12]), -243.97, places=2)
            self.assertAlmostEqual(max(vertices[2::12]), -2.985, delta=0.01)
            self.assertLess(max(vertices[0::12]), -5)


if __name__ == "__main__":
    unittest.main()
