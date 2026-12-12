"""Apex GT soundtrack: original EDM and hip hop tracks (six from build 20, six more and a house rework in build 68),
composed and synthesised here.

python3 tools/music/tracks.py [name ...]  ->  assets/music/<name>.ogg
Every note, beat and sound is written in this file and synth.py; no samples are used.
"""
import os
import sys
import numpy as np

sys.path.insert(0, os.path.dirname(__file__))
from synth import *  # noqa

OUT = os.path.join(os.path.dirname(__file__), "..", "..", "assets", "music")
R = np.random.default_rng(5)


class Song:
    def __init__(self, bpm, bars, swing=0.0):
        self.beat = 60.0 / bpm
        self.step = self.beat / 4
        self.bar = self.beat * 4
        self.bars = bars
        self.total = bars * self.bar
        self.swing = swing
        self.mix = Mix(self.total)

    def t(self, bar, step):
        s = step * self.step
        if self.swing and int(step) % 2 == 1:
            s += self.swing * self.step
        return bar * self.bar + s

    def hit(self, bus, bar, step, sig, gain=1.0, pan=0.0, jitter=0.06):
        g = gain * (1.0 + R.uniform(-jitter, jitter))
        self.mix.add(bus, self.t(bar, step), sig, g, pan)

    def kick(self, bar, step, sig, gain=1.0):
        self.hit("kick", bar, step, sig, gain, 0.0, 0.0)
        self.mix.kicks.append(self.t(bar, step))


def mixin(*parts):
    """Sum sounds of different lengths (each already scaled)."""
    n = max(p.shape[-1] for p in parts)
    out = np.zeros(((2,) if any(p.ndim == 2 for p in parts) else ()) + (n,))
    for p in parts:
        out[..., :p.shape[-1]] += p
    return out


def sections(spec):
    """[(name, bars), ...] -> list of section names per bar, and the first bar of each."""
    per, starts, b = [], set(), 0
    for name, n in spec:
        starts.add(b)
        per += [name] * n
        b += n
    return per, starts


def hats(s, bar, steps, gain=0.35, tone=1.0, pan=0.25):
    for st in steps:
        s.hit("hat", bar, st, hat(False, tone=tone), gain * (1.0 if float(st).is_integer() and int(st) % 4 == 0 else 0.75), pan)


def roll(n, start, length):
    return [start + length * k / n for k in range(n)]


# ------------------------------------------------------------------ 1. trap
def night_shift():
    form = [("intro", 8), ("drop", 16), ("break", 8), ("drop2", 16), ("bridge", 8), ("drop3", 8), ("outro", 8)]
    per, starts = sections(form)
    s = Song(140, len(per))
    roots = [37, 33, 40, 35]          # C#, A, E, B (808, octave 2)
    chords = [[61, 64, 68], [57, 61, 64], [56, 59, 64], [59, 63, 66]]
    mel = [
        [(0, 68, 3), (3, 71, 3), (6, 73, 2), (8, 68, 4), (12, 66, 2), (14, 64, 2)],
        [(0, 64, 3), (3, 66, 3), (6, 68, 6), (12, 61, 4)],
        [(0, 68, 3), (3, 71, 3), (6, 76, 2), (8, 75, 4), (12, 71, 4)],
        [(0, 69, 4), (4, 68, 4), (8, 66, 2), (10, 64, 2), (12, 63, 4)],
    ]
    counter = [[(8, 80, 2), (10, 78, 2), (12, 76, 4)], [(8, 76, 2), (10, 75, 2), (12, 73, 4)],
               [(8, 80, 2), (10, 83, 2), (12, 80, 4)], [(8, 78, 4), (12, 75, 4)]]
    bass = []
    for b, sec in enumerate(per):
        k = b % 4
        full = sec.startswith("drop")
        if b in starts and b > 0:
            s.hit("fx", b, 0, crash(), 0.35)
        # pad
        if sec != "drop3":
            s.hit("pad", b, 0, pad(chords[k], s.bar + 0.05, 1400 if sec in ("intro", "outro") else 2200), 0.5)
        # bell melody
        if sec in ("drop", "drop2", "drop3", "break", "bridge") or (sec == "intro" and b >= 4):
            for st, m, d in mel[k]:
                v = bell(m, d * s.step + 0.6)
                if sec == "intro":
                    v = lp(v, 1500)
                s.hit("lead", b, st, v, 0.55, -0.1)
        if sec in ("drop2", "drop3"):
            for st, m, d in counter[k]:
                s.hit("lead", b, st, pluck(m, d * s.step + 0.2, 0.7, 0.18), 0.22, 0.35)
        # drums
        if full or sec == "bridge" or (sec == "intro" and b >= 4):
            if b % 4 == 3:
                hs = [0, 2, 4, 6, 8, 10] + roll(8, 12, 4)
            elif b % 4 == 1:
                hs = [0, 2, 4, 6] + roll(6, 8, 4) + [12, 14]
            else:
                hs = [0, 2, 4, 6, 8, 10, 12, 14, 15]
            hats(s, b, hs, 0.32 if full else 0.24)
            if full and b % 2 == 1:
                s.hit("hat", b, 14, hat(True), 0.2, -0.3)
        if full:
            s.hit("snare", b, 8, clap(), 0.8)
            s.hit("snare", b, 8, snare(tone=200), 0.35)
            kp = [0, 10] if b % 2 == 0 else [0, 3, 10, 14]
            for st in kp:
                s.kick(b, st, kick808(0.35, decay=0.08), 0.6)
            for i, st in enumerate(kp):
                nxt = kp[i + 1] if i + 1 < len(kp) else 16
                m = roots[k] + (12 if (st == 14) else 0)
                bass.append((s.t(b, st), (nxt - st) * s.step, m, st == 14 or (st == 3 and b % 8 == 7)))
        elif sec == "break" and b % 2 == 0:
            bass.append((s.t(b, 0), s.bar * 0.9, roots[k], False))
        if b in starts and sec.startswith("drop") and b > 0:
            pass
        if b + 1 in starts and per[min(b + 1, len(per) - 1)].startswith("drop"):
            s.mix.add("fx", s.t(b, 0), riser(s.bar), 0.4)
    s.mix.add("bass", 0, bass_line(bass, s.total, "808", 2.2, 0.07, 0.9), 0.85)
    out = master(s.mix, {"kick": 1.0, "snare": 0.9, "hat": 0.8, "bass": 1.0, "pad": 0.55, "lead": 0.8, "fx": 0.6},
                 sc_buses=("pad",), sc_depth=0.35, verb_ir=reverb_ir(2.0, 5000),
                 verb_send={"lead": 0.35, "pad": 0.25, "snare": 0.15}, dly=(s.beat * 0.75, {"lead": 0.3}), total=s.total)
    return out


