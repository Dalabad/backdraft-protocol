"""Generate the station decoration models for Backdraft Protocol: the station dog (a border collie)
and the station BBQ (grill, picnic table, parasol, deck), the old hydrant fountain and
the firefighter statue, the cat for the cat-in-a-tree call and the wheelie bin of the bin fire call.

Run (from WSL):
  "/mnt/c/Program Files/Blender Foundation/Blender 5.3/blender.exe" --background --factory-startup \
      --python "$(wslpath -w tools/blender/make_deco_kit.py)" -- \
      "$(wslpath -w assets/deco)\\deco_kit.glb" ["$(wslpath -w preview_dir)\\deco.png"]

Authored in GODOT coordinates (Y up), converted on the way in: Godot (x, y, z) -> Blender (x, -z, y).
Sizes are given in metres and drawn at real scale, 0.6 u per metre (1 u = 1.67 m), like the
real-scale vehicles in make_units_kit.py. The station dog is the exception: 0.9 u per metre (DOG_U),
1.5 times real scale, so that it reads at the game camera's distance.

Material NAMES are part ids read by scripts/world/deco_kit.gd, which assigns the in-game colours:
  coat, coat_hi     black fur and its lighter sheen (soft colour breakup on the back, thighs, tail)
  white, cream      white fur and its shaded tufts (ruff, chest, feathering, socks)
  nose, eye, eye_hi, tongue, collar, tag
  grill, steel, ember, sausage    the kettle grill, its grate, the glowing coals, the food
  wood, deck, deck_dk             picnic table, deck boards and the gaps between them
  canopy_red, canopy_white        the parasol
  hydrant, hydrant_cap            the old hydrant's red cast iron and its silver caps and nut
  stone, stone_dk, bronze, bronze_hi, plaque    the statue's plinth, the figure and its polished
                                                edges (helmets, coat bands, nozzle), the name plate
  cat_fur, cat_dk, cat_white, cat_eye, cat_nose    the ginger tabby: fur, its darker stripes, white
                                                   chest and paws, green eyes, pink nose and inner ears
  silo, silo_band, silo_dome, hay, hay_dk, water    the farm: silo, bales and their twine, trough
  bin, bin_dk, bin_in, tyre    the wheelie bin: green plastic, its darker rim, lid and handle, the
                               rubbish inside, the black wheels

The dog is a set of rigid parts, each drawn around its pivot (the glTF node translation), in the
standing rest pose with the legs straight down, facing -Z (approved preview: design canvas Round 25,
boards Dog 1-3, rig B). scripts/world/station_deco.gd holds the matching pivot table and poses them:
  dog_body          body, white chest bib and belly tufts; the rig root (origin on the ground)
  dog_head          neck, white ruff, red collar with its tag, head, ears, face (pivot at the neck)
  dog_tail          the plume with its white tip (pivot at the tail base)
  dog_fleg_up       front upper leg, white, elbow feathering (pivot at the shoulder; used twice)
  dog_fleg_lo       front lower leg and paw, white (pivot at the wrist; used twice)
  dog_hleg_up       hind thigh, black, with the fur "breeches" behind it (pivot at the hip; used twice)
  dog_hleg_lo       hind lower leg, black with a white sock and paw (pivot at the knee; used twice)

The BBQ props stand on their own origin on the floor they stand on (y = 0):
  bbq_grill         kettle grill on three legs, lid propped open behind it (+Z), side shelf (+X),
                    glowing coals and sausages on the grate
  bbq_table         picnic table along X with a bench on each side, plates and two sauce bottles
  bbq_parasol       red parasol with a white rim on a pole (stands through the table's middle)
  bbq_deck          wooden decking (roof terrace or park), 2.6 x 2.9 m, centred on the origin
  hydrant_old       old cast-iron fire hydrant, 0.85 m: domed bonnet, two side caps, the big
                    nozzle facing +X open (the fountain's water leaves it, see station_deco.gd)
  statue            four bronze firefighters leaning into a hose line, nozzle out in front (+X), on a
                    stone plinth 1.7 x 1.0 m and 0.8 m tall; the group runs along X, seen best
                    from -Z, where the name plate is
  cat               a ginger tabby sitting upright, 0.3 m to the ear tips, facing -Z, tail curled round
                    its right side; origin under its haunches (it sits on whatever it is put on)
  wheelie_bin       a 240 l wheelie bin, 1.07 m tall, front facing -Z, wheels and handle at the back
                    (+Z), the lid flung open backwards (the bin fire burns out of its top); origin on
                    the ground under its middle
  silo              grain silo, 9 m tall, 2.9 m across: banded steel, red dome, ladder on -Z
  hay_stack         square bales in three stepped layers, 2.8 x 2.6 m, 1.5 m tall, long side along X
  hay_round         a round bale lying on its side, 1.4 m across, its axis along X
  trough            wooden water trough along X, 2 m long
  fence             one panel of post and rail fence along X, one tile (3.33 m) long, 1.2 m tall, with a
                    post at its left end and one in the middle
"""
import math
import os
import sys

import bmesh
import bpy

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from kit_optimize import optimize  # noqa: E402
from mathutils import Matrix, Vector  # noqa: E402

