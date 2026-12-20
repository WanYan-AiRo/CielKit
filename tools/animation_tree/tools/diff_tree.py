"""Compare two cielkit.state-machine/1 JSON snapshots. Python 3.9+."""
import argparse
import json
from pathlib import Path
import sys

LABELS = {"node": "ノード", "transition": "遷移", "parameter": "パラメータ",
          "setting": "マシン設定", "position": "経路に影響し得る座標", "order": "遷移順"}
MISSING = object()


def change(kind, path, old, new, field=""):
    row = {"kind": kind, "path": path, "field": field}
    if old is not MISSING:
        row["before"] = old
    if new is not MISSING:
        row["after"] = new
    row["op"] = "add" if old is MISSING else "remove" if new is MISSING else "change"
    return row


def fields(kind, path, a, b, field=""):
    if type(a) is type(b) and a == b:
        return
    if isinstance(a, dict) and isinstance(b, dict):
        for key in sorted(a.keys() | b.keys()):
            name = f"{field}.{key}" if field else key
            yield from fields(kind, path, a.get(key, MISSING), b.get(key, MISSING), name)
    elif isinstance(a, list) and isinstance(b, list) and len(a) == len(b):
        for i, (old, new) in enumerate(zip(a, b)):
            yield from fields(kind, path, old, new, f"{field}[{i}]")
    else:
        yield change(kind, path, a, b, field)


def graph(a, b, prefix=""):
    yield from fields("setting", prefix.rstrip("/") or ".", a["settings"], b["settings"])
    left, right = a["nodes"], b["nodes"]
    for name in sorted(left.keys() | right.keys()):
        path = prefix + name
        if name not in left or name not in right:
            yield change("node", path, left.get(name, MISSING), right.get(name, MISSING))
            continue
        old, new = left[name], right[name]
        if old["position"] != new["position"]:
            yield change("position", path, old["position"], new["position"])
        if old["type"] != new["type"]:
            yield change("node", path, old, new, "type")
        elif old["type"] == "AnimationNodeStateMachine":
            yield from graph(old, new, path + "/")
        else:
            for key in sorted((old.keys() | new.keys()) - {"position"}):
                yield from fields("node", path, old.get(key, MISSING), new.get(key, MISSING), key)

    for origin in sorted(a["transitions"].keys() | b["transitions"].keys()):
        outgoing_a = a["transitions"].get(origin, {})
        outgoing_b = b["transitions"].get(origin, {})
        for target in sorted(outgoing_a.keys() | outgoing_b.keys()):
            path = f"{prefix}{origin} → {prefix}{target}"
            yield from fields("transition", path, outgoing_a.get(target, MISSING),
                              outgoing_b.get(target, MISSING))
        # New and removed edges already have their own entries.
        shared = outgoing_a.keys() & outgoing_b.keys()
        order_a = [t for t in a["outgoing_order"].get(origin, []) if t in shared]
        order_b = [t for t in b["outgoing_order"].get(origin, []) if t in shared]
        if order_a != order_b:
            yield change("order", prefix + origin, order_a, order_b)


def compare(a, b):
    for doc in (a, b):
        if not isinstance(doc, dict) or doc.get("schema") != "cielkit.state-machine/1":
            raise ValueError("Unsupported snapshot schema")
    if ("parameters" in a) != ("parameters" in b):
        raise ValueError("Compare two scenes or two resources. A standalone machine lacks tree parameters.")
    rows = list(graph(a["machine"], b["machine"]))
    old, new = a.get("parameters", {}), b.get("parameters", {})
    for key in sorted(old.keys() | new.keys()):
        rows.extend(fields("parameter", key, old.get(key, MISSING), new.get(key, MISSING)))
    return rows


def display(value):
    if isinstance(value, dict) and "type" in value:
        return value["type"] + (" / " + value["animation"] if "animation" in value else "")
    if isinstance(value, dict) and "advance_mode" in value:
        return f'{value["advance_mode"]}, condition={value["advance_condition"]!r}, priority={value["priority"]}'
    return json.dumps(value, ensure_ascii=False)


def render(rows):
    lines = []
    for kind, label in LABELS.items():
        group = [r for r in rows if r["kind"] == kind]
        if not group:
            continue
        lines.append(f"【{label}】{len(group)}件")
        for row in group:
            symbol = {"add": "+", "remove": "-", "change": "~"}[row["op"]]
            key = row["path"] + (" / " + row["field"] if row["field"] else "")
            values = [display(row[k]) for k in ("before", "after") if k in row]
            lines.append(f"  {symbol} {key}    " + " → ".join(values))
    return "\n".join(lines) if lines else "差分なし"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("before", type=Path)
    parser.add_argument("after", type=Path)
    parser.add_argument("--json", action="store_true", help="Emit machine-readable changes")
    parser.add_argument("--check", action="store_true", help="Exit 1 on differences")
    args = parser.parse_args()
    try:
        rows = compare(*(json.loads(path.read_text(encoding="utf-8-sig")) for path in (args.before, args.after)))
        print(json.dumps(rows, indent=2, ensure_ascii=False) if args.json else render(rows))
    except (OSError, ValueError, KeyError, TypeError, AttributeError) as error:
        parser.error(str(error))
    return int(args.check and bool(rows))


if __name__ == "__main__":
    sys.exit(main())
