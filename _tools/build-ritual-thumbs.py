"""Build precomputed icon thumbnails for the ritual (FAVOURS) icon matcher.

Reads _tools/poe2-ritual-icons.json (name -> icon URL) and downloads any missing
icons into _tools/ritual-icons-cache (or uses -IconsDir).  For every icon it
writes a normalized "thumbnail per grid cell" at two resolutions into a gzip
binary file that the toolkit loads (TK.RitIcons.Load):

    magic "RTI1", uint32 count
    per icon:
        uint16 nameLen, name (utf8, lower-case price-db key)
        byte cols, byte rows
        coarse  RGBA tw1*th1*4 bytes  (tw1 = cols*24, th1 = rows*24)
        fine    RGBA tw2*th2*4 bytes  (tw2 = cols*47, th2 = rows*47)

Grid footprint rule (from poe.ninja artwork sizes):
    * square 80 / 108 px  -> 1x1 (single-cell currency artwork)
    * max side >= 200 px  -> 53 px per cell
    * otherwise           -> 47 px per cell

Usage:  python _tools/build-ritual-thumbs.py [-IconsDir DIR] [-Out FILE] [-NoDownload]
"""
import io, gzip, json, os, re, struct, sys, urllib.request, concurrent.futures as cf
import numpy as np
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ICON_DIR = os.path.join(ROOT, "_tools", "ritual-icons-cache")
OUT = os.path.join(ROOT, "_tools", "poe2-ritual-thumbs.bin.gz")


def slug(n):
    return re.sub(r"[^a-z0-9]+", "_", n.lower()).strip("_")


def footprint(im):
    iw, ih = im.size
    if iw == ih and iw in (80, 108):
        return 1, 1
    if max(iw, ih) >= 200:
        return max(1, round(iw / 53)), max(1, round(ih / 53))
    return max(1, round(iw / 47)), max(1, round(ih / 47))


def fetch(name, url, fn):
    if os.path.exists(fn) and os.path.getsize(fn) > 100:
        return True
    try:
        req = urllib.request.Request(url, headers={"User-Agent": "poe2-toolkit/1.0"})
        data = urllib.request.urlopen(req, timeout=30).read()
        os.makedirs(os.path.dirname(fn), exist_ok=True)
        open(fn, "wb").write(data)
        return True
    except Exception as e:
        print("  download failed:", name, e)
        return False


def main():
    global OUT, ICON_DIR
    args = sys.argv[1:]
    no_dl = False
    i = 0
    while i < len(args):
        if args[i] == "-IconsDir":
            ICON_DIR = args[i + 1]; i += 2; continue
        if args[i] == "-Out":
            OUT = args[i + 1]; i += 2; continue
        if args[i] == "-NoDownload":
            no_dl = True; i += 1; continue
        i += 1

    icons = json.load(open(os.path.join(ROOT, "_tools", "poe2-ritual-icons.json"), encoding="utf-8-sig"))["Icons"]
    jobs = []
    for name, url in icons.items():
        ext = os.path.splitext(url.split("?")[0])[1].lower() or ".png"
        jobs.append((name, url, os.path.join(ICON_DIR, slug(name) + ext)))

    missing = 0
    if no_dl:
        missing = sum(1 for j in jobs if not os.path.exists(j[2]))
    else:
        with cf.ThreadPoolExecutor(16) as ex:
            for ok in ex.map(lambda j: fetch(*j), jobs):
                if not ok: missing += 1
    if missing:
        print("missing icons:", missing)

    out = io.BytesIO()
    out.write(b"RTI1")
    out.write(struct.pack("<I", 0))  # placeholder for count
    count = 0
    for name, url, fn in jobs:
        if not os.path.exists(fn):
            continue
        try:
            im0 = Image.open(fn).convert("RGBA")
            cols, rows = footprint(im0)
            nb = name.encode("utf-8")
            out.write(struct.pack("<H", len(nb)))
            out.write(nb)
            out.write(struct.pack("<BB", cols, rows))
            for scale in (24.0, 47.0):
                tw = int(round(cols * scale)); th = int(round(rows * scale))
                rs = np.asarray(im0.resize((tw, th), Image.BILINEAR)).astype(np.uint8).copy()
                # make alpha strictly 0/255 so C# can use it as a boolean mask
                rs[:, :, 3] = np.where(rs[:, :, 3] > 60, 255, 0).astype(np.uint8)
                out.write(rs.tobytes())
            count += 1
        except Exception as e:
            print("  icon failed:", name, e)

    raw = bytearray(out.getvalue())
    raw[4:8] = struct.pack("<I", count)
    gz = gzip.compress(bytes(raw), 9)
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    open(OUT, "wb").write(gz)
    print("icons:", count, "raw MB:", round(len(raw) / 1e6, 2), "gz MB:", round(len(gz) / 1e6, 2), "->", OUT)


if __name__ == "__main__":
    main()