# ------------------------------------------------------------------ 2. euro house
def riviera_rush():
    form = [("intro", 8), ("build", 8), ("drop", 16), ("break", 8), ("drop2", 16), ("outro", 8)]
    per, starts = sections(form)
    s = Song(126, len(per))
    roots = [33, 29, 36, 31]           # A, F, C, G
    chords = [[57, 60, 64], [57, 60, 65], [55, 60, 64], [55, 59, 62]]
    hook = [[76, 81, 76, 72, 74, 76, 72, 71], [72, 77, 72, 69, 72, 74, 72, 69],
            [72, 76, 79, 76, 74, 72, 74, 76], [74, 79, 74, 71, 74, 76, 74, 71]]
    bass = []
    for b, sec in enumerate(per):
        k = b % 4
        drop = sec.startswith("drop")
        if b in starts and b > 0:
            s.hit("fx", b, 0, crash(), 0.4)
        last_of_build = (sec == "build" and b >= 14) or (sec == "break" and b == 39)
        if sec != "break":
            for st in (0, 4, 8, 12):
                if last_of_build and b % 2 == 1 and st >= 8:
                    continue
                s.kick(b, st, kick_house(), 0.9)
        if sec in ("drop", "drop2", "build", "outro") and not last_of_build:
            for st in (4, 12):
                s.hit("snare", b, st, clap(), 0.6)
        if last_of_build:
            n = 8 if b % 2 == 0 else 16
            for st in roll(n, 0, 16):
                s.hit("snare", b, st, snare(0.15, 210, 0.07), 0.25 + 0.35 * st / 16)
        if sec != "break":
            hats(s, b, range(16), 0.12, 1.1, 0.3)
            for st in (2, 6, 10, 14):
                s.hit("hat", b, st, hat(True, 0.2, 1.1), 0.22, -0.2)
        # bass: offbeat pumping
        if sec in ("build", "drop", "drop2", "outro"):
            for st in (2, 6, 10, 14):
                bass.append((s.t(b, st), s.step * 1.6, roots[k] + 12, False))
            for st in (3, 11):
                bass.append((s.t(b, st), s.step * 0.8, roots[k] + 24, False))
        # chords
        if drop:
            s.hit("chords", b, 0, mixin(*[supersaw(m, s.bar, 4200) for m in chords[k]]), 0.45)
        elif sec in ("intro", "build"):
            cut = 700 + 2600 * ((b % 8) / 8.0 if sec == "build" else 0.0)
            for st in (0, 3, 6, 10, 12):
                ch = mixin(*[pluck(m, s.step * 2.2, 0.5, 0.15) for m in chords[k]])
                s.hit("chords", b, st, lp(ch, cut), 0.35)
        elif sec == "break":
            s.hit("pad", b, 0, pad(chords[k], s.bar + 0.1, 2500), 0.6)
        elif sec == "outro":
            s.hit("pad", b, 0, pad(chords[k], s.bar + 0.1, 1200), 0.45)
        # hook
        if drop or sec == "break" or (sec == "build" and b >= 12):
            for i, m in enumerate(hook[k]):
                v = pluck(m, s.step * 2.0, 1.0 if drop else 0.5, 0.2)
                s.hit("lead", b, i * 2, v, 0.45 if drop else 0.3, 0.15 if i % 2 else -0.15)
            if drop and b >= 16 + 8 or sec == "drop2":
                for i, m in enumerate(hook[k]):
                    s.hit("lead", b, i * 2, lead_saw(m + 12, s.step * 1.8, 0, 6000), 0.10, 0.0)
        if b + 1 in starts and per[min(b + 1, len(per) - 1)].startswith("drop"):
            s.mix.add("fx", s.t(b - 1, 0), riser(s.bar * 2, 400, 10000), 0.45)
    s.mix.add("bass", 0, bass_line(bass, s.total, "synth"), 0.8)
    return master(s.mix, {"kick": 1.0, "snare": 0.8, "hat": 0.7, "bass": 0.95, "chords": 0.7, "pad": 0.6, "lead": 0.85, "fx": 0.55},
                  sc_buses=("bass", "chords", "pad"), sc_depth=0.6, verb_ir=reverb_ir(1.8, 7000),
                  verb_send={"lead": 0.3, "chords": 0.2, "pad": 0.3, "snare": 0.1}, dly=(s.beat * 0.75, {"lead": 0.35}), total=s.total)


