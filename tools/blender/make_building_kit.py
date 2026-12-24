"""Generate the modular building kit for Backdraft Protocol.

Run (from WSL):
  "/mnt/c/Program Files/Blender Foundation/Blender 5.3/blender.exe" --background --factory-startup \
      --python "$(wslpath -w tools/blender/make_building_kit.py)" -- \
      "$(wslpath -w assets/buildings/building_kit.glb)" ["$(wslpath -w preview.png)"]

Everything is authored in GODOT coordinates (Y up, metres) and converted on the way in:
Godot (x, y, z) -> Blender (x, -z, y). The glTF exporter's +Y-up option converts back.

Module conventions (tile = 2 x 2 u, storey = 1.8 u, origin = tile centre at floor level).
Real scale: 1 game unit (u) = 1.67 real m, so a storey is 3 m and a person (1.08 u) is 1.8 m:
  wall_*     one storey of facade facing Godot +Z; outer face on z = +1.0 (the tile edge).
             main.gd rotates it around Y for the other three faces.
  roof       roof slab, top surface at y = 0 (main.gd places it at the building height).
  parapet    low wall along the +Z edge of a roof, sits on y = 0.
  prop_*     rooftop clutter, sits on y = 0, inside the tile.
  rubble     collapsed tile, about 0.45 u tall, fills the tile.

Each part is a separate material; the material NAME is the part id read by main.gd:
  wall, trim, glass, door, roof, metal, rubble, plinth, boards, beam, hay, shutter, flowers

The farm has facades of its own: wall_barn*, wall_stable* (boards) and wall_farm* (half-timbered).
"""
import math
import os
import random
import sys

import bmesh
import bpy

sys.path.append(os.path.dirname(os.path.abspath(__file__)))
from kit_optimize import optimize  # noqa: E402
from mathutils import Matrix, Vector

TILE = 2.0
H = TILE * 0.5
FLOOR = 1.8
PROP_SCALE = 1.6    # rooftop props at real size next to 3 m storeys
RUBBLE_RISE = 1.5   # a collapsed taller storey leaves a higher heap
PARTS = {
    # name: preview colour (the game shader recolours everything per building)
    "wall": (0.84, 0.76, 0.62, 1),
    "trim": (0.92, 0.9, 0.85, 1),
    "glass": (0.1, 0.13, 0.18, 1),
    "door": (0.3, 0.18, 0.1, 1),
    "roof": (0.32, 0.31, 0.3, 1),
    "metal": (0.55, 0.57, 0.6, 1),
    "rubble": (0.12, 0.1, 0.09, 1),
    "plinth": (0.5, 0.46, 0.4, 1),
    "boards": (0.6, 0.17, 0.12, 1),
    "beam": (0.24, 0.15, 0.09, 1),
    "hay": (0.86, 0.7, 0.28, 1),
    "shutter": (0.16, 0.38, 0.22, 1),
    "flowers": (0.85, 0.2, 0.25, 1),
}

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT_GLB = argv[0] if argv else None
OUT_PNG = argv[1] if len(argv) > 1 else None


# ---------------------------------------------------------------- helpers

def reset_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    for name, col in PARTS.items():
        m = bpy.data.materials.new(name)
        m.diffuse_color = col
        m.use_nodes = True
        bsdf = m.node_tree.nodes.get("Principled BSDF")
        if bsdf:
            bsdf.inputs["Base Color"].default_value = col
            bsdf.inputs["Roughness"].default_value = 0.85


