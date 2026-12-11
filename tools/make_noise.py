# Bakes the shared noise texture (build 16): 512x512 RGBA8, tileable.
# R and A: smooth value noise, 32 cells across (the shaders' noise(p) is texture(p / 32).r).
# G and B: one random value per texel (the road's stone chips, read with nearest filtering).
# python3 tools/make_noise.py  -> data/fx/noise.bin
import numpy as np
N, C = 512, 32
def value_noise(seed):
    rng = np.random.default_rng(seed)
    r = rng.random((C, C))
    x = (np.arange(N) + 0.5) / (N / C)
    i = np.floor(x).astype(int)
    f = x - i
    f = f * f * (3 - 2 * f)
    i0, i1 = i % C, (i + 1) % C
    # rows are z (v), columns are x (u)
    a = r[np.ix_(i0, i0)]; b = r[np.ix_(i0, i1)]; c = r[np.ix_(i1, i0)]; d = r[np.ix_(i1, i1)]
    fx = f[None, :]; fz = f[:, None]
    return (a * (1 - fx) + b * fx) * (1 - fz) + (c * (1 - fx) + d * fx) * fz
rng = np.random.default_rng(7)
img = np.zeros((N, N, 4), np.uint8)
img[..., 0] = np.round(value_noise(1) * 255)
img[..., 1] = rng.integers(0, 256, (N, N))
img[..., 2] = rng.integers(0, 256, (N, N))
img[..., 3] = np.round(value_noise(2) * 255)
img.tofile("data/fx/noise.bin")
print("wrote", img.nbytes)
