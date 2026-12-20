"""CielKit Phase 4. Run with Python 3.9+."""
import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import sys
from datetime import datetime


parser = argparse.ArgumentParser()
parser.add_argument("command", choices=["doctor", "test", "capture"])
parser.add_argument("--project", type=Path, default=Path.cwd())
parser.add_argument("--profile", type=Path, help="JSON replay profile, required for test/capture")
parser.add_argument("--baseline", type=Path, help="Compare capture PNGs against an earlier run (requires Pillow)")
parser.add_argument("--trace", action="store_true", help="Trace the Signal Garden replay start")
parser.add_argument("--godot", default="godot")
parser.add_argument("--out", type=Path, default=None)
args = parser.parse_args()
root = args.project.resolve()
if Path(args.godot).is_file():
    args.godot = str(Path(args.godot).resolve())
if args.trace and (args.command == "doctor" or not (root / "cielkit/deferred_trace.gd").is_file()):
    parser.error("--trace needs test/capture and cielkit/deferred_trace.gd")
if not (root / "project.godot").is_file():
    parser.error("--project must contain project.godot")
out = (args.out or root.parent / "CielKit-runs").resolve() / datetime.now().strftime("%Y%m%d-%H%M%S-%f")
out.mkdir(parents=True)
env = dict(os.environ, CIEL_OUT=str(out), CIEL_REPLAY="0", CIEL_TRACE=str(int(args.trace)), CIEL_CAPTURE=str(int(args.command == "capture")))

def run(name, *options):
    proc = subprocess.run([args.godot, *options], cwd=root, env=env,
                          stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=150,
                          encoding="utf-8", errors="replace")
    (out / (name + ".log")).write_text(proc.stdout, encoding="utf-8")
    if proc.returncode or re.search(r"(?m)^(?:SCRIPT ERROR|ERROR):", proc.stdout):
        raise RuntimeError(f"{name} failed. See {out}")
    return proc.stdout

