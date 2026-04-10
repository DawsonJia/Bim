# /// script
# requires-python = ">=3.11"
# dependencies = [
#   "pypinyin",
#   "requests",
# ]
# ///
"""
生成 bim 编码表

小鹤双拼键位（以图片为准）：
  Q=iu  W=ei  E=e   R=uan/van  T=ve/ue  Y=vn/un  U=sh/u  I=ch/i  O=o/uo  P=ie
  A=a   S=ong/iong  D=ai  F=en  G=eng  H=ang  J=an  K=uai/ing  L=iang/uang
  Z=ou  X=ia/ua  C=ao  V=zh/ui/v  B=in  N=iao  M=ian

策略（两阶段）：
阶段1 - 预留小鹤键位：
  扫描全部字，把每个小鹤键位分配给该键位上频率最高的字。

阶段2 - 分配剩余字：
  按频率从高到低，优先分配同首键的空闲槽（如 zh→v*, sh→u*）保留声母语义；
  同首键槽满才溢出到全局池。2键槽优先于3键槽，同类内按人体工程学排序。
"""

import csv
import io
import json
import sys
import requests
from pypinyin import lazy_pinyin, Style

LETTERS = list('abcdefghijklmnopqrstuvwxyz')
BIM_CONTROLS = [' ', ',', '.', ';', "'"]

# 键盘行难度：主行=1，上行=2，下行=3
KEY_ROW = {
    'a': 1, 's': 1, 'd': 1, 'f': 1, 'g': 1,
    'h': 1, 'j': 1, 'k': 1, 'l': 1,
    'q': 2, 'w': 2, 'e': 2, 'r': 2, 't': 2,
    'y': 2, 'u': 2, 'i': 2, 'o': 2, 'p': 2,
    'z': 3, 'x': 3, 'c': 3, 'v': 3, 'b': 3, 'n': 3, 'm': 3,
}

# ── 小鹤双拼映射（以键盘图为准）─────────────────────────────────────────────
XIAOHE_INITIAL = {
    'b': 'b', 'p': 'p', 'm': 'm', 'f': 'f',
    'd': 'd', 't': 't', 'n': 'n', 'l': 'l',
    'g': 'g', 'k': 'k', 'h': 'h',
    'j': 'j', 'q': 'q', 'x': 'x',
    'zh': 'v', 'ch': 'i', 'sh': 'u',
    'z': 'z', 'c': 'c', 's': 's',
    'r': 'r', 'y': 'y', 'w': 'w',
}

XIAOHE_FINAL = {
    # 单韵母
    'a': 'a', 'o': 'o', 'e': 'e', 'i': 'i', 'u': 'u', 'v': 'v',  # v=ü
    # 复韵母
    'ei': 'w',                  # W
    'ai': 'd',                  # D
    'ao': 'c',                  # C
    'ou': 'z',                  # Z
    'iu': 'q',                  # Q
    'ie': 'p',                  # P
    'ia': 'x', 'ua': 'x',      # X
    'uo': 'o',                  # O
    'ui': 'v',                  # V（与 ü 同键，无歧义）
    'ue': 't', 've': 't',       # T
    # 鼻韵母
    'an': 'j',                  # J
    'en': 'f',                  # F
    'in': 'b',                  # B
    'un': 'y', 'vn': 'y',      # Y（ün 与 un 同键）
    'uan': 'r', 'van': 'r',    # R（üan 与 uan 同键）
    'ian': 'm',                 # M
    'ang': 'h',                 # H
    'eng': 'g',                 # G
    'ing': 'k',                 # K（与 uai 同键，无歧义）
    'ong': 's', 'iong': 's',   # S
    'iang': 'l', 'uang': 'l',  # L
    'iao': 'n',                 # N
    'uai': 'k',                 # K
    'er': 'r',                  # R（兼容，er 只作独立音节）
}

