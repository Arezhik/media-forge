#!/usr/bin/env python3
"""Per-package TDD gate for the media-forge monorepo.

Editing <pkg>/Sources/**/*.swift requires a recorded Red run for that package
(or a recorded Green, which unlocks a refactor). State is .grok/tdd-state.json,
keyed by package root, and is not committed.

Record runs with:
  scripts/tdd_guard.py record --log <file> --exit <code> --package <pkg>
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

# Longer prefixes first so Apps/CueFlux/Mojave wins over Apps/CueFlux.
PACKAGE_ROOTS = (
    "Apps/CueFlux/Mojave",
    "Apps/MediaForgeCatalog",
    "Apps/MediaForge/MediaForgeHostKit",
    "Apps/MP4SubRip",
    "Apps/MP4ToMKV",
    "Packages/MediaForge",
    "Apps/MKVForge",
    "Apps/MKVTemper",
    "Apps/PGS2SRT",
    "Apps/CueFlux",
    "Apps/Recast",
)
EXCLUDED = "Apps/MP4ToMKV"

FAIL_CASE = re.compile(r"Test Case '(?:-\[(.+?)\]|(.+?))' failed")
EXECUTED = re.compile(
    r"Executed (\d+) tests?, with (?:(\d+) tests? skipped and )?(\d+) failures?"
)
SWIFT_FAIL = re.compile(r"✘ Test (\S+)")
SWIFT_RUN = re.compile(r"Test run with (\d+) tests?")
DIAGNOSTIC = re.compile(r"([^\s:]+\.(?:swift)):(\d+):(\d+): error:")
FD_TO_FD = re.compile(r"\d*>&+\d*")
FILE_WRITE = re.compile(r">>|(?<![&\d])>|tee\b|sed\s+-[^;&|\n]*\bi|perl\s+-[^;&|\n]*\bi")
VERIFY_ALL = re.compile(r"(?:(?:\./)?scripts/verify-linux\.sh)\b([^|&;\n]*)")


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
        files = sorted(path for path in directory.rglob("*.swift") if path.is_file())
        for path in files:
            rel = path.relative_to(directory).as_posix()
            digest.update(rel.encode())
            digest.update(b"\0")
            digest.update(path.read_bytes())
            digest.update(b"\0")
    return digest.hexdigest()


def load_book(root: Path) -> dict:
    path = state_path(root)
    try:
        data = json.loads(path.read_text())
    except (OSError, json.JSONDecodeError):
        return {"version": 2, "packages": {}}
    if not isinstance(data, dict):
        return {"version": 2, "packages": {}}
    packages = data.get("packages")
    if isinstance(packages, dict):
        return {"version": 2, "packages": packages}
    if "phase" in data:
        return {"version": 2, "packages": {"Packages/MediaForge": data}}
    return {"version": 2, "packages": {}}


def load_pkg(root: Path, package: str) -> dict | None:
    state = load_book(root)["packages"].get(package)
    return state if isinstance(state, dict) else None


def write_pkg(root: Path, package: str, state: dict) -> None:
    book = load_book(root)
    book["packages"][package] = state
    path = state_path(root)
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(".json.tmp")
    tmp.write_text(json.dumps({"version": 2, "packages": book["packages"]}, indent=2) + "\n")
    tmp.replace(path)


def normalize_package(raw: str) -> str:
    text = raw.strip().strip("'\"")
    text = text.replace("\\", "/")
    if text.startswith("./"):
        text = text[2:]
    return text.rstrip("/")


def package_for_rel(rel: str) -> str | None:
    rel = normalize_package(rel)
    matches = [pkg for pkg in PACKAGE_ROOTS if rel == pkg or rel.startswith(pkg + "/")]
    if not matches:
        return None
    return max(matches, key=len)


def guarded_package(rel: str) -> str | None:
    pkg = package_for_rel(rel)
    if pkg == EXCLUDED:
        return None
    return pkg


def git_swift(root: Path, prefix: str) -> list[str]:
    try:
        out = subprocess.run(
            ["git", "-C", str(root), "status", "--porcelain", "--", prefix],
            check=False,
            capture_output=True,
            text=True,
            timeout=5,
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


def failing_test_names(text: str) -> list[str]:
    names: list[str] = []
    for apple, linux in FAIL_CASE.findall(text):
        name = apple or linux
        if name:
            names.append(name)
    for name in SWIFT_FAIL.findall(text):
        if name == "run":
            continue
        names.append(name)
    return names


def executed_count(text: str) -> int | None:
    xc = [int(match.group(1)) for match in EXECUTED.finditer(text)]
    st = [int(match.group(1)) for match in SWIFT_RUN.finditer(text)]
    if not xc and not st:
        return None
    total = 0
    if xc:
        total += xc[-1]
    if st:
        total += st[-1]
    return total


def diagnostic_kinds(package: str, text: str) -> dict[str, list[str]]:
    kinds: dict[str, list[str]] = {"tests": [], "sources": [], "manifest": []}
    prefix = package + "/"
    for match in DIAGNOSTIC.finditer(text):
        raw = match.group(1).replace("\\", "/")
        location = f"{raw}:{match.group(2)}:{match.group(3)}"
        idx = raw.find(prefix)
        rel = raw[idx + len(prefix) :] if idx >= 0 else raw
        if rel.endswith("Package.swift") or rel.endswith("/Package.swift"):
            bucket = "manifest"
        elif rel.startswith("Tests/") or "/Tests/" in f"/{rel}":
            bucket = "tests"
        elif rel.startswith("Sources/") or "/Sources/" in f"/{rel}":
            bucket = "sources"
        else:
            continue
        if location not in kinds[bucket]:
            kinds[bucket].append(location)
    return kinds


def blank_state(package: str, root: Path, exit_code: int, phase: str, note: str) -> dict:
    now = datetime.now(timezone.utc).isoformat()
    base = root / package
    return {
        "phase": phase,
        "failing": [],
        "testTreeHash": tree_hash(base / "Tests"),
        "productionTreeHash": tree_hash(base / "Sources"),
        "executed": 0,
        "exitCode": exit_code,
        "recordedAt": now,
        "note": note,
        "package": package,
        "advanced": False,
    }


def record(root: Path, log: str, exit_code: int, package: str) -> dict:
    package = normalize_package(package)
    if package == EXCLUDED or package.startswith(EXCLUDED + "/"):
        return blank_state(package, root, exit_code, "rejected", "Apps/MP4ToMKV is excluded")
    executed = executed_count(log)
    names = failing_test_names(log)
    kinds = diagnostic_kinds(package, log)
    has_test_fail = bool(names)
    has_test_compile = bool(kinds["tests"])
    has_source_compile = bool(kinds["sources"] or kinds["manifest"])

    if executed == 0 and not has_test_compile:
        return blank_state(
            package,
            root,
            exit_code,
            "rejected",
            "filter matched 0 tests; recorded neither Red nor Green",
        )

    # A Sources/ or Package.swift compile error must not move the state machine.
    if exit_code != 0 and has_source_compile and not has_test_fail and not has_test_compile:
        previous = load_pkg(root, package)
        held = blank_state(
            package,
            root,
            exit_code,
            "blocked",
            "Sources/ or Package.swift compile error; state not advanced",
        )
        if previous:
            held["previousPhase"] = previous.get("phase")
        return held

    now = datetime.now(timezone.utc).isoformat()
    base = root / package
    failing = list(names)
    for location in kinds["tests"]:
        if location not in failing:
            failing.append(location)

    red = exit_code != 0 and (has_test_fail or has_test_compile)
    green = exit_code == 0 and executed is not None and executed > 0 and not has_test_fail and not has_test_compile

    if red:
        state = {
            "phase": "red",
            "failing": failing or ["(unnamed)"],
            "testTreeHash": tree_hash(base / "Tests"),
            "productionTreeHash": tree_hash(base / "Sources"),
            "executed": executed if executed is not None else 0,
            "exitCode": exit_code,
            "recordedAt": now,
            "package": package,
            "advanced": True,
        }
        if has_test_compile and not has_test_fail:
            state["note"] = "Tests/ compile error"
        write_pkg(root, package, state)
        return state

    if green:
        state = {
            "phase": "green",
            "failing": [],
            "testTreeHash": tree_hash(base / "Tests"),
            "productionTreeHash": tree_hash(base / "Sources"),
            "executed": executed,
            "exitCode": exit_code,
            "recordedAt": now,
            "package": package,
            "advanced": True,
        }
        write_pkg(root, package, state)
        return state

    return blank_state(package, root, exit_code, "rejected", "run was not a recordable Red or Green")


def red_reason(root: Path, package: str, state: dict | None) -> str | None:
    step = f"./scripts/tdd-step.sh {package} <filter>"
    if state is None or state.get("phase") not in ("red", "green"):
        return (
            f"TDD: no Red is on record for {package}. "
            f"Change a test under {package}/Tests/, run {step}, and wait until it fails. "
            "Then edit Sources."
        )
    if state.get("phase") == "green":
        if state.get("testTreeHash") != tree_hash(root / package / "Tests"):
            return (
                f"TDD: tests in {package} changed after Green. "
                f"Record a new Red with {step} before editing Sources."
            )
        return None
    if not state.get("failing"):
        return f"TDD: {package} is marked red but named no failing test. Run {step} again."
    if state.get("testTreeHash") != tree_hash(root / package / "Tests"):
        return (
            f"TDD: tests in {package} changed since the failing run. "
            f"Run {step} again before editing Sources."
        )
    if not git_swift(root, f"{package}/Tests"):
        return (
            f"TDD: the failure in {package} is not from a test you changed. "
            f"Edit or add a test, then run {step}."
        )
    return None


def rel_of(root: Path, raw: str, cwd: Path) -> str | None:
    path = Path(raw)
    if not path.is_absolute():
        path = (cwd / path).resolve()
    else:
        path = path.resolve()
    try:
        return path.relative_to(root.resolve()).as_posix()
    except ValueError:
        return None


def classify(root: Path, raw: str, cwd: Path) -> tuple[str, str | None]:
    rel = rel_of(root, raw, cwd)
    if rel is None:
        return "outside", None
    pkg = guarded_package(rel)
    if pkg is None:
        return "other", None
    rest = rel[len(pkg) + 1 :]
    if rest.startswith("Sources/") and rest.endswith(".swift"):
        return "production", pkg
    if rest.startswith("Tests/") and rest.endswith(".swift"):
        return "test", pkg
    return "other", pkg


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


def command_writes_sources(command: str, cwd: Path, root: Path) -> list[str]:
    stripped = FD_TO_FD.sub(" ", command)
    if not FILE_WRITE.search(stripped):
        return []
    if "Sources/" not in stripped:
        return []
    try:
        cwd.resolve().relative_to(root.resolve())
        cwd_in_repo = True
    except ValueError:
        cwd_in_repo = False
    if not cwd_in_repo and str(root) not in command:
        return []
    hits: list[str] = []
    for match in re.finditer(r"[^\s'\"|;]*Sources/[^\s'\"|;]+?\.swift", stripped):
        kind, _pkg = classify(root, match.group(0), cwd)
        if kind == "production":
            hits.append(match.group(0))
    return hits


def is_verify_all(command: str) -> bool:
    found = False
    for match in VERIFY_ALL.finditer(command):
        found = True
        tail = match.group(1).strip()
        if tail == "" or tail == "all" or tail.startswith("all ") or tail.startswith("all\t"):
            return True
    return False and found


def any_package_red(root: Path) -> bool:
    for state in load_book(root)["packages"].values():
        if isinstance(state, dict) and state.get("phase") == "red":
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


def package_from_command(command: str) -> str | None:
    match = re.search(r"tdd-step\.sh\s+(\S+)", command)
    if match:
        return normalize_package(match.group(1))
    match = re.search(r"--package-path\s+(\S+)", command)
    if match:
        return normalize_package(match.group(1))
    if re.search(r"tdd-xctest\.sh\b", command):
        return "Packages/MediaForge"
    return None


def is_test_command(command: str) -> bool:
    return package_from_command(command) is not None or bool(
        re.search(r"(^|[/\\s])swift\s+test\b", command)
    )


def tool_exit_code(payload: dict, text: str) -> int | None:
    for source in (payload, tool_input(payload)):
        if not isinstance(source, dict):
            continue
        for key in ("exitCode", "exit_code", "exit"):
            value = source.get(key)
            if isinstance(value, int):
                return value
            if isinstance(value, str) and value.isdigit():
                return int(value)
    result = payload.get("toolResult") or payload.get("tool_response")
    if isinstance(result, dict):
        for key in ("exitCode", "exit_code"):
            value = result.get(key)
            if isinstance(value, int):
                return value
    if failing_test_names(text) or "error:" in text:
        return 1
    return None


def on_edit(root: Path, payload: dict) -> int:
    cwd = Path(str(payload.get("cwd") or root))
    command = tool_command(payload)
    if command and is_verify_all(command) and any_package_red(root):
        return deny(
            "TDD: an inner loop is open (a package is Red). "
            "Run ./scripts/tdd-step.sh <package-path> <filter> instead of "
            "./scripts/verify-linux.sh all.\nRefused: verify-linux.sh all"
        )
    paths = edited_paths(tool_input(payload))
    production = [(path, classify(root, path, cwd)[1]) for path in paths if classify(root, path, cwd)[0] == "production"]
    for hit in command_writes_sources(command, cwd, root):
        production.append((hit, classify(root, hit, cwd)[1]))
    if not production:
        return allow()
    for path, package in production:
        if not package:
            continue
        reason = red_reason(root, package, load_pkg(root, package))
        if reason:
            return deny(f"{reason}\nRefused: {path}")
    return allow()


def on_post(root: Path, payload: dict) -> int:
    command = tool_command(payload)
    if not is_test_command(command):
        return allow()
    package = package_from_command(command) or "Packages/MediaForge"
    if package == EXCLUDED or package.startswith(EXCLUDED + "/"):
        return allow()
    text = flatten_text(payload.get("toolResult") or payload.get("tool_response"))
    truncated = bool(payload.get("toolResultTruncated") or payload.get("tool_result_truncated"))
    exit_code = tool_exit_code(payload, text)
    if truncated and exit_code != 1:
        return emit(
            {
                "hookSpecificOutput": {
                    "hookEventName": "PostToolUse",
                    "additionalContext": (
                        "TDD: test output was truncated, so it was not recorded. "
                        f"Run ./scripts/tdd-step.sh {package} <filter>."
                    ),
                }
            },
            0,
        )
    if exit_code is None:
        return allow()
    state = record(root, text, exit_code, package)
    return emit(
        {
            "hookSpecificOutput": {
                "hookEventName": "PostToolUse",
                "additionalContext": (
                    f"TDD phase for {package} is {state['phase']}. "
                    f"Failing: {', '.join(state.get('failing') or []) or 'none'}."
                ),
            }
        },
        0,
    )


def on_stop(root: Path) -> int:
    dirty: list[str] = []
    uncovered: list[str] = []
    for package in PACKAGE_ROOTS:
        if package == EXCLUDED:
            continue
        files = git_swift(root, f"{package}/Sources")
        if not files:
            continue
        dirty.extend(files)
        state = load_pkg(root, package)
        tests = root / package / "Tests"
        sources = root / package / "Sources"
        if (
            state
            and state.get("phase") == "green"
            and state.get("exitCode") == 0
            and state.get("testTreeHash") == tree_hash(tests)
            and state.get("productionTreeHash") == tree_hash(sources)
        ):
            continue
        uncovered.extend(files[:4])
    if not dirty or not uncovered:
        return allow()
    files = ", ".join(uncovered[:8])
    return block(
        "TDD: package Sources changed and that package is not Green for this tree. "
        "Run ./scripts/tdd-step.sh <package-path> <filter> until it passes. "
        f"Dirty: {files}"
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
    package = ""
    args = argv
    while args:
        flag = args.pop(0)
        if flag == "--log" and args:
            log_path = args.pop(0)
        elif flag == "--exit" and args:
            exit_code = int(args.pop(0))
        elif flag == "--package" and args:
            package = args.pop(0)
        elif flag == "--full-suite" and args:
            args.pop(0)
        else:
            print(f"unknown argument: {flag}", file=sys.stderr)
            return 2
    if not log_path or not package:
        print("record requires --log and --package", file=sys.stderr)
        return 2
    text = Path(log_path).read_text(errors="replace")
    state = record(repo_root(), text, exit_code, package)
    print(f"tdd-guard: {package} phase {state['phase']}")
    if state["phase"] in ("red", "green"):
        return 0
    return 0


def _init_repo(path: Path) -> None:
    subprocess.run(["git", "init", "-q"], cwd=path, check=True)
    subprocess.run(["git", "config", "user.email", "t@example.com"], cwd=path, check=True)
    subprocess.run(["git", "config", "user.name", "t"], cwd=path, check=True)
    subprocess.run(["git", "add", "."], cwd=path, check=True)
    subprocess.run(["git", "commit", "-qm", "base"], cwd=path, check=True)


def _make_repo(prefix: str) -> Path:
    import tempfile

    repo = Path(tempfile.mkdtemp(prefix=prefix))
    for package in ("Packages/MediaForge", "Apps/MKVForge", "Apps/CueFlux/Mojave"):
        (repo / package / "Sources").mkdir(parents=True)
        (repo / package / "Tests").mkdir(parents=True)
        (repo / package / "Sources" / "A.swift").write_text("let a = 1\n")
        (repo / package / "Tests" / "ATests.swift").write_text("import XCTest\n")
        (repo / package / "Package.swift").write_text("// package\n")
    (repo / "docs").mkdir()
    (repo / "docs" / "note.md").write_text("doc\n")
    (repo / ".github" / "workflows").mkdir(parents=True)
    (repo / ".github" / "workflows" / "ci.yml").write_text("name: ci\n")
    (repo / "scripts").mkdir()
    (repo / "scripts" / "bump-version.sh").write_text("#!/bin/bash\n")
    _init_repo(repo)
    return repo


def self_test() -> int:
    log_xctest_red = (
        "Test Case '-[MediaCoreTests testSnap]' failed (0.001 seconds).\n"
        "Executed 2 tests, with 1 failure (1 unexpected) in 0.1 (0.1) seconds\n"
    )
    log_xctest_green = "Executed 2 tests, with 0 failures (0 unexpected) in 0.1 (0.1) seconds\n"
    log_swift_red = (
        "✘ Test pilot() recorded an issue at Tests/Pilot.swift:4:3: Expectation failed\n"
        "✘ Test run with 1 test in 1 suite failed after 0.010 seconds.\n"
    )
    log_swift_green = "✔ Test run with 1 test in 1 suite passed after 0.010 seconds.\n"
    log_parameterized = (
        "✘ Test values(_:) with 3 arguments recorded an issue at Tests/Pilot.swift:8:5\n"
        "✘ Test run with 3 tests in 1 suite failed after 0.020 seconds.\n"
    )
    log_mixed = (
        "Test Case 'Type.method' passed (0.001 seconds).\n"
        "Executed 2 tests, with 0 failures (0 unexpected) in 0.1 (0.1) seconds\n"
        "✘ Test boom() recorded an issue at Tests/Pilot.swift:3:3: Expectation failed\n"
        "✘ Test run with 1 test in 1 suite failed after 0.010 seconds.\n"
    )
    log_zero_xc = "Executed 0 tests, with 0 failures (0 unexpected) in 0.0 (0.0) seconds\n"
    log_zero_swift = "◇ Test run with 0 tests in 0 suites passed after 0.001 seconds.\n"
    log_tests_compile = "Packages/MediaForge/Tests/ATests.swift:2:5: error: cannot find 'Missing' in scope\n"
    log_sources_compile = "Packages/MediaForge/Sources/A.swift:1:1: error: cannot find 'Missing' in scope\n"
    log_manifest = "Packages/MediaForge/Package.swift:3:1: error: invalid manifest\n"

    repo = _make_repo("tdd-guard-")
    os.environ["TDD_GUARD_ROOT"] = str(repo)
    pkg = "Packages/MediaForge"
    other = "Apps/MKVForge"

    # 1. XCTest Red -> Green.
    (repo / pkg / "Tests" / "ATests.swift").write_text("import XCTest\nfunc testSnap() {}\n")
    red = record(repo, log_xctest_red, 1, pkg)
    assert red["phase"] == "red", red
    assert red["failing"] == ["MediaCoreTests testSnap"], red
    assert red_reason(repo, pkg, load_pkg(repo, pkg)) is None
    assert handle({"hook_event_name": "PreToolUse", "cwd": str(repo), "toolInput": {"file_path": f"{pkg}/Sources/A.swift"}}) == 0
    (repo / pkg / "Sources" / "A.swift").write_text("let a = 2\n")
    green = record(repo, log_xctest_green, 0, pkg)
    assert green["phase"] == "green" and green["exitCode"] == 0, green
    assert load_pkg(repo, pkg)["phase"] == "green"

    # Green unlocks a refactor while tests stay unchanged. Exit 0 is required:
    # the same passing log with a non-zero exit must not record Green.
    not_green = record(repo, log_xctest_green, 1, other)
    assert not_green["phase"] != "green", not_green
    refactor = handle({"hook_event_name": "PreToolUse", "cwd": str(repo), "toolInput": {"file_path": f"{pkg}/Sources/A.swift"}})
    assert refactor == 0, refactor

    # 2. Swift Testing @Test Red -> Green, including a parameterized failure.
    (repo / pkg / "Tests" / "ATests.swift").write_text("import Testing\n@Test func pilot() {}\n")
    parameterized = record(repo, log_parameterized, 1, pkg)
    assert parameterized["phase"] == "red", parameterized
    assert any("values" in name for name in parameterized["failing"]), parameterized
    swift_red = record(repo, log_swift_red, 1, pkg)
    assert swift_red["phase"] == "red" and "pilot()" in swift_red["failing"], swift_red
    swift_green = record(repo, log_swift_green, 0, pkg)
    assert swift_green["phase"] == "green", swift_green

    # 3. Mixed XCTest pass + Swift Testing failure stays Red.
    (repo / pkg / "Tests" / "ATests.swift").write_text("import Testing\n@Test func boom() {}\n")
    mixed = record(repo, log_mixed, 1, pkg)
    assert mixed["phase"] == "red", mixed
    assert "boom()" in mixed["failing"], mixed
    assert mixed["executed"] == 3, mixed

    # 4. A filter that matches 0 tests is rejected and stores neither Red nor Green.
    before = load_pkg(repo, pkg)["phase"]
    rejected = record(repo, log_zero_xc, 0, pkg)
    assert rejected["phase"] == "rejected" and rejected["advanced"] is False, rejected
    assert load_pkg(repo, pkg)["phase"] == before
    rejected_swift = record(repo, log_zero_swift, 0, pkg)
    assert rejected_swift["phase"] == "rejected", rejected_swift
    assert load_pkg(repo, pkg)["phase"] == before

    # 5. Tests/ compile error is Red. Sources/ and Package.swift errors are blocked.
    (repo / pkg / "Tests" / "ATests.swift").write_text("import XCTest\nlet x: Missing\n")
    tests_red = record(repo, log_tests_compile, 1, pkg)
    assert tests_red["phase"] == "red", tests_red
    assert any("Tests/ATests.swift:2:5" in item for item in tests_red["failing"]), tests_red
    held = load_pkg(repo, pkg)
    sources_blocked = record(repo, log_sources_compile, 1, pkg)
    assert sources_blocked["phase"] == "blocked" and sources_blocked["advanced"] is False, sources_blocked
    assert load_pkg(repo, pkg)["phase"] == held["phase"]
    assert load_pkg(repo, pkg)["recordedAt"] == held["recordedAt"]
    manifest_blocked = record(repo, log_manifest, 1, pkg)
    assert manifest_blocked["phase"] == "blocked", manifest_blocked
    assert load_pkg(repo, pkg)["phase"] == "red"
    fresh = record(
        repo,
        "Apps/CueFlux/Mojave/Sources/A.swift:1:1: error: cannot find 'Missing' in scope\n",
        1,
        "Apps/CueFlux/Mojave",
    )
    assert fresh["phase"] == "blocked" and fresh["advanced"] is False, fresh
    assert load_pkg(repo, "Apps/CueFlux/Mojave") is None

    # 6. Multi-package isolation: MediaForge Red does not unlock MKVForge.
    record(repo, log_xctest_red, 1, pkg)
    denied_other = handle(
        {
            "hook_event_name": "PreToolUse",
            "cwd": str(repo),
            "toolInput": {"file_path": f"{other}/Sources/A.swift"},
        }
    )
    assert denied_other == 2, denied_other
    (repo / other / "Tests" / "ATests.swift").write_text("import XCTest\nfunc testSnap() {}\n")
    other_red = record(repo, log_xctest_red, 1, other)
    assert other_red["phase"] == "red", other_red
    assert load_pkg(repo, pkg)["phase"] == "red"
    assert handle({"hook_event_name": "PreToolUse", "cwd": str(repo), "toolInput": {"file_path": f"{other}/Sources/A.swift"}}) == 0
    mojave_denied = handle(
        {
            "hook_event_name": "PreToolUse",
            "cwd": str(repo),
            "toolInput": {"file_path": "Apps/CueFlux/Mojave/Sources/A.swift"},
        }
    )
    assert mojave_denied == 2, mojave_denied

    # Inner-loop gate, exemptions, and ignored MP4ToMKV.
    verify_denied = handle(
        {
            "hook_event_name": "PreToolUse",
            "cwd": str(repo),
            "toolInput": {"command": "./scripts/verify-linux.sh all"},
        }
    )
    assert verify_denied == 2, verify_denied
    verify_one = handle(
        {
            "hook_event_name": "PreToolUse",
            "cwd": str(repo),
            "toolInput": {"command": "./scripts/verify-linux.sh mkvforge"},
        }
    )
    assert verify_one == 0, verify_one
    for exempt in ("docs/note.md", ".github/workflows/ci.yml", "scripts/bump-version.sh", "AGENTS.md"):
        allowed = handle(
            {
                "hook_event_name": "PreToolUse",
                "cwd": str(repo),
                "toolInput": {"file_path": exempt},
            }
        )
        assert allowed == 0, exempt
    ignored = handle(
        {
            "hook_event_name": "PreToolUse",
            "cwd": str(repo),
            "toolInput": {"file_path": "Apps/MP4ToMKV/Sources/A.swift"},
        }
    )
    assert ignored == 0, ignored

    # Stop refuses uncovered production edits and allows a matching Green tree.
    assert handle({"hook_event_name": "Stop", "cwd": str(repo)}) == 2
    (repo / other / "Sources" / "A.swift").write_text("let a = 2\n")
    record(repo, log_xctest_green, 0, other)
    record(repo, log_xctest_green, 0, pkg)
    assert handle({"hook_event_name": "Stop", "cwd": str(repo)}) == 0

    print("tdd-guard self-test passed")
    return 0


def main(argv: list[str]) -> int:
    if len(argv) > 1 and argv[1] == "record":
        return cmd_record(argv[2:])
    if len(argv) > 1 and argv[1] == "self-test":
        return self_test()
    if len(argv) > 1 and argv[1] not in ("hook",):
        print("usage: tdd_guard.py [hook|record|self-test]", file=sys.stderr)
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
