# /// script
# requires-python = ">=3.11"
# dependencies = ["pypinyin==0.55.0"]
# ///

import json
from pathlib import Path

from pypinyin import Style, lazy_pinyin

RESOURCE = Path(__file__).resolve().parents[1] / "bim-core/Sources/BimEngine/encoding_table.json"
entries = json.loads(RESOURCE.read_text(encoding="utf-8"))
y_entries = [
    entry
    for entry in entries
    if lazy_pinyin(entry["character"], style=Style.NORMAL)[0].startswith("y")
]
overflow = [entry for entry in y_entries if not entry["code"].startswith("y")]

print(f"y-initial total: {len(y_entries)}, semantic overflow: {len(overflow)}")
for entry in overflow:
    character = entry["character"]
    print(f"  {character}({lazy_pinyin(character)[0]}) -> {entry['code']}")
