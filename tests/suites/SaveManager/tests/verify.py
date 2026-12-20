"""Black-box SaveManager integration checks. Every operation launches Godot."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import shutil
import subprocess
import sys
import tempfile
import time
import uuid

ROOT = Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--godot", default="godot")
parser.add_argument("--out", type=Path, help="New evidence folder, outside the project")
args = parser.parse_args()
if args.out:
    args.out.mkdir(parents=True, exist_ok=False)
engine = shutil.which(args.godot)
if not engine:
    raise SystemExit("Godot executable not found")
engine = str(Path(engine).resolve())
version = subprocess.check_output([engine, "--version"], encoding="utf-8").strip()
if not version.startswith("4.7.2."):
    raise SystemExit("Godot 4.7.2 required. Found " + version)
records, calls = [], []
game = "test_" + uuid.uuid4().hex
sys.stdout.reconfigure(encoding="utf-8", errors="replace")

def check(ok, label):
    if not ok:
        raise RuntimeError(label + " failed: " + str(calls[-2:]))
    print("PASS", label, flush=True)
    records.append(label)

def path(slot, side="a"):
    return saves / ("slot_" + slot + "." + side + ".sav")

def launch(task, slot="quick"):
    cmd = [engine, "--headless", "--path", str(project), "--script", "res://tests/worker.gd",
           "--", game, str(task), slot]
    p = subprocess.Popen(cmd, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                         encoding="utf-8", errors="replace")
    try:
        if task == "pause":
            end = time.monotonic() + 15
            while not (project / "paused").exists():
                if p.poll() is not None or time.monotonic() > end:
                    raise RuntimeError("Failed to reach the commit boundary")
                time.sleep(0.02)
            p.kill()
        text = p.communicate(timeout=25)[0]
    finally:
        if p.poll() is None:
            p.kill()
            p.wait()
    if task == "pause":
        if p.returncode == 0 or "ERROR:" in text:
            raise RuntimeError(text)
        calls.append({"task": task, "slot": slot, "exit": p.returncode, "intentional_kill": True})
        return
    lines = [line for line in text.splitlines() if line.startswith("CIEL_SAVE_TEST ")]
    if p.returncode or "ERROR:" in text or len(lines) != 1:
        raise RuntimeError(text)
    result = json.loads(lines[0].split(" ", 1)[1])
    if task != "where":
        calls.append({"task": task, "slot": slot, "exit": p.returncode, "result": result})
    return result

def raw_save(slot, version_number, data, generation=1):
    row = dict(slot=slot, game=game, generation=generation, version=version_number, data=data)
    body = json.dumps(row, ensure_ascii=False, separators=(",", ":")).encode()
    return hashlib.sha256(body).hexdigest().encode() + b"\n" + body

def suite():
    check(launch("load") == {"status":"empty", "ok":False} and not saves.exists(),
          "01 empty slot does not create save data")
    first = launch(10)
    check(first["side"] == "a" and first["generation"] == 1 and first["ok"], "02 first save to A")
    check(launch("load") == first and first["data"] == dict(name="勇者シエル", gold=10, hp=90, stage=3),
          "03 restart preserves Japanese text and numbers")
    second = launch(20)
    check(second["side"] == "b" and second["generation"] == 2 and launch("load") == second,
          "04 newer generation B selected after restart")
    preserved = path('quick', 'b').read_bytes()
    third = launch(30)
    check(third["side"] == "a" and third["generation"] == 3 and launch("load") == third
          and path("quick", "b").read_bytes() == preserved, "05 A/B rotation for third save")
    check(launch(70, "extra")["ok"] and launch("load", "extra")["data"]["gold"] == 70
          and launch("load") == third, "06 slots independent")
    check(launch("bad")["status"] == "invalid_data" and launch("load") == third,
          "07 invalid HP rejected without changing current data")
    check(all(launch(99, s)["status"] == "invalid_config" for s in ("../x", "UPPER", "a/b", "x"*41)),
          "08 invalid slot identifiers rejected")
    latest = path("quick")
    backup = path("quick", "b")
    latest.write_bytes(latest.read_bytes().replace(b'"gold":30', b'"gold":31'))
    old = (latest.read_bytes(), backup.read_bytes())
    recovered = launch("load")
    check(recovered["status"] == "recovered" and recovered["data"]["gold"] == 20
          and recovered["side"] == "b" and old == (latest.read_bytes(), backup.read_bytes()),
          "09 valid JSON with bad checksum falls back to 20 without writing")
    restored = launch(40)
    check(restored["side"] == "a" and restored["data"]["gold"] == 40
          and launch("load") == restored and old[1] == backup.read_bytes(),
          "10 next save reuses damaged side and preserves healthy generation")
    latest.write_bytes(b'partial')
    check(launch("load")["data"]["gold"] == 20, "11 truncated latest generation recovers backup")
    backup.write_bytes(b'broken')
    check(launch("load")["status"] == launch(55)["status"] == "corrupt"
          and latest.read_bytes() == b'partial' and backup.read_bytes() == b'broken',
          "12 two corrupt generations fail closed")
    legacy = raw_save("old", 1, {"name":"ろ","coins":42,"hp":75})
    path("old").write_bytes(legacy)
    result = launch("load", "old")
    check(result["migrated"] and result["source_version"] == 1 and result["data"] ==
          {"name":"ろ","hp":75,"gold":42,"stage":1} and path("old").read_bytes() == legacy,
          "13 legacy coins becomes gold, stage defaults to 1, original intact")
    updated = launch("resave", "old")
    check(updated["ok"] and updated["source_version"] == 2 and not updated["migrated"]
          and launch("load", "old")["data"] == result["data"] and path("old").read_bytes() == legacy,
          "14 explicit re-save persists migrated data as v2 with v1 backup")
    path("broken_v1").write_bytes(raw_save("broken_v1", 1, {"name":"ろ","coins":-1,"hp":70}))
    check(launch("load","broken_v1")["status"] == launch(1,"broken_v1")["status"] == "invalid_data",
          "15 invalid legacy data blocks migration and overwrite")
    launch(10, "newer")
    future = raw_save("newer", 3, {"new":1}, 2)
    path("newer","b").write_bytes(future)
    check(launch("load","newer")["status"] == launch(1,"newer")["status"] == "future_version"
          and path("newer","b").read_bytes() == future,
          "16 unknown future version blocks downgrade and overwrite")
    path("foreign").write_bytes(legacy)
    check(launch("load","foreign")["status"] == "wrong_slot", "17 mismatched slot detected")
    path("huge").write_bytes(b"x" * 1048577)
    check(launch("load","huge")["status"] == "too_large", "18 over 1 MiB refused")
    path("blocked").mkdir()
    check(launch(7,"blocked")["status"] == "io_error", "19 directory at file path is an I/O error")
    a = launch(60,"fail_case")
    check(launch("fail","fail_case")["status"] == "commit_failed" and launch("load","fail_case") == a,
          "20 injected rename failure preserves committed data")
    launch(10,"power")
    before = launch(20,"power")
    launch("pause","power")
    stage = Path(str(path("power")) + ".tmp")
    check(stage.is_file() and launch("load","power") == before,
          "21 process killed after staging, before rename: 20 restored after restart")
    after = launch(77,"power")
    check(after["generation"] == 3 and after["data"]["gold"] == 77 and not stage.exists()
          and launch("load","power") == after, "22 stale temporary file safely reused")
    demo = launch("demo")
    check(demo["restored"] == dict(name="Ciel", gold=10, hp=95, stage=2) and demo["slot"] == "two"
          and demo["second"]["gold"] == 0 and demo["message"] == "Load: empty",
          "23 demo scene buttons play, save, load, switch slot")
    check(launch("load","one")["data"] == demo["restored"], "24 demo data survives process restart")

    launch(11, "collision")
    path("collision", "b").write_bytes(path("collision").read_bytes())
    check(launch("load", "collision")["status"] == launch(12, "collision")["status"] == "conflict",
          "25 ambiguous equal generations cannot be auto-selected or overwritten")
    path("alone").write_bytes(b"partial")
    check(launch("load", "alone")["status"] == launch(10, "alone")["status"] == "corrupt"
          and not path("alone","b").exists() and path("alone").read_bytes() == b"partial",
          "26 single corrupt generation is not mistaken for an empty slot")

print(version)
with tempfile.TemporaryDirectory() as folder:
    tmp = Path(folder)
    project = tmp / "project"
    project.mkdir()
    for subdir in ("addons","demo"):
        shutil.copytree(ROOT / subdir, project / subdir)
    (project / "tests").mkdir()
    shutil.copy2(ROOT / "tests/worker.gd", project / "tests/worker.gd")
    config = (ROOT / "project.godot").read_text(encoding="utf-8")
    (project / "project.godot").write_text(config.replace("CielKit SaveManager Lab", game),encoding="utf-8")
    env = dict(os.environ, XDG_DATA_HOME=str(tmp / "data"), XDG_CONFIG_HOME=str(tmp / "config"),
               XDG_CACHE_HOME=str(tmp / "cache"))
    saves = Path(launch("where")["path"])
    if saves.name != "game_" + game or saves.exists() or saves.parent.parent.name != game:
        raise RuntimeError("Test data isolation check failed")
    try:
        suite()
    finally:
        if saves.is_dir():
            shutil.rmtree(saves)
report = dict(engine=version, os=platform.system(), arch=platform.machine(), python=platform.python_version(),
              passed=len(records), checks=records, operations=calls)
if args.out:
    (args.out / "results.json").write_text(json.dumps(report, indent=2, ensure_ascii=False),encoding="utf-8")
print(f"{len(records)}/26 passed")