PARTS = {
    "coat": (0.05, 0.05, 0.065, 1),
    "coat_hi": (0.2, 0.2, 0.24, 1),
    "white": (0.95, 0.95, 0.92, 1),
    "cream": (0.84, 0.82, 0.76, 1),
    "nose": (0.02, 0.02, 0.025, 1),
    "eye": (0.42, 0.2, 0.07, 1),
    "eye_hi": (1.0, 1.0, 1.0, 1),
    "tongue": (0.93, 0.45, 0.55, 1),
    "collar": (0.8, 0.1, 0.08, 1),
    "tag": (0.95, 0.75, 0.2, 1),
    "grill": (0.08, 0.08, 0.09, 1),
    "steel": (0.72, 0.74, 0.77, 1),
    "ember": (1.0, 0.36, 0.08, 1),
    "sausage": (0.62, 0.26, 0.12, 1),
    "wood": (0.62, 0.42, 0.24, 1),
    "deck": (0.68, 0.5, 0.32, 1),
    "deck_dk": (0.4, 0.27, 0.16, 1),
    "canopy_red": (0.86, 0.16, 0.12, 1),
    "canopy_white": (0.96, 0.95, 0.92, 1),
    "hydrant": (0.82, 0.12, 0.08, 1),
    "hydrant_cap": (0.78, 0.8, 0.82, 1),
    "stone": (0.72, 0.7, 0.66, 1),
    "stone_dk": (0.56, 0.54, 0.5, 1),
    "bronze": (0.62, 0.43, 0.22, 1),
    "bronze_hi": (0.92, 0.74, 0.4, 1),
    "plaque": (0.88, 0.7, 0.26, 1),
    "cat_fur": (0.95, 0.55, 0.18, 1),
    "cat_dk": (0.7, 0.32, 0.08, 1),
    "cat_white": (0.97, 0.94, 0.88, 1),
    "cat_eye": (0.45, 0.78, 0.2, 1),
    "cat_nose": (0.95, 0.55, 0.6, 1),
    "bin": (0.2, 0.45, 0.22, 1),
    "bin_dk": (0.12, 0.3, 0.14, 1),
    "bin_in": (0.08, 0.07, 0.06, 1),
    "tyre": (0.06, 0.06, 0.07, 1),
    "silo": (0.8, 0.82, 0.83, 1),
    "silo_band": (0.58, 0.61, 0.63, 1),
    "silo_dome": (0.62, 0.17, 0.12, 1),
    "hay": (0.9, 0.73, 0.33, 1),
    "hay_dk": (0.72, 0.55, 0.22, 1),
    "water": (0.25, 0.5, 0.66, 1),
}

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT_GLB = argv[0] if argv else None
OUT_PNG = argv[1] if len(argv) > 1 else None

U = 0.6  # game units per metre

# Dog rig, metres, Godot axes (x across, y up, -z forward). Must match station_deco.gd.
DOG_U = 0.9                      # game units per metre of the dog: 1.5 times real scale
SHOULDER = (0.075, 0.40, -0.20)  # x mirrored for the left leg
HIP = (0.085, 0.40, 0.21)
NECK = (0.0, 0.53, -0.27)
TAIL = (0.0, 0.49, 0.29)
FRONT_LEN = (0.205, 0.205)       # upper, lower (lower ends at the paw's sole)
HIND_LEN = (0.21, 0.215)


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


def _rot_x(deg):
    """Rotation about Godot +X (positive tips -Z up), as a Blender matrix."""
    return Matrix.Rotation(math.radians(deg), 4, Vector((1, 0, 0)))


class Builder:
    """Ellipsoids, cones and boxes given in metres (Godot axes), drawn around a pivot and scaled to
    game units (u per metre), merged into one mesh with one material slot per part id."""

    def __init__(self, name, pivot=(0.0, 0.0, 0.0), u=U):
        self.name = name
        self.u = u
        self.bm = bmesh.new()
        self.slots = []
        self.pivot = pivot

    def _p(self, c):
        """Metre point in dog space -> Blender point in game units, relative to the pivot."""
        return bl(((c[0] - self.pivot[0]) * self.u, (c[1] - self.pivot[1]) * self.u, (c[2] - self.pivot[2]) * self.u))

    def _tag(self, verts, part):
        if part not in self.slots:
            self.slots.append(part)
        idx = self.slots.index(part)
        vs = set(verts)
        for f in self.bm.faces:
            if f.verts[0] in vs and all(v in vs for v in f.verts):
                f.material_index = idx

    def ell(self, part, c, r, tilt=0.0, yaw=0.0, segs=10, rings=6):
        """Ellipsoid at c with radii r = (across, up, along); tilt turns it about X (degrees,
        positive raises its front end), yaw about Y."""
        mat = (Matrix.Translation(self._p(c)) @ Matrix.Rotation(math.radians(yaw), 4, "Z") @ _rot_x(tilt)
               @ Matrix.Diagonal((r[0] * self.u, r[2] * self.u, r[1] * self.u, 1.0)))
        res = bmesh.ops.create_uvsphere(self.bm, u_segments=segs, v_segments=rings, radius=1.0, matrix=mat)
        self._tag(res["verts"], part)

    def cone(self, part, base, d, r0, r1=0.0, segs=5):
        """Cone (a fur tuft, an ear) from base along the metre vector d, radius r0 at the base."""
        dv = Vector((d[0], -d[2], d[1]))
        length = dv.length
        q = Vector((0, 0, 1)).rotation_difference(dv.normalized())
        mat = (Matrix.Translation(self._p(base)) @ q.to_matrix().to_4x4()
               @ Matrix.Translation((0, 0, length * self.u / 2)))
        res = bmesh.ops.create_cone(self.bm, cap_ends=True, segments=segs, radius1=r0 * self.u, radius2=r1 * self.u,
                                    depth=length * self.u, matrix=mat)
        self._tag(res["verts"], part)

    def wedge(self, part, pts, thick):
        """Flat triangle (metre points a, b, tip) given thickness along its normal: an ear."""
        a, b, c = (Vector(self._p(q)) for q in pts)
        n = (b - a).cross(c - a).normalized() * (thick * self.u / 2)
        front = [self.bm.verts.new(v + n) for v in (a, b, c)]
        back = [self.bm.verts.new(v - n) for v in (a, b, c)]
        faces = [self.bm.faces.new(front), self.bm.faces.new(back[::-1])]
        for i in range(3):
            j = (i + 1) % 3
            faces.append(self.bm.faces.new((front[i], back[i], back[j], front[j])))
        bmesh.ops.recalc_face_normals(self.bm, faces=faces)
        self._tag(front + back, part)

    def ring(self, part, c, r, depth, tilt=0.0, segs=12):
        """Short cylinder standing along Y, tipped about X (a collar round the neck)."""
        mat = Matrix.Translation(self._p(c)) @ _rot_x(tilt)
        res = bmesh.ops.create_cone(self.bm, cap_ends=True, segments=segs, radius1=r[0] * self.u, radius2=r[0] * self.u,
                                    depth=depth * self.u, matrix=mat @ Matrix.Diagonal((1.0, r[1] / r[0], 1.0, 1.0)))
        self._tag(res["verts"], part)

    def box(self, part, lo, hi):
        """Axis-aligned box between the metre corners lo and hi."""
        c = [(lo[i] + hi[i]) / 2 for i in range(3)]
        mat = Matrix.Translation(self._p(c)) @ Matrix.Diagonal(
            ((hi[0] - lo[0]) * self.u, (hi[2] - lo[2]) * self.u, (hi[1] - lo[1]) * self.u, 1.0))
        res = bmesh.ops.create_cube(self.bm, size=1.0, matrix=mat)
        self._tag(res["verts"], part)

    def tbox(self, part, y0, y1, lo, hi, z=0.0):
        """Tapered box standing along Y from y0 to y1: half-sizes lo = (x, z) at the bottom and
        hi = (x, z) at the top, centred on (0, z)."""
        verts = []
        for y, (hx, hz) in ((y0, lo), (y1, hi)):
            for sx, sz in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
                verts.append(self.bm.verts.new(self._p((sx * hx, y, z + sz * hz))))
        quads = [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)]
        faces = [self.bm.faces.new([verts[i] for i in q]) for q in quads]
        bmesh.ops.recalc_face_normals(self.bm, faces=faces)
        self._tag(verts, part)

    def plate(self, part, c, size, tilt):
        """Box of size (x, y, z) centred on c, turned about X by tilt degrees (positive tips -Z up)."""
        mat = (Matrix.Translation(self._p(c)) @ _rot_x(tilt)
               @ Matrix.Diagonal((size[0] * self.u, size[2] * self.u, size[1] * self.u, 1.0)))
        res = bmesh.ops.create_cube(self.bm, size=1.0, matrix=mat)
        self._tag(res["verts"], part)

    def cyl(self, part, base, r, h, segs=12):
        """Upright cylinder of radius r standing on base, h tall."""
        self.ring(part, (base[0], base[1] + h / 2, base[2]), (r, r), h, segs=segs)

    def finish(self, collection):
        me = bpy.data.meshes.new(self.name)
        self.bm.normal_update()
        optimize(self.bm, self.name, drop_floor=False)
        self.bm.normal_update()
        self.bm.to_mesh(me)
        self.bm.free()
        for p in self.slots:
            me.materials.append(bpy.data.materials[p])
        ob = bpy.data.objects.new(self.name, me)
        collection.objects.link(ob)
        ob.location = bl([v * self.u for v in self.pivot])
        return ob


