# Contribute

Bug reports, ideas and code are welcome, in English or in French.

## Report a bug

[Open an issue](https://github.com/trixxlab/quackstage/issues/new) with what you asked, what happened, the versions of
Godot, Quackstage and your system, and the messages of **Output** in Godot. Remove names, paths and keys that you want
to keep private. Security problems go through [SECURITY.md](SECURITY.md) instead.

If the bug also exists in [dcc-mcp-godot](https://github.com/dcc-mcp/dcc-mcp-godot), please tell that project too.

## Change the code

```bash
python -m pip install -e ".[dev]"
python -m pytest
ruff check src tests tools
ruff format src tests tools
python tools/lint_skills.py
```

The tests that open Godot are skipped until you say where it is:

```bash
GODOT=/path/to/godot python -m pytest tests/test_reliability_live.py
```

- The files of `src/dcc_mcp_godot/skills/` are generated. Change `tools/generate_capability_skills.py`, then run it.
- A brick must work alone, without this addon, and come with its button, its test and its page.
- This repository contains no game. It contains what is needed to make one.
- [AGENTS.md](AGENTS.md) describes the folders, the checks and the way to make a release.

## Change the web site

The site reads the guides of `docs/` and `docs/fr/`. Its home page, colours and sounds are in `website/`.

```bash
python -m pip install -r website/requirements.txt
python tools/build_site.py --serve
```

A guide has the same titles and the same code in both languages: `tests/test_site.py` checks it.