# 零声母音节 → (键1, 键2)
# 规则（以小鹤实际为准）：
#   1字母（a/o/e）：aa / oo / ee
#   2字母：全拼直用
#   3+字母：首字母 + 底层韵母键
ZERO_INITIAL = {
    # 1字母
    'a': ('a', 'a'), 'o': ('o', 'o'), 'e': ('e', 'e'),
    # 2字母（全拼）
    'ai': ('a', 'i'), 'ei': ('e', 'i'), 'ao': ('a', 'o'),
    'ou': ('o', 'u'), 'an': ('a', 'n'), 'en': ('e', 'n'),
    'er': ('e', 'r'),
    'yi': ('y', 'i'), 'ya': ('y', 'a'), 'ye': ('y', 'e'),
    'wu': ('w', 'u'), 'wa': ('w', 'a'), 'wo': ('w', 'o'),
    # 3字母（首字母 + 剩余字面拼音的Xiaohe键）
    'ang': ('a', 'h'),   # ang  → H
    'eng': ('e', 'g'),   # eng  → G
    'yao': ('y', 'c'),   # ao   → C
    'you': ('y', 'z'),   # ou   → Z
    'yan': ('y', 'j'),   # an   → J
    'yin': ('y', 'b'),   # in   → B
    'yue': ('y', 't'),   # ue   → T
    'yun': ('y', 'y'),   # un   → Y
    'ying': ('y', 'k'),  # ing  → K
    'wai': ('w', 'd'),   # ai   → D
    'wei': ('w', 'w'),   # ei   → W
    'wan': ('w', 'j'),   # an   → J
    'wen': ('w', 'f'),   # en   → F
    # 4字母（首字母 + 剩余字面拼音的Xiaohe键）
    'yang': ('y', 'h'),  # ang  → H
    'yong': ('y', 's'),  # ong  → S
    'yuan': ('y', 'r'),  # uan  → R
    'wang': ('w', 'h'),  # ang  → H
    'weng': ('w', 'g'),  # eng  → G
}


def pinyin_to_xiaohe(syllable: str) -> tuple[str, str] | None:
    """拼音音节 → 小鹤双拼两键，失败返回 None"""
    syl = syllable.lower().replace('ü', 'v')

    if syl in ZERO_INITIAL:
        k1, k2 = ZERO_INITIAL[syl]
        return (k1, k2)

    initial = next(
        (ini for ini in sorted(XIAOHE_INITIAL, key=len, reverse=True)
         if syl.startswith(ini)),
        None
    )
    if initial is None:
        return None

    final = syl[len(initial):]
    if not final:
        return None

    k1 = XIAOHE_INITIAL[initial]
    k2 = XIAOHE_FINAL.get(final)
    return None if k2 is None else (k1, k2)


def ergonomic_score(keys: tuple) -> int:
    return sum(KEY_ROW[k] for k in keys if k in KEY_ROW)


def load_frequency_list() -> list[str]:
    url = (
        "https://raw.githubusercontent.com/argb/hanzi-data/master/"
        "%E7%8E%B0%E4%BB%A3%E6%B1%89%E8%AF%AD%E6%B1%89%E5%AD%97%E9%A2%91%E7%8E%87%E8%A1%A8.csv"
    )
    print("Downloading character frequency list...")
    resp = requests.get(url, timeout=30)
    resp.raise_for_status()
    chars = [row['汉字'] for row in csv.DictReader(io.StringIO(resp.text)) if row.get('汉字')]
    print(f"Loaded {len(chars)} characters")
    return chars


