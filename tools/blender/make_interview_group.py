"""Group shot for the tutorial intro (Szene 0, FIREGAME-146): Michael and Jana seated side by
side on their crates, the two turned slightly in towards each other, Lukas standing behind
them in the middle.

Builds on the single-actor scenes written by make_interview_jana.py (run it first for jana,
michael and lukas, mode "still"): opens Jana's scene (the set stays as it is), moves Jana and
her crate to the right, brings in Michael with his crate on the left and Lukas without his,
stands Lukas up and gives each of them the interview lights. Mode "still" renders one frame
for review; "preview" and "anim" key the scene 0 take (the voice parts of dialog_scene_0.mp3,
timed from <out_dir>\\takes\\timings.json; gestures and face animation from
make_interview_takes.py) and render one frame a second, or every frame to
<out_dir>\\takes\\0\\ at 1280x720.

Run (from WSL):
  "/mnt/c/Program Files/Blender Foundation/Blender 5.3/blender.exe" --background \
      "E:\\tmp_interview\\jana_interview.blend" \
      --python "$(wslpath -w tools/blender/make_interview_group.py)" -- <out_dir> [still|preview|anim]

<out_dir> is the Windows folder that holds the three *_interview.blend files (e.g. E:\\tmp_interview).
"""
import json
import math
import os
import sys

import bpy
from mathutils import Matrix, Vector

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = ARGS[0] if ARGS else "E:\\tmp_interview"
MODE = ARGS[1] if len(ARGS) > 1 else "still"   # still | preview | anim
FPS = 24
FRAME = 60             # the review still: Jana speaking her first line

SEAT_OFFSET = 0.45     # each seated actor sits this far left / right of the bay's middle (m)
TURN_IN = 10.0         # the seated actors turn in towards each other (degrees)
STAND_BEHIND = 0.75    # Lukas stands this far behind the crates' line (m)
MICHAEL_LOOK = 30.0    # Michael's head turn towards Jana (degrees, + is towards his left)
LUKAS_LOOK = -12.0     # Lukas looks at Jana, in front of him on the right
ACTOR_LIGHTS = ("Key", "Fill", "Rim", "HairLight")
LOCKER_FACE = -1.05    # x of the locker doors (make_interview_jana.py)
ENGINE_SIDE = 1.1      # x of the engine's near side (make_interview_jana.py)
CRATE_PARTS = ("Crate", "CrateCorner", "CrateGrip", "CrateLabel", "CrateLatch", "CrateRib", "LabelText")


def base_name(o):
    return o.name.split(".")[0]


def descendants(root):
    out = [root]
    for c in root.children:
        out += descendants(c)
    return out


def aim(arm, bone, direction):
    """Turn a pose bone so its Y axis points along `direction` (world space)."""
    bpy.context.view_layer.update()
    pb = arm.pose.bones[bone]
    wm = arm.matrix_world @ pb.matrix
    cur = (wm.to_3x3() @ Vector((0, 1, 0))).normalized()
    q = cur.rotation_difference(Vector(direction).normalized())
    new = Matrix.Translation(wm.translation) @ (q.to_matrix() @ wm.to_3x3()).to_4x4()
    pb.matrix = arm.matrix_world.inverted() @ new
    bpy.context.view_layer.update()


def bring_in(char, rig_name, with_crate):
    """Append one actor (rig, everything under it, its crate if wanted) from its own scene."""
    path = os.path.join(OUT, char + "_interview.blend")
    with bpy.data.libraries.load(path, link=False) as (src, dst):
        dst.objects = list(src.objects)
    loaded = [o for o in dst.objects if o is not None]
    rig = next(o for o in loaded if o.type == "ARMATURE" and o.name.startswith(rig_name))
    keep = set(descendants(rig))
    if with_crate:
        keep |= {o for o in loaded if base_name(o) in CRATE_PARTS}
    for o in loaded:
        if o in keep:
            bpy.context.scene.collection.objects.link(o)
    for o in loaded:
        if o not in keep:
            bpy.data.objects.remove(o)
    print("GROUP", char, "brought", len(keep), "objects")
    return rig, [o for o in keep if o.parent is None]