def inspect_sources(version):
    findings = []
    settings = (root / "project.godot").read_text(encoding="utf-8-sig")
    def setting(key):
        match = re.search(r"^" + re.escape(key) + r"\s*=\s*(.+)$", settings, re.M)
        return match.group(1).strip() if match else ""
    declared = re.findall(r'"(\d+\.\d+)"', setting("config/features"))
    if version.split(".")[:2] != (declared[0].split(".") if declared else []):
        findings.append("config/features differs from runtime: " + repr(declared))
    main_scene = setting("run/main_scene").strip('"')
    if main_scene.startswith("res://") and not (root / main_scene[6:]).is_file():
        findings.append("Missing main scene: " + main_scene)
    if not main_scene.startswith(("res://", "uid://")):
        findings.append("Invalid main scene: " + main_scene)
    seen = {}
    references = []
    count = 0
    for path in sorted(root.rglob("*")):
        relative = path.relative_to(root)
        if any(part.startswith(".") for part in relative.parts):
            continue
        if path.suffix not in {".tscn", ".tres", ".gd", ".uid", ".import", ".godot"}:
            continue
        count += 1
        source = path.read_text(encoding="utf-8-sig")
        for number, line in enumerate(source.splitlines(), 1):
            declares_uid = (path.suffix == ".uid" or
                            (path.suffix == ".import" and line.startswith("uid=")) or
                            line.startswith(("[gd_scene ", "[gd_resource ")))
            for uid in re.findall(r'uid://[a-z0-9]+', line):
                if declares_uid:
                    if uid in seen:
                        findings.append(f"{relative}:{number}: duplicate {uid} ({seen[uid]})")
                    seen[uid] = str(relative)
                elif not line.lstrip().startswith(("#", ";")):
                    references.append((str(relative), number, uid))
        for ref in re.findall(r'^(?:\[ext_resource |.*?preload\()[^\n]*?"res://([^"]+)"', source, re.M):
            if not (root / ref).is_file():
                findings.append(f"{relative}: missing {ref}")
    for relative, number, uid in references:
        if uid not in seen:
            findings.append(f"{relative}:{number}: no text declaration for {uid}")
    report = {"checked_files": count, "text_uid_declarations": len(seen),
              "text_uid_references": len(references), "engine": version, "config_features": declared,
              "main_scene": main_scene, "stretch_aspect": setting("window/stretch/aspect").strip('"'),
              "export_presets_present": (root / "export_presets.cfg").is_file(), "findings": findings}
    (out / "doctor.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
    if findings:
        raise ValueError("\n".join(findings))

def main():
    if args.baseline and args.command != "capture":
        raise ValueError("--baseline requires capture")
    version = run("version", "--version").strip()
    if not version.startswith("4.7.2."):
        raise ValueError(f"Godot 4.7.2 required for this project. Found {version}")
    if args.command == "doctor":
        inspect_sources(version)
    if args.command != "doctor":
        if not args.profile:
            raise ValueError("--profile is required for replay")
        profile = json.loads(args.profile.read_text(encoding="utf-8-sig"))
        script = profile["script"]
        frames = profile["capture_ticks"]
        if not script.startswith("res://") or not (root / script[6:]).is_file():
            raise ValueError("Profile script missing from project: " + script)
        if not frames or any(type(n) is not int or n < 1 for n in frames) or len(set(frames)) != len(frames):
            raise ValueError("capture_ticks must contain unique positive integers")
        env["CIEL_TICKS"] = json.dumps(frames)
    run("import", "--headless", "--import")
    if args.command == "doctor":
        run("startup", "--headless", "--quit-after", "10")
        print("PASS: import and startup", version, out)
        return
    flags = ["--headless"] if args.command == "test" else [
        "--audio-driver", "Dummy", "--write-movie", str(out / "replay.avi")]
    log = run("replay", *flags, "--fixed-fps", "60", "--script", script)
    # Tracer tickets and replay summaries share the historical CIEL_RESULT prefix.
    entries = [json.loads(x.split(" ", 1)[1]) for x in log.splitlines() if x.startswith("CIEL_RESULT ")]
    summaries = [entry for entry in entries if isinstance(entry, dict) and "checks" in entry]
    if len(summaries) != 1:
        raise RuntimeError("Expected exactly one replay summary")
    result = summaries[0]
    tickets = [entry for entry in entries if isinstance(entry, dict) and "origin" in entry and "id" in entry]
    if tickets:
        (out / "deferred.json").write_text(json.dumps(tickets, indent=2), encoding="utf-8")
    if args.trace and not any(t.get("method") == "start" and t.get("status") == "returned"
                              and t["origin"].get("source") == script and t["origin"].get("line", 0) > 0
                              for t in tickets):
        raise RuntimeError("Missing successful Signal Garden start trace")
    result["godot"] = version
    (out / "result.json").write_text(json.dumps(result), encoding="utf-8")
    if not isinstance(result.get("checks"), dict) or not result["checks"] or not all(
            value is True for value in result["checks"].values()):
        raise ValueError("Replay reported missing or failed checks")
    if args.command == "capture":
        for name in ["replay.avi", *[f"tick_{n:03}.png" for n in frames]]:
            if (out / name).stat().st_size < 100:
                raise RuntimeError(f"Incomplete capture: {name}")
        if args.baseline:
            from PIL import Image, ImageChops
            changed = {}
            for current in sorted(out.glob("tick_*.png")):
                with Image.open(current) as a, Image.open(args.baseline / current.name) as b:
                    if a.size != b.size:
                        raise ValueError(f"Image dimensions differ: {current.name}")
                    diff = ImageChops.difference(a.convert("RGB"), b.convert("RGB"))
                    diff.save(out / ("diff_" + current.name))
                    mask = diff.convert("L", (1, 1, 1, 0))
                    changed[current.name] = a.width * a.height - mask.histogram()[0]
            (out / "difference.json").write_text(json.dumps(changed), encoding="utf-8")
    print(result["checks"], out)

if __name__ == "__main__":
    try:
        main()
    except (KeyError, TypeError, ImportError, ValueError, RuntimeError, OSError, subprocess.TimeoutExpired) as exc:
        sys.exit(f"{exc} ({out})")
