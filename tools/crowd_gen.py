# Crowd cheers for Apex GT (update 63): many Kokoro voices shouting short words, pitched and
# spread in time, over a band-passed noise roar and scattered claps, then a touch of room echo.
import sys, subprocess, numpy as np, soundfile as sf
from kokoro_onnx import Kokoro
SR = 24000
k = Kokoro("/tmp/kokoro/kokoro-v1.0.onnx", "/tmp/kokoro/voices-v1.0.bin")
voices = ['af_alloy','af_aoede','af_bella','af_heart','af_jessica','af_kore','af_nicole','af_nova','af_river','af_sarah','af_sky',
          'am_adam','am_echo','am_eric','am_fenrir','am_liam','am_michael','am_onyx','am_puck',
          'bf_alice','bf_emma','bf_isabella','bf_lily','bm_daniel','bm_fable','bm_george','bm_lewis']
words = ["Yeah!", "Woo!", "Yes!", "Go on!", "Wooooo!", "Come on!", "Whoa!", "Hey!", "Go go go!", "Yeahhh!", "Oh!", "Wow!"]
cache = {}
def shout(rng):
    v = voices[rng.integers(len(voices))]
    w = words[rng.integers(len(words))]
    key = (v, w)
    if key not in cache:
        s, sr = k.create(w, voice=v, speed=float(rng.uniform(1.1, 1.35)), lang="en-us" if v[0] == 'a' else "en-gb")
        s = np.asarray(s, np.float32)
        idx = np.where(np.abs(s) > 0.01)[0]
        if len(idx): s = s[idx[0]:idx[-1] + 1]
        cache[key] = s
    s = cache[key]
    # pitch up a little (excited voices), by resampling
    f = 2 ** (rng.uniform(0.5, 4.5) / 12)
    n = int(len(s) / f)
    s = np.interp(np.linspace(0, len(s) - 1, n), np.arange(len(s)), s).astype(np.float32)
    return s / (np.max(np.abs(s)) + 1e-6)

def bandnoise(n, lo, hi, rng):
    x = rng.standard_normal(n)
    X = np.fft.rfft(x)
    fr = np.fft.rfftfreq(n, 1 / SR)
    X *= ((fr > lo) & (fr < hi)) / np.sqrt(np.maximum(fr, 50) / 300)
    y = np.fft.irfft(X, n)
    return (y / np.max(np.abs(y))).astype(np.float32)

def make(seed, dur, voices_n, env_kind, out):
    rng = np.random.default_rng(seed)
    n = int(dur * SR)
    mix = np.zeros(n, np.float32)
    t = np.arange(n) / SR
    if env_kind == "burst":
        env = np.minimum(t / 0.25, 1) * np.exp(-np.maximum(t - 0.6, 0) / (dur * 0.35))
    else:  # loop: steady with slow swells, faded at the ends for a seamless loop crossfade later
        env = 0.85 + 0.15 * np.sin(2 * np.pi * t / dur * 2 + 1.3)
    # roar bed: two bands of noise with a slow wobble
    bed = 0.55 * bandnoise(n, 250, 1400, rng) + 0.25 * bandnoise(n, 900, 3200, rng)
    wob = 1 + 0.25 * np.sin(2 * np.pi * t * rng.uniform(0.6, 1.4) + rng.uniform(0, 6))
    mix += bed * wob * env * 0.22
    # voices
    for i in range(voices_n):
        s = shout(rng)
        if env_kind == "burst":
            at = int(min(rng.exponential(0.8), dur * 0.8) * SR)
        else:
            at = int(rng.uniform(0, dur) * SR)
        g = rng.uniform(0.15, 0.6) * 3.0 / np.sqrt(voices_n)
        end = min(n, at + len(s))
        if at >= n: continue
        seg = s[:end - at] * g
        if env_kind == "loop" and at + len(s) > n:  # wrap round so the loop is seamless
            mix[at:] += seg
            rest = s[end - at:] * g
            mix[:len(rest)] += rest[:n]
        else:
            mix[at:end] += seg * env[at:end]
    # claps: short noise bursts
    clap = bandnoise(int(0.03 * SR), 800, 5000, rng) * np.exp(-np.arange(int(0.03 * SR)) / (0.006 * SR))
    for i in range(int(dur * 25)):
        at = int(rng.uniform(0, dur - 0.05) * SR)
        mix[at:at + len(clap)] += clap * rng.uniform(0.04, 0.14) * env[at]
    mix /= np.max(np.abs(mix)) + 1e-6
    sf.write('/tmp/kokoro/crowd_raw.wav', mix * 0.9, SR)
    af = 'highpass=f=140,lowpass=f=6500,aecho=0.8:0.5:45|90:0.25|0.15,volume=3dB,alimiter=limit=0.84'
    subprocess.run(['ffmpeg', '-y', '-loglevel', 'error', '-i', '/tmp/kokoro/crowd_raw.wav', '-af', af,
                    '-ac', '1', '-ar', '32000', '-c:a', 'libvorbis', '-q:a', '3', out], check=True)
    print(out, dur)

od = sys.argv[1]
make(11, 3.2, 70, "burst", od + "/cheer_1.ogg")
make(23, 3.6, 80, "burst", od + "/cheer_2.ogg")
make(37, 2.6, 55, "burst", od + "/cheer_3.ogg")
make(51, 8.0, 160, "loop", od + "/roar_loop.ogg")
