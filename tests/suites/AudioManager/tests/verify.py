"""Run isolated Godot 4.7.2 audio checks. Only the Python standard library is needed."""
import argparse
import json
import os
from pathlib import Path
import platform
import shutil
import subprocess
import tempfile
import uuid
import wave

ROOT = Path(__file__).resolve().parents[1]
CASES = {
    'mix': 'buses defaults invalid_levels invalid_play pcm_tone same_track pcm_half pcm_mute pcm_se_only pcm_zero fade_in crossfade pcm_overlap reverse interrupt fade_out se_limit se_reuse stop_all loop record coexist cleanup',
    'save': 'empty save schema',
    'load': 'restart backup corrupt',
    'demo': 'demo_buttons demo_settings demo_stop'
}
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--godot', default='godot')
parser.add_argument('--out', type=Path, required=True, help='New folder outside project')
args = parser.parse_args()
exe = shutil.which(args.godot)
if not exe:
    raise SystemExit('Godot not found')
exe = str(Path(exe).resolve())
version = subprocess.check_output([exe, '--version'], encoding='utf-8', timeout=15).strip()
if not version.startswith('4.7.2.stable.official.'):
    raise SystemExit('Expected official Godot 4.7.2 stable. Found ' + version)
out = args.out.resolve()
if out == ROOT or ROOT in out.parents:
    raise SystemExit('Use a new folder outside the project.')
out.mkdir(parents=True, exist_ok=False)
results = []
errors = []
with tempfile.TemporaryDirectory() as td:
    tmp = Path(td)
    project = tmp / 'audio lab'
    project.mkdir()
    for name in ['addons', 'demo', 'tests']:
        shutil.copytree(ROOT / name, project / name)
    game = 'audio_test_' + uuid.uuid4().hex
    cfg = (ROOT / 'project.godot').read_text(encoding='utf-8')
    (project / 'project.godot').write_text(cfg.replace('CielKit Audio Lab', game), encoding='utf-8')
    env = dict(os.environ, XDG_DATA_HOME=str(tmp / 'data'), XDG_CONFIG_HOME=str(tmp / 'config'),
               XDG_CACHE_HOME=str(tmp / 'cache'), APPDATA=str(tmp / 'appdata'),
               LOCALAPPDATA=str(tmp / 'localappdata'))
    for phase, expected in CASES.items():
        cmd = [exe, '--headless', '--audio-driver', 'Dummy', '--max-fps', '100', '--path',
               str(project), '--script', 'res://tests/check.gd', '--', phase]
        run = subprocess.run(cmd, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                             timeout=60, encoding='utf-8', errors='replace')
        (out / (phase + '.log')).write_text(run.stdout, encoding='utf-8')
        rows = [json.loads(line[6:]) for line in run.stdout.splitlines() if line.startswith('CHECK ')]
        results.extend(rows)
        ok = (run.returncode == 0 and 'ERROR:' not in run.stdout and 'leaked' not in run.stdout
              and 'AUDIO Dummy ' in run.stdout and [r['test'] for r in rows] == expected.split()
              and all(r['pass'] is True for r in rows)
              and ('DONE %d failed=0' % len(rows)) in run.stdout)
        if not ok:
            errors.append(phase)
            print(run.stdout)
        print(phase, sum(r['pass'] is True for r in rows), '/', len(expected.split()), flush=True)
    wav = project / 'preview.wav'
    if wav.exists():
        with wave.open(str(wav), 'rb') as stream:
            if stream.getnchannels() != 2 or stream.getsampwidth() != 2 or stream.getnframes() < 3 * stream.getframerate():
                errors.append('WAV format')
        shutil.copyfile(wav, out / 'preview.wav')
    else:
        errors.append('Missing WAV')
count = sum(len(s.split()) for s in CASES.values())
summary = dict(engine=version, platform=platform.system(), arch=platform.machine(), python=platform.python_version(),
               driver='Dummy', expected=count, passed=sum(r['pass'] is True for r in results),
               errors=errors, results=results)
(out / 'results.json').write_text(json.dumps(summary, ensure_ascii=False, indent=2), encoding='utf-8')
if errors:
    raise SystemExit('Failed: ' + ', '.join(errors))
print(version, str(summary['passed']) + '/' + str(count), 'PASS')
