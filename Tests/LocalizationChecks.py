"""Offline String Catalog and hard-coded user-facing string checks. Run from the repository root."""
import json
from pathlib import Path
import re
import sys

CATALOG_PATH = Path("Blot/Localizable.xcstrings")
UI_ROOTS = [Path("Blot"), Path("Share")]

# SwiftUI APIs whose first string argument is user-facing and should be localized.
USER_FACING_CALLS = (
    "Text",
    "Button",
    "Label",
    "TextField",
    "Section",
    "Toggle",
    "DisclosureGroup",
    "ContentUnavailableView",
    "ProgressView",
    "navigationTitle",
    "accessibilityLabel",
    "accessibilityHint",
    "accessibilityValue",
    "alert",
    "confirmationDialog",
)

# Directional SF Symbols that do not mirror automatically in right-to-left layouts.
DIRECTIONAL_SYMBOLS = ("chevron.right", "chevron.left")


def strip_comments(source: str) -> str:
    """Remove Swift line and block comments while preserving line numbers."""
    out = []
    i = 0
    n = len(source)
    in_string = False
    triple = False
    while i < n:
        ch = source[i]
        if in_string:
            out.append(ch)
            if ch == "\\" and i + 1 < n:
                out.append(source[i + 1])
                i += 2
                continue
            if triple and source[i : i + 3] == '"""':
                out.append('""')
                i += 3
                in_string = False
                triple = False
                continue
            if not triple and ch == '"':
                in_string = False
            i += 1
            continue
        if source[i : i + 2] == "//":
            while i < n and source[i] != "\n":
                i += 1
            continue
        if source[i : i + 2] == "/*":
            depth = 1
            i += 2
            while i < n and depth > 0:
                if source[i : i + 2] == "/*":
                    depth += 1
                    i += 2
                elif source[i : i + 2] == "*/":
                    depth -= 1
                    i += 2
                else:
                    if source[i] == "\n":
                        out.append("\n")
                    i += 1
            continue
        if source[i : i + 3] == '"""':
            in_string = True
            triple = True
            out.append('"""')
            i += 3
            continue
        if ch == '"':
            in_string = True
            out.append(ch)
            i += 1
            continue
        out.append(ch)
        i += 1
    return "".join(out)


def parse_string_literal(text: str, start: int):
    """Parse a Swift single-line string literal starting at quote index `start`.

    Returns (raw_content, end_index_after_quote, has_interpolation) or None.
    """
    n = len(text)
    if start >= n or text[start] != '"':
        return None
    if text[start : start + 3] == '"""':
        return None
    i = start + 1
    chars = []
    has_interpolation = False
    while i < n:
        ch = text[i]
        if ch == "\n":
            return None
        if ch == "\\" and i + 1 < n:
            nxt = text[i + 1]
            if nxt == "(":
                has_interpolation = True
                depth = 1
                i += 2
                while i < n and depth > 0:
                    if text[i] == "(":
                        depth += 1
                    elif text[i] == ")":
                        depth -= 1
                    i += 1
                continue
            escapes = {"n": "\n", "t": "\t", "r": "\r", '"': '"', "\\": "\\"}
            chars.append(escapes.get(nxt, nxt))
            i += 2
            continue
        if ch == '"':
            return ("".join(chars), i + 1, has_interpolation)
        chars.append(ch)
        i += 1
    return None


def find_matching_paren(text: str, open_idx: int) -> int:
    """Return index of matching ')' for '(' at open_idx, or -1."""
    n = len(text)
    depth = 0
    i = open_idx
    in_string = False
    while i < n:
        ch = text[i]
        if in_string:
            if ch == "\\" and i + 1 < n:
                i += 2
                continue
            if ch == '"':
                in_string = False
            i += 1
            continue
        if ch == '"':
            in_string = True
        elif ch == "(":
            depth += 1
        elif ch == ")":
            depth -= 1
            if depth == 0:
                return i
        i += 1
    return -1


def first_argument(arg_list: str) -> str:
    """Return the first top-level argument inside a call's parentheses."""
    depth = 0
    in_string = False
    i = 0
    while i < len(arg_list):
        ch = arg_list[i]
        if in_string:
            if ch == "\\" and i + 1 < len(arg_list):
                i += 2
                continue
            if ch == '"':
                in_string = False
            i += 1
            continue
        if ch == '"':
            in_string = True
        elif ch in "([{":
            depth += 1
        elif ch in ")]}":
            depth -= 1
        elif ch == "," and depth == 0:
            return arg_list[:i]
        i += 1
    return arg_list


def has_top_level_plus_with_literal(expr: str) -> bool:
    """Return True if expr concatenates a string literal with `+` at top level."""
    depth = 0
    in_string = False
    has_quote = False
    has_plus = False
    i = 0
    while i < len(expr):
        ch = expr[i]
        if in_string:
            if ch == "\\" and i + 1 < len(expr):
                i += 2
                continue
            if ch == '"':
                in_string = False
            i += 1
            continue
        if ch == '"':
            in_string = True
            has_quote = True
        elif ch in "([{":
            depth += 1
        elif ch in ")]}":
            depth -= 1
        elif ch == "+" and depth == 0:
            has_plus = True
        i += 1
    return has_quote and has_plus


