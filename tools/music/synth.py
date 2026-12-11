"""A small music synthesiser for Apex GT's soundtrack (build 20).

Everything here is generated from code: oscillators, drums, filters, reverb and a master
bus. No samples or outside recordings are used, so the tracks are original works of the game.
"""
import numpy as np
import scipy.signal as ss

SR = 44100
rng = np.random.default_rng(20)


def mtof(m):
    return 440.0 * 2.0 ** ((np.asarray(m, dtype=float) - 69.0) / 12.0)


def tt(dur):
    return np.arange(max(1, int(dur * SR))) / SR


def _sos(kind, fc, order=2):
    if isinstance(fc, (list, tuple)):
        w = [min(max(f / (SR / 2), 1e-4), 0.999) for f in fc]
    else:
        w = min(max(fc / (SR / 2), 1e-4), 0.999)
    return ss.butter(order, w, kind, output="sos")


def lp(x, fc, order=2):
    return ss.sosfilt(_sos("low", fc, order), x, axis=-1)


def hp(x, fc, order=2):
    return ss.sosfilt(_sos("high", fc, order), x, axis=-1)


def bp(x, lo, hi, order=2):
    return ss.sosfilt(_sos("band", [lo, hi], order), x, axis=-1)


def fade(x, a=0.002, r=0.006):
    n = x.shape[-1]
    na, nr = min(n, int(a * SR)), min(n, int(r * SR))
    if na > 0:
        x[..., :na] *= np.linspace(0, 1, na)
    if nr > 0:
        x[..., n - nr:] *= np.linspace(1, 0, nr)
    return x


def sweep(x, env, cuts):
    """Low-pass with a moving cutoff: the signal through a few fixed cutoffs, blended by env 0..1."""
    ys = [lp(x, c) for c in cuts]
    pos = np.clip(env, 0, 1) * (len(cuts) - 1)
    out = np.zeros_like(x)
    for i in range(len(cuts) - 1):
        w = np.clip(1.0 - np.abs(pos - i), 0, 1)
        out += ys[i] * w
    w = np.clip(1.0 - np.abs(pos - (len(cuts) - 1)), 0, 1)
    out += ys[-1] * w
    return out


def _blep(ph, dt):
    y = np.zeros_like(ph)
    m = ph < dt
    x = ph[m] / dt[m]
    y[m] = x + x - x * x - 1.0
    m2 = ph > 1.0 - dt
    x = (ph[m2] - 1.0) / dt[m2]
    y[m2] = x * x + x + x + 1.0
    return y


def osc(freq, kind="saw", phase0=0.0):
    """Band-limited oscillator; freq is a number or an array per sample."""
    freq = np.asarray(freq, dtype=float)
    dt = freq / SR
    ph = (phase0 + np.cumsum(dt)) % 1.0
    if kind == "sine":
        return np.sin(2 * np.pi * ph)
    if kind == "tri":
        return 2.0 * np.abs(2.0 * ph - 1.0) - 1.0
    saw = 2.0 * ph - 1.0 - _blep(ph, dt)
    if kind == "saw":
        return saw
    ph2 = (ph + 0.5) % 1.0
    saw2 = 2.0 * ph2 - 1.0 - _blep(ph2, dt)
    return 0.5 * (saw - saw2)  # square


def adsr(n, a=0.005, d=0.1, s=0.7, r=0.08, hold=None):
    """Envelope of n samples: attack, decay to sustain, held, then release over the last r seconds."""
    t = np.arange(n) / SR
    hold = (n / SR - r) if hold is None else hold
    e = np.where(t < a, t / max(a, 1e-6), s + (1 - s) * np.exp(-(t - a) / max(d, 1e-6)))
    rel = t > hold
    if rel.any():
        e[rel] = e[rel] * np.clip(1.0 - (t[rel] - hold) / max(r, 1e-6), 0, 1)
    return e


