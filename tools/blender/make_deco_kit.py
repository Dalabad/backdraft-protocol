"""Generate the station decoration models for Backdraft Protocol: the station dog (a border collie).

Run (from WSL):
  "/mnt/c/Program Files/Blender Foundation/Blender 5.3/blender.exe" --background --factory-startup \
      --python "$(wslpath -w tools/blender/make_deco_kit.py)" -- \
      "$(wslpath -w assets/deco)\\deco_kit.glb" ["$(wslpath -w preview_dir)\\deco.png"]

Authored in GODOT coordinates (Y up), converted on the way in: Godot (x, y, z) -> Blender (x, -z, y).
Sizes are given in metres and drawn at real scale, 0.6 u per metre (1 u = 1.67 m), like the
real-scale vehicles in make_units_kit.py.

Material NAMES are part ids read by scripts/world/deco_kit.gd, which assigns the in-game colours:
  coat, coat_hi     black fur and its lighter sheen (soft colour breakup on the back, thighs, tail)
  white, cream      white fur and its shaded tufts (ruff, chest, feathering, socks)
  nose, eye, eye_hi, tongue, collar, tag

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
}

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT_GLB = argv[0] if argv else None
OUT_PNG = argv[1] if len(argv) > 1 else None

U = 0.6  # game units per metre

# Dog rig, metres, Godot axes (x across, y up, -z forward). Must match station_deco.gd.
SHOULDER = (0.06, 0.40, -0.20)   # x mirrored for the left leg
HIP = (0.065, 0.40, 0.21)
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
    game units, merged into one mesh with one material slot per part id."""

    def __init__(self, name, pivot=(0.0, 0.0, 0.0)):
        self.name = name
        self.bm = bmesh.new()
        self.slots = []
        self.pivot = pivot

    def _p(self, c):
        """Metre point in dog space -> Blender point in game units, relative to the pivot."""
        return bl(((c[0] - self.pivot[0]) * U, (c[1] - self.pivot[1]) * U, (c[2] - self.pivot[2]) * U))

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
               @ Matrix.Diagonal((r[0] * U, r[2] * U, r[1] * U, 1.0)))
        res = bmesh.ops.create_uvsphere(self.bm, u_segments=segs, v_segments=rings, radius=1.0, matrix=mat)
        self._tag(res["verts"], part)

    def cone(self, part, base, d, r0, r1=0.0, segs=5):
        """Cone (a fur tuft, an ear) from base along the metre vector d, radius r0 at the base."""
        dv = Vector((d[0], -d[2], d[1]))
        length = dv.length
        q = Vector((0, 0, 1)).rotation_difference(dv.normalized())
        mat = (Matrix.Translation(self._p(base)) @ q.to_matrix().to_4x4()
               @ Matrix.Translation((0, 0, length * U / 2)))
        res = bmesh.ops.create_cone(self.bm, cap_ends=True, segments=segs, radius1=r0 * U, radius2=r1 * U,
                                    depth=length * U, matrix=mat)
        self._tag(res["verts"], part)

    def wedge(self, part, pts, thick):
        """Flat triangle (metre points a, b, tip) given thickness along its normal: an ear."""
        a, b, c = (Vector(self._p(q)) for q in pts)
        n = (b - a).cross(c - a).normalized() * (thick * U / 2)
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
        res = bmesh.ops.create_cone(self.bm, cap_ends=True, segments=segs, radius1=r[0] * U, radius2=r[0] * U,
                                    depth=depth * U, matrix=mat @ Matrix.Diagonal((1.0, r[1] / r[0], 1.0, 1.0)))
        self._tag(res["verts"], part)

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
        ob.location = bl([v * U for v in self.pivot])
        return ob


# ---------------------------------------------------------------- the dog

