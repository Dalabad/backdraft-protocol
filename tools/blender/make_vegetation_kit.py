"""Generate vegetation models for Backdraft Protocol: trees, bushes, rocks, grass tufts and burnt versions.

Run (from WSL):
  "/mnt/c/Program Files/Blender Foundation/Blender 5.3/blender.exe" --background --factory-startup \
      --python "$(wslpath -w tools/blender/make_vegetation_kit.py)" -- \
      "$(wslpath -w assets/vegetation)\\vegetation_kit.glb" ["$(wslpath -w preview_dir)\\vegetation.png"]

Authored in GODOT coordinates (Y up, game units), converted on the way in: Godot (x, y, z) -> Blender (x, -z, y).
Origin on the ground at the plant's base. A yard tile is 2 x 2 units (3.3 m). Trees are drawn small and
scaled up to their real height on export (TREE_SCALE; 0.6 units per metre, like the vehicles and
buildings); bushes, rocks and grass keep their drawn size.

Material NAMES are part ids read by scripts/world/vegetation.gd:
  leaf / leaf_hi   foliage (recoloured per plant; leaf_hi is the sunlit top, a lighter shade)
  trunk, bark_white, bark_mark, flower, rock, char, ember, wood (fresh cut wood), stalks, ears (crops)
Models:
  tree_round_a, tree_round_b, tree_pine, tree_birch   healthy trees: 6, 8, 9 and 8 m (3.6-5.4 units), each with a
                                                      clear trunk below the crown (about 2 m), so they stand close
                                                      to walls without poking into them
  tree_column                                         slim column tree (hornbeam / poplar), 8 m, crown about 1.8 m
                                                      across: planted where a wide tree would touch a building
  bush_a, bush_flower                                 low shrubs (~0.45 m)
  rock_a, rock_b                                      decoration, does not burn
  tree_dead, pine_dead, column_dead, bush_dead        after the tile burns out (dead trees as tall as live ones)
  tuft                                                grass tuft (one MultiMesh instance)
  crop                                                one unit of a row of ripe corn along Z, 0.6 units tall
                                                      (parts stalks and ears; one MultiMesh instance)
  stump                                               what a storm leaves of a snapped tree: a short trunk with a
                                                      splintered top and roots spreading over the ground
  log                                                 a sawn trunk piece lying along X, 1 unit long, cut ends in
                                                      fresh wood, origin under its middle
  brush                                               a pile of sawn-off leafy branches (about 1.1 x 0.8 units)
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

PARTS = {
    "leaf": (0.24, 0.5, 0.2, 1),
    "leaf_hi": (0.36, 0.6, 0.24, 1),
    "stalks": (0.66, 0.5, 0.2, 1),
    "ears": (0.92, 0.75, 0.32, 1),
    "trunk": (0.36, 0.24, 0.15, 1),
    "bark_white": (0.88, 0.86, 0.8, 1),
    "bark_mark": (0.12, 0.11, 0.1, 1),
    "flower": (0.95, 0.45, 0.6, 1),
    "rock": (0.55, 0.54, 0.5, 1),
    "char": (0.08, 0.07, 0.06, 1),
    "ember": (0.9, 0.3, 0.05, 1),
    "wood": (0.86, 0.7, 0.47, 1),
}

## Drawn size -> real size per tree model (heights 6, 8, 9, 8 m; dead trees match the live ones).
TREE_SCALE = {"tree_round_a": 2.45, "tree_round_b": 2.55, "tree_pine": 2.9, "tree_birch": 2.85,
              "tree_column": 2.6, "tree_dead": 2.5, "pine_dead": 2.9, "column_dead": 2.6}

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT_GLB = argv[0] if argv else None
OUT_PNG = argv[1] if len(argv) > 1 else None


def reset_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    for name, col in PARTS.items():
        m = bpy.data.materials.new(name)
        m.diffuse_color = col
        m.use_nodes = True
        bsdf = m.node_tree.nodes.get("Principled BSDF")
        if bsdf:
            bsdf.inputs["Base Color"].default_value = col


def bl(v):
    return Vector((v[0], -v[2], v[1]))


class Builder:
    def __init__(self, name, seed=1):
        self.name = name
        self.bm = bmesh.new()
        self.slots = []
        self.rng = random.Random(seed)

    def _tag(self, verts, part):
        if part not in self.slots:
            self.slots.append(part)
        idx = self.slots.index(part)
        vs = set(verts)
        for f in self.bm.faces:
            if f.verts[0] in vs and all(v in vs for v in f.verts):
                f.material_index = idx

    def blob(self, part, c, r, sy=1.0, jitter=0.18, subdiv=1):
        """Lumpy low-poly ball: an icosphere with each vertex pushed in or out a little."""
        mat = Matrix.Translation(bl(c)) @ Matrix.Diagonal((r, r, r * sy, 1.0))
        res = bmesh.ops.create_icosphere(self.bm, subdivisions=subdiv, radius=1.0, matrix=mat)
        centre = bl(c)
        for v in res["verts"]:
            d = v.co - centre
            v.co = centre + d * (1.0 + self.rng.uniform(-jitter, jitter))
        self._tag(res["verts"], part)

    def gem(self, part, c, r):
        """Tiny flower head: two four-sided pyramids base to base (8 triangles, not an icosphere's 20)."""
        for up in (1, -1):
            mat = (Matrix.Translation(bl(c)) @ Matrix.Rotation(math.radians(45), 4, "Z")
                   @ Matrix.Translation((0, 0, up * r / 2)) @ Matrix.Rotation(0 if up > 0 else math.pi, 4, "X"))
            res = bmesh.ops.create_cone(self.bm, cap_ends=False, segments=4, radius1=r, radius2=0.0,
                                        depth=r, matrix=mat)
            self._tag(res["verts"], part)

    def cone(self, part, base, r0, r1, length, tilt_x=0.0, tilt_z=0.0, segs=6, spin=0.0):
        """Cylinder/cone standing on `base`, then tilted (degrees) about Godot X and Z around its base."""
        # spin = yaw around the vertical axis, applied after the tilt so it turns the lean direction.
        rot = (Matrix.Rotation(math.radians(spin), 4, "Z")
               @ Matrix.Rotation(math.radians(tilt_z), 4, Vector((0, -1, 0)))
               @ Matrix.Rotation(math.radians(tilt_x), 4, "X"))
        mat = Matrix.Translation(bl(base)) @ rot @ Matrix.Translation((0, 0, length / 2))
        res = bmesh.ops.create_cone(self.bm, cap_ends=True, segments=segs, radius1=r0, radius2=r1,
                                    depth=length, matrix=mat)
        self._tag(res["verts"], part)
        # Tip position in Godot coords, so branches can continue from it.
        tip = mat @ Vector((0, 0, length / 2))
        return (tip.x, tip.z, -tip.y)

    def blade(self, part, base, h, w, lean, yaw):
        """Grass blade: a thin three-sided spike leaning outwards."""
        rot = (Matrix.Rotation(math.radians(yaw), 4, "Z") @ Matrix.Rotation(math.radians(lean), 4, "X"))
        mat = Matrix.Translation(bl(base)) @ rot @ Matrix.Translation((0, 0, h / 2))
        res = bmesh.ops.create_cone(self.bm, cap_ends=False, segments=3, radius1=w, radius2=0.0,
                                    depth=h, matrix=mat)
        self._tag(res["verts"], part)

    def finish(self, collection):
        me = bpy.data.meshes.new(self.name)
        k = TREE_SCALE.get(self.name, 1.0)
        if k != 1.0:
            bmesh.ops.scale(self.bm, vec=(k, k, k), verts=self.bm.verts)
        self.bm.normal_update()
        optimize(self.bm, self.name)
        self.bm.normal_update()
        self.bm.to_mesh(me)
        self.bm.free()
        for p in self.slots:
            me.materials.append(bpy.data.materials[p])
        ob = bpy.data.objects.new(self.name, me)
        collection.objects.link(ob)
        return ob


# ---------------------------------------------------------------- trees

def branchy_trunk(b, part, height, r, branches):
    """Trunk with a few angled limbs; returns the list of limb tips (canopy anchor points)."""
    top = b.cone(part, (0, 0, 0), r, r * 0.7, height)
    tips = [top]
    for (tx, tz, frac, length) in branches:
        start = (0, height * frac, 0)
        tips.append(b.cone(part, start, r * 0.55, r * 0.3, length, tilt_x=tx, tilt_z=tz, segs=5))
    return tips


def tree_round(coll, name, seed, tall):
    b = Builder(name, seed)
    h = 0.85 if tall else 0.6
    tips = branchy_trunk(b, "trunk", h, 0.07, [(35, 20, 0.82, 0.34), (-30, -35, 0.9, 0.3), (10, -50, 0.78, 0.28)])
    # Canopy: a big core blob plus smaller blobs on each limb; lighter blobs on top catch the sun.
    cy = h + (0.42 if tall else 0.38)
    b.blob("leaf", (0, cy, 0), 0.5 if not tall else 0.42, sy=0.85 if not tall else 1.15)
    for (x, y, z) in tips[1:]:
        b.blob("leaf", (x * 1.1, y + 0.16, z * 1.1), b.rng.uniform(0.26, 0.33))
    for k in range(3):
        a = k * 2.1 + b.rng.uniform(-0.3, 0.3)
        b.blob("leaf_hi", (math.cos(a) * 0.2, cy + (0.36 if tall else 0.26), math.sin(a) * 0.2),
               b.rng.uniform(0.2, 0.27))
    return b.finish(coll)


def tree_pine(coll):
    b = Builder("tree_pine", 3)
    b.cone("trunk", (0, 0, 0), 0.065, 0.045, 0.6)
    # Three tiers of drooping skirts, each a lumpy cone, light tip on top.
    for (y, r, h, part) in ((0.5, 0.45, 0.6, "leaf"), (0.86, 0.38, 0.55, "leaf"), (1.18, 0.29, 0.52, "leaf_hi")):
        b.cone(part, (0, y, 0), r, 0.04, h, segs=7, spin=b.rng.uniform(0, 60))
    b.cone("leaf_hi", (0, 1.55, 0), 0.14, 0.0, 0.3, segs=6)
    return b.finish(coll)


def tree_birch(coll):
    b = Builder("tree_birch", 4)
    top = b.cone("bark_white", (0, 0, 0), 0.045, 0.034, 1.05, tilt_z=4, segs=6)
    for y in (0.2, 0.42, 0.66, 0.85):  # dark bark marks
        b.cone("bark_mark", (0.003 * y, y, 0), 0.047, 0.047, 0.03, segs=6)
    b.cone("bark_white", (0, 0.7, 0), 0.03, 0.02, 0.35, tilt_x=40, segs=5)
    b.cone("bark_white", (0, 0.8, 0), 0.03, 0.02, 0.3, tilt_x=-35, tilt_z=30, segs=5)
    # Airy, tall canopy of several small blobs.
    for k, (x, y, z, r) in enumerate(((0.05, 1.1, 0.0, 0.3), (-0.15, 0.95, 0.12, 0.24), (0.2, 0.92, -0.1, 0.23),
                                      (0.0, 1.35, 0.05, 0.24), (0.12, 0.88, 0.16, 0.17), (-0.08, 1.5, -0.04, 0.16))):
        b.blob("leaf_hi" if k in (3, 5) else "leaf", (x, y, z), r, sy=1.2)
    return b.finish(coll)


def tree_column(coll):
    """Slim column tree: a straight trunk, clear for the first metre, then a tall narrow crown of
    stacked blobs (a fastigiate hornbeam or poplar), lighter at the top."""
    b = Builder("tree_column", 14)
    b.cone("trunk", (0, 0, 0), 0.055, 0.035, 0.75, segs=6)
    for k, (y, r) in enumerate(((0.62, 0.17), (0.85, 0.21), (1.08, 0.21), (1.3, 0.19), (1.5, 0.15), (1.66, 0.1))):
        b.blob("leaf_hi" if k >= 4 else "leaf", (b.rng.uniform(-0.02, 0.02), y, b.rng.uniform(-0.02, 0.02)), r,
               sy=1.35, jitter=0.14)
    return b.finish(coll)


def column_dead(coll):
    """A column tree after a fire: the charred trunk with short upright limbs."""
    b = Builder("column_dead", 15)
    b.cone("char", (0, 0, 0), 0.055, 0.02, 1.5, segs=5)
    for y, ang in ((0.7, 0), (0.95, 130), (1.15, 250), (1.3, 60)):
        b.cone("char", (0, y, 0), 0.018, 0.004, 0.3, tilt_x=25, segs=4, spin=ang)
    b.cone("ember", (0.0, 0.15, 0.06), 0.02, 0.0, 0.16, tilt_x=-8, segs=4)
    b.blob("char", (0, 0.02, 0), 0.16, sy=0.25, jitter=0.3)
    return b.finish(coll)


def tree_dead(coll, name, pine):
    """What is left after a fire: a charred trunk with bare limbs and a glowing split."""
    b = Builder(name, 9 if pine else 8)
    if pine:
        top = b.cone("char", (0, 0, 0), 0.065, 0.025, 1.3)
        for (y, ang) in ((0.62, 0), (0.82, 120), (0.98, 240), (1.12, 60)):
            b.cone("char", (0, y, 0), 0.025, 0.005, 0.3 - y * 0.12, tilt_x=75, segs=4, spin=ang)
            b.cone("char", (0, y + 0.05, 0), 0.02, 0.005, 0.22, tilt_x=70, segs=4, spin=ang + 150)
    else:
        tips = branchy_trunk(b, "char", 0.7, 0.07, [(40, 25, 0.8, 0.4), (-35, -40, 0.88, 0.36), (15, -60, 0.75, 0.28)])
        for (x, y, z) in tips[1:]:
            b.cone("char", (x, y, z), 0.025, 0.005, 0.2, tilt_x=b.rng.uniform(-40, 40), tilt_z=b.rng.uniform(-40, 40), segs=4)
    b.cone("ember", (0.0, 0.15, 0.085), 0.025, 0.0, 0.18, tilt_x=-8, segs=4)
    b.blob("char", (0, 0.02, 0), 0.22, sy=0.25, jitter=0.3)  # ash at the base
    return b.finish(coll)


# ---------------------------------------------------------------- shrubs, rocks, grass

def bush(coll, name, flowers):
    b = Builder(name, 5 if flowers else 6)
    pts = [(0, 0.2, 0, 0.26), (0.22, 0.15, 0.08, 0.2), (-0.18, 0.14, 0.12, 0.19), (0.05, 0.14, -0.2, 0.2)]
    for k, (x, y, z, r) in enumerate(pts):
        b.blob("leaf_hi" if k == 0 else "leaf", (x, y, z), r, sy=0.85)
    if flowers:
        for _ in range(9):
            a = b.rng.uniform(0, math.tau)
            rr = b.rng.uniform(0.1, 0.28)
            b.gem("flower", (math.cos(a) * rr, b.rng.uniform(0.26, 0.4), math.sin(a) * rr), 0.05)
    return b.finish(coll)


def bush_dead(coll):
    b = Builder("bush_dead", 7)
    b.blob("char", (0, 0.03, 0), 0.3, sy=0.2, jitter=0.3)
    for k in range(6):
        b.cone("char", (b.rng.uniform(-0.1, 0.1), 0.03, b.rng.uniform(-0.1, 0.1)), 0.018, 0.004, 0.25,
               tilt_x=b.rng.uniform(-45, 45), tilt_z=b.rng.uniform(-45, 45), segs=4)
    return b.finish(coll)


def rock(coll, name, seed):
    b = Builder(name, seed)
    b.blob("rock", (0, 0.08, 0), 0.2, sy=0.6, jitter=0.25, subdiv=1)
    b.blob("rock", (0.18, 0.04, 0.08), 0.11, sy=0.6, jitter=0.25, subdiv=0)
    return b.finish(coll)


def crop(coll):
    """A row of corn: the stalks as one ragged hedge, the ears as spikes leaning out of its top."""
    b = Builder("crop", 31)
    n = 4
    cuts = []
    for k in range(n + 1):
        z = -0.5 + k / n
        h = 0.4 if k in (0, n) else 0.4 + b.rng.uniform(-0.05, 0.05)
        cuts.append([b.bm.verts.new(bl(v)) for v in ((-0.12, 0, z), (-0.16, h, z), (0.16, h, z), (0.12, 0, z))])
    faces = []
    for a, c in zip(cuts, cuts[1:]):
        for i in range(3):
            faces.append(b.bm.faces.new((a[i], a[i + 1], c[i + 1], c[i])))
    for end in (cuts[0], cuts[-1][::-1]):
        faces.append(b.bm.faces.new(end))
    bmesh.ops.recalc_face_normals(b.bm, faces=faces)
    b._tag([v for c in cuts for v in c], "stalks")
    for k in range(8):
        x = -0.08 if k % 2 else 0.08
        b.blade("ears", (x + b.rng.uniform(-0.03, 0.03), 0.34, -0.44 + k * 0.125), b.rng.uniform(0.22, 0.32), 0.06,
                b.rng.uniform(4, 20), b.rng.uniform(0, 360))
    return b.finish(coll)


def tuft(coll):
    b = Builder("tuft", 11)
    for k in range(6):
        yaw = k * 60 + b.rng.uniform(-20, 20)
        b.blade("leaf", (0, 0, 0), b.rng.uniform(0.22, 0.36), 0.035, b.rng.uniform(12, 30), yaw)
    return b.finish(coll)


# ---------------------------------------------------------------- fallen tree (storm damage)

def stump(coll):
    """The stump a snapped tree leaves: bark sides, a light splintered break on top, three roots."""
    b = Builder("stump", 21)
    b.cone("trunk", (0, 0, 0), 0.17, 0.15, 0.3, segs=7)
    b.cone("wood", (0, 0.3, 0), 0.14, 0.12, 0.02, segs=7)
    for k in range(5):  # splinters standing up from the break
        a = k * 1.3 + b.rng.uniform(-0.2, 0.2)
        r = b.rng.uniform(0.03, 0.1)
        b.cone("wood", (math.cos(a) * r, 0.31, math.sin(a) * r), 0.03, 0.0, b.rng.uniform(0.1, 0.22),
               tilt_x=b.rng.uniform(-12, 12), tilt_z=b.rng.uniform(-12, 12), segs=4)
    for k in range(3):  # roots spreading out over the ground
        b.cone("trunk", (0, 0.06, 0), 0.06, 0.015, 0.34, tilt_x=72, segs=5, spin=k * 120 + 20)
    return b.finish(coll)


def log(coll):
    """A sawn trunk piece lying along X: bark all round, fresh wood at both cut ends, a stub of a branch."""
    b = Builder("log", 22)
    r = 0.15
    b.cone("trunk", (-0.48, r, 0), r, r * 0.92, 0.96, tilt_z=-90, segs=8)
    b.cone("wood", (-0.5, r, 0), r * 0.92, r * 0.92, 0.02, tilt_z=-90, segs=8)
    b.cone("wood", (0.48, r, 0), r * 0.86, r * 0.86, 0.02, tilt_z=-90, segs=8)
    b.cone("trunk", (0.1, r * 1.7, 0), 0.04, 0.03, 0.14, tilt_x=10, segs=5)
    return b.finish(coll)


def brush(coll):
    """Sawn-off branches with their leaves, heaped up: a few sticks under leafy clumps."""
    b = Builder("brush", 23)
    for k in range(4):
        b.cone("trunk", (-0.45 + k * 0.08, 0.06, -0.2 + k * 0.13), 0.035, 0.012, 0.9, tilt_z=-82,
               spin=b.rng.uniform(-25, 25), segs=5)
    for k, (x, z, r) in enumerate(((-0.1, 0.0, 0.3), (0.25, 0.1, 0.26), (0.05, -0.25, 0.24), (-0.35, 0.18, 0.22),
                                   (0.38, -0.18, 0.2))):
        b.blob("leaf_hi" if k == 0 else "leaf", (x, 0.17, z), r, sy=0.6, jitter=0.22)
    return b.finish(coll)


# ---------------------------------------------------------------- preview

def render_preview(objs, path):
    scene = bpy.context.scene
    for k, ob in enumerate(objs):
        ob.location = ((k % 7) * 1.5, -(k // 7) * 1.8, 0)
    g = Builder("ground")
    res = bmesh.ops.create_grid(g.bm, x_segments=1, y_segments=1, size=7.0,
                                matrix=Matrix.Translation((4.5, -0.9, 0)))
    g._tag(res["verts"], "leaf")
    g.finish(scene.collection)
    cam_data = bpy.data.cameras.new("cam")
    cam_data.type = "ORTHO"
    cam_data.ortho_scale = 11.0
    cam = bpy.data.objects.new("cam", cam_data)
    scene.collection.objects.link(cam)
    target = Vector((4.5, -0.9, 0.6))
    cam.location = target + Vector((9, -12, 9))
    cam.rotation_euler = (target - cam.location).to_track_quat("-Z", "Y").to_euler()
    scene.camera = cam
    world = bpy.data.worlds.new("w")
    world.color = (0.55, 0.6, 0.68)
    scene.world = world
    scene.render.engine = "BLENDER_WORKBENCH"
    sh = scene.display.shading
    sh.light = "STUDIO"
    sh.color_type = "MATERIAL"
    sh.show_shadows = True
    sh.show_cavity = True
    scene.render.resolution_x = 1600
    scene.render.resolution_y = 900
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)


def main():
    reset_scene()
    coll = bpy.data.collections.new("veg")
    bpy.context.scene.collection.children.link(coll)
    objs = [tree_round(coll, "tree_round_a", 1, False), tree_round(coll, "tree_round_b", 2, True),
            tree_pine(coll), tree_birch(coll), bush(coll, "bush_a", False), bush(coll, "bush_flower", True),
            rock(coll, "rock_a", 12), tree_dead(coll, "tree_dead", False), tree_dead(coll, "pine_dead", True),
            bush_dead(coll), rock(coll, "rock_b", 13), tuft(coll), tree_column(coll), column_dead(coll),
            stump(coll), log(coll), brush(coll), crop(coll)]
    if OUT_GLB:
        bpy.ops.object.select_all(action="DESELECT")
        for ob in objs:
            ob.select_set(True)
        bpy.ops.export_scene.gltf(filepath=OUT_GLB, export_format="GLB", use_selection=True,
                                  export_yup=True, export_apply=False, export_materials="EXPORT")
        print("KIT_EXPORTED", OUT_GLB, [o.name for o in objs])
    if OUT_PNG:
        render_preview(objs, OUT_PNG)
        print("PREVIEW_RENDERED", OUT_PNG)


main()
