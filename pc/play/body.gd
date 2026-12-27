extends RefCounted
## Movement helpers. Vector2 here always means (x, z) on the court.

const Player = preload("res://play/player.gd")
const Flight = preload("res://play/flight.gd")

const HOP_TIME := 0.643
const HOP_HEIGHT := 0.465


static func altitude(p: Player, clock: float) -> float:
	var t := clampf((clock - p.jump_at) / HOP_TIME, 0.0, 1.0)
	return HOP_HEIGHT * 4.0 * t * (1.0 - t)


static func bounded(x: float, z: float, f: float, width: float) -> Vector2:
	return Vector2(clampf(x, -width - 0.58, width + 0.58), f * clampf(f * z, -7.15, -0.38))


## Where to stand so that `point` is met on `side`.
static func slot(p: Player, point: Vector3, side: int, width: float, over: bool) -> Vector2:
	var lateral := 0.47 if over else 0.575
	return bounded(point.x - side * p.f * lateral, point.z - p.f * 0.435, p.f, width)


static func eye_slot(p: Player, tip: Vector3, width: float) -> Vector2:
	var drift := tip.x-p.x
	var lateral := clampf(absf(drift),.317,.589) if absf(drift)>=.245 else absf(drift)
	return bounded(tip.x-lateral*signf(drift), tip.z-.752, p.f, width)


## A balanced base needs the right distance AND a controlled stop. The
## approach is measured in court space. Direction presses never give points.
static func base(p: Player, gap: float) -> float:
	var spacing := 1.0 - Flight.ramp(0.16, 0.69, gap)
	return spacing * (0.33 + 0.67 * p.brace)


## Velocity towards dest, easing into the last few centimetres.
static func toward(p: Player, dest: Vector2, speed: float) -> Vector2:
	var d := dest - p.spot()
	var gap := d.length()
	if gap < 0.012:
		return Vector2.ZERO
	return d * minf(speed / gap, 8.7)


static func home_for(team: int, index: int, count: int, serving: bool, even: bool) -> Vector2:
	var f := -1.0 if team == 1 else 1.0
	var flip := 1.0 if even else -1.0
	if count == 1:
		return Vector2(0.83 * flip * f if serving else 0.0, -f * (3.41 if serving else 3.52))
	return Vector2(f * (-1.0 if index == 1 else 1.0) * (1.04 if serving else 1.34) * flip,
		-f * (3.98 if index == 1 else 3.01))


static func move(p: Player, t: float, dt: float, want: Vector2, width: float, plant: bool = false) -> void:
	if not p.act.is_empty() and t >= float(p.act.end):
		p.act = {}
	# A planted foot holds the approach through contact. A human can start
	# the split step during the follow-through, without releasing the arm.
	# A dive, collision or serve still needs its full landing animation.
	var follow: bool = p.human and p.act.get("kind", "") == "swing" and t >= float(p.act.at) + 0.095
	if p.act.has("to") and not follow:
		var at: float = p.act.at
		var start: float = p.act.start
		var dive: bool = p.act.kind == "dive"
		var u := Flight.ramp(start, at, t)
		if not dive and at - start < 0.15:
			# In a short block the player is already stepping through the
			# shot. Spread the last step across the whole stroke.
			var linear := clampf((t - start) / maxf(0.001, at - start), 0.0, 1.0)
			u = lerpf(u, linear, 0.93 * Flight.ramp(0.15, 0.104, at - start))
		var extra := 1.0 + (0.26 if dive else 0.13) * Flight.ramp(at, at + (0.185 if dive else 0.133), t)
		var from: Vector2 = p.act.from
		var to: Vector2 = p.act.to
		var s := from.lerp(to, u * extra)
		s = bounded(s.x, s.y, p.f, width)
		p.x = s.x
		p.z = s.y
		p.vx *= exp(-dt * 34.0)
		p.vz *= exp(-dt * 34.0)
	else:
		var grip := 1.0
		if follow:
			grip = Flight.ramp(0.095, 0.26, t - float(p.act.at))
		elif t < p.lock:
			grip = 0.0
		if t - p.jump_at < HOP_TIME:
			grip = minf(grip, 0.36)
		var velocity := Vector2(p.vx, p.vz)
		var brake := want.length_squared() < 0.01 or velocity.dot(want) < 0.0
		var response := 24.0 if brake and p.human else 17.0
		if grip >= 1.0 and not brake:
			var drive: float = p.feet.push_off(t)
			response += 14.0*drive
		var blend := 1.0 - exp(-dt * (11.0 if grip < 1.0 else response))
		var next := velocity.lerp(want * (0.31 + 0.69 * grip), blend)
		if plant and brake and grip >= 1.0 and want.length_squared() > 0.01:
			# Hard reversals need a plant. Cap only the opposing component
			# so letting go and sliding along a diagonal stay responsive.
			var axis := want.normalized()
			var opposing := -velocity.dot(axis)
			if opposing > 0.0:
				next -= axis * maxf(0.0, next.dot(axis) + opposing - 65.0 * dt)
		p.vx = next.x
		p.vz = next.y
		var s := bounded(p.x + p.vx * dt, p.z + p.vz * dt, p.f, width)
		p.x = s.x
		p.z = s.y


## Update after separation from the partner. Include a lunge's real velocity
## and preserve the take-off through the entire flight, even at the apex.
static func load_step(p: Player, clock: float, dt: float, prev: Vector2) -> void:
	var in_air := clock - p.jump_at
	if in_air < HOP_TIME:
		return
	var speed := p.spot().distance_to(prev) / dt
	var support := 1.0 - Flight.ramp(0.63, 3.75, speed)
	if in_air < HOP_TIME + 0.065:
		support *= 0.54
	p.brace = lerpf(p.brace, support, 1.0 - exp(-dt * (20.0 if support > p.brace else 34.0)))
