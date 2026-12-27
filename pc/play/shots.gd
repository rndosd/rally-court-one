extends RefCounted
## Shot selection and launch. No state.

const Flight = preload("res://play/flight.gd")

const NAMES := {
	"serve": "서브", "clear": "클리어", "lift": "언더 클리어", "drive": "드라이브",
	"smash": "스매시", "drop": "드롭", "net": "헤어핀", "save": "슈퍼 세이브",
}

## landing depth, flight time, net clearance
const GOAL := {
	"serve": [5.29, 1.49, 0.37],
	"clear": [5.81, 1.54, 0.45],
	"lift": [5.39, 1.41, 0.32],
	"smash": [4.33, 0.409, 0.061],
	"drive": [5.08, 0.754, 0.118],
	"drop": [1.255, 0.94, 0.129],
	"net": [0.635, 0.705, 0.067],
	"save": [4.57, 1.28, 0.255],
}
## A held button or a rescued wrong side: a slow, high, mid court gift.
const SOFT := [4.15, 1.37, 0.40]

## A quick touch absorbs the incoming shuttle: depth, time and tape margin.
const BLOCK := [1.04, 0.76, 0.155]
const SHORT_LIFT := [0.90, 0.82, 0.118]

## Heights at which the shuttle can be met.
const HIGH := 2.44
# Hitting window of the right-handed opponent rig, relative to take-off.
# These are metre-scale game settings. The player's guides are independent.
const EXTENDED := 2.31
const POWER_MIN := 2.185
const REACH_LIMIT := 2.397
const OVER := 1.86
const LOW := {"smash": 1.025, "drive": 1.205, "drop": 1.22, "net": 1.10}
const LOW_DEFAULT := 1.02


## Normal rate, challenge increment and clean-hit increment by stroke.
const MATCH_PACE := {
	"smash": [0.750, 0.080, 0.120],
	"drive": [0.895, 0.047, 0.050],
	"drop":  [0.841, 0.053, 0.060],
	"net":   [0.855, 0.043, 0.045],
	"clear": [0.837, 0.047, 0.026],
	"lift":  [0.834, 0.048, 0.024],
	"save":  [0.838, 0.048, 0.000],
}


static func width_for(count: int) -> float:
	return Flight.SINGLES if count == 1 else Flight.DOUBLES


## push: +1 towards the net (attack / deep), -1 away from it (short shot).
static func choose_shot(h: float, near: bool, push: float, air: float, quality: float, dive: bool, over: bool) -> String:
	if dive:
		return "save"
	if push < -0.43:
		return "net" if near and h < 1.6 else "drop"
	var ready := over and h-air >= POWER_MIN and h-air <= REACH_LIMIT
	if ready and air > 0.20 and quality > 0.59:
		return "smash"
	if ready and push > 0.4 and quality > 0.62:
		return "smash"
	if over and h-air > 2.02:
		# A late high ball can still be taken overhead, never as a flat drive.
		return "drop" if push > .4 else "clear"
	if h < 1.03:
		return "lift"
	if push > 0.4 and h > 1.10:
		return "drive"
	if near and h < 1.47 and quality > 0.83:
		return "net"
	if h > 1.17 and h < 1.62 and quality > 0.68:
		return "drive"
	return "clear"


## Game seconds advance the same drag trajectory for both players. Keep
## lessons and the twelve fixed practice feeds on their original clocks.
## In matches the stroke, balance and contact determine the tempo. Even
## in a long rally an awkward reply still gives the other side time.
static func _rate(kind: String, difficulty: int, rally: int, drill: bool,
		quality: float, base: float, power: float, end_time: float) -> float:
	if kind == "serve":
		return 0.79
	var fast := kind == "smash" or kind == "drive"
	if difficulty == 0 or drill:
		var speed := clampf((0.592 if fast else 0.76) + difficulty * (0.058 if fast else 0.044)
			+ minf(0.171, 0.012 * rally), 0.55, 0.94)
		return maxf(speed, end_time / 2.07)

	var profile: Array = MATCH_PACE[kind]
	var clean := Flight.ramp(0.57, 0.96, quality) * lerpf(0.42, 1.0, base)
	if kind == "smash":
		clean *= lerpf(0.69, 1.0, power)
	var tempo := float(profile[0]) + (float(profile[1]) if difficulty == 2 else 0.0)
	tempo += float(profile[2]) * clean
	# Slow exchanges build towards match pace. Flat shots already start
	# fast, so persisting in the rally never makes an early smash essential.
	tempo += (0.035 if fast else 0.099) * Flight.ramp(3.0, 15.0, rally)
	return clampf(maxf(tempo, end_time / 2.07), 0.0, 1.0)


