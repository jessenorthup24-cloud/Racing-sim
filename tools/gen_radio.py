## Build 152: police radio for the Freeway Loop. Voices the lines below with Kokoro TTS (kokoro-onnx, Apache 2.0)
## and puts each through a radio: band-limited to a handset (300-3200 Hz), driven, compressed, with a key-up click,
## a hiss bed and a squelch tail. Writes assets/sfx/radio/<event>_<n>.ogg and data/radio.json (event: [files]).
## pip install kokoro-onnx soundfile; model files kokoro-v1.0.onnx and voices-v1.0.bin from the kokoro-onnx releases.
## python3 tools/gen_radio.py <model dir> <repo>
import sys, os, json, subprocess
import numpy as np, soundfile as sf
from kokoro_onnx import Kokoro

DISPATCH = "af_heart"
OFFICERS = ["am_michael", "am_adam", "am_eric", "am_onyx", "am_fenrir"]

# event: [(who, text, speed)], who "d" dispatcher or an officer index
LINES = {
    "start": [
        (0, "Dispatch, Seven One. I'm in pursuit of a speeding vehicle on Loop Seven.", 1.12),
        (1, "Seven Four, I've got a vehicle failing to yield, Loop Seven. Lights and siren.", 1.12),
        (2, "Dispatch, Seven Two. Initiating a pursuit, suspect vehicle just blew past me.", 1.12),
        (3, "Seven Six. I'm behind a reckless driver, he's not stopping. Starting pursuit.", 1.12),
    ],
    "ack": [
        ("d", "Copy. All units, pursuit in progress on Loop Seven. Use caution.", 1.05),
        ("d", "Ten four. Units in the area, a pursuit is in progress on the loop.", 1.05),
        ("d", "Copy that. Clear the channel, emergency traffic only.", 1.05),
    ],
    "heat2": [
        (0, "Suspect is not yielding. Requesting backup.", 1.15),
        (1, "He's weaving through traffic. I need another unit up ahead.", 1.15),
        ("d", "Copy. Interceptor is en route, setting up ahead of the suspect.", 1.08),
        (4, "Interceptor responding. I'll be coming up from ahead of him.", 1.12),
    ],
    "heat3": [
        ("d", "All units, all units. Code Three. Suspect is a danger to the public.", 1.08),
        (2, "He's doing over one twenty! Requesting all available units!", 1.18),
        (4, "Pursuit unit is moving in. We're going to box him in.", 1.12),
        (3, "Suspect is driving recklessly, speeds in excess of one hundred. All units!", 1.18),
    ],
    "lost": [
        (0, "I've lost visual on the suspect.", 1.1),
        (1, "Lost him in traffic. Last seen heading for the next exit.", 1.1),
        (3, "Negative contact. Suspect is out of sight.", 1.1),
        ("d", "All units, suspect last seen on the loop. Keep your eyes open.", 1.05),
    ],
    "regain": [
        (0, "I've got him! I've got eyes on the suspect again!", 1.18),
        (2, "There he is! Reacquired, still on Loop Seven.", 1.18),
        (1, "Back on him. Suspect is right in front of me.", 1.15),
    ],
    "escape": [
        (0, "Dispatch, we lost him. Calling off the pursuit.", 1.05),
        ("d", "All units, suspect has evaded. Disregard, resume patrol.", 1.02),
        (2, "No sign of him. He's gone.", 1.05),
        ("d", "Copy. Pursuit terminated. Units return to your areas.", 1.02),
    ],
    "busted": [
        (0, "Suspect vehicle is stopped! Driver, show me your hands!", 1.12),
        (1, "We got him boxed in. Suspect is stopped.", 1.1),
        ("d", "Copy, suspect in custody. Show all units Code Four.", 1.02),
    ],
    "spin": [
        (0, "I'm out of it! I've been hit!", 1.2),
        (3, "I'm spun out, I'm out of the pursuit!", 1.2),
        (2, "Unit down, I lost it! Somebody pick him up!", 1.2),
    ],
    "chatter": [
        ("d", "Units be advised, debris reported in lane three near Coyote Pass Boulevard.", 1.02),
        (1, "Seven Four, show me available, back on the loop.", 1.05),
        ("d", "Seven Two, traffic stop at Sunridge Road, are you Code Four?", 1.02),
        (2, "Seven Two, Code Four. Driver is on his way with a warning.", 1.05),
        ("d", "Units on Loop Seven, check your speeds near Palo Verde, heavy traffic reported.", 1.02),
        (3, "Seven Six, I'll be running radar near the Ocotillo interchange.", 1.05),
        ("d", "Any unit in the area, disabled vehicle on the right shoulder near Sunridge.", 1.02),
        (0, "Seven One, copy. I'll swing by and check it out.", 1.05),
        ("d", "All units, be on the lookout for a street racer reported on the loop tonight.", 1.02),
        (4, "Interceptor Nine, show me in service, patrolling westbound.", 1.05),
    ],
}


