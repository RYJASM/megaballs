"""The music, written out part by part. Original pieces, one function each.

Stems: `base` is the bed that always plays, `mid` brings in the drive, `top` the tune and the big sounds. The game
raises them with the action, so each stem has to hold up on the ones below it."""
from band import Chord, Track, midi, prog

def rng(*sections):
    """rng((0, 8), (16, 24)) -> bars 0-7 and 16-23."""
    return [b for a, z in sections for b in range(a, z)]

def form(order, **parts):
    """Join progressions into one: form('AABA', A=..., B=...)."""
    out, at = [], 0.0
    for k in order:
        p = parts[k]
        out += [(at + s, ln, c) for s, ln, c in p]
        at += p[-1][0] + p[-1][1]
    return out

def tune(ch, order, bars=8, only=None, vel=0.7, up=0, **parts):
    """Lay melodies over a form; sections without one stay empty."""
    for i, k in enumerate(order):
        if k in parts and (only is None or i in only):
            ch.line(i * bars, parts[k], vel, up)
    return ch

LOWCUT = ("hp", 180)
AIR = ("high", 6000, -4.0)
MUTE = [("peak", 700, 2.0, 0.8), ("peak", 2900, -6.0, 0.8), ("high", 3600, -9.0), ("high", 6500, -6.0)]     # a harmon mute buzzes; keep the breath, lose the wasp
BODY = ("low", 160, 3.0)

def kick(t, stem, bars, pattern, inst="kick", lu=-13.5, vel=0.8, duck=True, div=4, **kw):
    kw.setdefault("rev", 0.03)
    c = t.ch(stem, inst, lu=lu, eq=[("peak", 60, 3.0, 1.0), ("peak", 350, -4.0, 1.0), ("high", 5000, -4)], width=0.3, loose=0.5, **kw).steps(bars, pattern, vel=vel, div=div)
    if duck:
        t.kicks += [n[0] for n in c.notes]
    return c

def snare(t, stem, bars, pattern, inst="snare", lu=-13.0, vel=0.72, **kw):
    kw.setdefault("rev", 0.16)
    return t.ch(stem, inst, lu=lu, eq=[("hp", 110), ("high", 6500, -4.0)], width=0.6, loose=0.8, **kw).steps(bars, pattern, vel=vel)

def hats(t, stem, bars, pattern, inst="hat", lu=-23.0, vel=0.5, pan=0.22, **kw):
    kw.setdefault("rev", 0.05)
    return t.ch(stem, inst, lu=lu, pan=pan, eq=[("hp", 400), ("high", 7500, -5.0)], width=0.7, **kw).steps(bars, pattern, vel=vel)

def shaker(t, stem, bars, lu=-25.0, pan=-0.3, vel=0.6):
    """Down-up shaker in eighths."""
    c = t.ch(stem, "shaker_a", lu=lu, pan=pan, rev=0.08, eq=[("hp", 700), ("high", 7000, -4.0)])
    for b in bars:
        for i in range(8):
            c.hit(b * 4 + i / 2, "shaker_a" if i % 2 == 0 else "shaker_b", 0.4, vel * (1.0 if i % 4 == 2 else 0.75))
    return c

def crash(t, stem, bars, inst="crash", lu=-19.0, vel=0.6, pan=0.35):
    c = t.ch(stem, inst, lu=lu, pan=pan, rev=0.25, eq=[("hp", 250), ("high", 6000, -5.0)])
    for b in bars:
        c.hit(b * 4, inst, 4, vel)
    return c

def fills(t, stem, bars, low="tom_low", high="tom_high", lu=-15.0):
    """A short tom fill at the end of each of these bars."""
    c = t.ch(stem, high, lu=lu, rev=0.18, eq=[("high", 5000, -4)])
    for k, b in enumerate(bars):
        s = [(2.5, high, .55), (2.75, high, .65), (3.0, low, .7), (3.5, low, .8)] if k % 2 == 0 else [(3.0, high, .6), (3.25, high, .7), (3.5, low, .75), (3.75, low, .85)]
        for at, w, v in s:
            c.hit(b * 4 + at, w, .5, v)
    return c

# --- menu --------------------------------------------------------------------------------------------------

def menu_front_row():
    """Late-evening lounge: electric piano, double bass, brushes, vibraphone."""
    t = Track("menu_front_row", "Front Row", 84, 32, ("base",), swing=0.55, space=1.7, dark=0.6)
    A = prog("Fmaj9 | Em7 A7b9 | Dm9 | Cm9 F13 | Bbmaj9 | Am7 D7b9 | Gm9 | C13sus")
    Bp = prog("Bbmaj9 | C13 | Am9 | Dm9 | Gm9 | C13sus | Fmaj9 | Gm9 C7b9")
    P = form("AABA", A=A, B=Bp)
    t.ch("base", "rhodes", lu=-9.5, rev=0.16, echo=0.05, eq=[("hp", 120), ("peak", 320, -2, 0.8)], chorus=(1.2, 0.7)).chords(P, "x-----x-..x-----", 4, 53, 72, 0.5, strum=0.02)
    t.ch("base", "upright", lu=-10.0, rev=0.05, eq=[("peak", 90, 2, 1.0), ("peak", 700, 2, 1.0)], width=0.4).bass(P, "R-----5-8-----a-", 28, 0.7)
    t.ch("base", "brush", lu=-17.0, rev=0.14, eq=[("hp", 150), AIR]).steps(range(32), "....x.......x..o", vel=0.7)
    t.ch("base", "brush_stir", lu=-26.0, rev=0.1, eq=[("hp", 300), AIR]).steps(range(32), "x.......x.......", vel=0.6)
    kick(t, "base", range(32), "x.....x...x.....", lu=-17, vel=0.45, duck=False)
    hats(t, "base", range(32), "x.x.x.x.x.x.x.x.", "brush_hat", lu=-28.5, vel=0.5)
    a = "r/1 c5/1 a4/.5 c5/1.5 | b4/1.5 d5/.5 c#5/1 bb4/1 | a4/3 r/1 | g4/1 bb4/.5 d5/1.5 c5/1 | d5/1.5 c5/.5 a4/2 | g4/1 c5/1 eb5/1 c5/1 | bb4/1.5 a4/.5 d4/2 | r/1 g4/1 a4/1 bb4/1"
    b = "f5/1.5 d5/.5 c5/1 a4/1 | bb4/1.5 a4/.5 g4/2 | e5/1.5 c5/.5 b4/1 g4/1 | a4/3 r/1 | d5/1.5 bb4/.5 a4/1 f4/1 | g4/1 bb4/1 d5/1 c5/1 | a4/4 | r/1 bb4/1 db5/1 bb4/1"
    tune(t.ch("base", "vibes", lu=-9.0, pan=0.12, rev=0.24, echo=0.12), "AABA", only=[0, 2], A=a, B=b, vel=0.6)
    tune(t.ch("base", "clarinet", lu=-10.0, pan=-0.12, rev=0.24, echo=0.08, eq=[AIR]), "AABA", only=[1, 3], A=a, vel=0.5, up=-12)
    s = t.ch("base", "violas", lu=-17.0, rev=0.35, eq=[("hp", 200), AIR])
    s.chords(P, "x---------------", 3, 55, 74, 0.4, bars=rng((8, 24)))
    return t

def menu_house_lights():
    """Quiet piano and strings, a stage before the doors open."""
    t = Track("menu_house_lights", "House Lights", 74, 24, ("base",), space=2.6, dark=0.55, level=-19)
    A = prog("Am9 | Fmaj9 | Cadd9/E | G6 | Am9 | Fmaj9 | Dm9 | G9sus")
    Bp = prog("Fmaj9 | G6 | Em7 | Am9 | Dm9 | Em7 | Fmaj9 | G9sus")
    P = form("ABA", A=A, B=Bp)
    t.ch("base", "piano", lu=-9.0, rev=0.26, eq=[("hp", 90), ("high", 4500, -4)]).arp(P, "02132132", 4, 53, 76, 0.42, div=2, length=1.6, accent=4)
    t.ch("base", "piano", lu=-14.0, rev=0.2, eq=[("high", 3000, -5)]).bass(P, "R-------5-------", 33, 0.45)
    t.ch("base", "basses", lu=-15.0, rev=0.2, eq=[("high", 2500, -6)]).bass(P, "R---------------", 28, 0.45, bars=rng((4, 24)))
    a = "e4/2 d4/1 c4/1 | c4/3 a3/1 | g3/2 c4/2 | b3/3 r/1 | e4/2 g4/1 e4/1 | c4/3 d4/1 | f4/2 e4/1 d4/1 | c4/2 d4/2"
    b = "a4/2 c5/1 e5/1 | d5/3 b4/1 | g4/2 b4/1 d5/1 | c5/3 r/1 | f5/2 e5/1 d5/1 | b4/2 d5/1 g5/1 | e5/3 c5/1 | d5/4"
    tune(t.ch("base", "celli", lu=-9.5, pan=0.15, rev=0.32, eq=[AIR]), "ABA", A=a, vel=0.5)
    tune(t.ch("base", "violins", lu=-10.5, pan=-0.15, rev=0.38, eq=[AIR]), "ABA", B=b, vel=0.45)
    t.ch("base", "violas", lu=-17.0, rev=0.4, eq=[AIR]).chords(P, "x---------------", 3, 53, 72, 0.35, bars=rng((8, 24)))
    h = t.ch("base", "harp", lu=-16.0, pan=-0.3, rev=0.35, eq=[AIR])
    h.arp(P, "0123.3......", 4, 60, 84, 0.4, div=4, bars=rng((3, 4), (7, 8), (11, 12), (15, 16), (19, 20), (23, 24)))
    return t

# --- lobby -------------------------------------------------------------------------------------------------

