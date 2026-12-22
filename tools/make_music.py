"""Record the game's music: every track in tools/music/tracks.py, split into stems, as seamless loops in assets/music.
Run: python tools/make_music.py [--check] [--mix=FOLDER] [track names]      (first: python -I tools/music/fetch.py)"""
import concurrent.futures as cf, os, pathlib, subprocess, sys, time, wave
sys.path.insert(0, str(pathlib.Path(__file__).parent / "music"))
import numpy as np
import band, tracks

OUT = pathlib.Path(__file__).resolve().parents[1] / "assets" / "music"
SFX = OUT.parent / "sfx"

MIX = next((a.split("=", 1)[1] for a in sys.argv if a.startswith("--mix=")), "")

def save(x, path):
    r = subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "f32le", "-ar", str(band.SR), "-ac", "2", "-i", "-", "-c:a", "libvorbis", "-q:a", "4", str(path)], input=x.astype(np.float32).tobytes(), capture_output=True)
    if r.returncode:
        raise RuntimeError(r.stderr.decode()[:300])
    back = subprocess.run(["ffmpeg", "-v", "error", "-i", str(path), "-f", "f32le", "-ac", "2", "-"], capture_output=True).stdout
    return len(back) // 8

def cue(name):
    """A one-off: played once, faded at the end, saved with the other sounds."""
    t, seconds = getattr(tracks, name)()
    x = sum(t.render().values())[:int(seconds * band.SR)]
    fade = int(1.6 * band.SR)
    x[-fade:] *= (np.cos(np.linspace(0, np.pi / 2, fade)) ** 2)[:, None]
    write(name, x)
    return f"{name:24s} {seconds:5.1f} s  LUFS {band.loudness(x):.1f}"

def write(name, x):
    with wave.open(str(SFX / f"{name.removeprefix('cue_')}.wav"), "wb") as w:
        w.setnchannels(2); w.setsampwidth(2); w.setframerate(band.SR)
        w.writeframes((np.clip(x, -1, 1) * 32767).astype("<i2").tobytes())

def cue_roll():
    """The last seconds before the start: a drum on each count, wind and cymbal rising into GO."""
    sr, n = band.SR, int(3.0 * band.SR)
    rng = np.random.default_rng(4)
    x = band.SYNTHS["riser"](0, 3.0, 1.0, rng).astype(np.float32)[:n] * 0.5
    c, _ = band.Sampler.of("cymbal_swell_short").note(0, 0.7)
    top = int(np.argmax(band.ndimage.uniform_filter1d(np.abs(c).max(1), 4000)))
    c = c[max(top - n, 0):top]
    x[n - len(c):] += c * 0.35 * np.linspace(0, 1, len(c))[:, None]
    r, _ = band.Sampler.of("march_roll").note(0, 0.4)
    r = np.resize(r[int(0.3 * sr):int(2.8 * sr)], (n, 2)) * (np.linspace(0, 1, n) ** 2)[:, None]
    x += r * 0.22
    for k, v in ((0, 0.5), (1, 0.62), (2, 0.75)):
        for name, g in (("big_floor", 0.55), ("bass_drum", 0.7)):
            d, _ = band.Sampler.of(name).note(0, v)
            m = min(len(d), n - k * sr)
            x[k * sr:k * sr + m] += d[:m] * g * v
    x = band.signal.sosfilt(np.array([band._rbj("hp", 35), band._rbj("high", 4500, -7)]), x, axis=0)
    x += band.signal.fftconvolve(x, band.room(1.2, 0.5, 0.01, 11)[:sr], axes=0)[:n] * 0.10
    x[-int(0.02 * sr):] *= np.linspace(1, 0, int(0.02 * sr))[:, None]
    x *= 0.6 / np.abs(x).max()
    write("roll", x)
    return f"{'cue_roll':24s}   3.0 s  LUFS {band.loudness(x):.1f}"

def setmix(folder):
    global MIX
    MIX = folder

def one(name):
    t0 = time.time()
    t = getattr(tracks, name)()
    mix = t.render()
    full = sum(mix.values())
    lens = {s: save(x, OUT / (f"{name}.ogg" if len(mix) == 1 else f"{name}_{s}.ogg")) for s, x in mix.items()}
    if MIX:                                 # everything together, to measure or listen to outside the game
        save(full, pathlib.Path(MIX) / f"{name}.ogg")
    bad = {s: n for s, n in lens.items() if n != t.n}
    parts, run = [], 0
    for s in t.stems:                       # how loud it is as the stems are added
        run = run + mix[s]
        parts.append(f"{s} {band.loudness(run):.1f}")
    return f"{name:24s} {t.n / band.SR:5.1f} s  LUFS {', '.join(parts):40s} peak {20 * np.log10(np.abs(full).max()):.1f} dB  {time.time() - t0:.0f} s" + (f"  LENGTH WRONG {bad} want {t.n}" if bad else "")

if __name__ == "__main__":
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    names = args or [f.__name__ for f in tracks.ALL]
    cues = [n for n in names if n.startswith("cue_")] or ([] if args else ["cue_win_a", "cue_win_b", "cue_roll"])
    names = [n for n in names if n not in cues]
    if "--check" in sys.argv:
        for n in names:
            t = getattr(tracks, n)()
            rub = t.lint()
            print(f"{n}: {len(t.channels)} parts, {sum(len(c.notes) for c in t.channels)} notes, {len(rub)} to look at")
            print(*("   " + r for r in rub[:40]), sep="\n") if rub else None
        sys.exit()
    OUT.mkdir(parents=True, exist_ok=True)
    if os.name == "nt":                     # stay out of the way of whatever else is running
        import ctypes
        ctypes.windll.kernel32.SetPriorityClass(ctypes.windll.kernel32.GetCurrentProcess(), 0x4000)
    with cf.ProcessPoolExecutor(6, initializer=setmix, initargs=(MIX,)) as ex:
        done = [ex.submit(one, n) for n in names] + [ex.submit(cue_roll) if n == "cue_roll" else ex.submit(cue, n) for n in cues]
        for r in done:
            print(r.result(), flush=True)
