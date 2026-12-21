"""Build the Jana interview test shot (onboarding tutorial, FIREGAME-146) in Blender.

A realistic MPFB character (station chief Jana) seated on a stool in a low-detail engine bay:
lockers on the left, an engine on the right, windows with a blurred street at the back, and
interview lighting (warm key, faint fill, cool rim). Five seconds of babble with blinks.

Two outputs for the look comparison:
  * option B: a painterly EEVEE render (banded shading, brush noise, ink lines, Kuwahara
    filter) written as PNG frames and an Ogg Theora video;
  * option A: the same character and set as glTF for a real-time painterly look in Godot.

Needs the MPFB extension and the MakeHuman system asset pack (CC0) in MPFB's user data.

Run (from WSL):
  "/mnt/c/Program Files/Blender Foundation/Blender 5.3/blender.exe" --background \
      --python "$(wslpath -w tools/blender/make_interview_jana.py)" -- <out_dir> [still|anim|glb|all]

<out_dir> is a Windows folder (e.g. E:\\tmp_interview). Blender is started without
--factory-startup so the MPFB extension loads.
"""
import math
import os
import random
import sys

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = ARGS[0] if ARGS else "E:\\tmp_interview"
MODE = ARGS[1] if len(ARGS) > 1 else "still"
CHAR = ARGS[2] if len(ARGS) > 2 else "jana"
os.makedirs(OUT, exist_ok=True)

FPS = 24
FRAMES = 120  # five seconds
RES = (1920, 1080)

# ---------------------------------------------------------------- MPFB access

def mpfb_module(name):
    """Import an MPFB service module whatever the extension's package path is."""
    import importlib
    for mod in list(sys.modules):
        if mod.endswith(".mpfb") or mod.endswith("mpfb"):
            try:
                return importlib.import_module(mod + ".services." + name)
            except ImportError:
                continue
    raise ImportError("MPFB extension is not loaded")


HumanService = mpfb_module("humanservice").HumanService
TargetService = mpfb_module("targetservice").TargetService
FaceService = mpfb_module("faceservice").FaceService
LocationService = mpfb_module("locationservice").LocationService


def find_asset(name, ext):
    """Path fragment of a system asset (e.g. 'bob01', '.mhclo') under MPFB's data roots."""
    for root in (LocationService.get_user_data(), LocationService.get_mpfb_data()):
        for dirpath, _dirs, files in os.walk(root):
            for f in files:
                if f.lower() == (name + ext).lower():
                    return os.path.join(dirpath, f)
    raise FileNotFoundError(name + ext)


def frag(path, subdir):
    """MPFB stores assets as fragments relative to the asset subdir (e.g. 'hair/x/x.mhclo')."""
    p = path.replace("\\", "/")
    i = p.lower().rfind("/" + subdir + "/")
    return p[i + 1:] if i >= 0 else p


# ---------------------------------------------------------------- scene basics

def reset_scene():
    bpy.ops.wm.read_homefile(use_empty=True)
    s = bpy.context.scene
    s.render.fps = FPS
    s.frame_start, s.frame_end = 1, FRAMES
    s.render.resolution_x, s.render.resolution_y = RES
    s.unit_settings.system = "METRIC"
    return s


def mat(name, color, rough=0.6, metal=0.0, emit=None, emit_strength=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*color, 1.0)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    if emit:
        b.inputs["Emission Color"].default_value = (*emit, 1.0)
        b.inputs["Emission Strength"].default_value = emit_strength
    return m


def box(name, size, loc, material, bevel=0.0, parent=None):
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=loc)
    o = bpy.context.object
    o.name = name
    o.scale = size
    bpy.ops.object.transform_apply(scale=True)
    if bevel > 0:
        m = o.modifiers.new("Bevel", "BEVEL")
        m.width = bevel
        m.segments = 2
    o.data.materials.append(material)
    if parent:
        o.parent = parent
    return o


def cylinder(name, r, depth, loc, rot, material, verts=32):
    bpy.ops.mesh.primitive_cylinder_add(radius=r, depth=depth, location=loc, rotation=rot, vertices=verts)
    o = bpy.context.object
    o.name = name
    o.data.materials.append(material)
    bpy.ops.object.shade_smooth()
    return o


# ---------------------------------------------------------------- the character

# The interview cast. Each sits in the same set and wears the same uniform; they differ in
# body (MPFB phenotype), skin, hair (MakeHuman system hair, tinted: the hair is dark grey),
# eyebrows and an optional short beard. MakeHuman age: 0.5 is 25 years, 1.0 is 90.
CAST = {
    "jana": {   # station chief, narrator
        "name": "Jana",
        "phenotype": {
            "gender": 0.0, "age": 0.6, "muscle": 0.55, "weight": 0.5, "proportions": 0.6,
            "height": 0.55, "cupsize": 0.15, "firmness": 0.5,
            "race": {"asian": 0.05, "caucasian": 0.9, "african": 0.05},
        },
        "skin": "middleage_caucasian_female", "hair": "rehmanpolanski_hair_bun_brown", "hair_tint": (1, 1, 1),
        "eyebrows": "eyebrow001", "beard": None,
    },
    "michael": {   # engine driver: dark-skinned, heavier build, short beard
        "name": "Michael",
        "phenotype": {
            "gender": 1.0, "age": 0.66, "muscle": 0.45, "weight": 1.0, "proportions": 0.55,
            "height": 0.6, "cupsize": 0.5, "firmness": 0.5,
            "race": {"asian": 0.0, "caucasian": 0.08, "african": 0.92},
        },
        "skin": "middleage_african_male", "hair": None, "buzz": (0.012, 0.01, 0.009), "hair_tint": (1, 1, 1),
        # No beard painted on the skin: it reached past the beard model and showed as a grey
        # patch on the cheeks and under the jaw.
        "eyebrows": "eyebrow004", "beard": None,
        "beard_model": "grinsegold_beard_sigmund_wip",   # community asset (CC0), worn like clothes
        "targets": {"stomach-pregnant-incr": 0.5},      # a bit of a belly
    },
    "lukas": {   # rookie: young, slim
        "name": "Lukas",
        "phenotype": {
            "gender": 1.0, "age": 0.44, "muscle": 0.55, "weight": 0.45, "proportions": 0.6,
            "height": 0.62, "cupsize": 0.5, "firmness": 0.5,
            "race": {"asian": 0.05, "caucasian": 0.9, "african": 0.05},
        },
        "skin": "young_caucasian_male", "hair": "ponytail01",
        "hair_tint": (2.9, 2.25, 1.1),   # blonde: lifts the hair texture, its own colour removed first
        "hair_grey": True,
        "eyebrows": "eyebrow009", "beard": None,
    },
}
ACTOR = CAST[CHAR]
HAIR = ACTOR["hair"] or "-no-hair-"
HAIR_TINT = ACTOR["hair_tint"]

# Expression-unit targets loaded under ARKit face-unit names, so FaceService.interpolate_targets
# carries them over to the eyebrows, eyelashes and teeth.

BOOTS = "shoes03"


FACE_KEYS = {
    "jawOpen": "mouth-open",
    "eyeBlinkLeft": "eye-left-closure",
    "eyeBlinkRight": "eye-right-closure",
    "mouthSmileLeft": "mouth-corner-puller",
    "browInnerUp": "eyebrows-left-inner-up",
}


def build_actor():
    info = HumanService._create_default_human_info_dict()
    info["phenotype"] = ACTOR["phenotype"]
    info["name"] = ACTOR["name"]
    info["rig"] = "game_engine"
    info["eyes"] = frag(find_asset("high-poly", ".mhclo"), "eyes")
    info["eyebrows"] = frag(find_asset(ACTOR["eyebrows"], ".mhclo"), "eyebrows")
    info["eyelashes"] = frag(find_asset("eyelashes01", ".mhclo"), "eyelashes")
    info["teeth"] = frag(find_asset("teeth_base", ".mhclo"), "teeth")
    info["tongue"] = frag(find_asset("tongue01", ".mhclo"), "tongue")
    info["hair"] = frag(find_asset(HAIR, ".mhclo"), "hair") if ACTOR["hair"] else ""
    info["skin_mhmat"] = frag(find_asset(ACTOR["skin"], ".mhmat"), "skins")
    info["skin_material_type"] = "MAKESKIN"
    settings = HumanService.get_default_deserialization_settings()
    settings["subdiv_levels"] = 1
    settings["load_clothes"] = True
    # Black ankle boots from the MakeHuman system assets (CC0); a beard model is worn like clothes too.
    clothes = [BOOTS] + ([ACTOR["beard_model"]] if ACTOR.get("beard_model") else [])
    info["clothes"] = [frag(find_asset(c, ".mhclo"), "clothes") for c in clothes]
    body = HumanService.deserialize_from_dict(info, settings)
    for target, weight in ACTOR.get("targets", {}).items():
        TargetService.load_target(body, find_asset(target, ".target.gz"), weight=weight, name=target)
    for key, target in FACE_KEYS.items():
        path = find_asset(target, ".target.gz")
        TargetService.load_target(body, path, weight=0.0, name=key)
    FaceService.interpolate_targets(body)
    return body


def rig_of(body):
    return body.parent if body.parent and body.parent.type == "ARMATURE" else None


def aim(arm, bone, direction, roll_keep=True):
    """Turn a pose bone so its Y axis points along `direction` (world space)."""
    bpy.context.view_layer.update()
    pb = arm.pose.bones[bone]
    wm = arm.matrix_world @ pb.matrix
    cur = (wm.to_3x3() @ Vector((0, 1, 0))).normalized()
    q = cur.rotation_difference(Vector(direction).normalized())
    rot = q.to_matrix() @ wm.to_3x3()
    new = Matrix.Translation(wm.translation) @ rot.to_4x4()
    pb.matrix = arm.matrix_world.inverted() @ new
    bpy.context.view_layer.update()


def seat(arm):
    """Seated, hands resting on the thighs, facing the camera (-Y)."""
    for side, sx in (("l", 1), ("r", -1)):
        aim(arm, "thigh_" + side, (0.12 * sx, -1.0, -0.04))
        aim(arm, "calf_" + side, (0.04 * sx, 0.12, -1.0))
        aim(arm, "foot_" + side, (0.05 * sx, -1.0, -0.35))
    aim(arm, "spine_01", (0, -0.12, 1.0))
    aim(arm, "spine_02", (0, -0.05, 1.0))
    aim(arm, "spine_03", (0, 0.02, 1.0))
    for side, sx in (("l", 1), ("r", -1)):
        aim(arm, "upperarm_" + side, (0.2 * sx, -0.32, -1.0))
        aim(arm, "lowerarm_" + side, (-0.12 * sx, -1.0, -0.22))
        aim(arm, "hand_" + side, (-0.1 * sx, -1.0, -0.45))
    aim(arm, "neck_01", (0, -0.06, 1.0))
    aim(arm, "head", (0.02, -0.04, 1.0))


COVERED = set()  # body vertices under a garment (removed from the body once dressed)
JOINTS = []      # rest-pose joint positions in body space, where the cloth folds most (kit_bands)


def wrinkle_texture():
    t = bpy.data.textures.get("Wrinkles")
    if t is None:
        t = bpy.data.textures.new("Wrinkles", "DISTORTED_NOISE")
        t.noise_scale = 0.11
        t.distortion = 1.2
        t.noise_distortion = "BLENDER_ORIGINAL"
    return t


def uniform_part(body, name, groups, offset, color, z_min=-1.0, z_max=9.0, smooth=12, bands=None, cover=True,
                 keep=None, bare_edge=None, sleeve_puff=0.5, hems=(), keep_skin=None):
    """A garment cut from the body: the faces whose strongest bone is one of `groups`,
    pushed out along the normals and kept on the rig (same vertex groups). `bands(bone, co,
    normal)` gives the two band coordinates of a rest-pose point (see kit_bands), which the
    cloth material turns into reflective stripes. With `cover` the skin under it is removed,
    except near its edges. `keep(bone, co)` can cut the garment further; `hems` are clean
    plane cuts (point, normal, bone prefix): faces past the plane on that bone are dropped."""
    bpy.ops.object.select_all(action="DESELECT")
    body.select_set(True)
    bpy.context.view_layer.objects.active = body
    bpy.ops.object.duplicate()
    g = bpy.context.object
    g.name = name
    if g.data.shape_keys:
        for kb in g.data.shape_keys.key_blocks:
            if kb.name in FACE_KEYS:
                kb.value = 0.0
        bpy.ops.object.shape_key_remove(all=True, apply_mix=True)
    for m in list(g.modifiers):
        if m.type != "ARMATURE":
            g.modifiers.remove(m)
    idx = {vg.index: vg.name for vg in g.vertex_groups}
    helper = {i for i, n in idx.items() if n.lower().startswith("helper") or n in ("HelperGeometry", "JointCubes")}
    bones = {i for i, n in idx.items() if n in rig_of(body).data.bones}

    def dominant(v, deform):
        return max(((i, wt) for i, wt in v[deform].items() if i in bones), key=lambda kv: kv[1], default=(None, 0.0))[0]

    bm = bmesh.new()
    bm.from_mesh(g.data)
    deform = bm.verts.layers.deform.active
    keep_vert = []
    for v in bm.verts:
        if any(i in helper and wt > 0.0 for i, wt in v[deform].items()):
            keep_vert.append(False)
        else:
            best = dominant(v, deform)
            keep_vert.append(best is not None and idx[best] in groups and z_min <= v.co.z <= z_max
                             and (keep is None or keep(idx[best], v.co)))
    bm.verts.ensure_lookup_table()
    if cover:
        # Skin stays under the last two rings of the garment, so no gap opens at its edges.
        edge = {v.index for v in bm.verts if keep_vert[v.index] and any(not keep_vert[n.index] for e in v.link_edges for n in e.verts)}
        for _ in range(2):
            edge |= {n.index for i in list(edge) for e in bm.verts[i].link_edges for n in e.verts if keep_vert[n.index]}
        # ...except where `bare_edge(co)` says the edge is hidden anyway (under the collar).
        # Skin past a hem plane stays too (and 4 cm inside it), so the arm carries on up into
        # the sleeve instead of ending where the garment's rough cut was.
        def under_hem(co):
            return (any((co - p).dot(n) > -0.04 and (co - p).length < 0.25 for p, n, _ in hems)
                    or (keep_skin is not None and keep_skin(co)))
        COVERED.update(i for i, k in enumerate(keep_vert)
                       if k and not under_hem(bm.verts[i].co)
                       and (i not in edge or (bare_edge is not None and bare_edge(bm.verts[i].co))))
    drop = [f for f in bm.faces if not all(keep_vert[v.index] for v in f.verts)]
    bmesh.ops.delete(bm, geom=drop, context="FACES_ONLY")
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    # Finer mesh, so the stripes come out crisp (weights are interpolated by the split).
    bmesh.ops.subdivide_edges(bm, edges=bm.edges[:], cuts=2, use_grid_fill=True)
    for point, normal, prefix in hems:
        bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], plane_co=point, plane_no=normal)
        past = lambda v: (v.co - point).dot(normal) > 1e-5
        near = lambda f: (f.calc_center_median() - point).length < 0.2
        bmesh.ops.delete(bm, geom=[f for f in bm.faces if near(f) and all(past(v) for v in f.verts)], context="FACES_ONLY")
        bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    bm.normal_update()
    # Rings from the open edges: smoothing is faded out towards the edges, or it would pull
    # them back and open holes (neckline, sleeves, hems).
    ring = {v.index: 0 for v in bm.verts if v.is_boundary}
    frontier = list(ring)
    bm.verts.ensure_lookup_table()
    for k in range(1, 14):
        nxt = []
        for i in frontier:
            for e in bm.verts[i].link_edges:
                o = e.other_vert(bm.verts[i])
                if o.index not in ring:
                    ring[o.index] = k
                    nxt.append(o.index)
        frontier = nxt
    coords, puff, folds = [], [], []
    for v in bm.verts:
        best = dominant(v, deform)
        bone = idx[best] if best is not None else ""
        coords.append(bands(bone, v.co, v.normal) if bands else (NO_BAND, NO_BAND))
        # Sleeves stand off the arm less than the jacket off the body, so the shoulders keep
        # the square line of a stiff fire jacket instead of ballooning.
        puff.append(sleeve_puff if bone.startswith("upperarm") else 0.65 if bone.startswith("lowerarm") else 1.0)
        # Cloth bunches at the joints: folds are deepest at elbows, knees, hips and armpits.
        near = max((math.exp(-((v.co - j).length / 0.07) ** 2) for j in JOINTS), default=0.0)
        folds.append(0.3 + 0.7 * near)
    bm.to_mesh(g.data)
    bm.free()
    keep_smooth = [min(1.0, ring.get(i, 14) / 14.0) ** 2 for i in range(len(puff))]
    # Open edges sit closer to the body (a waistband or hem is snug), so they do not flare.
    puff = [w * (0.35 + 0.65 * min(1.0, ring.get(i, 14) / 8.0)) for i, w in enumerate(puff)]
    # No wrinkles right at an open edge either: hems stay crisp.
    folds = [w * min(1.0, ring.get(i, 14) / 6.0) for i, w in enumerate(folds)]
    for group, weights in (("PuffWeight", puff), ("FoldWeight", folds), ("SmoothWeight", keep_smooth)):
        vg = g.vertex_groups.new(name=group)
        for i, w in enumerate(weights):
            vg.add([i], w, "REPLACE")
    for k, attr_name in enumerate(("band_t", "band_v")):
        att = g.data.attributes.new(attr_name, "FLOAT", "POINT")
        for i, c in enumerate(coords):
            att.data[i].value = c[k]
    g.data.materials.clear()
    g.data.materials.append(cloth_material(name, color))
    disp = g.modifiers.new("Puff", "DISPLACE")
    disp.strength = offset
    disp.mid_level = 0.0
    disp.vertex_group = "PuffWeight"
    bpy.ops.object.modifier_move_to_index(modifier="Puff", index=0)
    nxt = 1
    if smooth:
        # Smoothing in rest pose blurs the anatomy under thick fire-kit cloth.
        sm = g.modifiers.new("Loose", "SMOOTH")
        sm.factor = 1.0
        sm.iterations = smooth * 9  # the mesh is three times finer after the subdivision
        sm.vertex_group = "SmoothWeight"
        bpy.ops.object.modifier_move_to_index(modifier="Loose", index=1)
        nxt = 2
    # Wrinkles: a distorted noise pushes the cloth in and out, most at the joints.
    wr = g.modifiers.new("Wrinkles", "DISPLACE")
    wr.texture = wrinkle_texture()
    wr.texture_coords = "LOCAL"
    wr.strength = 0.012
    wr.mid_level = 0.5
    wr.vertex_group = "FoldWeight"
    bpy.ops.object.modifier_move_to_index(modifier="Wrinkles", index=nxt)
    sol = g.modifiers.new("Thickness", "SOLIDIFY")
    sol.thickness = 0.006
    sub = g.modifiers.new("Smooth", "SUBSURF")
    sub.levels = 1
    sub.render_levels = 1
    bpy.ops.object.shade_smooth()
    return g


