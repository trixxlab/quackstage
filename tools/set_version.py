"""Change the version everywhere it is written, or check that every place agrees.

python tools/set_version.py 1.1.0
python tools/set_version.py --check 1.1.0 --notes notes.md
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
NUMBER = r"\d+\.\d+\.\d+"
# In each file, every match is replaced, and there must be at least one.
PLACES = {
    "pyproject.toml": rf'(?m)^(version = "){NUMBER}(")',
    "src/dcc_mcp_godot/__version__.py": rf'(__version__ = "){NUMBER}(")',
    "src/dcc_mcp_godot/godot_addon/addons/dcc_mcp_godot/plugin.cfg": (
        rf'(?m)^(version="){NUMBER}(")'
    ),
}
WHEEL = rf"(releases/download/v){NUMBER}(/dcc_mcp_godot-){NUMBER}(-py3-none-any\.whl)"
DOCUMENTS = ("README.md", "README.fr.md", "install.md")


def set_version(root: Path, version: str) -> list[str]:
    """Write the version in every place and return the files that changed."""
    changed = []
    for name in (*PLACES, *DOCUMENTS):
        path = root / name
        before = path.read_text(encoding="utf-8")
        if name in PLACES:
            after, count = re.subn(PLACES[name], rf"\g<1>{version}\g<2>", before)
        else:
            after, count = re.subn(WHEEL, rf"\g<1>{version}\g<2>{version}\g<3>", before)
        if count == 0:
            raise ValueError(f"No version found in {name}")
        if after != before:
            path.write_text(after, encoding="utf-8", newline="\n")
            changed.append(name)
    return changed


def disagreements(root: Path, version: str) -> list[str]:
    """Return the files that do not carry this version."""
    wrong = []
    for name in (*PLACES, *DOCUMENTS):
        text = (root / name).read_text(encoding="utf-8")
        found = [m.group(0) for m in re.finditer(PLACES.get(name, WHEEL), text)]
        numbers = {number for match in found for number in re.findall(NUMBER, match)}
        if numbers != {version}:
            wrong.append(name)
    return wrong


def notes(root: Path, version: str) -> str:
    """Return the part of the changelog about this version."""
    text = (root / "CHANGELOG.md").read_text(encoding="utf-8")
    match = re.search(rf"(?ms)^## {re.escape(version)}\b[^\n]*\n(.*?)(?=^## |\Z)", text)
    return match.group(1).strip() + "\n" if match else ""


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("version")
    parser.add_argument("--check", action="store_true", help="change nothing")
    parser.add_argument("--notes", type=Path, help="write the changelog of this version here")
    options = parser.parse_args(argv)
    if re.fullmatch(NUMBER, options.version) is None:
        parser.error("the version must look like 1.2.3")
    if not options.check:
        print("\n".join(set_version(ROOT, options.version)) or "Nothing to change")
    problems = [f"{name}: another version" for name in disagreements(ROOT, options.version)]
    text = notes(ROOT, options.version)
    if not text:
        problems.append(f"CHANGELOG.md: no section for {options.version}")
    if options.notes and text:
        options.notes.write_text(text, encoding="utf-8", newline="\n")
    print("\n".join(problems), file=sys.stderr)
    return 1 if problems else 0


if __name__ == "__main__":
    raise SystemExit(main())
