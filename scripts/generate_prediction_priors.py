# /// script
# requires-python = ">=3.11"
# dependencies = ["opencc==1.1.9"]
# ///
"""Generate the bundled next-character prediction prior.

The source vocabulary and converter are pinned so the runtime resource cannot
drift. Only aggregate one- and two-character contexts are emitted. The source
phrases themselves never ship in the app.
"""

import argparse
import collections
import hashlib
import json
import sys
import urllib.request
from pathlib import Path

from opencc import OpenCC

REPOSITORY_ROOT = Path(__file__).resolve().parents[1]
ENCODING_PATH = REPOSITORY_ROOT / "bim-core/Sources/BimEngine/encoding_table.json"
OUTPUT_PATH = REPOSITORY_ROOT / "bim-core/Sources/BimEngine/prediction_priors.json"

SOURCE_REVISION = "e9b1a374a6ea015fca5bdd04318924b4483ac35a"
SOURCE_URL = (
    "https://raw.githubusercontent.com/rime/rime-essay/"
    f"{SOURCE_REVISION}/essay.txt"
)
SOURCE_SHA256 = "a6f8409c261e5d21bd78e6cbcde8f8e1ef7f68c07ff1c2692c07dd4ff4151cea"

MAXIMUM_PHRASE_LENGTH = 12
MINIMUM_CONTEXT_WEIGHT = 1_000
EXPECTED_CONTEXT_COUNT = 25_533
EXPECTED_CANDIDATE_COUNT = 387_989

ContextCounts = dict[str, collections.Counter[str]]


def source_bytes(source_file: Path | None) -> bytes:
    if source_file is not None:
        data = source_file.read_bytes()
    else:
        print(f"Downloading pinned Rime Essay source at {SOURCE_REVISION}...")
        # TODO: Retry incomplete responses while preserving the pinned digest check.
        with urllib.request.urlopen(SOURCE_URL, timeout=30) as response:
            data = response.read()

    digest = hashlib.sha256(data).hexdigest()
    if digest != SOURCE_SHA256:
        raise ValueError(
            f"Prediction source SHA-256 mismatch: expected {SOURCE_SHA256}, got {digest}"
        )
    return data


def load_encoding() -> tuple[set[str], dict[str, int]]:
    entries = json.loads(ENCODING_PATH.read_text(encoding="utf-8"))
    characters = [entry["character"] for entry in entries]
    return set(characters), {character: rank for rank, character in enumerate(characters)}


def aggregate(source: bytes, allowed: set[str]) -> ContextCounts:
    convert = OpenCC("t2s").convert
    counts: ContextCounts = collections.defaultdict(collections.Counter)

    for line_number, line in enumerate(source.decode("utf-8").splitlines(), start=1):
        fields = line.split("\t")
        if len(fields) != 2:
            raise ValueError(f"Invalid source row at line {line_number}")

        phrase = convert(fields[0])
        try:
            weight = int(fields[1])
        except ValueError as error:
            raise ValueError(f"Invalid source weight at line {line_number}") from error

        characters = list(phrase)
        if (
            weight <= 0
            or not 2 <= len(characters) <= MAXIMUM_PHRASE_LENGTH
            or any(character not in allowed for character in characters)
        ):
            continue

        for index in range(1, len(characters)):
            successor = characters[index]
            counts[characters[index - 1]][successor] += weight
            if index >= 2:
                counts["".join(characters[index - 2:index])][successor] += weight

    return counts


def make_payload(
    counts: ContextCounts,
    frequency_rank: dict[str, int],
) -> dict[str, dict[str, list[dict[str, int | str]]]]:
    contexts: dict[str, list[dict[str, int | str]]] = {}
    for context in sorted(counts):
        candidates = counts[context]
        if sum(candidates.values()) < MINIMUM_CONTEXT_WEIGHT:
            continue

        ordered = sorted(
            candidates.items(),
            key=lambda item: (-item[1], frequency_rank[item[0]]),
        )
        contexts[context] = [
            {"character": character, "weight": weight}
            for character, weight in ordered
        ]

    return {"contexts": contexts}


