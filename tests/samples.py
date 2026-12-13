"""Turn the two supported incident extracts into numeric inputs for the Lua benches."""
import argparse
import json
import re
from pathlib import Path

FIXTURES = Path(__file__).resolve().parent / "fixtures"
CELLS = set(range(51, 57)) | set(range(78, 84))


def read_clock(lines):
    """Infer each state duration from a transition, then check every recorded tile."""
    frames = []
    durations = {}
    for line in lines:
        row = re.search(r"\bCLOCK (\d+) f(\d+) hp(\d+) p[-.\d]+:[-.\d]+ ", line)
        if not row:
            continue
        t = int(row[2])
        cells = {int(i): (int(state), int(left)) for i, state, left in
                 re.findall(r"\b(\d+):([01]),(\d+)\b", line)}
        if set(cells) != CELLS:
            raise ValueError(f"CLOCK f{t}: expected the 12 cells of room 1.953")
        if frames:
            dt = t - frames[-1][0]
            if dt <= 0:
                raise ValueError("Use one room visit with increasing room frames")
            for i, (state, left) in cells.items():
                old, remaining = frames[-1][1][i]
                # Only use closely sampled changes as calibration points.
                # Large gaps are validation data, not a single long phase.
                if state != old and dt <= 30:
                    duration = dt - remaining + left
                    if dt < remaining or duration <= 0 or durations.setdefault(state, duration) != duration:
                        raise ValueError(f"Inconsistent state duration at f{t}, cell {i}")
        frames.append((t, cells))
    if len(durations) != 2:
        raise ValueError("Need CLOCK samples of both rising and retracting transitions within 30 ticks")
    period = sum(durations.values())
    start, initial = frames[0]
    phases = {i: (start + left - state * durations[1]) % period
              for i, (state, left) in initial.items()}
    for t, cells in frames:
        for i, observed in cells.items():
            phase = (t - phases[i]) % period
            state = int(phase < durations[1])
            if observed != (state, (durations[1] if state else period) - phase):
                raise ValueError(f"CLOCK mismatch at f{t}, cell {i}")
    return dict(safe=durations[1], raised=durations[0], period=period, phases=phases, samples=len(frames))


def read_exit(lines):
    """Require a return, a sampled spawn, a failed descent and a matching grid point."""
    previous = start = grid = None
    for line in lines:
        if "[Speedrun AI] " not in line:
            continue
        text = line.split("[Speedrun AI] ", 1)[1].strip()
        if text.startswith("Seed "):
            previous = start = grid = None
        if m := re.match(r"(\d+) / (\d+)\s+(devil|angel)\b", text):
            previous, start, grid = m.groups(), None, None
            returned = False
        if not previous:
            continue
        stage, room, deal = previous
        if re.match(rf"{stage} / -\d+\s+return\b", text):
            returned = True
        if not returned:
            continue
        if m := re.match(rf"{stage} / {room}\s+descend\s+exit:(\d+)", text):
            grid = int(m[1])
        m = re.match(rf"t(\d+) floor{stage} room{room} \w+ hp\d+ \((\d+),(\d+)\) (\w+)", text)
        if not m:
            continue
        tick, x, y = map(int, m.groups()[:3])
        if m[4] == "wait":
            start = tick, x, y
        if start and grid is not None and m[4] == "replan" and tick > start[0]:
            gx, gy = 40 + grid % 15 * 40, 120 + grid // 15 * 40
            if not (0 < grid % 15 < 14 and 0 < grid // 15 < 8 and
                    (gx-x)**2 + (gy-y)**2 < 24**2 and (gx-start[1])**2 + (gy-start[2])**2 < 88**2):
                raise ValueError("Exit sample does not match a nearby trapdoor in a 15x9 grid")
            return dict(stage=int(stage), room=int(room), deal=deal, grid=grid,
                        x=start[1], y=start[2], first=start[0], last=tick)
    raise ValueError("No sampled near-door deal return followed by descend and replan")


def add_inputs(parser):
    parser.add_argument("--spikes-log", type=Path, help="CLOCK extract for the two lanes of 1.953")
    parser.add_argument("--exit-log", type=Path, help="Decision log with a sampled near-door return")


def load_samples(spikes_log=None, exit_log=None):
    def parse(path, read):
        with path.open(encoding="utf-8-sig", errors="replace") as lines:
            return read(lines)
    return dict(clock=parse(spikes_log or FIXTURES / "60SN-M19Z-spikes.txt", read_clock),
                exit=parse(exit_log or FIXTURES / "60SN-M19Z-exit.txt", read_exit))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    add_inputs(parser)
    args = parser.parse_args()
    try:
        print(json.dumps(load_samples(args.spikes_log, args.exit_log), indent=2))
    except (ValueError, OSError) as error:
        parser.error(str(error))