def bandpass(y, sr, lo, hi):
    n = len(y)
    f = np.fft.rfft(y)
    fr = np.fft.rfftfreq(n, 1 / sr)
    # soft shoulders so it rings less
    g = 1 / np.sqrt(1 + (lo / np.maximum(fr, 1)) ** 4) / np.sqrt(1 + (fr / hi) ** 6)
    return np.fft.irfft(f * g, n)


def radio(v, sr, rng):
    v = v / (np.max(np.abs(v)) + 1e-9)
    v = bandpass(v, sr, 320.0, 3200.0)
    v = np.tanh(v * 3.2) / np.tanh(3.2)          # the handset mic driven hard
    # quick compressor
    env = np.sqrt(np.convolve(v * v, np.ones(int(sr * 0.02)) / int(sr * 0.02), 'same')) + 1e-3
    v = v * np.minimum(1.0, 0.35 / env) ** 0.6
    v = bandpass(v, sr, 350.0, 3000.0)
    pre, post = int(sr * 0.09), int(sr * 0.22)
    hiss = rng.normal(0, 1, pre + len(v) + post)
    hiss = bandpass(hiss, sr, 500.0, 5000.0)
    hiss /= np.max(np.abs(hiss)) + 1e-9
    out = np.zeros(pre + len(v) + post)
    out[pre:pre + len(v)] += v / (np.max(np.abs(v)) + 1e-9) * 0.8
    bed = np.full(len(out), 0.05)
    # key-up: a click and a short burst of noise, then the carrier hiss under the voice
    ck = int(sr * 0.004)
    out[pre - int(sr * 0.06):pre - int(sr * 0.06) + ck] += np.hanning(ck) * 0.6 * np.sign(rng.normal(0, 1, ck))
    bed[:pre] = np.linspace(0.22, 0.05, pre)
    # squelch tail: the hiss swells and cuts
    t0 = pre + len(v)
    tail = int(sr * 0.16)
    bed[t0:t0 + tail] = np.linspace(0.08, 0.34, tail)
    bed[t0 + tail:] = 0.0
    out += hiss * bed
    out[:int(sr * 0.02)] *= np.linspace(0, 1, int(sr * 0.02))
    return out / (np.max(np.abs(out)) + 1e-9) * 0.9


def main():
    mdir, repo = sys.argv[1], sys.argv[2]
    k = Kokoro(os.path.join(mdir, "kokoro-v1.0.onnx"), os.path.join(mdir, "voices-v1.0.bin"))
    od = os.path.join(repo, "assets", "sfx", "radio")
    os.makedirs(od, exist_ok=True)
    rng = np.random.default_rng(152)
    table = {}
    for ev, lines in LINES.items():
        table[ev] = []
        for i, (who, text, spd) in enumerate(lines):
            voice = DISPATCH if who == "d" else OFFICERS[who]
            y, sr = k.create(text, voice=voice, speed=spd, lang="en-us")
            y = radio(np.asarray(y, dtype=np.float64), sr, rng)
            name = "%s_%d" % (ev, i + 1)
            wav = "/tmp/radio_%s.wav" % name
            sf.write(wav, y.astype(np.float32), sr)
            subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", wav, "-ac", "1", "-c:a", "libvorbis", "-q:a", "3",
                            os.path.join(od, name + ".ogg")], check=True)
            table[ev].append({"file": "res://assets/sfx/radio/%s.ogg" % name, "who": "dispatch" if who == "d" else "unit", "text": text})
            print(name, voice, "%.1f s" % (len(y) / sr), flush=True)
    json.dump(table, open(os.path.join(repo, "data", "radio.json"), "w"), indent=1)


main()
