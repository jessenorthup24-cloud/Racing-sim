"""Traffic sounds for Freeway Loop (build 151): car horns, a truck air horn, a pass-by whoosh.
Synthesised so nothing is borrowed.  python3 tools/gen_traffic_sfx.py"""
import numpy as np, wave, os
SR = 44100
OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "assets", "sfx", "traffic")

def save(name, x):
    x = x / max(1e-6, np.abs(x).max()) * 0.85
    d = (x * 32767).astype(np.int16)
    with wave.open(os.path.join(OUT, name), "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR); w.writeframes(d.tobytes())

def lowpass(x, a):
    y = np.zeros_like(x); s = 0.0
    for i in range(len(x)):
        s += a * (x[i] - s); y[i] = s
    return y

def horn(dur, f1, f2, bright=0.6, seed=0):
    rng = np.random.default_rng(seed)
    t = np.arange(int(dur * SR)) / SR
    env = np.minimum(1, t / 0.015) * np.minimum(1, (dur - t) / 0.05)
    vib = 1 + 0.003 * np.sin(2 * np.pi * 6 * t)
    x = np.zeros_like(t)
    for f in (f1, f2):
        ph = 2 * np.pi * f * np.cumsum(vib) / SR
        # a buzzy reed: square-ish with soft corners
        x += np.tanh(3.0 * np.sin(ph)) + bright * 0.4 * np.sin(2 * ph) + 0.2 * np.sin(3 * ph)
    x += rng.normal(0, 0.03, len(t))
    x = lowpass(x, 0.35)
    return x * env

save("horn_car_1.wav", horn(0.42, 420, 520, seed=1))
save("horn_car_2.wav", np.concatenate([horn(0.16, 410, 505, seed=2), np.zeros(int(0.07 * SR)), horn(0.32, 410, 505, seed=3)]))
save("horn_car_3.wav", horn(0.9, 350, 440, 0.8, seed=4))

def airhorn(dur, seed=5):
    rng = np.random.default_rng(seed)
    t = np.arange(int(dur * SR)) / SR
    env = np.minimum(1, t / 0.06) * np.minimum(1, (dur - t) / 0.12)
    x = np.zeros_like(t)
    for f, a in ((185, 1.0), (233, 0.8), (277, 0.7)):
        ph = 2 * np.pi * f * t * (1 + 0.004 * np.sin(2 * np.pi * 4 * t))
        x += a * (np.sign(np.sin(ph)) * 0.6 + np.sin(ph) * 0.4 + 0.3 * np.sin(2 * ph))
    x += rng.normal(0, 0.05, len(t))
    x = lowpass(x, 0.25)
    return x * env

save("horn_truck.wav", airhorn(1.25))

def whoosh(dur=1.1, seed=6):
    rng = np.random.default_rng(seed)
    n = int(dur * SR)
    t = np.arange(n) / SR
    noise = rng.normal(0, 1, n)
    # a band of road and wind noise that swells and sweeps down as it goes past
    env = np.exp(-((t - dur * 0.42) / (dur * 0.17)) ** 2)
    a = 0.02 + 0.2 * np.exp(-((t - dur * 0.42) / (dur * 0.25)) ** 2)
    x = lowpass(noise, 0.18) - lowpass(noise, 0.02)
    x2 = np.zeros(n); s = 0.0
    for i in range(n):
        s += a[i] * (x[i] - s); x2[i] = s
    return x2 * env

save("passby_1.wav", whoosh(1.0, 6))
save("passby_2.wav", whoosh(1.3, 7))
print(sorted(os.listdir(OUT)))

# ---- police (build 151 chase): a wail that loops cleanly, and the short chirp as the lights go on
def siren_wail(cycle=3.6, cycles=2, lo=640.0, hi=1360.0):
    n = int(cycle * cycles * SR)
    t = np.arange(n) / SR
    ph_c = (t % cycle) / cycle
    # rise for 45% of the cycle, fall for the rest, eased
    k = np.where(ph_c < 0.45, np.sin(ph_c / 0.45 * np.pi / 2), np.cos((ph_c - 0.45) / 0.55 * np.pi / 2))
    f = lo + (hi - lo) * k
    ph = 2 * np.pi * np.cumsum(f) / SR
    x = np.sin(ph) + 0.35 * np.sin(2 * ph) + 0.12 * np.sin(3 * ph)
    x = np.tanh(1.6 * x)
    return lowpass(x, 0.5)

def siren_chirp():
    parts = []
    for f0, f1, d in ((700, 1500, 0.09), (1500, 900, 0.07), (800, 1600, 0.12)):
        t = np.arange(int(d * SR)) / SR
        f = np.linspace(f0, f1, len(t))
        ph = 2 * np.pi * np.cumsum(f) / SR
        parts.append(np.tanh(1.5 * np.sin(ph)) * np.minimum(1, t / 0.005) * np.minimum(1, (d - t) / 0.01))
        parts.append(np.zeros(int(0.03 * SR)))
    return lowpass(np.concatenate(parts), 0.5)

# build 152: the sirens are real recordings now (CREDITS.md); not regenerated here
# save("siren_wail.wav", siren_wail())
# save("siren_chirp.wav", siren_chirp())
print("police sounds done")
