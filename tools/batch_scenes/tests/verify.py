"""Run on disposable project copies. Original demo and optional game stay untouched."""
import argparse
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
sys.dont_write_bytecode = True
import batch


def check(condition, detail):
    if not condition:
        raise RuntimeError(detail)


def invoke(project, plan, token=None, expected=0):
    cmd = [sys.executable, "-X", "utf8", str(ROOT / "tools/batch.py"), "--project", str(project),
           "--plan", str(plan), "--godot", args.godot]
    if token:
        cmd.extend(["--apply", token])
    proc = subprocess.run(cmd, encoding="utf-8", errors="replace", stdout=subprocess.PIPE,
                          stderr=subprocess.STDOUT, timeout=180)
    check(proc.returncode == expected, proc.stdout)
    return proc.stdout


def save(name, body):
    if args.out:
        (args.out / name).write_text(body, encoding="utf-8")


def success(name):
    print("PASS", name)
    records.append(name)


def run_pair(project, plan, prefix):
    original = batch.inventory(project)
    preview = invoke(project, plan)
    save(prefix + "-preview.txt", preview)
    check(batch.inventory(project) == original and "PREVIEW " in preview, preview)
    token = preview.splitlines()[-1].split()[-1]
    applied = invoke(project, plan, token)
    backup = next(project.parent.glob(project.name + "-backup-*"))
    save(prefix + "-apply.txt", applied.replace(str(backup), "<backup>"))
    check("APPLIED 2" in applied, applied)
    current = batch.inventory(project)
    files = set(json.loads(plan.read_text(encoding="utf-8"))["scenes"])
    check(set(current) == set(original), "unexpected file creation")
    check({s for s in current if current[s] != original[s]} == files, "unplanned write")
    check(batch.inventory(backup) == {s: original[s] for s in files}, "backup mismatch")
    check("変更なし" in invoke(project, plan), "second run changed project")
    success(prefix + " preview read-only, apply, untouched files, backups and idempotence")
    return preview


def read_values(project, key):
    request = project.parent / "scan.json"
    files = [s for s in batch.inventory(project) if s.endswith(".tscn")]
    request.write_text(json.dumps({"property": key, "scenes": files}), encoding="utf-8")
    info = batch.inspect(args.godot, project, request)
    return {s: {path: prop["value"] for path, prop in data["values_by_path"].items()}
            for s, data in info.items()}


def editor_check(project, scenes, prefix):
    lines = []
    for scene in scenes:
        # Keep previous editor tabs and saved layouts out of this individual open check.
        with tempfile.TemporaryDirectory() as folder:
            fresh = Path(folder) / "editor-check"
            shutil.copytree(project, fresh)
            editor_state = fresh / ".godot/editor"
            if editor_state.is_dir():
                shutil.rmtree(editor_state)
            cmd = [args.godot, "--headless", "--editor", "--path", str(fresh), "res://" + scene,
                   "--quit-after", "150", "--max-fps", "60", "--verbose"]
            run = subprocess.run(cmd, timeout=90, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                 encoding="utf-8", errors="replace")
        completed = [s for s in run.stdout.splitlines() if "Completed load for: 'res://" + scene + "'" in s]
        check(run.returncode == 0 and completed and "ERROR:" not in run.stdout, scene + "\n" + run.stdout[-3000:])
        lines.append("Exit 0 | " + completed[-1])
        lines.extend(s for s in run.stdout.splitlines() if "WARNING:" in s)
    save(prefix + "-editor.txt", "\n".join(lines) + "\n")
    success(prefix + " headless editor opened " + ", ".join(scenes))


def demo_test(work):
    demo = work / "demo"
    shutil.copytree(ROOT / "demo", demo)
    plan = ROOT / "plans/badges.json"
    preview = run_pair(demo, plan, "demo")
    check(all(s in preview for s in ["継承先 Child", "波及なし（個別値など） Pinned", "インスタンス Screen",
                                     "外部参照 shared.tres", "直接参照 2件"]), preview)
    values = read_values(demo, "text")
    check(values["Base.tscn"] == {"Badge": "READY", "Other": "WAIT"}, str(values))
    check(values["Shop.tscn"]["Badge"] == values["Child.tscn"]["Badge"] ==
          values["Screen.tscn"]["Card/Badge"] == "READY", str(values))
    check(values["Pinned.tscn"]["Badge"] == "LOCKED", str(values))
    save("demo-reloaded.json", json.dumps(values, indent=2, ensure_ascii=False) + "\n")
    success("inherited value, explicit override, nested instance and shared resource warnings")
    editor_check(demo, ["Base.tscn", "Shop.tscn", "Child.tscn", "Pinned.tscn", "Screen.tscn"], "demo")


