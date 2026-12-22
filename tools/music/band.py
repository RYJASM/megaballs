"""A small offline band: plays written parts on recorded instruments and a few synths, and mixes them into loops.

Everything is circular: notes, echoes and reverb that run past the end of a loop come back in at its start, so a
track repeats without a seam. A track is split into stems that the game fades in and out with the action."""
import hashlib, pathlib, re, subprocess
import concurrent.futures as cf
import numpy as np
from scipy import ndimage, signal

SR = 44100
ROOT = pathlib.Path(__file__).resolve().parents[2] / ".tools" / "instruments"
CACHE = ROOT / "cache"
PC = {"c": 0, "d": 2, "e": 4, "f": 5, "g": 7, "a": 9, "b": 11}

def midi(name):
    """'f#3' -> 54, with c4 = 60."""
    m = re.fullmatch(r"([a-g])([#b]*)(-?\d)", name.lower())
    if not m:
        raise ValueError(f"not a note: {name}")
    return PC[m[1]] + m[2].count("#") - m[2].count("b") + 12 * (int(m[3]) + 1)

def hz(n):
    return 440.0 * 2 ** ((n - 69) / 12)

def db(x):
    return 10 ** (x / 20)

# --- recorded instruments ----------------------------------------------------------------------------------

V, D, B = "VSCO-2-CE/", "virtuosity_drums/Samples/", "karoryfer.big-rusty-drums/Samples/"
N = r"(?P<note>[A-Ga-g][#b]?-?\d)"
# name: folder, file pattern, longest seconds kept, release seconds, longest attack allowed in seconds, notes ring on
PITCHED = {
    "piano": (V + "Keys/Upright Piano", r"Player_dyn(?P<v>\d)_rr1_(?P<idx>\d+)", 6.0, 0.22, 0.0, False),
    "violins": (V + "Strings/Violin Section/susVib", rf"susVib_{N}_v(?P<v>\d)", 7.0, 0.30, 0.10, False),
    "violas": (V + "Strings/Viola Section/susvib", rf"susvib_{N}_v(?P<v>\d)", 7.0, 0.30, 0.10, False),
    "celli": (V + "Strings/Cello Section/susvib", rf"susvib_{N}_v(?P<v>\d)", 7.0, 0.30, 0.10, False),
    "basses": (V + "Strings/Solo Contrabass/SusVib", rf"SusVib_{N}_v(?P<v>\d)", 7.0, 0.30, 0.09, False),
    "violins_short": (V + "Strings/Violin Section/Spic", rf"[sS]pic_{N}_v(?P<v>\d)_(rr|RR)(?P<rr>\d)", 1.2, 0.1, 0.035, True),
    "violas_short": (V + "Strings/Viola Section/spic", rf"[sS]pic_{N}_v(?P<v>\d)_(rr|RR)(?P<rr>\d)", 1.2, 0.1, 0.035, True),
    "celli_short": (V + "Strings/Cello Section/spic", rf"[sS]pic_{N}_v(?P<v>\d)_(rr|RR)(?P<rr>\d)", 1.2, 0.1, 0.035, True),
    "violas_pizz": (V + "Strings/Viola Section/pizz", rf"[pP]izz_{N}_v(?P<v>\d)_(rr|RR)(?P<rr>\d)", 1.6, 0.1, 0.0, True),
    "celli_pizz": (V + "Strings/Cello Section/pizzT", rf"pizzT_{N}_v(?P<v>\d)_(rr|RR)(?P<rr>\d)", 1.8, 0.1, 0.0, True),
    "violins_trem": (V + "Strings/Violin Section/Trem", rf"[tT]rem_{N}_v(?P<v>\d)", 6.0, 0.35, 0.08, False),
    "celli_trem": (V + "Strings/Cello Section/trem", rf"[tT]rem_{N}_v(?P<v>\d)", 6.0, 0.35, 0.08, False),
    "harp": (V + "Strings/Harp", rf"KSHarp_{N}_", 5.0, 0.5, 0.0, True),
    "horn": (V + "Brass/F Horn/sus", rf"sus_{N}_v(?P<v>\d)", 6.0, 0.16, 0.05, False),
    "horn_short": (V + "Brass/F Horn/stac", rf"stac_{N}_v(?P<v>\d)_rr(?P<rr>\d)", 1.0, 0.08, 0.025, True),
    "trombone": (V + "Brass/Tenor Trombone/sus", rf"sus_{N}_v(?P<v>\d)", 6.0, 0.14, 0.05, False),
    "trombone_short": (V + "Brass/Tenor Trombone/stac", rf"stac_{N}_v(?P<v>\d)_r+(?P<rr>\d)", 1.0, 0.08, 0.025, True),
    "trumpet": (V + "Brass/Trumpet/sus", rf"sus_{N}_v(?P<v>\d)", 5.0, 0.12, 0.035, False),
    "trumpet_short": (V + "Brass/Trumpet/stac", rf"stac_{N}_v(?P<v>\d)_rr(?P<rr>\d)", 1.0, 0.08, 0.025, True),
    "trumpet_mute": (V + "Brass/Trumpet/harmonM-sus", rf"sus_{N}_v(?P<v>\d)", 5.0, 0.12, 0.035, False),
    "tuba_short": (V + "Brass/Tuba/stac", rf"stac_{N}_v(?P<v>\d)_rr(?P<rr>\d)", 1.0, 0.08, 0.025, True),
    "flute": (V + "Woodwinds/Flute/susvib", rf"_{N}_v(?P<v>\d)", 6.0, 0.14, 0.05, False),
    "flute_short": (V + "Woodwinds/Flute/stac", rf"stac_{N}_v(?P<v>\d)_rr(?P<rr>\d)", 1.0, 0.08, 0.025, True),
    "clarinet": (V + "Woodwinds/Clarinet/susLong", rf"_{N}_v(?P<v>\d)", 6.0, 0.12, 0.05, False),
    "clarinet_short": (V + "Woodwinds/Clarinet/stac", rf"stac_{N}_v(?P<v>\d)_rr(?P<rr>\d)", 1.0, 0.08, 0.025, True),
    "bassoon_short": (V + "Woodwinds/Bassoon/stac", rf"_{N}_v(?P<v>\d)_rr(?P<rr>\d)", 1.0, 0.08, 0.025, True),
    "marimba": (V + "Percussion/Marimba", rf"_{N}_loud", 3.0, 0.3, 0.0, True),
    "xylo": (V + "Percussion/Xylo", rf"_{N}_ff", 1.5, 0.3, 0.0, True),
    "upright": ("dsmolken.double-bass/pizz", rf"pizz_{N}_(?P<v>[fm])(?P<rr>[ab])", 3.0, 0.09, 0.0, False),
    "ebass": ("karoryfer.growlybass/sustain", rf"^{N}_(?P<v>p|f)_rr(?P<rr>\d)", 4.0, 0.05, 0.0, False),
    "guitar": ("karoryfer.emilyguitar/notes", rf"^{N}_(?P<v>p|mf)_rr(?P<rr>\d)", 4.0, 0.08, 0.0, False),
    "acoustic": ("karoryfer.shinyguitar/Samples/acoustic", rf"^{N}_vl(?P<v>\d)_rr(?P<rr>\d)", 4.0, 0.12, 0.0, False),
    "rhodes": ("jlearman.jRhodes3c/jRhodes3c-looped-flac-sfz", rf"As_\d+__?{N}_(?P<take>\d+)-stereo", 6.0, 0.16, 0.0, False),
}
# Percussion: name -> list of (folder, pattern, gain dB) that sound together
KIT = {
    "kick": [(D + "mid/kick", r"snoff_vl(?P<v>\d+)_rr(?P<rr>\d)", -3), (D + "kickmic/kick", r"snoff_vl(?P<v>\d+)_rr(?P<rr>\d)", 0)],
    "snare": [(D + "mid/snare", r"snare_center_vl(?P<v>\d+)$", 0), (D + "snaremic/snare", r"snare_center_vl(?P<v>\d+)$", -4)],
    "stick": [(D + "mid/snare", r"snare_crossstick_vl(?P<v>\d+)$", 0), (D + "snaremic/snare", r"snare_crossstick_vl(?P<v>\d+)$", -6)],
    "hat": [(D + "mid/hh", r"closed_vl(?P<v>\d+)_rr(?P<rr>\d)", 0)],
    "hat_half": [(D + "mid/hh", r"half_vl(?P<v>\d+)_rr(?P<rr>\d)", 0)],
    "hat_foot": [(D + "mid/hh", r"pedal_vl(?P<v>\d+)_rr(?P<rr>\d)", 0)],
    "ride": [(D + "mid/ride", r"ride_ride_vl(?P<v>\d+)_rr(?P<rr>\d)", 0)],
    "crash": [(D + "mid/crash", r"crash_crash_vl(?P<v>\d+)_rr(?P<rr>\d)", 0)],
    "tom_low": [(D + "mid/ltom", r"_center_vl(?P<v>\d+)(_rr(?P<rr>\d))?$", 0)],
    "tom_high": [(D + "mid/htom", r"_center_vl(?P<v>\d+)(_rr(?P<rr>\d))?$", 0)],
    "big_kick": [(B + "kick_24/kick/kick", r"k_vl(?P<v>\d+)_rr(?P<rr>\d)", 0), (B + "kick_24/kick/oh", r"k_vl(?P<v>\d+)_rr(?P<rr>\d)", -4)],
    "big_snare": [(B + "snare_14/center/top", r"_vl(?P<v>\d+)_rr(?P<rr>\d)", -2), (B + "snare_14/center/oh", r"_vl(?P<v>\d+)_rr(?P<rr>\d)", 0)],
    "big_tom": [(B + "tom_18/center/cl", r"_vl(?P<v>\d+)_rr(?P<rr>\d)", -2), (B + "tom_18/center/oh", r"_vl(?P<v>\d+)_rr(?P<rr>\d)", 0)],
    "big_floor": [(B + "tom_22/mallet/cl", r"_vl(?P<v>\d+)_rr(?P<rr>\d)", -2), (B + "tom_22/mallet/oh", r"_vl(?P<v>\d+)_rr(?P<rr>\d)", 0)],
    "brush": [(B + "snare_14/brush/top", r"_vl(?P<v>\d+)_rr(?P<rr>\d)", -4), (B + "snare_14/brush/oh", r"_vl(?P<v>\d+)_rr(?P<rr>\d)", 0)],
    "brush_stir": [(B + "snare_14/bstir/oh", r"_dl(?P<v>\d+)_rr(?P<rr>\d)", 0)],
    "brush_hat": [(B + "hihat_14/tc_brush/oh", r"_vl(?P<v>\d+)_rr(?P<rr>\d)", 0)],
    "brush_ride": [(B + "ride_22/brush/oh", r"_vl(?P<v>\d+)_rr(?P<rr>\d)", 0)],
    "shaker_a": [(D + "perc/mid/shaker", r"Shake1D.*?(?P<rr>\d+)?_?Mid|Shake1D_(?P<rr2>\d+)", 0)],
    "shaker_b": [(D + "perc/mid/shaker", r"Shake1U.*?(?P<rr>\d+)?_?Mid|Shake1U_(?P<rr2>\d+)", 0)],
    "conga": [(D + "perc/mid/conga", r"HitN_(?P<v>\d+)_\d+", 0)],
    "conga_mute": [(D + "perc/mid/conga", r"HitHM1_(?P<v>\d+)_\d+", 0)],
    "tumba": [(D + "perc/mid/tumba", r"HitN_(?P<v>\d+)_\d+", 0)],
    "bongo_high": [(D + "perc/mid/bongoh", r"Hit1_v(?P<v>\d)", 0)],
    "bongo_low": [(D + "perc/mid/bongol", r"Hit1_v(?P<v>\d)", 0)],
    "claves": [(D + "perc/mid/claves", r"Hit_v(?P<v>\d)", 0)],
    "cowbell": [(D + "perc/mid/cowbell", r"Normal_v(?P<v>\d)", 0)],
    "tamb": [(D + "perc/mid/tambourine", r"Shake", 0)],
    "guiro": [(D + "perc/mid/guiro", r"Guiro_Med", 0)],
    "guiro_fast": [(D + "perc/mid/guiro", r"Guiro_Fast", 0)],
    "triangle": [(D + "perc/mid/triangle", r"Triangle1_Hit_v(?P<v>\d)", 0)],
    "bass_drum": [(V + "Percussion", r"BDrumNewhit_v(?P<v>\d)_rr(?P<rr>\d)", 0)],
    "giant_drum": [(V + "VSCO 1 Percussion/drums/other/ethnic/giant/mallet", r"_hit_(?P<dyn>[a-z]+)_", 0)],
    "giant_stick": [(V + "VSCO 1 Percussion/drums/other/ethnic/giant/sticks", r"_hit_(?P<dyn>[a-z]+)_", 0)],
    "log_high": [(V + "Percussion", r"LogDrumHi_MedM_v(?P<v>\d)_rr(?P<rr>\d)", 0)],
    "log_low": [(V + "Percussion", r"LogDrumLo_MedM_v(?P<v>\d)_rr(?P<rr>\d)", 0)],
    "march": [(V + "Percussion", r"Snare2-HitSN_v(?P<v>\d)_rr(?P<rr>\d)", 0)],
    "march_roll": [(V + "Percussion", r"Snare2-rollSN_v(?P<v>\d)_rr(?P<rr>\d)", 0)],
    "cymbal": [(V + "Percussion", r"susCymb1-hit_(?P<dyn>[a-z]+)_rr(?P<rr>\d)", 0)],
    "cymbal_swell_short": [(V + "Percussion", r"susCymb1-cresc-(Short)_v1", 0)],
    "clap": [("body_percussion/Samples/body", r"^handclap(_vl(?P<v>\d))?_rr(?P<rr>\d)", 0)],
    "snap": [("body_percussion/Samples/body", r"^snap_[lr]_rr(?P<rr>\d)", 0)],
    "stomp": [("body_percussion/Samples/body", r"^stomp_[lr]_vl(?P<v>\d)_rr(?P<rr>\d)", 0)],
    "wood_shaker": [(V + "VSCO 1 Percussion/varWood/Camo's Shaker", r"^shake(?P<rr>\d)", 0)],
}
for _k in range(1, 4):
    KIT[f"timpani{_k}"] = [(V + "Percussion/Timpani", rf"Timpani{_k}_Hit_v(?P<v>\d)_rr(?P<rr>\d)", 0)]
