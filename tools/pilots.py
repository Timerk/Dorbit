#!/usr/bin/env python3
"""Provision or rotate private-group credentials with the game server stopped."""

import argparse
import hashlib
import json
import math
import os
from pathlib import Path
import re
import secrets
import time

# Use the runtime catalog to keep hull slots and cargo validation identical.
SHIP_MODELS = json.loads((Path(__file__).resolve().parents[1] / "assets/ships/catalog.json").read_text(encoding="utf-8"))
SKYLAB_BALANCE = json.loads((Path(__file__).resolve().parents[1] / "assets/skylab/balance-v1.json").read_text(encoding="utf-8"))


def ship_info(model: str) -> dict:
    return SHIP_MODELS["liberator" if model == "pathfinder" else model]

LASER_MODELS = {"laser", "mp-1", "lf-2", "lf-3", "lf-4"}
LAUNCHER_MODELS = {"hst-1", "hst-2"}
SHIELD_MODELS = {"shield", "sg3n-a02", "fs-01", "sg3n-a03", "sg3n-b00", "sg3n-b01", "sg3n-b02"}
ENGINE_MODELS = {"engine", "g3n-1010", "g3n-2010", "g3n-3210", "g3n-3310", "g3n-6900", "g3n-7900"}
GENERATOR_MODELS = SHIELD_MODELS | ENGINE_MODELS
EXTRA_FAMILIES = {"rep-1": "repair", "rep-2": "repair", "repair-auto": "repair-auto",
                  "cargo-expander": "cargo", "slot-cpu-1": "slots", "ammo-cpu": "ammo", "generator-cpu": "generators"}


def fitted_extra(equipment: dict, model: str, ship: str) -> bool:
    return any(isinstance(item, dict) and item.get("model") == model and item.get("ship") == ship
               and isinstance(item.get("slot"), str) and item["slot"].startswith("extra")
               for item in equipment["items"].values())


def starter_equipment() -> dict:
    return {"revision": 0, "active_ship": "starter", "ships": {"starter": "pathfinder"},
            "items": {f"starter-{model}": {"model": model, "ship": "starter", "slot": slot}
                      for model, slot in [("laser", "laser1"), ("shield", "generator1"), ("engine", "generator2")]}}


def starter_ammo() -> dict:
    return {"x1": 10000, "x2": 0, "x3": 0, "x4": 0, "r-310": 100, "plt-2026": 0, "plt-2021": 0, "plt-3030": 0, "eco-10": 0, "hstrm-01": 0}


def valid_ammo(data: object, legacy: bool = False) -> bool:
    return (isinstance(data, dict) and data.keys() == ({"x1", "x2", "x3", "x4"} if legacy else starter_ammo().keys())
            and all(type(amount) is int and 0 <= amount <= 2_000_000_000 for amount in data.values()))


