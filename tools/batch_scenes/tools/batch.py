"""Preview or apply a single typed property edit to multiple Godot 4.7.2 scenes."""
import argparse
import difflib
import hashlib
import json
import math
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

INSPECT = Path(__file__).resolve().with_name("inspect.gd")
IGNORED = {".git", ".godot", ".hg", ".svn"}
NUMBER = r"[+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?"
LITERAL = rf'true|false|{NUMBER}|"(?:[^"\\]|\\.)*"|Vector2\(\s*{NUMBER}\s*,\s*{NUMBER}\s*\)'


def require(ok, reason):
    if not ok:
        raise ValueError(reason)


def inventory(project):
    result = {}
    for folder, dirs, names in os.walk(project):
        dirs[:] = sorted(set(dirs) - IGNORED)
        for name in dirs + names:
            require(not (Path(folder) / name).is_symlink(), f"Unsupported symlink: {folder}/{name}")
        for name in sorted(names):
            path = Path(folder) / name
            result[path.relative_to(project).as_posix()] = hashlib.sha256(path.read_bytes()).hexdigest()
    return result


def inspect(godot, project, request):
    proc = subprocess.run([godot, "--headless", "--path", str(project), "--script", str(INSPECT),
                           "--", str(request)], capture_output=True, encoding="utf-8",
                          errors="replace", timeout=90)
    records = [s for s in proc.stdout.splitlines() if s.startswith("CIEL_SCAN ")]
    errors = proc.stderr + "\n" + "\n".join(s for s in proc.stdout.splitlines() if not s.startswith("CIEL_SCAN "))
    require(proc.returncode == 0 and len(records) == 1 and "ERROR:" not in errors,
            "Godot load/instantiate failed. " + errors[:2400])
    if "WARNING:" in errors:
        print(errors.strip(), file=sys.stderr)
    record = json.loads(records[0].split(" ", 1)[1])
    require(record["version"].startswith("4.7.2-"), "Godot 4.7.2 required")
    return record["scenes"]


def validate(plan, files):
    require(isinstance(plan, dict) and set(plan) == {"scenes", "node", "property", "value"},
            "Expected scenes, node, property, value")
    scenes = plan["scenes"]
    require(isinstance(scenes, list) and scenes and all(isinstance(s, str) and s in files for s in scenes),
            "Select existing project-relative .tscn files")
    require(len(scenes) == len(set(scenes)), "Duplicate scene")
    require(isinstance(plan["node"], str) and plan["node"], "Use a relative node path, or . for root")
    key = plan["property"]
    require(isinstance(key, str) and re.fullmatch(r"[A-Za-z_]\w*", key),
            "Only direct property names are supported")
    require(key not in {"name", "owner", "scene_file_path", "script", "unique_name_in_owner"},
            f"Protected structural or external reference: {key}")


def literal(info, value):
    kind = info["type"]
    require(not info["read_only"], "Property is read-only")
    if kind == "Object":
        raise ValueError(f"Resource/object edit blocked. Current reference: {info['value']}")
    if kind == "Vector2":
        require(type(value) is list and len(value) == 2 and
                all(type(v) in (float, int) and math.isfinite(v) for v in value), "Expected [x, y]")
        return f"Vector2({value[0]}, {value[1]})"
    if kind == "float" and type(value) in (float, int):
        value = float(value)
    types = {"bool": bool, "int": int, "float": float, "String": str}
    require(kind in types and type(value) is types[kind], f"Unsupported or mismatched property type: {kind}")
    return json.dumps(value, ensure_ascii=False, allow_nan=False)


