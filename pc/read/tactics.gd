extends RefCounted
## One opponent per match. Observe completed human receptions, then choose
## one course at the CPU's initial read. No input polling or mid-swing edits.
const Shots = preload("res://play/shots.gd")
const SHORT := 0
const FLAT := 1
const DEEP := 2
const WINDOW := 32
const MIN_SAMPLES := 3

# Approximate *receiver* depths for a balanced contact, including the step
# behind the cork. Drives use the safer low window. Only Shots.launch solves
# a flight, once the real position, timing, balance and grip are known.
const DEPTH := {
	"net": 1.37, "drop": 1.58, "smash": 3.20, "drive": 3.84,
	"clear": 5.54, "lift": 4.96,
}
var _history: Array[Vector4] = []
var _side := [0.0, 0.0, 0.0]
var _length := 0.0
var _recent: Array[Vector2] = []
var _turn := 0


static func _family(kind: String) -> int:
	if kind in ["net", "drop"]:
		return SHORT
	if kind in ["smash", "drive"]:
		return FLAT
	return DEEP


## x,y = sample count and summed difficulty. Shrink small samples toward
## neutral. A lone miss or an untested alternative cannot establish a bias.
static func _difference(a: Vector2, b: Vector2) -> float:
	if minf(a.x, b.x) < MIN_SAMPLES:
		return 0.0
	var pa := (a.y + 1.0) / (a.x + 2.0)
	var pb := (b.y + 1.0) / (b.x + 2.0)
	var noise := sqrt(pa * (1.0 - pa) / (a.x + 3.0) + pb * (1.0 - pb) / (b.x + 3.0))
	var excess := absf(pb - pa) - 1.6 * noise
	return signf(pb - pa) * clampf(2.5 * excess, 0.0, 1.0)


## Lane is world x / half-width. Depth is distance from the net / 6.70.
## Exclude serves, saves, invalid observations and central lanes from their
## respective comparisons. Compare left vs right within each shot family.
func observe(incoming: String, lane: float, depth: float, returned: bool) -> void:
	if not DEPTH.has(incoming) or not is_finite(lane) or not is_finite(depth):
		return
	if absf(lane) > 1.0 or depth < 0.0 or depth > 1.0:
		return
	# Learn completed receptions and misses, never private contact quality.
	var cost := 0.0 if returned else 1.0
	_history.append(Vector4(lane, depth, _family(incoming), cost))
	if _history.size() > WINDOW:
		_history.pop_front()
	var left := [Vector2.ZERO, Vector2.ZERO, Vector2.ZERO]
	var right := left.duplicate()
	var front := Vector2.ZERO
	var back := Vector2.ZERO
	for sample in _history:
		var group := int(sample.z)
		var tally := Vector2(1.0, sample.w)
		if sample.x < -0.2:
			left[group] += tally
		elif sample.x > 0.2:
			right[group] += tally
		if sample.y < 0.36:
			front += tally
		elif sample.y > 0.69:
			back += tally
	for k in 3:
		_side[k] = _difference(left[k], right[k])
	_length = _difference(front, back)


func _choice(aim: float, push: float, kind: String, intent: String) -> Dictionary:
	return {"aim": aim, "push": push, "intent": intent, "family": _family(kind)}


# Do not count a planned course before the return or line call.
func commit(aim: float, family: int) -> void:
	_recent.append(Vector2(aim, family))
	if _recent.size() > 2:
		_recent.pop_front()
	_turn += 1


## Approximate the horizontal intercept by interpolating from CPU contact
## to the landing lane. Both aimX and court x are positive on screen right.
static func _target(touch: Vector3, kind: String, aim: float, room: float) -> Vector2:
	var depth: float = DEPTH[kind]
	var share := clampf((absf(touch.z) + depth - 0.75) / (absf(touch.z) + float(Shots.GOAL[kind][0])), 0.0, 1.0)
	return Vector2(lerpf(touch.x, room * clampf(aim * 1.12, -1.0, 1.0), share), -depth)


static func _travel(delta: Vector2) -> float:
	return Vector2(maxf(0.0, absf(delta.x) - 0.52), delta.y).length()