KIT = (0.014, 0.018, 0.038)          # dark navy fire kit
YELLOW = (0.9, 0.72, 0.02)
SILVER = (0.55, 0.56, 0.58)
STRIPE = 0.016                       # one strip of a yellow-silver-yellow band, in metres
NO_BAND = -50.0                      # a coordinate no band starts near
ARM_OFFSET = 10.0                    # band_t of the sleeves: 10 + distance from the shoulder
LEG_OFFSET = -20.0                   # band_t of the legs: height - 20
# Where the yellow-silver-yellow bands start, along band_t and band_v (filled in by kit_bands).
BAND_STARTS = {"t": [], "v": []}
SHIRT = (0.014, 0.024, 0.07)         # navy station shirt
NECK_HOLE = 0.072                    # radius of the shirt's neck hole about the neck axis (rest)
BELT_HEIGHT = 0.0                    # ray origin height above the pelvis joint for the belt (posed)
ARM_ALONG = {}                       # "along": distance from the shoulder along the arm (kit_bands)


def kit_bands(body):
    """Band layout of the jacket and trousers (as on German fire kit): a band round the chest,
    one round the hem, two round each sleeve, two vertical strips down the front, and two
    bands round each shin. Returns a function giving, for a rest-pose point, `band_t` (height
    on the body, distance along the arm on the sleeves, kept apart by offsets so no band sits
    on the seam between them) and `band_v` (distance from the middle on the jacket front)."""
    arm = rig_of(body)
    to_body = body.matrix_world.inverted() @ arm.matrix_world
    b = lambda n: (to_body @ arm.data.bones[n].head_local, to_body @ arm.data.bones[n].tail_local)
    shoulder = b("upperarm_l")[0].z
    JOINTS[:] = [b(n)[0] for n in ("lowerarm_l", "lowerarm_r", "calf_l", "calf_r", "thigh_l", "thigh_r",
                                    "upperarm_l", "upperarm_r")]
    hem = 0.86
    chest = shoulder - 0.17
    # Only the trousers carry bands now (two round each shin); the shirt is plain.
    BAND_STARTS["t"] = [LEG_OFFSET + 0.22, LEG_OFFSET + 0.32]
    BAND_STARTS["v"] = []
    print("KIT bands: shoulder %.3f chest %.3f" % (shoulder, chest))

    def along(co, side):
        """Distance from the shoulder joint along the arm."""
        uh, ut = b("upperarm_" + side)
        lh, lt = b("lowerarm_" + side)
        d = (co - uh).dot((ut - uh).normalized())
        if d > (ut - uh).length:
            d = (ut - uh).length + (co - lh).dot((lt - lh).normalized())
        return d

    ARM_ALONG["along"] = along

    def coords(bone, co, n):
        if bone.startswith(("upperarm", "lowerarm")):
            return ARM_OFFSET + along(co, bone[-1]), NO_BAND
        if bone.startswith(("thigh", "calf", "foot")):
            return LEG_OFFSET + co.z, NO_BAND
        front = n.y < -0.3 and hem + 3 * STRIPE < co.z < chest
        return co.z, abs(co.x) if front else NO_BAND

    return coords


def cloth_material(name, color):
    """Fire-kit cloth: navy with yellow-silver-yellow bands drawn from the band coordinates
    (crisp at any mesh density), plus a fine weave and soft creases as bump."""
    m = bpy.data.materials.new(name + "_cloth")
    m.use_nodes = True
    nt = m.node_tree
    N, L = nt.nodes.new, nt.links.new
    bsdf = nt.nodes["Principled BSDF"]
    bsdf.inputs["Roughness"].default_value = 0.82

    def math(op, a, b=None):
        n = N("ShaderNodeMath")
        n.operation = op
        for i, x in enumerate((a, b)):
            if x is None:
                continue
            if isinstance(x, (int, float)):
                n.inputs[i].default_value = x
            else:
                L(x, n.inputs[i])
        return n.outputs[0]

    def window(t, lo, hi):
        return math("MULTIPLY", math("GREATER_THAN", t, lo), math("LESS_THAN", t, hi))

    yellow = silver = None
    for attr_name, key in (("band_t", "t"), ("band_v", "v")):
        attr = N("ShaderNodeAttribute")
        attr.attribute_type = "GEOMETRY"
        attr.attribute_name = attr_name
        t = attr.outputs["Fac"]
        for start in BAND_STARTS[key]:
            y = window(t, start, start + 3 * STRIPE)
            sv = window(t, start + STRIPE, start + 2 * STRIPE)
            yellow = y if yellow is None else math("MAXIMUM", yellow, y)
            silver = sv if silver is None else math("MAXIMUM", silver, sv)
    mix_y = N("ShaderNodeMix")
    mix_y.data_type = "RGBA"
    mix_y.inputs["A"].default_value = (*color, 1)
    mix_y.inputs["B"].default_value = (*YELLOW, 1)
    mix_s = N("ShaderNodeMix")
    mix_s.data_type = "RGBA"
    mix_s.inputs["B"].default_value = (*SILVER, 1)
    if yellow is not None:
        L(yellow, mix_y.inputs["Factor"])
        L(silver, mix_s.inputs["Factor"])
        # The reflective strips are smoother and a little metallic.
        L(math("SUBTRACT", 0.82, math("MULTIPLY", yellow, 0.4)), bsdf.inputs["Roughness"])
    else:
        mix_y.inputs["Factor"].default_value = 0.0
        mix_s.inputs["Factor"].default_value = 0.0
    L(mix_y.outputs["Result"], mix_s.inputs["A"])
    L(mix_s.outputs["Result"], bsdf.inputs["Base Color"])
    tc = N("ShaderNodeTexCoord")
    weave = N("ShaderNodeTexNoise")
    weave.inputs["Scale"].default_value = 900.0
    crease = N("ShaderNodeTexNoise")
    crease.inputs["Scale"].default_value = 9.0
    crease.inputs["Detail"].default_value = 6.0
    crease.inputs["Distortion"].default_value = 1.5
    for tex in (weave, crease):
        L(tc.outputs["Object"], tex.inputs["Vector"])
    folds = N("ShaderNodeTexWave")
    folds.wave_type = "BANDS"
    folds.bands_direction = "Z"
    folds.inputs["Scale"].default_value = 6.0
    folds.inputs["Distortion"].default_value = 12.0
    folds.inputs["Detail"].default_value = 3.0
    L(tc.outputs["Object"], folds.inputs["Vector"])
    b0 = N("ShaderNodeBump")
    b0.inputs["Strength"].default_value = 0.3
    b0.inputs["Distance"].default_value = 0.003
    L(folds.outputs["Fac"], b0.inputs["Height"])
    b1 = N("ShaderNodeBump")
    L(b0.outputs["Normal"], b1.inputs["Normal"])
    b1.inputs["Strength"].default_value = 0.25
    b1.inputs["Distance"].default_value = 0.002
    L(crease.outputs["Fac"], b1.inputs["Height"])
    b2 = N("ShaderNodeBump")
    b2.inputs["Strength"].default_value = 0.12
    b2.inputs["Distance"].default_value = 0.0005
    L(weave.outputs["Fac"], b2.inputs["Height"])
    L(b1.outputs["Normal"], b2.inputs["Normal"])
    L(b2.outputs["Normal"], bsdf.inputs["Normal"])
    return m


def helmet(loc):
    white = mat("helmet", (0.92, 0.92, 0.9), 0.25)
    bpy.ops.mesh.primitive_uv_sphere_add(radius=0.15, location=loc, segments=48, ring_count=24)
    h = bpy.context.object
    h.name = "Helmet"
    h.scale = (1.0, 1.15, 0.9)
    bm = bmesh.new()
    bm.from_mesh(h.data)
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if v.co.z < -0.01], context="VERTS")
    bm.to_mesh(h.data)
    bm.free()
    h.modifiers.new("Shell", "SOLIDIFY").thickness = 0.012
    h.data.materials.append(white)
    bpy.ops.object.shade_smooth()
    return h


# ---------------------------------------------------------------- the set (low detail)

def remove_covered_skin(body):
    """Delete the body skin under the garments so it can't poke through when the rig bends.
    Shape keys survive, as the vertices go in edit mode."""
    bpy.ops.object.select_all(action="DESELECT")
    bpy.context.view_layer.objects.active = body
    body.select_set(True)
    bpy.ops.object.mode_set(mode="OBJECT")
    for v in body.data.vertices:
        v.select = v.index in COVERED
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.delete(type="VERT")
    bpy.ops.object.mode_set(mode="OBJECT")


def remove_helpers(body):
    bpy.ops.object.select_all(action="DESELECT")
    bpy.context.view_layer.objects.active = body
    body.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="DESELECT")
    for vg in body.vertex_groups:
        if vg.name in ("HelperGeometry", "JointCubes"):
            body.vertex_groups.active_index = vg.index
            bpy.ops.object.vertex_group_select()
    bpy.ops.mesh.delete(type="VERT")
    bpy.ops.object.mode_set(mode="OBJECT")


LOCKER_FACE = -1.05   # x of the locker doors
ENGINE_SIDE = 1.1    # x of the engine's near side
SUBJECT_X = (LOCKER_FACE + ENGINE_SIDE) / 2   # Jana sits midway between them
BACK_WALL = 4.5       # y of the window wall


def build_set():
    concrete = mat("concrete", (0.05, 0.05, 0.055), 0.4)
    wall = mat("wall", (0.07, 0.1, 0.16), 0.9)
    locker_m = mat("locker", (0.32, 0.03, 0.025), 0.4, 0.3)
    vent_dark = mat("vent_dark", (0.01, 0.003, 0.003), 0.8)
    red = mat("engine_red", (0.5, 0.025, 0.02), 0.35)
    chrome = mat("chrome", (0.3, 0.31, 0.33), 0.6, 0.4)
    tyre = mat("tyre", (0.03, 0.03, 0.03), 0.8)
    yellow = mat("stripe", (0.85, 0.66, 0.05), 0.4)
    frame = mat("window_frame", (0.1, 0.11, 0.12), 0.5, 0.5)
    steel = mat("steel", (0.2, 0.2, 0.22), 0.4, 0.8)

    bpy.ops.mesh.primitive_plane_add(size=60, location=(0, 0, 0))
    bpy.context.object.data.materials.append(floor_material())
    # Painted safety line along the engine bay and a drain grate.
    box("BayLine", (0.08, 9.0, 0.002), (ENGINE_SIDE - 0.3, 1.0, 0.001), mat("bay_line", (0.75, 0.6, 0.05), 0.55))
    box("Drain", (0.25, 1.4, 0.004), (ENGINE_SIDE - 0.65, 2.2, 0.002), mat("drain", (0.02, 0.02, 0.022), 0.4, 0.8))
    for k in range(14):
        box("DrainSlot", (0.2, 0.012, 0.005), (ENGINE_SIDE - 0.65, 1.55 + k * 0.1, 0.004), steel)
    # Closed back wall with gear in the dark behind Jana: wall panels, a cable tray, a conduit,
    # and conduits.
    box("BackWall", (12, 0.25, 5.2), (0, BACK_WALL, 2.6), wall)
    box("Ceiling", (12, 20, 0.2), (0, 0, 5.2), wall)
    wy = BACK_WALL - 0.125
    for x in (-1.6, -0.55, 0.5, 1.55):
        box("PanelSeam", (0.012, 0.01, 5.0), (x, wy - 0.005, 2.5), mat("seam", (0.02, 0.03, 0.05), 0.7))
    box("CableTray", (6.0, 0.12, 0.06), (0, wy - 0.06, 2.75), steel)
    for x in (-1.2, -0.2, 0.8):
        box("TrayBracket", (0.03, 0.12, 0.12), (x, wy - 0.06, 2.7), steel)
    cylinder("Conduit", 0.012, 2.6, (1.25, wy - 0.02, 1.45), (0, 0, 0), steel)
    cylinder("Conduit", 0.012, 2.6, (1.29, wy - 0.02, 1.45), (0, 0, 0), steel)
    build_gear_wall(steel, chrome)

    # Lockers along the left wall, with a bench in front.
    lx = LOCKER_FACE - 0.25
    box("LeftWall", (0.2, 20, 6), (lx - 0.35, 0, 3), wall)
    for i in range(10):
        y = -2.4 + i * 0.6
        locker = box("Locker", (0.5, 0.56, 1.95), (lx, y, 0.98), locker_m, bevel=0.01)
        # Vent slots cut into the door; their insides take the dark cutter material.
        slots = [box("VentCut", (0.06, 0.32, 0.018), (LOCKER_FACE, y, 1.7 - k * 0.05), vent_dark) for k in range(4)]
        for o in bpy.context.selected_objects:
            o.select_set(False)
        for o in slots:
            o.select_set(True)
        bpy.context.view_layer.objects.active = slots[0]
        bpy.ops.object.join()
        boolean_cut(locker, slots[0], transfer=True)
        box("Handle", (0.02, 0.03, 0.18), (LOCKER_FACE + 0.01, y + 0.19, 1.05), chrome)

    build_engine(red, chrome, tyre, yellow, steel)