def lobby_come_on_in():
    """Easy soul groove while chat files in."""
    t = Track("lobby_come_on_in", "Come On In", 94, 32, ("base", "top"), space=1.2)
    A = prog("Em9 | A13 | Em9 | A13 | Cmaj9 | B7#9 | Em9 | D13")
    Bp = prog("Am9 | D13 | Gmaj9 | Cmaj9 | Am9 | B7#9 | Em9 | %")
    P = form("AABA", A=A, B=Bp)
    b = t.ch("base", "ebass", lu=-9.5, rev=0.03, width=0.2, eq=[("peak", 80, 2, 1.0), ("peak", 250, -2, 1.0), ("high", 1900, -7)], comp=(-20, 3))
    b.bass(P, "R..r..8.R-5.7.a.R--.r.8...7-5.a.", 28, 0.72, bars=rng((0, 16), (24, 32)))
    b.bass(P, "R-----8-..R-5.a.", 28, 0.7, bars=rng((16, 24)))
    t.ch("base", "rhodes", lu=-10.5, rev=0.12, echo=0.04, eq=[("hp", 140), ("peak", 300, -2, 0.8)], chorus=(1.0, 0.8)).chords(P, "x-----..x--.....x---..x-....x-..", 4, 55, 74, 0.5)
    t.ch("base", "guitar", lu=-16.0, pan=0.42, rev=0.1, eq=[("hp", 280), ("high", 4500, -4)]).chords(P, "....x..x....x...", 3, 60, 76, 0.5, strum=0.008)
    kick(t, "base", range(32), "x.....x...x.....x..x..x...x.....", lu=-14.5, vel=0.7)
    snare(t, "base", range(32), "....x..o.o..x...", lu=-14.5, vel=0.62)
    hats(t, "base", range(32), "x.x.x.x.x.x.x.xo", lu=-25.5, vel=0.45)
    t.ch("base", "conga", lu=-20.0, pan=-0.35, rev=0.12, eq=[AIR]).steps(range(32), "..x.x..x..x...xx", "conga", 0.5).steps(range(32), "x.....x.........", "tumba", 0.5)
    a = ("r/.5 b4/.5 d5/.5 e5/1 d5/.5 b4/1 | a4/.5 b4/.5 g4/.5 f#4/1.5 r/1 | r/.5 b4/.5 d5/.5 e5/1 g5/.5 e5/1 | f#5/1.5 e5/.5 c#5/1 r/1 | "
         "e5/1 d5/.5 b4/1.5 g4/1 | b4/.5 d5/.5 a4/1 f#4/1 r/1 | g4/1 a4/.5 b4/2.5 | r/4")
    bb = "c5/1 e5/.5 g5/1.5 e5/1 | f#5/1.5 e5/.5 b4/2 | d5/1 b4/.5 a4/1.5 f#4/1 | g4/3 r/1 | c5/.5 b4/.5 c5/.5 e5/1.5 g5/1 | f#5/1 d#5/1 a4/1 b4/1 | e5/3 r/1 | r/4"
    tune(t.ch("top", "flute", lu=-10.5, pan=-0.1, rev=0.22, echo=0.14, eq=[AIR]), "AABA", only=[0, 2, 3], A=a, B=bb, vel=0.55)
    tune(t.ch("top", "vibes", lu=-11.0, pan=0.18, rev=0.2, echo=0.1), "AABA", only=[1], A=a, vel=0.6)
    t.ch("top", "violas", lu=-17.0, rev=0.3, eq=[("hp", 220), AIR]).chords(P, "x---------------", 3, 57, 76, 0.4, bars=rng((8, 24)))
    t.ch("top", "trombone", lu=-16.5, pan=0.2, rev=0.2, eq=[("high", 3500, -5)]).chords(P, "x-----------....", 2, 50, 64, 0.35, bars=rng((16, 24)))
    t.ch("top", "tamb", lu=-25.0, pan=0.4, rev=0.1, eq=[("hp", 900), AIR]).steps(range(32), "....x.......x...", vel=0.5)
    return t

def lobby_harbour_lights():
    """Bossa on acoustic guitar and flute."""
    t = Track("lobby_harbour_lights", "Harbour Lights", 132, 48, ("base", "top"), space=1.4)
    A = prog("Dmaj9 | B7b9 | Em9 | A13 | F#m7 | B7b9 | Em9 | A7b9 | Am9 | D13 | Gmaj9 | Gm6 | F#m7 B7b9 | Em9 A13 | D69 | A13sus")
    Bp = prog("Gmaj9 | C13 | F#m7 | B7b9 | Em9 | A13 | Dmaj9 | D13 | Gmaj9 | C13 | F#m7 | B7b9 | E9 | % | Em9 | A13sus")
    P = form("ABA", A=A, B=Bp)
    t.ch("base", "acoustic", lu=-9.0, pan=-0.18, rev=0.14, eq=[("hp", 110), ("peak", 220, -2, 1.0), ("high", 5000, -2)]).chords(P, "x--x--x-..x-x---", 4, 52, 72, 0.5, div=2, strum=0.012)
    t.ch("base", "upright", lu=-9.0, rev=0.05, width=0.3, eq=[("peak", 90, 2, 1.0)]).bass(P, "R--R5--5", 28, 0.62, div=2)
    shaker(t, "base", range(48), lu=-26)
    t.ch("base", "stick", lu=-19.0, pan=0.2, rev=0.14, eq=[("hp", 250), AIR]).steps(range(48), "x..x..x...x..x..", vel=0.5, div=2)
    kick(t, "base", range(48), "x..ox..o", lu=-19, vel=0.5, duck=False, div=2)
    a = ("r/1 f#5/1.5 e5/.5 c#5/1 | c5/2 a4/1.5 b4/.5 | g4/1 b4/1 d5/1.5 f#5/.5 | e5/3 r/1 | r/1 c#5/1.5 a4/.5 e5/1 | d#5/1.5 c5/.5 a4/2 | g4/1.5 f#4/.5 g4/1 b4/1 | bb4/1.5 g4/.5 c#5/2 | "
         "b4/1 c5/1 e5/1.5 g5/.5 | f#5/2 b4/2 | a4/1 b4/1 d5/1 f#5/1 | e5/1.5 d5/.5 bb4/2 | a4/1 c#5/1 c5/1 a4/1 | b4/1 g4/1 f#4/1 g4/1 | a4/3.5 r/.5 | r/4")
    b = ("d5/1.5 b4/.5 f#4/2 | e5/1.5 d5/.5 bb4/2 | c#5/1.5 a4/.5 e4/2 | d#5/1 c5/1 a4/1 f#4/1 | g4/1.5 b4/.5 d5/2 | c#5/1 b4/1 g4/1 f#4/1 | e4/1 f#4/1 a4/1 c#5/1 | c5/3 r/1 | "
         "b4/1 d5/1 f#5/1 a5/1 | g5/1.5 e5/.5 d5/2 | c#5/1 e5/1 a5/1 e5/1 | d#5/1.5 c5/.5 a4/2 | g#4/1 b4/1 d5/1 f#5/1 | e5/3 d5/1 | g4/1 b4/1 d5/1 f#5/1 | e5/2 d5/2")
    tune(t.ch("top", "flute", lu=-8.5, pan=0.1, rev=0.24, echo=0.08, eq=[AIR]), "ABA", 16, only=[0, 2], A=a, vel=0.55)
    tune(t.ch("top", "vibes", lu=-9.0, pan=0.1, rev=0.22), "ABA", 16, B=b, vel=0.55)
    t.ch("top", "violins", lu=-17.0, pan=-0.1, rev=0.35, eq=[("hp", 220), AIR]).chords(P, "x---------------", 3, 60, 79, 0.35, bars=rng((16, 48)))
    t.ch("top", "conga", lu=-21.0, pan=-0.4, rev=0.12, eq=[AIR]).steps(range(48), "..x...xx", "conga", 0.5, div=2).steps(range(48), "...x....", "tumba", 0.4, div=2)
    t.ch("top", "triangle", lu=-29.0, pan=0.45, rev=0.2, eq=[("high", 6000, -6)]).steps(range(48), "x.......", vel=0.4, div=2)
    return t

def lobby_after_dark():
    """Slow synthesizers for the neon stage."""
    t = Track("lobby_after_dark", "After Dark", 96, 32, ("base", "top"), space=2.2, dark=0.5)
    A = prog("Cm9 | Abmaj9 | Ebmaj9 | Bb6 | Cm9 | Abmaj9 | Ebmaj9 | Bb6")
    Bp = prog("Fm9 | Gm7 | Abmaj9 | Bb9sus | Fm9 | Gm7 | Abmaj9 | G7#5")
    P = form("AABA", A=A, B=Bp)
    t.ch("base", "pad", lu=-11.5, rev=0.25, eq=[("hp", 170)], duck=0.35).chords(P, "x---------------", 4, 53, 74, 0.5)
    t.ch("base", "synbass", lu=-10.0, rev=0.02, duck=0.45, eq=[("high", 2500, -4)]).bass(P, "R-----r...R-5-8-", 28, 0.6)
    kick(t, "base", range(32), "x.....x...x.....", "ekick", lu=-13.5, vel=0.8)
    snare(t, "base", range(32), "....x.......x...", "eclap", lu=-17, vel=0.7, rev=0.25)
    hats(t, "base", range(32), "x.xxx.x.x.xxx.xo", "ehat", lu=-29, vel=0.6)
    t.ch("base", "pluck", lu=-13.5, pan=0.2, rev=0.16, echo=0.3, eq=[("hp", 250), AIR], bright=1700.0).arp(P, "0.2.1.3.2.0+.3.1.", 4, 60, 79, 0.5)
    a = "g4/1.5 bb4/.5 c5/2 | eb5/1.5 d5/.5 c5/1 g4/1 | bb4/3 g4/1 | f4/2 r/2 | g4/1.5 bb4/.5 c5/2 | eb5/1 f5/1 g5/1.5 eb5/.5 | d5/3 bb4/1 | d5/2 r/2"
    b = "c5/1.5 ab4/.5 g4/2 | bb4/1.5 g4/.5 f4/2 | eb5/1.5 c5/.5 bb4/2 | c5/1 d5/1 f5/2 | eb5/1.5 c5/.5 g4/2 | d5/1.5 bb4/.5 g4/2 | c5/1 eb5/1 g5/1 eb5/1 | d#5/2 b4/2"
    tune(t.ch("top", "lead", lu=-10.0, rev=0.22, echo=0.22), "AABA", only=[1, 2, 3], A=a, B=b, vel=0.55)
    t.ch("top", "rhodes", lu=-13.0, pan=-0.2, rev=0.2, echo=0.1, eq=[("hp", 200)], chorus=(1.5, 0.6)).chords(P, "..x-----..x-....", 3, 60, 77, 0.45)
    t.ch("top", "celli", lu=-15.5, rev=0.35, eq=[AIR]).bass(P, "R-------5-------", 48, 0.4, bars=rng((8, 32)))
    shaker(t, "top", range(32), lu=-27)
    return t

