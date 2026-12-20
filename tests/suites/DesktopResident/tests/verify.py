"""Import a new copy and run SaveManager tests. Optional X11 is for a throwaway VM only."""
import argparse
import json
import os
from pathlib import Path
import platform
import re
import shutil
import subprocess
import sys
import tempfile
import uuid

root = Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser()
parser.add_argument("--godot", default="godot")
parser.add_argument("--out", required=True, type=Path, help="New output directory")
parser.add_argument("--x11-lab", action="store_true", help="Only for the isolated dummy server described in README")
args = parser.parse_args()
exe = shutil.which(args.godot)
if not exe:
    sys.exit("Godot executable not found.")
exe = str(Path(exe).resolve())
version = subprocess.check_output([exe,"--version"],text=True,timeout=15).strip()
if not version.startswith("4.7.2.stable.official."):
    sys.exit("Requires official 4.7.2, got "+version)
if args.x11_lab and (sys.platform!="linux" or os.environ.get("CIEL_DISPOSABLE_X11")!="YES"):
    sys.exit("Do not run X11 tests on your regular desktop.")
out = args.out.resolve()
out.mkdir(parents=True,exist_ok=False)
env = os.environ.copy()
rows = []

def execute(label,command,timeout=100):
    p = subprocess.run(command,env=env,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,
                       encoding="utf-8",errors="replace",timeout=timeout,cwd=game)
    log = re.sub(r"\x1b\[[0-9;]*m","",p.stdout)
    (out/(label+".log")).write_text(log,encoding="utf-8")
    if p.returncode or re.search(r"ERROR:|SCRIPT ERROR|leaked at exit",log):
        sys.exit(f"Check {label}.log (exit {p.returncode})")
    return log

with tempfile.TemporaryDirectory(prefix="desktop_resident_") as directory:
    temp = Path(directory)
    game = temp/"project"
    game.mkdir()
    tag = "desktop_test_"+uuid.uuid4().hex
    env["CIEL_TEST_ID"] = tag
    for key in ("XDG_DATA_HOME","XDG_CACHE_HOME","XDG_CONFIG_HOME","APPDATA","LOCALAPPDATA"):
        folder = temp/key
        folder.mkdir()
        env[key] = str(folder)
    config = (root/"project.godot").read_text(encoding="utf-8")
    if 'config/name="CielKit Desktop Resident Lab"' not in config or "custom_user_dir" in config:
        sys.exit("Unexpected project configuration.")
    (game/"project.godot").write_text(config.replace('config/name="CielKit Desktop Resident Lab"',f'config/name="{tag}"'),encoding="utf-8")
    for folder in ("addons","demo","tests"):
        shutil.copytree(root/folder,game/folder,ignore=shutil.ignore_patterns("*.import","*.uid",".godot","__pycache__"))
    head = [exe,"--headless","--path",str(game)]
    execute("import",head+["--import"])
    execute("boot",head+["--quit-after","5"])
    log = execute("logic",head+["--script","res://tests/check.gd"])
    rows = [json.loads(line[6:]) for line in log.splitlines() if line.startswith("CHECK ")]
    if len(rows)!=30:
        sys.exit("Unexpected logic check count")
    if args.x11_lab:
        execute("desktop",[sys.executable,str(game/"tests/x11_lab.py"),exe,str(game),str(out/"x11")],125)
        demo = json.loads((out/"x11/x11.json").read_text(encoding="utf-8"))
        if len(demo)!=24 or len(list((out/"x11").glob("*.png")))!=6:
            sys.exit("Incomplete desktop run")
        rows.extend(dict(r,group="Linux X11") for r in demo)
passed = sum(r["ok"] for r in rows)
n = len(rows)
summary = {"engine":version,"system":platform.system(),"arch":platform.machine(),
           "python":platform.python_version(),"x11_lab":args.x11_lab,"passed":passed,"failed":n-passed,"tests":rows}
(out/"results.json").write_text(json.dumps(summary,ensure_ascii=False,indent=2),encoding="utf-8")
lines = ["# DesktopResident 検証記録","",f"公式 Godot {version} / {platform.system()} {platform.machine()} / Python {platform.python_version()}",
         "", f"全{n}件、合格{passed}件、不合格{n-passed}件、合格率{100*passed/n:.1f}%。","",
         "Linux X11 は仮想デスクトップ上の別プロセスへの入力試験を含みます。" if args.x11_lab else "ヘッドレスのみ。OSの画面動作は対象外です。",
         "Windowsの通知領域、実機モニター、実GPU、書き出し版の結果は含みません。","",
         "|番号|分類|項目|判定|","|---:|---|---|---|"]
for i,r in enumerate(rows,1):
    lines.append(f'|{i}|{r["group"]}|{r["name"]}|{"合格" if r["ok"] else "不合格"}|')
(out/"検証結果.md").write_text("\n".join(lines)+"\n",encoding="utf-8")
print(f"PASS {passed}/{n}")
if passed!=n or len({r["name"] for r in rows})!=n:
    sys.exit(1)
