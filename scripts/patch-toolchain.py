#!/usr/bin/env python3
"""Validate or patch the mpv-specific reset logic in the pinned toolchain."""

from pathlib import Path
import sys


def replace_once(source: str, old: str, new: str, label: str) -> str:
    count = source.count(old)
    if count != 1:
        raise SystemExit(f"{label}: expected exactly one match, found {count}")
    return source.replace(old, new, 1)


def main() -> None:
    check_only = len(sys.argv) == 3 and sys.argv[1] == "--check"
    if check_only:
        path = Path(sys.argv[2])
    elif len(sys.argv) == 2:
        path = Path(sys.argv[1])
    else:
        raise SystemExit("Usage: patch-toolchain.py [--check] <path-to-custom_steps.cmake>")

    source = path.read_text(encoding="utf-8")
    new_logic = """    if("${_name}" STREQUAL "mpv" AND NOT "${git_tag}" STREQUAL "")
        set(reset "${git_tag}")
        set(reset_check "${git_tag}")
    elseif("${git_remote_name}" STREQUAL "" AND NOT "${git_tag}" STREQUAL "")
        # GIT_REMOTE_NAME is not set when commit hash is specified
        set(reset "")
        set(reset_check "@{u}")
    elseif(NOT "${git_reset}" STREQUAL "")
        set(reset "${git_reset}")
        set(reset_check "@{u}")
    else()
        set(reset "@{u}") # eg: origin/master
        set(reset_check "@{u}")
    endif()"""
    new_check = r"$(git -C ${source_dir} rev-parse ${reset_check})"

    if new_logic in source and new_check in source:
        print(f"{path}: already prepared")
        return

    old_logic = """    if("${git_remote_name}" STREQUAL "" AND NOT "${git_tag}" STREQUAL "")
        # GIT_REMOTE_NAME is not set when commit hash is specified
        set(reset "")
    elseif(NOT "${git_reset}" STREQUAL "")
        set(reset "${git_reset}")
    else()
        set(reset "@{u}") # eg: origin/master
    endif()"""
    transformed = replace_once(source, old_logic, new_logic, "force_rebuild_git reset selection")
    old_reset_check = r"$(git -C ${source_dir} rev-parse @{u})"
    transformed = replace_once(transformed, old_reset_check, new_check, "reset_head commit comparison")

    if new_logic not in transformed or new_check not in transformed:
        raise SystemExit("The mpv-specific pinned-commit reset logic was not applied correctly.")

    if check_only:
        print(f"{path}: source is compatible with the mpv commit pin")
        return

    path.write_text(transformed, encoding="utf-8")
    print(f"{path}: applied mpv-specific pinned-commit reset logic")


if __name__ == "__main__":
    main()