def valid_equipment(data: object) -> bool:
    if (not isinstance(data, dict) or type(data.get("revision")) is not int
            or not 0 <= data["revision"] <= 2_000_000_000
            or not isinstance(data.get("ships"), dict) or not data["ships"]
            or not isinstance(data.get("items"), dict)
            or not isinstance(data.get("active_ship"), str) or data["active_ship"] not in data["ships"]
            or ("research" in data and not valid_research(data["research"]))
            or ("story" in data and not valid_story(data["story"]))
            or ("side_quests" in data and not valid_side_quests(data["side_quests"]))
            or ("expedition" in data and not valid_expedition(data["expedition"]))
            or ("gates" in data and not valid_gates(data["gates"]))):
        return False
    for ship, model in data["ships"].items():
        if (not isinstance(ship, str) or not re.fullmatch(r"[a-z0-9_-]{1,32}", ship)
                or not isinstance(model, str) or model not in (*SHIP_MODELS, "pathfinder")):
            return False
    occupied = set()
    families = set()
    for identifier, item in data["items"].items():
        if (not re.fullmatch(r"[a-z0-9_-]{1,32}", identifier) or not isinstance(item, dict)
                or not isinstance(item.get("model"), str)
                or item["model"] not in LASER_MODELS | GENERATOR_MODELS | LAUNCHER_MODELS | EXTRA_FAMILIES.keys()
                or not valid_engineering(item)
                or not isinstance(item.get("ship"), str) or not isinstance(item.get("slot"), str)):
            return False
        if "enabled" in item and (type(item["enabled"]) is not bool or item["model"] not in {"ammo-cpu", "generator-cpu", "repair-auto"}):
            return False
        if "ammo_type" in item and (item["model"] != "ammo-cpu" or item["ammo_type"] not in ("x1", "x2", "x3")):
            return False
        location = item["ship"], item["slot"]
        if location == ("", ""):
            continue
        if item["ship"] not in data["ships"]:
            return False
        hull = ship_info(data["ships"][item["ship"]])
        kind, count = ("launcher", 1) if item["model"] in LAUNCHER_MODELS else (("laser", hull["lasers"]) if item["model"] in LASER_MODELS else ("generator", hull["generators"]))
        if item["model"] in EXTRA_FAMILIES:
            family = item["ship"], EXTRA_FAMILIES[item["model"]]
            if family in families:
                return False
            families.add(family)
            kind, count = "extra", hull["extras"]
            if item["model"] != "slot-cpu-1" and fitted_extra(data, "slot-cpu-1", item["ship"]):
                count += 2
        slots = tuple(f"{kind}{index}" for index in range(1, count + 1))
        if item["ship"] not in data["ships"] or item["slot"] not in slots or location in occupied:
            return False
        occupied.add(location)
    return True

# Mirrors Research.SKILLS["cargo_compression"] in scripts/research.gd.
CARGO_COMPRESSION_PERCENT = (0, 4, 8, 12, 16, 25)


def cargo_capacity(equipment: dict, ship: str) -> int:
    capacity = ship_info(equipment["ships"][ship])["cargo"] * (2 if fitted_extra(equipment, "cargo-expander", ship) else 1)
    level = equipment.get("research", {}).get("skills", {}).get("cargo_compression", 0)
    return capacity * (100 + CARGO_COMPRESSION_PERCENT[level]) // 100


def valid_research(data: object) -> bool:
    # The server validates prerequisites and caps; bound what the tool relies on.
    return (isinstance(data, dict) and data.keys() == {"points", "skills", "resets"}
            and isinstance(data["skills"], dict)
            and all(isinstance(level, int) and 1 <= level <= 5 for level in data["skills"].values()))


# Story.STEPS requirements in save order, grouped by chapter.
STORY_REQUIRED = (
    1, 1, 5, 2, 1, 1, 10, 5, 6, 1,
    1, 1, 3, 1, 1, 1,
    1, 3, 4, 5, 6, 7,
    2, 1, 4, 5, 5, 6,
    1, 6, 4, 4, 1, 6,
    1, 7, 3, 6, 5, 7,
    2, 4, 7, 6, 6, 3,
    5, 1, 6, 4, 1, 5,
    2, 1, 7, 1, 5, 7,
    1, 4, 1, 7, 6, 6,
)
STORY_STEPS = len(STORY_REQUIRED)


def valid_story(data: object) -> bool:
    if (not isinstance(data, dict) or data.keys() - {"channel"} != {"step", "progress"}
            or not whole(data["step"], 0, STORY_STEPS)):
        return False
    step = int(data["step"])
    if step == STORY_STEPS:
        if data.get("channel") not in ("private", "public"):
            return False
    elif "channel" in data:
        return False
    return whole(data["progress"], 0, 0 if step == STORY_STEPS else STORY_REQUIRED[step] - 1)


def valid_side_quests(data: object) -> bool:
    lengths = (2, 5, 4)
    if (not isinstance(data, dict) or data.keys() != {"tracked", "steps", "endings"}
            or not whole(data["tracked"], -1, len(lengths) - 1)
            or any(not isinstance(data[k], list) or len(data[k]) != len(lengths) for k in ("steps", "endings"))):
        return False
    return all(whole(step, 0, length) and whole(ending, 0, 2)
               and (not ending or (step == length and data["tracked"] != i))
               for i, (step, ending, length) in enumerate(zip(data["steps"], data["endings"], lengths)))