def bone_parent(o, arm, bone):
    """Keep `o` where it is and let it follow `bone` from now on."""
    bpy.context.view_layer.update()
    world = o.matrix_world.copy()
    o.parent = arm
    o.parent_type = "BONE"
    o.parent_bone = bone
    bpy.context.view_layer.update()
    o.matrix_world = world


def shirt_neck_edge(base, axis):
    """World positions of the shirt's neck edge as posed: its open-edge vertices near the
    neck, read with the thickness and subdivision switched off (they would close the edge)."""
    shirt = bpy.data.objects["Shirt"]
    off = [m for m in shirt.modifiers if m.type in ("SOLIDIFY", "SUBSURF")]
    for m in off:
        m.show_viewport = False
    bpy.context.view_layer.update()
    ev = shirt.evaluated_get(bpy.context.evaluated_depsgraph_get())
    me = ev.to_mesh()
    bm = bmesh.new()
    bm.from_mesh(me)
    pts = []
    for v in bm.verts:
        if v.is_boundary:
            w = ev.matrix_world @ v.co
            h = (w - base).dot(axis)
            if h > -0.09 and ((w - base) - axis * h).length < 0.14:
                pts.append(w)
    bm.free()
    ev.to_mesh_clear()
    for m in off:
        m.show_viewport = True
    bpy.context.view_layer.update()
    return pts


def collar(body, arm):
    """Shirt collar round the neck: it starts at the shirt's neck edge (tucked just under it,
    so there is no gap), stands up close round the neck, folds over and lies back down, with
    two short points either side of the open front."""
    bpy.context.view_layer.update()
    pb = arm.pose.bones["neck_01"]
    base = arm.matrix_world @ pb.head
    axis = ((arm.matrix_world @ pb.tail) - base).normalized()
    side = axis.cross(Vector((0, -1, 0))).normalized()   # towards Jana's left
    fwd = side.cross(axis).normalized()                  # towards the camera
    ev = body.evaluated_get(bpy.context.evaluated_depsgraph_get())
    # Neck radius per direction, from the skin a little above the base.
    rad = {}
    for v in ev.data.vertices:
        w = ev.matrix_world @ v.co
        h = (w - base).dot(axis)
        if 0.005 < h < 0.035:
            d = (w - base) - axis * h
            if d.length < 0.1:
                k = round(math.degrees(math.atan2(d.dot(side), d.dot(fwd))) / 15) % 24
                rad[k] = max(rad.get(k, 0.0), d.length)
    edge = shirt_neck_edge(base, axis)
    angle = lambda p: math.atan2((p - base).dot(side), (p - base).dot(fwd)) % (2 * math.pi)
    edge = sorted(((angle(p), p) for p in edge), key=lambda t: t[0])

    def foot_at(a):
        """Point of the shirt's neck edge in direction `a` (averaged over its neighbours)."""
        near = sorted(edge, key=lambda t: abs(math.atan2(math.sin(t[0] - a), math.cos(t[0] - a))))[:4]
        return sum((p for _, p in near), Vector()) / len(near)

    n_seg, gap = 48, math.radians(12)
    cols = []
    feet = []
    for i in range(n_seg + 1):
        a = gap + (2 * math.pi - 2 * gap) * i / n_seg
        radial = (fwd * math.cos(a) + side * math.sin(a)).normalized()
        r_neck = rad.get(round(math.degrees(a) / 15) % 24, 0.058) + 0.005
        front = max(0.0, 1.0 - min(a, 2 * math.pi - a) / math.radians(45))  # 1 at the opening
        stand = 0.024 - 0.008 * front
        foot = foot_at(a) if edge else base + radial * (r_neck + 0.01)
        feet.append((a, radial, r_neck, front, stand, foot))
    # The shirt's neck edge is uneven: smooth the foot heights and radii along the collar so
    # it runs as one clean band instead of ruffling.
    hs = [(f[5] - base).dot(axis) for f in feet]
    rs = [((f[5] - base) - axis * h).length for f, h in zip(feet, hs)]
    for _ in range(8):
        hs = [hs[0]] + [(hs[i - 1] + 2 * hs[i] + hs[i + 1]) / 4 for i in range(1, len(hs) - 1)] + [hs[-1]]
        rs = [rs[0]] + [(rs[i - 1] + 2 * rs[i] + rs[i + 1]) / 4 for i in range(1, len(rs) - 1)] + [rs[-1]]
    for (a, radial, r_neck, front, stand, _f), fh, fr in zip(feet, hs, rs):
        foot = base + radial * max(fr, r_neck + 0.004) + axis * fh
        top = base + radial * r_neck + axis * (fh + stand)
        cols.append([
            foot - axis * 0.01 - radial * 0.004,                               # tucked under the shirt edge
            foot + axis * 0.004,                                               # at the edge
            top,                                                               # top of the stand
            top + axis * 0.003 + radial * 0.006,                               # fold
            foot + axis * (0.008 - 0.02 * front) + radial * (0.02 + 0.012 * front),   # lies down; points
        ])
    bm = bmesh.new()
    verts = [[bm.verts.new(p) for p in col] for col in cols]
    for i in range(n_seg):
        for k in range(len(cols[0]) - 1):
            bm.faces.new((verts[i][k], verts[i + 1][k], verts[i + 1][k + 1], verts[i][k + 1]))
    me = bpy.data.meshes.new("Collar")
    bm.to_mesh(me)
    bm.free()
    o = bpy.data.objects.new("Collar", me)
    bpy.context.scene.collection.objects.link(o)
    o.modifiers.new("Thickness", "SOLIDIFY").thickness = 0.003
    o.modifiers.new("Smooth", "SUBSURF").levels = 2
    o.data.materials.append(mat("collar", SHIRT, 0.8))
    for f in me.polygons:
        f.use_smooth = True
    bone_parent(o, arm, "spine_03")


def belt(arm):
    """Black leather belt round the hips: a level ring (no tilt, whatever the seated waistline
    does) at the height of the trousers' top at the sides, wrapped round whatever is outermost
    there (trousers or the tucked-in shirt), with a smoothed radius and a buckle on its front."""
    trousers = bpy.data.objects["Trousers"]
    shirt = bpy.data.objects["Shirt"]
    bpy.context.view_layer.update()
    dg = bpy.context.evaluated_depsgraph_get()
    cloth = [o.evaluated_get(dg) for o in (trousers, shirt)]
    pelvis = arm.matrix_world @ arm.pose.bones["pelvis"].head
    axis = Vector((0, 0, 1))
    side = Vector((1, 0, 0))     # towards Jana's left
    fwd = Vector((0, -1, 0))     # towards the camera
    centre = pelvis + axis * BELT_HEIGHT
    n_seg = 64

    def surface(radial, h, only=None):
        """Outermost cloth in direction `radial` at height `h`, if it is round the waist (on
        the near side and close in, not the thighs in front)."""
        best = None
        for ev in (only,) if only else cloth:
            inv = ev.matrix_world.inverted()
            ok, loc, _n, _ = ev.ray_cast(inv @ (centre + axis * h + radial * 0.4), inv.to_3x3() @ -radial)
            if not ok:
                continue
            p = ev.matrix_world @ loc
            d = ((p - centre) - axis * (p - centre).dot(axis)).dot(radial)
            if 0.04 < d < 0.21 and (best is None or d > best[0]):
                best = (d, p)
        return best[1] if best else None

    # Height: the highest point of the trousers' top (front or sides), so the belt covers
    # their edge all round.
    top = max(next((h for h in (0.25 - 0.004 * k for k in range(120)) if surface(r, h, cloth[0]) is not None), 0.1)
              for r in (fwd, side, -side))
    mid = top - 0.014
    dirs = [(fwd * math.cos(2 * math.pi * i / n_seg) + side * math.sin(2 * math.pi * i / n_seg)).normalized()
            for i in range(n_seg)]
    radii = []
    for radial in dirs:
        # Measured at the belt's own height and just above and below it; the innermost of
        # the three pulls it in to the waist (a belt is tight, the cloth bunches under it).
        hits = [surface(radial, h) for h in (mid - 0.008, mid, mid + 0.008)]
        ds = [((p - centre) - axis * (p - centre).dot(axis)).length for p in hits if p is not None]
        radii.append(min(ds) if ds else None)
    # A direction with no hit takes the radius of its nearest measured neighbours.
    for i, r in enumerate(radii):
        if r is None:
            near = [radii[(i + k) % n_seg] for k in range(-6, 7) if radii[(i + k) % n_seg] is not None]
            radii[i] = min(near) if near else 0.15
    radii = [(radii[i - 1] + 2 * radii[i] + radii[(i + 1) % n_seg]) / 4 for i in range(n_seg)]
    rings = [[centre + axis * (mid + h) + radial * (r + 0.002) for radial, r in zip(dirs, radii)]
             for h in (-0.018, 0.018)]
    bm = bmesh.new()
    verts = [[bm.verts.new(p) for p in ring] for ring in rings]
    for i in range(n_seg):
        j = (i + 1) % n_seg
        bm.faces.new((verts[0][i], verts[0][j], verts[1][j], verts[1][i]))
    me = bpy.data.meshes.new("Belt")
    bm.to_mesh(me)
    bm.free()
    o = bpy.data.objects.new("Belt", me)
    bpy.context.scene.collection.objects.link(o)
    sol = o.modifiers.new("Thickness", "SOLIDIFY")
    sol.thickness = 0.004
    sol.offset = 1.0
    o.modifiers.new("Smooth", "SUBSURF").levels = 1
    o.data.materials.append(mat("belt", (0.012, 0.01, 0.01), 0.45))
    for f in me.polygons:
        f.use_smooth = True
    bone_parent(o, arm, "pelvis")
    # Buckle on the front of the belt.
    bpy.context.view_layer.update()
    evb = o.evaluated_get(bpy.context.evaluated_depsgraph_get())
    invb = evb.matrix_world.inverted()
    front_mid = (rings[0][0] + rings[1][0]) / 2
    start = front_mid + fwd * 0.4
    ok, loc, n, _ = evb.ray_cast(invb @ start, invb.to_3x3() @ -fwd)
    if ok:
        decal(o, "Buckle", (0.055, 0.04), evb.matrix_world @ loc, (evb.matrix_world.to_3x3() @ n).normalized(),
              mat("buckle", (0.6, 0.6, 0.62), 0.25, 1.0), arm, "pelvis", 0.001, 0.005, tangent=side)
    else:
        print("DETAIL missed Buckle")


def decal(target, name, size, centre, normal, material, arm, bone, lift=0.0015, thickness=0.003, disk=False,
          tangent=Vector((1, 0, 0))):
    """A flat piece (patch, pocket, tag) laid onto `target`'s surface: a fine grid or disc
    shrink-wrapped onto the cloth, so it follows the curve instead of standing off it."""
    y = -normal
    x = (tangent - y * tangent.dot(y)).normalized()
    z = x.cross(y)
    rot = Matrix((x, y, z)).transposed().to_4x4()
    if disk:
        bpy.ops.mesh.primitive_circle_add(vertices=32, radius=size[0] / 2, fill_type="TRIFAN")
    else:
        bpy.ops.mesh.primitive_grid_add(x_subdivisions=max(3, int(size[0] / 0.005)), y_subdivisions=max(3, int(size[1] / 0.005)),
                                        size=1.0)
        bpy.context.object.scale = (size[0], size[1], 1.0)
        bpy.ops.object.transform_apply(scale=True)
    o = bpy.context.object
    o.name = name
    # The grid lies in local XY; turn it to face out along the normal (local -Y of `rot`).
    o.matrix_world = Matrix.Translation(centre) @ rot @ Matrix.Rotation(math.radians(90), 4, "X")
    sw = o.modifiers.new("OnCloth", "SHRINKWRAP")
    sw.target = target
    sw.wrap_method = "NEAREST_SURFACEPOINT"
    sw.wrap_mode = "ABOVE_SURFACE"
    sw.offset = lift
    if not disk and min(size) > 0.02:
        # Evens out the small kinks nearest-point wrapping leaves where the cloth curves
        # (not on discs and small pieces, which it would shrink).
        sm = o.modifiers.new("Even", "SMOOTH")
        sm.factor = 0.8
        sm.iterations = 6
    sol = o.modifiers.new("Thickness", "SOLIDIFY")
    sol.thickness = thickness
    sol.offset = 1.0
    o.data.materials.append(material)
    for f in o.data.polygons:
        f.use_smooth = True
    bone_parent(o, arm, bone)
    return o


