"""Synthesise every sound in the game, so nothing needs a licence: python tools/make_sfx.py
Output is committed to assets/sfx. tools/audio_report.py measures the result.

The marbles are meant to sound heavy: contact lasts a few milliseconds, so there is no click; most of the
energy sits between 80 and 900 Hz; and every resonance dies within about a tenth of a second. Crowd layers
are thousands of those same knocks, laid out on a circle so the loops have no seam."""
import wave
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import numpy as np

SR = 44100
OUT = Path(__file__).resolve().parent.parent / "assets" / "sfx"

def secs(d): return np.arange(int(SR * d)) / SR
def freqs(n): return np.fft.rfftfreq(n, 1 / SR)
def shape(x, gain): return np.fft.irfft(np.fft.rfft(x, axis=-1) * gain(freqs(x.shape[-1])), x.shape[-1], axis=-1)   # circular
def low(fc, k=2): return lambda f: 1 / np.sqrt(1 + (f / fc) ** (2 * k))
def band(lo, hi, k=2): return lambda f: low(hi, k)(f) * (np.maximum(f, 1e-3) / lo) ** k / np.sqrt(1 + (f / lo) ** (2 * k))
def db(x): return 10 ** (x / 20)
def conv(x, ir):
    n = x.shape[-1] + ir.shape[-1]
    return np.fft.irfft(np.fft.rfft(x, n) * np.fft.rfft(ir, n), n)
def circ(x, ir):
    n = x.shape[-1]
    return np.fft.irfft(np.fft.rfft(x, n) * np.fft.rfft(ir, n), n)
def fade_out(x, d=.02):
    n = min(int(SR * d), x.shape[-1]); x[..., -n:] *= np.cos(np.linspace(0, np.pi / 2, n)) ** 2; return x

def save(name, x, rms=None, peak=None):
    """Loops are levelled by loudness (rms, dB), one-shots by peak."""
    x = np.atleast_2d(np.asarray(x, float))
    x = x * (db(rms) / np.sqrt((x ** 2).mean()) if rms is not None else peak / np.abs(x).max())
    over = np.abs(x).max()
    if over > .98: x = np.tanh(x / .98 * 1.0) * .98 if over < 1.6 else x / over * .98
    with wave.open(str(OUT / f"{name}.wav"), "wb") as w:
        w.setnchannels(x.shape[0]); w.setsampwidth(2); w.setframerate(SR); w.writeframes((x.T * 32767).astype("<i2").tobytes())

# --- one heavy ball ---------------------------------------------------------------------------------

def strike(rng, modes, contact, thump=(80, .06, .6), grit=(350, 1500, .006, .2), d=.4):
    """modes: (Hz, decay s, level). contact: how long the bodies touch, which rounds the attack and dulls the top."""
    t = secs(d)
    x = sum(a * np.sin(2 * np.pi * f * t + rng.uniform(0, .6)) * np.exp(-t / k) for f, k, a in modes)
    f, k, a = thump
    x += a * np.sin(2 * np.pi * np.cumsum(f * (1 + .35 * np.exp(-t / .018))) / SR) * np.exp(-t / k)
    lo, hi, k, a = grit
    n = shape(rng.normal(size=len(t)), band(lo, hi)); x += a * n / n.std() * np.exp(-t / k)
    n = int(SR * contact); press = np.sin(np.linspace(0, np.pi, n)) ** 2
    return fade_out(conv(x, press / press.sum())[:len(t)])

def knock(rng, f):      # ball on ball
    return strike(rng, [(f, .034, 1), (f * 1.47, .022, .5), (f * 2.13, .012, .26), (f * 2.9, .009, .22)], .0007, (f * .3, .05, .36), (700, 3800, .006, .95))
def thud(rng, f):       # ball on floor or wall
    return strike(rng, [(f, .05, 1), (f * 1.7, .03, .42), (f * 2.6, .016, .24)], .0022, (f * .5, .08, .6), (260, 1900, .011, .6), .5)
def tok(rng, f):        # ball on a peg
    return strike(rng, [(f, .042, 1), (f * 1.9, .016, .32), (f * 2.76, .011, .2)], .0009, (f * .26, .055, .28), (600, 3400, .005, .6))
def token(rng, f):      # heavy coin on a pile: metal, but damped by its neighbours
    return strike(rng, [(f, .03, .8), (f * 1.34, .024, .6), (f * 1.93, .017, .4), (f * 2.61, .01, .22)], .0007, (210, .035, .36), (500, 2800, .008, .2), .3)

