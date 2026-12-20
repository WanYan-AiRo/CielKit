"""Optional end-to-end test. Run ONLY in a disposable Xorg dummy session, see README."""
import ctypes as c
import json
import os
from pathlib import Path

import re
import subprocess as sp
import sys
import time

from PIL import Image

def cmd(*args):
    return sp.check_output(args,text=True).strip()

if os.environ.get("CIEL_DISPOSABLE_X11") != "YES" or "DUMMY0 connected primary 1280x720+0+0" not in cmd("xrandr") or "1" != cmd("xrandr","--listmonitors").splitlines()[0].split()[-1]:
    sys.exit("Requires an isolated 1280x720 X11 dummy test session.")
exe,game,out = [Path(x).resolve() for x in sys.argv[1:4]]
if not cmd(str(exe),"--version").startswith("4.7.2.stable.official.") or 'config/name="desktop_test_' not in (game/"project.godot").read_text():
    sys.exit("Expected disposable project and Godot 4.7.2")
out.mkdir(exist_ok=False,parents=True)
results = []
def check(name,ok,detail=""):
    results.append(dict(name=name,ok=bool(ok),detail=str(detail)))
    print("PASS" if ok else "FAIL",name,detail,flush=True)
    (out/"x11.json").write_text(json.dumps(results,ensure_ascii=False,indent=2),encoding="utf-8")

# The receiver is an independent process with a native window.
def hits():
    return [line for line in (out/"receiver.log").read_text().splitlines() if line.startswith("HIT ")]
def wait(t):
    time.sleep(t)
x=c.CDLL("libX11.so.6")
xt=c.CDLL("libXtst.so.6")
x.XOpenDisplay.restype=c.c_void_p
d=c.c_void_p(x.XOpenDisplay(None))
def move(px,py):
    xt.XTestFakeMotionEvent(d,0,px,py,0)
    x.XSync(d,0)
    wait(.08)
def click(px,py):
    move(px,py)
    for pressed in (1,0):
        xt.XTestFakeButtonEvent(d,1,pressed,0)
        x.XSync(d,0)
        wait(.09)
    wait(.23)
def find():
    # Query only our mapped client. Enumerating the whole tree races panel tooltips.
    s=cmd("xwininfo","-id",wid)
    return (wid, int(re.search(r"Absolute upper-left X:\s*(-?\d+)",s)[1]),
            int(re.search(r"Absolute upper-left Y:\s*(-?\d+)",s)[1]))
def button(px,py):
    _,a,b=find()
    click(px+a,py+b)
def prop(key):
    return cmd("xprop","-id",wid,key)
def capture(name):
    file=out/(name+".png")
    wait(.18)
    sp.run(["import","-window","root",str(file)],check=True,timeout=10)
    with Image.open(file) as im:
        return im.convert("RGB")
def logtext():
    return (out/"demo.log").read_text(encoding="utf-8",errors="replace")
def launch():
    global proc,wid
    with (out/"demo.log").open('ab') as log:
        proc=sp.Popen([str(exe),"--path",str(game),"--display-driver","x11","--audio-driver","Dummy"],stdout=log,stderr=sp.STDOUT)
    wait(1.8)
    for _ in range(40):
        for ident in re.findall(r"0x[0-9a-fA-F]+",cmd("xprop","-root","_NET_CLIENT_LIST")):
            title=sp.run(["xprop","-id",ident,"_NET_WM_NAME"],capture_output=True,text=True)
            if title.returncode==0 and 'CielKit Desktop Lab' in title.stdout:
                wid=ident
                return
        wait(.1)
    raise RuntimeError("Demo window not mapped")
def stop():
    button(646,271)
    proc.wait(timeout=6)

proc=None
with (out/"receiver.log").open('wb') as log:
    background=sp.Popen([str(exe),"--path",str(game),"--display-driver","x11","--audio-driver","Dummy","--script","res://tests/receiver.gd"],stdout=log,stderr=sp.STDOUT)
