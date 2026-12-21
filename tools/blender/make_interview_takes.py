"""Animate and render the tutorial's single-speaker interview takes (FIREGAME-146).

Opens one actor's scene written by make_interview_jana.py (<char>_interview.blend: the set,
the lights, the seated actor), drops its five-second test animation and keys one take per
scene of docs/tutorial_narration_de.md from the recorded voice line:
  * the jaw follows the line's loudness, frame by frame;
  * the gestures of the scene's "Gesten" note (GESTURE_PLAN) start on the words they go
    with, found in the line's word timings;
  * blinks, a nod at the end of a sentence, raised brows on a question, breathing.
The voice timings come from tools outside the repo (take_timings.py: Whisper word times and a
loudness envelope per 1/24 s) as <out_dir>\\takes\\timings.json.

PiP takes are framed waist up for the small picture-in-picture (640x360); the full-screen
take 9.1 shows the seated actor wider at 1280x720. Frames are written as PNG to
<out_dir>\\takes\\<scene>\\ and encoded with the voice afterwards (Theora + Vorbis). The group
take of scene 0 is keyed by make_interview_group.py, which imports this file for its poses,
gestures and face animation.

Run (from WSL):
  "/mnt/c/Program Files/Blender Foundation/Blender 5.3/blender.exe" --background \\
      "E:\\tmp_interview\\jana_interview.blend" \\
      --python "$(wslpath -w tools/blender/make_interview_takes.py)" -- <out_dir> <mode> <scenes>

<mode>: poses (a still of every pose, for checking), preview (a few frames per take),
anim (all frames). <scenes>: comma-separated scene ids of this actor, or "all".
"""
import json
import math
import os
import random
import re
import sys

import bpy
from mathutils import Euler, Vector

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = ARGS[0] if ARGS else "E:\\tmp_interview"
MODE = ARGS[1] if len(ARGS) > 1 else "preview"
PICK = ARGS[2] if len(ARGS) > 2 else "all"

FPS = 24
PIP_RES = (640, 360)
PIP_LENS = 70.0          # waist-up framing for the small picture (mm)
PIP_AIM_BELOW_HEAD = 0.3   # the camera aims this far below the head joint (m)
FULL_RES = (1280, 720)
FULL_LENS = 55.0         # full-screen single take: seated actor from the knees up (mm)
FULL_AIM_BELOW_HEAD = 0.3
SAMPLES = 32
REACH_S = 0.3            # a gesture's hands get there this long after they start moving
LEAD_S = 0.25            # ... and start moving this long before their word
RETURN_S = 0.45          # back to rest after a gesture
JAW_MAX = 0.55

# ---------------------------------------------------------------- poses

PALM_TO_CAMERA = 1.3      # hand roll (radians) that shows the palm of a raised hand

