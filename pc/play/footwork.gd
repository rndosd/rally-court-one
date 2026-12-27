extends RefCounted
## Feet are simulated at the same clock as the player, in court coordinates
## turned toward the net (x right, y forward). A supporting shoe keeps its
## court anchor until it lifts. Only the final local pose goes on the wire.
const F = preload("res://play/flight.gd")
const SOLE := 0.092
const POSE_SIZE := 6

class Shoe:
	var at := Vector2.ZERO
	var yaw := 0.0
	var pitch := 0.0
	var lift := 0.0
	var time := 0.0
	var duration := 0.0
	var grounded := 1.0
	var height := 0.0
	var split := false
	var takeoff := Vector2.ZERO

	func start(seconds: float, rise: float, both := false) -> void:
		duration = roundf(seconds*120.0)/120.0
		time = 0.0
		height = rise
		split = both
		grounded = 0.0

	func settle() -> void:
		duration = 0.0
		lift = 0.0
		pitch = 0.0
		split = false
		grounded = 0.0

	func offset(center: Vector2, roll := 0.0) -> Vector3:
		if roll != 0.0:
			# Rock over the heel or toe rather than rotating about the
			# ankle. These tread points are in kit bones 59/60. The
			# rounded sole changes contact patch as the foot flattens.
			var tilt := pitch + roll
			var toe := tilt < 0.0
			var edge := Vector3(0, .01458, -.18035) if toe else Vector3(0, .006, .087)
			var turn := Basis(Vector3.RIGHT, tilt)
			var s := absf(sin(tilt))
			var rise := maxf(.006*s, .087*s-.0055)
			if toe:
				rise = maxf(.04*s, maxf(.133*s-.005, .18*s-.013))
			var sole := Vector3(0, .001 + lift + rise, edge.z - .006 - (turn*edge).z)
			var ankle := sole + turn*Vector3(0, .091, .006)
			return Vector3(at.x-center.x, 0., center.y-at.y) + Basis(Vector3.UP, yaw)*ankle
		# Clearance accounts for the longer toe box when the heel lifts.
		var bottom := SOLE * cos(pitch) + absf(sin(pitch)) * (0.193 if pitch < 0.0 else 0.115)
		return Vector3(at.x-center.x, bottom+lift, center.y-at.y)

var shoes: Array[Shoe] = [Shoe.new(), Shoe.new()]
var center := Vector2.ZERO
var velocity := Vector2.ZERO
var pelvis := Vector3.ZERO
var gait := Vector3.ZERO
var contacts := 0
var landing := 0.0
var _last := -1
var _next := 0.0
var _split_at := -10.0
var _split_force := 0.0
var _spring := 0.0
var _air := false
var _impact := 0.0
var _braking := 0.0
var _stance := 0.0
var _last_stroke := -10.0
# Angled running lanes let the chasing shoe pass the support foot in depth.
# _lane is a heading in court space: negative when turning right to run.
var _lane := 0.0
var _bearing := Vector2.ZERO
var _travel := 0.0
var _reverse := false
# Rendered shoe pitch only. Never change the moving and planted court anchors.
var _roll := Vector2.ZERO


func reset(position: Vector2) -> void:
	center = position
	velocity = Vector2.ZERO
	pelvis = Vector3.ZERO
	gait = Vector3.ZERO
	_last = -1
	_next = 0.0
	_impact = 0.0
	_braking = 0.0
	_air = false
	_stance = 0.0
	_lane = 0.0
	_travel = 0.0
	_bearing = Vector2.ZERO
	_reverse = false
	_roll = Vector2.ZERO
	_last_stroke = -10.0
	landing = 0.0
	_split_at = -10.0
	_split_force = 0.0
	_spring = 0.0
	for i in 2:
		var s := 2 * i - 1
		shoes[i].settle()
		shoes[i].grounded = 1.0
		shoes[i].at = center + Vector2(s * 0.184, s * 0.054)
		shoes[i].yaw = -s * 0.196


