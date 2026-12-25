"""The web site: its links, its two languages and its sounds. Zensical is not needed."""

from __future__ import annotations

import importlib.util
import json
import re
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
WEBSITE = ROOT / "website"

yaml = pytest.importorskip("yaml")
spec = importlib.util.spec_from_file_location("build_site", ROOT / "tools/build_site.py")
build_site = importlib.util.module_from_spec(spec)
spec.loader.exec_module(build_site)


@pytest.fixture(scope="module")
def gathered(tmp_path_factory):
    build_site.OUTPUT = tmp_path_factory.mktemp("site")
    return {language: build_site.gather(language) for language in build_site.LANGUAGES}


def links(text: str) -> list[str]:
    words = "".join(build_site.without_code(text)[::2])
    return re.findall(r"\]\(([^)\s]+)\)", words) + re.findall(r'src="([^"]+)"', words)


def home(language: str) -> dict:
    front = (WEBSITE / language / "index.md").read_text(encoding="utf-8").split("---\n")[1]
    return yaml.safe_load(front)["home"]


@pytest.mark.parametrize("language", ["en", "fr"])
def test_every_link_leads_to_a_page_or_a_picture(gathered, language):
    folder = gathered[language]
    lost = []
    for page in folder.glob("*.md"):
        for link in links(page.read_text(encoding="utf-8")):
            path = link.partition("#")[0]
            if not path or re.match(r"https?:|mailto:", link):
                continue
            if path.endswith("/"):  # A page of the other language.
                other, start = ("en", "../") if language == "fr" else ("fr", "fr/")
                assert path.startswith(start), f"{page.name}: {link}"
                target = gathered[other] / f"{path.removeprefix(start).strip('/')}.md"
            else:
                target = folder / path
            if not target.is_file():
                lost.append(f"{page.name}: {link}")
    assert not lost


@pytest.mark.parametrize("language", ["en", "fr"])
def test_marks_are_replaced(gathered, language):
    for page in gathered[language].glob("*.md"):
        text = "".join(build_site.without_code(page.read_text(encoding="utf-8"))[::2])
        assert not re.search(r"<!-- (tools|figures|limits) -->|\{count\}|\{install\}", text), page
    count = sum(len(entries) for _, entries in build_site.skills())
    assert str(count) in (gathered[language] / "tools.md").read_text(encoding="utf-8")
    index = (gathered[language] / "index.md").read_text(encoding="utf-8")
    assert re.search(r"```bash\npython -m pip install \S+\n```", index)


@pytest.mark.parametrize("language", ["en", "fr"])
def test_figures_and_limits_come_from_the_guides(gathered, language):
    text = (gathered[language] / "limits.md").read_text(encoding="utf-8")
    word = build_site.LANGUAGES[language]["figures"]
    measured = re.findall(rf"^{word} .+", text, flags=re.M)
    assert len(measured) >= 4
    assert len(measured) == len(set(measured))


@pytest.mark.parametrize("name", build_site.GUIDES)
def test_french_guide_follows_the_english_one(name):
    english = (ROOT / "docs" / name).read_text(encoding="utf-8")
    french = (ROOT / "docs/fr" / name).read_text(encoding="utf-8")

    def shape(text: str) -> list[int]:
        return [len(found) for found in re.findall(r"^(#+) ", text, flags=re.M)]

    def code(text: str) -> int:
        return len(re.findall(r"^ *```\w", text, flags=re.M))

    assert shape(french) == shape(english)
    assert code(french) == code(english)
    assert french.count("\n| ---") == english.count("\n| ---")


def test_home_pages_say_the_same_things():
    def shape(value):
        if isinstance(value, dict):
            return {key: shape(entry) for key, entry in value.items()}
        return [shape(entry) for entry in value] if isinstance(value, list) else None

    english, french = home("en"), home("fr")
    assert shape(english) == shape(french)
    for key in ("sounds", "musics"):
        assert [one["id"] for one in english[key]] == [one["id"] for one in french[key]]


@pytest.mark.parametrize("language", ["en", "fr"])
def test_home_page_has_its_pictures_and_sounds(gathered, language):
    words, folder = home(language), gathered[language]
    audio = folder / "assets/audio"
    score = json.loads((audio / "audio.json").read_text(encoding="utf-8"))
    for music in words["musics"]:
        assert len(score["musics"][music["id"]]["steps"]) == len(words["lamps"])
        for layer in ("chords", "melody", "bass", "drums", "extra"):
            assert (audio / f"{music['id']}-{layer}.mp3").is_file()
    for sound in words["sounds"]:
        assert (audio / f"sound-{sound['id']}.mp3").is_file()
    assert (folder / words["line"]).is_file()
    for act in words["acts"]:
        assert (folder / act["page"].strip("/")).with_suffix(".md").is_file()
        head = (folder / act["image"]).read_bytes()
        if head.startswith(b"\x89PNG"):
            size = int.from_bytes(head[16:20], "big"), int.from_bytes(head[20:24], "big")
            assert size == (act["width"], act["height"])


def test_french_signs_stay_with_their_word():
    text = "Qui ? « Moi » : `a ? b : c`\n| --- | :---: |\n"
    assert build_site.french_spaces(text) == (
        "Qui\u00a0? «\u00a0Moi\u00a0»\u00a0: `a ? b : c`\n| --- | :---: |\n"
    )


def test_nothing_is_asked_from_another_site():
    """Nobody learns who reads these pages: no font, script or picture from elsewhere."""
    for path in [*(WEBSITE / "theme").rglob("*.html"), *(WEBSITE / "assets").glob("*.*")]:
        text = path.read_text(encoding="utf-8")
        assert not re.search(r"(src=[\"']|url\([\"']?|fetch\([\"'`]|@import )https?:", text), path


def test_site_is_put_online_only_by_hand():
    text = (ROOT / ".github/workflows/site.yml").read_text(encoding="utf-8")
    assert list(yaml.safe_load(text)[True]) == ["workflow_dispatch"]