# Arm poses: per bone (upperarm, lowerarm, hand) a direction in the actor's own frame
# (facing -Y towards the camera, +Z up); the x value is outwards, towards the arm's own side
# (+X for the left arm, -X for the right). An optional fourth value turns the hand about its length. The camera sees the actor's right on screen left,
# where the game is (the PiP sits bottom right).
POSE = {
    "rest": ((0.12, 0.05, -1.0), (-0.1, -1.0, -0.3), (-0.08, -1.0, -0.2), 1.5),   # hand lying flat on the thigh, palm down
    "chest_up": ((0.25, -0.35, -0.9), (-0.15, -0.45, 0.9), (-0.05, -0.25, 1.0), PALM_TO_CAMERA),
    "index_up": ((0.3, -0.4, -0.6), (-0.05, -0.3, 0.95), (0.0, -0.1, 1.0), PALM_TO_CAMERA),
    "chest_fwd": ((0.2, -0.4, -0.9), (-0.35, -0.95, 0.15), (-0.3, -0.95, 0.05)),
    "open_side": ((0.32, -0.55, -0.8), (0.4, -0.85, 0.22), (0.5, -0.7, 0.3)),
    "open_up": ((0.3, -0.5, -0.8), (0.2, -0.95, 0.2), (0.3, -0.9, 0.1)),
    "point_dl": ((0.45, -0.55, -0.7), (0.55, -0.8, -0.15), (0.6, -0.75, -0.25)),
    "wide": ((0.85, -0.3, -0.35), (0.8, -0.5, 0.2), (0.75, -0.5, 0.3)),
    "big": ((0.6, -0.5, -0.6), (0.6, -0.75, 0.2), (0.6, -0.7, 0.2)),
    "small": ((0.15, -0.5, -0.85), (-0.55, -0.8, 0.2), (-0.5, -0.85, 0.1)),
    "sweep_in": ((0.0, -0.7, -0.6), (-0.5, -0.85, 0.1), (-0.5, -0.8, 0.1)),
    "sweep_out": ((0.6, -0.55, -0.5), (0.75, -0.6, 0.1), (0.8, -0.5, 0.1)),
    "mouse_a": ((0.15, -0.5, -0.85), (-0.1, -1.0, 0.0), (-0.05, -1.0, -0.2)),
    "mouse_b": ((0.2, -0.5, -0.85), (0.3, -0.95, 0.0), (0.3, -0.95, -0.2)),
    "calm_high": ((0.25, -0.45, -0.85), (0.0, -0.95, 0.3), (0.0, -1.0, 0.0)),
    "calm_low": ((0.25, -0.45, -0.85), (0.0, -0.95, -0.15), (0.0, -1.0, -0.1)),
    "temple": ((0.55, -0.3, -0.15), (-0.55, -0.2, 0.8), (-0.5, 0.1, 0.85)),
    "ear": ((0.55, -0.2, -0.5), (-0.45, -0.15, 0.88), (-0.35, 0.25, 0.9)),   # hand cupped behind the ear
    "folded": ((0.12, -0.4, -1.0), (-0.55, -1.0, -0.25), (-0.6, -0.8, -0.35)),
    "tap_a": ((0.25, -0.5, -0.8), (-0.1, -0.9, 0.4), (-0.05, -0.95, 0.2)),
    "tap_b": ((0.25, -0.65, -0.7), (-0.1, -1.0, 0.15), (-0.05, -1.0, 0.0)),
    "palms_fwd": ((0.3, -0.4, -0.85), (0.05, -0.55, 0.85), (0.05, -0.2, 1.0)),
    "palms_fwd_b": ((0.3, -0.4, -0.85), (0.2, -0.55, 0.8), (0.2, -0.2, 1.0)),
    "barrier": ((0.25, -0.45, -0.85), (-0.15, -0.55, 0.85), (-0.1, -0.2, 1.0)),
    "carry": ((0.15, -0.45, -0.9), (0.0, -1.0, -0.3), (0.0, -1.0, -0.3)),
    "rising_high": ((0.4, -0.5, -0.4), (0.1, -0.5, 0.85), (0.1, -0.3, 0.95)),
    "wrist_a": ((0.2, -0.4, -0.9), (-0.35, -0.95, 0.15), (-0.3, -0.7, 0.6)),
    "steer_hi": ((0.3, -0.55, -0.75), (-0.25, -0.9, 0.45), (-0.25, -0.9, 0.45)),
    "steer_lo": ((0.3, -0.55, -0.75), (-0.25, -0.95, 0.05), (-0.25, -0.95, 0.05)),
    "arm_fwd": ((0.15, -0.95, -0.1), (0.1, -1.0, 0.15), (0.1, -1.0, 0.2)),
    "thumb_back": ((0.45, -0.3, -0.8), (-0.15, -0.3, 0.95), (0.0, 0.7, 0.7)),
    "hose_hi": ((0.2, -0.6, -0.75), (-0.2, -0.9, 0.4), (-0.2, -0.9, 0.4)),
    "hose_lo": ((0.2, -0.5, -0.85), (-0.2, -0.95, 0.0), (-0.2, -0.95, 0.0)),
    "flat_wide": ((0.9, -0.3, -0.3), (0.9, -0.4, 0.0), (0.9, -0.4, -0.05)),
    "point_up": ((0.5, -0.35, 0.05), (0.15, -0.25, 0.96), (0.1, -0.15, 1.0)),
    "pull_in": ((0.3, 0.2, -0.9), (-0.3, -0.9, 0.3), (-0.3, -0.9, 0.3)),
    "low_in": ((0.2, -0.5, -0.85), (-0.3, -0.95, -0.1), (-0.3, -0.95, -0.1)),
    "low_out": ((0.3, -0.5, -0.8), (0.5, -0.85, -0.1), (0.5, -0.85, -0.1)),
    "push_in": ((0.2, -0.5, -0.8), (-0.4, -0.9, 0.1), (-0.4, -0.9, 0.1)),
    "push_out": ((0.5, -0.5, -0.7), (0.8, -0.6, 0.1), (0.8, -0.6, 0.1)),
    "rub_a": ((0.15, -0.5, -0.85), (-0.6, -0.75, 0.2), (-0.55, -0.8, 0.15)),
    "rub_b": ((0.15, -0.55, -0.8), (-0.6, -0.8, 0.1), (-0.55, -0.85, 0.05)),
    "roll_hi": ((0.2, -0.5, -0.8), (-0.7, -0.6, 0.25), (-0.7, -0.6, 0.25)),
    "roll_lo": ((0.2, -0.5, -0.85), (-0.7, -0.6, -0.1), (-0.7, -0.6, -0.1)),
    "guns": ((0.3, -0.75, -0.55), (0.1, -1.0, 0.1), (0.1, -1.0, 0.1)),
    "fist_up": ((0.55, -0.3, 0.35), (0.2, -0.2, 0.96), (0.15, -0.1, 1.0)),
    "point_self": ((0.25, -0.2, -0.95), (-0.6, -0.5, 0.6), (-0.5, 0.6, 0.3)),
    "scale_hi": ((0.4, -0.45, -0.75), (0.35, -0.9, 0.3), (0.4, -0.85, 0.2)),
    "scale_lo": ((0.4, -0.45, -0.8), (0.35, -0.95, 0.0), (0.4, -0.9, -0.05)),
    "shrug": ((0.4, -0.3, -0.85), (0.45, -0.85, 0.25), (0.55, -0.8, 0.2)),
    "on_chest": ((0.12, -0.5, -0.85), (-0.75, -0.1, 0.65), (-0.8, 0.3, 0.35)),
    "to_camera": ((0.25, -0.7, -0.6), (0.05, -1.0, 0.25), (0.0, -0.8, 0.55)),
    # Wave: elbow low and out, forearm up, the hand swinging between out and in.
    "wave_a": ((0.35, -0.3, -1.0), (0.6, -0.65, 0.5), (0.75, -0.4, 0.55)),
    "wave_b": ((0.35, -0.3, -1.0), (0.6, -0.65, 0.5), (0.2, -0.6, 0.8)),
    # Two-finger salute: hand beside the head at the temple, then out towards the camera.
    "salute": ((0.8, -0.3, 0.12), (-0.65, -0.25, 0.72), (-0.8, -0.15, 0.4)),
    "salute_out": ((0.4, -0.55, -0.35), (0.15, -0.6, 0.8), (0.3, -0.6, 0.75)),
    # Standing (Lukas in scene 0): arms crossed over the chest, the left forearm in front; or hanging.
    "crossed_l": ((0.08, -0.62, -1.0), (-1.0, -0.28, 0.22), (-0.55, 0.45, 0.35)),
    "crossed_r": ((0.08, -0.5, -1.0), (-1.0, -0.28, 0.1), (-0.55, 0.45, 0.35)),
    "hanging": ((0.16, 0.02, -1.0), (0.08, -0.2, -1.0), (0.02, -0.12, -1.0)),
}

