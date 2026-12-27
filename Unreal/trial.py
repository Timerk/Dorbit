"""Build, import, test or play the separate Windows flight trial."""
import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import time

PROJECT = Path(__file__).resolve().parent
REPO = PROJECT.parent
GAME = PROJECT / "Dorbit.uproject"
SAVED = PROJECT / "Saved"
TRIAL = PROJECT / "Content/Trial"
READY = TRIAL / ".ready"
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
    content = log.read_text(encoding="utf-8-sig", errors="replace")
    if any(item in content for item in ("Fatal error:", "LogPython: Error:", "LogFlightTrial: Error:",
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
    if "DORBIT_TRIAL_SMOKE_OK" not in log:
        sys.exit("Flight did not complete")
    for shot in CAPTURES:
        path = SAVED / f"{shot}.png"
        if not path.exists() or path.stat().st_mtime < started or path.stat().st_size < 4096:
            sys.exit(f"Missing or stale image: {path}")
        with path.open("rb") as stream:
            header = stream.read(24)
        if header[16:24] != (1920).to_bytes(4, "big") + (1080).to_bytes(4, "big"):
            sys.exit(f"Expected a 1920 x 1080 capture: {path}")
        print(path)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("task", choices=["export", "build", "sign", "prepare", "check", "play"])
    parser.add_argument("--certificate", help="Signing certificate thumbprint for the sign task")
    parser.add_argument("--small", action="store_true", help="Play at 1152 x 648")
    args = parser.parse_args()
    task = args.task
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
        {"build": build, "prepare": prepare, "check": check}[task](engine)


if __name__ == "__main__":
    main()