def validate_payload(
    payload: dict[str, object],
    allowed: set[str],
    frequency_rank: dict[str, int],
) -> tuple[int, int]:
    contexts = payload.get("contexts")
    if not isinstance(contexts, dict):
        raise ValueError("Prediction resource must contain a contexts object")

    candidate_count = 0
    for context, raw_candidates in contexts.items():
        if (
            not isinstance(context, str)
            or not 1 <= len(context) <= 2
            or any(character not in allowed for character in context)
        ):
            raise ValueError(f"Invalid prediction context: {context!r}")
        if not isinstance(raw_candidates, list) or not raw_candidates:
            raise ValueError(f"Invalid candidates for context: {context}")

        candidates: list[tuple[str, int]] = []
        for candidate in raw_candidates:
            if not isinstance(candidate, dict):
                raise ValueError(f"Invalid candidate for context: {context}")
            character = candidate.get("character")
            weight = candidate.get("weight")
            if (
                not isinstance(character, str)
                or character not in allowed
                or not isinstance(weight, int)
                or isinstance(weight, bool)
                or weight <= 0
            ):
                raise ValueError(f"Invalid candidate for context: {context}")
            candidates.append((character, weight))

        expected = sorted(
            candidates,
            key=lambda item: (-item[1], frequency_rank[item[0]]),
        )
        if candidates != expected or len({character for character, _ in candidates}) != len(candidates):
            raise ValueError(f"Candidates are not canonical for context: {context}")
        candidate_count += len(candidates)

    context_count = len(contexts)
    if context_count != EXPECTED_CONTEXT_COUNT or candidate_count != EXPECTED_CANDIDATE_COUNT:
        raise ValueError(
            "Prediction resource size changed: "
            f"expected {EXPECTED_CONTEXT_COUNT}/{EXPECTED_CANDIDATE_COUNT}, "
            f"got {context_count}/{candidate_count}"
        )
    return context_count, candidate_count


def read_payload() -> dict[str, object]:
    payload = json.loads(OUTPUT_PATH.read_text(encoding="utf-8"))
    if not isinstance(payload, dict):
        raise ValueError("Prediction resource must be a JSON object")
    return payload


def write_payload(payload: dict[str, object]) -> None:
    contexts = payload["contexts"]
    assert isinstance(contexts, dict)
    lines = [
        "    "
        + json.dumps(context, ensure_ascii=False)
        + ":"
        + json.dumps(candidates, ensure_ascii=False, separators=(",", ":"))
        for context, candidates in contexts.items()
    ]
    OUTPUT_PATH.write_text(
        "{\n  \"contexts\": {\n" + ",\n".join(lines) + "\n  }\n}\n",
        encoding="utf-8",
    )


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source-file", type=Path, help="Use the pinned source from a local file")
    parser.add_argument("--check", action="store_true", help="Validate the bundled resource only")
    args = parser.parse_args()

    allowed, frequency_rank = load_encoding()
    if args.check:
        context_count, candidate_count = validate_payload(
            read_payload(),
            allowed,
            frequency_rank,
        )
    else:
        counts = aggregate(source_bytes(args.source_file), allowed)
        payload = make_payload(counts, frequency_rank)
        context_count, candidate_count = validate_payload(payload, allowed, frequency_rank)
        write_payload(payload)
        print(f"Output: {OUTPUT_PATH}")

    print(f"OK: {context_count} contexts, {candidate_count} candidates")


if __name__ == "__main__":
    try:
        main()
    except (OSError, UnicodeError, ValueError, KeyError, json.JSONDecodeError) as error:
        print(f"error: {error}", file=sys.stderr)
        raise SystemExit(1) from error