# Finger curl per finger (thumb, index, middle, ring, pinky): 0 straight, 1 fully bent.
HAND = {
    "relax": (0.2, 0.25, 0.3, 0.35, 0.4),
    "flat": (0.1, 0.12, 0.12, 0.13, 0.15),   # fingers lying along the thigh
    "open": (0.0, 0.05, 0.05, 0.05, 0.05),
    "fist": (0.8, 1.0, 1.0, 1.0, 1.0),
    "one": (0.8, 0.0, 1.0, 1.0, 1.0),
    "two": (0.8, 0.0, 0.0, 1.0, 1.0),
    "three": (0.8, 0.0, 0.0, 0.0, 1.0),
    "four": (0.8, 0.0, 0.0, 0.0, 0.0),
    "thumb": (0.0, 1.0, 1.0, 1.0, 1.0),
    "gun": (0.0, 0.0, 1.0, 1.0, 1.0),
}
FINGERS = ("thumb", "index", "middle", "ring", "pinky")
CURL = (1.2, 1.5, 1.0)      # bend of segment 01, 02, 03 at full curl (radians)
THUMB_CURL = (0.4, 0.7, 0.8)

R = ("rest", "flat")        # an arm at rest, hand flat on the thigh

# A gesture: steps of (seconds after its start, (left pose, left hand), (right pose, right hand)),
# plus optional head moves {"nod", "shake", "tilt", "ear"}. The right hand leads one-handed gestures.
def one(*steps):
    return [(t, R, (p, h)) for t, p, h in steps]


def both(*steps):
    return [(t, (p, h), (p2, h2)) for t, p, h, p2, h2 in steps]