def shirt_details(arm):
    """Details of the station shirt (after a fire service duty shirt): two chest pockets
    with buttoned flaps, a button placket from the hem to the collar, epaulettes, round
    patches on both sleeves, a name tag over the right pocket and a badge over the left.
    Heights are measured down from the base of the neck."""
    shirt = bpy.data.objects["Shirt"]
    bpy.context.view_layer.update()
    ev = shirt.evaluated_get(bpy.context.evaluated_depsgraph_get())
    inv = ev.matrix_world.inverted()
    cloth = mat("shirt_detail", SHIRT, 0.8)
    button = mat("button", (0.02, 0.025, 0.05), 0.3)
    white = mat("name_tag", (0.85, 0.85, 0.82), 0.5)
    badge_m = mat("badge", (0.75, 0.6, 0.25), 0.3, 1.0)
    patch_m = mat("sleeve_patch", (0.1, 0.18, 0.45), 0.6)
    bw = lambda bone: arm.matrix_world @ arm.pose.bones[bone].head
    neck = bw("neck_01")
    mid_x = neck.x

    def hit(origin, direction, name):
        ok, loc, normal, _ = ev.ray_cast(inv @ origin, inv.to_3x3() @ direction)
        if not ok:
            if name:
                print("DETAIL missed", name)
            return None, None
        return ev.matrix_world @ loc, (ev.matrix_world.to_3x3() @ normal).normalized()

    def front(name, size, dx, down, material, bone="spine_03", lift=0.0015, thickness=0.003, disk=False):
        loc, n = hit(Vector((mid_x + dx, neck.y - 2.0, neck.z - down)), Vector((0, 1, 0)), name)
        if loc is not None:
            return decal(shirt, name, size, loc, n, material, arm, bone, lift, thickness, disk)

    for sd in (1, -1):
        front("Pocket", (0.1, 0.1), 0.085 * sd, 0.2, cloth, lift=0.001)
        front("PocketFlap", (0.106, 0.036), 0.085 * sd, 0.165, cloth, lift=0.0045)
        front("FlapButton", (0.012, 0.012), 0.085 * sd, 0.175, button, lift=0.008, disk=True)
        # Epaulette along the top of the shoulder, from near the collar to the sleeve seam.
        sh = bw("upperarm_" + ("l" if sd > 0 else "r"))
        # The ray goes down outside the neck hole, two thirds of the way to the shoulder joint.
        loc = n = None
        for fx in (0.7, 0.75, 0.8, 0.85):
            loc, n = hit(Vector((neck.x * (1 - fx) + sh.x * fx, (neck.y + sh.y) / 2, sh.z + 0.5)), Vector((0, 0, -1)),
                         "Epaulette" if fx == 0.85 else "")
            if loc is not None:
                break
        if loc is not None:
            decal(shirt, "Epaulette", (0.1, 0.032), loc, n, cloth, arm, "spine_03", 0.002, 0.003,
                  tangent=(sh - neck).normalized())
        # Round patch on the outside of each sleeve.
        ua = arm.pose.bones["upperarm_" + ("l" if sd > 0 else "r")]
        p = arm.matrix_world @ (ua.head * 0.7 + ua.tail * 0.3)
        loc, n = hit(p + Vector((sd * 0.5, 0, 0)), Vector((-sd, 0, 0)), "SleevePatch")
        if loc is not None:
            decal(shirt, "SleevePatch", (0.06, 0.06), loc, n, patch_m, arm, ua.name, 0.0015, 0.002, disk=True,
                  tangent=Vector((0, 1, 0)))
    # Button placket from the collar down past the belly, with buttons.
    top, bottom = 0.03, 0.4
    loc, n = hit(Vector((mid_x, neck.y - 2.0, neck.z - (top + bottom) / 2)), Vector((0, 1, 0)), "Placket")
    if loc is not None:
        decal(shirt, "Placket", (0.03, bottom - top), loc, n, cloth, arm, "spine_02", 0.001, 0.003,
              tangent=Vector((1, 0, 0)))
    for k in range(5):
        front("Button", (0.011, 0.011), 0.0, 0.06 + k * 0.08, button, "spine_02", 0.0045, 0.003, disk=True)
    front("NameTag", (0.085, 0.022), -0.085, 0.125, white, lift=0.002)
    front("Badge", (0.045, 0.045), 0.085, 0.115, badge_m, lift=0.002, thickness=0.004, disk=True)


def smoothstep(e0, e1, x):
    t = max(0.0, min(1.0, (x - e0) / (e1 - e0)))
    return t * t * (3 - 2 * t)


def piecewise(pts, x):
    """Linear interpolation through (x, y) points sorted by x, clamped at both ends."""
    if x <= pts[0][0]:
        return pts[0][1]
    for (a0, y0), (a1, y1) in zip(pts, pts[1:]):
        if x <= a1:
            return y0 + (y1 - y0) * (x - a0) / (a1 - a0)
    return pts[-1][1]


def beard_density(x, y, z):
    """Short beard, 0..1, in head-bone space (rest pose): full on chin and jaw, fading at the
    top line (sideburns down to the mouth corners, up under the nose), towards the ears, down
    the neck and round the lips."""
    ax = abs(x)
    top = piecewise([(0.0, -0.008), (0.022, -0.012), (0.035, -0.03), (0.055, -0.012), (0.066, 0.03)], ax)
    d = smoothstep(top, top - 0.012, z) * smoothstep(0.0, -0.02, y) * smoothstep(-0.105, -0.085, z)
    if y < -0.06:
        d *= smoothstep(1.0, 1.35, math.hypot(x / 0.027, (z + 0.031) / 0.012))
    return d


def buzz_density(x, y, z):
    """Close-cropped hair, 0..1, in head-bone space (rest pose): above a hairline that runs
    over the forehead, the temples and the ears and drops down the back of the head."""
    line = piecewise([(-0.1, 0.078), (-0.065, 0.05), (-0.04, 0.058), (0.0, 0.058), (0.03, 0.035),
                      (0.06, -0.05)], y)
    return smoothstep(line, line + 0.01, z)


def paint_hair_on_skin(body, name, color, density_fn, cover):
    """Short hair painted onto the skin (a beard or a buzz cut): a per-vertex density from
    `density_fn` (head-bone space, rest pose) is stored on the body and the skin shader mixes
    in `color` as fine stubble where it is high (`cover` lowers the stubble threshold, so more
    of it is solid). Being part of the skin it follows the rig and every shape key."""
    arm = rig_of(body)
    to_body = body.matrix_world.inverted() @ arm.matrix_world
    head = to_body @ arm.data.bones["head"].head_local
    me = body.data
    keys = me.shape_keys.key_blocks if me.shape_keys else []
    rest = [v.co.copy() for v in me.vertices]
    for kb in keys[1:]:
        if kb.value and kb.name not in FACE_KEYS:
            for i, d in enumerate(kb.data):
                rest[i] += (d.co - kb.relative_key.data[i].co) * kb.value
    groups = {body.vertex_groups[n].index for n in ("head", "neck_01") if n in body.vertex_groups}
    attr = me.attributes.new(name, "FLOAT", "POINT")
    for v in me.vertices:
        ok = any(g.group in groups and g.weight > 0.4 for g in v.groups)
        attr.data[v.index].value = density_fn(*(rest[v.index] - head)) if ok else 0.0
    for slot in body.material_slots:
        m = slot.material
        nt = m.node_tree if m else None
        bsdf = next((n for n in nt.nodes if n.type == "BSDF_PRINCIPLED"), None) if nt else None
        if bsdf is None:
            continue
        base = bsdf.inputs["Base Color"]
        src = base.links[0].from_socket if base.links else None
        dens = nt.nodes.new("ShaderNodeAttribute")
        dens.attribute_name = name
        noise = nt.nodes.new("ShaderNodeTexNoise")
        noise.inputs["Scale"].default_value = 1400.0
        noise.inputs["Detail"].default_value = 2.0
        ramp = nt.nodes.new("ShaderNodeValToRGB")
        ramp.color_ramp.elements[0].position = cover
        ramp.color_ramp.elements[0].color = (0, 0, 0, 1)
        ramp.color_ramp.elements[1].position = cover + 0.15
        ramp.color_ramp.elements[1].color = (1, 1, 1, 1)
        nt.links.new(noise.outputs["Fac"], ramp.inputs["Fac"])
        fac = nt.nodes.new("ShaderNodeMath")
        fac.operation = "MULTIPLY"
        nt.links.new(ramp.outputs["Color"], fac.inputs[0])
        nt.links.new(dens.outputs["Fac"], fac.inputs[1])
        mix = nt.nodes.new("ShaderNodeMix")
        mix.data_type = "RGBA"
        mix.inputs["B"].default_value = (*color, 1)
        if src:
            nt.links.new(src, mix.inputs["A"])
        else:
            mix.inputs["A"].default_value = base.default_value
        nt.links.new(fac.outputs["Value"], mix.inputs["Factor"])
        nt.links.new(mix.outputs["Result"], base)

def quiff_length(x, y, z):
    """Relative strand length (head-bone space, rest pose): longest at the front of the top,
    a little shorter at the crown, short on the sides and the back."""
    top = smoothstep(0.045, 0.1, z) * smoothstep(0.055, 0.02, abs(x))
    front = smoothstep(0.06, -0.07, y)
    return 0.12 + 0.88 * top * (0.55 + 0.45 * front)


def rest_coords(body):
    """Body-space vertex positions with the phenotype shape keys applied (not the face keys)."""
    me = body.data
    rest = [v.co.copy() for v in me.vertices]
    for kb in (me.shape_keys.key_blocks[1:] if me.shape_keys else []):
        if kb.value and kb.name not in FACE_KEYS:
            for i, d in enumerate(kb.data):
                rest[i] += (d.co - kb.relative_key.data[i].co) * kb.value
    return rest


def head_density_group(body, name, fn):
    """Vertex group `name` on the head from fn(x, y, z) in head-bone space (rest pose)."""
    arm = rig_of(body)
    head = (body.matrix_world.inverted() @ arm.matrix_world) @ arm.data.bones["head"].head_local
    rest = rest_coords(body)
    groups = {body.vertex_groups[n].index for n in ("head", "neck_01") if n in body.vertex_groups}
    vg = body.vertex_groups.new(name=name)
    for v in body.data.vertices:
        if any(g.group in groups and g.weight > 0.4 for g in v.groups):
            d = fn(*(rest[v.index] - head))
            if d > 0.0:
                vg.add([v.index], d, "REPLACE")
    return vg


def beard_strands(body, color, length):
    """A full short beard of real strands: a hair particle system on the skin where the beard
    density is set (emitted after the rig, so it follows the head and the jaw), the strands
    lying down and a little forward along the face, with clumped children for volume."""
    dens = head_density_group(body, "beard_strand_density", beard_density)
    # Last in the stack: on the subdivided skin, so the roots sit on the surface that renders.
    mod = body.modifiers.new("Beard", "PARTICLE_SYSTEM")
    psys = mod.particle_system
    psys.vertex_group_density = dens.name
    psys.vertex_group_length = dens.name
    st = psys.settings
    st.type = "HAIR"
    st.use_advanced_hair = True
    st.count = 16000
    st.hair_step = 4
    st.emit_from = "FACE"
    st.use_emit_random = True
    # Strand length follows the emit velocity (about 3.3 m per unit): out of the skin and
    # down the face (body space: -y is forward, -z down).
    k = length / 3.3
    st.normal_factor = 0.75 * k
    st.object_align_factor = (0.0, -0.15 * k, -0.6 * k)
    st.child_type = "SIMPLE"
    st.child_radius = 0.002
    st.child_percent = 6
    st.rendered_child_count = 6
    st.clump_factor = 0.1
    st.roughness_1 = 0.0015
    st.roughness_endpoint = 0.002
    st.root_radius = 1.0
    st.tip_radius = 0.3
    st.radius_scale = 0.00028
    m = bpy.data.materials.new("beard_strands")
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*color, 1)
    b.inputs["Roughness"].default_value = 0.8
    b.inputs["Specular IOR Level"].default_value = 0.2   # matte, so the beard reads dark
    body.data.materials.append(m)
    st.material_slot = m.name


def combed_hair(body, color):
    """A combed quiff of real strands (a Curves object riding on the head bone): roots
    scattered over the scalp where buzz_density is set; each strand rises out of the scalp
    and is combed back over the head, the front ones standing up for volume, the sides short
    and lying flat. Strands are kept off the scalp with a nearest-surface lookup."""
    from mathutils.bvhtree import BVHTree
    arm = rig_of(body)
    bpy.context.view_layer.update()
    dg = bpy.context.evaluated_depsgraph_get()
    ev = body.evaluated_get(dg)
    me = ev.to_mesh()
    mw = ev.matrix_world
    verts = [mw @ v.co for v in me.vertices]
    tree = BVHTree.FromPolygons(verts, [p.vertices for p in me.polygons])
    # Head frame as posed: up the head bone, and forward/back as the face turns.
    pb = arm.pose.bones["head"]
    rest_rot = (arm.matrix_world @ pb.bone.matrix_local).to_3x3().normalized()
    pose_rot = (arm.matrix_world @ pb.matrix).to_3x3().normalized()
    turn = pose_rot @ rest_rot.inverted()
    head = arm.matrix_world @ pb.head
    up = (turn @ Vector((0, 0, 1))).normalized()
    back = (turn @ Vector((0, 1, 0))).normalized()
    side = up.cross(back).normalized()
    # Rest-pose density and length per vertex, by index (the evaluated mesh keeps them).
    rest = rest_coords(body)
    head_rest = (body.matrix_world.inverted() @ arm.matrix_world) @ pb.bone.head_local
    hg = body.vertex_groups["head"].index
    dens = []
    for v in body.data.vertices:
        ok = any(g.group == hg and g.weight > 0.4 for g in v.groups)
        dens.append(buzz_density(*(rest[v.index] - head_rest)) if ok else 0.0)
    me.calc_loop_triangles()
    tris = [(t.vertices, t.area * sum(dens[i] for i in t.vertices) / 3) for t in me.loop_triangles]
    tris = [t for t in tris if t[1] > 0]
    total = sum(w for _, w in tris)
    rnd = random.Random(7)
    n_strands, n_pts = 32000, 12
    cum, acc = [], 0.0
    for _, w in tris:
        acc += w
        cum.append(acc)
    import bisect
    strands = []
    for _ in range(n_strands):
        t = tris[min(bisect.bisect_left(cum, rnd.uniform(0, total)), len(tris) - 1)][0]
        a, b = rnd.random(), rnd.random()
        if a + b > 1:
            a, b = 1 - a, 1 - b
        root = verts[t[0]] + (verts[t[1]] - verts[t[0]]) * a + (verts[t[2]] - verts[t[0]]) * b
        rel = root - head
        hx, hy, hz = rel.dot(side), rel.dot(back), rel.dot(up)
        L = 0.014 + 0.06 * (quiff_length(hx, hy, hz) - 0.12) / 0.88
        front = smoothstep(0.06, -0.07, hy) * smoothstep(0.045, 0.1, hz)
        _l, n, _i, _d = tree.find_nearest(root)
        n = n.normalized()
        pts = [root - n * 0.002]
        pos, d = root.copy(), n.copy()
        step = L / (n_pts - 1)
        for k in range(1, n_pts):
            f = k / (n_pts - 1)
            # Combed back over the head: towards `back` along the surface, after a rise that
            # is long at the front (the quiff) and short elsewhere.
            rise = 0.08 + 0.22 * front
            _l, sn, _i, _dd = tree.find_nearest(pos)
            sn = sn.normalized()
            comb = (back - sn * back.dot(sn)).normalized() if f > rise else sn
            comb = (comb + side * rnd.uniform(-0.06, 0.06)).normalized()
            d = (d * 0.2 + comb * 0.8).normalized()
            pos = pos + d * step
            # Keep the strand off the scalp: at least a few millimetres, more where the
            # hair is long (the layers underneath hold it up).
            near, nn, _i, dist = tree.find_nearest(pos)
            want = 0.002 + (0.05 + 0.25 * front) * L * min(1.0, f * 2)
            if (pos - near).dot(nn) < want:
                pos = near + nn.normalized() * want
            pts.append(pos.copy())
        strands.append(pts)
    ev.to_mesh_clear()
    cu = bpy.data.hair_curves.new("CombedHair")
    cu.add_curves([n_pts] * len(strands))
    flat = [c for pts in strands for p in pts for c in p]
    cu.position_data.foreach_set("vector", flat)
    rad = cu.attributes.get("radius") or cu.attributes.new("radius", "FLOAT", "POINT")
    rad.data.foreach_set("value", [0.00035 * (1 - 0.7 * k / (n_pts - 1)) for _ in strands for k in range(n_pts)])
    o = bpy.data.objects.new("CombedHair", cu)
    bpy.context.scene.collection.objects.link(o)
    m = bpy.data.materials.new("combed_hair")
    m.use_nodes = True
    bsdf = m.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (*color, 1)
    bsdf.inputs["Roughness"].default_value = 0.4
    cu.materials.append(m)
    bone_parent(o, arm, "head")
    return o

