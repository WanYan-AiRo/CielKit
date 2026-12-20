"""Materialize each fixture with the single shared runtime. No edits to game projects."""
import argparse, json, os, shutil, subprocess, sys, tempfile, uuid, platform
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
GAME=ROOT/"game"
parser=argparse.ArgumentParser()
parser.add_argument("--godot",default="godot")
parser.add_argument("--out",type=Path,required=True)
parser.add_argument("--capture",action="store_true")
parser.add_argument("--x11-lab",action="store_true",help="Only on a disposable Xorg dummy desktop")
parser.add_argument("--only",choices=["SaveManager","AudioManager","InputHelper","UIComponents","DesktopResident","integration"])
args=parser.parse_args()
exe=shutil.which(args.godot)
if not exe: sys.exit("Godot not found")
exe=str(Path(exe).resolve())
version=subprocess.check_output([exe,"--version"],text=True,timeout=20).strip()
if not version.startswith("4.7.2.stable.official."): sys.exit("Use official Godot 4.7.2")
out=args.out.resolve()
if out.is_relative_to(GAME) or out.is_relative_to(ROOT/"tests"): sys.exit("Choose output outside game/ and tests/")
if args.x11_lab and os.environ.get("CIEL_DISPOSABLE_X11")!="YES": sys.exit("Disposable Xorg session required")
out.mkdir(parents=True,exist_ok=False)
summary=[]
ignore=shutil.ignore_patterns(".godot","*.import","*.uid","__pycache__")
def run(cmd,folder,label,env):
    p=subprocess.run(cmd,cwd=folder,env=env,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,encoding="utf-8",errors="replace",timeout=480)
    (out/(label+".log")).write_text(p.stdout,encoding="utf-8")
    if p.returncode or 'SCRIPT ERROR:' in p.stdout or 'ERROR:' in p.stdout or "leaked at exit" in p.stdout:
        raise RuntimeError(label+" failed: "+p.stdout[-700:])
    return p.stdout
def add(name,n,count):
    if count!=n: raise RuntimeError(f"{name}: expected {n}, got {count}")
    summary.append({"suite":name,"total":n,"passed":count,"failed":n-count})
    print(name,count,"/",n,flush=True)

def suite(tmp,name,expected,mods,flags):
    if args.only and args.only!=name: return
    folder=tmp/name
    shutil.copytree(ROOT/"tests/suites"/name,folder,ignore=ignore)
    for mod in mods.split():
        addon="ciel_"+mod
        shutil.copytree(GAME/"addons"/addon,folder/"addons"/addon,ignore=ignore)
    if name in ("UIComponents","AudioManager"):shutil.copy2(GAME/"demo/sounds.gd",folder/"demo")
    if name=="SaveManager":shutil.copy2(GAME/"demo/player_schema.gd",folder/"demo")
    if name=="InputHelper":shutil.copy2(ROOT/"tools/common/run.py",folder/"tests/cielkit.py")
    dest=out/name
    run([sys.executable,"-X","utf8","tests/verify.py","--godot",exe,"--out",str(dest),*flags],folder,name,dict(os.environ,PYTHONDONTWRITEBYTECODE="1"))
    report=json.loads((dest/("result.json" if name=="UIComponents" else "results.json")).read_text(encoding="utf-8"))
    if report.get("failed",0) or report.get("errors",[]) or report.get("faults",[]) or report.get("engine")!=version: raise RuntimeError(name)
    add(name,expected,report["passed"])

def integrated(tmp):
    if args.only and args.only!="integration":return
    work=tmp/"combined"
    shutil.copytree(GAME,work,ignore=ignore)
    shutil.copy2(ROOT/"tests/integration.gd",work/"integration.gd")
    tag="kit_test_"+uuid.uuid4().hex
    cfg=work/"project.godot"
    src=cfg.read_text(encoding="utf-8")
    if 'config/name="CielKit v3 Lab"' not in src or "custom_user_dir" in src:raise ValueError("Isolation guard")
    cfg.write_text(src.replace('config/name="CielKit v3 Lab"',f'config/name="{tag}"'),encoding="utf-8")
    env=dict(os.environ,CIEL_KIT_TEST=tag)
    for k in ("XDG_DATA_HOME","XDG_CONFIG_HOME","XDG_CACHE_HOME","APPDATA","LOCALAPPDATA"):
        (tmp/k).mkdir()
        env[k]=str(tmp/k)
    cmd=[exe,"--path",str(work)]
    run(cmd+["--headless","--import"],work,"import",env)
    run(cmd+["--headless","--quit-after","6"],work,"startup",env)
    reports=[]
    for phase in ["write","restart","damage"]:
        render=args.capture and phase=="write"
        flags=["--audio-driver","Dummy"] if render else ["--headless"]
        env["KIT_CAPTURE"]=str(out) if render else ""
        log=run(cmd+flags+["--script","res://integration.gd","--",phase],work,phase,env)
        rows=[json.loads(line[6:]) for line in log.splitlines() if line.startswith("CHECK ")]
        if len(rows)!={"write":16,"restart":5,"damage":3}[phase] or any(row["ok"] is not True for row in rows):raise RuntimeError(phase)
        reports+=rows
    if args.capture and not (out/"integrated.png").is_file(): raise RuntimeError("missing capture")
    (out/"integration.json").write_text(json.dumps(reports,ensure_ascii=False,indent=2),encoding="utf-8")
    add("integration",24,len(set(r["name"] for r in reports)))
with tempfile.TemporaryDirectory(prefix="ciel v3 ") as t:
    tmp=Path(t)
    cap=["--capture"] if args.capture else []
    suite(tmp,"SaveManager",26,"save",[])
    suite(tmp,"AudioManager",32,"save audio",[])
    suite(tmp,"InputHelper",56 if cap else 54,"save input",cap)
    suite(tmp,"UIComponents",54,"save audio input ui",cap)
    suite(tmp,"DesktopResident",54 if args.x11_lab else 30,"save resident",["--x11-lab"] if args.x11_lab else [])
    integrated(tmp)
total=sum(r["total"] for r in summary)
report=dict(engine=version,platform=platform.system(),python=platform.python_version(),capture=args.capture,x11_lab=args.x11_lab,suites=summary,total=total,passed=total,failed=0)
(out/"summary.json").write_text(json.dumps(report,indent=2),encoding="utf-8")
print(f"PASS {total}/{total}")