def valid_expedition(data: object) -> bool:
    if (not isinstance(data, dict) or data.keys() - {"memories"} != {"signals", "archive", "intel", "routes", "repairs"}
            or not whole(data.get("memories", 0), 0, 31)
            or not whole(data["signals"], 0, 1048575) or not whole(data["archive"], 0, 1048575)
            or not whole(data["intel"], 0, 20)):
        return False
    archive = int(data["archive"])
    if archive & ~int(data["signals"]) or archive.bit_count() != data["intel"]:
        return False
    for counters in (data["routes"], data["repairs"]):
        if (not isinstance(counters, list) or len(counters) not in (4, 5)
                or not all(whole(value, 0, 2_000_000_000) for value in counters)):
            return False
    if len(data["routes"]) != len(data["repairs"]):
        return False
    # Each map needs all four survey bits before its first route.
    return all(count == 0 or (archive >> (4 * index)) & 0xF == 0xF
               for index, count in enumerate(data["routes"]))


def valid_engineering(item: dict) -> bool:
    if "level" not in item and "specialization" not in item:
        return True
    if not whole(item.get("level"), 1, 10):
        return False
    path = item.get("specialization")
    return ((item["model"] in LASER_MODELS and path in ("Power", "Hunter"))
            or (item["model"] in SHIELD_MODELS and path in ("Capacity", "Recovery"))
            or (item["model"] in ENGINE_MODELS and path in ("Cruise", "Sprint")))


def whole(value: object, low: int, high: int) -> bool:
    # Mirrors Skylab.integer: an older build that preserves unknown fields can
    # write a whole counter such as 7 as 7.0; the server accepts and normalizes it.
    return ((type(value) is int or (type(value) is float and value.is_integer()))
            and low <= value <= high)


# Mirrors GalaxyGates in scripts/galaxy_gates.gd: per-gate progress with at most
# 999 parts and operation progress below each gate's requirement.
GATE_OPERATION_REQUIRED = {"vashar": 8, "korrath": 10, "sylith": 12}


def gate_collection(data: object) -> object:
    # The single-gate ledger stored this record directly in equipment.gates.
    if isinstance(data, dict) and data.keys() == {"parts", "signal", "progress"}:
        return {"vashar": data}
    return data


def valid_gates(data: object) -> bool:
    data = gate_collection(data)
    if not isinstance(data, dict):
        return False
    for gate, state in data.items():
        if (gate not in GATE_OPERATION_REQUIRED or not isinstance(state, dict)
                or state.keys() != {"parts", "signal", "progress"}
                or not whole(state["parts"], 0, 999)
                or state["signal"] not in ("available", "active", "done")
                or not whole(state["progress"], 0, GATE_OPERATION_REQUIRED[gate] - 1 if state["signal"] == "active" else 0)):
            return False
    return True


def valid_cargo(data: object, equipment: dict) -> bool:
    prices = {"prometium", "endurium", "terbium", "prometid", "duranium", "xenomit", "promerium", "seprom"}
    if not isinstance(data, dict) or data.keys() != equipment["ships"].keys():
        return False
    for ship, hold in data.items():
        if not isinstance(hold, dict):
            return False
        capacity = cargo_capacity(equipment, ship)
        if any(resource not in prices or type(amount) is not int or not 1 <= amount <= 2 * capacity
               for resource, amount in hold.items()) or sum(hold.values()) > 2 * capacity:
            return False
    return True


def starter_skylab(at: int) -> dict:
    names = SKYLAB_BALANCE["modules"].keys()
    resources = list(SKYLAB_BALANCE["modules"]["storage"][0]["capacities"])
    return {"version": 1, "balance_version": 1, "lastSimulatedAt": at,
            "inventory": {r: SKYLAB_BALANCE["bootstrap"]["raw_stock"] if r in ("prometium", "endurium", "terbium") else 0 for r in resources},
            "modules": {n: {"level": SKYLAB_BALANCE["bootstrap"]["levels"][n], "enabled": True, "upgrade": None} for n in names},
            "carry": {n: 0.0 for n in names}, "robots": {n: {"active": [], "credit": 0, "advanced": 0} for n in names if n.endswith("Collector")},
            "shipment": None, "fair_turn": 0, "last_outputs": {n: 0 for n in names}, "last_net": {r: 0 for r in resources}}