# ------------------------------------------------------------------ 3. boom bap
def boulevard():
    form = [("intro", 4), ("a", 16), ("b", 8), ("a2", 16), ("outro", 4)]
    per, starts = sections(form)
    s = Song(92, len(per), swing=0.22)
    roots = [38, 43, 46, 45]           # D, G, Bb, A
    chords = [[50, 53, 57, 60, 64], [55, 58, 62, 65, 69], [58, 62, 65, 69], [57, 61, 64, 67, 70]]
    comp = [(0, 6), (7, 2), (10, 5)]
    mel = [[(0, 74, 2), (2, 77, 2), (4, 76, 4), (10, 72, 2), (12, 69, 4)],
           [(0, 70, 2), (2, 74, 2), (4, 72, 6), (12, 67, 4)],
           [(0, 69, 2), (2, 72, 2), (4, 74, 4), (8, 77, 4), (12, 76, 4)],
           [(0, 73, 4), (4, 76, 4), (8, 74, 6), (14, 73, 2)]]
    bass = []
    s.mix.add("perc", 0, np.vstack([crackle(s.total + 1), crackle(s.total + 1)]), 0.7)
    for b, sec in enumerate(per):
        k = b % 4
        drums = sec in ("a", "a2", "b")
        for st, d in comp:
            if sec == "intro" and st != 0:
                continue
            ch = mixin(*[epiano(m, d * s.step + 0.5) for m in chords[k]]) / len(chords[k]) * 1.6
            s.hit("chords", b, st, ch, 0.7 if st == 0 else 0.5, 0.0, 0.08)
        if drums:
            kp = [0, 7, 10] if b % 2 == 0 else [0, 3, 10]
            for st in kp:
                s.kick(b, st, kick_boom(), 0.95)
            for st in (4, 12):
                s.hit("snare", b, st, snare(0.3, 180, 0.14, 4000), 0.75)
            s.hit("snare", b, 15, snare(0.1, 180, 0.05, 4000), 0.12)
            hats(s, b, range(0, 16, 2), 0.28, 0.9, 0.3)
            if b % 4 == 3:
                s.hit("hat", b, 14, hat(True, 0.3, 0.9), 0.18)
            s.hit("perc", b, 6, rim(), 0.15, -0.4)
            for i, (st, d) in enumerate([(0, 5), (7, 2), (10, 5)]):
                bass.append((s.t(b, st), d * s.step, roots[k] - 12 + (12 if (i == 1 and b % 2) else 0), False))
        if sec == "b" or (sec == "a2" and b % 8 >= 4):
            for st, m, d in mel[k]:
                s.hit("lead", b, st, mixin(bell(m, d * s.step + 0.4) * 0.6, epiano(m + 12, d * s.step + 0.3) * 0.3), 0.5, 0.2)
        if sec == "b":
            s.hit("pad", b, 0, pad([chords[k][1] + 12, chords[k][2] + 12], s.bar + 0.1, 1600), 0.25)
    s.mix.add("bass", 0, bass_line(bass, s.total, "808", 1.3, 0.05, 0.5), 0.75)
    return master(s.mix, {"kick": 1.0, "snare": 0.85, "hat": 0.6, "bass": 0.9, "chords": 0.75, "lead": 0.7, "pad": 0.5, "perc": 0.5},
                  sc_buses=(), verb_ir=reverb_ir(1.2, 4500), verb_send={"chords": 0.2, "lead": 0.3, "snare": 0.12}, total=s.total)


# ------------------------------------------------------------------ 4. drift phonk
def neon_drift():
    form = [("intro", 8), ("drop", 16), ("break", 8), ("drop2", 16), ("drop3", 8), ("outro", 8)]
    per, starts = sections(form)
    s = Song(130, len(per))
    roots = [31, 31, 27, 29]           # G, G, Eb, F
    riff = [[(0, 79), (3, 79), (6, 75), (8, 77), (10, 74), (12, 75), (14, 72)],
            [(0, 74), (3, 74), (6, 72), (8, 70), (10, 72), (11, 70), (12, 68), (14, 67)],
            [(0, 79), (3, 79), (6, 75), (8, 77), (10, 74), (12, 75), (14, 72)],
            [(0, 79), (3, 77), (6, 75), (8, 74), (10, 75), (12, 77), (13, 79), (14, 82)]]
    padc = [[55, 58, 62], [55, 58, 62], [51, 55, 58], [53, 57, 60]]
    bass = []
    for b, sec in enumerate(per):
        k = b % 4
        drop = sec.startswith("drop")
        if b in starts and b > 0:
            s.hit("fx", b, 0, crash(), 0.35)
        if sec in ("intro", "break", "outro"):
            s.hit("pad", b, 0, pad(padc[k], s.bar + 0.05, 1200), 0.5)
        for st, m in riff[k]:
            v = cowbell(m - 12, 0.3)
            if sec in ("intro", "break"):
                v = lp(v, 2000)
            s.hit("lead", b, st, v, 0.5 if drop else 0.35, -0.1 if st % 4 else 0.1)
        if drop or (sec == "intro" and b >= 6):
            kp = [0, 3, 8, 11] if b % 2 == 0 else [0, 3, 8, 10, 14]
            for st in kp:
                s.kick(b, st, kick808(0.3, 50, 220, 2.5, 0.07), 0.75)
            for st in (4, 12):
                s.hit("snare", b, st, clap(), 0.65)
                s.hit("snare", b, st, snare(0.2, 230, 0.09, 6000), 0.4)
            hs = list(range(0, 16, 2)) if b % 4 != 3 else list(range(0, 12, 2)) + roll(6, 12, 4)
            hats(s, b, hs, 0.3, 1.05)
            s.hit("hat", b, 6, hat(True, 0.25), 0.18, -0.3)
            for i, st in enumerate(kp):
                nxt = kp[i + 1] if i + 1 < len(kp) else 16
                bass.append((s.t(b, st), (nxt - st) * s.step, roots[k] + (7 if st == 10 else 0), st in (10, 14)))
        if sec == "drop3":
            s.hit("chords", b, 0, pad([67, 70, 74], s.bar, 3000), 0.3)
        if b + 1 in starts and per[min(b + 1, len(per) - 1)].startswith("drop"):
            s.mix.add("fx", s.t(b, 0), riser(s.bar, 300, 8000), 0.4)
    s.mix.add("bass", 0, bass_line(bass, s.total, "808", 3.5, 0.05, 0.4), 0.6)
    return master(s.mix, {"kick": 0.85, "snare": 0.9, "hat": 0.75, "bass": 1.0, "pad": 0.5, "lead": 0.9, "chords": 0.4, "fx": 0.55},
                  sc_buses=("pad", "chords"), sc_depth=0.4, verb_ir=reverb_ir(1.5, 5000),
                  verb_send={"lead": 0.2, "pad": 0.3, "snare": 0.1}, dly=(s.beat * 0.5, {"lead": 0.18}), total=s.total)