def pan2(x, pan=0.0):
    a = (pan + 1.0) * np.pi / 4.0
    return np.vstack([x * np.cos(a), x * np.sin(a)]) * 1.4142


# ------------------------------------------------------------------ drums
def kick808(dur=0.9, f=46.0, hi=200.0, drive=1.8, decay=0.32):
    t = tt(dur)
    fr = f + (hi - f) * np.exp(-t / 0.03)
    x = np.sin(2 * np.pi * np.cumsum(fr) / SR) * np.exp(-t / decay)
    x = np.tanh(drive * x) / np.tanh(drive)
    click = hp(rng.standard_normal(len(t)) * np.exp(-t / 0.002), 1500) * 0.25
    return fade(x + click, 0.0005, 0.01)


def kick_house(dur=0.45):
    t = tt(dur)
    fr = 52 + 160 * np.exp(-t / 0.025)
    x = np.sin(2 * np.pi * np.cumsum(fr) / SR) * np.exp(-t / 0.16)
    x = np.tanh(2.2 * x) / np.tanh(2.2)
    click = hp(rng.standard_normal(len(t)) * np.exp(-t / 0.0015), 3000) * 0.35
    return fade(x + click, 0.0005, 0.01)


def kick_boom(dur=0.5):
    t = tt(dur)
    fr = 58 + 110 * np.exp(-t / 0.02)
    x = np.sin(2 * np.pi * np.cumsum(fr) / SR) * np.exp(-t / 0.2)
    x = lp(np.tanh(1.6 * x), 900)
    return fade(x * 1.2, 0.0005, 0.01)


def snare(dur=0.32, tone=190.0, snap=0.16, bright=5000):
    t = tt(dur)
    body = np.sin(2 * np.pi * tone * t + 2 * np.exp(-t / 0.01)) * np.exp(-t / 0.06)
    n = bp(rng.standard_normal(len(t)), 1200, min(bright * 2, 16000)) * np.exp(-t / snap)
    return fade(0.55 * body + 0.9 * n, 0.0005, 0.01)


def clap(dur=0.35):
    t = tt(dur)
    n = bp(rng.standard_normal(len(t)), 900, 7000)
    e = np.zeros(len(t))
    for k, off in enumerate([0.0, 0.011, 0.022]):
        m = t >= off
        e[m] += np.exp(-(t[m] - off) / 0.006) * (0.8 if k < 2 else 1.0)
    m = t >= 0.03
    e[m] += np.exp(-(t[m] - 0.03) / 0.12) * 0.6
    return fade(n * e * 1.2, 0.0005, 0.01)


_hat_cache = {}


def hat(open_=False, dur=None, tone=1.0):
    key = (open_, dur, tone)
    if key in _hat_cache:
        return _hat_cache[key]
    dur = dur or (0.38 if open_ else 0.07)
    t = tt(dur)
    metal = sum(osc(np.full(len(t), f * tone), "square") for f in [205.3, 304.4, 369.6, 522.7, 540.0, 800.0])
    x = hp(metal * 0.25 + rng.standard_normal(len(t)) * 0.6, 7000, 4)
    x *= np.exp(-t / (0.11 if open_ else 0.018))
    x = fade(x, 0.0003, 0.008)
    _hat_cache[key] = x
    return x


def rim(dur=0.08):
    t = tt(dur)
    x = osc(np.full(len(t), 820.0), "square") * 0.5 + bp(rng.standard_normal(len(t)), 1500, 5000)
    return fade(x * np.exp(-t / 0.012), 0.0003, 0.005)


def crash(dur=2.2):
    t = tt(dur)
    metal = sum(osc(np.full(len(t), f), "square") for f in [311.0, 452.0, 588.0, 707.0, 1021.0])
    x = hp(metal * 0.15 + rng.standard_normal(len(t)), 4000, 2)
    return fade(x * np.exp(-t / 0.6) * 0.5, 0.0005, 0.05)