def place(rig, roots, x, dy, turn):
    """Move the actor (rig and crate) to `x`, `dy` further back, turned about its own hips."""
    pivot = bpy.data.objects.new(rig.name + "_Place", None)
    bpy.context.scene.collection.objects.link(pivot)
    bpy.context.view_layer.update()
    hips = rig.matrix_world @ rig.pose.bones["pelvis"].head
    pivot.location = (hips.x, hips.y, 0.0)
    bpy.context.view_layer.update()
    inv = pivot.matrix_world.inverted()
    for o in roots:
        o.parent = pivot
        o.matrix_parent_inverse = inv
    pivot.location = (x, hips.y + dy, 0.0)
    pivot.rotation_euler.z = math.radians(turn)
    bpy.context.view_layer.update()


def hold_still(rig):
    """Drop the take: mouth closed, eyes open, a slight smile."""
    rig.animation_data_clear()
    for o in descendants(rig):
        if o.type == "MESH" and o.data.shape_keys:
            if o.data.shape_keys.animation_data:
                o.data.shape_keys.animation_data_clear()
            for kb in o.data.shape_keys.key_blocks:
                if kb.name in ("jawOpen", "eyeBlinkLeft", "eyeBlinkRight", "browInnerUp"):
                    kb.value = 0.0
                elif kb.name == "mouthSmileLeft":
                    kb.value = 0.25


def turn_head(rig, look):
    """Turn neck and head `look` degrees about the vertical."""
    for bone, share in (("neck_01", 0.4), ("head", 0.6)):
        bpy.context.view_layer.update()
        pb = rig.pose.bones[bone]
        head_w = rig.matrix_world @ pb.head
        turn = Matrix.Translation(head_w) @ Matrix.Rotation(math.radians(look * share), 4, "Z") @ Matrix.Translation(-head_w)
        pb.matrix = rig.matrix_world.inverted() @ turn @ rig.matrix_world @ pb.matrix
    bpy.context.view_layer.update()


def stand_up(rig):
    """From the rest pose: upright, arms crossed over the chest (left forearm in front), soles
    on the floor."""
    for pb in rig.pose.bones:
        pb.location = (0, 0, 0)
        pb.rotation_mode = "QUATERNION"
        pb.rotation_quaternion = (1, 0, 0, 0)
        pb.scale = (1, 1, 1)
    for side, sx in (("l", 1), ("r", -1)):
        aim(rig, "thigh_" + side, (0.04 * sx, 0.0, -1.0))
        aim(rig, "calf_" + side, (0.0, 0.03, -1.0))
        aim(rig, "foot_" + side, (0.08 * sx, -1.0, -0.5))
    for bone in ("spine_01", "spine_02", "spine_03", "neck_01", "head"):
        aim(rig, bone, (0.0, 0.02, 1.0))
    # Elbows forward and in at the waist, forearms across the chest; the left one a little
    # higher and further forward so it lies over the right; hands tucked at the far upper arm.
    for side, sx, front, lift in (("l", 1, 0.62, 0.22), ("r", -1, 0.5, 0.1)):
        aim(rig, "upperarm_" + side, (0.08 * sx, -front, -1.0))
        aim(rig, "lowerarm_" + side, (-1.0 * sx, -0.28, lift))
        aim(rig, "hand_" + side, (-0.55 * sx, 0.45, 0.35))
    soles = min((rig.matrix_world @ rig.pose.bones["ball_" + s].tail).z for s in ("l", "r"))
    rig.location.z -= soles - 0.02
    bpy.context.view_layer.update()


def belt_frame(belt):
    """World matrix at the front of a belt ring (vertex 0 is front bottom, vertex n front top):
    origin between them, Z up the belt, -Y out of its front."""
    bpy.context.view_layer.update()
    vs = [belt.matrix_world @ v.co for v in belt.data.vertices]
    n = len(vs) // 2
    centre = sum(vs, Vector()) / len(vs)
    origin = (vs[0] + vs[n]) / 2
    up = (vs[n] - vs[0]).normalized()
    out = (origin - centre)
    out = (out - up * out.dot(up)).normalized()
    side = up.cross(out).normalized()
    m = Matrix((side, -out, up)).transposed().to_4x4()
    m.translation = origin
    return m


