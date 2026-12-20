"""CielKit v3 | local CLI"""
import argparse
from pathlib import Path
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parent
TOOLS = ROOT / "tools"
COMMANDS = {
    "addons-test": ("../tests/regression.py",),
    "verify-all": ("../tests/all.py",),
    "verify": ("../tests/verify.py",),
    "doctor": ("common/run.py", "doctor"),
    "test": ("common/run.py", "test"),
    "capture": ("common/run.py", "capture"),
    "animation-diff": ("animation_tree/tools/diff_tree.py",),
    "animation-test": ("animation_tree/tests/verify.py",),
    "trace-test": ("deferred_trace/tests/verify.py",),
    "batch": ("batch_scenes/tools/batch.py",),
    "batch-test": ("batch_scenes/tests/verify.py",),
    "fps-linux": ("fps/measure.py", "linux"),
    "fps-windows": ("fps/measure.py", "windows"),
    "fps-pack": ("fps/make_pck.py",),
    "fps-probe": ("fps/probe/verify.py",),
}

def prepare(argv):
    parser = argparse.ArgumentParser(prog="cielkit.py prepare", description="Signal Garden の検証コピーを新規作成")
    parser.add_argument("--project", type=Path, required=True, help="新規フォルダ")
    parser.add_argument("--fixtures", action="store_true", help="比較用 AnimationTree 2 シーンを追加")
    a = parser.parse_args(argv)
    project = a.project.resolve()
    if project.exists() or project.is_symlink() or ROOT == project or ROOT in project.parents:
        parser.error("キット外の未使用フォルダを指定してください")
    shutil.copytree(ROOT / "examples/sample", project, ignore=shutil.ignore_patterns(".godot", ".git"))
    dest = project / "cielkit"
    shutil.copytree(ROOT / "profiles/sample/cielkit", dest)
    shutil.copy2(TOOLS / "deferred_trace/cielkit/deferred_trace.gd", dest)
    if a.fixtures:
        (dest / "fixtures").mkdir()
        for name in ("before.tscn", "after.tscn"):
            shutil.copy2(TOOLS / "animation_tree/demo" / name, dest / "fixtures")
    print("Signal Garden", project)
    return 0

def export_tree(argv):
    parser = argparse.ArgumentParser(prog="cielkit.py animation-export")
    parser.add_argument("--godot", default="godot")
    parser.add_argument("--project", type=Path, required=True)
    parser.add_argument("source", help="res://...tscn or res://...tres")
    parser.add_argument("output", type=Path)
    parser.add_argument("node", nargs="?", help="例 Motion")
    a = parser.parse_args(argv)
    if not (a.project / "project.godot").is_file() or not a.source.startswith("res://"):
        parser.error("project.godot のあるフォルダと res:// パスを指定してください")
    if a.output.suffix.lower() != ".json" or a.output.exists():
        parser.error("出力には未使用の .json を指定してください")
    a.output.parent.mkdir(parents=True, exist_ok=True)
    cmd = [a.godot, "--headless", "--path", str(a.project.resolve()), "--script",
           str(TOOLS / "animation_tree/tools/export_tree.gd"), "--", a.source, str(a.output.resolve())]
    if a.node:
        cmd.append(a.node)
    status = subprocess.call(cmd)
    return status or (0 if a.output.is_file() else 2)

def main():
    if sys.version_info < (3, 9):
        raise SystemExit("Python 3.9+ required")
    names = ["prepare", "animation-export", *COMMANDS]
    if len(sys.argv) < 2 or sys.argv[1] in ("--help", "-h"):
        print("CielKit v3 | Godot 4.7.2\npython cielkit.py COMMAND ...\n  " + "\n  ".join(names))
        return 0
    command, *argv = sys.argv[1:]
    if command == "prepare":
        return prepare(argv)
    if command == "animation-export":
        return export_tree(argv)
    if command not in COMMANDS:
        raise SystemExit("Unknown command. See cielkit.py --help")
    tool, *prefix = COMMANDS[command]
    if command in {"test", "capture"} and not any(x == "--profile" or x.startswith("--profile=") for x in argv):
        prefix.extend(["--profile", str(ROOT / "profiles/sample/profile.json")])
    cmd = [sys.executable, "-B", "-X", "utf8", str((TOOLS / tool).resolve()), *prefix]
    return subprocess.call([*cmd, *argv])

if __name__ == "__main__":
    try:
        sys.exit(main())
    except OSError as error:
        sys.exit(str(error))