func anticipate(opponent_contact: float) -> void:
	_split_at = opponent_contact
	_split_force = -1.0
	_spring = 0.0


## A controlled split step loads the legs once per incoming shot. A short
## push off the court helps launch the first step. It fades before the
## second stride and can never be charged by tapping the movement keys.
func push_off(t: float) -> float:
	var age := t-_split_at
	if _spring <= 0.0 or age < 0.055 or age >= 0.30:
		return 0.0
	return _spring * F.ramp(0.055,0.079,age) * (1.0-F.ramp(0.19,0.30,age))


func pose() -> PackedVector3Array:
	return PackedVector3Array([
		shoes[0].offset(center, _roll.x), shoes[1].offset(center, _roll.y),
		Vector3(shoes[0].pitch+_roll.x, shoes[0].yaw, 0.0),
		Vector3(shoes[1].pitch+_roll.y, shoes[1].yaw, 0.0), pelvis, gait])


## Take off from the current feet, counter-kick and exchange the leading leg
## on the way down. The left foot takes the landing a moment before the right.
func _scissor(age: float, dt: float, hop_time: float, opponent: bool) -> void:
	var u := clampf(age / hop_time, 0.0, 1.0)
	var trade := F.ramp(0.29, 0.76, u)
	var up := sin(PI*u)
	var fold := F.ramp(0.0, 0.27, u)
	if not _air:
		for shoe in shoes:
			shoe.takeoff = shoe.at - center
			shoe.duration = 0.0
		_air = true
		# At take-off the supporting shoe still bears the player's weight.
		# The turn and any clearance correction start after lift-off.
		if age <= 0.00001:
			return
	# Jumping from a crossover requires unwinding around the midpoint.
	# Interpolating through the centre would pass one shoe through the other.
	var mid := (shoes[1].takeoff+shoes[0].takeoff)*0.5*(1.0-fold)
	var start := (shoes[1].takeoff-shoes[0].takeoff)*0.5
	# The legs gather near the apex, then separate to absorb the landing.
	var spread := F.ramp(0.60,0.91,u)
	var finish := Vector2(0.193 - 0.047*up + 0.087*spread, lerpf(-0.22,0.15,trade))
	if opponent:
		# Right-handed scissor. Bring the racket knee through the turn
		# while the left leg lengthens behind the body for first support.
		# Rejoin the ordinary landing stance before either foot plants.
		trade=F.ramp(0.20,0.565,u)
		var reach:=F.ramp(0.35,0.54,u)*(1.0-F.ramp(0.63,0.98,u))
		finish.x-=0.027*up
		finish.y=lerpf(-0.245,0.15,trade)+0.109*reach
		mid.y-=0.061*reach
	var line := Vector2.from_angle(lerpf(start.angle(),finish.angle(),fold))
	line *= lerpf(start.length(),finish.length(),fold)
	for i in 2:
		var shoe := shoes[i]
		var s := i * 2 - 1
		shoe.at = center + mid + s*line
		var face := lerpf(shoe.yaw, -0.22*s-0.28+0.53*trade, 1.0-exp(-dt*21.0))
		shoe.yaw = move_toward(shoe.yaw, face, dt*22.0)
		var delay := F.ramp(0.66,0.95,u)*i
		var bend := up * (0.092 + (0.133 if i == 0 else 0.032)) + 0.086*delay
		var tilt:=-up*(0.32 if i == 0 else 0.65) - 0.17*delay
		if opponent:
			var kick:=F.ramp(0.14,0.4,u)*(1.0-F.ramp(0.57,0.86,u))
			var gather:=F.ramp(0.0,0.23,u)*(1.-F.ramp(0.80,1.,u))
			bend=lerpf(bend,up*(0.018 if i==0 else 0.061+0.154*kick)+0.086*delay,gather)
			tilt=lerpf(tilt,-up*(0.49 if i==0 else 0.68)-0.17*delay,gather)
		shoe.lift = lerpf(shoe.lift, bend, F.ramp(0.0, 0.125, u))
		shoe.pitch = lerpf(shoe.pitch, tilt, F.ramp(0.0, 0.125, u))
	# Keep the toe boxes apart as a turned foot unwinds on take-off.
	_clearance(3)


