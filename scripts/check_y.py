# /// script
# requires-python = ">=3.11"
# dependencies = ["pypinyin"]
# ///
import json
from pypinyin import lazy_pinyin, Style

data = json.load(open('encoding_table.json'))
enc = data['encoding']
chars = list(enc.keys())
y_chars = [c for c in chars if lazy_pinyin(c, style=Style.NORMAL)[0].startswith('y')]
overflow = y_chars[156:]
print(f'y-initial total: {len(y_chars)}, overflow: {len(overflow)}')
print('溢出的字:')
for c in overflow:
    print(f'  {c}({lazy_pinyin(c)[0]}) -> {enc[c]}')
