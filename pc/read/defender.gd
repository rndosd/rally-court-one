extends RefCounted
## Per-match observer. The only visual input is a public pose, never a player
## command, strike schedule, planned landing, pilot or simulation reference.
const Model = preload("res://read/model.gd")
const Player = preload("res://play/player.gd")
const Body = preload("res://play/body.gd")
const DELAY := 15
const ONSET := .012
const COMMIT := .12  # metres beyond recovery AND in actual court displacement
const REACTION := DELAY / 120.
const CENTRE := .15
var trust := {-1: .62, 1: .62}
var _confirmations := {-1: 0, 1: 0}
var queue := []
var window := PackedFloat32Array()
var offset := 0.
var seen := -1
var defender := -1
var first := -1.
var shadows: Array[Player] = []
var cue := 0
var brake_at := -10.
var brake_id := -1
var _target := 0.
var _visible := false
var _last_grip := 0
var _observed := -1.
var _perceived := -1.
var _corrected := false
var _samples := 0
var _peak := 0.
var _body_from := 0.
var _lift_at := -1.
var _feet_from := Vector2.ZERO
var _reversed := 0
var _coast := 0.
var _lean := 0.
var _load := 0.
var _vx := 0.

func begin():
	queue.clear()
	_visible = false
	_reset_attempt()
	brake_at = -10.
	brake_id = -1
	_coast = 0.
	_lean = 0.
	_load = 0.

func _reset_attempt():
	window.resize(64)
	window.fill(0.)
	offset = 0.
	_target = 0.
	seen = -1
	defender = -1
	first = -1.
	shadows.clear()
	cue = 0
	_last_grip = 0
	_observed = -1.
	_perceived = -1.
	_corrected = false
	_samples = 0
	_peak = 0.
	_lean = 0.
	_lift_at = -1.
	_reversed = 0

func sample(tick:int, prep:Vector2, grip:int, charge:float):
	# A disappearing pose is delayed too. Clearing immediately on a release
	# or whiff would tell the opponent that an attempt had just ended.
	if tick % 3 == 0:
		if grip != 0 or _visible:
			queue.append([tick, prep, grip, charge])
		_visible = grip != 0
	if not queue.is_empty() and tick - queue[0][0] >= DELAY:
		_perceive(queue.pop_front(),tick)
	if _last_grip==0 and seen>=0 and tick-seen>=DELAY+24:
		# A missed stroke that never sent the shuttle must not leave a
		# stale baseline or direction for a second attempt.
		_reset_attempt()
	# A gradual loading shift avoids snapping shoulders or feet on one sample.
	offset = move_toward(offset,_target,.076 if absf(_target)>absf(offset) else .046)

func _perceive(data:Array, tick:int):
	var grip:int = data[2]
	if grip == 0:
		_target = 0.
		_last_grip = 0
		return
	if grip != _last_grip:
		_reset_attempt()
		_last_grip = grip
	seen = data[0]
	window = window.slice(8)
	window.append_array(PackedFloat32Array([data[1].x,data[1].y,grip,data[3],0,0,0,0]))
	# A strong vertical preparation must not raise confidence in a weak
	# horizontal clue. The model's public z combines both axes.
	var horizontal := window.duplicate()
	for i in range(1,64,8):horizontal[i] = 0.
	var lateral := Model.predict(horizontal)
	var direction := int(signf(lateral.x))
	var stable := absf(lateral.x)>=.25 and lateral.z>=.28 and absf(window[56])>=.25 \
		and window[48]*direction>.15 and window[40]*direction>.075
	if not stable:
		_samples = 0
		_reversed = 0
		_target = 0.
		return
	if cue != 0 and cue != direction:
		_reversed += 1
		_corrected = true
		_target = 0.
		if _reversed<3 or absf(offset)>.001:return
		# Only reassign a side after unloading and seeing sustained new
		# evidence. The next stride starts at the actual new position.
		var evidence := window.duplicate()
		_reset_attempt()
		window = evidence
		_last_grip = grip
		seen = data[0]
	if cue == 0:
		cue = direction
		_observed = seen / 120.
		_perceived = tick / 120.
	_reversed = 0
	_samples += 1
	var belief:float = trust[cue]
	if _corrected or (belief<.38 and _samples<2) or (belief<.21 and _samples<4):
		return
	_target = lateral.x*lateral.z*belief*.98

## Reference recovery starts from exactly the same team state. No input,
## scoring, planning or random choices are repeated. Body.move only queries
## feet.push_off() during this portion of the previous stroke's recovery.
func commit(team:Array):
	var pick:Player = team[0]
	for p:Player in team:
		if (p.x-pick.x)*cue>0.:
			pick=p
		var copy := Player.new()
		copy.id = p.id
		copy.team = p.team
		copy.x = p.x
		copy.z = p.z
		copy.vx = p.vx
		copy.vz = p.vz
		copy.lock = p.lock
		copy.jump_at = p.jump_at
		copy.f = p.f
		copy.act = p.act.duplicate()
		# Body.move only needs the existing split-step impulse. Do not
		# share feet with live players or let later footsteps rewrite it.
		copy.feet._split_at = p.feet._split_at
		copy.feet._spring = p.feet._spring
		shadows.append(copy)
	defender = pick.id
	_body_from = pick.x
	for i in 2:_feet_from[i] = pick.feet.shoes[i].at.x

