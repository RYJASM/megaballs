"""Download the recorded instruments the music is played on, into .tools/instruments (not shipped with the game).
Every library is CC0 (public domain) except the Rhodes, whose licence lets artists use the sounds in their music freely.
Only the notes the arrangements need are taken. Run: python -I tools/music/fetch.py"""
import concurrent.futures as cf, json, pathlib, re, sys, time, urllib.parse, urllib.request

ROOT = pathlib.Path(__file__).resolve().parents[2] / ".tools" / "instruments"
UA = {"User-Agent": "MegaBallsBuild/1.0"}
WANT = {
    "sgossner/VSCO-2-CE@master": [
        r"Keys/Upright Piano/Player_dyn[23]_rr1_0(0[6-9]|[123]\d|40)\.wav",
        r"Strings/(Violin|Viola|Cello) Section/(susvib|susVib|spic|pizz|Spic|pizzT)/.*",
        r"Strings/(Violin|Cello) Section/(Trem|trem)/.*", r"Strings/Solo Contrabass/SusVib/.*", r"Strings/Harp/.*",
        r"Brass/F Horn/(sus|stac)/.*", r"Brass/Tenor Trombone/(sus|stac)/.*", r"Brass/Trumpet/(sus|stac|harmonM-sus)/.*", r"Brass/Tuba/stac/.*",
        r"Woodwinds/Flute/(stac|susvib)/.*", r"Woodwinds/Clarinet/(stac|susLong)/.*", r"Woodwinds/Bassoon/stac/.*",
        r"Percussion/(BDrumNewhit|susCymb1-(cresc-Short|hit_)|LogDrum|Snare2-(HitSN|rollSN)).*",
        r"Percussion/(Marimba|Xylo)/.*", r"Percussion/Timpani/Timpani[123]_Hit.*",
        r"VSCO 1 Percussion/drums/other/ethnic/giant/.*", r"VSCO 1 Percussion/varWood/Camo.*"],
    "sfzinstruments/virtuosity_drums@master": [
        r"Samples/mid/(kick/.*snoff|snare/.*(center|crossstick|rimshot)|hh/.*(closed|half|pedal)|ride/.*ride_ride|crash/.*crash_crash|ltom/.*_center|htom/.*_center).*",
        r"Samples/kickmic/kick/.*snoff.*", r"Samples/snaremic/snare/.*(center|crossstick).*",
        r"Samples/perc/mid/(shaker|conga|tumba|bongoh|bongol|claves|tambourine|cowbell|guiro|triangle)/.*"],
    "sfzinstruments/karoryfer.big-rusty-drums@main": [
        r"Samples/kick_24/kick/(kick|oh)/.*rr[12]\.flac", r"Samples/snare_14/(center|brush|rimshot)/(top|oh)/.*rr[12]\.flac",
        r"Samples/snare_14/bstir/(top|oh)/.*rr[12]\.wav", r"Samples/hihat_14/(tc_brush|ho_brush|chik)/oh/.*rr[12]\.flac", r"Samples/ride_22/brush/oh/.*",
        r"Samples/tom_(14|18|22)/(mallet|center)/(cl|oh)/.*rr[12]\.flac"],
    "sfzinstruments/dsmolken.double-bass@master": [r"pizz/pizz_.*_[fm][ab]\.wav"],
    "sfzinstruments/karoryfer.growlybass@master": [r"sustain/.*_(f|p)_rr[12]\.wav", r"staccato/.*rr[12]\.wav"],
    "sfzinstruments/karoryfer.emilyguitar@master": [r"notes/.*_(mf|p)_rr[12]\.wav"],
    "sfzinstruments/karoryfer.shinyguitar@master": [r"Samples/acoustic/.*_vl[23]_rr[12]_1\.wav"],
    "sfzinstruments/jlearman.jRhodes3c@master": [r"jRhodes3c-looped-flac-sfz/.*stereo\.flac"],
    "sfzinstruments/body_percussion@main": [r"Samples/body/(handclap|fingerclap|snap_.|stomp_.)_.*"],
}

def get(url, tries=4):
    for k in range(tries):
        try:
            with urllib.request.urlopen(urllib.request.Request(url, headers=UA), timeout=60) as r:
                return r.read()
        except Exception as e:
            if k == tries - 1:
                raise RuntimeError(f"{url}: {e}")
            time.sleep(1.5 * (k + 1))

def tree(repo, branch):
    f = ROOT / (repo.split("/")[1] + ".json")
    if not f.exists():
        f.write_bytes(get(f"https://api.github.com/repos/{repo}/git/trees/{branch}?recursive=1"))
    return [t for t in json.loads(f.read_text("utf8"))["tree"] if t["type"] == "blob"]

def main():
    ROOT.mkdir(parents=True, exist_ok=True)
    jobs = []
    for key, pats in WANT.items():
        repo, branch = key.split("@")
        rx = [re.compile(p + "$") for p in pats]
        n = size = 0
        for t in tree(repo, branch):
            p = t["path"]
            licence = "/" not in p and re.match(r"(licen|readme)", p, re.I)
            if not licence and not (re.search(r"\.(wav|flac)$", p) and any(r.match(p) for r in rx)):
                continue
            if ".." in p or p.startswith("/"):
                continue
            out = ROOT / repo.split("/")[1] / p
            n += 1; size += t["size"]
            if not out.exists() or out.stat().st_size != t["size"]:
                jobs.append((f"https://raw.githubusercontent.com/{repo}/{branch}/{urllib.parse.quote(p)}", out, t["size"]))
        print(f"{repo}: {n} files, {size / 1e6:.0f} MB")
    print(f"{len(jobs)} to download, {sum(j[2] for j in jobs) / 1e6:.0f} MB", flush=True)
    bad = []
    def one(j):
        try:
            data = get(j[0])
            j[1].parent.mkdir(parents=True, exist_ok=True)
            j[1].write_bytes(data)
        except Exception as e:
            bad.append(str(e))
    with cf.ThreadPoolExecutor(12) as ex:
        list(ex.map(one, jobs))
    print("failed:", len(bad), *bad[:10], sep="\n")
    return 1 if bad else 0

if __name__ == "__main__":
    sys.exit(main())