def lobby_side_room():
    """Small jazz group playing a blues in F."""
    t = Track("lobby_side_room", "Side Room", 126, 48, ("base", "top"), swing=0.95, space=1.0, dark=0.6)
    C = prog("F13 | Bb13 | F13 | Cm9 F7#5 | Bb13 | Bdim7 | F13 | Am7 D7b9 | Gm9 | C13 | F13 D7#9 | Gm9 C13")
    P = form("CCCC", C=C)
    t.ch("base", "upright", lu=-8.0, rev=0.05, width=0.3, eq=[("peak", 95, 2, 1.0), ("peak", 800, 2, 1.0)]).walk(P, 29, 0.68)
    t.ch("base", "piano", lu=-11.0, pan=-0.2, rev=0.12, eq=[("hp", 130), ("high", 4500, -3)]).chords(P, "x-.x-......x-...", 4, 53, 72, 0.45, div=2, bars=rng((0, 24), (36, 48)))
    t.ch("base", "piano", lu=-15.0, pan=-0.2, rev=0.12, eq=[("hp", 130)]).chords(P, "x-----......x-..", 3, 50, 62, 0.35, div=2, bars=rng((24, 36)))
    t.ch("base", "brush_ride", lu=-25.5, pan=0.3, rev=0.08, eq=[("hp", 300), AIR]).steps(range(48), "X.xoX.xo", vel=0.55, div=2)
    t.ch("base", "hat_foot", lu=-28.0, pan=0.25, rev=0.06, eq=[("hp", 400), AIR]).steps(range(48), "..x...x.", vel=0.5, div=2)
    t.ch("base", "brush", lu=-24.0, rev=0.1, eq=[("hp", 180), AIR]).steps(range(48), "..x...x....x..xo", vel=0.55, div=2)
    head = ("c5/.5 d5/.5 f5/1 r/.5 d5/.5 c5/1 | ab4/.5 bb4/.5 d5/1 r/2 | c5/.5 d5/.5 f5/1 r/.5 g5/.5 f5/1 | eb5/1.5 c5/.5 r/2 | d5/.5 f5/.5 ab5/1 r/.5 f5/.5 d5/1 | d5/1 b4/1 ab4/1 f4/1 | "
            "a4/.5 c5/.5 d5/1 c5/2 | r/.5 c5/.5 e5/1 eb5/1 c5/1 | bb4/.5 d5/.5 f5/1 a5/1 f5/1 | e5/1 d5/.5 bb4/.5 a4/1 g4/1 | f4/.5 a4/.5 c5/1 r/.5 a4/.5 f#4/1 | g4/.5 bb4/.5 d5/.5 e5/1.5 r/1")
    solo = ("r/.5 a4/.5 c5/.5 d5/.5 f5/.5 d5/.5 c5/.5 a4/.5 | ab4/1 bb4/.5 d5/.5 g5/1 f5/1 | r/1 c5/.5 eb5/.5 e5/.5 g5/.5 a5/1 | g5/.5 eb5/.5 d5/.5 c5/.5 a4/1 r/1 | ab4/.5 bb4/.5 d5/.5 f5/.5 g5/1 f5/1 | "
            "b4/.5 d5/.5 f5/.5 ab5/.5 g#5/.5 f5/.5 d5/.5 b4/.5 | c5/1 a4/.5 c5/.5 f5/1 r/1 | e5/.5 c5/.5 a4/.5 g4/.5 f#4/.5 a4/.5 c5/.5 eb5/.5 | d5/1 bb4/.5 a4/.5 g4/1 r/1 | "
            "e4/.5 g4/.5 bb4/.5 d5/.5 c5/.5 a4/.5 g4/.5 e4/.5 | f4/1.5 a4/.5 c5/1 c5/1 | bb4/.5 a4/.5 g4/.5 e4/.5 f4/1 r/1")
    tune(t.ch("top", "trumpet_mute", lu=-9.5, pan=0.1, rev=0.2, eq=MUTE), "HHSH", 12, only=[0, 1, 3], H=head, vel=0.55)
    tune(t.ch("top", "piano", lu=-8.5, pan=-0.15, rev=0.14, eq=[("high", 4500, -3)]), "HHSH", 12, S=solo, vel=0.6)
    tune(t.ch("top", "clarinet", lu=-14.0, pan=-0.3, rev=0.18, eq=[AIR]), "HHSH", 12, only=[1, 3], H=head, vel=0.4, up=-12)
    kick(t, "top", range(48), "x...x...x...x...", lu=-22, vel=0.25, duck=False)
    return t

# --- race --------------------------------------------------------------------------------------------------

def race_downhill():
    """Strings and horns over a dance pulse."""
    t = Track("race_downhill", "Downhill", 124, 48, space=1.8)
    A = prog("Dm9 | % | Bbmaj7 | C6 | Dm9 | F/A | Gm7 | A7sus")
    Bp = prog("Bbmaj7 | C6 | Am7 | Dm7 | Gm9 | Am7 | Bbmaj7 | C7sus")
    P = form("AABAAB", A=A, B=Bp)
    al, bs = range(48), rng((16, 24), (40, 48))
    t.ch("base", "violas_short", lu=-11.5, pan=-0.2, rev=0.16, eq=[("hp", 150), AIR]).arp(P, "00201020", 4, 50, 69, 0.55, div=2, accent=4)
    t.ch("base", "celli_short", lu=-12.5, pan=0.2, rev=0.14).bass(P, "R...R...R.R...R.", 38, 0.55)
    t.ch("base", "pad", lu=-15.0, rev=0.25, eq=[("hp", 200)], duck=0.4, bright=900.0).chords(P, "x---------------", 4, 55, 74, 0.45)
    t.ch("base", "synbass", lu=-12.0, rev=0.02, duck=0.6, eq=[("high", 2500, -4)]).bass(P, "R-------R-------", 26, 0.5)
    shaker(t, "base", al, lu=-24)
    kick(t, "mid", al, "x...x...x...x...", "ekick", lu=-11.5, vel=0.85)
    snare(t, "mid", al, "....x.......x...", "eclap", lu=-15.5, vel=0.7)
    hats(t, "mid", al, "..x...x...x...x.", "hat_half", lu=-24.5, vel=0.45)
    hats(t, "mid", al, "x.xxx.xxx.xxx.xx", "hat", lu=-28.5, vel=0.35, pan=-0.2)
    t.ch("mid", "synbass", lu=-10.5, rev=0.02, duck=0.7, eq=[("hp", 60), ("high", 3000, -4)], bright=1100.0, grit=1.8).bass(P, "..R.R.R...R.R.8.", 38, 0.65)
    t.ch("mid", "log_low", lu=-19.0, pan=0.35, rev=0.16, eq=[AIR]).steps(al, "...x..x....x..x.", "log_low", 0.5).steps(al, "x....x....x.....", "log_high", 0.5)
    crash(t, "mid", (0, 16, 24, 40), "cymbal", lu=-20)
    a = "d4/3 f4/1 | e4/2 c4/2 | f4/3 d4/1 | e4/2 g4/2 | a4/3 g4/1 | f4/2 c4/2 | d4/2 bb3/1 d4/1 | e4/4"
    b = "d4/1.5 f4/.5 a4/2 | g4/1.5 e4/.5 c4/2 | e4/1.5 g4/.5 a4/1 c5/1 | a4/3 f4/1 | bb4/2 a4/1 g4/1 | e4/2 g4/2 | f4/1.5 d4/.5 bb3/1 f4/1 | g4/3 r/1"
    tune(t.ch("top", "horn", lu=-8.5, pan=-0.12, rev=0.28, eq=[("high", 4000, -3)]), "AABAAB", A=a, B=b, vel=0.7)
    tune(t.ch("top", "trombone", lu=-13.0, pan=0.2, rev=0.24, eq=[("high", 3500, -4)]), "AABAAB", only=[2, 4, 5], A=a, B=b, vel=0.6, up=-12)
    t.ch("top", "violins_short", lu=-13.0, pan=0.25, rev=0.18, eq=[("hp", 250), AIR]).arp(P, "0123210+", 4, 62, 81, 0.5, div=4, accent=4)
    t.ch("top", "violins", lu=-14.0, rev=0.3, eq=[AIR]).chords(P, "x---------------", 2, 69, 84, 0.5, bars=bs)
    t.ch("top", "bass_drum", lu=-16.0, rev=0.2, width=0.5).steps(bs, "x.........x.....", vel=0.6)
    fills(t, "top", (7, 15, 23, 31, 39, 47), lu=-16)
    return t