def matte_beard(model):
    """The beard asset's specular map makes it glitter under the key light: drive it matte
    (no specular or metal maps, high roughness) so it reads as soft dark hair."""
    for o in bpy.data.objects:
        if model not in o.name:
            continue
        for slot in o.material_slots:
            nt = slot.material.node_tree
            b = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
            for name, value in (("Metallic", 0.0), ("Roughness", 0.85), ("Specular IOR Level", 0.15)):
                for link in list(b.inputs[name].links):
                    nt.links.remove(link)
                b.inputs[name].default_value = value


def tint_hair():
    """Multiply the hair's base colour with HAIR_TINT (the MakeHuman hair is dark grey)."""
    for o in bpy.data.objects:
        if HAIR not in o.name:
            continue
        for slot in o.material_slots:
            m = slot.material
            bsdf = next((n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None) if m and m.node_tree else None
            if bsdf is None or not bsdf.inputs["Base Color"].links:
                continue
            src = bsdf.inputs["Base Color"].links[0].from_socket
            if ACTOR.get("hair_grey"):
                # Take out the texture's own (reddish) hue so the tint alone sets the colour.
                grey = m.node_tree.nodes.new("ShaderNodeHueSaturation")
                grey.inputs["Saturation"].default_value = 0.0
                m.node_tree.links.new(src, grey.inputs["Color"])
                src = grey.outputs["Color"]
            mix = m.node_tree.nodes.new("ShaderNodeMix")
            mix.data_type = "RGBA"
            mix.blend_type = "MULTIPLY"
            mix.inputs["Factor"].default_value = 1.0
            mix.inputs["B"].default_value = (*HAIR_TINT, 1)
            m.node_tree.links.new(src, mix.inputs["A"])
            m.node_tree.links.new(mix.outputs["Result"], bsdf.inputs["Base Color"])


def floor_material():
    """Polished concrete: soft colour variation, darker oil stains, and roughness that varies
    so the lights pick out worn and polished patches."""
    m = bpy.data.materials.new("floor")
    m.use_nodes = True
    nt = m.node_tree
    N, L = nt.nodes.new, nt.links.new
    bsdf = nt.nodes["Principled BSDF"]
    tc = N("ShaderNodeTexCoord")
    var = N("ShaderNodeTexNoise")
    var.inputs["Scale"].default_value = 1.5
    var.inputs["Detail"].default_value = 8.0
    stain = N("ShaderNodeTexNoise")
    stain.inputs["Scale"].default_value = 0.6
    stain.inputs["Detail"].default_value = 3.0
    for t in (var, stain):
        L(tc.outputs["Object"], t.inputs["Vector"])
    col = N("ShaderNodeValToRGB")
    col.color_ramp.elements[0].color = (0.035, 0.036, 0.04, 1)
    col.color_ramp.elements[1].color = (0.075, 0.075, 0.078, 1)
    L(var.outputs["Fac"], col.inputs["Fac"])
    spots = N("ShaderNodeValToRGB")
    spots.color_ramp.elements[0].position = 0.62
    spots.color_ramp.elements[0].color = (1, 1, 1, 1)
    spots.color_ramp.elements[1].position = 0.7
    spots.color_ramp.elements[1].color = (0.45, 0.45, 0.45, 1)
    L(stain.outputs["Fac"], spots.inputs["Fac"])
    mul = N("ShaderNodeMix")
    mul.data_type = "RGBA"
    mul.blend_type = "MULTIPLY"
    mul.inputs["Factor"].default_value = 1.0
    L(col.outputs["Color"], mul.inputs["A"])
    L(spots.outputs["Color"], mul.inputs["B"])
    L(mul.outputs["Result"], bsdf.inputs["Base Color"])
    rough = N("ShaderNodeMapRange")
    rough.inputs["To Min"].default_value = 0.22
    rough.inputs["To Max"].default_value = 0.6
    L(var.outputs["Fac"], rough.inputs["Value"])
    L(rough.outputs["Result"], bsdf.inputs["Roughness"])
    return m


def boolean_cut(target, cutter, transfer=False):
    """Cut `cutter` out of `target`; with `transfer` the cut faces take the cutter's material."""
    m = target.modifiers.new("Cut", "BOOLEAN")
    m.operation = "DIFFERENCE"
    m.solver = "EXACT"
    m.object = cutter
    if transfer:
        m.material_mode = "TRANSFER"
    cutter.hide_render = True
    cutter.display_type = "WIRE"


def build_engine(red, chrome, tyre, yellow, steel):
    """The engine along the right side: body with closed roller-shutter compartments, a
    tread-plate step, the yellow stripe, wheel arches with rounded tyres, rims and wheel nuts. The cab is
    out of shot towards the camera."""
    ex = ENGINE_SIDE + 1.25
    alu = mat("shutter_alu", (0.55, 0.56, 0.58), 0.35, 0.85)
    dark = mat("engine_dark", (0.015, 0.015, 0.017), 0.6)
    body = box("Body", (2.5, 5.2, 2.4), (ex, 1.1, 1.65), red, bevel=0.04)
    box("Cab", (2.5, 1.9, 2.6), (ex, -2.5, 1.75), red, bevel=0.06)
    cylinder("TopRail", 0.02, 5.2, (ENGINE_SIDE + 0.02, 1.1, 2.88), (math.radians(90), 0, 0), chrome)
    xs = ENGINE_SIDE
    top = 2.495   # top edge of every compartment
    for yc, h in ((-0.9, 1.55), (0.9, 1.55), (2.7, 1.2)):
        # The rear compartment sits over the rear wheel, so it is shorter and clears the arch.
        w = 1.55
        zc = top - h / 2
        # Aluminium frame round the opening.
        for dy in (-1, 1):
            box("ShutterFrame", (0.04, 0.04, h + 0.06), (xs - 0.015, yc + dy * (w / 2 + 0.02), zc), alu)
        box("ShutterFrame", (0.04, w + 0.08, 0.05), (xs - 0.015, yc, zc + h / 2 + 0.025), alu)
        # Closed roller shutter: rounded slats, a bottom bar and a lift bar.
        n = 30
        for r in range(n):
            box("Slat", (0.018, w, h / n - 0.004), (xs - 0.012, yc, zc - h / 2 + (r + 0.5) * h / n), alu, bevel=0.004)
        box("ShutterBar", (0.03, w, 0.05), (xs - 0.02, yc, zc - h / 2 + 0.03), alu, bevel=0.006)
        cylinder("LiftBar", 0.012, w * 0.7, (xs - 0.05, yc, zc - h / 2 + 0.07), (math.radians(90), 0, 0), chrome)
        for dy in (-0.25, 0.25):
            box("LiftBarFoot", (0.04, 0.02, 0.02), (xs - 0.035, yc + dy * w, zc - h / 2 + 0.07), chrome)
    # Tread-plate step under the compartments and the yellow stripe above it.
    box("Step", (0.18, 5.0, 0.035), (xs - 0.08, 1.0, 0.62), mat("tread", (0.5, 0.5, 0.52), 0.3, 0.9), bevel=0.005)
    box("Stripe", (0.03, 7.0, 0.12), (xs - 0.02, 0.2, 0.83), yellow)
    # Wheels: arches cut into the body, rounded tyres, rims, hubs and nuts.
    for y in (-2.3, 3.0):
        arch = cylinder("ArchCut", 0.66, 1.0, (xs, y, 0.55), (0, math.radians(90), 0), dark)
        boolean_cut(body, arch)
        cylinder("ArchInside", 0.64, 0.3, (xs + 0.35, y, 0.6), (0, math.radians(90), 0), dark)
        t = cylinder("Tyre", 0.55, 0.38, (xs + 0.12, y, 0.55), (0, math.radians(90), 0), tyre, verts=48)
        bv = t.modifiers.new("Round", "BEVEL")
        bv.width = 0.09
        bv.segments = 5
        cylinder("Rim", 0.33, 0.3, (xs + 0.1, y, 0.55), (0, math.radians(90), 0), mat("rim", (0.6, 0.6, 0.62), 0.3, 0.9), verts=48)
        cylinder("Hub", 0.11, 0.33, (xs + 0.09, y, 0.55), (0, math.radians(90), 0), chrome)
        for k in range(8):
            a = k * math.pi / 4
            cylinder("WheelNut", 0.018, 0.36, (xs + 0.08, y + 0.16 * math.cos(a), 0.55 + 0.16 * math.sin(a)),
                     (0, math.radians(90), 0), chrome, verts=6)


def clear_plastic():
    """Clear face-shield plastic: mostly see-through with sharp reflections, drawn blended and
    with back faces culled so the far side of the shield does not stack on the near one."""
    m = bpy.data.materials.get("visor_clear")
    if m:
        return m
    m = mat("visor_clear", (0.85, 0.9, 0.95), 0.03)
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Alpha"].default_value = 0.18
    b.inputs["Specular IOR Level"].default_value = 1.0
    b.inputs["Coat Weight"].default_value = 1.0
    m.surface_render_method = "BLENDED"
    m.use_backface_culling = True
    return m


def hose_material(color, name):
    """Rolled fire hose jacket in `color`: a fine woven bump and dirt smudges that differ from
    roll to roll (the noise is offset by each object's random value)."""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    N, L = nt.nodes.new, nt.links.new
    bsdf = nt.nodes["Principled BSDF"]
    bsdf.inputs["Roughness"].default_value = 0.8
    tc = N("ShaderNodeTexCoord")
    info = N("ShaderNodeObjectInfo")
    dirt = N("ShaderNodeTexNoise")
    dirt.noise_dimensions = "4D"
    dirt.inputs["Scale"].default_value = 14.0
    dirt.inputs["Detail"].default_value = 6.0
    dirt.inputs["Roughness"].default_value = 0.65
    L(tc.outputs["Object"], dirt.inputs["Vector"])
    w = N("ShaderNodeMath")
    w.operation = "MULTIPLY"
    w.inputs[1].default_value = 100.0
    L(info.outputs["Random"], w.inputs[0])
    L(w.outputs["Value"], dirt.inputs["W"])
    ramp = N("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].position = 0.5
    ramp.color_ramp.elements[0].color = (*color, 1)
    ramp.color_ramp.elements[1].position = 0.72
    ramp.color_ramp.elements[1].color = (color[0] * 0.45, color[1] * 0.42, color[2] * 0.38, 1)
    L(dirt.outputs["Fac"], ramp.inputs["Fac"])
    # Ambient occlusion darkens the gaps between the turns, so each ring reads at a distance.
    ao = N("ShaderNodeAmbientOcclusion")
    ao.inputs["Distance"].default_value = 0.012
    ao.samples = 8
    shade = N("ShaderNodeMapRange")
    shade.inputs["To Min"].default_value = 0.05
    L(ao.outputs["AO"], shade.inputs["Value"])
    mix = N("ShaderNodeMix")
    mix.data_type = "RGBA"
    mix.blend_type = "MULTIPLY"
    mix.inputs["Factor"].default_value = 1.0
    L(ramp.outputs["Color"], mix.inputs["A"])
    L(shade.outputs["Result"], mix.inputs["B"])
    L(mix.outputs["Result"], bsdf.inputs["Base Color"])
    weave = N("ShaderNodeTexNoise")
    weave.inputs["Scale"].default_value = 900.0
    L(tc.outputs["Object"], weave.inputs["Vector"])
    bump = N("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.25
    L(weave.outputs["Fac"], bump.inputs["Height"])
    L(bump.outputs["Normal"], bsdf.inputs["Normal"])
    return m

def build_gear_wall(steel, chrome):
    """Against the back wall: a steel rack of rolled hoses on the left, jackets and helmets
    on hooks and breathing-air cylinders on the right. Low detail; it sits in the dark and
    out of focus."""
    rnd = random.Random(11)
    wy = BACK_WALL - 0.125           # wall face
    hoses = [hose_material((0.62, 0.6, 0.55), "hose_white"), hose_material((0.7, 0.5, 0.06), "hose_yellow")]
    # Worn, satin aluminium; part dielectric so it keeps a light tone in the dark room.
    coupling = mat("coupling_alu", (0.55, 0.555, 0.56), 0.35, 0.6)
    kit = mat("hung_kit", KIT, 0.85)
    band = mat("hung_band", YELLOW, 0.5)
    white = mat("helmet_white", (0.4, 0.4, 0.39), 0.3)
    bottle = mat("air_bottle", (0.3, 0.31, 0.33), 0.4, 0.6)
    # Hose rack: four uprights, three shelves, a row of rolls standing on each.
    x0, x1, depth = -1.0, 0.25, 0.45
    for x in (x0, x1):
        for y in (wy - 0.03, wy - depth):
            box("RackPost", (0.035, 0.035, 2.0), (x, y, 1.0), steel)
    for z in (0.35, 0.95, 1.55):
        box("Shelf", (x1 - x0, depth, 0.025), ((x0 + x1) / 2, wy - depth / 2, z), steel)
        x = x0 + 0.08
        while x < x1 - 0.08:
            r = rnd.uniform(0.2, 0.23)
            # Turned towards the camera so the rolled face shows, as on a real rack.
            rot = (0, math.radians(90), math.radians(55))
            hose_roll((x, wy - depth / 2, z + 0.013 + r), r, rot, rnd.choice(hoses), rnd, coupling)
            x += 0.11
    # Hooks with jackets (a yellow band each) and a helmet above each.
    for i, x in enumerate((0.45, 0.75, 1.05)):
        box("Hook", (0.03, 0.08, 0.03), (x, wy - 0.04, 1.75), chrome)
        box("HungJacket", (0.42, 0.14, 0.7), (x, wy - 0.1, 1.38), kit, bevel=0.05)
        for z in (1.12, 1.35):
            box("HungBand", (0.43, 0.15, 0.04), (x, wy - 0.1, z), band)
        fire_helmet((x, wy - 0.17, 1.9), math.radians(-20 + 20 * i))
    # Below the jackets: loosely stacked traffic cones and a blue drum with a black lid.
    cone_stack((0.38, wy - 0.25, 0.0), 4, rnd)
    cone_stack((0.66, wy - 0.3, 0.0), 3, rnd)
    blue_drum((1.22, wy - 0.33, 0.0))   # clear of the cones, behind the engine's rear end
    # Fire extinguisher by the rack.
    fire_extinguisher((-1.0, wy - 0.6, 0.0), math.radians(25), chrome)


def traffic_cone(base, rnd):
    """Traffic cone: black square foot, orange body with three white reflective bands."""
    orange = mat("cone_orange", (0.85, 0.18, 0.02), 0.45)
    white = mat("cone_white", (0.85, 0.85, 0.82), 0.3, 0.2)
    root = bpy.data.objects.new("TrafficCone", None)
    bpy.context.scene.collection.objects.link(root)
    parts = [box("ConeFoot", (0.34, 0.34, 0.03), (0, 0, 0.015), mat("cone_foot", (0.02, 0.02, 0.02), 0.7), bevel=0.02)]
    bpy.ops.mesh.primitive_cone_add(radius1=0.13, radius2=0.025, depth=0.5, vertices=40, location=(0, 0, 0.28))
    body = bpy.context.object
    body.name = "ConeBody"
    body.data.materials.append(orange)
    bpy.ops.object.shade_smooth()
    parts.append(body)
    for z, h in ((0.18, 0.07), (0.3, 0.07), (0.42, 0.05)):
        r_lo = 0.13 - (z - h / 2 - 0.03) / 0.5 * 0.105 + 0.002
        r_hi = 0.13 - (z + h / 2 - 0.03) / 0.5 * 0.105 + 0.002
        bpy.ops.mesh.primitive_cone_add(radius1=r_lo, radius2=r_hi, depth=h, vertices=40, end_fill_type="NOTHING",
                                        location=(0, 0, z))
        b = bpy.context.object
        b.name = "ConeBand"
        b.data.materials.append(white)
        bpy.ops.object.shade_smooth()
        parts.append(b)
    for o in parts:
        o.parent = root
    root.location = base
    root.rotation_euler = (0, 0, rnd.uniform(0, math.pi / 2))
    return root


def cone_stack(base, n, rnd):
    """`n` cones nested on top of each other, each a little off and turned a few degrees from
    the one below, so the square feet do not line up exactly and the stack looks put down
    by hand."""
    x, y, z = base
    yaw = rnd.uniform(0, math.pi / 2)
    for k in range(n):
        c = traffic_cone((x + rnd.uniform(-0.01, 0.01), y + rnd.uniform(-0.01, 0.01), z + k * 0.075), rnd)
        c.rotation_euler = (rnd.uniform(-0.03, 0.03), rnd.uniform(-0.03, 0.03),
                            yaw + math.radians(rnd.choice((-1, 1)) * rnd.uniform(5, 12)))


def blue_drum(base):
    """Blue plastic drum with rolled ribs and a black lid held by a clamp ring."""
    blue = mat("drum_blue", (0.02, 0.12, 0.45), 0.4)
    black = mat("drum_lid", (0.015, 0.015, 0.017), 0.5)
    x, y, z = base
    r, h = 0.29, 0.88
    cylinder("Drum", r, h, (x, y, z + h / 2), (0, 0, 0), blue, verts=48)
    for zz in (0.3, 0.6):
        bpy.ops.mesh.primitive_torus_add(major_radius=r, minor_radius=0.012, major_segments=48, minor_segments=8,
                                             location=(x, y, z + zz))
        rib = bpy.context.object
        rib.name = "DrumRib"
        rib.data.materials.append(blue)
        bpy.ops.object.shade_smooth()
    cylinder("DrumLid", r + 0.008, 0.035, (x, y, z + h + 0.012), (0, 0, 0), black, verts=48)
    bpy.ops.mesh.primitive_torus_add(major_radius=r + 0.01, minor_radius=0.016, major_segments=48, minor_segments=8,
                                     location=(x, y, z + h))
    ring = bpy.context.object
    ring.name = "DrumClamp"
    ring.data.materials.append(black)
    bpy.ops.object.shade_smooth()
    box("DrumLever", (0.07, 0.03, 0.025), (x + 0.1, y - r - 0.025, z + h), black, bevel=0.006)


def fire_extinguisher(base, yaw, chrome):
    """Floor-standing extinguisher: red body with a domed top and a plastic foot ring, a white
    label band, a valve head with carry handle and squeeze lever, a pressure gauge, the
    safety pin, and a black hose curving down to a nozzle held in a clip on the body."""
    red = mat("ext_red2", (0.6, 0.04, 0.03), 0.25)
    black = mat("ext_black", (0.015, 0.015, 0.015), 0.5)
    r, h = 0.075, 0.42
    parts = [cylinder("ExtBody", r, h, (0, 0, 0.03 + h / 2), (0, 0, 0), red, verts=48)]
    bpy.ops.mesh.primitive_uv_sphere_add(radius=r, segments=48, ring_count=16, location=(0, 0, 0.03 + h))
    dome = bpy.context.object
    dome.name = "ExtDome"
    dome.scale = (1, 1, 0.55)
    dome.data.materials.append(red)
    bpy.ops.object.shade_smooth()
    parts.append(dome)
    parts.append(cylinder("ExtFoot", r + 0.004, 0.035, (0, 0, 0.0175), (0, 0, 0), black, verts=48))
    parts.append(cylinder("ExtLabel", r + 0.001, 0.16, (0, 0, 0.24), (0, 0, 0), mat("ext_label", (0.8, 0.8, 0.76), 0.5), verts=48))
    for k, c in enumerate(((0.75, 0.6, 0.1), (0.1, 0.25, 0.6), (0.05, 0.05, 0.05))):
        parts.append(box("ExtPictogram", (0.03, 0.002, 0.03), (-0.035 + k * 0.035, -r - 0.002, 0.28), mat("ext_ink%d" % k, c, 0.5)))
    top = 0.03 + h + r * 0.55
    parts.append(cylinder("ExtNeck", 0.02, 0.04, (0, 0, top + 0.01), (0, 0, 0), chrome))
    parts.append(box("ExtValve", (0.04, 0.035, 0.04), (0, 0, top + 0.045), black, bevel=0.006))
    parts.append(box("ExtHandle", (0.13, 0.025, 0.012), (0.04, 0, top + 0.06), black, bevel=0.004))
    lever = box("ExtLever", (0.12, 0.022, 0.01), (0.035, 0, top + 0.085), black, bevel=0.004)
    lever.rotation_euler = (0, math.radians(-10), 0)
    parts.append(lever)
    parts.append(cylinder("ExtPin", 0.004, 0.05, (0.0, -0.01, top + 0.072), (math.radians(90), 0, 0), chrome))
    parts.append(cylinder("ExtPinRing", 0.012, 0.003, (0.0, -0.038, top + 0.072), (math.radians(90), 0, 0), chrome))
    parts.append(cylinder("ExtGauge", 0.018, 0.012, (0, -0.024, top + 0.03), (math.radians(90), 0, 0), chrome))
    parts.append(cylinder("ExtGaugeFace", 0.015, 0.002, (0, -0.031, top + 0.03), (math.radians(90), 0, 0),
                          mat("gauge_face", (0.85, 0.85, 0.8), 0.3)))
    # Hose: out of the valve, round and down the side to the nozzle in its clip.
    cu = bpy.data.curves.new("ExtHose", "CURVE")
    cu.dimensions = "3D"
    cu.bevel_depth = 0.008
    cu.bevel_resolution = 3
    sp = cu.splines.new("BEZIER")
    pts = [(-0.02, 0, top + 0.04), (-0.07, -0.01, top + 0.02), (-0.088, -0.02, 0.38), (-0.085, -0.02, 0.2)]
    sp.bezier_points.add(len(pts) - 1)
    for bp, co in zip(sp.bezier_points, pts):
        bp.co = co
        bp.handle_left_type = bp.handle_right_type = "AUTO"
    ho = bpy.data.objects.new("ExtHose", cu)
    bpy.context.scene.collection.objects.link(ho)
    ho.data.materials.append(black)
    parts.append(ho)
    parts.append(cylinder("ExtNozzle", 0.012, 0.07, (-0.085, -0.02, 0.165), (0, 0, 0), black))
    parts.append(box("ExtClip", (0.02, 0.03, 0.02), (-0.078, -0.015, 0.2), chrome))
    root = bpy.data.objects.new("FireExtinguisher", None)
    bpy.context.scene.collection.objects.link(root)
    for o in parts:
        o.parent = root
    root.location = base
    root.rotation_euler = (0, 0, yaw)
    return root


def storz_coupling(parent, origin, axis, material):
    """Storz hose coupling, in `parent`'s space: a hose tail with two binding rings, a collar,
    and the wider coupling head with its hollow face and two claws. It starts at `origin`
    and points along `axis`."""
    # Lathe profile (radius, distance along the axis), outside from the tail to the face,
    # then back in along the bore.
    prof = [(0.0, 0.0), (0.024, 0.0), (0.024, 0.008), (0.028, 0.009), (0.028, 0.017), (0.024, 0.018),
            (0.024, 0.026), (0.028, 0.027), (0.028, 0.035), (0.024, 0.036), (0.024, 0.042),
            (0.033, 0.043), (0.033, 0.052), (0.041, 0.053), (0.042, 0.082), (0.038, 0.088),
            (0.027, 0.088), (0.025, 0.07), (0.0, 0.07)]
    bm = bmesh.new()
    verts = [bm.verts.new((r, 0.0, t)) for r, t in prof]
    edges = [bm.edges.new((verts[i], verts[i + 1])) for i in range(len(verts) - 1)]
    bmesh.ops.spin(bm, geom=verts + edges, cent=(0, 0, 0), axis=(0, 0, 1), angle=2 * math.pi, steps=32,
                   use_duplicate=False)
    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=1e-5)
    # Two claws on the rim of the head.
    for sx in (-1, 1):
        bmesh.ops.create_cube(bm, size=1.0, matrix=Matrix.Translation((sx * 0.045, 0, 0.074)) @
                              Matrix.Diagonal((0.014, 0.022, 0.018, 1.0)))
    me = bpy.data.meshes.new("Coupling")
    bm.to_mesh(me)
    bm.free()
    for f in me.polygons:
        f.use_smooth = True
    o = bpy.data.objects.new("Coupling", me)
    bpy.context.scene.collection.objects.link(o)
    o.data.materials.append(material)
    o.parent = parent
    o.location = origin
    o.rotation_mode = "QUATERNION"
    o.rotation_quaternion = Vector(axis).to_track_quat("Z", "Y")
    return o


def hose_roll(loc, r_out, rot, material, rnd, coupling):
    """Rolled flat fire hose: a spiral of flat hose wound from a small core out to `r_out`,
    as a curve with a flat, rounded profile, so every turn reads as its own ring."""
    cu = bpy.data.curves.new("HoseRoll", "CURVE")
    cu.dimensions = "3D"
    cu.extrude = 0.034             # half the hose width (along the roll's axis)
    cu.bevel_depth = 0.0045        # half the flat hose's thickness, rounded edges
    cu.bevel_resolution = 2
    sp = cu.splines.new("POLY")
    r_in, pitch = 0.045, 0.019     # a visible dark gap between the turns
    turns = (r_out - r_in) / pitch
    n = int(turns * 40)
    # The outer end (and with it both couplings) lies on top of the roll, so the roll does
    # not stand on a coupling: find the roll-plane angle that points up in the world and
    # start the spiral so it ends there, give or take a little.
    up = Matrix(Euler(rot).to_matrix())
    a_top = math.atan2(up[2][1], up[2][0])
    start = a_top + 0.25 + rnd.uniform(-0.2, 0.2) - 2 * math.pi * turns
    sp.points.add(n)
    for i in range(n + 1):
        t = i / n
        a = start + 2 * math.pi * turns * t
        r = r_in + (r_out - r_in) * t
        sp.points[i].co = (r * math.cos(a), r * math.sin(a), 0.0, 1.0)
    o = bpy.data.objects.new("HoseRoll", cu)
    bpy.context.scene.collection.objects.link(o)
    o.location = loc
    o.rotation_euler = rot
    o.data.materials.append(material)
    # The hose is rolled doubled, so both couplings lie on the outside, one behind the other
    # on the last turn, pointing along the hose.
    a_out = start + 2 * math.pi * turns
    for a, lift in ((a_out, 0.0), (a_out - 0.5, 0.012)):
        rr = r_out + lift
        storz_coupling(o, Vector((rr * math.cos(a), rr * math.sin(a), 0.0)),
                       Vector((-math.sin(a), math.cos(a), 0.0)), coupling)
    return o


HELMET_TALL = 1.12   # shell height over its half-width: a tall, egg-like shell


def fire_helmet(loc, yaw):
    """Modern fire helmet on a peg: a rounded shell flaring into a brim, a raised crest over
    the top, reflective bands, a smoked face shield folded up at the front and a neck
    curtain hanging at the back. `yaw` turns it about its vertical axis (0 faces the camera)."""
    parts = []
    shell_m = mat("helmet_shell", (0.75, 0.72, 0.6), 0.25)
    # Shell: the top of a sphere, a little longer than wide, cut just below the equator.
    bpy.ops.mesh.primitive_uv_sphere_add(radius=0.15, segments=48, ring_count=24, location=(0, 0, 0))
    sh = bpy.context.object
    sh.name = "HelmetShell"
    bm = bmesh.new()
    bm.from_mesh(sh.data)
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if v.co.z < -0.03], context="VERTS")
    # Flare the rim outwards into a short brim, longer at the back.
    for v in bm.verts:
        if v.co.z < 0.0:
            f = -v.co.z / 0.03
            back = max(0.0, v.co.y / 0.15)
            k = 1.0 + f * (0.08 + 0.12 * back)
            v.co.x *= k
            v.co.y *= k
    bm.to_mesh(sh.data)
    bm.free()
    sh.scale = (0.92, 1.08, HELMET_TALL)
    sh.data.materials.append(shell_m)
    m = sh.modifiers.new("Thickness", "SOLIDIFY")
    m.thickness = 0.006
    sh.modifiers.new("Smooth", "SUBSURF").levels = 1
    bpy.ops.object.shade_smooth()
    parts.append(sh)
    # Crest: a thin disc through the centre, front to back; only its edge stands proud.
    cr = cylinder("HelmetCrest", 0.157, 0.028, (0, 0, 0), (0, math.radians(90), 0), shell_m, verts=64)
    bm = bmesh.new()
    bm.from_mesh(cr.data)
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if v.co.x > 0.02], context="VERTS")   # local x is world -z here
    bm.to_mesh(cr.data)
    bm.free()
    cr.scale = (HELMET_TALL, 1.08, 1.0)
    bv = cr.modifiers.new("Round", "BEVEL")
    bv.width = 0.008
    bv.segments = 3
    parts.append(cr)
    # Reflective band round the shell, low down, flush with it.
    z = 0.02
    ring = 0.15 * math.sqrt(1 - (z / (0.15 * HELMET_TALL)) ** 2) + 0.0015   # shell radius at that height
    b = cylinder("HelmetBand", ring, 0.016, (0, 0, z), (0, 0, 0), mat("helmet_band", SILVER, 0.25, 0.4), verts=64)
    b.scale = (0.92, 1.08, 1.0)
    parts.append(b)
    # Face shield, lowered over the front: a clear plastic slice of a larger sphere, standing
    # off the shell's front below the band.
    bpy.ops.mesh.primitive_uv_sphere_add(radius=0.165, segments=48, ring_count=24, location=(0, 0, 0))
    v = bpy.context.object
    v.name = "HelmetVisor"
    bm = bmesh.new()
    bm.from_mesh(v.data)
    bmesh.ops.delete(bm, geom=[q for q in bm.verts if q.co.y > -0.08 or q.co.z < -0.085 or q.co.z > 0.012
                               or abs(q.co.x) > 0.12], context="VERTS")
    bm.to_mesh(v.data)
    bm.free()
    v.scale = (0.92, 1.08, 1.0)
    v.data.materials.append(clear_plastic())
    bpy.ops.object.shade_smooth()
    parts.append(v)
    # Neck curtain: dark fabric hanging from under the back of the brim, a silver strip low.
    bpy.ops.mesh.primitive_cylinder_add(radius=0.14, depth=0.13, vertices=48, end_fill_type="NOTHING", location=(0, 0, -0.095))
    nc = bpy.context.object
    nc.name = "NeckCurtain"
    bm = bmesh.new()
    bm.from_mesh(nc.data)
    bmesh.ops.delete(bm, geom=[q for q in bm.verts if q.co.y < -0.02], context="VERTS")
    for q in bm.verts:
        if q.co.z < 0:
            q.co.x *= 1.12
            q.co.y *= 1.12
    bm.to_mesh(nc.data)
    bm.free()
    nc.scale = (0.95, 1.1, 1.0)
    nc.data.materials.append(mat("curtain", (0.02, 0.022, 0.03), 0.9))
    nc.modifiers.new("Thickness", "SOLIDIFY").thickness = 0.004
    bpy.ops.object.shade_smooth()
    parts.append(nc)
    strip = cylinder("CurtainStrip", 0.155, 0.015, (0, 0, -0.135), (0, 0, 0), mat("helmet_band", SILVER, 0.25, 0.4), verts=48)
    bm = bmesh.new()
    bm.from_mesh(strip.data)
    bmesh.ops.delete(bm, geom=[q for q in bm.verts if q.co.y < -0.02], context="VERTS")
    bm.to_mesh(strip.data)
    bm.free()
    strip.scale = (0.95, 1.1, 1.0)
    parts.append(strip)
    # One pivot carries all parts.
    root = bpy.data.objects.new("FireHelmet", None)
    bpy.context.scene.collection.objects.link(root)
    for o in parts:
        o.parent = root
    root.location = loc
    root.rotation_euler = (math.radians(-8), 0, yaw)
    return root