def dog_body(coll):
    b = Builder("dog_body")
    # Deep chest in front, narrower loin behind, level back at 0.57 m (0.33 u at the shoulder).
    b.ell("coat", (0, 0.44, 0.0), (0.1, 0.13, 0.30))
    b.ell("coat", (0, 0.43, -0.15), (0.11, 0.145, 0.14))
    b.ell("coat", (0, 0.455, 0.17), (0.095, 0.115, 0.13))
    # Sheen along the back and the withers: lighter patches break up the black.
    b.ell("coat_hi", (0, 0.5, 0.02), (0.075, 0.07, 0.2))
    b.ell("coat_hi", (0, 0.515, -0.16), (0.07, 0.055, 0.08))
    # White bib down the chest and a few white tufts under it and along the belly.
    b.ell("white", (0, 0.42, -0.235), (0.085, 0.105, 0.07))
    b.ell("white", (0, 0.335, -0.15), (0.07, 0.04, 0.1))
    for x, z, s in ((-0.035, -0.23, 1.0), (0.035, -0.23, 1.0), (0.0, -0.2, 1.15), (0.0, -0.08, 0.8)):
        b.cone("cream" if x else "white", (x, 0.33, z), (0, -0.065 * s, 0.025), 0.028)
    for x in (-0.07, 0.07):  # fur fringe along the flanks
        b.cone("coat_hi", (x, 0.34, 0.02), (x * 0.25, -0.05, 0.035), 0.03)
    return b.finish(coll)


def dog_head(coll):
    b = Builder("dog_head", NECK)
    b.ell("coat", (0, 0.55, -0.28), (0.075, 0.12, 0.085), tilt=-20)          # neck
    # White ruff round the neck: a full collar of fur, tufts all round its lower edge.
    b.ell("white", (0, 0.5, -0.3), (0.1, 0.1, 0.095))
    for k in range(9):
        a = math.radians(-100 + k * 25)
        x, z = math.sin(a) * 0.085, -0.3 - math.cos(a) * 0.08
        b.cone("cream" if k % 2 else "white", (x, 0.45, z), (math.sin(a) * 0.03, -0.06, -math.cos(a) * 0.03), 0.032)
    # Red collar above the ruff, the tag hanging at the throat.
    b.ring("collar", (0, 0.575, -0.3), (0.074, 0.068), 0.025, tilt=-28)
    b.ell("tag", (0, 0.535, -0.365), (0.006, 0.016, 0.014), segs=6, rings=4)
    # Head: skull, cheeks, muzzle; white chin, black nose, tongue out.
    b.ell("coat", (0, 0.665, -0.38), (0.092, 0.088, 0.11))
    b.ell("coat_hi", (0, 0.72, -0.37), (0.06, 0.035, 0.07))
    b.ell("coat", (0, 0.638, -0.495), (0.046, 0.042, 0.078), tilt=-4)
    b.ell("white", (0, 0.608, -0.49), (0.04, 0.02, 0.064))
    b.ell("nose", (0, 0.648, -0.572), (0.025, 0.02, 0.022), segs=8, rings=5)
    b.ell("tongue", (0, 0.588, -0.505), (0.022, 0.008, 0.032), tilt=-15, segs=8, rings=4)
    # White blaze from the forehead down the bridge of the nose, widening onto the muzzle.
    b.ell("white", (0, 0.72, -0.43), (0.016, 0.012, 0.065), tilt=-35, segs=6, rings=4)
    b.ell("white", (0, 0.684, -0.505), (0.019, 0.01, 0.05), tilt=-6, segs=6, rings=4)
    # Brown eyes, each with a white catch light.
    for x in (-0.052, 0.052):
        b.ell("eye", (x, 0.69, -0.452), (0.012, 0.016, 0.012), segs=8, rings=5)
        b.ell("eye_hi", (x * 1.06, 0.697, -0.462), (0.004, 0.005, 0.004), segs=6, rings=3)
    # Ears half up: broad triangles, the cream inside facing forward, the tips folding over.
    for x in (-1.0, 1.0):
        b.wedge("coat", [(x * 0.026, 0.752, -0.35), (x * 0.096, 0.702, -0.365), (x * 0.082, 0.835, -0.352)], 0.016)
        b.wedge("cream", [(x * 0.042, 0.75, -0.361), (x * 0.086, 0.718, -0.371), (x * 0.076, 0.81, -0.36)], 0.006)
        b.wedge("coat", [(x * 0.066, 0.82, -0.35), (x * 0.094, 0.81, -0.356), (x * 0.084, 0.788, -0.4)], 0.014)
    return b.finish(coll)