def cowbell(midi=None, dur=0.32):
    """Pitched cowbell (two detuned squares through a band-pass), the phonk lead."""
    t = tt(dur)
    f1 = 587.0 if midi is None else float(mtof(midi))
    f2 = f1 * 1.482
    x = osc(np.full(len(t), f1), "square") + 0.8 * osc(np.full(len(t), f2), "square")
    x = bp(x, f1 * 0.8, min(f2 * 3.5, 15000))
    e = np.exp(-t / 0.05) * 0.6 + np.exp(-t / 0.22) * 0.4
    return fade(x * e, 0.0008, 0.01)


def riser(dur, lo=300, hi=9000):
    t = tt(dur)
    n = rng.standard_normal(len(t))
    env = (t / dur) ** 2
    x = sweep(n, t / dur, [lo, lo * 3, hi * 0.4, hi]) * env
    return hp(x, 200) * 0.5


def downlifter(dur=1.5):
    t = tt(dur)
    n = rng.standard_normal(len(t))
    x = sweep(n, 1 - t / dur, [200, 800, 3000, 9000]) * np.exp(-t / (dur * 0.4))
    return hp(x, 150) * 0.5


def crackle(dur):
    """Record crackle for the boom-bap track."""
    n = int(dur * SR)
    x = np.zeros(n)
    idx = rng.integers(0, n, int(dur * 28))
    x[idx] = rng.uniform(-1, 1, len(idx)) * rng.uniform(0.2, 1.0, len(idx))
    x = bp(x, 1200, 9000) * 0.9
    hiss = hp(rng.standard_normal(n), 5000) * 0.004
    return x + hiss


# ------------------------------------------------------------------ tonal voices
def supersaw(midi, dur, cutoff=3500, voices=7, detune=0.18, env=None, spread=0.8):
    n = int(dur * SR)
    out = np.zeros((2, n))
    for v in range(voices):
        k = (v - (voices - 1) / 2) / ((voices - 1) / 2)
        f = mtof(midi + detune * k)
        x = osc(np.full(n, float(f)), "saw", rng.random())
        out += pan2(x, k * spread)
    out = lp(out / voices, cutoff)
    e = env if env is not None else adsr(n, 0.01, 0.3, 0.8, 0.12)
    return fade(out * e, 0.003, 0.01)


def pluck(midi, dur, bright=1.0, decay=0.25):
    n = int(dur * SR)
    f = float(mtof(midi))
    x = osc(np.full(n, f), "saw") * 0.7 + osc(np.full(n, f * 2.003), "square") * 0.3
    t = np.arange(n) / SR
    fenv = np.exp(-t / (decay * 0.5))
    y = sweep(x, fenv * bright, [f * 1.5, f * 4, min(f * 10, 12000), 14000])
    return fade(y * np.exp(-t / decay), 0.001, 0.01)


def fm(midi, dur, ratio=1.0, index=2.0, idecay=0.3, decay=0.8, attack=0.002):
    n = int(dur * SR)
    t = np.arange(n) / SR
    fc = float(mtof(midi))
    I = index * np.exp(-t / idecay)
    x = np.sin(2 * np.pi * fc * t + I * np.sin(2 * np.pi * fc * ratio * t))
    e = np.minimum(t / attack, 1.0) * np.exp(-t / decay)
    return fade(x * e, attack, 0.02)


def epiano(midi, dur):
    a = fm(midi, dur, ratio=1.0, index=1.6, idecay=0.25, decay=1.1)
    b = fm(midi, dur, ratio=14.0, index=0.8, idecay=0.02, decay=0.3) * 0.25
    return (a + b) * 0.6


def bell(midi, dur):
    return fm(midi, dur, ratio=3.5, index=2.4, idecay=0.35, decay=0.9) * 0.6 + fm(midi + 12, dur, 1.0, 0.5, 0.1, 0.5) * 0.15