def build_crate(height):
    """Upturned equipment crate as Jana's seat, its top at `height`: dark grey plastic with
    ribs, hand grips, metal corner caps, a latch and a stencilled label."""
    w, d = 0.56, 0.42
    y0 = 0.04
    shell = mat("crate", (0.05, 0.055, 0.05), 0.55)
    metal = mat("crate_metal", (0.45, 0.45, 0.47), 0.35, 0.9)
    box("Crate", (w, d, height), (SUBJECT_X, y0, height / 2), shell, bevel=0.015)
    for z in (0.12, height - 0.12):
        box("CrateRib", (w + 0.012, d + 0.012, 0.03), (SUBJECT_X, y0, z), shell, bevel=0.006)
    for sx in (-1, 1):
        box("CrateGrip", (0.006, 0.14, 0.04), (SUBJECT_X + sx * (w / 2 + 0.002), y0, height - 0.2),
            mat("crate_grip", (0.01, 0.01, 0.01), 0.7))
        for sy in (-1, 1):
            for z in (0.03, height - 0.03):
                box("CrateCorner", (0.05, 0.05, 0.05), (SUBJECT_X + sx * (w / 2 - 0.02), y0 + sy * (d / 2 - 0.02), z), metal,
                    bevel=0.01)
    box("CrateLatch", (0.06, 0.012, 0.04), (SUBJECT_X, y0 - d / 2 - 0.006, 0.07), metal, bevel=0.004)
    box("CrateLabel", (0.2, 0.003, 0.07), (SUBJECT_X - 0.1, y0 - d / 2 - 0.002, height * 0.55),
        mat("crate_label", (0.8, 0.8, 0.75), 0.6))
    for k in range(4):
        box("LabelText", (0.03, 0.002, 0.03), (SUBJECT_X - 0.17 + k * 0.045, y0 - d / 2 - 0.004, height * 0.55),
            mat("label_ink", (0.05, 0.05, 0.05), 0.6))

