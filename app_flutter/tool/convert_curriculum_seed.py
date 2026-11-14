"""One-off converter: lesson-feedback curriculumSeed.ts -> JSON asset."""

from __future__ import annotations

import json
import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parents[2]
SRC = ROOT / "src" / "modules" / "lesson-feedback" / "data" / "curriculumSeed.ts"
OUT = ROOT / "app_flutter" / "assets" / "curriculum_seed.json"


def skip_ws_comments(s: str, i: int) -> int:
    while i < len(s):
        if s[i] in " \t\r\n":
            i += 1
            continue
        if s.startswith("//", i):
            while i < len(s) and s[i] != "\n":
                i += 1
            continue
        break
    return i


def parse_string(s: str, i: int) -> tuple[str, int]:
    q = s[i]
    i += 1
    out: list[str] = []
    while i < len(s):
        c = s[i]
        if c == "\\":
            out.append(s[i + 1])
            i += 2
            continue
        if c == q:
            return "".join(out), i + 1
        out.append(c)
        i += 1
    raise ValueError("unterminated string")


def parse_array(s: str, i: int) -> tuple[list, int]:
    i += 1
    items: list = []
    while True:
        i = skip_ws_comments(s, i)
        if s[i] == "]":
            return items, i + 1
        val, i = parse_value(s, i)
        items.append(val)
        i = skip_ws_comments(s, i)
        if s[i] == ",":
            i += 1
            continue
        if s[i] == "]":
            return items, i + 1
        raise ValueError(f"array at {i}: {s[i:i + 40]!r}")


def parse_ident(s: str, i: int) -> tuple[str, int]:
    start = i
    while i < len(s) and (s[i].isalnum() or s[i] in "_$"):
        i += 1
    if i == start:
        raise ValueError(f"ident at {i}: {s[i:i + 40]!r}")
    return s[start:i], i


def parse_object(s: str, i: int) -> tuple[dict, int]:
    i += 1
    obj: dict = {}
    while True:
        i = skip_ws_comments(s, i)
        if s[i] == "}":
            return obj, i + 1
        if s[i] in "\"'":
            key, i = parse_string(s, i)
        else:
            key, i = parse_ident(s, i)
        i = skip_ws_comments(s, i)
        if s[i] != ":":
            raise ValueError(f"expected : at {i}: {s[i:i + 40]!r}")
        i += 1
        val, i = parse_value(s, i)
        obj[key] = val
        i = skip_ws_comments(s, i)
        if s[i] == ",":
            i += 1
            continue
        if s[i] == "}":
            return obj, i + 1
        raise ValueError(f"object at {i}: {s[i:i + 40]!r}")


def parse_call(s: str, i: int, name: str):
    i += len(name) + 1
    args: list = []
    while True:
        i = skip_ws_comments(s, i)
        if s[i] == ")":
            i += 1
            break
        val, i = parse_value(s, i)
        args.append(val)
        i = skip_ws_comments(s, i)
        if s[i] == ",":
            i += 1
            continue
        if s[i] == ")":
            i += 1
            break
        raise ValueError(f"call {name} at {i}: {s[i:i + 40]!r}")
    if name == "book":
        bid, bname, chapters = args
        out_ch = []
        for idx, ch in enumerate(chapters):
            if isinstance(ch, str):
                out_ch.append({"id": f"{bid}-c{idx + 1}", "title": ch})
            else:
                item = {"id": f"{bid}-c{idx + 1}", "title": ch["title"]}
                if ch.get("sections"):
                    item["sections"] = ch["sections"]
                out_ch.append(item)
        return {"id": bid, "name": bname, "chapters": out_ch}, i
    eid, stage, subject, version, books = args
    return {
        "id": eid,
        "stage": stage,
        "subject": subject,
        "version": version,
        "books": books,
    }, i


def parse_value(s: str, i: int):
    i = skip_ws_comments(s, i)
    if s.startswith("ed(", i):
        return parse_call(s, i, "ed")
    if s.startswith("book(", i):
        return parse_call(s, i, "book")
    if s[i] in "\"'":
        return parse_string(s, i)
    if s[i] == "[":
        return parse_array(s, i)
    if s[i] == "{":
        return parse_object(s, i)
    raise ValueError(f"unexpected at {i}: {s[i:i + 40]!r}")


def main() -> None:
    src = SRC.read_text(encoding="utf-8")
    match = re.search(
        r"export const CURRICULUM_SEED: CurriculumEdition\[\] = \[(.*)\];\s*"
        r"export const DEFAULT_CUSTOM_TOPICS",
        src,
        re.S,
    )
    if not match:
        raise SystemExit("seed array not found")
    body = match.group(1)
    editions = []
    i = 0
    while True:
        i = skip_ws_comments(body, i)
        if i >= len(body):
            break
        if body[i] == ",":
            i += 1
            continue
        val, i = parse_value(body, i)
        editions.append(val)

    topics = []
    topics_m = re.search(
        r"export const DEFAULT_CUSTOM_TOPICS.*?= \[(.*?)\];", src, re.S
    )
    if topics_m:
        for tm in re.finditer(
            r'\{\s*id:\s*"([^"]+)",\s*label:\s*"([^"]+)"\s*\}', topics_m.group(1)
        ):
            topics.append({"id": tm.group(1), "label": tm.group(2)})

    OUT.parent.mkdir(parents=True, exist_ok=True)
    payload = {"editions": editions, "defaultCustomTopics": topics}
    OUT.write_text(
        json.dumps(payload, ensure_ascii=False, indent=2), encoding="utf-8"
    )
    print(f"editions={len(editions)} topics={len(topics)} bytes={OUT.stat().st_size}")


if __name__ == "__main__":
    main()
