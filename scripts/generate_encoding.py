# /// script
# requires-python = ">=3.11"
# dependencies = ["pypinyin==0.55.0"]
# ///
"""Generate the single canonical bim encoding resource.

The CCL frequency snapshot and pypinyin version are pinned so that a released
encoding does not move when an upstream file or dependency changes. Every valid
Xiaohe anchor first receives a matching character. Remaining two-key slots go
to the highest-frequency characters, and all other characters use three-key
slots, filling the complete 4056-code space.
"""

import argparse
import csv
import hashlib
import io
import json
import sys
import urllib.request
from pathlib import Path

from pypinyin import Style, lazy_pinyin

REPOSITORY_ROOT = Path(__file__).resolve().parents[1]
OUTPUT_PATH = REPOSITORY_ROOT / "bim-core/Sources/BimEngine/encoding_table.json"

SOURCE_SNAPSHOT = "2026-07-24"
SOURCE_URL = "https://corpus.pku.edu.cn/statistics/xiandai_char_freq/xiandai_chinese.csv"
SOURCE_SHA256 = "5323454f1af944a0a8ccd4a568de2beb873da053c354364167e9700e3f05aeaf"

# TODO: Obtain commercial product-use authorization or replace the CCL source
# before distributing a commercial build.
# TODO: Decide whether the release table should filter the raw CCL ranking
# through the Table of General Standard Chinese Characters before assigning codes.

LETTERS = tuple("abcdefghijklmnopqrstuvwxyz")
CONTROL_PRIORITY = (";", " ", "'", ",", ".")
TWO_KEY_CAPACITY = len(LETTERS) ** 2
THREE_KEY_CAPACITY = len(LETTERS) ** 2 * len(CONTROL_PRIORITY)
TOTAL_CAPACITY = TWO_KEY_CAPACITY + THREE_KEY_CAPACITY

KEY_ROW = {
    "a": 1, "s": 1, "d": 1, "f": 1, "g": 1,
    "h": 1, "j": 1, "k": 1, "l": 1,
    "q": 2, "w": 2, "e": 2, "r": 2, "t": 2,
    "y": 2, "u": 2, "i": 2, "o": 2, "p": 2,
    "z": 3, "x": 3, "c": 3, "v": 3, "b": 3, "n": 3, "m": 3,
}

XIAOHE_INITIAL = {
    "b": "b", "p": "p", "m": "m", "f": "f",
    "d": "d", "t": "t", "n": "n", "l": "l",
    "g": "g", "k": "k", "h": "h",
    "j": "j", "q": "q", "x": "x",
    "zh": "v", "ch": "i", "sh": "u",
    "z": "z", "c": "c", "s": "s",
    "r": "r", "y": "y", "w": "w",
}

XIAOHE_FINAL = {
    "a": "a", "o": "o", "e": "e", "i": "i", "u": "u", "v": "v",
    "ei": "w", "ai": "d", "ao": "c", "ou": "z",
    "iu": "q", "ie": "p", "ia": "x", "ua": "x", "uo": "o",
    "ui": "v", "ue": "t", "ve": "t",
    "an": "j", "en": "f", "in": "b", "un": "y", "vn": "y",
    "uan": "r", "van": "r", "ian": "m", "ang": "h", "eng": "g",
    "ing": "k", "ong": "s", "iong": "s", "iang": "l", "uang": "l",
    "iao": "n", "uai": "k", "er": "r",
}

ZERO_INITIAL = {
    "a": ("a", "a"), "o": ("o", "o"), "e": ("e", "e"),
    "ai": ("a", "i"), "ei": ("e", "i"), "ao": ("a", "o"),
    "ou": ("o", "u"), "an": ("a", "n"), "en": ("e", "n"),
    "er": ("e", "r"),
    "yi": ("y", "i"), "ya": ("y", "a"), "ye": ("y", "e"),
    "wu": ("w", "u"), "wa": ("w", "a"), "wo": ("w", "o"),
    "ang": ("a", "h"), "eng": ("e", "g"),
    "yao": ("y", "c"), "you": ("y", "z"), "yan": ("y", "j"),
    "yin": ("y", "b"), "yue": ("y", "t"), "yun": ("y", "y"),
    "ying": ("y", "k"), "wai": ("w", "d"), "wei": ("w", "w"),
    "wan": ("w", "j"), "wen": ("w", "f"), "yang": ("y", "h"),
    "yong": ("y", "s"), "yuan": ("y", "r"), "wang": ("w", "h"),
    "weng": ("w", "g"),
}

