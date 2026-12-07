"""Triangle clean-up shared by the kit scripts: same look, fewer triangles.

Each Builder.finish() calls optimize(bm, name) before writing the mesh. Steps (all Blender
built-ins, none changes what the game camera sees):
  1. merge-by-distance: weld points where boxes touch
  2. drop face pairs that sit on the exact same points (two boxes pressed together: both
     faces are inside the solid), and one of two identical faces facing the same way
  3. limited dissolve: flat neighbouring faces of one material become one face
  4. (drop_floor=True) faces looking straight down at the model's lowest height: they lie
     on the ground or on the storey below and are never seen
  5. (hidden=fn) the kit's own rule: fn(face) -> True for faces only seen from inside

Set KIT_OPT=0 to export without it. Every model prints one line:
  KIT_TRIS,<name>,<triangles before>,<triangles after>
"""
import math
import os

import bmesh

ENABLED = os.environ.get("KIT_OPT", "1") != "0"


def tri_count(bm):
    return sum(len(f.verts) - 2 for f in bm.faces)


def optimize(bm, name, drop_floor=True, hidden=None):
    before = tri_count(bm)
    if ENABLED and bm.faces:
        bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=1e-4)
        _drop_inner_faces(bm)
        if hidden:
            bm.normal_update()
            kill = [f for f in bm.faces if hidden(f)]
            if kill:
                bmesh.ops.delete(bm, geom=kill, context="FACES_ONLY")
        bmesh.ops.dissolve_limit(bm, angle_limit=math.radians(1.0), use_dissolve_boundaries=False,
                                 verts=bm.verts[:], edges=bm.edges[:],
                                 delimit={"MATERIAL", "NORMAL"})
        if drop_floor:
            _drop_floor(bm)
        bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    after = tri_count(bm)
    print("KIT_TRIS,%s,%d,%d" % (name, before, after))


def _drop_inner_faces(bm):
    seen = {}
    kill = set()
    for f in bm.faces:
        key = frozenset(f.verts)
        if key in seen:
            g = seen.pop(key)
            if f.normal.dot(g.normal) < 0.0:
                kill.add(f)   # back to back: both inside
                kill.add(g)
            else:
                kill.add(f)   # the same face twice: keep one
                seen[key] = g
        else:
            seen[key] = f
    if kill:
        bmesh.ops.delete(bm, geom=list(kill), context="FACES_ONLY")


def _drop_floor(bm):
    if not bm.verts:
        return
    low = min(v.co.z for v in bm.verts)  # Blender Z is Godot Y (up)
    kill = [f for f in bm.faces
            if f.normal.z < -0.999 and all(abs(v.co.z - low) < 1e-4 for v in f.verts)]
    if kill:
        bmesh.ops.delete(bm, geom=kill, context="FACES_ONLY")