# ---------------------------------------------------------------- the dog

def dog_body(coll):
    b = Builder("dog_body", u=DOG_U)
    # A round barrel: deep chest in front, full belly and loin, level back at 0.59 m (0.53 u).
    b.ell("coat", (0, 0.43, 0.0), (0.138, 0.155, 0.30), segs=12, rings=8)
    b.ell("coat", (0, 0.43, -0.15), (0.14, 0.165, 0.15), segs=12, rings=8)
    b.ell("coat", (0, 0.445, 0.17), (0.138, 0.145, 0.145), segs=12, rings=8)
    # Sheen along the back and the withers: lighter patches break up the black.
    b.ell("coat_hi", (0, 0.515, 0.02), (0.1, 0.08, 0.2))
    b.ell("coat_hi", (0, 0.535, -0.16), (0.09, 0.068, 0.09))
    # White bib down the chest and a few white tufts under it and along the belly.
    b.ell("white", (0, 0.42, -0.24), (0.112, 0.128, 0.085))
    b.ell("white", (0, 0.31, -0.15), (0.09, 0.05, 0.11))
    for x, z, s in ((-0.045, -0.23, 1.0), (0.045, -0.23, 1.0), (0.0, -0.2, 1.15), (0.0, -0.08, 0.8)):
        b.cone("cream" if x else "white", (x, 0.3, z), (0, -0.065 * s, 0.025), 0.034)
    for x in (-0.095, 0.095):  # fur fringe along the flanks
        b.cone("coat_hi", (x, 0.325, 0.02), (x * 0.2, -0.05, 0.035), 0.034)
    return b.finish(coll)


