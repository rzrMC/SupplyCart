# Renders models/cart.obj to a PNG: the build menu picture (picture.png) and previews.
# A small z-buffered rasterizer with flat shading, so it needs only numpy and Pillow.
#   python render.py OUT.png [size] [yaw] [pitch] [--bg]
import sys, os
import numpy as np
from PIL import Image, ImageFilter

HERE = os.path.dirname(os.path.abspath(__file__))
MODELS = os.path.join(HERE, "..", "SupplyCart", "models")

def load():
    colors, cur = {}, None
    for line in open(os.path.join(MODELS, "cart.mtl")):
        p = line.split()
        if not p: continue
        if p[0] == "newmtl": cur = p[1]
        elif p[0] == "Kd": colors[cur] = [float(v) for v in p[1:4]]
    verts, tris, cols, mat = [], [], [], None
    for line in open(os.path.join(MODELS, "cart.obj")):
        p = line.split()
        if not p: continue
        if p[0] == "v": x, y, z = map(float, p[1:4]); verts.append((x, -y, z))   # back to the game's own axes
        elif p[0] == "usemtl": mat = p[1]
        elif p[0] == "f":
            ids = [int(v.split("/")[0]) - 1 for v in p[1:]]
            for i in range(1, len(ids) - 1):
                tris.append((ids[0], ids[i], ids[i + 1])); cols.append(colors[mat])
    return np.array(verts), np.array(tris), np.array(cols)

def render(out, size=512, yaw=-35.0, pitch=24.0, bg=False, ss=3):
    v, t, c = load()
    v = v - (v.min(0) + v.max(0)) / 2
    a, b = np.radians(yaw), np.radians(pitch)
    rz = np.array([[np.cos(a), -np.sin(a), 0], [np.sin(a), np.cos(a), 0], [0, 0, 1]])
    rx = np.array([[1, 0, 0], [0, np.cos(b), -np.sin(b)], [0, np.sin(b), np.cos(b)]])
    w = v @ rz.T @ rx.T                       # x right, y into the screen, z up
    n = np.cross(w[t[:, 1]] - w[t[:, 0]], w[t[:, 2]] - w[t[:, 0]])
    n /= np.linalg.norm(n, axis=1, keepdims=True) + 1e-9
    n[n[:, 1] > 0] *= -1                      # faces toward the camera (the model has two-sided caps)
    key = np.array([-0.45, -0.55, 0.70]); key /= np.linalg.norm(key)
    fill = np.array([0.7, -0.3, 0.2]); fill /= np.linalg.norm(fill)
    light = 0.38 + 0.75 * np.clip(n @ key, 0, 1) + 0.22 * np.clip(n @ fill, 0, 1)
    rim = 0.18 * np.clip(n[:, 2], 0, 1)
    shade = c * light[:, None] + rim[:, None] * np.array([0.55, 0.65, 0.85])
    S = size * ss
    span = max(w[:, 0].max() - w[:, 0].min(), w[:, 2].max() - w[:, 2].min()) * 1.12
    px = (w[:, 0] / span + 0.5) * S
    py = (0.5 - w[:, 2] / span) * S
    depth = w[:, 1]
    zb = np.full((S, S), np.inf); img = np.zeros((S, S, 3)); alpha = np.zeros((S, S))
    for i, (i0, i1, i2) in enumerate(t):
        xs, ys, ds = px[[i0, i1, i2]], py[[i0, i1, i2]], depth[[i0, i1, i2]]
        x0, x1 = max(int(xs.min()), 0), min(int(xs.max()) + 1, S)
        y0, y1 = max(int(ys.min()), 0), min(int(ys.max()) + 1, S)
        if x0 >= x1 or y0 >= y1: continue
        gx, gy = np.meshgrid(np.arange(x0, x1) + 0.5, np.arange(y0, y1) + 0.5)
        d = (ys[1] - ys[2]) * (xs[0] - xs[2]) + (xs[2] - xs[1]) * (ys[0] - ys[2])
        if abs(d) < 1e-9: continue
        l0 = ((ys[1] - ys[2]) * (gx - xs[2]) + (xs[2] - xs[1]) * (gy - ys[2])) / d
        l1 = ((ys[2] - ys[0]) * (gx - xs[2]) + (xs[0] - xs[2]) * (gy - ys[2])) / d
        l2 = 1 - l0 - l1
        inside = (l0 >= 0) & (l1 >= 0) & (l2 >= 0)
        z = l0 * ds[0] + l1 * ds[1] + l2 * ds[2]
        sub = zb[y0:y1, x0:x1]
        m = inside & (z < sub)
        sub[m] = z[m]
        img[y0:y1, x0:x1][m] = shade[i]
        alpha[y0:y1, x0:x1][m] = 1
    # a soft shadow on the floor under the cart
    sh = Image.new("L", (S, S), 0)
    base = w[:, 2].min()
    floor = w[np.abs(w[:, 2] - base) < 1.0]
    from PIL import ImageDraw
    dr = ImageDraw.Draw(sh)
    cx = ((floor[:, 0].mean() if len(floor) else 0) / span + 0.5) * S
    cy = (0.5 - base / span) * S
    rw = (w[:, 0].max() - w[:, 0].min()) / span * S * 0.55
    dr.ellipse([cx - rw, cy - rw * 0.16, cx + rw, cy + rw * 0.16], fill=110)
    sh = np.asarray(sh.filter(ImageFilter.GaussianBlur(S / 40)), dtype=float) / 255
    out_a = np.maximum(alpha, sh * (1 - alpha))
    rgb = np.where(alpha[..., None] > 0, img, 0)
    rgb = np.clip(rgb, 0, 1)
    if bg:
        back = np.array([0.08, 0.13, 0.25])
        rgb = rgb * alpha[..., None] + back * (1 - alpha[..., None]) * (1 - sh[..., None] * 0.6)
        im = Image.fromarray((rgb * 255).astype(np.uint8), "RGB")
    else:
        im = Image.fromarray(np.dstack([rgb * 255, out_a * 255]).astype(np.uint8), "RGBA")
    im = im.resize((size, size), Image.LANCZOS)
    im.save(out)

if __name__ == "__main__":
    args = [x for x in sys.argv[1:] if not x.startswith("--")]
    render(args[0], int(args[1]) if len(args) > 1 else 512, float(args[2]) if len(args) > 2 else -35.0,
           float(args[3]) if len(args) > 3 else 24.0, "--bg" in sys.argv)