PAIRED_SYLLABLE_CODES = {
    "ju": (("j", "u"), ("j", "v")),
    "qu": (("q", "u"), ("q", "v")),
    "xu": (("x", "u"), ("x", "v")),
}

HAN_RANGES = (
    (0x3400, 0x4DBF),
    (0x4E00, 0x9FFF),
    (0xF900, 0xFAFF),
    (0x20000, 0x323AF),
)

Slot = tuple[str, ...]
Entry = tuple[str, str]


def is_single_han(value: str) -> bool:
    return len(value) == 1 and any(start <= ord(value) <= end for start, end in HAN_RANGES)


def pinyin_to_xiaohe(syllable: str) -> tuple[str, str] | None:
    """Convert one pinyin syllable to its two-key Xiaohe anchor."""
    syllable = syllable.lower().replace("ü", "v").replace("u:", "v")
    if syllable in ZERO_INITIAL:
        return ZERO_INITIAL[syllable]

    initial = next(
        (candidate for candidate in sorted(XIAOHE_INITIAL, key=len, reverse=True)
         if syllable.startswith(candidate)),
        None,
    )
    if initial is None:
        return None

    final = syllable[len(initial):]
    second_key = XIAOHE_FINAL.get(final)
    return None if second_key is None else (XIAOHE_INITIAL[initial], second_key)


def ergonomic_score(slot: Slot) -> int:
    return sum(KEY_ROW.get(key, 0) for key in slot)


def source_bytes(source_file: Path | None) -> bytes:
    if source_file is not None:
        data = source_file.read_bytes()
    else:
        print(f"Downloading pinned CCL frequency snapshot from {SOURCE_SNAPSHOT}...")
        with urllib.request.urlopen(SOURCE_URL, timeout=30) as response:
            data = response.read()

    digest = hashlib.sha256(data).hexdigest()
    if digest != SOURCE_SHA256:
        raise ValueError(f"Frequency source SHA-256 mismatch: expected {SOURCE_SHA256}, got {digest}")
    return data


def parse_frequency_list(data: bytes) -> list[str]:
    rows = csv.DictReader(io.StringIO(data.decode("utf-8-sig")))
    if rows.fieldnames != ["Character", "Count"]:
        raise ValueError(f"Unexpected frequency source columns: {rows.fieldnames}")

    source_rows = list(rows)
    if not source_rows or (source_rows[-1].get("Character") or "").strip() != "合计":
        raise ValueError("Frequency source is missing its final total row")

    try:
        expected_total = int((source_rows[-1].get("Count") or "").strip())
    except ValueError as error:
        raise ValueError("Frequency source has an invalid total count") from error

    characters: list[str] = []
    counts: list[int] = []
    seen: set[str] = set()
    for line_number, row in enumerate(source_rows[:-1], start=2):
        character = (row.get("Character") or "").strip()
        if not is_single_han(character):
            raise ValueError(f"Invalid Han character at source line {line_number}")
        if character in seen:
            raise ValueError(f"Duplicate character at source line {line_number}: {character}")
        try:
            count = int((row.get("Count") or "").strip())
        except ValueError as error:
            raise ValueError(f"Invalid count at source line {line_number}") from error
        if count <= 0:
            raise ValueError(f"Non-positive count at source line {line_number}")
        if counts and count > counts[-1]:
            raise ValueError(f"Frequency source is not descending at line {line_number}")

        seen.add(character)
        characters.append(character)
        counts.append(count)

    if sum(counts) != expected_total:
        raise ValueError(
            f"Frequency total mismatch: expected {expected_total}, got {sum(counts)}"
        )
    return characters