func measure(p:Player, t:float):
	var reference := shadows[p.id % shadows.size()]
	var dx := p.x - reference.x
	# The shoulders start loading in anticipation and follow through
	# with the actual difference in lateral momentum.
	var drive := clampf((p.vx-reference.vx)*.23,-1.,1.)
	_lean = lerpf(_lean,offset*.52+drive*.48,.31)
	if p.vx*cue<=.10 and first<0.:
		_body_from = p.x
	if _lift_at < 0. and dx*cue>=ONSET and p.vx*cue>.10:
		for i in 2:
			var shoe = p.feet.shoes[i]
			if shoe.lift>.002 and (shoe.at.x-_feet_from[i])*p.f*cue>.002:
				_lift_at = t
				first = t
				break
	_peak = maxf(_peak,dx*cue)

# Capture the visible step and the departing heading without consulting a
# future line call. A mismatched heading can trigger braking after REACTION.
func finish(t:float, p:Player, lane:float, height:float, enabled:bool, lead:int)->Dictionary:
	var dx := p.x - shadows[p.id % shadows.size()].x if shadows else 0.
	var body_dx := p.x-_body_from if shadows else 0.
	var retreat := _corrected or (_peak>=.05 and (dx*cue<_peak*.25 or p.vx*cue<-.2))
	if dx*cue < ONSET:dx = 0.
	var moved := dx*cue>=COMMIT and body_dx*cue>=COMMIT and _lift_at>=0.
	if not moved:first = -1.
	var central := absf(lane)<=CENTRE
	var wrong := moved and not central and not retreat and dx*lane<0.
	var verdict := "read"
	if not enabled:verdict = "off"
	elif retreat:verdict = "corrected"
	elif first<0.:verdict = "wait"
	elif central:verdict = "central"
	elif lead<0:verdict = "pending"
	elif lead!=p.id:verdict = "cover"
	elif wrong:verdict = "wrong"
	var before := float(trust.get(cue,0.))
	var result := {"at":t,"first":first,"dx":dx,"lane":lane,"height":height,
		"body_dx":body_dx,"lift_at":_lift_at,"wrong":wrong,"enabled":enabled,"id":p.id,"seen":seen,"cue":cue,
		"observed":_observed,"perceived":_perceived,"trust_before":before,
		"trust_after":before,"samples":_samples,"lead":lead,"verdict":verdict,
		"brake_at":-1.,"recovered_at":-1.,"returned_at":-1.,"returned_by":-1,"ended_at":-1.}
	var load := _lean
	begin()
	_lean = load
	_vx = p.vx
	_coast = p.vx if moved and not retreat and p.vx*dx>0. else 0.
	return result

# One outcome per reception. No model or streak changes while the shuttle
# is in the air. A memory reset can discard evidence but keep the replay.
func settle(step:Dictionary, t:float, valid:bool, returned_by:=-1, learn:=true):
	if step.is_empty() or step.ended_at>=0.:return
	step.ended_at=t
	if returned_by>=0:
		step.returned_at=t
		step.returned_by=returned_by
	if not valid:
		step.wrong=false
		step.lead=-1
		if step.enabled:step.verdict="invalid"
		return
	var side:int=step.cue
	if not learn or not step.enabled or side==0 or absf(step.lane)<=CENTRE or step.verdict=="corrected":return
	var before:float=step.trust_before
	if step.first>=0.:
		_confirmations[side]=0
		trust[side]=before+.31*(.97-before) if step.lane*side>0. else maxf(.14,before*.56)
	elif before<.38 and step.samples>=3:
		# Require repeated honest evidence before leaving a cautious wait.
		_confirmations[side]=_confirmations[side]+1 if step.lane*side>0. else 0
		if _confirmations[side]>=2:
			trust[side]=before+.10
			_confirmations[side]=0
	step.trust_after=trust[side]

func assign_lead(step:Dictionary, lead:int):
	step.lead = lead
	if step.verdict=="pending":
		step.verdict = "cover" if lead!=step.id else ("wrong" if step.wrong else "read")
	if step.cue==0:step.id=lead

# Keep carrying a committed stride through contact. This brief interval
# depends on the athlete's own motion, never on whether the read was right.
func carry(step:Dictionary, p:Player, t:float, want:Vector2)->Vector2:
	if not step.is_empty() and p.id==step.id and t-step.at<REACTION and _coast!=0.:
		want.x = _coast
	return want

func follow(step:Dictionary, p:Player, t:float):
	var age:float = t-step.at
	if age>=REACTION-1e-6:_lean = move_toward(_lean,0.,.033)
	_load *= .91
	if age<REACTION-1e-6 or age>.65 or not p.lead or step.verdict!="wrong":return
	var side := signf(float(step.dx))
	var before := _vx*side
	var now := p.vx*side
	_vx = p.vx
	if now<-.1 and step.recovered_at<0.:
		step.recovered_at = t
	if before>.1 and before-now>.005 and Body.altitude(p,t)<.03:
		if step.brake_at<0.:
			step.brake_at = t
			brake_at = t
			brake_id = p.id
		# Lost horizontal speed, rather than a fixed timer, loads the leg.
		_load = minf(1.,_load + (before-now)*.69)

func apply_pose(players:Array, step:Dictionary):
	if defender>=0:
		players[defender].lean = Vector2(_lean,0.)
	elif not step.is_empty() and _lean!=0.:
		players[step.id].lean = Vector2(_lean,0.)
	if brake_id>=0 and _load>.001:
		players[brake_id].brake = _load