class Builder:
    """Accumulates boxes and cylinders (Godot coords) into one bmesh with material slots."""

    def __init__(self, name):
        self.name = name
        self.bm = bmesh.new()
        self.slots = []

    def _slot(self, part):
        if part not in self.slots:
            self.slots.append(part)
        return self.slots.index(part)

    @staticmethod
    def _to_bl(v):
        return Vector((v[0], -v[2], v[1]))

    def box(self, part, x0, x1, y0, y1, z0, z1, rot_y=0.0):
        """Axis-aligned box from Godot-space bounds, optionally spun around its centre (Y axis)."""
        if x1 - x0 < 1e-5 or y1 - y0 < 1e-5 or z1 - z0 < 1e-5:
            return
        c = ((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2)
        s = (x1 - x0, y1 - y0, z1 - z0)
        mat = (Matrix.Translation(self._to_bl(c))
               @ Matrix.Rotation(rot_y, 4, "Z")
               @ Matrix.Diagonal((s[0], s[2], s[1], 1.0)))
        res = bmesh.ops.create_cube(self.bm, size=1.0, matrix=mat)
        self._tag(res["verts"], part)

    def cyl(self, part, cx, cz, y0, y1, r, segs=10):
        mat = Matrix.Translation(self._to_bl((cx, (y0 + y1) / 2, cz)))
        res = bmesh.ops.create_cone(self.bm, cap_ends=True, segments=segs,
                                    radius1=r, radius2=r, depth=y1 - y0, matrix=mat)
        self._tag(res["verts"], part)

    def bar(self, part, a, b, w, z0, z1):
        """A straight bar in the plane of the facade from a to b (x, y), w wide."""
        d = Vector((b[0] - a[0], b[1] - a[1]))
        u = d.normalized()
        along = self._to_bl((u.x, u.y, 0.0))
        across = self._to_bl((-u.y, u.x, 0.0))
        deep = self._to_bl((0.0, 0.0, 1.0))
        rot = Matrix((along, across, deep)).transposed().to_4x4()
        c = ((a[0] + b[0]) / 2, (a[1] + b[1]) / 2, (z0 + z1) / 2)
        mat = Matrix.Translation(self._to_bl(c)) @ rot @ Matrix.Diagonal((d.length, w, z1 - z0, 1.0))
        res = bmesh.ops.create_cube(self.bm, size=1.0, matrix=mat)
        self._tag(res["verts"], part)

    def _tag(self, verts, part):
        idx = self._slot(part)
        vs = set(verts)
        for f in self.bm.faces:
            if all(v in vs for v in f.verts):
                f.material_index = idx

    def finish(self, collection):
        me = bpy.data.meshes.new(self.name)
        self.bm.normal_update()
        hidden = wall_hidden if self.name.startswith("wall_") else roof_hidden if self.name == "roof" else None
        optimize(self.bm, self.name, hidden=hidden)
        self.bm.normal_update()
        self.bm.to_mesh(me)
        self.bm.free()
        for p in self.slots:
            me.materials.append(bpy.data.materials[p])
        for poly in me.polygons:
            poly.use_smooth = False
        ob = bpy.data.objects.new(self.name, me)
        collection.objects.link(ob)
        return ob


def scaled(ob, s, rise=None):
    """Bake a scale about the module origin into the mesh (the game reads mesh data only).
    s: horizontal, rise: vertical (default s)."""
    rise = s if rise is None else rise
    ob.data.transform(Matrix.Diagonal((s, s, rise, 1.0)))  # Blender z is Godot y (up)
    return ob


# ---------------------------------------------------------------- facade pieces

def wall_hidden(f, eps=1e-3):
    """Faces of a facade storey that only show from inside the building (main.gd only builds
    facades on faces with no tile of the same building beyond; the roof, the storey above or
    the face round the corner covers the rest):
      - every face looking into the building (Godot -Z)
      - the slab's top, under the next storey / roof / parapet
      - the slab's ends at the tile edge, against the next tile's slab or the corner facade
    Trim and plinth that stick out past the facade are kept."""
    g = [(v.co.x, v.co.z, -v.co.y) for v in f.verts]  # Godot coords
    n = (f.normal.x, f.normal.z, -f.normal.y)
    in_slab = all(WALL_IN - eps <= p[2] <= H + eps for p in g)
    if n[2] < -0.999:
        return True
    if n[1] > 0.999 and in_slab and all(abs(p[1] - FLOOR) < eps for p in g):
        return True
    if abs(n[0]) > 0.999 and in_slab and all(abs(abs(p[0]) - H) < eps for p in g):
        return True
    return False


def roof_hidden(f, eps=1e-3):
    """The roof slab's edges: where they show, they lie in the plane of the top storey's
    facade (same faces, flickering); elsewhere they are inside the building."""
    n = (f.normal.x, f.normal.z, -f.normal.y)
    return abs(n[0]) > 0.999 or abs(n[2]) > 0.999


WALL_IN = H - 0.16   # inner face of the facade slab (outer face is the tile edge, z = H)
GLASS_Z = H - 0.11   # glass sits 0.11 m back from the facade: a readable recess


def facade_with_openings(b, openings, y_band=(0.0, FLOOR), part="wall"):
    """Facade slab across x in [-H, H] with rectangular holes.
    openings: list of (x0, x1, y0, y1). Holes must not overlap and share the same y range per column."""
    y0, y1 = y_band
    xs = sorted({-H, H, *[o[0] for o in openings], *[o[1] for o in openings]})
    for xa, xb in zip(xs, xs[1:]):
        hole = next((o for o in openings if o[0] <= xa + 1e-6 and o[1] >= xb - 1e-6), None)
        if hole is None:
            b.box(part, xa, xb, y0, y1, WALL_IN, H)
        else:
            b.box(part, xa, xb, y0, hole[2], WALL_IN, H)
            b.box(part, xa, xb, hole[3], y1, WALL_IN, H)


def window(b, cx, w, y0, y1, mullion=True):
    """Glass, frame, sill and lintel for an opening centred at cx."""
    x0, x1 = cx - w / 2, cx + w / 2
    b.box("glass", x0, x1, y0, y1, GLASS_Z - 0.02, GLASS_Z)
    f = 0.035  # frame bars inside the reveal
    b.box("trim", x0, x1, y0, y0 + f, GLASS_Z, GLASS_Z + 0.03)
    b.box("trim", x0, x1, y1 - f, y1, GLASS_Z, GLASS_Z + 0.03)
    b.box("trim", x0, x0 + f, y0, y1, GLASS_Z, GLASS_Z + 0.03)
    b.box("trim", x1 - f, x1, y0, y1, GLASS_Z, GLASS_Z + 0.03)
    if mullion:
        b.box("trim", cx - 0.015, cx + 0.015, y0, y1, GLASS_Z, GLASS_Z + 0.025)
        b.box("trim", x0, x1, (y0 + y1) / 2 + 0.04, (y0 + y1) / 2 + 0.07, GLASS_Z, GLASS_Z + 0.025)
    # Sill sticks out of the facade so the window reads from the iso camera.
    b.box("trim", x0 - 0.05, x1 + 0.05, y0 - 0.045, y0, GLASS_Z, H + 0.07)
    # Lintel, slightly proud of the wall.
    b.box("trim", x0 - 0.04, x1 + 0.04, y1, y1 + 0.05, H - 0.01, H + 0.025)


def storey_band(b, plinth=False):
    """Ledge between storeys (a full-width trim strip), or a darker plinth on the ground floor.
    Extended past the tile edge so neighbouring faces meet cleanly at corners."""
    e = 0.04
    if plinth:
        b.box("plinth", -H - e, H + e, 0.0, 0.22, H - 0.05, H + 0.035)
    else:
        b.box("trim", -H - e, H + e, 0.0, 0.05, H - 0.05, H + 0.04)


def wall_window_a(collection, ground):
    """Two mullioned windows per tile face (the classic look of the old shader)."""
    b = Builder("wall_window_a_g" if ground else "wall_window_a")
    w, wy0, wy1 = 0.6, 0.55, 1.4   # 1.0 x 1.4 m, sill at 0.9 m
    cxs = (-H * 0.5, H * 0.5)
    facade_with_openings(b, [(c - w / 2, c + w / 2, wy0, wy1) for c in cxs])
    for c in cxs:
        window(b, c, w, wy0, wy1)
    storey_band(b, plinth=ground)
    return b.finish(collection)


def wall_window_b(collection, ground):
    """One wide picture window with a flower box: breaks up the rhythm."""
    b = Builder("wall_window_b_g" if ground else "wall_window_b")
    w, wy0, wy1 = 1.1, 0.55, 1.4
    facade_with_openings(b, [(-w / 2, w / 2, wy0, wy1)])
    window(b, 0.0, w, wy0, wy1)
    b.box("trim", -0.17, -0.14, wy0, wy1, GLASS_Z, GLASS_Z + 0.025)
    b.box("trim", 0.14, 0.17, wy0, wy1, GLASS_Z, GLASS_Z + 0.025)
    # Pilasters at the face ends give the face some depth.
    for sx in (-1, 1):
        x = sx * (H - 0.09)
        b.box("trim", x - 0.07, x + 0.07, 0.0, FLOOR, H - 0.01, H + 0.03)
    storey_band(b, plinth=ground)
    return b.finish(collection)


def wall_door(collection):
    """Ground-floor entrance: recessed double door, canopy, step, small side windows."""
    b = Builder("wall_door")
    dw, dh = 0.8, 1.3                 # double door 1.35 x 2.2 m
    sw, sy0, sy1, scx = 0.26, 0.55, 1.3, H * 0.72
    facade_with_openings(b, [(-scx - sw / 2, -scx + sw / 2, sy0, sy1),
                             (-dw / 2, dw / 2, 0.0, dh),
                             (scx - sw / 2, scx + sw / 2, sy0, sy1)])
    window(b, -scx, sw, sy0, sy1, mullion=False)
    window(b, scx, sw, sy0, sy1, mullion=False)
    # Door leaves, recessed deeper than windows.
    dz = H - 0.14
    b.box("door", -dw / 2, -0.01, 0.0, dh - 0.03, dz - 0.02, dz)
    b.box("door", 0.01, dw / 2, 0.0, dh - 0.03, dz - 0.02, dz)
    b.box("glass", -dw / 2 + 0.06, -0.06, 0.7, dh - 0.09, dz, dz + 0.01)
    b.box("glass", 0.06, dw / 2 - 0.06, 0.7, dh - 0.09, dz, dz + 0.01)
    b.box("trim", -dw / 2 - 0.06, dw / 2 + 0.06, dh, dh + 0.06, H - 0.01, H + 0.03)
    for sx in (-1, 1):
        x = sx * (dw / 2 + 0.03)
        b.box("trim", x - 0.03, x + 0.03, 0.0, dh, H - 0.01, H + 0.03)
    # Canopy on two brackets and a front step.
    b.box("metal", -dw / 2 - 0.14, dw / 2 + 0.14, 1.46, 1.5, H, H + 0.4)
    b.box("trim", -dw / 2 - 0.14, dw / 2 + 0.14, 1.43, 1.46, H + 0.37, H + 0.4)
    for sx in (-1, 1):
        x = sx * (dw / 2 + 0.08)
        b.box("metal", x - 0.015, x + 0.015, 1.3, 1.46, H, H + 0.04)
    b.box("plinth", -dw / 2 - 0.1, dw / 2 + 0.1, 0.0, 0.05, H, H + 0.2)
    # House number plaque (reads as a lit dot at night via glass id).
    b.box("trim", dw / 2 + 0.06, dw / 2 + 0.16, 0.95, 1.03, H, H + 0.015)
    # The plinth runs either side of the door only.
    e = 0.04
    b.box("plinth", -H - e, -dw / 2 - 0.06, 0.0, 0.22, H - 0.05, H + 0.035)
    b.box("plinth", dw / 2 + 0.06, H + e, 0.0, 0.22, H - 0.05, H + 0.035)
    return b.finish(collection)


# ---------------------------------------------------------------- farm

def braced(b, x0, x1, y0, y1, z, frame="trim", w=0.07):
    """Frame and St Andrew's cross on a board door, as on barn doors."""
    b.box(frame, x0, x1, y0, y0 + w, z, z + 0.03)
    b.box(frame, x0, x1, y1 - w, y1, z, z + 0.03)
    b.box(frame, x0, x0 + w, y0 + w, y1 - w, z, z + 0.03)
    b.box(frame, x1 - w, x1, y0 + w, y1 - w, z, z + 0.03)
    k = w * 0.6
    b.bar(frame, (x0 + k, y0 + k), (x1 - k, y1 - k), w * 0.8, z, z + 0.022)
    b.bar(frame, (x0 + k, y1 - k), (x1 - k, y0 + k), w * 0.8, z, z + 0.018)


def corner_boards(b):
    for sx in (-1, 1):
        x = sx * (H - 0.05)
        b.box("trim", x - 0.05, x + 0.05, 0.0, FLOOR, H - 0.01, H + 0.03)


def wall_barn(collection):
    b = Builder("wall_barn")
    facade_with_openings(b, [], part="boards")
    b.box("boards", -H, H, 0.86, 0.94, H - 0.01, H + 0.025)  # rail across the boards
    return b.finish(collection)


def wall_barn_window(collection):
    b = Builder("wall_barn_window")
    facade_with_openings(b, [(-0.35, 0.35, 0.75, 1.35)], part="boards")
    window(b, 0.0, 0.7, 0.75, 1.35)
    return b.finish(collection)


def wall_barn_door(collection):
    """Double door for a tractor: two braced leaves on a rail."""
    b = Builder("wall_barn_door")
    facade_with_openings(b, [], part="boards")
    z = H + 0.01
    for (x0, x1) in ((-0.82, -0.01), (0.01, 0.82)):
        b.box("boards", x0, x1, 0.03, 1.55, H, z + 0.02)
        braced(b, x0, x1, 0.03, 1.55, z + 0.02, w=0.09)
    b.box("metal", -0.95, 0.95, 1.6, 1.65, H, H + 0.06)  # the rail the leaves hang on
    b.box("trim", -0.95, 0.95, 1.66, 1.74, H - 0.01, H + 0.09)
    b.box("plinth", -0.9, 0.9, 0.0, 0.03, H, H + 0.22)
    return b.finish(collection)


def wall_barn_loft(collection):
    """Above the double door: the hatch of the hayloft, half open on hay, and the hoist beam."""
    b = Builder("wall_barn_loft")
    facade_with_openings(b, [(-0.42, 0.42, 0.45, 1.3)], part="boards")
    b.box("rubble", -0.42, 0.42, 0.45, 1.3, GLASS_Z - 0.04, GLASS_Z - 0.02)
    b.box("hay", -0.4, 0.4, 0.45, 0.85, GLASS_Z - 0.02, H - 0.02)
    b.box("hay", -0.25, 0.3, 0.85, 1.02, GLASS_Z - 0.02, H - 0.04)
    for (x0, x1) in ((-0.88, -0.46), (0.46, 0.88)):  # the leaves, folded back on the wall
        b.box("boards", x0, x1, 0.45, 1.3, H, H + 0.02)
        braced(b, x0, x1, 0.45, 1.3, H + 0.02, w=0.06)
    b.box("beam", -0.05, 0.05, 1.48, 1.58, H - 0.05, H + 0.5)
    b.cyl("metal", 0.0, H + 0.42, 1.2, 1.48, 0.015, 6)
    b.box("metal", -0.05, 0.05, 1.14, 1.2, H + 0.38, H + 0.46)
    return b.finish(collection)


def wall_stable_box(collection):
    """A horse box: the lower half of the door shut, the upper half open."""
    b = Builder("wall_stable_box")
    facade_with_openings(b, [(-0.42, 0.42, 0.0, 1.45)], part="boards")
    b.box("rubble", -0.42, 0.42, 0.0, 1.45, GLASS_Z - 0.04, GLASS_Z - 0.02)
    b.box("boards", -0.42, 0.42, 0.03, 0.78, GLASS_Z, H - 0.02)
    braced(b, -0.42, 0.42, 0.03, 0.78, H - 0.02, w=0.07)
    b.box("boards", 0.48, 0.94, 0.8, 1.45, H, H + 0.02)  # the upper leaf, folded back
    braced(b, 0.48, 0.94, 0.8, 1.45, H + 0.02, w=0.06)
    b.box("beam", -0.5, 0.5, 1.45, 1.53, H - 0.01, H + 0.04)
    b.box("hay", -0.4, 0.4, 0.0, 0.05, H, H + 0.25)
    return b.finish(collection)


def wall_stable(collection):
    b = Builder("wall_stable")
    facade_with_openings(b, [(-0.4, 0.4, 1.05, 1.4)], part="boards")
    window(b, 0.0, 0.8, 1.05, 1.4, mullion=False)
    b.box("beam", -0.02, 0.02, 1.05, 1.4, GLASS_Z, GLASS_Z + 0.03)
    return b.finish(collection)


def timber(b, posts, low=0.0):
    """Half-timbering: sill and head beams, posts, and a brace from the outer posts."""
    z0, z1 = H - 0.01, H + 0.022
    b.box("beam", -H - 0.03, H + 0.03, low, low + 0.1, z0, z1 + 0.01)
    b.box("beam", -H - 0.03, H + 0.03, FLOOR - 0.1, FLOOR, z0, z1 + 0.01)
    for x in posts:
        b.box("beam", x - 0.05, x + 0.05, low + 0.1, FLOOR - 0.1, z0, z1)


def wall_farm(collection, ground):
    b = Builder("wall_farm_g" if ground else "wall_farm")
    low = 0.24 if ground else 0.0
    w, y0, y1 = 0.6, 0.62, 1.4
    facade_with_openings(b, [(-w / 2, w / 2, y0, y1)])
    window(b, 0.0, w, y0, y1)
    timber(b, (-H + 0.05, -0.42, 0.42, H - 0.05), low)
    for sx in (-1, 1):
        b.bar("beam", (sx * 0.9, low + 0.12), (sx * 0.47, 1.66), 0.08, H - 0.01, H + 0.016)
        # Shutters
        b.box("shutter", min(sx * 0.33, sx * 0.55), max(sx * 0.33, sx * 0.55), y0, y1, H + 0.02, H + 0.045)
    if ground:
        b.box("plinth", -H - 0.04, H + 0.04, 0.0, 0.24, H - 0.05, H + 0.035)
    else:
        b.box("flowers", -0.34, 0.34, y0 - 0.02, y0 + 0.08, H + 0.02, H + 0.14)
        b.box("door", -0.36, 0.36, y0 - 0.12, y0 - 0.02, H, H + 0.16)
    return b.finish(collection)


def wall_farm_door(collection):
    b = Builder("wall_farm_door")
    facade_with_openings(b, [(-0.36, 0.36, 0.0, 1.35)])
    b.box("door", -0.36, 0.36, 0.0, 1.35, H - 0.14, H - 0.11)
    b.box("glass", -0.2, 0.2, 0.9, 1.22, H - 0.11, H - 0.1)
    b.bar("beam", (-0.34, 0.12), (0.34, 0.8), 0.06, H - 0.11, H - 0.09)
    for sx in (-1, 1):
        b.box("beam", sx * 0.41 - 0.05, sx * 0.41 + 0.05, 0.0, FLOOR - 0.1, H - 0.01, H + 0.03)
        b.box("beam", sx * (H - 0.05) - 0.05, sx * (H - 0.05) + 0.05, 0.24, FLOOR - 0.1, H - 0.01, H + 0.022)
        b.bar("beam", (sx * 0.5, 0.3), (sx * 0.9, 1.66), 0.08, H - 0.01, H + 0.016)
        b.box("plinth", min(sx * 0.46, sx * 1.04), max(sx * 0.46, sx * 1.04), 0.0, 0.24, H - 0.05, H + 0.035)
    b.box("beam", -0.46, 0.46, 1.35, 1.45, H - 0.01, H + 0.03)
    b.box("beam", -H - 0.03, H + 0.03, FLOOR - 0.1, FLOOR, H - 0.01, H + 0.032)
    b.box("plinth", -0.5, 0.5, 0.0, 0.06, H, H + 0.3)
    return b.finish(collection)


# ---------------------------------------------------------------- roof pieces

def roof(collection):
    b = Builder("roof")
    b.box("roof", -H, H, -0.12, 0.0, -H, H)
    return b.finish(collection)


def parapet(collection):
    b = Builder("parapet")
    t = 0.12
    b.box("wall", -H, H, 0.0, 0.3, H - t, H)
    b.box("trim", -H - 0.03, H + 0.03, 0.3, 0.35, H - t - 0.02, H + 0.035)  # coping
    return b.finish(collection)


def prop_ac(collection):
    b = Builder("prop_ac")
    b.box("metal", -0.3, 0.3, 0.0, 0.05, -0.22, 0.22)  # curb
    b.box("metal", -0.26, 0.26, 0.05, 0.34, -0.19, 0.19)
    b.cyl("roof", 0.0, 0.0, 0.34, 0.36, 0.14, 12)  # fan shroud
    b.box("trim", -0.13, 0.13, 0.36, 0.37, -0.01, 0.01)  # fan blade bar
    b.box("roof", 0.26, 0.27, 0.08, 0.3, -0.15, 0.15)  # grille side
    return b.finish(collection)


def prop_vents(collection):
    b = Builder("prop_vents")
    for (x, z, hgt) in ((-0.15, 0.1, 0.32), (0.12, -0.08, 0.22), (0.05, 0.22, 0.18)):
        b.cyl("metal", x, z, 0.0, hgt, 0.05, 8)
        b.cyl("roof", x, z, hgt, hgt + 0.03, 0.075, 8)
    b.box("trim", -0.35, -0.12, 0.0, 0.16, -0.35, -0.12)  # roof hatch
    b.box("metal", -0.34, -0.13, 0.16, 0.18, -0.34, -0.13)
    return b.finish(collection)


def prop_tank(collection):
    """Water tank on legs: the classic city-roof silhouette."""
    b = Builder("prop_tank")
    for (x, z) in ((-0.2, -0.2), (0.2, -0.2), (-0.2, 0.2), (0.2, 0.2)):
        b.box("metal", x - 0.025, x + 0.025, 0.0, 0.35, z - 0.025, z + 0.025)
    b.box("metal", -0.26, 0.26, 0.33, 0.37, -0.26, 0.26)
    b.cyl("door", 0.0, 0.0, 0.37, 0.95, 0.3, 14)  # wooden barrel
    for y in (0.5, 0.7, 0.88):
        b.cyl("metal", 0.0, 0.0, y, y + 0.025, 0.315, 14)
    b.box("roof", -0.32, 0.32, 0.95, 1.05, -0.32, 0.32, rot_y=math.radians(45))  # cap
    return b.finish(collection)


def prop_skylight(collection):
    b = Builder("prop_skylight")
    b.box("trim", -0.4, 0.4, 0.0, 0.1, -0.25, 0.25)
    b.box("glass", -0.36, 0.36, 0.1, 0.14, -0.21, 0.21)
    b.box("trim", -0.015, 0.015, 0.1, 0.16, -0.21, 0.21)
    return b.finish(collection)


def rubble(collection):
    """Collapsed tile: charred heap, broken wall stubs and a bent beam. About 0.3 m tall."""
    b = Builder("rubble")
    rng = random.Random(7)
    b.box("rubble", -H, H, 0.0, 0.08, -H, H)
    for _ in range(26):
        sx, sz = rng.uniform(0.15, 0.5), rng.uniform(0.15, 0.5)
        sy = rng.uniform(0.06, 0.2)
        cx, cz = rng.uniform(-0.75, 0.75), rng.uniform(-0.75, 0.75)
        y0 = rng.uniform(0.04, 0.12)
        b.box("rubble", cx - sx / 2, cx + sx / 2, y0, y0 + sy, cz - sz / 2, cz + sz / 2,
              rot_y=rng.uniform(0, math.pi))
    # Broken wall stubs at two corners and a fallen beam.
    b.box("wall", -H, -H + 0.16, 0.0, 0.45, -H, -0.3)
    b.box("wall", 0.4, H, 0.0, 0.3, H - 0.16, H)
    b.box("rubble", -0.7, 0.6, 0.18, 0.26, -0.05, 0.05, rot_y=math.radians(25))
    b.box("metal", -0.4, 0.5, 0.24, 0.28, 0.25, 0.29, rot_y=math.radians(-15))
    return b.finish(collection)


# ---------------------------------------------------------------- preview

def place(src, coll, x, y, z, rot_deg=0.0):
    """Linked duplicate at Godot position, rotated around Godot Y (rot 0 = facing +Z)."""
    ob = src.copy()
    coll.objects.link(ob)
    ob.location = (x, -z, y)
    ob.rotation_euler = (0, 0, math.radians(rot_deg))
    return ob


def build_preview(kit, coll):
    """A 3x2-tile, 3-storey building plus a 2x2 two-storey one and a rubble tile."""
    rot = {(0, 1): 0, (1, 0): 90, (0, -1): 180, (-1, 0): -90}

    def building(tiles, storeys, door_tile, door_dir, ox, oz):
        tset = set(tiles)
        for (tx, tz) in tiles:
            px, pz = ox + tx * TILE, oz + tz * TILE
            for d, r in rot.items():
                if (tx + d[0], tz + d[1]) in tset:
                    continue
                for s in range(storeys):
                    if s == 0 and (tx, tz) == door_tile and d == door_dir:
                        name = "wall_door"
                    else:
                        alt = (tx * 3 + tz * 5 + r) % 3 == 0
                        name = ("wall_window_b" if alt else "wall_window_a") + ("_g" if s == 0 else "")
                    place(kit[name], coll, px, s * FLOOR, pz, r)
                place(kit["parapet"], coll, px, storeys * FLOOR, pz, r)
            place(kit["roof"], coll, px, storeys * FLOOR, pz)
        return storeys * FLOOR

    top = building([(x, z) for x in range(3) for z in range(2)], 3, (1, 1), (0, 1), 0.0, 0.0)
    place(kit["prop_tank"], coll, 0.0, top, 0.0)
    place(kit["prop_ac"], coll, 2.0, top, 0.3)
    place(kit["prop_vents"], coll, 4.0, top, 2.0)
    place(kit["prop_skylight"], coll, 2.0, top, 2.2, 90)
    top2 = building([(x, z) for x in range(2) for z in range(2)], 2, (0, 1), (-1, 0), 8.0, 0.0)
    place(kit["prop_ac"], coll, 10.0, top2, 2.0, 90)
    place(kit["rubble"], coll, 6.5, 0.0, 4.5)
    # Ground plane.
    b = Builder("ground")
    b.box("plinth", -3, 13, -0.05, 0.0, -3, 7)
    b.finish(coll)


def render_preview(path):
    scene = bpy.context.scene
    cam_data = bpy.data.cameras.new("cam")
    cam_data.type = "ORTHO"
    cam_data.ortho_scale = 15.0
    cam = bpy.data.objects.new("cam", cam_data)
    scene.collection.objects.link(cam)
    # Isometric-ish view from the +X/+Z corner (Godot), i.e. Blender +X / -Y.
    target = Vector((5.0, -2.5, 1.0))
    cam.location = target + Vector((14, -14, 13))
    cam.rotation_euler = (target - cam.location).to_track_quat("-Z", "Y").to_euler()
    scene.camera = cam
    sun_data = bpy.data.lights.new("sun", "SUN")
    sun_data.energy = 3.5
    sun = bpy.data.objects.new("sun", sun_data)
    sun.rotation_euler = (math.radians(50), math.radians(10), math.radians(30))
    scene.collection.objects.link(sun)
    world = bpy.data.worlds.new("w")
    world.color = (0.55, 0.6, 0.68)
    scene.world = world
    scene.render.engine = "BLENDER_WORKBENCH"
    shading = scene.display.shading
    shading.light = "STUDIO"
    shading.color_type = "MATERIAL"
    shading.show_shadows = True
    shading.show_cavity = True
    shading.cavity_type = "BOTH"
    scene.render.resolution_x = 1600
    scene.render.resolution_y = 1000
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)


