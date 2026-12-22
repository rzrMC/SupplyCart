# Writes models/cart.obj + cart.mtl for Supply Cart: a plastic utility cart on big casters.
# Coordinates are the game's own local space (cm, X = the open front where parts go in, Y = along the cart, Z = up),
# saved for "up": "z", "scale": 1, which the ModKit reads as (x, -y, z), so y is negated on the way out.
# The trays sit at the supply shelf's levels (8, 52, 96, 140 cm) plus LIFT, because the mod lifts the shelf's own
# slots and parts by LIFT cm to make room for the wheels (main.lua, LIFT).
import math, os
LIFT = 14.0
OUT = os.path.join(os.path.dirname(__file__), "..", "SupplyCart", "models")
verts, groups = [], []
def vert(x, y, z):
    verts.append((x, -y, z)); return len(verts)
def start(g, m): groups.append((g, m, []))
def face(ids): groups[-1][2].append(ids)
def box(x0, x1, y0, y1, z0, z1):
    p = {}
    for i, x in enumerate((x0, x1)):
        for j, y in enumerate((y0, y1)):
            for k, z in enumerate((z0, z1)):
                p[(i, j, k)] = vert(x, y, z)
    for q in ([(0,0,0),(0,0,1),(0,1,1),(0,1,0)], [(1,0,0),(1,1,0),(1,1,1),(1,0,1)], [(0,0,0),(1,0,0),(1,0,1),(0,0,1)],
              [(0,1,0),(0,1,1),(1,1,1),(1,1,0)], [(0,0,0),(0,1,0),(1,1,0),(1,0,0)], [(0,0,1),(1,0,1),(1,1,1),(0,1,1)]):
        face([p[c] for c in reversed(q)])
def cyl(cx, cy, cz, r, axis, half, n=16):
    # a cylinder along "x" (wheels) or "z" (posts)
    rings = []
    for s in (-half, half):
        ring = []
        for i in range(n):
            a, b = r * math.cos(2 * math.pi * i / n), r * math.sin(2 * math.pi * i / n)
            ring.append(vert(cx + s, cy + a, cz + b) if axis == "x" else vert(cx + a, cy + b, cz + s))
        rings.append(ring)
    for i in range(n):
        a, b = i, (i + 1) % n
        if axis == "x": face([rings[0][a], rings[1][a], rings[1][b], rings[0][b]])
        else: face([rings[0][a], rings[0][b], rings[1][b], rings[1][a]])
    if axis == "x": face(list(reversed(rings[0]))); face(list(rings[1]))
    else: face(list(reversed(rings[0]))); face(list(rings[1]))

X0, X1 = -22.0, 30.0
Y0, Y1 = -48.0, 48.0
LEVELS = [h + LIFT for h in (8.0, 52.0, 96.0, 140.0)]
LIP = 4.5

start("trays", "tray")
for z in LEVELS:
    box(X0, X1, Y0, Y1, z - 3.5, z)                         # the tray floor, top where parts stand
    box(X0, X1, Y0, Y0 + 2.0, z, z + LIP)                   # raised lips all round
    box(X0, X1, Y1 - 2.0, Y1, z, z + LIP)
    box(X0, X0 + 2.0, Y0, Y1, z, z + LIP * 0.6)             # lower lip at the back,
    box(X1 - 2.0, X1, Y0, Y1, z, z + LIP * 0.6)             # and at the open front
    box(X0 - 0.6, X1 + 0.6, Y0 - 0.6, Y1 + 0.6, z - 5.5, z - 3.5)   # a molded rim under the tray
    for x in (X0 + 12.0, X1 - 12.0):                        # ribs under the tray
        box(x - 1.0, x + 1.0, Y0 + 2.0, Y1 - 2.0, z - 7.5, z - 5.5)
start("bays", "bay")
for z in LEVELS:
    # the shelf has two compartments per level (one each side of the middle): a strip and a lighter mat
    # in each bay show where parts go
    box(X0 + 3.0, X1 - 3.0, -0.8, 0.8, z, z + 0.35)          # a flat strip, so a wide part can lie across it
    for y0, y1 in ((Y0 + 3.0, -2.0), (2.0, Y1 - 3.0)):
        box(X0 + 3.0, X1 - 3.0, y0, y1, z, z + 0.25)

start("bumpers", "rubber")
for z in LEVELS:
    for x in (X0 - 0.8, X1 - 3.2):
        for y in (Y0 - 0.8, Y1 - 3.2):
            box(x, x + 4.0, y, y + 4.0, z - 5.8, z + LIP + 0.4)