def generate_encoding_table(chars: list[str]) -> dict[str, str]:
    # 预计算每个字的小鹤键位和声母首键
    char_xiaohe: dict[str, tuple[str, str] | None] = {}
    char_first_key: dict[str, str | None] = {}
    for char in chars:
        py = lazy_pinyin(char, style=Style.NORMAL)
        if py:
            combo = pinyin_to_xiaohe(py[0])
            char_xiaohe[char] = combo
            char_first_key[char] = combo[0] if combo else None

    # 阶段1：每个小鹤键位分配给该键位上频率最高的字
    encoding: dict[str, str] = {}
    used: set[tuple] = set()

    for char in chars:
        combo = char_xiaohe.get(char)
        if combo and combo not in used:
            encoding[char] = ''.join(combo)
            used.add(combo)

    # 阶段2：剩余字按频率分配空闲槽
    # 优先级（从高到低）：
    #   2a. 3键槽 (k1, ctrl, k2)：两端键与小鹤编码完全匹配，只是中间插控制符
    #   2b. 2键槽 (k1, *)：同首键，不同尾键
    #   2c. 3键槽 (k1, ctrl, *)：同首键，尾键自由
    #   2d. 全局兜底

    # 预建索引：空闲3键槽按 (k1, k2) 分组
    free_3key_by_ends: dict[tuple[str, str], list[tuple]] = {}
    for a in LETTERS:
        for c in BIM_CONTROLS:
            for b in LETTERS:
                key = (a, b)
                free_3key_by_ends.setdefault(key, []).append((a, c, b))

    free_2key_by_first: dict[str, list[tuple]] = {}
    for a in LETTERS:
        free_2key_by_first[a] = sorted(
            [(a, b) for b in LETTERS if (a, b) not in used],
            key=ergonomic_score
        )

    free_3key_by_first: dict[str, list[tuple]] = {}
    for a in LETTERS:
        free_3key_by_first[a] = sorted(
            [(a, c, b) for c in BIM_CONTROLS for b in LETTERS],
            key=ergonomic_score
        )

    global_pool: list[tuple] = sorted(
        [s for s in [(a, b) for a in LETTERS for b in LETTERS] if s not in used],
        key=ergonomic_score
    ) + sorted(
        [(a, c, b) for a in LETTERS for c in BIM_CONTROLS for b in LETTERS],
        key=ergonomic_score
    )

    def pick(slots: list[tuple]) -> tuple | None:
        for i, slot in enumerate(slots):
            if slot not in used:
                slots.pop(i)
                return slot
        return None

    for char in chars:
        if char in encoding:
            continue

        xiaohe = char_xiaohe.get(char)   # (k1, k2) or None
        fk = char_first_key.get(char)    # k1 or None
        slot = None

        # 2a. 3键槽两端匹配 (k1, ctrl, k2)
        if xiaohe:
            ends_pool = free_3key_by_ends.get(xiaohe, [])
            slot = pick(ends_pool)

        # 2b. 2键槽同首键
        if slot is None and fk:
            slot = pick(free_2key_by_first[fk])

        # 2c. 3键槽同首键
        if slot is None and fk:
            slot = pick(free_3key_by_first[fk])

        # 2d. 全局兜底
        if slot is None:
            slot = pick(global_pool)

        if slot:
            encoding[char] = ''.join(slot)
            used.add(slot)
        else:
            print(f"WARNING: No slot for {char}", file=sys.stderr)

    used_2key = sum(1 for v in encoding.values() if len(v) == 2)
    xiaohe_count = sum(
        1 for c in chars
        if char_xiaohe.get(c) and ''.join(char_xiaohe[c]) == encoding.get(c, '')
    )
    print(f"\nStats:")
    print(f"  Total chars encoded : {len(encoding)}")
    print(f"  Xiaohe slots used   : {xiaohe_count}")
    print(f"  2-key slots used    : {used_2key} / {26 * 26}")
    return encoding


def main():
    chars = load_frequency_list()[:4000]
    encoding = generate_encoding_table(chars)

    output = {
        "encoding": encoding,
        "lookup": {v: k for k, v in encoding.items()},
    }
    with open("encoding_table.json", 'w', encoding='utf-8') as f:
        json.dump(output, f, ensure_ascii=False, indent=2)
    print("\nOutput: encoding_table.json")

    print("\nTop 30 characters:")
    for char in list(encoding.keys())[:30]:
        print(f"  {char} → {encoding[char]}")

    print("\nSpot-check (zero-initial):")
    for combo in ['aa', 'oo', 'ee', 'ai', 'ao', 'an', 'en', 'ah', 'yd', 'yk']:
        char = output['lookup'].get(combo, '(empty)')
        print(f"  {combo} → {char}")

    print("\nSpot-check (zh/sh/ch first-key):")
    for char, exp in [('指', 'v'), ('之', 'v'), ('时', 'u'), ('事', 'u'), ('持', 'i')]:
        code = output['encoding'].get(char, '?')
        ok = '✓' if code and code[0] == exp else '✗'
        print(f"  {char} → {code}  {ok}")

    print("\nSpot-check (来/两):")
    for char, expected in [('来', 'ld'), ('两', 'll')]:
        code = output['encoding'].get(char, '?')
        ok = '✓' if code == expected else '✗'
        print(f"  {char} → {code}  {ok}")


if __name__ == '__main__':
    main()
