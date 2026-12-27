#!/usr/bin/env python3
"""TDD gate for Grok (media-forge Swift monorepo).

PreToolUse denies an edit under Sources/**/*.swift unless a current test
run failed and the worktree has a test change. Stop refuses to end the turn
while those production edits are not covered by a full green suite.

State is .grok/tdd-state.json (not committed).
"""
from __future__ import annotations

import hashlib
import json
import os
import re
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path

FAIL_CASE = re.compile(r"Test Case '(?:-\[(.+?)\]|(.+?))' failed")
EXECUTED = re.compile(
    r"Executed (\d+) tests?, with (?:(\d+) tests? skipped and )?(\d+) failures?"
)
COMPILE_ERROR = re.compile(r"Tests/.*\.swift:\d+:\d+: error:")
FD_TO_FD = re.compile(r"\d*>&+\d*")
FILE_WRITE = re.compile(r">>|(?<![&\d])>|tee\b|sed\s+-[^;&|\n]*\bi|perl\s+-[^;&|\n]*\bi")
SOURCE_TOKEN = re.compile(r"(?:media-forge/)?(?:Packages/|Apps/)?[^/\s'\"']*/Sources/[^'\s\"|;]+?\.swift|Sources/[^'\s\"|;]+?\.swift")


def repo_root() -> Path:
    override = os.environ.get("TDD_GUARD_ROOT")
    if override:
        return Path(override).resolve()
    return Path(__file__).resolve().parents[1]


def state_path(root: Path) -> Path:
    return root / ".grok" / "tdd-state.json"


def emit(payload: dict, code: int) -> int:
    json.dump(payload, sys.stdout)
    sys.stdout.write("\n")
    return code


def allow() -> int:
    return emit({"decision": "allow"}, 0)


def deny(reason: str) -> int:
    return emit({"decision": "deny", "reason": reason}, 2)


def block(reason: str) -> int:
    return emit({"decision": "block", "reason": reason}, 2)


def tree_hash(directory: Path) -> str:
    digest = hashlib.sha256()
    if directory.is_dir():
        files = sorted(p for p in directory.rglob("*.swift") if p.is_file())
        for path in files:
            rel = path.relative_to(directory).as_posix()
            digest.update(rel.encode())
            digest.update(b"\0")
            digest.update(path.read_bytes())
            digest.update(b"\0")
    return digest.hexdigest()


def load_state(root: Path) -> dict | None:
    path = state_path(root)
    try:
        data = json.loads(path.read_text())
    except (OSError, json.JSONDecodeError):
        return None
    return data if isinstance(data, dict) else None


def write_state(root: Path, state: dict) -> None:
    path = state_path(root)
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(".json.tmp")
    tmp.write_text(json.dumps(state, indent=2) + "\n")
    tmp.replace(path)


def failing_test_names(text: str) -> list[str]:
    names: list[str] = []
    for apple, linux in FAIL_CASE.findall(text):
        name = apple or linux
        if name:
            names.append(name)
    return names


def parse_xctest(text: str) -> dict | None:
    matches = list(EXECUTED.finditer(text))
    if not matches:
        return None
    match = matches[-1]
    failed = int(match.group(3))
    names = failing_test_names(text)
    if failed and not names:
        names = [f"(unnamed:{failed})"]
    return {"total": int(match.group(1)), "failed": failed, "names": names}


def tests_compile_red(root: Path, log: str, exit_code: int) -> list[str] | None:
    if exit_code == 0:
        return None
    locations: list[str] = []
    for match in COMPILE_ERROR.finditer(log):
        location = match.group(0).split(": error:", 1)[0].strip()
        if location and location not in locations:
            locations.append(location)
    if not locations:
        return None
    if not git_swift(root, "Tests"):
        return None
    return locations or ["(compile-error)"]


def git_swift(root: Path, prefix: str) -> list[str]:
    try:
        out = subprocess.run(
            ["git", "-C", str(root), "status", "--porcelain", "--", prefix],
            check=False, capture_output=True, text=True, timeout=5,
        )
    except (OSError, subprocess.TimeoutExpired):
        return []
    if out.returncode != 0:
        return []
    found: list[str] = []
    for line in out.stdout.splitlines():
        if len(line) < 4:
            continue
        path = line[3:]
        if " -> " in path:
            path = path.split(" -> ", 1)[1]
        path = path.strip().strip('"')
        if path.endswith(".swift"):
            found.append(path)
    return found


