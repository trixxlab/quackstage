"""Compare complete Godot Director sessions by marker. Offline, no required dependencies."""

import argparse
import hashlib
import html
import json
import math
import sys
from pathlib import Path


def check(ok, reason):
    if not ok:
        raise ValueError(reason)


def number(n):
    return type(n) in (float, int) and math.isfinite(n) and n >= 0


def read(path):
    path = Path(path)
    check(0 < path.stat().st_size <= 16_777_216, "empty or oversized evidence")
    raw = path.read_bytes()
    item = json.loads(raw)
    check(isinstance(item, dict), "expected an object")
    item["_sha"] = hashlib.sha256(raw).hexdigest()
    return item


def join(pages):
    """Reject partial reads, live mutations and overlapping report offsets."""
    check(pages, "missing session")
    doc = dict(pages[0])
    check(doc.get("schema") == "director.session.v1", "unknown session schema")
    keys = (
        "schema",
        "columns",
        "markers",
        "status",
        "scenario",
        "engine",
        "renderer",
        "display",
        "device",
        "source",
    )
    rows = []
    for i, page in enumerate(pages):
        check(all(page.get(k) == doc.get(k) for k in keys), "session identity changed mid-read")
        check(page.get("offset") == len(rows), "non-contiguous page")
        check(isinstance(page["rows"], list) and page["rows"], "missing frames")
        rows.extend(page["rows"])
        check(page["next"] == (-1 if i + 1 == len(pages) else len(rows)), "incomplete pagination")
    status = doc["status"]
    check(status["state"] in ("complete", "stopped"), "session still running")
    check(
        not status.get("clock_discontinuities") and not status.get("markers_dropped"),
        "clock discontinuity or dropped marker",
    )
    check(status["count"] == len(rows) and 2 <= len(rows) <= 1200, "frame count mismatch")
    columns = doc["columns"]
    check(isinstance(columns, list) and len(set(columns)) == len(columns), "ambiguous columns")
    times = []
    previous = -1
    for row in rows:
        check(isinstance(row, list) and len(row) == len(columns), "incomplete frame")
        check(all(number(v) for v in row), "invalid sample")
        frame = dict(zip(columns, row))
        check(frame["frame"] > previous and frame["frame_ms"] > 0, "duplicate or invalid frame")
        previous = frame["frame"]
        times.append(frame["frame_ms"])
    doc["times"] = times
    doc["rows"] = rows
    return doc


def stats(times, budget):
    ordered = sorted(times)
    n = len(times)
    run = worst = 0
    for v in times:
        run = run + 1 if v > budget else 0
        worst = max(run, worst)
    data = {
        "frames": n,
        "fps": n * 1000 / sum(times),
        "over_pct": 100 * sum(t > budget for t in times) / n,
        "longest_run": worst,
        "max_ms": max(times),
    }
    for q in (50, 95, 99):
        data[f"p{q}_ms"] = ordered[math.ceil(q * n / 100) - 1]
    return {k: round(v, 4) for k, v in data.items()}


def summarize(doc, budget):
    markers = doc["markers"]
    times = doc["times"]
    check(isinstance(markers, list) and 0 < len(markers) <= 64, "missing or excessive markers")
    check(markers[0]["offset"] == 0, "missing initial marker")
    result = []
    for i, mark in enumerate(markers):
        a = mark["offset"]
        b = markers[i + 1]["offset"] if i + 1 < len(markers) else len(times)
        label = mark["label"]
        check(isinstance(label, str) and 0 < len(label) <= 200, "invalid label")
        check(
            type(a) is int and type(b) is int and 0 <= a < b <= len(times),
            "empty or invalid segment",
        )
        group = times[a:b]
        entry = {"label": label, "offset": a, **stats(group, budget)}
        peak = a + group.index(max(group))
        entry["peak"] = dict(zip(doc["columns"], doc["rows"][peak]))
        result.append(entry)
    return result


def compare(current, baseline=None, budget=1000 / 60, regression=10.0, ceiling=None):
    check(number(budget) and budget > 0 and number(regression), "invalid threshold")
    check(ceiling is None or (number(ceiling) and ceiling > 0), "invalid ceiling")
    doc = join(current)
    report = {
        "schema": "director.comparison.v1",
        "inputs": [p["_sha"] for p in current],
        "budget_ms": budget,
        "max_regression_pct": regression,
        "ceiling_ms": ceiling,
        "scenario": doc.get("scenario", ""),
        "display": doc["display"],
        "engine": doc["engine"],
        "segments": summarize(doc, budget),
        "violations": [],
    }
    if baseline:
        old = join(baseline)
        for k in ("engine", "renderer", "display", "device", "scenario", "source", "columns"):
            check(old.get(k) == doc.get(k), f"incompatible {k}")
        report["baseline"] = [p["_sha"] for p in baseline]
        parts = summarize(old, budget)
        check(len(parts) == len(report["segments"]), "segment count changed")
        for i, part in enumerate(parts):
            item = report["segments"][i]
            check(item["label"] == part["label"], "marker order changed")
            check(item["frames"] == part["frames"], "different sample count")
            check(part["p95_ms"] > 0, "invalid baseline")
            delta = (item["p95_ms"] / part["p95_ms"] - 1) * 100
            item["p95_change_pct"] = round(delta, 3)
            item["baseline_p95_ms"] = part["p95_ms"]
            if delta > regression:
                report["violations"].append({"index": i, "reason": "regression"})
    for i, item in enumerate(report["segments"]):
        if ceiling is not None and item["p95_ms"] > ceiling:
            report["violations"].append({"index": i, "reason": "ceiling"})
    report["ok"] = not report["violations"]
    return report