KEEP = {"crash": 4.0, "cymbal": 5.0, "cymbal_swell_short": 6.0, "ride": 3.0,
        "brush_stir": 2.5, "march_roll": 4.0, "bass_drum": 3.0, "giant_drum": 3.0, "big_floor": 2.5, "triangle": 2.0}
DYN = {"ppp": 0, "pp": 1, "p": 2, "mp": 3, "mf": 4, "m": 4, "f": 5, "ff": 6, "fff": 7}

def decode(path, seconds):
    r = subprocess.run(["ffmpeg", "-v", "error", "-i", str(path), "-t", f"{seconds + 1.5}", "-f", "f32le", "-ac", "2", "-ar", str(SR), "-"], capture_output=True)
    if r.returncode or not r.stdout:
        raise RuntimeError(f"cannot read {path}: {r.stderr[:200]}")
    return np.frombuffer(r.stdout, np.float32).reshape(-1, 2).copy()

def onset(x):
    """First moment the sound speaks. Recordings start with silence, and that would drag every note late."""
    env = ndimage.maximum_filter1d(np.abs(x).max(1), 32)
    hot = np.flatnonzero(env > env.max() * 0.06)
    return max(int(hot[0]) - int(0.002 * SR), 0) if len(hot) else 0

def pitch(x, near, reach=24.6):
    """Sounding pitch in MIDI numbers, searched up to `reach` semitones around `near`."""
    m = x[int(0.12 * SR):int(0.12 * SR) + 32768].mean(1)
    if len(m) < 6000:
        m = x[:32768].mean(1)
    m = np.pad(m * np.hanning(len(m)), (0, 131072 - len(m)))
    s = np.abs(np.fft.rfft(m))
    f = np.fft.rfftfreq(131072, 1 / SR)
    best = (-1.0, near)
    for n in np.arange(near - reach, near + reach + 0.1, 0.05):
        h = hz(n) * np.arange(1, 9)
        h = h[h < 9000]
        if len(h) < 2 or h[0] < 25:
            continue
        a = np.interp(h, f, s)
        between = np.interp(h - h[0] / 2, f, s)         # an octave too low puts partials between the real ones
        score = (np.log1p(a) * (0.84 ** np.arange(len(h)))).sum() - 0.9 * (np.log1p(between) * (0.84 ** np.arange(len(h)))).sum()
        if score > best[0]:
            best = (score, n)
    return best[1]