## o: from, f, kind, aimX, width, quality, error, difficulty, rally,
##    soft (bool), power (0..1, standing smash is weaker), forgive (bool), drill (bool)
##    touch + explicit power opt in to pressure-dependent strokes.
static func launch(o: Dictionary) -> Dictionary:
	var from: Vector3 = o.from
	var f: float = o.f
	var kind: String = o.kind
	var width: float = o.width
	var quality: float = o.quality
	var error: float = o.get("error", 0.0)
	var difficulty: int = o.get("difficulty", 0)
	var rally: int = o.get("rally", 0)
	var soft: bool = o.get("soft", false)
	var power: float = o.get("power", 1.0)
	var forgive: bool = o.get("forgive", false)
	var service := kind == "serve"
	var hard := kind == "smash"
	var short := kind == "drop" or kind == "net"
	var goal: Array = SOFT if soft else GOAL[kind]
	var depth: float = goal[0]
	var time: float = goal[1]
	var margin: float = goal[2]
	var mistake := 1.0 - quality
	var calm := 0.45 if soft else 1.0

	# Timing drift is in the hitter's frame, just like their input.
	var curve := 0.0 if service else f * clampf(error * 1.6, -0.44, 0.44) * calm
	var room := width * 0.75 if service else width - 0.33
	var edge_limit := 1.03 if forgive or soft else 1.24
	var spread := float(o.aimX)
	if not service and not soft:
		# Diagonal movement is normalised. A square, well-timed contact
		# opens up a sideline even when also pressing forward or back.
		var control := Flight.ramp(0.73, 0.94, quality) * float(o.get("base", 1.0))
		spread = lerpf(spread, clampf(spread * 1.33, -1.0, 1.0), control)
	var side := clampf(spread + curve, -edge_limit, edge_limit)
	var x := side * room * lerpf(0.68, 1.025, quality)
	var stretch := 1.0 - float(o.get("base", 1.0))

	if not service and not soft and kind != "save":
		# Late footwork floats the reply toward midcourt. The course is
		# compressed, never randomly redirected or reversed.
		x *= 1.0 - 0.27 * stretch
		if short:
			depth += stretch * 0.70
		elif hard:
			power *= 1.0 - 0.52 * stretch
			# A low overhead must first clear the net. The trajectory
			# solver can override the requested flight time. A poor base
			# produces extra loft here too, so the reply stays attackable.
			margin += 0.31 * stretch + 0.12 * mistake
		else:
			depth -= stretch * 0.81
		depth += mistake * (1.75 if short else (0.84 if hard else -1.32)) + error * 0.85
		time += mistake * (0.17 if short else (0.31 if hard else 0.122))
		if short:
			time -= Flight.ramp(0.80,0.97,quality)*0.076
			depth += (1.0 - Flight.ramp(0.80,0.97,quality))*0.185
	# The nominal stroke clears the tape, even on a quick tap. A short
	# hold trades depth for control. Extra force is applied to the launch
	# velocity below, after aiming, so no target clamp rescues an overhit.
	var touch := bool(o.get("touch", false)) and o.has("power") and not (service or soft or kind == "save")
	var charge := clampf(power, 0.0, 1.0)
	if touch:
		if kind == "drive" or kind == "lift":
			var light := BLOCK if kind == "drive" else SHORT_LIFT
			var swing := Flight.ramp(0.075, 0.55, charge)
			depth = lerpf(light[0] + mistake * 0.68 + stretch * 0.32, depth, swing)
			time = lerpf(light[1], time, swing)
			margin = lerpf(light[2], margin, swing)
		else:
			var tap := 1.0 - Flight.ramp(0.0, 0.55, charge)
			depth -= tap * (0.15 if short else 1.28)
			if hard:
				time += tap * 0.09
	depth = clampf(depth, 0.62, 6.9)
	var reach := Vector2(x - from.x, depth * f - from.z).length()
	if hard:
		# Cap departure speed rather than clipping the flight.
		time = maxf(time, lerpf(0.097, 0.071, clampf(power, 0.0, 1.0)) * (exp(reach / Flight.AERO_LENGTH) - 1.0))
	var path := Flight.aim(from, Vector3(x, Flight.FLOOR, f * depth), time, margin, width)

	if touch and charge > 0.55:
		var effort := Flight.ramp(0.55, 1.0, charge)
		var front := 1.0 - Flight.ramp(1.4, 5.4, absf(from.z))
		var force := 0.22 if kind == "drive" else 0.16
		var loft := 0.0
		if kind == "clear" or kind == "lift":
			force = 0.14 + 0.35 * front
			if kind == "lift":
				# Use some of the lift's vertical speed for forward travel.
				loft = -0.075 * front
		elif short:
			var low := 1.0 - Flight.ramp(0.78, 1.46, from.y)
			var late := Flight.ramp(0.018, 0.108, error)
			# A late downward stroke below the tape closes the face.
			loft = -0.32 * low * late
		path = Flight.alter(path, 1.0 + force * effort, loft * effort, 0.0, width)

	# A reach can pop the shuttle up, but shouldn't turn into a tight
	# spinning net shot by losing power. Give up the initiative instead.
	if kind == "save":
		quality = maxf(quality, 0.437 - 0.65 * absf(error))
	# An edge contact loses speed and leaks to the side of the timing error.
	var line := 0.40 if soft else (0.46 if forgive else 0.571)
	var edge := clampf((line - quality) / 0.365, 0.0, 1.0)
	if not service and edge > 0.0:
		var s := 1.0 if error >= 0.0 else -1.0
		path = Flight.alter(path, 1.0 - (0.42 if soft else 0.308) * edge,
			-(0.25 if soft else 0.115) * edge, edge * s * f * (0.116 if soft else 0.29), width)

	var drill: bool = o.get("drill", false)
	var rate := _rate(kind, difficulty, rally, drill,
		quality, 1.0 - stretch, power, path.end.t)
	var low_height := _low_height(kind,difficulty,drill)
	return {
		"path": path, "rate": rate,
		"mark": _meeting(path, low_height, 0.0, true),
		"over": _meeting(path, OVER, 1.64, false),
		"high": _meeting(path, HIGH, 2.12, false),
	}


