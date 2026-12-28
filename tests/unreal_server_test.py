"""Map conversion and wire-level tests for a disposable Dorbit flight server."""
import json
import os
from pathlib import Path
import socket
import struct
import tempfile
import unittest
from unittest.mock import patch

from Unreal import trial


class FlightPackageTest(unittest.TestCase):
    def test_pair_renders_only_the_player(self):
        for testing in (False, True):
            with self.subTest(testing=testing):
                folder = Path("Session")
                player = trial.pair_command("127.0.0.1:7777", folder, False, testing)
                wingman = trial.pair_command("127.0.0.1:7777", folder, True, testing)
                self.assertIn("-DorbitWingman", wingman)
                self.assertIn("-nullrhi", wingman)
                self.assertNotIn("-RenderOffscreen", wingman)
                self.assertNotIn("-nullrhi", player)
                self.assertIn(trial.PAIR_GRAPHICS, player)
                self.assertNotIn(trial.PAIR_GRAPHICS, wingman)
                self.assertIn("-ResX=1920", player)
                self.assertIn("-ResY=1080", player)
                self.assertEqual("-RenderOffscreen" in player, testing)
                self.assertEqual("-fullscreen" in player, not testing)
                self.assertIn(trial.REPO / "tools/background.py", wingman)
                for args in (player, wingman):
                    self.assertIn("-FlightServer=127.0.0.1:7777", args)
                    self.assertEqual("-DorbitPairTest" in args, testing)
                self.assertFalse(any(str(arg).startswith("-PairCapture=") for arg in wingman))

    def test_map_uses_same_centimetres_and_departure_as_the_client(self):
        station = [{"position": [1, 2, 3], "size": [4, 5, 6]}]
        sector = {"boxes": [{"position": [0, 0, 45], "size": [10, 11, 12]}],
                  "spheres": [{"position": [10, 20, 40], "radius": 4}],
                  "groups": [{"kind": "belt"}, {"kind": "physical", "instances": [[1, 2, 3]], "radii": [8]}]}
        with tempfile.TemporaryDirectory() as root:
            path = Path(root)
            (path / "Data").mkdir()
            for name, value in (("collision", station), ("map1", sector)):
                (path / f"Data/{name}.json").write_text(json.dumps(value), encoding="utf-8")
            with patch.object(trial, "TRIAL", path), patch.object(trial, "ARCHIVE", path):
                trial.server_map()
            self.assertEqual((path / "Linux/map1.colliders").read_text().splitlines(), [
                "MapOne1 4", "4200 -3700 -600 300 200 250 0", "0 0 0 600 500 550 0",
                "500 1000 2000 0 0 0 400", "4200 100 200 0 0 0 800"])
        sector["groups"][1]["radii"] = []
        with self.assertRaises(ValueError):
            list(trial.map_colliders(station, sector))

    def test_package_needs_bootstrap_binary_and_cooked_data(self):
        with tempfile.TemporaryDirectory() as root, patch.object(trial, "WINDOWS", Path(root)):
            for name in ("Dorbit.exe", "Dorbit/Binaries/Win64/Dorbit.exe", "Dorbit/Content/Paks/Dorbit-Windows.pak",
                         "Dorbit/Content/Paks/Dorbit-Windows.utoc", "Dorbit/Content/Paks/Dorbit-Windows.ucas"):
                with self.assertRaises(SystemExit):
                    trial.require_package()
                path = Path(root) / name
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes(b"content")
            trial.require_package()


VERSION = 0x01425244
INPUT = struct.Struct("<IbbbBff")
SHIP = struct.Struct("<I9fII")
ENDPOINT = os.getenv("DORBIT_TEST_ENDPOINT")


@unittest.skipUnless(ENDPOINT, "Set DORBIT_TEST_ENDPOINT to an empty development server's IPv4:port")
class FlightServerTest(unittest.TestCase):
    def connect(self):
        host, port = ENDPOINT.split(":")
        peer = socket.create_connection((host, int(port)), timeout=4)
        self.addCleanup(peer.close)
        return peer

    def read(self, peer):
        packet = bytearray()
        length = 8 + SHIP.size * 10
        while len(packet) < length:
            part = peer.recv(length - len(packet))
            self.assertTrue(part, "Connection closed early")
            packet.extend(part)
        version, owner = struct.unpack_from("<II", packet)
        self.assertEqual(version, VERSION)
        ships = {record[0]: record[1:] for record in SHIP.iter_unpack(packet[8:]) if record[0]}
        self.assertIn(owner, ships)
        return owner, ships

    def test_bad_commands_close_only_the_sender(self):
        good = self.connect()
        good.sendall(INPUT.pack(VERSION, 0, 0, 0, 0, 0, 0))
        owner, _ = self.read(good)
        for bad in ((0, 0, 0, 0, 0, 0, 0), (VERSION, 2, 0, 0, 0, 0, 0),
                    (VERSION, 0, 0, 0, 1, float("nan"), 0)):
            with self.connect() as peer:
                peer.sendall(INPUT.pack(*bad))
                self.assertEqual(peer.recv(1), b"")
            self.assertEqual(self.read(good)[0], owner)

    def test_fragmented_input_motion_timeout_and_disconnect(self):
        first, second = self.connect(), self.connect()
        command = INPUT.pack(VERSION, 1, 0, 0, 1, 0, 0)
        first.sendall(command[:7])
        second.sendall(INPUT.pack(VERSION, 0, 0, 0, 0, 0, 0))
        observer, ships = self.read(second)
        self.assertEqual(set(ships), {observer})
        first.sendall(command[7:])
        pilot, ships = self.read(first)
        self.assertNotEqual(pilot, observer)
        self.assertEqual(set(ships), {pilot, observer})
        self.assertAlmostEqual(ships[pilot][5], 200, places=2)
        self.assertAlmostEqual(ships[pilot][8], 98.6, places=3)
        start = ships[pilot][0]
        for _ in range(18):
            _, ships = self.read(second)
        self.assertGreater(ships[pilot][0], start)
        self.assertEqual(ships[pilot][5], 0)
        first.close()
        for _ in range(12):
            _, ships = self.read(second)
            if pilot not in ships:
                break
        self.assertEqual(set(ships), {observer})