GESTURES = {
    "sweep": one((0.0, "sweep_in", "open"), (0.9, "sweep_out", "open"), (1.6, "sweep_out", "open")),
    "count": one((0.0, "chest_up", "one"), (0.7, "chest_up", "two"), (1.4, "chest_up", "two")),
    "count1": one((0.0, "chest_up", "one"), (1.2, "chest_up", "one")),
    "count2": one((0.0, "chest_up", "two"), (1.2, "chest_up", "two")),
    "count3": one((0.0, "chest_up", "three"), (1.2, "chest_up", "three")),
    "count4": one((0.0, "chest_up", "one"), (0.8, "chest_up", "two"), (1.6, "chest_up", "three"), (2.4, "chest_up", "four"),
                  (3.0, "chest_up", "four")),
    "count5": one((0.0, "chest_up", "one"), (0.5, "chest_up", "open"), (1.3, "chest_up", "open")),
    "count3_fast": one((0.0, "chest_up", "one"), (0.35, "chest_up", "two"), (0.7, "chest_up", "three"), (1.4, "chest_up", "three")),
    "mouse_drag": one((0.0, "mouse_a", "relax"), (0.6, "mouse_b", "relax"), (1.2, "mouse_a", "relax"), (1.8, "mouse_b", "relax")),
    "point_dl": one((0.0, "point_dl", "one"), (1.3, "point_dl", "one")),
    "open_up": one((0.0, "open_up", "open"), (1.2, "open_up", "open")),
    "open_game": one((0.0, "open_side", "open"), (1.3, "open_side", "open")),
    "calm_down": one((0.0, "calm_high", "open"), (1.0, "calm_low", "open"), (1.4, "calm_low", "open")),
    "tap_temple": one((0.0, "temple", "one"), (1.0, "temple", "one")),
    "tap_air": one((0.0, "tap_a", "one"), (0.3, "tap_b", "one"), (0.6, "tap_a", "one"), (1.0, "tap_a", "one")),
    "nod_folded": both((0.0, "folded", "relax", "folded", "relax"), (1.3, "folded", "relax", "folded", "relax")) + ["nod"],
    "both_open": both((0.0, "open_side", "open", "open_side", "open"), (1.2, "open_side", "open", "open_side", "open")),
    "head_shake": ["shake"],
    "palms_forward": both((0.0, "palms_fwd", "open", "palms_fwd", "open"), (0.3, "palms_fwd_b", "open", "palms_fwd_b", "open"),
                          (0.6, "palms_fwd", "open", "palms_fwd", "open"), (0.9, "palms_fwd_b", "open", "palms_fwd_b", "open"),
                          (1.2, "palms_fwd", "open", "palms_fwd", "open")),
    "small": both((0.0, "small", "open", "small", "open"), (1.1, "small", "open", "small", "open")),
    "carry": both((0.0, "carry", "fist", "carry", "fist"), (1.3, "carry", "fist", "carry", "fist")),
    "rising": one((0.0, "calm_low", "open"), (1.6, "rising_high", "open"), (2.0, "rising_high", "open")),
    "arms_wide": both((0.0, "wide", "open", "wide", "open"), (1.6, "wide", "open", "wide", "open")),
    "hand_turn": one((0.0, "chest_fwd", "open"), (0.45, "wrist_a", "open"), (0.9, "chest_fwd", "open"), (1.2, "chest_fwd", "open")),
    "barrier": both((0.0, "barrier", "open", "barrier", "open"), (1.3, "barrier", "open", "barrier", "open")),
    "fist_palm": both((0.0, "small", "open", "small", "fist"), (0.35, "small", "open", "chest_fwd", "fist"),
                      (0.6, "small", "open", "small", "fist"), (1.1, "small", "open", "small", "fist")),
    "wrist_turn": one((0.0, "chest_fwd", "fist"), (0.35, "wrist_a", "fist"), (0.7, "chest_fwd", "fist"), (1.05, "wrist_a", "fist"),
                      (1.4, "chest_fwd", "fist")),
    "thumbs_up": one((0.0, "chest_up", "thumb"), (1.1, "chest_up", "thumb")),
    "steering": both((0.0, "steer_hi", "fist", "steer_lo", "fist"), (0.5, "steer_lo", "fist", "steer_hi", "fist"),
                     (1.0, "steer_hi", "fist", "steer_lo", "fist"), (1.4, "steer_hi", "fist", "steer_lo", "fist")),
    "arm_forward": one((0.0, "arm_fwd", "open"), (1.1, "arm_fwd", "open")),
    "thumb_shoulder": one((0.0, "thumb_back", "thumb"), (1.1, "thumb_back", "thumb")),
    "hose_pull": both((0.0, "hose_hi", "fist", "hose_lo", "fist"), (0.45, "hose_lo", "fist", "hose_hi", "fist"),
                      (0.9, "hose_hi", "fist", "hose_lo", "fist"), (1.35, "hose_lo", "fist", "hose_hi", "fist"),
                      (1.6, "hose_lo", "fist", "hose_hi", "fist")),
    "flat_wide": one((0.0, "chest_fwd", "open"), (0.6, "flat_wide", "open"), (1.3, "flat_wide", "open")),
    "index_up": one((0.0, "index_up", "one"), (1.1, "index_up", "one")),
    "press": one((0.0, "tap_a", "one"), (0.35, "tap_b", "one"), (0.8, "tap_b", "one")),
    "big_small": both((0.0, "big", "open", "big", "open"), (0.9, "big", "open", "big", "open"),
                      (1.3, "small", "open", "small", "open"), (2.0, "small", "open", "small", "open")),
    "hose_hold": both((0.0, "hose_hi", "fist", "hose_lo", "fist"), (1.3, "hose_hi", "fist", "hose_lo", "fist")),
    "point_up": one((0.0, "point_up", "one"), (1.1, "point_up", "one")),
    "pull_out": both((0.0, "arm_fwd", "fist", "arm_fwd", "fist"), (0.6, "pull_in", "fist", "pull_in", "fist"),
                     (1.0, "pull_in", "fist", "pull_in", "fist")),
    "sweep_flat": one((0.0, "low_in", "open"), (0.4, "low_out", "open"), (0.8, "low_in", "open"), (1.2, "low_out", "open")),
    "push_aside": one((0.0, "push_in", "open"), (0.7, "push_out", "open"), (1.2, "push_out", "open")),
    "rub_hands": both((0.0, "rub_a", "open", "rub_b", "open"), (0.2, "rub_b", "open", "rub_a", "open"),
                      (0.4, "rub_a", "open", "rub_b", "open"), (0.6, "rub_b", "open", "rub_a", "open"),
                      (0.8, "rub_a", "open", "rub_b", "open")),
    "roll_arms": both((0.0, "roll_hi", "fist", "roll_lo", "fist"), (0.17, "roll_lo", "fist", "roll_hi", "fist"),
                      (0.34, "roll_hi", "fist", "roll_lo", "fist"), (0.5, "roll_lo", "fist", "roll_hi", "fist"),
                      (0.67, "roll_hi", "fist", "roll_lo", "fist"), (0.84, "roll_lo", "fist", "roll_hi", "fist")),
    "finger_guns": both((0.0, "guns", "gun", "guns", "gun"), (1.1, "guns", "gun", "guns", "gun")),
    "fist_up": one((0.0, "fist_up", "fist"), (1.1, "fist_up", "fist")),
    "point_self": one((0.0, "point_self", "one"), (1.0, "point_self", "one")),
    "scale": both((0.0, "scale_hi", "open", "scale_lo", "open"), (0.6, "scale_lo", "open", "scale_hi", "open"),
                  (1.2, "scale_hi", "open", "scale_lo", "open"), (1.5, "scale_hi", "open", "scale_lo", "open")),
    "shrug": both((0.0, "shrug", "open", "shrug", "open"), (1.0, "shrug", "open", "shrug", "open")) + ["tilt"],
    "several": one((0.0, "chest_up", "open"), (1.1, "chest_up", "open")),
    "hands_wide": both((0.0, "wide", "open", "wide", "open"), (1.3, "wide", "open", "wide", "open")),
    "listen": one((0.0, "ear", "open"), (1.6, "ear", "open")) + ["turn"],
    "wave": one((0.0, "wave_a", "open"), (0.33, "wave_b", "open"), (0.67, "wave_a", "open"), (1.0, "wave_b", "open"),
                (1.33, "wave_a", "open")),
    "on_heart": one((0.0, "on_chest", "open"), (1.6, "on_chest", "open")),
    "salute": one((0.0, "salute", "two"), (0.5, "salute", "two"), (0.9, "salute_out", "two"), (1.3, "salute_out", "two")),
    "to_camera": one((0.0, "to_camera", "open"), (1.2, "to_camera", "open")),
    "folded_hold": both((0.0, "folded", "relax", "folded", "relax"), (6.0, "folded", "relax", "folded", "relax")),
}

