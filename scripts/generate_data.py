# /// script
# requires-python = ">=3.12"
# dependencies = ["numpy==2.5.3", "pyarrow==25.0.0", "zstandard==0.25.0"]
# ///
"""Generate the two data files bim ships.

Resources/table.txt, one line per character, most frequent first:

    character<TAB>code<TAB>readings

    The code is letter + letter or letter + control key + letter. The control keys only add
    capacity: 26 * 26 + 26 * 7 * 26 = 5408 codes, and every one of them is assigned. The readings
    are plain pinyin, the usual one first, and only serve to look a code up.

Resources/next.txt, one line per context:

    context<TAB>characters

    What most often follows the last one or two characters, likeliest first. Hints only.

Frequencies are a fixed blend of Wanxiang and forum comments, because published lists are built
from edited text and miss how people talk. No character is weighted by hand.

Sources are pinned by SHA-256 and cached in .cache.
"""

import argparse
import collections
import functools
import hashlib
import html
import json
import re
import sys
import unicodedata
import urllib.request
from collections.abc import Callable, Iterable, Iterator
from concurrent.futures import Future, ProcessPoolExecutor, ThreadPoolExecutor
from pathlib import Path

import numpy
import pyarrow.parquet
import zstandard

ROOT = Path(__file__).resolve().parents[1]
CACHE = ROOT / ".cache"
TABLE = ROOT / "Resources/table.txt"
NEXT = ROOT / "Resources/next.txt"

WANXIANG = (
    "https://raw.githubusercontent.com/amzxyz/rime-wanxiang/"
    "5d9b3a973c8ed64465bafb2154d6dc4f919315cf/dicts/"
)
PINYIN_DATA = (
    "https://raw.githubusercontent.com/mozillazg/pinyin-data/"
    "5294a278fbb187bd8fe966b7e83151e0416f22b3/"
)
TIEBA = (
    "https://huggingface.co/datasets/KrisTHL181/tieba-sunxiaochuan-ruozhi/resolve/"
    "74b1b7110c0b5d9c58720ac96d222e043b14df3f/shards/"
)
V2EX = (
    "https://huggingface.co/datasets/networkcat/V2EX/resolve/"
    "720f15f6ad2dbf87524682e5e47c839f5d4769b2/data/"
)

STANDARD_CHARACTERS = (
    PINYIN_DATA + "kTGHZ2013.txt",
    "83be5ecdfe0b8fcc1202ae45882a2f983c013db87ba68369d94a4dad775382bb",
)
DICTIONARIES = (
    (WANXIANG + "zi.dict.yaml", "72d19be950e11a71688b1991534f35ddc9a56fcbf6692baa7524cdf8be478777"),
    (WANXIANG + "jichu.dict.yaml", "f6545706f2a108b40bafaaa26153985667794643d2654a00f68147c4c8177dcb"),
    (WANXIANG + "duoyin.dict.yaml", "84f377f0ccc1a02b7853e9bbd03aa5f1a207260dc591d1ee74be1662c0720e20"),
)
TIEBA_SHARDS = (
    (TIEBA + "comments/part-00005.jsonl.zst", "729bbe7e175cd7add00d2a0deae9ffac84c922f87148e050568da07efd492cae"),
    (TIEBA + "posts/part-00005.jsonl.zst", "03f47230619175358e8910d0e69a5a7a25fd7a3ab72c0b1605b7eab30b30287e"),
    (TIEBA + "posts/part-00006.jsonl.zst", "0dd2bf11f75f06faaf2a59ca3274341ceaf754e47fa9624940a085a444940ddb"),
)
V2EX_SHARDS = (
    (V2EX + "comment/train-00006.parquet", "bed08b3ea1756049bfe58f4017c40186484d035c26a28e00d673da4deab98b06"),
)

# How much each source contributes to a frequency.
WEIGHTS = {"wanxiang": 0.4, "tieba": 0.3, "v2ex": 0.3}

# In everyday use, but not in the Table of General Standard Chinese Characters.
EXTRA_CHARACTERS = "诶囧屌艹祂妳牠屄肏槑囍嫑嚒鲶冇嘅卍"
# Readings below this share of a character's use are left out, unless they are standard.
MINIMUM_READING_SHARE = 0.005

LETTERS = "abcdefghijklmnopqrstuvwxyz"
CONTROLS = " ;',."  # in the order they are handed out, the thumb's only key first
RARE_CONTROLS = "/["  # harder to reach, so only for what does not fit without them
COMMON_CAPACITY = len(LETTERS) ** 2 * (1 + len(CONTROLS))
CAPACITY = COMMON_CAPACITY + len(LETTERS) ** 2 * len(RARE_CONTROLS)
ROWS = ("asdfghjkl", "qwertyuiop", "zxcvbnm")  # in the order they are handed out

