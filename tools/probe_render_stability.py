"""Measure the bundled 3D fixture in a temporary project on the selected Godot driver."""

import argparse
import shutil
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default="godot", help="Path to a Godot 4 executable")
    parser.add_argument("--out", required=True, help="New directory for all measurements")
    parser.add_argument(
        "--renderer",
        default="gl_compatibility",
        choices=["forward_plus", "gl_compatibility", "mobile"],
    )
    parser.add_argument("--repeat", type=int, default=3, choices=range(2, 11))
    parser.add_argument("--frames", type=int, default=120)
    parser.add_argument("--warmup", type=int, default=30)
    parser.add_argument("--max-diff", type=float, default=0.01)
    parser.add_argument("--max-spread-pct", type=float)
    parser.add_argument("--max-p95-ms", type=float)
    parser.add_argument("--min-fps", type=float, default=0)
    args = parser.parse_args(argv)
    sys.path.insert(0, str(ROOT / "src"))
    from dcc_mcp_godot import benchmark

    with tempfile.TemporaryDirectory(prefix="quackstage-render-") as work:
        project = Path(work)
        scene = ROOT / "tests" / "godot_project" / "preview_probe.tscn"
        shutil.copyfile(scene, project / scene.name)
        (project / "project.godot").write_text(
            'config_version=5\n[application]\nconfig/name="Quackstage render test"\n'
            "[display]\nwindow/size/viewport_width=960\nwindow/size/viewport_height=540\n"
            f'[rendering]\nrenderer/rendering_method="{args.renderer}"\n',
            encoding="utf-8",
        )
        flags = ["--project", str(project), "--scene", "res://" + scene.name]
        for key, value in vars(args).items():
            if value is not None:
                flags.extend(("--" + key.replace("_", "-"), str(value)))
        return benchmark.main(flags)


if __name__ == "__main__":
    raise SystemExit(main())