def refit_belt(rig):
    """The belt was measured round the seated hips and rides on the pelvis bone, so standing
    tilts it off the trousers. Measure it again round the standing waist (the same level ring
    as make_interview_jana.py's belt(): at the trousers' top, pulled in to the cloth, radius
    smoothed) and carry the buckle along."""
    parts = {base_name(o): o for o in descendants(rig)}
    belt, buckle = parts["Belt"], parts.get("Buckle")
    old_frame = belt_frame(belt)
    bpy.context.view_layer.update()
    dg = bpy.context.evaluated_depsgraph_get()
    cloth = [parts[n].evaluated_get(dg) for n in ("Trousers", "Shirt")]
    centre = rig.matrix_world @ rig.pose.bones["pelvis"].head
    axis, side, fwd = Vector((0, 0, 1)), Vector((1, 0, 0)), Vector((0, -1, 0))
    n_seg = len(belt.data.vertices) // 2

    def surface(radial, h, only=None):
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

    top = max(next((h for h in (0.25 - 0.004 * k for k in range(120)) if surface(r, h, cloth[0]) is not None), 0.1)
              for r in (fwd, side, -side))
    mid = top - 0.014
    dirs = [(fwd * math.cos(2 * math.pi * i / n_seg) + side * math.sin(2 * math.pi * i / n_seg)).normalized()
            for i in range(n_seg)]
    radii = []
    for radial in dirs:
        hits = [surface(radial, h) for h in (mid - 0.008, mid, mid + 0.008)]
        ds = [((p - centre) - axis * (p - centre).dot(axis)).length for p in hits if p is not None]
        radii.append(min(ds) if ds else None)
    for i, r in enumerate(radii):
        if r is None:
            near = [radii[(i + k) % n_seg] for k in range(-6, 7) if radii[(i + k) % n_seg] is not None]
            radii[i] = min(near) if near else 0.15
    radii = [(radii[i - 1] + 2 * radii[i] + radii[(i + 1) % n_seg]) / 4 for i in range(n_seg)]
    to_local = belt.matrix_world.inverted()
    for k, h in enumerate((-0.018, 0.018)):
        for i, (radial, r) in enumerate(zip(dirs, radii)):
            belt.data.vertices[k * n_seg + i].co = to_local @ (centre + axis * (mid + h) + radial * (r + 0.002))
    belt.data.update()
    if buckle is not None:
        buckle.matrix_world = belt_frame(belt) @ old_frame.inverted() @ buckle.matrix_world
    bpy.context.view_layer.update()


def light_each(actors):
    """Interview lights for each actor: Jana's key, fill, rim and hair light shifted to them.
    `actors` holds (name, dx, dy, dz, mirrored) relative to Jana's original seat; the lights
    named in `mirrored` go to the other side of that actor, away from the set walls."""
    for name in ACTOR_LIGHTS:
        # By type: the engine's wheel rim mesh is also called "Rim".
        src = next((o for o in bpy.context.scene.objects if o.type == "LIGHT" and base_name(o) == name), None)
        if src is None:
            continue
        for who, dx, dy, dz, mirrored in actors:
            o = src.copy()
            o.data = src.data.copy()
            o.name = name + "_" + who
            o.location += Vector((dx, dy, dz))
            if name in mirrored:
                o.location.x -= 2 * (src.location.x - JANA_X)
                o.rotation_euler.z = -o.rotation_euler.z
            # Keep every light inside the bay: past the engine's side it would sit in the cab.
            o.location.x = min(max(o.location.x, LOCKER_FACE + 0.15), ENGINE_SIDE - 0.15)
            bpy.context.scene.collection.objects.link(o)
        bpy.data.objects.remove(src)


def frame_camera():
    """Original camera position, a little higher; the three fill the frame from Lukas's head to the boots."""
    cam = bpy.context.scene.camera
    cam.data.lens = 36
    cam.location = (JANA_X, cam.location.y, 1.2)
    look = Vector((JANA_X, cam.location.y + 3.5, 0.95))
    cam.rotation_euler = (look - cam.location).to_track_quat("-Z", "Y").to_euler()
    cam.data.dof.aperture_fstop = 4.0     # all three sharp
    cam.data.dof.focus_distance = 3.6



# ---------------------------------------------------------------- the take

# The take is keyed with make_interview_takes.py's poses, gestures and face animation (jaw from
# the voice's loudness, blinks, nods, breathing), with each actor's voice part placed where
# it plays in the scene 0 dialog (dialog_scene_0.mp3: the parts in this order, TURN_S apart).
T = None   # make_interview_takes, loaded in animate_take
DIALOG = (("Jana", "0_jana_1"), ("Michael", "0_michael"), ("Lukas", "0_lukas"), ("Jana", "0_jana_2"))
TURN_S = 0.3
# Where each actor looks (degrees, + turns to the actor's left) while another speaks; on their
# own part they look into the camera.
LOOKS = {
    "Michael": {"Jana": 30.0, "Lukas": 32.0},
    "Jana": {"Michael": -32.0, "Lukas": -35.0},
    "Lukas": {"Michael": 18.0, "Jana": -18.0},
}
LOOK_TURN_F = 8          # frames a look takes to swing over