def valid_skylab(lab: object, equipment: dict) -> bool:
    balance = SKYLAB_BALANCE
    modules = balance["modules"]
    resources = {"prometium", "endurium", "terbium", "prometid", "duranium", "xenomit", "promerium", "seprom"}
    collectors = {name for name in modules if name.endswith("Collector")}
    def integer(value, low=0, high=2_000_000_000):
        return type(value) is int and low <= value <= high
    if (not isinstance(lab, dict) or lab.get("version") != 1 or lab.get("balance_version") != 1
            or not integer(lab.get("lastSimulatedAt"), high=10_000_000_000)
            or not integer(lab.get("fair_turn"), high=1)):
        return False
    for field, keys in [("inventory", resources), ("modules", set(modules)), ("carry", set(modules)),
                        ("robots", collectors), ("last_outputs", set(modules)), ("last_net", resources)]:
        if not isinstance(lab.get(field), dict) or lab[field].keys() != keys:
            return False
    if any(not integer(x) for x in lab["inventory"].values()) or any(not integer(x, -2_000_000_000) for x in lab["last_net"].values()):
        return False
    if any(not integer(x) for x in lab["last_outputs"].values()):
        return False
    for name, module in lab["modules"].items():
        if (not isinstance(module, dict) or not integer(module.get("level"), high=len(modules[name]))
                or type(module.get("enabled")) is not bool):
            return False
        carry = lab["carry"][name]
        rate = modules[name][module["level"]-1]["rate_per_hour"] if module["level"] else 0
        if type(carry) not in (int, float) or not math.isfinite(carry) or not 0 <= carry <= (2 if name == "xeno" else 1) + rate * 1.48 / 60:
            return False
        job = module.get("upgrade")
        if job is not None:
            if (name == "transport" or not isinstance(job, dict) or not integer(job.get("targetLevel"), 1, 20)
                    or job["targetLevel"] != module["level"] + 1
                    or not integer(job.get("startedAt"), high=10_000_000_000)
                    or not integer(job.get("finishesAt"), high=10_000_000_000)
                    or job["finishesAt"] <= job["startedAt"]):
                return False
            if name != "basic" and job["targetLevel"] > lab["modules"]["basic"]["level"]:
                return False
    if not lab["modules"]["basic"]["enabled"] or lab["modules"]["basic"]["level"] < 1:
        return False
    for robots in lab["robots"].values():
        if (not isinstance(robots, dict) or not isinstance(robots.get("active"), list)
                or len(robots["active"]) > 12 or not integer(robots.get("credit")) or not integer(robots.get("advanced"))):
            return False
        for robot in robots["active"]:
            if (not isinstance(robot, dict) or robot.get("kind") not in ("credit", "advanced")
                    or not integer(robot.get("startedAt"), high=10_000_000_000)
                    or not integer(robot.get("expiresAt"), high=10_000_000_000)
                    or robot["expiresAt"] - robot["startedAt"] != 172800):
                return False
    shipment = lab.get("shipment")
    if shipment is not None:
        if (not isinstance(shipment, dict) or not isinstance(shipment.get("id"), str)
                or shipment.get("recipientId") not in equipment["ships"]
                or not isinstance(shipment.get("manifest"), dict) or not shipment["manifest"]
                or any(r not in resources or not integer(a, 1) for r, a in shipment["manifest"].items())
                or sum(shipment["manifest"].values()) > cargo_capacity(equipment, shipment["recipientId"])
                or not integer(shipment.get("dispatchedAt"), high=10_000_000_000)
                or not integer(shipment.get("arrivesAt"), high=10_000_000_000)
                or shipment["arrivesAt"] < shipment["dispatchedAt"] or shipment.get("delivered") is not False):
            return False
    return True