# Per take: (words the gesture goes with, gesture), in speaking order. The words are looked
# up in the line's word timings (punctuation and case ignored); docs/tutorial_narration_de.md
# describes the same gestures in its "Gesten" notes.
GESTURE_PLAN = {
    "1.1_jana": [("ganz schön was los", "sweep"), ("Nimm dafür", "count"), ("Alternativ", "mouse_drag")],
    "1.1a_jana": [("schau mal", "point_dl"), ("mit ganz viel Wasser", "open_up")],
    "1.1b_jana": [("Da wartet", "calm_down"), ("höchste Priorität", "tap_temple")],
    "1.1c_michael": [("versperrt", "barrier"), ("gemeinsam", "fist_palm")],
    "1.2_jana": [("Gut gemacht", "nod_folded"), ("Drehe einfach", "point_dl")],
    "1.3_michael": [("Kein Problem", "thumbs_up"), ("Halt das Mausrad", "wrist_turn")],
    "1.4_jana": [("Pfeile am Rand", "point_dl"), ("Klick einfach", "tap_air")],
    "1.5_lukas": [("Okay", "thumbs_up")],
    "2.1_michael": [("Fahrzeug los", "fist_palm"), ("1 bis 5", "count5"), ("Oder klick", "point_dl")],
    "2.2_michael": [("klick aufs Feuer", "steering"), ("los geht's", "arm_forward")],
    "2.3_michael": [("im Tank", "thumb_shoulder"), ("einen Schlauch", "hose_pull"), ("nie aus", "flat_wide")],
    "2.4_jana": [("Super", "both_open"), ("gar nicht schlimm", "head_shake"), ("Oder klick", "tap_air")],
    "3.1_michael": [("Ganz normale Flammen", "count1"), ("schwarzer Rauch", "count2"), ("Mit Wasser", "index_up"),
                    ("Blaue Funken", "count3"), ("Wasser und Schaum", "index_up"), ("drückst C", "press")],
    "3.2_michael": [("Genau so", "thumbs_up"), ("wechselst du", "wrist_turn")],
    "4.1_jana": [("Jetzt darf", "open_game"), ("seine Garage", "point_dl")],
    "4.2_michael": [("Die Mannschaft", "thumb_shoulder"), ("nie jemanden", "both_open")],
    "5.1_jana": [("ganz viel auf einmal", "nod_folded"), ("Drück P", "point_dl")],
    "5.2_jana": [("zu schnell", "calm_down"), ("Nachdenken", "tap_temple")],
    "5.3_lukas": [("Lieblingstrick", "rub_hands"), ("rast die Zeit", "roll_arms"), ("wieder normal", "finger_guns")],
    "6.1_jana": [("Keine Tasten", "palms_forward"), ("Wähl ein Fahrzeug", "count4")],
    "6.2_lukas": [("Wow", "fist_up"), ("meiner auch", "point_self")],
    "7.1_michael": [("zwei ganz verschiedene", "big_small"), ("zwei Trupps", "count2"), ("Schlauch in der Hand", "hose_hold"),
                    ("oben drauf", "point_up")],
    "7.2_jana": [("das kleine Auto", "small"), ("klickt auf die Person", "point_dl"), ("auf der Trage", "carry")],
    "7.3_jana": [("Übrigens", "open_game"), ("Schon wird aus", "hand_turn")],
    "7.4_michael": [("ein Autounfall", "index_up"), ("holt die Leute", "pull_out"), ("Schaum drauf", "sweep_flat"),
                    ("räumt der Abschleppwagen", "push_aside"),
                    ("Überprüfe am besten", "index_up"), ("reibungslos", "thumbs_up")],
    "7.5_lukas": [("beide Autos", "scale"), ("Schick einfach", "shrug"), ("mehrere Fahrzeuge", "several")],
    "7.6_lukas": [("Großes Auto", "hands_wide"), ("kleines Auto", "small"), ("verstanden", "tap_temple")],
    "8.1_jana": [("Einen, wenn niemand", "count4"), ("füllen den großen Balken", "rising"), ("etwas Großes", "arms_wide")],
    "8.2_lukas": [("In drei Bäumen", "count3_fast"), ("richtig schön", "hands_wide")],
    "8.3_michael": [("Ach ja", "both_open"), ("Garagen und Fahrzeuge", "thumb_shoulder")],
    "9.1_jana": [("Das war's", "both_open"), ("hörst du das", "listen"), ("Viel Glück", "wave")],
}
# Scene 0, keyed by make_interview_group.py: per speaker part, as in docs/tutorial_narration_de.md.
GROUP_PLAN = {
    "0_jana_1": [("Ich bin", "on_heart")],   # Whisper hears "Ich bin Diana"
    "0_michael": [("ich bin der Michael", "salute")],
    "0_lukas": [("Und ich bin der Lukas", "lukas_wave")],
    "0_jana_2": [("Und deiner auch", "to_camera"), ("Keine Sorge", "folded_hold")],
}
GESTURES["lukas_wave"] = both((0.0, "wave_a", "open", "hanging", "relax"), (0.33, "wave_b", "open", "hanging", "relax"),
                              (0.67, "wave_a", "open", "hanging", "relax"), (1.0, "wave_b", "open", "hanging", "relax"),
                              (1.33, "wave_a", "open", "hanging", "relax"), (1.6, "wave_a", "open", "hanging", "relax"))