INITIALS = {"zh": "v", "ch": "i", "sh": "u"}
FINALS = {
    "a": "a", "o": "o", "e": "e", "i": "i", "u": "u", "v": "v",
    "ai": "d", "ei": "w", "ao": "c", "ou": "z", "an": "j", "en": "f", "ang": "h", "eng": "g",
    "ong": "s", "iong": "s", "ia": "x", "ua": "x", "ie": "p", "iao": "n", "iu": "q",
    "ian": "m", "in": "b", "iang": "l", "uang": "l", "ing": "k", "uai": "k", "uo": "o",
    "ui": "v", "uan": "r", "van": "r", "un": "y", "vn": "y", "ue": "t", "ve": "t",
}
BARE_FINALS = {
    "a": "aa", "o": "oo", "e": "ee", "ai": "ai", "ei": "ei", "ao": "ao", "ou": "ou",
    "an": "an", "en": "en", "er": "er", "ang": "ah", "eng": "eg", "n": "en", "ng": "en",
}
# Both u and v spell the same sound after j, q and x, so the runner-up gets the second code.
SECOND_ANCHORS = {"ju": "jv", "qu": "qv", "xu": "xv"}

MAXIMUM_SUCCESSORS = 10
# Rarer contexts would mostly suggest accidents. Per character of text, after blending.
MINIMUM_CONTEXT_SHARE = 2e-6

HAN_RUN = re.compile("[\u3400-\u9fff]+")
TIEBA_NOISE = re.compile(r"^回复\s*@?.*?[:：]|https?://\S+|@\S+")
HTML_TAG = re.compile(r"<[^>]+>")

# Characters are numbered from 1 in n-grams, and 0 is everything that is not one of them.
BITS = 14


def fetch(source: tuple[str, str]) -> Path:
    url, digest = source
    path = CACHE / f"{digest[:12]}-{url.rsplit('/', 1)[1]}"
    if not path.exists():
        print(f"downloading {url}", flush=True)
        CACHE.mkdir(exist_ok=True)
        partial = path.with_suffix(".partial")
        with urllib.request.urlopen(url, timeout=60) as response, partial.open("wb") as file:
            while block := response.read(1 << 20):
                file.write(block)
        partial.rename(path)
    with path.open("rb") as file:
        actual = hashlib.file_digest(file, "sha256").hexdigest()
    if actual != digest:
        raise ValueError(f"{path} does not match its pinned SHA-256; delete it and retry")
    return path


# MARK: Readings


@functools.cache
def plain_pinyin(syllable: str) -> str:
    decomposed = unicodedata.normalize("NFD", syllable.lower()).replace("u\u0308", "v")
    return "".join(c for c in decomposed if not unicodedata.combining(c))


@functools.cache
def xiaohe(syllable: str) -> str | None:
    """Two Xiaohe keys for one plain pinyin syllable."""
    if syllable in BARE_FINALS:
        return BARE_FINALS[syllable]
    split = 2 if syllable[:2] in INITIALS else 1
    initial, final = syllable[:split], syllable[split:]
    if initial in "aeiouv" or final not in FINALS:
        return None
    return INITIALS.get(initial, initial) + FINALS[final]


def standard_readings() -> dict[str, list[str]]:
    readings: dict[str, list[str]] = {}
    for line in fetch(STANDARD_CHARACTERS).read_text(encoding="utf-8").splitlines():
        if match := re.match(r"U\+([0-9A-F]+): (\S+)", line):
            readings[chr(int(match[1], 16))] = [plain_pinyin(pinyin) for pinyin in match[2].split(",")]
    return readings


def dictionary(characters: Iterable[str]) -> Iterator[tuple[str, list[str], float]]:
    """(word, readings, weight) for every Wanxiang word made of the given characters"""
    allowed = set(characters)
    for source in DICTIONARIES:
        _, body = fetch(source).read_text(encoding="utf-8").split("\n...\n", 1)
        for line in body.splitlines():
            fields = line.split("\t")
            if line.startswith("#") or len(fields) < 3 or not allowed.issuperset(fields[0]):
                continue
            syllables = [plain_pinyin(syllable) for syllable in fields[1].split()]
            weight = re.match(r"\d+", fields[2])
            if weight and len(syllables) == len(fields[0]) and all(map(xiaohe, syllables)):
                # A floor keeps listed readings alive when their weight is zero.
                yield fields[0], syllables, int(weight[0]) + 0.01