static func _low_height(kind:String, difficulty:int, drill:bool) -> float:
	# Meet a flat drive a little earlier in a match. Lessons keep 1.205 m.
	if kind=="drive" and difficulty>0 and not drill:return 1.26
	return LOW.get(kind,LOW_DEFAULT)


## Re-run the same drag and gravity from a delayed, visible launch.
## No aim, player input, original marks, flight samples or line call.
static func anticipate(origin: Vector3, velocity: Vector3, rate: float, kind: String, difficulty: int) -> Dictionary:
	var zones := {"mark":{},"over":{},"high":{},"rate":rate,"kind":kind}
	var arc := Flight.approach(origin,velocity)
	if arc.is_empty():return zones
	var height := _low_height(kind,difficulty,false)
	# On a tight net shot protect the tape. Use the playable depth with a
	# two-tick margin, never the referee's landing point or decision.
	var approach := minf(.81,.61*absf(arc.pos[-1].z)+2.*Flight.STEP*absf(arc.vel[-1].z))
	zones.mark = _crossing(arc,height,0.,approach)
	if zones.mark.is_empty():
		zones.mark = _crossing(arc,height,0.,.29)
	zones.over = _crossing(arc,OVER,1.64,approach)
	zones.high = _crossing(arc,HIGH,2.12,approach)
	zones.standing = _crossing(arc,EXTENDED,POWER_MIN,approach)
	zones.jump = _crossing(arc,EXTENDED+.46,POWER_MIN+.46,approach)
	return zones


## First hittable point at or under `target`. {} when there is none.
static func _meeting(path: Dictionary, target: float, lowest: float, required: bool) -> Dictionary:
	var net: Dictionary = path.net
	if path.result != "in" or net.is_empty():
		return {}
	var end: Dictionary = path.end
	var end_p: Vector3 = end.p
	var end_time: float = end.t
	var limit := minf(0.81, absf(end_p.z) * 0.61)
	var hit := _crossing(path,target,lowest,limit)
	if required and hit.is_empty():
		return Flight.sample(path, maxf(float(net.t) + 0.01, end_time - 0.09))
	return hit


static func _crossing(path: Dictionary, target: float, lowest: float, limit: float) -> Dictionary:
	var net: Dictionary = path.net
	var pos: PackedVector3Array = path.pos
	var vel: PackedVector3Array = path.vel
	var last_t: float = net.t
	var last_p: Vector3 = net.p
	for i in range(int(last_t / Flight.STEP) + 1, pos.size()):
		var p := pos[i]
		var t := i * Flight.STEP
		if vel[i].y <= 0.0 and p.y <= target and absf(p.z) >= limit:
			if p.y < lowest:
				return {}
			var gap := p.y - last_p.y
			var k := 1.0
			if gap < -0.00001:
				k = clampf((target - last_p.y) / gap, 0.0, 1.0)
			var time := lerpf(last_t, t, k)
			if not path.has("end"):
				return {"t":time, "p":last_p.lerp(p,k)}
			return Flight.sample(path,time)
		last_t = t
		last_p = p
	return {}
