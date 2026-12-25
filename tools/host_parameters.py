"""Which parameters does each host action really read? Answered from the GDScript itself.

A category used to publish one shared parameter list for all its tools: `delete_scene` announced
`root_type`, `stop_scene` announced `overwrite`. Callers filled them in, the host ignored them, and
every skill cost several times its useful size. The generator now keeps the shared types and only
publishes the keys an action reads.

The reader is deliberately timid. As soon as an action uses its dictionary in a way it does not
understand, it says so (`None`) and the generator keeps the full list: a parameter too many is
noise, a parameter missing is a lie.
"""

from __future__ import annotations

import re
from functools import lru_cache
from pathlib import Path

ADDON = Path(__file__).parents[1] / "src/dcc_mcp_godot/godot_addon/addons/dcc_mcp_godot"

_FUNCTION = re.compile(r"^(?:static )?func (\w+)\((.*?)\)(?: ?-> ?[\w\[\], .]+)?:(.*)$")
_ROUTE = re.compile(r"^\t+((?:\"\w+\"(?:, ?)?)+): ?return (?:await )?(.+)$")
_CALL = re.compile(r"([\w.]*?)(\w+)\(")


def _split(text: str) -> list[str]:
    """Split call arguments on top-level commas."""
    parts, depth, quoted, start = [], 0, "", 0
    for k, char in enumerate(text):
        if quoted:
            quoted = "" if char == quoted and text[k - 1] != "\\" else quoted
        elif char in "\"'":
            quoted = char
        elif char in "([{":
            depth += 1
        elif char in ")]}":
            depth -= 1
        elif char == "," and depth == 0:
            parts.append(text[start:k].strip())
            start = k + 1
    return [*parts, text[start:].strip()] if text.strip() else []


def _arguments(text: str, start: int) -> str | None:
    """The text between the parenthesis opened just before `start` and its match."""
    depth, quoted = 1, ""
    for k in range(start, len(text)):
        char = text[k]
        if quoted:
            quoted = "" if char == quoted and text[k - 1] != "\\" else quoted
        elif char in "\"'":
            quoted = char
        elif char in "([{":
            depth += 1
        elif char in ")]}":
            depth -= 1
            if depth == 0:
                return text[start:k]
    return None


@lru_cache(maxsize=None)
def _functions() -> dict[str, list[tuple[str, list[str], str]]]:
    """name -> [(file, parameter names, body)] for the whole add-on."""
    found: dict[str, list[tuple[str, list[str], str]]] = {}
    for path in sorted(ADDON.glob("*.gd")):
        lines = path.read_text(encoding="utf-8").splitlines()
        k = 0
        while k < len(lines):
            match = _FUNCTION.match(lines[k])
            k += 1
            if match is None:
                continue
            body = [match[3]]
            while k < len(lines) and (not lines[k].strip() or lines[k][0] in "\t #"):
                body.append(re.sub(r"(^|\s)#.*$", "", lines[k]))
                k += 1
            names = [re.split(r"[:=]", p)[0].strip() for p in _split(match[2])]
            found.setdefault(match[1], []).append((path.name, names, "\n".join(body)))
    return found


def _reads(file: str, function: str, position: int, seen: frozenset) -> set[str] | None:
    """Keys `function` reads from the dictionary it gets at `position`, or None when unsure."""
    candidates = _functions().get(function, [])
    local = [c for c in candidates if c[0] == file]
    candidates = local or candidates
    if len(candidates) != 1:
        return None
    where, names, body = candidates[0]
    if position >= len(names):
        return None
    if (where, function, position) in seen:
        return set()
    seen = seen | {(where, function, position)}
    name = re.escape(names[position])
    keys: set[str] = set()
    rest = body
    for pattern in (
        rf"\b{name}\.(?:get|has)\(\"(\w+)\"",
        rf"\b{name}\[\"(\w+)\"\]",
        rf"\"(\w+)\" (?:not )?in {name}\b",
        rf"\b{name}\.(\w+)\b(?!\()",
    ):
        keys |= set(re.findall(pattern, rest))
        rest = re.sub(pattern, " ", rest)
    # for key in ["shift_pressed", "ctrl_pressed"]: … params.get(key, false)
    for variable, listed in re.findall(r"for (\w+) in \[((?:\"\w+\"(?:, ?)?)+)\]", rest):
        pattern = rf"\b{name}\.(?:get|has)\({variable}\b"
        if re.search(pattern, rest):
            keys |= set(re.findall(r"\"(\w+)\"", listed))
            rest = re.sub(pattern, " ", rest)
    for call in _CALL.finditer(rest):
        inside = _arguments(rest, call.end())
        if inside is None:
            continue
        for k, argument in enumerate(_split(inside)):
            if re.fullmatch(name, argument):
                deeper = _reads(where, call[2], k, seen)
                if deeper is None:
                    return None
                keys |= deeper
                rest = (
                    rest[: call.end()]
                    + re.sub(
                        rf"\b{name}\b",
                        "_" * len(names[position]),
                        rest[call.end() : call.end() + len(inside)],
                        count=1,
                    )
                    + rest[call.end() + len(inside) :]
                )
    # Anything left over is a use this reader does not understand.
    return None if re.search(rf"(?<![\w.\"]){name}(?![\w\"])", rest) else keys


@lru_cache(maxsize=None)
def _routes() -> dict[str, list[tuple[str, str]]]:
    routes: dict[str, list[tuple[str, str]]] = {}
    for path in (ADDON / "capabilities.gd", ADDON / "runtime_peer.gd"):
        for line in path.read_text(encoding="utf-8").splitlines():
            match = _ROUTE.match(line)
            if match:
                for action in re.findall(r"\"(\w+)\"", match[1]):
                    routes.setdefault(action, []).append((path.name, match[2]))
    return routes


def parameters_read(action: str) -> set[str] | None:
    """Every key the action may read, or None when the code does not allow a sure answer."""
    routes = _routes().get(action)
    if not routes:
        return None
    keys: set[str] = set()
    for file, expression in routes:
        rest = expression
        for call in _CALL.finditer(expression):
            inside = _arguments(expression, call.end())
            for k, argument in enumerate(_split(inside or "")):
                if argument == "params":
                    deeper = _reads(file, call[2], k, frozenset())
                    if deeper is None:
                        return None
                    keys |= deeper
                    rest = rest.replace("params", "_", 1)
        rest = re.sub(r"params\.(?:get|has)\(\"(\w+)\"", " ", rest)
        if re.search(r"\bparams\b", rest):
            return None
        keys |= set(re.findall(r"params\.(?:get|has)\(\"(\w+)\"", expression))
    return keys