try:
    wait(1.7)
    move(1200,125)
    launch()
    _,a,b=find()
    check("パネル39pxと下余白12pxを避けて中央配置",(a,b)==(260,343),(a,b))
    check("枠なしで外枠の厚みがゼロ",prop("_NET_FRAME_EXTENTS").endswith("0, 0, 0, 0"),prop("_NET_FRAME_EXTENTS"))
    check("最前面指定がWMに反映","_NET_WM_STATE_ABOVE" in prop("_NET_WM_STATE"),prop("_NET_WM_STATE"))
    initial=capture("01-desktop")
    button(464,119)
    opaque=capture("02-opaque")
    x0,y0=a+3,b+3
    pick=lambda im: im.getpixel((x0,y0))
    check("背景透明を切ると隅の合成色が変わる",pick(initial)!=pick(opaque),[pick(initial),pick(opaque)])
    button(464,119)
    trans=capture("03-transparent")
    check("背景透明を戻すと元の色に復帰",pick(initial)==pick(trans) and pick(initial)!=pick(opaque),pick(trans))
    button(642,118)
    check("最前面解除がWMに反映","_NET_WM_STATE_ABOVE" not in prop("_NET_WM_STATE"),prop("_NET_WM_STATE"))
    button(642,118)
    button(286,118)
    wait(.6)
    box=[int(n) for n in re.findall(r'\d+',prop("_NET_FRAME_EXTENTS").split('=')[-1])]
    check("枠ありに変更してタイトルバー追加",len(box)==4 and box[2]>0,box)
    check("装飾込みの下端が作業領域内",len(box)==4 and find()[2]+326+box[3]==681-12,find())
    button(286,118)
    wait(.7)
    check("枠なしに戻して位置復元",find()[1:]==(260,343),find())
    button(100,145)
    check("通常時は背面アプリに届かない",not hits(),hits())
    button(644,177)
    button(100,145)
    check("透過時は不透明な猫の上でも背面アプリに届く",len(hits())==1,hits())
    capture("04-pass")
    move(565,365)
    wait(1.5)
    button(100,145)
    check("フォーカスがなくても上端のホバーで復帰",len(hits())==1 and "RECOVER hover" in logtext(),hits())
    button(644,177)
    button(100,145)
    wait(10.4)
    button(100,145)
    check("背面クリック後10秒で自動復帰",len(hits())==2 and "RECOVER timeout" in logtext(),hits())
    button(644,177)
    escape=x.XKeysymToKeycode(d,0xff1b)
    for down in (1,0):
        xt.XTestFakeKeyEvent(d,escape,down,0)
        x.XSync(d,0)
        wait(.14)
    button(100,145)
    check("フォーカス中はEscで透過を解除",len(hits())==2 and "RECOVER escape" in logtext(),hits())
    button(464,272)
    wait(.6)
    check("トレイ非対応時は最小化しプロセス存続","Iconic" in prop("WM_STATE") and proc.poll() is None and 'indicator=false' in logtext(),prop("WM_STATE"))
    capture("05-minimized")
    click(300,700)
    wait(.6)
    check("タスクバーからクリックで復帰","Normal" in prop("WM_STATE") and find()[1:]==(260,343),prop("WM_STATE"))
    button(466,173)
    check("余白を24pxに変更",find()[1:]==(260,331),find())
    sp.run(["xrandr","--output","DUMMY0","--mode","1024x768"],check=True)
    wait(1.6)
    check("実行中の解像度変更を検出して再配置",find()[1:]==(132,379),find())
    sp.run(["xrandr","--output","DUMMY0","--mode","1280x720"],check=True)
    wait(1)
    sp.run(["xrandr","--addmode","DUMMY1","1024x768"],check=True)
    sp.run(["xrandr","--output","DUMMY1","--mode","1024x768","--right-of","DUMMY0"],check=True)
    wait(1.5)
    check("第2仮想モニターの追加を検出","count=2" in logtext(),cmd("xrandr","--listmonitors"))
    button(287,175)
    wait(.9)
    check("新しい仮想画面を選択し下端へ移動",find()[1:]==(1412,418),find())
    capture("06-two-screens")
    button(286,272)
    check("デモの保存ボタンから記録","SAVE ok" in logtext())
    sp.run(["xrandr","--output","DUMMY1","--off"],check=True)
    wait(1.6)
    check("第2仮想モニターを切断すると主画面へ戻る",find()[1:]==(260,331),find())
    stop()
    launch()
    check("再起動で保存した余白と不在画面の代替配置を復元","START ok" in logtext() and find()[1:]==(260,331),find())
    stop()
    check("終了ボタンから正常終了し実行エラーなし",proc.returncode==0 and "ERROR:" not in logtext())
finally:
    if proc and proc.poll() is None:
        proc.terminate()
        proc.wait(timeout=5)
    background.terminate()
    background.wait(timeout=5)
    x.XCloseDisplay(d)
print(sum(r["ok"] for r in results),"/",len(results))
if len(results)!=24 or not all(r["ok"] for r in results): sys.exit(1)
