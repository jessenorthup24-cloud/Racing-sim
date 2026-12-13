"""Textures for the cockpits (update 106): small tiling greyscale detail maps that the interior
materials multiply by their own colour, and the glyph atlas the gauge shaders draw numbers from.
Writes assets/cockpit/*.png. python3 tools/cockpit_tex.py
  carbon.png    2x2 twill weave, each tow with a sheen across it (tiles every 0.04 m)
  leather.png   pebbled grain
  quilt.png     diamond quilting with a stitch line in each seam (shade in R, stitch mask in G)
  alcantara.png fine suede noise
  wood.png      walnut grain (colour)
  brushed.png   brushed aluminium streaks
  cloth.png     woven seat cloth
  grille.png    round-hole speaker mesh (alpha: holes)
  plate.png     checker floor plate
  glyphs.png    0-9 N R D P - . K M H x / : in white, 16 x 2 cells of 48 x 64 (Inter Display)
"""
import os
import numpy as np
from PIL import Image, ImageDraw, ImageFont, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, 'assets', 'cockpit')
os.makedirs(OUT, exist_ok=True)
rng = np.random.default_rng(106)


def save(a, name, mode='L'):
    a = np.clip(a, 0, 255).astype(np.uint8)
    Image.fromarray(a, mode).save(os.path.join(OUT, name), optimize=True)


def tile_noise(n, scale, octaves=3):
    """Tiling value noise in 0..1 from a periodic FFT blur."""
    acc = np.zeros((n, n))
    amp = 1.0
    tot = 0.0
    for o in range(octaves):
        x = rng.standard_normal((n, n))
        f = np.fft.fft2(x)
        fy = np.fft.fftfreq(n)[:, None]
        fx = np.fft.fftfreq(n)[None, :]
        r = np.sqrt(fx * fx + fy * fy)
        s = scale / (2 ** o)
        f *= np.exp(-(r * n / s) ** 2)
        y = np.real(np.fft.ifft2(f))
        y = (y - y.min()) / (y.max() - y.min() + 1e-9)
        acc += y * amp
        tot += amp
        amp *= 0.5
    return acc / tot