FULL_SCREEN = ("0", "9.1")   # framed full screen; scene 0 is the group take

# ---------------------------------------------------------------- helpers

def rot_path(pb):
    return "rotation_quaternion" if pb.rotation_mode == "QUATERNION" else "rotation_euler"


def aim(arm, bone, direction):
    """Turn a pose bone so its Y axis points along `direction` (world space)."""
    bpy.context.view_layer.update()
    pb = arm.pose.bones[bone]
    wm = arm.matrix_world @ pb.matrix
    cur = (wm.to_3x3() @ Vector((0, 1, 0))).normalized()
    q = cur.rotation_difference(Vector(direction).normalized())
    rot = q.to_matrix() @ wm.to_3x3()
    from mathutils import Matrix
    pb.matrix = arm.matrix_world.inverted() @ (Matrix.Translation(wm.translation) @ rot.to_4x4())


def norm(w):
    return re.sub(r"[^a-zäöüß0-9]", "", w.lower())


def find_words(words, phrase, after):
    """Start time of `phrase` in the word timings, at or after `after` seconds; None if absent."""
    want = [norm(w) for w in phrase.split() if norm(w)]
    have = [norm(w[0]) for w in words]
    for i in range(len(have) - len(want) + 1):
        if words[i][1] >= after - 0.01 and have[i:i + len(want)] == want:
            return words[i][1]
    # Whisper may split or join words ("Erst mal" / "Erstmal"): match the run of characters.
    joined = "".join(want)
    for i in range(len(have)):
        if words[i][1] < after - 0.01:
            continue
        acc = ""
        for j in range(i, len(have)):
            acc += have[j]
            if acc == joined:
                return words[i][1]
            if not joined.startswith(acc):
                break
    return None


# ---------------------------------------------------------------- take

def actor():
    arm = next(o for o in bpy.data.objects if o.type == "ARMATURE")
    body = next(o for o in bpy.data.objects if o.type == "MESH" and o.parent == arm and o.name.endswith(".body"))
    return arm, body


def clear_animation(arm, body):
    arm.animation_data_clear()
    for o in bpy.data.objects:
        if o.type == "MESH" and o.data.shape_keys and o.data.shape_keys.animation_data:
            o.data.shape_keys.animation_data_clear()


def set_hand(arm, side, curls):
    """Bend the fingers: they curl towards the palm about their local X axis (MPFB game_engine rig)."""
    for finger, c in zip(FINGERS, curls):
        bends = THUMB_CURL if finger == "thumb" else CURL
        for seg, b in zip(("01", "02", "03"), bends):
            pb = arm.pose.bones.get(f"{finger}_{seg}_{side}")
            if pb is None:
                continue
            pb.rotation_mode = "XYZ"
            pb.rotation_euler = Euler((c * b, 0.0, 0.0))


def roll_hand(arm, side, angle):
    """Turn the hand about its own length (palm towards the camera for counting, thumbs up)."""
    if angle:
        bpy.context.view_layer.update()
        pb = arm.pose.bones["hand_" + side]
        from mathutils import Matrix
        pb.matrix = pb.matrix @ Matrix.Rotation(angle if side == "l" else -angle, 4, "Y")


def pose_arms(arm, left, right):
    for side, sx, (pose, hand) in (("l", 1.0, left), ("r", -1.0, right)):
        for bone, d in zip(("upperarm", "lowerarm", "hand"), POSE[pose][:3]):
            aim(arm, f"{bone}_{side}", (d[0] * sx, d[1], d[2]))
        roll_hand(arm, side, POSE[pose][3] if len(POSE[pose]) > 3 else 0.0)
        set_hand(arm, side, HAND[hand])


ARM_KEYS = [f"{b}_{s}" for s in ("l", "r") for b in ("upperarm", "lowerarm", "hand")] + \
           [f"{f}_{n}_{s}" for s in ("l", "r") for f in FINGERS for n in ("01", "02", "03")]


LAST_QUAT = {}   # bone -> the quaternion keyed last in this take
BASE_QUAT = {}   # arm bone -> its seated pose (quaternion): every key aims from here


def key_arms(arm, frame, left, right):
    """Key both arms in a pose. Arm bones are keyed as quaternions, each on the same side as
    its previous key, so the blend between two poses takes the short way round (Euler keys
    let a hand spin a full turn when an angle wrapped)."""
    for b in ARM_KEYS[:6]:
        pb = arm.pose.bones[b]
        pb.rotation_mode = "QUATERNION"
        # Aim from the seated pose, not from the last key: aim() keeps the bone's current
        # twist, so starting from the last key would add the palm turn up key after key.
        pb.rotation_quaternion = BASE_QUAT[b]
    pose_arms(arm, left, right)
    bpy.context.view_layer.update()
    for b in ARM_KEYS:
        pb = arm.pose.bones.get(b)
        if pb is None:
            continue
        if pb.rotation_mode == "QUATERNION":
            q = pb.rotation_quaternion.copy()
            if b in LAST_QUAT and q.dot(LAST_QUAT[b]) < 0:
                q.negate()
                pb.rotation_quaternion = q
            LAST_QUAT[b] = q
        pb.keyframe_insert(rot_path(pb), frame=frame)


