"""Build, import, test or play the separate Windows flight trial."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import time

PROJECT = Path(__file__).resolve().parent
REPO = PROJECT.parent
GAME = PROJECT / "Dorbit.uproject"
SAVED = PROJECT / "Saved"
TRIAL = PROJECT / "Content/Trial"
READY = TRIAL / ".ready"
ARCHIVE = REPO / "build/ue59/standalone"
WINDOWS = ARCHIVE / "Windows"
FULL_HD = ("-ResX=1920", "-ResY=1080")
CAPTURES = ("Approach", "Impact", "ShieldBreak", "HullHit", "Destruction", "Debris", "Boost", "Waymark",
            "Docks", "Channel", "Wreck", "Gate", "Aegis",
            "CloseShield", "CloseBreak", "CloseHull", "CloseBlast", "CloseSmoke")


def run(*args, timeout=1800):
    print(">", subprocess.list2cmdline(args), flush=True)
    subprocess.run(args, cwd=REPO, check=True, timeout=timeout)


def export():
    godot = (Path(os.environ["LOCALAPPDATA"]) / "Programs/Godot/4.7.2-stable"
             / "Godot_v4.7.2-stable_win64_console.exe")
    for step in ["setup", "import"]:
        run("powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "tools/dev.ps1", step)
    run(godot, "--headless", "--path", REPO, "--script", "res://Unreal/Tools/export_scene.gd")
    run(sys.executable, "-m", "unittest", "discover", "-s", "tests", "-p", "unreal_export_test.py")


def engine_dir():
    base = Path(os.environ.get("UE_59_ROOT", Path(os.environ["ProgramFiles"]) / "Epic Games/UE_5.9"))
    version_file = base / "Engine/Build/Build.version"
    if not version_file.is_file():
        sys.exit(f"Install Unreal Engine 5.9 or set UE_59_ROOT to its directory. No {version_file}")
    version = json.loads(version_file.read_text(encoding="utf-8-sig"))
    if (version["MajorVersion"], version["MinorVersion"]) != (5, 9):
        sys.exit(f"Expected Unreal Engine 5.9 at {base}")
    return base / "Engine"


def editor_job(engine, name, *args):
    SAVED.mkdir(exist_ok=True)
    log = SAVED / f"{name}-{time.time_ns()}.log"
    editor = engine / "Binaries/Win64/UnrealEditor-Cmd.exe"
    # The private desktop job closes its children even on a timeout.
    try:
        run(sys.executable, REPO / "tools/background.py", editor, GAME,
            "-unattended", "-nosplash", "-nosound", "-nop4", "-NoLiveCoding",
            "-NoLoadStartupPackages", "-NoAutoLoadPackages", "-NoCrashDialog",
            "-RenderOffscreen", f"-abslog={log}", *args, timeout=3600)
    except subprocess.CalledProcessError:
        if log.is_file() and "GetLastError=4551" in log.read_text(encoding="utf-8-sig", errors="replace"):
            sys.exit("Windows Application Control blocked a module. Check Code Integrity events for the file.")
        raise
    finally:
        print("Log", log)
    return checked_log(log)


def checked_log(log):
    content = log.read_text(encoding="utf-8-sig", errors="replace")
    if any(item in content for item in ("Fatal error:", "LogPython: Error:", "LogFlightTrial: Error:", "LogMapOne: Error:",
                                        "LogShaderCompilers: Error:", "LogMaterial: Error:", "Failed to compile Material",
                                        "Default Material will be used", "Missing bUsedWith", "missing usage flag")):
        sys.exit(f"Errors in {log}")
    return content


def build(engine):
    run(engine / "Build/BatchFiles/Build.bat", "DorbitEditor", "Win64", "Development",
        f"-Project={GAME}", "-WaitMutex", "-NoHotReloadFromIDE", timeout=3600)


def sign_modules(thumbprint):
    """Sign only the two local Development DLLs, using an existing Windows user certificate."""
    if not re.fullmatch(r"[a-fA-F0-9]{40}", thumbprint or ""):
        sys.exit("Specify the 40 hexadecimal digits of the code signing certificate thumbprint.")
    sdk = Path(os.environ["ProgramFiles(x86)"]) / "Windows Kits/10/bin"
    tools = [p for p in sdk.glob("*/x64/signtool.exe") if re.fullmatch(r"\d+(\.\d+){3}", p.parents[1].name)]
    if not tools:
        sys.exit("Install Windows SDK Signing Tools for Desktop Apps.")
    tool = max(tools, key=lambda p: tuple(map(int, p.parents[1].name.split("."))))
    modules = [PROJECT / f"Binaries/Win64/UnrealEditor-{name}.dll" for name in ("Dorbit", "DorbitEditor")]
    if not all(module.is_file() for module in modules):
        sys.exit("Build both Development modules before signing.")
    # /sha1 selects the certificate in CurrentUser/My. The file digest uses SHA-256.
    run(tool, "sign", "/s", "My", "/sha1", thumbprint, "/fd", "SHA256", *modules)
    for module in modules:
        run(tool, "verify", "/pa", module)


def prepare(engine):
    export()
    build(engine)
    import_assets(engine)


def import_assets(engine):
    # MaterialEditingLibrary.recompile_material in 5.9 requires a real RHI.
    READY.unlink(missing_ok=True)
    script = PROJECT / "Tools/import_trial.py"
    log = editor_job(engine, "Import", "-run=pythonscript", f"-script={script}", "-AllowCommandletRendering")
    if "DORBIT_TRIAL_IMPORT_OK" not in log:
        sys.exit("Import did not finish")
    files = sorted(asset.name for asset in TRIAL.glob("*.uasset"))
    READY.write_text(json.dumps(files), encoding="utf-8")


def require_assets():
    files = json.loads(READY.read_text(encoding="utf-8")) if READY.exists() else []
    # Earlier Map One imports have a valid file list but lack the effects
    # and opaque belt material referenced by the flight scene.
    required = {"M_Vent.uasset", "M_Solid_BasaltWedge.uasset", "M_ShieldCell.uasset",
                "M_Strike.uasset", "M_Tracer.uasset", "M_Spall.uasset",
                "HullFin.uasset", "HullWedge.uasset", "HullKeel.uasset"}
    if not required.issubset(files) or not all(
            (TRIAL / name).is_file() for name in [*files, "Data/collision.json", "Data/map1.json"]):
        sys.exit("Run the prepare task first. The trial asset import is incomplete or out of date.")


def check(engine):
    require_assets()
    build(engine)
    report = SAVED / f"Tests-{time.time_ns()}"
    editor_job(engine, "Tests", "-nullrhi", "-ExecCmds=Automation RunTests Dorbit.; Quit",
               "-TestExit=Automation Test Queue Empty", f"-ReportExportPath={report}")
    results = json.loads((report / "index.json").read_text(encoding="utf-8-sig"))
    expected = {"Dorbit.Flight.Waymark", "Dorbit.Flight.Sentinel", "Dorbit.Flight.MapOne", "Dorbit.Trial.MeshDecode"}
    passed = {test["fullTestPath"] for test in results["tests"] if test["state"] == "Success"}
    if results["failed"] or expected - passed:
        sys.exit(f"Missing or failed tests: {expected - passed}. See {report}")
    started = time.time()
    log = editor_job(engine, "Flight", "-game", "-DorbitSmoke", "-windowed", *FULL_HD,
                     "-UseFixedTimeStep", "-FPS=60")
    check_flight(log, SAVED, started)


def check_flight(log, saved, started):
    if "DORBIT_TRIAL_SMOKE_OK" not in log:
        sys.exit("Flight did not complete")
    for shot in CAPTURES:
        check_capture(saved / f"{shot}.png", started)


def check_capture(path, started):
    if not path.exists() or path.stat().st_mtime < started or path.stat().st_size < 4096:
        sys.exit(f"Missing or stale image: {path}")
    with path.open("rb") as stream:
        header = stream.read(24)
    if header[16:24] != (1920).to_bytes(4, "big") + (1080).to_bytes(4, "big"):
        sys.exit(f"Expected a 1920 x 1080 capture: {path}")
    print(path)


def package(engine):
    require_assets()
    build(engine)
    run(engine / "Build/BatchFiles/RunUAT.bat", "BuildCookRun", f"-project={GAME}",
        "-noP4", "-unattended", "-utf8output", "-platform=Win64", "-clientconfig=Development",
        "-build", "-cook", "-stage", "-pak", "-iostore", "-package", "-archive",
        f"-archivedirectory={ARCHIVE}", "-NoCompileEditor", "-nocompile", "-nodebuginfo",
        "-AdditionalCookerOptions=-NoSplash -Unattended -NoSound -NoCrashDialog -NullRHI", timeout=7200)
    require_package()
    print("Launch", WINDOWS / "Dorbit.exe")


def map_colliders(station, sector):
    # Mirror FlightSector::BuildStation and MapOne::BuildField. Runtime units are cm.
    def point(position, origin=(0, 0, 0)):
        x, y, z = (a + b for a, b in zip(position, origin, strict=True))
        return (45 - z) * 100, x * 100, y * 100

    for boxes, origin in ((station, (-38, -8, 0)), (sector["boxes"], (0, 0, 0))):
        for box in boxes:
            x, y, z = box["size"]
            yield (*point(box["position"], origin), z * 50, x * 50, y * 50, 0)
    for sphere in sector["spheres"]:
        yield (*point(sphere["position"]), 0, 0, 0, sphere["radius"] * 100)
    for group in sector["groups"]:
        if group["kind"] == "physical":
            for pose, radius in zip(group["instances"], group["radii"], strict=True):
                yield (*point(pose[:3]), 0, 0, 0, radius * 100)


def server_map():
    data = TRIAL / "Data"
    station, sector = [json.loads((data / name).read_text(encoding="utf-8"))
                       for name in ("collision.json", "map1.json")]
    rows = list(map_colliders(station, sector))
    output = ARCHIVE / "Linux/map1.colliders"
    output.parent.mkdir(exist_ok=True, parents=True)
    output.write_text(f"MapOne1 {len(rows)}\n" + "".join(" ".join(map(str, row)) + "\n" for row in rows),
                      encoding="ascii", newline="\n")
    print(output, len(rows), "obstacles")


def build_server(zig=None):
    if zig:
        compiler = [Path(zig).resolve(), "c++", "-target", "x86_64-linux-musl", "-static",
                    "-fno-exceptions", "-fno-rtti"]
    elif sys.platform == "linux":
        compiler = ["c++"]
    else:
        sys.exit("Run the server task on Linux or supply --zig PATH to cross-compile from Windows.")
    server_map()
    binary = ARCHIVE / "Linux/DorbitServer"
    run(*compiler, "-std=c++17", "-O2", "-Wall", "-Wextra", "-Werror", "-o", binary,
        PROJECT / "Server/FlightServer.cpp")
    print("Server", binary)


def require_package():
    for path in ("Dorbit.exe", "Dorbit/Binaries/Win64/Dorbit.exe", "Dorbit/Content/Paks/Dorbit-Windows.utoc",
                 "Dorbit/Content/Paks/Dorbit-Windows.ucas", "Dorbit/Content/Paks/Dorbit-Windows.pak"):
        if not (WINDOWS / path).is_file() or not (WINDOWS / path).stat().st_size:
            sys.exit(f"Missing {path}. Run the package task first.")


def check_package():
    require_package()
    SAVED.mkdir(exist_ok=True)
    log = SAVED / f"PackagedFlight-{time.time_ns()}.log"
    # Test the bootstrap executable from a clean directory, with no loose project content.
    with tempfile.TemporaryDirectory(prefix="DorbitFlight-") as directory:
        root = Path(directory) / "Windows"
        shutil.copytree(WINDOWS, root, ignore=shutil.ignore_patterns("*.pdb", "Saved"))
        started = time.time()
        print("Packaged flight log", log, flush=True)
        subprocess.run([sys.executable, REPO / "tools/background.py", root / "Dorbit.exe",
                        "-unattended", "-NoSound", "-NoSplash", "-NoCrashDialog", "-RenderOffscreen",
                        "-DorbitSmoke", "-windowed", *FULL_HD, "-UseFixedTimeStep", "-FPS=60",
                        f"-abslog={log}"], cwd=root, check=True, timeout=600)
        check_flight(checked_log(log), root / "Dorbit/Saved", started)


def check_pair(endpoint):
    require_package()
    session = SAVED / f"Pair-{time.time_ns()}"
    session.mkdir(parents=True)
    print("Pair test logs", session, flush=True)

    def fly(index):
        log = session / f"Pilot-{index}.log"
        capture = log.with_suffix(".png")
        started = time.time()
        subprocess.run([sys.executable, REPO / "tools/background.py", WINDOWS / "Dorbit.exe",
                        "-unattended", "-NoSound", "-NoSplash", "-NoCrashDialog", "-RenderOffscreen",
                        "-windowed", *FULL_HD, "-Multiprocess", f"-UserDir={session / str(index)}",
                        f"-FlightServer={endpoint}", "-DorbitPairTest", f"-PairCapture={capture}",
                        f"-PartnerImage={session / f'Pilot-{3-index}.png'}", f"-abslog={log}"],
                       cwd=WINDOWS, check=True, timeout=480, stdout=subprocess.DEVNULL)
        result = re.search(r"DORBIT_PAIR_OK pilot=(\d+) pilots=2\b", checked_log(log))
        if not result:
            raise RuntimeError(f"No two-pilot movement confirmation in {log}")
        check_capture(capture, started)
        return result[1]

    with ThreadPoolExecutor(max_workers=2) as pool:
        pilots = list(pool.map(fly, (1, 2)))
    if len(set(pilots)) != 2:
        sys.exit("The clients reported the same pilot ID")
    print("Both clients observed both Waymarks moving", *pilots)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("task", choices=["export", "build", "sign", "prepare", "check", "play",
                                          "package", "check-package", "server", "server-map", "check-pair"])
    parser.add_argument("--zig", help="Path to Zig for a static Linux x86-64 server build")
    parser.add_argument("--endpoint", default="127.0.0.1:7777", help="IPv4:port for check-pair")
    parser.add_argument("--certificate", help="Signing certificate thumbprint for the sign task")
    parser.add_argument("--small", action="store_true", help="Play at 1152 x 648")
    args = parser.parse_args()
    task = args.task
    if task == "server":
        build_server(args.zig)
        return
    if task == "check-pair":
        check_pair(args.endpoint)
        return
    if task == "server-map":
        server_map()
        return
    if task == "check-package":
        check_package()
        return
    if task == "sign":
        sign_modules(args.certificate)
        return
    if task == "export":
        export()
        return
    engine = engine_dir()
    if task == "play":
        require_assets()
        display = ("-windowed", "-ResX=1152", "-ResY=648") if args.small else ("-fullscreen", *FULL_HD)
        run(engine / "Binaries/Win64/UnrealEditor.exe", GAME, "-game", *display, "-NoSplash", timeout=None)
    else:
        {"build": build, "prepare": prepare, "check": check, "package": package}[task](engine)


if __name__ == "__main__":
    main()