# --- carbon twill: 8 tows per tile, 2 over 2 under, shifted one per row
n = 128
cell = n // 8
a = np.zeros((n, n))
yy, xx = np.mgrid[0:cell, 0:cell] / (cell - 1)
for r in range(8):
    for c in range(8):
        horiz = ((c + r) // 2) % 2 == 0
        t = yy if horiz else xx       # across the tow
        u = xx if horiz else yy
        sheen = 0.55 + 0.45 * np.sin(np.pi * t) ** 1.5
        lift = 0.85 + 0.15 * np.sin(np.pi * u)
        base = 150 if horiz else 95
        a[r * cell:(r + 1) * cell, c * cell:(c + 1) * cell] = base * sheen * lift
a += (tile_noise(n, 40, 2) - 0.5) * 14
save(a + 40, 'carbon.png')

# --- leather grain: cells of a soft voronoi-ish pebble
n = 256
pts = rng.random((900, 2)) * n
yy, xx = np.mgrid[0:n, 0:n]
d1 = np.full((n, n), 1e9)
d2 = np.full((n, n), 1e9)
for px, py in pts:
    for ox in (-n, 0, n):
        for oy in (-n, 0, n):
            dx = np.minimum(np.abs(xx - px - ox), 1e9)
            dy = np.abs(yy - py - oy)
            d = dx * dx + dy * dy
            m = d < d1
            d2 = np.where(m, d1, np.minimum(d2, d))
            d1 = np.where(m, d, d1)
edge = np.sqrt(d2) - np.sqrt(d1)
leather = 205 + 50 * np.clip(edge / 5.0, 0, 1) + (tile_noise(n, 30, 2) - 0.5) * 30
save(leather, 'leather.png')

# --- quilting: diamonds with a puffed middle (R) and a stitch line along each seam (G)
n = 256
yy, xx = np.mgrid[0:n, 0:n] / n
k = 4.0
u = (xx + yy) * k
v = (xx - yy) * k
fu = u - np.floor(u)
fv = v - np.floor(v)
du = np.minimum(fu, 1 - fu)
dv = np.minimum(fv, 1 - fv)
dm = np.minimum(du, dv)
puff = np.clip(dm / 0.5, 0, 1) ** 0.45
shade = 120 + 135 * puff
seam_u = du < 0.035
seam_v = dv < 0.035
shade[seam_u | seam_v] = 70
# stitch dashes just beside each seam
along_u = (v * 7) % 1.0
along_v = (u * 7) % 1.0
st = np.zeros((n, n))
st[((np.abs(du - 0.075) < 0.018) & (along_u < 0.55)) | ((np.abs(dv - 0.075) < 0.018) & (along_v < 0.55))] = 255
img = np.stack([shade, st, np.zeros_like(st)], -1)
save(img, 'quilt.png', 'RGB')

# --- alcantara
n = 128
alc = 200 + (tile_noise(n, 70, 3) - 0.5) * 70 + rng.standard_normal((n, n)) * 6
save(alc, 'alcantara.png')

# --- walnut: rings bent by noise, in colour
n = 256
yy, xx = np.mgrid[0:n, 0:n] / n
warp = tile_noise(n, 6, 3)
g = (yy * 9 + warp * 3.5) % 1.0
ring = np.abs(np.sin(np.pi * g)) ** 0.6
fine = tile_noise(n, 60, 2)
t = 0.55 * ring + 0.3 * fine + 0.15
dark = np.array([58, 30, 16])
light = np.array([150, 88, 48])
wood = dark[None, None, :] * (1 - t[..., None]) + light[None, None, :] * t[..., None]
save(wood, 'wood.png', 'RGB')

# --- brushed metal: horizontal streaks
n = 128
s = rng.standard_normal((n, 1)) * 0.6 + rng.standard_normal((n, n)) * 0.15
s = np.cumsum(s, axis=1)
s = s - s.mean(axis=1, keepdims=True)
streak = Image.fromarray(np.clip(128 + rng.standard_normal((n, n)) * 40, 0, 255).astype(np.uint8)).filter(ImageFilter.BoxBlur(0))
st = np.array(streak, float)
st = np.stack([np.convolve(np.tile(row, 3), np.ones(24) / 24, 'same')[n:2 * n] for row in st])
save(185 + (st - 128) * 1.6, 'brushed.png')

# --- seat cloth: a fine woven check
n = 64
yy, xx = np.mgrid[0:n, 0:n]
w = ((xx // 2 + yy // 2) % 2) * 26 + ((xx // 8 + yy // 8) % 2) * 18
save(180 + w + rng.standard_normal((n, n)) * 8, 'cloth.png')

# --- speaker grille: hex rows of holes, alpha 0 in the holes
n = 64
img = np.zeros((n, n, 4))
img[..., :3] = 200
img[..., 3] = 255
yy, xx = np.mgrid[0:n, 0:n] + 0.5
pitch = 8.0
for r in range(-1, 10):
    for c in range(-1, 10):
        cx_ = c * pitch + (pitch / 2 if r % 2 else 0)
        cy_ = r * pitch * 0.866
        for ox in (-n, 0, n):
            for oy in (-n, 0, n):
                d = np.hypot(xx - cx_ - ox, yy - cy_ - oy)
                img[..., 3] = np.where(d < 2.6, 0, img[..., 3])
save(img, 'grille.png', 'RGBA')

# --- checker floor plate (race cars)
n = 128
yy, xx = np.mgrid[0:n, 0:n] / n
a = np.full((n, n), 150.0)
for r in range(4):
    for c in range(4):
        cx_ = (c + 0.5) / 4
        cy_ = (r + 0.5) / 4
        th = np.radians(45 if (r + c) % 2 == 0 else -45)
        dx = ((xx - cx_ + 0.5) % 1.0) - 0.5
        dy = ((yy - cy_ + 0.5) % 1.0) - 0.5
        u = dx * np.cos(th) + dy * np.sin(th)
        v = -dx * np.sin(th) + dy * np.cos(th)
        m = (np.abs(u) < 0.075) & (np.abs(v) < 0.018)
        a[m] = 225 - 70 * np.abs(v[m]) / 0.018
a += rng.standard_normal((n, n)) * 6
save(a, 'plate.png')

# --- glyphs for the gauges
chars = "0123456789NRDP-.KMHx/:LAPSE"
font = ImageFont.truetype('/usr/share/fonts/opentype/inter/InterDisplay-Bold.otf', 54)
cw, ch = 48, 64
gl = Image.new('L', (cw * 16, ch * 2), 0)
d = ImageDraw.Draw(gl)
for i, c in enumerate(chars):
    x = (i % 16) * cw
    y = (i // 16) * ch
    bb = d.textbbox((0, 0), c, font=font)
    w = bb[2] - bb[0]
    d.text((x + (cw - w) / 2 - bb[0], y + 4), c, fill=255, font=font)
rgba = Image.merge('RGBA', [Image.new('L', gl.size, 255)] * 3 + [gl])
rgba.save(os.path.join(OUT, 'glyphs.png'), optimize=True)
print('cockpit textures written to', OUT, 'glyphs:', chars)
