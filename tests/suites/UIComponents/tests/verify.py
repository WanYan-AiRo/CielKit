"""Run in a disposable copy. Never opens or writes your normal demo saves."""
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

ROOT = Path(__file__).resolve().parents[1]
PHASES = {"edit": (39, "編集・試聴・保存"), "restart": (8, "再起動・入力検証"),
          "recover": (3, "1世代破損"), "blocked": (4, "両世代破損")}
SHOTS = ["01-settings", "02-conflict", "03-edited", "04-demo"]

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--godot", default="godot", help="Godot 4.7.2 official editor binary")
    parser.add_argument("--out", type=Path, required=True, help="New results directory")
    parser.add_argument("--capture", action="store_true", help="Use a desktop display for edit and record four images")
    args = parser.parse_args()
    exe = shutil.which(args.godot)
    if not exe:
        sys.exit("Godot executable not found")
    exe = str(Path(exe).resolve())
    version = subprocess.check_output([exe, "--version"], text=True, timeout=20).strip()
    if not version.startswith("4.7.2.stable.official."):
        sys.exit("Expected 4.7.2.stable.official, got " + version)
    out = args.out.resolve()
    out.mkdir(parents=True, exist_ok=False)
    results = []
    faults = []
    with tempfile.TemporaryDirectory(prefix="ciel_ui_") as temp:
        work = Path(temp)
        game = work / "game"
        game.mkdir()
        for folder in ["addons", "demo"]:
            shutil.copytree(ROOT / folder, game / folder,
                            ignore=shutil.ignore_patterns("*.uid", "*.import", ".godot"))
        (game / "tests").mkdir()
        shutil.copy2(ROOT / "tests/check.gd", game / "tests/check.gd")
        tag = "ui_test_" + uuid.uuid4().hex
        config = (ROOT / "project.godot").read_text(encoding="utf-8")
        config = config.replace('config/name="CielKit Settings Lab"', f'config/name="{tag}"')
        if f'config/name="{tag}"' not in config or "custom_user_dir" in config:
            sys.exit("Unexpected project settings. Aborting for save isolation.")
        (game / "project.godot").write_text(config, encoding="utf-8")
        env = dict(os.environ, CIEL_TEST_ID=tag, CIEL_CAPTURE_DIR="")
        for name in ("XDG_DATA_HOME", "XDG_CONFIG_HOME", "XDG_CACHE_HOME", "APPDATA", "LOCALAPPDATA"):
            d = work / name
            d.mkdir()
            env[name] = str(d)
        def run(label, args, capture=False):
            proc = subprocess.run([exe, "--path", str(game), *args], cwd=game,
                                  env=dict(env, CIEL_CAPTURE_DIR=str(out) if capture else ""),
                                  timeout=120, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                  text=True, encoding="utf-8", errors="replace")
            log = re.sub(r"\x1b\[[0-9;]*m", "", proc.stdout)
            (out / (label + ".log")).write_text(log, encoding="utf-8")
            if proc.returncode or re.search(r"ERROR:|SCRIPT ERROR|leaked at exit", log):
                faults.append(f"{label} (exit={proc.returncode}, check log)")
            return log
        run("import", ["--headless", "--import"])
        # Boot the unmodified entry scene once, then test the same scene from GDScript.
        run("boot", ["--headless", "--quit-after", "6"])
        for phase, (expected, group) in PHASES.items():
            render = args.capture and phase == "edit"
            flags = ["--audio-driver", "Dummy"] if render else ["--headless"]
            log = run(phase, [*flags, "--script", "res://tests/check.gd", "--", phase], render)
            rows = [json.loads(line[6:]) for line in log.splitlines() if line.startswith("CHECK ")]
            if len(rows) != expected or len({r["name"] for r in rows}) != expected:
                faults.append(f"{phase} expected {expected} checks, got {len(rows)}")
            results.extend(dict(row, group=group) for row in rows)
            print(phase, sum(r["ok"] for r in rows), "/", expected)
            if faults or not all(r["ok"] for r in rows):
                break
        if args.capture:
            for shot in SHOTS:
                path = out / (shot + ".png")
                if not path.is_file() or path.read_bytes()[:8] != b"\x89PNG\r\n\x1a\n":
                    faults.append("Missing screenshot " + shot)
    passed = sum(r["ok"] for r in results)
    total = sum(count for count, _ in PHASES.values())
    info = {"engine": version, "platform": platform.system(), "arch": platform.machine(),
            "python": platform.python_version(), "capture": args.capture,
            "passed": passed, "failed": len(results)-passed, "not_run": total-len(results),
            "faults": faults, "results": results}
    (out / "result.json").write_text(json.dumps(info, ensure_ascii=False, indent=2), encoding="utf-8")
    lines = ["# 設定画面の検証結果", "", f"Godot {version} / {platform.system()} {platform.machine()} / Python {platform.python_version()}",
             "", "編集時のみ描画あり。残りはヘッドレス。" if args.capture else "全工程ヘッドレス。",
             "音声はDummy、入力は合成イベント。実機の聴感や物理デバイスは対象外。",
             "", f"全{total}件中 合格{passed}件、不合格{len(results)-passed}件、未実施{total-len(results)}件。",
             "", *faults, "", "| No. | 分類 | 項目 | 判定 |", "|---:|---|---|---|"]
    for i, row in enumerate(results, 1):
        lines.append(f'| {i} | {row["group"]} | {row["name"]} | {"合格" if row["ok"] else "不合格"} |')
    (out / "検証結果.md").write_text("\n".join(lines)+"\n", encoding="utf-8")
    if faults or passed != total:
        print(faults, file=sys.stderr)
        sys.exit(1)
    print(f"PASS {passed}/{total}")

if __name__ == "__main__":
    main()