def build_street():
    """Outside the windows: road, pavement, house fronts, a few cars and people. Low detail,
    as the camera's depth of field blurs it."""
    rnd = random.Random(3)
    lit = lambda n, c, e=0.0: mat(n, c, 0.8, emit=c if e else None, emit_strength=e * 0.06)
    street = bpy.data.collections.new("Street")
    bpy.context.scene.collection.children.link(street)
    first = len(bpy.data.objects)
    box("Pavement", (40, 4, 0.12), (0, 10.2, 0.06), lit("pavement", (0.55, 0.55, 0.53), 0.4))
    box("Road", (40, 7, 0.05), (0, 15.6, 0.02), lit("road", (0.18, 0.18, 0.19), 0.3))
    for i in range(9):
        x = -14 + i * 3.6 + rnd.uniform(-0.3, 0.3)
        h = rnd.uniform(6, 13)
        c = rnd.choice([(0.72, 0.62, 0.5), (0.8, 0.74, 0.62), (0.6, 0.55, 0.5), (0.66, 0.42, 0.34), (0.75, 0.75, 0.72)])
        box("House", (3.4, 3, h), (x, 21, h / 2), lit("house%d" % i, c, 0.55))
    for x in (-6, -1.5, 3.5, 8):
        cylinder("TreeTrunk", 0.08, 2.4, (x, 11.6, 1.2), (0, 0, 0), lit("trunk", (0.25, 0.18, 0.12), 0.2))
        bpy.ops.mesh.primitive_ico_sphere_add(radius=1.1, location=(x, 11.6, 3.0), subdivisions=2)
        bpy.context.object.data.materials.append(lit("leaves", (0.3, 0.45, 0.22), 0.45))
    for x, c in ((-7, (0.2, 0.35, 0.65)), (-2.2, (0.85, 0.7, 0.2)), (2.5, (0.7, 0.15, 0.12)), (6.8, (0.85, 0.85, 0.85))):
        box("Car", (3.8, 1.7, 0.75), (x, 14.4, 0.6), lit("car", c, 0.5), bevel=0.15)
        box("CarTop", (2.0, 1.5, 0.55), (x - 0.2, 14.4, 1.2), lit("cartop", (0.1, 0.12, 0.15), 0.3), bevel=0.12)
    box("Bus", (11, 2.5, 2.9), (11, 17.2, 1.6), lit("bus", (0.85, 0.75, 0.2), 0.5), bevel=0.2)
    for i in range(7):
        x = -9 + i * 2.7 + rnd.uniform(-0.6, 0.6)
        c = rnd.choice([(0.2, 0.25, 0.4), (0.6, 0.3, 0.2), (0.25, 0.4, 0.3), (0.45, 0.3, 0.5)])
        bpy.ops.mesh.primitive_cylinder_add(radius=0.2, depth=1.2, location=(x, 10.4 + rnd.uniform(-0.6, 0.8), 0.72))
        bpy.context.object.data.materials.append(lit("coat", c, 0.4))
        bpy.ops.mesh.primitive_uv_sphere_add(radius=0.13, location=(bpy.context.object.location.x, bpy.context.object.location.y, 1.5))
        bpy.context.object.data.materials.append(lit("face", (0.75, 0.58, 0.45), 0.4))
    # Daylight on the street only (behind the back wall).
    d = bpy.data.lights.new("StreetSun", "AREA")
    d.energy, d.size, d.color = 1500, 30, (1.0, 0.97, 0.92)
    o = bpy.data.objects.new("StreetSun", d)
    bpy.context.scene.collection.objects.link(o)
    o.location = (0, 14, 14)
    d.energy = 120
    # Everything outside sits closer behind the shortened bay.
    for ob in list(bpy.data.objects)[first:]:
        if ob.name != "StreetSun":
            ob.location.y -= 3.5