def load_takes():
    import importlib.util
    path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "make_interview_takes.py")
    spec = importlib.util.spec_from_file_location("interview_takes", path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def dialog_parts(timings):
    """[(speaker, key, start seconds)] and the dialog's length."""
    parts, t = [], 0.0
    for speaker, key in DIALOG:
        parts.append((speaker, key, t))
        t += timings[key]["duration"] + TURN_S
    return parts, t - TURN_S


def actor_data(name, parts, timings, length):
    """The actor's own voice parts on the dialog's timeline, in the form a single take has:
    duration, words (seconds) and the loudness envelope (per frame, silent elsewhere)."""
    frames = math.ceil(length * FPS)
    env = [0.0] * frames
    words = []
    for speaker, key, start in parts:
        if speaker != name:
            continue
        d = timings[key]
        f0 = round(start * FPS)
        for i, v in enumerate(d["env"]):
            if f0 + i < frames:
                env[f0 + i] = v
        words += [[w, s + start, e + start] for w, s, e in d["words"]]
    return {"duration": length, "words": words, "env": env}


def actor_frame(turn):
    return Matrix.Rotation(math.radians(turn), 3, "Z")


def arm_keys(rig, name, turn, parts, timings, length, rest):
    """Gestures on the actor's own parts, in the actor's turned frame; rest pose elsewhere."""
    m = actor_frame(turn)
    plain_aim = T.aim
    T.aim = lambda arm, bone, d: plain_aim(arm, bone, m @ Vector(d))
    for b in T.ARM_KEYS[:6]:
        pb = rig.pose.bones[b]
        q = pb.matrix_basis.to_quaternion()
        pb.rotation_mode = "QUATERNION"
        pb.rotation_quaternion = q
    bpy.context.view_layer.update()
    T.BASE_QUAT.clear()
    T.BASE_QUAT.update({b: rig.pose.bones[b].rotation_quaternion.copy() for b in T.ARM_KEYS[:6]})
    T.LAST_QUAT.clear()
    keys, heads = [(1, rest[0], rest[1])], []
    for speaker, key, start in parts:
        if speaker != name:
            continue
        d = timings[key]
        shifted = [[w, s + start, e + start] for w, s, e in d["words"]]
        k, h = T.gesture_keys(T.GROUP_PLAN[key], shifted, start + d["duration"], rest=rest, after=start)
        keys += [kk for kk in k[1:] if kk[0] > keys[-1][0]]
        heads += h
    for frame, left, right in keys:
        T.key_arms(rig, frame, left, right)
    T.aim = plain_aim
    for b in T.ARM_KEYS[:6]:
        rig.pose.bones[b].rotation_quaternion = T.BASE_QUAT[b]
    return heads


def look_keys(rig, name, parts):
    """The neck turns to whoever speaks; to the camera on the actor's own parts. (The head
    bone carries the nods and drift of the face animation.)"""
    neck = rig.pose.bones["neck_01"]
    neck.rotation_mode = "QUATERNION"
    base = neck.rotation_quaternion.copy()

    def key(yaw, frame):
        neck.rotation_quaternion = base
        bpy.context.view_layer.update()
        head_w = rig.matrix_world @ neck.head
        turn = Matrix.Translation(head_w) @ Matrix.Rotation(math.radians(yaw), 4, "Z") @ Matrix.Translation(-head_w)
        neck.matrix = rig.matrix_world.inverted() @ turn @ rig.matrix_world @ neck.matrix
        neck.keyframe_insert("rotation_quaternion", frame=max(1, frame))

    now = None
    for speaker, _key, start in parts:
        yaw = 0.0 if speaker == name else LOOKS[name][speaker]
        f = round(start * FPS) + 1
        if now is None:
            key(yaw, 1)
        elif yaw != now:
            key(now, f - LOOK_TURN_F // 2)
            key(yaw, f + LOOK_TURN_F // 2)
        now = yaw
    neck.rotation_quaternion = base


def animate_take(actors):
    """Keys the whole scene 0 take on all three actors. `actors` holds (rig, name, turn, rest)."""
    global T, END
    T = load_takes()
    timings = json.load(open(os.path.join(OUT, "takes", "timings.json"), encoding="utf-8"))
    parts, length = dialog_parts(timings)
    END = math.ceil(length * FPS)
    scene = bpy.context.scene
    scene.render.fps = FPS
    scene.frame_start, scene.frame_end = 1, END
    for i, (rig, name, turn, rest) in enumerate(actors):
        body = next(o for o in descendants(rig) if o.type == "MESH" and o.name.endswith(".body"))
        rig.animation_data_clear()
        for o in descendants(rig):
            if o.type == "MESH" and o.data.shape_keys and o.data.shape_keys.animation_data:
                o.data.shape_keys.animation_data_clear()
        heads = arm_keys(rig, name, turn, parts, timings, length, rest)
        look_keys(rig, name, parts)
        T.face(body, rig, actor_data(name, parts, timings, length), heads, seed=11 + i)
    print("GROUP keyed", END, "frames")


scene = bpy.context.scene
scene.frame_set(FRAME)
jana = next(o for o in scene.objects if o.type == "ARMATURE")
JANA_X = (jana.matrix_world @ jana.pose.bones["pelvis"].head).x
jana_roots = [jana] + [o for o in scene.objects if o.parent is None and base_name(o) in CRATE_PARTS]

michael, michael_roots = bring_in("michael", "Michael", with_crate=True)
scene.frame_set(1)
hold_still(michael)
if MODE == "still":
    turn_head(michael, MICHAEL_LOOK)
place(michael, michael_roots, JANA_X - SEAT_OFFSET, 0.0, TURN_IN)

lukas, lukas_roots = bring_in("lukas", "Lukas", with_crate=False)
hold_still(lukas)
stand_up(lukas)
refit_belt(lukas)
if MODE == "still":
    turn_head(lukas, LUKAS_LOOK)
place(lukas, lukas_roots, JANA_X, STAND_BEHIND, 0.0)

place(jana, jana_roots, JANA_X + SEAT_OFFSET, 0.0, -TURN_IN)
lukas_head_z = (lukas.matrix_world @ lukas.pose.bones["head"].head).z
jana_head_z = (jana.matrix_world @ jana.pose.bones["head"].head).z
light_each((("Michael", -SEAT_OFFSET, 0.0, 0.0, ("HairLight",)),   # else it lights the lockers
            ("Jana", SEAT_OFFSET, 0.0, 0.0, ("Rim",)),             # else it lights the engine
            ("Lukas", 0.0, STAND_BEHIND, lukas_head_z - jana_head_z, ())))
frame_camera()
if MODE != "still":
    seated = (("rest", "flat"), ("rest", "flat"))
    animate_take(((jana, "Jana", -TURN_IN, seated), (michael, "Michael", TURN_IN, seated),
                  (lukas, "Lukas", 0.0, (("crossed_l", "relax"), ("crossed_r", "relax")))))

scene.render.engine = "BLENDER_EEVEE"
scene.eevee.taa_render_samples = 32
scene.render.resolution_x, scene.render.resolution_y = 1280, 720
scene.render.resolution_percentage = 100
scene.render.use_persistent_data = True
if hasattr(scene.eevee, "use_raytracing"):
    scene.eevee.use_raytracing = True
scene.view_settings.view_transform = "AgX"
try:
    scene.view_settings.look = "AgX - Medium High Contrast"
except TypeError:
    pass
scene.frame_set(FRAME)
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT, "group_interview.blend"))
if MODE == "still":
    scene.render.filepath = os.path.join(OUT, "group_plain.png")
    bpy.ops.render.render(write_still=True)
elif MODE == "preview":
    # Half size, fewer samples: one frame in each gesture, for checking the poses.
    scene.render.resolution_percentage = 50
    scene.eevee.taa_render_samples = 16
    frames = [int(f) for f in ARGS[2].split(",")] if len(ARGS) > 2 else range(1, END, 24)
    for fr in frames:
        scene.frame_set(fr)
        scene.render.filepath = os.path.join(OUT, "group_preview", "p_%04d.png" % fr)
        bpy.ops.render.render(write_still=True)
else:
    # PNG frames (a crash loses nothing already written); encode the video afterwards.
    scene.render.image_settings.file_format = "PNG"
    scene.render.use_overwrite = True
    scene.render.filepath = os.path.join(OUT, "takes", "0", "f_")
    bpy.ops.render.render(animation=True)
print("GROUP done", OUT)