## The short opening push stays square to the net. Once committed to
## a chase, open the hips and run along two parallel tracks. Reverse the
## pivot for a rear-court move to avoid turning one's back to the shuttle.
func _steer(delta: Vector2, speed: float, p, dt: float, airborne: bool, pivot: float) -> void:
	var direction := delta.normalized()
	if speed < 2.3 or airborne or p.act:
		_travel = 0.0
		_bearing = Vector2.ZERO
	else:
		if direction.dot(_bearing) < 0.75:
			_travel = 0.0
			_bearing = direction
			_reverse = direction.y < -0.22
		_travel += delta.length()
	var angle := atan2(-_bearing.x, absf(_bearing.y))
	if _reverse:
		angle = -angle
	var goal := clampf(angle, -1.37, 1.37) * F.ramp(0.29, 0.84, _travel)
	_lane = move_toward(_lane, goal+pivot, dt * 9.4)


## A planted shoe still points along the previous landing lane on a cut.
## Separate the rounded treads in the plane of the court, changing only
## a shoe in flight. Give each clearance in its own yaw direction.
func _clearance(stepping: int) -> void:
	if not stepping:
		return
	var left := shoes[0]
	var right := shoes[1]
	var span := right.at-left.at
	if span.length_squared() > 0.25:
		return
	var a := Vector2.from_angle(left.yaw)
	var b := Vector2.from_angle(right.yaw)
	# Project the centre of the midsole beneath a lifted toe or heel.
	var left_sole := 0.040*cos(left.pitch) + 0.036*sin(left.pitch)
	var right_sole := 0.040*cos(right.pitch) + 0.036*sin(right.pitch)
	var diff := span + a.orthogonal()*left_sole - b.orthogonal()*right_sole
	var axis := diff.normalized()
	if axis == Vector2.ZERO:
		axis = Vector2.from_angle(_lane)
	# The half tread is 115 mm wide and 163 mm long, with rounded ends.
	var need := 0.062 + 0.089*(absf(a.dot(axis))+absf(b.dot(axis))) \
			+ 0.137*(absf(a.cross(axis))+absf(b.cross(axis)))
	var adjust := maxf(0.0, need - diff.length())
	if adjust > 0.0:
		var amount := adjust*0.5 if stepping == 3 else adjust
		if stepping & 1:
			left.at -= axis*amount
		if stepping & 2:
			right.at += axis*amount


## Shift a swinging shoe to the predicted landing. The remaining distance
## is eased out in time, so retargeting on a cut doesn't snap to a new path.
func _swing(shoe: Shoe, goal: Vector2, yaw: float, step: float, sign_x: int,
		lunge: bool, short_step: bool, plant: bool) -> void:
	var old := F.ramp(0.0, shoe.duration, shoe.time)
	shoe.time = minf(shoe.time + step, shoe.duration)
	var u := shoe.time / shoe.duration
	var blend := (F.ramp(0.0, 1.0, u) - old) / maxf(0.00001, 1.0 - old)
	var target := shoe.at.lerp(goal, blend)
	var local := (target-center).rotated(-_lane)
	# Keep separate lanes along the current heading rather than pinning
	# the left shoe to the left half of the screen throughout a crossover.
	local.x = sign_x * maxf(0.134, sign_x * local.x)
	var reach := Vector2(0.143*sign_x, 0.0)
	var radius := .389 if plant else .322
	local = reach + (local-reach).limit_length(radius)
	var speed := 11.4
	if short_step:
		# Even a very short stride needs time to brake. The heel slows
		# over the last two ticks instead of stopping at full speed.
		var remaining := (shoe.duration-shoe.time)/step
		speed = minf(9.0, 1.5 + 4.5*remaining)
	shoe.at = shoe.at.move_toward(center+local.rotated(_lane), speed * step)
	shoe.yaw = move_toward(shoe.yaw, lerpf(shoe.yaw, yaw, blend), (14.0 if lunge else 9.0)*step)
	var wave := sin(PI*u)
	shoe.lift = shoe.height * wave * wave
	var toe := -0.23 if shoe.split else -0.427 * minf(1.0, shoe.height*11.0)
	shoe.pitch = wave * lerpf(toe, -toe * 0.43, F.ramp(0.26, 0.89, u))
	if shoe.time + 0.00001 >= shoe.duration:
		contacts += 1
		_impact = maxf(_impact, minf(1.0, shoe.height*9.5))
		shoe.settle()