start("posts", "post")
for x in (X0 + 3.0, X1 - 3.0):
    for y in (Y0 + 3.0, Y1 - 3.0):
        cyl(x, y, (LEVELS[0] - 6 + LEVELS[-1] + 2) / 2, 2.0, "z", (LEVELS[-1] + 2 - (LEVELS[0] - 6)) / 2, 12)
start("caps", "rubber")
for x in (X0 + 3.0, X1 - 3.0):
    for y in (Y0 + 3.0, Y1 - 3.0):
        cyl(x, y, LEVELS[-1] + LIP + 1.4, 2.6, "z", 1.4, 12)

start("handle", "post")
HZ = 116.0
for x in (X0 + 6.0, X1 - 6.0):
    box(x - 1.4, x + 1.4, Y0 - 13.0, Y0 + 3.5, HZ - 1.6, HZ + 1.6)     # arms out of the end, at hand height
    box(x - 2.2, x + 2.2, Y0 - 1.0, Y0 + 5.0, HZ - 3.5, HZ + 3.5)      # brackets on the posts' side
start("grip", "grip")
cyl((X0 + X1) / 2, Y0 - 13.0, HZ, 2.3, "x", (X1 - X0) / 2 - 3.0, 16)  # a round rubber grip across the arms

for x in (X0 + 7.0, X1 - 7.0):
    for y in (Y0 + 8.0, Y1 - 8.0):
        start("caster_plate", "metal")
        box(x - 4.5, x + 4.5, y - 4.5, y + 4.5, LEVELS[0] - 8.0, LEVELS[0] - 5.5)
        cyl(x, y, LEVELS[0] - 9.0, 2.0, "z", 1.0, 12)        # swivel
        box(x - 3.4, x - 2.5, y - 3.6, y + 3.6, 7.5, LEVELS[0] - 9.0)   # fork
        box(x + 2.5, x + 3.4, y - 3.6, y + 3.6, 7.5, LEVELS[0] - 9.0)
        box(x - 3.4, x + 3.4, y - 3.2, y + 3.2, LEVELS[0] - 10.0, LEVELS[0] - 9.0)
        start("wheels", "tyre")
        cyl(x, y, 7.5, 7.5, "x", 2.2, 22)
        start("hubs", "hub")
        cyl(x, y, 7.5, 3.8, "x", 2.5, 14)
        cyl(x, y, 7.5, 1.3, "x", 3.6, 8)                    # axle
        if y < 0:                                           # brakes on the casters at the handle end
            start("brakes", "accent")
            box(x - 2.0, x + 2.0, y - 10.0, y - 3.6, 15.0, 16.3)

start("label", "accent")
box(X1 + 0.0, X1 + 0.4, -10.0, 10.0, LEVELS[-1] + 0.5, LEVELS[-1] + 2.2)   # a yellow tag on the top tray's front
box(X0 + 8.0, X1 - 8.0, Y0 - 0.4, Y0, LEVELS[-1] + 0.8, LEVELS[-1] + 3.6)  # and one on the handle end

os.makedirs(OUT, exist_ok=True)
with open(os.path.join(OUT, "cart.mtl"), "w") as f:
    for name, c in (("tray", (0.20, 0.21, 0.23)), ("post", (0.05, 0.05, 0.06)), ("grip", (0.10, 0.10, 0.11)),
                    ("metal", (0.55, 0.57, 0.60)), ("tyre", (0.03, 0.03, 0.035)), ("hub", (0.62, 0.64, 0.66)),
                    ("accent", (0.95, 0.70, 0.10)),
                    ("bay", (0.27, 0.29, 0.32)), ("rubber", (0.08, 0.08, 0.09))):
        f.write("newmtl %s\nKd %.3f %.3f %.3f\n\n" % (name, *c))
with open(os.path.join(OUT, "cart.obj"), "w") as f:
    f.write("# Supply Cart model, made by tools/make_model.py. Z up, centimetres.\nmtllib cart.mtl\n")
    for v in verts: f.write("v %.2f %.2f %.2f\n" % v)
    for g, m, fs in groups:
        f.write("o %s\nusemtl %s\n" % (g, m))
        for ids in fs: f.write("f " + " ".join(str(i) for i in ids) + "\n")
print("vertices", len(verts), "triangles", sum(len(ids) - 2 for _, _, fs in groups for ids in fs))
