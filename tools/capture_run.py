"""Archive the next AI-controlled run locally, even if the game rewrites log.txt."""
import argparse
from datetime import datetime
from pathlib import Path
import re
import time

TAG = "[Speedrun AI] "
SEED = re.compile(r"Seed ([A-Z0-9]{4} [A-Z0-9]{4}) continued=(true|false)")
END = re.compile(r"Exit|(?:Win|Game over) at tick \d+")
ACQUIRED = re.compile(r"^\[INFO\] - Adding collectible (\d+) \(.*\) to player 0\b")
PROBE = re.compile(r"^(?:\[INFO\] - Lua Debug: )?(IP1\|(?:NPC|SPAWN|TEAR|HP|ITEM|DECISION|SHOT|DAMAGE_REQUEST|EP|UNLINKED)\|[^\r\n]+)$")
OUTPUT = Path(__file__).resolve().parents[1] / ".offline/runs"


class Tail:
    """Do not keep the game log open. Check a short suffix for truncate/rewrite."""

    def __init__(self, path):
        self.path = path
        self.offset = 0
        self.suffix = b""
        if path.exists():
            with path.open("rb") as f:
                self.offset = f.seek(0, 2)
                f.seek(max(0, self.offset - 64))
                self.suffix = f.read()

    def read(self):
        with self.path.open("rb") as f:
            f.seek(self.offset - len(self.suffix))
            if f.read(len(self.suffix)) != self.suffix:
                f.seek(0)
                self.suffix = b""
            start = f.tell()
            data = f.read()
        # Retry a partially written line on the next poll.
        data = data[:data.rfind(b"\n") + 1]
        self.offset = start + len(data)
        self.suffix = (self.suffix + data)[-64:]
        return data.decode("utf-8", errors="replace").splitlines()


class Capture:
    def __init__(self, folder):
        self.folder = folder
        self.path = None
        self.version = None
        self.seed = None
        self.active = False

    def append(self, lines):
        batch = []
        done = False
        for line in lines:
            if TAG not in line:
                if self.active and (added := ACQUIRED.match(line)):
                    batch.append("Acquired " + added[1])
                elif self.active and (event := PROBE.fullmatch(line)):
                    batch.append(event[1])
                continue
            message = line.split(TAG, 1)[1].strip()
            if re.fullmatch(r"\d+\.\d+\.\d+ loaded", message):
                if self.path:
                    done = True
                    break
                self.version = message
            if match := SEED.fullmatch(message):
                if self.path:
                    done = True
                    break
                self.seed = match
            if not self.seed:
                continue
            if not self.path:
                if END.fullmatch(message):
                    self.seed = None
                    continue
                if message != "ON" and not message.startswith("Visit "):
                    continue
                self.folder.mkdir(parents=True, exist_ok=True)
                stamp = datetime.now().strftime("%Y%m%d-%H%M%S-%f")
                self.path = self.folder / (stamp + "-" + self.seed[1].replace(" ", "-") + ".log")
                if self.version:
                    batch.append(self.version)
                batch.append(self.seed[0])
            # Lua exception details may include local paths.
            if message.startswith(("Disabled after error:", "Recording stopped:")):
                message = message.split(":", 1)[0]
            if message == "ON" or message.startswith("Visit "):
                self.active = True
            elif message in ("OFF", "Disabled after error"):
                self.active = False
            batch.append(message)
            if END.fullmatch(message):
                done = True
                break
        if batch:
            with self.path.open("a", encoding="utf-8") as f:
                f.writelines(TAG + message + "\n" for message in batch)
        return done


def watch(log, folder, minutes):
    tail = Tail(log)
    capture = Capture(folder)
    deadline = time.monotonic() + minutes * 60
    print("Waiting for the next AI run.", flush=True)
    while time.monotonic() < deadline:
        try:
            lines = tail.read()
        except (FileNotFoundError, PermissionError):
            # The game can remove or lock its log while starting.
            lines = []
        if capture.append(lines):
            break
        time.sleep(1)
    if capture.path:
        print(capture.path.name)
    else:
        print("No AI run started within the capture period.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("log", type=Path)
    parser.add_argument("--output", type=Path, default=OUTPUT)
    parser.add_argument("--minutes", type=int, default=120, help="Maximum total time, including wait")
    args = parser.parse_args()
    watch(args.log, args.output, args.minutes)
