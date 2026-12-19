"""Compare the QXSL replay with the closed-loop corner and entrance tests."""
import json
import sys
from pathlib import Path
from tempfile import TemporaryDirectory

from corner import evaluate
from windows import ROOT, write
from benchmark import snapshot
from combat_replay import API, Player

CASES = [(3955, "endurance"), (4503, "endurance"), (3838, "endurance"),
         (4508, "endurance"), (1, "endurance"), (1, "approach"), (3955, "pulse"), (67, "endurance")]


def draw(players, out):
    """Generate a standalone comparison without exposing trace data to the policy."""
    fields = ("x", "y", "hx", "hy", "gx", "gy", "body", "trail", "warning", "shots", "dropped", "firing")
    data, rows = [], []
    trials = {v: p.lua.execute((ROOT / "tests/bench/twins.lua").read_bytes()) for v, p in players.items()}
    for seed, mode in CASES:
        case = dict(seed=seed, mode=mode, series=[])
        for version, player in players.items():
            trace = player.lua.table()
            result = trials[version](seed, trace, mode)
            assert len(trace) == result.ticks == 60
            path = [[round(trace[i][k], 3) if k not in ("firing", "dropped") else bool(trace[i][k])
                     for k in fields] for i in range(1, 61)]
            case["start"] = [round(trace.start[k], 3) for k in ("x", "y", "hx", "hy")]
            case["series"].append(dict(version=version, path=path, contact=result.contact))
            rows.append(dict(seed=seed, mode=mode, version=version, contact=result.contact,
                             warning=result.warningAt, gap=round(result.gap, 3), shots=result.shots,
                             liveShots=result.liveShots))
        data.append(case)
    write(out / "examples.csv", rows)
    page = Path(__file__).with_suffix(".html").read_text(encoding="utf8")
    (out / "index.html").write_bytes(page.replace("__CASES__", json.dumps(data, separators=(",", ":"))).encode())


if __name__ == "__main__":
    dest = Path(sys.argv[1]) if len(sys.argv)>1 else ROOT / ".offline/results/escape"
    dest.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory() as tmp:
        players = {}
        for version in ("1.1.45", "1.1.47"):
            mod = Path(tmp) / version
            print(version, snapshot(ROOT / f"dist/IsaacSpeedrunAI-{version}.zip", mod))
            players[version] = Player(API, mod)
        evaluate(players, dest)
        draw(players, dest)
