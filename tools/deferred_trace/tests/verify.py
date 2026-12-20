"""Reproduce intentional failures and verify attribution under Godot 4.7.2."""
import argparse
import json
from pathlib import Path
import re
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]


def check(predicate, detail):
    if not predicate:
        raise RuntimeError(detail)


def run(godot, case, expected, out):
    cmd = [godot, "--headless", "--language", "en", "--path", str(ROOT),
           "--script", f"res://demo/{case}.gd"]
    proc = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                          timeout=20, encoding="utf-8", errors="replace")
    log = proc.stdout
    (out / f"{case}.log").write_text(log, encoding="utf-8")
    check(proc.returncode == 0, log)
    # Godot exits with zero even for our intentional runtime errors.
    actual = re.findall(r"^(SCRIPT ERROR|ERROR|WARNING):", log, re.MULTILINE)
    check([actual.count(k) for k in ("SCRIPT ERROR", "ERROR", "WARNING")] == expected, log)
    return log


def records(log, count):
    def collect(prefix):
        data = [json.loads(s[len(prefix):]) for s in log.splitlines() if s.startswith(prefix)]
        check([row["id"] for row in data] == list(range(1, count + 1)), prefix + log)
        return {row["id"]: row for row in data}
    queued = collect("CIEL_QUEUE ")
    done = collect("CIEL_RESULT ")
    for index, job in queued.items():
        check(all(done[index][k] == value for k, value in job.items()), str(job))
        origin = job["origin"]
        source = ROOT / origin["source"].removeprefix("res://")
        lines = source.read_text(encoding="utf-8").splitlines()
        check("Trace.defer(" in lines[origin["line"] - 1], str(job))
        check(f'[Ciel #{index}' in log, str(job))
    return done


def frame(script, line, function):
    return {"source": f"res://demo/{script}.gd", "line": line, "function": function}


def verify(godot, out):
    version = subprocess.check_output([godot, "--version"], encoding="utf-8", timeout=15).strip()
    check(version.startswith("4.7.2."), version)
    checks = []

    def passed(test, label):
        check(test, label)
        checks.append(label)

    base = run(godot, "baseline", [2, 1, 0], out)
    passed(base.count("[0] update_slot (res://demo/worker.gd:5)") == 2
           and "menu.gd:" not in base and "baseline.gd:" not in base and "CIEL_" not in base,
           "Native Object and Callable deferred errors have the same target-only frame")
    log = run(godot, "traced", [2, 1, 0], out)
    main = records(log, 4)
    passed(main[1]["status"] == "returned" and main[1]["origin"] == frame("traced", 8, "_init")
           and base.count("Slot 0 = ready") == log.count("Slot 0 = ready") == 1,
           "Normal callback executed exactly once")
    passed(main[2]["origin"] == frame("menu", 9, "submit_traced")
           and main[3]["origin"] == frame("traced", 10, "_init"),
           "Two different source files and registration lines distinguished")
    passed(all(main[n]["status"] == "error_logged" and len(main[n]["issues"]) == 1
               and main[n]["issues"][0]["frames"][0] == frame("worker", 5, "update_slot")
               and main[n]["issues"][0]["type"] == 2 for n in (2, 3))
           and main[2]["issues"][0]["message"] == main[3]["issues"][0]["message"],
           "Identical runtime errors paired to their respective tickets")
    passed(main[4]["origin"] == frame("traced", 11, "_init")
           and main[4]["issues"][0]["frames"][0] == frame("worker", 8, "validate")
           and main[4]["issues"][0]["message"] == "Missing animation: Dash",
           "push_error paired to the script frame")
    log = run(godot, "edge_cases", [2, 4, 1], out)
    edge = records(log, 8)
    passed(edge[1]["parent"] == 0 and edge[1]["status"] == "returned" and edge[8]["parent"] == 1
           and edge[8]["origin"] == frame("edge_cases", 22, "schedule_child")
           and edge[8]["issues"][0]["frames"][0] == frame("worker", 5, "update_slot"),
           "Nested queue preserves parent and immediate origin")
    passed(edge[2]["status"] == "skipped_invalid_target" and not edge[2]["issues"],
           "Freed target skipped")
    passed(edge[3]["status"] == "warning_logged" and edge[3]["issues"][0]["type"] == 1,
           "Warning remains distinct")
    passed([i["message"] for i in edge[4]["issues"]] == ["First diagnostic", "Second diagnostic"],
           "Multiple errors under one registration")
    passed(edge[5]["status"] == "error_logged" and "Expected 1 argument" in edge[5]["issues"][0]["message"],
           "Argument mismatch is visible")
    passed("Background error, outside scope" in log and "Untraced error, outside scope" in log
           and not edge[6]["issues"] and "outside scope" not in json.dumps(edge),
           "Untraced callback and worker thread excluded")
    passed(edge[7]["status"] == "returned" and log.count("Slot 0 = ready") == 1,
           "Later argument-list mutation did not change the queued call")
    log = run(godot, "boundary", [2, 1, 0], out)
    boundary = records(log, 4)
    passed(boundary[1]["origin"] == boundary[2]["origin"] == frame("boundary", 8, "_init")
           and boundary[1]["status"] == "returned" and boundary[2]["status"] == "error_logged",
           "Repeated registration on one line distinguished by ID")
    passed("After await, outside scope" in log and "outside scope" not in json.dumps(boundary)
           and boundary[3]["status"] == "returned" and boundary[4]["parent"] == 0
           and boundary[4]["origin"] == frame("boundary", 14, "resume_later")
           and boundary[4]["status"] == "error_logged",
           "Continuation after await outside scope, new registration starts a new chain")
    summary = {"engine": version, "checks_passed": len(checks), "checks": checks,
               "runs": {"traced": main, "edge_cases": edge, "boundary": boundary}}
    (out / "records.json").write_text(json.dumps(summary, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    report = [version] + [f"PASS  {s}" for s in checks] + [f"{len(checks)} checks passed"]
    (out / "verification.txt").write_text("\n".join(report) + "\n", encoding="utf-8")
    print("\n".join(report))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("godot", nargs="?", default="godot")
    parser.add_argument("--out", type=Path, help="New directory to retain logs")
    args = parser.parse_args()
    if args.out:
        args.out.mkdir(parents=True, exist_ok=False)
        verify(args.godot, args.out)
    else:
        with tempfile.TemporaryDirectory() as temp:
            verify(args.godot, Path(temp))