def dog_head(coll):
    b = Builder("dog_head", NECK, u=DOG_U)
    b.ell("coat", (0, 0.55, -0.28), (0.096, 0.125, 0.108), tilt=-20)         # neck
    # White ruff round the neck: a full collar of fur, tufts all round its lower edge.
    b.ell("white", (0, 0.5, -0.3), (0.126, 0.11, 0.116))
    for k in range(9):
        a = math.radians(-100 + k * 25)
        x, z = math.sin(a) * 0.108, -0.3 - math.cos(a) * 0.1
        b.cone("cream" if k % 2 else "white", (x, 0.45, z), (math.sin(a) * 0.03, -0.06, -math.cos(a) * 0.03), 0.038)
    # Red collar above the ruff, the tag hanging at the throat.
    b.ring("collar", (0, 0.582, -0.3), (0.099, 0.093), 0.028, tilt=-28)
    b.ell("tag", (0, 0.54, -0.402), (0.007, 0.018, 0.016), segs=6, rings=4)
    # Head: skull, full cheeks, muzzle; white chin, black nose, tongue out.
    b.ell("coat", (0, 0.67, -0.38), (0.108, 0.1, 0.115), segs=12, rings=8)
    b.ell("coat_hi", (0, 0.734, -0.37), (0.07, 0.04, 0.075))
    for x in (-0.05, 0.05):
        b.ell("coat", (x, 0.636, -0.425), (0.052, 0.052, 0.06), segs=8, rings=5)
    b.ell("coat", (0, 0.64, -0.497), (0.056, 0.049, 0.08), tilt=-4)
    b.ell("white", (0, 0.606, -0.492), (0.049, 0.024, 0.068))
    b.ell("nose", (0, 0.653, -0.577), (0.029, 0.023, 0.024), segs=8, rings=5)
    b.ell("tongue", (0, 0.583, -0.508), (0.025, 0.009, 0.036), tilt=-15, segs=8, rings=4)
    # White blaze from the forehead down the bridge of the nose, widening onto the muzzle.
    b.ell("white", (0, 0.735, -0.434), (0.019, 0.014, 0.066), tilt=-35, segs=6, rings=4)
    b.ell("white", (0, 0.692, -0.508), (0.023, 0.011, 0.052), tilt=-6, segs=6, rings=4)
    # Brown eyes, each with a white catch light.
    for x in (-0.06, 0.06):
        b.ell("eye", (x, 0.695, -0.463), (0.014, 0.018, 0.014), segs=8, rings=5)
        b.ell("eye_hi", (x * 1.06, 0.703, -0.475), (0.005, 0.006, 0.005), segs=6, rings=3)
    # Ears half up: broad triangles, the cream inside facing forward, the tips folding over.
    for x in (-1.0, 1.0):
        b.wedge("coat", [(x * 0.03, 0.76, -0.35), (x * 0.108, 0.7, -0.365), (x * 0.093, 0.845, -0.352)], 0.018)
        b.wedge("cream", [(x * 0.047, 0.758, -0.362), (x * 0.097, 0.718, -0.372), (x * 0.086, 0.82, -0.361)], 0.006)
        b.wedge("coat", [(x * 0.075, 0.83, -0.35), (x * 0.106, 0.819, -0.356), (x * 0.095, 0.796, -0.402)], 0.016)
    return b.finish(coll)


def dog_tail(coll):
    b = Builder("dog_tail", TAIL, u=DOG_U)
    # A plume hanging back and down from the croup, curling up a little at the white tip.
    b.ell("coat", (0, 0.455, 0.33), (0.044, 0.04, 0.062), tilt=40)
    b.ell("coat", (0, 0.395, 0.385), (0.053, 0.05, 0.068), tilt=55)
    b.ell("coat_hi", (0, 0.407, 0.397), (0.036, 0.033, 0.048), tilt=55)
    b.ell("coat", (0, 0.335, 0.43), (0.05, 0.047, 0.057), tilt=70)
    b.ell("white", (0, 0.29, 0.47), (0.04, 0.044, 0.044), tilt=20)
    for y, z in ((0.43, 0.36), (0.37, 0.41)):  # feathering under the plume
        b.cone("coat_hi", (0, y - 0.008, z), (0, -0.04, 0.04), 0.027)
    return b.finish(coll)


def dog_leg(coll, name, front):
    l1, l2 = FRONT_LEN if front else HIND_LEN
    piv = (0.0, SHOULDER[1] if front else HIP[1], 0.0)
    if name.endswith("_up"):
        b = Builder(name, piv, u=DOG_U)
        y = piv[1]
        if front:
            b.ell("white", (0, y - 0.085, 0), (0.053, 0.12, 0.062))
            b.cone("cream", (0, y - 0.15, 0.038), (0, -0.04, 0.035), 0.024)      # elbow feathering
        else:
            b.ell("coat", (0, y - 0.075, 0.005), (0.068, 0.135, 0.095))
            b.ell("coat_hi", (0.038, y - 0.04, -0.01), (0.036, 0.065, 0.06))
            for dy in (0.06, 0.11):                                               # fur breeches
                b.cone("coat_hi", (0, y - dy, 0.073), (0, -0.04, 0.04), 0.031)
        return b.finish(coll)
    jy = piv[1] - l1
    b = Builder(name, (0.0, jy, 0.0), u=DOG_U)
    fur = "white" if front else "coat"
    b.ell(fur, (0, jy - 0.1, 0), (0.035, 0.105, 0.039))
    if front:
        b.cone("cream", (0, jy - 0.03, 0.027), (0, -0.05, 0.025), 0.019)          # feathering behind
    else:
        b.ell("white", (0, jy - 0.165, 0), (0.038, 0.05, 0.042))                  # white sock
    sole = jy - l2
    b.ell("white", (0, sole + 0.024, -0.022), (0.042, 0.024, 0.054))             # paw
    for x in (-0.015, 0.015):
        b.ell("cream", (x, sole + 0.022, -0.071), (0.011, 0.015, 0.009), segs=6, rings=4)  # toes
    return b.finish(coll)


# ---------------------------------------------------------------- the station BBQ

def bbq_grill(coll):
    b = Builder("bbq_grill")
    for k in range(3):  # splayed legs
        a = math.radians(90 + k * 120)
        foot = (math.cos(a) * 0.24, 0.0, math.sin(a) * 0.24)
        top = (math.cos(a) * 0.13, 0.66, math.sin(a) * 0.13)
        b.cone("grill", foot, tuple(top[i] - foot[i] for i in range(3)), 0.016, 0.016, segs=6)
    b.ring("steel", (0, 0.3, 0), (0.16, 0.16), 0.012, segs=12)  # leg ring
    b.ell("grill", (0, 0.8, 0), (0.3, 0.16, 0.3), segs=16, rings=8)  # bowl
    b.ring("grill", (0, 0.93, 0), (0.29, 0.29), 0.03, segs=16)        # rim
    b.cyl("ember", (0, 0.935, 0), 0.25, 0.01, segs=16)
    for x in (-0.18, -0.09, 0.0, 0.09, 0.18):                         # grate bars
        b.box("steel", (x - 0.006, 0.95, -0.24), (x + 0.006, 0.958, 0.24))
    for x in (-0.12, -0.04, 0.04, 0.12):                              # sausages
        b.ell("sausage", (x, 0.975, -0.03), (0.022, 0.02, 0.1), segs=8, rings=4)
    # Lid propped open behind, its handle at the top.
    b.ell("grill", (0, 1.16, 0.31), (0.29, 0.25, 0.05), tilt=-10, segs=16, rings=6)
    b.box("steel", (-0.07, 1.4, 0.28), (0.07, 1.43, 0.33))
    b.box("wood", (0.31, 0.86, -0.15), (0.55, 0.88, 0.15))           # side shelf
    b.box("grill", (0.3, 0.84, -0.02), (0.33, 0.88, 0.02))
    return b.finish(coll)


