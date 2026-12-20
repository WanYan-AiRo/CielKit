"""Phase 4, Signal Garden with runtime and all five addon suites. Each run uses disposable copies."""
from pathlib import Path
import argparse, hashlib, json, os, shutil, subprocess, sys, tempfile, uuid
root=Path(__file__).resolve().parents[1]
p=argparse.ArgumentParser(description=__doc__)
p.add_argument("--godot",default="godot")
p.add_argument("--out",required=True,type=Path)
p.add_argument("--capture",action="store_true")
p.add_argument("--x11-lab",action="store_true",help="Only use in a dedicated disposable session")
a=p.parse_args()
out=a.out.resolve()
if out.is_relative_to(root):p.error("Choose a new path outside this kit")
if a.x11_lab and os.environ.get("CIEL_DISPOSABLE_X11")!="YES":p.error("Use a disposable X11 desktop")
exe=shutil.which(a.godot)
if not exe:p.error("Official Godot 4.7.2 editor not found")
exe=str(Path(exe).resolve())
version=subprocess.check_output([exe,"--version"],timeout=20,text=True).strip()
if not version.startswith("4.7.2.stable.official."):p.error(version)
out.mkdir(parents=True,exist_ok=False)
def read(path):
    return json.loads(path.read_text(encoding="utf-8"))
def unique(path):
    run,=path.iterdir()
    return run
def require(ok,msg):
    if not ok: raise SystemExit(msg)
def run(label,*cmd):
    print('Running',label,flush=True)
    r=subprocess.run([sys.executable,"-B","-X","utf8",str(root/"cielkit.py"),*map(str,cmd)],cwd=root,
                     stdout=subprocess.PIPE,stderr=subprocess.STDOUT,encoding="utf-8",errors="replace",timeout=1200)
    (out/(label+".log")).write_text(r.stdout,encoding="utf-8")
    require(not r.returncode and 'ERROR:' not in r.stdout,label+" failed: "+r.stdout[-650:])
def fingerprint(path):
    return {p.relative_to(path).as_posix():hashlib.sha256(p.read_bytes()).hexdigest() for p in path.rglob('*') if p.is_file()}
cap=["--capture"] if a.capture else []
opts=["--godot",exe]
original=fingerprint(root/"examples/sample")
run("phase4","verify",*opts,"--out",out/"phase4",*cap)
baseline=read(unique(out/"phase4/traced")/"result.json")
require(len(baseline["trace"])==160 and len(baseline["checks"])== 7 and all(v is True for v in baseline["checks"].values()),"Signal Garden baseline")
diff=None
if a.capture:
    diff=read(unique(out/"phase4/repeat")/"difference.json")
    require(len(diff)==5 and all(n==0 for n in diff.values()),"Nonzero RGB differences, inspect repeat")
with tempfile.TemporaryDirectory(prefix="CielKit Signal Garden ") as td:
    game=Path(td)/"game"
    run("prepare","prepare","--project",game)
    shutil.copytree(root/"game/addons",game/"addons",ignore=shutil.ignore_patterns("*.uid","*.import",".godot"))
    shutil.copy2(root/"game/demo/player_schema.gd",game/"cielkit")
    shutil.copy2(root/"tests/sample_bridge.gd",game/"cielkit")
    cfg=game/"project.godot"
    s=cfg.read_text(encoding="utf-8")
    require('[autoload]' not in s and 'custom_user_dir' not in s and 'config/name="Signal Garden"' in s,"Unexpected project")
    s=s.replace('config/name="Signal Garden"',f'config/name="cross_{uuid.uuid4().hex}"')
    cfg.write_text(s+'\n[autoload]\n\nCielTestBridge="*res://cielkit/sample_bridge.gd"\n',encoding="utf-8")
    run("bridge-doctor","doctor",*opts,"--project",game,"--out",out/"doctor")
    require(not read(unique(out/"doctor")/"doctor.json")["findings"],"doctor on added files")
    run("bridge","test",*opts,"--project",game,"--trace","--out",out/"bridge")
    replay=unique(out/"bridge")
    markers=[json.loads(l.split(' ',1)[1]) for l in (replay/"replay.log").read_text(encoding="utf-8").splitlines() if l.startswith("CIEL_ADDONS_READY ")]
    require(markers==[dict(game="Signal Garden",settings="empty",desktop="empty",progress="empty")],"Missing integration marker")
    after=read(replay/"result.json")
    require(after["checks"]==baseline["checks"] and after["trace"]==baseline["trace"],"Signal Garden state mismatch")
require(original==fingerprint(root/"examples/sample"),"Changed Signal Garden source")
run("addons","addons-test",*opts,"--out",out/"addons",*cap,*(["--x11-lab"] if a.x11_lab else []))
summary=read(out/"addons/summary.json")
report=dict(engine=version,addons=summary,sample=dict(diagnostics=0,checks=after["checks"],matching_samples=len(after["trace"]),marker=markers[0],
            original_unchanged=True,animation_differences=len(read(out/"phase4/diff.json")),deferred_origin=read(replay/"deferred.json")[0]["origin"],rgb_changed_pixels=diff))
(out/"report.json").write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding="utf-8")
print("PASS Signal Garden 7/7; 160 samples match. Addons:",summary["passed"],"/",summary["total"])