# ---------------------------------------------------------------- main

def main():
    reset_scene()
    kit_coll = bpy.data.collections.new("kit")
    bpy.context.scene.collection.children.link(kit_coll)
    kit = {}
    for ob in (wall_window_a(kit_coll, False), wall_window_a(kit_coll, True),
               wall_window_b(kit_coll, False), wall_window_b(kit_coll, True),
               wall_door(kit_coll), roof(kit_coll), parapet(kit_coll),
               scaled(prop_ac(kit_coll), PROP_SCALE), scaled(prop_vents(kit_coll), PROP_SCALE),
               scaled(prop_tank(kit_coll), PROP_SCALE), scaled(prop_skylight(kit_coll), 1.25, PROP_SCALE),
               scaled(rubble(kit_coll), 1.0, RUBBLE_RISE),
               wall_barn(kit_coll), wall_barn_window(kit_coll), wall_barn_door(kit_coll), wall_barn_loft(kit_coll),
               wall_stable(kit_coll), wall_stable_box(kit_coll),
               wall_farm(kit_coll, False), wall_farm(kit_coll, True), wall_farm_door(kit_coll)):
        kit[ob.name] = ob
    # Spread the kit out in the .blend so it is easy to inspect by hand (export resets nothing:
    # main.gd only reads mesh data, never object positions).
    for k, ob in enumerate(kit.values()):
        ob.location = ((k % 6) * 3.0, -(k // 6) * 3.0 - 10.0, 0.0)

    if OUT_GLB:
        bpy.ops.object.select_all(action="DESELECT")
        for ob in kit.values():
            ob.select_set(True)
        bpy.ops.export_scene.gltf(filepath=OUT_GLB, export_format="GLB", use_selection=True,
                                  export_yup=True, export_apply=False, export_materials="EXPORT")
        print("KIT_EXPORTED", OUT_GLB, sorted(kit))
    if OUT_PNG:
        prev = bpy.data.collections.new("preview")
        bpy.context.scene.collection.children.link(prev)
        build_preview(kit, prev)
        kit_coll.hide_render = True
        render_preview(OUT_PNG)
        print("PREVIEW_RENDERED", OUT_PNG)


main()