def race_hairpin():
    """Funk with a horn section."""
    t = Track("race_hairpin", "Hairpin", 110, 40, space=1.0, dark=0.6)
    A = prog("Gm7 | % | C9 | % | Gm7 | % | Eb9 | D7#9")
    Bp = prog("Cm9 | F13 | Bbmaj9 | Ebmaj9 | Am7b5 | D7#9 | Gm7 | %")
    P = form("AABAB", A=A, B=Bp)
    al, av, bv = range(40), rng((0, 16), (24, 32)), rng((16, 24), (32, 40))
    b = t.ch("base", "ebass", lu=-9.0, rev=0.02, width=0.2, eq=[("peak", 85, 2, 1.0), ("peak", 260, -2, 1.0), ("high", 1900, -8)], comp=(-20, 3.5))
    b.bass(P, "R..R..8.7.5.R.a.R..r..R.8.7.5.7.", 28, 0.78, bars=av)
    b.bass(P, "R--.R.5.8-7.5.a.", 28, 0.76, bars=bv)
    t.ch("base", "organ", lu=-14.5, pan=-0.22, rev=0.12, eq=[("hp", 180), ("high", 3500, -4)]).chords(P, "x-----....x-x-..", 4, 55, 74, 0.5)
    t.ch("base", "guitar", lu=-14.5, pan=0.4, rev=0.07, eq=[("hp", 300), ("high", 5000, -4)]).chords(P, "..x..x.x..x..x.x", 3, 62, 77, 0.5, strum=0.006)
    t.ch("base", "conga", lu=-20.0, pan=-0.38, rev=0.1, eq=[AIR]).steps(al, "x.x..x.xx.x..xx.", "conga_mute", 0.45).steps(al, "...x......x.....", "conga", 0.55).steps(al, "......x.......x.", "tumba", 0.55)
    hats(t, "base", al, "x.x.x.x.x.x.x.x.", lu=-26, vel=0.42)
    kick(t, "mid", al, "x.x.......x..x..x.x....x..x.....", lu=-12.0, vel=0.82)
    snare(t, "mid", al, "....X..o.o..X..o", lu=-12.0, vel=0.72)
    hats(t, "mid", al, "..............x.", "hat_half", lu=-25, vel=0.5)
    hats(t, "mid", al, "xoxoxoxoxoxoxoxo", lu=-27, vel=0.5, pan=0.25)
    t.ch("mid", "cowbell", lu=-26.0, pan=0.3, rev=0.08, eq=[("high", 4000, -6)]).steps(bv, "x...x...x...x...", vel=0.4)
    crash(t, "mid", (0, 16, 24, 32), lu=-20)
    r1 = "g4/.5 bb4/.5 c5/.5 r/.5 d5/.5 c5/.5 bb4/.5 g4/.5 | r/4 | c5/.5 r/.5 e5/.5 r/.5 bb4/.5 c5/.5 r/1 | r/2.5 g4/.5 bb4/.5 c5/.5 | d5/.5 r/.5 bb4/.5 g4/.5 f4/.5 g4/1 r/.5 | r/4 | g5/.5 r/.5 eb5/.5 r/.5 db5/.5 bb4/.5 g4/1 | a4/.5 c5/.5 d5/.5 f5/1 r/1.5"
    r2 = "eb5/1.5 d5/.5 c5/1 g4/1 | a4/1.5 c5/.5 d5/2 | d5/1.5 c5/.5 bb4/1 f4/1 | g4/3 r/1 | c5/1.5 bb4/.5 a4/1 eb5/1 | d5/1.5 c5/.5 a4/1 f#4/1 | g4/.5 bb4/.5 r/.5 d5/1.5 r/1 | g5/.5 r/.5 f5/.5 d5/.5 r/2"
    for inst, lu, pan, up in (("trumpet_short", -11.0, 0.18, 0), ("trombone_short", -12.0, -0.18, -12)):
        tune(t.ch("top", inst, lu=lu, pan=pan, rev=0.16, eq=[("high", 5000, -4)]), "AABAB", A=r1, vel=0.75, up=up)
    tune(t.ch("top", "trumpet", lu=-10.5, pan=0.15, rev=0.18, eq=[("high", 5000, -4)]), "AABAB", B=r2, vel=0.62)
    tune(t.ch("top", "trombone", lu=-12.0, pan=-0.18, rev=0.18, eq=[("high", 4000, -4)]), "AABAB", B=r2, vel=0.6, up=-12)
    t.ch("top", "horn_short", lu=-16.0, rev=0.16, eq=[("high", 4500, -4)]).chords(P, "..........x.....", 3, 53, 69, 0.6, bars=rng((1, 2), (5, 6), (9, 10), (13, 14), (25, 26), (29, 30)))
    fills(t, "top", (7, 15, 23, 31, 39), lu=-15)
    return t

def race_open_road():
    """Bright guitars, big sky."""
    t = Track("race_open_road", "Open Road", 118, 48, space=1.9)
    A = prog("E | B/D# | C#m7 | Aadd9 | E | B/D# | C#m7 | Aadd9")
    Bp = prog("F#m7 | Aadd9 | E/G# | Bsus | F#m7 | C#m7 | Aadd9 | B")
    P = form("AABAAB", A=A, B=Bp)
    al, bs = range(48), rng((16, 24), (40, 48))
    t.ch("base", "guitar", lu=-10.0, pan=-0.28, rev=0.14, echo=0.22, eq=[("hp", 130), ("high", 5000, -3)]).arp(P, "02132313", 4, 56, 76, 0.55, div=2, length=1.0)
    t.ch("base", "acoustic", lu=-13.5, pan=0.32, rev=0.1, eq=[("hp", 180), ("high", 5500, -3)]).chords(P, "x-.xx-xx", 4, 52, 71, 0.45, div=2, strum=0.014)
    t.ch("base", "pad", lu=-15.5, rev=0.25, eq=[("hp", 200)], duck=0.25).chords(P, "x---------------", 3, 56, 73, 0.4)
    t.ch("base", "ebass", lu=-11.0, rev=0.02, width=0.2, eq=[("peak", 80, 2, 1.0), ("high", 2500, -5)], comp=(-20, 3)).bass(P, "R-------R---5---", 28, 0.6)
    shaker(t, "base", al, lu=-24)
    kick(t, "mid", al, "x.......x.x.....x.....x.x.......", lu=-11.5, vel=0.85)
    snare(t, "mid", al, "....X.......X...", lu=-11.5, vel=0.74, rev=0.22)
    hats(t, "mid", al, "x.x.x.x.x.x.x.x.", lu=-24.5, vel=0.5)
    t.ch("mid", "ebass", lu=-11.5, rev=0.02, width=0.2, eq=[("hp", 50), ("high", 3500, -3)], comp=(-20, 3), grit=1.6).bass(P, "r.r.r.r.r.r.r.r.", 28, 0.72)
    t.ch("mid", "tamb", lu=-27.5, pan=0.4, rev=0.1, eq=[("hp", 900), AIR]).steps(al, "x.xox.xox.xox.xo", vel=0.5)
    crash(t, "mid", (0, 8, 16, 24, 32, 40), lu=-20)
    a = "g#4/1.5 b4/.5 e5/2 | d#5/1.5 b4/.5 f#4/2 | e5/1.5 d#5/.5 c#5/1 b4/1 | c#5/3 r/1 | g#4/1.5 b4/.5 e5/2 | f#5/1.5 d#5/.5 b4/2 | g#5/1.5 f#5/.5 e5/1 c#5/1 | b4/3 r/1"
    b = "a4/1.5 c#5/.5 f#5/2 | e5/1.5 c#5/.5 a4/2 | b4/1.5 e5/.5 g#5/2 | f#5/3 e5/1 | a5/1.5 g#5/.5 f#5/1 e5/1 | g#5/1.5 e5/.5 c#5/2 | c#5/1 e5/1 a5/1 g#5/1 | f#5/4"
    tune(t.ch("top", "lead", lu=-10.0, rev=0.2, echo=0.16, bright=1600.0), "AABAAB", A=a, B=b, vel=0.6)
    tune(t.ch("top", "violins", lu=-10.5, pan=-0.12, rev=0.28, eq=[AIR]), "AABAAB", A=a, B=b, vel=0.6)
    t.ch("top", "horn", lu=-14.0, pan=0.15, rev=0.26, eq=[("high", 4000, -4)]).chords(P, "x---------------", 2, 52, 66, 0.5, bars=bs)
    t.ch("top", "piano", lu=-14.0, pan=0.2, rev=0.16, eq=[("hp", 200)]).arp(P, "0.2.3.2.", 4, 64, 83, 0.55, div=4)
    fills(t, "top", (7, 15, 23, 31, 39, 47), lu=-15)
    return t

# --- knockout ----------------------------------------------------------------------------------------------

def knock_last_gate():
    """A clock ticking on plucked strings; low brass when it gets tight."""
    t = Track("knock_last_gate", "Last Gate", 108, 40, space=1.9)
    A = prog("Em | C/E | Am/E | B7/D# | Em | C/E | Am/E | B7/D#")
    Bp = prog("Cmaj7 | Am9 | F#m7b5 | B7 | Cmaj7 | D6 | Em | B7b9")
    P = form("AABAB", A=A, B=Bp)
    al, bs = range(40), rng((16, 24), (32, 40))
    t.ch("base", "violas_pizz", lu=-10.5, pan=-0.25, rev=0.18, eq=[AIR]).arp(P, "0.1.2.1.0.1.2.10", 3, 55, 72, 0.55, div=4)
    t.ch("base", "celli_pizz", lu=-11.0, pan=0.2, rev=0.14, eq=[BODY]).bass(P, "R...R...R...R.a.", 36, 0.6)
    t.ch("base", "celli_trem", lu=-18.0, rev=0.3, eq=[("high", 3000, -5)]).bass(P, "R---------------", 40, 0.35)
    t.ch("base", "claves", lu=-25.0, pan=0.3, rev=0.14, eq=[("high", 3500, -6)]).steps(al, "x...x...x...x...", vel=0.4)
    t.ch("base", "hat_foot", lu=-24.0, pan=-0.3, rev=0.08, eq=[("hp", 400), AIR]).steps(al, "..x...x...x...x.", vel=0.45)
    t.ch("base", "bass_drum", lu=-17.0, rev=0.2, width=0.5).steps(al, "x...............", vel=0.45)
    t.ch("mid", "big_floor", lu=-13.0, rev=0.16, eq=[("high", 4000, -4)]).steps(al, "x..x..x...x..x..", "big_floor", 0.6).steps(al, "......x.......xx", "big_tom", 0.55)
    t.ch("mid", "celli_short", lu=-11.0, pan=0.15, rev=0.14).bass(P, "RRRRRRRRRRRRRR55", 36, 0.55)
    t.ch("mid", "ebass", lu=-12.5, rev=0.02, width=0.2, eq=[("high", 2000, -6)], comp=(-20, 3)).bass(P, "R-----R-..R-----", 28, 0.62)
    kick(t, "mid", al, "x.......x.......", lu=-14, vel=0.8)
    t.ch("mid", "march", lu=-20.0, pan=0.1, rev=0.2, eq=[("hp", 180), AIR]).steps(al, "..o.x..oo.o.x.oo", vel=0.5)
    a = "e3/3 g3/1 | g3/2 e3/2 | a3/3 c4/1 | b3/3 r/1 | e3/2 g3/1 b3/1 | c4/3 b3/1 | a3/2 c4/1 e4/1 | d#4/4"
    b = "e4/2 g4/2 | c4/3 b3/1 | a3/2 c4/2 | b3/3 a3/1 | g3/2 e4/2 | f#4/3 d4/1 | e4/2 b3/2 | c4/2 d#4/2"
    tune(t.ch("top", "trombone", lu=-9.0, pan=0.15, rev=0.26, eq=[("high", 4000, -3)]), "AABAB", A=a, B=b, vel=0.7)
    tune(t.ch("top", "horn", lu=-11.0, pan=-0.15, rev=0.28, eq=[("high", 4000, -3)]), "AABAB", A=a, B=b, vel=0.65)
    t.ch("top", "violins_short", lu=-13.5, pan=-0.2, rev=0.18, eq=[("hp", 250), AIR]).arp(P, "0121", 3, 64, 80, 0.5, div=4)
    t.ch("top", "violins_trem", lu=-16.0, rev=0.3, eq=[AIR]).chords(P, "x---------------", 2, 67, 83, 0.45, bars=bs)
    tm = t.ch("top", "timpani2", lu=-15.0, rev=0.24)
    for s, ln, c in P[::1]:
        tm.hit(s, "timpani2" if c.bass in (4, 3, 0) else "timpani3", 2, 0.6)
    crash(t, "top", (0, 8, 16, 24, 32), "cymbal", lu=-20)
    return t

