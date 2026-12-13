import sys, subprocess, soundfile as sf, numpy as np
# The rally co-driver's words (update 112): one clip per word, strung together at run time by
# scripts/rally_mode.gd. usage: python3 tools/render_codriver.py <repo dir>
# Needs kokoro-onnx and the v1.0 model files in /tmp/kokoro.
from kokoro_onnx import Kokoro
WORDS = {
    'left': 'Left.', 'right': 'Right.', 'one': 'One.', 'two': 'Two.', 'three': 'Three.', 'four': 'Four.',
    'five': 'Five.', 'six': 'Six.', 'hairpin': 'Hairpin', 'square': 'Square', 'long': 'Long',
    'tightens': 'tightens.', 'opens': 'opens.', 'into': 'into', 'jump': 'Jump!', 'big_jump': 'Big jump!',
    'crest': 'Over crest.', 'bridge': 'Bridge.', 'flat': 'Flat', 'finish': 'to finish!',
    'd50': 'fifty.', 'd100': 'one hundred.', 'd150': 'one fifty.', 'd200': 'two hundred.', 'd250': 'two fifty.', 'd300': 'three hundred.',
}
root = sys.argv[1] if len(sys.argv) > 1 else '.'
k = Kokoro('/tmp/kokoro/kokoro-v1.0.onnx', '/tmp/kokoro/voices-v1.0.bin')
for w, text in WORDS.items():
    s, sr = k.create(text, voice='bm_george', speed=1.3, lang='en-gb')
    s = np.asarray(s, dtype=np.float32)
    idx = np.where(np.abs(s) > 0.012)[0]
    if len(idx):
        s = s[max(0, idx[0] - 120):idx[-1] + 600]
    sf.write('/tmp/kokoro/cd.wav', s, sr)
    # a helmet intercom: a little narrow, compressed, loud enough over the engine
    subprocess.run(['ffmpeg', '-y', '-loglevel', 'error', '-i', '/tmp/kokoro/cd.wav', '-af',
        'highpass=f=180,lowpass=f=5200,acompressor=threshold=-22dB:ratio=4:attack=4:release=60,loudnorm=I=-14:TP=-1.0,aresample=24000',
        '-ac', '1', '-c:a', 'libvorbis', '-q:a', '3', '%s/assets/voice/codriver/%s.ogg' % (root, w)], check=True)
    print(w, round(len(s) / sr, 2))