def lead_saw(midi, dur, vib=0.0, cutoff=5000, glide_from=None):
    n = int(dur * SR)
    t = np.arange(n) / SR
    m = np.full(n, float(midi))
    if glide_from is not None:
        m = midi + (glide_from - midi) * np.exp(-t / 0.04)
    m = m + vib * np.sin(2 * np.pi * 5.5 * t) * np.clip((t - 0.15) / 0.2, 0, 1)
    f = mtof(m)
    x = osc(f, "saw") * 0.5 + osc(f * 1.004, "saw") * 0.5
    x = lp(x, cutoff)
    return fade(x * adsr(n, 0.01, 0.2, 0.75, 0.08), 0.004, 0.01)


def pad(midis, dur, cutoff=1800):
    n = int(dur * SR)
    e = adsr(n, min(0.4, dur * 0.3), 0.5, 0.85, min(0.6, dur * 0.3))
    out = np.zeros((2, n))
    for m in midis:
        out += supersaw(m, dur, cutoff, voices=5, detune=0.12, env=e, spread=0.9)
    return out / max(1, len(midis)) * 1.2


def bass_line(events, total, kind="808", drive=2.0, glide=0.06, decay=0.55):
    """Continuous bass voice for a whole track: events are (start s, dur s, midi, slide?).
    A slide glides in from the previous note, the 808 trick of drill and trap."""
    n = int(total * SR) + SR
    fr = np.zeros(n)
    amp = np.zeros(n)
    prev = None
    for (st, du, m, slide) in events:
        i0 = int(st * SR)
        i1 = min(n, i0 + int(du * SR))
        if i1 <= i0:
            continue
        t = np.arange(i1 - i0) / SR
        target = float(mtof(m))
        if slide and prev is not None:
            f = target + (prev - target) * np.exp(-t / glide)
        else:
            f = np.full(len(t), target)
        fr[i0:i1] = f
        if kind == "808":
            e = np.exp(-t / decay) * 0.85 + 0.15
            e = np.minimum(e, 1.0) * np.minimum(t / 0.003, 1.0)
            if not slide:
                pass
        else:
            e = np.minimum(t / 0.004, 1.0) * (0.6 + 0.4 * np.exp(-t / 0.12))
        rel = int(0.012 * SR)
        if len(e) > rel:
            e[-rel:] *= np.linspace(1, 0, rel)
        amp[i0:i1] = np.maximum(amp[i0:i1], e)
        prev = target
    fr[fr == 0] = 50.0
    ph = np.cumsum(fr) / SR
    if kind == "808":
        x = np.sin(2 * np.pi * ph)
        x = np.tanh(drive * x * amp) / np.tanh(drive)
        x = x + 0.12 * np.sin(4 * np.pi * ph) * amp
        x = lp(x, 3500)
    elif kind == "reese":
        x = osc(fr, "saw") * 0.5 + osc(fr * 1.007, "saw") * 0.5
        x = lp(np.tanh(1.5 * x), 700) * amp
    else:  # plain synth bass
        x = osc(fr, "saw") * 0.6 + np.sin(2 * np.pi * ph) * 0.7
        x = lp(x, 500) * amp
    return x[: int(total * SR)]


# ------------------------------------------------------------------ mixing
class Mix:
    def __init__(self, seconds):
        self.n = int(seconds * SR) + SR * 3
        self.bus = {}
        self.kicks = []

    def get(self, name):
        if name not in self.bus:
            self.bus[name] = np.zeros((2, self.n))
        return self.bus[name]

    def add(self, name, t, sig, gain=1.0, pan=0.0):
        b = self.get(name)
        i = int(round(t * SR))
        if i >= self.n or i < 0:
            return
        s = sig if sig.ndim == 2 else pan2(sig, pan)
        m = min(s.shape[1], self.n - i)
        b[:, i:i + m] += s[:, :m] * gain


def reverb_ir(decay=1.6, bright=6000, pre=0.015):
    n = int(decay * SR)
    t = np.arange(n) / SR
    ir = rng.standard_normal((2, n)) * np.exp(-t * 6.9 / decay)
    ir = lp(ir, bright)
    ir[:, : int(pre * SR)] = 0
    return ir / np.sqrt(np.sum(ir ** 2) / 2) * 0.5


