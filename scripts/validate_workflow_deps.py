#!/usr/bin/env python3
"""Validate tracked workflow scripts and transitive local dependencies."""

from __future__ import annotations

import re
import subprocess
import sys
from pathlib import Path

PATH_TOKEN = re.compile(
    r"(?<![A-Za-z0-9_])"
    r"(?P<path>(?:\./)?(?:\.github/workflows|scripts|app|functions|gradle/wrapper)/[A-Za-z0-9_.*?/-]+"
    r"|(?:\./)?(?:release\.sh|gradlew|firebase\.json|firestore\.rules|gradle\.properties))"
    r"(?![A-Za-z0-9_-])"
)
GENERATED_INPUTS = {"app/google-services.json"}
GENERATED_PREFIXES = ("app/build/",)


def _expand_reference(root: Path, reference: str) -> tuple[list[Path], str | None]:
    normalized = reference.removeprefix("./")
    candidate = Path(normalized)
    if candidate.is_absolute() or ".." in candidate.parts:
        return [], f"unsafe workflow dependency path: {reference}"

    matches = sorted(root.glob(normalized)) if any(char in normalized for char in "*?[") else [root / normalized]
    matches = [path for path in matches if path.exists()]
    while not matches and normalized.endswith((".", ",", ";", ":")):
        normalized = normalized[:-1]
        matches = sorted(root.glob(normalized)) if any(char in normalized for char in "*?[") else [root / normalized]
        matches = [path for path in matches if path.exists()]
    if not matches:
        return [], f"referenced path is missing: {reference}"

    expanded: list[Path] = []
    for path in matches:
        if path.is_dir():
            expanded.extend(
                sorted(
                    item
                    for item in path.rglob("*")
                    if item.is_file()
                    and "__pycache__" not in item.parts
                    and item.suffix not in {".pyc", ".pyo"}
                )
            )
        elif path.is_file():
            expanded.append(path)
    return expanded, None


def collect_dependencies(root: Path) -> tuple[set[str], set[str], list[str]]:
    workflow_dir = root / ".github" / "workflows"
    workflows = sorted(
        path for path in workflow_dir.glob("*") if path.suffix in {".yml", ".yaml"}
    )
    dependencies: set[str] = {path.relative_to(root).as_posix() for path in workflows}
    directly_executed: set[str] = set()
    errors: list[str] = []
    pending = list(workflows)
    scanned: set[str] = set()

    while pending:
        current = pending.pop()
        relative_current = current.relative_to(root).as_posix()
        if relative_current in scanned:
            continue
        scanned.add(relative_current)
        try:
            text = current.read_text(encoding="utf-8")
        except OSError as error:
            errors.append(f"cannot read {relative_current}: {error}")
            continue

        for match in PATH_TOKEN.finditer(text):
            reference = match.group("path")
            normalized_reference = reference.removeprefix("./")
            if normalized_reference in GENERATED_INPUTS or normalized_reference.startswith(GENERATED_PREFIXES):
                continue
            found, error = _expand_reference(root, reference)
            if error:
                errors.append(f"{relative_current}: {error}")
                continue
            token_line_start = text.rfind("\n", 0, match.start()) + 1
            token_line_end = text.find("\n", match.end())
            if token_line_end < 0:
                token_line_end = len(text)
            line = text[token_line_start:token_line_end]
            direct = reference.startswith("./") and bool(
                re.search(r"(?:^|[\s'\"])" + re.escape(reference) + r"(?=\s|['\"]|$)", line)
            ) and not bool(re.search(r"(?:\[\[\s+|\s)(?:-f|-x)\s+" + re.escape(reference), line))
            for path in found:
                relative = path.relative_to(root).as_posix()
                dependencies.add(relative)
                if direct:
                    directly_executed.add(relative)
                if path.suffix == ".sh" and "scripts/tests/" not in relative:
                    pending.append(path)

    return dependencies, directly_executed, errors


def validate(root: Path, tracked: set[str]) -> tuple[list[str], list[str]]:
    dependencies, directly_executed, errors = collect_dependencies(root)
    problems = list(errors)
    changed_dependencies: list[str] = []

    for relative in sorted(dependencies):
        path = root / relative
        if not path.exists():
            problems.append(f"missing dependency: {relative}")
            continue
        if relative not in tracked:
            problems.append(f"workflow dependency is not tracked by Git: {relative}")
        if relative in directly_executed and not (path.stat().st_mode & 0o111):
            problems.append(f"directly executed workflow dependency is not executable: {relative}")

        status = subprocess.run(
            ["git", "status", "--porcelain", "--", relative],
            cwd=root,
            check=False,
            capture_output=True,
            text=True,
        )
        if status.returncode == 0 and status.stdout.strip():
            changed_dependencies.append(relative)

    return problems, changed_dependencies


def main() -> int:
    root = Path(__file__).resolve().parents[1]
    tracked_result = subprocess.run(
        ["git", "ls-files", "-z"],
        cwd=root,
        check=False,
        capture_output=True,
    )
    if tracked_result.returncode != 0:
        print("FAIL: git ls-files could not inspect workflow dependency tracking.", file=sys.stderr)
        return 1
    tracked = {
        item.decode("utf-8")
        for item in tracked_result.stdout.split(b"\0")
        if item
    }

    problems, changed = validate(root, tracked)
    dependencies, directly_executed, _ = collect_dependencies(root)
    print("WORKFLOW DEPENDENCY INVENTORY")
    for relative in sorted(dependencies):
        path = root / relative
        tracking = "TRACKED" if relative in tracked else "UNTRACKED"
        executable = "EXECUTABLE" if path.exists() and path.stat().st_mode & 0o111 else "not-executable"
        direct = "direct-exec-required" if relative in directly_executed else "invoked-through-interpreter"
        print(f"  {tracking:9} {executable:13} {direct:24} {relative}")

    print("\nSTAGING MANIFEST (printed only; nothing was staged):")
    if changed:
        for relative in changed:
            print(f"  git add -- {relative}")
    else:
        print("  No modified workflow dependencies.")

    if problems:
        print("\nFAIL: workflow dependency validation found:")
        for problem in sorted(set(problems)):
            print(f"  - {problem}")
        return 1

    print("\nPASS: every workflow script dependency exists, is tracked, and has required executable permissions.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