def line_number(source: str, offset: int) -> int:
    return source.count("\n", 0, offset) + 1


def check_catalog() -> dict:
    assert CATALOG_PATH.is_file(), f"Missing {CATALOG_PATH}"
    catalog = json.loads(CATALOG_PATH.read_text(encoding="utf-8"))
    assert catalog.get("sourceLanguage") == "en", "Localizable.xcstrings sourceLanguage must be en"
    assert catalog.get("version") == "1.0", "Unexpected String Catalog version"
    strings = catalog.get("strings")
    assert isinstance(strings, dict) and len(strings) > 0, "Localizable.xcstrings has no strings"

    for key, entry in strings.items():
        locs = entry.get("localizations", {})
        extra_langs = set(locs.keys()) - {"en"}
        assert not extra_langs, f"Expected English-only catalog for now, found {extra_langs} in {key!r}"
        en = locs.get("en", {})
        plural = en.get("variations", {}).get("plural")
        if plural is not None:
            assert "one" in plural and "other" in plural, f"Incomplete plural forms for {key!r}"
        for sub_name, sub in en.get("substitutions", {}).items():
            sub_plural = sub.get("variations", {}).get("plural")
            if sub_plural is not None:
                assert "one" in sub_plural and "other" in sub_plural, (
                    f"Incomplete plural substitution {sub_name!r} for {key!r}"
                )
    return strings


def ui_swift_files() -> list[Path]:
    files = []
    for root in UI_ROOTS:
        for path in sorted(root.glob("*.swift")):
            text = path.read_text(encoding="utf-8")
            if "import SwiftUI" in text or path == Path("Share/ShareViewController.swift"):
                files.append(path)
    return files


def check_ui_files(catalog_keys: set[str]) -> list[str]:
    errors = []
    call_pattern = re.compile(
        r"(?<![A-Za-z0-9_])(" + "|".join(USER_FACING_CALLS) + r")\s*\("
    )
    localized_pattern = re.compile(r"String\s*\(\s*localized\s*:\s*")

    for path in ui_swift_files():
        raw = path.read_text(encoding="utf-8")
        cleaned = strip_comments(raw)

        # 1. Check directional SF Symbols that do not mirror in RTL.
        for symbol in DIRECTIONAL_SYMBOLS:
            needle = f'"{symbol}"'
            pos = cleaned.find(needle)
            while pos != -1:
                errors.append(
                    f"{path}:{line_number(cleaned, pos)}: use semantic SF Symbol instead of {needle}"
                )
                pos = cleaned.find(needle, pos + len(needle))

        # 2. Check user-facing SwiftUI calls for concatenation, verbatim literals, and missing catalog keys.
        for match in call_pattern.finditer(cleaned):
            name = match.group(1)
            open_idx = match.end() - 1
            close_idx = find_matching_paren(cleaned, open_idx)
            if close_idx == -1:
                continue
            args = cleaned[open_idx + 1 : close_idx]
            first = first_argument(args).strip()
            ln = line_number(cleaned, match.start())

            # Skip labeled parameters other than verbatim: / title:
            if name == "Text" and first.startswith("verbatim:"):
                val = first[len("verbatim:") :].strip()
                if val.startswith('"') or has_top_level_plus_with_literal(val):
                    errors.append(
                        f"{path}:{ln}: Text(verbatim:) should not wrap a hard-coded user-facing literal"
                    )
                continue

            if ":" in first and not first.startswith('"'):
                label = first.split(":", 1)[0].strip()
                if re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*", label):
                    continue

            if has_top_level_plus_with_literal(first):
                errors.append(
                    f"{path}:{ln}: concatenated user-facing string in {name}(...); use localized interpolation"
                )
                continue

            if first.startswith('"'):
                parsed = parse_string_literal(first, 0)
                if parsed is not None:
                    value, end_idx, has_interp = parsed
                    if end_idx == len(first) and not has_interp:
                        if value and value not in catalog_keys:
                            errors.append(
                                f"{path}:{ln}: user-facing literal {value!r} in {name}(...) missing from {CATALOG_PATH}"
                            )

        # 3. Check String(localized: "...") non-interpolated keys exist in catalog.
        for match in localized_pattern.finditer(cleaned):
            idx = match.end()
            if idx < len(cleaned) and cleaned[idx] == '"':
                parsed = parse_string_literal(cleaned, idx)
                if parsed is not None:
                    value, _, has_interp = parsed
                    if not has_interp and value and value not in catalog_keys:
                        ln = line_number(cleaned, match.start())
                        errors.append(
                            f"{path}:{ln}: String(localized: {value!r}) missing from {CATALOG_PATH}"
                        )

    return errors


def main() -> int:
    strings = check_catalog()
    errors = check_ui_files(set(strings.keys()))
    if errors:
        for err in errors:
            print(err, file=sys.stderr)
        return 1
    print(f"String Catalog ({len(strings)} keys) and hard-coded user-facing string checks passed")
    return 0


if __name__ == "__main__":
    sys.exit(main())
