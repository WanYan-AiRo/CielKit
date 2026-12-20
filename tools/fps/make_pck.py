"""Pack only the six public Signal Garden files for SunEngin."""
import argparse
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

here = Path(__file__).resolve().parent
sample = here.parents[1] / "examples/sample"
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--sample", action="store_true", required=True)
parser.add_argument("editor")
parser.add_argument("output_directory", type=Path)
args = parser.parse_args()
editor = shutil.which(args.editor)
if not editor or not subprocess.check_output([editor, "--version"], text=True).strip().startswith("4.7.2.stable.official."):
    parser.error("Use official Godot 4.7.2")
target = args.output_directory.resolve() / "SunEngin.pck"
if target.is_relative_to(here.parents[1]):
    parser.error("Choose an output directory outside CielKit")
files = ["project.godot", "Garden.tscn", "West.tscn", "East.tscn", "garden.gd", "scenario.gd"]
with tempfile.TemporaryDirectory() as tmp:
    folder = Path(tmp)
    for name in files:
        source = sample / name
        if source.is_symlink() or not source.is_file():
            parser.error("Missing or linked input " + name)
        shutil.copyfile(source, folder / name)
    cache = ".godot/global_script_class_cache.cfg"
    (folder/".godot").mkdir(exist_ok=True)
    (folder/cache).write_text("list=[]\n", encoding="utf-8")
    files.append(cache)
    dest = folder / "pack.pck"
    subprocess.run([editor, "--headless", "--path", tmp, "--script", str(here/"make_pack.gd"), "--", str(dest), *files],
                   timeout=90, check=True, env=dict(os.environ, CIEL_REPLAY="0"))
    if dest.stat().st_size <= 0:
        parser.error("PCK creation failed")
    target.parent.mkdir(parents=True, exist_ok=True)
    try:
        with target.open("xb") as out, dest.open("rb") as inp:
            shutil.copyfileobj(inp, out)
    except FileExistsError:
        parser.error("Refusing to replace " + str(target))
print(target)