def bbq_table(coll):
    b = Builder("bbq_table")
    b.box("wood", (-0.6, 0.72, -0.36), (0.6, 0.76, 0.36))
    for sz in (-1, 1):
        b.box("wood", (-0.6, 0.42, sz * 0.66 - 0.12), (0.6, 0.46, sz * 0.66 + 0.12))  # bench
        for x in (-0.45, 0.45):
            b.box("wood", (x - 0.03, 0.0, sz * 0.66 - 0.03), (x + 0.03, 0.42, sz * 0.66 + 0.03))
    for x in (-0.45, 0.45):  # A-frame legs and the cross bar the benches sit on
        for sz in (-1, 1):
            b.box("wood", (x - 0.03, 0.0, sz * 0.3 - 0.03), (x + 0.03, 0.72, sz * 0.3 + 0.03))
        b.box("wood", (x - 0.03, 0.38, -0.78), (x + 0.03, 0.42, 0.78))
    for x, z in ((-0.35, -0.18), (0.0, 0.18), (0.35, -0.18)):
        b.cyl("canopy_white", (x, 0.76, z), 0.1, 0.012, segs=12)       # plates
        b.ell("sausage", (x, 0.785, z), (0.02, 0.018, 0.07), segs=6, rings=4)
    b.cyl("canopy_red", (0.2, 0.76, -0.02), 0.03, 0.16, segs=8)        # ketchup
    b.cyl("tag", (0.28, 0.76, 0.04), 0.03, 0.14, segs=8)               # mustard
    return b.finish(coll)


def bbq_parasol(coll):
    b = Builder("bbq_parasol")
    # The canopy's rim stays above a standing firefighter's helmet (1.8 m).
    b.cyl("steel", (0, 0.0, 0), 0.02, 2.4, segs=8)
    b.cone("canopy_red", (0, 2.15, 0), (0, 0.38, 0), 1.05, 0.0, segs=8)
    b.ring("canopy_white", (0, 2.14, 0), (1.06, 1.06), 0.05, segs=8)
    b.ell("canopy_white", (0, 2.55, 0), (0.04, 0.04, 0.04), segs=6, rings=4)
    return b.finish(coll)


def bbq_deck(coll):
    b = Builder("bbq_deck")
    w, d = 1.3, 1.45
    b.box("deck_dk", (-w, 0.0, -d), (w, 0.04, d))
    n = 13
    for k in range(n):  # boards along Z with dark gaps between
        x0 = -w + (2 * w) * k / n + 0.012
        x1 = -w + (2 * w) * (k + 1) / n - 0.012
        b.box("deck", (x0, 0.04, -d + 0.01), (x1, 0.06, d - 0.01))
    return b.finish(coll)


def hydrant_old(coll):
    b = Builder("hydrant_old")
    b.cyl("hydrant", (0, 0.0, 0), 0.17, 0.06, segs=12)        # foot flange
    b.cyl("hydrant", (0, 0.06, 0), 0.12, 0.56, segs=12)       # barrel
    b.ring("hydrant", (0, 0.36, 0), (0.135, 0.135), 0.04, segs=12)  # mid band
    b.cyl("hydrant", (0, 0.62, 0), 0.15, 0.05, segs=12)       # bonnet flange
    b.ell("hydrant", (0, 0.67, 0), (0.13, 0.12, 0.13), segs=12, rings=6)  # domed bonnet
    b.cyl("hydrant_cap", (0, 0.77, 0), 0.035, 0.07, segs=5)   # operating nut
    for sz in (-1, 1):                                        # side caps on chains
        b.cone("hydrant", (0, 0.45, sz * 0.1), (0, 0, sz * 0.07), 0.05, 0.05, segs=10)
        b.cone("hydrant_cap", (0, 0.45, sz * 0.17), (0, 0, sz * 0.03), 0.055, 0.055, segs=6)
    b.cone("hydrant", (0.1, 0.42, 0), (0.09, 0, 0), 0.07, 0.07, segs=10)  # big nozzle, open
    b.cone("hydrant_cap", (0.19, 0.42, 0), (0.015, 0, 0), 0.075, 0.075, segs=10)
    return b.finish(coll)


# Statue: four firefighters lean into a charged hose line together (the pose of the flag-raising
# memorial), the nozzle out in front. The line runs along +X at chest height, rising a little to the
# nozzle; the figures stand along it on both sides, face +X and lean forward. Metres, on the slab top.
LINE_REAR = (-0.75, 0.95, 0.0)
LINE_FRONT = (0.55, 1.2, 0.0)
# feet x (front, back), side z, hip x, hip height, lean (deg towards +X), x of both hands
STATUE_CREW = [
    ((0.45, 0.2), -0.2, 0.25, 0.82, 25, (0.38, 0.55)),
    ((0.15, -0.1), 0.2, -0.02, 0.84, 22, (0.1, 0.3)),
    ((-0.15, -0.4), -0.2, -0.3, 0.85, 20, (-0.2, 0.0)),
    ((-0.45, -0.7), 0.2, -0.6, 0.85, 18, (-0.5, -0.3)),
]


def _line_at(x):
    """Point on the hose line above x."""
    t = (x - LINE_REAR[0]) / (LINE_FRONT[0] - LINE_REAR[0])
    return tuple(LINE_REAR[i] + t * (LINE_FRONT[i] - LINE_REAR[i]) for i in range(3))


def _add(p, q, k=1.0):
    return (p[0] + q[0] * k, p[1] + q[1] * k, p[2] + q[2] * k)


