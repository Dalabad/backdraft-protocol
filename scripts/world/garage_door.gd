extends Node3D
## Roll-up door of a house garage (the opening is drawn by building_kit._garage_face).
## Placed like the garage's wall: local +Z is out of the garage, the wall at z = 1.
## Rolls up while a car is going through (want()) and rolls down D.DOOR_HOLD seconds
## after, like the fire station's doors.

const D = preload("res://scripts/core/game_data.gd")
const BuildingKit = preload("res://scripts/world/building_kit.gd")
const ROLLED := 0.06  # scale of a rolled-up door

var open := 0.0   # 0 shut .. 1 up
var hold := 0.0
var tile := Vector2i.ZERO
var panel: Node3D


## `wall` = the garage tile's building transform turned to face the door's side.
func setup(wall: Transform3D, floor_h: float, mat: Material, slat_mat: Material) -> void:
	transform = wall
	var w := BuildingKit.GARAGE_DOOR_W * 2.0
	var h := floor_h * BuildingKit.GARAGE_DOOR_H
	panel = Node3D.new()
	panel.position = Vector3(0, h, 1.02)  # hangs from the top of the opening
	add_child(panel)
	var m := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(w, h, 0.03)
	m.mesh = bm
	m.material_override = mat
	m.position.y = -h * 0.5
	panel.add_child(m)
	for k in range(1, 5):
		var s := MeshInstance3D.new()
		var sm := BoxMesh.new()
		sm.size = Vector3(w, 0.03, 0.045)
		s.mesh = sm
		s.material_override = slat_mat
		s.position.y = -h * k / 5.0
		s.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		panel.add_child(s)


## Keep the door up (a car is about to go through, or is going through).
func want() -> void:
	hold = D.DOOR_HOLD


func is_open() -> bool:
	return open >= 1.0


func advance(dt: float) -> void:
	hold = maxf(0.0, hold - dt)
	var before := open
	open = move_toward(open, 1.0 if hold > 0.0 else 0.0, dt / D.DOOR_TIME)
	if open != before:
		panel.scale = Vector3(1, lerpf(1.0, ROLLED, open), 1)
