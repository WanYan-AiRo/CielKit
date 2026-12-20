"""CielKit InputHelper regression suite. Only a temporary project receives test saves."""
import argparse
import json
import os
from pathlib import Path
import platform
import shutil
import subprocess
import sys
import tempfile
import uuid

ROOT = Path(__file__).resolve().parents[1]
cases = [row.split(" ", 2) for row in (ROOT / "tests/cases.txt").read_text(encoding="utf-8").splitlines()]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--godot", default="godot")
parser.add_argument("--out", type=Path, required=True)
parser.add_argument("--capture", action="store_true", help="Record AVI and PNGs on a graphical display")
args = parser.parse_args()
exe = shutil.which(args.godot)
if not exe:
    raise SystemExit("Godot not found")
exe = str(Path(exe).resolve())
version = subprocess.check_output([exe, "--version"], encoding="utf-8", timeout=15).strip()
if not version.startswith("4.7.2.stable.official."):
    raise SystemExit("Expected official Godot 4.7.2 stable, found " + version)
out = args.out.resolve()
if out == ROOT or ROOT in out.parents:
    raise SystemExit("Choose an unused output directory outside the project")
out.mkdir(parents=True,exist_ok=False)
results = []
def record(phase, checks):
    expected = [(name, title) for kind, name, title in cases if kind == phase]
    if set(checks) != {k for k, title in expected}:
        raise RuntimeError("Missing or unexpected checks: " + str(checks))
    for name, title in expected:
        results.append(dict(group=phase, id=name, name=title, ok=checks[name] is True))
    print(phase, sum(result is True for result in checks.values()), "/", len(expected), flush=True)

def run(phase, cmd):
    p = subprocess.run(cmd, env=env, timeout=250, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                       encoding="utf-8", errors="replace")
    (out / (phase + ".log")).write_text(p.stdout, encoding="utf-8")
    if p.returncode or "ERROR:" in p.stdout or "leaked" in p.stdout:
        raise RuntimeError("Failed " + phase + ", see " + str(out / (phase + ".log")))
    return p.stdout

def cli(mode):
    base = out / mode
    run(mode, [sys.executable, "-X", "utf8", str(ROOT / "tests/cielkit.py"), mode,
               "--project", str(project), "--profile", str(project / "cielkit/profile.json"),
               "--godot", exe, "--out", str(base)])
    folder, = base.iterdir()
    filename = "doctor.json" if mode == "doctor" else "result.json"
    return json.loads((folder / filename).read_text(encoding="utf-8"))

with tempfile.TemporaryDirectory() as d:
    tmp = Path(d)
    env = dict(os.environ, XDG_DATA_HOME=str(tmp / "data"), XDG_CONFIG_HOME=str(tmp / "config"),
               XDG_CACHE_HOME=str(tmp / "cache"), APPDATA=str(tmp / "roaming"), LOCALAPPDATA=str(tmp / "local"))
    project = tmp / "input lab"
    project.mkdir()
    for name in ("addons","demo","cielkit","tests"):
        shutil.copytree(ROOT / name,project / name, ignore=shutil.ignore_patterns("__pycache__"))
    cfg = (ROOT / "project.godot").read_text(encoding="utf-8")
    cfg = cfg.replace("CielKit Input Lab","input_test_" + uuid.uuid4().hex)
    (project / "project.godot").write_text(cfg,encoding="utf-8")
    for phase in ("unit", "save", "load", "demo"):
        text = run(phase,[exe, "--path", str(project), "--headless", "--script","res://tests/check.gd","--",phase])
        rows = [json.loads(line[6:]) for line in text.splitlines() if line.startswith("CHECK ")]
        checks = {row["id"]:row["ok"] for row in rows}
        if len(checks) != len(rows) or "DONE %d failed=0" % len(rows) not in text:
            raise RuntimeError("Invalid result in " + phase)
        record(phase, checks)
    diagnostics = cli("doctor")
    record("doctor", {"startup":diagnostics["findings"] == [] and diagnostics["engine"] == version})
    head = cli("test")
    record("test",head["checks"])
    routes = ["keyboard","gamepad","script"]
    if not all(len(head[k]) == 96 and head[k] == head["keyboard"] for k in routes):
        raise RuntimeError("Replay traces differ")
    if args.capture:
        screen = cli("capture")
        record("capture",{"screenshots":screen["checks"].get("screenshots") is True and all(screen["checks"].values()),
                          "capture_match": all(screen[k] == head[k] for k in routes)})

count = len(results)
passed = sum(r["ok"] for r in results)
report = dict(engine=version, system=platform.system(), arch=platform.machine(), python=platform.python_version(),
              total=count, passed=passed, failed=count-passed, capture=args.capture, results=results)
(out / "results.json").write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding="utf-8")
lines = ["# InputHelper 検証結果", "", version + " ｜ " + platform.system() + " " + platform.machine(),
         "", f"合格 {passed} 件 ／ 不合格 {count-passed} 件。撮影試験" + ("あり。" if args.capture else "なし。"),
         "", "ゲームパッドは合成イベントで検証しました。接続・切断とフォーカス喪失は通知を模擬しています。",
         "", "|No.|区分|判定|検証項目|","|---:|---|---|---|"]
for index, row in enumerate(results,1):
    lines.append("|%d|%s|%s|%s|" % (index,row["group"],"合格" if row["ok"] else "不合格",row["name"]))
(out / "検証結果.md").write_text("\n".join(lines)+"\n",encoding="utf-8")
print(version, passed, "/", count)
if passed != count:
    raise SystemExit(1)