def load_frequency_list(source_file: Path | None = None) -> list[str]:
    characters = parse_frequency_list(source_bytes(source_file))
    if len(characters) < TOTAL_CAPACITY:
        raise ValueError(f"Frequency source contains only {len(characters)} valid unique Han characters")
    print(f"Loaded {len(characters)} valid unique Han characters")
    return characters[:TOTAL_CAPACITY]


def pick(slots: list[Slot], used: set[Slot]) -> Slot | None:
    while slots:
        slot = slots.pop(0)
        if slot not in used:
            return slot
    return None


def pronunciation_maps(
    characters: list[str],
) -> tuple[dict[str, str], dict[str, tuple[str, str] | None]]:
    syllables: dict[str, str] = {}
    anchors: dict[str, tuple[str, str] | None] = {}
    for character in characters:
        pinyin = lazy_pinyin(character, style=Style.NORMAL)
        syllable = pinyin[0].lower() if pinyin else ""
        syllables[character] = syllable
        anchors[character] = pinyin_to_xiaohe(syllable)
    return syllables, anchors


def semantic_two_key_assignments(
    characters: list[str],
    syllables: dict[str, str],
    anchors: dict[str, tuple[str, str] | None],
) -> dict[str, Slot]:
    """Choose one frequency-first representative for every semantic slot."""
    encoding: dict[str, Slot] = {}
    used: set[Slot] = set()

    # The alternate u-umlaut forms need two distinct representatives.
    for syllable, codes in PAIRED_SYLLABLE_CODES.items():
        if codes[0] != pinyin_to_xiaohe(syllable):
            raise ValueError(f"Primary paired slot does not match {syllable}")
        if len(set(codes)) != len(codes) or any(code in used for code in codes):
            raise ValueError(f"Paired slots collide for {syllable}")
        matches = [character for character in characters if syllables[character] == syllable]
        if len(matches) < len(codes):
            raise ValueError(f"Not enough {syllable} characters for paired slots")
        for character, code in zip(matches[:len(codes)], codes, strict=True):
            encoding[character] = code
            used.add(code)

    for character in characters:
        anchor = anchors[character]
        if character not in encoding and anchor is not None and anchor not in used:
            encoding[character] = anchor
            used.add(anchor)

    return encoding


def generate_encoding_table(characters: list[str]) -> list[Entry]:
    if len(characters) != TOTAL_CAPACITY:
        raise ValueError(f"Expected exactly {TOTAL_CAPACITY} characters, got {len(characters)}")

    syllables, anchors = pronunciation_maps(characters)
    encoding = semantic_two_key_assignments(characters, syllables, anchors)
    if len(encoding) > TWO_KEY_CAPACITY:
        raise ValueError("Semantic anchors exceed two-key capacity")
    used = set(encoding.values())

    free_two_by_first = {
        first: sorted(
            [(first, second) for second in LETTERS if (first, second) not in used],
            key=ergonomic_score,
        )
        for first in LETTERS
    }
    free_two_global = sorted(
        [(first, second) for first in LETTERS for second in LETTERS if (first, second) not in used],
        key=ergonomic_score,
    )

    for character in characters:
        if len(encoding) == TWO_KEY_CAPACITY:
            break
        if character in encoding:
            continue
        anchor = anchors[character]
        slot = pick(free_two_by_first[anchor[0]], used) if anchor is not None else None
        slot = slot or pick(free_two_global, used)
        if slot is None:
            raise ValueError(f"No two-key slot available for {character}")
        encoding[character] = slot
        used.add(slot)

    free_three_by_ends: dict[tuple[str, str], list[Slot]] = {}
    for first in LETTERS:
        for third in LETTERS:
            free_three_by_ends[(first, third)] = [
                (first, control, third) for control in CONTROL_PRIORITY
            ]

    free_three_by_first = {
        first: sorted(
            [
                (first, control, third)
                for control in CONTROL_PRIORITY
                for third in LETTERS
            ],
            key=ergonomic_score,
        )
        for first in LETTERS
    }
    free_three_global = sorted(
        [
            (first, control, third)
            for first in LETTERS
            for control in CONTROL_PRIORITY
            for third in LETTERS
        ],
        key=ergonomic_score,
    )

    for character in characters:
        if character in encoding:
            continue
        anchor = anchors[character]
        slot = pick(free_three_by_ends[anchor], used) if anchor is not None else None
        if slot is None and anchor is not None:
            slot = pick(free_three_by_first[anchor[0]], used)
        slot = slot or pick(free_three_global, used)
        if slot is None:
            raise ValueError(f"No three-key slot available for {character}")
        encoding[character] = slot
        used.add(slot)

    return [(character, "".join(encoding[character])) for character in characters]