def _files(folder, pattern):
    rx = re.compile(pattern)
    out = []
    for p in sorted((ROOT / folder).glob("*")):
        if p.suffix in (".wav", ".flac"):
            m = rx.search(p.stem)
            if m:
                out.append((p, m.groupdict()))
    return out

def _layer_key(g):
    v = g.get("v")
    if g.get("dyn"):
        return DYN[g["dyn"]]
    if v is None:
        return 0
    return DYN[v] if v in DYN else int(v)

def build(name):
    """Read, trim, tune and level one instrument, and keep the result."""
    CACHE.mkdir(parents=True, exist_ok=True)
    store, meta = {}, []
    if name in PITCHED:
        folder, pat, keep, _, _, _ = PITCHED[name]
        files = _files(folder, pat)
        if not files:
            raise RuntimeError(f"no samples for {name}")
        with cf.ThreadPoolExecutor(8) as ex:
            audio = list(ex.map(lambda f: decode(f[0], keep), files))
        rows = []
        for (p, g), x in zip(files, audio):
            n = 21 + 2 * int(g["idx"]) if g.get("idx") else midi(g["note"])
            if g.get("idx") == "044":
                n = 108
            x = x[onset(x):][:int(keep * SR)]
            rows.append([n, _layer_key(g), x, p.name, int(g["take"]) if g.get("take") else 0])
        if name == "rhodes":                             # takes are numbered, not named by loudness: order them by ear
            for n in {r[0] for r in rows}:
                same = sorted([r for r in rows if r[0] == n], key=lambda r: np.sqrt((r[2][:SR] ** 2).mean()))
                for k, r in enumerate(same):
                    r[1] = k
        heard = [pitch(r[2], r[0]) for r in rows]
        shift = 12 * round(float(np.median([h - r[0] for h, r in zip(heard, rows)])) / 12)       # libraries disagree about octave numbers
        off = []
        for r, h in zip(rows, heard):
            r[0] += shift
            c = h - r[0]
            c -= 12 * round(c / 12)
            if abs(c) >= 0.6:         # a wild reading: look again, only close to the right note
                c = pitch(r[2], r[0], 0.6) - r[0]
            off.append(c)
            r.append(c if abs(c) < 0.55 else 0.0)        # small tuning errors are corrected, doubtful readings are ignored
        report = f"{name}: {len(rows)} samples, notes {min(r[0] for r in rows)}-{max(r[0] for r in rows)}, octave shift {shift}, off by up to {max(map(abs, off)):.2f}, unsure {sum(abs(c) >= 0.55 for c in off)}"
        layers = sorted({r[1] for r in rows})
        for r in rows:
            r[1] = layers.index(r[1])
        lv = np.array([20 * np.log10(np.sqrt((r[2][:int(0.6 * SR)] ** 2).mean()) + 1e-6) for r in rows])
        for k in range(len(layers)):
            idx = [i for i, r in enumerate(rows) if r[1] == k]
            mid = np.median(lv[idx])
            for i in idx:                                # even out the odd loud or quiet recording, keep a little nature
                rows[i][2] = rows[i][2] * db(-20 - mid - 0.75 * (lv[i] - mid))
        for i, r in enumerate(rows):
            store[f"a{i}"] = (np.clip(r[2], -4, 4) * 8000).astype(np.int16)
            meta.append([r[0], r[1], r[5]])
    else:
        parts = KIT[name]
        keep = KEEP.get(name, 1.4)
        hits = {}
        for folder, pat, g_db in parts:
            for p, g in _files(folder, pat):
                hits.setdefault((_layer_key(g), g.get("rr") or p.stem[-4:]), []).append((p, g_db))
        hits = {k: v for k, v in hits.items() if len(v) == len(parts) or len(parts) == 1}
        if not hits:
            raise RuntimeError(f"no samples for {name}")
        layers = sorted({k[0] for k in hits})
        clips = []
        for (v, rr), fs in sorted(hits.items(), key=lambda kv: (kv[0][0], str(kv[0][1]))):
            for group in ([fs] if len(parts) > 1 else [[f] for f in fs]):
                xs = [decode(p, keep) * db(g_db) for p, g_db in group]
                n = max(map(len, xs))
                x = sum(np.pad(a, ((0, n - len(a)), (0, 0))) for a in xs)
                x = x if "swell" in name or "roll" in name or "stir" in name else x[onset(x):]
                clips.append((layers.index(v), x[:int(keep * SR)]))
        top = max(np.sqrt((x[:int(0.12 * SR)] ** 2).mean()) for _, x in clips)
        peak = max(np.abs(x).max() for _, x in clips)
        for i, (v, x) in enumerate(clips):
            store[f"a{i}"] = (np.clip(x / peak, -1, 1) * 32000).astype(np.int16)
            meta.append([0, v, 0.0])
        report = f"{name}: {len(clips)} hits in {len(layers)} strengths, crest {20 * np.log10(peak / top):.0f} dB"
    np.savez(CACHE / f"{name}.npz", meta=np.array(meta, float), **store)
    return report