def dog_tail(coll):
    b = Builder("dog_tail", TAIL)
    # A plume hanging back and down from the croup, curling up a little at the white tip.
    b.ell("coat", (0, 0.455, 0.33), (0.035, 0.032, 0.06), tilt=40)
    b.ell("coat", (0, 0.395, 0.385), (0.042, 0.04, 0.065), tilt=55)
    b.ell("coat_hi", (0, 0.405, 0.395), (0.028, 0.025, 0.045), tilt=55)
    b.ell("coat", (0, 0.335, 0.43), (0.04, 0.038, 0.055), tilt=70)
    b.ell("white", (0, 0.29, 0.47), (0.032, 0.036, 0.038), tilt=20)
    for y, z in ((0.43, 0.36), (0.37, 0.41)):  # feathering under the plume
        b.cone("coat_hi", (0, y, z), (0, -0.035, 0.04), 0.022)
    return b.finish(coll)


def dog_leg(coll, name, front):
    l1, l2 = FRONT_LEN if front else HIND_LEN
    piv = (0.0, SHOULDER[1] if front else HIP[1], 0.0)
    if name.endswith("_up"):
        b = Builder(name, piv)
        y = piv[1]
        if front:
            b.ell("white", (0, y - 0.085, 0), (0.042, 0.115, 0.05))
            b.cone("cream", (0, y - 0.15, 0.03), (0, -0.04, 0.035), 0.02)        # elbow feathering
        else:
            b.ell("coat", (0, y - 0.075, 0.005), (0.055, 0.13, 0.08))
            b.ell("coat_hi", (0.03, y - 0.04, -0.01), (0.03, 0.06, 0.05))
            for dy in (0.06, 0.11):                                               # fur breeches
                b.cone("coat_hi", (0, y - dy, 0.06), (0, -0.04, 0.04), 0.026)
        return b.finish(coll)
    jy = piv[1] - l1
    b = Builder(name, (0.0, jy, 0.0))
    fur = "white" if front else "coat"
    b.ell(fur, (0, jy - 0.1, 0), (0.026, 0.11, 0.03))
    if front:
        b.cone("cream", (0, jy - 0.03, 0.02), (0, -0.05, 0.025), 0.016)           # feathering behind
    else:
        b.ell("white", (0, jy - 0.165, 0), (0.029, 0.05, 0.033))                  # white sock
    sole = jy - l2
    b.ell("white", (0, sole + 0.02, -0.022), (0.033, 0.021, 0.048))              # paw
    for x in (-0.012, 0.012):
        b.ell("cream", (x, sole + 0.02, -0.066), (0.009, 0.013, 0.008), segs=6, rings=4)  # toes
    return b.finish(coll)


# ---------------------------------------------------------------- preview

def render_preview(objs, path):
    """Assembled dog in its rest pose, side and three-quarter, for a quick look."""
    scene = bpy.context.scene
    cam_data = bpy.data.cameras.new("cam")
    cam_data.type = "ORTHO"
    cam_data.ortho_scale = 1.0
    cam = bpy.data.objects.new("cam", cam_data)
    scene.collection.objects.link(cam)
    target = Vector((0, 0, 0.22))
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
            dog_leg(coll, "dog_hleg_up", False), dog_leg(coll, "dog_hleg_lo", False)]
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
