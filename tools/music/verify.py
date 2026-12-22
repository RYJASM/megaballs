"""Two checks on the band. pitch: plays every pitched note the tracks use and measures what comes out.
balance FILES...: average tone of finished loops in octave bands, against a typical warm mix."""
import concurrent.futures as cf, pathlib, sys
import numpy as np
import band, tracks

def used():
    out = {}
    for f in tracks.ALL:
        for c in f().channels:
            if c.inst in band.PITCHED:
                out.setdefault(c.inst, set()).update(n[1] for n in c.notes if not isinstance(n[1], str))
    return out

def check(job):
    name, notes = job
    s = band.Sampler.of(name)
    lo, hi = s.meta[:, 0].min(), s.meta[:, 0].max()
    wrong, far = [], [n for n in notes if n < lo - 4 or n > hi + 4]
    for n in sorted(notes):
        x = s.note(n, 0.6)[0]
        m = x[int(0.05 * band.SR):int(0.05 * band.SR) + 40000].mean(1)
        m = np.pad(m * np.hanning(len(m)), (0, 1 << 17))[:1 << 17]
        sp, f = np.abs(np.fft.rfft(m)), np.fft.rfftfreq(1 << 17, 1 / band.SR)
        # Strongest agreement with the harmonics of the note asked for, a few semitones either way.
        def score(q):
            h = band.hz(q) * np.arange(1, 7)
            return np.interp(h[h < 9000], f, sp).sum()
        cand = np.arange(n - 3, n + 3.01, 0.05)
        got = cand[int(np.argmax([score(q) for q in cand]))]
        if abs(got - n) > 0.3:
            wrong.append(f"{n}->{got:.1f}")
    return f"{name}: {len(notes)} notes {min(notes)}-{max(notes)} (recorded {lo:.0f}-{hi:.0f})" + (f"  OFF {' '.join(wrong)}" if wrong else "  in tune") + (f"  STRETCHED {far}" if far else "")

WARM = {63: 0, 125: -1, 250: -4, 500: -7, 1000: -11, 2000: -15, 4000: -20, 8000: -27}
def balance(path):
    x = band.decode(path, 200).mean(1)
    seg = x[:len(x) // 16384 * 16384].reshape(-1, 16384) * np.hanning(16384)
    p = (np.abs(np.fft.rfft(seg)) ** 2).mean(0)
    f = np.fft.rfftfreq(16384, 1 / band.SR)
    lv = {c: 10 * np.log10(p[(f >= c / 1.414) & (f < c * 1.414)].sum() + 1e-12) for c in WARM}
    shift = np.mean([lv[c] - WARM[c] for c in WARM])
    return f"{pathlib.Path(path).stem:32s} " + " ".join(f"{c}:{lv[c] - WARM[c] - shift:+5.1f}" for c in WARM)

if __name__ == "__main__":
    with cf.ProcessPoolExecutor(6) as ex:
        if sys.argv[1] == "pitch":
            for r in ex.map(check, used().items()): print(r, flush=True)
        else:
            for r in ex.map(balance, sys.argv[2:]): print(r, flush=True)