func choose(info: Dictionary) -> Dictionary:
	var touch: Vector3 = info.touch
	var player: Vector2 = info.player
	var velocity: Vector2 = info.velocity
	var doubles := info.get("partner") is Vector2
	var partner: Vector2 = info.partner if doubles else player
	var pressure := clampf(info.pressure, 0.0, 1.0)
	var aggression := clampf(info.aggression, 0.0, 1.0)
	var skill := smoothstep(10.0, 96.0, float(info.level))
	var near := absf(touch.z) < 2.18
	var air:float = info.get("jump",.32 if info.mode == "high" else .0)
	var over: bool = info.mode != "low"
	var quality := 0.9 - 0.42 * pressure
	var aim := clampf(info.aim, -1.0, 1.0)
	var push := signf(float(info.push))
	var kind := Shots.choose_shot(touch.y, near, push, air, quality, false, over)
	if skill <= 0.0:
		return _choice(aim, push, kind, "기본 코스")
	# A late lunge calls for a compact recovery. Don't fish for an angle
	# off the floor or override the existing emergency block with a smash.
	if pressure >= 0.69 or (not over and pressure > 0.5):
		kind = Shots.choose_shot(touch.y, near, 0.0, air, quality, false, over)
		return _choice(clampf(aim, -0.55, 0.55), 0.0, kind, "자세 회복")

	var room: float = info.width - 0.33
	var edge := lerpf(0.7, 0.88, skill) - 0.32 * pressure
	var seam := doubles and absf(player.x - partner.x) > 1.65
	var lanes := [aim, -edge, edge]
	if seam:
		lanes.append(clampf((player.x + partner.x) * 0.5 / room, -edge, edge))
	var best := -INF
	var chosen := Vector2(aim, push)
	var style := kind
	var intent := "기본 코스"
	var seen := {}
	# Local rhythm varies close calls deterministically, without consuming
	# the match RNG. Keep the seeded original choice as a strong prior.
	var beat := fposmod(0.618034 * _turn + 0.173 * int(info.rally), 1.0)
	for option: float in [push, 0.0, -1.0, 1.0]:
		if option < 0.0 and not near and touch.y < 1.12:
			continue
		var shot := Shots.choose_shot(touch.y, near, option, air, quality, false, over)
		if seen.has(shot):
			continue
		seen[shot] = true
		var group := _family(shot)
		var fast := group == FLAT
		var short := group == SHORT
		for i in lanes.size():
			var lane: float = lanes[i]
			var target := _target(touch, shot, lane, room)
			var delta := target - player
			var distance := _travel(delta)
			var other := _travel(target - partner) if doubles else INF
			# Moving away from a target takes a braking step. Never assume
			# the next input. A closer partner can cover the whole opening.
			var braking := clampf(-velocity.dot(delta.normalized()) / 5.2, -1.0, 1.0)
			var gap := minf(other, distance + braking * (0.84 if fast else 0.53))
			var middle := seam and i == 3 and fast and absf(other - distance) < 0.8
			var habit := float(_side[group]) * clampf(lane * 1.6, -1.0, 1.0)
			if not fast:
				habit += _length * (-1.0 if short else 1.0)
			if other < distance:
				habit = 0.0
			var score := gap * (0.9 if group == DEEP else 1.0)
			score += clampf(habit, -1.0, 1.0) * 1.45 * skill
			score += 0.58 if middle else 0.0
			if fast:
				score += (0.56 + 1.16 * aggression) * (1.0 - pressure)
			elif group == DEEP:
				score += 1.8 * pressure + 0.38 * (1.0 - aggression)
			# Off balance, a long diagonal is less safe than a straight lift.
			score -= pressure * (absf(lane) + absf(lane - touch.x / room) * 0.55)
			for previous in _recent:
				if previous.y == group:
					score -= 0.25 + (0.62 if absf(previous.x - lane) < 0.52 else 0.0)
			if beat < 0.3 and short or beat > 0.7 and fast:
				score += 0.36
			var prior := (0.48 if i == 0 else 0.0) + (0.52 if shot == kind else 0.0)
			score = score * skill + prior * (1.83 - 1.68 * skill)
			if score <= best:
				continue
			best = score
			chosen = Vector2(lane, option)
			style = shot
			if middle:
				intent = "둘 사이"
			elif habit > 0.3:
				intent = "약점 공략"
			elif braking > 0.48 and distance <= other:
				intent = "역방향"
			elif group == DEEP and pressure > 0.35:
				intent = "자세 회복"
			elif absf(delta.y) > 1.8 and not fast:
				intent = "앞뒤 흔들기"
			elif i != 0:
				intent = "빈 코스"
			else:
				intent = "박자 바꾸기" if shot != kind else "기본 코스"
	return _choice(chosen.x, chosen.y, style, intent)