# ------------------------------------------------------------------ 5. uk drill
def corniche():
    form = [("intro", 8), ("a", 16), ("b", 8), ("a2", 16), ("c", 16), ("outro", 8)]
    per, starts = sections(form)
    s = Song(142, len(per))
    chords = [[54, 57, 61], [50, 54, 57], [47, 50, 54], [49, 53, 56]]   # F#m, D, Bm, C#
    roots = [30, 26, 35, 25]
    mel = [[(0, 73, 4), (4, 69, 2), (6, 73, 2), (8, 78, 6), (14, 76, 2)],
           [(0, 74, 4), (4, 69, 2), (6, 74, 2), (8, 78, 4), (12, 76, 4)],
           [(0, 74, 4), (4, 71, 2), (6, 74, 2), (8, 73, 4), (12, 71, 4)],
           [(0, 77, 4), (4, 73, 4), (8, 68, 4), (12, 65, 4)]]
    slide_pat = [[(0, 0, 3, False), (3, 3, 3, True), (6, 7, 4, True), (10, 0, 6, True)],
                 [(0, 0, 6, False), (6, 12, 2, True), (8, 7, 4, True), (12, 0, 4, True)]]
    bass = []
    for b, sec in enumerate(per):
        k = b % 4
        full = sec in ("a", "a2", "c")
        if b in starts and b > 0:
            s.hit("fx", b, 0, crash(), 0.3)
        s.hit("pad", b, 0, pad(chords[k], s.bar + 0.05, 1600), 0.45 if sec != "c" else 0.55)
        for st, m, d in mel[k]:
            v = mixin(fm(m, d * s.step + 0.5, 2.0, 1.2, 0.2, 0.7) * 0.5, bell(m - 12, d * s.step + 0.4) * 0.3)
            s.hit("lead", b, st, lp(v, 2500) if sec == "intro" else v, 0.55, -0.15)
        if full or sec == "b" or (sec == "intro" and b >= 4):
            # skippy drill hats with triplet bursts
            if b % 2 == 0:
                hs = [0, 2, 3, 6, 8, 10, 11, 14]
            else:
                hs = [0, 2] + roll(3, 4, 2) + [6, 8, 10] + roll(3, 12, 2) + [14, 15]
            hats(s, b, hs, 0.3, 1.0, 0.3)
        if full:
            s.hit("snare", b, 8, snare(0.3, 220, 0.12, 7000), 0.6)
            s.hit("snare", b, 8, clap(), 0.4)
            if b % 2 == 1:
                s.hit("snare", b, 13, snare(0.25, 220, 0.1, 7000), 0.35)
            for (st, off, d, sl) in slide_pat[b % 2]:
                s.mix.kicks.append(s.t(b, st))
                bass.append((s.t(b, st), d * s.step, roots[k] + off, sl))
            s.kick(b, 0, kick808(0.25, 50, 200, 1.5, 0.05), 0.5)
        if sec == "c":
            for st, m, d in mel[(k + 2) % 4]:
                s.hit("lead", b, st, pluck(m + 12, d * s.step, 0.6, 0.15), 0.15, 0.4)
        if b + 1 in starts and per[min(b + 1, len(per) - 1)] in ("a", "a2", "c"):
            s.mix.add("fx", s.t(b, 8), riser(s.bar / 2), 0.35)
    s.mix.add("bass", 0, bass_line(bass, s.total, "808", 2.4, 0.09, 1.2), 0.9)
    return master(s.mix, {"kick": 0.8, "snare": 0.9, "hat": 0.9, "bass": 0.9, "pad": 0.5, "lead": 1.0, "fx": 0.5},
                  sc_buses=("pad",), sc_depth=0.25, verb_ir=reverb_ir(2.2, 4500),
                  verb_send={"lead": 0.35, "pad": 0.3, "snare": 0.15}, total=s.total)


# ------------------------------------------------------------------ 6. progressive house (build 68; replaces the synthwave cut)
def harbour_lights():
    form = [("intro", 8), ("build", 8), ("drop", 16), ("break", 8), ("build2", 8), ("drop2", 16), ("outro", 8)]
    per, starts = sections(form)
    s = Song(124, len(per))
    roots = [40, 36, 43, 38]           # E, C, G, D
    chords = [[64, 67, 71], [60, 64, 67], [62, 67, 71], [62, 66, 69]]
    arp = [0, 1, 2, 3, 2, 1, 2, 3]
    hook = [[(0, 79, 3), (3, 78, 3), (6, 76, 4), (12, 74, 4)], [(0, 76, 3), (3, 74, 3), (6, 72, 6), (12, 71, 4)],
            [(0, 74, 3), (3, 76, 3), (6, 79, 4), (12, 78, 4)], [(0, 78, 6), (6, 76, 4), (10, 74, 2), (12, 73, 4)]]
    bass = []
    for b, sec in enumerate(per):
        k = b % 4
        drop = sec.startswith("drop")
        build = sec.startswith("build")
        if b in starts and b > 0:
            s.hit("fx", b, 0, crash(), 0.35)
        if sec != "break":
            for st in (0, 4, 8, 12):
                s.kick(b, st, kick_house(), 0.9)
            for st in (2, 6, 10, 14):
                s.hit("hat", b, st, hat(True, 0.18, 1.05), 0.2 if drop else 0.14, -0.2)
            hats(s, b, range(1, 16, 2), 0.08, 1.2, 0.3)
        if drop or build or sec == "outro":
            for st in (4, 12):
                s.hit("snare", b, st, clap(), 0.5)
        if build and b % 8 >= 6:
            n = 8 if b % 8 == 6 else 16
            for st in roll(n, 0, 16):
                s.hit("snare", b, st, snare(0.12, 220, 0.06), 0.2 + 0.3 * st / 16)
        tones = chords[k] + [chords[k][0] + 12]
        cut = 900 if sec in ("intro", "break", "outro") else (900 + 3000 * (b % 8) / 8 if build else 5000)
        for st in range(16):
            v = pluck(tones[arp[st % 8]] + (12 if drop and st % 4 == 2 else 0), s.step * 1.3, 0.8, 0.14)
            s.hit("chords", b, st, lp(v, cut), 0.22, 0.35 if st % 2 else -0.35)
        if drop:
            s.hit("pad", b, 0, mixin(*[supersaw(m, s.bar, 3800) for m in chords[k]]), 0.4)
            for st, m, d in hook[k]:
                s.hit("lead", b, st, lead_saw(m, d * s.step, 0.15, 5500), 0.3)
        elif sec in ("break", "intro"):
            s.hit("pad", b, 0, pad(chords[k], s.bar + 0.1, 1800), 0.5)
            if sec == "break":
                for st, m, d in hook[k]:
                    s.hit("lead", b, st, bell(m, d * s.step + 0.5), 0.35)
        if drop or build or sec == "outro":
            for st in range(0, 16, 2):
                bass.append((s.t(b, st + 1), s.step * 0.9, roots[k] + (12 if st % 4 == 2 else 0), False))
        if b + 1 in starts and per[min(b + 1, len(per) - 1)].startswith("drop"):
            s.mix.add("fx", s.t(b - 1, 0), riser(s.bar * 2, 400, 10000), 0.45)
    s.mix.add("bass", 0, bass_line(bass, s.total, "synth"), 0.85)
    return master(s.mix, {"kick": 1.0, "snare": 0.75, "hat": 0.6, "bass": 0.9, "pad": 0.6, "chords": 0.7, "lead": 0.8, "fx": 0.5},
                  sc_buses=("pad", "bass", "chords"), sc_depth=0.55, verb_ir=reverb_ir(2.4, 6500),
                  verb_send={"snare": 0.3, "lead": 0.35, "pad": 0.25, "chords": 0.2}, dly=(s.beat * 0.75, {"lead": 0.3, "chords": 0.2}), total=s.total)


