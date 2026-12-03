"""Move dirt jump park landings until every jump lands clean when you pedal
from the line's teleport spot and pop each lip (the game brain's rule).

    python3 tools/tune_dj_landings.py [max_rounds]

Each round: ride every line with tests/dj_measure.gd, then for each line move
the first landing that's off (via its `land_shift` in art/maps/dj_park.json),
regenerate the park with Blender's Python, and reimport it into Godot.
"""
import json
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
GODOT = "/opt/tools/Godot_v4.4.1-stable_linux.x86_64"
BPY = "/opt/tools/bpyenv/bin/python"
DESIGN = ROOT / "art/maps/dj_park.json"
SKIP = {"H1"}            # the hip: you have to steer it in the air, which this straight-line rider doesn't
AIM = 3.0                # metres past the knuckle: on the landing's straight
OK = (1.5, 6.0)      # on the landing's slope (landing on the knuckle kills the speed for the next jump)


def measure(line):
    env = {"LINE": line, "PATH": "/usr/bin:/bin", "HOME": "/root", "STEER": "1"}
    out = subprocess.run([GODOT, "--headless", "--path", "game", "--fixed-fps", "120", "-s", "tests/dj_measure.gd"],
                         cwd=ROOT, env=env, capture_output=True, text=True, timeout=600)
    for l in out.stdout.splitlines():
        if l.startswith("MEASURE "):
            return json.loads(l[8:])
    raise RuntimeError("no measurement for " + line + "\n" + out.stdout[-2000:] + out.stderr[-2000:])


def rebuild():
    subprocess.run([BPY, "art/maps/dj_park.py", str(DESIGN)], cwd=ROOT, check=True, capture_output=True, timeout=900)
    subprocess.run([GODOT, "--headless", "--path", "game", "--import"], cwd=ROOT, capture_output=True, timeout=900)


def feature(d, jid):
    for ln in d["lines"]:
        for f in ln.get("features", []):
            if f.get("id") == jid:
                return f
    return None


LINES = ("pro", "mid", "flow")


def main():
    rounds = int(sys.argv[1]) if len(sys.argv) > 1 else 20
    last = {}
    for r in range(rounds):
        d = json.loads(DESIGN.read_text())
        changed = False
        report = []
        for line in LINES:
            res = measure(line)
            report.append(line + ": " + ", ".join(
                f"{j['id']} {j['past']:+.1f}m@{j['kmh']:.0f}" if "past" in j else f"{j['id']} {'BAIL ' + j['bail'] if 'bail' in j else 'MISSING'}"
                for j in res))
            for j in res:
                if j["id"] in SKIP:
                    break
                if "past" in j and OK[0] <= j["past"] <= OK[1]:
                    continue
                f = feature(d, j["id"])
                if f is None or "past" not in j:
                    break          # a bail or a miss: fix the jump before it first
                step = (AIM - j["past"]) * 0.8      # land_shift is where the bike lands on the landing: more = landing pulled closer
                # the same jump overshooting back and forth: halve the step
                if last.get(j["id"]) is not None and (last[j["id"]] > 0) != (step > 0):
                    step *= 0.5
                last[j["id"]] = step
                f["land_shift"] = round(f.get("land_shift", 0.0) + step, 2)
                report.append(f"   move {j['id']} landing by {step:+.2f} m -> land_shift {f['land_shift']}")
                changed = True
                break
        print(f"round {r}:", *report, sep="\n  ", flush=True)
        if not changed:
            print("ALL CLEAN", flush=True)
            return 0
        DESIGN.write_text(json.dumps(d, indent=2) + "\n")
        rebuild()
    print("NOT CONVERGED", flush=True)
    return 1


if __name__ == "__main__":
    sys.exit(main())