def knock_cut_line():
    """A heist: finger snaps, double bass, muted trumpet."""
    t = Track("knock_cut_line", "Cut Line", 122, 48, swing=0.6, space=1.2, dark=0.6)
    A = prog("Cm6 | % | Fm7 | Cm6 | Ab9 | G7#9 | Cm6 | G7#5")
    Bp = prog("Fm9 | Bb13 | Ebmaj9 | Abmaj9 | Dm7b5 | G7b9 | Cm6 | %")
    P = form("AABAAB", A=A, B=Bp)
    al = range(48)
    t.ch("base", "upright", lu=-8.5, rev=0.06, width=0.3, eq=[("peak", 95, 2, 1.0), ("peak", 800, 2, 1.0)]).bass(P, "R-578-75", 28, 0.7, div=2)
    t.ch("base", "snap", lu=-21.0, pan=0.12, rev=0.24, eq=[("hp", 300), AIR]).steps(al, "..x...x.", vel=0.6, div=2)
    t.ch("base", "bongo_high", lu=-22.5, pan=-0.35, rev=0.1, eq=[AIR]).steps(al, "x.xxx.xx", "bongo_high", 0.45, div=2).steps(al, "...x...x", "bongo_low", 0.5, div=2)
    t.ch("base", "vibes", lu=-14.0, pan=0.25, rev=0.22, echo=0.08).chords(P, "...x-...........", 3, 60, 77, 0.45, div=2)
    t.ch("base", "brush", lu=-28.0, rev=0.1, eq=[("hp", 200), AIR]).steps(al, "x.xox.xo", vel=0.45, div=2)
    t.ch("mid", "ride", lu=-26.5, pan=0.3, rev=0.08, eq=[("hp", 350), AIR]).steps(al, "x.xxx.xx", vel=0.45, div=2)
    t.ch("mid", "kick", lu=-13.5, rev=0.03, width=0.3, eq=[("peak", 60, 3, 1.0), ("peak", 350, -4, 1.0)]).steps(al, "x..x..x.x..xx...", vel=0.7, div=2)
    t.ch("mid", "stick", lu=-18.5, rev=0.16, eq=[("hp", 200), AIR]).steps(al, "..x...x...x..xx.", vel=0.6, div=2)
    t.ch("mid", "piano", lu=-13.0, pan=-0.22, rev=0.12, eq=[("high", 4000, -3)]).chords(P, "x..x............", 4, 48, 67, 0.55, div=2)
    t.ch("mid", "celli_pizz", lu=-14.5, pan=0.2, rev=0.14).bass(P, "R-578-75", 40, 0.55, div=2)
    a = "r/1 g4/.5 c5/.5 eb5/1 d5/.5 c5/.5 | a4/3 r/1 | r/1 ab4/.5 c5/.5 eb5/1 f5/.5 eb5/.5 | c5/3 r/1 | eb5/1 c5/.5 bb4/.5 ab4/1 gb4/1 | g4/1 b4/.5 d5/.5 f5/1 d5/1 | eb5/1.5 d5/.5 c5/2 | b4/1 d#5/1 b4/1 g4/1"
    b = "ab4/1 c5/.5 eb5/.5 g5/2 | f5/1 d5/.5 bb4/.5 g4/2 | g4/1 bb4/.5 d5/.5 f5/2 | eb5/1 c5/.5 g4/.5 bb4/2 | f4/1 ab4/.5 c5/.5 d5/2 | f5/1 d5/.5 b4/.5 ab4/2 | g4/1 a4/.5 c5/.5 eb5/2 | c5/3 r/1"
    tune(t.ch("top", "trumpet_mute", lu=-9.0, pan=0.08, rev=0.24, echo=0.06, eq=MUTE), "AABAAB", only=[0, 1, 2, 4], A=a, B=b, vel=0.6)
    tune(t.ch("top", "clarinet", lu=-9.5, pan=-0.15, rev=0.2, eq=[AIR]), "AABAAB", only=[1, 3, 5], A=a, B=b, vel=0.55, up=-12)
    st = t.ch("top", "trombone_short", lu=-13.0, pan=-0.2, rev=0.18, eq=[("high", 4000, -4)])
    st.chords(P, "x...........x...", 3, 50, 65, 0.65, div=2, bars=rng((4, 8), (12, 16), (28, 32), (36, 40)))
    t.ch("top", "violas", lu=-16.0, rev=0.28, eq=[("hp", 200), AIR]).chords(P, "x---------------", 3, 56, 74, 0.4, bars=rng((16, 24), (40, 48)))
    crash(t, "top", (16, 40), lu=-22, vel=0.4)
    return t

# --- death match -------------------------------------------------------------------------------------------

def brawl_the_pit():
    """War drums and low brass."""
    t = Track("brawl_the_pit", "The Pit", 88, 32, space=2.4, dark=0.6)
    A = prog("Dm | % | Bb | C | Dm | F | Gm | A")
    Bp = prog("Gm | Dm | Bb | F | Gm | Bb | Asus | A")
    P = form("AABA", A=A, B=Bp)
    al, bs = range(32), rng((16, 24))
    t.ch("base", "bass_drum", lu=-13.0, rev=0.2, width=0.6).steps(al, "X.......x.....x.", vel=0.65)
    t.ch("base", "celli_short", lu=-10.5, pan=0.12, rev=0.16, eq=[BODY]).bass(P, "R.RR..R.R.RR.5.R", 36, 0.6)
    t.ch("base", "basses", lu=-14.0, rev=0.2, eq=[("high", 2000, -5)]).bass(P, "R---------------", 26, 0.5)
    t.ch("base", "giant_drum", lu=-16.0, pan=-0.2, rev=0.22).steps(al, "......x.......xx", vel=0.55)
    t.ch("base", "big_tom", lu=-18.0, pan=0.25, rev=0.18, eq=[AIR]).steps(al, "..x..x....x..x..", vel=0.45)
    t.ch("mid", "big_floor", lu=-11.5, rev=0.2, eq=[("high", 4500, -4)]).steps(al, "X..x..x.X..x..x.", "big_floor", 0.7).steps(al, "....x.......x.xx", "big_tom", 0.65)
    t.ch("mid", "giant_stick", lu=-16.0, pan=0.3, rev=0.2, eq=[AIR]).steps(al, "x.xxx.x.x.xxx.xx", vel=0.55)
    t.ch("mid", "stomp", lu=-16.0, rev=0.22).steps(al, "....X.......X...", vel=0.7)
    t.ch("mid", "violas_short", lu=-13.0, pan=-0.25, rev=0.18, eq=[AIR]).arp(P, "0010201020102010", 3, 50, 67, 0.55, div=4)
    t.ch("mid", "tamb", lu=-25.0, pan=-0.35, rev=0.14, eq=[("hp", 900), AIR]).steps(al, "....x.......x...", vel=0.6)
    a = "d3/2 a3/1.5 g3/.5 | f3/2 d3/2 | bb3/2 a3/1 f3/1 | g3/3 e3/1 | d4/2 a3/1.5 c4/.5 | c4/2 a3/2 | bb3/1.5 a3/.5 g3/2 | a3/3 c#4/1"
    b = "bb3/2 d4/2 | a3/3 f3/1 | d4/1.5 c4/.5 bb3/2 | c4/2 a3/2 | g3/1 bb3/1 d4/2 | f4/2 d4/2 | e4/2 d4/2 | c#4/4"
    tune(t.ch("top", "trombone", lu=-8.5, pan=0.15, rev=0.26, eq=[("high", 4500, -3)]), "AABA", A=a, B=b, vel=0.75)
    tune(t.ch("top", "horn", lu=-10.0, pan=-0.18, rev=0.28, eq=[("high", 4500, -3)]), "AABA", A=a, B=b, vel=0.75)
    t.ch("top", "tuba_short", lu=-14.0, rev=0.2).bass(P, "R.......R.......", 34, 0.7)
    t.ch("top", "violins_trem", lu=-15.0, pan=-0.1, rev=0.3, eq=[AIR]).chords(P, "x---------------", 2, 65, 82, 0.5, bars=rng((8, 32)))
    t.ch("top", "timpani2", lu=-14.0, rev=0.24).steps(al, "x...........x.xx", "timpani2", 0.6)
    crash(t, "top", (0, 8, 16, 24), "cymbal", lu=-19)
    return t

def brawl_storm_wall():
    """Half-time rock with a dirty bass."""
    t = Track("brawl_storm_wall", "Storm Wall", 140, 48, space=1.5, dark=0.6)
    A = prog("E5 | % | G5 | A5 | E5 | % | C5 | D5")
    Bp = prog("C5 | D5 | E5 | % | C5 | D5 | B5 | %")
    P = form("AABAAB", A=A, B=Bp)
    al, av, bv = range(48), rng((0, 16), (24, 40)), rng((16, 24), (40, 48))
    t.ch("base", "synbass", lu=-10.0, rev=0.02, duck=0.4, eq=[("high", 2500, -4)], bright=900.0, grit=2.2).bass(P, "R.R..R.RR..R5.R.", 28, 0.65)
    t.ch("base", "celli_short", lu=-13.0, pan=0.2, rev=0.14).bass(P, "R...R...R...R...", 40, 0.55)
    t.ch("base", "big_tom", lu=-14.0, pan=-0.15, rev=0.18, eq=[AIR]).steps(al, "x..x..x...x..x..", "big_tom", 0.5).steps(al, "..............xx", "big_floor", 0.6)
    t.ch("base", "pad", lu=-17.0, rev=0.3, bright=600.0, eq=[("hp", 120)]).chords(P, "x---------------", 2, 52, 66, 0.4)
    hats(t, "base", al, "x...x...x...x...", "hat_foot", lu=-24, vel=0.5)
    kick(t, "mid", al, "x..x......x.....x.....x...x.....", "big_kick", lu=-11.0, vel=0.85)
    snare(t, "mid", al, "........X.......", "big_snare", lu=-10.5, vel=0.8, rev=0.22)
    hats(t, "mid", al, "x...x...x...x...", "hat_half", lu=-20.5, vel=0.6)
    t.ch("mid", "ebass", lu=-9.5, rev=0.03, width=0.3, grit=4.0, eq=[("hp", 55), ("peak", 900, 2, 0.8), ("high", 3000, -7)], comp=(-20, 4)).bass(P, "R.R..R.RR..R5.7.", 28, 0.8)
    crash(t, "mid", (0, 8, 16, 24, 32, 40), lu=-19)
    g = dict(rev=0.12, grit=7.0, eq=[("hp", 110), ("peak", 2200, -3, 0.8), ("lp", 4200), ("lp", 5200)])
    for pan in (-0.55, 0.55):
        c = t.ch("top", "guitar", lu=-13.0, pan=pan, **g)
        c.chords(P, "x-x..x-xx..x----", 2, 40, 54, 0.7, bars=av, rootless=False)
        c.chords(P, "x-------x-----x-", 2, 40, 54, 0.7, bars=bv, rootless=False)
    a = "e4/3 g4/1 | b4/3 a4/1 | g4/2 d4/2 | e4/4 | e4/3 g4/1 | b4/2 d5/2 | c5/2 g4/2 | a4/4"
    b = "g4/2 e4/2 | a4/2 f#4/2 | b4/3 g4/1 | e4/4 | c5/2 g4/2 | d5/2 a4/2 | b4/4 | f#4/3 b4/1"
    tune(t.ch("top", "horn", lu=-10.0, pan=-0.1, rev=0.26, eq=[("high", 4500, -3)]), "AABAAB", A=a, B=b, vel=0.75, up=-12)
    tune(t.ch("top", "violins", lu=-13.0, pan=0.1, rev=0.28, eq=[AIR]), "AABAAB", A=a, B=b, vel=0.6)
    fills(t, "top", (7, 15, 23, 31, 39, 47), "big_floor", "big_tom", lu=-13)
    return t