def typed_edits(work):
    project = work / "typed"
    shutil.copytree(ROOT / "demo", project)
    plan = work / "types.json"
    for key, value in [("visible", False), ("rotation", 0.125), ("position", [12.5, 80]),
                       ("z_index", 4), ("position", [28, 100])]:
        data = dict(scenes=["Base.tscn", "Shop.tscn"], node=".", property=key, value=value)
        plan.write_text(json.dumps(data), encoding="utf-8")
        token = invoke(project, plan).splitlines()[-1].split()[-1]
        invoke(project, plan, token)
        actual = read_values(project, key)
        check(all(actual[s]["."] == value for s in data["scenes"]), str(actual))
    success("bool, float, int, Vector2 insertion and Vector2 replacement")
    target = project / "Pinned.tscn"
    base = (project / "Base.tscn").read_bytes()
    original = target.read_bytes().replace(b'\r\n', b'\n').replace(b'\n', b'\r\n')
    target.write_bytes(original)
    data = dict(scenes=["Pinned.tscn"], node="Badge", property="text", value="固定")
    plan.write_text(json.dumps(data), encoding="utf-8")
    preview = invoke(project, plan)
    check("継承シーンを直接編集" in preview and "shared.tres" in preview, preview)
    invoke(project, plan, preview.splitlines()[-1].split()[-1])
    check(target.read_bytes() == original.replace(b"LOCKED", "固定".encode()), "CRLF mismatch")
    check((project / "Base.tscn").read_bytes() == base, "unexpected parent write")
    success("local inherited override preserved parent, UTF-8 text and CRLF")


def failure_tests(work):
    project = work / "fail"
    shutil.copytree(ROOT / "demo", project)
    standard = ROOT / "plans/badges.json"
    plan = work / "case.json"
    initial = batch.inventory(project)
    for fields, message in [
        ({"node": "Absent"}, "missing"),
        ({"scenes": ["Base.tscn", "Child.tscn"]}, "no local declaration"),
        ({"value": False}, "mismatched"),
        ({"property": "label_settings"}, "Resource/object edit blocked"),
        ({"property": "label_settings:font_size"}, "direct property"),
        ({"scenes": ["../other.tscn"]}, "project-relative")]:
        config = json.loads(standard.read_text(encoding="utf-8"))
        config.update(fields)
        plan.write_text(json.dumps(config), encoding="utf-8")
        response = invoke(project, plan, expected=2)
        check(message in response and batch.inventory(project) == initial, response)
    success("missing nodes, inherited-only edits, wrong type, resource edits and path traversal blocked")
    token = invoke(project, standard).splitlines()[-1].split()[-1]
    shared = project / "shared.tres"
    shared.write_bytes(shared.read_bytes().replace(b"22", b"24"))
    changed = batch.inventory(project)
    check("Preview mismatch" in invoke(project, standard, token, 2), "stale preview accepted")
    check(batch.inventory(project) == changed, "stale preview wrote project")
    success("external resource changed after preview, stale apply rejected")

    original = {s: (project / s).read_bytes() for s in ("Base.tscn", "Shop.tscn")}
    edits = {s: data + b"\n" for s, data in original.items()}
    def fail_reload():
        raise ValueError("synthetic reload failure")
    real_replace = batch.replace
    def fail_second(path, raw):
        if path.name == "Shop.tscn":
            raise OSError("synthetic second write failure")
        real_replace(path, raw)
    for error, operation in [("second write", fail_second), ("reload", real_replace)]:
        try:
            with patch.object(batch, "replace", operation):
                batch.commit(project, original, edits, changed, fail_reload)
        except (OSError, ValueError) as exc:
            check("synthetic " + error in str(exc), str(exc))
        else:
            raise RuntimeError("Expected rollback")
        check(batch.inventory(project) == changed, "rollback mismatch")
        success("rollback after injected " + error + " failure")


def game_test(work, source):
    game = work / "sample"
    shutil.copytree(source, game, ignore=shutil.ignore_patterns(".git"))
    # A new checkout has no global class cache. Import only our temporary copy.
    imported = subprocess.run([args.godot, "--headless", "--path", str(game), "--import"],
                              stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=150,
                              encoding="utf-8", errors="replace")
    check(imported.returncode == 0 and "ERROR:" not in imported.stdout, imported.stdout)
    run_pair(game, ROOT / "plans/sample.json", "sample")
    values = read_values(game, "z_index")
    for scene in ("West.tscn", "East.tscn"):
        check(values[scene]["."] == 2, str(values))
    save("sample-reloaded.json", json.dumps(values, indent=2) + "\n")
    editor_check(game, ["West.tscn", "East.tscn"], "sample")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default="godot")
    parser.add_argument("--out", type=Path)
    parser.add_argument("--sample", type=Path)
    args = parser.parse_args()
    records = []
    if args.out:
        args.out.mkdir(parents=True, exist_ok=False)
    version = subprocess.check_output([args.godot, "--version"], encoding="utf-8").strip()
    with tempfile.TemporaryDirectory() as tmp:
        work = Path(tmp)
        typed_edits(work)
        demo_test(work)
        failure_tests(work)
        if args.sample:
            game_test(work, args.sample)
    save("verification.txt", version + "\n" + "".join("PASS " + s + "\n" for s in records))