def record(root: Path, log: str, exit_code: int, full_suite: bool) -> dict:
    parsed = parse_xctest(log)
    now = datetime.now(timezone.utc).isoformat()
    compile_names = None if parsed is not None else tests_compile_red(root, log, exit_code)
    prod_hash = tree_hash(root / "Packages" / "MediaForge" / "Sources")
    test_hash = tree_hash(root / "Packages" / "MediaForge" / "Tests")
    if parsed is None and compile_names is None:
        state = {
            "phase": "none", "failing": [],
            "testTreeHash": test_hash, "productionTreeHash": prod_hash,
            "fullSuite": False, "exitCode": exit_code, "recordedAt": now,
            "note": "swift test did not finish an XCTest summary",
        }
    elif parsed is None:
        state = {
            "phase": "red", "failing": compile_names,
            "testTreeHash": test_hash, "productionTreeHash": prod_hash,
            "fullSuite": full_suite, "exitCode": exit_code, "recordedAt": now,
            "note": "Tests/ compile error",
        }
    elif parsed["failed"] > 0:
        state = {
            "phase": "red", "failing": parsed["names"],
            "testTreeHash": test_hash, "productionTreeHash": prod_hash,
            "fullSuite": full_suite, "exitCode": exit_code, "recordedAt": now,
        }
    elif full_suite:
        state = {
            "phase": "green", "failing": [],
            "testTreeHash": test_hash, "productionTreeHash": prod_hash,
            "fullSuite": True, "exitCode": exit_code, "recordedAt": now,
        }
    else:
        state = {
            "phase": "partial", "failing": [],
            "testTreeHash": test_hash, "productionTreeHash": prod_hash,
            "fullSuite": False, "exitCode": exit_code, "recordedAt": now,
            "note": "filtered run passed; full suite has not",
        }
    write_state(root, state)
    return state


def red_reason(root: Path, state: dict | None) -> str | None:
    if state is None or state.get("phase") != "red":
        phase = (state or {}).get("phase")
        if phase == "green":
            return "TDD: the suite is green. Add a failing XCTest and run scripts/tdd-xctest.sh before editing Sources."
        if phase == "partial":
            return "TDD: the filtered run passed. Run scripts/tdd-xctest.sh with no --filter so the full suite can go green, and add a new failing test before more production edits."
        return "TDD: no failing XCTest is on record. Change a test under Tests/, run scripts/tdd-xctest.sh, and wait until it fails because the behavior is missing. Then edit Sources."
    if not state.get("failing"):
        return "TDD: the last run is marked red but named no failing test. Run scripts/tdd-xctest.sh again."
    if state.get("testTreeHash") != tree_hash(root / "Packages" / "MediaForge" / "Tests"):
        return "TDD: tests changed since the failing run. Run scripts/tdd-xctest.sh again before editing Sources."
    if not git_swift(root, "Packages/MediaForge/Tests") and not git_swift(root, "Tests"):
        return "TDD: the failure is not from a test you changed. Edit or add an XCTest for this behavior, then run scripts/tdd-xctest.sh."
    return None


def classify(root: Path, raw: str, cwd: Path) -> str:
    path = Path(raw)
    if not path.is_absolute():
        path = (cwd / path).resolve()
    else:
        path = path.resolve()
    try:
        rel = path.relative_to(root.resolve()).as_posix()
    except ValueError:
        return "outside"
    if "/Sources/" in rel and rel.endswith(".swift") and "/Tests/" not in rel:
        return "production"
    if "/Tests/" in rel and rel.endswith(".swift"):
        return "test"
    return "other"


def edited_paths(tool_input: object) -> list[str]:
    found: list[str] = []
    if not isinstance(tool_input, dict):
        return found
    for key in ("file_path", "filePath", "path", "target_file", "targetFile"):
        value = tool_input.get(key)
        if isinstance(value, str) and value:
            found.append(value)
    edits = tool_input.get("edits")
    if isinstance(edits, list):
        for edit in edits:
            found.extend(edited_paths(edit))
    return found


def command_writes_sources(command: str, cwd: Path, root: Path) -> bool:
    stripped = FD_TO_FD.sub(" ", command)
    if not FILE_WRITE.search(stripped):
        return False
    if "Sources/" not in stripped:
        return False
    try:
        cwd.resolve().relative_to(root.resolve())
        cwd_in_repo = True
    except ValueError:
        cwd_in_repo = False
    if not cwd_in_repo and str(root) not in command:
        return False
    for match in SOURCE_TOKEN.finditer(command):
        if classify(root, match.group(0), cwd) == "production":
            return True
    return False


def event_name(payload: dict) -> str:
    raw = str(payload.get("hook_event_name") or payload.get("hookEventName") or "")
    return raw.replace("_", "").lower()


