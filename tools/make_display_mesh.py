"""Make the lower-detail trachea mesh that ships in the public game.

Usage: python3 tools/make_display_mesh.py <full-detail trachea.obj> <out.obj> [target_reduction]

The full-detail mesh (from tools/convert_trachea.py, 0.4 mm cell) stays private. This script
reduces it with quadric decimation (fast-simplification, pip install fast-simplification),
which keeps the shape on screen but removes fine detail. target_reduction is the fraction of
triangles to remove (default 0.8 = keep 20%).
"""
import sys
import numpy as np
import fast_simplification

src, out = sys.argv[1], sys.argv[2]
red = float(sys.argv[3]) if len(sys.argv) > 3 else 0.8
V, F = [], []
for line in open(src):
    if line.startswith("v "):
        V.append([float(x) for x in line.split()[1:4]])
    elif line.startswith("f "):
        F.append([int(p.split("/")[0]) - 1 for p in line.split()[1:4]])
V = np.array(V, dtype=np.float32); F = np.array(F, dtype=np.int64)
v2, f2 = fast_simplification.simplify(V, F, target_reduction=red)
fn = np.cross(v2[f2[:, 1]] - v2[f2[:, 0]], v2[f2[:, 2]] - v2[f2[:, 0]])
vn = np.zeros_like(v2)
for i in range(3):
    np.add.at(vn, f2[:, i], fn)
vn /= np.linalg.norm(vn, axis=1, keepdims=True) + 1e-12
with open(out, "w") as f:
    f.write("# PDT Trainer display mesh (reduced detail). Copyright (c) 2026 Matthew Palethorpe. All rights reserved.\n")
    f.write("# Not for extraction, reuse or 3D printing. See LICENSE.\no trachea\n")
    f.write("".join("v %.2f %.2f %.2f\n" % tuple(v) for v in v2))
    f.write("".join("vn %.3f %.3f %.3f\n" % tuple(v) for v in vn))
    f.write("".join("f %d//%d %d//%d %d//%d\n" % (a + 1, a + 1, b + 1, b + 1, c + 1, c + 1) for a, b, c in f2))
print("tris %d -> %d" % (len(F), len(f2)))