def wobble(midi, dur, rate, cuts=(120, 380, 1200, 3200), drive=2.0):
    """Dubstep bass: detuned saw and square through a low-pass that an LFO opens and shuts."""
    n = int(dur * SR)
    t = np.arange(n) / SR
    f = float(mtof(midi))
    x = osc(np.full(n, f), "saw") * 0.5 + osc(np.full(n, f * 1.005), "square") * 0.4 + np.sin(2 * np.pi * f * 0.5 * t) * 0.6
    lfo = 0.5 - 0.5 * np.cos(2 * np.pi * rate * t)
    y = sweep(np.tanh(drive * x), lfo, list(cuts))
    return fade(y * adsr(n, 0.004, 0.2, 0.9, 0.03), 0.002, 0.01)


# ------------------------------------------------------------------ 7. big room electro (build 68)
def apex_drop():
    form = [("intro", 8), ("build", 8), ("drop", 16), ("break", 8), ("build2", 8), ("drop2", 16), ("outro", 4)]
    per, starts = sections(form)
    s = Song(128, len(per))
    roots = [34, 34, 30, 32]           # Bb, Bb, Gb, Ab
    lead = [[(0, 70), (2, 70), (3, 73), (6, 70), (8, 77), (10, 75), (12, 73), (14, 70)],
            [(0, 70), (2, 70), (3, 73), (6, 70), (8, 73), (10, 72), (12, 70), (14, 68)],
            [(0, 66), (2, 66), (3, 70), (6, 66), (8, 73), (10, 72), (12, 70), (14, 66)],
            [(0, 68), (2, 68), (3, 72), (6, 68), (8, 75), (10, 73), (12, 72), (14, 75)]]
    chords = [[58, 61, 65], [58, 61, 65], [54, 58, 61], [56, 60, 63]]
    bass = []
    for b, sec in enumerate(per):
        k = b % 4
        drop = sec.startswith("drop")
        build = sec.startswith("build")
        if b in starts and b > 0:
            s.hit("fx", b, 0, crash(2.6), 0.45)
        if sec in ("intro", "outro") or drop or (build and b % 8 < 4):
            for st in (0, 4, 8, 12):
                s.kick(b, st, kick_house(0.5), 1.0)
        if build and b % 8 >= 4:
            n = 4 if b % 8 == 4 else 8 if b % 8 == 5 else 16
            for st in roll(n, 0, 16):
                s.kick(b, st, kick_house(0.2), 0.45 + 0.35 * st / 16)
            for st in roll(n * 2, 0, 16):
                s.hit("snare", b, st, snare(0.1, 230, 0.05), 0.15 + 0.35 * st / 16)
        if drop or sec == "outro":
            for st in (4, 12):
                s.hit("snare", b, st, clap(), 0.7)
                s.hit("snare", b, st, snare(0.2, 200, 0.1), 0.3)
        if sec != "break":
            for st in (2, 6, 10, 14):
                s.hit("hat", b, st, hat(True, 0.15, 1.1), 0.22 if drop else 0.12, 0.2)
            if drop:
                hats(s, b, range(16), 0.1, 1.15, -0.25)
        for st, m in lead[k]:
            if drop:
                v = mixin(supersaw(m, s.step * 1.8, 6500, 7, 0.22), lead_saw(m - 12, s.step * 1.8, 0, 3000))
                s.hit("lead", b, st, v, 0.5)
            elif sec == "break" or (build and b % 8 < 4):
                v = lp(pluck(m, s.step * 1.6, 0.7, 0.16), 2500 if sec == "break" else 1200 + 2400 * (b % 4) / 4)
                s.hit("lead", b, st, v, 0.4, 0.15)
        if sec in ("intro", "break"):
            s.hit("pad", b, 0, pad(chords[k], s.bar + 0.1, 1400), 0.5)
        if drop:
            for st in (2, 6, 10, 14):
                bass.append((s.t(b, st), s.step * 1.5, roots[k] + 12, False))
        if b + 1 in starts and per[min(b + 1, len(per) - 1)].startswith("drop"):
            s.mix.add("fx", s.t(b - 3, 0), riser(s.bar * 4, 300, 11000), 0.5)
    s.mix.add("bass", 0, bass_line(bass, s.total, "synth"), 0.85)
    return master(s.mix, {"kick": 1.05, "snare": 0.8, "hat": 0.7, "bass": 0.9, "pad": 0.6, "lead": 0.9, "fx": 0.55},
                  sc_buses=("bass", "pad", "lead"), sc_depth=0.5, verb_ir=reverb_ir(2.2, 7000),
                  verb_send={"lead": 0.25, "pad": 0.3, "snare": 0.2}, dly=(s.beat * 0.75, {"lead": 0.15}), total=s.total)


