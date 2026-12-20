"""Verify the startup FPS option against Godot 4.7.2 (stock) or SunEngin (fork)."""
import argparse
import json
import os
import re
import subprocess
import shutil
import tempfile
from pathlib import Path

here = Path(__file__).resolve().parent
parser = argparse.ArgumentParser()
parser.add_argument("binary", type=Path)
parser.add_argument("variant", choices=["stock", "fork"])
parser.add_argument("--out", type=Path, required=True)
args = parser.parse_args()
exe = str(args.binary.resolve())
args.out.mkdir(parents=True, exist_ok=True)
def invoke(name, flags):
    proc = subprocess.run([exe, *flags], text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=25, env=dict(os.environ, NO_COLOR="1"))
    (args.out / (name + ".log")).write_text(proc.stdout, encoding="utf-8")
    if proc.returncode or re.search(r"(?m)^(?:SCRIPT ERROR|ERROR):", proc.stdout):
        raise SystemExit(f"{name}: failed, see log")
    return proc.stdout

fork = args.variant == "fork"
rows = {}
version = invoke("version", ["--version"]).strip()
assert version.startswith("4.7.2.")
temp = tempfile.TemporaryDirectory()
pack = here / "probe.pck"
if ".official." in version:
    project_args = ["--main-pack", str(pack)]
else:
    # Templates built with path overrides disabled use a sibling pack.
    dest = Path(temp.name) / ("probe.exe" if os.name == "nt" else "probe")
    shutil.copy2(exe, dest)
    shutil.copy2(pack, dest.with_suffix(".pck"))
    exe = str(dest)
    project_args = []
help_text = invoke("help", ["--help"])
assert ("--print-fps-from-start" in help_text) == fork
for name, switches, frames, minimum, maximum in [
        ("short_default", [], 155, 0, 0),
        ("short_standard", ["--print-fps"], 155, 0, 0),
        ("long_standard", ["--print-fps"], 305, 1, 3),
        *(([("short_opt_in", ["--print-fps-from-start"], 155, 2, 3)] if fork else []))]:
    output = invoke(name, ["--headless", *project_args, "--max-fps", "60", "--quit-after", str(frames), *switches])
    values = re.findall(r"(?m)^Project FPS: (\d+) \(([^\n]+) mspf\)", output)
    assert minimum <= len(values) <= maximum, (name, values)
    rows[name] = values
print(json.dumps({"version":version, "variant":args.variant, "samples":rows}, indent=2))
