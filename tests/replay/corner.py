"""QXSL recorded motion versus AI-directed movement, one encounter only."""
import json
from pathlib import Path
from tempfile import TemporaryDirectory
import sys

from windows import ROOT, clip, margins, paths, simulate, write
from benchmark import snapshot
from combat_replay import API, Player


def evaluate(players, out):
    rows, hit = clip("qxsl", 36)
    results, trace = [], []
    for n in range(8, len(rows) + 1):
        cut = rows[-n:]
        for version, player in players.items():
            moves = simulate(player, cut)
            positions = paths(player, cut[0])(player.lua.table_from(moves, recursive=True))
            values = margins(cut, hit, positions)
            results.append(dict(version=version, frames=n, body=round(values[0], 4),
                                trail=round(values[1], 4), warning=round(values[2], 4),
                                contact=int(min(values[:2]) < 0)))
            if n == 24:
                for row, move in zip(cut, moves):
                    target = next(f for f in row["s"]["foes"].values() if f["id"] == hit["id"])
                    trace.append(dict(version=version, tick=row["s"]["time"],
                                      x=round(move["x"], 3), y=round(move["y"], 3),
                                      mx=round(move["mx"], 4), my=round(move["my"], 4),
                                      tx=round(target["x"], 3), ty=round(target["y"], 3)))
    write(out / "qxsl.csv", results)
    write(out / "qxsl-path.csv", trace)


def draw(players, out):
    # The trace contains frame-end coordinates and cumulative margins.
    data = {}
    for version in (min(players), max(players)):
        player = players[version]
        trace = []
        trial = player.lua.execute((ROOT / "tests/bench/twins.lua").read_bytes())
        emit = player.lua.globals().print
        try:
            player.lua.globals().print = lambda *row: trace.append([round(v, 4) for v in row])
            result = trial(1, True, True)
        finally:
            player.lua.globals().print = emit
        assert len(trace) == result.ticks == 36
        assert abs(min(trace[-1][5:7]) - result.gap) < 0.001
        data[version] = trace
    template = Path(__file__).with_name("corner.html").read_text(encoding="utf-8")
    (out / "corner.html").write_bytes(template.replace("__TRAJECTORIES__", json.dumps(data)).encode())


if __name__ == "__main__":
    out = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / ".offline/results/qxsl"
    out.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory() as tmp:
        players = {}
        for version in ("1.1.39", "1.1.40", "1.1.45"):
            mod = Path(tmp) / version
            print(version, snapshot(ROOT / f"dist/IsaacSpeedrunAI-{version}.zip", mod))
            players[version] = Player(API, mod)
        evaluate(players, out)
        draw(players, out)