# ------------------------------------------------------------------ 8. drum and bass (build 68)
def overtake():
    form = [("intro", 8), ("drop", 32), ("break", 8), ("drop2", 32), ("outro", 8)]
    per, starts = sections(form)
    s = Song(174, len(per))
    roots = [38, 34, 36, 33]           # D, Bb, C, A
    chords = [[62, 65, 69], [58, 62, 65], [60, 64, 67], [57, 61, 64]]
    mel = [[(0, 74, 6), (6, 77, 4), (10, 76, 6)], [(0, 74, 4), (4, 72, 4), (8, 70, 8)],
           [(0, 72, 6), (6, 76, 4), (10, 79, 6)], [(0, 76, 8), (8, 73, 8)]]
    bass = []
    for b, sec in enumerate(per):
        k = (b // 2) % 4
        drop = sec.startswith("drop")
        if b in starts and b > 0:
            s.hit("fx", b, 0, crash(), 0.35)
        if b % 2 == 0 and sec != "drop2":
            s.hit("pad", b, 0, pad(chords[k], s.bar * 2 + 0.1, 1600 if sec != "drop" else 2400), 0.45)
        if drop or (sec == "intro" and b >= 4):
            kp = [0, 10] if b % 2 == 0 else [0, 7, 10]
            for st in kp:
                s.kick(b, st, kick_house(0.3), 0.85)
            for st in (4, 12):
                s.hit("snare", b, st, snare(0.25, 210, 0.12, 7000), 0.8)
            s.hit("snare", b, 15 if b % 4 == 3 else 9, snare(0.08, 220, 0.04), 0.18)
            hats(s, b, range(0, 16, 2), 0.25, 1.15, 0.3)
            if b % 2:
                s.hit("hat", b, 14, hat(True, 0.2, 1.1), 0.15, -0.3)
            if drop:
                for i, st in enumerate([0, 6, 10]):
                    nxt = [6, 10, 16][i]
                    bass.append((s.t(b, st), (nxt - st) * s.step, roots[k] - 12 + (12 if (i == 2 and b % 2) else 0), i == 2))
        if sec in ("drop2", "break") and b % 2 == 0:
            for st, m, d in mel[k]:
                s.hit("lead", b, st, mixin(bell(m, d * s.step * 2 + 0.4) * 0.7, pluck(m + 12, 0.3, 0.6, 0.2) * 0.3), 0.45, 0.15)
        if sec == "drop" and b % 2 == 0 and b >= 24:
            for st, m, d in mel[k]:
                s.hit("lead", b, st, lead_saw(m, d * s.step * 2, 0.2, 3500), 0.2)
        if b + 1 in starts and per[min(b + 1, len(per) - 1)].startswith("drop"):
            s.mix.add("fx", s.t(b - 1, 0), riser(s.bar * 2, 400, 10000), 0.45)
    s.mix.add("bass", 0, bass_line(bass, s.total, "reese", glide=0.05), 0.95)
    return master(s.mix, {"kick": 1.0, "snare": 0.95, "hat": 0.65, "bass": 1.0, "pad": 0.55, "lead": 0.8, "fx": 0.5},
                  sc_buses=("pad",), sc_depth=0.3, verb_ir=reverb_ir(1.8, 6000),
                  verb_send={"snare": 0.15, "lead": 0.35, "pad": 0.2}, dly=(s.beat * 0.75, {"lead": 0.3}), total=s.total)


# ------------------------------------------------------------------ 9. future bass (build 68)
def golden_hour():
    form = [("intro", 8), ("build", 4), ("drop", 16), ("break", 8), ("build2", 4), ("drop2", 16), ("break2", 8), ("build3", 4),
            ("drop3", 16), ("outro", 4)]
    per, starts = sections(form)
    s = Song(150, len(per))
    chords = [[62, 66, 69, 73], [59, 62, 66, 69], [55, 59, 62, 66], [57, 61, 64, 68]]   # Dmaj7 Bm7 Gmaj7 A
    roots = [38, 35, 31, 33]
    chop = [0, 3, 6, 8, 10, 12, 14]
    vox = [[(0, 78), (3, 76), (6, 73), (10, 76)], [(0, 74), (3, 73), (6, 71), (10, 73)],
           [(0, 71), (3, 74), (6, 78), (10, 76)], [(0, 76), (4, 73), (8, 69), (12, 71)]]
    bass = []
    for b, sec in enumerate(per):
        k = b % 4
        drop = sec.startswith("drop")
        build = sec.startswith("build")
        if b in starts and b > 0:
            s.hit("fx", b, 0, crash(), 0.35)
        if drop:
            s.kick(b, 0, kick808(0.4, 48, 220, 2.0, 0.12), 0.8)
            s.kick(b, 10 if b % 2 else 6, kick808(0.4, 48, 220, 2.0, 0.12), 0.6)
            s.hit("snare", b, 8, clap(), 0.75)
            s.hit("snare", b, 8, snare(0.3, 190, 0.15), 0.45)
            hats(s, b, [0, 2, 4, 6, 8, 10, 12, 14] if b % 4 != 3 else [0, 2, 4, 6, 8] + roll(6, 10, 2) + roll(8, 12, 4), 0.25, 1.1)
            for st in chop:
                v = mixin(*[supersaw(m + 12, s.step * 1.7, 5200, 7, 0.25, spread=1.0) for m in chords[k]])
                s.hit("chords", b, st, v, 0.4)
            for st, m in vox[k]:
                s.hit("lead", b, st, mixin(fm(m, s.step * 3, 2.0, 1.2, 0.2, 0.5) * 0.5, pluck(m, s.step * 3, 0.8, 0.2) * 0.5), 0.45)
            bass.append((s.t(b, 0), s.bar * 0.95, roots[k], False))
        elif build:
            n = [4, 8, 16, 16][b % 4]
            for st in roll(n, 0, 16):
                s.hit("snare", b, st, snare(0.12, 230, 0.06), 0.2 + 0.4 * st / 16)
            s.hit("chords", b, 0, lp(mixin(*[supersaw(m, s.bar, 4000) for m in chords[k]]), 800 + 900 * (b % 4)), 0.35)
        else:
            s.hit("pad", b, 0, pad(chords[k], s.bar + 0.1, 1500), 0.5)
            if sec != "outro":
                for st, m in vox[k]:
                    s.hit("lead", b, st, bell(m, s.step * 4), 0.35, 0.2)
            if sec == "break" or (sec == "intro" and b >= 4):
                hats(s, b, range(0, 16, 4), 0.15)
                s.hit("snare", b, 8, rim(), 0.2)
        if b + 1 in starts and per[min(b + 1, len(per) - 1)].startswith("drop"):
            s.mix.add("fx", s.t(b, 0), riser(s.bar, 500, 11000), 0.5)
    s.mix.add("bass", 0, bass_line(bass, s.total, "808", 1.6, 0.06, 1.0), 0.8)
    return master(s.mix, {"kick": 1.0, "snare": 0.85, "hat": 0.6, "bass": 0.9, "pad": 0.55, "chords": 0.8, "lead": 0.75, "fx": 0.5},
                  sc_buses=("chords", "pad", "bass"), sc_depth=0.7, verb_ir=reverb_ir(2.6, 7000),
                  verb_send={"snare": 0.3, "lead": 0.35, "chords": 0.2, "pad": 0.3}, dly=(s.beat * 0.5, {"lead": 0.3}), total=s.total)


# ------------------------------------------------------------------ 10. dubstep (build 68)
def redline():
    form = [("intro", 8), ("build", 4), ("drop", 16), ("break", 8), ("build2", 4), ("drop2", 16), ("outro", 4)]
    per, starts = sections(form)
    s = Song(140, len(per))
    roots = [29, 29, 32, 27]           # F, F, Ab, Eb (an octave down, wobble range)
    chords = [[53, 56, 60], [53, 56, 60], [56, 60, 63], [51, 55, 58]]
    rates = [[(0, 4, 2), (4, 4, 4), (8, 2, 8), (10, 2, 8), (12, 4, 3)], [(0, 6, 2), (6, 2, 6), (8, 8, 4)],
             [(0, 4, 4), (4, 4, 2), (8, 4, 6), (12, 4, 8)], [(0, 2, 8), (2, 2, 8), (4, 4, 3), (8, 8, 2)]]
    bell_line = [[(0, 72), (4, 68), (8, 67), (12, 65)], [(0, 72), (4, 75), (8, 72), (12, 68)],
                 [(0, 68), (4, 72), (8, 75), (12, 74)], [(0, 70), (4, 67), (8, 63), (12, 67)]]
    for b, sec in enumerate(per):
        k = b % 4
        drop = sec.startswith("drop")
        build = sec.startswith("build")
        if b in starts and b > 0:
            s.hit("fx", b, 0, crash(2.6), 0.4)
        if drop:
            s.kick(b, 0, kick_house(0.4), 1.0)
            if b % 2:
                s.kick(b, 10, kick_house(0.4), 0.8)
            s.hit("snare", b, 8, snare(0.35, 185, 0.18, 7000), 0.95)
            s.hit("snare", b, 8, clap(), 0.4)
            hats(s, b, range(0, 16, 2), 0.2, 1.1)
            for st, d, r in rates[k]:
                rr = r * (2 if sec == "drop2" and k == 3 else 1)
                s.hit("bass", b, st, wobble(roots[k] + (12 if (st >= 8 and b % 2) else 0), d * s.step, rr / s.bar), 0.55)
        elif build:
            n = [4, 8, 16, 32][b % 4]
            for st in roll(n, 0, 16):
                s.hit("snare", b, st, snare(0.1, 230, 0.05), 0.2 + 0.45 * st / 16)
        else:
            s.hit("pad", b, 0, pad(chords[k], s.bar + 0.1, 1300), 0.5)
            if sec in ("break", "intro") and b % 8 >= 2:
                for st, m in bell_line[k]:
                    s.hit("lead", b, st, bell(m, s.step * 4 + 0.3), 0.4, -0.15)
                hats(s, b, range(0, 16, 4), 0.12)
        if drop and b % 8 >= 4:
            for st, m in bell_line[k]:
                s.hit("lead", b, st, bell(m + 12, s.step * 3), 0.2, 0.2)
        if b + 1 in starts and per[min(b + 1, len(per) - 1)].startswith("drop"):
            s.mix.add("fx", s.t(b, 0), riser(s.bar, 400, 11000), 0.5)
    return master(s.mix, {"kick": 1.0, "snare": 0.9, "hat": 0.6, "bass": 0.95, "pad": 0.55, "lead": 0.7, "fx": 0.5},
                  sc_buses=("pad",), sc_depth=0.4, verb_ir=reverb_ir(2.0, 6000),
                  verb_send={"snare": 0.25, "lead": 0.35, "pad": 0.25}, total=s.total)


# ------------------------------------------------------------------ 11. west coast g-funk (build 68)
def sunset_cruise():
    form = [("intro", 4), ("a", 16), ("b", 8), ("a2", 16), ("outro", 4)]
    per, starts = sections(form)
    s = Song(94, len(per), swing=0.18)
    roots = [41, 46, 43, 36]           # F, Bb, G, C
    chords = [[53, 57, 60, 64], [58, 62, 65, 69], [55, 58, 62, 65], [48, 52, 55, 58]]   # Fmaj7 Bbmaj7 Gm7 C7
    whistle = [[(0, 72, 4), (4, 69, 2), (6, 72, 2), (8, 74, 6)], [(0, 77, 4), (4, 74, 4), (8, 72, 8)],
               [(0, 70, 3), (3, 72, 3), (6, 74, 4), (10, 77, 6)], [(0, 76, 4), (4, 72, 4), (8, 70, 4), (12, 67, 4)]]
    bass = []
    for b, sec in enumerate(per):
        k = b % 4
        drums = sec in ("a", "a2", "b")
        s.hit("chords", b, 0, mixin(*[epiano(m, s.bar * 0.55) for m in chords[k]]) / 4 * 1.7, 0.6)
        s.hit("chords", b, 10, mixin(*[epiano(m, s.step * 4) for m in chords[k]]) / 4 * 1.7, 0.4)
        if drums:
            for st in ([0, 6, 10] if b % 2 == 0 else [0, 3, 8, 11]):
                s.kick(b, st, kick_boom(), 0.9)
            for st in (4, 12):
                s.hit("snare", b, st, clap(), 0.65)
                s.hit("snare", b, st, snare(0.25, 200, 0.12, 5000), 0.4)
            hats(s, b, range(0, 16, 2), 0.25, 1.0, 0.3)
            s.hit("hat", b, 7, hat(True, 0.25, 1.0), 0.15, -0.3)
            bl = [(0, 5, 0), (6, 2, 12), (8, 4, 7), (12, 4, 10)]
            for st, d, off in bl:
                bass.append((s.t(b, st), d * s.step, roots[k] - 12 + off, off == 12))
        if sec in ("a2", "b", "outro") or (sec == "a" and b % 8 >= 4):
            for st, m, d in whistle[k]:
                v = lead_saw(m + 12, d * s.step + 0.1, 0.35, 2200, glide_from=m + 11)
                s.hit("lead", b, st, lp(v, 2600), 0.3, 0.1)
        if sec == "b":
            s.hit("pad", b, 0, pad(chords[k][1:], s.bar + 0.1, 1700), 0.3)
    s.mix.add("bass", 0, bass_line(bass, s.total, "synth", glide=0.05), 0.85)
    return master(s.mix, {"kick": 1.0, "snare": 0.85, "hat": 0.55, "bass": 1.0, "chords": 0.7, "lead": 0.75, "pad": 0.5},
                  sc_buses=(), verb_ir=reverb_ir(1.4, 5000), verb_send={"chords": 0.2, "lead": 0.35, "snare": 0.15},
                  dly=(s.beat * 0.75, {"lead": 0.2}), total=s.total)


# ------------------------------------------------------------------ 12. hard trap (build 68)
def pit_lane():
    form = [("intro", 8), ("drop", 16), ("break", 8), ("drop2", 16), ("drop3", 16), ("outro", 8)]
    per, starts = sections(form)
    s = Song(150, len(per))
    roots = [33, 33, 36, 32]           # A, A, C, G#
    choir = [[57, 60, 64], [57, 60, 64], [60, 64, 67], [56, 59, 64]]
    riff = [[(0, 69), (3, 72), (6, 71), (8, 69), (11, 68), (14, 64)], [(0, 69), (3, 72), (6, 76), (8, 74), (11, 72), (14, 71)],
            [(0, 72), (3, 76), (6, 74), (8, 72), (11, 71), (14, 67)], [(0, 68), (3, 71), (6, 74), (8, 71), (11, 68), (14, 64)]]
    bass = []
    for b, sec in enumerate(per):
        k = b % 4
        drop = sec.startswith("drop")
        if b in starts and b > 0:
            s.hit("fx", b, 0, crash(), 0.35)
        s.hit("pad", b, 0, pad(choir[k], s.bar + 0.1, 1200 if not drop else 1900), 0.45)
        for st, m in riff[k]:
            v = mixin(fm(m, s.step * 3, 3.0, 3.0, 0.15, 0.4) * 0.5, pluck(m - 12, s.step * 3, 0.5, 0.2) * 0.4)
            if sec in ("intro", "break"):
                v = lp(v, 1800)
            s.hit("lead", b, st, v, 0.5, 0.15 if st % 2 else -0.15)
        if drop or (sec == "intro" and b >= 6):
            s.hit("snare", b, 8, clap(), 0.8)
            s.hit("snare", b, 8, snare(0.22, 210, 0.1, 6500), 0.4)
            pattern = [[0, 2, 4, 6, 8, 10, 12, 14], [0, 2] + roll(3, 4, 2) + [6, 8, 10] + roll(4, 12, 2) + [14],
                       [0, 2, 4, 6] + roll(6, 8, 4) + [12, 14], [0, 2, 4] + roll(3, 6, 2) + [8, 10] + roll(8, 12, 4)]
            hats(s, b, pattern[k], 0.3, 1.15)
            if drop:
                kp = [0, 7, 10] if b % 2 == 0 else [0, 3, 10, 13]
                for st in kp:
                    s.kick(b, st, kick808(0.3, 50, 230, 2.2, 0.06), 0.6)
                for i, st in enumerate(kp):
                    nxt = kp[i + 1] if i + 1 < len(kp) else 16
                    bass.append((s.t(b, st), (nxt - st) * s.step, roots[k] + (12 if st == 13 else 0) + (7 if (st == 10 and b % 4 == 2) else 0),
                                 st in (10, 13)))
        if b + 1 in starts and per[min(b + 1, len(per) - 1)].startswith("drop"):
            s.mix.add("fx", s.t(b, 8), riser(s.bar * 0.5, 600, 10000), 0.45)
    s.mix.add("bass", 0, bass_line(bass, s.total, "808", 2.6, 0.06, 1.1), 0.9)
    return master(s.mix, {"kick": 1.0, "snare": 0.9, "hat": 0.8, "bass": 1.0, "pad": 0.5, "lead": 0.8, "fx": 0.55},
                  sc_buses=("pad",), sc_depth=0.3, verb_ir=reverb_ir(2.2, 5000),
                  verb_send={"lead": 0.3, "pad": 0.3, "snare": 0.15}, dly=(s.beat * 0.75, {"lead": 0.2}), total=s.total)


TRACKS = {
    "night_shift": night_shift,
    "riviera_rush": riviera_rush,
    "boulevard": boulevard,
    "neon_drift": neon_drift,
    "corniche": corniche,
    "harbour_lights": harbour_lights,
    "apex_drop": apex_drop,
    "overtake": overtake,
    "golden_hour": golden_hour,
    "redline": redline,
    "sunset_cruise": sunset_cruise,
    "pit_lane": pit_lane,
}

if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    names = sys.argv[1:] or list(TRACKS)
    for n in names:
        x = TRACKS[n]()
        path = os.path.join(OUT, n + ".ogg")
        write_ogg(path, x)
        print("%s  %.1f s  peak %.2f  rms %.1f dB  %d KB" % (n, x.shape[1] / SR, np.max(np.abs(x)),
              20 * np.log10(np.sqrt(np.mean(x ** 2)) + 1e-9), os.path.getsize(path) // 1024))
