"""Build a CSV of animation event candidates from local, unpacked Isaac resources.

Usage: python tools/anm2_index.py resources-dlc3 --fallback resources -o events.csv

Use the first entities2.xml found. Resolve each animation independently in
the same root order. Missing variant/subtype fields stay blank. An "ok" row
is a valid animation marker, not evidence that an attack actually hits then.
"""

import argparse
import csv
import sys
import xml.etree.ElementTree as ET
from collections import Counter
from functools import lru_cache
from pathlib import Path, PureWindowsPath


HEADER = ("entity_id", "variant", "subtype", "anm2", "animation",
          "event_id", "event", "at_frame", "status")


def build_index(roots):
    roots = [Path(path).resolve() for path in roots]
    for root in roots:
        if not root.is_dir():
            raise ValueError(f"Not a resource directory: {root}")

    @lru_cache(maxsize=None)
    def children(folder):
        return {item.name.casefold(): item for item in folder.iterdir()}

    def locate(relative):
        # Game paths use Windows separators and sometimes differ in case.
        path = PureWindowsPath(relative)
        if path.anchor or ".." in path.parts:
            return None
        for root in roots:
            current = root
            for part in path.parts:
                if not current.is_dir():
                    break
                exact = current / part
                current = exact if exact.exists() else children(current).get(part.casefold())
                if current is None or not current.resolve().is_relative_to(root):
                    break
            else:
                if current.is_file():
                    return current
        return None

    manifest = locate("entities2.xml")
    if manifest is None:
        raise ValueError("No entities2.xml at the top level of the supplied directories")
    entities = ET.parse(manifest).getroot()
    prefix = entities.get("anm2root", "").strip().replace("\\", "/").rstrip("/")

    @lru_cache(maxsize=None)
    def markers(relative):
        file = locate(relative)
        if file is None:
            return [("", "", "", "", "file_not_found")]
        try:
            actor = ET.parse(file).getroot()
        except (ET.ParseError, OSError, LookupError, ValueError):
            return [("", "", "", "", "unreadable_anm2")]
        events = {x.get("Id"): x.get("Name", "") for x in actor.findall("Content/Events/Event")}
        rows = []
        for animation in actor.findall("Animations/Animation"):
            name = animation.get("Name", "")
            triggers = animation.findall("Triggers/Trigger")
            if not triggers:
                rows.append((name, "", "", "", "no_triggers"))
            for trigger in triggers:
                event_id = trigger.get("EventId", "")
                event = events.get(event_id, "")
                frame = trigger.get("AtFrame", "")
                errors = []
                if not name:
                    errors.append("missing_animation_name")
                if not event:
                    errors.append("unknown_event")
                if not frame.isdecimal():
                    errors.append("invalid_frame")
                rows.append((name, event_id, event, frame, "+".join(errors) or "ok"))
        return rows or [("", "", "", "", "no_animations")]

    rows = []
    for entity in entities.findall("entity"):
        asset = entity.get("anm2path", "").strip().replace("\\", "/")
        if asset and prefix and not asset.casefold().startswith(prefix.casefold() + "/"):
            asset = prefix + "/" + asset
        head = (entity.get("id", ""), entity.get("variant", ""), entity.get("subtype", ""), asset)
        if not head[0]:
            rows.append(head + ("", "", "", "", "missing_entity_id"))
        elif not asset:
            rows.append(head + ("", "", "", "", "missing_path"))
        elif PureWindowsPath(asset).anchor or ".." in PureWindowsPath(asset).parts:
            rows.append(head + ("", "", "", "", "invalid_path"))
        else:
            rows.extend(head + marker for marker in markers(asset))
    if not rows:
        raise ValueError(f"No entity records in {manifest}")
    return manifest, rows


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("root", type=Path, help="Primary unpacked resource directory")
    parser.add_argument("--fallback", type=Path, action="append", default=[], help="Extra resource directory (repeatable)")
    parser.add_argument("-o", "--output", type=Path, default=Path("anm2_index.csv"))
    args = parser.parse_args()
    if args.output.suffix.lower() != ".csv":
        parser.error("Output filename must end in .csv")
    try:
        manifest, rows = build_index([args.root] + args.fallback)
        with args.output.open("w", encoding="utf-8-sig", newline="") as stream:
            writer = csv.writer(stream)
            writer.writerow(HEADER)
            writer.writerows(rows)
    except (ET.ParseError, OSError, LookupError, ValueError) as exc:
        parser.error(str(exc))
    counts = Counter(row[-1] for row in rows)
    print(f"{manifest} -> {args.output} ({len(rows)} rows)", file=sys.stderr)
    print(" ".join(f"{status}={count}" for status, count in sorted(counts.items())), file=sys.stderr)


if __name__ == "__main__":
    main()