# --- plinko ------------------------------------------------------------------------------------------------

def plinko_pegs():
    """Plucked strings and woodwinds, bouncing down the stairs."""
    t = Track("plinko_pegs", "Pegs", 112, 40, swing=0.5, space=1.3)
    A = prog("C6 | A7 | Dm7 | G7 | C6 | Am7 | D9 | G7")
    Bp = prog("F6 | F#dim7 | C/G | A7 | Dm7 | G7 | C6 | G7")
    P = form("AABAB", A=A, B=Bp)
    al, bs = range(40), rng((16, 24), (32, 40))
    t.ch("base", "celli_pizz", lu=-9.5, pan=0.12, rev=0.14, eq=[BODY]).bass(P, "R.R.5.3.", 36, 0.6, div=2)
    t.ch("base", "violas_pizz", lu=-11.5, pan=-0.22, rev=0.16, eq=[AIR]).chords(P, ".x.x.x.x", 3, 55, 72, 0.5, div=2)
    t.ch("base", "wood_shaker", lu=-25.0, pan=0.35, rev=0.1, eq=[("hp", 600), AIR]).steps(al, "x.xxx.xx", vel=0.5, div=2)
    t.ch("base", "marimba", lu=-12.5, pan=0.28, rev=0.18, eq=[AIR]).arp(P, "0.2.31..", 4, 60, 79, 0.5, div=2)
    t.ch("mid", "upright", lu=-11.5, rev=0.04, width=0.3).bass(P, "R...5...", 28, 0.6, div=2)
    t.ch("mid", "bassoon_short", lu=-12.5, pan=0.2, rev=0.16, eq=[AIR]).arp(P, "0.1.2.10", 3, 43, 60, 0.55, div=2)
    t.ch("mid", "snap", lu=-21.0, pan=-0.15, rev=0.2, eq=[("hp", 300), AIR]).steps(al, "..x...x.", vel=0.5, div=2)
    t.ch("mid", "log_high", lu=-20.0, pan=-0.35, rev=0.14, eq=[AIR]).steps(al, "x..x..x.", "log_high", 0.45, div=2).steps(al, "....x...", "log_low", 0.5, div=2)
    kick(t, "mid", al, "x.......x.......", lu=-17, vel=0.5, duck=False)
    t.ch("mid", "brush", lu=-20.0, rev=0.12, eq=[("hp", 200), AIR]).steps(al, "..x...xo", vel=0.5, div=2)
    a = ("e5/.5 g5/.5 r/.5 e5/.5 c5/1 r/1 | c#5/.5 e5/.5 r/.5 g5/.5 e5/1 r/1 | f5/.5 a5/.5 r/.5 f5/.5 d5/.5 r/.5 a4/1 | b4/.5 d5/.5 f5/.5 d5/.5 b4/1 g4/1 | "
         "e5/.5 g5/.5 r/.5 a5/.5 g5/1 e5/1 | c5/.5 e5/.5 r/.5 a5/.5 g5/1 e5/1 | f#5/.5 a5/.5 r/.5 f#5/.5 e5/1 d5/1 | g5/1 r/1 g4/.5 a4/.5 b4/.5 d5/.5")
    b = ("a5/1 f5/.5 c5/.5 d5/1 f5/1 | f#5/1 eb5/.5 c5/.5 a4/1 eb5/1 | e5/1 c5/.5 g4/.5 e5/1 g5/1 | c#5/1 e5/.5 a5/.5 g5/1 e5/1 | "
         "f5/.5 e5/.5 d5/.5 c5/.5 a4/1 d5/1 | b4/.5 c5/.5 d5/.5 f5/.5 g5/1 b4/1 | c5/1 e5/.5 g5/.5 c6/1 r/1 | b5/.5 g5/.5 f5/.5 d5/.5 b4/1 r/1")
    tune(t.ch("top", "clarinet_short", lu=-10.0, pan=-0.1, rev=0.18, eq=[AIR]), "AABAB", A=a, B=b, vel=0.6)
    tune(t.ch("top", "flute_short", lu=-11.5, pan=0.12, rev=0.2, eq=[AIR]), "AABAB", only=[1, 2, 4], A=a, B=b, vel=0.55)
    tune(t.ch("top", "xylo", lu=-15.0, pan=0.3, rev=0.18, eq=[("high", 5000, -6)]), "AABAB", only=[1, 3, 4], A=a, B=b, vel=0.5)
    t.ch("top", "violins", lu=-15.5, rev=0.28, eq=[AIR]).chords(P, "x---------------", 2, 64, 81, 0.4, bars=bs)
    t.ch("top", "horn_short", lu=-16.0, pan=-0.2, rev=0.18, eq=[AIR]).chords(P, "..x...x.", 3, 53, 67, 0.45, div=2, bars=bs)
    return t

def plinko_free_fall():
    """Interlocking marimbas that keep shifting."""
    t = Track("plinko_free_fall", "Free Fall", 104, 40, space=2.0)
    A = prog("Dmaj9 | % | Bm9 | % | Gmaj9 | % | A6 | %")
    Bp = prog("Em9 | % | F#m7 | % | Gmaj9 | % | A9sus | %")
    P = form("AABAB", A=A, B=Bp)
    al, bs = range(40), rng((16, 24), (32, 40))
    t.ch("base", "marimba", lu=-9.5, pan=-0.35, rev=0.2, eq=[AIR]).arp(P, "0213021302130123", 4, 57, 76, 0.55, div=4, accent=3)
    t.ch("base", "harp", lu=-13.5, pan=0.15, rev=0.26, eq=[AIR]).bass(P, "R.......5.......", 38, 0.5).arp(P, "....3.......2...", 4, 62, 81, 0.4, div=4)
    t.ch("base", "pad", lu=-15.0, rev=0.3, eq=[("hp", 180)], bright=850.0).chords(P, "x---------------", 4, 54, 73, 0.4)
    t.ch("base", "celli_pizz", lu=-13.5, pan=0.1, rev=0.16, eq=[BODY]).bass(P, "R-----R---5-----", 38, 0.55)
    t.ch("mid", "marimba", lu=-10.5, pan=0.4, rev=0.2, eq=[AIR]).arp(P, "3.10+.2.13.2.01.", 4, 62, 81, 0.55, div=4, accent=5)
    t.ch("mid", "upright", lu=-10.5, rev=0.05, width=0.3, eq=[("peak", 90, 2, 1.0)]).bass(P, "R-----R-..5-----", 26, 0.62)
    kick(t, "mid", al, "x.....x...x.....", "ekick", lu=-14.5, vel=0.65)
    t.ch("mid", "stick", lu=-20.0, pan=0.1, rev=0.2, eq=[("hp", 250), AIR]).steps(al, "....x.......x..o", vel=0.5)
    shaker(t, "mid", al, lu=-24)
    a = "a4/4 | f#4/3 e4/1 | d4/4 | f#4/4 | b4/4 | d5/3 b4/1 | c#5/4 | e5/4"
    b = "g5/4 | f#5/3 e5/1 | c#5/4 | e5/4 | d5/4 | f#5/3 d5/1 | e5/4 | d5/2 b4/2"
    tune(t.ch("top", "violins", lu=-10.5, pan=-0.12, rev=0.34, eq=[AIR]), "AABAB", A=a, B=b, vel=0.5)
    tune(t.ch("top", "flute", lu=-12.0, pan=0.12, rev=0.3, echo=0.12, eq=[AIR]), "AABAB", only=[1, 2, 4], A=a, B=b, vel=0.5)
    t.ch("top", "violas", lu=-15.0, pan=0.2, rev=0.32, eq=[AIR]).chords(P, "x---------------", 3, 55, 73, 0.4)
    t.ch("top", "vibes", lu=-14.0, pan=0.3, rev=0.25, echo=0.15).arp(P, "..3...1.....2...", 4, 66, 84, 0.45, div=4)
    t.ch("top", "horn", lu=-15.5, pan=-0.2, rev=0.3, eq=[("high", 3500, -5)]).bass(P, "R-------5-------", 50, 0.4, bars=bs)
    return t

# --- coin pusher -------------------------------------------------------------------------------------------

