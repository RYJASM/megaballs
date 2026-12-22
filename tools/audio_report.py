"""Measure recorded mixes (tests/autotest.gd --rec=FILE): python tools/audio_report.py a.wav b.wav
loud    integrated loudness, LUFS            range  loudness range, LU (higher = more light and shade)
swing   10th to 90th percentile of the level in 0.4 s windows, dB
bright  share of energy above 2 kHz, %       centre energy-weighted middle frequency, Hz
hits    sharp attacks per second             peak   highest sample, dBFS      width  stereo side/mid, dB"""
import re, subprocess, sys, wave
from pathlib import Path
import numpy as np

def read(p):
    with wave.open(str(p)) as w:
        x = np.frombuffer(w.readframes(w.getnframes()), "<i2").astype(float) / 32768
        return x.reshape(-1, w.getnchannels()), w.getframerate()

def report(p):
    x, sr = read(p)
    if x.shape[1] == 1: x = np.repeat(x, 2, 1)
    m = x.mean(1); side = (x[:, 0] - x[:, 1]) / 2
    n = 2048; hop = 512
    fr = np.lib.stride_tricks.sliding_window_view(m, n)[::hop] * np.hanning(n)
    sp = np.concatenate([np.abs(np.fft.rfft(fr[i:i + 2000], axis=1)) ** 2 for i in range(0, len(fr), 2000)])
    f = np.fft.rfftfreq(n, 1 / sr); tot = sp.sum(0)
    lv = 10 * np.log10(np.convolve(sp.sum(1), np.ones(34) / 34, "valid")[::34] + 1e-9)
    lv = lv[lv > lv.max() - 60]
    flux = np.maximum(10 * np.log10(sp[1:, 24:].sum(1) + 1e-6) - 10 * np.log10(sp[:-1, 24:].sum(1) + 1e-6), 0)
    e = subprocess.run(["ffmpeg", "-hide_banner", "-nostats", "-i", str(p), "-af", "ebur128", "-f", "null", "-"], capture_output=True, text=True).stderr
    tail = e[e.rfind("Integrated"):]
    I, R = (float(re.search(k + r":\s+(-?[\d.]+)", tail).group(1)) for k in ("I", "LRA"))
    print(f"{Path(p).stem:<14}{len(m) / sr:5.0f}s loud {I:6.1f}  range {R:4.1f}  swing {np.percentile(lv, 90) - np.percentile(lv, 10):4.1f}  "
          f"bright {100 * tot[f > 2000].sum() / tot.sum():5.1f}%  centre {(tot * f).sum() / tot.sum():5.0f} Hz  hits {(flux > 4).sum() / (len(m) / sr):4.1f}/s  "
          f"peak {20 * np.log10(np.abs(x).max() + 1e-9):5.1f}  width {10 * np.log10((side ** 2).sum() / max((m ** 2).sum(), 1e-12) + 1e-9):5.1f}")

if __name__ == "__main__":
    for p in sys.argv[1:]: report(p)
