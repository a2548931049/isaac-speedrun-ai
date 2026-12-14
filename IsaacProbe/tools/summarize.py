"""Summarize IsaacProbe IP1 records in one or more Isaac logs (Python 3.9+)."""

import argparse
import csv
import re
import sys
from collections import Counter, defaultdict
from dataclasses import dataclass, field
from pathlib import Path
from statistics import median


HEADER = (
    "entity", "sprite_filename", "animation", "start_state", "complete",
    "laser_count", "laser_min_tick", "laser_median_tick", "laser_max_tick",
    "projectile_count", "projectile_min_tick", "projectile_median_tick",
    "projectile_max_tick", "truncated", "truncated_laser", "truncated_projectile",
)


def stats(ticks):
    if not ticks:
        return 0, "", "", ""
    return len(ticks), min(ticks), median(ticks), max(ticks)


@dataclass
class Group:
    complete: int = 0
    lasers: list = field(default_factory=list)
    projectiles: list = field(default_factory=list)
    truncated: int = 0
    truncated_laser: int = 0
    truncated_projectile: int = 0
    shooting: int = 0

    def add(self, laser, projectile, truncated):
        self.shooting += laser >= 0 or projectile >= 0
        if truncated:
            self.truncated += 1
            self.truncated_laser += laser >= 0
            self.truncated_projectile += projectile >= 0
            return
        self.complete += 1
        if laser >= 0:
            self.lasers.append(laser)
        if projectile >= 0:
            self.projectiles.append(projectile)

    def row(self):
        return (self.complete, *stats(self.lasers), *stats(self.projectiles),
                self.truncated, self.truncated_laser, self.truncated_projectile)


def read_logs(paths):
    groups = defaultdict(Group)
    unlinked = Counter()
    invalid = 0
    for path in paths:
        with path.open(encoding="utf-8-sig", errors="replace") as log:
            for line in log:
                _, marker, tail = line.partition("IP1|")
                if not marker:
                    continue
                parts = tail.rstrip().split("|")
                try:
                    if parts[0] == "UNLINKED":
                        _, kind, count = parts
                        count = int(count)
                        if kind not in ("laser", "projectile") or count < 0:
                            raise ValueError
                        unlinked[kind] += count
                    elif parts[0] == "EP":
                        (_, entity, sprite, animation, state, frame, duration,
                         laser, projectile, start, end) = parts
                        int(frame)
                        duration, laser, projectile = map(int, (duration, laser, projectile))
                        if not re.fullmatch(r"-?\d+\.-?\d+\.-?\d+", entity):
                            raise ValueError
                        if duration < 1 or not all(-1 <= t < duration for t in (laser, projectile)):
                            raise ValueError
                        if start not in ("first", "change", "loop") or end not in ("change", "loop", "lost", "room"):
                            raise ValueError
                        # A first sighting may land halfway through the animation.
                        truncated = start == "first" or end in ("lost", "room")
                        groups[entity, sprite, animation, state].add(laser, projectile, truncated)
                except ValueError:
                    invalid += 1
    return groups, unlinked, invalid


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("logs", type=Path, nargs="+", help="One or more log.txt files")
    parser.add_argument("-o", "--output", type=Path, required=True, help="Output CSV (UTF-8 BOM)")
    parser.add_argument("--all", action="store_true", help="Include groups without linked shots")
    args = parser.parse_args()
    try:
        if args.output.exists() and any(args.output.samefile(path) for path in args.logs):
            parser.error("Output must be different from all input logs.")
        groups, unlinked, invalid = read_logs(args.logs)
        print(f"Unlinked: laser={unlinked['laser']}, projectile={unlinked['projectile']}", file=sys.stderr)
        if invalid:
            print(f"Skipped malformed records: {invalid}", file=sys.stderr)
        if not groups:
            parser.error("No valid IP1|EP records found. No CSV was written.")
        keys = sorted((key for key, g in groups.items() if args.all or g.shooting),
                      key=lambda key: (-groups[key].shooting, key))
        if not keys:
            print("No linked shots found. Use --all to include non-shooting groups.", file=sys.stderr)
        with args.output.open("w", encoding="utf-8-sig", newline="") as output:
            writer = csv.writer(output)
            writer.writerow(HEADER)
            writer.writerows((*key, *groups[key].row()) for key in keys)
        print(f"Wrote {len(keys)} of {len(groups)} groups.", file=sys.stderr)
    except OSError as error:
        parser.error(str(error))


if __name__ == "__main__":
    main()