def coins_loose_change():
    """Organ trio in the corner of a casino."""
    t = Track("coins_loose_change", "Loose Change", 116, 48, swing=0.85, space=1.0, dark=0.55)
    C = prog("Cm7 | Fm7 | Cm7 | % | Fm7 | % | Cm7 | % | Ab9 | G7#9 | Cm7 | G7#5")
    P = form("CCCC", C=C)
    al = range(48)
    t.ch("base", "organ", lu=-10.5, pan=-0.15, rev=0.12, eq=[("hp", 170), ("high", 3500, -4)]).chords(P, "x--x----....x-x-", 4, 55, 73, 0.55, div=2)
    t.ch("base", "upright", lu=-8.5, rev=0.05, width=0.3, eq=[("peak", 95, 2, 1.0), ("peak", 800, 2, 1.0)]).walk(P, 28, 0.68, seed=5)
    t.ch("base", "brush_ride", lu=-25.0, pan=0.3, rev=0.08, eq=[("hp", 300), AIR]).steps(al, "X.xoX.xo", vel=0.5, div=2)
    t.ch("base", "snap", lu=-21.0, pan=0.1, rev=0.2, eq=[("hp", 300), AIR]).steps(al, "..x...x.", vel=0.55, div=2)
    t.ch("mid", "kick", lu=-14.0, rev=0.03, width=0.3, eq=[("peak", 60, 3, 1.0), ("peak", 350, -4, 1.0)]).steps(al, "x..x....x...x..x", vel=0.65, div=2)
    t.ch("mid", "snare", lu=-14.5, rev=0.14, width=0.6, eq=[("hp", 120), AIR]).steps(al, "..x...x...x..ox.", vel=0.6, div=2)
    t.ch("mid", "ride", lu=-26.0, pan=0.3, rev=0.08, eq=[("hp", 350), AIR]).steps(al, "x.xxx.xx", vel=0.5, div=2)
    t.ch("mid", "guitar", lu=-13.5, pan=0.35, rev=0.1, eq=[("hp", 250), ("high", 4500, -4)]).chords(P, "..x...x...x..x..", 3, 60, 75, 0.5, div=2, strum=0.01)
    g = ("g4/.5 bb4/.5 c5/1 r/.5 eb5/.5 c5/1 | ab4/.5 c5/.5 eb5/1 r/2 | g4/.5 bb4/.5 c5/1 r/.5 f5/.5 eb5/1 | c5/2 r/2 | f5/.5 eb5/.5 c5/1 r/.5 ab4/.5 c5/1 | eb5/2 r/2 | "
         "g5/.5 f5/.5 eb5/.5 c5/.5 bb4/1 g4/1 | c5/3 r/1 | gb5/1 eb5/.5 c5/.5 bb4/1 ab4/1 | f5/1 d5/.5 b4/.5 bb4/1 g4/1 | c5/.5 eb5/.5 r/.5 c5/1.5 r/1 | b4/1 d#5/1 r/2")
    s = ("r/1 c5/.5 eb5/.5 f5/.5 gb5/.5 g5/1 | f5/.5 eb5/.5 c5/.5 ab4/.5 r/2 | bb4/.5 c5/.5 eb5/.5 g5/.5 f5/1 eb5/1 | r/2 g4/.5 bb4/.5 c5/.5 d5/.5 | eb5/1 f5/.5 ab5/.5 g5/1 f5/1 | eb5/.5 c5/.5 ab4/.5 f4/.5 r/2 | "
         "g4/.5 c5/.5 eb5/.5 g5/.5 bb5/1 g5/1 | f5/.5 eb5/.5 c5/1 r/2 | eb5/.5 gb5/.5 bb5/1 ab5/1 gb5/1 | f5/.5 d5/.5 b4/.5 g4/.5 bb4/1 b4/1 | c5/1.5 g4/.5 eb5/2 | d#5/.5 b4/.5 g4/.5 f4/.5 g4/1 r/1")
    tune(t.ch("top", "guitar", lu=-9.0, pan=0.12, rev=0.14, echo=0.06, eq=[("hp", 140), ("high", 4500, -3)]), "GSGS", 12, only=[0, 1, 3], G=g, S=s, vel=0.65)
    for inst, lu, pan, up in (("trumpet_short", -12.0, 0.25, 0), ("trombone_short", -12.5, -0.25, -12)):
        tune(t.ch("top", inst, lu=lu, pan=pan, rev=0.16, eq=[("high", 4500, -5)]), "GSGS", 12, only=[2], G=g, vel=0.65, up=up)
    t.ch("top", "horn_short", lu=-15.5, rev=0.16, eq=[AIR]).chords(P, "...x..........x.", 3, 53, 68, 0.55, div=2, bars=rng((12, 24), (36, 48)))
    crash(t, "top", (24,), lu=-22, vel=0.4)
    return t

def coins_small_fortune():
    """Cha-cha with a piano that will not sit still."""
    t = Track("coins_small_fortune", "Small Fortune", 116, 40, space=1.1)
    A = prog("Gm7 | C9 | Gm7 | C9 | Gm7 | C9 | Ebmaj9 | D7b9")
    Bp = prog("Cm9 | F13 | Bbmaj9 | Ebmaj9 | Am7b5 | D7b9 | Gm7 | D7#9")
    P = form("AABAB", A=A, B=Bp)
    al, bs = range(40), rng((16, 24), (32, 40))
    pno = dict(pan=-0.18, rev=0.1, eq=[("hp", 150), ("high", 5000, -3)])
    montuno = t.ch("base", "piano", lu=-10.0, **pno).arp(P, "3.1.2.3..2.31.2.", 4, 58, 77, 0.58, length=0.3)
    montuno.notes += [(b, p + 12, ln, v * 0.85) for b, p, ln, v in montuno.notes]            # played in octaves
    t.ch("base", "upright", lu=-9.5, rev=0.04, width=0.3, eq=[("peak", 90, 2, 1.0)]).bass(P, "R-----5-....8-a-", 28, 0.68)
    t.ch("base", "conga", lu=-15.0, pan=0.3, rev=0.1, eq=[AIR]).steps(al, "x.x...x.x.x.....", "conga_mute", 0.45).steps(al, "....x.......x...", "conga", 0.6).steps(al, "............x.x.", "tumba", 0.6)
    t.ch("base", "guiro", lu=-23.0, pan=-0.4, rev=0.1, eq=[("hp", 400), AIR]).steps(al, "x.......x.......", "guiro", 0.55).steps(al, "....x.x.....x.x.", "guiro_fast", 0.45)
    t.ch("mid", "cowbell", lu=-22.0, pan=0.25, rev=0.1, eq=[("high", 4000, -6)]).steps(al, "x...x...x...x...", vel=0.5)
    t.ch("mid", "claves", lu=-23.0, pan=-0.25, rev=0.16, eq=[("high", 4000, -6)]).steps(al, "....x...x.......x.....x.....x...", vel=0.5)
    kick(t, "mid", al, "x.....x.x.....x.", lu=-14, vel=0.65, duck=False)
    t.ch("mid", "tom_high", lu=-17.0, pan=0.15, rev=0.14, eq=[AIR]).steps(al, "............x.x.............x.xx", "tom_high", 0.55).steps(al, "....x...........", "stick", 0.55)
    shaker(t, "mid", al, lu=-25, pan=0.4)
    t.ch("mid", "acoustic", lu=-15.0, pan=0.35, rev=0.1, eq=[("hp", 220), ("high", 5000, -3)]).chords(P, "..x...x...x...x.", 3, 60, 76, 0.45, strum=0.008)
    a = "r/1 d5/.5 f5/1 d5/.5 bb4/1 | c5/.5 e5/1 c5/.5 r/2 | r/1 d5/.5 f5/1 g5/.5 f5/1 | e5/1.5 c5/.5 r/2 | bb4/.5 d5/1 f5/1 d5/1.5 | e5/.5 g5/1 e5/.5 c5/1 r/1 | g5/1.5 f5/.5 d5/1 bb4/1 | c5/.5 eb5/.5 d5/1 f#4/1 r/1"
    b = "eb5/1.5 d5/.5 c5/1 g4/1 | a4/1.5 c5/.5 d5/2 | d5/1.5 c5/.5 bb4/1 f4/1 | g4/3 r/1 | c5/1.5 bb4/.5 a4/1 eb5/1 | d5/1.5 c5/.5 a4/1 f#4/1 | g4/.5 bb4/.5 r/.5 d5/1.5 r/1 | f#5/.5 a5/.5 r/.5 d5/1.5 r/1"
    tune(t.ch("top", "flute", lu=-9.5, pan=0.1, rev=0.18, echo=0.05, eq=[AIR]), "AABAB", only=[0, 1, 3], A=a, vel=0.6)
    tune(t.ch("top", "trumpet", lu=-10.0, pan=0.18, rev=0.18, eq=[("high", 5000, -4)]), "AABAB", B=b, vel=0.6)
    tune(t.ch("top", "trombone", lu=-11.5, pan=-0.2, rev=0.18, eq=[("high", 4000, -4)]), "AABAB", B=b, vel=0.6, up=-12)
    t.ch("top", "trombone_short", lu=-14.5, pan=-0.22, rev=0.16, eq=[("high", 4000, -4)]).chords(P, "..........x..x..", 3, 50, 65, 0.6, bars=rng((8, 16), (24, 32)))
    return t

# --- winners -----------------------------------------------------------------------------------------------