def _firefighter(b, y, feet, z, hip_x, hip_y, lean, hands):
    l = math.radians(lean)
    up = (math.sin(l), math.cos(l), 0.0)       # along the body
    fwd = (math.cos(l), -math.sin(l), 0.0)     # the way the figure faces
    hip = (hip_x, y + hip_y, z)
    for i, fx in enumerate(feet):
        fz = z + (0.09 if i == 0 else -0.09) * (1 if z < 0 else -1)
        b.box("bronze", (fx - 0.1, y, fz - 0.06), (fx + 0.13, y + 0.11, fz + 0.06))        # boot
        knee_end = (hip[0], hip[1], (hip[2] + fz) / 2)
        b.cone("bronze", (fx, y + 0.08, fz), (knee_end[0] - fx, knee_end[1] - y - 0.08, knee_end[2] - fz),
               0.085, 0.1, segs=8)                                                      # leg
    b.cone("bronze", _add(hip, up, -0.12), _add((0, 0, 0), up, 0.7), 0.23, 0.18, segs=10)  # coat
    b.cone("bronze_hi", _add(hip, up, 0.02), _add((0, 0, 0), up, 0.04), 0.245, 0.245, segs=10)  # band
    sh = _add(hip, up, 0.55)
    b.cone("bronze", _add(_add(hip, up, 0.18), fwd, -0.16), _add((0, 0, 0), up, 0.4), 0.08, 0.08, segs=8)  # tank
    b.cone("bronze", sh, _add((0, 0, 0), up, 0.14), 0.06, 0.06, segs=8)                # neck
    head = _add(sh, up, 0.23)
    b.ell("bronze", head, (0.095, 0.11, 0.1), segs=10, rings=6)
    top = _add(head, up, 0.08)
    b.ell("bronze_hi", top, (0.14, 0.09, 0.12), segs=12, rings=6)                       # helmet dome
    b.ell("bronze_hi", _add(_add(head, fwd, -0.05), up, 0.03), (0.22, 0.02, 0.15), segs=12, rings=4)  # brim
    sc = _add(_add(top, fwd, 0.12), up, 0.02)
    b.box("bronze_hi", (sc[0] - 0.015, sc[1] - 0.06, sc[2] - 0.05), (sc[0] + 0.015, sc[1] + 0.06, sc[2] + 0.05))
    for side, hx in zip((-1, 1), hands):
        s0 = (sh[0], sh[1], z + side * 0.2)
        hand = _add(_line_at(hx), (0, y, z * 0.12))         # gripping just off the line, on its own side
        out = 1 if s0[2] > hand[2] else -1
        elbow = ((s0[0] + hand[0]) / 2, (s0[1] + hand[1]) / 2 - 0.08, (s0[2] + hand[2]) / 2 + out * 0.07)
        for p0, p1 in ((s0, elbow), (elbow, hand)):
            b.cone("bronze", p0, (p1[0] - p0[0], p1[1] - p0[1], p1[2] - p0[2]), 0.06, 0.05, segs=8)
        b.ell("bronze", hand, (0.05, 0.05, 0.05), segs=8, rings=4)


def statue(coll):
    b = Builder("statue")
    b.box("stone_dk", (-0.85, 0.0, -0.5), (0.85, 0.15, 0.5))     # base step
    b.box("stone", (-0.78, 0.15, -0.43), (0.78, 0.7, 0.43))       # plinth
    b.box("stone_dk", (-0.82, 0.7, -0.47), (0.82, 0.8, 0.47))     # cap
    b.box("plaque", (-0.3, 0.3, -0.445), (0.3, 0.55, -0.425))     # name plate
    y = 0.8
    b.box("bronze", (-0.75, y, -0.4), (0.75, y + 0.04, 0.4))      # rough ground slab
    y += 0.04
    for crew in STATUE_CREW:
        _firefighter(b, y, *crew)
    rear, front = _add(LINE_REAR, (0, y, 0)), _add(LINE_FRONT, (0, y, 0))
    b.cone("bronze", rear, (front[0] - rear[0], front[1] - rear[1], front[2] - rear[2]), 0.05, 0.05, segs=10)
    d = (front[0] - rear[0], front[1] - rear[1], 0.0)
    n = math.hypot(d[0], d[1])
    b.cone("bronze_hi", front, (d[0] / n * 0.28, d[1] / n * 0.28, 0.0), 0.065, 0.035, segs=10)  # nozzle
    b.ell("bronze", rear, (0.05, 0.05, 0.05), segs=8, rings=4)
    tail = [rear, (-0.82, y + 0.45, 0.08), (-0.7, y + 0.05, 0.25), (-0.2, y + 0.05, 0.32)]  # down to the slab
    for p0, p1 in zip(tail, tail[1:]):
        b.cone("bronze", p0, (p1[0] - p0[0], p1[1] - p0[1], p1[2] - p0[2]), 0.05, 0.05, segs=8)
        b.ell("bronze", p1, (0.05, 0.05, 0.05), segs=8, rings=4)
    return b.finish(coll)


# ---------------------------------------------------------------- preview

# ---------------------------------------------------------------- the cat

