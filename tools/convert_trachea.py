"""Convert the 3D-print trachea STL into a lighter OBJ in the simulator's frame.

Usage: python3 tools/convert_trachea.py "<path to Trachea (Meters).stl>" [cell_mm]

Output: assets/trachea.obj (Godot units = mm). This full-detail mesh is PRIVATE: keep it out of the
public repo. Run tools/make_display_mesh.py on it to make the reduced mesh the game ships.
  X = left/right (print x)
  Y = up the neck; 0 = lower border of the cricoid, so Y = -v in sim_model terms
  Z = towards the viewer; 0 = outer surface of the anterior tracheal wall,
      posterior wall outer surface at Z = -22 (wall 2 + lumen 18 + posterior wall 2, from sim.json)
The print is 25 mm front to back, so Z is scaled by 22/25 to match sim.json.

The straight tracheal tube (v = TUBE_V0 to TUBE_V1) is removed: scripts/view3d.gd generates it
from sim.json so every ring you see is where the scoring puts it. Only the larynx above and the
carina and bronchi below come from the print. Keep TUBE_V0/TUBE_V1 in step with view3d.gd.
"""
import struct, sys
import numpy as np

CRICOID_LOWER_Y = 105.0   # print y (mm) of the cricoid's lower border = top of the insert window
ANTERIOR_Z = 25.0         # print z (mm) of the anterior outer surface
Z_SCALE = 22.0 / 25.0
TUBE_V0 = 0.0             # v (mm) where the generated tube starts (lower border of the cricoid)
TUBE_V1 = 96.0            # v (mm) where it ends, just above the carina

src = sys.argv[1]
cell = float(sys.argv[2]) if len(sys.argv) > 2 else 0.4
d = open(src, "rb").read()
n = struct.unpack("<I", d[80:84])[0]
rec = np.dtype([("n", "<3f4"), ("v", "<9f4"), ("a", "<u2")])
tri = np.frombuffer(d[84:], dtype=rec, count=n)["v"].reshape(-1, 3).astype(np.float64) * 1000.0

# To sim frame
P = np.empty_like(tri)
P[:, 0] = tri[:, 0]
P[:, 1] = tri[:, 1] - CRICOID_LOWER_Y
P[:, 2] = (tri[:, 2] - ANTERIOR_Z) * Z_SCALE

# Remove the straight tube; view3d.gd generates it
v_cent = -P.reshape(-1, 3, 3)[:, :, 1].mean(axis=1)
keep = (v_cent < TUBE_V0 + 0.3) | (v_cent > TUBE_V1 - 0.3)
P = P.reshape(-1, 3, 3)[keep].reshape(-1, 3)
n_removed = int((~keep).sum())

# Vertex clustering on a grid: weld + simplify
key = np.floor(P / cell).astype(np.int64)
uniq, inv = np.unique(key, axis=0, return_inverse=True)
inv = inv.reshape(-1)
cnt = np.bincount(inv)
verts = np.stack([np.bincount(inv, weights=P[:, i]) / cnt for i in range(3)], axis=1)
faces = inv.reshape(-1, 3)
ok = (faces[:, 0] != faces[:, 1]) & (faces[:, 1] != faces[:, 2]) & (faces[:, 0] != faces[:, 2])
faces = faces[ok]
faces = np.unique(np.sort(faces, axis=1), axis=0, return_index=True)[1]
faces = inv.reshape(-1, 3)[ok][np.sort(faces)]

# Smooth vertex normals (area weighted)
fn = np.cross(verts[faces[:, 1]] - verts[faces[:, 0]], verts[faces[:, 2]] - verts[faces[:, 0]])
vn = np.zeros_like(verts)
for i in range(3):
    np.add.at(vn, faces[:, i], fn)
vn /= np.linalg.norm(vn, axis=1, keepdims=True) + 1e-12

out = "assets/trachea.obj"
with open(out, "w") as f:
    f.write("# Converted from %s by tools/convert_trachea.py (cell %.2f mm)\no trachea\n" % (src.split("/")[-1], cell))
    f.write("".join("v %.3f %.3f %.3f\n" % tuple(v) for v in verts))
    f.write("".join("vn %.4f %.4f %.4f\n" % tuple(v) for v in vn))
    # OBJ winding: STL is counter-clockwise outward; Godot's importer expects the same
    f.write("".join("f %d//%d %d//%d %d//%d\n" % (a + 1, a + 1, b + 1, b + 1, c + 1, c + 1) for a, b, c in faces))
print("in tris %d (tube removed %d) -> verts %d, tris %d" % (n, n_removed, len(verts), len(faces)))
print("bounds", verts.min(0).round(1), verts.max(0).round(1))
