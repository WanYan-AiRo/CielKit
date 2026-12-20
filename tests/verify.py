"""Exercise CielKit on disposable Signal Garden files. Only the built-in two-scene plan is applied."""
import argparse
import json
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--godot", default="godot")
parser.add_argument("--out", type=Path, required=True)
parser.add_argument("--capture", action="store_true", help="Needs a display and Pillow")
args = parser.parse_args()
out = args.out.resolve()
out.mkdir(parents=True, exist_ok=False)

def check(condition, detail):
    if not condition:
        raise RuntimeError(detail)

def run(*cmd, save=None):
    proc = subprocess.run([sys.executable, "-X", "utf8", str(ROOT / "cielkit.py"), *map(str, cmd)],
                          stdout=subprocess.PIPE, stderr=subprocess.STDOUT, encoding="utf-8",
                          errors="replace", timeout=360)
    if save:
        (out / save).write_text(proc.stdout, encoding="utf-8")
    check(proc.returncode == 0 and "ERROR:" not in proc.stdout, proc.stdout)
    return proc.stdout

def read(path):
    return json.loads(path.read_text(encoding="utf-8"))

def validate_sample(data, label):
    names = {"spawn", "first", "second", "third", "fourth", "stopped", "released"}
    check(data["checks"] == dict.fromkeys(names, True), label + ": checkpoints")
    # Independent piecewise trajectory. A relay lights within six pixels of its centre.
    expected = []
    for n in range(1, 161):
        x = 160 + 6 * (min(n, 40) + max(0, min(n, 110) - 70))
        y = 200 + 6 * (max(0, min(n, 70) - 40) - max(0, min(n, 140) - 110))
        mask = sum(1 << i for i, t in enumerate((39, 69, 109, 139)) if n >= t)
        expected.append([n, x, y, mask])
    check(data["trace"] == expected, label + ": trajectory or relay mismatch")

def replay(label, mode="test", *flags):
    dest = out / label
    run(mode, *options, "--out", dest, *flags)
    folder, = dest.iterdir()
    if mode == "doctor":
        check(not read(folder / "doctor.json")["findings"], "doctor")
    else:
        data = read(folder / "result.json")
        validate_sample(data, label)
    print("PASS", label, flush=True)
    return folder

def scenes():
    return {str(f.relative_to(game)): f.read_bytes() for f in game.rglob("*.tscn")}

with tempfile.TemporaryDirectory() as tmp:
    game = Path(tmp) / "game"
    options = ["--project", game, "--godot", args.godot]
    run("prepare", "--project", game, "--fixtures")
    replay("doctor", "doctor")
    traced = replay("traced", "test", "--trace")
    check(read(traced / "deferred.json")[0]["origin"]["function"] == "_initialize", "origin")
    if args.capture:
        first = replay("capture", "capture", "--trace")
        second = replay("repeat", "capture", "--baseline", first)
        changes = read(second / "difference.json")
        check(len(changes) == 5 and not any(changes.values()), "snapshot count")
        print("RGB changed pixels by tick", changes, flush=True)
    for name in ("before", "after"):
        run("animation-export", *options, "res://cielkit/fixtures/" + name + ".tscn",
            out / (name + ".json"), "Motion", save=name + ".log")
    pair = ["animation-diff", out / "before.json", out / "after.json"]
    run(*pair, save="diff.txt")
    run(*pair, "--json", save="diff.json")
    check(read(out / "diff.json") == read(ROOT / "tools/animation_tree/examples/diff.json"), "unexpected diff")
    print("PASS AnimationTree fixture / 13 changes", flush=True)
    original = scenes()
    batch = ["batch", *options, "--plan", ROOT / "tools/batch_scenes/plans/sample.json"]
    preview = run(*batch, save="preview.txt")
    check(scenes() == original and "PREVIEW " in preview, "preview wrote to game")
    applied = run(*batch, "--apply", preview.split()[-1], save="apply.txt")
    after = scenes()
    check("APPLIED 2" in applied and set(original) == set(after) and
          {s for s in after if after[s] != original[s]} == {"West.tscn", "East.tscn"}, "batch")
    check("変更なし" in run(*batch, save="again.txt"), "not idempotent")
    print("PASS preview / two files / reload / idempotence", flush=True)
    normal = replay("after_edit")
    check(read(normal / "result.json")["trace"] == read(traced / "result.json")["trace"], "gameplay trace changed")
    print("PASS 160 gameplay samples match after z_index edit", flush=True)