class Sampler:
    _made = {}

    @staticmethod
    def of(name):
        if name not in Sampler._made:
            Sampler._made[name] = Sampler(name)
        return Sampler._made[name]

    def __init__(self, name):
        self.name = name
        f = CACHE / f"{name}.npz"
        if not f.exists():
            build(name)
        z = np.load(f)
        self.meta = z["meta"]
        self.scale = 1 / 8000 if name in PITCHED else 1 / 32000
        self.raw = [z[f"a{i}"] for i in range(len(self.meta))]
        self.layers = int(self.meta[:, 1].max()) + 1
        self.turn = {}
        self.cache = {}
        _, _, _, self.release, self.speaks, self.rings = PITCHED.get(name, (0, 0, 0, 0.05, 0.0, True))
        self.kit = name not in PITCHED
        self.late = [self._late(x) if self.speaks else 0.0 for x in self.raw]

    @staticmethod
    def _late(x):
        """Seconds until a bowed or blown note reaches half its level, which is where the ear puts the beat."""
        e = ndimage.uniform_filter1d((x[:2 * SR].astype(np.float32) ** 2).mean(1), 880)
        return float(np.flatnonzero(e > np.percentile(e[:SR], 85) * 0.25)[0]) / SR

    def note(self, n, vel):
        """The recording for a note, tuned, and how early to start it. Repeats cycle through takes so nothing sounds copied."""
        want = min(int(vel * self.layers), self.layers - 1)
        if self.kit:
            idx = np.flatnonzero(self.meta[:, 1] == want)
            ratio = 2 ** (n / 12)
        else:
            d = np.abs(self.meta[:, 0] - n) + 5.0 * np.abs(self.meta[:, 1] - want)
            idx = np.flatnonzero(d <= d.min() + 1e-6)
            root = self.meta[idx[0], 0]
            idx = idx[self.meta[idx, 0] == root]
            ratio = 0
        k = self.turn.get((n, want), -1) + 1
        self.turn[(n, want)] = k
        i = int(idx[k % len(idx)])
        if (i, n) not in self.cache:
            x = self.raw[i].astype(np.float32) * self.scale
            r = ratio or 2 ** ((n - self.meta[i, 0] - self.meta[i, 2]) / 12)
            if abs(r - 1) > 1e-4:
                at = np.arange(int((len(x) - 3) / r)) * r
                x = np.stack([ndimage.map_coordinates(x[:, c], [at], order=3, mode="nearest") for c in (0, 1)], 1).astype(np.float32)
            late = self.late[i] / r
            if late > self.speaks:                       # a slow take: come in part way through its attack
                x = x[int((late - self.speaks) * SR):].copy()
                m = int(0.012 * SR)
                x[:m] *= np.linspace(0, 1, m, dtype=np.float32)[:, None]
            self.cache[(i, n)] = (x, min(late, self.speaks) * 0.9)
        return self.cache[(i, n)]

# --- synths ------------------------------------------------------------------------------------------------

def _saw(f, n, phase):
    p = (phase + np.arange(n) * f / SR) % 1.0
    d = f / SR
    y = 2 * p - 1
    a = p < d
    y[a] -= 2 * (p[a] / d) - (p[a] / d) ** 2 - 1
    b = p > 1 - d
    t = (p[b] - 1) / d
    y[b] -= t * t + 2 * t + 1
    return y

