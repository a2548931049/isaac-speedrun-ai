"""Local test launcher. Never starts Steam, the game or an installer."""
import argparse
import hashlib
import os
from pathlib import Path
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
CACHE = ROOT / ".offline"
API = CACHE / "api"
ENUMS = Path("resources/scripts/enums.lua")
HASH = CACHE / "enums.sha256"
VENV = CACHE / "venv" / ("Scripts/python.exe" if os.name == "nt" else "bin/python")
GROUPS = ("all", "quick", "transitions", "navigation", "combat", "resources", "campaign")


def cache_enums(game):
    source = game / ENUMS
    if not source.is_file():
        raise SystemExit(f"Game API file is missing: {source}")
    data = source.read_bytes()
    if b"EntityType" not in data or b"ModCallbacks" not in data:
        raise SystemExit("Expected Repentance enums.lua")
    path = API / ENUMS
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data)
    HASH.write_text(hashlib.sha256(data).hexdigest() + "\n", encoding="ascii")
    print("Cached only the local game API enums. No save files read.")


def main():
    subcommand = len(sys.argv) > 1 and sys.argv[1] in ("compare", "audit", "samples", "report", "items", "attacks")
    parser = argparse.ArgumentParser(description=__doc__, allow_abbrev=False, add_help=not subcommand)
    parser.add_argument("mode", choices=(*GROUPS, "compare", "audit", "samples", "report", "items", "attacks", "setup", "tools"), nargs="?", default="all")
    parser.add_argument("--game", type=Path, help="Game folder for setup, or use installed enums for this run")
    parser.add_argument("--mod", type=Path, help="Override the mod folder for a regression group")
    args, extra = parser.parse_known_args()
    if args.mode == "setup":
        if not args.game or extra:
            parser.error("setup requires --game <folder>")
        cache_enums(args.game)
        return 0
    python = str(VENV if VENV.is_file() else Path(sys.executable))
    env = os.environ.copy()
    env["PYTHONDONTWRITEBYTECODE"] = "1"
    if VENV.is_file():
        env.pop("PYTHONPATH", None)
        env.pop("PYTHONHOME", None)
    if args.mode in ("report", "samples"):
        script = ROOT / ("tools/run_summary.py" if args.mode == "report" else "tests/samples.py")
        cmd = [python, str(script), *extra]
    else:
        game = args.game or API
        if not (game / ENUMS).is_file():
            parser.error("Run setup --game <game folder> once to cache enums.lua")
        if not args.game and (not HASH.exists() or
                hashlib.sha256((game / ENUMS).read_bytes()).hexdigest() != HASH.read_text().strip()):
            parser.error("Local API cache changed. Refresh it with setup --game <game folder>.")
        if args.mode == "tools":
            if args.mod or extra:
                parser.error("tools only accepts --game")
            cmd = [python, str(ROOT / "tests/test_offline.py"), str(game)]
        elif args.mode in ("items", "attacks"):
            if args.mod:
                parser.error("Pass the old and new mod or ZIP as positional arguments.")
            lab = "item_lab.py" if args.mode == "items" else "attack_lab.py"
            cmd = [python, str(ROOT / "tests" / lab), str(game), *extra]
        elif args.mode in ("compare", "audit"):
            if args.mod:
                parser.error("Pass comparison folders or ZIP paths as positional arguments.")
            cmd = [python, str(ROOT / "tests/compare.py"), str(game), *extra]
            if args.mode == "audit":
                cmd.append("--audit")
        else:
            if extra:
                parser.error("Unexpected arguments for regression group: " + " ".join(extra))
            cmd = [python, str(ROOT / "tests/check.py"), str(game)]
            if args.mod:
                cmd.append(str(args.mod))
            cmd.extend(["--group", args.mode])
    result = subprocess.run(cmd, env=env).returncode
    if result == 0 and args.mode == "all":
        result = subprocess.run([python, str(ROOT / "tests/test_offline.py"), str(game)], env=env).returncode
        if result == 0:
            probe = ROOT / "IsaacProbe"
            result = subprocess.run([python, "-m", "unittest", "discover", "-s", "tests"],
                                    cwd=probe, env=env).returncode
            if result == 0:
                smoke = "from lupa.lua53 import LuaRuntime; LuaRuntime().globals().dofile('tests/smoke.lua')"
                result = subprocess.run([python, "-c", smoke], cwd=probe, env=env).returncode
            if result == 0:
                smoke = "from lupa.lua53 import LuaRuntime; LuaRuntime().globals().dofile('tests/training/smoke.lua')"
                result = subprocess.run([python, "-c", smoke], cwd=ROOT, env=env).returncode
            if result == 0:
                result = subprocess.run([python, "-m", "unittest", "discover", "-s", "tests/training"],
                                        cwd=ROOT, env=env).returncode
            if result == 0:
                result = subprocess.run([python, "-m", "unittest", "discover", "-s", "tests/arena"],
                                        cwd=ROOT, env=env).returncode
            if result == 0:
                result = subprocess.run([python, "-m", "unittest", "discover", "-s", "tests/replay"],
                                        cwd=ROOT, env=env).returncode
    return result


if __name__ == "__main__":
    sys.exit(main())