def gesture_keys(plan, words, duration, rest=None, after=0.0):
    """[(frame, left, right)] arm keys and [(frame, kind)] head moves for a take. `rest` is the
    (left, right) pose between gestures (both hands on the thighs unless given); words before
    `after` seconds are not searched."""
    rest_l, rest_r = rest or (R, R)
    keys = [(1, rest_l, rest_r)]
    heads = []
    t_prev_end = after
    starts = []
    for phrase, name in plan:
        t = find_words(words, phrase, after)
        if t is None:
            print("TAKE warning: words not found:", phrase)
            continue
        starts.append((t, name))
        after = t
    for i, (t, name) in enumerate(starts):
        g = GESTURES[name]
        steps = [s for s in g if isinstance(s, tuple)]
        heads += [(t, h) for h in g if isinstance(h, str)]
        if not steps:
            continue
        t0 = max(t - LEAD_S, t_prev_end + 0.05, 0.05)
        nxt = starts[i + 1][0] - LEAD_S if i + 1 < len(starts) else duration - 0.3
        f_move = round(t0 * FPS) + 1
        if f_move > keys[-1][0] + 1:
            keys.append((f_move, keys[-1][1], keys[-1][2]))   # hold until the move starts
        last = None
        for off, left, right in steps:
            f = round((t0 + REACH_S + off) * FPS) + 1
            f = min(f, round(nxt * FPS))
            if f <= keys[-1][0]:
                f = keys[-1][0] + 2
            keys.append((f, left, right))
            last = (left, right)
        end_t = (keys[-1][0] - 1) / FPS
        if nxt - end_t > RETURN_S + 0.35:
            keys.append((round((end_t + RETURN_S) * FPS) + 1, rest_l, rest_r))
        t_prev_end = (keys[-1][0] - 1) / FPS
    last_f = round(duration * FPS) + 1
    if keys[-1][1:] != (rest_l, rest_r):
        keys.append((max(keys[-1][0] + round(RETURN_S * FPS), last_f - 2), rest_l, rest_r))
    return keys, heads


def face(body, arm, data, heads, seed):
    keys = body.data.shape_keys.key_blocks
    env = data["env"]
    frames = len(env)
    jaw = keys["jawOpen"]
    # Jaw: the loudness, lightly smoothed and gated so pauses close the mouth.
    prev = 0.0
    for i, v in enumerate(env):
        v = 0.0 if v < 0.08 else v
        val = prev * 0.35 + v * 0.65
        prev = val
        jaw.value = min(JAW_MAX, val * JAW_MAX)
        jaw.keyframe_insert("value", frame=i + 1)
    for fc in body.data.shape_keys.animation_data.action.fcurves if hasattr(body.data.shape_keys.animation_data.action, "fcurves") else []:
        for kp in fc.keyframe_points:
            kp.interpolation = "LINEAR"
    rnd = random.Random(seed)
    f = rnd.randint(18, 40)
    while f < frames - 6:
        for k in ("eyeBlinkLeft", "eyeBlinkRight"):
            for fr, v in ((f, 0.0), (f + 2, 1.0), (f + 4, 0.0)):
                keys[k].value = v
                keys[k].keyframe_insert("value", frame=fr)
        f += rnd.randint(55, 100)
    keys["mouthSmileLeft"].value = 0.3
    keys["mouthSmileLeft"].keyframe_insert("value", frame=1)
    # Brows up on a question.
    brow = keys["browInnerUp"]
    brow.value = 0.0
    brow.keyframe_insert("value", frame=1)
    for w, s, e in data["words"]:
        if w.endswith("?"):
            f = round(s * FPS) + 1
            for fr, v in ((max(2, f - 8), 0.0), (f, 0.6), (f + 14, 0.0)):
                brow.value = v
                brow.keyframe_insert("value", frame=fr)

    # Head: small moves, a nod after each sentence, the gestures' own head moves.
    head = arm.pose.bones["head"]
    head.rotation_mode = "XYZ"
    base = head.rotation_euler.copy()

    def key_head(fr, rx=0.0, rz=0.0, ry=0.0):
        head.rotation_euler = (base.x + rx, base.y + ry, base.z + rz)
        head.keyframe_insert("rotation_euler", frame=max(1, fr))

    moves = [(1, 0.0, 0.0, 0.0)]
    ends = [e for w, s, e in data["words"] if w and w[-1] in ".!?"]
    for e in ends:
        f = round(e * FPS) + 1
        moves += [(f - 3, 0.0, 0.0, 0.0), (f + 3, 0.06, 0.0, 0.0), (f + 10, 0.0, 0.0, 0.0)]
    for t, kind in heads:
        f = round(t * FPS) + 1
        if kind == "nod":
            moves += [(f, 0.0, 0.0, 0.0), (f + 5, 0.1, 0.0, 0.0), (f + 10, 0.0, 0.0, 0.0), (f + 15, 0.08, 0.0, 0.0),
                      (f + 21, 0.0, 0.0, 0.0)]
        elif kind == "shake":
            moves += [(f, 0.0, 0.0, 0.0), (f + 5, 0.0, 0.12, 0.0), (f + 10, 0.0, -0.12, 0.0), (f + 15, 0.0, 0.1, 0.0),
                      (f + 20, 0.0, 0.0, 0.0)]
        elif kind == "turn":   # listening to the side
            moves += [(f, 0.0, 0.0, 0.0), (f + 8, 0.03, 0.35, 0.06), (f + 34, 0.03, 0.35, 0.06), (f + 44, 0.0, 0.0, 0.0)]
        elif kind == "tilt":
            moves += [(f, 0.0, 0.0, 0.0), (f + 6, 0.0, 0.0, 0.12), (f + 22, 0.0, 0.0, 0.12), (f + 30, 0.0, 0.0, 0.0)]
    # Slow drift between the beats.
    for f in range(30, frames, 60):
        moves.append((f, rnd.uniform(-0.03, 0.04), rnd.uniform(-0.05, 0.05), 0.0))
    moves.sort()
    last = -99
    for fr, rx, rz, ry in moves:
        if fr - last >= 3 and fr <= frames + 2:
            key_head(fr, rx, rz, ry)
            last = fr
    head.rotation_euler = base

    chest = arm.pose.bones["spine_03"]
    chest.rotation_mode = "XYZ"
    cb = chest.rotation_euler.copy()
    for fr in range(1, frames + 48, 96):
        chest.rotation_euler = cb
        chest.keyframe_insert("rotation_euler", frame=fr)
        chest.rotation_euler = (cb.x - 0.015, cb.y, cb.z)
        chest.keyframe_insert("rotation_euler", frame=fr + 48)
    chest.rotation_euler = cb