def _sweep(x, cut, q=0.8):
    """Low-pass whose cutoff moves: `cut` is one value per 64 samples."""
    out, zi = np.empty_like(x), np.zeros((2, 2))
    for k in range(0, len(x), 64):
        w = 2 * np.pi * min(max(cut[min(k // 64, len(cut) - 1)], 30.0), SR * 0.45) / SR
        al = np.sin(w) / (2 * q)
        c = np.cos(w)
        b = np.array([(1 - c) / 2, 1 - c, (1 - c) / 2]) / (1 + al)
        s = np.array([[b[0], b[1], b[2], 1, -2 * c / (1 + al), (1 - al) / (1 + al)]])
        y, z = signal.sosfilt(np.vstack([s, s]), x[k:k + 64], zi=zi)
        out[k:k + 64], zi = y, z
    return out

def _adsr(n, a, d, s, r, hold):
    t = np.arange(n) / SR
    e = np.minimum(t / max(a, 1e-4), 1.0)
    e *= s + (1 - s) * np.exp(-np.maximum(t - a, 0) / max(d, 1e-4))
    return (e * np.where(t > hold, np.exp(-(t - hold) / max(r / 3, 1e-4)), 1.0)).astype(np.float32)

def syn_pad(n, hold, vel, rng, bright=1100.0, attack=0.7, release=1.3):
    """Slow, wide string-machine chord tone."""
    ln = int((hold + release) * SR)
    f = hz(n)
    l, r = (sum(_saw(f * 2 ** (c / 1200), ln, rng.random()) for c in cs) for cs in ((-11, -3, 6), (-7, 2, 12)))
    t = np.arange(ln // 64 + 2) * 64 / SR
    cut = bright * (0.55 + 0.45 * np.minimum(t / (attack * 2), 1)) * (0.7 + 0.5 * vel)
    e = _adsr(ln, attack, 2.0, 0.85, release, hold)
    return np.stack([_sweep(l, cut), _sweep(r, cut)], 1) * e[:, None] * 0.12

def syn_pluck(n, hold, vel, rng, bright=2600.0, decay=0.22):
    """Soft analogue pluck for arpeggios."""
    ln = int((min(hold, 0.5) + 0.7) * SR)
    f = hz(n)
    x = 0.6 * _saw(f, ln, rng.random()) + 0.5 * _saw(f * 1.004, ln, rng.random()) + 0.35 * np.sin(2 * np.pi * f / 2 * np.arange(ln) / SR)
    t = np.arange(ln // 64 + 2) * 64 / SR
    y = _sweep(x, 260 + bright * (0.4 + 0.6 * vel) * np.exp(-t / decay), 1.0) * _adsr(ln, 0.004, 0.35, 0.12, 0.35, hold)
    return np.repeat(y[:, None], 2, 1) * 0.22

def syn_bass(n, hold, vel, rng, bright=700.0, decay=0.16, grit=1.4):
    """Round analogue bass."""
    ln = int((hold + 0.12) * SR)
    f = hz(n)
    x = 0.55 * _saw(f, ln, 0.0) + 0.3 * _saw(f * 0.9975, ln, 0.3) + 0.8 * np.sin(2 * np.pi * f * np.arange(ln) / SR)
    t = np.arange(ln // 64 + 2) * 64 / SR
    y = _sweep(x, 120 + bright * (0.4 + 0.6 * vel) * np.exp(-t / decay), 0.9)
    y = np.tanh(y * grit) / grit * _adsr(ln, 0.004, 0.5, 0.75, 0.09, hold)
    return np.repeat(y[:, None], 2, 1) * 0.3

def syn_lead(n, hold, vel, rng, bright=1900.0):
    """Mellow singing lead with a little late vibrato."""
    ln = int((hold + 0.3) * SR)
    t = np.arange(ln) / SR
    f = hz(n) * 2 ** (0.12 * np.sin(2 * np.pi * 5.1 * t) * np.clip((t - 0.25) / 0.4, 0, 1) / 12)
    ph = np.cumsum(f) / SR
    x = sum(np.sin(2 * np.pi * ph * k + 0.3 * k) / k ** 1.15 for k in range(1, 14) if hz(n) * k < 9000)
    y = _sweep(x, np.full(ln // 64 + 2, bright * (0.6 + 0.6 * vel))) * _adsr(ln, 0.03, 0.6, 0.8, 0.22, hold)
    d = int(0.011 * SR)
    return np.stack([y, 0.75 * y + 0.35 * np.pad(y, (d, 0))[:ln]], 1) * 0.16

def syn_organ(n, hold, vel, rng):
    """Drawbar organ through a slowly turning speaker."""
    ln = int((hold + 0.06) * SR)
    t = np.arange(ln) / SR
    y = sum(a * np.sin(2 * np.pi * hz(n) * k * t + rng.random() * 6.28) for k, a in ((0.5, 0.8), (1, 1.0), (1.5, 0.55), (2, 0.45), (3, 0.16), (4, 0.12)) if hz(n) * k < 7000)
    y = y + 0.4 * vel * np.sin(2 * np.pi * hz(n) * 3 * t) * np.exp(-t / 0.10)
    y *= _adsr(ln, 0.006, 1.0, 1.0, 0.04, hold)
    rot = 2 * np.pi * 1.1 * t + rng.random() * 0.2
    return np.stack([y * (1 + 0.22 * np.sin(rot)), y * (1 - 0.22 * np.sin(rot))], 1) * 0.08

def syn_vibes(n, hold, vel, rng):
    """Vibraphone with soft mallets."""
    ln = int(min(hold + 0.9, 4.0) * SR)
    t = np.arange(ln) / SR
    f = hz(n)
    y = np.sin(2 * np.pi * f * t) * np.exp(-t / 1.5) + 0.22 * vel * np.sin(2 * np.pi * f * 3.98 * t) * np.exp(-t / 0.35) + 0.05 * vel * np.sin(2 * np.pi * f * 9.6 * t) * np.exp(-t / 0.05)
    y *= np.minimum(t / 0.003, 1) * _adsr(ln, 0.001, 9.0, 1.0, 0.5, hold + 0.2)
    m = 0.25 * np.sin(2 * np.pi * 4.6 * t)
    return np.stack([y * (1 + m), y * (1 - 0.6 * m)], 1) * 0.3

def syn_kick(n, hold, vel, rng):
    """Deep, soft electronic kick."""
    t = np.arange(int(0.45 * SR)) / SR
    y = np.sin(2 * np.pi * (47 * t + 105 * 0.028 * (1 - np.exp(-t / 0.028)))) * np.exp(-t / 0.16) * np.minimum(t / 0.0015, 1)
    return np.repeat((np.tanh(1.5 * y) * 0.75)[:, None], 2, 1)

def syn_clap(n, hold, vel, rng):
    """Soft machine clap with a short tail."""
    ln = int(0.35 * SR)
    t = np.arange(ln) / SR
    e = sum(np.where(t > d, np.exp(-(t - d) / 0.007), 0) for d in (0.0, 0.011, 0.021)) * 0.6 + np.where(t > 0.029, np.exp(-(t - 0.029) / 0.075), 0)
    x = signal.sosfilt(signal.butter(2, [750, 3600], "bandpass", fs=SR, output="sos"), rng.standard_normal((ln, 2)), axis=0)
    return x * e[:, None] * 0.55

def syn_tick(n, hold, vel, rng):
    """Dry closed machine hat, dull enough to live with."""
    ln = int(0.09 * SR)
    t = np.arange(ln) / SR
    x = signal.sosfilt(signal.butter(2, [5200, 10500], "bandpass", fs=SR, output="sos"), rng.standard_normal((ln, 2)), axis=0)
    return x * (np.exp(-t / 0.018))[:, None] * 0.5

def syn_riser(n, hold, vel, rng):
    """Wind that rises for `hold` seconds."""
    ln = int(hold * SR)
    t = np.linspace(0, 1, ln)
    x = np.stack([_sweep(rng.standard_normal(ln), 250 + 3200 * np.linspace(0, 1, ln // 64 + 2) ** 2, 1.4) for _ in (0, 1)], 1)
    return x * (t ** 2.2 * np.minimum((1 - t) * 40, 1))[:, None] * 0.35

SYNTHS = {"pad": syn_pad, "pluck": syn_pluck, "synbass": syn_bass, "lead": syn_lead, "organ": syn_organ, "vibes": syn_vibes, "ekick": syn_kick,
          "eclap": syn_clap, "ehat": syn_tick, "riser": syn_riser}

# --- harmony -----------------------------------------------------------------------------------------------

QUAL = {"": (0, 4, 7), "m": (0, 3, 7), "5": (0, 7), "6": (0, 4, 7, 9), "69": (0, 4, 7, 9, 14), "m6": (0, 3, 7, 9), "m69": (0, 3, 7, 9, 14), "7": (0, 4, 7, 10), "maj7": (0, 4, 7, 11),
        "m7": (0, 3, 7, 10), "9": (0, 4, 7, 10, 14), "maj9": (0, 4, 7, 11, 14), "m9": (0, 3, 7, 10, 14), "11": (0, 5, 7, 10, 14), "m11": (0, 3, 7, 10, 14, 17), "13": (0, 4, 10, 14, 21),
        "sus": (0, 5, 7), "sus2": (0, 2, 7), "7sus": (0, 5, 7, 10), "9sus": (0, 5, 7, 10, 14), "13sus": (0, 5, 10, 14, 21), "add9": (0, 4, 7, 14), "madd9": (0, 3, 7, 14), "dim": (0, 3, 6), "dim7": (0, 3, 6, 9),
        "m7b5": (0, 3, 6, 10), "aug": (0, 4, 8), "7b9": (0, 4, 7, 10, 13), "7#9": (0, 4, 7, 10, 15), "7#5": (0, 4, 8, 10), "maj7#11": (0, 4, 7, 11, 18), "mmaj7": (0, 3, 7, 11), "maj13": (0, 4, 11, 14, 21)}

class Chord:
    def __init__(self, name):
        self.name = name
        body, _, bass = name.partition("/")
        m = re.fullmatch(r"([A-G][#b]?)(.*)", body)
        if not m or m[2] not in QUAL:
            raise ValueError(f"unknown chord {name}")
        self.root = midi(m[1].lower() + "0") % 12
        self.iv = QUAL[m[2]]
        self.bass = midi(bass.lower() + "0") % 12 if bass else self.root
        self.pcs = [(self.root + i) % 12 for i in self.iv]

    def third(self):
        return next((i for i in self.iv if i in (3, 4)), 5)

    def seventh(self):
        return next((i for i in self.iv if i in (9, 10, 11)), 12)

    def fifth(self):
        return next((i for i in self.iv if i in (6, 7, 8)), 7)

def prog(text, beats=4):
    """'Dm9 | G13 C6 |' -> [(start beat, beats, Chord)]. Chords in one bar share it equally. % repeats the last bar."""
    out, bar, last = [], 0, None
    for cell in [c.strip() for c in text.replace("\n", " ").strip().strip("|").split("|")]:
        names = last if cell == "%" else cell.split()
        for i, n in enumerate(names):
            out.append((bar * beats + i * beats / len(names), beats / len(names), Chord(n)))
        last, bar = names, bar + 1
    return out

def voicing(ch, lo, hi, n, prev=None, rootless=True):
    """Close or slightly opened chord shape in a range that moves as little as possible from the previous one."""
    pcs = list(dict.fromkeys(ch.pcs))
    if rootless and len(pcs) > n and ch.root in pcs:
        pcs.remove(ch.root)
    fifth = (ch.root + 7) % 12
    if len(pcs) > n and fifth in pcs:
        pcs.remove(fifth)
    pcs = pcs[:max(n, 3)] if len(pcs) > n else pcs
    best, shape = 1e9, None
    want = np.array(prev if prev else np.linspace(lo + (hi - lo) * 0.25, hi - (hi - lo) * 0.2, n))
    for start in range(lo, hi):
        if start % 12 not in pcs:
            continue
        close = [start]
        order = sorted(pcs, key=lambda p: (p - start) % 12)
        k = 1
        while len(close) < n + 1:
            p = order[k % len(order)]
            close.append(close[-1] + ((p - close[-1]) % 12 or 12))
            k += 1
        for v in (close[:n], sorted([close[0], *[close[i] for i in range(2, n)], close[1] + 12]) if n > 3 else close[:n]):
            if max(v) > hi:
                continue
            gaps = np.diff(v)
            cost = np.abs(np.array(v) - want).sum() + 4 * (gaps == 1).sum() + (6 if v[0] < 50 and len(gaps) and gaps[0] < 5 else 0) + (3 if len(gaps) and gaps[-1] == 1 else 0)
            if cost < best:
                best, shape = cost, [int(q) for q in v]
    if shape is None:
        raise ValueError(f"{ch.name} does not fit {lo}-{hi}")
    return shape

# --- effects (all circular) --------------------------------------------------------------------------------

def _rbj(kind, f, g=0.0, q=0.707):
    a, w = 10 ** (g / 40), 2 * np.pi * f / SR
    c, s = np.cos(w), np.sin(w)
    al = s / (2 * q)
    if kind == "peak":
        b, d = [1 + al * a, -2 * c, 1 - al * a], [1 + al / a, -2 * c, 1 - al / a]
    elif kind == "low":
        r = 2 * np.sqrt(a) * al
        b, d = [a * (a + 1 - (a - 1) * c + r), 2 * a * (a - 1 - (a + 1) * c), a * (a + 1 - (a - 1) * c - r)], [a + 1 + (a - 1) * c + r, -2 * (a - 1 + (a + 1) * c), a + 1 + (a - 1) * c - r]
    elif kind == "high":
        r = 2 * np.sqrt(a) * al
        b, d = [a * (a + 1 + (a - 1) * c + r), -2 * a * (a - 1 + (a + 1) * c), a * (a + 1 + (a - 1) * c - r)], [a + 1 - (a - 1) * c + r, 2 * (a - 1 - (a + 1) * c), a + 1 - (a - 1) * c - r]
    elif kind == "hp":
        b, d = [(1 + c) / 2, -(1 + c), (1 + c) / 2], [1 + al, -2 * c, 1 - al]
    else:
        b, d = [(1 - c) / 2, 1 - c, (1 - c) / 2], [1 + al, -2 * c, 1 - al]
    return np.array([*b, *d]) / d[0]

def eq(x, bands):
    if not bands:
        return x
    n = min(len(x), 2 * SR)
    y = signal.sosfilt(np.array([_rbj(*b) for b in bands]), np.concatenate([x[-n:], x]), axis=0)
    return y[n:].astype(np.float32)

def gain_curve(x, thresh, ratio, attack=0.012, release=0.16, knee=6.0):
    """Compressor gain for a loop, run round twice so the end meets the start."""
    h = 64
    n = len(x) // h
    lv = 10 * np.log10((x[:n * h] ** 2).mean(1).reshape(n, h).mean(1) + 1e-9)
    over = lv - thresh
    want = -(1 - 1 / ratio) * np.where(over < -knee / 2, 0, np.where(over > knee / 2, over, (over + knee / 2) ** 2 / (2 * knee)))
    ca, cr = np.exp(-h / SR / attack), np.exp(-h / SR / release)
    g, out = 0.0, np.empty(n)
    for _ in (0, 1):
        for i, w in enumerate(want.tolist()):
            c = ca if w < g else cr
            g = c * g + (1 - c) * w
            out[i] = g
    return db(np.interp(np.arange(len(x)), np.arange(n) * h + h / 2, out, period=n * h)).astype(np.float32)

def squash(x, thresh=-20, ratio=2.5, attack=0.012, release=0.16, makeup=0.0):
    return x * (gain_curve(x, thresh, ratio, attack, release) * db(makeup))[:, None]

def drive(x, amount):
    return np.tanh(x * amount) / amount

_ir = {}
def room(seconds, dark, pre, seed):
    """Impulse response of a room: early reflections, then noise that dies away faster in the treble."""
    key = (seconds, dark, pre, seed)
    if key not in _ir:
        rng = np.random.default_rng(seed)
        n = int(seconds * 1.25 * SR)
        t = np.arange(n) / SR
        out = np.zeros((n, 2))
        for lo, hi, k in ((60, 300, 1.0), (300, 1200, 0.95), (1200, 3500, 0.7), (3500, 9000, 0.38)):
            sos = signal.butter(2, [lo, hi], "bandpass", fs=SR, output="sos")
            amp = 1.0 if lo < 1200 else dark
            out += signal.sosfilt(sos, rng.standard_normal((n, 2)), axis=0) * np.exp(-6.9 * t / (seconds * k))[:, None] * amp / np.sqrt(hi - lo) * 20
        out *= np.minimum(t / 0.018, 1)[:, None]
        for _ in range(9):
            i = int(rng.uniform(0.006, 0.055) * SR)
            out[i, rng.integers(2)] += rng.choice([-1, 1]) * rng.uniform(0.8, 2.2)
        out = np.pad(out, ((int(pre * SR), 0), (0, 0)))
        _ir[key] = (out / np.sqrt((out ** 2).sum(0).mean())).astype(np.float32)
    return _ir[key]

def convolve(x, ir):
    """Circular, so a tail at the end of the loop is already sounding at its start."""
    n = len(x)
    full = np.zeros((n, 2), np.float32)
    for k in range(0, len(ir), n):
        part = ir[k:k + n]
        full[:len(part)] += part
    return np.fft.irfft(np.fft.rfft(x, axis=0) * np.fft.rfft(full, axis=0), n, axis=0).astype(np.float32)

def echo_ir(seconds, feedback, dark=1800.0, taps=7):
    """Ping-pong echo, each repeat duller than the last."""
    ir = np.zeros((int(seconds * SR * (taps + 1)) + SR // 10, 2), np.float32)
    blip = np.zeros(2048)
    blip[0] = 1
    for k in range(1, taps + 1):
        blip = signal.sosfilt(signal.butter(1, dark, fs=SR, output="sos"), blip)
        i = int(k * seconds * SR)
        ir[i:i + 2048, k % 2] += blip * feedback ** (k - 1)
        ir[i:i + 2048, 1 - k % 2] += blip * feedback ** (k - 1) * 0.25
    return ir

def wobble(x, depth_ms, rate, spread=0.0):
    """Chorus or tape drift. The rate is nudged so whole cycles fit the loop."""
    n = len(x)
    r = max(round(rate * n / SR), 1) / n
    t = np.arange(n)
    out = np.empty_like(x)
    for c in (0, 1):
        at = (t - (depth_ms / 1000 * SR) * (1.2 + np.sin(2 * np.pi * r * t + c * spread))) % n
        i = at.astype(np.int64)
        f = (at - i).astype(np.float32)
        out[:, c] = x[i, c] * (1 - f) + x[(i + 1) % n, c] * f
    return out

def loudness(x):
    """Integrated loudness (BS.1770) in LUFS."""
    y = signal.sosfilt(np.array([_rbj("high", 1681.97, 4.0, 0.7071), _rbj("hp", 38.135, 0, 0.5003)]), x, axis=0)
    h = int(0.1 * SR)
    n = len(y) // h
    p = (y[:n * h] ** 2).reshape(n, h, 2).mean(1).sum(1)
    b = np.convolve(p, np.ones(4) / 4, "valid")
    lv = -0.691 + 10 * np.log10(b + 1e-12)
    keep = lv > -70
    if not keep.any():
        return -99.0
    keep &= lv > -0.691 + 10 * np.log10(b[keep].mean()) - 10
    return float(-0.691 + 10 * np.log10(b[keep].mean()))

# --- a track -----------------------------------------------------------------------------------------------

class Channel:
    def __init__(self, track, stem, inst, lu=-12.0, pan=0.0, rev=0.12, echo=0.0, eq=(), width=1.0, comp=None, grit=0.0, chorus=None, duck=0.0, loose=1.0, **voice):
        self.t, self.stem, self.inst, self.lu, self.pan, self.rev, self.echo = track, stem, inst, lu, pan, rev, echo
        self.eq, self.width, self.comp, self.grit, self.chorus, self.duck, self.loose, self.voice = eq, width, comp, grit, chorus, duck, loose, voice
        self.notes = []                        # (beat, pitch or drum name, beats, velocity)

    # Every writer below returns the channel, so parts can be chained.

    def hit(self, beat, what, length=0.5, vel=0.7):
        self.notes.append((beat, what, length, vel))
        return self

    def line(self, bar, text, vel=0.7, up=0, beats=4):
        """'d4/1 f4/.5 r/.5 a4+d5/2!' : pitch / beats, r is a rest, + stacks notes, ! accents, ~ softens."""
        b = bar * beats
        for k, cell in enumerate(text.split("|")):
            total = sum(float(tok.partition("/")[2].rstrip("!~")) for tok in cell.split())
            if "|" in text and abs(total - beats) > 1e-6:
                raise ValueError(f"{self.t.name} {self.inst}: bar {k + 1} of '{text[:40]}' has {total} beats")
        for tok in text.split():
            if tok == "|":
                continue
            p, _, ln = tok.partition("/")
            v = vel * (1.22 if ln.endswith("!") else 0.72 if ln.endswith("~") else 1.0)
            ln = float(ln.rstrip("!~"))
            if p != "r":
                for q in p.split("+"):
                    self.notes.append((b, midi(q) + up, ln, min(v, 1.0)))
            b += ln
        return self

    def steps(self, bars, pattern, what=None, vel=0.7, div=4, length=None):
        """Drum-machine rows: X accent, x normal, o ghost, . rest; a pattern longer than one bar runs across bars."""
        p = pattern.replace(" ", "").replace("|", "")
        per = 4 * div
        bars = list(bars)
        for k, bar in enumerate(bars):
            for i in range(per):
                c = p[(k * per + i) % len(p)]
                if c in ".-":
                    continue
                self.notes.append((bar * 4 + i / div, what if what is not None else 0, length or 1 / div, min(vel * {"X": 1.25, "x": 1.0, "o": 0.45}[c], 1.0)))
        return self

    def chords(self, pr, rhythm="x---------------", n=4, lo=52, hi=72, vel=0.6, div=4, strum=0.0, bars=None, rootless=True, spread=0.0):
        """Play a progression in a rhythm: x starts a chord, - holds it, . is silence. Shapes are voice-led."""
        self.t.prog = pr
        r = rhythm.replace(" ", "").replace("|", "")
        prev = None
        for s, ln, ch in pr:
            v = voicing(ch, lo, hi, n, prev, rootless)
            prev = v
            if bars is not None and int(s // 4) not in bars:
                continue
            i0, i1 = round(s * div), round((s + ln) * div)
            i = i0
            while i < i1:
                c = r[i % len(r)]
                if c in "xXo" or (i == i0 and c == "-"):
                    j = i + 1
                    while j < i1 and r[j % len(r)] == "-":
                        j += 1
                    for k, q in enumerate(v):
                        self.notes.append((i / div + k * strum, q, (j - i) / div - k * strum, min(vel * {"X": 1.25, "x": 1, "o": 0.5, "-": 1}[c] * (1 - spread * (k % 2)), 1.0)))
                    i = j
                else:
                    i += 1
        return self

    def arp(self, pr, order="0123", n=4, lo=60, hi=79, vel=0.55, div=4, length=None, bars=None, rootless=True, accent=4):
        """Walk through each chord's notes: digits pick a chord tone from the bottom, . rests. + raises an octave."""
        toks = re.findall(r"\d\+?|\.", order)
        prev = None
        for s, ln, ch in pr:
            v = voicing(ch, lo, hi, n, prev, rootless)
            prev = v
            if bars is not None and int(s // 4) not in bars:
                continue
            for i in range(round(s * div), round((s + ln) * div)):
                k = toks[i % len(toks)]
                if k != ".":
                    self.notes.append((i / div, v[int(k[0]) % n] + (12 if k.endswith("+") else 0), length or 1 / div, vel * (1.0 if i % accent == 0 else 0.8)))
        return self

    def bass(self, pr, rhythm, lo=28, vel=0.75, div=4, bars=None):
        """R root, 5 fifth, 3 third, 7 seventh, 8 octave, a step up from below into the next chord, A from above; - holds, . rests."""
        r = rhythm.replace(" ", "").replace("|", "")
        for k, (s, ln, ch) in enumerate(pr):
            if bars is not None and int(s // 4) not in bars:
                continue
            root = lo + (ch.bass - lo) % 12
            after = pr[(k + 1) % len(pr)][2]
            nxt = lo + (after.bass - lo) % 12
            while nxt - root > 6: nxt -= 12
            while root - nxt > 6: nxt += 12
            i0, i1 = round(s * div), round((s + ln) * div)
            i = i0
            while i < i1:
                c = r[i % len(r)]
                if c == "-" and i == i0:
                    c = "R"
                if c in ".-":
                    i += 1
                    continue
                base = ch.root - ch.bass if ch.bass != ch.root else 0
                p = {"R": root, "r": root, "5": root + base + ch.fifth(), "3": root + base + ch.third(), "7": root + base + ch.seventh(), "8": root + 12, "a": nxt - 1, "A": nxt + 1, "4": root + base + 5, "l": root + base + ch.fifth() - 12}[c]
                if p < lo - 3:
                    p += 12
                j = i + 1
                while j < i1 and r[j % len(r)] == "-":
                    j += 1
                self.notes.append((i / div, p, (j - i) / div * 0.96, min(vel * (0.8 if c == "r" else 1.0) * (1.08 if i % (4 * div) == 0 else 0.96), 1.0)))
                i = j
        return self

    def walk(self, pr, lo=30, vel=0.72, bars=None, seed=3):
        """Walking bass: root on the change, chord and scale tones between, a half step into the next root."""
        rng = np.random.default_rng(seed)
        at = None
        for k, (s, ln, ch) in enumerate(pr):
            root = lo + (ch.bass - lo) % 12
            if at is not None and abs(root + 12 - at) < abs(root - at) and root + 12 <= lo + 20:
                root += 12
            after = pr[(k + 1) % len(pr)][2]
            nxt = lo + (after.bass - lo) % 12
            while root - nxt > 6: nxt += 12
            while nxt - root > 6: nxt -= 12
            third, fifth, sev = root + ch.third(), root + ch.fifth(), root + ch.seventh()
            line = [root]
            if round(ln) >= 4:
                line += [[third, fifth], [fifth, third + 12 if third + 12 < lo + 24 else third], [third, sev - 12 if sev - 12 >= lo - 2 else fifth], [root + 2, third]][rng.integers(4)]
            line = line[:max(round(ln) - 1, 1)]
            if round(ln) >= 2:
                line.append(nxt + (1 if rng.random() < 0.45 else -1))
            if nxt < lo - 2:
                line[-1] += 12
            at = line[-1]
            if bars is not None and int(s // 4) not in bars:
                continue
            for i, p in enumerate(line):
                self.notes.append((s + i, p, 0.92, vel * (1.0 if i % 2 == 0 else 0.92)))
                if rng.random() < 0.10:
                    self.notes.append((s + i + 0.67, p, 0.2, vel * 0.45))
        return self

class Track:
    def __init__(self, name, title, bpm, bars, stems=("base", "mid", "top"), swing=0.0, space=1.6, dark=0.7, level=-18.0, seed=None, echo=0.75):
        self.name, self.title, self.bpm, self.bars, self.stems, self.swing, self.level = name, title, bpm, bars, stems, swing, level
        self.rng = np.random.default_rng(seed if seed is not None else int(hashlib.md5(name.encode()).hexdigest()[:8], 16))
        # A whole number of samples, so the stems stay locked and the loop point is exact.
        self.n = int(round(bars * 4 * 60 / bpm * SR))
        self.space, self.dark, self.echo_beats = space, dark, echo
        self.channels = []
        self.kicks = []

    def lint(self):
        """Notes that rub: held against a chord a half step above one of its tones, or outside chord and scale."""
        out = []
        for c in self.channels:
            if c.inst not in PITCHED and c.inst not in SYNTHS:
                continue
            for b, n, ln, v in c.notes:
                if isinstance(n, str) or n < 24 or ln < 0.9:
                    continue
                for s, d, ch in self.prog:
                    shared = min(b + ln, s + d) - max(b, s)
                    pc = n % 12
                    if shared >= 0.9 and pc not in ch.pcs and pc != ch.bass and any((pc - q) % 12 == 1 for q in ch.pcs):
                        out.append(f"{self.name} {c.inst} bar {int(b // 4) + 1} beat {b % 4 + 1:g}: {'C C# D Eb E F F# G Ab A Bb B'.split()[pc]} over {ch.name}")
        return sorted(set(out))

    def ch(self, stem, inst, **kw):
        c = Channel(self, stem, inst, **kw)
        self.channels.append(c)
        return c

    def beat(self, b):
        """Seconds of a beat, with swing: off-beat eighths (or sixteenths at half strength) arrive late."""
        if self.swing:
            whole = np.floor(b)
            f = b - whole
            f = f / 0.5 * (0.5 + self.swing / 6) if f <= 0.5 else (0.5 + self.swing / 6) + (f - 0.5) / 0.5 * (0.5 - self.swing / 6)
            b = whole + f
        return b * 60 / self.bpm

    def _place(self, buf, x, at):
        i = int(round(at * SR)) % self.n
        while len(x):
            m = min(len(x), self.n - i)
            buf[i:i + m] += x[:m]
            x, i = x[m:], 0

    def _render(self, c):
        buf = np.zeros((self.n, 2), np.float32)
        made = {}
        order = sorted(range(len(c.notes)), key=lambda k: c.notes[k][0])
        for k in order:
            b, what, ln, vel = c.notes[k]
            vel = float(np.clip(vel * (1 + 0.06 * c.loose * self.rng.standard_normal()), 0.05, 1.0))
            at = self.beat(b) + 0.0045 * c.loose * self.rng.standard_normal()
            hold = max(self.beat(b + ln) - self.beat(b), 0.04)
            name = what if isinstance(what, str) else c.inst
            pan = c.pan
            if isinstance(name, tuple):
                name, pan = name
            if name in SYNTHS:
                n = 0 if isinstance(what, str) else what
                key = (name, n, round(hold, 2), round(vel * 6), int(self.rng.integers(3)))      # three takes of each note, reused
                if key not in made:
                    made[key] = SYNTHS[name](n, round(hold, 2), round(vel * 6) / 6, self.rng, **c.voice).astype(np.float32)
                x = made[key] * (0.35 + 0.65 * vel) ** 1.3
            else:
                s = Sampler.of(name)
                x, early = s.note(0 if isinstance(what, str) else what, vel)
                at -= early
                strength = vel ** 1.6 if s.kit else (0.25 + 0.75 * vel) ** 1.7
                if s.kit and s.layers > 1:                 # the recording is already softer; do not count it twice
                    strength = 0.35 * strength + 0.65 * (strength / max(((min(int(vel * s.layers), s.layers - 1) + 0.6) / s.layers) ** 1.6, 0.02)) * ((min(int(vel * s.layers), s.layers - 1) + 0.6) / s.layers) ** 0.6
                if s.rings:
                    x = x * strength
                else:
                    m = min(int((hold + s.release) * SR), len(x))
                    e = np.ones(m, np.float32)
                    f0 = min(int(hold * SR), m)
                    if m > f0:
                        e[f0:] = np.cos(np.linspace(0, np.pi / 2, m - f0)) ** 2
                    tail = min(m, 600)
                    if m == len(x):
                        e[-tail:] *= np.linspace(1, 0, tail)
                    x = x[:m] * e[:, None] * strength
            self._place(buf, x, at)
        if c.pan:
            a = (c.pan + 1) * np.pi / 4
            mono = buf.mean(1, keepdims=True)
            keep = 1 - abs(c.pan) * 0.6
            buf = (buf * keep + mono * (1 - keep)) * np.array([np.cos(a), np.sin(a)], np.float32) * 1.414
        if c.width != 1.0:
            m, s = buf.mean(1, keepdims=True), (buf[:, :1] - buf[:, 1:]) / 2 * c.width
            buf = np.concatenate([m + s, m - s], 1)
        buf = eq(buf, list(c.eq))
        buf *= db(-18 - loudness(buf))          # a known level going into the effects, whatever the recording was
        if c.grit:
            buf = drive(buf, c.grit)
        if c.chorus:
            buf = 0.7 * buf + 0.55 * wobble(buf, *c.chorus, spread=1.7)
        if c.comp:
            buf = squash(buf, *c.comp)
        if c.duck and self.kicks:
            t = np.zeros(self.n, np.float32)
            shape = c.duck * np.exp(-np.arange(int(0.30 * SR)) / SR / 0.11).astype(np.float32)
            for b in self.kicks:
                i = int(self.beat(b) * SR) % self.n
                m = min(len(shape), self.n - i)
                t[i:i + m] = np.maximum(t[i:i + m], shape[:m])
            buf *= (1 - ndimage.uniform_filter1d(t, 220, mode="wrap"))[:, None]
        # `lu` is how loud the part is while it plays, against a full mix at 0. It is measured, not guessed.
        return buf * db(c.lu - loudness(buf))

    def render(self):
        """-> {stem: stereo audio}, levelled so that all stems together hit the target loudness."""
        out = {s: np.zeros((self.n, 2), np.float32) for s in self.stems}
        rev = {s: np.zeros((self.n, 2), np.float32) for s in self.stems}
        ech = {s: np.zeros((self.n, 2), np.float32) for s in self.stems}
        for c in self.channels:
            if not c.notes:
                raise ValueError(f"{self.name}: nothing written for {c.inst}")
            x = self._render(c)
            out[c.stem] += x
            rev[c.stem] += x * c.rev
            ech[c.stem] += x * c.echo
        ir = room(self.space, self.dark, 0.018, 11)
        eir = echo_ir(self.echo_beats * 60 / self.bpm, 0.42)
        for s in self.stems:
            if np.abs(ech[s]).max() > 0:
                e = convolve(eq(ech[s], [("hp", 260)]), eir)
                out[s] += e
                rev[s] += e * 0.25
            if np.abs(rev[s]).max() > 0:
                out[s] += convolve(eq(rev[s], [("hp", 170), ("high", 5000, -3.0)]), ir) * 1.0
            # Rumble nobody hears goes; a shallow dip leaves room for the streamer's voice; the very top is eased.
            out[s] = eq(out[s], [("hp", 32), ("low", 125, 4.0), ("peak", 650, -1.8, 0.5), ("peak", 2300, -2.5, 0.7), ("high", 5000, -1.5), ("high", 9000, -2.5)])
        for _ in (0, 1):                       # glue: one gain ride for the whole mix, shared by every stem
            mix = sum(out.values())
            g = db(self.level - loudness(mix))
            for s in self.stems:
                out[s] = out[s] * g
            mix = mix * g
            ride = gain_curve(mix, self.level + 3, 2.0, 0.02, 0.22) if _ == 0 else None
            if ride is not None:
                for s in self.stems:
                    out[s] = out[s] * ride[:, None]
        peak = np.abs(sum(out.values())).max()
        if peak > 0.84:                        # shave the few highest peaks, again the same for every stem
            mix = np.abs(sum(out.values())).max(1)
            need = np.minimum(0.84 / np.maximum(mix, 1e-6), 1.0)
            need = ndimage.minimum_filter1d(need, 400, mode="wrap")
            need = ndimage.uniform_filter1d(need, 400, mode="wrap").astype(np.float32)
            for s in self.stems:
                out[s] = out[s] * need[:, None]
        return out
