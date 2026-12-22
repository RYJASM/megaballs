"""Download the CC0 (Poly Haven) and OFL (Google Fonts) assets Mega Balls ships with.
Re-runnable: files that already exist are skipped."""
import json, sys, urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent / "assets"
UA = {"User-Agent": "MegaBallsBuild/1.0"}
HDRIS = {"studio": "brown_photostudio_02", "neon": "shanghai_bund", "sunset": "belfast_sunset_puresky"}
TEXTURES = ["oak_veneer_01", "rosewood_veneer1", "dark_wood", "marble_01", "brushed_concrete",
            "metal_plate", "velour_velvet", "granite_tile"]
FONT = "https://raw.githubusercontent.com/google/fonts/main/ofl/"
FONTS = {f"BarlowCondensed-{w}.ttf": f"{FONT}barlowcondensed/BarlowCondensed-{w}.ttf" for w in ("Medium", "SemiBold", "Bold", "ExtraBold")}
FONTS |= {f"Barlow-{w}.ttf": f"{FONT}barlow/Barlow-{w}.ttf" for w in ("Regular", "Medium", "SemiBold")}
FONTS["OFL.txt"] = f"{FONT}barlow/OFL.txt"

def get(url):
    with urllib.request.urlopen(urllib.request.Request(url, headers=UA), timeout=90) as r:
        return r.read()

def files(asset):
    return json.loads(get(f"https://api.polyhaven.com/files/{asset}"))

def save(url, dest):
    if dest.exists() and dest.stat().st_size > 0:
        return f"skip {dest.name}"
    data = get(url); dest.write_bytes(data)
    return f"ok   {dest.name} {len(data)/1e6:.1f} MB"

def jobs():
    for name, asset in HDRIS.items():
        yield files(asset)["hdri"]["4k"]["hdr"]["url"], ROOT / "hdri" / f"{name}.hdr"
    for t in TEXTURES:
        f = files(t)
        for key, out in (("Diffuse", "albedo"), ("nor_gl", "normal"), ("arm", "arm")):
            yield f[key]["2k"]["jpg"]["url"], ROOT / "tex" / f"{t}_{out}.jpg"
    for n, u in FONTS.items():
        yield u, ROOT / "fonts" / n

with ThreadPoolExecutor(8) as ex:
    futs = [ex.submit(save, u, d) for u, d in jobs()]
    bad = 0
    for f in futs:
        try: print(f.result())
        except Exception as e: bad += 1; print("FAIL", e)
sys.exit(1 if bad else 0)
