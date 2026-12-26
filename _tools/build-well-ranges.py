"""Compile PoE2DB ModsView JSON snapshots (us-<class>.json and tw-<class>.json).
Source https://poe2db.tw/us/Modifiers -> /{locale}/{class}#ModifiersCalc.
Empty bounds mark a fixed effect with no numeric roll.
"""
import json, re, sys, html, unicodedata
from collections import defaultdict
from pathlib import Path

folder = Path(sys.argv[1])
number = r'\d+(?:\.\d+)?'
roll = re.compile(r'\((' + number + r')[—–-](' + number + r')\)|(' + number + r')')
def parse(text):
    bounds = []
    def take(m):
        a,b,c = m.groups()
        bounds.append(sorted([float(a or c),float(b or c)]))
        return '#'
    t = unicodedata.normalize('NFKC',html.unescape(re.sub('<[^>]+>','',text))).lower()
    key = re.sub(r'[\s+,]', '', roll.sub(take,t))
    return key,bounds

data = {}
for path in sorted(folder.glob('us-*.json')):
    base = path.stem[3:]
    other = folder / ('tw-'+base+'.json')
    if not other.exists(): continue
    entries = set()
    for file in (path,other):
        d = json.loads(file.read_text(encoding='utf8'))
        for pool in ('normal','desecrated'):
            groups = defaultdict(list)
            for row in d[pool]:
                key,bounds = parse(row['str'])
                if not key: continue
                group=(key,tuple(row['ModFamilyList']),row['ModGenerationTypeID'])
                groups[group].append((int(row['Level']),bounds))
            for (key,_,_),rows in groups.items():
                levels=sorted({lv for lv,_ in rows},reverse=True)
                for lv,bounds in rows:
                    rank=levels.index(lv)+1
                    entries.add((key,rank,tuple(v for pair in bounds for v in pair)))
    if entries: data[base]=sorted(entries)
out=Path(__file__).with_name('poe2-well-ranges.json')
out.write_text('{\n'+',\n'.join(json.dumps(k)+':'+json.dumps(v,ensure_ascii=False,separators=(',',':')) for k,v in data.items())+'\n}',encoding='utf8')
print(len(data),sum(map(len,data.values())))

