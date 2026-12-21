"""Build a tileable airway-mucosa texture (albedo + normal map) from a real bronchoscopy frame.

Source: UAAL Dataset (Upper Airway Anatomical Landmark Dataset for Automated Bronchoscopy and
Intubation), figshare 26342779, CC BY 4.0, clinical set (coco_ins_clinical.zip). Frames:
train2017/n_AI065_0187.PNG and val2017/n_AI031_0057.PNG (raw frames, no overlays). Patches are
taken from mucosa away from the glottis, text and specular highlights.

Usage: python3 -I tools/make_mucosa_texture.py <path to the extracted coco_ins_clinical folder>
Writes assets/mucosa_albedo.png and assets/mucosa_normal.png (512 x 512, tileable).
"""
import os
import sys
import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter

ROOT = sys.argv[1]
N = 512
P = 256
# (frame, x, y, size): square patches of mucosa, resampled to P
PATCHES = [
    ("train2017/n_AI065_0187.PNG", 210, 470, 180),
    ("train2017/n_AI065_0187.PNG", 480, 420, 180),
    ("train2017/n_AI065_0187.PNG", 850, 450, 180),
    ("train2017/n_AI065_0187.PNG", 600, 520, 170),
    ("val2017/n_AI031_0057.PNG", 1250, 550, 200),
    ("val2017/n_AI031_0057.PNG", 650, 600, 200),
]
cache = {}

def crop(name, x, y, size):
    if name not in cache:
        cache[name] = Image.open(os.path.join(ROOT, name)).convert("RGB")
    c = cache[name].crop((x, y, x + size, y + size)).resize((P, P), Image.LANCZOS)
    return np.asarray(c).astype(np.float64) / 255.0

def flatten(p):
    # Remove the endoscope's lighting falloff so the game's lamp does the lighting
    low = np.stack([gaussian_filter(p[..., c], 28) for c in range(3)], -1)
    return p / np.maximum(low, 1e-3)

raw = [crop(*p) for p in PATCHES]
patches = [flatten(r) for r in raw]
mean_col = np.mean([r.reshape(-1, 3).mean(0) for r in raw], axis=0)

# Quilt patches on a grid with feathered overlaps, then wrap seams so it tiles
rng = np.random.default_rng(7)
acc = np.zeros((N + P, N + P, 3))
wsum = np.zeros((N + P, N + P, 1))
ramp = np.minimum(np.linspace(0, 1, P), np.linspace(1, 0, P))
w2 = (np.outer(ramp, ramp) ** 1.5 + 1e-6)[..., None]  # smooth to zero at patch edges
step = P // 2
for gy in range(0, N + 1, step):
    for gx in range(0, N + 1, step):
        p = patches[rng.integers(len(patches))]
        p = np.rot90(p, rng.integers(4))
        acc[gy:gy + P, gx:gx + P] += p * w2
        wsum[gy:gy + P, gx:gx + P] += w2
tex = (acc / np.maximum(wsum, 1e-6))[P // 2:P // 2 + N, P // 2:P // 2 + N]
shift = np.roll(np.roll(tex, N // 2, 0), N // 2, 1)
r = np.abs(np.linspace(-1, 1, N))
sm = np.clip((r - 0.5) / 0.5, 0, 1)
sm = sm * sm * (3 - 2 * sm)
seam = (1 - (1 - sm[:, None]) * (1 - sm[None, :]))[..., None]  # 1 near the edges, smooth
tex = tex * (1 - seam) + shift * seam

# Restore the real mucosa colour, keep vessels and texture contrast
detail = 1.0 + (tex - tex.mean((0, 1))) * 1.8
target = mean_col
albedo = np.clip(detail * target * 1.15, 0, 1)
Image.fromarray((albedo * 255).astype(np.uint8)).save("assets/mucosa_albedo.png")

# Normal map from fine luminance detail (vessels and folds as shallow grooves)
lum = albedo.mean(-1)
h = lum - gaussian_filter(lum, 6, mode="wrap")
h = gaussian_filter(h, 1.0, mode="wrap") * 6.0
gx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * 0.5
gy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * 0.5
nrm = np.stack([-gx, -gy, np.ones_like(h)], -1)
nrm /= np.linalg.norm(nrm, axis=-1, keepdims=True)
Image.fromarray(((nrm * 0.5 + 0.5) * 255).astype(np.uint8)).save("assets/mucosa_normal.png")
print("mean colour", np.round(mean_col, 3))
