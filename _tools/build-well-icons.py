"""Build compact item matching features from PoE2DB equipment thumbnails."""
import sys, base64
from pathlib import Path
from PIL import Image

def fingerprint(path):
    with Image.open(path) as src:
        icon=src.convert('RGBA')
    w,h=[round(s/105)*70 for s in icon.size]
    if not (0<w<=140 and 0<h<=280): return
    icon=icon.resize((w,h))
    slot=Image.new('L',(140,280),14)
    slot.paste(icon.getchannel('G'),((140-w)//2,(280-h)//2),icon.getchannel('A'))
    # Pool brightness in 10x10 blocks, skipping the socket band.
    a=slot.point(lambda x: round(max(0,x-20)**0.65*6)).resize((14,28),Image.Resampling.BOX)
    return base64.b64encode(a.tobytes()[:154]+a.tobytes()[238:]).decode()

with Path(__file__).with_name('well-icons.txt').open('w',encoding='ascii') as out:
    for path in sorted(Path(sys.argv[1]).glob('*.webp')):
        key=fingerprint(path)
        if key: print(path.name.split('-')[0],key,file=out)