def used_readings(
    words: list[tuple[str, list[str], float]], standard: dict[str, list[str]]
) -> dict[str, list[str]]:
    """Every character's readings, the one it has most often first, words included"""
    uses: dict[str, collections.Counter[str]] = collections.defaultdict(collections.Counter)
    for word, syllables, weight in words:
        for character, syllable in zip(word, syllables, strict=True):
            uses[character][syllable] += weight
    readings: dict[str, list[str]] = {}
    for character, counts in uses.items():
        for syllable in filter(xiaohe, standard.get(character, [])):
            counts[syllable] += 0
        readings[character] = [
            syllable
            for syllable, count in sorted(counts.items(), key=lambda item: (-item[1], item[0]))
            if count / counts.total() >= MINIMUM_READING_SHARE or syllable in standard.get(character, [])
        ]
    return readings


# MARK: Frequencies


def tieba_comments(shard: Path) -> Iterator[str]:
    with shard.open("rb") as file:
        reader = zstandard.ZstdDecompressor().stream_reader(file)
        pending = b""
        while block := reader.read(1 << 22):
            *lines, pending = (pending + block).split(b"\n")
            for line in lines:
                yield TIEBA_NOISE.sub(" ", json.loads(line)["text"])


def v2ex_comments(shard: Path) -> Iterator[str]:
    for batch in pyarrow.parquet.ParquetFile(shard).iter_batches(columns=["content"]):
        for content in batch.column(0).to_pylist():
            yield html.unescape(HTML_TAG.sub(" ", content or ""))


def han_comments(read: Callable[[Path], Iterator[str]], shard: Path) -> dict[str, None]:
    """Only the Han runs. Repeated comments count once, so copypasta does not skew the result."""
    return dict.fromkeys(" ".join(HAN_RUN.findall(comment)) for comment in read(shard))


def merged(shards: list[Future[dict[str, None]]]) -> str:
    comments: dict[str, None] = {}
    for shard in shards:
        comments |= shard.result()
    return "\n".join(comments)


class Source:
    """How often every sequence of characters occurs in one source, per character of text."""

    def __init__(self, characters: str, text: str, weights: numpy.ndarray | None = None):
        numbers = numpy.zeros(sys.maxunicode + 1, dtype=numpy.int64)
        numbers[[ord(character) for character in characters]] = range(1, len(characters) + 1)
        self.text = numbers[numpy.frombuffer(text.encode("utf-32-le"), dtype=numpy.uint32)]
        self.weights = weights
        self.total = numpy.count_nonzero(self.text) if weights is None else weights[self.text > 0].sum()

    def shares(self, length: int) -> tuple[numpy.ndarray, numpy.ndarray]:
        """Sequences of the given length as numbers, and their shares"""
        count = len(self.text) - length + 1
        sequences = numpy.zeros(count, dtype=numpy.int64)
        whole = numpy.ones(count, dtype=bool)
        for offset in range(length):
            part = self.text[offset:offset + count]
            sequences = sequences << BITS | part
            whole &= part > 0
        if self.weights is None:
            found, counts = numpy.unique(sequences[whole], return_counts=True)
        else:
            found, inverse = numpy.unique(sequences[whole], return_inverse=True)
            counts = numpy.bincount(inverse, self.weights[:count][whole])
        return found, counts / self.total


def blend(sources: dict[str, Source], length: int) -> tuple[numpy.ndarray, numpy.ndarray]:
    with ThreadPoolExecutor() as pool:
        shares = pool.map(lambda source: source.shares(length), sources.values())
    parts = [(WEIGHTS[name], *share) for name, share in zip(sources, shares, strict=True)]
    found, inverse = numpy.unique(numpy.concatenate([part[1] for part in parts]), return_inverse=True)
    return found, numpy.bincount(inverse, numpy.concatenate([part[0] * part[2] for part in parts]))


# MARK: Codes


