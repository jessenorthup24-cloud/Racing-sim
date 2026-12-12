import re, sys, subprocess, soundfile as sf, numpy as np
# usage: python3 tools/render_dee.py [line ids...]  (no ids: every line)
only = set(sys.argv[1:])
from kokoro_onnx import Kokoro
src = open('/home/claude/racing-sim/scripts/radio.gd').read()
block = src[src.index('const LINES := {'):src.index('}\n', src.index('const LINES := {'))]
k = Kokoro("/tmp/kokoro/kokoro-v1.0.onnx", "/tmp/kokoro/voices-v1.0.bin")
out = '/home/claude/racing-sim/assets/voice/dee/'
n = 0
for m in re.finditer(r'"(\w+)": \[(.*?)\],?\n', block):
    lid = m.group(1)
    if only and lid not in only:
        continue
    lines = re.findall(r'"((?:[^"\\]|\\.)*)"', m.group(2))
    for i, text in enumerate(lines):
        s, sr = k.create(text, voice="bf_emma", speed=1.08, lang="en-gb")
        s = np.asarray(s, dtype=np.float32)
        # trim silence at the ends
        idx = np.where(np.abs(s) > 0.01)[0]
        if len(idx): s = s[max(0, idx[0] - 240):idx[-1] + 1200]
        sf.write('/tmp/kokoro/raw.wav', s, sr)
        dst = out + '%s_%d.ogg' % (lid, i + 1)
        # radio: narrow band, compressed, a touch of grit
        subprocess.run(['ffmpeg', '-y', '-loglevel', 'error', '-i', '/tmp/kokoro/raw.wav', '-af',
            'highpass=f=320,lowpass=f=3400,acompressor=threshold=-20dB:ratio=4:attack=5:release=80,asoftclip=type=tanh:param=1.4,loudnorm=I=-16:TP=-1.5,aresample=24000',
            '-ac', '1', '-c:a', 'libvorbis', '-q:a', '3', dst], check=True)
        n += 1
        print(lid, i + 1, round(len(s) / sr, 2), text)
print(n, 'lines')