func update(p, t: float, dt: float, hop_time: float) -> void:
	var previous := center
	center = p.spot() * p.f
	var delta := center - previous
	var v := (delta/dt).limit_length(6.8)
	var speed := v.length()
	var was := velocity.length()
	velocity = velocity.lerp(v, 1.0-exp(-dt*30.0))
	var pace := velocity.length()
	var move := F.ramp(0.18, 4.45, pace)
	var run := velocity / maxf(pace, 0.62)
	var cut := (velocity-v).length()
	_braking = maxf(_braking*exp(-dt*14.0), F.ramp(0.82, 3.83, cut)*F.ramp(0.46, 2.5, was))
	_impact *= exp(-dt*23.0)
	_next -= dt
	_stance = maxf(0.0, _stance-dt)
	var jump: float = t - p.jump_at
	# Preserve the compression of the previous landing when a second
	# jump starts before the knees have finished springing back.
	var hit := jump - hop_time
	if hit < -0.057:
		landing *= exp(-dt*18.0)
	else:
		landing = F.ramp(-0.057, 0.039, hit) * (1.0-F.ramp(0.047, 0.22, hit))
	var a: Dictionary = p.act
	var stroke: bool = a.get("kind","") == "swing"
	var phase: float = t - a.at if stroke else 1.0
	var low: float = F.ramp(1.41, 0.77, a.tip.y) if stroke else 0.0
	var side: int = a.side if stroke else 1
	var lunge := low * F.ramp(-0.18, 0.0, phase) * (1.0-F.ramp(0.065, 0.31, phase))
	var split := t - _split_at
	if _split_force < 0.0 and split > -0.145:
		_split_force = (1.0 - F.ramp(0.76, 3.34, pace)) if not a and jump > hop_time+0.10 else 0.0
	var ready := maxf(0.0,_split_force)
	var pre := F.ramp(-0.15,-0.074,split) * (1.0-F.ramp(-0.074,-0.008,split)) * ready
	var dip := F.ramp(0.014,0.093,split) * (1.0-F.ramp(0.095,0.264,split)) * ready
	# A right-handed player normally brakes with the racket foot on
	# both sides at the net. Open the stance across the body on a backhand.
	var net_lunge: bool = stroke and a.tip.y < 1.38 and absf(a.tip.z) < 2.36 and jump >= hop_time
	var pivot := 0.0
	if net_lunge:
		var x: float = (a.tip.x-a.from.x)*p.f
		pivot = clampf(-x*1.44, 0.69, 0.91) if side < 0 else clampf(-x*0.31,-0.21,0.0)
		pivot *= 1.0-F.ramp(0.087,0.227,phase)
		side = 1
		low = maxf(low,0.83)
	elif stroke and p.team == 1 and not p.human and side < 0 and a.style == "smash":
		# Rotate towards the racket foot before the elbow comes across.
		pivot = .55 * (1.0 - F.ramp(.045, .217, phase))
	_steer(delta, speed, p, dt, jump < hop_time, pivot)
	if jump < hop_time:
		_scissor(jump, dt, hop_time, p.team==1 and not p.human)
	elif _air:
		_air = false
		contacts += 1
		_stance = 0.21
		shoes[0].settle()
		shoes[1].start(0.092 if p.team == 1 and not p.human else 0.126, 0.086)
		# Resume on a whole physics tick so the last contact cannot slide.
		shoes[1].time = roundf(shoes[1].duration*0.46/dt)*dt
		_next = 0.092
	elif ready > 0.05 and split >= -0.054 and split < -0.054+dt and speed < 1.58:
		_stance = 0.32
		if shoes[0].duration == 0.0 and shoes[1].duration == 0.0:
			_spring = ready
		for i in 2:
			var foot := shoes[i]
			if foot.duration == 0.0:
				foot.start(0.119+0.008*i, lerpf(0.015,0.046,ready), true)
		_next = 0.124
	if jump >= hop_time:
		# Hold the first planted shoe until the racket foot comes down.
		# Otherwise an urgent recovery step can leave both feet aloft.
		var first_support: bool = p.team == 1 and not p.human and hit < 0.09 and shoes[1].duration > 0.0
		_ground(p, dt, run, speed, move, stroke, phase, low, side, net_lunge, first_support)
	_roll = Vector2.ZERO
	if net_lunge and p.team == 1 and not p.human:
		# The leading heel lands, the sole loads, then the toe pushes
		# back. Use the current stride clock, not a predicted landing.
		var front := shoes[1]
		var on_heel := front.grounded if front.duration == 0.0 else front.time-front.duration
		var load := F.ramp(a.start-a.at, maxf(-.036, .50*(a.start-a.at)), phase)
		var heel := F.ramp(-.067, -.008, on_heel) * (1.-F.ramp(.0, .064, on_heel))
		var toe := F.ramp(.046, .103, phase) * (1.-F.ramp(.112, .177, phase))
		var rocker:=0.28*load*heel*(1.-F.ramp(.014,.052,phase))
		var floating:=F.ramp(.001,0.026,front.lift)
		var in_front:=(front.at-center).dot(Vector2(-sin(front.yaw),cos(front.yaw)))
		var stride:=F.ramp(.03,.285,in_front)
		rocker*=1.-floating*.95
		rocker*=lerpf(0.15,1.,stride)
		_roll.y=rocker-.22*toe
		_roll.x = -0.33*load*(1.-F.ramp(.063, .21, phase))
		_roll.x *= 1.-0.9*F.ramp(0.034,0.134,shoes[0].lift)
		_roll.x=maxf(_roll.x,-.475-shoes[0].pitch)
	var support := shoes[0].lift - shoes[1].lift
	var rise := maxf(shoes[0].lift, shoes[1].lift)
	var floating := minf(shoes[0].lift, shoes[1].lift)
	var axis := run.rotated(-_lane)
	var spread := (shoes[1].at-shoes[0].at).rotated(-_lane)
	var forward := spread.y - 0.108*(1.0-move)
	var shuttle := spread.x - 0.368
	var cycle := clampf(forward*2.3 + axis.x*shuttle*1.4,-1.0,1.0)
	var height := -0.034*move - 0.035*_impact - 0.044*_braking + 0.48*rise + 0.56*floating
	height -= 0.05*pre + 0.069*dip + 0.038*lunge
	var lean := 1.0 - F.ramp(0.0,0.10,jump) * (1.0-F.ramp(hop_time-0.14,hop_time,jump))
	var shift := Vector3(0.24*support+0.023*run.x*move, height, -0.035*run.y*move-0.059*lunge)
	pelvis = pelvis.lerp(shift*lean, 1.0-exp(-dt*35.0))
	var turn := clampf(0.83*_lane + 0.76*forward - 0.28*axis.x*move,-1.10,1.10)
	if p.team==1 and not p.human:
		# Carry the heading of a committed step into the next plant.
		# A rear-court shuffle leads with the racket shoulder withdrawn.
		var rear:=F.ramp(0.22,0.82,-run.y)*move*(1.-F.ramp(.17,.72,absf(run.x)))
		var step_heading:=clampf(1.02*_lane+0.63*forward-0.34*axis.x*move,-1.19,1.19)
		turn=lerpf(step_heading,-.84,rear)
		if jump<hop_time:
			var u:=jump/hop_time
			var transfer:=lerpf(-.84,.64,F.ramp(.26,.625,u))
			turn=lerpf(turn,transfer,F.ramp(0.,.22,u)*(1.-F.ramp(.79,1.,u)))
	var next := gait.lerp(Vector3(turn,cycle,move), 1.0-exp(-dt*33.0))
	if p.team == 1 and not p.human:
		# A returning step can reverse the velocity before the shoe has
		# finished rolling. Keep hip rotation within the pivot rate.
		next.x = move_toward(gait.x, next.x, dt*9.4)
	gait = next