def validate_entries(entries: list[Entry]) -> None:
    if len(entries) != TOTAL_CAPACITY:
        raise ValueError(f"Expected {TOTAL_CAPACITY} entries, got {len(entries)}")

    characters = [character for character, _ in entries]
    codes = [code for _, code in entries]
    if len(set(characters)) != TOTAL_CAPACITY or not all(map(is_single_han, characters)):
        raise ValueError("Characters must be unique single Han characters")
    if len(set(codes)) != TOTAL_CAPACITY:
        raise ValueError("Encoding codes must be unique")

    def valid_code(code: str) -> bool:
        return (
            len(code) == 2 and all(key in LETTERS for key in code)
        ) or (
            len(code) == 3
            and code[0] in LETTERS
            and code[1] in CONTROL_PRIORITY
            and code[2] in LETTERS
        )

    if not all(map(valid_code, codes)):
        raise ValueError("Encoding contains a code outside the bim grammar")
    if sum(len(code) == 2 for code in codes) != TWO_KEY_CAPACITY:
        raise ValueError(f"Expected exactly {TWO_KEY_CAPACITY} two-key entries")
    if sum(len(code) == 3 for code in codes) != THREE_KEY_CAPACITY:
        raise ValueError(f"Expected exactly {THREE_KEY_CAPACITY} three-key entries")

    if entries != generate_encoding_table(characters):
        raise ValueError("Encoding does not match the deterministic allocation")


def read_entries(path: Path) -> list[Entry]:
    payload = json.loads(path.read_text(encoding="utf-8"))
    if not isinstance(payload, list):
        raise ValueError("Canonical encoding resource must be an ordered JSON array")
    return [(entry["character"], entry["code"]) for entry in payload]


def write_entries(entries: list[Entry]) -> None:
    lines = [
        "  " + json.dumps(
            {"character": character, "code": code},
            ensure_ascii=False,
            separators=(",", ":"),
        )
        for character, code in entries
    ]
    OUTPUT_PATH.write_text("[\n" + ",\n".join(lines) + "\n]\n", encoding="utf-8")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source-file", type=Path, help="Use the pinned CCL CSV from a local file")
    parser.add_argument("--check", action="store_true", help="Validate the canonical resource only")
    args = parser.parse_args()

    if args.check:
        entries = read_entries(OUTPUT_PATH)
        validate_entries(entries)
        print(f"OK: all {len(entries)} encoding slots are assigned")
        return

    characters = load_frequency_list(args.source_file)
    entries = generate_encoding_table(characters)
    validate_entries(entries)
    write_entries(entries)

    print(f"Output: {OUTPUT_PATH}")
    print(f"Characters: {len(entries)}")
    print(f"Two-key entries: {TWO_KEY_CAPACITY}")
    print(f"Three-key entries: {THREE_KEY_CAPACITY}")
    by_code = {code: character for character, code in entries}
    for primary, alternate in PAIRED_SYLLABLE_CODES.values():
        for code in ("".join(primary), "".join(alternate)):
            print(f"  {code} -> {by_code[code]}")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError) as error:
        print(f"error: {error}", file=sys.stderr)
        raise SystemExit(1) from error
