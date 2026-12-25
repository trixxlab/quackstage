#!/usr/bin/env python3
"""Build the web site, in English and in French.

    python -m pip install -r website/requirements.txt
    python tools/build_site.py            # writes the site in .site/html
    python tools/build_site.py --serve    # and shows it on http://127.0.0.1:8000

The guides stay in docs/ (docs/fr/ in French) and are read from there: nothing is
written twice. This tool gathers them in .site/, sends their links to the right
page, and makes three pages: the installation (from the README), the tools (from
the skills) and the figures and limits (from the guides).
"""

from __future__ import annotations

import argparse
import functools
import html
import http.server
import json
import os
import posixpath
import re
import shutil
import subprocess
import sys
import unicodedata
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parents[1]
WEBSITE = ROOT / "website"
OUTPUT = ROOT / ".site"
REPOSITORY = "https://github.com/trixxlab/quackstage"
GUIDES = ("director-studio.md", "labo.md", "checkup.md", "bricks.md")
# What docs/ holds for the people who work on Quackstage itself.
INTERNAL = {
    "docs/README.md",
    "docs/async-export-design.md",
    "docs/roguelike-qualification.md",
    "docs/vfx-production-sources.md",
}
FRENCH = {"docs/feuille-de-route.md", "docs/idees.md"}
# The title of the section to copy from each README, and the pages of the two languages.
LANGUAGES = {
    "en": {"readme": "README.md", "install": "Install", "figures": "Measured", "limits": "Limits"},
    "fr": {
        "readme": "README.fr.md",
        "install": "Installer",
        "figures": "Mesuré",
        "limits": "Limites",
    },
}


def pages(language: str) -> dict[str, str]:
    """Each page of a language that comes from a file: {file in the repository: page}."""
    if language == "fr":
        found = {f"docs/fr/{name}": name for name in GUIDES}
        found.update({name: posixpath.basename(name) for name in FRENCH})
        return found
    found = {
        f"docs/{path.name}": path.name
        for path in sorted((ROOT / "docs").glob("*.md"))
        if f"docs/{path.name}" not in INTERNAL | FRENCH
    }
    found.update({"install.md": "install.md", "CHANGELOG.md": "changelog.md"})
    return found


def plain_anchor(anchor: str) -> str:
    """GitHub keeps the accents of a title in its address, the site does not."""
    text = unicodedata.normalize("NFKD", anchor)
    return "".join(letter for letter in text if not unicodedata.combining(letter))


def new_link(source: str, link: str, language: str) -> str:
    """Where a link of a file of the repository leads on the site."""
    if re.match(r"[a-z][a-z0-9+.-]*:", link):
        return link
    path, _, anchor = link.partition("#")
    anchor = f"#{plain_anchor(anchor)}" if anchor else ""
    if not path:
        return anchor
    target = posixpath.normpath(posixpath.join(posixpath.dirname(source), path))
    if not (ROOT / target).exists():
        raise SystemExit(f"{source}: {link} leads nowhere")
    if target == LANGUAGES[language]["readme"]:
        return "start.md" if anchor == f"#{LANGUAGES[language]['install'].lower()}" else "index.md"
    if target in pages(language):
        return pages(language)[target] + anchor
    if target.startswith("docs/images/") or target.startswith("docs/assets/"):
        return target.removeprefix("docs/")
    # A guide that exists in both languages is shown in the language of the reader.
    twin = target.replace("docs/", "docs/fr/")
    if language == "fr" and twin in pages("fr"):
        return pages("fr")[twin]
    other = "fr" if language == "en" else "en"
    if target in pages(other):
        page = pages(other)[target].removesuffix(".md")
        return ("fr/" if other == "fr" else "../") + f"{page}/{anchor}"
    kind = "tree" if (ROOT / target).is_dir() else "blob"
    return f"{REPOSITORY}/{kind}/main/{target}{anchor}"


def without_code(text: str) -> list[str]:
    """The text cut in pieces: words at the even places, code at the odd ones."""
    return re.split(r"(^ *```.*?^ *```|`[^`\n]+`)", text, flags=re.M | re.S)


