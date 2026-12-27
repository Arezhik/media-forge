#!/usr/bin/env python3
"""Print a Swift declaration outline.

Each declaration is one line:
  start_line-end_line | kind | declaration

Usage:
  python3 scripts/swift-outline.py <file-or-directory> [more paths...]
  python3 scripts/swift-outline.py self-test
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

MODIFIERS = (
    "public",
    "open",
    "internal",
    "fileprivate",
    "private",
    "final",
    "static",
    "class",
    "override",
    "mutating",
    "nonmutating",
    "convenience",
    "required",
    "indirect",
    "nonisolated",
    "package",
    "distributed",
    "consuming",
    "borrowing",
    "weak",
    "unowned",
    "lazy",
    "dynamic",
    "optional",
)
KINDS = ("class", "struct", "enum", "protocol", "actor", "extension", "func", "init", "subscript", "typealias", "var", "let", "case")
KIND_RE = "|".join(KINDS)
MOD_RE = "|".join(MODIFIERS)
DECL_RE = re.compile(
    rf"^\s*(?:(?:@\w+(?:\([^)\n]*\))?\s+)*)(?:(?:{MOD_RE})\s+)*({KIND_RE})\b\s*(.*)$"
)


def blank_noise(text: str) -> list[str]:
    """Replace comments and strings with spaces so braces stay aligned."""
    lines = text.splitlines()
    out: list[str] = []
    block = False
    for line in lines:
        chars = list(line)
        i = 0
        quote: str | None = None
        while i < len(chars):
            ch = chars[i]
            nxt = chars[i + 1] if i + 1 < len(chars) else ""
            if block:
                chars[i] = " "
                if ch == "*" and nxt == "/":
                    chars[i + 1] = " "
                    block = False
                    i += 2
                    continue
                i += 1
                continue
            if quote:
                if ch == "\\" and nxt:
                    chars[i] = " "
                    chars[i + 1] = " "
                    i += 2
                    continue
                chars[i] = " "
                if ch == quote:
                    quote = None
                i += 1
                continue
            if ch == "/" and nxt == "/":
                for j in range(i, len(chars)):
                    chars[j] = " "
                break
            if ch == "/" and nxt == "*":
                chars[i] = " "
                chars[i + 1] = " "
                block = True
                i += 2
                continue
            if ch in ('"', "'", "`"):
                quote = ch
                chars[i] = " "
            i += 1
        out.append("".join(chars))
    return out


def declaration_text(lines: list[str], start: int, open_line: int) -> str:
    chunk = " ".join(line.strip() for line in lines[start : open_line + 1])
    chunk = re.sub(r"\s+", " ", chunk).strip()
    chunk = re.sub(r"\s*\{\s*$", "", chunk)
    return chunk


def outline(text: str) -> list[str]:
    raw = text.splitlines()
    code = blank_noise(text)
    found: list[tuple[int, int, str, str]] = []
    for index, line in enumerate(code):
        match = DECL_RE.match(line)
        if not match:
            continue
        kind = match.group(1)
        if kind == "case" and not re.match(r"\s*[A-Za-z_]", match.group(2) or ""):
            continue
        start = index
        depth = 0
        opened = False
        end = index
        open_line = index
        for cursor in range(index, len(code)):
            for ch in code[cursor]:
                if ch == "{":
                    if not opened:
                        open_line = cursor
                    opened = True
                    depth += 1
                elif ch == "}":
                    depth -= 1
            end = cursor
            if opened and depth <= 0:
                break
            if not opened and cursor > index and DECL_RE.match(code[cursor]):
                end = cursor - 1
                break
            if not opened and cursor > index and code[cursor].strip() == "":
                end = cursor - 1
                break
        if end < start:
            end = start
        found.append((start + 1, end + 1, kind, declaration_text(raw, start, min(open_line, end))))
    # Prefer the widest declaration when a signature line is also a nested hit.
    covered: list[tuple[int, int, str, str]] = []
    for item in found:
        start, end, _kind, _text = item
        if any(prev_start <= start and end <= prev_end and not (prev_start == start and prev_end == end) for prev_start, prev_end, _, _ in covered):
            # Still keep nested declarations. Only drop an identical span later.
            pass
        covered.append(item)
    lines_out = []
    seen: set[tuple[int, int, str]] = set()
    for start, end, kind, decl in covered:
        key = (start, end, kind)
        if key in seen:
            continue
        seen.add(key)
        lines_out.append(f"{start}-{end} | {kind} | {decl}")
    return lines_out


def outline_path(path: Path) -> list[str]:
    if path.is_dir():
        files = sorted(item for item in path.rglob("*.swift") if item.is_file())
        rendered: list[str] = []
        for item in files:
            rendered.append(f"# {item.as_posix()}")
            rendered.extend(outline(item.read_text(errors="replace")))
        return rendered
    body = outline(path.read_text(errors="replace"))
    return body


def self_test() -> int:
    sample = '''
import Foundation

/// Limits progress.
public struct ProgressThrottle: Sendable {
    public static let defaultInterval: TimeInterval = 0.1
    private var lastPublished: Date?

    public init(minimumInterval: TimeInterval = ProgressThrottle.defaultInterval) {
        self.minimumInterval = minimumInterval
    }

    public mutating func shouldPublish(at now: Date = Date(), force: Bool = false) -> Bool {
        return true
    }
}
'''
    rows = outline(sample)
    assert any(row.startswith("5-16 | struct | public struct ProgressThrottle") for row in rows), rows
    assert any("| func | public mutating func shouldPublish" in row for row in rows), rows
    assert any("| let | public static let defaultInterval" in row for row in rows), rows
    assert not any("| func | ///" in row for row in rows), rows
    print("swift-outline self-test passed")
    for row in rows:
        print(row)
    return 0


def main(argv: list[str]) -> int:
    if len(argv) < 2:
        print("usage: swift-outline.py <swift-file-or-dir>...", file=sys.stderr)
        return 2
    if argv[1] == "self-test":
        return self_test()
    code = 0
    show_header = len(argv) > 2
    for raw in argv[1:]:
        path = Path(raw)
        if not path.exists():
            print(f"swift-outline: not found: {raw}", file=sys.stderr)
            code = 1
            continue
        if path.is_dir():
            for line in outline_path(path):
                print(line)
            continue
        if show_header:
            print(f"# {path.as_posix()}")
        for line in outline(path.read_text(errors="replace")):
            print(line)
    return code


if __name__ == "__main__":
    sys.exit(main(sys.argv))
