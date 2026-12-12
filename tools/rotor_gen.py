# Helicopter rotor loop for Apex GT (update 65): blade slap pulses of filtered noise, a low
# drone and a faint turbine whine, exactly 2 s so it loops cleanly.
import sys, subprocess, numpy as np, soundfile as sf
SR = 32000
dur = 2.0
n = int(SR * dur)
rng = np.random.default_rng(5)
t = np.arange(n) / SR
def band(x, lo, hi):
    X = np.fft.rfft(x); f = np.fft.rfftfreq(len(x), 1 / SR)
    X *= (f > lo) & (f < hi)
    return np.fft.irfft(X, len(x))
noise = band(rng.standard_normal(n), 60, 900)
rate = 17.0  # blade passes per second (34 in 2 s, a whole number, so the loop is seamless)
ph = (t * rate) % 1.0
pulse = np.exp(-ph / 0.07) + 0.35 * np.exp(-((ph - 0.5) % 1.0) / 0.05)
slap = noise * pulse
drone = band(rng.standard_normal(n), 30, 140) * 0.8
whine = 0.05 * np.sin(2 * np.pi * 1850 * t) * (1 + 0.2 * np.sin(2 * np.pi * 0.5 * t))
x = slap / np.max(np.abs(slap)) * 0.8 + drone / np.max(np.abs(drone)) * 0.35 + whine
x = x / np.max(np.abs(x)) * 0.9
sf.write('/tmp/kokoro/rotor.wav', x.astype(np.float32), SR)
subprocess.run(['ffmpeg', '-y', '-loglevel', 'error', '-i', '/tmp/kokoro/rotor.wav', '-ac', '1', '-c:a', 'libvorbis', '-q:a', '3', sys.argv[1]], check=True)
print('ok')