def cat(coll):
    """Ginger tabby sitting upright (metres, real scale): haunches, upright chest, front legs
    together, head up, ears pricked, tail curled round the right side to the front paws."""
    b = Builder("cat")
    # Body: haunches at the back, chest rising in front.
    b.ell("cat_fur", (0, 0.11, 0.03), (0.075, 0.11, 0.095), tilt=25)
    for x in (-0.055, 0.055):
        b.ell("cat_fur", (x, 0.065, 0.05), (0.04, 0.065, 0.085))
    b.ell("cat_white", (0, 0.15, -0.05), (0.04, 0.065, 0.03), tilt=15)
    # Stripes across the back and the haunches.
    for y, z in ((0.19, 0.04), (0.14, 0.085), (0.09, 0.105)):
        b.ell("cat_dk", (0, y, z), (0.072, 0.014, 0.03), tilt=60)
    for x in (-0.09, 0.09):
        b.ell("cat_dk", (x, 0.07, 0.05), (0.008, 0.04, 0.012), segs=6, rings=4)
    # Front legs straight down, white paws.
    for x in (-0.028, 0.028):
        b.ell("cat_fur", (x, 0.065, -0.06), (0.019, 0.065, 0.02), segs=8, rings=5)
        b.ell("cat_white", (x, 0.012, -0.072), (0.021, 0.013, 0.028), segs=8, rings=4)
    # Head: round skull, white muzzle, pink nose, green eyes with a catch light.
    b.ell("cat_fur", (0, 0.27, -0.045), (0.07, 0.06, 0.062))
    for x in (-0.042, 0.042):
        b.ell("cat_fur", (x, 0.255, -0.06), (0.035, 0.035, 0.04), segs=8, rings=5)  # cheeks
    b.ell("cat_white", (0, 0.248, -0.1), (0.034, 0.022, 0.022), segs=8, rings=5)
    b.ell("cat_nose", (0, 0.262, -0.118), (0.01, 0.007, 0.006), segs=6, rings=4)
    for x in (-0.026, 0.026):
        b.ell("cat_eye", (x, 0.282, -0.1), (0.013, 0.015, 0.008), segs=8, rings=5)
        b.ell("nose", (x, 0.282, -0.106), (0.004, 0.012, 0.003), segs=6, rings=3)
        b.ell("eye_hi", (x * 1.1, 0.288, -0.108), (0.003, 0.004, 0.002), segs=6, rings=3)
    # Forehead stripes.
    for x in (-0.014, 0.0, 0.014):
        b.ell("cat_dk", (x, 0.315, -0.075), (0.005, 0.004, 0.03), tilt=-40, segs=6, rings=3)
    # Ears pricked: fur outside, pink inside facing forward.
    for x in (-1.0, 1.0):
        b.wedge("cat_fur", [(x * 0.022, 0.31, -0.04), (x * 0.066, 0.29, -0.035), (x * 0.052, 0.36, -0.045)], 0.012)
        b.wedge("cat_nose", [(x * 0.03, 0.31, -0.048), (x * 0.06, 0.297, -0.044), (x * 0.05, 0.345, -0.05)], 0.004)
    # Tail: from the base behind, round the right side, the dark tip by the front paws.
    for (x, z, part) in ((0.04, 0.12, "cat_fur"), (0.085, 0.08, "cat_dk"), (0.1, 0.02, "cat_fur"),
                         (0.09, -0.04, "cat_dk"), (0.06, -0.085, "cat_fur")):
        b.ell(part, (x, 0.018, z), (0.022, 0.018, 0.038), yaw=math.degrees(math.atan2(-x, z)) + 90, segs=8, rings=5)
    return b.finish(coll)


def wheelie_bin(coll):
    """240 l wheelie bin (metres, real scale): body widening to the top, a rim round the mouth with
    rubbish just under it, the handle and the two wheels at the back, the lid flung open past upright."""
    b = Builder("wheelie_bin")
    b.tbox("bin", 0.04, 0.9, (0.25, 0.3), (0.285, 0.355), z=-0.01)
    b.tbox("bin", 0.9, 0.96, (0.285, 0.355), (0.29, 0.36), z=-0.01)
    b.tbox("bin_in", 0.96, 0.97, (0.27, 0.34), (0.26, 0.33), z=-0.01)  # rubbish up to the mouth
    for x in (-0.3, 0.3):  # the rim's four sides, open in the middle
        b.box("bin_dk", (x - 0.015, 0.94, -0.39), (x + 0.015, 0.99, 0.38))
    for z in (-0.39, 0.38):
        b.box("bin_dk", (-0.3, 0.94, z - 0.015), (0.3, 0.99, z + 0.015))
    b.box("bin_dk", (-0.2, 0.62, -0.37), (0.2, 0.7, -0.33))  # the moulded front lip
    b.box("bin_dk", (-0.24, 0.99, 0.39), (0.24, 1.04, 0.45))  # handle bar along the back
    for x in (-0.2, 0.2):
        b.box("bin_dk", (x - 0.025, 0.9, 0.35), (x + 0.025, 1.04, 0.43))
    # Lid: hinged at the back of the rim, opened 120 degrees, so it leans back over the handle.
    hinge = (0.0, 1.03, 0.42)
    ang = math.radians(120)
    d = (0.0, math.sin(ang), -math.cos(ang))
    b.plate("bin_dk", (0.0, hinge[1] + d[1] * 0.38, hinge[2] + d[2] * 0.38), (0.62, 0.035, 0.78), 120)
    # Wheels and their axle at the back foot.
    b.cone("tyre", (-0.33, 0.11, 0.3), (0.66, 0, 0), 0.008, 0.008, segs=6)
    for x in (-1, 1):
        b.cone("tyre", (x * 0.26, 0.11, 0.3), (x * 0.06, 0, 0), 0.11, 0.11, segs=12)
    b.box("bin_dk", (-0.24, 0.0, -0.33), (0.24, 0.05, -0.27))  # front foot
    return b.finish(coll)


# ---------------------------------------------------------------- the farm

def silo(coll):
    b = Builder("silo")
    b.cyl("stone_dk", (0, 0, 0), 1.5, 0.25, segs=16)
    b.cyl("silo", (0, 0.25, 0), 1.4, 7.4, segs=16)
    for k in range(6):
        b.cyl("silo_band", (0, 1.2 + k * 1.2, 0), 1.44, 0.12, segs=16)
    b.cone("silo_dome", (0, 7.65, 0), (0, 0.75, 0), 1.5, 0.85, segs=16)
    b.cone("silo_dome", (0, 8.4, 0), (0, 0.4, 0), 0.85, 0.2, segs=16)
    b.cyl("silo_band", (0, 8.75, 0), 0.2, 0.25, segs=8)
    for x in (-0.22, 0.22):
        b.box("silo_band", (x - 0.03, 0.3, -1.6), (x + 0.03, 7.9, -1.53))
    for k in range(12):
        b.box("silo_band", (-0.22, 0.7 + k * 0.6, -1.59), (0.22, 0.75 + k * 0.6, -1.54))
    return b.finish(coll)


