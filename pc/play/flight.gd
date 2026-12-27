extends RefCounted
## Shuttle flight. Game coordinates: Vector3(x, height, z), +z is the far team.
## A path is a plain Dictionary:
##   pos, vel : PackedVector3Array, uniform samples every STEP seconds
##   net      : {} or {p, v, t, margin}
##   end      : {p, v, t}
##   result   : "in" | "out" | "net" | "short"
##   velocity : launch velocity, speed : km/h

const STEP := 1.0 / 120.0
const G := 9.81
const AERO_LENGTH := 4.6
const FLOOR := 0.014
const MIN_CONTACT := 0.143

const SINGLES := 2.59
const DOUBLES := 3.05
const BASELINE := 6.70
const NET_CENTER := 1.524
const NET_POST := 1.55
const MAX_TIME := 5.0


static func ramp(a: float, b: float, x: float) -> float:
	if a == b:
		return 1.0 if x >= b else 0.0
	var t := clampf((x - a) / (b - a), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


static func net_height(x: float) -> float:
	var k := clampf(absf(x) / DOUBLES, 0.0, 1.0)
	return lerpf(NET_CENTER, NET_POST, k * k)


## Distance and height after `time`, in the vertical plane of the launch.
static func _reach(speed: float, up: float, time: float) -> Vector2:
	var steps := maxi(1, ceili(time / STEP))
	var dt := time / steps
	var half := dt * 0.5
	var r := 0.0
	var h := 0.0
	var u := speed
	var v := up
	for i in steps:
		var k := sqrt(u * u + v * v) / AERO_LENGTH
		var mu := u * (1.0 - half * k)
		var mv := v * (1.0 - half * k) - half * G
		var q := sqrt(mu * mu + mv * mv) / AERO_LENGTH
		r += dt * mu
		h += dt * mv
		u -= dt * q * mu
		v -= dt * (G + q * mv)
	return Vector2(r, h)


## Launch components that travel r metres and rise h metres in `time`.
## `guess` is a nearby solution. The Jacobian is reused while it still helps.
static func _solve(r: float, h: float, time: float, guess: Vector2 = Vector2.ZERO) -> Vector2:
	var u := guess.x
	var v := guess.y
	if u <= 0.0:
		u = AERO_LENGTH * (exp(r / AERO_LENGTH) - 1.0) / time
		v = u * (h + 3.4 * time * time) / r
	var a := 1.0
	var b := 0.0
	var c := 0.0
	var d := 1.0
	var previous := INF
	var best := Vector2(u, v)
	var best_error := INF
	for i in 16:
		var now := _reach(u, v, time)
		var ex := r - now.x
		var ey := h - now.y
		var error := absf(ex) + absf(ey)
		if error < best_error:
			best_error = error
			best = Vector2(u, v)
		if error < 0.0006:
			break
		if i == 0 or error > previous * 0.2:
			var du := maxf(0.01, 0.002 * absf(u))
			var dv := 0.02
			var pu := _reach(u + du, v, time)
			var pv := _reach(u, v + dv, time)
			a = (pu.x - now.x) / du
			b = (pv.x - now.x) / dv
			c = (pu.y - now.y) / du
			d = (pv.y - now.y) / dv
		previous = error
		var det := a * d - b * c
		if absf(det) < 0.0000001:
			break
		var step_u := (ex * d - ey * b) / det
		var step_v := (ey * a - ex * c) / det
		u = clampf(u + step_u, u * 0.4, u * 2.5)
		v += clampf(step_v, -25.0, 25.0)
	return best


static func _cross(p0: Vector3, p1: Vector3, v0: Vector3, v1: Vector3, t0: float, k: float) -> Dictionary:
	return {"p": p0.lerp(p1, k), "v": v0.lerp(v1, k), "t": t0 + k * STEP}


## Simulate a whole shot. `width` is the half width used for the line call.
static func flight(from: Vector3, velocity: Vector3, width: float) -> Dictionary:
	return _integrate(from,velocity,width,false)


## Only samples high enough for a possible return. No knowledge of the rally.
static func approach(from: Vector3, velocity: Vector3) -> Dictionary:
	return _integrate(from,velocity,DOUBLES,true)


static func _integrate(from: Vector3, velocity: Vector3, width: float, approach_only: bool) -> Dictionary:
	var pos := PackedVector3Array([from])
	var vel := PackedVector3Array([velocity])
	var horizontal := maxf(0.001, Vector2(velocity.x, velocity.z).length())
	var dx := velocity.x / horizontal
	var dz := velocity.z / horizontal
	var r := 0.0
	var h := 0.0
	var u := horizontal
	var v := velocity.y
	var half := STEP * 0.5
	var net := {}
	var end := {}
	var result := ""
	var p0 := from
	var v0 := velocity
	var count := int(MAX_TIME / STEP)
	for i in count:
		var k := sqrt(u * u + v * v) / AERO_LENGTH
		var mu := u * (1.0 - half * k)
		var mv := v * (1.0 - half * k) - half * G
		var q := sqrt(mu * mu + mv * mv) / AERO_LENGTH
		r += STEP * mu
		h += STEP * mv
		u -= STEP * q * mu
		v -= STEP * (G + q * mv)
		var p1 := Vector3(from.x + r * dx, from.y + h, from.z + r * dz)
		var v1 := Vector3(u * dx, v, u * dz)
		var t0 := i * STEP
		if net.is_empty() and p1.z * from.z <= 0.0 and p0.z != p1.z:
			net = _cross(p0, p1, v0, v1, t0, clampf(p0.z / (p0.z - p1.z), 0.0, 1.0))
			var over: Vector3 = net.p
			if over.y > FLOOR:
				var margin := over.y - net_height(over.x) - FLOOR
				net["margin"] = margin
				if margin < 0.0 or absf(over.x) > DOUBLES + 0.05:
					if approach_only: return {}
					result = "net"
					end = net.duplicate()
					break
			else:
				net = {}
		# A defender can project the visible flight as far as racket height.
		# Return no line call, landing point, or terminal sample to its planner.
		if approach_only and v1.y<0. and p1.y<MIN_CONTACT:
			if net.is_empty():return {}
			return {"pos":pos,"vel":vel,"net":net}
		if p1.y <= FLOOR:
			end = _cross(p0, p1, v0, v1, t0, clampf((p0.y - FLOOR) / maxf(0.00001, p0.y - p1.y), 0.0, 1.0))
			var spot: Vector3 = end.p
			if net.is_empty():
				result = "short"
			elif absf(spot.x) > width + 0.0001 or absf(spot.z) > BASELINE + 0.0001:
				result = "out"
			else:
				result = "in"
			break
		pos.append(p1)
		vel.append(v1)
		p0 = p1
		v0 = v1
	if approach_only:return {}
	if end.is_empty():
		end = {"p": p0, "v": v0, "t": (pos.size() - 1) * STEP}
		result = "out"
	return {"pos": pos, "vel": vel, "net": net, "end": end, "result": result,
		"from": from, "velocity": velocity, "speed": velocity.length() * 3.6}


static func sample(path: Dictionary, t: float) -> Dictionary:
	var pos: PackedVector3Array = path.pos
	var vel: PackedVector3Array = path.vel
	var end: Dictionary = path.end
	var end_time: float = end.t
	if t <= 0.0:
		return {"p": pos[0], "v": vel[0], "t": 0.0}
	if t >= end_time:
		return {"p": end.p, "v": end.v, "t": end_time}
	var i := mini(int(t / STEP), pos.size() - 1)
	var t0 := i * STEP
	if i + 1 < pos.size():
		var k := clampf((t - t0) / STEP, 0.0, 1.0)
		return {"p": pos[i].lerp(pos[i + 1], k), "v": vel[i].lerp(vel[i + 1], k), "t": t}
	var end_p: Vector3 = end.p
	var end_v: Vector3 = end.v
	var last := clampf((t - t0) / maxf(0.00001, end_time - t0), 0.0, 1.0)
	return {"p": pos[i].lerp(end_p, last), "v": vel[i].lerp(end_v, last), "t": t}


## Find a shot which lands on target after `time`. When it would clip the
## tape, a slower and higher arc is chosen instead.
static func aim(from: Vector3, target: Vector3, time: float, margin: float, width: float) -> Dictionary:
	var dx := target.x - from.x
	var dz := target.z - from.z
	var r := maxf(0.25, Vector2(dx, dz).length())
	var h := target.y - from.y
	var answer := _solve(r, h, time)
	var path := _shoot(from, dx / r, dz / r, answer, width)
	if _margin(path) >= margin:
		return path
	var lo := time
	var hi := maxf(2.2, time + 0.8)
	var high_answer := _solve(r, h, hi)
	path = _shoot(from, dx / r, dz / r, high_answer, width)
	var guess := high_answer
	for i in 6:
		var mid := (lo + hi) * 0.5
		guess = _solve(r, h, mid, guess)
		var trial := _shoot(from, dx / r, dz / r, guess, width)
		if _margin(trial) < margin:
			lo = mid
		else:
			hi = mid
			path = trial
	return path


static func _shoot(from: Vector3, dx: float, dz: float, answer: Vector2, width: float) -> Dictionary:
	return flight(from, Vector3(answer.x * dx, answer.y, answer.x * dz), width)


static func _margin(path: Dictionary) -> float:
	var net: Dictionary = path.net
	if net.is_empty():
		return -1.0
	return float(net.margin)


## Same shot with less power, extra loft and a sideways leak (a mishit).
static func alter(path: Dictionary, force: float, loft: float, steer: float, width: float) -> Dictionary:
	var velocity: Vector3 = path.velocity
	var speed := velocity.length() * force
	var dir := velocity.normalized()
	var a := clampf(asin(clampf(dir.y, -1.0, 1.0)) + loft, -1.45, 1.45)
	var theta := atan2(dir.x, dir.z) + signf(dir.z) * steer
	var from: Vector3 = path.from
	return flight(from, Vector3(
		speed * cos(a) * sin(theta), speed * sin(a), speed * cos(a) * cos(theta)), width)


## After the point: drop from the tape or one dead bounce, then lie still.
static func settle(path: Dictionary, t: float) -> Dictionary:
	var end: Dictionary = path.end
	var p: Vector3 = end.p
	var v: Vector3 = end.v
	var net: bool = path.result == "net"
	var vy := minf(0.0, v.y) * (0.41 if net else 1.0)
	var fall := (vy + sqrt(vy * vy + 2.0 * G * maxf(0.0, p.y - FLOOR))) / G
	var air := clampf(t, 0.0, fall)
	var since := maxf(0.0, t - fall)
	var bounce := clampf((G * fall - vy) * 0.147, 0.34, 1.13)
	var hop := minf(since, 2.0 * bounce / G)
	var y := FLOOR + (bounce - G * hop * 0.5) * hop
	var speed_y := bounce - G * hop
	if t < fall:
		y = p.y + (vy - G * air * 0.5) * air
		speed_y = vy - G * air
	var slide := 0.12 * (1.0 - exp(-since / 0.12))
	var travel := (0.102 if net else 0.32) * (air + slide)
	var vx := v.x * (0.45 if net else 1.0)
	var vz := -v.z if net else v.z
	return {"p": Vector3(p.x + travel * vx, maxf(FLOOR, y), p.z + travel * vz),
		"v": Vector3(vx * 0.16, speed_y if since < 2.0 * bounce / G else 0.0, vz * 0.16) * exp(-since * 5.0),
		"grounded": since > 0.0, "since": since}


## Rotate unit vector a towards b by fraction k. Safe for opposite vectors.
static func turn(a: Vector3, b: Vector3, k: float) -> Vector3:
	var axis := a.cross(b)
	if axis.length_squared() < 0.000001:
		if a.dot(b) > 0.0:
			return b
		axis = a.cross(Vector3.UP)
		if axis.length_squared() < 0.000001:
			axis = Vector3.RIGHT
	return a.rotated(axis.normalized(), a.angle_to(b) * clampf(k, 0.0, 1.0)).normalized()


## Direction in which the cork points. It leads the flight, and flips over
## just after being struck.
static func attitude(v: Vector3, age: float, arrival: Vector3) -> Vector3:
	if v.length_squared() < 0.0001:
		return arrival
	return turn(arrival, v.normalized(), ramp(0.0, 0.085, age))


static func rest_attitude(n: Vector3, since: float, grounded: bool) -> Vector3:
	if not grounded:
		return turn(n, Vector3.DOWN, 0.5 * ramp(0.0, 0.3, since))
	var flat := Vector3(n.x, 0.0, n.z)
	if flat.length_squared() < 0.0004:
		flat = Vector3(0.6, 0.0, 0.8)
	flat = flat.normalized()
	return turn(n, Vector3(flat.x, -0.24, flat.z).normalized(), ramp(0.0, 0.28, since))