def rewrite(raw, data, plan, scene):
    key, node, value = plan["property"], plan["node"], plan["value"]
    info = data["values_by_path"].get(node)
    require(info is not None, f"{scene} {node}.{key} missing or not stored")
    new = literal(info, value)
    rows = data["rows"]
    indices = [i for i, row in enumerate(rows) if row["path"] == node]
    require(len(indices) == 1, f"{scene} {node}: inherited or instanced node has no local declaration")
    idx = indices[0]
    require(rows[idx]["type"] or rows[idx]["saved"],
            f"{scene} {node}: creating a new inherited or instance override is blocked")
    if info["value"] == value:
        return raw
    text = raw.decode("utf-8")
    lines = text.splitlines(keepends=True)
    starts = [i for i, line in enumerate(lines) if re.match(r'^\[node\s', line)]
    require(len(starts) == len(rows), f"{scene}: ambiguous node sections")
    start = starts[idx]
    require(lines[start].rstrip().endswith("]"), "Multiline node header is unsupported")
    header = re.search(r'\sname="([^"]+)"', lines[start])
    require(header and (node == "." or header[1] == node.split("/")[-1]),
            f"{scene}: header and SceneState disagree")
    end = next((i for i in range(start + 1, len(lines)) if lines[i].startswith("[")), len(lines))
    matches = [i for i in range(start + 1, end) if re.match(rf"^\s*{key}\s*=", lines[i])]
    require(len(matches) == int(rows[idx]["saved"]), f"{scene}: ambiguous property assignment")
    if matches:
        i = matches[0]
        assignment = re.fullmatch(rf"([ \t]*{key}[ \t]*=[ \t]*)({LITERAL})([ \t]*(?:;[^\r\n]*)?)(\r?\n)?", lines[i])
        require(assignment, f"{scene}: unsupported assignment, expected a single literal")
        lines[i] = assignment[1] + new + assignment[3] + (assignment[4] or "")
    else:
        newline = "\r\n" if "\r\n" in text else "\n"
        while end > start + 1 and not lines[end - 1].strip():
            end -= 1
        if not lines[end - 1].endswith("\n"):
            lines[end - 1] += newline
        lines.insert(end, f"{key} = {new}{newline}")
    return "".join(lines).encode("utf-8")


def impact(before, after, plan, targets):
    affected = set(targets)
    warnings = []
    for name in targets:
        scene = before[name]
        if scene["base"]:
            warnings.append(f"継承シーンを直接編集 {name} ← {scene['base']}")
        for path, source in scene["instances"].items():
            if plan["node"] == path or plan["node"].startswith(path + "/"):
                warnings.append(f"インスタンスの個別値 {name} {path} ← {source}")
    while True:
        size = len(affected)
        for name, scene in before.items():
            if scene["base"] in affected:
                affected.add(name)
            if affected.intersection(scene["instances"].values()):
                affected.add(name)
        if len(affected) == size:
            break
    external = set()
    for name in sorted(affected):
        scene = before[name]
        if scene["base"] in affected:
            warnings.append(f"継承先 {name} ← {scene['base']}")
        for path, source in scene["instances"].items():
            if source in affected:
                warnings.append(f"インスタンス {name} {path} ← {source}")
        resource_scope = scene
        while resource_scope:
            external.update(d for d in resource_scope["dependencies"] if not d.endswith(".tscn"))
            resource_scope = before.get(resource_scope["base"])
    for dep in sorted(external):
        users = sorted(n for n, s in before.items() if dep in s["dependencies"])
        warnings.append(f"外部参照 {dep} （直接参照 {len(users)}件、編集対象外） " + ", ".join(users))
    changes = []
    for name, old in before.items():
        now = after[name]
        for field in ("base", "instances", "dependencies"):
            require(old[field] == now[field], f"{name}: {field} changed")
        prev, curr = old["values_by_path"], now["values_by_path"]
        require(prev.keys() == curr.keys(), f"{name}: property layout changed")
        for path, info in prev.items():
            if info != curr[path]:
                changes.append({"scene": name, "node": path, "before": info["value"],
                                "after": curr[path]["value"], "direct": name in targets and path == plan["node"]})
        if name in affected - set(targets) and curr == prev:
            warnings.append(f"波及なし（個別値など） {name}")
    for name in plan["scenes"]:
        info = after[name]["values_by_path"][plan["node"]]
        value, goal = info["value"], plan["value"]
        if info["type"] == "Vector2":
            ok = all(math.isclose(x, y, abs_tol=1e-7, rel_tol=1e-7) for x, y in zip(value, goal))
        elif info["type"] == "float":
            ok = math.isclose(value, goal, abs_tol=1e-7, rel_tol=1e-7)
        else:
            ok = value == goal
        require(ok, f"{name}: requested {goal!r}, Godot returned {value!r}")
    return warnings, changes


def replace(path, data):
    fd, temp = tempfile.mkstemp(dir=path.parent, prefix=".ciel-")
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(data)
            f.flush()
            os.fsync(f.fileno())
        shutil.copymode(path, temp)
        os.replace(temp, path)
    finally:
        Path(temp).unlink(missing_ok=True)