# --- thousands of them ------------------------------------------------------------------------------

def drift(rng, n, rate, depth):
    """Slow periodic wandering, in dB, so a layer swells and thins out instead of droning."""
    m = int(max(rate * n / SR, 1)); sp = np.zeros(n // 2 + 1, complex)
    k = np.arange(1, m + 1); sp[k] = np.exp(2j * np.pi * rng.random(m)) / np.sqrt(k)
    x = np.fft.irfft(sp, n); return db(x / x.std() * depth)

def space(rng, d, bright, mix, pre=.0):
    """A stereo room: high frequencies die first, both ears hear different reflections."""
    t = secs(d); out = []
    for ch in range(2):
        ir = sum(shape(rng.normal(size=len(t)), band(a, b)) * np.exp(-t / (d * k)) for a, b, k in ((50, 220, .24), (220, 900, .19), (900, bright, .1)))
        ir *= np.minimum(t / .012, 1); ir = np.roll(ir, int(pre * SR)); ir /= np.sqrt((ir ** 2).sum())
        ir *= mix; ir[0] += 1 - mix; out.append(ir)
    return np.array(out)

def crowd_of(rng, grains, d, rate, spread, swell, width=.9):
    """rate knocks a second on a loop of d seconds. spread: dB between typical and rare loud ones."""
    n = int(SR * d); total = np.zeros((2, n // 2 + 1), complex); mod = drift(rng, n, .9, swell)
    p = mod ** 1.2; p = np.cumsum(p / p.sum())
    for g in grains:
        m = rng.poisson(rate * d / len(grains)); at = np.searchsorted(p, rng.random(m)) % n
        a = db(rng.normal(0, spread, m)); pan = (rng.uniform(-width, width, m) + 1) * np.pi / 4
        for ch, w in enumerate((np.cos(pan), np.sin(pan))):
            tr = np.zeros(n); np.add.at(tr, at, a * w); total[ch] += np.fft.rfft(tr) * np.fft.rfft(g, n)
    return np.fft.irfft(total, n)

def rolling(rng, d, balls, lo, hi, turn, rough):
    """Each ball is a rumble that comes and goes with its own rotation."""
    n = int(SR * d); t = np.arange(n) / SR; out = np.zeros((2, n))
    for _ in range(balls):
        c = np.exp(rng.uniform(np.log(lo), np.log(hi))); x = shape(rng.normal(size=n), band(c * .6, c * 1.5)); x /= x.std()
        spin = np.round(rng.uniform(*turn) * d) / d
        x *= (.55 + .45 * np.sin(2 * np.pi * (spin * t + rng.random()) + .6 * np.sin(2 * np.pi * np.round(spin * d * .3) / d * t))) ** 1.4
        x *= drift(rng, n, .35, 4.5) * (lo / c) ** .55
        pan = (np.clip(rng.uniform(-.8, .8) + .25 * np.sin(2 * np.pi * (rng.integers(1, 4) / d * t + rng.random())), -1, 1) + 1) * np.pi / 4
        out += x * np.array([np.cos(pan), np.sin(pan)])
    grit = np.array([shape(rng.normal(size=n), band(650, 2300, 1)) * drift(rng, n, 1.6, 4.0) for _ in range(2)])   # the surface under them
    return out / out.std() + grit / grit.std() * rough

def pad(rng, d, notes, top):
    """A very quiet chord whose partials breathe independently."""
    n = int(SR * d); t = np.arange(n) / SR; out = np.zeros((2, n))
    for f, a in notes:
        for h in range(1, 6):
            if f * h > top * 2: break
            for ch in range(2):
                fr = np.round((f * h * (1 + rng.normal(0, .0012))) * d) / d
                out[ch] += a / h ** 1.7 * low(top)(f * h) * np.sin(2 * np.pi * (fr * t + rng.random())) * drift(rng, n, .12, 3.2)
    return out / out.std()

def air(rng, d, lo, hi, depth, rate=.15):
    n = int(SR * d); both = drift(rng, n, rate, depth)
    x = np.array([shape(rng.normal(size=n), band(lo, hi, 1)) * drift(rng, n, rate * 1.7, depth * .5) for _ in range(2)]) * both
    x = shape(x, low(900)); return x / x.std()

# --- the show ---------------------------------------------------------------------------------------

def mallet(f, d=1.6, dec=.42):   # felt on wood: warm, no glass
    t = secs(d); a = 1 - np.exp(-t / .004)
    return a * (np.sin(2 * np.pi * f * t) * np.exp(-t / dec) + .22 * np.sin(2 * np.pi * 2 * f * t) * np.exp(-t / dec * 1.8) + .10 * np.sin(2 * np.pi * 3.93 * f * t) * np.exp(-t / .045)
        + .35 * np.sin(2 * np.pi * f / 2 * t) * np.exp(-t / dec * 1.2))
def swell(f, d, up, down, top=900):   # soft brass and strings
    t = secs(d); e = np.minimum(t / up, 1) ** 1.5 * np.exp(-np.maximum(t - up, 0) / down)
    return e * sum(np.sin(2 * np.pi * f * h * (1 + v) * t + h) / h ** 1.25 * low(top)(f * h) for h in range(1, 9) for v in (-.0016, .0011))
def layer(parts, d):
    o = np.zeros(int(SR * d))
    for at, x, g in parts:
        i = int(at * SR); m = min(len(x), len(o) - i); o[i:i + m] += x[:m] * g
    return o
def hall(rng, x, d=1.8, mix=.3, bright=3200):
    ir = space(rng, d, bright, mix); return fade_out(np.array([conv(x, ir[c]) for c in range(2)]), .25)

def one_shots():
    rng = np.random.default_rng(11)
    for i, f in enumerate((395, 440, 486, 540, 602, 668)): save(f"knock{i}", knock(rng, f), peak=.8)
    for i, f in enumerate((150, 172, 196, 224, 258)): save(f"thud{i}", thud(rng, f), peak=.8)
    for i, f in enumerate((430, 492, 560, 640, 720)): save(f"peg{i}", tok(rng, f), peak=.75)
    for i, f in enumerate((910, 1040, 1190, 1330, 1500)): save(f"coin{i}", token(rng, f), peak=.7)
    save("bumper", strike(rng, [(210, .07, .6), (330, .04, .25)], .007, (92, .14, 1.0), (150, 600, .02, .1), .7), peak=.8)
    t = secs(.6); puff = shape(rng.normal(size=len(t)), band(90, 620, 1)); puff /= puff.std()
    save("ko", fade_out(puff * np.minimum(t / .012, 1) * np.exp(-t / .075) * .5 + np.sin(2 * np.pi * np.cumsum(62 + 55 * np.exp(-t / .05)) / SR) * np.minimum(t / .008, 1) * np.exp(-t / .12)), peak=.8)
    t = secs(.16); save("join", fade_out(np.sin(2 * np.pi * np.cumsum(235 + 95 * (1 - np.exp(-t / .03))) / SR) * np.minimum(t / .008, 1) ** 2 * np.exp(-t / .032)), peak=.5)
    t = secs(.07); save("click", fade_out(np.sin(2 * np.pi * 620 * t) * np.minimum(t / .002, 1) * np.exp(-t / .009) + .5 * np.sin(2 * np.pi * 290 * t) * np.exp(-t / .014) * np.minimum(t / .002, 1)), peak=.4)
    save("tick", hall(rng, strike(rng, [(330, .05, 1), (627, .018, .25)], .004, (110, .06, .5), (300, 1100, .006, .1), .5), .7, .12), peak=.55)
    save("tick_last", hall(rng, strike(rng, [(440, .11, 1), (836, .03, .25)], .004, (147, .11, .6), (300, 1300, .006, .1), .7), .9, .16), peak=.62)

def stings():
    rng = np.random.default_rng(12)
    t = secs(2.2); whoosh = shape(rng.normal(size=len(t)), band(120, 900, 1)); whoosh /= whoosh.std()
    boom = np.sin(2 * np.pi * np.cumsum(46 + 40 * np.exp(-t / .07)) / SR) * np.minimum(t / .012, 1) * np.exp(-t / .38)
    chord = sum(swell(f, 2.2, .09, .55, 800) * a for f, a in ((146.8, .5), (220, .4), (293.7, .26)))
    save("go", hall(rng, boom + .35 * chord + .16 * whoosh * np.minimum(t / .16, 1) * np.exp(-np.maximum(t - .16, 0) / .3), 2.0, .28), peak=.8)
    slam = strike(rng, [(118, .12, 1), (176, .09, .7), (291, .05, .35)], .008, (52, .32, 1.3), (120, 700, .05, .3), 1.4)
    after = layer([(at, thud(rng, f), g) for at, f, g in ((.16, 190, .22), (.29, 165, .13), (.40, 210, .07))], 1.4)
    save("gate_shut", hall(rng, slam + after, 2.4, .35, 2200), peak=.8)
    d = 1.3; n = int(SR * d); balls = [knock(rng, f) for f in np.geomspace(300, 640, 12)]; at = rng.beta(2.4, 2.8, 150) * 1.0
    save("shuffle", hall(rng, layer([(a, balls[rng.integers(12)], db(rng.normal(-6, 5))) for a in at], d), 1.0, .22), peak=.55)
    save("finish", hall(rng, layer([(0, mallet(392), 1), (.13, mallet(587.3), .8)], 1.9), 1.8, .28), peak=.55)
    # The winning moment (win_a, win_b) and the countdown roll are played by the band: see make_music.py.
    # Applause: some two hundred people, each clapping at their own pace and giving up in their own time.
    d = 6.5; parts = np.zeros((2, int(SR * d)))
    for _ in range(210):
        c = rng.uniform(650, 1500); t = secs(.05); clap = shape(rng.normal(size=len(t)), band(c * .7, c * 1.5)) * np.minimum(t / .0015, 1) * np.exp(-t / .008); clap /= np.abs(clap).max()
        at = rng.uniform(0, .9); stop = 1.6 + rng.gamma(3.0, .75); gap = rng.uniform(.19, .31); g = db(rng.normal(-6, 4)); pan = (rng.uniform(-1, 1) + 1) * np.pi / 4
        while at < min(stop, d - .1):
            i = int(at * SR); parts[:, i:i + len(clap)] += clap * g * db(rng.normal(0, 1.5)) * np.array([[np.cos(pan)], [np.sin(pan)]]); at += gap * rng.normal(1, .06)
    room = space(rng, 2.0, 2600, .72)
    save("crowd", fade_out(shape(np.array([conv(parts[c], room[c]) for c in range(2)]), low(2300, 1)), 1.2), peak=.6)

def pours(seed, name, make, f, dull, wet_top):
    rng = np.random.default_rng(seed); g = [make(rng, x) for x in np.geomspace(*f, 26)]
    save(f"{name}_near", circ(crowd_of(rng, g, 22, 46, 5.5, 4.0), space(rng, 1.0, wet_top, .25)), rms=-23)
    x = circ(crowd_of(rng, g, 22, 330, 5.0, 3.2), space(rng, 1.8, 2200, .6)); save(f"{name}_mid", shape(x, low(dull)), rms=-23)
def far_pour():
    rng = np.random.default_rng(23); g = [thud(rng, x) for x in np.geomspace(110, 420, 20)]
    save("pour_far", shape(circ(crowd_of(rng, g, 26, 420, 5.0, 3.6, .6), space(rng, 3.2, 1200, .85)), low(420)), rms=-23)
def rolls():
    rng = np.random.default_rng(24)
    save("roll_near", circ(rolling(rng, 22, 16, 90, 560, (1.2, 4.2), .45), space(rng, .8, 2000, .15)), rms=-23)
    save("roll_far", shape(circ(rolling(rng, 26, 22, 62, 250, (.5, 1.8), .1), space(rng, 3.0, 900, .7)), low(340)), rms=-23)
def beds():
    rng = np.random.default_rng(25); d = 34
    save("bed_studio", .8 * air(rng, d, 60, 330, 2.0) + .62 * pad(rng, d, ((55, 1), (82.4, .7), (110, .8), (164.8, .35), (277.2, .16)), 420), rms=-26)
    save("bed_neon", .55 * air(rng, d, 160, 620, 5.0, .32) + .4 * air(rng, d, 70, 200, 2.0) + .8 * pad(rng, d, ((36.7, .3), (73.4, .8), (110, .7), (174.6, .24), (220, .16)), 380), rms=-26)
    save("bed_sunset", .85 * air(rng, d, 110, 520, 4.6, .22) + .3 * air(rng, d, 500, 1500, 6.0, .3) + .5 * pad(rng, d, ((43.7, .8), (87.3, .9), (130.8, .6), (220, .22), (329.6, .1)), 460), rms=-26)

if __name__ == "__main__":
    OUT.mkdir(exist_ok=True)
    jobs = [one_shots, stings, lambda: pours(21, "pour", knock, (290, 640), 2100, 4200), lambda: pours(22, "coins", token, (800, 1500), 2000, 3600), far_pour, rolls, beds]
    with ThreadPoolExecutor() as ex:
        for j in [ex.submit(j) for j in jobs]: j.result()
    print(len(list(OUT.glob("*.wav"))), "sounds")