def valid_boosts(data: object, equipment: dict) -> bool:
    groups = {"prometid": {"lasers", "rockets"}, "duranium": {"shields", "engines"},
              "promerium": {"lasers", "rockets", "shields", "engines"},
              "seprom": {"lasers", "rockets", "shields"}}
    if not isinstance(data, dict) or data.keys() != equipment["ships"].keys():
        return False
    for boost in data.values():
        if not isinstance(boost, dict):
            return False
        for group, entry in boost.items():
            if (not isinstance(entry, dict) or entry.keys() != {"resource", "remaining"}
                    or not isinstance(entry["resource"], str)
                    or group not in groups.get(entry["resource"], set())):
                return False
            remaining = entry["remaining"]
            maximum = 2_000_000_000
            if (type(remaining) not in (int, float) or not math.isfinite(remaining)
                    or not 0 < remaining <= maximum
                    or group in ("lasers", "rockets") and remaining != int(remaining)):
                return False
    return True


def migrate_skylab_credits(record: dict) -> bool:
    import copy
    old = record.get("uridium")
    if type(old) is not int or not 0 <= old <= 2_000_000_000 or record["credits"] + old * 100 > 2_000_000_000:
        return False
    lab = copy.deepcopy(record.get("skylab"))
    if not isinstance(lab, dict) or not isinstance(lab.get("robots"), dict):
        return False
    for robots in lab["robots"].values():
        if (not isinstance(robots, dict) or type(robots.get("uridium")) is not int
                or "advanced" in robots or not isinstance(robots.get("active"), list)):
            return False
        robots["advanced"] = robots.pop("uridium")
        for robot in robots["active"]:
            if not isinstance(robot, dict) or robot.get("kind") not in ("credit", "uridium"):
                return False
            if robot["kind"] == "uridium": robot["kind"] = "advanced"
    if not valid_skylab(lab, record["equipment"]):
        return False
    record["skylab"] = lab
    record["credits"] += record.pop("uridium") * 100
    return True


def write_new(path: Path, data: dict, *, indent: int | None = 2) -> None:
    # Exclusive creation preserves interrupted files and existing credentials.
    with path.open("x", encoding="utf-8", newline="\n") as file:
        os.chmod(path, 0o600)
        json.dump(data, file, indent=indent)
        file.write("\n")
        file.flush()
        os.fsync(file.fileno())


def valid_journal_metadata(value: object) -> bool:
    return (isinstance(value, dict) and value.keys() == {"id", "sequence"}
            and isinstance(value.get("id"), str) and re.fullmatch(r"[0-9a-f]{32}", value["id"]) is not None
            and type(value.get("sequence")) is int and 0 <= value["sequence"] <= 9_007_199_254_740_991)