def win_top_step():
    """Horns, strings and a warm major key for the podium."""
    t = Track("win_top_step", "Top Step", 92, 32, ("base",), space=2.2)
    A = prog("D | A/C# | Bm7 | G6 | D/F# | G6 | Em7 | A7sus A7")
    Bp = prog("Gmaj7 | A6 | F#m7 | Bm7 | Em7 | A7 | D | D/C")
    P = form("AABA", A=A, B=prog("Gmaj7 | A6 | F#m7 | Bm7 | Em7 | G6 | A7sus | A7"))
    al, late = range(32), range(8, 32)
    t.ch("base", "piano", lu=-11.5, pan=-0.1, rev=0.18, eq=[("hp", 100), ("high", 5000, -3)]).chords(P, "x---x---x---x---", 4, 54, 73, 0.5)
    t.ch("base", "celli", lu=-13.0, rev=0.28, eq=[AIR]).bass(P, "R---------------", 38, 0.5)
    t.ch("base", "ebass", lu=-12.0, rev=0.03, width=0.2, eq=[("high", 2000, -5)], comp=(-20, 3)).bass(P, "R-----R-5---R-a-", 26, 0.6, bars=late)
    t.ch("base", "violas", lu=-15.0, rev=0.32, eq=[AIR]).chords(P, "x---------------", 3, 55, 72, 0.45)
    a = "f#4/1.5 a4/.5 d5/2 | c#5/1.5 a4/.5 e4/2 | d5/1.5 c#5/.5 b4/1 a4/1 | b4/3 r/1 | a4/1.5 d5/.5 f#5/2 | e5/1.5 d5/.5 b4/2 | g4/1 b4/1 d5/1 e5/1 | d5/2 c#5/2"
    b = "b4/1.5 d5/.5 f#5/2 | e5/1.5 c#5/.5 a4/2 | a4/1.5 c#5/.5 e5/2 | d5/3 b4/1 | g4/1 b4/1 e5/1 g5/1 | f#5/1 e5/1 d5/1 b4/1 | e5/2 d5/2 | c#5/4"
    tune(t.ch("base", "horn", lu=-8.5, pan=-0.12, rev=0.26, eq=[("high", 4500, -3)]), "AABA", only=[0, 1, 3], A=a, vel=0.62, up=-12)
    tune(t.ch("base", "violins", lu=-10.0, pan=0.1, rev=0.32, eq=[AIR]), "AABA", only=[1, 2, 3], A=a, B=b, vel=0.55)
    tune(t.ch("base", "trumpet", lu=-13.0, pan=0.15, rev=0.26, eq=[("high", 4500, -5)]), "AABA", only=[3], A=a, vel=0.5)
    kick(t, "base", late, "x.......x.x.....", lu=-15, vel=0.6, duck=False)
    snare(t, "base", late, "....x.......x...", lu=-15.5, vel=0.55, rev=0.22)
    hats(t, "base", late, "x.x.x.x.x.x.x.x.", lu=-25, vel=0.4)
    t.ch("base", "timpani1", lu=-16.0, rev=0.26).steps(rng((0, 1), (8, 9), (15, 17), (23, 25), (31, 32)), "x...........x.x.", "timpani1", 0.5)
    crash(t, "base", (0, 8, 16, 24), "cymbal", lu=-22, vel=0.5)
    t.ch("base", "harp", lu=-15.0, pan=0.3, rev=0.3, eq=[AIR]).arp(P, "01230+...........", 4, 62, 81, 0.45, div=4, bars=rng((0, 8), (16, 24)))
    return t

def win_encore():
    """Gospel piano, organ, claps and brass."""
    t = Track("win_encore", "Encore", 98, 32, ("base",), swing=0.35, space=1.4)
    A = prog("G | B7/F# | Em7 | G7/D | C | C#dim7 | G/D | Am7 D9sus")
    Bp = prog("C | D/C | Bm7 | Em7 | Am9 | C6 | D9sus | D7")
    P = form("AABA", A=A, B=Bp)
    al, late = range(32), range(8, 32)
    t.ch("base", "piano", lu=-9.5, pan=-0.12, rev=0.12, eq=[("hp", 110), ("high", 5000, -2)]).chords(P, "x--xx-..x-x-..x-", 4, 55, 74, 0.58)
    t.ch("base", "organ", lu=-13.5, pan=0.2, rev=0.16, eq=[("hp", 170), ("high", 3500, -4)]).chords(P, "x---------------", 4, 57, 76, 0.5)
    t.ch("base", "ebass", lu=-10.0, rev=0.03, width=0.2, eq=[("peak", 85, 2, 1.0), ("high", 2500, -5)], comp=(-20, 3)).bass(P, "R-----r-5---8-a-", 28, 0.7)
    kick(t, "base", al, "x.....x...x.....", lu=-13.5, vel=0.7, duck=False)
    snare(t, "base", late, "....x.......x..o", lu=-14, vel=0.62)
    t.ch("base", "clap", lu=-17.0, rev=0.18, eq=[("hp", 250), AIR]).steps(al, "....x.......x...", vel=0.65)
    t.ch("base", "tamb", lu=-23.0, pan=0.35, rev=0.1, eq=[("hp", 800), AIR]).steps(late, "x.xox.xox.xox.xo", vel=0.5)
    a = "d5/1.5 b4/.5 g4/2 | f#4/1 a4/1 b4/1 d#5/1 | e5/1.5 d5/.5 b4/2 | d5/1 f5/1 d5/2 | e5/1.5 g5/.5 e5/1 c5/1 | bb4/1 e5/1 c#5/2 | b4/1.5 d5/.5 g5/2 | e5/1 c5/1 a4/1 r/1"
    b = "g5/1.5 e5/.5 c5/2 | f#5/1.5 d5/.5 a4/2 | d5/1.5 b4/.5 f#4/2 | g4/1 b4/1 e5/2 | c5/1 e5/1 g5/1 b5/1 | a5/1.5 g5/.5 e5/2 | d5/1 e5/1 g5/1 a5/1 | f#5/3 r/1"
    tune(t.ch("base", "trumpet", lu=-9.5, pan=0.12, rev=0.18, eq=[("high", 5000, -4)]), "AABA", only=[1, 2, 3], A=a, B=b, vel=0.6)
    tune(t.ch("base", "trombone", lu=-11.0, pan=-0.18, rev=0.18, eq=[("high", 4000, -4)]), "AABA", only=[1, 2, 3], A=a, B=b, vel=0.6, up=-12)
    tune(t.ch("base", "guitar", lu=-10.5, pan=0.2, rev=0.14, echo=0.06, eq=[("hp", 150), ("high", 4500, -3)]), "AABA", only=[0], A=a, vel=0.6, up=-12)
    t.ch("base", "violins", lu=-16.0, rev=0.28, eq=[AIR]).chords(P, "x---------------", 2, 67, 84, 0.4, bars=rng((16, 32)))
    crash(t, "base", (8, 16, 24), lu=-22, vel=0.5)
    return t

# --- cues --------------------------------------------------------------------------------------------------

def cue_win_a():
    """The winning moment in D, leading into Top Step."""
    t = Track("win_a", "", 100, 5, ("base",), space=2.4, level=-16)
    P = prog("D G6 | A7sus D | D | D | D")[:4]
    for inst, lu, pan, txt, up in (("trumpet", -9.5, 0.12, "a4/.5 d5/.5 f#5/1 e5/.5 d5/.5 b4/1 | e5/.5 d5/.5 e5/1 f#5/3.6", 0), ("horn", -9.0, -0.12, "f#4/.5 a4/.5 d5/1 d5/1 b4/1 | b4/1 c#5/1 d5/3.6", -12)):
        c = t.ch("base", inst, lu=lu, pan=pan, rev=0.24, eq=[("high", 4500, -4)])
        for bar, cell in enumerate(txt.split("|")):
            c.line(bar, cell, 0.68, up)
    t.ch("base", "trombone", lu=-11.0, pan=0.2, rev=0.24, eq=[("high", 4000, -4)]).chords(P, "x-------x-------x-------x-----------------------", 2, 50, 64, 0.65)
    t.ch("base", "violins", lu=-11.5, rev=0.3, eq=[AIR]).chords(P, "x---------------", 3, 62, 80, 0.55)
    s = t.ch("base", "celli", lu=-12.0, rev=0.26, eq=[AIR])
    for b, n, d in ((0, 38, 2), (2, 43, 2), (4, 45, 2), (6, 38, 4)): s.hit(b, n, d, 0.65)
    h = t.ch("base", "harp", lu=-15.0, pan=0.3, rev=0.3, eq=[AIR])
    for i, n in enumerate((62, 66, 69, 74, 78, 81, 86)): h.hit(6 + i * 0.12, n, 2, 0.5)
    k = t.ch("base", "timpani1", lu=-12.0, rev=0.24)
    for b, v in ((0, .75), (3.5, .45), (3.75, .55), (4, .6), (5.5, .5), (5.75, .6), (6, .8)): k.hit(b, "timpani1", 2, v)
    y = t.ch("base", "cymbal", lu=-19.0, rev=0.2, eq=[("hp", 250), ("high", 5500, -6)])
    y.hit(0, "cymbal", 4, .55); y.hit(6, "cymbal", 4, .7)
    return t, 7.4

def cue_win_b():
    """The winning moment in G, leading into Encore."""
    t = Track("win_b", "", 104, 5, ("base",), space=1.6, level=-16)
    P = prog("G C6 | D9sus G | G | G | G")[:4]
    for inst, lu, pan, up in (("trumpet", -9.5, 0.14, 0), ("trombone", -10.5, -0.16, -12)):
        c = t.ch("base", inst, lu=lu, pan=pan, rev=0.2, eq=[("high", 4500, -4)])
        c.line(0, "d5/.5 b4/.25 d5/.25 g5/1 e5/.5 g5/.5 e5/.5 c5/.5", 0.68, up).line(1, "a4/.5 c5/.5 e5/.5 a5/.5 g5/3.6", 0.7, up)
    t.ch("base", "piano", lu=-10.5, pan=-0.1, rev=0.14, eq=[("hp", 100)]).chords(P, "x--x--x-x--x--x-x-x-x-x-x-----------------------", 4, 55, 76, 0.65)
    t.ch("base", "organ", lu=-13.0, pan=0.15, rev=0.18, eq=[("hp", 160), ("high", 3500, -4)]).chords(P, "x---------------", 4, 58, 77, 0.6)
    b = t.ch("base", "ebass", lu=-10.0, rev=0.03, width=0.2, eq=[("high", 2500, -5)])
    for at, n, d in ((0, 31, 1.4), (1.5, 31, .5), (2, 36, 1.4), (3.5, 37, .5), (4, 38, 1.4), (5.5, 38, .5), (6, 31, 3.6)): b.hit(at, n, d, 0.75)
    kk = t.ch("base", "kick", lu=-13.0, rev=0.03, width=0.3)
    sn = t.ch("base", "snare", lu=-14.0, rev=0.2, width=0.6, eq=[("hp", 110), AIR])
    for at in (0, 1.5, 2, 4, 5.5, 6): kk.hit(at, 0, 1, .75)
    for at, v in ((1, .6), (3, .6), (5, .6), (5.25, .4), (5.5, .55), (5.75, .7)): sn.hit(at, 0, 1, v)
    cl = t.ch("base", "clap", lu=-17.0, rev=0.2, eq=[("hp", 250), AIR])
    for at in (1, 3, 5): cl.hit(at, 0, 1, .7)
    y = t.ch("base", "crash", lu=-19.0, rev=0.2, eq=[("hp", 250), ("high", 5500, -6)])
    y.hit(0, 0, 4, .5); y.hit(6, 0, 4, .65)
    return t, 7.0

ALL = [menu_front_row, menu_house_lights, lobby_come_on_in, lobby_harbour_lights, lobby_after_dark, lobby_side_room, race_downhill, race_hairpin, race_open_road,
       knock_last_gate, knock_cut_line, brawl_the_pit, brawl_storm_wall, plinko_pegs, plinko_free_fall, coins_loose_change, coins_small_fortune, win_top_step, win_encore]
