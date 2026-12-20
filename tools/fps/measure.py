"""Capture SunEngin console line arrival times on Linux or Windows. Python 3.9+, standard library."""
import argparse
import csv
from datetime import datetime
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import threading
import time

FPS = re.compile(r"^Project FPS: (\d+) \(([\d.]+) mspf\)")
SOFTWARE = re.compile(r"llvmpipe|softpipe|swiftshader|GDI Generic|Microsoft Basic|WARP|Software Rasterizer", re.I)
CHECKS = {"spawn", "first", "second", "third", "fourth", "stopped", "released"}
FLAGS = ["--display-driver", "windows" if sys.platform == "win32" else "x11", "--rendering-method", "gl_compatibility", "--rendering-driver", "opengl3",
         "--audio-driver", "Dummy", "--windowed", "--resolution", "800x480", "--disable-vsync", "--max-fps", "60"]


def save(path, data):
    path.write_text(json.dumps(data, indent=2, ensure_ascii=False), encoding="utf-8")


def hardware():
    if sys.platform != "win32":
        return {"os": sys.platform}
    ps = """
    $ErrorActionPreference = 'Stop'
    [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)
    $info = @{
      os = Get-CimInstance Win32_OperatingSystem | Select-Object Caption,Version,BuildNumber
      cpu = Get-CimInstance Win32_Processor | Select-Object Name
      gpu = @(Get-CimInstance Win32_VideoController | Select-Object Name,DriverVersion,CurrentRefreshRate,CurrentHorizontalResolution,CurrentVerticalResolution)
      power = (powercfg /getactivescheme | Out-String).Trim()
    }
    ConvertTo-Json -InputObject $info -Depth 4
    """
    try:
        p = subprocess.run(["powershell.exe", "-NoProfile", "-NonInteractive", "-Command", ps],
                           capture_output=True, timeout=25, check=True)
        return json.loads(p.stdout.decode("utf-8-sig"))
    except (OSError, ValueError, subprocess.SubprocessError) as err:
        return {"collection_error": str(err)}


def capture(exe, directory, mode):
    replay = mode == "replay"
    cmd = [str(exe), *FLAGS,
           "--print-fps" if mode == "standard" else "--print-fps-from-start"]
    if not replay:
        cmd += ["--quit-after", "305"]
    env = dict(os.environ, CIEL_REPLAY=str(int(replay)), NO_COLOR="1")
    ready, length = False, 0
    directory.mkdir()
    samples, errors, warnings = [], [], []
    device, checks = "", {}
    timed_out = threading.Event()
    with (directory / "console.log").open("w", encoding="utf-8") as log:
        start = time.perf_counter()
        with subprocess.Popen(cmd, cwd=directory, env=env, stdout=subprocess.PIPE,
                              stderr=subprocess.STDOUT, encoding="utf-8", errors="replace") as proc:
            def expire():
                if proc.poll() is None:
                    timed_out.set()
                    proc.kill()
            timer = threading.Timer(90, expire)
            timer.start()
            try:
                for line in proc.stdout:
                    elapsed = round(time.perf_counter() - start, 5)
                    log.write(f"{elapsed:.5f}s {line}")
                    log.flush()
                    clean = re.sub(r"\x1b\[[0-9;]*m", "", line).strip()
                    if clean == "SIGNAL_GARDEN_READY":
                        ready = True
                    match = FPS.match(clean)
                    if match:
                        samples.append({"seconds": elapsed, "fps": int(match[1]), "mspf": float(match[2])})
                    if "OpenGL API " in clean and "Using Device:" in clean:
                        device = clean
                    if re.search(r"\bERROR:", clean):
                        errors.append(clean)
                    if "WARNING:" in clean:
                        warnings.append(clean)
                    if clean.startswith("CIEL_RESULT "):
                        try:
                            result = json.loads(clean[len("CIEL_RESULT "):])
                            checks = result["checks"]
                            length = len(result["trace"])
                            save(directory / "replay.json", result)
                        except (ValueError, KeyError, TypeError):
                            errors.append("Invalid CIEL_RESULT")
                status = proc.wait()
            finally:
                timer.cancel()
    result = dict(command=cmd, mode=mode, exit_code=status, duration_s=round(time.perf_counter()-start, 5),
                  timed_out=timed_out.is_set(), device=device, samples=samples, errors=errors,
                  warnings=warnings, replay_checks=checks, sample_started=ready, trace_length=length)
    result["run_ok"] = bool(ready and not status and not result["timed_out"] and not errors and samples and device
                            and (not replay or (length == 160 and set(checks) == CHECKS and all(v is True for v in checks.values()))))
    save(directory / "summary.json", result)
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("platform", choices=["linux","windows"])
    parser.add_argument("--exe", type=Path, required=True, help="SunEngin template with sibling SunEngin.pck")
    parser.add_argument("--out", type=Path, required=True, help="Fresh output directory outside CielKit")
    parser.add_argument("--note", default="", help="Other workloads, foreground/window and driver settings")
    args = parser.parse_args()
    if args.platform != ("windows" if sys.platform == "win32" else sys.platform):
        parser.error("Use the command for this OS")
    exe = args.exe.resolve()
    pack = exe.with_suffix(".pck")
    if not exe.is_file() or not pack.is_file():
        parser.error("EXE or PCK is missing.")
    out = args.out.resolve()
    if out.is_relative_to(Path(__file__).resolve().parents[2]):
        parser.error("Choose an output directory outside CielKit")
    out.mkdir(parents=True)
    hashes = {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in (exe, pack)}
    save(out / "environment.json", dict(local_time=datetime.now().astimezone().isoformat(), note=args.note,
                                        hashes=hashes, machine=hardware(), python=sys.version))
    runs = []
    with (out / "samples.csv").open("w", newline="", encoding="utf-8-sig") as f:
        writer = csv.writer(f)
        writer.writerow(["run", "sample", "seconds_from_launch", "fps", "mspf"])
        for index, mode in enumerate(("early", "standard", "standard", "early", "replay"), 1):
            label = f"{index:02}-{mode}"
            print(label, flush=True)
            run = capture(exe, out / label, mode)
            runs.append(run)
            for n, s in enumerate(run["samples"], 1):
                writer.writerow([label, n, s["seconds"], s["fps"], s["mspf"]])
            f.flush()
            if not run["run_ok"]:
                break
    complete = len(runs) == 5 and all(r["run_ok"] for r in runs)
    deltas = []
    if complete:
        first = [r["samples"][0]["seconds"] for r in runs]
        deltas = [round(first[1]-first[0], 5), round(first[2]-first[3], 5)]
    devices = sorted({r["device"] for r in runs})
    software = any(SOFTWARE.search(d) for d in devices)
    # The OS adapter list alone cannot establish which GPU rendered the game.
    summary = dict(runs_completed=len(runs), all_runs_ok=complete, first_standard_minus_early_s=deltas,
                   earlier_in_both_pairs=bool(deltas and min(deltas) > 0),
                   devices=devices, software_renderer_detected=software,
                   manual_check="Match the OpenGL device in every run to the physical adapter and driver in environment.json.")
    save(out / "comparison.json", summary)
    print(json.dumps(summary, indent=2, ensure_ascii=False))
    print(out)
    physical_required = args.platform == "windows"
    return 0 if (complete and summary["earlier_in_both_pairs"] and len(devices) == 1
                 and not (physical_required and software)) else 1


if __name__ == "__main__":
    sys.exit(main())