def replay_combat_journal(data: dict, path: Path) -> None:
    """Validate the snapshot/journal pair before provisioning writes any files."""
    metadata = data.get("combat_journal")
    if not valid_journal_metadata(metadata):
        raise ValueError("Invalid combat journal metadata")
    text = path.read_text(encoding="utf-8")
    if not text.endswith("\n"):
        raise ValueError("Interrupted combat journal")
    lines = text[:-1].split("\n")
    base = json.loads(lines[0])
    if (not valid_journal_metadata(base) or base["id"] != metadata["id"]
            or base["sequence"] > metadata["sequence"]):
        raise ValueError("Mismatched combat journal")
    sequence = base["sequence"]
    for line in lines[1:]:
        entry = json.loads(line)
        if (not isinstance(entry, list) or len(entry) != 2 or not all(isinstance(x, str) for x in entry)
                or hashlib.sha256(entry[0].encode()).hexdigest() != entry[1]):
            raise ValueError("Damaged combat journal record")
        body = json.loads(entry[0])
        if (not isinstance(body, dict) or body.keys() != {"sequence", "ammo", "boosts"}
                or type(body["sequence"]) is not int or body["sequence"] != sequence + 1
                or body["sequence"] > 9_007_199_254_740_991):
            raise ValueError("Unordered combat journal")
        sequence += 1
        if sequence <= metadata["sequence"]:
            continue  # Snapshot replacement completed before journal compaction.
        ammo, boosts = body["ammo"], body["boosts"]
        if (not isinstance(ammo, dict) or not isinstance(boosts, dict) or not (ammo or boosts)
                or any(pilot not in data["pilots"] or not valid_ammo(value) for pilot, value in ammo.items())
                or any(pilot not in data["pilots"] or not valid_boosts(value, data["pilots"][pilot]["equipment"])
                       for pilot, value in boosts.items())):
            raise ValueError("Invalid combat journal update")
        for pilot, value in ammo.items(): data["pilots"][pilot]["ammo"] = value
        for pilot, value in boosts.items(): data["pilots"][pilot]["boosts"] = value
    if sequence < metadata["sequence"]:
        raise ValueError("Truncated combat journal")
    metadata["sequence"] = sequence


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    parser.add_argument("pilot", help="Stable lowercase ID, 1..32 letters, digits, _ or -")
    parser.add_argument("credential", type=Path, help="New private client credential file")
    parser.add_argument("--init", action="store_true", help="Explicitly initialize a new ledger")
    parser.add_argument("--rotate", action="store_true", help="Replace an existing pilot token, preserving credits")
    parser.add_argument("--premium", choices=("on", "off"), help="Operator-set transport-duration flag for a pilot with initialized industry")
    args = parser.parse_args()
    if not re.fullmatch(r"[a-z0-9_-]{1,32}", args.pilot):
        parser.error("Invalid pilot ID")
    args.directory.mkdir(parents=True, exist_ok=True, mode=0o700)
    path = args.directory / "pilots.json"
    lock = args.directory / "pilots.json.lock"
    lock.mkdir()  # Same exclusive lock as the game server.
    try:
        for name in ("pilots.json.tmp", "pilots.json.bak.tmp", "pilots.json.combat.tmp"):
            if os.path.lexists(args.directory / name):
                parser.error(f"Interrupted {name} exists; preserve it and recover first")
        journal = path.with_name("pilots.json.combat")
        if args.init:
            if path.exists() or journal.exists() or args.rotate:
                parser.error("--init requires a new ledger and cannot be combined with --rotate")
            data = {"version": 6, "pilots": {}}
        else:
            data = json.loads(path.read_text(encoding="utf-8"))
            if data.get("version") not in (1, 2, 3, 4, 5, 6, 7, 8) or not isinstance(data.get("pilots"), dict) or not data["pilots"]:
                parser.error("Invalid ledger; preserve it and recover from backup")
            if data["version"] < 8 and journal.exists():
                parser.error("Unexpected combat journal beside a legacy ledger; preserve and recover both files")
            for pilot, record in data["pilots"].items():
                if (not re.fullmatch(r"[a-z0-9_-]{1,32}", pilot)
                        or not isinstance(record, dict)
                        or not isinstance(record.get("verifier"), str)
                        or not re.fullmatch(r"[0-9a-f]{64}", record["verifier"])
                        or type(record.get("credits")) is not int
                        or not 0 <= record["credits"] <= 2_000_000_000):
                    parser.error("Invalid pilot record; preserve it and recover from backup")
                if data["version"] == 1:
                    if "equipment" in record:
                        parser.error("Unexpected equipment in legacy ledger; preserve it and recover")
                    record["equipment"] = starter_equipment()
                elif not valid_equipment(record.get("equipment")):
                    parser.error("Invalid equipment; preserve it and recover from backup")
                equipment = record["equipment"]
                if "gates" in equipment:
                    equipment["gates"] = gate_collection(equipment["gates"])
                    for state in equipment["gates"].values():
                        for field in ("parts", "progress"):
                            state[field] = int(state[field])
                if data["version"] < 3:
                    if "cargo" in record:
                        parser.error("Unexpected cargo in legacy ledger; preserve it and recover")
                    record["cargo"] = {ship: {} for ship in record["equipment"]["ships"]}
                elif not valid_cargo(record.get("cargo"), record["equipment"]):
                    parser.error("Invalid cargo; preserve it and recover from backup")
                if data["version"] == 4 and "ammo" not in record and "boosts" not in record:
                    parser.error("Missing schema-4 progression; preserve it and recover")
                if data["version"] < 4 and "ammo" in record:
                    parser.error("Unexpected ammunition in legacy ledger; preserve it and recover")
                if "ammo" not in record and data["version"] < 5:
                    record["ammo"] = starter_ammo()
                elif not valid_ammo(record.get("ammo")) and not (data["version"] < 7 and valid_ammo(record.get("ammo"), legacy=True)):
                    parser.error("Invalid ammunition; preserve it and recover from backup")
                if data["version"] < 7 and set(record["ammo"]) == {"x1", "x2", "x3", "x4"}:
                    record["ammo"].update({kind: amount for kind, amount in starter_ammo().items() if kind not in record["ammo"]})
                if "boosts" not in record and data["version"] < 6:
                    record["boosts"] = {ship: {} for ship in record["equipment"]["ships"]}
                elif not valid_boosts(record.get("boosts"), record["equipment"]):
                    parser.error("Invalid resource boosts; preserve it and recover from backup")
                if data["version"] < 5 and any(field in record for field in ("skylab", "uridium", "premium")):
                    parser.error("Unexpected Skylab fields in legacy ledger; preserve it and recover")
                if "skylab" in record and data["version"] < 6:
                    if not migrate_skylab_credits(record):
                        parser.error("Invalid legacy industry or credit conversion overflow; original preserved")
                if (data["version"] >= 7 or "skylab" in record) and ("uridium" in record
                        or type(record.get("premium")) is not bool or not valid_skylab(record.get("skylab"), record["equipment"])):
                    parser.error("Invalid Skylab state; preserve it and recover from backup")
            if data["version"] == 8:
                try:
                    replay_combat_journal(data, journal)
                except (OSError, ValueError, TypeError, KeyError):
                    parser.error("Missing, mismatched or damaged combat journal; preserve and recover both files")
            else:
                data["version"] = 7 if any("skylab" in r for r in data["pilots"].values()) else 6
        # A schema-8 backup includes pending debits, rather than stale snapshot ammo.
        backup_data = json.loads(json.dumps(data)) if data["version"] == 8 else None
        exists = args.pilot in data["pilots"]
        if exists != args.rotate:
            parser.error("Use --rotate for an existing pilot; omit it for a new pilot")
        token = secrets.token_hex(32)
        credits = data["pilots"].get(args.pilot, {}).get("credits", 0)
        record = data["pilots"].setdefault(args.pilot, {"credits": credits, "equipment": starter_equipment(), "cargo": {"starter": {}}, "ammo": starter_ammo(), "boosts": {"starter": {}}})
        if data["version"] >= 7 and not exists:
            # Keep the authoritative bootstrap in Godot. Adding pilots to v6 requires it here too.
            record.update(premium=False, skylab=starter_skylab(int(time.time())))
        if args.premium is not None:
            if data["version"] < 7 or not exists:
                parser.error("Start the updated server once to initialize Skylab before setting transport benefits")
            record["premium"] = args.premium == "on"
        record["verifier"] = hashlib.sha256(token.encode()).hexdigest()
        temporary = path.with_name("pilots.json.tmp")
        if temporary.exists():
            parser.error("Interrupted pilots.json.tmp exists; preserve it and recover first")
        # Deliver the credential before activating it, so a write failure cannot strand a pilot.
        write_new(args.credential, {"id": args.pilot, "token": token})
        write_new(temporary, data)
        if path.exists():
            backup = path.with_name("pilots.json.bak.tmp")
            write_new(backup, backup_data if backup_data is not None else json.loads(path.read_text(encoding="utf-8")))
            os.replace(backup, path.with_name("pilots.json.bak"))
        os.replace(temporary, path)
        if data["version"] == 8:
            journal_temporary = journal.with_name(journal.name + ".tmp")
            write_new(journal_temporary, data["combat_journal"], indent=None)
            os.replace(journal_temporary, journal)
        if os.name == "posix":
            descriptor = os.open(args.directory, os.O_RDONLY | os.O_DIRECTORY)
            try:
                os.fsync(descriptor)
            finally:
                os.close(descriptor)
        print(f"Provisioned {args.pilot}. Keep {args.credential} private; credits: {credits}.")
    finally:
        lock.rmdir()


if __name__ == "__main__":
    main()
