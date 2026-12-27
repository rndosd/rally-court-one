extends RefCounted
## One player's simulation state. Only game.gd mutates it.

var id := 0
var team := 0
var f := 1.0
var skin := 0
var human := false

var x := 0.0
var z := 0.0
var vx := 0.0
var vz := 0.0
var home := Vector2.ZERO
var feet := preload("res://play/footwork.gd").new()
# Load carried by a controlled stop. A jumping player keeps the take-off load.
var brace := 1.0
var jump_at := -5.0

## {} when idle. See game.gd for the keys.
var act: Dictionary = {}
var plan: Dictionary = {}
var lock := 0.0
var lead := false
var bump_until := 0.0
var whiff_at := -2.0

var ready := 0.0
var back := 0.0
var high := 0.0

# Latest command and the edges found in it.
var cx := 0.0
var cz := 0.0
var hit := false
var hop := false
var side := 1
var hit_count := -1
var hop_count := -1
var axis_at := -5.0
var tapped := false
var tap_side := 1
var tap_axis := Vector2.ZERO
var jump := false
var held_at := -5.0
var regrip := false
var shields := 0
var wrong_streak := 0
var early_at := -1.0
var early_side := 1
var tried := -1
var idle := 3.0


func spot() -> Vector2:
	return Vector2(x, z)


func clear_input() -> void:
	cx = 0.0
	cz = 0.0
	hit = false
	hop = false
	tapped = false
	tap_axis = Vector2.ZERO
	jump = false
	early_at = -1.0
	regrip = false