def tool_input(payload: dict) -> dict:
    value = payload.get("toolInput")
    if isinstance(value, dict):
        return value
    value = payload.get("tool_input")
    return value if isinstance(value, dict) else {}


def tool_command(payload: dict) -> str:
    value = tool_input(payload).get("command")
    return value if isinstance(value, str) else ""


def flatten_text(value: object, limit: int = 200_000) -> str:
    parts: list[str] = []
    used = 0

    def walk(item: object) -> None:
        nonlocal used
        if used >= limit:
            return
        if isinstance(item, str):
            parts.append(item[: limit - used])
            used += len(item)
        elif isinstance(item, dict):
            for child in item.values():
                walk(child)
        elif isinstance(item, list):
            for child in item:
                walk(child)

    walk(value)
    return "\n".join(parts)


def is_test_command(command: str) -> bool:
    return bool(re.search(r"(^|[/\\s])(swift\\s+test|tdd-xctest\\.sh)\\b", command))


def command_is_full_suite(command: str) -> bool:
    return "--filter" not in command and "--skip" not in command


def on_edit(root: Path, payload: dict) -> int:
    cwd = Path(str(payload.get("cwd") or root))
    paths = edited_paths(tool_input(payload))
    command = tool_command(payload)
    production = [path for path in paths if classify(root, path, cwd) == "production"]
    if command and command_writes_sources(command, cwd, root):
        production.append(command)
    if not production:
        return allow()
    reason = red_reason(root, load_state(root))
    if reason:
        return deny(f"{reason}\\nRefused: {production[0]}")
    return allow()


def on_post(root: Path, payload: dict) -> int:
    command = tool_command(payload)
    if not is_test_command(command):
        return allow()
    text = flatten_text(payload.get("toolResult") or payload.get("tool_response"))
    state = record(
        root, text,
        0 if parse_xctest(text) and parse_xctest(text)["failed"] == 0 else 1,
        command_is_full_suite(command),
    )
    return emit({
        "hookSpecificOutput": {
            "hookEventName": "PostToolUse",
            "additionalContext": f"TDD phase is {state['phase']}. Failing: {', '.join(state['failing']) or 'none'}.",
        }
    }, 0)


def on_stop(root: Path) -> int:
    dirty = git_swift(root, "Packages/MediaForge/Sources") or git_swift(root, "Sources")
    if not dirty:
        return allow()
    state = load_state(root)
    prod = root / "Packages" / "MediaForge" / "Sources"
    tests = root / "Packages" / "MediaForge" / "Tests"
    if (
        state and state.get("phase") == "green" and state.get("fullSuite")
        and state.get("testTreeHash") == tree_hash(tests)
        and state.get("productionTreeHash") == tree_hash(prod)
    ):
        return allow()
    files = ", ".join(dirty[:8])
    return block(
        "TDD: Sources Swift changed and the full XCTest suite is not green "
        "for this tree. Run scripts/tdd-xctest.sh with no --filter until it "
        f"passes. Dirty: {files}"
    )


def handle(payload: dict) -> int:
    root = repo_root()
    name = event_name(payload)
    if name in ("pretooluse",):
        return on_edit(root, payload)
    if name in ("posttooluse",):
        return on_post(root, payload)
    if name == "stop":
        return on_stop(root)
    return allow()


def cmd_record(argv: list[str]) -> int:
    log_path = ""
    exit_code = 1
    full = False
    args = argv
    while args:
        flag = args.pop(0)
        if flag == "--log" and args:
            log_path = args.pop(0)
        elif flag == "--exit" and args:
            exit_code = int(args.pop(0))
        elif flag == "--full-suite" and args:
            full = args.pop(0) == "1"
        else:
            print(f"unknown argument: {flag}", file=sys.stderr)
            return 2
    if not log_path:
        print("record requires --log", file=sys.stderr)
        return 2
    text = Path(log_path).read_text(errors="replace")
    state = record(repo_root(), text, exit_code, full)
    print(f"tdd-guard: phase {state['phase']}")
    return 0


def main(argv: list[str]) -> int:
    if len(argv) > 1 and argv[1] == "record":
        return cmd_record(argv[2:])
    if len(argv) > 1 and argv[1] not in ("hook",):
        print("usage: tdd_guard.py [hook|record]", file=sys.stderr)
        return 2
    raw = sys.stdin.read()
    if not raw.strip():
        return allow()
    try:
        payload = json.loads(raw)
    except json.JSONDecodeError:
        return deny("TDD hook received malformed event JSON.")
    if not isinstance(payload, dict):
        return deny("TDD hook expected a JSON object.")
    return handle(payload)


if __name__ == "__main__":
    sys.exit(main(sys.argv))