def visual(path_a, path_b):
    """Optional unscaled RGB comparison. Composite transparent pixels on black and white."""
    from PIL import Image, ImageChops, ImageStat

    def load(path):
        with Image.open(path, formats=["PNG"]) as im:
            check(im.width * im.height <= 12_000_000, "image exceeds pixel limit")
            im.load()
            return im.convert("RGBA")

    a, b = load(path_a), load(path_b)
    check(a.size == b.size, "dimensions changed")

    def channel_delta(bg):
        def flatten(im):
            canvas = Image.new("RGB", im.size, bg)
            canvas.paste(im, mask=im.getchannel("A"))
            return canvas

        return ImageChops.difference(flatten(a), flatten(b))

    diff = ImageChops.lighter(channel_delta("white"), channel_delta("black"))
    red, green, blue = diff.split()
    mask = ImageChops.lighter(red, ImageChops.lighter(green, blue))
    touched = sum(mask.histogram()[1:])
    return {
        "size": list(a.size),
        "changed_pixels": touched,
        "bounds": mask.getbbox(),
        "mae": round(sum(ImageStat.Stat(diff).mean) / 3, 5),
    }


def page(report):
    sections = []
    for i, item in enumerate(report["segments"]):
        label = html.escape(item["label"])
        p = item["p95_ms"]
        ratio = min(100, 50 * p / report["budget_ms"])
        bad = any(v["index"] == i for v in report["violations"])
        delta = f"{item['p95_change_pct']:+.1f}%" if "p95_change_pct" in item else "—"
        sections.append(f"""<tr><th>{label}<td>{item["frames"]}<td>{item["fps"]:.1f}
<td>{p:.2f}<td>{item["p99_ms"]:.2f}<td>{item["max_ms"]:.2f}
<td>{item["over_pct"]:.1f}%<td>{item["longest_run"]}<td>{delta}
<td class="{"red" if bad else ""}"><i style="width:{ratio:.3f}%"></i>
<td>{"FAIL" if bad else "PASS"}</tr>""")
    return f"""<!doctype html><meta charset="utf-8"><title>Director · Report</title>
<style>body{{margin:6%;color:#e2ecfe;background:#111b29;font:16px system-ui}}
table{{width:100%;border-collapse:collapse}}td,th{{padding:14px 6px;text-align:right;
border-bottom:1px solid #485472}}th:first-child{{text-align:left}}i{{display:block;
height:10px;background:#51eed9;border-radius:4px}}.red i{{background:#ff636e}}
td:nth-last-child(2){{width:20%;background:linear-gradient(to right,transparent 49.5%,
#f3db7b 49.5%,#f3db7b 50%,transparent 50%)}}</style>
<h1>Director &nbsp; / &nbsp; {html.escape(str(report["scenario"]))}</h1>
<p>{html.escape(str(report["engine"]))} · {html.escape(str(report["display"]))}
· Frame intervals in ms · Target {report["budget_ms"]:.2f} ms</p>
<table><tr><th>Marker<th>Frames<th>FPS<th>p95<th>p99<th>Max<th>Over<th>Streak
<th>Δ p95<th>p95 vs target<th>Gate</tr>{"".join(sections)}</table>
<p>Streak counts consecutive over-budget frames. Gates use the configured p95 thresholds.</p>
<pre>{html.escape(json.dumps(report.get("images", []), indent=2))}</pre>"""


def main(argv=None):
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("session", nargs="+", type=Path)
    cli.add_argument("--baseline", type=Path, action="append")
    cli.add_argument("--budget", type=float, default=1000 / 60)
    cli.add_argument("--max-regression", type=float, default=10)
    cli.add_argument("--ceiling", type=float)
    cli.add_argument("--png", nargs=2, action="append", type=Path)
    cli.add_argument("--max-mae", type=float)
    cli.add_argument("--json", type=Path)
    cli.add_argument("--html", type=Path)
    args = cli.parse_args(argv)
    try:
        protected = args.session + (args.baseline or []) + sum(args.png or [], [])
        outputs = [x.resolve() for x in (args.html, args.json) if x]
        check(
            len(set(outputs)) == len(outputs)
            and not set(outputs).intersection(p.resolve() for p in protected),
            "output collides with input or another output",
        )
        if args.max_mae is not None:
            check(args.png and number(args.max_mae), "MAE threshold needs image pairs")
        report = compare(
            [read(p) for p in args.session],
            [read(p) for p in args.baseline or []],
            args.budget,
            args.max_regression,
            args.ceiling,
        )
        report["images"] = []
        for i, (before, after) in enumerate(args.png or []):
            result = visual(before, after)
            result["input"] = before.name
            result["candidate"] = after.name
            report["images"].append(result)
            if args.max_mae is not None and result["mae"] > args.max_mae:
                report["violations"].append({"image": i, "index": -1, "reason": "mae"})
                report["ok"] = False
        content = json.dumps(report, indent=2, ensure_ascii=False, allow_nan=False)
        if args.json:
            args.json.write_text(content, encoding="utf-8")
        else:
            print(content)
        if args.html:
            args.html.write_text(page(report), encoding="utf-8")
        return 0 if report["ok"] else 1
    except (
        OSError,
        ValueError,
        TypeError,
        KeyError,
        IndexError,
        ImportError,
        ArithmeticError,
        RecursionError,
        AttributeError,
    ) as exc:
        print(f"not measured: {exc}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