def french_spaces(text: str) -> str:
    """Keep « : », « ? » and the quotation marks on the line of their word."""
    parts = without_code(text)
    for index in range(0, len(parts), 2):
        part = re.sub(r"(?<=[^\s|]) (?=[:;!?»](?:\W|$))", "\u00a0", parts[index], flags=re.M)
        parts[index] = part.replace("« ", "«\u00a0")
    return "".join(parts)


def moved(text: str, source: str, language: str) -> str:
    """The text of a file with the links of the site, code excepted."""
    parts = without_code(text)
    for index in range(0, len(parts), 2):
        part = re.sub(
            r"(\]\()([^)\s]+)(\))",
            lambda found: found[1] + new_link(source, found[2], language) + found[3],
            parts[index],
        )
        parts[index] = re.sub(
            r'(src=")([^"]+)(")',
            lambda found: found[1] + new_link(source, found[2], language) + found[3],
            part,
        )
    return "".join(parts)


def section(text: str, title: str) -> str:
    found = re.search(rf"^## {re.escape(title)}\n(.*?)(?=^## |\Z)", text, flags=re.M | re.S)
    if not found:
        raise SystemExit(f"No section {title}")
    return found[1].strip() + "\n"


def start_page(language: str) -> str:
    words = LANGUAGES[language]
    text = (ROOT / words["readme"]).read_text(encoding="utf-8")
    return f"# {words['install']}\n\n" + moved(
        section(text, words["install"]), words["readme"], language
    )


def guides(language: str) -> list[tuple[str, str, str]]:
    """The four guides: file, page and text."""
    folder = "docs/fr/" if language == "fr" else "docs/"
    return [
        (folder + name, name, (ROOT / folder / name).read_text(encoding="utf-8")) for name in GUIDES
    ]


def title_of(text: str) -> str:
    return re.match(r"# (.+)", text)[1].split(":")[0].strip()


def figures(language: str) -> str:
    """Every measure of the guides, with its table when it has one."""
    word = LANGUAGES[language]["figures"]
    made = []
    for source, page, text in guides(language):
        found = re.findall(rf"^({word} (?:.+\n)+(?:\n\|(?:.+\n)+)?)", text, flags=re.M)
        if found:
            made.append(
                f"### [{title_of(text)}]({page})\n\n" + moved("\n".join(found), source, language)
            )
    return "\n".join(made)


def limits(language: str) -> str:
    made = []
    for source, page, text in guides(language):
        if f"\n## {LANGUAGES[language]['limits']}\n" in text:
            part = section(text, LANGUAGES[language]["limits"])
            part = part.split(f"\n{LANGUAGES[language]['figures']} ")[0]  # Told above.
            made.append(f"### [{title_of(text)}]({page})\n\n" + moved(part, source, language))
    return "\n".join(made)


def skills() -> list[tuple[str, list[dict]]]:
    """The groups of tools, those of Quackstage first and the example last."""
    order = {"Lab": 0, "Checkup": 1, "Bricks": 2, "2D Roguelike": 9}
    names = {"Csg": "CSG", "Csharp": "C#", "Gridmap": "GridMap", "Lab": "The Labo"}
    names.update({"Testing Qa": "Tests", "Theme Ui": "Themes", "Vfx": "Visual effects"})
    names.update({"Checkup": "Checks", "2D Roguelike": "Example: a 2D arena game"})
    made = []
    for path in sorted((ROOT / "src/dcc_mcp_godot/skills").glob("*/tools.yaml")):
        title = re.search(r"^# (.+)", (path.parent / "SKILL.md").read_text("utf-8"), re.M)[1]
        made.append(
            (title.removeprefix("Godot "), yaml.safe_load(path.read_text("utf-8"))["tools"])
        )
    made.sort(key=lambda skill: (order.get(skill[0], 5), skill[0].lower()))
    return [(names.get(title, title), entries) for title, entries in made]


