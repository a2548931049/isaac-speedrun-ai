"""Sensitivity of two 1.1.52 hit windows to displacement and pursuit.

Keep these measurements separate from the standard IR2 hit counts. No
simulated blast radius, hidden actor state or future motion reaches the AI.
"""
import argparse
import csv
from math import hypot
from pathlib import Path
import sys
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(ROOT / "tools"), str(ROOT / "tests")]
from benchmark import snapshot
from combat_replay import API, Player
from replay_eval import cases

RECORDED = ROOT / "dist/IsaacSpeedrunAI-1.1.52.zip"


def exposure(distances):
    """Count post-input samples, not inferred damage or distinct hits."""
    total = longest = streak = 0
    for d in distances:
        if d < 93:
            total += 1
            streak += 1
            longest = max(streak, longest)
        else:
            streak = 0
    return total, longest


def check(player, event, steps, kick, radius):
    rows = list(event["rows"].values())[-steps:]
    hit = event["hit"]
    state = player.lua.table(simulate=True)
    positions = []
    origin = None
    for row in rows:
        move = player.decide(row, state)
        positions.append((move["x"], move["y"]))
        # Test an impulse *after* the last normal movement before release.
        # The next input sees the new velocity. Only this sensitivity run
        # changes the player; all enemy positions come from the archive.
        if kick:
            for a in row["actors"].values():
                if (a["type"] == 208 and a["variant"] == 0 and a["frame"] == 21
                        and a["anim"] in ("AttackHori", "AttackVert")):
                    dx = move["nextX"] - a["x"]
                    dy = move["nextY"] - a["y"]
                    origin = hypot(dx, dy)
                    if 0 < origin <= radius:
                        state.p.Velocity.X += kick * dx / origin
                        state.p.Velocity.Y += kick * dy / origin
    if kick and origin is None:
        raise ValueError("Expected a Fatty windup in the selected window")
    # All decisions have finished. Compare the distances at observed ticks.
    centers = []
    other = float("inf")
    for row, (x, y) in zip(rows, positions):
        s = row["s"]
        actor = next(a for a in row["actors"].values() if a["id"] == hit["id"])
        centers.append(hypot(x - actor["x"], y - actor["y"]))
        for h in s["hazards"].values():
            if (h.get("id") != hit["id"] and h.get("safeFor", 0) <= 0
                    and h["hazard"] in ("shot", "body", "fire", "pool")):
                other = min(other, hypot(x - h["x"], y - h["y"]) - h["r"] - s["p"]["r"])
    endpoint = hypot(move["nextX"] - hit["ex"], move["nextY"] - hit["ey"])
    centers.append(endpoint)
    target = min(centers)
    gap = None if int(hit["flags"]) else target - hit["r"] - rows[-1]["s"]["p"]["r"]
    # Keep the initial observation in min_center but not in time under
    # pressure. Each input contributes exactly one subsequent sample.
    below, longest = exposure(centers[1:]) if gap is None else (None, None)
    return dict(frames=steps, impulse=kick, radius=radius, distance_at_push=origin,
                min_center=target, final_center=endpoint, body_gap=gap,
                other_gap=other if other != float("inf") else None,
                below_93=below, longest_93=longest)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("candidate", type=Path)
    parser.add_argument("--base", type=Path, default=RECORDED)
    parser.add_argument("--runs", type=Path, default=ROOT / ".offline/eval152/runs")
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    results = []
    with TemporaryDirectory() as tmp:
        recorded = snapshot(RECORDED, Path(tmp) / "recorded")
        players = {}
        for i, source in enumerate((args.base, args.candidate)):
            mod = Path(tmp) / str(i)
            policy = snapshot(source, mod)
            players[policy] = Player(API, mod)
        for run, source, flags in [("s52_03", (29, 0), 0), ("s52_09", (16, 2), 4)]:
            (seed, event), = cases(args.runs / run / "game.log.gz")
            hit = event["hit"]
            if ((hit["type"], hit["variant"]) != source or int(hit["flags"]) != flags
                    or event["policy"] != recorded or len(event["rows"]) != 60):
                raise ValueError(f"Unexpected recording for {run}")
            models = [(0, 0)]
            if run == "s52_03":
                models.extend((kick, r) for kick in (12, 15, 17) for r in (122, 130, 138))
            for policy, player in players.items():
                for kick, radius in models:
                    for n in (12, 18, 24, 30, 36, 48, 60):
                        row = check(player, event, n, kick, radius)
                        results.append(dict(run=run, seed=seed, policy=policy[:10], **{
                            k: round(v, 4) if isinstance(v, float) else v for k, v in row.items()
                        }))
    args.out.parent.mkdir(parents=True, exist_ok=True)
    with args.out.open("w", encoding="utf-8", newline="") as stream:
        writer = csv.DictWriter(stream, fieldnames=list(results[0]), lineterminator="\n")
        writer.writeheader()
        writer.writerows(results)
    print(f"{len(results)} diagnostic rows from two events")


if __name__ == "__main__":
    main()