func _ground(p, dt: float, run: Vector2, speed: float, move: float,
		stroke: bool, phase: float, low: float, side: int, net_lunge: bool, first_support: bool) -> void:
	var a: Dictionary = p.act
	run = run.rotated(-_lane)
	var lateral := absf(run.x)
	var front := run.y
	var width: float = 0.184 + 0.059*F.ramp(0.0,0.18,_stance) + 0.042*p.ready
	width += move * (0.039*lateral - 0.034*absf(front))
	var stride: float = (0.054 - 0.127*p.ready*p.high + 0.025*move*run.x) * (1.0 - absf(front)*move)
	width += 0.019*move*absf(front)
	var weight := 0.0
	var attack := Vector2.ZERO
	if stroke:
		weight = (1.0-F.ramp(0.095, 0.24, phase))
		attack = ((a.to-a.from)*p.f).limit_length(0.23)
		stride = lerpf(stride, side*(0.064+0.175*low), weight)
		if p.team == 1 and not p.human and a.style == "smash" and side < 0:
			stride = lerpf(stride, .048, weight)
		if net_lunge:
			stride = lerpf(stride, 0.196 if a.side < 0 else 0.291, weight)
			width = lerpf(width, 0.174 if a.side < 0 else 0.157, weight)
		width += (0.014+0.041*absf(attack.x)/0.23) * weight
	var task := -1
	var lunge := stroke and low > 0.1
	var first_step: bool = stroke and _last_stroke != a.start
	if stroke:_last_stroke = a.start
	var start := _next < -0.058 and speed > 0.59 and lateral > 0.34
	var demand := 0.0
	for i in 2:
		var foot := shoes[i]
		var s := i*2-1
		if foot.duration > 0.0:
			continue
		foot.grounded += dt
		if first_support and i == 0:
			continue
		var offset := (foot.at-center).rotated(-_lane)
		var goal := Vector2(width*s,stride*s)
		var front_leg := side==s
		if lunge and not front_leg:
			# Pivot on the rear foot as the body moves forward.
			# If the step is long, gather it just before running out of reach.
			goal.y *= 0.47
		var delta := goal-offset
		var behind := delta.dot(run)
		var reach := offset-Vector2(s*0.142,0.0)
		var just_landed := foot.grounded < 0.027
		var lagging := reach.dot(run) < 0.0
		var urgent := (lagging and reach.length() > 0.251) or (offset.x*s < 0.135 and run.x*s > 0.0)
		if not just_landed and behind > 0.188 and speed > 0.8:
			urgent = true
		var replace := delta.length() > 0.093
		var launch := (speed > 0.59 and behind + speed*0.019 > 0.056) or (start and run.x*s > 0.0)
		var get_set := stroke and phase < -0.019 and delta.length() > 0.059
		if lunge and not urgent and not front_leg and phase < 0.073:
			continue
		if net_lunge and front_leg and p.team == 1 and not p.human and phase >= -.019 and phase < .052:
			# Brace through impact. Transfer weight before lifting the racket foot.
			if phase <= dt or shoes[0].duration > 0. or reach.length() < .455:continue
		if lunge and front_leg and phase >= -0.019 and phase < 0.085 and reach.length() < 0.361:
			continue
		if not (urgent or get_set or (_next<=0 and (replace or launch))):
			continue
		if not urgent and (foot.grounded < 0.036 or _next > 0.0 and not get_set):
			continue
		var need := delta.length() + maxf(behind,0.0) + (0.22 if urgent else 0.0)
		if speed>0.59 and lateral>0.34 and run.x*s>0.0:
			need += 0.46 if start else 0.15
		if get_set and side == s:
			need += 0.31
		if _last != i:
			need += 0.08
		if need > demand:
			demand = need
			task = i
	if task >= 0:
		var foot := shoes[task]
		var ratio := F.ramp(0.23, 4.85, speed)
		var duration := lerpf(0.124,0.146,ratio) - 0.016*maxf(0.0,-front)*move
		if _next < -0.08:
			duration *= 0.82
		var height := lerpf(0.042, 0.116-0.026*lateral, ratio)
		if stroke and phase < -0.018:
			duration = clampf(-phase-0.012,0.084,0.156)
			# Stay low on the last lunge. A high heel under a crouching hip
			# puts the thigh and calf in the same space during the stride.
			height = 0.058 + 0.011*low
			# For a late net lunge use a shorter, lower final step.
			# Plant the racket heel in time for contact on either side.
			if net_lunge and task == 1 and p.team == 1 and not p.human and phase < -0.019:
				# This tick already advances the shoe. Keep the contact tick
				# and scale clearance with time squared on the shorter arc.
				duration = minf(duration, -phase + dt)
				var scale := minf(1.0, duration/0.084)
				height *= scale*scale
		foot.start(duration, height)
		_last = task
		_next = lerpf(0.138, 0.110, ratio)
	var stepping := 0
	for i in 2:
		var foot := shoes[i]
		if foot.duration == 0.0:
			continue
		stepping |= 1 << i
		var s := i*2-1
		if first_step and phase < -0.045 and foot.duration-foot.time > -phase:
			# Shorten just the unplayed portion if an incoming low stroke
			# needs this foot down before contact.
			var portion := foot.time / foot.duration
			var left := maxf(0.074*(1.0-portion), -phase-0.015)
			# Leave the same number of physics ticks. Avoid a tiny extra
			# slide with the foot already flat on the last tick.
			foot.duration = ceilf(left/dt - 0.00001)*dt/(1.0-portion)
			foot.time = portion * foot.duration
		var predict := foot.duration - foot.time + 0.019
		var advance := _predict(p, predict, weight, phase)
		var projection := stride*s
		if lunge and s != side:
			projection *= 0.47
		var goal := center + Vector2(width*s, projection).rotated(_lane) + advance
		var yaw := _lane - s*(0.196+0.148*move-0.21*move*absf(front)) - run.x*move*0.43 + (stride-0.054)*1.16
		if lunge and s != side:
			yaw -= 0.28*weight*s
		if weight > 0.0:
			yaw -= weight*attack.x*1.63
		if lunge and s == side:
			var lead := _lane + clampf(-attack.x, -0.22, 0.22)
			if net_lunge:
				lead = 1.09 if a.side < 0 else -0.56
			yaw = lerpf(yaw, lead, weight)
		var plant: bool = net_lunge and i == 1 and p.team == 1 and not p.human and phase < 0.
		if plant:
			# If the athlete leans back from the tape, an ordinary step
			# would land beside the support shoe. Lengthen the free stride
			# only, accounting for the heel roll. Never drag a planted foot.
			var ahead := minf(center.y+.358, shoes[0].at.y+.307)
			goal.y = maxf(goal.y, ahead)
		var short_step: bool = plant and foot.duration < .084
		_swing(foot, goal, yaw, dt, s, lunge and s == side, short_step, plant)
	_clearance(stepping)


func _predict(p, interval: float, weight: float, phase: float) -> Vector2:
	var drift := velocity.limit_length(5.48)*interval
	if weight > 0.0:
		var last: Vector2 = (p.act.to-p.spot())*p.f
		var reach := last*minf(1.0,interval/maxf(0.01,-phase))
		drift = drift.lerp(reach,weight)
	return drift