def frame_camera(arm, full=False):
    """Aim the camera at the actor: waist up for the PiP, from the knees up full screen."""
    scene = bpy.context.scene
    cam = scene.camera
    head = arm.matrix_world @ arm.pose.bones["head"].head
    cam.data.lens = FULL_LENS if full else PIP_LENS
    look = Vector((head.x, head.y, head.z - (FULL_AIM_BELOW_HEAD if full else PIP_AIM_BELOW_HEAD)))
    cam.rotation_euler = (look - cam.location).to_track_quat("-Z", "Y").to_euler()
    cam.data.dof.focus_distance = (head - cam.location).length
    scene.render.resolution_x, scene.render.resolution_y = FULL_RES if full else PIP_RES
    scene.render.resolution_percentage = 100


def render_settings():
    scene = bpy.context.scene
    scene.render.engine = "BLENDER_EEVEE"
    scene.eevee.taa_render_samples = SAMPLES
    if hasattr(scene.eevee, "use_raytracing"):
        scene.eevee.use_raytracing = True
    scene.view_settings.view_transform = "AgX"
    try:
        scene.view_settings.look = "AgX - Medium High Contrast"
    except TypeError:
        pass
    scene.render.fps = FPS
    scene.render.image_settings.file_format = "PNG"
    scene.render.use_persistent_data = True   # the set is not rebuilt for every frame


def main():
    arm, body = actor()
    char = arm.name.split(".")[0].lower() if arm.name.split(".")[0].lower() in ("jana", "michael", "lukas") else \
        os.path.basename(bpy.data.filepath).split("_")[0]
    timings = json.load(open(os.path.join(OUT, "takes", "timings.json"), encoding="utf-8"))
    render_settings()
    # The seated rest pose and the head's rest, as built.
    rest_rot = {pb.name: (pb.rotation_mode, tuple(getattr(pb, rot_path(pb)))) for pb in arm.pose.bones}
    clear_animation(arm, body)
    scene = bpy.context.scene

    def reset_pose():
        for pb in arm.pose.bones:
            mode, v = rest_rot[pb.name]
            pb.rotation_mode = mode
            setattr(pb, rot_path(pb), v)
            if pb.name in ARM_KEYS[:6] and mode != "QUATERNION":
                # Arm bones stay in quaternion mode: their keys are quaternions (key_arms).
                q = pb.matrix_basis.to_quaternion()
                pb.rotation_mode = "QUATERNION"
                pb.rotation_quaternion = q
        bpy.context.view_layer.update()

    reset_pose()
    BASE_QUAT.update({b: arm.pose.bones[b].rotation_quaternion.copy() for b in ARM_KEYS[:6]})

    if MODE == "poses":
        names = [n for n in GESTURES if any(isinstance(s, tuple) for s in GESTURES[n])]
        for n in names:
            reset_pose()
            steps = [s for s in GESTURES[n] if isinstance(s, tuple)]
            _t, left, right = steps[len(steps) // 2]
            pose_arms(arm, left, right)
            bpy.context.view_layer.update()
            scene.render.filepath = os.path.join(OUT, "takes", "poses_" + char, n + ".png")
            bpy.ops.render.render(write_still=True)
        print("TAKES poses done")
        return

    frame_camera(arm)
    takes = [k for k in GESTURE_PLAN if k.endswith("_" + char) and k.split("_")[0] != "0"]
    if PICK != "all":
        want = PICK.split(",")
        takes = [k for k in takes if k.split("_")[0] in want]
    for key in takes:
        data = timings[key]
        reset_pose()
        clear_animation(arm, body)
        frame_camera(arm, full=key.split("_")[0] in FULL_SCREEN)
        frames = math.ceil(data["duration"] * FPS)
        scene.frame_start, scene.frame_end = 1, frames
        keys, heads = gesture_keys(GESTURE_PLAN[key], data["words"], data["duration"])
        LAST_QUAT.clear()
        for frame, left, right in keys:
            key_arms(arm, frame, left, right)
        reset_pose()
        face(body, arm, data, heads, seed=hash(key) % 1000)
        out_dir = os.path.join(OUT, "takes", key.split("_")[0])
        if MODE == "preview":
            for fr in sorted({k[0] for k in keys} | {frames // 2}):
                scene.frame_set(min(fr + 3, frames))
                scene.render.filepath = os.path.join(out_dir, "preview_%04d.png" % fr)
                bpy.ops.render.render(write_still=True)
        else:
            scene.render.filepath = os.path.join(out_dir, "f_")
            scene.render.use_overwrite = True
            bpy.ops.render.render(animation=True)
        print("TAKE done", key, frames, "frames")
    print("TAKES done")


if __name__ == "__main__":   # imported by make_interview_group.py for its tables and keying
    main()