def assign_codes(characters: str, readings: dict[str, list[str]]) -> dict[str, str]:
    """Characters are served in order of frequency, and each takes the best code that is left.

    1. A code that spells a syllable goes to the most frequent character read that way.
    2. Everything else keeps its own first key: two keys if possible, then three keys with its own
       last key, then any other three.
    3. Characters whose first key has run out share what other first keys have left.

    Only when every code without a rare control key is taken do the remaining characters get the
    codes with one: with their own first and last key, then with their own first key, then any.
    """
    anchors = {character: xiaohe(readings[character][0]) for character in characters}

    def effort(code: str) -> int:
        return sum(row for row, keys in enumerate(ROWS) for key in code if key in keys)

    def three_keys(controls: str) -> list[str]:
        return sorted((a + control + b for control in controls for a in LETTERS for b in LETTERS), key=effort)

    two = sorted((a + b for a in LETTERS for b in LETTERS), key=effort)
    three = three_keys(CONTROLS)
    rare = three_keys(RARE_CONTROLS)
    free = dict.fromkeys(two + three + rare)
    codes: dict[str, str] = {}

    def assign(characters: str, choices: Callable[[str], Iterable[str | None]]) -> None:
        for character in characters:
            if character in codes:
                continue
            code = next((code for code in choices(anchors[character]) if code in free), None)
            if code is not None:
                del free[code]
                codes[character] = code

    def own(anchor: str) -> Iterator[str]:
        first, last = anchor
        yield from (code for code in two if code[0] == first)
        yield from (first + control + last for control in CONTROLS)
        yield from (code for code in three if code[0] == first)

    common, others = characters[:COMMON_CAPACITY], characters[COMMON_CAPACITY:]
    assign(common, lambda anchor: [anchor, SECOND_ANCHORS.get(anchor)])
    assign(common, own)
    assign(common, lambda anchor: two + three)
    assign(others, lambda anchor: [anchor[0] + control + anchor[1] for control in RARE_CONTROLS])
    assign(others, lambda anchor: [code for code in rare if code[0] == anchor[0]])
    assign(others, lambda anchor: rare)
    if free or len(codes) != CAPACITY:
        raise ValueError(f"{len(free)} codes are unassigned")
    return codes


# MARK: Output


def render_next(characters: str, encodable: set[str], sources: dict[str, Source]) -> str:
    lines = []
    for length in (1, 2):
        sequences, shares = blend(sources, length + 1)
        contexts, successors = sequences >> BITS, sequences & ((1 << BITS) - 1)
        starts = numpy.flatnonzero(numpy.r_[True, contexts[1:] != contexts[:-1]])
        lengths = numpy.diff(numpy.r_[starts, len(contexts)])
        common = numpy.add.reduceat(shares, starts) >= MINIMUM_CONTEXT_SHARE
        kept = numpy.repeat(common, lengths)
        contexts, successors, shares = contexts[kept], successors[kept], shares[kept]
        order = numpy.lexsort((successors, -shares, contexts))
        successors = successors[order]
        ends = numpy.cumsum(lengths[common])
        for start, end in zip(ends - lengths[common], ends, strict=True):
            number = int(contexts[start])
            parts = [number >> BITS * i & ((1 << BITS) - 1) for i in reversed(range(length))]
            context = "".join(characters[part - 1] for part in parts)
            next_characters = [characters[i - 1] for i in successors[start:end].tolist()]
            likeliest = [character for character in next_characters if character in encodable][:MAXIMUM_SUCCESSORS]
            if likeliest and encodable.issuperset(context):
                lines.append(f"{context}\t{''.join(likeliest)}\n")
    return "".join(sorted(lines))


def generate() -> dict[Path, str]:
    standard = standard_readings()
    allowed = "".join(sorted(standard.keys() | set(EXTRA_CHARACTERS)))
    with ProcessPoolExecutor() as pool:
        tieba = [pool.submit(han_comments, tieba_comments, fetch(source)) for source in TIEBA_SHARDS]
        v2ex = [pool.submit(han_comments, v2ex_comments, fetch(source)) for source in V2EX_SHARDS]
        words = list(dictionary(allowed))
        readings = used_readings(words, standard)
    if missing := set(allowed) - readings.keys():
        raise ValueError(f"characters without a reading: {''.join(sorted(missing))}")

    word_weights = numpy.repeat([weight for _, _, weight in words], [len(word) + 1 for word, _, _ in words])
    sources = {
        "wanxiang": Source(allowed, "".join(word + "\n" for word, _, _ in words), word_weights),
        "tieba": Source(allowed, merged(tieba)),
        "v2ex": Source(allowed, merged(v2ex)),
    }
    numbers, shares = blend(sources, 1)
    ranked = numbers[numpy.lexsort((numbers, -shares))][:CAPACITY]
    characters = "".join(allowed[number - 1] for number in ranked)
    codes = assign_codes(characters, readings)
    return {
        TABLE: "".join(f"{c}\t{codes[c]}\t{' '.join(readings[c])}\n" for c in characters),
        NEXT: render_next(allowed, set(characters), sources),
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--check", action="store_true", help="fail if the committed files are out of date")
    arguments = parser.parse_args()

    for path, text in generate().items():
        if not arguments.check:
            path.write_text(text, encoding="utf-8")
            print(f"{path}: {text.count(chr(10))} lines, {len(text.encode())} bytes")
        elif path.read_text(encoding="utf-8") != text:
            raise ValueError(f"{path} is out of date")
        else:
            print(f"{path} is up to date")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError) as error:
        sys.exit(f"error: {error}")