def convolve(x, ir):
    return np.vstack([ss.fftconvolve(x[c], ir[c])[: x.shape[1]] for c in range(2)])


def delay(x, beat, fb=0.38, taps=5, wet=0.35):
    out = np.zeros_like(x)
    d = int(beat * SR)
    for k in range(1, taps + 1):
        g = wet * fb ** (k - 1)
        src = x if k % 2 else x[::-1]  # ping-pong: swap sides every repeat
        sh = d * k
        if sh >= x.shape[1]:
            break
        out[:, sh:] += src[:, : x.shape[1] - sh] * g
    return lp(out, 5000)


def sidechain(n, kicks, depth=0.6, rel=0.16):
    env = np.ones(n)
    for k in kicks:
        i = int(k * SR)
        if i >= n:
            continue
        m = min(n - i, int(rel * 4 * SR))
        t = np.arange(m) / SR
        env[i:i + m] = np.minimum(env[i:i + m], 1.0 - depth * np.exp(-t / rel) * np.minimum(t / 0.004 + 0.3, 1.0))
    return env


def tame_lows(x, limit_db=12.0):
    """Low shelf: pull the 63 Hz octave down to at most limit_db over the 1 kHz octave, so phones keep the mids."""
    m = x.mean(0)
    S = np.abs(np.fft.rfft(m)) ** 2
    fr = np.fft.rfftfreq(len(m), 1 / SR)
    lo = S[(fr >= 44) & (fr < 89)].sum()
    mid = S[(fr >= 707) & (fr < 1414)].sum() + 1e-9
    over = 10 * np.log10(lo / mid + 1e-12) - limit_db
    if over <= 0:
        return x
    g = 10 ** (-over / 20)
    return x - (1.0 - g) * lp(x, 140, 2)


def master(mix, gains, sc_buses=(), sc_depth=0.55, verb_ir=None, verb_send=None, dly=None, total=None):
    n = mix.n
    out = np.zeros((2, n))
    sc = sidechain(n, mix.kicks, sc_depth) if mix.kicks else np.ones(n)
    for name, b in mix.bus.items():
        g = gains.get(name, 1.0)
        x = b * g
        if name in sc_buses:
            x = x * sc
        out += x
    if verb_ir is not None and verb_send:
        send = sum(mix.bus[k] * v * gains.get(k, 1.0) for k, v in verb_send.items() if k in mix.bus)
        out += hp(convolve(send, verb_ir), 180)
    if dly:
        beat, sends = dly
        send = sum(mix.bus[k] * v * gains.get(k, 1.0) for k, v in sends.items() if k in mix.bus)
        out += delay(send * sc, beat)
    out = hp(out, 28)
    out = tame_lows(out)
    if total:
        out = out[:, : int(total * SR)]
    # loudness, then a soft limiter
    rms = np.sqrt(np.mean(out ** 2)) + 1e-9
    out *= 10 ** (-15.0 / 20) / rms
    a = np.abs(out)
    k = 0.72
    over = a > k
    out[over] = np.sign(out[over]) * (k + (1 - k) * np.tanh((a[over] - k) / (1 - k)))
    peak = np.max(np.abs(out))
    if peak > 0.85:  # headroom so the Vorbis encode can't overshoot past full scale
        out *= 0.85 / peak
    fade(out, 0.01, 1.5)
    return out


def write_ogg(path, x, quality=3):
    import subprocess, tempfile, os
    from scipy.io import wavfile
    tmp = tempfile.NamedTemporaryFile(suffix=".wav", delete=False).name
    wavfile.write(tmp, SR, (np.clip(x.T, -1, 1) * 32767).astype(np.int16))
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", tmp, "-c:a", "libvorbis", "-q:a", str(quality), path], check=True)
    os.remove(tmp)