def hay_stack(coll):
    b = Builder("hay_stack")
    for layer, (cols, rows) in enumerate(((3, 3), (3, 2), (2, 1))):
        for i in range(cols):
            for j in range(rows):
                x = (i - (cols - 1) / 2) * 0.94
                z = (j - (rows - 1) / 2) * 0.86
                y = layer * 0.5
                b.box("hay", (x - 0.45, y + 0.01, z - 0.41), (x + 0.45, y + 0.49, z + 0.41))
                for s in (-0.2, 0.2):  # twine
                    b.box("hay_dk", (x + s - 0.02, y + 0.02, z - 0.42), (x + s + 0.02, y + 0.5, z + 0.42))
    return b.finish(coll)


def hay_round(coll):
    b = Builder("hay_round")
    r = 0.7
    b.cone("hay", (-0.6, r - 0.02, 0), (1.2, 0, 0), r, r, segs=14)
    for x in (-0.3, 0.3):
        b.cone("hay_dk", (x - 0.025, r - 0.02, 0), (0.05, 0, 0), r + 0.012, r + 0.012, segs=14)
    for x in (-1, 1):  # the rolled layers on its ends
        b.cone("hay_dk", (x * 0.6, r - 0.02, 0), (x * 0.012, 0, 0), 0.48, 0.48, segs=14)
        b.cone("hay", (x * 0.612, r - 0.02, 0), (x * 0.012, 0, 0), 0.36, 0.36, segs=14)
        b.cone("hay_dk", (x * 0.624, r - 0.02, 0), (x * 0.012, 0, 0), 0.16, 0.16, segs=10)
    return b.finish(coll)


def trough(coll):
    b = Builder("trough")
    for z in (-0.35, 0.35):
        b.box("wood", (-1.0, 0.18, z - 0.04), (1.0, 0.62, z + 0.04))
    for x in (-1.0, 1.0):
        b.box("wood", (x - 0.04, 0.18, -0.39), (x + 0.04, 0.62, 0.39))
        b.box("deck_dk", (x * 0.8 - 0.06, 0.0, -0.45), (x * 0.8 + 0.06, 0.5, 0.45))
    b.box("water", (-0.96, 0.18, -0.31), (0.96, 0.52, 0.31))
    return b.finish(coll)


def fence(coll):
    b = Builder("fence")
    half = 1.0 / U
    for x in (-half, 0.0):
        b.box("wood", (x - 0.07, 0.0, -0.07), (x + 0.07, 1.2, 0.07))
    for y in (0.4, 0.75, 1.05):
        b.box("wood", (-half, y - 0.055, 0.03), (half, y + 0.055, 0.09))
    return b.finish(coll)


def render_farm(objs, path):
    """The farm's models side by side."""
    for ob in bpy.context.scene.objects:
        ob.hide_render = ob.type == "MESH" and ob not in objs
    for k, ob in enumerate(objs):
        ob.location = (k * 2.3 - 4.6, 0, 0)
    render_preview(objs, path)
    cam = bpy.context.scene.camera
    cam.data.ortho_scale = 13.0
    target = Vector((0, 0, 2.0))
    cam.location = target + Vector((4, -14, 9))
    cam.rotation_euler = (target - cam.location).to_track_quat("-Z", "Y").to_euler()
    bpy.ops.render.render(write_still=True)


def render_preview(objs, path):
    """Assembled dog in its rest pose, side and three-quarter, for a quick look."""
    scene = bpy.context.scene
    cam_data = bpy.data.cameras.new("cam")
    cam_data.type = "ORTHO"
    cam_data.ortho_scale = 2.0
    cam = bpy.data.objects.new("cam", cam_data)
    scene.collection.objects.link(cam)
    target = Vector((0, 0, 0.8))
    cam.location = target + Vector((-2.0, -1.2, 0.8))
    cam.rotation_euler = (target - cam.location).to_track_quat("-Z", "Y").to_euler()
    scene.camera = cam
    world = bpy.data.worlds.new("w")
    world.color = (0.55, 0.6, 0.68)
    scene.world = world
    scene.render.engine = "BLENDER_WORKBENCH"
    sh = scene.display.shading
    sh.light = "STUDIO"
    sh.color_type = "MATERIAL"
    scene.render.resolution_x = 900
    scene.render.resolution_y = 700
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)


def main():
    reset_scene()
    coll = bpy.data.collections.new("deco")
    bpy.context.scene.collection.children.link(coll)
    objs = [dog_body(coll), dog_head(coll), dog_tail(coll),
            dog_leg(coll, "dog_fleg_up", True), dog_leg(coll, "dog_fleg_lo", True),
            dog_leg(coll, "dog_hleg_up", False), dog_leg(coll, "dog_hleg_lo", False),
            bbq_grill(coll), bbq_table(coll), bbq_parasol(coll), bbq_deck(coll),
            hydrant_old(coll), statue(coll), cat(coll), wheelie_bin(coll)]
    farm = [silo(coll), hay_stack(coll), hay_round(coll), trough(coll), fence(coll)]
    objs += farm
    if OUT_GLB:
        bpy.ops.object.select_all(action="DESELECT")
        for ob in objs:
            ob.select_set(True)
        bpy.ops.export_scene.gltf(filepath=OUT_GLB, export_format="GLB", use_selection=True,
                                  export_yup=True, export_apply=False, export_materials="EXPORT")
        print("KIT_EXPORTED", OUT_GLB, [o.name for o in objs])
    if OUT_PNG:
        render_preview(objs, OUT_PNG)
        render_farm(farm, OUT_PNG.replace(".png", "_farm.png"))
        print("PREVIEW_RENDERED", OUT_PNG)


main()
