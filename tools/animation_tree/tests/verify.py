"""Run from any directory. Pass the path to the Godot 4.7.2 console executable."""
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

KIT = Path(__file__).resolve().parents[1]
GODOT = sys.argv[1] if len(sys.argv) > 1 else "godot"
GODOT_CMD = [GODOT, "--headless", "--script"]
DIFF = [sys.executable, "-X", "utf8", str(KIT / "tools/diff_tree.py")]


def run(cmd, expected=0):
    result = subprocess.run(cmd, cwd=project, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                            encoding="utf-8", errors="replace", timeout=30)
    if result.returncode != expected or (expected == 0 and "ERROR:" in result.stdout):
        raise RuntimeError(f"{cmd} returned {result.returncode}\n{result.stdout}")
    return result.stdout


def export(source, dest, *selector, expected=0):
    return run([*GODOT_CMD, "res://tools/export_tree.gd", "--", "res://demo/" + source,
                str(dest), *selector], expected)


def verify(root):
    version = run([GODOT, "--version"]).strip()
    assert version.startswith("4.7.2."), version
    print(version)
    run([*GODOT_CMD, "res://tests/fixtures.gd"])
    print(run([*GODOT_CMD, "res://tests/behavior.gd"]).strip())
    paths = {}
    for scene in sorted((project / "demo").glob("*")):
        if scene.suffix not in (".tscn", ".tres"):
            continue
        out = root / (scene.stem + ".json")
        export(scene.name, out)
        paths[scene.stem] = str(out)
    original = Path(paths["before"]).read_bytes()
    export("before.tscn", root / "again.json", "Motion")
    assert original == (root / "again.json").read_bytes()
    assert original == Path(paths["external"]).read_bytes() == Path(paths["panned"]).read_bytes()
    print("PASS stable repeat, explicit tree path, graph pan/IDs and external resource")
    assert json.loads(original)["machine"] == json.loads(Path(paths["machine"]).read_bytes())["machine"]
    assert "parameters" not in json.loads(Path(paths["machine"]).read_bytes())
    print("PASS standalone resource preserves graph and omits scene parameters")
    run([*DIFF, paths["machine"], paths["before"]], 2)
    export("before.tscn", root / "missing.json", "Missing", expected=2)
    assert not (root / "missing.json").exists()
    print("PASS mixed scopes and missing tree return 2")
    assert run([*DIFF, paths["before"], paths["panned"], "--check"]).strip() == "差分なし"
    scene_text = (project / "demo/before.tscn").read_text(encoding="utf-8")
    scene_file = project / "demo/probe.tscn"
    scene_file.write_text(scene_text.replace("blend_position = 0.25", "blend_position = 0.6"), encoding="utf-8")
    export("probe.tscn", root / "one.json")
    only = json.loads(run([*DIFF, paths["before"], str(root / "one.json"), "--json"]))
    assert len(only) == 1 and only[0]["path"] == "parameters/Move/blend_position"
    assert only[0]["before"] == 0.25 and abs(only[0]["after"] - 0.6) < 0.00001
    print("PASS one saved blend parameter changed in isolation")
    scene_file.write_text(scene_text + '\n[node name="Other" type="AnimationTree" parent="."]\n', encoding="utf-8")
    export("probe.tscn", root / "ambiguous.json", expected=2)
    export("probe.tscn", root / "selected.json", "Motion")
    assert (root / "selected.json").read_bytes() == original
    unsupported = re.sub(r'type="AnimationNodeAnimation" (id="[^"]+"\])\nanimation = &"idle"',
                         r'type="AnimationNodeBlendTree" \1', scene_text)
    scene_file.write_text(unsupported, encoding="utf-8")
    assert "Unsupported state type" in export("probe.tscn", root / "unsupported.json", expected=2)
    print("PASS ambiguous selection and unsupported state rejected")
    pair = [*DIFF, paths["before"], paths["after"]]
    data = json.loads(run([*pair, "--json", "--check"], 1))
    keys = {(r["kind"], r["op"], r["path"], r["field"]) for r in data}
    target = {
        ("node", "add", "Dash", ""), ("node", "remove", "Rest", ""),
        ("node", "change", "Air/Fall", "animation"),
        ("transition", "add", "Idle → Dash", ""), ("transition", "remove", "Idle → Rest", ""),
        ("transition", "change", "Idle → Move", "priority"),
        ("transition", "change", "Idle → Move", "xfade_time"),
        ("transition", "change", "Idle → Move", "xfade_curve.points[1].y"),
        ("transition", "change", "Move → Air", "advance_condition"),
        ("parameter", "change", "parameters/conditions/moving", ""),
        ("parameter", "change", "parameters/Move/blend_position", ""),
        ("parameter", "add", "parameters/conditions/jump", ""),
        ("parameter", "remove", "parameters/conditions/airborne", ""),
    }
    assert len(data) == len(target) and keys == target, data
    print("PASS 13 expected differences, no extra entries")
    for left, right, kind, path in [("route_a", "route_b", "position", "A"), ("tie_ab", "tie_ba", "order", "Origin")]:
        rows = json.loads(run([*DIFF, paths[left], paths[right], "--json"]))
        assert len(rows) == 1 and rows[0]["kind"] == kind and rows[0]["path"] == path
        print("PASS", run([*DIFF, paths[left], paths[right]]).strip())
    print(run(pair).strip())


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp:
        project = Path(tmp) / "test-project"
        project.mkdir()
        shutil.copy(KIT / "project.godot", project)
        for folder in ("tests", "tools"):
            shutil.copytree(KIT / folder, project / folder)
        (project / "demo").mkdir()
        verify(Path(tmp))