def build_lights_and_camera(target):
    s = bpy.context.scene
    world = bpy.data.worlds.new("World")
    s.world = world
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs["Color"].default_value = (0.05, 0.07, 0.11, 1)

    def area(name, loc, energy, color, size, aim_at, kind="AREA"):
        d = bpy.data.lights.new(name, kind)
        d.energy, d.color = energy, color
        if kind == "AREA":
            d.size = size
        else:
            d.shadow_soft_size = size / 2
        o = bpy.data.objects.new(name, d)
        s.collection.objects.link(o)
        o.location = loc
        o.rotation_euler = (Vector(aim_at) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
        return o

    # Interview lighting: a soft warm key from the front left and a softer cool fill from the
    # front right (about 1:4), both soft-edged spots aimed at Jana so the narrow bay beside
    # her stays dark; a cool rim from behind on the right; two low practicals keep the
    # lockers and the engine readable.
    key = area("Key", (target[0] - 0.6, target[1] - 1.7, target[2] + 0.55), 260, (1.0, 0.86, 0.7), 0.8, target, "SPOT")
    key.data.spot_size = math.radians(55)
    key.data.spot_blend = 0.8
    fill = area("Fill", (target[0] + 0.9, target[1] - 2.0, target[2] - 0.1), 50, (0.85, 0.9, 1.0), 1.0, target, "SPOT")
    fill.data.spot_size = math.radians(45)
    fill.data.spot_blend = 0.9
    # Rim and hair light are tight spots too: as area lights they flood the bay behind her.
    rim = area("Rim", (target[0] + 0.8, target[1] + 1.3, target[2] + 0.8), 160, (0.7, 0.82, 1.0), 0.3,
               (target[0], target[1], target[2] - 0.25), "SPOT")
    rim.data.spot_size = math.radians(30)
    rim.data.spot_blend = 0.6
    hair = area("HairLight", (target[0] - 0.4, target[1] + 0.9, target[2] + 1.3), 60, (1.0, 0.9, 0.8), 0.3, target, "SPOT")
    hair.data.spot_size = math.radians(22)
    hair.data.spot_blend = 0.6
    # Cool blue wash over the whole bay (as in the show's interview sets): lifts the set
    # evenly while the face keeps the warm key.
    area("GearGlow", (0.0, BACK_WALL - 1.0, 2.6), 2.5, (1.0, 0.85, 0.65), 1.5, (0.0, BACK_WALL, 1.1))
    area("BlueWash", (0.0, 1.0, 4.9), 120, (0.55, 0.7, 1.0), 5.0, (0.0, 1.0, 0.0))
    area("LockerGlow", (LOCKER_FACE + 0.5, 1.6, 2.4), 22, (1.0, 0.75, 0.5), 0.3, (LOCKER_FACE, 2.2, 0.9))
    area("EngineGlow", (ENGINE_SIDE - 0.4, 1.6, 2.6), 14, (1.0, 0.8, 0.65), 0.3, (ENGINE_SIDE, 2.0, 1.2))

    cam_d = bpy.data.cameras.new("Cam")
    cam_d.lens = 32
    cam_d.dof.use_dof = True
    cam_d.dof.aperture_fstop = 2.2
    cam = bpy.data.objects.new("Cam", cam_d)
    s.collection.objects.link(cam)
    cam.location = (target[0] + 0.05, target[1] - 3.4, 1.1)
    look = Vector((target[0] + 0.05, target[1] + 2.0, target[2] - 0.3))
    cam.rotation_euler = (look - cam.location).to_track_quat("-Z", "Y").to_euler()
    cam_d.dof.focus_distance = (Vector(target) - cam.location).length
    s.camera = cam
    return cam


# ---------------------------------------------------------------- animation

ARM_BONES = ("upperarm", "lowerarm", "hand")
# Arm poses as world directions per bone; sx = +1 for the left side, -1 for the right.
REST = lambda sx: ((0.2 * sx, -0.32, -1.0), (-0.12 * sx, -1.0, -0.22), (-0.1 * sx, -1.0, -0.45))
RAISE = lambda sx: ((0.35 * sx, -0.6, -0.75), (0.1 * sx, -0.7, 0.6), (0.05 * sx, -0.55, 0.8))
OPEN = lambda sx: ((0.32 * sx, -0.55, -0.8), (0.4 * sx, -0.85, 0.22), (0.5 * sx, -0.7, 0.3))
POINT = lambda sx: ((0.22 * sx, -0.75, -0.6), (0.05 * sx, -0.98, 0.12), (0.0, -1.0, 0.05))
# Talking gestures: (frame, left pose, right pose). The hands rest on the thighs between them.
GESTURES = ((1, REST, REST), (16, REST, REST), (26, REST, RAISE), (40, REST, RAISE), (50, REST, REST),
            (60, OPEN, OPEN), (76, OPEN, OPEN), (86, POINT, REST), (100, POINT, REST), (112, REST, REST), (120, REST, REST))


def gestures(arm):
    for frame, left, right in GESTURES:
        for side, sx, pose in (("l", 1, left), ("r", -1, right)):
            for bone, d in zip(ARM_BONES, pose(sx)):
                aim(arm, bone + "_" + side, d)
        for side in ("l", "r"):
            for bone in ARM_BONES:
                pb = arm.pose.bones[bone + "_" + side]
                pb.keyframe_insert("rotation_quaternion" if pb.rotation_mode == "QUATERNION" else "rotation_euler", frame=frame)


def animate(body, arm):
    gestures(arm)
    keys = body.data.shape_keys.key_blocks
    rnd = random.Random(7)
    # Babble: the jaw opens and closes in syllables, with short pauses between "words".
    f = 8
    while f < FRAMES - 10:
        word = rnd.randint(2, 5)
        for _ in range(word):
            keys["jawOpen"].value = 0.0
            keys["jawOpen"].keyframe_insert("value", frame=f)
            keys["jawOpen"].value = rnd.uniform(0.25, 0.55)
            keys["jawOpen"].keyframe_insert("value", frame=f + 2)
            f += rnd.randint(3, 5)
        keys["jawOpen"].value = 0.0
        keys["jawOpen"].keyframe_insert("value", frame=f)
        f += rnd.randint(5, 9)
    for start in (30, 88):
        for name in ("eyeBlinkLeft", "eyeBlinkRight"):
            for fr, v in ((start, 0.0), (start + 2, 1.0), (start + 4, 0.0)):
                keys[name].value = v
                keys[name].keyframe_insert("value", frame=fr)
    keys["mouthSmileLeft"].value = 0.25
    keys["browInnerUp"].value = 0.0
    for fr, v in ((1, 0.0), (40, 0.5), (70, 0.0)):
        keys["browInnerUp"].value = v
        keys["browInnerUp"].keyframe_insert("value", frame=fr)
    # Small head moves and breathing.
    head = arm.pose.bones["head"]
    head.rotation_mode = "XYZ"
    base = head.rotation_euler.copy()
    for fr, (rx, rz) in ((1, (0, 0)), (28, (0.05, -0.04)), (60, (-0.02, 0.05)), (95, (0.04, 0.0)), (120, (0, 0))):
        head.rotation_euler = (base.x + rx, base.y, base.z + rz)
        head.keyframe_insert("rotation_euler", frame=fr)
    chest = arm.pose.bones["spine_03"]
    chest.rotation_mode = "XYZ"
    cb = chest.rotation_euler.copy()
    for fr in range(1, FRAMES + 1, 40):
        chest.rotation_euler = cb
        chest.keyframe_insert("rotation_euler", frame=fr)
        chest.rotation_euler = (cb.x - 0.015, cb.y, cb.z)
        chest.keyframe_insert("rotation_euler", frame=fr + 20)


# ---------------------------------------------------------------- build

def build():
    scene = reset_scene()
    build_set()
    body = build_actor()
    arm = rig_of(body)
    seat(arm)
    bpy.context.view_layer.update()
    # Sit her down: the hips rest on the stool top.
    pelvis_w = arm.matrix_world @ arm.pose.bones["thigh_l"].head
    # Lower her until the soles rest on the floor, then make the stool fit under her hips.
    soles = min((arm.matrix_world @ arm.pose.bones["ball_" + side].tail).z for side in ("l", "r"))
    arm.location.z -= soles - 0.02
    bpy.context.view_layer.update()
    build_crate((arm.matrix_world @ arm.pose.bones["thigh_l"].head).z - 0.11)
    arm.location.y += 0.0 - pelvis_w.y + 0.05
    hips = (arm.matrix_world @ arm.pose.bones["thigh_l"].head + arm.matrix_world @ arm.pose.bones["thigh_r"].head) / 2
    arm.location.x += SUBJECT_X - hips.x
    bpy.context.view_layer.update()
    bands = kit_bands(body)
    nb = rig_of(body).data.bones["neck_01"]
    to_body = body.matrix_world.inverted() @ arm.matrix_world
    neck_base = to_body @ nb.head_local
    neck_axis = ((to_body @ nb.tail_local) - neck_base).normalized()
    # Garment cut heights follow the actor's own build (rest pose, body space): the shirt ends
    # just below the hip joint, the trousers reach a little above it.
    pelvis_z = (to_body @ rig_of(body).data.bones["pelvis"].head_local).z

    def short_sleeve(bone, co):
        """Short sleeves, and a round neckline: a hole about the neck, the shoulders kept."""
        rel = co - neck_base
        h = rel.dot(neck_axis)
        if h > -0.03 and (rel - neck_axis * h).length < NECK_HOLE:
            return False
        # Rough sleeve length; the hem itself is a clean plane cut (sleeve_hems).
        return not bone.startswith("upperarm") or ARM_ALONG["along"](co, bone[-1]) < 0.3

    def sleeve_hem(side):
        """Hem plane of a short sleeve: round the arm 18 cm from the shoulder joint, tilted so
        it comes further down underneath and does not notch up into the armpit."""
        uh = to_body @ rig_of(body).data.bones["upperarm_" + side].head_local
        ut = to_body @ rig_of(body).data.bones["upperarm_" + side].tail_local
        d = (ut - uh).normalized()
        return uh + d * 0.18, (d + Vector((0, 0, 0.35))).normalized(), "upperarm_" + side
    uniform_part(body, "Shirt", {"spine_01", "spine_02", "spine_03", "clavicle_l", "clavicle_r", "pelvis", "neck_01",
                                 "upperarm_l", "upperarm_r"}, 0.018, SHIRT, z_min=pelvis_z - 0.011, smooth=4, keep=short_sleeve,
                 bare_edge=lambda co: (co - neck_base).dot(neck_axis) > -0.05, sleeve_puff=1.0,
                 keep_skin=lambda co: (co - neck_base).dot(neck_axis) > -0.09,   # shows in the open collar
                 hems=(sleeve_hem("l"), sleeve_hem("r")))
    uniform_part(body, "Trousers", {"pelvis", "spine_01", "thigh_l", "thigh_r", "calf_l", "calf_r"}, 0.03, KIT, z_max=pelvis_z + 0.129,
                 smooth=8,
                 bands=bands)
    remove_covered_skin(body)
    collar(body, arm)
    shirt_details(arm)
    belt(arm)
    tint_hair()
    if ACTOR.get("beard_model"):
        matte_beard(ACTOR["beard_model"])
    if ACTOR["beard"]:
        paint_hair_on_skin(body, "beard_density", ACTOR["beard"], beard_density, 0.2)
    if ACTOR.get("beard_strands"):
        beard_strands(body, ACTOR["beard"], ACTOR["beard_strands"])
    if ACTOR.get("buzz"):
        paint_hair_on_skin(body, "buzz_density", ACTOR["buzz"], buzz_density, 0.38)
    head_w = arm.matrix_world @ arm.pose.bones["head"].head
    build_lights_and_camera((head_w.x, head_w.y, head_w.z - 0.05))
    animate(body, arm)
    return scene, body, arm


# ---------------------------------------------------------------- option B: painterly render

SHADOW_TINT = (0.16, 0.13, 0.24)   # cool violet shadows
LIGHT_TINT = (1.05, 0.98, 0.9)     # warm lights


def _base_color_source(nt, bsdf):
    sock = bsdf.inputs["Base Color"]
    return sock.links[0].from_socket if sock.links else None, tuple(sock.default_value)


def painterize(m, tint=None):
    """Swap a material's Principled BSDF for banded, brush-broken shading: the light falling
    on the surface is read back (Shader to RGB), cut into soft bands that wander with a
    stroke-like noise, tinted violet in the shade and warm in the light, then multiplied
    with the surface colour."""
    if not m or not m.node_tree:
        return
    nt = m.node_tree
    bsdf = next((n for n in nt.nodes if n.type == "BSDF_PRINCIPLED"), None)
    out = next((n for n in nt.nodes if n.type == "OUTPUT_MATERIAL" and n.is_active_output), None)
    if bsdf is None or out is None:
        return
    src, flat = _base_color_source(nt, bsdf)
    alpha_src = bsdf.inputs["Alpha"].links[0].from_socket if bsdf.inputs["Alpha"].links else None
    alpha_val = bsdf.inputs["Alpha"].default_value
    N = nt.nodes.new
    diff = N("ShaderNodeBsdfDiffuse")
    diff.inputs["Color"].default_value = (1, 1, 1, 1)
    if bsdf.inputs["Normal"].links:
        nt.links.new(bsdf.inputs["Normal"].links[0].from_socket, diff.inputs["Normal"])
    s2r = N("ShaderNodeShaderToRGB")
    nt.links.new(diff.outputs["BSDF"], s2r.inputs["Shader"])
    bw = N("ShaderNodeRGBToBW")
    nt.links.new(s2r.outputs["Color"], bw.inputs["Color"])
    # Brush strokes: stretched, distorted noise nudges where the bands fall.
    tc = N("ShaderNodeTexCoord")
    mp = N("ShaderNodeMapping")
    mp.inputs["Scale"].default_value = (28.0, 9.0, 28.0)
    nt.links.new(tc.outputs["Object"], mp.inputs["Vector"])
    noise = N("ShaderNodeTexNoise")
    noise.inputs["Detail"].default_value = 3.0
    noise.inputs["Distortion"].default_value = 2.5
    nt.links.new(mp.outputs["Vector"], noise.inputs["Vector"])
    wob = N("ShaderNodeMath")
    wob.operation = "MULTIPLY_ADD"
    wob.inputs[1].default_value = 0.22
    wob.inputs[2].default_value = -0.11
    nt.links.new(noise.outputs["Fac"], wob.inputs[0])
    # Light reaching the surface (0 to about 2.5 here) mapped onto the band ramp.
    lvl = N("ShaderNodeMapRange")
    lvl.inputs["From Max"].default_value = 3.2
    nt.links.new(bw.outputs["Val"], lvl.inputs["Value"])
    add = N("ShaderNodeMath")
    add.operation = "ADD"
    nt.links.new(lvl.outputs["Result"], add.inputs[0])
    nt.links.new(wob.outputs["Value"], add.inputs[1])
    ramp = N("ShaderNodeValToRGB")
    cr = ramp.color_ramp
    cr.interpolation = "EASE"
    cr.elements[0].position, cr.elements[0].color = 0.02, (*SHADOW_TINT, 1)
    cr.elements[1].position, cr.elements[1].color = 0.8, (*LIGHT_TINT, 1)
    e = cr.elements.new(0.1)
    e.color = (0.36, 0.3, 0.42, 1)
    e = cr.elements.new(0.3)
    e.color = (0.74, 0.66, 0.68, 1)
    nt.links.new(add.outputs["Value"], ramp.inputs["Fac"])
    mul = N("ShaderNodeMix")
    mul.data_type = "RGBA"
    mul.blend_type = "MULTIPLY"
    mul.inputs["Factor"].default_value = 1.0
    nt.links.new(ramp.outputs["Color"], mul.inputs["A"])
    # Painted surface: big soft blotches shift the colour a little, as in a hand-painted texture.
    blot = N("ShaderNodeTexNoise")
    blot.inputs["Scale"].default_value = 3.5
    blot.inputs["Detail"].default_value = 4.0
    nt.links.new(tc.outputs["Object"], blot.inputs["Vector"])
    var = N("ShaderNodeMix")
    var.data_type = "RGBA"
    var.blend_type = "OVERLAY"
    var.inputs["Factor"].default_value = 0.28
    if src is not None:
        nt.links.new(src, var.inputs["A"])
    else:
        var.inputs["A"].default_value = flat
    nt.links.new(blot.outputs["Color"], var.inputs["B"])
    if tint:
        tn = N("ShaderNodeMix")
        tn.data_type = "RGBA"
        tn.blend_type = "MULTIPLY"
        tn.inputs["Factor"].default_value = 1.0
        tn.inputs["B"].default_value = (*tint, 1)
        nt.links.new(var.outputs["Result"], tn.inputs["A"])
        nt.links.new(tn.outputs["Result"], mul.inputs["B"])
    else:
        nt.links.new(var.outputs["Result"], mul.inputs["B"])
    em = N("ShaderNodeEmission")
    nt.links.new(mul.outputs["Result"], em.inputs["Color"])
    final = em.outputs["Emission"]
    if alpha_src is not None or alpha_val < 0.999:
        tr = N("ShaderNodeBsdfTransparent")
        mix = N("ShaderNodeMixShader")
        if alpha_src is not None:
            nt.links.new(alpha_src, mix.inputs["Fac"])
        else:
            mix.inputs["Fac"].default_value = alpha_val
        nt.links.new(tr.outputs["BSDF"], mix.inputs[1])
        nt.links.new(final, mix.inputs[2])
        final = mix.outputs["Shader"]
    nt.links.new(final, out.inputs["Surface"])


def ink_lines():
    """Thin brown ink outlines on the character (Grease Pencil Line Art)."""
    try:
        coll = bpy.data.collections.new("JanaInk")
        bpy.context.scene.collection.children.link(coll)
        for o in bpy.data.objects:
            if o.type == "MESH" and HAIR not in o.name and (o.name.startswith("Jana") or o.name in ("Shirt", "Trousers", "Boots")):
                coll.objects.link(o)
        gp_data = bpy.data.grease_pencils_v3.new("Ink") if hasattr(bpy.data, "grease_pencils_v3") else bpy.data.grease_pencils.new("Ink")
        gp = bpy.data.objects.new("Ink", gp_data)
        bpy.context.scene.collection.objects.link(gp)
        layer = gp_data.layers.new("Lines")
        inkm = bpy.data.materials.new("InkMat")
        bpy.data.materials.create_gpencil_data(inkm)
        inkm.grease_pencil.color = (0.12, 0.07, 0.06, 1.0)
        gp_data.materials.append(inkm)
        mod = gp.modifiers.new("LineArt", "LINEART")
        mod.source_type = "COLLECTION"
        mod.source_collection = coll
        mod.target_layer = layer.name
        mod.target_material = inkm
        mod.radius = 0.0015
        mod.use_crease = True
        mod.crease_threshold = math.radians(120)
        print("INK ok")
    except Exception as exc:  # Line Art is a bonus; the look holds without it
        print("INK skipped:", exc)


def paint_compositor(scene):
    """Kuwahara paint filter and a soft glow over the render."""
    try:
        tree = bpy.data.node_groups.new("Paint", "CompositorNodeTree")
        scene.compositing_node_group = tree
        rl = tree.nodes.new("CompositorNodeRLayers")
        kw = tree.nodes.new("CompositorNodeKuwahara")
        for k, v in (("Variation", "ANISOTROPIC"),):
            pass
        if "Size" in kw.inputs:
            kw.inputs["Size"].default_value = 4
        elif hasattr(kw, "size"):
            kw.size = 5
        if hasattr(kw, "variation"):
            kw.variation = "ANISOTROPIC"
        glare = tree.nodes.new("CompositorNodeGlare")
        if hasattr(glare, "glare_type"):
            glare.glare_type = "BLOOM"
        out = tree.nodes.new("NodeGroupOutput")
        tree.interface.new_socket("Image", in_out="OUTPUT", socket_type="NodeSocketColor")
        tree.links.new(rl.outputs["Image"], kw.inputs[0])
        tree.links.new(kw.outputs[0], glare.inputs[0])
        last = glare.outputs[0]
        try:
            # Grade: cooler shadows, warmer highlights.
            cb = tree.nodes.new("CompositorNodeColorBalance")
            rgba = lambda name: next(i for i in cb.inputs if i.name == name and i.type == "RGBA")
            rgba("Lift").default_value = (0.98, 0.99, 1.02, 1)
            rgba("Gain").default_value = (1.05, 1.0, 0.95, 1)
            tree.links.new(last, cb.inputs["Image"])
            last = cb.outputs[0]
            # Vignette: a soft ellipse darkens the corners to 55 %.
            el = tree.nodes.new("CompositorNodeEllipseMask")
            el.inputs["Size"].default_value = (0.95, 0.85, 0.0)[:len(el.inputs["Size"].default_value)]
            el.inputs["Value"].default_value = 1.0
            bl = tree.nodes.new("CompositorNodeBlur")
            bl.inputs["Size"].default_value = (300, 300)[:len(bl.inputs["Size"].default_value)]
            tree.links.new(el.outputs[0], bl.inputs["Image"])
            mr = tree.nodes.new("ShaderNodeMapRange")
            mr.inputs["To Min"].default_value = 0.55
            tree.links.new(bl.outputs[0], mr.inputs["Value"])
            vg = tree.nodes.new("ShaderNodeMix")
            vg.data_type = "RGBA"
            vg.blend_type = "MULTIPLY"
            vg.inputs["Factor"].default_value = 1.0
            a_in = next(i for i in vg.inputs if i.name == "A" and i.type == "RGBA")
            b_in = next(i for i in vg.inputs if i.name == "B" and i.type == "RGBA")
            tree.links.new(last, a_in)
            tree.links.new(mr.outputs["Result"], b_in)
            last = next(o for o in vg.outputs if o.type == "RGBA")
            print("GRADE ok")
        except Exception as exc:
            print("GRADE skipped:", exc)
        tree.links.new(last, out.inputs[0])
        print("COMP ok", [i.name for i in kw.inputs])
    except Exception as exc:
        print("COMP failed:", exc)


def apply_painterly(scene):
    hair = {s.material for o in bpy.data.objects if HAIR in o.name for s in o.material_slots}
    for m in bpy.data.materials:
        painterize(m)
    ink_lines()
    paint_compositor(scene)
    scene.view_settings.view_transform = "Standard"
    scene.view_settings.look = "None"


scene, body, arm = build()
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT, CHAR + "_interview.blend"))
scene.render.engine = "BLENDER_EEVEE"
scene.eevee.taa_render_samples = 64
if hasattr(scene.eevee, "use_raytracing"):
    scene.eevee.use_raytracing = True
scene.view_settings.view_transform = "AgX"
try:
    scene.view_settings.look = "AgX - Medium High Contrast"
except TypeError:
    pass
if MODE in ("still", "plainanim", "all"):
    scene.frame_set(FRAMES // 2)
    scene.render.filepath = os.path.join(OUT, CHAR + "_plain.png")
    bpy.ops.render.render(write_still=True)
if MODE == "plainanim":
    scene.render.filepath = os.path.join(OUT, CHAR + "_frames", "f_")
    scene.render.image_settings.file_format = "PNG"
    bpy.ops.render.render(animation=True)
if MODE in ("glb", "all"):
    # Option A: plain materials, the lights stay in Godot (area lights don't travel in glTF).
    for o in bpy.data.objects:
        if o.type == "LIGHT":
            o.hide_render = True
        # glTF drops shape keys from meshes whose modifiers get applied: keep only the rig on them.
        if o.type == "MESH" and o.data.shape_keys:
            for m in list(o.modifiers):
                if m.type != "ARMATURE":
                    o.modifiers.remove(m)
    # Without its mask modifier the body would show MPFB's helper meshes: delete them instead.
    remove_helpers(body)
    bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, "jana_interview.glb"), export_format="GLB",
                              export_apply=True, export_cameras=True, export_lights=False,
                              export_animation_mode="SCENE", export_morph=True, export_skins=True,
                              export_yup=True, export_vertex_color="ACTIVE")
    print("GLB written")
if MODE in ("paint", "anim", "all"):
    apply_painterly(scene)
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT, "jana_interview_paint.blend"))
    scene.frame_set(44)
    scene.render.filepath = os.path.join(OUT, "jana_paint.png")
    bpy.ops.render.render(write_still=True)
if MODE in ("anim", "all"):
    scene.render.filepath = os.path.join(OUT, "paint_frames", "f_")
    scene.render.image_settings.file_format = "PNG"
    bpy.ops.render.render(animation=True)
print("JANA done", OUT)