def commit(project, originals, edits, source_hashes, verify):
    lock = project.parent / ("." + project.name + ".cielkit-lock")
    lock.mkdir()
    written = []
    try:
        require(inventory(project) == source_hashes, "Project changed during preview. Preview again.")
        backup = Path(tempfile.mkdtemp(prefix=project.name + "-backup-", dir=project.parent))
        print(f"バックアップ {backup}", flush=True)
        for name, raw in originals.items():
            (backup / name).parent.mkdir(parents=True, exist_ok=True)
            (backup / name).write_bytes(raw)
        try:
            for name, raw in edits.items():
                path = project / name
                require(path.read_bytes() == originals[name], f"{name} changed before write")
                replace(path, raw)
                written.append(name)
            verify()
        except BaseException:
            conflicts = []
            for name in reversed(written):
                path = project / name
                try:
                    if path.read_bytes() == edits[name]:
                        replace(path, originals[name])
                    else:
                        conflicts.append(name)
                except OSError:
                    conflicts.append(name)
            if conflicts:
                print(f"復旧に要確認 {conflicts}, backup={backup}", file=sys.stderr)
            else:
                print("ROLLBACK: written files restored", file=sys.stderr)
            raise
    finally:
        lock.rmdir()


def execute(args):
    project = args.project.resolve()
    require((project / "project.godot").is_file(), "Missing project.godot")
    plan = json.loads(args.plan.read_text(encoding="utf-8-sig"))
    hashes = inventory(project)
    scenes = sorted(n for n in hashes if n.endswith(".tscn"))
    validate(plan, scenes)
    with tempfile.TemporaryDirectory(prefix="ciel-preview-") as folder:
        stage = Path(folder) / "project"
        shutil.copytree(project, stage, ignore=shutil.ignore_patterns(".git", ".hg", ".svn"))
        require(inventory(stage) == hashes, "Snapshot changed. Retry.")
        request = Path(folder) / "scan.json"
        request.write_text(json.dumps({"scenes": scenes, "property": plan["property"]},
                                      ensure_ascii=False), encoding="utf-8")
        before = inspect(args.godot, stage, request)
        originals, edits = {}, {}
        for name in plan["scenes"]:
            raw = (stage / name).read_bytes()
            new = rewrite(raw, before[name], plan, name)
            if raw != new:
                originals[name], edits[name] = raw, new
                (stage / name).write_bytes(new)
        if not edits:
            print("変更なし")
            return
        after = inspect(args.godot, stage, request)
        warnings, changes = impact(before, after, plan, edits)
        digest = json.dumps([hashes, plan, before, after, warnings, changes,
                             {k: hashlib.sha256(v).hexdigest() for k, v in edits.items()}],
                            sort_keys=True, ensure_ascii=False)
        token = hashlib.sha256(digest.encode()).hexdigest()
        for name in edits:
            old = originals[name].decode().splitlines()
            new = edits[name].decode().splitlines()
            print("\n".join(difflib.unified_diff(old, new, "a/" + name, "b/" + name, lineterm="")))
        for warning in warnings:
            print("WARN", warning)
        for row in changes:
            kind = "直接" if row["direct"] else "波及"
            node = "(root)" if row["node"] == "." else row["node"]
            print(f"{kind} {row['scene']} {node}.{plan['property']}  {row['before']!r} → {row['after']!r}")
        print(f"検証用コピー {len(after)}シーン読込成功 / {len(edits)}ファイル変更 / 実効値の変化 {len(changes)}件")
        if args.apply is None:
            print("PREVIEW", token)
            return
        require(args.apply == token, "Preview mismatch. Run a new preview.")

        def verify():
            actual = inspect(args.godot, project, request)
            require(actual == after, "Live Godot results differ from preview")
            expected = dict(hashes)
            expected.update({name: hashlib.sha256(raw).hexdigest() for name, raw in edits.items()})
            require(inventory(project) == expected, "File changes outside approved diff")

        commit(project, originals, edits, hashes, verify)
        print(f"APPLIED {len(edits)} / Godot 再読込・インスタンス化 {len(scenes)} / プレビューと一致")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--project", required=True, type=Path)
    parser.add_argument("--plan", required=True, type=Path)
    parser.add_argument("--godot", default="godot")
    parser.add_argument("--apply", metavar="PREVIEW_SHA256")
    try:
        execute(parser.parse_args())
    except (OSError, ValueError, OverflowError, subprocess.SubprocessError) as error:
        print("STOP", error, file=sys.stderr)
        sys.exit(2)
