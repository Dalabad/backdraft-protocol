"""Generate unit models for Backdraft Protocol: fire engine, hose crew, rescue crew, civilians.

Run (from WSL):
  "/mnt/c/Program Files/Blender Foundation/Blender 5.3/blender.exe" --background --factory-startup \
      --python "$(wslpath -w tools/blender/make_units_kit.py)" -- \
      "$(wslpath -w assets/units)\\units_kit.glb" ["$(wslpath -w preview_dir)\\units.png"]

Authored in GODOT coordinates (Y up, metres), converted on the way in: Godot (x, y, z) -> Blender (x, -z, y).
Every model faces Godot -Z (that is what Node3D.look_at points at the target), origin on the ground.

Material NAMES are part ids read by scripts/world/unit_kit.gd, which assigns the in-game colours.
"accent" is recoloured per unit at runtime: the fixed gear colour (D.GEAR_COLOR) on engines and hoses,
the status colour (mobile / trapped / in danger) on civilians' shirts.

Models:
  engine          fire engine, ~1.1 x 1.2 x 2.0, deck gun nozzle at about y = 1.2, empty reel bracket at the back
  engine_gtlf     the Big city engine (GTLF), drawn at real size 10.5 x 2.5 x 3.4 m (not stretched), three axles,
                  four roller shutters a side, roof deck gun and tank hatch; engine_gtlf_reel is its roof hose reel
  engine_lf8      the 1990s engine (LF 8/6), drawn at real size 7.5 x 2.5 x 3.0 m: flat-front crew cab with two round blue
                  beacons, three roller shutters a side, orange roof box; engine_lf8_reel is its roof hose reel
  engine_lf16     the oldtimer engine (LF 16-TS), drawn at real size 7.0 x 2.4 x 2.8 m (3.04 m to its beacon): round bonnet nose, wings, hinged
                  locker flaps, wooden roof ladder, one blue dome; engine_lf16_reel is its roof hose reel
  ladder          the ladder truck (DLK), real size 10.5 x 2.5 x 3.4 m, without its moving parts; they are the models
                  ladder_crew, ladder_beam, ladder_leg, ladder_turntable, ladder_sec1/2/3, ladder_ram_body,
                  ladder_ram_rod, ladder_basket, ladder_rails, ladder_flap, ladder_gun_riser and ladder_gun_head
                  (see "Ladder truck (DLK)" below)
  engine_horse    the horse carriage with a manual pump (about 1898), without its moving parts: engine_horse_pump
                  (the rocking beam, origin on its pivot), engine_horse_reel, engine_horse_crew (the two men on the
                  bench), engine_horse_rear (the two on the steps at the back) and the horses, drawn once in parts: horse_body, horse_head, horse_thigh, horse_shin and
                  horse_tail, each around its own joint (scripts/units/horse_team.gd holds the joint positions)
  stable          straw, hay bales, a trough and a bucket for the bay the carriage lives in, in bay space
  engine_gun      the engine's deck gun turret, drawn around its swivel pivot and placed there (engine_gtlf_gun:
                  the GTLF's); the engines keep only the pedestal
  engine_reel     the engine's hose reel, in engine space (add it to the engine; hidden while the crew is out)
  hose_crew       three firefighters and a hose-reel cart (cart at z = +0.45, like the old layout)  [rigged]
  hose_nozzle     hose line from the origin to z = -1 with a branch pipe (scaled to 0 when rolled up)
  rescue_crew     two rescuers in the crews' uniform, one with an axe, one with a medical bag  [rigged]
  attack_crew     two firefighters on a hand line, one behind the other, both gripping the hose
                  (runtime adds hose_nozzle at (0, 0.6, 0.25): its branch pipe sits in the front hands)  [rigged]
  ladder_hand     one firefighter for the practice yard's ladder drill: raises, foots and
                  climbs the ladder (anims idle, walk, raise, brace, climb); also the crew clearing
                  a fallen tree (anims saw, carry)  [rigged]
  chainsaw        chainsaw held by its rear handle (origin), guide bar toward -Z
  fire_beater     fire beater held at the pole's end (origin), flap toward -Z
  traffic_cone    orange traffic cone with white bands on a square black foot, ~0.34 tall (crews close a road with them)
  gas_valve       the street's gas shut-off: a yellow kerb post with a "G" plate on its front (-Z); its handwheel
                  is gas_valve_handle, origin on its axle (turns about Y), placed at (0, GAS_WHEEL_Y, 0) on top
  water_valve     the street's water shut-off (flooding): a taller blue post, a drop on its plate, a square nut on top
  wrench          valve wrench for shutting off water: jaw round the nut at the origin, handle toward +Z
  water_pump      submersible pump for flood water: red drum, strainer foot, carrying frame, outlet coupling toward +Z
  civilian        standing civilian (mobile victim)
  civilian_wave   civilian with both arms up, calling for help
  victim_down     injured civilian lying on their back, head bandaged, soot on the clothes (needs rescue;
                  also the pose on the stretcher and while waiting for the ambulance). Head at +Z.
  rescue_carry    the rescue crew carrying a stretcher between them (victim goes on top at y = 0.47)  [rigged]
  car_sedan       private car, ~0.9 x 0.7 x 1.8, body = accent (colour per car), headlamps "lamp"
  car_hatch       shorter hatchback, ~0.9 x 0.72 x 1.5
  tow_truck       hi-vis tow truck, ~1.0 x 1.2 x 2.0, amber beacons, lifting boom at the back:
                  the hook hangs at (0, 0.55, 1.05) (a towed wreck hangs behind it, +Z)
  civ_a/b/c       one civilian each (pedestrians and victims), three looks: short dark hair + bag,
                  blond ponytail + jeans, grey hair + cap + khaki. Shirt = accent.  [rigged]
                  Extra actions: run, wait (at the kerb), wave (calling for help), cough (walking
                  out of smoke) and down (lying injured on the back, head at +Z, centred).

Rigged models (crews) are exported as an armature "<name>_rig" with the mesh skinned to it (every vertex
rigidly on one bone): "<name>.root", and per figure k "<name>.f<k>.body" / ".leg.L" / ".leg.R" / ".arm.L" /
".arm.R" (L = the figure's own left, Godot -X when facing -Z). Animations (actions) "<name>_idle" and
"<name>_walk" loop; one walk cycle (two steps) is 1 s at 24 fps.
  ambulance       ambulance van, ~1.0 x 1.25 x 2.0, rear doors at +Z
  crew_van        crew transport / troop carrier, ~1.04 x 1.25 x 2.0, red with a yellow and a white
                  stripe, sliding side door on the right (+X), orange rescue board on the roof rack,
                  light bar over the cab, the driver's helmet in the first window on the left
  crew_van_crew   the carrier's two crew helmets (one each side) in its windows, in crew_van space (hidden while they are out)
  carrier_4x4 / carrier_mzf / carrier_mtf
                  the other troop carriers, drawn at real size (3.3 x 1.26 x 1.68, 3.12 x 1.2 x 1.38 and
                  3.48 x 1.26 x 1.56 u): MTW 4x4 off-road, MZF pickup, MTF 1960s bus. Same parts and
                  colours as crew_van; <model>_crew holds the crew helmets in the second window
  street_lamp     lamp post, ~2.3 m, arm reaching toward -Z; the bulb is the accent part (lit at night)
  station_bay_old / station_office_old / station_tower_old
                  the "Old brick" station style (1905): dark brick, stone trim, a segmental
                  stone arch over each bay, arched office windows under a gabled slate roof,
                  a tall hose tower with a clock and a pointed spire (same footprints as today's)
  station_bay_village / station_office_village
                  the "Village" station style: wooden boards, steep red barn roofs (ridge front to
                  back), a hayloft door and a bell in a little roof house; no hose tower
  station_bay_modern / station_office_modern / station_tower_modern / glass_door
                  the "Modern glass" station style: light grey panels, a red roof edge, a glass
                  band with dark mullions, glass sectional bay doors (rolled up like roller_door),
                  a slim dark tower with red stripes and a red light
  barn_wing_red   barn_wing in red boards (the village doors)
  barn_wing       one wing of the old style's hinged bay doors: hinge on the origin's Y axis,
                  0.9 along +Z, BAY_H tall, planks with an X brace. Two per bay.
  station_bay     one fire station bay, 8 x 2 (4 x 1 tiles), door opening to Godot +X; the station
                  is built from these, one per bay, so it grows as bays are added
  roller_door     slatted roller door for a bay, hanging down from its origin (rolled up = scaled in Y)
  station_office  upper storey over the front half of two bays (office, sign board)
  station_tower   hose-drying tower, 1 x 1, rising from the bay roof through the office, siren on top
  construction_site  fenced plot for a bay still to be built (bricks, sand, mixer, scaffold)
  hospital        three-storey hospital, 6 x 8 u footprint (3 x 4 tiles), four ambulance bays side by side open to
                  Godot +X under an emergency canopy, red crosses, helipad and lift house on the roof
  heli            the EMS helicopter without heli_rotor and heli_fan, which are drawn around their own pivots
"""
import math
import os
import sys

import bmesh
import bpy

sys.path.append(os.path.dirname(os.path.abspath(__file__)))
from kit_optimize import optimize  # noqa: E402
from mathutils import Matrix, Vector

PARTS = {
    "accent": (0.25, 0.55, 1.0, 1),
    "red": (0.8, 0.08, 0.06, 1),
    "white": (0.95, 0.95, 0.95, 1),
    "chrome": (0.8, 0.8, 0.82, 1),
    "metal": (0.55, 0.57, 0.6, 1),
    "dark": (0.1, 0.1, 0.11, 1),
    "tire": (0.06, 0.06, 0.06, 1),
    "glass": (0.15, 0.2, 0.28, 1),
    "light": (1.0, 0.15, 0.1, 1),
    "lamp": (1.0, 0.95, 0.8, 1),
    "gear": (0.72, 0.58, 0.3, 1),
    "reflect": (0.85, 0.9, 0.55, 1),
    "suit": (0.16, 0.16, 0.19, 1),
    "suit_stripe": (1.0, 0.82, 0.2, 1),
    "helmet": (1.0, 0.82, 0.23, 1),
    "hivis": (1.0, 0.78, 0.08, 1),
    "board": (1.0, 0.45, 0.05, 1),
    "skin": (0.86, 0.66, 0.5, 1),
    "hair": (0.2, 0.14, 0.1, 1),
    "pants": (0.2, 0.25, 0.38, 1),
    "shoes": (0.12, 0.1, 0.09, 1),
    "medic": (0.85, 0.1, 0.1, 1),
    "brick": (0.55, 0.2, 0.15, 1),
"planks": (0.79, 0.54, 0.29, 1),
"barn_red": (0.82, 0.13, 0.09, 1),
"roof_red": (0.7, 0.19, 0.12, 1),
    "panel": (0.84, 0.86, 0.89, 1),
    "glass_blue": (0.42, 0.64, 0.86, 1),
    "glass_frosted": (0.42, 0.64, 0.86, 1),
    "anthracite": (0.23, 0.26, 0.32, 1),
    "neon": (0.8, 0.95, 0.1, 1), "neon_red": (1.0, 0.26, 0.14, 1),  # ambulance livery
    "concrete": (0.62, 0.62, 0.6, 1),
    "roofing": (0.22, 0.22, 0.24, 1),
    "ems": (0.1, 0.35, 0.85, 1),
    "soot": (0.15, 0.13, 0.12, 1),
    "door": (0.8, 0.82, 0.84, 1),
    "hair_blond": (0.72, 0.58, 0.32, 1),
    "hair_grey": (0.62, 0.6, 0.58, 1),
    "jeans": (0.3, 0.42, 0.6, 1),
    "khaki": (0.5, 0.45, 0.33, 1),
    "amber": (1.0, 0.55, 0.05, 1),
    "brick_old": (0.45, 0.17, 0.1, 1),
    "stone": (0.78, 0.74, 0.66, 1),
    "wood": (0.55, 0.33, 0.15, 1),
    "brass": (0.86, 0.62, 0.2, 1), "spoke": (0.5, 0.07, 0.05, 1), "hay": (0.88, 0.7, 0.28, 1), "straw": (0.6, 0.45, 0.24, 1),
    "leather": (0.2, 0.11, 0.06, 1),
}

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


# Real scale (1 u = 1.67 m): every vehicle is drawn at a base size and stretched to its
# [length, width, height] here (same numbers as D.VEHICLE_SIZE in game_data.gd). Its nose
# ends VEHICLE_NOSE ahead of the origin (the tile centre it holds); the body runs back
# from there. Round parts (wheels, reels, beacons) stay round: see Builder.stretch.
VEHICLE_SIZE = {
    "engine": (5.1, 1.5, 1.9), "engine_gtlf": (6.3, 1.5, 2.0), "engine_lf8": (4.5, 1.5, 1.8),
    "engine_lf16": (4.2, 1.45, 1.7), "carrier": (3.3, 1.2, 1.6), "ambulance": (4.0, 1.4, 1.7),
    "tow_truck": (4.0, 1.4, 1.7), "car_sedan": (2.8, 1.1, 0.9), "car_hatch": (2.4, 1.05, 0.9),
    "ladder": (6.3, 1.5, 2.04),
}
VEHICLE_NOSE = 0.95
# False while sized() measures a base drawing: the vehicles skip their small details (mirrors,
# plates, wipers ...), so those never change the stretch and the game's D.VEHICLE_STRETCH.
DETAILS = True
STRETCH = None  # (sx, sy, sz, dz) picked up by every Builder made while it is set


def sized(size_id, make):
    """Build make() at base size, measure it, then build it again stretched to
    VEHICLE_SIZE[size_id] with the nose at -VEHICLE_NOSE. Prints the stretch for
    D.VEHICLE_STRETCH (game code maps its base-size points through it)."""
    global STRETCH, DETAILS
    STRETCH = None  # measure at base size, without the details
    DETAILS = False
    tmp_coll = bpy.data.collections.new("measure")
    probe = make(tmp_coll)
    DETAILS = True
    pts = [(v.co.x, v.co.z, -v.co.y) for v in probe.data.vertices]
    lo = [min(p[k] for p in pts) for k in range(3)]
    hi = [max(p[k] for p in pts) for k in range(3)]
    me = probe.data
    bpy.data.objects.remove(probe)
    bpy.data.meshes.remove(me)
    bpy.data.collections.remove(tmp_coll)
    L, W, H = VEHICLE_SIZE[size_id]
    sx, sy, sz = W / (hi[0] - lo[0]), H / hi[1], L / (hi[2] - lo[2])
    STRETCH = (sx, sy, sz, -VEHICLE_NOSE - lo[2] * sz)
    print("VEHICLE_STRETCH %s [%.4f, %.4f, %.4f, %.4f]" % ((size_id,) + STRETCH))
    return STRETCH


ARCH_ROOM = 1.13     # wheel arch radius over tyre radius
ARCH_SIDES = 8       # straight pieces of the half circle


def _clip(poly, n, d):
    """Convex polygon clipped to the half space n . p <= d."""
    out = []
    for i, p in enumerate(poly):
        q = poly[(i + 1) % len(poly)]
        a, b = n.dot(p) - d, n.dot(q) - d
        if a <= 1e-7:
            out.append(p)
        if (a < -1e-7 and b > 1e-7) or (a > 1e-7 and b < -1e-7):
            out.append(p.lerp(q, a / (a - b)))
    return out if len(out) >= 3 else []


def _normal(poly):
    """Polygon normal, its length twice the area."""
    n = Vector((0.0, 0.0, 0.0))
    for i in range(1, len(poly) - 1):
        n += (poly[i] - poly[0]).cross(poly[i + 1] - poly[0])
    return n


def _area(poly):
    return _normal(poly).length / 2 if len(poly) >= 3 else 0.0


def _outside(poly, regions):
    """The parts of a convex polygon outside all the convex regions (lists of planes)."""
    parts = [poly] if len(poly) >= 3 else []
    for g in regions:
        out = []
        for part in parts:
            inside, cut = part, []
            for n, d in g:
                rest = _clip(inside, -n, -d)
                if _area(rest) > 1e-8:
                    cut.append(rest)
                inside = _clip(inside, n, d)
                if _area(inside) < 1e-8:
                    inside = []
                    break
            out += cut if inside else [part]    # untouched parts stay whole
        parts = out
    return parts


def _section(polys, n, d):
    """The convex solid with faces `polys`, cut by the plane n . p = d: a polygon ([] if it misses)."""
    pts = []
    for poly in polys:
        for i, p in enumerate(poly):
            q = poly[(i + 1) % len(poly)]
            a, b = n.dot(p) - d, n.dot(q) - d
            if a * b < 0.0:
                x = p.lerp(q, a / (a - b))
                if all((x - o).length > 1e-6 for o in pts):
                    pts.append(x)
    if len(pts) < 3:
        return []
    mid = sum(pts, Vector((0.0, 0.0, 0.0))) / len(pts)
    u = (pts[0] - mid).normalized()
    w = n.cross(u)
    return sorted(pts, key=lambda p: math.atan2((p - mid).dot(w), (p - mid).dot(u)))


class Builder:
    """Boxes, cylinders and spheres in Godot coords, merged into one mesh with material slots."""

    def __init__(self, name):
        self.name = name
        self.bm = bmesh.new()
        self.slots = []
        self.offset = Vector((0, 0, 0))  # Godot-space offset applied to everything (for figures)
        self.spin = 0.0                  # Godot Y rotation applied around the offset
        # Rig: vertices made while `bone` is set are skinned to it (weight 1).
        self.bone = None
        self.groups = []                 # vertex group names, in deform-layer index order
        self.bones = []                  # (name, head, tail, parent, forward) in Godot coords
        self.figures = []                # per figure: {"prefix", "pose"}
        self.anims = ["idle", "walk"]    # actions made for a rigged model
        self.dl = self.bm.verts.layers.deform.verify()
        self.rl = self.bm.faces.layers.int.new("reverse")  # 1 on reversing lights, see mark_motion()
        self.wheels = []                 # (centre, radius, half width) of every tyre rolling along Z
        self.arches = True               # cut wheel arches into the body (off for open carriages)
        self.stretch = STRETCH           # (sx, sy, sz, dz): real-scale vehicle, see sized()

    def _s(self, c):
        """Base-size point -> stretched point (identity without a stretch)."""
        if self.stretch is None:
            return c
        sx, sy, sz, dz = self.stretch
        return (c[0] * sx, c[1] * sy, c[2] * sz + dz)

    def _sr(self, axis):
        """Radius factor for a round part along `axis`: the smaller of the two stretches
        across it, so wheels and reels stay round (wheels: the height stretch, so they
        still meet the ground)."""
        if self.stretch is None:
            return 1.0
        sx, sy, sz, _ = self.stretch
        return {"x": sy, "y": min(sx, sz), "z": min(sx, sy)}[axis]

    def _xf(self, c):
        """Godot-space local point -> Godot-space placed point (offset + spin)."""
        x, y, z = c
        cs, sn = math.cos(self.spin), math.sin(self.spin)
        return (self.offset[0] + x * cs + z * sn, self.offset[1] + y, self.offset[2] - x * sn + z * cs)

    def _rot(self):
        return Matrix.Rotation(self.spin, 4, "Z")

    def _tag(self, verts, part):
        reverse = part == "reverse"      # a reversing light: part "light", marked for its shader
        if reverse:
            part = "light"
        if part not in self.slots:
            self.slots.append(part)
        idx = self.slots.index(part)
        vs = set(verts)
        if self.bone is not None:
            if self.bone not in self.groups:
                self.groups.append(self.bone)
            gi = self.groups.index(self.bone)
            for v in vs:
                v[self.dl][gi] = 1.0
        for f in self.bm.faces:
            if f.verts[0] in vs and all(v in vs for v in f.verts):
                f.material_index = idx
                f[self.rl] = int(reverse)

    def mark_motion(self):
        """UV marks for the vehicle shaders (vehicle.gdshaderinc, vehicle_lights.gdshader). A wheel is a
        tyre, every rim part centred on it and every wheel nut (part "metal") on its outer side; their vertices get
        UV = hub z, y and UV2 = hub x, 1 (rolls) or 2 (front axle: also steers). Reversing lights get
        UV2 = 0, 3, everything else zeros. Cuts the wheel arches on the way. The exporter turns v into 1 - v, so v is stored that way."""
        uv = self.bm.loops.layers.uv.new("UVMap")
        uv2 = self.bm.loops.layers.uv.new("UVMotion")
        front = min(c[2] for c, _, _ in self.wheels)
        wheel_faces, body = {}, []
        for piece in self._pieces():
            hub = self._wheel_of(piece)
            faces = list(dict.fromkeys(f for v in piece for f in v.link_faces))  # ordered: every build alike
            if hub is None:
                body.append(faces)
            else:
                wheel_faces.update((f, hub) for f in faces)
        if self.arches:
            self.carve_arches(body, front)
        for f in self.bm.faces:
            c = wheel_faces.get(f)
            for lp in f.loops:
                if c is None:
                    lp[uv].uv = (0.0, 1.0)
                    lp[uv2].uv = (0.0, 1.0 - 3.0 * f[self.rl])
                else:
                    lp[uv].uv = (c[2], 1.0 - c[1])
                    lp[uv2].uv = (c[0], 1.0 - (2.0 if c[2] < front + 0.05 else 1.0))

    def _pieces(self):
        """Vertex lists of the separate pieces; each is one drawn primitive (box, cylinder, prism ...)."""
        seen, out = set(), []
        for start in self.bm.verts:
            if start in seen:
                continue
            piece, todo = [], [start]
            seen.add(start)
            while todo:
                v = todo.pop()
                piece.append(v)
                for e in v.link_edges:
                    o = e.other_vert(v)
                    if o not in seen:
                        seen.add(o)
                        todo.append(o)
            out.append(piece)
        return out

    def _wheel_of(self, piece):
        """Hub centre of the wheel this piece belongs to, or None."""
        if not piece[0].link_faces:
            return None
        part = self.slots[piece[0].link_faces[0].material_index]
        if part not in ("tire", "dark", "chrome", "metal", "spoke"):   # unit_kit.gd WHEEL_PARTS
            return None
        pts = [(v.co.x, v.co.z, -v.co.y) for v in piece]
        mid = [sum(p[k] for p in pts) / len(pts) for k in range(3)]
        for c, r, half in self.wheels:
            s = 1 if c[0] > 0 else -1
            centred = math.hypot(mid[1] - c[1], mid[2] - c[2]) < 0.002
            if (centred or part in ("metal", "spoke")) and all(math.hypot(p[1] - c[1], p[2] - c[2]) < r + 1e-3
                                                    and -half - 1e-3 < s * (p[0] - c[0]) < half + 0.08 for p in pts):
                return c
        return None

    def carve_arches(self, body, front):
        """Cut a round wheel arch around every wheel out of the `body` pieces (sets of faces, each a convex
        solid), so no wheel stands half inside the body and the front wheels have room to steer. The cut
        faces are dark. An arch is a convex region given by planes (normal pointing out of it, distance)."""
        regions = []
        for c, r, half in self.wheels:
            s = 1.0 if c[0] > 0 else -1.0
            room = 0.5 * r if c[2] < front + 0.05 else 0.02    # inwards: the steered wheel's edge
            inner = max(abs(c[0]) - half - room, 0.02)
            planes = [(Vector((-s, 0.0, 0.0)), -inner)]
            for k in range(ARCH_SIDES + 1):
                t = math.pi * k / ARCH_SIDES
                n = Vector((0.0, math.sin(t), math.cos(t)))
                planes.append((n, n.y * c[1] + n.z * c[2] + r * ARCH_ROOM))
            regions.append(planes)
        for faces in body:
            polys = [([Vector((v.co.x, v.co.z, -v.co.y)) for v in f.verts], f.material_index, f[self.rl]) for f in faces]
            pts = [p for poly, _, _ in polys for p in poly]
            hit = [g for g in regions if all(min(n.dot(p) for p in pts) < d - 1e-5 for n, d in g)]
            if not hit:
                continue
            made = []
            for poly, mat, rev in polys:
                made += [(q, mat, rev) for q in _outside(poly, hit)]
            if all(abs(_area(poly) - sum(_area(q) for q in _outside(poly, hit))) < 1e-9 for poly, _, _ in polys):
                continue    # the boxes overlap, the shapes do not
            if "dark" not in self.slots:
                self.slots.append("dark")
            dark = self.slots.index("dark")
            for g in hit:
                for n, d in g:
                    cap = _section([poly for poly, _, _ in polys], n, d)
                    for m, e in g:
                        if m is not n:
                            cap = _clip(cap, m, e)
                    for q in _outside(cap, [h for h in hit if h is not g]):
                        made.append((q if _normal(q).dot(n) < 0.0 else q[::-1], dark, 0))
            bmesh.ops.delete(self.bm, geom=list({v for f in faces for v in f.verts}), context="VERTS")
            for poly, mat, rev in made:
                if _area(poly) < 1e-7:
                    continue
                f = self.bm.faces.new([self.bm.verts.new(bl(p)) for p in poly])
                f.material_index = mat
                f[self.rl] = rev

    def box(self, part, x0, x1, y0, y1, z0, z1, rx=0.0, ry=0.0, rz=0.0):
        """Box from Godot bounds; optional rotation (degrees) about its centre: X then Y then Z (Godot axes)."""
        x0, y0, z0 = self._s((x0, y0, z0))
        x1, y1, z1 = self._s((x1, y1, z1))
        # Mirrored drawings pass bounds as (s * a, s * b): sorted, so a box is never inside out.
        (x0, x1), (y0, y1), (z0, z1) = sorted((x0, x1)), sorted((y0, y1)), sorted((z0, z1))
        c = ((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2)
        s = (x1 - x0, y1 - y0, z1 - z0)
        # Godot axes in Blender: X -> X, Y -> Z, Z -> -Y.
        rot = (Matrix.Rotation(math.radians(rz), 4, Vector((0, -1, 0)))
               @ Matrix.Rotation(math.radians(ry), 4, "Z")
               @ Matrix.Rotation(math.radians(rx), 4, "X"))
        mat = (Matrix.Translation(bl(self._xf(c))) @ self._rot() @ rot
               @ Matrix.Diagonal((s[0], s[2], s[1], 1.0)))
        res = bmesh.ops.create_cube(self.bm, size=1.0, matrix=mat)
        self._tag(res["verts"], part)

    def cyl(self, part, c, r, length, axis="y", segs=12, r2=None):
        """Cylinder (or cone with r2) centred at c along a Godot axis."""
        if self.stretch is not None:
            f = self._sr(axis)
            length *= self.stretch["xyz".index(axis)]
            r *= f
            r2 = None if r2 is None else r2 * f
            c = self._s(c)
        if part == "tire" and axis == "x":
            self.wheels.append((tuple(c), r, length / 2))
        orient = {"y": Matrix(), "x": Matrix.Rotation(math.pi / 2, 4, "Y"),
                  "z": Matrix.Rotation(math.pi / 2, 4, "X")}[axis]
        mat = Matrix.Translation(bl(self._xf(c))) @ self._rot() @ orient
        res = bmesh.ops.create_cone(self.bm, cap_ends=True, segments=segs, radius1=r,
                                    radius2=r if r2 is None else r2, depth=length, matrix=mat)
        self._tag(res["verts"], part)

    def prism_z(self, part, pts, z0, z1):
        """Prism along Godot Z: the polygon pts (x, y pairs, counter-clockwise seen from +Z)
        extruded from z0 to z1, stretched like box(). For flat marks that are not rectangles (slanted stripes)."""
        ring0 = [self.bm.verts.new(bl(self._xf(self._s((x, y, z0))))) for x, y in pts]
        ring1 = [self.bm.verts.new(bl(self._xf(self._s((x, y, z1))))) for x, y in pts]
        n = len(pts)
        faces = [self.bm.faces.new(ring0), self.bm.faces.new(ring1[::-1])]
        for i in range(n):
            faces.append(self.bm.faces.new((ring0[i], ring0[(i + 1) % n], ring1[(i + 1) % n], ring1[i])))
        bmesh.ops.recalc_face_normals(self.bm, faces=faces)
        self._tag(ring0 + ring1, part)

    def pyramid(self, part, c, r, length):
        """Four-sided pyramid centred at c (Godot), its sides square to X and Z (a 4-segment
        cone has its corners on the axes, so it is turned 45 degrees about its own centre);
        r is the corner radius, so the base is r * sqrt(2) wide."""
        off, sp = self.offset, self.spin
        self.offset = Vector(self._xf(c))
        self.spin = sp + math.pi / 4
        self.cyl(part, (0.0, 0.0, 0.0), r, length, "y", 4, r2=0.02)
        self.offset, self.spin = off, sp

    def sphere(self, part, c, r, sy=1.0, segs=10, rings=6):
        if self.stretch is not None:
            r *= min(self.stretch[0], self.stretch[1], self.stretch[2])
            c = self._s(c)
        mat = (Matrix.Translation(bl(self._xf(c))) @ self._rot()
               @ Matrix.Diagonal((r, r, r * sy, 1.0)))
        res = bmesh.ops.create_uvsphere(self.bm, u_segments=segs, v_segments=rings, radius=1.0, matrix=mat)
        self._tag(res["verts"], part)

    def prism_x(self, part, pts, x0, x1):
        """Prism along Godot X: the polygon pts (z, y pairs) extruded from x0 to x1, stretched like box()."""
        ring0 = [self.bm.verts.new(bl(self._xf(self._s((x0, y, z))))) for z, y in pts]
        ring1 = [self.bm.verts.new(bl(self._xf(self._s((x1, y, z))))) for z, y in pts]
        n = len(pts)
        faces = [self.bm.faces.new(ring0), self.bm.faces.new(ring1[::-1])]
        for i in range(n):
            faces.append(self.bm.faces.new((ring0[i], ring0[(i + 1) % n], ring1[(i + 1) % n], ring1[i])))
        bmesh.ops.recalc_face_normals(self.bm, faces=faces)
        self._tag(ring0 + ring1, part)

    def tube(self, part, p, q, r, segs=8):
        """Round bar from point p to point q (Godot)."""
        a, c = bl(self._xf(self._s(p))), bl(self._xf(self._s(q)))
        d = c - a
        r *= 1.0 if self.stretch is None else min(self.stretch[:3])
        mat = Matrix.Translation((a + c) / 2) @ d.to_track_quat("Z", "Y").to_matrix().to_4x4()
        res = bmesh.ops.create_cone(self.bm, cap_ends=True, segments=segs, radius1=r, radius2=r,
                                    depth=d.length, matrix=mat)
        self._tag(res["verts"], part)

    def loft_z(self, rings, part_at, cuts=(), segs=24):
        """Smooth-shaded hull along Godot Z. rings: (z, half width, bottom y, top y, e), e the exponent of
        the superellipse section (2 = ellipse, more = boxier). The hull is split along `cuts`, lines seen
        from the side as ((z, y), (z, y)) or planes x = c given as a number, and part_at(x, y, z) names the
        part of each face from its centre, so livery edges are straight whatever the ring spacing."""
        old = set(self.bm.verts)
        loops = []
        for z, w, y0, y1, e in rings:
            loop = []
            for k in range(segs):
                t = 2 * math.pi * k / segs
                c, s = math.cos(t), math.sin(t)
                x = w * math.copysign(abs(c) ** (2 / e), c)
                y = (y0 + y1) / 2 + (y1 - y0) / 2 * math.copysign(abs(s) ** (2 / e), s)
                loop.append(self.bm.verts.new(bl(self._xf(self._s((x, y, z))))))
            loops.append(loop)
        faces = [self.bm.faces.new(loops[0]), self.bm.faces.new(loops[-1][::-1])]
        for a, b in zip(loops, loops[1:]):
            for k in range(segs):
                j = (k + 1) % segs
                faces.append(self.bm.faces.new((a[k], a[j], b[j], b[k])))
        bmesh.ops.recalc_face_normals(self.bm, faces=faces)

        def new_faces():
            return [f for f in self.bm.faces if f.verts[0] not in old]
        for cut in cuts:
            if isinstance(cut, (int, float)):
                at, normal = (cut, 0.0, 0.0), (1.0, 0.0, 0.0)
            else:
                (za, ya), (zb, yb) = cut
                at, normal = (0.0, ya, za), (0.0, zb - za, ya - yb)
            fs = new_faces()
            geom = fs + list({e for f in fs for e in f.edges}) + list({v for f in fs for v in f.verts})
            bmesh.ops.bisect_plane(self.bm, geom=geom, dist=1e-5, plane_co=bl(self._xf(self._s(at))),
                                   plane_no=bl(normal))
        sx, sy, sz, dz = self.stretch or (1.0, 1.0, 1.0, 0.0)
        for f in new_faces():
            m = f.calc_center_median()
            part = part_at(m.x / sx, m.z / sy, (-m.y - dz) / sz)
            if part not in self.slots:
                self.slots.append(part)
            f.material_index = self.slots.index(part)
            f.smooth = True
            for e in f.edges:
                e.smooth = len(e.link_faces) == 2 and e.calc_face_angle(0.0) < math.radians(40)

    def mark(self):
        """Remember the current verts; transform_since() then moves only what was added after."""
        return set(self.bm.verts)

    def transform_since(self, before, fn):
        """Apply fn(godot_point) -> godot_point to every vert added since mark()."""
        for v in self.bm.verts:
            if v not in before:
                g = (v.co.x, v.co.z, -v.co.y)
                v.co = bl(fn(g))

    def finish(self, collection):
        me = bpy.data.meshes.new(self.name)
        self.bm.normal_update()
        if self.wheels and not self.bones:
            self.mark_motion()
        optimize(self.bm, self.name, drop_floor=False)
        self.bm.normal_update()
        self.bm.to_mesh(me)
        self.bm.free()
        for p in self.slots:
            me.materials.append(bpy.data.materials[p])
        ob = bpy.data.objects.new(self.name, me)
        collection.objects.link(ob)
        if not self.bones:
            return ob
        for g in self.groups:
            ob.vertex_groups.new(name=g)
        return make_rig(ob, self.bones, self.figures, collection, self.anims)

    def add_bone(self, name, head, tail, parent, forward=(0, 0, -1)):
        """Bone from Godot-space local points (offset + spin applied, like the geometry)."""
        cs, sn = math.cos(self.spin), math.sin(self.spin)
        fx, fy, fz = forward
        fwd = (fx * cs + fz * sn, fy, -fx * sn + fz * cs)
        self.bones.append((name, self._xf(head), self._xf(tail), parent, fwd))


# ---------------------------------------------------------------- rig + animation

FPS = 24
WALK_FRAMES = 24   # one cycle = two steps
IDLE_FRAMES = 48
ANIM_FRAMES = {"idle": IDLE_FRAMES, "walk": WALK_FRAMES, "run": WALK_FRAMES, "wait": IDLE_FRAMES,
               "wave": WALK_FRAMES, "cough": WALK_FRAMES, "down": IDLE_FRAMES,
               "raise": WALK_FRAMES, "brace": IDLE_FRAMES, "climb": WALK_FRAMES, "saw": WALK_FRAMES,
               "carry": WALK_FRAMES, "wrench": WALK_FRAMES, "pump": WALK_FRAMES}


def make_rig(ob, bones, figures, collection, anims=("idle", "walk")):
    """Armature for a crew model; the mesh is parented and skinned to it. Returns the armature object."""
    name = ob.name
    arm = bpy.data.armatures.new(name + "_rig")
    rig = bpy.data.objects.new(name + "_rig", arm)
    collection.objects.link(rig)
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.mode_set(mode="EDIT")
    for bname, head, tail, parent, fwd in bones:
        eb = arm.edit_bones.new(bname)
        eb.head = bl(head)
        eb.tail = bl(tail)
        eb.align_roll(bl(fwd))  # bone Z axis points forward: rotating about local X swings fore/aft
        if parent:
            eb.parent = arm.edit_bones[parent]
            eb.use_connect = False
    bpy.ops.object.mode_set(mode="OBJECT")
    ob.parent = rig
    mod = ob.modifiers.new("Armature", "ARMATURE")
    mod.object = rig
    for pb in rig.pose.bones:
        pb.rotation_mode = "XYZ"
    _animate(rig, name, figures, anims)
    return rig


def _key(rig, frame, values):
    """values: {bone: (rot_x, rot_y, rot_z, loc_y[, loc_z])} (radians; metres along the bone /
    toward the bone's front, in its rest frame)."""
    for bname, v in values.items():
        rx, ry, rz, ly = v[:4]
        lz = v[4] if len(v) > 4 else 0.0
        pb = rig.pose.bones[bname]
        pb.rotation_euler = (rx, ry, rz)
        pb.location = (0.0, ly, lz)
        pb.keyframe_insert("rotation_euler", frame=frame)
        pb.keyframe_insert("location", frame=frame)


def _pose(anim, ph, fig, k):
    """Bone values for figure `fig` (index k) at cycle phase ph (radians) of animation `anim`.
    Bone X rotation swings a limb forward (arms and legs hang down, the body points up)."""
    p = fig["prefix"]
    swing_arms = fig["pose"] == "stand" and not fig.get("carry")
    s1 = math.sin(ph)
    v = {}
    if anim in ("walk", "run", "cough"):
        amp = {"walk": 0.55, "run": 0.85, "cough": 0.4}[anim]
        leg = amp * s1
        armsw = (0.75 if anim == "run" else 0.45) * s1 if swing_arms else 0.04 * s1
        bob = (0.06 if anim == "run" else 0.03) * abs(s1)
        twist = (0.1 if anim == "run" else 0.07) * s1
        lean = {"walk": 0.06, "run": 0.22, "cough": 0.32 + 0.1 * abs(math.sin(ph * 3.0))}[anim]
        v[p + "body"] = (lean, twist, 0.0, bob)
        v[p + "leg.L"] = (leg, 0.0, 0.0, 0.0)
        v[p + "leg.R"] = (-leg, 0.0, 0.0, 0.0)
        v[p + "arm.L"] = (-armsw, 0.0, 0.0, 0.0)
        v[p + "arm.R"] = ((2.3, 0.0, 0.0, 0.0) if anim == "cough" else (armsw, 0.0, 0.0, 0.0))
    elif anim == "wait":
        # Weight from foot to foot, looking up and down the road.
        v[p + "body"] = (0.0, 0.35 * math.sin(ph), 0.04 * math.sin(ph * 2.0), 0.004 * math.sin(ph * 4.0))
        v[p + "leg.L"] = (0.0, 0.0, 0.05 * max(0.0, math.sin(ph * 2.0)), 0.0)
        v[p + "leg.R"] = (0.0, 0.0, -0.05 * max(0.0, -math.sin(ph * 2.0)), 0.0)
        v[p + "arm.L"] = (0.05, 0.0, 0.0, 0.0)
        v[p + "arm.R"] = (0.05, 0.0, 0.0, 0.0)
    elif anim == "wave":
        # Both arms up over the head, waving side to side, bouncing on the toes.
        v[p + "body"] = (-0.04, 0.0, 0.05 * s1, 0.025 * abs(math.sin(ph * 2.0)))
        v[p + "leg.L"] = (0.0, 0.0, 0.0, 0.0)
        v[p + "leg.R"] = (0.0, 0.0, 0.0, 0.0)
        v[p + "arm.L"] = (2.75, 0.0, 0.35 * s1, 0.0)
        v[p + "arm.R"] = (2.75, 0.0, 0.35 * s1, 0.0)
    elif anim == "raise":
        # Holding a ladder up over the head, stepping slowly in under it.
        leg = 0.3 * s1
        v[p + "body"] = (-0.06, 0.0, 0.0, 0.015 * abs(s1))
        v[p + "leg.L"] = (leg, 0.0, 0.0, 0.0)
        v[p + "leg.R"] = (-leg, 0.0, 0.0, 0.0)
        v[p + "arm.L"] = (2.95, 0.0, 0.1, 0.0)
        v[p + "arm.R"] = (2.95, 0.0, -0.1, 0.0)
    elif anim == "brace":
        # Footing a ladder: leaning in, hands on the rails, one foot on the bottom rung.
        v[p + "body"] = (0.14, 0.0, 0.0, 0.006 * s1)
        v[p + "leg.L"] = (0.45, 0.0, 0.0, 0.0)
        v[p + "leg.R"] = (-0.12, 0.0, 0.0, 0.0)
        v[p + "arm.L"] = (1.45 + 0.03 * s1, 0.0, 0.12, 0.0)
        v[p + "arm.R"] = (1.45 + 0.03 * s1, 0.0, -0.12, 0.0)
    elif anim == "saw":
        # Sawing a fallen trunk: bent over it, feet apart, both hands low in front on the saw, which
        # shakes a little.
        jig = 0.04 * math.sin(ph * 4.0)
        v[p + "body"] = (0.38, 0.0, 0.02 * s1, 0.006 * abs(s1))
        v[p + "leg.L"] = (0.3, 0.0, 0.08, 0.0)
        v[p + "leg.R"] = (-0.2, 0.0, -0.08, 0.0)
        v[p + "arm.L"] = (0.75 + jig, 0.0, 0.18, 0.0)
        v[p + "arm.R"] = (0.75 + jig, 0.0, -0.18, 0.0)
    elif anim == "wrench":
        # Shutting off water with a valve wrench: leaning in a little, feet apart, both hands forward at
        # chest height on the wrench's grip, sweeping it to and fro (the wrench turns about the valve's
        # nut in game, flood.gd / site_tasks.gd, in step with sin(ph)).
        sweep = WRENCH_SWEEP_ARM * s1
        v[p + "body"] = (0.2, 0.1 * s1, 0.0, 0.006 * abs(s1))
        v[p + "leg.L"] = (0.25, 0.0, 0.08, 0.0)
        v[p + "leg.R"] = (-0.15, 0.0, -0.08, 0.0)
        v[p + "arm.L"] = (1.15, 0.0, 0.14 + sweep, 0.0)
        v[p + "arm.R"] = (1.15, 0.0, -0.14 + sweep, 0.0)
    elif anim == "pump":
        # Working the handle of a manual pump: hands on the bar in front, arms and back going down and up
        # with it. Half the cycle down, half up; the game sets the phase from the pump's beam.
        v[p + "body"] = (0.2 + 0.2 * s1, 0.0, 0.0, -0.02 * s1)
        v[p + "leg.L"] = (0.25, 0.0, 0.06, 0.0)
        v[p + "leg.R"] = (-0.25, 0.0, -0.06, 0.0)
        v[p + "arm.L"] = (1.3 - 0.4 * s1, 0.0, 0.1, 0.0)
        v[p + "arm.R"] = (1.3 - 0.4 * s1, 0.0, -0.1, 0.0)
    elif anim == "carry":
        # Walking with a log or a bundle of branches held low in front with both hands.
        leg = 0.4 * s1
        v[p + "body"] = (-0.04, 0.05 * s1, 0.0, 0.02 * abs(s1))
        v[p + "leg.L"] = (leg, 0.0, 0.0, 0.0)
        v[p + "leg.R"] = (-leg, 0.0, 0.0, 0.0)
        v[p + "arm.L"] = (0.9, 0.0, 0.15, 0.0)
        v[p + "arm.R"] = (0.9, 0.0, -0.15, 0.0)
    elif anim == "climb":
        # Hand over hand up the rails, one knee up then the other.
        v[p + "body"] = (0.08, 0.0, 0.03 * s1, 0.02 * abs(s1))
        v[p + "leg.L"] = (0.75 * max(0.0, s1), 0.0, 0.0, 0.0)
        v[p + "leg.R"] = (0.75 * max(0.0, -s1), 0.0, 0.0, 0.0)
        v[p + "arm.L"] = (2.45 - 0.4 * s1, 0.0, 0.1, 0.0)
        v[p + "arm.R"] = (2.45 + 0.4 * s1, 0.0, -0.1, 0.0)
    elif anim == "down":
        # Lying on the back (see the root key in _animate), arms a little out, breathing.
        v[p + "body"] = (0.0, 0.0, 0.0, 0.008 * s1)
        v[p + "leg.L"] = (0.0, 0.0, -0.1, 0.0)
        v[p + "leg.R"] = (0.0, 0.0, 0.1, 0.0)
        v[p + "arm.L"] = (0.1, 0.0, -0.3 - 0.04 * s1, 0.0)
        v[p + "arm.R"] = (0.1, 0.0, 0.3 + 0.04 * s1, 0.0)
    else:  # idle
        breathe = 0.006 * s1
        sway = 0.025 * math.sin(ph * 0.5 + k)
        v[p + "body"] = (0.0, 0.0, sway, breathe)
        v[p + "leg.L"] = (0.0, 0.0, 0.0, 0.0)
        v[p + "leg.R"] = (0.0, 0.0, 0.0, 0.0)
        a = 0.03 * s1 if swing_arms else 0.0
        v[p + "arm.L"] = (a, 0.0, 0.0, 0.0)
        v[p + "arm.R"] = (a, 0.0, 0.0, 0.0)
    return v


def _animate(rig, name, figures, anims=("idle", "walk")):
    rig.animation_data_create()
    ad = rig.animation_data
    keys_root = "down" in anims  # the root moves in "down": every action keys it, so it resets
    root = name + ".root"
    for anim in anims:
        frames = ANIM_FRAMES[anim]
        act = bpy.data.actions.new(name + "_" + anim)
        ad.action = act
        for f in range(0, frames + 1, 2):
            vals = {}
            for k, fig in enumerate(figures):
                vals.update(_pose(anim, 2 * math.pi * f / frames + fig["phase"], fig, k))
            if keys_root:
                # Down: tip over backwards (front up, head toward +Z), lift the back off the
                # floor and slide forward so the body is centred on the origin.
                vals[root] = (-math.pi / 2, 0.0, 0.0, 0.13, 0.54) if anim == "down" else (0.0, 0.0, 0.0, 0.0, 0.0)
            _key(rig, f, vals)
        track = ad.nla_tracks.new()
        track.name = act.name
        track.strips.new(act.name, 0, act)
        ad.action = None
    for pb in rig.pose.bones:  # back to the rest pose for the preview
        pb.rotation_euler = (0, 0, 0)
        pb.location = (0, 0, 0)


# ---------------------------------------------------------------- people

def figure(b, at, facing_deg=0.0, suit="suit", helmet="helmet", pose="stand", tank=True, stripes="suit_stripe",
           rig=False, phase=0.0, carry=False, hair="hair", style="short", trousers=None):
    """Stylised person ~1.08 m tall, chunky enough to read from the iso camera.
    suit: jacket/trousers part ("suit" / "suit_stripe" / "helmet" = the firefighters' uniform, recoloured in game). helmet: part or None (civilian: hair). pose: stand | hold | wave.
    Civilians: hair part, style short | long (ponytail) | cap, trousers part (default "pants").
    rig: give the figure its own bones (body, legs, arms) on the model's rig; phase offsets its stride;
    carry: arms hold something (they don't swing)."""
    b.offset = Vector(at)
    b.spin = math.radians(facing_deg)
    p = None
    if rig:
        p = "%s.f%d." % (b.name, len(b.figures))
        b.figures.append({"prefix": p, "pose": pose, "phase": phase, "carry": carry})
        root = b.name + ".root"
        if not any(bn[0] == root for bn in b.bones):
            sp, off = b.spin, b.offset
            b.spin, b.offset = 0.0, Vector((0, 0, 0))
            b.add_bone(root, (0, 0, 0), (0, 0.3, 0), None)
            b.spin, b.offset = sp, off
        b.add_bone(p + "body", (0, 0.44, 0), (0, 0.85, 0), root)
        for side, sx in (("L", -1), ("R", 1)):
            b.add_bone(p + "leg." + side, (sx * 0.075, 0.44, 0), (sx * 0.075, 0.02, 0), p + "body")
            b.add_bone(p + "arm." + side, (sx * 0.245, 0.78, 0), (sx * 0.245, 0.44, 0), p + "body")

    def on(bone):
        b.bone = (p + bone) if p else None
    civ = helmet is None
    trousers = (trousers or "pants") if civ else suit
    boots = "shoes" if civ else "dark"
    # Legs and boots.
    for sx in (-1, 1):
        on("leg." + ("L" if sx < 0 else "R"))
        x = sx * 0.075
        if pose == "sit":  # thighs forward, shins down over the edge of the seat
            b.box(trousers, x - 0.06, x + 0.06, 0.42, 0.54, -0.28, 0.08)
            b.box(trousers, x - 0.055, x + 0.055, 0.22, 0.46, -0.3, -0.18)
            b.box(boots, x - 0.06, x + 0.06, 0.14, 0.23, -0.36, -0.17)
            continue
        b.box(trousers, x - 0.06, x + 0.06, 0.06, 0.44, -0.065, 0.065)
        b.box(boots, x - 0.065, x + 0.065, 0.0, 0.08, -0.1, 0.07)
    # Torso (slightly wider at the shoulders).
    on("body")
    b.box(suit, -0.17, 0.17, 0.42, 0.66, -0.11, 0.11)
    b.box(suit, -0.19, 0.19, 0.66, 0.8, -0.12, 0.12)
    if stripes:
        b.box(stripes, -0.175, 0.175, 0.47, 0.51, -0.115, 0.115)
        b.box(stripes, -0.195, 0.195, 0.7, 0.73, -0.125, 0.125)
        for sx in (-1, 1) if pose != "sit" else ():  # trouser bands
            on("leg." + ("L" if sx < 0 else "R"))
            x = sx * 0.075
            b.box(stripes, x - 0.065, x + 0.065, 0.15, 0.18, -0.07, 0.07)
    # Arms.
    hand = "skin" if civ else "dark"
    for sx in (-1, 1):
        on("arm." + ("L" if sx < 0 else "R"))
        x = sx * 0.245
        if pose == "wave":
            b.box(suit, x - 0.055, x + 0.055, 0.74, 1.08, -0.06, 0.06, rz=-sx * 18)
            b.sphere(hand, (x + sx * 0.06, 1.12, 0.0), 0.055)
        elif pose in ("hold", "sit"):
            # Forearms forward, gripping something in front of the chest.
            b.box(suit, x - 0.055, x + 0.055, 0.56, 0.8, -0.06, 0.06)
            b.box(suit, x - 0.05 - sx * 0.06, x + 0.05 - sx * 0.06, 0.55, 0.64, -0.3, -0.02)
            b.sphere(hand, (x * 0.6, 0.6, -0.32), 0.05)
        else:
            b.box(suit, x - 0.055, x + 0.055, 0.44, 0.8, -0.06, 0.06)
            b.sphere(hand, (x, 0.42, 0.0), 0.05)
    # Head.
    on("body")
    b.box("skin", -0.04, 0.04, 0.79, 0.85, -0.04, 0.04)  # neck
    b.sphere("skin", (0, 0.93, 0), 0.11, sy=1.1)
    if civ:
        b.sphere(hair, (0, 0.97, 0.015), 0.115, sy=0.85)
        if style == "long":  # ponytail
            b.box(hair, -0.045, 0.045, 0.8, 0.96, 0.08, 0.15)
        elif style == "cap":
            b.cyl("dark", (0, 1.02, 0.01), 0.12, 0.06, "y", 12)
            b.box("dark", -0.09, 0.09, 0.995, 1.01, -0.2, -0.06)  # peak
    else:
        b.sphere(helmet, (0, 0.99, 0.0), 0.135, sy=0.8)
        b.cyl(helmet, (0, 0.955, 0.03), 0.16, 0.025, "y", 14)   # brim
        b.box(helmet, -0.03, 0.03, 1.0, 1.09, -0.12, 0.1)        # crest
        b.box("reflect", -0.1, 0.1, 0.96, 0.99, -0.135, -0.12)    # shield/front badge
        if tank:  # breathing apparatus on the back
            b.cyl("metal", (0, 0.62, 0.17), 0.075, 0.34, "y", 10)
            b.box("dark", -0.09, 0.09, 0.48, 0.78, 0.11, 0.13)
    b.offset = Vector((0, 0, 0))
    b.spin = 0.0
    b.bone = (b.name + ".root") if rig else None


def civilian(coll, wave):
    b = Builder("civilian_wave" if wave else "civilian")
    figure(b, (0, 0, 0), suit="accent", helmet=None, pose="wave" if wave else "stand", stripes=None)
    # A little bag on the walking civilian; makes the silhouette less robotic.
    if not wave:
        b.box("dark", 0.27, 0.33, 0.36, 0.52, -0.1, 0.06)
    return b.finish(coll)


CIV_LOOKS = {
    "civ_a": {"hair": "hair", "style": "short", "trousers": "pants", "bag": True},
    "civ_b": {"hair": "hair_blond", "style": "long", "trousers": "jeans", "bag": False},
    "civ_c": {"hair": "hair_grey", "style": "cap", "trousers": "khaki", "bag": False},
}


def civ_rig(coll, name):
    """One rigged civilian (pedestrians and victims), see CIV_LOOKS."""
    look = CIV_LOOKS[name]
    b = Builder(name)
    b.anims = ["idle", "walk", "run", "wait", "wave", "cough", "down"]
    figure(b, (0, 0, 0), suit="accent", helmet=None, pose="stand", stripes=None, rig=True,
           hair=look["hair"], style=look["style"], trousers=look["trousers"])
    if look["bag"]:  # shoulder bag, swings with the right arm
        b.bone = name + ".f0.arm.R"
        b.box("dark", 0.27, 0.33, 0.36, 0.52, -0.1, 0.06)
    b.bone = name + ".root"
    return b.finish(coll)


def car(coll, name, hatch):
    """Private car facing -Z: body = accent (recoloured per car), glasshouse, lamps front and back."""
    b = Builder(name)
    w = 0.44
    L = 0.75 if hatch else 0.9  # half length
    for z in (-L + 0.27, L - 0.27):
        for sx in (-1, 1):
            b.cyl("tire", (sx * (w - 0.063), 0.15, z), 0.15, 0.13, "x", 14)
            b.cyl("chrome", (sx * (w - 0.0), 0.15, z), 0.07, 0.02, "x", 10)
    b.box("accent", -w, w, 0.13, 0.42, -L, L)                      # lower body
    b.box("dark", -w + 0.02, w - 0.02, 0.1, 0.21, -L - 0.03, -L + 0.06)  # bumpers
    b.box("dark", -w + 0.02, w - 0.02, 0.1, 0.21, L - 0.06, L + 0.03)
    b.box("accent", -w + 0.01, w - 0.01, 0.4, 0.46, -L, -L + 0.45)  # bonnet
    # Glasshouse: glass all round, a roof on top, pillars between the windows.
    z0, z1 = (-0.3, L - 0.06) if hatch else (-0.38, 0.45)
    b.box("glass", -w + 0.05, w - 0.05, 0.42, 0.66, z0, z1, rx=0.0)
    b.box("accent", -w + 0.04, w - 0.04, 0.65, 0.71, z0 + 0.08, z1 - 0.03)
    # Pillars only at the sides, standing slightly proud of the glass so no face is coplanar with
    # it (a full-width post flush with the windscreen z-fights with the glass).
    for z in (z0 + 0.025, (z0 + z1) * 0.5, z1 - 0.025):
        for sx in (-1, 1):
            b.box("accent", sx * (w - 0.045) - 0.025, sx * (w - 0.045) + 0.025, 0.42, 0.665, z - 0.03, z + 0.03)
    if not hatch:
        b.box("accent", -w + 0.01, w - 0.01, 0.4, 0.47, z1, L)  # boot
    for sx in (-1, 1):
        b.box("lamp", sx * (w - 0.13) - 0.07, sx * (w - 0.13) + 0.07, 0.27, 0.35, -L - 0.01, -L + 0.02)
        b.box("light", sx * (w - 0.1) - 0.06, sx * (w - 0.1) + 0.06, 0.29, 0.37, L - 0.02, L + 0.01)
        b.box("reverse", sx * (w - 0.1) - 0.06, sx * (w - 0.1) + 0.06, 0.24, 0.28, L - 0.02, L + 0.01)
    b.box("dark", -0.12, 0.12, 0.22, 0.3, -L - 0.015, -L + 0.01)  # grille
    if not DETAILS:  # sized() is measuring
        return b.finish(coll)
    # Details: mirrors, door seams and handles, side indicators, parked wipers, blank plates,
    # exhaust and wheel nuts.
    zm = (z0 + z1) * 0.5
    for sx in (-1, 1):
        # Mirror on the door sill, no further out than the wheels: engines pass parked cars closely.
        b.box("accent", sx * (w - 0.035), sx * (w + 0.016), 0.42, 0.48, z0 + 0.06, z0 + 0.1)
        b.box("dark", sx * (w - 0.015), sx * (w + 0.012), 0.435, 0.475, z0 + 0.1, z0 + 0.102)
        for z in (z0 + 0.02, zm, z1 - 0.01) if not hatch else (z0 + 0.02, zm):
            b.box("dark", sx * w, sx * (w + 0.005), 0.15, 0.41, z - 0.005, z + 0.005)    # door seams
        for z in (zm - 0.1, z1 - 0.1) if not hatch else (zm - 0.1,):
            b.box("chrome", sx * w, sx * (w + 0.01), 0.36, 0.375, z - 0.03, z + 0.03)    # handles
        b.box("amber", sx * w, sx * (w + 0.006), 0.33, 0.35, -L + 0.12, -L + 0.16)       # indicators
        for z in (-L + 0.27, L - 0.27):
            b_studs(b, w + 0.01, 0.15, z, 0.04, sx, n=4, size=0.012)
    for x0, x1 in ((-w + 0.07, -0.03), (0.03, w - 0.07)):
        b.box("dark", x0, x1, 0.43, 0.445, z0 - 0.012, z0 - 0.004)              # wipers
    b_plate(b, -L - 0.03, -1, 0.12, w=0.22, hh=0.055)
    b_plate(b, L + 0.03, 1, 0.12, w=0.22, hh=0.055)
    b.cyl("dark", (0.25, 0.11, L + 0.03), 0.02, 0.08, "z", 8)                  # exhaust
    return b.finish(coll)


def tow_truck(coll):
    """Tow truck facing -Z: hi-vis cab, a short deck with a lifting boom at the back whose hook
    hangs at (0, 0.55, 1.05): a towed wreck hangs there by its front, behind the truck (+Z)."""
    b = Builder("tow_truck")
    w = 0.5
    for z in (-0.6, 0.45, 0.72):
        for sx in (-1, 1):
            b.cyl("tire", (sx * (w - 0.05), 0.18, z), 0.18, 0.13, "x", 14)
            b.cyl("chrome", (sx * (w + 0.02), 0.18, z), 0.08, 0.02, "x", 10)
    b.box("dark", -w + 0.06, w - 0.06, 0.12, 0.24, -0.95, 0.98)           # chassis
    b.box("hivis", -w, w, 0.24, 0.58, -1.0, -0.68)            # bonnet
    b.box("hivis", -w, w, 0.24, 1.08, -0.68, -0.08)           # cab
    b_windscreen(b, w - 0.04, 0.62, 1.0, -0.68)
    for sx in (-1, 1):
        b.box("glass", sx * w - 0.012, sx * w + 0.012, 0.64, 0.96, -0.6, -0.2)
        b.box("dark", sx * w - 0.012, sx * w + 0.012, 0.3, 0.34, -0.66, -0.1)   # side stripe
        b.box("lamp", sx * 0.36 - 0.07, sx * 0.36 + 0.07, 0.38, 0.48, -1.01, -0.99)
        b.box("light", sx * 0.42 - 0.05, sx * 0.42 + 0.05, 0.3, 0.4, 0.98, 1.0)
        b.box("reverse", sx * 0.42 - 0.05, sx * 0.42 + 0.05, 0.25, 0.29, 0.98, 1.0)
    b.box("dark", -0.3, 0.3, 0.3, 0.46, -1.005, -0.99)                      # grille
    b.box("chrome", -w - 0.02, w + 0.02, 0.14, 0.25, -1.05, -0.98)          # bumper
    b.box("dark", -0.36, 0.36, 1.08, 1.11, -0.5, -0.32)                     # beacon bar
    for sx in (-1, 1):
        b.box("amber", sx * 0.2 - 0.12, sx * 0.2 + 0.12, 1.1, 1.18, -0.48, -0.34)
    b.box("metal", -w, w, 0.24, 0.32, -0.06, 0.98)                          # deck
    b.box("dark", -0.12, 0.12, 0.32, 0.62, 0.05, 0.25)                      # boom base
    # Boom: rises to the back, wire and hook hang off its end.
    b.box("hivis", -0.07, 0.07, 0.5, 0.62, 0.1, 1.08, rx=-18)
    b.box("dark", -0.01, 0.01, 0.55, 0.88, 1.04, 1.06)
    b.box("chrome", -0.05, 0.05, 0.5, 0.56, 1.0, 1.1)
    if not DETAILS:  # sized() is measuring
        return b.finish(coll)
    # Details: wheel nuts, parked wipers, mirrors, door gaps and handles, blank plates, exhaust
    # stack, tool boxes and rails on the deck, the boom's lifting ram, wheel-lift bar, markers.
    for z in (-0.6, 0.45, 0.72):
        for sx in (-1, 1):
            b_studs(b, w + 0.03, 0.18, z, 0.05, sx)
    b_wipers(b, w - 0.06, 0.645, -0.69)
    for sx in (-1, 1):
        b.box("dark", sx * w, sx * (w + 0.06), 0.7, 0.73, -0.67, -0.64)               # mirror arm
        b.box("chrome", sx * (w + 0.05), sx * (w + 0.07), 0.6, 0.8, -0.68, -0.62)       # mirror
        b.box("dark", sx * w, sx * (w + 0.012), 0.36, 1.0, -0.17, -0.155)              # door gap
        b.box("chrome", sx * (w + 0.008), sx * (w + 0.02), 0.6, 0.625, -0.27, -0.21)    # handle
        b.box("amber", sx * (w + 0.008), sx * (w + 0.016), 0.27, 0.3, -0.95, -0.9)     # markers
        b.box("metal", sx * (w - 0.15), sx * w, 0.32, 0.45, 0.02, 0.34)                # tool box
        b.box("dark", sx * (w - 0.14), sx * (w + 0.002), 0.43, 0.437, 0.04, 0.32)
        b.box("dark", sx * (w - 0.025), sx * w, 0.32, 0.37, 0.36, 0.98)                # deck rail
    b_plate(b, -1.05, -1, 0.16)
    b_plate(b, 0.98, 1, 0.13)
    b.cyl("chrome", (0.42, 0.85, -0.05), 0.025, 0.5, "y", 8)                # exhaust stack
    b.cyl("dark", (0.42, 1.11, -0.05), 0.03, 0.03, "y", 8)
    b.box("chrome", -0.025, 0.025, 0.42, 0.48, 0.25, 0.65, rx=-18)          # lifting ram under the boom
    b.box("dark", -0.3, 0.3, 0.13, 0.19, 0.98, 1.06)                       # wheel-lift bar
    for sx in (-1, 1):
        b.box("hivis", sx * 0.3 - 0.05, sx * 0.3 + 0.05, 0.12, 0.2, 1.0, 1.08)
    return b.finish(coll)


def victim_down(coll):
    """Injured civilian lying on their back, head toward +Z, face up. Origin on the ground, centred."""
    b = Builder("victim_down")
    before = b.mark()
    figure(b, (0, 0, 0), suit="accent", helmet=None, pose="stand", stripes=None)
    # Rotate +90 degrees about X (head ends up at +Z, front faces up), then centre it.
    def lay(p):
        x, y, z = p
        return (x, -z + 0.125, y - 0.53)
    b.transform_since(before, lay)
    # Head bandage and soot on the clothes.
    b.cyl("white", (0, 0.125, 0.40), 0.118, 0.06, "z", 12)
    b.box("soot", -0.12, 0.02, 0.236, 0.245, -0.05, 0.08)
    b.box("soot", 0.03, 0.14, 0.236, 0.245, 0.12, 0.2)
    b.box("soot", -0.12, -0.03, 0.192, 0.2, -0.38, -0.25)
    return b.finish(coll)


def rescue_carry(coll):
    """Two rescuers carrying a stretcher (walking toward -Z). The victim lies on it at y = 0.47."""
    b = Builder("rescue_carry")
    figure(b, (0, 0, -0.88), pose="stand",
           rig=True, carry=True)
    figure(b, (0, 0, 0.88), pose="stand",
           rig=True, phase=math.pi, carry=True)
    # Stretcher: two poles running into the rescuers' hands, a canvas bed, short legs, straps.
    for sx in (-1, 1):
        b.cyl("chrome", (sx * 0.245, 0.43, 0.0), 0.025, 1.9, "z", 8)
        for z in (-0.5, 0.5):
            b.box("metal", sx * 0.245 - 0.015, sx * 0.245 + 0.015, 0.3, 0.42, z - 0.015, z + 0.015)
    b.box("medic", -0.23, 0.23, 0.42, 0.45, -0.62, 0.62)
    b.box("white", -0.235, 0.235, 0.44, 0.455, -0.62, -0.42)  # pillow end
    for z in (-0.2, 0.25):
        b.box("dark", -0.25, 0.25, 0.445, 0.46, z - 0.03, z + 0.03)
    return b.finish(coll)


# ---------------------------------------------------------------- shared vehicle details
# Small parts most vehicles carry. The metre helpers take a metre drawing helper g (MetreDraw,
# GtlfDraw or EngineDraw: a along the vehicle from the tail, l across from the centre line, h up,
# all in metres); the b_ helpers draw in a stretched base drawing's units (Builder, sized()).


def wheel_studs(g, a, l_out, h, r, s, n=6, size=0.035):
    """Wheel nuts: n studs on a circle of radius r round the hub at (a, h), standing on the
    wheel's outer face at l_out on side s."""
    for k in range(n):
        t = 2 * math.pi * k / n
        da, dh = r * math.cos(t), r * math.sin(t)
        g.box("metal", a + da - size / 2, a + da + size / 2, s * l_out, s * (l_out + 0.02),
              h + dh - size / 2, h + dh + size / 2)


def parked_wipers(g, a, half, h):
    """Two wiper arms parked along the foot of an upright windscreen whose glass face is at a,
    half the glass width `half`, each with its pivot boss at the outer end."""
    for l0, l1 in ((-half + 0.06, -0.08), (0.08, half - 0.06)):
        g.box("dark", a, a + 0.02, l0, l1, h, h + 0.025)
    for l in (-half + 0.1, 0.12):
        g.box("dark", a, a + 0.035, l - 0.03, l + 0.03, h - 0.02, h + 0.035)


def number_plate(g, a, face, h, w=0.52, hh=0.11, lc=0.0):
    """Blank number plate (no lettering) on the surface at a, facing the front (face 1) or the
    back (face -1): dark frame, white field and the blue band on the viewer's left (the
    vehicle's right seen from the front, its left seen from behind). Bottom edge at h."""
    def span(d0, d1):
        return (a + face * d0, a + face * d1) if face > 0 else (a + face * d1, a + face * d0)
    band = (lc + w / 2 - 0.06, lc + w / 2) if face > 0 else (lc - w / 2, lc - w / 2 + 0.06)
    g.box("dark", *span(0.0, 0.012), lc - w / 2 - 0.015, lc + w / 2 + 0.015, h - 0.015, h + hh + 0.015)
    g.box("white", *span(0.012, 0.018), lc - w / 2, lc + w / 2, h, h + hh)
    g.box("ems", *span(0.012, 0.02), band[0], band[1], h, h + hh)


def grab_handle(g, a, l, h0, h1, s):
    """Upright chrome grab handle beside a door, on the body side at l on side s."""
    g.box("chrome", a - 0.02, a + 0.02, s * l, s * (l + 0.045), h0, h1)
    for h in (h0, h1 - 0.03):
        g.box("dark", a - 0.03, a + 0.03, s * l, s * (l + 0.02), h, h + 0.03)


def rear_ladder(g, a, l0, l1, h0, h1, depth=0.07):
    """Access ladder up the back (the surface at a, the ladder standing `depth` proud of it toward
    the tail): two rails from l0 to l1, rungs every 0.28 m, two stand-offs."""
    for l in (l0, l1):
        g.box("metal", a - depth, a - depth / 2, l - 0.02, l + 0.02, h0, h1)
    k = 1
    while h0 + 0.28 * k < h1 - 0.1:
        h = h0 + 0.28 * k
        g.box("metal", a - depth * 0.93, a - depth * 0.57, l0, l1, h, h + 0.03)
        k += 1
    for h in (h0 + 0.1, h1 - 0.15):
        g.box("dark", a - depth / 2, a, l0 - 0.02, l1 + 0.02, h, h + 0.04)


def side_skirts(g, half, a0, a1, h0, h1):
    """Red side panels below a truck's body, down between the wheels: with them the wheel arches
    (Builder.carve_arches) reach round the upper half of the tyres."""
    g.sides("red", a0, a1, half - 0.1, half, h0, h1)


def fuel_tank(g, a0, a1, l_in, l_out, h0, h1, s):
    """Diesel tank under the body on side s: metal box with two dark straps and a filler cap."""
    g.box("metal", a0, a1, s * l_in, s * l_out, h0, h1)
    for a in (a0 + 0.2, a1 - 0.2):
        g.box("dark", a - 0.03, a + 0.03, s * l_in, s * (l_out + 0.01), h0 - 0.01, h1 + 0.01)
    g.box("dark", a1 - 0.45, a1 - 0.35, s * (l_out - 0.15), s * (l_out - 0.05), h1, h1 + 0.04)


def antenna(g, a, l, h, length=0.45):
    """Radio aerial standing on the roof at height h: dark foot and a thin whip."""
    g.box("dark", a - 0.04, a + 0.04, l - 0.04, l + 0.04, h, h + 0.03)
    g.box("dark", a - 0.008, a + 0.008, l - 0.008, l + 0.008, h + 0.03, h + length)


def b_studs(b, x_out, y, z, r, sx, n=5, size=0.014):
    """Wheel nuts of a base-drawing wheel: n studs round the hub at (y, z) on the outer face x_out."""
    for k in range(n):
        t = 2 * math.pi * k / n
        dy, dz = r * math.sin(t), r * math.cos(t)
        b.box("metal", sx * x_out, sx * (x_out + 0.008), y + dy - size / 2, y + dy + size / 2,
              z + dz - size / 2, z + dz + size / 2)


def tilted_bar(b, part, x0, x1, yc, zc, dy, dz, rx, hy, hz):
    """A small box lying on a tilted slab: the slab is centred at (yc, zc) and turned by rx degrees
    about X (Builder.box); the bar sits at the slab's local offset (dy, dz), half sizes hy, hz.
    Works out the offset in stretched space, where Builder.box turns the slab."""
    sx, sy, sz, dzs = b.stretch if b.stretch else (1.0, 1.0, 1.0, 0.0)
    t = math.radians(rx)
    ly, lz = dy * sy, dz * sz
    y = yc * sy + ly * math.cos(t) - lz * math.sin(t)
    z = zc * sz + dzs + ly * math.sin(t) + lz * math.cos(t)
    yb, zb = y / sy, (z - dzs) / sz
    b.box(part, x0, x1, yb - hy, yb + hy, zb - hz, zb + hz, rx=rx)


def tilted_wipers(b, half, yc, zc, glass_hh, glass_ht, rx):
    """Two parked wiper arms at the foot of a tilted windscreen slab (Builder units): the glass
    is centred at (yc, zc), glass_hh half tall, glass_ht half thick, turned by rx degrees."""
    for x0, x1 in ((-half + 0.03, -0.03), (0.03, half - 0.03)):
        tilted_bar(b, "dark", x0, x1, yc, zc, -glass_hh + 0.03, -glass_ht - 0.008, rx, 0.012, 0.008)


def b_windscreen(b, half, y0, y1, z):
    """Upright windscreen lying flat on the cab front at z (Builder units): dark frame, glass in it."""
    b.box("dark", -half, half, y0, y1, z - 0.005, z)
    b.box("glass", -half + 0.015, half - 0.015, y0 + 0.015, y1 - 0.015, z - 0.01, z - 0.005)


def b_wipers(b, half, y, z):
    """Two wiper arms parked at height y on the glass of b_windscreen, whose face is at z."""
    for x0, x1 in ((-half + 0.03, -0.03), (0.03, half - 0.03)):
        b.box("dark", x0, x1, y, y + 0.012, z - 0.006, z)


def rear_beacons(b, x, y, z):
    """The pair of round blue beacons on the rear roof corners (game units, real-size models): dark
    foot and blue dome. Sizes and places match REAR in scripts/fx/beacons.gd, which flashes them."""
    for s in (-1, 1):
        b.cyl("dark", (s * x, y + 0.015, z), 0.1, 0.03, "y", 16)
        b.cyl("ems", (s * x, y + 0.085, z), 0.08, 0.11, "y", 16, r2=0.064)


def b_plate(b, z, face, y, w=0.26, hh=0.06):
    """Blank number plate (no lettering) of a base drawing on the surface at z, facing the front
    (face -1, toward -Z) or the back (face 1): frame, white field, blue band on the viewer's left."""
    def span(d0, d1):
        return (z + face * d1, z + face * d0) if face < 0 else (z + face * d0, z + face * d1)
    band = (w / 2 - 0.03, w / 2) if face < 0 else (-w / 2, -w / 2 + 0.03)
    b.box("dark", -w / 2 - 0.008, w / 2 + 0.008, y - 0.008, y + hh + 0.008, *span(0.0, 0.006))
    b.box("white", -w / 2, w / 2, y, y + hh, *span(0.006, 0.009))
    b.box("ems", band[0], band[1], y, y + hh, *span(0.006, 0.01))


def _clip_rect(poly, x0, x1, y0, y1):
    """Sutherland-Hodgman: the convex polygon poly ((x, y) pairs) cut to the rectangle."""
    def cut(pts, inside, cross):
        out = []
        for i, p in enumerate(pts):
            q = pts[i - 1]
            if inside(p):
                if not inside(q):
                    out.append(cross(q, p))
                out.append(p)
            elif inside(q):
                out.append(cross(q, p))
        return out

    def at_x(x):
        return lambda q, p: (x, q[1] + (p[1] - q[1]) * (x - q[0]) / (p[0] - q[0]))

    def at_y(y):
        return lambda q, p: (q[0] + (p[0] - q[0]) * (y - q[1]) / (p[1] - q[1]), y)

    for inside, cross in ((lambda p: p[0] >= x0, at_x(x0)), (lambda p: p[0] <= x1, at_x(x1)),
                          (lambda p: p[1] >= y0, at_y(y0)), (lambda p: p[1] <= y1, at_y(y1))):
        if len(poly) < 3:
            return []
        poly = cut(poly, inside, cross)
    return poly if len(poly) >= 3 else []


def _checks(b, sx, x, z0, z1, rows, cols):
    """Livery checks on side sx (outer face at x): rows of (y0, y1), cols squares from z0 to z1,
    fluorescent yellow-green and red in turn."""
    dz = (z1 - z0) / cols
    for r, (y0, y1) in enumerate(rows):
        for k in range(cols):
            part = "neon" if (r + k) % 2 == 0 else "neon_red"
            b.box(part, sx * x - 0.008, sx * x + 0.008, y0, y1, z0 + k * dz, min(z0 + (k + 1) * dz, z1))


def ambulance(coll):
    """Box ambulance facing -Z, in a Red Cross ambulance livery (no lettering): white cab and patient box,
    red / fluorescent yellow-green checks low along the sides and in a thin row under the roof,
    a red bonnet and front over a dark bumper, red and yellow-green chevrons over the rear doors,
    blue lights on the cab and on the box corners."""
    b = Builder("ambulance")
    w = 0.5
    for z in (-0.6, 0.62):
        for sx in (-1, 1):
            b.cyl("tire", (sx * (w - 0.05), 0.19, z), 0.19, 0.13, "x", 14)
            b.cyl("chrome", (sx * (w + 0.02), 0.19, z), 0.09, 0.02, "x", 10)
    b.box("dark", -w + 0.06, w - 0.06, 0.12, 0.22, -0.95, 0.98)
    # Cab: red lower front with the bonnet, white upper cab with an upright windscreen.
    b.box("neon_red", -w, w, 0.22, 0.58, -1.0, -0.42)
    b.box("white", -w, w, 0.58, 0.98, -0.78, -0.42)
    b_windscreen(b, w - 0.04, 0.61, 0.93, -0.78)
    for sx in (-1, 1):
        b.box("glass", sx * w - 0.01, sx * w + 0.01, 0.6, 0.9, -0.74, -0.46)
        b.box("chrome", sx * (w + 0.04) - 0.02, sx * (w + 0.04) + 0.02, 0.62, 0.76, -0.76, -0.72)
        b.box("lamp", sx * 0.36 - 0.07, sx * 0.36 + 0.07, 0.4, 0.5, -1.01, -0.99)
        b.box("anthracite", sx * w - 0.006, sx * w + 0.006, 0.22, 0.3, -1.0, -0.42)  # dark sill under the doors
        _checks(b, sx, w, -1.0, -0.42, ((0.3, 0.44), (0.44, 0.58)), 3)
    b.box("dark", -0.28, 0.28, 0.28, 0.44, -1.005, -0.99)                 # grille
    b.box("anthracite", -w - 0.02, w + 0.02, 0.13, 0.3, -1.05, -0.98)     # bumper
    # Patient box body, taller than the cab, with a red line across its front behind the light bar.
    b.box("white", -w - 0.02, w + 0.02, 0.22, 1.22, -0.42, 1.0)
    # The red line runs on across the back; both level with the sides' row under the roof.
    b.box("neon_red", -w - 0.028, w + 0.028, 1.12, 1.19, -0.428, -0.42)
    b.box("neon_red", -w - 0.028, w + 0.028, 1.12, 1.19, 1.0, 1.008)
    for sx in (-1, 1):
        _checks(b, sx, w + 0.02, -0.42, 1.0, ((0.3, 0.46), (0.46, 0.62)), 6)  # two rows low
        _checks(b, sx, w + 0.02, -0.42, 1.0, ((1.12, 1.19),), 12)             # thin row under the roof
        # Red cross on each side.
        b.box("medic", sx * (w + 0.02) - 0.015, sx * (w + 0.02) + 0.015, 0.66, 1.04, 0.22, 0.34)
        b.box("medic", sx * (w + 0.02) - 0.015, sx * (w + 0.02) + 0.015, 0.79, 0.91, 0.09, 0.47)
        b.box("glass", sx * (w + 0.02) - 0.012, sx * (w + 0.02) + 0.012, 0.75, 1.0, -0.32, -0.08)
    # Cross on the roof (seen from the iso camera).
    b.box("medic", -0.07, 0.07, 1.22, 1.235, 0.05, 0.65)
    b.box("medic", -0.3, 0.3, 1.22, 1.235, 0.28, 0.42)
    # Rear doors: yellow-green panel with red chevrons rising to the centre, dark windows, seam.
    x0, x1, y0, y1 = -w, w, 0.28, 1.1
    b.box("neon", x0, x1, y0, y1, 1.0, 1.008)
    pitch = 0.2
    for i in range(-8, 8):
        u = i * pitch
        # Seen from behind, the stripes of both halves rise toward the centre line: chevrons pointing up.
        quad = [(u, y0), (u + pitch / 2, y0), (u + pitch / 2 + (y1 - y0), y1), (u + (y1 - y0), y1)]
        for sx in (-1, 1):
            pts = _clip_rect([(sx * px, py) for px, py in quad], min(0.0, sx * x1), max(0.0, sx * x1), y0, y1)
            if pts:
                b.prism_z("neon_red", pts, 1.008, 1.012)
    b.box("dark", -0.005, 0.005, 0.3, 1.1, 1.012, 1.02)
    for sx in (-1, 1):
        b.box("dark", sx * 0.25 - 0.13, sx * 0.25 + 0.13, 0.8, 1.05, 1.012, 1.02)
        b.box("light", sx * 0.44 - 0.05, sx * 0.44 + 0.05, 0.97, 1.09, 1.012, 1.022)
        b.box("reverse", sx * 0.44 - 0.05, sx * 0.44 + 0.05, 0.91, 0.96, 1.012, 1.022)
    b.box("chrome", -w, w, 0.2, 0.26, 1.0, 1.08)
    # Light bar on the cab (both lamps blue) and blue lights on the box corners.
    b.box("dark", -0.34, 0.34, 0.98, 1.0, -0.7, -0.6)
    b.box("ems", -0.32, -0.03, 1.0, 1.06, -0.69, -0.61)
    b.box("ems", 0.03, 0.32, 1.0, 1.06, -0.69, -0.61)
    # Electronic siren loudspeaker behind the light bar, grille facing forward.
    b.box("dark", -0.1, 0.1, 1.0, 1.06, -0.58, -0.44)
    b.box("metal", -0.08, 0.08, 1.012, 1.05, -0.588, -0.58)
    for sx in (-1, 1):
        for z in (-0.4, 0.9):
            b.box("ems", sx * 0.44 - 0.05, sx * 0.44 + 0.05, 1.22, 1.28, z, z + 0.08)
    if not DETAILS:  # sized() is measuring
        return b.finish(coll)
    # Details: wheel nuts, parked wipers, blank plates, fog lamps, the sliding door on
    # the right with its grab rail, grab handles at the rear doors, side markers, roof air
    # conditioner and aerial.
    for z in (-0.6, 0.62):
        for sx in (-1, 1):
            b_studs(b, w + 0.03, 0.19, z, 0.055, sx)
    b_wipers(b, w - 0.06, 0.635, -0.79)
    b_plate(b, -1.05, -1, 0.17)
    b_plate(b, 1.022, 1, 0.29)
    for sx in (-1, 1):
        b.box("lamp", sx * 0.38 - 0.04, sx * 0.38 + 0.04, 0.18, 0.23, -1.056, -1.05)
        b.box("amber", sx * (w + 0.028), sx * (w + 0.036), 0.25, 0.28, 0.0, 0.06)   # side markers
        b.box("amber", sx * (w + 0.028), sx * (w + 0.036), 0.25, 0.28, 0.9, 0.96)
        b.box("chrome", sx * 0.47 - 0.012, sx * 0.47 + 0.012, 0.5, 0.88, 1.02, 1.04)  # grab handles
    for z in (-0.4, 0.02):                                                  # sliding door gaps
        b.box("dark", w + 0.028, w + 0.034, 0.24, 1.1, z - 0.006, z + 0.006)
    b.box("dark", w + 0.028, w + 0.04, 1.05, 1.07, -0.36, -0.02)          # grab rail over the window
    b.box("chrome", w + 0.03, w + 0.04, 0.62, 0.65, -0.06, 0.0)           # door handle
    b.box("white", -0.2, 0.2, 1.22, 1.3, 0.7, 0.88)                       # air conditioner
    b.box("dark", -0.16, 0.16, 1.3, 1.302, 0.73, 0.85)
    b.box("dark", 0.28, 0.32, 0.98, 1.0, -0.52, -0.48)                    # aerial foot ...
    b.box("dark", 0.296, 0.304, 1.0, 1.2, -0.504, -0.496)                 # ... and whip
    return b.finish(coll)


def crew_van_crew(coll):
    """The troop carrier's two-person crew seen through its side windows: one helmet (uniform colour)
    on each side, in the second window, in crew_van space. Shown while the crew is aboard,
    hidden while they are out (like the HUD icon)."""
    b = Builder("crew_van_crew")
    w = 0.52
    for sx in (-1, 1):
        b.sphere("helmet", (sx * (w - 0.06), 0.8, -0.22 + 0.16), 0.115, sy=0.8)
    return b.finish(coll)


def crew_van(coll):
    """Crew transport (troop carrier) facing -Z: red crew-cab truck with a yellow and a white
    stripe, side windows with the crew's yellow helmets, a sliding door on the right (+X, the
    kerb side when parked), an orange rescue board on the roof rack and a light bar over the cab."""
    b = Builder("crew_van")
    w = 0.52
    for z in (-0.62, 0.62):
        for sx in (-1, 1):
            b.cyl("tire", (sx * (w - 0.05), 0.19, z), 0.19, 0.13, "x", 14)
            b.cyl("chrome", (sx * (w + 0.02), 0.19, z), 0.09, 0.02, "x", 10)
    b.box("dark", -w + 0.06, w - 0.06, 0.12, 0.22, -0.95, 0.98)
    # Short bonnet, then one tall body (crew cab + kit space).
    b.box("red", -w, w, 0.22, 0.6, -1.0, -0.7)
    b.box("red", -w, w, 0.22, 1.12, -0.7, 1.0)
    b_windscreen(b, w - 0.04, 0.64, 1.04, -0.7)
    b.box("dark", -0.3, 0.3, 0.3, 0.48, -1.005, -0.99)                     # grille
    b.box("chrome", -w - 0.02, w + 0.02, 0.15, 0.26, -1.05, -0.98)          # bumper
    for sx in (-1, 1):
        b.box("lamp", sx * 0.37 - 0.07, sx * 0.37 + 0.07, 0.4, 0.5, -1.01, -0.99)
        b.box("chrome", sx * (w + 0.04) - 0.02, sx * (w + 0.04) + 0.02, 0.66, 0.8, -0.7, -0.66)
        # Yellow and white stripes along both sides and a row of crew windows above them
        # (the crew's helmets in them are crew_van_crew, shown while they are aboard).
        b.box("hivis", sx * w - 0.014, sx * w + 0.014, 0.36, 0.44, -1.0, 1.0)
        b.box("white", sx * w - 0.012, sx * w + 0.012, 0.47, 0.52, -1.0, 1.0)
        for z0 in (-0.62, -0.22, 0.18, 0.58):
            b.box("glass", sx * w - 0.012, sx * w + 0.012, 0.66, 0.96, z0, z0 + 0.32)
        b.box("light", sx * 0.44 - 0.05, sx * 0.44 + 0.05, 0.8, 0.94, 1.0, 1.015)  # tail lights
        b.box("reverse", sx * 0.44 - 0.05, sx * 0.44 + 0.05, 0.73, 0.79, 1.0, 1.015)
    # The driver's helmet in the first window on the left (driver's side): the driver
    # stays with the truck, so it is part of the carrier, not of crew_van_crew.
    b.sphere("helmet", (-(w - 0.06), 0.8, -0.46), 0.115, sy=0.8)
    # Sliding side door outline on the right.
    b.box("dark", w - 0.01, w + 0.016, 0.26, 1.0, -0.26, -0.24)
    b.box("dark", w - 0.01, w + 0.016, 0.26, 1.0, 0.24, 0.26)
    b.box("chrome", w + 0.01, w + 0.03, 0.6, 0.64, 0.12, 0.22)
    # Rear doors and step.
    b.box("dark", -0.005, 0.005, 0.3, 1.06, 1.0, 1.012)
    b.box("chrome", -w, w, 0.2, 0.26, 1.0, 1.08)
    # Roof: white top, rack with ladders, light bar over the cab.
    b.box("white", -w, w, 1.12, 1.14, -0.7, 1.0)
    for sx in (-1, 1):
        b.box("metal", sx * 0.36 - 0.02, sx * 0.36 + 0.02, 1.14, 1.2, -0.3, 0.95)
    for k in range(6):
        z = -0.25 + k * 0.23
        b.box("metal", -0.36, 0.36, 1.18, 1.2, z - 0.015, z + 0.015)
    # Orange rescue board strapped on the rack, with hand holes and two black straps.
    b.box("board", -0.24, 0.24, 1.2, 1.25, -0.2, 0.9)
    for z in (-0.1, 0.35, 0.8):
        for sx in (-1, 1):
            b.box("dark", sx * 0.19 - 0.025, sx * 0.19 + 0.025, 1.25, 1.252, z - 0.04, z + 0.04)
    for z in (0.12, 0.6):
        b.box("dark", -0.25, 0.25, 1.2, 1.258, z - 0.02, z + 0.02)
    b.box("dark", -0.36, 0.36, 1.14, 1.16, -0.66, -0.54)
    # Electronic siren loudspeaker behind the light bar, grille facing forward.
    b.box("dark", -0.1, 0.1, 1.14, 1.21, -0.52, -0.36)
    b.box("metal", -0.08, 0.08, 1.155, 1.2, -0.528, -0.52)
    b.box("light", -0.34, -0.03, 1.16, 1.22, -0.65, -0.55)
    b.box("light", 0.03, 0.34, 1.16, 1.22, -0.65, -0.55)
    if not DETAILS:  # sized() is measuring
        return b.finish(coll)
    # Details: wheel nuts, mud flaps, parked wipers, blank plates, rear door windows
    # and an access ladder, front door handles, side markers and a fuel tank.
    for z in (-0.62, 0.62):
        for sx in (-1, 1):
            b_studs(b, w + 0.03, 0.19, z, 0.055, sx)
    for sx in (-1, 1):
        b.box("dark", sx * (w - 0.14), sx * (w - 0.01), 0.04, 0.22, 0.86, 0.875)    # mud flaps
        b.box("chrome", sx * (w + 0.012), sx * (w + 0.024), 0.6, 0.63, -0.42, -0.34)  # door handles
        for z in (-0.9, 0.0, 0.9):
            b.box("amber", sx * (w + 0.012), sx * (w + 0.02), 0.27, 0.3, z - 0.03, z + 0.03)
        b.box("glass", sx * 0.08, sx * 0.34, 0.76, 1.0, 1.0, 1.012)                   # rear windows
    b_wipers(b, w - 0.06, 0.665, -0.71)
    b_plate(b, -1.05, -1, 0.17)
    b_plate(b, 1.012, 1, 0.28)
    for x in (-0.49, -0.37):                                                  # rear ladder rails
        b.box("metal", x - 0.012, x + 0.012, 0.3, 1.14, 1.025, 1.04)
    for y in (0.42, 0.56, 0.7, 0.84, 0.98):
        b.box("metal", -0.49, -0.37, y, y + 0.014, 1.028, 1.038)
    b.box("dark", -0.505, -0.355, 0.5, 0.52, 1.012, 1.025)
    b.box("metal", -(w - 0.04), -(w - 0.2), 0.1, 0.21, -0.32, 0.12)       # fuel tank
    for z in (-0.25, 0.05):
        b.box("dark", -(w - 0.035), -(w - 0.205), 0.095, 0.215, z - 0.012, z + 0.012)
    return b.finish(coll)


# ---------------------------------------------------------------- troop carriers 2-4 (real size)

# The three further carriers are drawn directly at real size from the approved model sheet
# (metres: a = along the vehicle from the tail, l = across from the centre line, h = height),
# not stretched from crew_van: 0.6 u per metre in every direction (VEHICLE_SIZE = metres * 0.6).
# Each keeps today's part names (red, white, hivis, glass, ...) so unit_kit.gd paints it alike,
# the driver's helmet in its first window and the crew's helmets (<model>_crew) in its second.
CR_U = 0.6
CR_BUMPER = 0.2   # front bumper depth: the body ends this far short of the overall length
CR_HELMET_OUT = 0.05  # a helmet stands this far (u) out of the window
# Game code puts the light bar on a model with D.vehicle_point() of crew_van's lamp boxes
# (Beacons.LAMPS["crew_van"]); drawn at real size, each carrier maps them through a fit
# [sx, sy, sz, dz] instead (D.VEHICLE_STRETCH): lamps on its own light bar, z of the rear axle.
CR_BASE_LAMPS = ((-0.34, 1.16, -0.65), (-0.03, 1.22, -0.55), (0.03, 1.16, -0.65), (0.34, 1.22, -0.55))
CR_BASE_AXLE = 0.62  # D.VEHICLE_REAR_AXLE of the carriers: the base drawing's rear axle z
CARRIER_FIT = {}     # model -> fit, printed as VEHICLE_STRETCH lines


class MetreDraw:
    """Metre-based drawing helpers over a Builder for a vehicle `length` m long (nose at
    -VEHICLE_NOSE, as in sized())."""

    def __init__(self, b, length):
        self.b = b
        self.length = length

    def z(self, a):
        return -VEHICLE_NOSE + (self.length - a) * CR_U

    def box(self, part, a0, a1, l0, l1, h0, h1, rx=0.0):
        l0, l1 = sorted((l0, l1))
        self.b.box(part, l0 * CR_U, l1 * CR_U, h0 * CR_U, h1 * CR_U, self.z(a1), self.z(a0), rx=rx)

    def sides(self, part, a0, a1, l0, l1, h0, h1):
        """The same box on both sides of the centre line (l0, l1 measured outwards)."""
        for s in (-1, 1):
            self.box(part, a0, a1, s * l0, s * l1, h0, h1)

    def cyl(self, part, a, l, h, r, length, axis, segs=16, r2=None):
        ln = length * CR_U
        self.b.cyl(part, (l * CR_U, h * CR_U, self.z(a)), r * CR_U, ln, axis, segs,
                   r2=None if r2 is None else r2 * CR_U)

    def tilt(self, part, a, h, l, length, thick, rx):
        """Flat slab across the vehicle (half width l), `length` m tall, tilted by rx degrees."""
        self.b.box(part, -l * CR_U, l * CR_U, (h - length / 2) * CR_U, (h + length / 2) * CR_U,
                   self.z(a) - thick * CR_U / 2, self.z(a) + thick * CR_U / 2, rx=rx)

    def prism_x(self, part, pts_ah, l0, l1):
        """Side profile (a, h) metres extruded across the vehicle from l0 to l1 (convex)."""
        b = self.b
        ring = [[b.bm.verts.new(bl((l * CR_U, h * CR_U, self.z(a)))) for a, h in pts_ah] for l in (l0, l1)]
        n = len(pts_ah)
        faces = [b.bm.faces.new(ring[0]), b.bm.faces.new(ring[1][::-1])]
        for i in range(n):
            faces.append(b.bm.faces.new((ring[0][i], ring[0][(i + 1) % n], ring[1][(i + 1) % n], ring[1][i])))
        bmesh.ops.recalc_face_normals(b.bm, faces=faces)
        b._tag(ring[0] + ring[1], part)

    def prism_y(self, part, pts_la, h0, h1):
        """Plan outline (l, a) metres extruded upward from h0 to h1 (convex)."""
        b = self.b
        ring = [[b.bm.verts.new(bl((l * CR_U, h * CR_U, self.z(a)))) for l, a in pts_la] for h in (h0, h1)]
        n = len(pts_la)
        faces = [b.bm.faces.new(ring[0]), b.bm.faces.new(ring[1][::-1])]
        for i in range(n):
            faces.append(b.bm.faces.new((ring[0][i], ring[0][(i + 1) % n], ring[1][(i + 1) % n], ring[1][i])))
        bmesh.ops.recalc_face_normals(b.bm, faces=faces)
        b._tag(ring[0] + ring[1], part)

    def prism_z(self, part, pts_lh, a0, a1):
        """Cross section (l, h) metres extruded along the vehicle from a0 to a1 (convex)."""
        self.b.prism_z(part, [(l * CR_U, h * CR_U) for l, h in pts_lh], self.z(a1), self.z(a0))

    def wheels(self, a, l, r, w):
        """A wheel on each side: tyre of radius r, width w (centre l from the centre line), with a
        dark rim, a chrome cap and a metal hub on the outer face."""
        for s in (-1, 1):
            self.cyl("tire", a, s * l, r, r, w, "x", 20)
            x = l + w / 2
            for k, (part, f) in enumerate((("dark", 0.74), ("chrome", 0.5), ("metal", 0.18))):
                self.b.cyl(part, (s * (x * CR_U + 0.004 * (k + 1)), r * CR_U, self.z(a)), r * f * CR_U, 0.008, "x", 14)
            wheel_studs(self, a, x + 0.012, r, r * 0.33, s, size=0.04)

    def tilt_wipers(self, a, h, half, length, thick, rx):
        """Two parked wiper arms at the foot of the glass drawn by tilt(a, h, half, length, thick, rx)."""
        tilted_wipers(self.b, (half - 0.02) * CR_U, h * CR_U, self.z(a), length / 2 * CR_U, thick / 2 * CR_U, rx)

    def shutter(self, s, a0, a1, h0, h1, l=0.95):
        """Roller-shutter locker door on side s: grey panel, dark ribs, white top rail, handle."""
        self.box("door", a0, a1, s * l, s * (l + 0.02), h0, h1)
        self.box("white", a0 + 0.06, a1 - 0.06, s * (l + 0.02), s * (l + 0.03), h1 - 0.12, h1 - 0.05)
        n = int((h1 - h0 - 0.2) / 0.1)
        for i in range(n):
            y = h0 + 0.1 + 0.1 * i
            self.box("dark", a0 + 0.02, a1 - 0.02, s * (l + 0.02), s * (l + 0.028), y, y + 0.012)
        self.box("dark", a1 - 0.22, a1 - 0.1, s * (l + 0.02), s * (l + 0.04), h0 + 0.12, h0 + 0.18)

    def window(self, s, a0, a1, h0, h1, l):
        """Glass in a dark frame, flush with the body side at l, on side s."""
        self.box("dark", a0 - 0.04, a1 + 0.04, s * (l - 0.004), s * (l + 0.012), h0 - 0.04, h1 + 0.04)
        self.box("glass", a0, a1, s * l, s * (l + 0.02), h0, h1)

    def helmet(self, s, a, h, l, part="helmet"):
        """A firefighter's helmet seen in a window on side s (centre inset from the body side l)."""
        self.b.sphere(part, (s * (l * CR_U - CR_HELMET_OUT), h * CR_U, self.z(a)), 0.1, sy=0.8)


def carrier_fit(length, axle, lamp_a, lamp_h, lamp_l):
    """Fit [sx, sy, sz, dz] of CR_BASE_LAMPS onto a light bar whose front edge is at `lamp_a` m
    from the tail, lamps start `lamp_h` m high and reach `lamp_l` m out, rear axle at `axle` m."""
    md = MetreDraw(None, length)
    z_front, z_axle = md.z(lamp_a), md.z(axle)
    sz = (z_axle - z_front) / (CR_BASE_AXLE - CR_BASE_LAMPS[0][2])
    return (lamp_l * CR_U / CR_BASE_LAMPS[3][0], lamp_h * CR_U / CR_BASE_LAMPS[0][1], sz, z_axle - CR_BASE_AXLE * sz)


def carrier_lamps(b, fit, part="ems"):
    """The two baked lamps of a carrier's light bar: crew_van's lamp boxes through its fit."""
    for k in range(2):
        lo, hi = CR_BASE_LAMPS[k * 2], CR_BASE_LAMPS[k * 2 + 1]
        sx, sy, sz, dz = fit
        b.box(part, lo[0] * sx, hi[0] * sx, lo[1] * sy, hi[1] * sy, lo[2] * sz + dz, hi[2] * sz + dz)


def air_horns(g, a, l, roof, length=0.42, r_back=0.03, r_bell=0.075, lift=0.02):
    """Compressed-air horns (Martinhorn): two chrome trumpets side by side at +-l metres across,
    bells facing forward and ending at `a` metres from the tail, each on a dark bracket standing on
    the roof at height `roof`, the bells `lift` metres clear of it (more to show over a tall light
    bar). `g` is a metre drawing helper (MetreDraw, GtlfDraw or EngineDraw)."""
    h = roof + r_bell + lift
    for s in (-1, 1):
        g.cyl("chrome", a - length / 2, s * l, h, r_bell, length, "z", 12, r2=r_back)
        g.box("dark", a - length * 0.75, a - length * 0.25, s * l - 0.025, s * l + 0.025, roof, h - r_back * 0.5)


def siren_speaker(g, a, roof, width=0.34, height=0.13, depth=0.24):
    """Electronic siren loudspeaker on the roof: a dark box on the centre line, `depth` metres
    long ending at `a`, with its grille facing forward. `g` is a metre drawing helper."""
    g.box("dark", a - depth, a, -width / 2, width / 2, roof, roof + height)
    g.box("metal", a, a + 0.012, -width / 2 + 0.03, width / 2 - 0.03, roof + 0.025, roof + height - 0.025)


def _carrier_crew(coll, name, length, windows_a, h, half):
    """Helmets of the crew (one each side) in the window centred at `windows_a`, height h m;
    half is the body's half width in metres."""
    global STRETCH
    STRETCH = None
    b = Builder(name)
    m = MetreDraw(b, length)
    for s in (-1, 1):
        m.helmet(s, windows_a, h, half)
    return b.finish(coll)


def _carrier_driver(m, a, h, half):
    """The driver's helmet in the first window on the left (driver's side)."""
    m.helmet(-1, a, h, half)


def carrier_4x4(coll, name="carrier_4x4"):
    """Troop carrier MTW 4x4 (off-road) facing -Z, 5.5 x 2.1 x 2.8 m: big tyres under a raised
    red body, five windows a side, winch bumper, snorkel, roof rack with the rescue board, blue
    light bar over the cab. Same part names as crew_van."""
    global STRETCH
    STRETCH = None
    b = Builder(name)
    m = MetreDraw(b, 5.5)
    H = 0.95
    ab, af = 0.12, 5.5 - CR_BUMPER   # body from the rear bumper to the front bumper
    # Chassis, axles (rear 1.0 m, front 4.4 m from the tail) and big tyres.
    m.box("dark", 0.3, 5.0, -0.8, 0.8, 0.7, 1.05)
    for a in (1.0, 4.4):
        m.box("dark", a - 0.1, a + 0.1, -0.95, 0.95, 0.55, 0.7)
        m.wheels(a, 0.86, 0.62, 0.34)
    # Body: tall box behind the cab, cab in front; yellow stripe over a white sill.
    m.box("red", ab, 4.2, -H, H, 1.0, 2.55)
    m.box("red", 4.2, af, -H, H, 1.0, 2.4)
    m.sides("hivis", ab, af, H, H + 0.008, 1.15, 1.29)   # flatter than the door edges, which cut it
    m.sides("white", ab, af, H, H + 0.006, 1.0, 1.08)
    for s in (-1, 1):
        for a0, a1 in ((0.3, 1.2), (1.35, 2.25), (2.4, 3.3), (3.45, 4.1), (4.3, 5.2)):
            m.window(s, a0, a1, 1.75, 2.35 if a0 < 4.0 else 2.38, H)
        m.box("dark", 4.2, 4.25, s * H, s * (H + 0.02), 1.0, 2.4)     # cab / body seam
        m.box("dark", 3.33, 3.37, s * H, s * (H + 0.02), 1.0, 2.4)    # door edge
        m.box("chrome", 4.0, 4.14, s * H, s * (H + 0.03), 1.45, 1.5)  # door handle
        m.box("light", ab - 0.02, ab, s * 0.78, s * 0.93, 1.75, 2.0)  # tail lights
        m.box("reverse", ab - 0.02, ab, s * 0.78, s * 0.93, 1.36, 1.46)
        m.box("lamp", af, af + 0.02, s * 0.72, s * 0.93, 1.1, 1.32)   # headlamps
        # Mirror on a short arm: the outer edge is the 2.1 m overall width.
        m.box("dark", 4.88, 4.98, s * H, s * 1.0, 2.0, 2.05)
        m.box("chrome", 4.85, 5.05, s * 1.0, s * 1.05, 1.85, 2.2)
    # Front: windscreen, grille, bumper with the winch, snorkel up the right pillar.
    m.box("dark", af, af + 0.012, -H + 0.02, H - 0.02, 1.7, 2.37)
    m.box("glass", af + 0.012, af + 0.02, -H + 0.06, H - 0.06, 1.73, 2.33)
    m.box("dark", af + 0.02, af + 0.03, -0.02, 0.02, 1.73, 2.33)
    m.box("dark", af, af + 0.02, -0.6, 0.6, 1.1, 1.55)
    for y in (1.2, 1.32, 1.44):
        m.box("metal", af + 0.02, af + 0.03, -0.55, 0.55, y, y + 0.05)
    m.box("dark", af, 5.45, -1.0, 1.0, 0.8, 1.05)
    m.box("hivis", 5.45, 5.5, -0.2, 0.2, 0.85, 1.0)
    m.cyl("dark", 5.215, 0.985, 1.975, 0.055, 1.55, "y", 10)
    m.box("dark", 5.12, 5.3, 0.93, 1.04, 2.7, 2.8)
    # Rear: dark door gap, yellow band, plate, step bumper.
    m.box("dark", ab - 0.012, ab, -0.02, 0.02, 1.1, 2.45)
    m.box("hivis", ab - 0.012, ab, -H - 0.008, H + 0.008, 1.15, 1.29)   # level with the side stripes
    m.box("white", ab - 0.016, ab - 0.012, -0.2, 0.2, 0.92, 1.12)
    m.box("dark", 0.0, ab, -1.0, 1.0, 0.75, 1.0)
    m.box("metal", 0.0, 0.12, -0.05, 0.05, 0.6, 0.75)
    # Roof: rack with cross bars and the orange rescue board strapped to it, light bar on the cab.
    m.sides("metal", 0.45, 3.95, 0.75, 0.8, 2.55, 2.66)
    for k in range(11):
        a = 0.5 + 0.33 * k
        m.box("metal", a - 0.02, a + 0.02, -0.8, 0.8, 2.6, 2.66)
    m.box("board", 0.7, 3.7, -0.35, 0.35, 2.66, 2.71)
    for a in (1.0, 2.2, 3.4):
        m.box("dark", a - 0.04, a + 0.04, -0.37, 0.37, 2.66, 2.725)
    fit = carrier_fit(5.5, 1.0, 4.95, 2.46, 0.55)
    CARRIER_FIT[name] = fit
    m.box("dark", 4.5, 5.0, -0.6, 0.6, 2.4, 2.46)
    carrier_lamps(b, fit)
    siren_speaker(m, 4.45, 2.4)  # behind the light bar
    _carrier_driver(m, 4.75, 2.05, H)
    # Details: parked wipers, front plate beside the winch, spare wheel and access ladder on the
    # back, side steps, grab handles, aerial, work lamps on the rack, side markers.
    parked_wipers(m, af + 0.02, H - 0.06, 1.76)
    number_plate(m, 5.45, 1, 0.86, w=0.42, hh=0.1, lc=-0.6)
    # Spare wheel kept within the rear bumper's depth, so the 5.5 m length holds.
    m.cyl("tire", ab - 0.06, 0.45, 1.78, 0.38, 0.1, "z", 20)
    m.cyl("dark", ab - 0.112, 0.45, 1.78, 0.26, 0.004, "z", 16)
    m.cyl("chrome", ab - 0.115, 0.45, 1.78, 0.14, 0.004, "z", 14)
    rear_ladder(m, ab, -0.85, -0.55, 1.1, 2.55)
    for s in (-1, 1):
        m.box("dark", 3.4, 4.15, s * H, s * (H + 0.1), 0.88, 0.93)         # side step: within the mirrors' 2.1 m
        grab_handle(m, 4.3, H, 1.5, 2.1, s)
        for a in (0.45, 2.8):
            m.box("amber", a - 0.06, a + 0.06, s * H, s * (H + 0.02), 1.05, 1.1)
        m.box("lamp", 3.95, 4.02, s * 0.4, s * 0.62, 2.62, 2.74)            # work lamps
    antenna(m, 4.6, -0.75, 2.4, length=0.38)  # up to the snorkel's 2.8 m
    return b.finish(coll)


def carrier_4x4_crew(coll):
    """The off-road carrier's crew: a helmet each side in its second window."""
    return _carrier_crew(coll, "carrier_4x4_crew", 5.5, 3.775, 2.05, 0.95)


def carrier_mzf(coll, name="carrier_mzf"):
    """Troop carrier MZF (pickup) facing -Z, 5.2 x 2.0 x 2.3 m: double cab, covered back with
    roller-shutter lockers each side, blue light bar on the cab roof. Same part names as crew_van."""
    global STRETCH
    STRETCH = None
    b = Builder(name)
    m = MetreDraw(b, 5.2)
    H = 0.95
    ab, af = 0.12, 5.2 - CR_BUMPER
    m.box("dark", 0.3, 4.8, -0.8, 0.8, 0.55, 0.85)
    for a in (1.0, 4.0):
        m.box("dark", a - 0.1, a + 0.1, -0.9, 0.9, 0.42, 0.55)
        m.wheels(a, 0.83, 0.5, 0.3)
    # Body: canopy and double cab with the sloped windscreen, then the bonnet.
    m.prism_x("red", [(ab, 0.85), (ab, 2.1), (3.7, 2.1), (4.25, 1.45), (4.25, 0.85)], -H, H)
    m.box("red", 4.25, af, -H, H, 0.85, 1.45)
    m.box("white", ab, 2.5, -H + 0.03, H - 0.03, 2.1, 2.2)   # hard top over the back
    m.sides("hivis", ab, af, H, H + 0.008, 1.0, 1.1)   # flatter than the door edges, which cut it
    for s in (-1, 1):
        m.shutter(s, 0.2, 1.25, 1.2, 1.95, H)
        m.shutter(s, 1.35, 2.4, 1.2, 1.95, H)
        m.window(s, 2.6, 3.4, 1.5, 2.0, H)                                           # rear door
        m.prism_x("glass", [(3.55, 2.0), (3.55, 1.5), (4.1, 1.5), (3.85, 2.0)], s * H, s * (H + 0.02))
        m.box("dark", 2.48, 2.52, s * H, s * (H + 0.02), 0.85, 2.1)                  # door edges
        m.box("dark", 3.45, 3.49, s * H, s * (H + 0.02), 0.85, 2.1)
        m.box("metal", 2.95, 3.25, s * H, s * (H + 0.03), 1.3, 1.35)                 # handle
        m.box("light", ab - 0.02, ab, s * 0.75, s * 0.9, 1.7, 1.92)                  # tail lights
        m.box("reverse", ab - 0.02, ab, s * 0.75, s * 0.9, 1.6, 1.68)
        m.box("lamp", af, af + 0.02, s * 0.7, s * 0.9, 1.05, 1.25)                   # headlamps
        m.box("dark", 3.9, 4.0, s * H, s * 0.98, 1.8, 1.85)                          # mirror: 2.0 m overall
        m.box("chrome", 3.85, 4.05, s * 0.97, s * 1.0, 1.65, 1.95)
    # Windscreen on the slope, grille, front bumper with number plate.
    m.tilt("dark", 3.975, 1.775, H - 0.02, 0.85, 0.05, 40.2)   # leaning back: its top toward the tail
    m.tilt("glass", 3.985, 1.78, H - 0.07, 0.76, 0.06, 40.2)
    m.box("dark", af, af + 0.015, -0.55, 0.55, 0.95, 1.3)
    m.box("white", af, af + CR_BUMPER, -1.0, 1.0, 0.6, 0.85)
    m.box("dark", af + 0.05, af + CR_BUMPER, -0.3, 0.3, 0.65, 0.8)
    # Rear: shutter panel, yellow band, bumper.
    m.box("door", ab - 0.012, ab, -0.85, 0.85, 1.12, 2.0)
    for i in range(1, 9):
        m.box("dark", ab - 0.016, ab - 0.012, -0.83, 0.83, 1.12 + 0.1 * i, 1.132 + 0.1 * i)
    m.box("hivis", ab - 0.016, ab, -H - 0.008, H + 0.008, 1.0, 1.1)   # level with the side stripes
    m.box("white", 0.0, ab, -1.0, 1.0, 0.55, 0.83)
    m.box("white", ab - 0.02, ab, -0.25, 0.25, 0.6, 0.78)
    # Light bar on the cab roof.
    fit = carrier_fit(5.2, 1.0, 3.45, 2.19, 0.45)
    CARRIER_FIT[name] = fit
    m.box("dark", 2.95, 3.5, -0.5, 0.5, 2.1, 2.19)
    carrier_lamps(b, fit)
    siren_speaker(m, 2.9, 2.1, height=0.09)  # behind the light bar, on the cab roof
    _carrier_driver(m, 3.8, 1.78, H)
    # Details: parked wipers, front plate, fog lamps, door handles, side steps, roof rails on the
    # hard top, tow hitch, aerial.
    m.tilt_wipers(3.985, 1.78, H - 0.07, 0.76, 0.06, 40.2)
    number_plate(m, af + CR_BUMPER, 1, 0.66)
    for s in (-1, 1):
        m.box("lamp", af + CR_BUMPER, af + CR_BUMPER + 0.01, s * 0.68, s * 0.84, 0.67, 0.76)
        m.box("metal", 3.6, 3.8, s * H, s * (H + 0.03), 1.4, 1.44)            # front door handle
        m.box("dark", 2.55, 4.1, s * H, s * (H + 0.05), 0.78, 0.83)          # side step: within the mirrors' 2.0 m
        m.box("metal", 0.3, 2.3, s * 0.8, s * 0.84, 2.2, 2.26)               # roof rails
        for a in (0.35, 2.25):
            m.box("dark", a - 0.03, a + 0.03, s * 0.79, s * 0.85, 2.2, 2.25)
    m.box("dark", 0.0, 0.1, -0.05, 0.05, 0.47, 0.55)                         # tow hitch under the bumper
    m.cyl("metal", 0.05, 0.0, 0.5, 0.045, 0.08, "y", 10)
    antenna(m, 2.65, 0.75, 2.1, length=0.19)  # within the 2.3 m height
    return b.finish(coll)


def carrier_mzf_crew(coll):
    """The pickup's crew: a helmet each side in its rear door window."""
    return _carrier_crew(coll, "carrier_mzf_crew", 5.2, 3.0, 1.78, 0.95)


def carrier_mtf(coll, name="carrier_mtf"):
    """Troop carrier MTF (1960s oldtimer bus) facing -Z, 5.8 x 2.1 x 2.6 m: red lower body, white
    upper with a row of windows, rounded roof, round headlamps, chrome bumpers and one blue dome.
    Same part names as crew_van."""
    global STRETCH
    STRETCH = None
    b = Builder(name)
    m = MetreDraw(b, 5.8)
    H = 0.97
    ab, af = 0.12, 5.8 - CR_BUMPER
    m.box("dark", 0.3, 5.4, -0.85, 0.85, 0.55, 0.85)
    for a in (1.1, 4.4):
        m.box("dark", a - 0.1, a + 0.1, -0.95, 0.95, 0.4, 0.55)
        m.wheels(a, 0.88, 0.45, 0.3)
    # Lower body (red) and upper body (white), both with chamfered front corners.
    m.prism_y("red", [(-H, ab), (H, ab), (H, 5.0), (0.75, af), (-0.75, af), (-H, 5.0)], 0.85, 1.7)
    m.prism_y("white", [(-H, ab), (H, ab), (H, 4.9), (0.8, 5.4), (-0.8, 5.4), (-H, 4.9)], 1.7, 2.2)
    m.prism_z("white", [(-H, 2.2), (H, 2.2), (0.86, 2.32), (0.5, 2.4), (-0.5, 2.4), (-0.86, 2.32)], ab, 5.3)
    m.box("door", 0.3, 4.8, -0.2, 0.2, 2.4, 2.45)        # roof vent
    m.sides("white", ab, 5.0, H, H + 0.015, 1.05, 1.15)  # white waist band
    for s in (-1, 1):
        for i in range(5):
            m.window(s, 0.25 + 0.95 * i, 1.0 + 0.95 * i, 1.8, 2.15, H)
        m.box("door", 0.2, 1.4, s * H, s * (H + 0.02), 1.1, 1.6)    # luggage hatch
        m.box("dark", 4.86, 4.9, s * H, s * (H + 0.014), 0.9, 2.15)  # door edge
        m.box("light", ab - 0.02, ab, s * 0.78, s * 0.93, 1.1, 1.38)
        m.box("reverse", ab - 0.02, ab, s * 0.78, s * 0.93, 1.0, 1.08)
        m.box("dark", 1.0, 2.2, s * H, s * (H + 0.012), 0.75, 0.85)  # red/dark trim under the sill
        m.box("dark", 3.5, 4.7, s * H, s * (H + 0.012), 0.75, 0.85)
        m.box("chrome", 5.0, 5.15, s * H, s * (H + 0.05), 1.0, 1.05)  # side flash
    # Front: split windscreen, round headlamps in chrome rings, radiator grille, chrome bumper.
    m.box("dark", 5.4, 5.412, -0.78, 0.78, 1.74, 2.16)
    for s in (-1, 1):
        m.box("glass", 5.412, 5.425, s * 0.04, s * 0.76, 1.78, 2.12)
        m.cyl("chrome", af, s * 0.6, 1.2, 0.2, 0.02, "z", 16)
        m.cyl("lamp", af + 0.012, s * 0.6, 1.2, 0.16, 0.02, "z", 16)
    m.box("dark", af, af + 0.02, -0.3, 0.3, 1.0, 1.4)
    for y in (1.08, 1.2, 1.32):
        m.box("chrome", af + 0.02, af + 0.03, -0.27, 0.27, y, y + 0.03)
    m.box("chrome", af, 5.8, -0.98, 0.98, 0.5, 0.85)
    # Rear window and rear bumper.
    m.box("dark", ab - 0.012, ab, -0.75, 0.75, 1.74, 2.2)
    m.box("glass", ab - 0.02, ab - 0.012, -0.7, 0.7, 1.78, 2.15)
    m.box("chrome", 0.0, ab, -0.98, 0.98, 0.5, 0.85)
    # One blue beacon on the roof over the cab: chrome foot, blue glass and a chrome cap (the fit
    # only places the rear axle; Beacons.DOMES lays the turning lamp over the glass), and the
    # compressed-air horns on the roof beside it, bells facing forward.
    fit = carrier_fit(5.8, 1.1, 5.25, 2.4, 0.2)
    CARRIER_FIT[name] = fit
    m.cyl("chrome", 5.085, 0.0, 2.42, 0.16, 0.04, "y", 20)   # same size as the LF 8/6's beacons
    m.cyl("ems", 5.085, 0.0, 2.56, 0.15, 0.24, "y", 20, r2=0.14)
    m.cyl("chrome", 5.085, 0.0, 2.695, 0.13, 0.03, "y", 20)
    air_horns(m, 5.3, 0.4, 2.4, length=0.36, r_back=0.025, r_bell=0.055)
    _carrier_driver(m, 4.425, 1.98, H)
    # Details: mirrors on long arms, parked wipers, blank plates, door handles, chrome roof rack,
    # bullet indicators at the front corners.
    for s in (-1, 1):
        m.box("dark", 5.3, 5.36, s * H, s * 1.06, 1.95, 1.99)                # mirror arm
        m.box("chrome", 5.24, 5.32, s * 1.03, s * 1.07, 1.75, 2.05)          # mirror
        m.box("chrome", 4.65, 4.8, s * H, s * (H + 0.03), 1.45, 1.5)         # door handle
        m.cyl("amber", af - 0.05, s * 0.86, 1.5, 0.05, 0.1, "z", 10)         # bullet indicator
        m.box("chrome", 0.6, 4.6, s * 0.6, s * 0.63, 2.44, 2.48)             # roof rack rail
        for a in (0.65, 1.95, 3.25, 4.55):
            m.box("chrome", a - 0.02, a + 0.02, s * 0.6, s * 0.63, 2.36, 2.44)
    for a in (1.3, 2.6, 3.9):
        m.box("chrome", a - 0.02, a + 0.02, -0.6, 0.6, 2.44, 2.47)
    parked_wipers(m, 5.425, 0.76, 1.8)
    number_plate(m, 5.8, 1, 0.6)
    number_plate(m, ab, -1, 0.9)
    return b.finish(coll)


def carrier_mtf_crew(coll):
    """The bus's crew: a helmet each side in its second window from the front."""
    return _carrier_crew(coll, "carrier_mtf_crew", 5.8, 3.475, 1.98, 0.97)


# Station bays at real scale (1 u = 1.67 m; the same numbers as D.BAY_* in game_data.gd):
# the lot is 4 tiles deep (x -4..4) and one tile wide. The shut door stands at x = 3.75
# (BAY_X1 - 0.1), the back wall's inner face at x = -3.88: 7.6 u inside, room for the
# longest vehicle (6.3 u). Door opening 1.8 u wide (posts POST thick each side) and BAY_H
# high: a rolled-up door (5 % of its height) leaves 2.4 u clear.
BAY_X0, BAY_X1 = -4.0, 3.85
BAY_H = 2.55     # door opening height
BAY_TOP = 3.1    # flat roof of a single-storey bay
HOSPITAL_TOP = 6.7  # hospital roof: ground floor (BAY_TOP) and two ward storeys of 1.8 u (D.HOSPITAL_TOP)
HOSPITAL_PAD = (0.0, -2.0)  # helipad centre on the roof, x and z from the lot centre (D.HOSPITAL_PAD)
HOSPITAL_LIFT_Z = 0.0  # the lift house covers the roof from here to the back (+Z) wall: half of it
OFFICE_TOP = BAY_TOP + 1.8  # one 3 m storey over the bays
POST = 0.1       # door post thickness at each side of a bay
DOOR_HALF = 0.92  # half the width of a door panel (it overlaps the posts a little)
# The offices are drawn to the earlier, smaller measures (bay roof DRAW_BAY_TOP, office
# roof DRAW_OFFICE_TOP, over a 4 deep lot centred on the origin); office_fit() then moves
# the drawing to the front half of the deep bays and stretches its storey to 1.8.
DRAW_BAY_TOP, DRAW_OFFICE_TOP = 1.75, 2.65


def _office_y(y):
    if y <= DRAW_BAY_TOP:
        return y + BAY_TOP - DRAW_BAY_TOP
    if y <= DRAW_OFFICE_TOP:
        return BAY_TOP + (y - DRAW_BAY_TOP) * (OFFICE_TOP - BAY_TOP) / (DRAW_OFFICE_TOP - DRAW_BAY_TOP)
    return y + OFFICE_TOP - DRAW_OFFICE_TOP


def office_fit(b, before, stretch=True):
    """Move everything drawn since b.mark() 2 u towards the door (+X), so the office stands
    on the front half of the bays, and (stretch) map the drawn storey onto the real one:
    trim below and roofs above keep their size, the storey between is stretched."""
    b.transform_since(before, lambda g: (g[0] + 2.0, _office_y(g[1]) if stretch else g[1], g[2]))


def station_bay(coll):
    """One fire station bay, 8 deep (X) by 2 wide (Z), centred on the origin. The door
    opening faces +X; the roller door is a separate model (roller_door). No side walls of
    its own (bay_walls). Single storey: the office (station_office) and the hose tower
    (station_tower) stand on top of some bays."""
    b = Builder("station_bay")
    x0, x1, z0, z1 = BAY_X0, BAY_X1, -1.0, 1.0
    b.box("concrete", BAY_X0, 4.0, 0.0, 0.02, z0, z1)                  # floor and apron edge
    for k in range(5):  # yellow guide line out of the bay
        b.box("hivis", 2.4 + k * 0.3, 2.55 + k * 0.3, 0.02, 0.025, -0.03, 0.03)
    b.box("hivis", x0 + 0.5, x0 + 0.56, 0.02, 0.025, -0.5, 0.5)       # wheel stop line at the back
    b.box("brick", x0, x0 + 0.12, 0.0, BAY_TOP, z0, z1)                  # back wall
    # No side walls: the station puts a bay_wall where a bay has no built neighbour and a
    # bay_column where two built bays meet (one open hall, not single garages).
    b.box("dark", x0 + 0.12, x0 + 0.13, 0.02, BAY_H, z0, z1)            # dark back of the bay
    b.box("dark", x0 + 0.12, x1 - 0.2, BAY_H - 0.01, BAY_H, z0, z1)     # ceiling
    # Front: pillars at the sides, white header band with the door box and a lamp.
    for zc in (z0 + POST / 2, z1 - POST / 2):
        b.box("white", x1 - 0.14, x1 + 0.02, 0.0, BAY_H + 0.05, zc - POST / 2, zc + POST / 2)
    b.box("white", x1 - 0.1, x1 + 0.03, BAY_H, BAY_TOP, z0, z1)
    b.box("metal", x1 - 0.24, x1 - 0.1, BAY_H - 0.14, BAY_H + 0.02, z0 + 0.12, z1 - 0.12)  # roller box
    b.box("lamp", x1 + 0.03, x1 + 0.06, BAY_H + 0.06, BAY_H + 0.14, -0.25, 0.25)
    # Flat roof with parapet front and back (the sides are shared with the next bay).
    b.box("roofing", x0, x1, BAY_TOP, BAY_TOP + 0.04, z0, z1)
    b.box("white", x0, x0 + 0.08, BAY_TOP, BAY_TOP + 0.14, z0, z1)
    b.box("white", x1 - 0.08, x1, BAY_TOP, BAY_TOP + 0.14, z0, z1)
    for zc in (z0, z1):
        b.box("white", x0, x1, BAY_TOP, BAY_TOP + 0.14, zc - 0.04, zc + 0.04)
    # Bollards either side of the apron, in front of the door posts.
    for zc in (z0 + 0.07, z1 - 0.07):
        b.cyl("hivis", (3.95, 0.18, zc), 0.05, 0.36, "y", 8)
    return b.finish(coll)


def bay_walls(coll):
    """Side walls and columns between bays, per station style, centred on the line between
    two bays (z = 0), running from the back (BAY_X0) to the front pillars. bay_wall*: a
    full wall where a bay has no built neighbour. bay_column*: where two built bays meet,
    only a ceiling beam (the pier between the doors holds it), so the bays read as one hall."""
    x0, xf = BAY_X0 + 0.005, BAY_X1 - 0.1  # back end just inside the bays' back wall (not in its outer plane)
    tw = 0.04
    out = []
    for (name, part) in (("bay_wall", "brick"), ("bay_wall_old", "brick_old"), ("bay_wall_village", "planks"),
                         ("bay_wall_modern", "panel")):
        b = Builder(name)
        b.box(part, x0, xf, 0.0, BAY_TOP, -tw, tw)
        if name == "bay_wall_old":  # the stone band at roof level, on both faces
            for zf in (-tw - 0.015, tw):
                b.box("stone", x0, xf + 0.13, BAY_TOP - 0.1, BAY_TOP - 0.02, zf, zf + 0.015)
        out.append(b.finish(coll))
    # Where two built bays meet: no wall, only a beam under the ceiling from the back wall
    # to the pier between the two doors (that pier is the one column holding it up).
    b = Builder("bay_column")
    b.box("white", x0 + 0.12, xf, BAY_H - 0.12, BAY_H, -0.06, 0.06)
    out.append(b.finish(coll))
    b = Builder("bay_column_old")
    b.box("dark", x0 + 0.12, xf, BAY_H - 0.1, BAY_H, -0.07, 0.07)  # iron girder
    out.append(b.finish(coll))
    b = Builder("bay_column_village")
    b.box("wood", x0 + 0.12, xf, BAY_H - 0.12, BAY_H, -0.07, 0.07)
    out.append(b.finish(coll))
    b = Builder("bay_column_modern")
    b.box("anthracite", x0 + 0.12, xf, BAY_H - 0.1, BAY_H, -0.05, 0.05)
    out.append(b.finish(coll))
    return out


def roller_door(coll):
    """Roller door for one bay: a slatted panel hanging down from the origin (top edge),
    BAY_H tall and 2 * DOOR_HALF wide along Z, thin along X. Rolled up = scaled down in Y."""
    b = Builder("roller_door")
    w = DOOR_HALF
    b.box("door", -0.025, 0.025, -BAY_H, 0.0, -w, w)
    for k in range(1, 18):
        y = -k * BAY_H / 18.0
        b.box("metal", 0.025, 0.032, y - 0.006, y + 0.006, -w, w)
    b.box("red", 0.02, 0.04, -BAY_H, -BAY_H + 0.06, -w, w)         # bottom rail
    for zc in (-0.6, 0.0, 0.6):                                    # small windows in the door
        b.box("glass", 0.026, 0.034, -1.15, -0.95, zc - 0.2, zc + 0.2)
    return b.finish(coll)


def station_office(coll):
    """Upper storey over the front half of two bays (4 deep, 4 wide), standing on the bay
    roofs: the station's office with windows all round, the red sign board facing +X (the
    station's flag flies on the hose tower: scripts/fx/ambient_fx.gd). Drawn to the
    DRAW_* measures, then office_fit()."""
    b = Builder("station_office")
    m = b.mark()
    # A hair wider than the two bays under it: their parapets end inside these walls
    # instead of sharing a face with them (which flickered as a white stripe).
    x0, x1, z0, z1 = -2.03, 1.85, -2.05, 2.05
    y0, y1 = DRAW_BAY_TOP, DRAW_OFFICE_TOP
    b.box("brick", x0, x1, y0, y1, z0, z1)
    for zc in (-1.4, -0.5, 0.5, 1.4):
        b.box("glass", x1 - 0.01, x1 + 0.01, y0 + 0.3, y0 + 0.62, zc - 0.28, zc + 0.28)
    for xc in (-1.3, -0.4, 0.5, 1.3):
        b.box("glass", xc - 0.25, xc + 0.25, y0 + 0.3, y0 + 0.62, z1 - 0.01, z1 + 0.01)
        b.box("glass", xc - 0.25, xc + 0.25, y0 + 0.3, y0 + 0.62, z0 - 0.01, z0 + 0.01)
    b.box("red", x1 - 0.02, x1 + 0.06, y0 - 0.08, y0 + 0.2, -1.2, 1.2)    # sign board
    b.box("white", x1 + 0.06, x1 + 0.07, y0 - 0.02, y0 + 0.14, -1.0, 1.0)
    b.box("roofing", x0, x1, y1, y1 + 0.04, z0, z1)
    for (a0, a1, c0, c1) in ((x0, x1, z0, z0 + 0.08), (x0, x1, z1 - 0.08, z1), (x0, x0 + 0.08, z0, z1), (x1 - 0.08, x1, z0, z1)):
        b.box("white", a0, a1, y1, y1 + 0.14, c0, c1)
    b.box("metal", -0.6, -0.1, y1 + 0.04, y1 + 0.3, 0.6, 1.1)  # AC unit
    office_fit(b, m)
    return b.finish(coll)


def station_tower(coll):
    """Hose-drying tower, 1 x 1, centred on the origin, rising from the bay roof through the
    office, with a siren on top."""
    b = Builder("station_tower")
    h = OFFICE_TOP + 1.25
    b.box("brick", -0.5, 0.5, BAY_TOP, h, -0.5, 0.5)
    b.box("white", -0.53, 0.53, h, h + 0.08, -0.53, 0.53)
    b.box("roofing", -0.5, 0.5, h + 0.08, h + 0.12, -0.5, 0.5)
    for k in range(3):
        y = OFFICE_TOP + 0.2 + k * 0.36
        b.box("glass", 0.49, 0.51, y, y + 0.24, -0.15, 0.15)
        b.box("glass", -0.15, 0.15, y, y + 0.24, 0.49, 0.51)
    b.cyl("metal", (0, h + 0.22, 0), 0.05, 0.2, "y", 8)
    b.cyl("light", (0, h + 0.36, 0), 0.09, 0.1, "y", 10)
    return b.finish(coll)


# ---------------------------------------------------------------- station style: Old brick (1905)

def station_bay_old(coll):
    """Old brick bay, same footprint as station_bay (opening to +X): dark brick, stone base
    course and cornice, a segmental stone arch over the door, a flat roof behind a brick
    parapet with stone coping. The doors are two barn_wing models on hinges."""
    b = Builder("station_bay_old")
    x0, x1, z0, z1 = BAY_X0, BAY_X1, -1.0, 1.0
    b.box("concrete", BAY_X0, 4.0, 0.0, 0.02, z0, z1)
    b.box("hivis", x0 + 0.5, x0 + 0.56, 0.02, 0.025, -0.5, 0.5)
    b.box("brick_old", x0, x0 + 0.12, 0.0, BAY_TOP, z0, z1)
    b.box("dark", x0 + 0.12, x0 + 0.13, 0.02, BAY_H, z0, z1)  # side walls: bay_wall_old
    b.box("dark", x0 + 0.12, x1 - 0.2, BAY_H - 0.01, BAY_H, z0, z1)
    # Front: brick pillars with a stone base, brick header, stone arch over the door.
    for zc in (z0 + POST / 2, z1 - POST / 2):
        b.box("brick_old", x1 - 0.14, x1 + 0.03, 0.0, BAY_TOP, zc - POST / 2, zc + POST / 2)
        b.box("stone", x1 - 0.15, x1 + 0.05, 0.0, 0.3, zc - POST / 2 - 0.02, zc + POST / 2 + 0.02)
    b.box("brick_old", x1 - 0.12, x1 + 0.03, BAY_H, BAY_TOP, z0, z1)
    # Segmental arch: stone voussoirs side by side along a flat arc, centre 0.17 higher.
    r = 2.0
    n = 23
    span = math.asin(0.9 / r)
    wd = 1.8 / n
    for k in range(n):
        zc = -0.9 + wd * (k + 0.5)
        yc = BAY_H + 0.02 + math.sqrt(r * r - zc * zc) - r * math.cos(span)
        b.box("stone", x1 - 0.02, x1 + 0.05, yc - 0.05, yc + 0.07, zc - wd / 2, zc + wd / 2)
    b.box("stone", x1 - 0.02, x1 + 0.06, BAY_H + 0.1, BAY_H + 0.2, -0.08, 0.08)  # keystone
    b.box("lamp", x1 + 0.03, x1 + 0.07, BAY_TOP - 0.12, BAY_TOP - 0.04, -0.12, 0.12)
    # A stone band all round at roof level (front header, back and both sides), like the
    # office's band above: one line round the whole building.
    # (the side walls, bay_wall_old, carry it along the sides)
    b.box("stone", x0 - 0.015, x0, BAY_TOP - 0.1, BAY_TOP - 0.02, z0, z1)
    b.box("stone", x1 + 0.03, x1 + 0.045, BAY_TOP - 0.1, BAY_TOP - 0.02, z0, z1)
    # Roof behind a parapet with stone coping.
    b.box("roofing", x0, x1, BAY_TOP, BAY_TOP + 0.04, z0, z1)
    b.box("brick_old", x1 - 0.1, x1 + 0.03, BAY_TOP, BAY_TOP + 0.2, z0, z1)
    b.box("stone", x1 - 0.12, x1 + 0.05, BAY_TOP + 0.2, BAY_TOP + 0.25, z0, z1)
    b.box("brick_old", x0, x0 + 0.1, BAY_TOP, BAY_TOP + 0.2, z0, z1)
    b.box("stone", x0 - 0.02, x0 + 0.12, BAY_TOP + 0.2, BAY_TOP + 0.25, z0, z1)
    for zc in (z0, z1):
        b.box("brick_old", x0, x1, BAY_TOP, BAY_TOP + 0.2, zc - 0.04, zc + 0.04)
    # No bollards: the door wings swing out over the apron's edge.
    return b.finish(coll)


def barn_wing(coll, name="barn_wing", board="wood"):
    """One hinged bay door wing: hinge along the origin's Y axis, the wing half the door
    opening (0.9) along +Z and BAY_H tall, thin along X. Shut = flat in the door plane; the
    game swings it out (+X) about Y. Vertical planks, a white X brace and a black handle."""
    b = Builder(name)
    w = 0.9
    b.box(board, -0.025, 0.025, 0.0, BAY_H, 0.0, w)
    ln = math.hypot(w - 0.06, BAY_H - 0.36)
    ang = math.degrees(math.atan2(BAY_H - 0.36, w - 0.06))
    # The same on both faces: the right wing is the left one turned round (180 degrees).
    for f in (1, -1):
        def fx(a, c):
            return (min(f * a, f * c), max(f * a, f * c))
        for k in range(1, 6):
            z = w * k / 6
            b.box("dark", *fx(0.025, 0.03), 0.02, BAY_H - 0.02, z - 0.006, z + 0.006)
        for (y0, y1) in ((0.08, 0.18), (BAY_H - 0.18, BAY_H - 0.08)):
            b.box("white", *fx(0.026, 0.05), y0, y1, 0.02, w - 0.02)
        for sgn in (1, -1):
            b.box("white", *fx(0.03, 0.05), BAY_H / 2 - 0.04, BAY_H / 2 + 0.04, w / 2 - ln / 2, w / 2 + ln / 2, rx=sgn * ang)
        b.box("dark", *fx(0.05, 0.09), BAY_H * 0.45, BAY_H * 0.55, w - 0.12, w - 0.08)
        for y in (0.35, BAY_H - 0.35):  # hinge straps
            b.box("dark", *fx(0.026, 0.045), y - 0.03, y + 0.03, 0.0, 0.3)
    return b.finish(coll)


def station_office_old(coll):
    """Old brick upper storey over two bays (4 x 4 m, on the bay roofs): arched windows all
    round, a stone band and cornice, a gabled slate roof running along Z (gable ends
    facing the neighbours), a stone plaque "1905" over the front."""
    b = Builder("station_office_old")
    m = b.mark()
    x0, x1, z0, z1 = -2.05, 1.85, -2.07, 2.07  # covers the bays' parapets (see station_office)
    y0, y1 = DRAW_BAY_TOP, DRAW_OFFICE_TOP
    b.box("brick_old", x0, x1, y0, y1, z0, z1)
    b.box("stone", x0 - 0.02, x1 + 0.02, y0, y0 + 0.08, z0 - 0.02, z1 + 0.02)
    b.box("stone", x0 - 0.04, x1 + 0.04, y1 - 0.08, y1, z0 - 0.04, z1 + 0.04)
    def arch_window(face, c):
        h0, h1, hw = y0 + 0.22, y0 + 0.58, 0.18
        if face == "x":
            # Stone surround (flat against the wall), the glass a little proud of it.
            b.box("stone", x1, x1 + 0.012, h0 - 0.03, h1, c - hw - 0.035, c + hw + 0.035)
            b.cyl("stone", (x1 + 0.006, h1, c), hw + 0.035, 0.012, "x", 12)
            b.box("glass", x1 + 0.012, x1 + 0.024, h0, h1, c - hw, c + hw)
            b.cyl("glass", (x1 + 0.018, h1, c), hw, 0.012, "x", 12)
            b.box("stone", x1, x1 + 0.06, h0 - 0.05, h0, c - hw - 0.05, c + hw + 0.05)
        else:
            for zf in (z0, z1):
                b.box("glass", c - hw, c + hw, h0, h1, zf - 0.01, zf + 0.01)
                b.cyl("glass", (c, h1, zf), hw, 0.02, "z", 12)
    for zc in (-1.4, -0.5, 0.5, 1.4):
        arch_window("x", zc)
    for xc in (-1.3, -0.4, 0.5, 1.3):
        arch_window("z", xc)
    # Gabled roof along Z: two slopes meeting at a ridge over x = -0.07.
    xm, rise = (x0 + x1) / 2, 0.9
    half = (x1 - x0) / 2 + 0.12
    slope = math.degrees(math.atan2(rise, half))
    ln = math.hypot(half, rise)
    for sgn in (1, -1):
        cx = xm + sgn * half / 2
        b.box("roofing", cx - ln / 2, cx + ln / 2, y1 + rise / 2 - 0.03, y1 + rise / 2 + 0.03, z0 - 0.1, z1 + 0.1, rz=-sgn * slope)
    # Gable ends: brick triangles (stacked boxes) at both Z ends.
    steps = 16
    for k in range(steps):
        hgt = rise * (k + 0.5) / steps
        wdt = half * (1 - (k + 0.5) / steps)
        for zf in (z0, z1):
            b.box("brick_old", xm - wdt, xm + wdt, y1 + rise * k / steps, y1 + rise * (k + 1) / steps, zf - 0.04, zf + 0.04)
    b.box("stone", x1 - 0.02, x1 + 0.08, y1 - 0.02, y1 + 0.2, -0.45, 0.45)  # plaque "1905"
    for k, zc in enumerate((-0.27, -0.09, 0.09, 0.27)):
        b.box("dark", x1 + 0.08, x1 + 0.09, y1 + 0.03, y1 + 0.15, zc - 0.05, zc + 0.05)
    b.box("brick_old", -0.6, -0.3, y1 + 0.3, y1 + 1.05, 1.2, 1.5)  # chimney
    b.box("stone", -0.64, -0.26, y1 + 1.05, y1 + 1.1, 1.16, 1.54)
    office_fit(b, m)
    return b.finish(coll)


def station_tower_old(coll):
    """Old brick hose-drying tower, 1 x 1 like station_tower but taller: stone corners,
    narrow arched slits, a clock face on the front (+X) and the side, a pointed slate spire
    with a gold ball on top (the flag pole goes there). Siren lamp under the spire."""
    b = Builder("station_tower_old")
    h = OFFICE_TOP + 2.05
    b.box("brick_old", -0.5, 0.5, BAY_TOP, h, -0.5, 0.5)
    for (xc, zc) in ((-0.5, -0.5), (0.5, -0.5), (-0.5, 0.5), (0.5, 0.5)):
        for k in range(0, int((h - BAY_TOP) / 0.4)):
            y = BAY_TOP + k * 0.4
            b.box("stone", xc - 0.06, xc + 0.06, y, y + 0.2, zc - 0.06, zc + 0.06)
    b.box("stone", -0.56, 0.56, h, h + 0.1, -0.56, 0.56)
    for k in range(3):
        y = OFFICE_TOP + 0.1 + k * 0.42
        b.box("glass", 0.49, 0.51, y, y + 0.22, -0.07, 0.07)
        b.cyl("glass", (0.5, y + 0.22, 0), 0.07, 0.02, "x", 8)
    for (axis, c) in (("x", (0.51, h - 0.45, 0.0)), ("z", (0.0, h - 0.45, 0.51))):
        b.cyl("white", c, 0.26, 0.03, axis, 16)
        b.cyl("dark", c, 0.29, 0.02, axis, 16)
        if axis == "x":
            b.box("dark", 0.53, 0.545, h - 0.45, h - 0.29, -0.012, 0.012)
            b.box("dark", 0.53, 0.545, h - 0.462, h - 0.438, -0.012, 0.13)
        else:
            b.box("dark", -0.012, 0.012, h - 0.45, h - 0.29, 0.53, 0.545)
            b.box("dark", -0.012, 0.13, h - 0.462, h - 0.438, 0.53, 0.545)
    b.cyl("light", (0, h + 0.18, 0), 0.08, 0.14, "y", 10)
    b.pyramid("roofing", (0, h + 0.1 + 0.75, 0), 0.76, 1.5)
    b.sphere("gear", (0, h + 1.65, 0), 0.07)
    return b.finish(coll)


# ---------------------------------------------------------------- station style: Village

def _gable_roof_x(b, x0, x1, zc, half, y, rise, part="roof_red", gable="planks", gx=None, steps=12):
    """Steep roof with its ridge along X (gable ends facing front and back): two slopes over
    zc +- half from eave height y up to y + rise, and stacked gable triangles at gx."""
    slope = math.degrees(math.atan2(rise, half))
    ln = math.hypot(half, rise)
    for sgn in (1, -1):
        cz = zc + sgn * half / 2
        b.box(part, x0, x1, y + rise / 2 - 0.035, y + rise / 2 + 0.035, cz - ln / 2, cz + ln / 2, rx=sgn * slope)
    b.box("barn_red", x0, x1, y + rise - 0.02, y + rise + 0.07, zc - 0.07, zc + 0.07)  # ridge cap
    for xg in (gx or ()):
        for k in range(steps):
            wdt = half * (1 - (k + 0.5) / steps)
            b.box(gable, xg[0], xg[1], y + rise * k / steps, y + rise * (k + 1) / steps, zc - wdt, zc + wdt)


def station_bay_village(coll):
    """Village bay, same footprint as station_bay (opening to +X): wooden board walls, white
    corner boards and door frame, a lantern over the door, its own small steep red roof
    (ridge front to back) so a bay on its own looks like a little barn. Doors: two
    barn_wing_red models on hinges."""
    b = Builder("station_bay_village")
    x0, x1, z0, z1 = BAY_X0, BAY_X1, -1.0, 1.0
    b.box("concrete", BAY_X0, 4.0, 0.0, 0.02, z0, z1)
    b.box("hivis", x0 + 0.5, x0 + 0.56, 0.02, 0.025, -0.5, 0.5)
    b.box("planks", x0, x0 + 0.12, 0.0, BAY_TOP, z0, z1)
    b.box("dark", x0 + 0.12, x0 + 0.13, 0.02, BAY_H, z0, z1)  # side walls: bay_wall_village
    b.box("dark", x0 + 0.12, x1 - 0.2, BAY_H - 0.01, BAY_H, z0, z1)
    # Front: board posts either side, a board header, white frame round the opening.
    for zc in (z0 + POST / 2, z1 - POST / 2):
        b.box("planks", x1 - 0.14, x1 + 0.02, 0.0, BAY_TOP, zc - POST / 2, zc + POST / 2)
        b.box("white", x1 + 0.02, x1 + 0.035, 0.0, BAY_H + 0.06, zc - POST / 2, zc + POST / 2)
    b.box("planks", x1 - 0.12, x1 + 0.02, BAY_H, BAY_TOP, z0, z1)
    b.box("white", x1 + 0.02, x1 + 0.035, BAY_H, BAY_H + 0.06, z0, z1)
    b.box("white", x1 + 0.02, x1 + 0.035, BAY_TOP - 0.06, BAY_TOP, z0, z1)
    # Lantern on a bracket over the middle of the door.
    b.box("dark", x1 + 0.02, x1 + 0.14, BAY_H + 0.17, BAY_H + 0.19, -0.015, 0.015)
    b.box("lamp", x1 + 0.09, x1 + 0.15, BAY_H + 0.08, BAY_H + 0.17, -0.03, 0.03)
    # Small steep roof, kept behind the front face (an office on top hides it completely).
    _gable_roof_x(b, x0 + 0.02, x1 - 0.04, 0.0, 1.0, BAY_TOP, 0.7,
                  gx=((x1 - 0.1, x1 - 0.04), (x0 + 0.02, x0 + 0.08)), steps=8)
    return b.finish(coll)


def station_office_village(coll):
    """Village upper part over the front half of two bays (4 x 4): a low board wall with
    cross-barred windows, then a steep red barn roof with its gable to the front (+X): a
    hayloft door in the gable, white trim, and a little roof house with the station bell on
    the ridge. Drawn over a 4 deep lot, then moved to the front (office_fit, no stretch)."""
    b = Builder("station_office_village")
    m = b.mark()
    x0, x1, z0, z1 = -2.05, 1.85, -2.07, 2.07
    y0 = BAY_TOP
    yk = y0 + 0.9            # eaves
    rise = 1.9
    b.box("planks", x0, x1, y0, yk, z0, z1)
    b.box("white", x0 - 0.02, x1 + 0.02, y0, y0 + 0.06, z0 - 0.02, z1 + 0.02)
    for (xc, zc) in ((x0, z0), (x0, z1), (x1, z0), (x1, z1)):  # corner boards
        b.box("white", xc - 0.04, xc + 0.04, y0, yk, zc - 0.04, zc + 0.04)
    def window(face, c):
        h0, h1, hw = y0 + 0.2, y0 + 0.72, 0.2
        if face == "x":
            b.box("white", x1, x1 + 0.02, h0 - 0.04, h1 + 0.04, c - hw - 0.04, c + hw + 0.04)
            b.box("glass", x1 + 0.02, x1 + 0.03, h0, h1, c - hw, c + hw)
            b.box("white", x1 + 0.03, x1 + 0.04, h0, h1, c - 0.012, c + 0.012)
            b.box("white", x1 + 0.03, x1 + 0.04, (h0 + h1) / 2 - 0.012, (h0 + h1) / 2 + 0.012, c - hw, c + hw)
        else:
            for (zf, d) in ((z1, 1), (z0, -1)):
                b.box("white", c - hw - 0.04, c + hw + 0.04, h0 - 0.04, h1 + 0.04, *sorted((zf, zf + d * 0.02)))
                b.box("glass", c - hw, c + hw, h0, h1, *sorted((zf + d * 0.02, zf + d * 0.03)))
                b.box("white", c - 0.012, c + 0.012, h0, h1, *sorted((zf + d * 0.03, zf + d * 0.04)))
                b.box("white", c - hw, c + hw, (h0 + h1) / 2 - 0.012, (h0 + h1) / 2 + 0.012, *sorted((zf + d * 0.03, zf + d * 0.04)))
    for zc in (-1.45, 1.45):
        window("x", zc)
    for xc in (-1.1, 0.8):
        window("z", xc)
    half = (z1 - z0) / 2 + 0.15
    _gable_roof_x(b, x0 - 0.15, x1 + 0.2, 0.0, half, yk, rise,
                  gx=((x1 - 0.06, x1), (x0, x0 + 0.06)), steps=18)
    # White barge boards along the front gable's edges.
    slope = math.degrees(math.atan2(rise, half))
    ln = math.hypot(half, rise)
    for sgn in (1, -1):
        cz = sgn * half / 2
        b.box("white", x1 + 0.2, x1 + 0.23, yk + rise / 2 - 0.06, yk + rise / 2 + 0.06, cz - ln / 2, cz + ln / 2, rx=sgn * slope)
    # Hayloft door in the gable: frame, red boards, white X, hoist beam above.
    h0, h1, hw = yk + 0.12, yk + 0.85, 0.32
    b.box("white", x1, x1 + 0.02, h0 - 0.05, h1 + 0.05, -hw - 0.05, hw + 0.05)
    b.box("barn_red", x1 + 0.02, x1 + 0.04, h0, h1, -hw, hw)
    ang = math.degrees(math.atan2(h1 - h0, 2 * hw))
    lnx = math.hypot(h1 - h0, 2 * hw) - 0.04
    for sgn in (1, -1):
        b.box("white", x1 + 0.04, x1 + 0.055, (h0 + h1) / 2 - 0.03, (h0 + h1) / 2 + 0.03, -lnx / 2, lnx / 2, rx=sgn * ang)
    b.box("wood", x1 - 0.1, x1 + 0.45, h1 + 0.12, h1 + 0.22, -0.05, 0.05)
    b.cyl("dark", (x1 + 0.4, h1 + 0.02, 0.0), 0.012, 0.2, "y", 6)
    # Roof house with the bell, on the ridge near the front.
    yr = yk + rise
    bx = 1.0
    b.box("planks", bx - 0.26, bx + 0.26, yr - 0.25, yr + 0.08, -0.26, 0.26)
    for (dx, dz) in ((-1, -1), (-1, 1), (1, -1), (1, 1)):
        b.box("white", bx + dx * 0.22 - 0.035, bx + dx * 0.22 + 0.035, yr + 0.08, yr + 0.6, dz * 0.22 - 0.035, dz * 0.22 + 0.035)
    b.box("white", bx - 0.28, bx + 0.28, yr + 0.08, yr + 0.12, -0.28, 0.28)
    b.cyl("gear", (bx, yr + 0.32, 0.0), 0.13, 0.22, "y", 12, r2=0.06)
    b.sphere("gear", (bx, yr + 0.45, 0.0), 0.04)
    b.box("white", bx - 0.3, bx + 0.3, yr + 0.6, yr + 0.64, -0.3, 0.3)
    b.pyramid("roof_red", (bx, yr + 0.84, 0.0), 0.46, 0.4)
    office_fit(b, m, stretch=False)
    return b.finish(coll)


# ---------------------------------------------------------------- station style: Modern glass

def station_bay_modern(coll):
    """Modern bay, same footprint as station_bay (opening to +X): light grey panels, slim
    dark door posts, a glass band over the door, an LED strip, a flat roof with a red edge.
    The door is glass_door (rolls up like roller_door)."""
    b = Builder("station_bay_modern")
    x0, x1, z0, z1 = BAY_X0, BAY_X1, -1.0, 1.0
    b.box("concrete", BAY_X0, 4.0, 0.0, 0.02, z0, z1)
    for k in range(5):
        b.box("hivis", 2.4 + k * 0.3, 2.55 + k * 0.3, 0.02, 0.025, -0.03, 0.03)
    b.box("hivis", x0 + 0.5, x0 + 0.56, 0.02, 0.025, -0.5, 0.5)
    b.box("panel", x0, x0 + 0.12, 0.0, BAY_TOP, z0, z1)                  # back wall
    b.box("dark", x0 + 0.12, x0 + 0.13, 0.02, BAY_H, z0, z1)
    b.box("white", x0 + 0.12, x1 - 0.2, BAY_H - 0.01, BAY_H, z0, z1)     # light ceiling
    for zc in (z0 + POST / 2, z1 - POST / 2):                            # slim dark posts
        b.box("anthracite", x1 - 0.12, x1 + 0.02, 0.0, BAY_H + 0.05, zc - POST / 2, zc + POST / 2)
    b.box("panel", x1 - 0.1, x1 + 0.03, BAY_H, BAY_TOP, z0, z1)          # header
    b.box("glass_frosted", x1 + 0.03, x1 + 0.04, BAY_H + 0.07, BAY_TOP - 0.06, z0 + 0.06, z1 - 0.06)
    for zc in (-0.5, 0.0, 0.5):
        b.box("anthracite", x1 + 0.035, x1 + 0.05, BAY_H + 0.07, BAY_TOP - 0.06, zc - 0.015, zc + 0.015)
    b.box("anthracite", x1 + 0.03, x1 + 0.05, BAY_H + 0.04, BAY_H + 0.07, z0 + 0.04, z1 - 0.04)
    b.box("anthracite", x1 + 0.03, x1 + 0.05, BAY_TOP - 0.06, BAY_TOP - 0.03, z0 + 0.04, z1 - 0.04)
    b.box("metal", x1 - 0.24, x1 - 0.1, BAY_H - 0.14, BAY_H + 0.02, z0 + 0.12, z1 - 0.12)  # door box
    b.box("lamp", x1 + 0.02, x1 + 0.05, BAY_H + 0.01, BAY_H + 0.035, z0 + 0.15, z1 - 0.15)  # LED strip
    # Flat roof, grey parapets with a red edge on top.
    b.box("roofing", x0, x1, BAY_TOP, BAY_TOP + 0.04, z0, z1)
    b.box("panel", x0, x0 + 0.08, BAY_TOP, BAY_TOP + 0.12, z0, z1)
    b.box("panel", x1 - 0.08, x1, BAY_TOP, BAY_TOP + 0.12, z0, z1)
    for zc in (z0, z1):
        b.box("panel", x0, x1, BAY_TOP, BAY_TOP + 0.12, zc - 0.04, zc + 0.04)
    # Kept inside the parapets' outline: under the office (a hair wider than two bays)
    # the red edge then stays hidden instead of flickering through its walls.
    b.box("red", x0 + 0.005, x0 + 0.09, BAY_TOP + 0.12, BAY_TOP + 0.17, z0 + 0.005, z1 - 0.005)
    b.box("red", x1 - 0.09, x1 - 0.005, BAY_TOP + 0.12, BAY_TOP + 0.17, z0 + 0.005, z1 - 0.005)
    for zc in (z0, z1):
        b.box("red", x0 + 0.005, x1 - 0.005, BAY_TOP + 0.12, BAY_TOP + 0.17, zc - 0.035, zc + 0.035)
    for zc in (z0 + 0.07, z1 - 0.07):                                    # steel bollards
        b.cyl("chrome", (3.95, 0.2, zc), 0.04, 0.4, "y", 10)
        b.cyl("red", (3.95, 0.33, zc), 0.045, 0.05, "y", 10)
    return b.finish(coll)


def glass_door(coll):
    """Glass sectional door for one modern bay: like roller_door it hangs down from the
    origin (top edge), BAY_H tall and 2 * DOOR_HALF wide along Z; five glass rows in dark
    frames."""
    b = Builder("glass_door")
    w = DOOR_HALF
    b.box("glass_blue", -0.015, 0.015, -BAY_H, 0.0, -w, w)
    for k in range(6):
        y = -k * BAY_H / 5.0
        b.box("anthracite", -0.025, 0.025, y - 0.025, y + 0.025, -w, w)
    for zc in (-w + 0.01, -0.3, 0.3, w - 0.01):
        b.box("anthracite", -0.025, 0.025, -BAY_H, 0.0, zc - 0.02, zc + 0.02)
    b.box("red", 0.02, 0.035, -BAY_H, -BAY_H + 0.05, -w, w)            # bottom rail
    for zc in (-0.75, -0.15, 0.45):                                      # light glints
        b.box("white", 0.016, 0.02, -1.6, -0.45, zc, zc + 0.04, rx=-25)
    return b.finish(coll)


def station_office_modern(coll):
    """Modern upper storey over two bays: light grey panels, a band of glass with dark
    mullions round the front and sides and three windows at the back, a red roof edge (the
    "FIRE STATION" letters are a Label3D the station adds: scripts/world/fire_station.gd).
    Hollow behind the glass: an office room with desks, screens, chairs and red lockers
    (the glass turns see-through on the higher quality settings: scripts/world/unit_kit.gd
    set_clear_glass). Shell pieces only touch, never share an outer plane (no flicker)."""
    b = Builder("station_office_modern")
    m = b.mark()
    x0, x1, z0, z1 = -2.03, 1.85, -2.05, 2.05
    y0, y1 = DRAW_BAY_TOP, DRAW_OFFICE_TOP
    g0, g1 = y0 + 0.24, y1 - 0.12
    t = 0.06
    tb = 0.1
    fy = y0 + 0.19  # room floor: above the bays' parapets and red edges under it
    wins = (-1.2, 0.0, 1.2)  # back windows, 0.6 m wide
    # Back wall: full height at the ends, sill under the windows, piers between them.
    b.box("panel", x0, x0 + tb, y0, g0, z0, z1)
    edges = [z0] + [e for zc in wins for e in (zc - 0.3, zc + 0.3)] + [z1]
    for k in range(0, len(edges), 2):
        b.box("panel", x0, x0 + tb, g0, g1, edges[k], edges[k + 1])
    # Sides (from the back wall on), the front sill and the corner posts.
    for (c0, c1) in ((z0, z0 + t), (z1 - t, z1)):
        b.box("panel", x0 + tb, x1, y0, g0, c0, c1)
        b.box("panel", x0 + tb, x0 + 0.5, g0, g1, c0, c1)
    b.box("panel", x1 - t, x1, y0, g0, z0 + t, z1 - t)
    for (c0, c1) in ((z0 + t, z0 + 0.12), (z1 - 0.12, z1 - t)):
        b.box("panel", x1 - 0.12, x1, g0, g1, c0, c1)
    for (c0, c1) in ((z0, z0 + t), (z1 - t, z1)):
        b.box("panel", x1 - 0.12, x1, g0, g1, c0, c1)
    b.box("panel", x0, x1, g1, y1, z0, z1)                               # ceiling slab
    b.box("concrete", x0 + tb, x1 - t, y0, fy, z0 + t, z1 - t)          # floor, inside the shell
    b.box("white", x0 + tb, x1 - t, g1 - 0.005, g1, z0 + t, z1 - t)     # inner ceiling
    for xc in (-0.8, 0.6):                                              # ceiling lights
        b.box("lamp", xc - 0.3, xc + 0.3, g1 - 0.012, g1 - 0.005, -1.4, 1.4)
    # Inside: desks with screens and red chairs facing the street, lockers by the side walls.
    for zc in (-1.3, -0.45, 0.45, 1.3):
        b.box("white", 0.95, 1.35, fy, fy + 0.19, zc - 0.3, zc + 0.3)
        b.box("dark", 1.2, 1.23, fy + 0.19, fy + 0.33, zc - 0.13, zc + 0.13)
        b.box("glass", 1.19, 1.2, fy + 0.21, fy + 0.32, zc - 0.11, zc + 0.11)
        b.box("red", 0.6, 0.78, fy, fy + 0.11, zc - 0.09, zc + 0.09)
        b.box("red", 0.58, 0.62, fy + 0.11, fy + 0.27, zc - 0.09, zc + 0.09)
    for (c0, c1) in ((z0 + t, z0 + t + 0.18), (z1 - t - 0.18, z1 - t)):
        for k in range(2):
            xa = x0 + tb + 0.02 + k * 0.17
            b.box("red", xa, xa + 0.15, fy, fy + 0.45, c0, c1)
    b.box("white", -0.2, 0.3, fy, fy + 0.17, 1.4, 1.9)            # table by the side glass
    # Back windows: see-through like the rest, dark frames.
    for zc in wins:
        b.box("glass_blue", x0 + 0.03, x0 + 0.05, g0, g1, zc - 0.3, zc + 0.3)
        b.box("anthracite", x0 - 0.02, x0 + 0.01, g0, g0 + 0.03, zc - 0.31, zc + 0.31)
        b.box("anthracite", x0 - 0.02, x0 + 0.01, g1 - 0.03, g1, zc - 0.31, zc + 0.31)
        for zz in (zc - 0.3, zc, zc + 0.3):
            b.box("anthracite", x0 - 0.02, x0 + 0.01, g0, g1, zz - 0.015, zz + 0.015)
    # Front: one long glass band in the wall plane, dark mullions over it.
    b.box("glass_blue", x1 - 0.02, x1, g0, g1, z0 + 0.12, z1 - 0.12)
    n = 8
    for k in range(n + 1):
        zc = z0 + 0.12 + k * (z1 - z0 - 0.24) / n
        b.box("anthracite", x1 - 0.03, x1 + 0.03, g0, g1, zc - 0.02, zc + 0.02)
    for yy in (g0, g1):
        b.box("anthracite", x1 - 0.03, x1 + 0.03, yy - 0.02, yy + 0.02, z0 + 0.1, z1 - 0.1)
    for (zs, zf) in ((z0, z0 + 0.02), (z1 - 0.02, z1)):                  # sides
        b.box("glass_blue", x0 + 0.5, x1 - 0.12, g0, g1, zs, zf)
        for k in range(6):
            xc = x0 + 0.5 + k * (x1 - 0.12 - x0 - 0.5) / 5
            zo = zs - 0.01 if zs < 0 else zf - 0.01
            b.box("anthracite", xc - 0.02, xc + 0.02, g0, g1, zo - 0.01, zo + 0.03)
        for yy in (g0, g1):
            b.box("anthracite", x0 + 0.48, x1 - 0.1, yy - 0.02, yy + 0.02, zs - 0.01, zf + 0.01)
    # Flat roof: parapets and a red edge all round; a deep red band at the front for the sign.
    b.box("roofing", x0, x1, y1, y1 + 0.04, z0, z1)
    # Parapets and red copings meet at the back corners without sharing an outer plane.
    for (c0, c1) in ((z0, z0 + 0.08), (z1 - 0.08, z1)):
        b.box("panel", x0 + 0.08, x1, y1, y1 + 0.12, c0, c1)
        b.box("red", x0 + 0.06, x1, y1 + 0.12, y1 + 0.17, c0 - 0.02, c1 + 0.02)
    b.box("panel", x0, x0 + 0.08, y1, y1 + 0.12, z0, z1)
    b.box("red", x0 - 0.02, x0 + 0.1, y1 + 0.12, y1 + 0.175, z0 - 0.025, z1 + 0.025)
    b.box("red", x1 - 0.08, x1 + 0.05, y1 - 0.1, y1 + 0.24, z0 - 0.03, z1 + 0.03)
    b.box("metal", -0.9, -0.3, y1 + 0.04, y1 + 0.28, 0.7, 1.2)          # AC unit
    for k in range(4):                                                   # solar panels
        zc = -1.5 + k * 0.5
        b.box("glass", -1.6, -1.0, y1 + 0.1, y1 + 0.13, zc - 0.22, zc + 0.22, rz=20)
    office_fit(b, m)
    return b.finish(coll)


def station_tower_modern(coll):
    """Slim modern tower, 0.6 x 0.6, centred on the origin, rising from the bay roof through
    the office: dark panels, a glass slit up the front, two red stripes near the top and a
    red light."""
    b = Builder("station_tower_modern")
    h = OFFICE_TOP + 1.85
    b.box("anthracite", -0.3, 0.3, BAY_TOP, h, -0.3, 0.3)
    b.box("glass_frosted", 0.3, 0.315, OFFICE_TOP + 0.15, h - 0.6, -0.06, 0.06)
    for y in (h - 0.45, h - 0.25):
        b.box("red", -0.31, 0.31, y, y + 0.1, -0.31, 0.31)
    b.box("dark", -0.32, 0.32, h, h + 0.04, -0.32, 0.32)
    b.cyl("metal", (0, h + 0.1, 0), 0.04, 0.12, "y", 8)
    b.cyl("light", (0, h + 0.22, 0), 0.08, 0.12, "y", 10)
    return b.finish(coll)


def construction_site(coll):
    """Fenced plot for the next bay, 8 deep (X) by 2 wide (Z), centred on the origin:
    builder's fence with a gate to +X, pallets of bricks, a sand heap, a cement mixer and
    a scaffold tower. While the bay is being built the game grows a bay inside it."""
    b = Builder("construction_site")
    x0, x1, z0, z1 = BAY_X0 + 0.05, 3.95, -0.95, 0.95
    b.box("concrete", BAY_X0, 4.0, 0.0, 0.015, -1.0, 1.0)
    fh = 1.2
    # Fence panels: posts plus a wire panel, white and hi-vis bands.
    def fence(a0, a1, along_x, at):
        n = max(2, int(abs(a1 - a0) / 0.5) + 1)
        for k in range(n):
            p = a0 + (a1 - a0) * k / (n - 1)
            if along_x:
                b.box("white", p - 0.025, p + 0.025, 0.0, fh, at - 0.025, at + 0.025)
            else:
                b.box("white", at - 0.025, at + 0.025, 0.0, fh, p - 0.025, p + 0.025)
        lo, hi = min(a0, a1), max(a0, a1)
        for (y0, y1, part) in ((0.05, 0.1, "hivis"), (fh - 0.1, fh - 0.05, "hivis"), (0.1, fh - 0.1, "metal")):
            th = 0.008 if part == "metal" else 0.015
            if along_x:
                b.box(part, lo, hi, y0, y1, at - th, at + th)
            else:
                b.box(part, at - th, at + th, y0, y1, lo, hi)
    fence(x0, x1, True, z0)
    fence(x0, x1, True, z1)
    fence(z0, z1, False, x0)
    fence(z0, -0.35, False, x1)   # gate gap in the front
    fence(0.35, z1, False, x1)
    # Pallets of bricks.
    for (xc, zc) in ((-3.0, -0.45), (-3.0, 0.2), (-2.2, -0.45)):
        b.box("gear", xc - 0.3, xc + 0.3, 0.0, 0.08, zc - 0.22, zc + 0.22)
        b.box("brick", xc - 0.27, xc + 0.27, 0.08, 0.38, zc - 0.19, zc + 0.19)
    # Sand heap and cement mixer.
    b.cyl("gear", (1.0, 0.08, 0.45), 0.4, 0.16, "y", 12, r2=0.12)
    b.cyl("hivis", (2.2, 0.35, -0.4), 0.18, 0.4, "x", 12, r2=0.1)
    b.box("dark", 2.05, 2.35, 0.0, 0.2, -0.5, -0.3)
    # Scaffold tower: four poles with planks.
    for (xc, zc) in ((-1.0, -0.7), (-0.2, -0.7), (-1.0, 0.0), (-0.2, 0.0)):
        b.cyl("chrome", (xc, 1.4, zc), 0.025, 2.8, "y", 6)
    for y in (0.9, 1.8, 2.7):
        b.box("gear", -1.05, -0.15, y, y + 0.04, -0.75, 0.05)
    return b.finish(coll)


def hospital(coll):
    """Hospital at real scale on a 6 x 8 u lot (3 x 4 tiles), centred on the origin, the four
    ambulance bays side by side along its long front (+X, like the fire station): each door
    opening is 1.8 u wide and BAY_H high, the bays form one open hall (only the pillars between
    them) and the ambulance parks pulled forward (D.BAY_PULL_FORWARD). Two ward storeys of 1.8 u
    over the ground floor (BAY_TOP) up to HOSPITAL_TOP; on the roof the helipad on the front-left
    half (HOSPITAL_PAD, D.HOSPITAL_PAD) and a half-width extra storey (the lift house) on the
    other half, its glass door facing the pad."""
    b = Builder("hospital")
    x0, x1, z0, z1 = -3.0, 2.85, -4.0, 4.0
    xf = 3.0  # lot edge, front
    bay_h = BAY_H
    top = HOSPITAL_TOP
    storey = 1.8
    t = 0.12
    zs = (-3.0, -1.0, 1.0, 3.0)
    # Apron and bay floors, blue guide lines out of each bay.
    b.box("concrete", x0, xf, 0.0, 0.02, z0, z1)
    for zc in zs:
        for k in range(3):
            b.box("ems", 1.2 + k * 0.6 - 0.15, 1.2 + k * 0.6 + 0.1, 0.02, 0.025, zc - 0.03, zc + 0.03)
    # Shell: back and side walls, the wards above the bays.
    b.box("white", x0, x0 + t, 0.0, top, z0, z1)
    for zz in (z0, z1 - t):
        b.box("white", x0, x1, 0.0, top, zz, zz + t)
    b.box("white", x0, x1, bay_h, top, z0, z1)
    b.box("dark", x0 + t, x0 + t + 0.01, 0.02, bay_h, z0 + t, z1 - t)  # dark back of the bays
    b.box("dark", x0 + t, x1 - 0.2, bay_h - 0.01, bay_h, z0 + t, z1 - t)  # ceiling
    for zc in zs:
        for xl in (-1.6, 0.4):
            b.box("lamp", xl - 0.6, xl + 0.6, bay_h - 0.03, bay_h - 0.01, zc - 0.15, zc + 0.15)  # bay ceiling lights
    # Front pillars between the doors (the openings between them are 1.8 u), white with red
    # guard stripes at bumper height so they stand out against the concrete apron and bay floor.
    for zc, wd in ((z0 + 0.05, 0.05), (-2.0, 0.1), (0.0, 0.1), (2.0, 0.1), (z1 - 0.05, 0.05)):
        b.box("white", x1 - 0.14, x1 + 0.02, 0.0, bay_h + 0.05, zc - wd, zc + wd)
        for y0 in (0.2, 0.7):
            b.box("medic", x1 - 0.145, x1 + 0.025, y0, y0 + 0.2, zc - wd - 0.005, zc + wd + 0.005)
    # A blue band between every storey all the way round.
    for yb in (BAY_TOP, BAY_TOP + storey):
        b.box("ems", x0 - 0.02, x1 + 0.03, yb, yb + 0.1, z0 - 0.02, z1 + 0.02)
    # Ward windows: one row a storey, on every side.
    for k in range(2):
        ys = BAY_TOP + k * storey + 0.65
        for zc in (-3.3, -2.2, -1.1, 0.0, 1.1, 2.2, 3.3):
            if k == 0 and zc == 0.0:
                continue  # the red cross hangs here
            b.box("glass", x1 - 0.01, x1 + 0.01, ys, ys + 0.7, zc - 0.3, zc + 0.3)      # front
            b.box("glass", x0 - 0.01, x0 + 0.01, ys, ys + 0.7, zc - 0.3, zc + 0.3)      # back
        for xc in (-2.2, -1.1, 0.0, 1.1, 2.2):
            if k == 0 and xc == 0.0:
                continue  # the side crosses hang here
            b.box("glass", xc - 0.3, xc + 0.3, ys, ys + 0.7, z1 - 0.01, z1 + 0.01)
            b.box("glass", xc - 0.3, xc + 0.3, ys, ys + 0.7, z0 - 0.01, z0 + 0.01)
    # Plinth round the building and pilasters between the windows of the ground-floor walls.
    for zz in (z0 - 0.03, z1):
        b.box("concrete", x0 - 0.03, x1 + 0.03, 0.0, 0.25, zz, zz + 0.03)
    b.box("concrete", x0 - 0.03, x0, 0.0, 0.25, z0, z1)
    for xc in (-1.7, -0.5, 2.0):  # south wall: in the gaps between its windows and the door
        b.box("concrete", xc - 0.06, xc + 0.06, 0.25, BAY_TOP, z1, z1 + 0.03)
    for xc in (-1.7, -0.7, 0.3, 1.3):  # north wall: in the gaps between its windows
        b.box("concrete", xc - 0.06, xc + 0.06, 0.25, BAY_TOP, z0 - 0.03, z0)
    for zc in (-2.45, 2.45):  # back wall: between its windows (the service door and vents are further in)
        b.box("concrete", x0 - 0.03, x0, 0.25, BAY_TOP, zc - 0.06, zc + 0.06)
    # South wall (+Z): side entrance with glass doors and a canopy, tall windows either side.
    zw = z1 + 0.01
    b.box("dark", 0.2, 1.8, 0.25, 2.1, zw, zw + 0.02)                                  # door frame
    b.box("glass_blue", 0.3, 0.95, 0.3, 2.05, zw + 0.02, zw + 0.035)
    b.box("glass_blue", 1.05, 1.7, 0.3, 2.05, zw + 0.02, zw + 0.035)
    b.box("white", -0.1, 2.1, 2.2, 2.32, zw, zw + 0.7)                                 # canopy slab
    b.box("medic", -0.1, 2.1, 2.2, 2.4, zw + 0.68, zw + 0.72)                          # red fascia
    b.box("concrete", -0.1, 2.1, 0.0, 0.1, zw, zw + 0.7)                               # step
    b.box("concrete", 0.2, 1.8, 0.0, 0.03, zw + 0.7, 5.05)                             # path out to the pavement
    for xc in (-2.2, -1.2):
        b.box("glass", xc - 0.35, xc + 0.35, 0.8, 2.2, zw, zw + 0.015)
        b.box("white", xc - 0.4, xc + 0.4, 0.74, 0.8, zw, zw + 0.05)                  # sill
    b.box("glass", 2.3, 2.7, 0.8, 2.2, zw, zw + 0.015)
    # North wall (-Z): windows, a downpipe and two air-conditioning units on the ground.
    zn = z0 - 0.01
    for xc in (-2.2, -1.2, -0.2, 0.8):
        b.box("glass", xc - 0.35, xc + 0.35, 0.8, 2.2, zn - 0.015, zn)
        b.box("white", xc - 0.4, xc + 0.4, 0.74, 0.8, zn - 0.05, zn)
    b.cyl("metal", (2.5, 1.7, z0 - 0.08), 0.04, 3.4, "y", 8)
    for xc in (1.4, 2.2):
        b.box("metal", xc - 0.3, xc + 0.3, 0.0, 0.7, z0 - 0.45, z0)
        b.cyl("dark", (xc, 0.4, z0 - 0.455), 0.22, 0.02, "z", 14)
        b.box("dark", xc - 0.25, xc + 0.25, 0.6, 0.64, z0 - 0.46, z0 - 0.05)
    # West (back) wall: service door with canopy, windows, oxygen tanks, vents and a downpipe.
    xw = x0 - 0.01
    b.box("hivis", xw - 0.04, xw, 0.25, 2.1, -0.5, 0.5)                                # service door
    b.box("metal", xw - 0.05, xw - 0.04, 1.0, 1.1, 0.35, 0.45)                         # handle
    b.box("white", xw - 0.6, xw, 2.2, 2.3, -0.7, 0.7)
    b.box("medic", xw - 0.62, xw - 0.58, 2.2, 2.38, -0.7, 0.7)
    for zc in (-3.0, -1.9, 1.9, 3.0):
        b.box("glass", xw - 0.015, xw, 0.8, 2.2, zc - 0.35, zc + 0.35)
        b.box("white", xw - 0.05, xw, 0.74, 0.8, zc - 0.4, zc + 0.4)
    for zc in (-1.3, -1.0, -0.7):                                                      # oxygen tanks
        b.cyl("metal", (x0 - 0.35, 0.5, zc), 0.12, 1.0, "y", 10)
        b.cyl("white", (x0 - 0.35, 1.03, zc), 0.12, 0.06, "y", 10)
        b.box("medic", x0 - 0.47, x0 - 0.23, 0.4, 0.5, zc - 0.12, zc + 0.12)
    b.box("metal", x0 - 0.5, x0 - 0.2, 0.9, 0.95, -1.5, -0.5)                          # tank rail
    b.cyl("metal", (x0 - 0.08, 1.7, 3.7), 0.04, 3.4, "y", 8)                           # downpipe
    for zc in (1.0, 2.2):                                                              # wall vents
        b.box("metal", xw - 0.04, xw, 2.55, 2.85, zc - 0.25, zc + 0.25)
        for k in range(4):
            b.box("dark", xw - 0.045, xw, 2.58 + k * 0.07, 2.61 + k * 0.07, zc - 0.22, zc + 0.22)
    # Short canopy over the bay fronts (the lot ends 0.15 u further on), red fascia.
    b.box("white", x1, xf - 0.02, bay_h + 0.05, bay_h + 0.15, z0 + 0.05, z1 - 0.05)
    b.box("medic", xf - 0.04, xf, bay_h + 0.05, bay_h + 0.2, z0 + 0.05, z1 - 0.05)
    for zc in zs:
        b.box("lamp", x1 + 0.05, x1 + 0.12, bay_h + 0.03, bay_h + 0.05, zc - 0.12, zc + 0.12)  # canopy downlights
    # Red crosses: on the front over the middle pillar, and on the long walls' middle.
    def cross_x(xf_, yc, zc, s):
        b.box("medic", xf_, xf_ + 0.03, yc - s * 0.3, yc + s * 0.3, zc - s, zc + s)
        b.box("medic", xf_, xf_ + 0.03, yc - s, yc + s, zc - s * 0.3, zc + s * 0.3)
    def cross_z(zf, yc, xc, s):
        b.box("medic", xc - s, xc + s, yc - s * 0.3, yc + s * 0.3, zf, zf + 0.03)
        b.box("medic", xc - s * 0.3, xc + s * 0.3, yc - s, yc + s, zf, zf + 0.03)
    yc = BAY_TOP + 1.0
    b.box("white", x1 + 0.01, x1 + 0.03, yc - 0.45, yc + 0.45, -0.45, 0.45)  # backing plate for the front cross
    cross_x(x1 + 0.03, yc, 0.0, 0.32)
    cross_z(z1 + 0.01, yc, 0.0, 0.3)
    cross_z(z0 - 0.04, yc, 0.0, 0.3)
    # Flat roof with parapet.
    b.box("roofing", x0, x1, top, top + 0.04, z0, z1)
    for (a0, a1, c0, c1) in ((x0, x1, z0, z0 + 0.08), (x0, x1, z1 - 0.08, z1), (x0, x0 + 0.08, z0, z1), (x1 - 0.08, x1, z0, z1)):
        b.box("ems", a0, a1, top, top + 0.14, c0, c1)
    # Helipad on the front half of the roof: a dark disc with a white ring and H, lights round it.
    px, pz = HOSPITAL_PAD
    b.cyl("dark", (px, top + 0.06, pz), 1.3, 0.04, "y", 32)
    b.cyl("white", (px, top + 0.07, pz), 1.15, 0.04, "y", 32)
    b.cyl("dark", (px, top + 0.075, pz), 1.05, 0.05, "y", 32)
    hy = top + 0.1
    for dz in (-0.35, 0.25):
        b.box("white", px - 0.45, px + 0.45, hy, hy + 0.01, pz + dz, pz + dz + 0.1)   # the H's uprights (seen from above)
    b.box("white", px - 0.05, px + 0.05, hy, hy + 0.01, pz - 0.25, pz + 0.25)
    for k in range(8):
        a = k * math.pi / 4
        b.cyl("lamp", (px + 1.22 * math.cos(a), top + 0.11, pz + 1.22 * math.sin(a)), 0.04, 0.05, "y", 6)
    # Lift house: a half-width extra storey over the back half of the roof, the glass doors
    # of the lift on the side facing the pad, a windsock-free roof with its own parapet.
    lz0 = HOSPITAL_LIFT_Z
    lt = top + storey
    b.box("white", x0, x1, top, lt, lz0, z1)
    b.box("ems", x0 - 0.02, x1 + 0.03, lt - 0.1, lt, lz0 - 0.02, z1 + 0.02)
    b.box("roofing", x0, x1, lt, lt + 0.04, lz0, z1)
    for (a0, a1, c0, c1) in ((x0, x1, lz0, lz0 + 0.08), (x0, x1, z1 - 0.08, z1), (x0, x0 + 0.08, lz0, z1), (x1 - 0.08, x1, lz0, z1)):
        b.box("ems", a0, a1, lt, lt + 0.14, c0, c1)
    zl = lz0 - 0.01
    b.box("dark", px - 0.8, px + 0.8, top, top + 1.4, zl - 0.02, zl)                   # lift door frame
    b.box("glass_blue", px - 0.72, px - 0.02, top + 0.05, top + 1.35, zl - 0.035, zl - 0.02)
    b.box("glass_blue", px + 0.02, px + 0.72, top + 0.05, top + 1.35, zl - 0.035, zl - 0.02)
    b.box("white", px - 1.0, px + 1.0, top + 1.45, top + 1.55, zl - 0.5, zl)           # canopy
    b.box("medic", px - 1.0, px + 1.0, top + 1.45, top + 1.62, zl - 0.52, zl - 0.48)
    b.box("ems", px + 0.95, px + 1.2, top + 0.7, top + 1.0, zl - 0.03, zl)             # call panel
    b.box("lamp", px + 1.0, px + 1.15, top + 0.78, top + 0.82, zl - 0.04, zl - 0.03)
    b.box("lamp", px + 1.0, px + 1.15, top + 0.88, top + 0.92, zl - 0.04, zl - 0.03)
    for xc in (-2.1, -1.5, 1.7, 2.3):
        b.box("glass", xc - 0.25, xc + 0.25, top + 0.55, top + 1.25, zl - 0.015, zl)
    for xc in (-1.0, 0.0, 1.0):  # windows on the long sides of the lift house
        for zz in (z1 + 0.01,):
            b.box("glass", xc - 0.3, xc + 0.3, top + 0.55, top + 1.25, zz, zz + 0.015)
    for zc in (lz0 + 1.2, lz0 + 2.6):
        b.box("glass", x0 - 0.015, x0, top + 0.55, top + 1.25, zc - 0.3, zc + 0.3)
        b.box("glass", x1, x1 + 0.015, top + 0.55, top + 1.25, zc - 0.3, zc + 0.3)
    # On the lift house roof: air-conditioning units and an aerial. On the lower roof: vents.
    for xc in (-1.8, -0.6):
        b.box("metal", xc - 0.4, xc + 0.4, lt + 0.04, lt + 0.5, z1 - 1.3, z1 - 0.6)
        b.cyl("dark", (xc, lt + 0.52, z1 - 0.95), 0.25, 0.02, "y", 14)
    b.cyl("metal", (1.8, lt + 0.6, z1 - 0.8), 0.025, 1.2, "y", 6)
    b.box("metal", 1.5, 2.1, lt + 1.0, lt + 1.03, z1 - 0.81, z1 - 0.79)
    for zc in (-3.3, -2.3):
        b.box("metal", x0 + 0.5, x0 + 1.1, top, top + 0.3, zc - 0.3, zc + 0.3)
        b.box("dark", x0 + 0.52, x0 + 1.08, top + 0.3, top + 0.33, zc - 0.28, zc + 0.28)
    # Bollards at the front edge of the lot, outside the lanes.
    for zc in (z0 + 0.12, -2.0, 0.0, 2.0, z1 - 0.12):
        b.cyl("hivis", (2.92, 0.18, zc), 0.05, 0.36, "y", 8)
    return b.finish(coll)


def street_lamp(coll):
    """Lamp post on the kerb, the arm reaching over the road toward -Z."""
    b = Builder("street_lamp")
    b.cyl("dark", (0, 0.06, 0), 0.09, 0.12, "y", 10)          # base
    b.cyl("metal", (0, 1.15, 0), 0.035, 2.2, "y", 8)          # pole
    b.box("metal", -0.025, 0.025, 2.2, 2.25, -0.55, 0.02)     # arm
    b.box("metal", -0.025, 0.025, 2.05, 2.22, -0.03, 0.0, rx=0)  # bracket
    b.box("dark", -0.12, 0.12, 2.15, 2.24, -0.72, -0.42)      # lamp head
    b.box("accent", -0.1, 0.1, 2.11, 2.15, -0.7, -0.44)       # bulb / diffuser (lit at night)
    return b.finish(coll)


def rescue_crew(coll):
    b = Builder("rescue_crew")
    figure(b, (-0.24, 0, 0.05), pose="stand", rig=True)
    figure(b, (0.24, 0, -0.05), pose="stand",
           rig=True, phase=2.2)
    # Axe in the left rescuer's hand, medical bag in the right one's (they swing with the arm).
    b.bone = "rescue_crew.f0.arm.L"
    b.box("dark", -0.505, -0.475, 0.12, 0.62, -0.02, 0.02)
    b.box("medic", -0.52, -0.46, 0.5, 0.62, -0.02, 0.1)
    b.bone = "rescue_crew.f1.arm.R"
    b.box("medic", 0.42, 0.62, 0.22, 0.42, -0.1, 0.04)
    b.box("white", 0.495, 0.545, 0.26, 0.38, 0.04, 0.045)
    b.box("white", 0.46, 0.58, 0.295, 0.345, 0.04, 0.045)
    return b.finish(coll)


def attack_crew(coll):
    """Hand line team off the engine: the nozzle operator in front, the backup behind.
    Both hold the line at hip height on x = 0 (front hands at z = -0.67, back at z = -0.2)."""
    b = Builder("attack_crew")
    figure(b, (0.0, 0, -0.35), pose="hold", rig=True)
    figure(b, (0.04, 0, 0.12), pose="hold", rig=True, phase=1.7)
    # The line behind them: drops from the back hands to the ground and trails off to the engine.
    b.box("accent", -0.04, 0.04, 0.02, 0.6, 0.21, 0.29)
    b.box("accent", -0.04, 0.04, 0.0, 0.07, 0.21, 0.75)
    return b.finish(coll)


def ladder_hand(coll):
    """One firefighter for the ladder drill on the practice yard (two of them in the game:
    one walks the ladder up from its top end, the other foots it and then climbs).
    raise: arms up over the head, walking slowly. brace: leaning in, both hands on the
    rails, a foot on the bottom rung. climb: hand over hand, knees up in turn.
    Also the crew clearing a fallen tree: saw (bent over the trunk, hands low on the chainsaw) and carry
    (walking with a log held low in front); and a crew shutting off water: wrench (both hands on a valve
    wrench, sweeping it to and fro)."""
    b = Builder("ladder_hand")
    figure(b, (0.0, 0, 0.0), pose="stand", rig=True)
    b.anims = ["idle", "walk", "raise", "brace", "climb", "saw", "carry", "wrench", "pump"]
    return b.finish(coll)


WRENCH_SWEEP_ARM = 0.3  # arm swing (rad) of the "wrench" animation, side to side


def wrench(coll):
    """Valve wrench for shutting off a hydrant or a water stopcock: a jaw round the valve's nut at the
    origin and a straight handle toward +Z, ending in a rubber grip about 0.38 m out (where the hands
    hold it). Turned about Y at the nut."""
    b = Builder("wrench")
    b.cyl("metal", (0.0, 0.0, 0.0), 0.06, 0.05, "y", 6)                  # jaw round the nut
    b.cyl("dark", (0.0, 0.0, 0.0), 0.035, 0.055, "y", 6)                 # the nut's socket
    b.box("metal", -0.018, 0.018, -0.015, 0.015, 0.05, 0.32)             # handle
    b.box("dark", -0.025, 0.025, -0.022, 0.022, 0.3, 0.4)                # grip
    return b.finish(coll)


def chainsaw(coll):
    """Chainsaw for the crew clearing a fallen tree: held in front by its handles, the guide bar
    pointing forward (-Z). Origin at the rear handle's grip; about 0.55 m long."""
    b = Builder("chainsaw")
    b.box("board", -0.05, 0.05, 0.0, 0.11, -0.16, 0.0)       # orange motor housing
    b.box("dark", -0.035, 0.035, 0.11, 0.14, -0.14, -0.02)    # top cover
    b.box("dark", -0.015, 0.015, 0.03, 0.12, 0.0, 0.07)       # rear handle
    b.box("dark", -0.06, 0.06, 0.13, 0.15, -0.13, -0.11)      # front handle bar over the housing
    b.box("metal", -0.008, 0.008, 0.02, 0.07, -0.5, -0.15)    # guide bar
    b.box("dark", -0.01, 0.01, 0.015, 0.075, -0.52, -0.49)    # bar nose
    return b.finish(coll)


def fire_beater(coll):
    """Fire beater for the crew beating out a grass fire: a pole held at its end (origin), pointing
    forward (-Z), with a flat rubber flap at the far end. About 1.5 m long."""
    b = Builder("fire_beater")
    b.box("metal", -0.015, 0.015, -0.015, 0.015, -1.2, 0.0)   # pole
    b.box("dark", -0.02, 0.02, -0.02, 0.02, -0.06, 0.06)      # hand grip
    b.box("dark", -0.16, 0.16, -0.012, 0.012, -1.5, -1.16)    # rubber flap
    return b.finish(coll)


def traffic_cone(coll):
    """Traffic cone for closing a road: orange cone, two white reflective bands, square black foot.
    Origin on the ground at its centre."""
    b = Builder("traffic_cone")
    b.box("dark", -0.12, 0.12, 0.0, 0.03, -0.12, 0.12)                  # square rubber foot
    b.cyl("board", (0.0, 0.18, 0.0), 0.095, 0.3, "y", 14, r2=0.025)     # cone body (base r 0.095, top r 0.025)
    b.cyl("white", (0.0, 0.14, 0.0), 0.083, 0.05, "y", 14, r2=0.075)    # lower reflective band
    b.cyl("white", (0.0, 0.23, 0.0), 0.06, 0.04, "y", 14, r2=0.053)     # upper reflective band
    return b.finish(coll)


GAS_WHEEL_Y = 0.42  # height of the gas valve's handwheel axle (scripts/world/gas_leak.gd VALVE_WHEEL_Y)


def gas_valve(coll):
    """The street's gas shut-off valve: a yellow post at the kerb with a white "G" plate facing -Z and a
    grey cap; the red handwheel (gas_valve_handle) sits on top. Origin on the ground at its centre."""
    b = Builder("gas_valve")
    b.box("concrete", -0.14, 0.14, 0.0, 0.04, -0.14, 0.14)              # concrete footing
    b.box("hivis", -0.09, 0.09, 0.04, 0.36, -0.09, 0.09)                # yellow post
    b.box("metal", -0.1, 0.1, 0.36, 0.39, -0.1, 0.1)                    # cap
    b.cyl("metal", (0.0, 0.405, 0.0), 0.018, 0.04, "y", 8)              # spindle up to the wheel
    b.box("white", -0.065, 0.065, 0.17, 0.31, -0.095, -0.09)            # sign plate on the front
    # The "G" on the plate, in dark strips: top, left, bottom, the right leg and its inward bar.
    b.box("dark", -0.04, 0.04, 0.27, 0.29, -0.1, -0.095)
    b.box("dark", -0.04, -0.02, 0.19, 0.29, -0.1, -0.095)
    b.box("dark", -0.04, 0.04, 0.19, 0.21, -0.1, -0.095)
    b.box("dark", 0.02, 0.04, 0.19, 0.24, -0.1, -0.095)
    b.box("dark", 0.0, 0.04, 0.23, 0.25, -0.1, -0.095)
    return b.finish(coll)


def gas_valve_handle(coll):
    """(Not named "..._wheel": Godot's glTF import makes such nodes vehicle wheels.) The gas valve's red handwheel: a rim on four spokes round a hub, lying flat; origin on its axle."""
    b = Builder("gas_valve_handle")
    b.cyl("red", (0.0, 0.0, 0.0), 0.11, 0.025, "y", 16)                 # rim (solid disc reads as a wheel)
    b.cyl("dark", (0.0, 0.016, 0.0), 0.085, 0.01, "y", 16)              # dark face inside the rim
    for a in (0, 90):
        b.box("red", -0.085, 0.085, 0.01, 0.03, -0.012, 0.012, ry=a)   # spokes across the face
    b.cyl("red", (0.0, 0.03, 0.0), 0.025, 0.03, "y", 10)                # hub
    b.cyl("red", (0.075, 0.055, 0.0), 0.012, 0.05, "y", 8)              # turning knob on the rim
    return b.finish(coll)


WATER_NUT_Y = 0.56  # middle of the water stopcock's nut (scripts/world/flood.gd VALVE_NUT_Y)


def water_valve(coll):
    """The street's water shut-off for a flooded house (flood.gd): a blue post at the kerb with a white plate
    showing a blue drop on its front (-Z), a grey cap and the valve's square nut on top (turned with a
    valve wrench; its middle at WATER_NUT_Y). Origin on the ground at its centre."""
    b = Builder("water_valve")
    b.box("concrete", -0.14, 0.14, 0.0, 0.04, -0.14, 0.14)              # concrete footing
    b.box("ems", -0.09, 0.09, 0.04, 0.5, -0.09, 0.09)                   # blue post
    b.box("metal", -0.1, 0.1, 0.5, 0.53, -0.1, 0.1)                     # cap
    b.box("dark", -0.03, 0.03, 0.53, 0.59, -0.03, 0.03)                 # square nut
    b.box("white", -0.065, 0.065, 0.17, 0.31, -0.095, -0.09)            # sign plate on the front
    # The drop on the plate: a round belly with a pointed top.
    b.cyl("ems", (0.0, 0.215, -0.097), 0.035, 0.008, "z", 12)
    b.box("ems", -0.022, 0.022, 0.215, 0.26, -0.101, -0.093, rz=0)
    b.box("ems", -0.012, 0.012, 0.25, 0.285, -0.101, -0.093)
    return b.finish(coll)


def water_pump(coll):
    """Submersible pump for pumping away flood water (flood.gd): a red drum on a dark strainer foot, a steel
    carrying frame on top and the outlet coupling at the top facing +Z, where the discharge hose goes on.
    About 0.6 tall. Origin on the ground at its centre."""
    b = Builder("water_pump")
    b.cyl("dark", (0.0, 0.04, 0.0), 0.17, 0.08, "y", 16)                # strainer foot
    for k in range(6):                                                  # slots in the strainer
        b.box("metal", -0.172, 0.172, 0.02, 0.06, -0.006, 0.006, ry=k * 30)
    b.cyl("red", (0.0, 0.25, 0.0), 0.14, 0.34, "y", 16)                 # motor drum
    b.cyl("metal", (0.0, 0.43, 0.0), 0.12, 0.04, "y", 16)               # top cover
    b.cyl("chrome", (0.0, 0.47, 0.0), 0.05, 0.05, "y", 10)              # outlet elbow
    b.cyl("chrome", (0.0, 0.47, 0.1), 0.04, 0.16, "z", 10)              # outlet pipe toward +Z
    b.cyl("metal", (0.0, 0.47, 0.18), 0.055, 0.03, "z", 12)             # hose coupling
    for sx in (-1, 1):                                                  # carrying frame
        b.box("metal", sx * 0.13 - 0.012, sx * 0.13 + 0.012, 0.42, 0.6, -0.012, 0.012)
    b.box("metal", -0.142, 0.142, 0.58, 0.61, -0.015, 0.015)
    b.box("dark", -0.06, 0.06, 0.585, 0.625, -0.022, 0.022)             # rubber grip
    b.box("white", -0.141, -0.139, 0.2, 0.3, -0.05, 0.05)               # label band on the drum
    return b.finish(coll)


def hose_crew(coll):
    b = Builder("hose_crew")
    # Positions match the old layout: two at the sides, the nozzle operator at the front.
    figure(b, (-0.45, 0, -0.2), facing_deg=12, pose="stand", rig=True)
    figure(b, (0.0, 0, -0.5), pose="hold", rig=True, phase=1.9)
    figure(b, (0.45, 0, -0.2), facing_deg=-12, pose="stand", rig=True, phase=3.8)
    # Hose-reel cart behind them (centre z = +0.45).
    cz = 0.45
    for sx in (-1, 1):
        b.cyl("tire", (sx * 0.4, 0.22, cz), 0.22, 0.07, "x", 14)
        b.cyl("metal", (sx * 0.4, 0.22, cz), 0.09, 0.08, "x", 8)
        b.box("red", sx * 0.36 - 0.025, sx * 0.36 + 0.025, 0.2, 0.75, cz - 0.04, cz + 0.04)  # frame sides
    b.cyl("metal", (0, 0.22, cz), 0.025, 0.8, "x", 8)  # axle
    b.cyl("accent", (0, 0.52, cz), 0.2, 0.62, "x", 16)  # coiled hose on the drum
    for sx in (-1, 1):
        b.cyl("red", (sx * 0.32, 0.52, cz), 0.25, 0.03, "x", 16)  # reel flanges
    b.cyl("metal", (0, 0.52, cz), 0.03, 0.75, "x", 8)
    b.box("red", -0.36, 0.36, 0.73, 0.77, cz - 0.04, cz + 0.04)  # top bar
    b.box("metal", -0.025, 0.025, 0.55, 0.6, cz - 0.45, cz - 0.04, rx=-20)  # tow handle
    b.box("metal", -0.15, 0.15, 0.62, 0.66, cz - 0.48, cz - 0.42)
    return b.finish(coll)


def hose_nozzle(coll):
    """Hose node child: line from the origin forward to z = -1 with a branch pipe at the end."""
    b = Builder("hose_nozzle")
    b.cyl("accent", (0, 0, -0.42), 0.05, 0.84, "z", 8)
    b.cyl("chrome", (0, 0, -0.88), 0.055, 0.1, "z", 10)
    b.cyl("chrome", (0, 0, -0.97), 0.045, 0.08, "z", 10, r2=0.025)
    b.box("dark", -0.07, 0.07, -0.05, 0.0, -0.9, -0.87)  # shut-off bale
    return b.finish(coll)


# ---------------------------------------------------------------- engine

def engine(coll, name="engine", with_gun=True):
    """Fire engine facing -Z: cab at the front, pump body with roll-up lockers, ladder and deck gun
    pedestal; with_gun also draws the turret into the body (only for measuring: see vehicles())."""
    b = Builder(name)
    w = 0.52
    # Wheels with inner sidewall, chrome rim and center axle hub.
    for z in (-0.6, 0.45, 0.72):
        for sx in (-1, 1):
            b.cyl("tire", (sx * (w - 0.04), 0.2, z), 0.2, 0.14, "x", 16)
            b.cyl("dark", (sx * (w + 0.02), 0.2, z), 0.135, 0.02, "x", 14)
            b.cyl("chrome", (sx * (w + 0.03), 0.2, z), 0.105, 0.02, "x", 12)
            b.cyl("metal", (sx * (w + 0.04), 0.2, z), 0.048, 0.02, "x", 10)
    # Chassis (the wheel arches are cut out of the body: Builder.carve_arches).
    b.box("dark", -w + 0.06, w - 0.06, 0.12, 0.24, -0.92, 0.95)
    # Cab shell, roof and sun visor brow.
    b.box("red", -w, w, 0.24, 0.95, -0.98, -0.42)
    b.box("white", -w, w, 0.95, 0.99, -0.98, -0.42)  # white cab roof
    b.box("red", -w + 0.02, w - 0.02, 0.90, 0.945, -1.015, -0.98)  # sun visor
    for x in (-0.18, 0.0, 0.18):
        b.box("amber", x - 0.025, x + 0.025, 0.985, 1.01, -0.96, -0.925)  # cab clearance lights
    # Windscreen with dark surround, divider and wipers.
    b.box("dark", -w + 0.04, w - 0.04, 0.58, 0.90, -0.985, -0.975)
    b.box("glass", -w + 0.06, w - 0.06, 0.60, 0.88, -0.992, -0.98)
    b.box("dark", -0.015, 0.015, 0.60, 0.88, -0.996, -0.985)  # center mullion
    for sx in (-1, 1):
        b.box("dark", sx * 0.22 - 0.13, sx * 0.22 + 0.13, 0.61, 0.625, -0.998, -0.99, rz=10 * sx)  # wipers
        # Side cab windows, trim, door handle, entry step, grab rail and wing mirror on brackets.
        b.box("dark", sx * w - 0.008, sx * w + 0.008, 0.56, 0.88, -0.93, -0.48)
        b.box("glass", sx * w - 0.012, sx * w + 0.012, 0.58, 0.86, -0.91, -0.50)
        b.box("dark", sx * w - 0.015, sx * w + 0.015, 0.58, 0.88, -0.73, -0.70)  # B-pillar
        b.box("chrome", sx * w - 0.018, sx * w + 0.018, 0.47, 0.50, -0.63, -0.55)  # door handle
        b.box("metal", sx * w - 0.015, sx * w + 0.018, 0.18, 0.24, -0.90, -0.76)  # entry step
        b.box("chrome", sx * (w + 0.015) - 0.008, sx * (w + 0.015) + 0.008, 0.44, 0.78, -0.48, -0.45)  # grab rail
        # Mirror housing (outer bound stays +-0.58) with upper & lower arms.
        mx0, mx1 = sorted((sx * (w + 0.02), sx * (w + 0.06)))
        b.box("dark", mx0, mx1, 0.60, 0.80, -0.94, -0.895)
        b.box("chrome", mx0 + (0.005 if sx < 0 else 0.0), mx1 - (0.0 if sx < 0 else 0.005), 0.62, 0.78, -0.895, -0.888)
        ax_in, ax_out = sorted((sx * w, sx * (w + 0.04)))
        for y_arm in (0.61, 0.79):
            b.box("dark", ax_in, ax_out, y_arm - 0.008, y_arm + 0.008, -0.93, -0.905)
    # Radiator grille with chrome frame, horizontal slats, badge and grille strobes.
    b.box("chrome", -0.30, 0.30, 0.30, 0.50, -0.99, -0.975)
    b.box("dark", -0.27, 0.27, 0.32, 0.48, -0.996, -0.985)
    for gy in (0.35, 0.40, 0.45):
        b.box("chrome", -0.26, 0.26, gy - 0.008, gy + 0.008, -1.001, -0.992)
    b.box("red", -0.05, 0.05, 0.38, 0.43, -1.004, -0.995)  # front crest
    b.box("light", -0.22, -0.15, 0.37, 0.43, -1.003, -0.994)  # grille warning strobes
    b.box("ems", 0.15, 0.22, 0.37, 0.43, -1.003, -0.994)
    # Front bumper with dark end-caps, lower intake, tow eyes and license plate (bounds z >= -1.04).
    b.box("chrome", -w, w, 0.16, 0.28, -1.035, -0.97)
    for sx in (-1, 1):
        b.box("dark", *sorted((sx * w, sx * (w + 0.02))), 0.16, 0.28, -1.035, -0.97)
        b.box("metal", sx * 0.31 - 0.025, sx * 0.31 + 0.025, 0.17, 0.20, -1.04, -1.032)  # tow hooks
    b.box("dark", -0.22, 0.22, 0.175, 0.215, -1.038, -1.032)  # lower intake slot
    b.box("white", -0.11, 0.11, 0.215, 0.265, -1.04, -1.034)  # front license plate
    # Dual headlight clusters (chrome bezel + main lamp + outer amber indicator).
    for sx in (-1, 1):
        b.box("chrome", sx * 0.405 - 0.08, sx * 0.405 + 0.08, 0.32, 0.45, -0.996, -0.978)
        b.box("lamp", sx * 0.38 - 0.05, sx * 0.38 + 0.05, 0.34, 0.43, -1.002, -0.992)
        b.box("amber", sx * 0.455 - 0.02, sx * 0.455 + 0.02, 0.34, 0.43, -1.002, -0.992)
    # Light bar on the cab roof (kept exact for Beacons.gd) + mounting feet, air horns & antenna.
    b.box("dark", -0.36, 0.36, 0.99, 1.01, -0.85, -0.75)
    for sx in (-1, 1):
        b.box("chrome", sx * 0.26 - 0.04, sx * 0.26 + 0.04, 0.99, 1.005, -0.84, -0.76)
        b.cyl("chrome", (sx * 0.42, 1.015, -0.78), 0.022, 0.11, "z", 8, r2=0.012)  # air horn
    b.box("light", -0.34, -0.04, 1.01, 1.07, -0.84, -0.76)
    b.box("light", 0.04, 0.34, 1.01, 1.07, -0.84, -0.76)
    b.box("accent", -0.04, 0.04, 1.01, 1.08, -0.84, -0.76)  # centre lamp (gear colour)
    b.cyl("metal", (-0.44, 1.075, -0.48), 0.008, 0.17, "y", 6)  # radio antenna
    # Pump body with seam, ribbed roll-up lockers, detailed pump panel and livery stripes.
    b.box("red", -w, w, 0.24, 0.88, -0.42, 0.98)
    for sx in (-1, 1):
        b.box("dark", sx * w - 0.01, sx * w + 0.01, 0.24, 0.88, -0.426, -0.414)  # cab/body seam
        # Three ribbed roller shutters with drip rail, scene worklight and handle.
        # The two over the tandem wheels are shorter: they end just above the arches (0.426), uncut.
        for (z0, z1, y0) in ((-0.30, 0.07, 0.365), (0.12, 0.50, 0.445), (0.55, 0.93, 0.445)):
            b.box("dark", sx * w - 0.01, sx * w + 0.01, y0 - 0.01, 0.845, z0 - 0.008, z1 + 0.008)
            b.box("metal", sx * w - 0.014, sx * w + 0.014, y0, 0.835, z0, z1)
            for sy in [y for y in (0.44, 0.52, 0.60, 0.68, 0.76) if y > y0 + 0.06]:
                b.box("dark", sx * w - 0.016, sx * w + 0.016, sy - 0.005, sy + 0.005, z0 + 0.01, z1 - 0.01)
            b.box("chrome", sx * w - 0.02, sx * w + 0.02, y0 + 0.025, y0 + 0.055, z1 - 0.12, z1 - 0.04)  # handle
            b.box("lamp", sx * w - 0.016, sx * w + 0.016, 0.85, 0.87, z0 + 0.06, z1 - 0.06)  # scene light
        # Pump operator panel between cab and first locker: gauges, valves and suction intake.
        b.box("chrome", sx * w - 0.014, sx * w + 0.014, 0.36, 0.83, -0.41, -0.32)
        b.box("dark", sx * w - 0.017, sx * w + 0.017, 0.62, 0.80, -0.40, -0.33)
        for zg in (-0.382, -0.348):
            b.cyl("white", (sx * (w + 0.018), 0.72, zg), 0.015, 0.008, "x", 8)
            b.cyl("red", (sx * (w + 0.018), 0.52, zg), 0.016, 0.018, "x", 8)  # discharge valves
        b.cyl("dark", (sx * (w + 0.018), 0.42, -0.365), 0.028, 0.02, "x", 10)  # main intake cap
        # Agent stripe + crisp white pinstripe along the body outside the wheel arches + side markers.
        for (zs0, zs1) in ((-0.97, -0.82), (-0.39, 0.23), (0.93, 0.97)):
            b.box("accent", sx * w - 0.015, sx * w + 0.015, 0.27, 0.335, zs0, zs1)
            b.box("white", sx * w - 0.014, sx * w + 0.014, 0.335, 0.355, zs0, zs1)
        for zm in (-0.90, -0.20, 0.10, 0.80):
            b.box("amber", sx * w - 0.017, sx * w + 0.017, 0.285, 0.315, zm - 0.025, zm + 0.025)
    # Rear step, underride bar, chevron striping, light clusters, access ladder & grab rail.
    b.box("chrome", -w, w, 0.24, 0.295, 0.98, 1.035)
    b.box("metal", -w + 0.02, w - 0.02, 0.295, 0.305, 0.98, 1.03)  # tread plate
    b.box("dark", -w + 0.08, w - 0.08, 0.15, 0.20, 0.97, 1.01)      # underride bar
    b.box("white", -0.10, 0.10, 0.34, 0.40, 0.98, 0.992)            # rear license plate
    for sx in (-1, 1):
        # Rear reflective chevron bands flanking the hose reel / ladder.
        for y0 in (0.36, 0.46, 0.56):
            b.box("reflect", *sorted((sx * 0.42, sx * 0.49)), y0, y0 + 0.05, 0.98, 0.99)
        # Rear light cluster: reverse, brake/tail, amber indicator + upper warning strobe.
        b.box("reverse", sx * 0.45 - 0.032, sx * 0.45 + 0.032, 0.64, 0.68, 0.98, 1.0)
        b.box("light", sx * 0.45 - 0.032, sx * 0.45 + 0.032, 0.68, 0.76, 0.98, 1.002)
        b.box("amber", sx * 0.45 - 0.032, sx * 0.45 + 0.032, 0.76, 0.81, 0.98, 1.0)
        b.box("light" if sx < 0 else "ems", sx * 0.45 - 0.03, sx * 0.45 + 0.03, 0.83, 0.875, 0.98, 1.005)
    # Rear access ladder (left, clear of the tail light cluster) and vertical grab rail (right).
    for x_rail in (-0.40, -0.335):
        b.box("chrome", x_rail - 0.008, x_rail + 0.008, 0.31, 0.90, 0.995, 1.015)
    for y_rung in (0.40, 0.54, 0.68, 0.82):
        b.box("chrome", -0.40, -0.335, y_rung - 0.008, y_rung + 0.008, 0.995, 1.015)
    b.box("chrome", 0.495, 0.512, 0.42, 0.80, 0.995, 1.015)
    # Hose bed, couplings, roof safety rails, suction hose, equipment case & extension ladder.
    b.box("dark", -w + 0.08, w - 0.08, 0.88, 0.92, 0.10, 0.96)
    for zz in (0.20, 0.42, 0.64, 0.86):
        b.box("accent", -w + 0.12, w - 0.12, 0.92, 0.96, zz - 0.08, zz + 0.04)  # folded hose
        b.cyl("chrome", (0.22, 0.94, zz + 0.04), 0.022, 0.03, "z", 8)          # hose couplings
    for sx in (-1, 1):
        b.box("chrome", sx * 0.47 - 0.01, sx * 0.47 + 0.01, 0.94, 0.96, -0.36, 0.94)  # top safety rail
        for zp in (-0.34, 0.10, 0.52, 0.92):
            b.box("chrome", sx * 0.47 - 0.01, sx * 0.47 + 0.01, 0.88, 0.94, zp - 0.01, zp + 0.01)
    # Hard suction hose stowed on left roof edge; orange gear box & pike pole on right.
    b.cyl("dark", (-0.39, 0.93, 0.45), 0.035, 0.86, "z", 10)
    for zc in (0.04, 0.45, 0.86):
        b.cyl("chrome", (-0.39, 0.93, zc), 0.04, 0.04, "z", 10)
    b.box("board", 0.34, 0.45, 0.88, 0.95, 0.25, 0.72)  # rescue kit case
    b.box("dark", 0.34, 0.45, 0.92, 0.955, 0.45, 0.52)  # case latch
    b.cyl("wood", (0.39, 0.93, -0.08), 0.015, 0.60, "z", 6)  # pike pole shaft
    b.box("metal", 0.37, 0.41, 0.92, 0.95, -0.40, -0.36)    # pike hook
    # Double-rail extension ladder centered on raised gantry brackets.
    for sx in (-1, 1):
        b.box("metal", sx * 0.24 - 0.02, sx * 0.24 + 0.02, 0.98, 1.02, -0.40, 1.0)
        b.box("chrome", sx * 0.20 - 0.015, sx * 0.20 + 0.015, 0.99, 1.03, -0.30, 0.95)  # fly section
    for k in range(9):
        z = -0.35 + k * 0.165
        b.box("metal", -0.24, 0.24, 0.985, 1.005, z - 0.012, z + 0.012)
    for z in (-0.3, 0.9):
        for sx in (-1, 1):
            b.box("metal", sx * 0.24 - 0.018, sx * 0.24 + 0.018, 0.88, 0.98, z - 0.02, z + 0.02)
    # Deck gun (monitor) behind the cab: the fixed pedestal; the turret that swivels on it is
    # engine_gun (drawn into the body as well only when measuring, so the stretch keeps its size).
    b.cyl("chrome", (0, 0.91, -0.22), 0.10, 0.06, "y", 12)
    b.cyl("metal", (0, 0.99, -0.22), 0.065, 0.10, "y", 10)
    if with_gun:
        _engine_gun_parts(b)
    # Bracket for the hose reel on the back (the reel itself is engine_reel: it goes with the crew).
    for sx in (-1, 1):
        b.box("metal", sx * 0.3 - 0.025, sx * 0.3 + 0.025, 0.55, 0.61, 0.98, 1.16)
        b.cyl("chrome", (sx * 0.3, 0.58, 1.14), 0.035, 0.06, "x", 10)
    return b.finish(coll)


# Swivel pivot of the engine's deck gun in its base drawing: the top of the pedestal, on its axis.
ENGINE_GUN_PIVOT = (0.0, 1.04, -0.22)


def _engine_gun_parts(b):
    """The engine's deck gun turret in base-drawing coordinates: swivel elbow, valve housing,
    handwheel, barrel tilted up toward -Z and nozzle (top y = 1.21)."""
    b.box("metal", -0.055, 0.055, 1.02, 1.11, -0.28, -0.17)  # swivel elbow
    b.box("red", -0.06, 0.06, 1.04, 1.09, -0.25, -0.19)      # valve housing accent
    b.cyl("chrome", (0.075, 1.07, -0.22), 0.04, 0.015, "x", 10)  # elevation handwheel
    b.box("metal", -0.04, 0.04, 1.085, 1.155, -0.52, -0.22, rx=11.5)  # barrel tilted up toward -Z
    b.cyl("chrome", (0, 1.17, -0.555), 0.04, 0.11, "z", 12, r2=0.028)  # nozzle
    b.cyl("dark", (0, 1.17, -0.595), 0.034, 0.025, "z", 12)  # nozzle rubber bumper


def engine_gun(coll, name="engine_gun"):
    """The engine's deck gun turret, drawn around its swivel pivot (ENGINE_GUN_PIVOT, stretched
    like the engine) and placed there: fire_engine.gd turns and tilts it toward the target."""
    b = Builder(name)
    piv = Vector(b._s(ENGINE_GUN_PIVOT))
    b.offset = -piv
    _engine_gun_parts(b)
    ob = b.finish(coll)
    ob.location = bl(piv)
    return ob


def engine_reel(coll, name="engine_reel"):
    """Hose reel for the engine's back, in engine space (hangs in the bracket at (0, 0.58, 1.14)).
    Shown while the hose crew is aboard, hidden while they are out with the hose."""
    b = Builder(name)
    c = (0, 0.58, 1.14)
    b.cyl("dark", c, 0.05, 0.56, "x", 12)          # axle
    b.cyl("accent", c, 0.13, 0.46, "x", 16)        # hose wound on the drum (gear colour)
    for sx in (-1, 1):
        b.cyl("chrome", (sx * 0.245, c[1], c[2]), 0.16, 0.03, "x", 18)  # flanges
        b.cyl("metal", (sx * 0.262, c[1], c[2]), 0.08, 0.01, "x", 12)   # hub boss
    b.cyl("red", (0.29, c[1], c[2]), 0.05, 0.03, "x", 10)  # crank hub
    b.box("chrome", 0.305, 0.32, c[1], c[1] + 0.10, c[2] - 0.015, c[2] + 0.015)  # crank arm
    b.cyl("dark", (0.34, c[1] + 0.09, c[2]), 0.018, 0.04, "x", 8)  # crank grip
    b.cyl("metal", (0.0, c[1] + 0.145, c[2]), 0.025, 0.14, "x", 8)  # stowed nozzle coupling
    return b.finish(coll)


# ---------------------------------------------------------------- Big city engine (GTLF)

# The GTLF is drawn directly at real size from the approved model sheet (metres: a = along
# the vehicle from the tail, l = across from the centre line, h = height), not stretched from
# the generic engine. 0.6 u per metre along and across (2.5 m = 1.5 u, 10.5 m = 6.3 u), and
# 2 u for its 3.4 m height. Everything stays inside VEHICLE_SIZE["engine_gtlf"] (6.3 x 1.5 x 2.0 u).
GT_U = 0.6
GT_UH = 2.0 / 3.4
GT_LEN = 10.5
GT_HALF = 1.15   # body half width in metres: the mirrors reach 1.25, the 2.5 m of the sheet
# Game code places things on this model with D.vehicle_point(): its base-drawing points
# (beacon lamps, rear axle) map through a fit [sx, sy, sz, dz] instead of a stretch, so they
# land on the GTLF's own light bar (lamps a 9.76..10.17 m, h 3.10..3.28 m, 0.1..0.85 m off
# centre) and the middle of its tandem axle (a 2.9 m). D.VEHICLE_STRETCH["engine_gtlf"].
GT_FIT = (1.5, 1.804, 3.0611, 1.8193)
GT_DECK_GUN_TIP = (0.0, 2.0 - 0.058, -VEHICLE_NOSE + (GT_LEN - 4.35) * GT_U)  # D.VEHICLE_DECK_GUN_TIP


class GtlfDraw:
    """Metre-based drawing helpers over a Builder (see the GTLF note above)."""

    def __init__(self, b):
        self.b = b

    @staticmethod
    def z(a):
        return -VEHICLE_NOSE + (GT_LEN - a) * GT_U

    def box(self, part, a0, a1, l0, l1, h0, h1, rx=0.0):
        l0, l1 = sorted((l0, l1))
        self.b.box(part, l0 * GT_U, l1 * GT_U, h0 * GT_UH, h1 * GT_UH, self.z(a1), self.z(a0), rx=rx)

    def sides(self, part, a0, a1, l0, l1, h0, h1):
        """The same box on both sides of the centre line (l0, l1 measured outwards)."""
        for s in (-1, 1):
            self.box(part, a0, a1, s * l0, s * l1, h0, h1)

    def cyl(self, part, a, l, h, r_m, length_m, axis, segs=16, r2=None):
        r = r_m * GT_U
        ln = length_m * (GT_UH if axis == "y" else GT_U)
        self.b.cyl(part, (l * GT_U, h * GT_UH, self.z(a)), r, ln, axis, segs, r2=None if r2 is None else r2 * GT_U)

    def poly(self, part, pts_lh, a0, a1):
        """Flat mark: polygon of (l, h) metres, from a0 to a1 along the vehicle."""
        self.b.prism_z(part, [(l * GT_U, h * GT_UH) for l, h in pts_lh], self.z(a1), self.z(a0))


def _clip_l(poly, lo, hi):
    """Polygon of (l, h) clipped to lo <= l <= hi (Sutherland-Hodgman)."""
    for edge, keep in ((lo, lambda p: p[0] >= lo), (hi, lambda p: p[0] <= hi)):
        out = []
        for i, p in enumerate(poly):
            q = poly[(i + 1) % len(poly)]
            if keep(p):
                out.append(p)
            if keep(p) != keep(q):
                t = (edge - p[0]) / (q[0] - p[0])
                out.append((edge, p[1] + t * (q[1] - p[1])))
        poly = out
    return poly


def engine_gtlf(coll, name="engine_gtlf"):
    """Big city engine (GTLF) facing -Z, 10.5 x 2.5 x 3.4 m: long crew cab, four roller shutters
    a side, three axles, roof deck gun, tank hatch, light bar, winch bumper and a roof bay for the
    hose reel (engine_gtlf_reel). Same part names as engine(), so unit_kit.gd paints it alike."""
    global STRETCH
    STRETCH = None  # drawn at real size
    b = Builder(name)
    g = GtlfDraw(b)
    H = GT_HALF
    # Chassis, axles and wheels: tandem rear axle at 2.2 / 3.6 m, front axle at 8.9 m.
    g.box("dark", 0.2, 10.2, -0.9, 0.9, 0.55, 0.95)
    for a in (2.2, 3.6, 8.9):
        g.box("dark", a - 0.12, a + 0.12, -1.0, 1.0, 0.42, 0.62)
        for s in (-1, 1):
            g.cyl("tire", a, s * 1.0, 0.52, 0.52, 0.3, "x", 20)
            g.cyl("dark", a, s * 1.155, 0.52, 0.34, 0.02, "x", 16)
            g.cyl("chrome", a, s * 1.165, 0.52, 0.24, 0.02, "x", 16)
            g.cyl("metal", a, s * 1.175, 0.52, 0.09, 0.02, "x", 10)
    for a in (2.2, 3.6):  # mudguards behind the tandem
        g.sides("dark", a + 0.62, a + 0.68, 0.85, 1.04, 0.2, 0.75)
    # Body and cab (a 7.0..7.15 is the dark seam between them).
    g.box("red", 0.04, 7.0, -H, H, 0.95, 3.0)
    g.box("dark", 7.0, 7.15, -H + 0.05, H - 0.05, 0.95, 3.0)
    g.box("red", 7.15, 10.35, -H, H, 0.95, 3.0)
    g.box("red", 10.35, 10.49, -H, H, 0.95, 1.15)       # sloped nose, flat here
    side_skirts(g, H, 0.14, 7.0, 0.62, 0.95)
    side_skirts(g, H, 7.15, 10.3, 0.62, 0.95)
    g.box("hivis", 10.49, 10.5, -H, H, 1.0, 1.12)       # front stripe
    g.sides("hivis", 0.04, 10.35, H, H + 0.015, 1.05, 1.21)  # stripe along both sides
    # Front: windscreen, grille, headlamps, bumper and winch.
    g.box("dark", 10.35, 10.375, -1.1, 1.1, 1.85, 2.9)
    g.box("glass", 10.375, 10.385, -1.05, 1.05, 1.9, 2.85)
    g.box("dark", 10.375, 10.39, -0.02, 0.02, 1.9, 2.85)
    g.box("dark", 10.35, 10.375, -0.8, 0.8, 1.15, 1.75)
    for y in (1.3, 1.45, 1.6):
        g.box("metal", 10.375, 10.385, -0.75, 0.75, y, y + 0.05)
    g.sides("lamp", 10.35, 10.38, 0.88, 1.12, 1.2, 1.45)
    g.box("chrome", 10.3, 10.44, -1.2, 1.2, 0.6, 0.98)
    g.box("hivis", 10.44, 10.5, -0.2, 0.2, 0.7, 0.85)   # winch
    g.sides("amber", 10.3, 10.46, 1.0, 1.2, 0.8, 0.9)
    # Side windscreen pillars, doors, windows, handles and steps (both sides).
    for s in (-1, 1):
        def sd(part, a0, a1, h0, h1, l0=H, l1=H + 0.012):
            g.box(part, a0, a1, s * l0, s * l1, h0, h1)
        sd("dark", 9.98, 10.32, 2.3, 2.87, H - 0.004, H + 0.012)
        sd("glass", 10.0, 10.3, 2.35, 2.82, H, H + 0.02)       # side of the windscreen
        sd("dark", 8.93, 9.97, 1.97, 2.88, H - 0.004, H + 0.012)
        sd("glass", 8.95, 9.95, 2.0, 2.85, H, H + 0.02)         # front door window
        sd("dark", 7.67, 8.83, 1.97, 2.88, H - 0.004, H + 0.012)
        sd("glass", 7.7, 8.8, 2.0, 2.85, H, H + 0.02)           # crew window
        sd("dark", 8.88, 8.92, 1.2, 2.9, H, H + 0.015)           # door gaps
        sd("dark", 7.58, 7.62, 1.2, 2.9, H, H + 0.015)
        sd("metal", 8.15, 8.65, 1.45, 1.51, H, H + 0.02)         # handle strip
        sd("dark", 7.65, 8.25, 0.62, 0.7, H - 0.02, H + 0.1)      # entry steps, either side of the front wheel
        sd("dark", 9.55, 10.0, 0.62, 0.7, H - 0.02, H + 0.1)
        sd("dark", 7.58, 7.62, 0.62, 1.2, H, H + 0.015)           # the door gap runs down the skirt
        # Mirror on a short arm: the outer edge is the 2.5 m overall width.
        sd("dark", 10.03, 10.1, 2.55, 2.6, H, H + 0.05)
        sd("chrome", 9.95, 10.25, 2.4, 2.8, H + 0.05, 1.25)
        for a in (0.6, 4.9, 7.3, 10.2):                          # side marker lights
            sd("amber", a - 0.08, a + 0.08, 1.24, 1.3, H, H + 0.02)
    # Four roller shutters a side: ribbed, with a top rail and a handle.
    for a0, w in ((0.35, 1.35), (1.9, 1.35), (3.45, 1.35), (5.05, 1.7)):
        for s in (-1, 1):
            g.box("chrome", a0, a0 + w, s * H, s * (H + 0.02), 1.62, 2.82)
            g.box("white", a0 + 0.12, a0 + w - 0.12, s * (H + 0.02), s * (H + 0.03), 1.66, 1.73)
            for i in range(1, 10):
                y = 1.72 + 0.11 * i
                g.box("dark", a0 + 0.02, a0 + w - 0.02, s * (H + 0.02), s * (H + 0.028), y, y + 0.012)
            g.box("dark", a0 + w - 0.25, a0 + w - 0.1, s * (H + 0.02), s * (H + 0.04), 1.75, 1.82)
    # Roof: blue light bar on the cab (kept exact for Beacons.gd), tank hatch, deck gun.
    g.box("dark", 9.74, 10.19, -0.95, 0.95, 3.0, 3.1)   # at the front edge of the cab roof
    g.box("ems", 9.762, 10.17, -0.85, -0.1, 3.1, 3.28)
    g.box("ems", 9.762, 10.17, 0.1, 0.85, 3.1, 3.28)
    g.box("accent", 9.762, 10.17, -0.1, 0.1, 3.1, 3.24)  # centre lamp (gear colour)
    rear_beacons(b, 0.57, 3.0 * GT_UH, 5.2)
    air_horns(g, 9.69, 0.3, 3.0, lift=0.14)             # compressed-air horns behind the light bar, raised over it
    g.box("chrome", 4.2, 5.4, -0.5, 0.5, 3.0, 3.12)    # big tank hatch
    g.box("white", 4.3, 5.3, -0.4, 0.4, 3.12, 3.14)
    g.box("dark", 4.7, 4.9, -0.12, 0.12, 3.14, 3.19)   # hatch handle
    g.sides("chrome", 5.7, 6.9, 1.0, 1.02, 3.0, 3.1)   # roof rails
    g.sides("chrome", 5.7, 6.9, 1.0, 1.02, 3.1, 3.12)
    # Roof bay for the hose reel (a 0.8..2.5): plate and four corner posts. The reel itself is
    # engine_gtlf_reel and leaves with the hose crew.
    g.box("dark", 0.8, 2.5, -0.7, 0.7, 3.0, 3.05)
    for a in (0.85, 2.45):
        for l in (-0.65, 0.65):
            g.box("metal", a - 0.04, a + 0.04, l - 0.04, l + 0.04, 3.05, 3.25)
    # Deck gun: base and pedestal; the barrel that swivels on it is engine_gtlf_gun.
    g.box("white", 3.0, 3.5, -0.25, 0.25, 3.0, 3.16)
    g.cyl("metal", 3.25, 0.0, 3.2, 0.12, 0.12, "y", 12)
    # Rear: tail panel with the shutter, chevrons (yellow with red stripes, none past the panel
    # edges), tail lights, plate and bumper.
    g.box("chrome", 0.04, 0.05, -1.0, 1.0, 1.55, 2.75)
    for i in range(1, 12):
        y = 1.6 + 0.1 * i
        g.box("dark", 0.0, 0.04, -0.98, 0.98, y, y + 0.012)
    g.box("hivis", 0.01, 0.04, -H, H, 1.05, 1.45)
    for k in range(7):
        x = -H + 0.38 * k
        quad = [(x, 1.05), (x + 0.19, 1.05), (x + 0.38, 1.45), (x + 0.19, 1.45)]
        clipped = _clip_l(quad, -H, H)
        if len(clipped) >= 3:
            g.poly("red", clipped, 0.0, 0.015)
    # Tail lights low beside the plate, standing proud of the bumper (the rear beacons are Beacons.gd's).
    g.sides("light", -0.03, 0.01, 0.85, 1.1, 0.66, 0.89)
    g.sides("reverse", -0.03, 0.01, 0.42, 0.58, 0.66, 0.89)
    g.box("chrome", 0.0, 0.14, -1.2, 1.2, 0.6, 0.95)      # rear bumper
    g.box("white", 0.0, 0.01, -0.3, 0.3, 0.68, 0.86)      # plate
    g.sides("amber", -0.03, 0.01, 0.6, 0.85, 0.66, 0.89)
    # Details: wheel nuts, parked wipers, front plate beside the winch, access ladder up the back,
    # rear work lamps, fuel tank and battery box, fold-down steps under the shutters, grab
    # handles at the crew doors, aerial.
    for a in (2.2, 3.6, 8.9):
        for s in (-1, 1):
            wheel_studs(g, a, 1.175, 0.52, 0.16, s)
    parked_wipers(g, 10.385, 1.0, 1.93)
    number_plate(g, 10.44, 1, 0.7, w=0.45, hh=0.1, lc=-0.65)
    rear_ladder(g, 0.0, 0.55, 0.85, 1.5, 3.0, depth=0.03)  # no further back than the tail lights
    for s in (-1, 1):
        g.box("lamp", -0.03, 0.0, s * 0.62, s * 0.92, 2.8, 2.9)               # rear work lamps
        grab_handle(g, 7.45, H, 1.5, 2.6, s)
        for a0, w in ((0.35, 1.35), (1.9, 1.35), (3.45, 1.35), (5.05, 1.7)):
            g.box("dark", a0 + 0.1, a0 + w - 0.1, s * H, s * (H + 0.1), 1.3, 1.36)  # fold-down step
    fuel_tank(g, 4.6, 6.0, 0.7, 1.05, 0.45, 0.9, -1)
    g.box("dark", 4.6, 5.4, 0.7, 1.05, 0.5, 0.9)                              # battery box
    g.box("metal", 4.65, 5.35, 1.05, 1.055, 0.55, 0.85)
    antenna(g, 9.0, 0.8, 3.0, length=0.28)
    return b.finish(coll)


# Swivel pivot of the GTLF's deck gun (metres a, l, h): the top of its pedestal.
GT_GUN_PIVOT = (3.25, 0.0, 3.26)


def engine_gtlf_gun(coll, name="engine_gtlf_gun"):
    """The GTLF's deck gun, drawn around its swivel pivot (GT_GUN_PIVOT) and placed there: swivel
    head, barrel rising toward the nose, nozzle top at the 3.4 m roof line (GT_DECK_GUN_TIP).
    fire_engine.gd turns and tilts it toward the target."""
    global STRETCH
    STRETCH = None
    b = Builder(name)
    g = GtlfDraw(b)
    a, l, h = GT_GUN_PIVOT
    piv = Vector((l * GT_U, h * GT_UH, g.z(a)))
    b.offset = -piv
    g.cyl("chrome", 3.25, 0.0, 3.27, 0.09, 0.08, "y", 12)    # swivel head
    g.box("metal", 3.2, 4.2, -0.08, 0.08, 3.18, 3.3, rx=7.0)  # barrel tilted up toward -Z
    g.cyl("chrome", 4.28, 0.0, GT_DECK_GUN_TIP[1] / GT_UH, 0.058 / GT_U, 0.16, "z", 12, r2=0.043 / GT_U)  # nozzle
    ob = b.finish(coll)
    ob.location = bl(piv)
    return ob


def engine_gtlf_reel(coll, name="engine_gtlf_reel"):
    """The GTLF's hose reel in engine space: a flat drum of hose lying in the roof bay at a 0.8..2.5 m
    (the bay's plate and posts belong to engine_gtlf). Shown while the hose crew is aboard."""
    global STRETCH
    STRETCH = None
    b = Builder(name)
    g = GtlfDraw(b)
    a, r = 1.65, 0.62
    g.cyl("accent", a, 0.0, 3.17, r, 0.24, "y", 28)          # hose wound on the drum (gear colour)
    g.cyl("chrome", a, 0.0, 3.3, r + 0.04, 0.03, "y", 28)    # top flange
    g.cyl("chrome", a, 0.0, 3.07, r + 0.04, 0.03, "y", 28)   # bottom flange
    g.cyl("metal", a, 0.0, 3.35, 0.2, 0.08, "y", 14)         # hub boss
    g.box("chrome", a, a + 0.5, -0.04, 0.04, 3.32, 3.36)     # crank arm
    g.cyl("red", a + 0.5, 0.0, 3.38, 0.05, 0.04, "y", 8)     # crank grip
    return b.finish(coll)


# ---------------------------------------------------------------- 1990s (LF 8/6) and oldtimer (LF 16-TS) engines

# Both are drawn directly at real size from the approved model sheet (metres: a = along the
# vehicle from the tail, l = across from the centre line, h = height), not stretched from the
# generic engine. 0.6 u per metre in every direction, so the sheet's 7.5 x 2.5 x 3.0 m (LF 8/6)
# and 7.0 x 2.4 x 2.8 m (LF 16-TS) are exactly VEHICLE_SIZE (the LF 8/6's beacons reach 3.12 m:
# VEHICLE_SIZE height 1.88 u). Wherever the sheet is wider or
# taller than that, the model keeps inside the size (body and wings narrower, roof gear lower);
# only the LF 16-TS's tall beacon rises above its 2.8 m, to 3.04 m (VEHICLE_SIZE height 1.83 u).
EN_U = 0.6
# Game code places things on these models with D.vehicle_point(): the base-drawing points of the
# beacon lamps and the rear axle map through a fit [sx, sy, sz, dz] instead of a stretch
# (D.VEHICLE_STRETCH). The lamps are drawn from the same fit, so they cannot drift apart:
# LF 8/6: two beacons side by side on the cab roof (a 5.60..5.84 m, h 2.82..2.99 m, 0.09..0.75 m
# off centre); rear axle at a 1.5 m.
LF8_FIT = (1.32, 1.675, 1.8282, 1.5805)
# The LF 8/6's two beacons are round domes at the front corners of the cab roof: a along the vehicle,
# l across (the fit's lamp boxes now only place the rear axle).
LF8_DOME_A, LF8_DOME_L = 7.15, 0.9
# LF 16-TS: one tall beacon on the cab roof (a 5.07 m; the fit's lamp boxes only place the rear
# axle); rear axle at a 1.4 m.
LF16_FIT = (0.25, 1.585, 1.5899, 1.4799)
# The base drawing's lamp boxes (Beacons.LAMPS["engine"]): [left min, left max, right min, right max].
ENGINE_BASE_LAMPS = ((-0.34, 1.01, -0.84), (-0.04, 1.07, -0.76), (0.04, 1.01, -0.84), (0.34, 1.07, -0.76))


def fit_point(fit, p):
    """Base-drawing point -> model point, the way D.vehicle_point does."""
    return (p[0] * fit[0], p[1] * fit[1], p[2] * fit[2] + fit[3])


class EngineDraw:
    """Metre-based drawing helpers over a Builder for the two older engines (see the note above)."""

    def __init__(self, b, length_m):
        self.b = b
        self.length = length_m

    def z(self, a):
        return -VEHICLE_NOSE + (self.length - a) * EN_U

    def box(self, part, a0, a1, l0, l1, h0, h1, rx=0.0):
        l0, l1 = sorted((l0, l1))
        self.b.box(part, l0 * EN_U, l1 * EN_U, h0 * EN_U, h1 * EN_U, self.z(a1), self.z(a0), rx=rx)

    def sides(self, part, a0, a1, l0, l1, h0, h1):
        """The same box on both sides of the centre line (l0, l1 measured outwards)."""
        for s in (-1, 1):
            self.box(part, a0, a1, s * l0, s * l1, h0, h1)

    def cyl(self, part, a, l, h, r_m, length_m, axis, segs=16, r2=None):
        self.b.cyl(part, (l * EN_U, h * EN_U, self.z(a)), r_m * EN_U, length_m * EN_U, axis, segs,
                   r2=None if r2 is None else r2 * EN_U)

    def sphere(self, part, a, l, h, r_m, sy=1.0):
        self.b.sphere(part, (l * EN_U, h * EN_U, self.z(a)), r_m * EN_U, sy, 14, 8)

    def poly(self, part, pts_lh, a0, a1):
        """Flat mark: polygon of (l, h) metres, from a0 to a1 along the vehicle."""
        self.b.prism_z(part, [(l * EN_U, h * EN_U) for l, h in pts_lh], self.z(a1), self.z(a0))

    def prism_x(self, part, pts_ah, l0, l1):
        """Prism across the vehicle: the polygon of (a, h) metres seen from the side, from l0 to l1."""
        b = self.b
        rings = [[b.bm.verts.new(bl(b._xf((l * EN_U, h * EN_U, self.z(a))))) for a, h in pts_ah] for l in (l0, l1)]
        n = len(pts_ah)
        faces = [b.bm.faces.new(rings[0]), b.bm.faces.new(rings[1][::-1])]
        for i in range(n):
            faces.append(b.bm.faces.new((rings[0][i], rings[0][(i + 1) % n], rings[1][(i + 1) % n], rings[1][i])))
        bmesh.ops.recalc_face_normals(b.bm, faces=faces)
        b._tag(rings[0] + rings[1], part)

    def lamps(self, fit, part="ems"):
        """The beacon lamps, as the fit places them (model units, already real size)."""
        for k in range(2):
            lo = fit_point(fit, ENGINE_BASE_LAMPS[k * 2])
            hi = fit_point(fit, ENGINE_BASE_LAMPS[k * 2 + 1])
            self.b.box(part, lo[0], hi[0], lo[1], hi[1], lo[2], hi[2])

    def wheel(self, a, l, r_m, rim=True):
        """Tyre with dark disc, chrome rim and hub on the outside of side l (centre height r_m)."""
        s = 1 if l > 0 else -1
        self.cyl("tire", a, l, r_m, r_m, 0.28, "x", 20)
        if rim:
            x = abs(l) + 0.14
            self.cyl("dark", a, s * (x + 0.005), r_m, r_m * 0.68, 0.02, "x", 16)
            self.cyl("chrome", a, s * (x + 0.015), r_m, r_m * 0.46, 0.02, "x", 16)
            self.cyl("metal", a, s * (x + 0.025), r_m, 0.09, 0.02, "x", 10)
            wheel_studs(self, a, x + 0.025, r_m, r_m * 0.32, s)


def engine_lf8(coll, name="engine_lf8"):
    """1990s engine (LF 8/6, the secret 'Wilhelm') facing -Z, 7.5 x 2.5 x 3.0 m: flat-front crew cab with
    two blue beacons, three roller shutters a side, orange roof box with a bay for the hose reel
    (engine_lf8_reel), white bumper and sill, yellow chevrons. No deck gun. Same part names as engine()."""
    global STRETCH
    STRETCH = None  # drawn at real size
    b = Builder(name)
    g = EngineDraw(b, 7.5)
    H = 1.15           # body half width: the mirrors reach 1.25, the 2.5 m of the sheet
    F = 7.38           # cab front; the bumper ends the 7.5 m
    # Chassis, axles (a 1.5 / 5.9 m) and wheels.
    g.box("dark", 0.2, 7.2, -0.9, 0.9, 0.55, 0.85)
    for a in (1.5, 5.9):
        g.box("dark", a - 0.12, a + 0.12, -1.0, 1.0, 0.42, 0.62)
        for s in (-1, 1):
            g.wheel(a, s * 1.0, 0.5)
    g.sides("dark", 2.08, 2.14, 0.85, 1.04, 0.2, 0.75)  # mud flaps behind the rear wheels
    # Rear body and cab (a 4.9..5.02 m is the dark seam between them), roof slab.
    g.box("red", 0.04, 4.9, -H, H, 0.85, 2.75)
    g.box("dark", 4.9, 5.02, -H + 0.05, H - 0.05, 0.85, 2.75)
    g.box("red", 5.02, F, -H, H, 0.85, 2.75)
    side_skirts(g, H, 0.14, 4.9, 0.62, 0.85)
    side_skirts(g, H, 5.02, F, 0.62, 0.85)
    g.box("red", 0.04, F - 0.04, -H + 0.04, H - 0.04, 2.75, 2.82)    # roof, framed by a dark trim
    g.sides("dark", 0.0, F, H - 0.04, H - 0.01, 2.75, 2.82)
    g.box("dark", F - 0.04, F - 0.01, -H + 0.04, H - 0.04, 2.75, 2.82)
    g.box("dark", 0.0, 0.04, -H + 0.04, H - 0.04, 2.75, 2.82)
    # White sill and the yellow / black side stripe, both sides.
    g.sides("white", 0.14, F, H, H + 0.012, 0.62, 0.72)
    g.sides("hivis", 0.04, F, H, H + 0.014, 0.95, 1.11)
    g.sides("dark", 0.04, F, H, H + 0.016, 1.03, 1.07)
    # Front: windscreen, grille with the sign panel, headlamps, white bumper, yellow corner chevrons.
    g.box("dark", F, F + 0.012, -1.1, 1.1, 1.67, 2.58)
    g.box("glass", F + 0.012, F + 0.02, -1.05, 1.05, 1.7, 2.55)
    g.box("dark", F + 0.012, F + 0.024, -0.02, 0.02, 1.7, 2.55)  # mullion
    g.box("dark", F, F + 0.012, -0.8, 0.8, 1.05, 1.6)
    for y in (1.1, 1.18, 1.26):
        g.box("chrome", F + 0.012, F + 0.02, -0.75, 0.75, y, y + 0.03)
    g.box("white", F + 0.012, F + 0.02, -0.8, 0.8, 1.35, 1.53)  # sign panel
    g.sides("lamp", F, F + 0.03, 0.88, 1.12, 1.1, 1.35)
    g.box("white", F - 0.04, 7.5, -1.2, 1.2, 0.55, 0.9)
    for s in (-1, 1):
        g.poly("hivis", [(s * H, 0.9), (s * 0.9, 0.9), (s * H, 1.4)], F, F + 0.012)  # front corner chevrons
        g.prism_x("hivis", [(F - 0.2, 0.9), (F, 0.9), (F, 1.5), (F - 0.2, 1.1)], s * H, s * (H + 0.016))  # side chevrons
    # Three roller shutters a side: ribbed, with a yellow band and a handle.
    for a0, w in ((0.3, 1.4), (1.85, 1.5), (3.5, 1.3)):
        for s in (-1, 1):
            g.box("chrome", a0, a0 + w, s * H, s * (H + 0.02), 1.3, 2.5)
            g.box("hivis", a0, a0 + w, s * H, s * (H + 0.024), 1.3, 1.38)
            for i in range(11):
                y = 1.4 + 0.1 * i
                g.box("dark", a0 + 0.02, a0 + w - 0.02, s * (H + 0.02), s * (H + 0.028), y, y + 0.012)
            g.box("metal", a0 + w - 0.3, a0 + w - 0.12, s * (H + 0.02), s * (H + 0.04), 1.45, 1.52)
    # Cab side windows, door gaps, handles, entry step, mirror on an arm and a round spotlight.
    for s in (-1, 1):
        def sd(part, a0, a1, h0, h1, l0=H, l1=H + 0.012):
            g.box(part, a0, a1, s * l0, s * l1, h0, h1)
        for a0, a1 in ((5.2, 6.15), (6.25, 7.2)):
            sd("dark", a0 - 0.03, a1 + 0.03, 1.67, 2.58, H - 0.004, H + 0.012)
            sd("glass", a0, a1, 1.7, 2.55, H, H + 0.02)
        for a in (5.08, 6.2):
            sd("dark", a, a + 0.04, 0.97, 2.75, H, H + 0.015)  # door gaps
        for a0, a1 in ((5.95, 6.12), (7.0, 7.17)):
            sd("metal", a0, a1, 1.5, 1.55, H, H + 0.025)
        sd("dark", 6.52, 7.15, 0.62, 0.7, H - 0.02, H + 0.1)  # entry step
        sd("dark", 7.24, 7.3, 2.1, 2.17, H, 1.2)             # mirror arm
        sd("chrome", 7.2, 7.36, 1.95, 2.4, 1.17, 1.25)       # mirror, turned to look back along the side
        g.cyl("lamp", 7.28, s * H, 2.5, 0.09, 0.14, "z", 12)  # spotlight
    # Roof: orange box on a dark rack, bay for the hose reel, two blue beacons on the cab.
    g.box("dark", 0.1, 4.9, -1.05, 1.05, 2.82, 2.88)
    g.box("board", 0.2, 3.15, -1.0, 1.0, 2.82, 2.99)
    g.box("dark", 3.25, 4.8, -0.78, 0.78, 2.82, 2.86)          # reel bay plate
    for a in (3.3, 4.75):
        for l in (-0.74, 0.74):
            g.box("metal", a - 0.04, a + 0.04, l - 0.04, l + 0.04, 2.86, 2.99)  # corner posts
    # Two big turning beacons at the front corners of the cab roof, as on the reference photo
    # (LF8_DOME_*; Beacons.DOMES lays the turning lamps over the glass): a black foot and a tall blue
    # glass, 0.3 m across. Between them the grey horn housing, three horn bells facing forward.
    for s in (-1, 1):
        g.cyl("dark", LF8_DOME_A, s * LF8_DOME_L, 2.85, 0.16, 0.06, "y", 20)
        g.cyl("ems", LF8_DOME_A, s * LF8_DOME_L, 3.0, 0.15, 0.24, "y", 20, r2=0.14)
    g.box("metal", 6.95, 7.25, -0.45, 0.45, 2.82, 3.0)
    for l in (-0.27, 0.0, 0.27):
        g.cyl("chrome", 7.26, l, 2.91, 0.075, 0.03, "z", 14)  # horn bell rim
        g.cyl("dark", 7.27, l, 2.91, 0.055, 0.012, "z", 14)   # its mouth
    # Rear: roller shutter, yellow stripe, white bumper, tail lights, plate.
    g.box("chrome", 0.0, 0.04, -1.0, 1.0, 1.3, 2.5)
    for i in range(11):
        y = 1.4 + 0.1 * i
        g.box("dark", 0.0, 0.045, -0.98, 0.98, y, y + 0.012)
    g.box("hivis", 0.0, 0.05, -1.0, 1.0, 1.3, 1.38)
    g.box("hivis", 0.0, 0.04, -H, H, 0.95, 1.11)
    g.box("dark", 0.0, 0.045, -H, H, 1.03, 1.07)
    g.box("white", 0.0, 0.14, -1.2, 1.2, 0.55, 0.85)
    g.sides("light", 0.0, 0.05, 0.92, 1.12, 2.3, 2.58)
    g.sides("reverse", 0.0, 0.05, 1.02, 1.12, 2.18, 2.28)
    g.box("white", 0.0, 0.15, -0.3, 0.3, 0.6, 0.78)
    # Details: parked wipers, front plate, access ladder up the back, rear work lamps, fuel tank,
    # grab handles at the windscreen pillars, side markers on the sill, aerial.
    parked_wipers(g, F + 0.02, 1.0, 1.73)
    number_plate(g, 7.5, 1, 0.64)
    rear_ladder(g, 0.0, 0.42, 0.72, 1.0, 2.8, depth=0.04)
    for s in (-1, 1):
        g.box("lamp", -0.03, 0.0, s * 0.55, s * 0.85, 2.62, 2.72)            # rear work lamps
        grab_handle(g, 7.26, H, 1.6, 2.4, s)
        for a in (0.5, 3.0, 4.6):
            g.box("amber", a - 0.06, a + 0.06, s * H, s * (H + 0.016), 0.64, 0.7)
    fuel_tank(g, 2.5, 3.5, 0.75, 1.05, 0.48, 0.84, -1)
    antenna(g, 5.4, 0.8, 2.82, length=0.3)  # up to the beacons' 3.12 m
    return b.finish(coll)


def engine_lf8_reel(coll, name="engine_lf8_reel"):
    """The LF 8/6's hose reel in engine space: a flat drum of hose lying in the roof bay at a 3.25..4.8 m
    (the bay's plate and posts belong to engine_lf8). Shown while the hose crew is aboard."""
    global STRETCH
    STRETCH = None
    b = Builder(name)
    g = EngineDraw(b, 7.5)
    a, r = 4.02, 0.7
    g.cyl("accent", a, 0.0, 2.925, r, 0.09, "y", 28)          # hose wound on the drum (gear colour)
    g.cyl("chrome", a, 0.0, 2.975, r + 0.03, 0.03, "y", 28)   # top flange
    g.cyl("chrome", a, 0.0, 2.875, r + 0.03, 0.03, "y", 28)   # bottom flange
    g.cyl("metal", a, 0.0, 2.98, 0.18, 0.02, "y", 14)         # hub boss
    return b.finish(coll)


def engine_lf16(coll, name="engine_lf16"):
    """Oldtimer engine (LF 16-TS) facing -Z, 7.0 x 2.4 x 2.8 m: round bonnet nose with round headlamps and
    big wings, hinged locker flaps instead of roller shutters, wooden ladder on the roof, one blue dome.
    Same part names as engine(); the hose reel is engine_lf16_reel."""
    global STRETCH
    STRETCH = None  # drawn at real size
    b = Builder(name)
    g = EngineDraw(b, 7.0)
    HB, HC, HN = 1.1, 1.02, 0.9   # half widths: rear body, cab, bonnet (the wings reach 1.2)
    NOSE = 6.95                    # bonnet end; lamps and grille reach the 7.0 m
    # Chassis, axles (a 1.4 / 5.8 m) and wheels.
    g.box("dark", 0.2, 6.6, -0.85, 0.85, 0.55, 0.85)
    for a in (1.4, 5.8):
        g.box("dark", a - 0.12, a + 0.12, -0.95, 0.95, 0.4, 0.58)
        for s in (-1, 1):
            g.wheel(a, s * 0.96, 0.47)
    # Rear body, seam, cab and the round bonnet nose.
    g.box("red", 0.04, 4.3, -HB, HB, 0.85, 2.7)
    g.box("dark", 4.3, 4.4, -1.0, 1.0, 0.85, 2.7)
    g.box("red", 4.4, 5.9, -HC, HC, 0.85, 2.7)
    g.prism_x("red", [(5.9, 0.85), (5.9, 1.8), (6.4, 1.75), (NOSE, 1.32), (NOSE, 0.85)], -HN, HN)
    # White sill along the whole side, thin stripe along the body.
    g.sides("white", 0.04, 4.3, HB, HB + 0.012, 0.85, 0.95)
    g.sides("white", 4.4, 5.9, HC, HC + 0.012, 0.85, 0.95)
    g.sides("white", 5.9, NOSE, HN, HN + 0.012, 0.85, 0.95)
    g.sides("white", 0.04, 4.3, HB, HB + 0.012, 1.0, 1.06)
    # Front of the cab: windscreen above the bonnet, wings with a headlamp fin, running boards.
    g.box("dark", 5.9, 5.912, -0.95, 0.95, 1.8, 2.6)
    g.box("glass", 5.912, 5.92, -0.9, 0.9, 1.85, 2.55)
    g.box("dark", 5.912, 5.924, -0.02, 0.02, 1.85, 2.55)
    for s in (-1, 1):
        g.box("red", 5.3, 6.3, s * 0.95, s * 1.2, 1.0, 1.08)    # wing over the front wheel
        g.box("red", 5.95, 6.25, s * 0.92, s * 1.2, 0.85, 1.65)  # wing front
        g.box("dark", 1.95, 5.25, s * 1.1, s * 1.2, 0.7, 0.78)   # running board
        g.box("red", 0.85, 1.95, s * 0.95, s * 1.2, 1.0, 1.08)   # wing over the rear wheel
    # Radiator, headlamps, white bumper, bell.
    g.box("dark", NOSE - 0.015, NOSE + 0.005, -0.4, 0.4, 0.92, 1.25)
    for y in (1.0, 1.1, 1.18):
        g.box("chrome", NOSE, NOSE + 0.008, -0.36, 0.36, y, y + 0.03)
    for s in (-1, 1):
        g.cyl("chrome", 6.94, s * 0.75, 1.1, 0.17, 0.12, "z", 16)
        g.cyl("lamp", 6.96, s * 0.75, 1.1, 0.14, 0.08, "z", 16)
    g.box("white", 6.86, 7.0, -1.1, 1.1, 0.5, 0.8)
    g.cyl("dark", 6.55, 0.0, 1.68, 0.02, 0.1, "y", 6)
    g.cyl("hivis", 6.55, 0.0, 1.78, 0.1, 0.14, "y", 12, r2=0.05)
    # Cab side windows, door gaps, hinged locker flaps (outlined, with a handle).
    for s in (-1, 1):
        def sd(part, a0, a1, h0, h1, l0, l1):
            g.box(part, a0, a1, s * l0, s * l1, h0, h1)
        sd("dark", 4.47, 5.73, 1.62, 2.43, HC - 0.004, HC + 0.012)
        sd("glass", 4.5, 5.7, 1.65, 2.4, HC, HC + 0.02)
        sd("dark", 5.78, 5.82, 0.85, 1.85, HC, HC + 0.015)
        sd("dark", 4.4, 4.44, 0.85, 2.7, HC, HC + 0.015)
        sd("chrome", 5.45, 5.62, 1.45, 1.5, HC, HC + 0.025)  # door handle
        for a0, w in ((0.25, 1.3), (1.7, 1.3), (3.15, 1.0)):
            sd("chrome", a0, a0 + w, 1.2, 2.35, HB, HB + 0.02)
            for ha, hb, ya, yb in ((a0, a0 + w, 1.2, 1.235), (a0, a0 + w, 2.315, 2.35), (a0, a0 + 0.035, 1.2, 2.35),
                                   (a0 + w - 0.035, a0 + w, 1.2, 2.35)):
                sd("dark", ha, hb, ya, yb, HB, HB + 0.026)
            sd("dark", a0 + w - 0.2, a0 + w - 0.1, 1.7, 1.82, HB, HB + 0.04)
    # Roof: wooden ladder on brackets, equipment tray, hose-reel mount, one blue dome on the cab.
    for a in (0.5, 2.6, 4.7):
        g.box("dark", a - 0.05, a + 0.05, -0.37, 0.37, 2.7, 2.74)
    for s in (-1, 1):
        g.box("wood", 0.4, 4.8, s * 0.3, s * 0.36, 2.74, 2.82)
    for i in range(16):
        a = 0.4 + 0.28 * i
        g.box("wood", a, a + 0.04, -0.36, 0.36, 2.74, 2.78)
    g.box("metal", 1.2, 2.2, -0.9, -0.4, 2.7, 2.76)             # equipment tray
    g.box("dark", 1.2, 2.2, 0.4, 0.95, 2.7, 2.73)               # reel mount plate
    g.box("dark", 4.9, 5.24, -0.14, 0.14, 2.7, 2.72)
    # Tall blue beacon: chrome foot, blue glass and a chrome cap; the compressed-air horns beside it.
    g.cyl("chrome", 5.07, 0.0, 2.745, 0.16, 0.05, "y", 20)   # same size as the LF 8/6's beacons
    g.cyl("ems", 5.07, 0.0, 2.89, 0.15, 0.24, "y", 20, r2=0.14)
    g.cyl("chrome", 5.07, 0.0, 3.025, 0.13, 0.03, "y", 20)
    air_horns(g, 5.3, 0.42, 2.72, length=0.36, r_back=0.025, r_bell=0.055)
    # Rear: hinged flap, white bumper, tail lights.
    g.box("chrome", 0.0, 0.04, -0.9, 0.9, 1.2, 2.2)
    g.box("dark", 0.0, 0.045, -0.9, 0.9, 1.2, 1.235)
    g.box("dark", 0.0, 0.045, -0.9, 0.9, 2.165, 2.2)
    g.box("dark", 0.0, 0.045, -0.02, 0.02, 1.2, 2.2)
    g.box("white", 0.0, 0.14, -1.2, 1.2, 0.5, 0.8)
    g.sides("light", 0.0, 0.05, 0.9, 1.1, 2.25, 2.5)
    g.sides("reverse", 0.0, 0.05, 0.9, 1.1, 2.13, 2.23)
    # Details: mirrors on arms, parked wipers, blank plates, sidelights on the wings, a semaphore
    # indicator on each cab side, grab handles, a spotlight at the windscreen.
    for s in (-1, 1):
        g.box("dark", 5.8, 5.86, s * HC, s * 1.12, 2.0, 2.04)                # mirror arm
        g.box("chrome", 5.76, 5.86, s * 1.1, s * 1.15, 1.85, 2.15)           # mirror
        g.sphere("lamp", 6.1, s * 1.06, 1.69, 0.06)                          # sidelight on the wing
        g.box("amber", 4.8, 4.95, s * HC, s * (HC + 0.02), 2.47, 2.52)       # semaphore indicator
        grab_handle(g, 4.48, HC, 1.0, 1.6, s)
    g.cyl("chrome", 5.86, -0.98, 2.62, 0.08, 0.1, "z", 12)                   # spotlight
    g.cyl("lamp", 5.92, -0.98, 2.62, 0.065, 0.02, "z", 12)
    parked_wipers(g, 5.92, 0.88, 1.88)
    number_plate(g, 7.0, 1, 0.58, w=0.5)
    number_plate(g, 0.0, -1, 0.56, w=0.5)
    return b.finish(coll)


def engine_lf16_reel(coll, name="engine_lf16_reel"):
    """The LF 16-TS's hose reel in engine space: a small flat drum on its mount plate on the roof,
    beside the ladder at a 1.2..2.2 m (the plate belongs to engine_lf16). Shown while the hose crew is aboard."""
    global STRETCH
    STRETCH = None
    b = Builder(name)
    g = EngineDraw(b, 7.0)
    a, l, r = 1.7, 0.68, 0.25
    g.cyl("accent", a, l, 2.77, r, 0.05, "y", 22)           # hose wound on the drum (gear colour)
    g.cyl("chrome", a, l, 2.81, r + 0.02, 0.02, "y", 22)    # top flange
    g.cyl("chrome", a, l, 2.735, r + 0.02, 0.02, "y", 22)   # bottom flange
    g.cyl("metal", a, l, 2.82, 0.07, 0.02, "y", 10)         # hub boss
    return b.finish(coll)


# ---------------------------------------------------------------- Horse carriage with a manual pump (about 1898)

# Drawn directly in game units (0.6 u per metre) in engine space: the horses' noses reach -VEHICLE_NOSE, the
# men on the rear steps end at HC_TAIL (D.VEHICLE_SIZE engine_horse). The horses are not part of the carriage mesh.
HC_FRONT, HC_REAR = (0.98, 0.26), (2.18, 0.38)   # axles: (z, wheel radius)
HC_WHEEL_X = 0.47
HC_PUMP = (0.0, 0.92, 1.66)                      # pivot of the pump's beam (scripts/units/horse_carriage.gd PUMP_AT)
HC_TAIL = 3.2
HC_STEP = (0.34, 0.36, 3.08)                      # rear steps: x of each man, top of the step, z he stands at
HC_RAIL = (0.96, 2.76)                           # grab rail in front of them: (y, z), where their hands are


def spoked_wheel(b, x, z, r, spokes=10):
    """Open wooden wheel rolling along Z: an iron tyre ring, a wooden rim, spokes and a brass hub cap."""
    half, seg = 0.026, 24
    b.wheels.append(((x, r, z), r, half))
    for part, r0, r1, w in (("tire", r - 0.024, r, half), ("spoke", r - 0.06, r - 0.022, half * 0.85)):
        rings = []
        for rad, dx in ((r0, -w), (r1, -w), (r1, w), (r0, w)):
            rings.append([b.bm.verts.new(bl((x + dx, r + rad * math.sin(2 * math.pi * i / seg),
                                             z + rad * math.cos(2 * math.pi * i / seg)))) for i in range(seg)])
        faces = []
        for k in range(4):
            p, q = rings[k], rings[(k + 1) % 4]
            for i in range(seg):
                j = (i + 1) % seg
                faces.append(b.bm.faces.new((p[i], p[j], q[j], q[i])))
        bmesh.ops.recalc_face_normals(b.bm, faces=faces)
        b._tag([v for ring in rings for v in ring], part)
    for i in range(spokes):
        a = 2 * math.pi * i / spokes
        m = b.mark()
        b.box("spoke", x - 0.012, x + 0.012, r + 0.03, r + r - 0.045, z - 0.013, z + 0.013)
        cs, sn = math.cos(a), math.sin(a)
        b.transform_since(m, lambda g: (g[0], r + (g[1] - r) * cs - (g[2] - z) * sn, z + (g[1] - r) * sn + (g[2] - z) * cs))
    s = 1 if x > 0 else -1
    b.cyl("spoke", (x, r, z), 0.05, half * 2.0, "x", 12)
    b.cyl("metal", (x + s * 0.035, r, z), 0.032, 0.03, "x", 10)


def engine_horse(coll, name="engine_horse"):
    """Horse carriage facing -Z: pole between the horses, driver's bench with lanterns and a hand bell, the
    pump's tub with its air dome, side rails and the reel's bracket at the back."""
    global STRETCH
    STRETCH = None
    b = Builder(name)
    b.arches = False
    for z, r in (HC_FRONT, HC_REAR):
        b.box("dark", -HC_WHEEL_X, HC_WHEEL_X, r - 0.025, r + 0.025, z - 0.025, z + 0.025)
        for s in (-1, 1):
            spoked_wheel(b, s * HC_WHEEL_X, z, r, 10 if r < 0.3 else 12)
            b.box("dark", s * 0.27, s * 0.31, r + 0.02, 0.5, z - 0.03, z + 0.03)      # spring block
            b.box("dark", s * 0.265, s * 0.315, r + 0.03, r + 0.055, z - 0.2, z + 0.2)  # leaf spring
    # Pole, crossbar with the two swingletrees, frame.
    b.box("wood", -0.025, 0.025, 0.5, 0.55, -0.5, 0.95)
    b.cyl("brass", (0, 0.525, -0.5), 0.035, 0.05, "z", 10)
    b.box("wood", -0.42, 0.42, 0.5, 0.54, 0.6, 0.65)
    for s in (-1, 1):
        b.box("wood", s * 0.12, s * 0.42, 0.51, 0.545, 0.54, 0.575)
        b.box("red", s * 0.24, s * 0.31, 0.5, 0.57, 0.72, 2.6)
        b.box("brass", s * 0.31, s * 0.316, 0.525, 0.545, 0.74, 2.58)
    b.box("wood", -0.24, 0.24, 0.53, 0.56, 0.78, 2.6)
    # Footboard, box under the bench, bench with a low back.
    b.box("red", -0.34, 0.34, 0.54, 0.58, 0.62, 0.86)
    b.box("red", -0.34, 0.34, 0.54, 0.74, 0.6, 0.63, rx=-18)
    b.box("red", -0.33, 0.33, 0.56, 0.78, 0.94, 1.2)
    b.box("brass", -0.335, 0.335, 0.745, 0.76, 0.935, 1.205)
    b.box("leather", -0.36, 0.36, 0.78, 0.83, 0.9, 1.2)
    b.box("leather", -0.36, 0.36, 0.83, 1.0, 1.2, 1.24)
    for s in (-1, 1):
        # Lantern: bracket, glass, cap.
        b.box("dark", s * 0.36, s * 0.42, 0.86, 0.88, 0.98, 1.0)
        b.box("lamp", s * 0.385, s * 0.455, 0.88, 0.99, 0.955, 1.025)
        b.cyl("brass", (s * 0.42, 1.01, 0.99), 0.055, 0.05, "y", 8, r2=0.015)
        b.box("brass", s * 0.38, s * 0.46, 0.865, 0.882, 0.95, 1.03)
    # Hand bell on a post at the driver's right.
    b.cyl("brass", (0.3, 0.72, 0.68), 0.012, 0.36, "y", 8)
    b.cyl("brass", (0.3, 0.89, 0.68), 0.065, 0.09, "y", 14, r2=0.03)
    b.sphere("dark", (0.3, 0.835, 0.68), 0.018)
    # Pump: red tub with brass bands, two cylinders and the copper air dome, the beam's bearing posts.
    b.box("red", -0.29, 0.29, 0.56, 0.76, 1.32, 2.0)
    for y in (0.585, 0.73):
        b.box("brass", -0.297, 0.297, y, y + 0.018, 1.313, 2.007)
    for z in (1.5, 1.82):
        b.cyl("brass", (0, 0.79, z), 0.06, 0.08, "y", 14)
    b.cyl("brass", (-0.17, 0.85, 1.66), 0.075, 0.18, "y", 16)
    b.sphere("brass", (-0.17, 0.94, 1.66), 0.075, segs=16, rings=8)
    for s in (-1, 1):
        b.box("dark", s * 0.07, s * 0.095, 0.76, 0.96, 1.64, 1.68)
    # Couplings: suction on the left, the hand line's outlet on the right.
    for s in (-1, 1):
        b.cyl("brass", (s * 0.31, 0.65, 1.66), 0.04, 0.06, "x", 12)
    # Tool box and the reel's bracket at the back.
    b.box("red", -0.28, 0.28, 0.56, 0.7, 2.06, 2.3)
    b.box("brass", -0.03, 0.03, 0.62, 0.66, 2.3, 2.306)
    for s in (-1, 1):
        b.box("dark", s * 0.25, s * 0.28, 0.56, 0.84, 2.44, 2.5)
    # Grab rail and a small step for each of the two men riding at the back.
    rail_y, rail_z = HC_RAIL
    sx, top, sz = HC_STEP
    b.cyl("brass", (0, rail_y, rail_z), 0.016, 2 * sx + 0.36, "x", 10)
    for s in (-1, 1):
        b.box("dark", s * 0.255, s * 0.285, 0.5, 0.53, 2.56, rail_z + 0.015)            # frame extension
        b.box("dark", s * 0.255, s * 0.285, 0.5, rail_y, rail_z - 0.015, rail_z + 0.015)  # rail post
        b.box("dark", s * 0.255, s * 0.285, top - 0.05, 0.53, rail_z - 0.015, rail_z + 0.015)
        b.box("dark", s * 0.255, s * 0.285, top - 0.06, top - 0.03, rail_z - 0.015, sz + 0.06)
        b.box("wood", s * (sx - 0.15), s * (sx + 0.15), top - 0.03, top, sz - 0.14, sz + 0.11)
        b.box("brass", s * (sx - 0.15), s * (sx + 0.15), top - 0.035, top + 0.004, sz + 0.105, sz + 0.115)
    b.sphere("light", (-0.29, 0.6, 2.62), 0.028)
    b.sphere("light", (0.29, 0.6, 2.62), 0.028)
    return b.finish(coll)


def engine_horse_reel(coll):
    """The carriage's hose reel in engine space, lying across its back."""
    b = Builder("engine_horse_reel")
    c = (0.0, 0.82, 2.47)
    b.cyl("accent", c, 0.2, 0.36, "x", 20)
    for s in (-1, 1):
        b.cyl("spoke", (s * 0.19, c[1], c[2]), 0.25, 0.02, "x", 20)
        b.cyl("brass", (s * 0.21, c[1], c[2]), 0.05, 0.03, "x", 12)
    return b.finish(coll)


def engine_horse_pump(coll):
    """The pump's beam around its pivot: it rocks about X, a handle bar across each end."""
    b = Builder("engine_horse_pump")
    b.box("dark", -0.035, 0.035, -0.02, 0.03, -0.56, 0.56)
    b.cyl("brass", (0, 0, 0), 0.035, 0.24, "x", 12)
    for s in (-1, 1):
        b.cyl("metal", (0, -0.06, s * 0.16), 0.018, 0.12, "y", 8)
        b.cyl("wood", (0, 0.01, s * 0.56), 0.022, 1.02, "x", 10)
    return b.finish(coll)


def engine_horse_crew(coll):
    """The two men riding on the bench, in engine space (hidden while they are out)."""
    b = Builder("engine_horse_crew")
    for s in (-1, 1):
        figure(b, (s * 0.18, 0.38, 1.08), pose="sit", tank=False)
    b.box("leather", -0.24, -0.22, 0.97, 0.98, -0.05, 0.78)   # reins, from the driver's hands to the horses
    b.box("leather", -0.14, -0.12, 0.97, 0.98, -0.05, 0.78)
    return b.finish(coll)


def engine_horse_rear(coll):
    """The two men standing on the rear steps and holding the rail, in engine space (hidden while they are out)."""
    b = Builder("engine_horse_rear")
    for s in (-1, 1):
        figure(b, (s * HC_STEP[0], HC_STEP[1], HC_STEP[2]), pose="hold", tank=False)
    return b.finish(coll)


def horse_body(coll):
    """A draught horse's trunk facing -Z (withers 0.98 high), with collar, girth and traces. Coat = accent."""
    b = Builder("horse_body")
    b.cyl("accent", (0, 0.78, 0.02), 0.185, 0.62, "z", 14, r2=0.175)
    b.sphere("accent", (0, 0.78, -0.28), 0.19, sy=1.08, segs=14, rings=8)
    b.sphere("accent", (0, 0.8, 0.32), 0.2, sy=1.02, segs=14, rings=8)
    b.cyl("leather", (0, 0.78, 0.0), 0.194, 0.05, "z", 16)
    b.cyl("brass", (0, 0.985, 0.0), 0.02, 0.04, "y", 8)
    m = b.mark()
    b.cyl("leather", (0, 0.0, 0.0), 0.2, 0.07, "z", 16)
    b.cyl("brass", (0, 0.0, -0.04), 0.185, 0.02, "z", 16)
    cs, sn = math.cos(-0.35), math.sin(-0.35)
    b.transform_since(m, lambda g: (g[0], 0.83 + g[1] * 1.12 * cs - g[2] * sn, -0.36 + g[1] * 1.12 * sn + g[2] * cs))
    for s in (-1, 1):
        b.box("leather", s * 0.185, s * 0.2, 0.7, 0.73, -0.36, 0.72)
    return b.finish(coll)


def horse_head(coll):
    """Neck and head around the joint at the withers, looking to -Z, with mane, ears, blinkers and bridle."""
    b = Builder("horse_head")
    m = b.mark()
    b.cyl("accent", (0, 0.2, 0), 0.135, 0.46, "y", 12, r2=0.085)
    b.box("hair", -0.022, 0.022, 0.0, 0.46, 0.06, 0.125)
    cs, sn = math.cos(-0.72), math.sin(-0.72)
    b.transform_since(m, lambda g: (g[0], g[1] * cs - g[2] * sn, g[1] * sn + g[2] * cs))
    m = b.mark()
    b.cyl("accent", (0, 0, -0.12), 0.062, 0.3, "z", 12, r2=0.09)
    b.sphere("accent", (0, 0.005, 0.03), 0.092, segs=12, rings=8)
    b.sphere("dark", (0, -0.005, -0.265), 0.062, segs=12, rings=8)
    b.box("white", -0.02, 0.02, 0.05, 0.088, -0.2, 0.02)
    b.box("hair", -0.03, 0.03, 0.07, 0.115, -0.03, 0.1)
    b.cyl("leather", (0, 0, -0.19), 0.08, 0.018, "z", 12)
    for s in (-1, 1):
        b.box("leather", s * 0.082, s * 0.1, -0.03, 0.05, -0.06, 0.02)
        b.cyl("accent", (s * 0.05, 0.12, 0.05), 0.025, 0.09, "y", 6, r2=0.005)
        b.sphere("dark", (s * 0.076, 0.035, -0.07), 0.016)
    cs, sn = math.cos(-0.6), math.sin(-0.6)
    b.transform_since(m, lambda g: (g[0], 0.35 + g[1] * cs - g[2] * sn, -0.31 + g[1] * sn + g[2] * cs))
    return b.finish(coll)


def horse_leg(coll):
    """Upper leg around the hip or shoulder and lower leg around the knee, both hanging down, 0.33 u each."""
    b = Builder("horse_thigh")
    b.cyl("accent", (0, -0.13, 0), 0.05, 0.38, "y", 10, r2=0.085)
    b.sphere("accent", (0, -0.33, 0), 0.05)
    up = b.finish(coll)
    b = Builder("horse_shin")
    b.cyl("accent", (0, -0.12, 0), 0.036, 0.26, "y", 10, r2=0.045)
    b.cyl("white", (0, -0.24, 0), 0.058, 0.1, "y", 10, r2=0.04)
    b.cyl("dark", (0, -0.31, -0.008), 0.064, 0.05, "y", 10, r2=0.052)
    return [up, b.finish(coll)]


def horse_tail(coll):
    b = Builder("horse_tail")
    b.cyl("hair", (0, -0.08, 0.05), 0.04, 0.2, "y", 8, r2=0.03)
    b.cyl("hair", (0, -0.29, 0.06), 0.015, 0.26, "y", 8, r2=0.045)
    return b.finish(coll)


def stable(coll):
    """Stable fittings in bay space (the door is to +X, the carriage stands in the front half): straw on the
    floor, hay bales, a fork and a bucket at the back; beside the horses' heads a water trough on one side
    and a hay bale on the other, close to the walls so the carriage has its way out free
    (scripts/world/fire_station.gd STABLE_BESIDE)."""
    b = Builder("stable")
    b.box("straw", -3.8, 3.3, 0.012, 0.026, -0.8, 0.8)
    for x, y, z, ry in ((-3.45, 0.03, -0.45, 0), (-3.45, 0.03, 0.4, 4), (-3.4, 0.4, -0.05, -6), (-2.75, 0.03, -0.5, 88)):
        b.box("hay", x - 0.26, x + 0.26, y, y + 0.36, z - 0.38, z + 0.38, ry=ry)
        for dz in (-0.18, 0.18):
            if abs(ry) < 45:
                b.box("leather", x - 0.265, x + 0.265, y - 0.002, y + 0.364, z + dz - 0.012, z + dz + 0.012, ry=0)
    # Trough: four boards, two iron bands and the water a little below the rim.
    x0, x1, z0, z1 = 2.2, 3.2, 0.7, 0.95
    for box in ((x0, x1, z0, z0 + 0.025), (x0, x1, z1 - 0.025, z1), (x0, x0 + 0.025, z0, z1), (x1 - 0.025, x1, z0, z1)):
        b.box("wood", box[0], box[1], 0.026, 0.4, box[2], box[3])
    for x in (x0 + 0.2, x1 - 0.24):
        b.box("dark", x, x + 0.04, 0.026, 0.404, z0 - 0.006, z0 + 0.002)
    b.box("ems", x0 + 0.02, x1 - 0.02, 0.33, 0.35, z0 + 0.02, z1 - 0.02)
    # Bale for the horses, with two strings and some loose hay on top.
    x0, x1, z0, z1 = 2.3, 3.0, -0.95, -0.7
    b.box("hay", x0, x1, 0.026, 0.4, z0, z1)
    for x in (x0 + 0.16, x1 - 0.18):
        b.box("leather", x, x + 0.02, 0.026, 0.404, z0 - 0.004, z1 + 0.004)
    b.box("hay", x0 + 0.22, x1 - 0.2, 0.4, 0.45, z0 + 0.04, z1 - 0.03, ry=5)
    b.cyl("metal", (-1.05, 0.14, 0.62), 0.1, 0.22, "y", 14, r2=0.13)
    b.box("wood", -3.0, -2.97, 0.03, 1.2, 0.7, 0.73, rz=6)
    b.box("metal", -3.1, -2.86, 1.18, 1.2, 0.68, 0.75, rz=6)
    return b.finish(coll)


def horse_carriage(coll):
    return [engine_horse(coll), engine_horse_reel(coll), engine_horse_pump(coll), engine_horse_crew(coll), engine_horse_rear(coll),
            horse_body(coll), horse_head(coll), *horse_leg(coll), horse_tail(coll), stable(coll)]


# ---------------------------------------------------------------- Ladder truck (DLK)

# The ladder truck is drawn directly at real size from the approved model sheets (Round 22,
# boards Ladder 1-3; metres: a = along the vehicle from the tail, l = across from the centre
# line (+ = Godot +X), h = height), 0.6 u per metre in every direction like the GTLF
# (10.5 x 2.5 x 3.4 m = VEHICLE_SIZE["ladder"] 6.3 x 1.5 x 2.04 u).
#
# It is a set of rigid models so the game can move the animated parts (scripts/units/ladder_truck.gd
# holds the matching pivot table, tests/suites/station_tests.gd checks both against each other):
#   ladder              the truck: chassis, wheels, body, cab, five roller shutters a side, light bar,
#                       the cradle and block the folded ladder and basket rest on, the fixed turntable ring
#   ladder_crew         the crew's helmets in the cab windows (hidden while they are out)
#   ladder_beam         one outrigger beam: end plate, beam, jack housing (drawn at a 0.9, right side; the
#                       other three are this turned and moved; slides sideways)
#   ladder_leg          the jack leg with its pad (drops out of the housing)
#   ladder_turntable    the turning ring with the control stand, the hinge pedestal and pin (at the axis, a 2.0)
#   ladder_sec1/2/3     the three telescoping ladder sections, each 6.4 m, folded along +a from the hinge
#   ladder_ram_body     the lifting ram's cylinder, drawn from its turntable end towards -Z (0.9 m)
#   ladder_ram_rod      the ram's rod, 1 m long from the ladder end towards -Z (the game stretches it)
#   ladder_basket       rescue basket floor, kick plate and its bracket on the ladder tip
#   ladder_rails        the basket's three rail walls and posts (fold flat for travel)
#   ladder_flap         the basket's one front flap (folds down to a bridge)
#   ladder_gun_riser    the deck gun's riser pipe (Round 23, board Ladder 4): stands 1.2 m on the basket floor
#                       at its back corner on the far (+l) side; the game shortens it into the floor for rescue
#   ladder_gun_head     the gun's swivel head with barrel and nozzle on the riser top, drawn level along +a
#                       (the game turns it 50 degrees each way and tilts it)
# The water path is drawn into the fixed parts: an intake on each side of the body at a 1.6 (board Ladder 5),
# a blue pipe inside the far rail of every ladder section, and the inlet pipe in the basket's far wall.
# Every animated part is drawn around its pivot (the node origin in the kit: the glTF node translation),
# in the folded pose.
LD_LEN = 10.5
LD_H = 1.15                      # body half width in metres (mirrors reach 1.25)
LD_PX, LD_PY = 2.0, 3.1          # turntable axis a, ladder hinge height
LD_TT_H = 2.4                    # top of the fixed ring = pivot height of the turntable
LD_PACK, LD_OFF = 6.4, 3.8       # section length, slide per section
LD_SECT = ((0.70, 0.60), (0.58, 0.50), (0.46, 0.40))  # (width, thickness) of sections 1-3
LD_RX = (0.9, 6.1)               # outrigger beams, a
LD_OUT_L = 2.2                   # leg centre from the centre line when out
LD_LEG_IN = 0.25                 # the leg stands this far inside the beam's end plate
LD_BEAM_HIDE = 1.4               # beam length behind the plate
LD_FLOOR = 0.35                  # ladder axis above the basket floor underside
LD_BK_X0, LD_BK_X1, LD_BK_W, LD_BK_H = 0.25, 1.35, 1.2, 1.1
LD_BK_PIVOT_A = LD_PX + LD_PACK  # basket origin: ladder tip (folded)
LD_BEAM_H = 0.82                 # beam and jack pivot height
LD_LEG_TOP = 0.7                 # leg pivot (top of the leg) height
LD_RAILS_Y = 0.4                 # rails stand on the kick plate: their pivot above the basket origin
LD_GUN_A = LD_BK_PIVOT_A + LD_BK_X0 + 0.15   # deck gun riser foot: back corner of the basket ...
LD_GUN_L = 0.42                  # ... on the far side (+l), where the water pipe runs
LD_GUN_RISE = 1.2                # riser pipe length above the floor
LD_GUN_BARREL = 0.85             # swivel head to nozzle tip, along +a
LD_INTAKE_A = 1.6                # water intakes on both sides of the body, from the tail
LD_INTAKE_H = 1.13
# Beacon lamps: the engine's base lamp boxes through the ladder's own fit (D.VEHICLE_STRETCH["ladder"]),
# lamps a 9.72..10.12 m, 0.1..0.85 m off centre, h 2.62.., rear axle (middle of the tandem) at a 2.9 m.
LD_AXLE_A = 2.9
LD_LAMP_FRONT_A = 10.12
LD_LAMP_H = 2.62


def _ld_fit():
    """Fit [sx, sy, sz, dz] mapping ENGINE_BASE_LAMPS onto the light bar, rear axle at LD_AXLE_A."""
    md = MetreDraw(None, LD_LEN)
    z_axle, z_front = md.z(LD_AXLE_A), md.z(LD_LAMP_FRONT_A)
    lo, hi = ENGINE_BASE_LAMPS[0], ENGINE_BASE_LAMPS[3]
    sz = (z_axle - z_front) / (0.585 - lo[2])
    return (0.85 * CR_U / hi[0], LD_LAMP_H * CR_U / lo[1], sz, z_axle - 0.585 * sz)


LD_FIT = _ld_fit()


def _ld_part(name, a, l, h):
    """Builder + MetreDraw for a part drawn around its pivot (a, l, h metres): everything is
    given in truck coordinates, the mesh ends up relative to the pivot (Builder.offset)."""
    global STRETCH
    STRETCH = None
    b = Builder(name)
    m = MetreDraw(b, LD_LEN)
    piv = Vector((l * CR_U, h * CR_U, m.z(a)))
    b.offset = -piv
    return b, m, piv


def _ld_finish(b, coll, piv):
    ob = b.finish(coll)
    ob.location = bl(piv)
    return ob


def _ld_lamps(b):
    """The baked blue lamps and the centre lamp of the light bar, from the beacon fit."""
    sx, sy, sz, dz = LD_FIT
    for k in range(2):
        lo, hi = ENGINE_BASE_LAMPS[k * 2], ENGINE_BASE_LAMPS[k * 2 + 1]
        b.box("ems", lo[0] * sx, hi[0] * sx, lo[1] * sy, hi[1] * sy, lo[2] * sz + dz, hi[2] * sz + dz)
    lo, hi = ENGINE_BASE_LAMPS[0], ENGINE_BASE_LAMPS[3]
    b.box("accent", -0.04 * sx, 0.04 * sx, lo[1] * sy, (lo[1] + 0.05) * sy, lo[2] * sz + dz, (lo[2] + 0.08) * sz + dz)


def ladder_truck(coll, name="ladder"):
    """Ladder truck (DLK) travelling, facing -Z, 10.5 x 2.5 x 3.4 m, without the ladder and the other
    animated parts (see the note above). Same part names as engine(), so unit_kit.gd paints it alike."""
    global STRETCH
    STRETCH = None
    b = Builder(name)
    m = MetreDraw(b, LD_LEN)
    H = LD_H
    # Chassis, axles and wheels: tandem rear axle at 2.2 / 3.6 m, front axle at 8.9 m.
    m.box("dark", 0.2, 10.2, -0.9, 0.9, 0.6, 0.95)
    for a in (2.2, 3.6, 8.9):
        m.box("dark", a - 0.12, a + 0.12, -1.0, 1.0, 0.42, 0.62)
        m.wheels(a, 1.0, 0.52, 0.3)
    for a in (2.2, 3.6):
        m.sides("dark", a + 0.62, a + 0.68, 0.85, 1.04, 0.2, 0.75)  # mudguards behind the tandem
    # Body (0.04..7.0), dark seam, cab (7.15..10.5, front sloped): the cab outline is one prism.
    m.box("red", 0.04, 7.0, -H, H, 0.95, 2.35)
    m.box("dark", 7.0, 7.15, -H + 0.05, H - 0.05, 0.95, 2.6)
    m.prism_x("red", [(7.15, 0.95), (10.5, 0.95), (10.5, 1.6), (10.3, 2.45), (10.15, 2.6), (7.15, 2.6)], -H, H)
    m.sides("hivis", 0.04, 10.35, H, H + 0.015, 1.05, 1.21)  # stripe along both sides
    m.box("hivis", 10.5, 10.51, -H, H, 1.0, 1.12)
    side_skirts(m, H, 0.14, 7.0, 0.62, 0.95)
    side_skirts(m, H, 7.15, 10.3, 0.62, 0.95)
    # Front: slanted windscreen, grille, headlamps, bumper and winch.
    m.tilt("dark", 10.4, 2.03, 1.1, 0.88, 0.03, 13.2)
    m.tilt("glass", 10.405, 2.03, 1.05, 0.78, 0.03, 13.2)
    m.box("dark", 10.5, 10.52, -0.8, 0.8, 1.15, 1.7)
    for y in (1.3, 1.45, 1.6):
        m.box("metal", 10.52, 10.53, -0.75, 0.75, y, y + 0.05)
    m.sides("lamp", 10.5, 10.53, 0.8, 1.1, 1.2, 1.45)
    m.box("chrome", 10.3, 10.44, -1.2, 1.2, 0.6, 0.98)
    m.box("hivis", 10.44, 10.5, -0.2, 0.2, 0.7, 0.85)
    m.sides("amber", 10.3, 10.46, 1.0, 1.2, 0.8, 0.9)
    m.box("white", 10.44, 10.45, -0.3, 0.3, 0.68, 0.86)
    # Doors, windows, handles, steps and mirrors (both sides).
    for s in (-1, 1):
        def sd(part, a0, a1, h0, h1, l0=H, l1=H + 0.012):
            m.box(part, a0, a1, s * l0, s * l1, h0, h1)
        sd("dark", 8.93, 9.97, 1.85, 2.5, H - 0.004, H + 0.012)
        sd("glass", 8.95, 9.95, 1.88, 2.47, H, H + 0.02)          # door window
        sd("dark", 7.67, 8.83, 1.85, 2.5, H - 0.004, H + 0.012)
        sd("glass", 7.7, 8.8, 1.88, 2.47, H, H + 0.02)            # crew window
        sd("dark", 8.88, 8.92, 1.0, 2.55, H, H + 0.015)           # door gaps
        sd("dark", 7.58, 7.62, 1.0, 2.55, H, H + 0.015)
        sd("metal", 8.15, 8.65, 1.5, 1.56, H, H + 0.02)           # handle strip
        sd("dark", 7.65, 8.25, 0.62, 0.7, H - 0.02, H + 0.1)      # entry steps, either side of the front wheel
        sd("dark", 9.55, 10.0, 0.62, 0.7, H - 0.02, H + 0.1)
        sd("dark", 7.58, 7.62, 0.62, 1.0, H, H + 0.015)           # the door gap runs down the skirt
        sd("dark", 10.03, 10.1, 1.75, 1.8, H, H + 0.05)           # mirror arm: outer edge 2.5 m overall
        sd("chrome", 9.95, 10.25, 1.55, 1.95, H + 0.05, 1.25)
        for a in (0.6, 4.9, 7.3, 10.2):
            sd("amber", a - 0.08, a + 0.08, 1.24, 1.3, H, H + 0.02)  # side marker lights
    m.helmet(-1, 9.45, 2.17, H)  # the driver's helmet in the door window, on the left
    # Five roller shutters a side (the sheet's lockers), then the rear.
    for a0, a1 in ((0.35, 1.5), (1.75, 2.9), (3.15, 4.3), (4.55, 5.7), (5.95, 6.9)):
        for s in (-1, 1):
            m.shutter(s, a0, a1, 1.4, 2.25, l=H)
    m.box("chrome", 0.0, 0.14, -1.2, 1.2, 0.6, 0.95)            # rear bumper
    m.box("white", 0.0, 0.01, -0.3, 0.3, 0.68, 0.86)             # plate
    m.box("hivis", 0.01, 0.04, -H, H, 1.05, 1.45)
    for k in range(7):                                           # red chevrons on it, none past the edges
        x = -H + 0.38 * k
        clipped = _clip_l([(x, 1.05), (x + 0.19, 1.05), (x + 0.38, 1.45), (x + 0.19, 1.45)], -H, H)
        if len(clipped) >= 3:
            m.prism_z("red", clipped, 0.0, 0.015)
    m.box("door", 0.0, 0.04, -1.0, 1.0, 1.55, 2.25)              # rear locker shutter
    for i in range(1, 7):
        y = 1.55 + 0.1 * i
        m.box("dark", 0.0, 0.045, -0.98, 0.98, y, y + 0.012)
    # Tail lights low beside the plate, standing proud of the bumper (the rear beacons are Beacons.gd's).
    m.sides("light", -0.03, 0.01, 0.85, 1.1, 0.66, 0.89)
    m.sides("reverse", -0.03, 0.01, 0.42, 0.58, 0.66, 0.89)
    m.sides("amber", -0.03, 0.01, 0.6, 0.85, 0.66, 0.89)
    # Water intakes (both sides, between the first two shutters): blue coupling, chrome ring, blue cap.
    for s in (-1, 1):
        m.cyl("dark", LD_INTAKE_A, s * (H + 0.02), LD_INTAKE_H, 0.13, 0.04, "x", 14)
        m.cyl("chrome", LD_INTAKE_A, s * (H + 0.055), LD_INTAKE_H, 0.1, 0.03, "x", 14)
        m.cyl("ems", LD_INTAKE_A, s * (H + 0.085), LD_INTAKE_H, 0.085, 0.03, "x", 14)  # outer face at 1.25 m, the mirrors' reach
    # Roof: the ring the turntable turns on, the rests of the folded ladder and basket, the light bar.
    m.cyl("dark", LD_PX, 0.0, 2.375, 1.1, 0.05, "y", 28)
    m.cyl("metal", LD_PX, 0.0, 2.4, 0.95, 0.01, "y", 28)
    m.box("dark", 7.9, 8.5, -0.3, 0.3, 2.6, 2.8)                 # cradle for the folded ladder
    m.box("dark", 8.65, 9.75, -0.55, 0.55, 2.6, 2.75)            # block under the folded basket
    m.box("dark", LD_LAMP_FRONT_A - 0.4, LD_LAMP_FRONT_A, -0.95, 0.95, 2.6, 2.62)
    _ld_lamps(b)
    rear_beacons(b, 0.57, 2.35 * CR_U, 5.2)
    # Compressed-air horns behind the light bar, beside the block under the basket (clear of its floor).
    air_horns(m, LD_LAMP_FRONT_A - 0.42, 0.78, 2.6, length=0.36, r_back=0.025, r_bell=0.05)
    # Details: parked wipers, rear work lamps, fuel tank and battery box, fold-down steps under
    # the shutters, grab handles at the crew doors.
    m.tilt_wipers(10.405, 2.03, 1.05, 0.78, 0.03, 13.2)
    for s in (-1, 1):
        m.box("lamp", -0.03, 0.0, s * 0.62, s * 0.92, 2.28, 2.34)            # rear work lamps
        grab_handle(m, 7.45, H, 1.5, 2.4, s)
        for a0, a1 in ((0.35, 1.5), (1.75, 2.9), (3.15, 4.3), (4.55, 5.7), (5.95, 6.9)):
            m.box("dark", a0 + 0.1, a1 - 0.1, s * H, s * (H + 0.1), 1.3, 1.36)  # fold-down step
    fuel_tank(m, 4.5, 5.7, 0.7, 1.05, 0.45, 0.9, -1)
    m.box("dark", 4.5, 5.3, 0.7, 1.05, 0.5, 0.9)                              # battery box
    m.box("metal", 4.55, 5.25, 1.05, 1.055, 0.55, 0.85)
    return b.finish(coll)


def ladder_crew(coll):
    """The crew's helmets (one each side) in the crew window; the driver's is baked into the truck."""
    return _carrier_crew(coll, "ladder_crew", LD_LEN, 8.25, 2.17, LD_H)


def ladder_beam(coll):
    """One outrigger beam, drawn around the right-hand front one's plate centre (a 0.9, l 1.15, h 0.82):
    yellow end plate with two dark bars, the beam behind it and the jack housing inside the plate."""
    a0 = LD_RX[0]
    b, m, piv = _ld_part("ladder_beam", a0, LD_H, LD_BEAM_H)
    W = LD_H
    m.box("hivis", a0 - 0.3, a0 + 0.3, W, W + 0.08, 0.62, 1.02)
    for da in (-0.22, 0.14):
        m.box("dark", a0 + da, a0 + da + 0.08, W + 0.0, W + 0.085, 0.62, 1.02)
    m.box("metal", a0 - 0.17, a0 + 0.17, W - LD_BEAM_HIDE, W, 0.66, 0.98)
    lx = W - LD_LEG_IN
    m.box("dark", a0 - 0.25, a0 + 0.25, lx - 0.25, lx + 0.25, 0.55, 1.25)    # jack housing
    m.box("chrome", a0 - 0.25, a0 + 0.25, lx - 0.25, lx + 0.25, 1.25, 1.28)
    return _ld_finish(b, coll, piv)


def ladder_leg(coll):
    """The outrigger's jack leg with its pad, drawn around the leg's top (the leg standing 0.7 m high)."""
    a0 = LD_RX[0]
    b, m, piv = _ld_part("ladder_leg", a0, LD_H - LD_LEG_IN, LD_LEG_TOP)
    lx = LD_H - LD_LEG_IN
    m.cyl("metal", a0, lx, 0.6, 0.12, 0.2, "y", 12)
    m.cyl("chrome", a0, lx, 0.3, 0.08, 0.4, "y", 12)
    m.box("dark", a0 - 0.3, a0 + 0.3, lx - 0.3, lx + 0.3, 0.0, 0.1)
    m.cyl("chrome", a0, lx, 0.11, 0.14, 0.02, "y", 12)
    return _ld_finish(b, coll, piv)


def ladder_turntable(coll):
    """The turning part: ring plate, the control stand (on the left, -X) and the hinge pedestal with its pin."""
    b, m, piv = _ld_part("ladder_turntable", LD_PX, 0.0, LD_TT_H)
    m.cyl("dark", LD_PX, 0.0, 2.45, 1.05, 0.1, "y", 28)
    m.cyl("metal", LD_PX, 0.0, 2.505, 0.9, 0.01, "y", 28)
    # Control stand: a = PX -0.7..-0.2 (behind the hinge), on the left; glass on three sides.
    a0, a1, l0, l1 = LD_PX - 0.7, LD_PX - 0.2, -0.8, -0.35
    m.box("red", a0, a1, l0, l1, 2.5, 3.05)
    m.box("white", a0 - 0.02, a1 + 0.02, l0 - 0.02, l1 + 0.02, 3.05, 3.1)
    m.box("glass", a0 + 0.05, a1 - 0.05, l0 - 0.015, l0, 2.78, 2.98)
    m.box("glass", a0 + 0.05, a1 - 0.05, l1, l1 + 0.015, 2.78, 2.98)
    m.box("glass", a1, a1 + 0.015, l0 + 0.05, l1 - 0.05, 2.78, 2.98)
    m.box("hivis", a0, a1, l0 - 0.005, l1 + 0.005, 2.55, 2.62)
    # Hinge pedestal: two cheeks either side of the ladder, the pin through them.
    for s in (-1, 1):
        m.box("dark", LD_PX - 0.25, LD_PX + 0.25, *sorted((s * 0.36, s * 0.44)), 2.5, 3.3)
    m.box("dark", LD_PX - 0.2, LD_PX + 0.2, -0.36, 0.36, 2.5, 2.8)
    m.cyl("chrome", LD_PX, 0.0, LD_PY, 0.09, 1.0, "x", 14)
    # Anchor of the lifting ram on the ring plate, 0.85 m in front of the axis: base plate and two cheeks
    # around the cylinder's pin.
    m.box("dark", LD_PX + 0.65, LD_PX + 1.05, -0.2, 0.2, 2.5, 2.54)
    for s in (-1, 1):
        m.box("metal", LD_PX + 0.72, LD_PX + 0.98, *sorted((s * 0.09, s * 0.15)), 2.54, 2.7)
    m.cyl("chrome", LD_PX + 0.85, 0.0, 2.62, 0.04, 0.32, "x", 10)
    return _ld_finish(b, coll, piv)


def ladder_section(coll, k):
    """Telescoping section k (0 = outer): two rails on top and bottom, rungs and struts, drawn along +a from
    the hinge at the folded pose (u = 0..6.4 m). Sections nest: each is narrower and thinner than the last."""
    w, th = LD_SECT[k]
    b, m, piv = _ld_part("ladder_sec%d" % (k + 1), LD_PX, 0.0, LD_PY)
    c = 0.08                                    # chord size
    a0, a1 = LD_PX, LD_PX + LD_PACK
    for sl in (-1, 1):
        for sh in (-1, 1):
            hy = (LD_PY + th / 2 - c, LD_PY + th / 2) if sh > 0 else (LD_PY - th / 2, LD_PY - th / 2 + c)
            m.box("red", a0, a1, *sorted((sl * (w / 2 - c), sl * w / 2)), *hy)
        for i in range(int(LD_PACK / 0.6)):      # struts between the chords, every 0.6 m
            a = a0 + 0.3 + 0.6 * i
            m.box("door", a - 0.02, a + 0.02, *sorted((sl * (w / 2 - c * 0.75), sl * (w / 2 - c * 0.25))), LD_PY - th / 2 + c, LD_PY + th / 2 - c)
    m.box("door", a0, a1, -(w / 2 - c), w / 2 - c, LD_PY - th / 2 + c, LD_PY - th / 2 + c + 0.02)   # deck
    for i in range(int((LD_PACK - 0.3) / 0.3)):  # rungs
        a = a0 + 0.25 + 0.3 * i
        m.box("metal", a - 0.02, a + 0.02, -(w / 2 - c), w / 2 - c, LD_PY - th / 2 + c + 0.02, LD_PY - th / 2 + c + 0.06)
    # Water pipe inside the far (+l) rail, over the deck; each section's sits further in, so they nest.
    pl = w / 2 - c - 0.05
    ph = LD_PY - th / 2 + c + 0.1
    m.box("ems", a0 + 0.05, a1 - 0.05, pl - 0.035, pl + 0.035, ph - 0.035, ph + 0.035)
    m.box("chrome", a1 - 0.12, a1 - 0.05, pl - 0.045, pl + 0.045, ph - 0.045, ph + 0.045)  # coupling at the tip end
    return _ld_finish(b, coll, piv)


# Lifting ram: the cylinder is anchored on the turntable stand, the rod on the ladder; the game aims both
# at each other and stretches the rod over the gap.
LD_RAM_BODY, LD_RAM_ROD = 0.9, 1.0


def ladder_ram_body(coll):
    global STRETCH
    STRETCH = None
    b = Builder("ladder_ram_body")
    b.cyl("dark", (0, 0, -LD_RAM_BODY * CR_U / 2), 0.07, LD_RAM_BODY * CR_U, "z", 10)
    b.cyl("chrome", (0, 0, -LD_RAM_BODY * CR_U), 0.075, 0.03, "z", 10)
    return b.finish(coll)


def ladder_ram_rod(coll):
    global STRETCH
    STRETCH = None
    b = Builder("ladder_ram_rod")
    b.cyl("chrome", (0, 0, -LD_RAM_ROD * CR_U / 2), 0.045, LD_RAM_ROD * CR_U, "z", 8)
    return b.finish(coll)


def ladder_basket(coll):
    """Rescue basket: floor, kick plate with a yellow band and the bracket on the ladder tip, drawn around the
    point under the tip where the floor's underside is (folded: on the block on the cab roof)."""
    a0 = LD_BK_PIVOT_A
    b, m, piv = _ld_part("ladder_basket", a0, 0.0, LD_PY - LD_FLOOR)
    hw = LD_BK_W / 2
    x0, x1 = a0 + LD_BK_X0, a0 + LD_BK_X1
    h0 = LD_PY - LD_FLOOR
    m.box("dark", x0, x1, -hw, hw, h0, h0 + 0.1)                  # floor
    m.box("red", x0, x1, -hw, hw, h0 + 0.1, h0 + 0.4)             # kick plate
    m.box("hivis", x0 - 0.01, x1 + 0.01, -hw - 0.01, hw + 0.01, h0 + 0.22, h0 + 0.3)
    m.box("dark", a0 - 0.12, a0 + 0.3, -0.2, 0.2, h0 + 0.05, h0 + 0.33)  # bracket on the ladder tip
    # Deck gun: base plate in the floor channel (the riser's lid when it is down), the water inlet at the
    # tip joint and the pipe in the far wall to the riser's foot.
    m.box("hivis", LD_GUN_A - 0.17, LD_GUN_A + 0.17, LD_GUN_L - 0.17, LD_GUN_L + 0.15, h0 + 0.1, h0 + 0.11)
    m.box("dark", LD_GUN_A - 0.14, LD_GUN_A + 0.14, LD_GUN_L - 0.14, LD_GUN_L + 0.12, h0 + 0.1, h0 + 0.115)
    m.box("chrome", a0 - 0.1, a0 + 0.05, 0.2, 0.36, h0 + 0.08, h0 + 0.24)                  # inlet coupling
    m.box("ems", a0 + 0.05, LD_GUN_A, 0.24, 0.32, h0 + 0.12, h0 + 0.2)
    m.box("ems", LD_GUN_A - 0.04, LD_GUN_A + 0.04, 0.24, LD_GUN_L, h0 + 0.12, h0 + 0.2)
    return _ld_finish(b, coll, piv)


def ladder_rails(coll):
    """The basket's rail walls on the sides and back, and the four posts; the front is the flap."""
    a0 = LD_BK_PIVOT_A
    cx = a0 + (LD_BK_X0 + LD_BK_X1) / 2
    h0 = LD_PY - LD_FLOOR + LD_RAILS_Y
    b, m, piv = _ld_part("ladder_rails", cx, 0.0, h0)
    hw = LD_BK_W / 2
    x0, x1 = a0 + LD_BK_X0, a0 + LD_BK_X1
    top = h0 + LD_BK_H - 0.3                                       # rails stand 1.1 m over the floor
    for s in (-1, 1):                                              # side walls
        m.box("chrome", x0, x1, s * hw - 0.025, s * hw + 0.025, top - 0.05, top)
        m.box("chrome", x0, x1, s * hw - 0.02, s * hw + 0.02, h0 + 0.32, h0 + 0.36)
        for k in range(1, 6):
            xx = x0 + (x1 - x0) * k / 6
            m.box("chrome", xx - 0.015, xx + 0.015, s * hw - 0.015, s * hw + 0.015, h0, top)
    m.box("chrome", x0 - 0.025, x0 + 0.025, -hw, hw, top - 0.05, top)      # back wall
    m.box("chrome", x0 - 0.02, x0 + 0.02, -hw, hw, h0 + 0.32, h0 + 0.36)
    for k in range(1, 6):
        yy = -hw + LD_BK_W * k / 6
        m.box("chrome", x0 - 0.015, x0 + 0.015, yy - 0.015, yy + 0.015, h0, top)
    for xx in (x0, x1):                                            # corner posts
        for s in (-1, 1):
            m.box("chrome", xx - 0.025, xx + 0.025, s * hw - 0.025, s * hw + 0.025, h0 - 0.1, top)
    return _ld_finish(b, coll, piv)


def ladder_flap(coll):
    """The basket's one front flap, drawn closed (standing up) around its hinge on the front edge of the
    floor at the top of the kick plate; it folds forward and down to a bridge."""
    a0 = LD_BK_PIVOT_A
    x1 = a0 + LD_BK_X1
    h0 = LD_PY - LD_FLOOR + LD_RAILS_Y
    hw = LD_BK_W / 2 - 0.05
    b, m, piv = _ld_part("ladder_flap", x1, 0.0, h0)
    top = h0 + LD_BK_H - 0.3
    m.box("hivis", x1 - 0.02, x1 + 0.02, -hw, hw, top - 0.06, top)         # yellow top bar
    m.box("hivis", x1 - 0.02, x1 + 0.02, -hw, hw, h0, h0 + 0.05)
    for s in (-1, 1):
        m.box("chrome", x1 - 0.02, x1 + 0.02, s * hw - 0.03, s * hw + 0.03, h0, top)
    for k in range(1, 6):
        yy = -hw + 2 * hw * k / 6
        m.box("chrome", x1 - 0.015, x1 + 0.015, yy - 0.015, yy + 0.015, h0, top)
    m.box("dark", x1 - 0.04, x1 - 0.02, -hw, hw, h0, h0 + 0.35)            # tread plate (the walking face once down)
    m.box("hivis", x1 - 0.03, x1 + 0.03, -0.06, 0.06, top - 0.3, top - 0.2)  # latch
    return _ld_finish(b, coll, piv)


def ladder_gun_riser(coll):
    """Deck gun riser: a 1.2 m pipe standing on the basket floor, drawn around its foot on the floor top."""
    h0 = LD_PY - LD_FLOOR + 0.1
    b, m, piv = _ld_part("ladder_gun_riser", LD_GUN_A, LD_GUN_L, h0)
    m.cyl("ems", LD_GUN_A, LD_GUN_L, h0 + LD_GUN_RISE / 2, 0.06, LD_GUN_RISE, "y", 12)
    m.cyl("chrome", LD_GUN_A, LD_GUN_L, h0 + 0.03, 0.1, 0.06, "y", 12)            # foot flange
    m.cyl("chrome", LD_GUN_A, LD_GUN_L, h0 + LD_GUN_RISE * 0.55, 0.075, 0.05, "y", 12)
    m.cyl("chrome", LD_GUN_A, LD_GUN_L, h0 + LD_GUN_RISE - 0.03, 0.08, 0.06, "y", 12)
    return _ld_finish(b, coll, piv)


def ladder_gun_head(coll):
    """Deck gun swivel head on the riser top: turning joint, elbow, barrel along +a with a hand wheel and
    the yellow nozzle tip, drawn level around the joint (the game tilts it)."""
    h = LD_PY - LD_FLOOR + 0.1 + LD_GUN_RISE
    b, m, piv = _ld_part("ladder_gun_head", LD_GUN_A, LD_GUN_L, h)
    m.cyl("dark", LD_GUN_A, LD_GUN_L, h + 0.05, 0.1, 0.1, "y", 14)                 # swivel joint
    m.box("red", LD_GUN_A - 0.08, LD_GUN_A + 0.1, LD_GUN_L - 0.07, LD_GUN_L + 0.07, h + 0.08, h + 0.22)  # elbow body
    a1 = LD_GUN_A + LD_GUN_BARREL
    m.cyl("chrome", (LD_GUN_A + a1 - 0.18) / 2 + 0.05, LD_GUN_L, h + 0.15, 0.05, LD_GUN_BARREL - 0.28, "z", 12)
    m.cyl("dark", LD_GUN_A + 0.32, LD_GUN_L, h + 0.15, 0.065, 0.06, "z", 12)        # grip ring
    m.cyl("hivis", a1 - 0.09, LD_GUN_L, h + 0.15, 0.075, 0.18, "z", 12, r2=0.04)    # nozzle, yellow tip
    m.cyl("dark", LD_GUN_A + 0.02, LD_GUN_L - 0.12, h + 0.15, 0.09, 0.02, "x", 14)  # hand wheel
    return _ld_finish(b, coll, piv)


def ladder_parts(coll):
    out = [ladder_truck(coll), ladder_crew(coll), ladder_beam(coll), ladder_leg(coll), ladder_turntable(coll)]
    out += [ladder_section(coll, k) for k in range(3)]
    out += [ladder_ram_body(coll), ladder_ram_rod(coll), ladder_basket(coll), ladder_rails(coll), ladder_flap(coll)]
    out += [ladder_gun_riser(coll), ladder_gun_head(coll)]
    return out


# ---------------------------------------------------------------- EMS helicopter
#
# Drawn in metres after the H145 (mast at x = z = 0, skids on the ground, nose at -Z) and scaled by
# HE_U, smaller than the vehicles' 0.6 so that it fits the hospital's pad: the tail reaches 2.9 u behind the mast
# (scripts/world/helicopter.gd HELI_R).

HE_U = 0.392
HE_ROTOR = (0.0, 3.72, 0.0)     # pivot of the main rotor
HE_FAN = (0.0, 2.2, 6.35)       # pivot of the fan in the tail fin
HE_DUCT = (0.64, 0.95)          # radii of the fan's duct and of the ring round it
HE_BLADE = 5.4                  # rotor radius


def _heli_builder(name):
    b = Builder(name)
    b.stretch = (HE_U, HE_U, HE_U, 0.0)
    return b


def _heli_pivot(b, coll, piv):
    """Finish a part drawn around its own pivot and place it there (unit_kit.gd origin())."""
    ob = b.finish(coll)
    ob.location = bl([c * HE_U for c in piv])
    return ob


# Livery and window edges in side view, (z, y) pairs.
HE_SILL = ((-3.5, 1.72), (1.0, 1.72))           # lower edge of the windows
HE_HEAD = ((-2.05, 2.6), (0.35, 2.44))          # upper edge of the door windows
HE_WIN_END = ((0.06, 1.72), (0.34, 2.44))       # rear edge of the last window
HE_SCREEN = ((-2.72, 1.72), (-2.0, 2.9))        # rear edge of the windscreen ...
HE_POST = ((-2.62, 1.72), (-1.9, 2.9))          # ... and of the post behind it
HE_DOOR = -0.78                                 # post and gap between cockpit and sliding door
HE_SWEEP = ((-1.45, 1.72), (-1.85, 0.95))       # front edge of the white flank ...
HE_CHIN = ((-1.85, 0.95), (-3.0, 0.72))         # ... running on under the nose
HE_WAIST = ((0.0, 2.16), (2.1, 2.0))            # top of the white behind the windows
HE_WHITE_END = ((2.02, 2.1), (2.2, 1.6))        # the red tail starts here
HE_VENT = (((1.02, 1.5), (1.4, 1.36)), ((1.16, 1.86), (1.66, 1.78)),
           ((1.02, 1.5), (1.16, 1.86)), ((1.4, 1.36), (1.66, 1.78)))   # rear flank window: bottom, top, front, rear


def _z_on(line, y):
    (za, ya), (zb, yb) = line
    return za + (zb - za) * (y - ya) / (yb - ya)


def _y_on(line, z):
    (za, ya), (zb, yb) = line
    return ya + (yb - ya) * (z - za) / (zb - za)


def _heli_part(x, y, z):
    """Part of the hull at a point: red over a white flank, dark glass round the cockpit and cabin."""
    if y > 1.72:
        if z < _z_on(HE_SCREEN, y):
            return "red" if abs(x) < 0.035 else "glass"
        if _z_on(HE_POST, y) < z < _z_on(HE_WIN_END, y) and y < _y_on(HE_HEAD, z) and abs(z - HE_DOOR) > 0.05:
            return "glass"
    bottom, top, front, rear = HE_VENT
    if _y_on(bottom, z) < y < _y_on(top, z) and _z_on(front, y) < z < _z_on(rear, y):
        return "glass"
    if y < 1.72 and y > 0.72 and abs(z - HE_DOOR) < 0.012:
        return "dark"
    if z < _z_on(HE_WHITE_END, y):
        if y < 1.72 and (z > _z_on(HE_SWEEP, y) or y < _y_on(HE_CHIN, z)):
            return "white"
        if y > 1.72 and z > _z_on(HE_WIN_END, y) and y < _y_on(HE_WAIST, z):
            return "white"
    return "red"


def helicopter(coll):
    """The EMS helicopter without its rotors, in a red and white air rescue livery (no lettering): red
    roof, nose, tail boom and fan ring, white flanks and fin tips, dark glass right round the cabin."""
    b = _heli_builder("heli")
    door = [((HE_DOOR + d, 0.0), (HE_DOOR + d, 1.0)) for d in (-0.05, -0.012, 0.012, 0.05)]
    b.loft_z([(-3.44, 0.12, 1.5, 1.84, 2.0), (-3.34, 0.36, 1.26, 2.02, 2.0), (-3.12, 0.6, 1.02, 2.22, 2.1),
              (-2.8, 0.78, 0.84, 2.45, 2.2), (-2.4, 0.9, 0.7, 2.68, 2.4), (-1.95, 0.97, 0.6, 2.84, 2.6),
              (-1.4, 1.0, 0.55, 2.92, 2.8), (-0.6, 1.0, 0.54, 2.95, 2.9), (0.4, 1.0, 0.55, 2.95, 2.9),
              (0.85, 0.98, 0.64, 2.94, 2.8), (1.25, 0.91, 0.88, 2.9, 2.6), (1.65, 0.78, 1.22, 2.83, 2.4),
              (2.05, 0.6, 1.56, 2.74, 2.2), (2.5, 0.42, 1.8, 2.64, 2.0), (3.0, 0.32, 1.9, 2.56, 2.0),
              (4.2, 0.25, 1.94, 2.46, 2.0), (5.68, 0.19, 1.98, 2.4, 2.0)],
             _heli_part, [HE_SILL, HE_HEAD, HE_WIN_END, HE_SCREEN, HE_POST, HE_SWEEP, HE_CHIN, HE_WAIST,
                          HE_WHITE_END, *HE_VENT, *door, -0.035, 0.035])
    # Engine cowling on the roof: intakes at the front corners, exhaust pipes at the rear.
    b.loft_z([(-1.75, 0.22, 2.7, 2.92, 2.2), (-1.35, 0.5, 2.7, 3.12, 2.4), (-0.7, 0.66, 2.7, 3.3, 2.6),
              (0.5, 0.68, 2.7, 3.32, 2.6), (1.3, 0.58, 2.6, 3.2, 2.4), (2.0, 0.4, 2.5, 2.98, 2.2),
              (2.7, 0.18, 2.4, 2.68, 2.0)], lambda x, y, z: "red", segs=20)
    for sx in (-1, 1):
        b.box("dark", sx * 0.56, sx * 0.69, 2.98, 3.2, -0.62, -0.2)                         # intake
        b.box("dark", sx * 0.6, sx * 0.7, 2.98, 3.18, 0.2, 0.7)                             # cooling louvres
        for k in range(3):
            b.box("metal", sx * 0.6, sx * 0.708, 3.02 + 0.055 * k, 3.035 + 0.055 * k, 0.2, 0.7)
        b.tube("chrome", (sx * 0.3, 3.0, 1.15), (sx * 0.52, 3.24, 1.75), 0.15, 12)           # exhaust ...
        b.tube("dark", (sx * 0.517, 3.236, 1.74), (sx * 0.523, 3.243, 1.757), 0.12, 12)     # ... and its mouth
    b.cyl("dark", (0.0, 3.48, 0.0), 0.2, 0.46, "y", 12, r2=0.13)                             # mast
    # Fan ring round the open duct, white fin above and below it, stabilizer in front.
    _, hy, hz = HE_FAN
    n = 28
    for k in range(n):
        t0, t1 = 2 * math.pi * k / n, 2 * math.pi * (k + 1) / n
        r0, r1 = HE_DUCT
        ring = [(r0, t0), (r1, t0), (r1, t1), (r0, t1)]
        b.prism_x("red", [(hz + r * math.cos(t), hy + r * math.sin(t)) for r, t in ring], -0.17, 0.17)
    b.prism_x("white", [(5.9, 2.98), (6.82, 2.98), (7.38, 3.98), (7.3, 4.06), (6.42, 4.06), (6.28, 3.96)], -0.08, 0.08)
    b.prism_x("white", [(5.95, 1.42), (6.75, 1.42), (6.98, 0.98), (6.9, 0.92), (6.32, 0.92)], -0.08, 0.08)
    b.box("red", -1.25, 1.25, 2.14, 2.22, 5.02, 5.5)
    for t in (0.5, 2.6, 4.7):                                                               # struts of the fan hub
        b.tube("dark", (0.13, hy, hz), (0.13, hy + 0.68 * math.sin(t), hz + 0.68 * math.cos(t)), 0.03, 6)
    # Landing gear: skids turned up at the front, two bowed cross tubes, a step on each side.
    for sx in (-1, 1):
        b.tube("dark", (sx * 1.12, 0.06, -1.75), (sx * 1.12, 0.06, 1.45), 0.06)
        b.tube("dark", (sx * 1.12, 0.06, -1.75), (sx * 1.12, 0.16, -2.08), 0.055)
        b.tube("dark", (sx * 1.12, 0.16, -2.08), (sx * 1.12, 0.36, -2.3), 0.05)
        for z in (-1.15, 0.8):
            b.tube("dark", (sx * 1.12, 0.06, z), (sx * 0.98, 0.42, z), 0.05)
            b.tube("dark", (sx * 0.98, 0.42, z), (sx * 0.5, 0.66, z), 0.05)
        b.box("dark", sx * 1.0, sx * 1.24, 0.32, 0.36, -1.25, 0.9)
    # Door rail and handles, search light and camera under the nose, wire cutters, wipers, aerials.
    for sx in (-1, 1):
        b.box("dark", sx * 0.985, sx * 1.02, 1.64, 1.68, -0.7, 0.95)
        b.box("chrome", sx * 0.99, sx * 1.02, 1.5, 1.55, -0.68, -0.5)
        b.box("chrome", sx * 0.99, sx * 1.02, 1.5, 1.55, -1.02, -0.84)
        b.tube("dark", (sx * 0.12, 1.86, -3.35), (sx * 0.3, 2.42, -2.86), 0.018, 6)
    b.cyl("dark", (0.42, 0.46, -1.5), 0.15, 0.24, "z", 12)
    b.cyl("lamp", (0.42, 0.46, -1.63), 0.12, 0.02, "z", 12)
    b.cyl("dark", (-0.42, 0.52, -1.5), 0.07, 0.14, "y", 8)
    b.sphere("dark", (-0.42, 0.4, -1.5), 0.15)
    b.prism_x("dark", [(-1.95, 2.78), (-1.62, 2.8), (-1.95, 3.2)], -0.02, 0.02)
    b.prism_x("dark", [(-2.3, 0.72), (-2.0, 0.66), (-2.35, 0.36)], -0.02, 0.02)
    b.prism_x("dark", [(3.1, 2.5), (3.4, 2.48), (3.45, 2.78), (3.3, 2.78)], -0.015, 0.015)
    b.tube("dark", (0.0, 1.96, 3.9), (0.0, 1.35, 4.1), 0.018, 6)
    return b.finish(coll)


def heli_rotor(coll):
    """Main rotor, turning about the origin's Y axis: five dark blades with orange tips on a red-capped hub."""
    b = _heli_builder("heli_rotor")
    b.cyl("dark", (0.0, 0.0, 0.0), 0.3, 0.14, "y", 15)
    b.cyl("red", (0.0, 0.12, 0.0), 0.26, 0.12, "y", 15, r2=0.14)
    for k in range(5):
        b.spin = 2 * math.pi * k / 5
        b.box("metal", 0.2, 0.85, -0.06, 0.06, -0.09, 0.09)
        for part, r0, r1 in (("dark", 0.8, 4.2), ("board", 4.2, 4.6), ("dark", 4.6, 5.0), ("board", 5.0, HE_BLADE)):
            b.box(part, r0, r1, -0.025, 0.025, -0.17, 0.17)
    b.spin = 0.0
    return _heli_pivot(b, coll, HE_ROTOR)


def heli_fan(coll):
    """Fan in the tail ring, turning about the origin's X axis."""
    b = _heli_builder("heli_fan")
    b.cyl("metal", (0.0, 0.0, 0.0), 0.17, 0.2, "x", 14)
    for k in range(10):
        t = 2 * math.pi * k / 10
        b.box("dark", -0.03, 0.03, 0.38 * math.cos(t) - 0.23, 0.38 * math.cos(t) + 0.23,
              0.38 * math.sin(t) - 0.06, 0.38 * math.sin(t) + 0.06, rx=math.degrees(t))
    return _heli_pivot(b, coll, HE_FAN)


# ---------------------------------------------------------------- preview

def render_preview(objs, path):
    scene = bpy.context.scene
    xs = [0.0, 2.2, 4.2, 5.8, 6.8, 7.8, 9.2, 10.8, 12.6, 16.0, 18.5, 14.2, 21.5, 16.0, 16.0, 13.0, 25.5, 3.2, 3.6, 4.0, 1.2, 3.0]
    for ob, x in zip(objs, xs):
        ob.location = (x, 0, 0)
        ob.rotation_euler = (0, 0, math.radians(30))
    g = Builder("ground")
    g.box("metal", -2, 24, -0.02, 0.0, -3, 3)
    g.finish(scene.collection)
    cam_data = bpy.data.cameras.new("cam")
    cam_data.type = "ORTHO"
    cam_data.ortho_scale = 24.0
    cam = bpy.data.objects.new("cam", cam_data)
    scene.collection.objects.link(cam)
    target = Vector((10.5, 0, 0.5))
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
    scene.render.resolution_y = 800
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)


def vehicles(coll):
    """Every vehicle at real scale (see sized()). Each engine type is the engine drawn at
    its own size, with its own hose reel; the carrier's helmets share its stretch."""
    global STRETCH
    out = []
    for t in ("engine", "engine_gtlf", "engine_lf8", "engine_lf16"):
        if t == "engine_gtlf":  # drawn at real size, not stretched
            print("VEHICLE_STRETCH %s [%.4f, %.4f, %.4f, %.4f] (fit, see GT_FIT)" % ((t,) + GT_FIT))
            out += [engine_gtlf(coll), engine_gtlf_reel(coll), engine_gtlf_gun(coll)]
            continue
        if t in ("engine_lf8", "engine_lf16"):  # drawn at real size, not stretched
            fit, make, reel = (LF8_FIT, engine_lf8, engine_lf8_reel) if t == "engine_lf8" else (LF16_FIT, engine_lf16, engine_lf16_reel)
            print("VEHICLE_STRETCH %s [%.4f, %.4f, %.4f, %.4f] (fit, see LF8_FIT / LF16_FIT)" % ((t,) + fit))
            out += [make(coll), reel(coll)]
            continue
        sized(t, lambda c, t=t: engine(c, t))  # measured with the turret, so the stretch is the same as before it swivelled
        out += [engine(coll, t, with_gun=False), engine_reel(coll, t + "_reel"), engine_gun(coll, t + "_gun")]
    sized("carrier", crew_van)
    out += [crew_van(coll), crew_van_crew(coll)]
    for make, crew_make in ((carrier_4x4, carrier_4x4_crew), (carrier_mzf, carrier_mzf_crew), (carrier_mtf, carrier_mtf_crew)):
        ob = make(coll)
        out += [ob, crew_make(coll)]
        print("VEHICLE_STRETCH %s [%.4f, %.4f, %.4f, %.4f] (fit, see carrier_fit)" % ((ob.name,) + CARRIER_FIT[ob.name]))
        print("CARRIER_SIZE %s %s (m*0.6, x y z)" % (ob.name, tuple(round(d, 3) for d in ob.dimensions)))
    out += horse_carriage(coll)
    out += ladder_parts(coll)
    print("VEHICLE_STRETCH ladder [%.4f, %.4f, %.4f, %.4f] (fit, see LD_FIT)" % LD_FIT)
    for size_id, make in (("ambulance", ambulance), ("tow_truck", tow_truck),
                          ("car_sedan", lambda c: car(c, "car_sedan", False)),
                          ("car_hatch", lambda c: car(c, "car_hatch", True))):
        sized(size_id, make)
        out.append(make(coll))
    STRETCH = None
    return out


def main():
    reset_scene()
    coll = bpy.data.collections.new("units")
    bpy.context.scene.collection.children.link(coll)
    objs = [*vehicles(coll), hose_crew(coll), rescue_crew(coll), attack_crew(coll), ladder_hand(coll), chainsaw(coll), fire_beater(coll), traffic_cone(coll),
            gas_valve(coll), gas_valve_handle(coll), water_valve(coll), water_pump(coll), wrench(coll), civilian(coll, False),
            civilian(coll, True), hose_nozzle(coll), victim_down(coll), rescue_carry(coll),
            station_bay(coll), street_lamp(coll), hospital(coll),
            helicopter(coll), heli_rotor(coll), heli_fan(coll),
            roller_door(coll), station_office(coll), station_tower(coll), construction_site(coll),
            civ_rig(coll, "civ_a"), civ_rig(coll, "civ_b"), civ_rig(coll, "civ_c"),
            station_bay_old(coll), barn_wing(coll), *bay_walls(coll), station_bay_village(coll), station_office_village(coll),
            barn_wing(coll, "barn_wing_red", "barn_red"), station_office_old(coll), station_tower_old(coll),
            station_bay_modern(coll), glass_door(coll), station_office_modern(coll), station_tower_modern(coll)]
    if OUT_GLB:
        bpy.ops.object.select_all(action="DESELECT")
        for ob in objs:
            ob.select_set(True)
            for ch in ob.children:  # rigged models: the skinned mesh under its armature
                ch.select_set(True)
        bpy.ops.export_scene.gltf(filepath=OUT_GLB, export_format="GLB", use_selection=True,
                                  export_yup=True, export_apply=False, export_materials="EXPORT")
        print("KIT_EXPORTED", OUT_GLB, [o.name for o in objs])
    if OUT_PNG:
        render_preview(objs, OUT_PNG)
        print("PREVIEW_RENDERED", OUT_PNG)


main()