def tools(language: str) -> str:
    words = {
        "en": ("Tool", "What it does", "reads only", "can overwrite or delete"),
        "fr": ("Outil", "Ce qu'il fait (en anglais)", "lit seulement", "peut écraser ou supprimer"),
    }[language]
    made = []
    for title, entries in skills():
        made.append(f"## {title}\n\n| {words[0]} | {words[1]} |\n| --- | --- |")
        for tool in entries:
            text = html.escape(" ".join(tool["description"].split()), quote=False)
            text = re.sub(r"([|*_`])", r"\\\1", text)
            note = (
                words[2] if tool.get("read_only") else words[3] if tool.get("destructive") else ""
            )
            mark = f' <span class="q-note">{note}</span>' if note else ""
            made.append(f"| `{tool['name']}` | {text}{mark} |")
        made.append("")
    return "\n".join(made)


def gather(language: str) -> Path:
    """Write every Markdown page of a language in .site/<language>."""
    folder = OUTPUT / language
    shutil.rmtree(folder, ignore_errors=True)
    (folder / "assets").mkdir(parents=True)
    for source, page in pages(language).items():
        text = moved((ROOT / source).read_text(encoding="utf-8"), source, language)
        (folder / page).write_bytes(text.encode("utf-8"))
    (folder / "start.md").write_bytes(start_page(language).encode("utf-8"))
    count = sum(len(entries) for _, entries in skills())
    command = re.search(r"```bash\n\s*(.+)", start_page(language))[1]
    for path in (WEBSITE / language).glob("*.md"):
        text = path.read_text(encoding="utf-8")
        text = text.replace("{count}", str(count)).replace("{install}", command)
        for mark, make in (("figures", figures), ("limits", limits), ("tools", tools)):
            if f"<!-- {mark} -->" in text:
                text = text.replace(f"<!-- {mark} -->", make(language))
        (folder / path.name).write_bytes(text.encode("utf-8"))
    if language == "fr":
        for path in folder.glob("*.md"):
            path.write_bytes(french_spaces(path.read_text(encoding="utf-8")).encode("utf-8"))
    shutil.copytree(ROOT / "docs/images", folder / "images")
    for name in ("icon.svg", "icon-small.svg", "logo-light.svg", "logo-dark.svg", "social.png"):
        shutil.copy2(ROOT / "docs/assets" / name, folder / "assets" / name)
    shutil.copytree(WEBSITE / "assets", folder / "assets", dirs_exist_ok=True)
    return folder


def twins() -> set[str]:
    """The pages that both languages have: the language menu goes from one to the other."""
    return set.intersection(
        *({path.name for path in (OUTPUT / language).glob("*.md")} for language in LANGUAGES)
    )


def build() -> Path:
    for language in LANGUAGES:
        gather(language)
    both = sorted(name.removesuffix(".md") for name in twins())
    site = OUTPUT / "html"
    shutil.rmtree(site, ignore_errors=True)
    shutil.copytree(WEBSITE / "theme", OUTPUT / "theme", dirs_exist_ok=True)
    # English first: French goes in a folder of the English site.
    for language in LANGUAGES:
        settings = (WEBSITE / f"{language}.toml").read_text(encoding="utf-8")
        settings += (WEBSITE / "common.toml").read_text(encoding="utf-8")
        settings += f"extra.twins = {json.dumps(both)}\n"
        config = OUTPUT / f"{language}.toml"
        config.write_bytes(settings.encode("utf-8"))
        subprocess.run(
            [sys.executable, "-m", "zensical", "build", "--clean", "--strict", "-f", config.name],
            cwd=OUTPUT,
            check=True,
        )
    (site / ".nojekyll").touch()
    return site


def serve(site: Path) -> None:
    """Show the site under /quackstage/, as GitHub Pages does."""

    class Handler(http.server.SimpleHTTPRequestHandler):
        def translate_path(self, path: str) -> str:
            return super().translate_path(path.replace("/quackstage/", "/", 1))

        def log_message(self, *_: object) -> None:
            pass

    handler = functools.partial(Handler, directory=os.fspath(site))
    print("http://127.0.0.1:8000/quackstage/", flush=True)
    http.server.ThreadingHTTPServer(("127.0.0.1", 8000), handler).serve_forever()


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--serve", action="store_true", help="show the site once it is built")
    arguments = parser.parse_args()
    site = build()
    print(site)
    if arguments.serve:
        serve(site)


if __name__ == "__main__":
    main()
