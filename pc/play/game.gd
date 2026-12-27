extends RefCounted
## Court One match simulation. Fixed 120 Hz clock, no rendering, no Input.
## Clients only provide axes and buttons; scoring and contacts happen here.
##
##   var game = preload("res://play/game.gd").new({"size": 2, "humans": [0]})
##   game.input_cmd(0, {"x": 0.0, "z": 1.0, "hit": true, "hop": false, "side": 1})
##   game.advance(delta)
##   var frame: Dictionary = game.frame()

const Flight = preload("res://play/flight.gd")
const Shots = preload("res://play/shots.gd")
const Player = preload("res://play/player.gd")
const Body = preload("res://play/body.gd")

const STEP := 1.0 / 120.0

# Tuning, indexed by difficulty 0..2 -----------------------------------------
## Seconds before contact at which a press is ideal.
const IDEAL := 0.125
## Earliest useful press before the chosen contact.
const EARLY := [0.46, 0.38, 0.32]
## How fast quality falls with timing error.
const STRICT := [1.95, 2.35, 2.68]
## Half width in which forehand and backhand are both correct.
const NEUTRAL := [0.37, 0.30, 0.25]
## Extra neutral width for a shuttle above the head.
const NEUTRAL_OVER := 0.066
## Beyond the body, a compact block on the wrong face has less reach
## than a full stroke. Measured from the hips before the last step.
const BLOCK_REACH := [INF, 0.85, 0.75]
## A press later than this before the overhead point waits for the low one.
const OVER_LAST_CALL := 0.045
## Maximum gap beyond nominal reach, and timing cost of waiting for a low shot.
const REACH_MARGIN := 0.29
const LOW_RECOVERY := 0.095
## Holding the button swings this long before contact.
const HOLD_LEAD := 0.161
const HOLD_AFTER := 0.125
const REGRIP := 0.198

var live_match := false
var size := 2
var difficulty := 0
var limit := 5
var mode := "solo"
var assist := true
var width := Flight.DOUBLES

var clock := 0.0
var history: Array[Dictionary] = []
var players: Array[Player] = []
var teams: Array = [[], []]
var score: Array[int] = [0, 0]
var phase := "serve" # serve, play, point, end
var since := 0.0
var server := 0
var server_id := 0
var serve_time := 0.0
var serve_from := Vector3.ZERO
var rally := 0
var best := 0
var total := 0
var serial := 0
var leg: Dictionary = {}
var leg_id := 0
var hitter := 0
var striker := 0
var receiver := 1
var last: Dictionary = {}
var dead: Dictionary = {}
var stats := {"smash": 0, "save": 0, "perfect": 0, "bump": 0, "shots": 0, "miss": 0, "wrong": 0}

var _rng := RandomNumberGenerator.new()
var _remain := 0.0
var _pause := 0.0
var _prepared := false
var _handed := false
var _before: Array[Vector2] = []


## options: size 1|2, difficulty 0..2, limit, mode "solo"|"duo"|"versus"|"cpu",
## humans [ids] (overrides mode), skins [0..5], assist, seed
func _init(options: Dictionary = {}) -> void:
	size = clampi(int(options.get("size", 2)), 1, 2)
	difficulty = clampi(int(options.get("difficulty", 0)), 0, 2)
	limit = maxi(1, int(options.get("limit", 5)))
	mode = str(options.get("mode", "solo"))
	assist = bool(options.get("assist", true))
	_rng.seed = int(options.get("seed", 4213))
	width = Shots.width_for(size)

	var humans: Array = options.get("humans", _default_humans())
	var skins: Array = options.get("skins", [])
	var spare: Array[int] = []
	for k in 6:
		if not skins.has(k):
			spare.append(k)
	for i in size * 2:
		var p := Player.new()
		p.id = i
		p.team = 1 if i >= size else 0
		p.f = -1.0 if p.team == 1 else 1.0
		p.human = humans.has(i)
		if i < skins.size() and skins[i] != null:
			p.skin = int(skins[i])
		elif not spare.is_empty():
			p.skin = spare.pop_front()
		else:
			p.skin = i % 6
		players.append(p)
		_before.append(Vector2.ZERO)
		teams[p.team].append(p)
	_prepare(true)


func _default_humans() -> Array:
	match mode:
		"cpu":
			return []
		"duo":
			return [0, 1] if size == 2 else [0]
		"versus":
			return [0, size]
	return [0]


# Public API ------------------------------------------------------------------

## cmd: x, z in world axes (-1..1), hit, hop, side (1 forehand, -1 backhand).
## Optional counters n (hit presses) and j (jump presses) keep very short taps
## and lost network packets from swallowing a press.
func input_cmd(id: int, cmd: Dictionary = {}) -> void:
	if id < 0 or id >= players.size():
		return
	var p := players[id]
	if not p.human:
		return
	var x := _axis(cmd.get("x", 0.0))
	var z := _axis(cmd.get("z", 0.0))
	var hit := bool(cmd.get("hit", false))
	var hop := bool(cmd.get("hop", false))
	var side := -1 if float(cmd.get("side", p.side)) < 0.0 else 1

	var press := hit and (not p.hit or side != p.side)
	if cmd.has("n"):
		var n := int(cmd.n)
		press = p.hit_count >= 0 and n != p.hit_count
		p.hit_count = n
	var leap := hop and not p.hop
	if cmd.has("j"):
		var j := int(cmd.j)
		leap = p.hop_count >= 0 and j != p.hop_count
		p.hop_count = j

	var changed := not is_equal_approx(x, p.cx) or not is_equal_approx(z, p.cz)
	if absf(x - p.cx) > 0.3 or absf(z - p.cz) > 0.3 \
			or (absf(x) > 0.18 and absf(p.cx) <= 0.18) or (absf(z) > 0.18 and absf(p.cz) <= 0.18):
		p.axis_at = clock
	if press:
		# A single correction can be buffered through recovery. Repeated
		# presses into a whiff need a brief release to reset the racket.
		p.regrip = (p.regrip or p.act.get("kind","")=="miss") and clock-p.held_at<REGRIP
		p.tapped = not p.regrip
		p.tap_side = side
		p.tap_axis = Vector2(x, z)
		p.held_at = clock
		p.shields = 0
	if p.tapped and (absf(x) > 0.18 or absf(z) > 0.18):
		p.tap_axis = Vector2(x, z)
	if leap:
		p.jump = true
	p.cx = x
	p.cz = z
	p.hit = hit
	p.hop = hop
	p.side = side
	# There may be several input frames between two physics ticks. Capture
	# a course change here, while the stick or key is still pressed.
	if changed and bool(p.act.get("waiting", false)):
		_refresh_aim(p)


## Call when a menu opens or the window loses focus.
func reset_controls() -> void:
	for p in players:
		p.clear_input()


## Hand a seat to the CPU (disconnect) or to a person.
func set_human(id: int, human: bool) -> void:
	if id < 0 or id >= players.size():
		return
	var p := players[id]
	p.clear_input()
	p.human = human
	p.hit_count = -1
	p.hop_count = -1


func advance(seconds: float) -> void:
	_remain = minf(_remain + maxf(0.0, seconds), 0.25)
	while _remain >= STEP - 0.0000000001:
		tick()
		_remain -= STEP


func tick() -> void:
	if _pause > 0.0:
		_pause -= STEP
		return
	clock += STEP
	if phase == "play":
		leg.age = (clock - since) * float(leg.rate)
		if float(leg.age) >= float(leg.path.end.t):
			_point()
	if phase == "point" and clock - since > 1.48:
		_prepare(false)
	_hand_over()
	for p in players:
		_before[p.id] = p.spot()
		_consider(p)
		var want := _walk(p)
		Body.move(p, clock, STEP, want, width, _manual_match(p))
		_pose(p)
	_collide()
	for p in players:
		Body.load_step(p, clock, STEP, _before[p.id])
		p.feet.update(p, clock, STEP, Body.HOP_TIME)
	if phase == "serve":
		_serve()
	elif phase == "play":
		_arrive()


func is_over() -> bool:
	return phase == "end"


## -1 until the match is over.
func winner() -> int:
	if phase != "end":
		return -1
	return 0 if score[0] > score[1] else 1


## Everything needed to draw this instant. Plain values only, and nothing in it
## is shared with the simulation, so it can be stored or sent as bytes.
func frame() -> Dictionary:
	var list: Array = []
	for p in players:
		var act: Variant = null
		if not p.act.is_empty():
			act = p.act.duplicate(true)
		list.append({
			"id": p.id, "team": p.team, "skin": p.skin, "human": p.human,
			"x": p.x, "z": p.z, "f": p.f, "vx": p.vx, "vz": p.vz,
			"y": Body.altitude(p, clock), "feet": p.feet.pose(), "plants": p.feet.contacts,
			"jumpAt": p.jump_at, "landing": p.feet.landing,
			"act": act, "lead": p.lead, "lock": p.lock,
			"ready": p.ready, "back": p.back, "high": p.high,
		})
	var last_copy: Variant = null
	if not last.is_empty():
		last_copy = last.duplicate(true)
	var dead_copy: Variant = null
	if not dead.is_empty():
		dead_copy = dead.duplicate(true)
	return {
		"size": size, "limit": limit, "difficulty": difficulty,
		"clock": clock, "phase": phase, "since": since,
		"serverId": server_id, "serveTime": serve_time, "server": server,
		"score": [score[0], score[1]], "winner": winner(),
		"rally": rally, "best": best, "last": last_copy, "dead": dead_copy,
		"serial": serial, "legId": leg_id, "receiver": receiver,
		"players": list, "cue": _cue(), "ball": ball(),
		"stats": stats.duplicate(),
	}


## p position, v velocity, n direction of the cork, trail newest to oldest.
func ball() -> Dictionary:
	var trail := PackedVector3Array()
	if phase == "serve":
		var p := players[server_id]
		var gap := serve_time - clock
		var raised := Flight.ramp(0.61, 0.16, gap)
		var spot := Vector3(
			lerpf(p.x - p.f * 0.558, serve_from.x, raised),
			lerpf(1.067, serve_from.y + 0.279, raised) - 0.279 * Flight.ramp(0.146, 0.0, gap),
			lerpf(p.z + 0.363 * p.f, serve_from.z, raised) + p.f * 0.082 * sin(raised * PI))
		return {"p": spot, "v": Vector3.ZERO, "n": Vector3.DOWN, "trail": trail,
			"held": gap > 0.146, "grounded": false, "kind": "serve"}
	var path: Dictionary = leg.path
	var arrival: Vector3 = leg.arrival
	if phase == "play":
		var age: float = leg.age
		var rate: float = leg.rate
		var s := Flight.sample(path, age)
		for i in range(1, 11):
			var t := age - i * 0.018 * rate
			if t < 0.0:
				break
			trail.append(Flight.sample(path, t).p)
		var v: Vector3 = s.v
		return {"p": s.p, "v": v * rate, "n": Flight.attitude(v, age, arrival), "trail": trail,
			"held": false, "grounded": false, "kind": leg.kind}
	var after := (clock - since) * float(leg.rate)
	var rest := Flight.settle(path, after)
	var end: Dictionary = path.end
	var end_v: Vector3 = end.v
	var n := Flight.attitude(end_v, float(end.t), arrival)
	var grounded: bool = rest.grounded
	return {"p": rest.p, "v": rest.v * float(leg.rate),
		"n": Flight.rest_attitude(n, float(rest.since) if grounded else after, grounded),
		"trail": trail, "held": false, "grounded": grounded, "kind": leg.kind}


# Rally flow --------------------------------------------------------------------

func _axis(value: Variant) -> float:
	var n := float(value)
	return clampf(n, -1.0, 1.0) if is_finite(n) else 0.0


func _tempo() -> float:
	return Flight.ramp(4.0, 14.0, rally)


func _log(type: String, props: Dictionary = {}) -> void:
	serial += 1
	var e := {"type": type, "id": serial, "t": clock}
	e.merge(props)
	history.append(e)
	if history.size() > 40:
		history.pop_front()


func _prepare(first: bool) -> void:
	var f := -1.0 if server == 1 else 1.0
	var even := score[server] % 2 == 0
	phase = "serve"
	since = clock
	rally = 0
	hitter = server
	receiver = 1 - server
	var turn_index := floori(score[server] / 2.0) % size
	server_id = server * size + turn_index
	dead = {}
	leg = {}
	_prepared = false
	for p in players:
		var first_in_line := server_id % size if p.team == server else 0
		var k := (p.id - first_in_line + size) % size
		p.home = Body.home_for(p.team, k, size, p.team == server, even)
		p.plan = {}
		p.lead = false
		p.tapped = false
		p.jump = false
		p.early_at = -1.0
		p.regrip = false
		# A new point is not a new button press.
		if not p.hit:
			p.shields = 0
		p.wrong_streak = 0
		if first:
			p.x = p.home.x
			p.z = p.home.y
			p.feet.reset(p.home * p.f)
	serve_time = clock + roundf((1.54 if first else 1.27) / STEP) * STEP
	# The local PC serve clock is a placeholder until the button goes up.
	if not (live_match and server==0) and not (mode=="court" and server_id==0):
		for waiting: Player in teams[receiver]:
			waiting.feet.anticipate(serve_time)
	var lead := players[server_id]
	serve_from = Vector3(lead.home.x + 0.5 * f, 1.083, lead.home.y + 0.623 * f)
	_log("service", {"team": server, "player": server_id})


func _serve() -> void:
	var p := players[server_id]
	if not _prepared and clock >= serve_time - 0.46:
		p.act = {"kind": "serve", "style": "serve", "from": p.spot(), "to": p.home,
			"start": clock, "at": serve_time, "end": serve_time + 0.36,
			"tip": serve_from, "side": 1, "quality": 0.74, "over": false}
		p.lock = serve_time + 0.36
		_prepared = true
	if clock + 0.000001 < serve_time:
		return
	_prepared = false
	var lane := -1.0 if serve_from.x > 0.0 else 1.0
	var spread := 0.46 + 0.24 * _rng.randf()
	if p.human and (mode == "versus" or absf(p.cx) > 0.18):
		# Against another player the default serve is repeatable. Steering
		# toward the sideline or the T selects the width deliberately.
		spread = 0.58 + (0.24 * p.cx * lane if absf(p.cx) > 0.18 else 0.0)
	_send(p, {"style": "serve", "quality": 1.0, "tip": serve_from, "aimX": lane * spread,
		"error": 0.0, "side": 1})


func _send(p: Player, a: Dictionary) -> void:
	var arrival := Vector3.DOWN
	if phase == "play":
		var now := ball()
		arrival = now.n
	var kind: String = a.style
	var quality: float = a.quality
	var hold: bool = a.get("hold", false)
	var wrong: bool = a.get("wrong", false)
	leg = Shots.launch({
		"from": a.tip, "f": p.f, "kind": kind, "aimX": a.aimX, "width": width,
		"quality": quality, "error": a.get("error", 0.0), "difficulty": difficulty,
		"base": a.get("base", 1.0), "drill": mode == "drill",
		"rally": rally, "soft": a.get("soft", false), "power": a.get("power", 1.0),
		"forgive": p.human and assist and difficulty == 0, "touch": a.get("touch", false),
	})
	leg["kind"] = kind
	leg.rate *= _feed_rate(p, kind)
	# Only the struck shuttle can guide the opponent's follow-through.
	# Keep this court-space velocity out of queued swings and previous frames.
	if p.team == 1 and not p.human and a.get("kind", "") == "swing":
		a.outgoing = leg.path.velocity * float(leg.rate)
	leg["age"] = 0.0
	leg["arrival"] = arrival
	phase = "play"
	since = clock
	hitter = p.team
	striker = p.id
	receiver = 1 - p.team
	rally += 1
	total += 1
	best = maxi(best, rally)
	leg_id += 1
	var perfect := kind != "serve" and quality > 0.866 and not hold and not wrong \
		and not (mode == "drill" and p.team == 1)
	if p.human and kind != "serve":
		p.wrong_streak = p.wrong_streak + 1 if wrong else 0
		stats.shots += 1
		if kind == "smash" or kind == "save":
			stats[kind] += 1
		if perfect:
			stats.perfect += 1
		if wrong:
			stats.wrong += 1
	last = {"kind": kind, "perfect": perfect, "quality": quality, "player": p.id,
		"base": a.get("base", 1.0),
		"team": p.team, "at": clock, "hold": hold, "wrong": wrong,
		"error": a.get("error", 0.0), "side": a.get("side", 1), "over": a.get("over", false)}
	var e := last.duplicate()
	e["where"] = a.tip
	e["flight"] = leg.path.end.p
	# path.speed is in solver time. Report launch speed in court time.
	e["speed"] = float(leg.path.speed) * float(leg.rate)
	_log("hit", e)
	_pause = 0.012
	if kind == "smash" and perfect:
		_pause = 0.064
	elif perfect:
		_pause = 0.031
	elif kind == "save":
		_pause = 0.038
	if difficulty > 0 and mode != "drill" and kind != "serve":
		# A sharp sound and a few frames of impact, even on a clean smash.
		_pause = STEP * (3 if difficulty == 1 and perfect and kind == "smash" else 2) - 0.000001
	_plan()


func _feed_rate(_source: Player, _kind: String) -> float:
	return 1.0


func _game_won(team: int) -> bool:
	if mode == "court" and limit == 21:
		return score[team] >= 30 or (score[team] >= 21 and score[team] - score[1 - team] >= 2)
	return score[team] >= limit


func _point() -> void:
	var path: Dictionary = leg.path
	var result: String = path.result
	var won := hitter if result == "in" else receiver
	var spot: Vector3 = path.end.p
	var floor_spot := Vector2(spot.x, spot.z)
	var nearest := INF
	var tangled := false
	var whiffed := false
	for p: Player in teams[1 - won]:
		nearest = minf(nearest, p.spot().distance_to(floor_spot))
		tangled = tangled or p.bump_until > clock
		whiffed = whiffed or clock - p.whiff_at < 0.83
	var reason := "late"
	if result != "in":
		reason = "out" if result == "out" else "net"
	elif tangled:
		reason = "tangle"
	elif whiffed:
		reason = "miss"
	elif last.kind == "smash":
		reason = "smash"
	elif nearest > 1.56:
		reason = "far"
	score[won] += 1
	phase = "end" if _game_won(won) else "point"
	since = clock
	server = won
	for p in players:
		p.lead = false
	dead = {"winner": won, "reason": reason, "where": spot, "rally": rally, "player": striker}
	_log("point", dead)


# Who takes the shuttle -----------------------------------------------------------

## One player per team is the lead, shown on court. The partner may still hit it,
## but only the first valid contact counts.
func _plan() -> void:
	_clear_roles()
	_assign(teams)


func _clear_roles() -> void:
	_handed = false
	for p in players:
		p.plan = {}
		p.lead = false
		# A partner already committed to this shuttle finishes an empty swing.
		if p.team == hitter and p.id != striker and bool(p.act.get("waiting", false)):
			p.act.waiting = false
			p.act["miss"] = true
			_log("miss", {"player": p.id, "where": Vector3(p.x, 1.52, p.z), "shared": true, "why": "team", "leg": leg_id})


func _attack_rate(_p: Player) -> float:
	return 1.0


## Delayed CPU assignment uses the positions visible at contact and schedules
## movement on the original flight clock. Do not add the reaction time twice.
func _assign(field:Array, observed:Dictionary={}) -> void:
	var arc := leg if observed.is_empty() else observed
	var mark: Dictionary = arc.mark
	if mark.is_empty():
		return
	var over: Dictionary = arc.over
	var high: Dictionary = arc.high
	var rate: float = arc.rate
	var main := mark if over.is_empty() else over
	var main_time: float = float(main.t) / rate

	var picks: Array = []
	for p: Player in field[receiver]:
		var side := _plan_side(p, main.p, not over.is_empty())
		var dest := Body.slot(p, main.p, side, width, not over.is_empty())
		var gap := p.spot().distance_to(dest)
		var cost := gap + maxf(0.0, p.lock - since) * 4.5 - (0.39 if p.human else 0.0)
		picks.append({"p": p, "side": side, "dest": dest, "gap": gap, "cost": cost})
	# _prepare puts the diagonal receiver first on either service court.
	# Keep both plans and their random draws. The next flight clears the lock.
	if live_match and mode == "court" and size == 2 and arc.kind == "serve":
		_handed = true
	else:
		picks.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.cost) < float(b.cost))
	var leader: Player = picks[0].p
	leader.lead = true

	var toss := _rng.randf()
	for i in picks.size():
		var item: Dictionary = picks[i]
		var p: Player = item.p
		var gap: float = item.gap
		# Only AI exhibition teams can randomly chase together. In a
		# player match the helper covers the other half unless steered
		# by hand. Two real swings can still collide near the shuttle.
		var joint := not live_match and i == 1 and not leader.human and not p.human and absf(float(item.cost) - float(picks[0].cost)) < 1.03 \
			and toss < 0.055 and main_time > 0.66
		var reaction := 0.132 + (2 - difficulty) * 0.084 + 0.118 * _rng.randf()
		if difficulty > 0 and not p.human and main_time < 1.13:
			reaction -= 0.022 * difficulty
		var aggression := _attack_rate(p)
		var choice := "over" if not over.is_empty() else "low"
		var goal := main
		if not high.is_empty() and rally > 1:
			var high_time: float = float(high.t) / rate
			# Use the true take-off slot. A high interception on the near
			# edge of the net can be metres short of the eventual overhead.
			var to_high := Body.slot(p, high.p, item.side, width, true)
			var start := maxf(reaction, p.lock - since)
			var room := high_time - start - 0.34
			var reachable := room > 0.0 and p.spot().distance_to(to_high) < room * (3.83 + difficulty * 0.57) + 0.38
			var loose_return: bool
			if observed.is_empty():
				loose_return = bool(last.get("wrong", false)) or bool(last.get("hold", false)) \
					or (difficulty > 0 and absf(float(high.p.z)) < 3.82 and float(last.quality) < 0.70)
			else:
				# Judge a short, hanging return from the shuttle alone.
				loose_return = high_time > 1.18 and absf(float(high.p.z)) < 3.82
			var easy_ball := difficulty > 0 and absf(float(high.p.x)) < 0.90 \
				and absf(float(high.p.z)) < 4.76
			var chance := 0.137 + difficulty * 0.137 + (0.49 if loose_return else 0.0)
			if reachable and _rng.randf() < (chance + (0.28 if easy_ball else 0.0)) * aggression:
				choice = "high"
				goal = high
		if choice == "over" and (_rng.randf() < 0.16 or (not p.human \
				and gap > (main_time - reaction - 0.15) * (3.87 + 0.68 * difficulty) + 0.65)):
			choice = "low"
			goal = mark
		var goal_time: float = float(goal.t) / rate
		var side: int = item.side
		var pressure := clampf((0.94 - goal_time) * 1.4 + 0.22 * (gap - 1.6), 0.0, 1.0)
		var incoming: String = arc.kind
		var reading := incoming == "clear" or incoming == "lift"
		var spread := (0.193 - 0.042 * difficulty) * (0.68 + 0.5 * Flight.ramp(1.0, 7.0, rally)) \
			+ (0.027 if reading else 0.091) * pressure + (0.021 if reading else 0.04) * _tempo()
		# Spare time after moving, measured only from the incoming flight.
		# A settled opponent can hit a safer line. A stretched one cannot.
		var settled := 0.0
		if not p.human and incoming != "serve":
			var free_time := goal_time - maxf(0.0, gap - 0.65) * 0.19
			settled = Flight.ramp(0.43, 1.02, free_time) * difficulty * 0.5
			spread *= 1.0 - 0.22 * settled
			# Players have time to read a short high reply.
			if goal.p.y >= 1.8 and absf(goal.p.z) < 3.93:
				spread *= 1.0 - 0.35 * settled
		var err := (_rng.randf() * 2.0 - 1.0) * spread + 0.027 * pressure
		# A drive down the middle of the defender's stance is easier
		# to block. Weight the line by distance and arrival time, so a
		# flat winner into open court is still genuinely hard to reach.
		var block := 0.0
		if not p.human and difficulty>0 and (incoming=="smash" or incoming=="drive"):
			var corridor := 1.0 - Flight.ramp(0.41,1.39,absf(goal.p.x-p.x))
			var room := goal_time - maxf(reaction,p.lock-since) - gap/5.0
			block = corridor * Flight.ramp(-0.075,0.24,room) * (0.58 if difficulty==1 else 1.0)
			err *= 1.0 - 0.63 * block
		var draw := _rng.randf()
		var push := 0.0
		if choice != "high":
			if rally > 2 and draw < 0.16 + 0.047 * difficulty:
				push = -1.0
			elif draw > 0.88 - 0.07 * difficulty:
				push = 1.0
		# Respond to actual court position on a lift. No access to the
		# player's next command, future destination, or the match score.
		if settled > 0.0 and choice != "high" and size == 1 and (reading or incoming == "save"):
			var opponent: Player = field[1 - p.team][0]
			var short_bias := Flight.ramp(2.7, 4.83, absf(opponent.z)) * 0.66 * settled
			if draw < 0.16 + 0.047 * difficulty + short_bias:
				push = -1.0
			elif absf(opponent.z) < 2.35:
				push = 1.0
		if difficulty > 0 and not p.human:
			if goal.p.y > 1.76 and absf(goal.p.z) < 3.94 and draw < 0.39 + 0.21 * difficulty:
				push = 1.0
			elif (goal.p.y < 1.57 and pressure > 0.32 and (incoming == "smash" or incoming == "drive")):
				push = 0.0
		var aim := _open_lane(p,field) * (0.66 + 0.175 * difficulty) + (_rng.randf() - 0.5) * 0.37
		if settled > 0.0 and goal_time > 0.54:
			aim = lerpf(aim, clampf(aim, -0.90, 0.90), settled)
			# With time on a central clear, take the open corner or
			# play a tight drop. Wide shots and fast replies cut the options.
			if size == 1 and (reading or incoming == "save") and absf(goal.p.x) < 0.81:
				err *= 1.0 - 0.49 * minf(1, settled * 1.65)
				aim = lerpf(aim, signf(aim) * 0.96, minf(1.0,settled*1.6))
				# A late drop can use the same overhead preparation as a
				# jump smash, particularly against a retreating receiver.
				var back_court := absf(field[1 - p.team][0].z) > 3.89
				push = -1.0 if back_court and draw < 0.32 else 1.0
		# The open-court choice above can also attack from the ground.
		# Reuse its draw so neutral overheads cost no extra random samples.
		if choice == "over" and push > 0.0 and draw < 1.0 - aggression:
			push = 0.0
		# Block a fast, low return instead of gambling on a drive when
		# the feet will not arrive in time. The estimate uses the flight.
		if not p.human and difficulty > 0 and (goal_time < reaction + gap/4.8 + 0.22 or choice=="low"):
			if pressure > 0.36 or incoming=="save":
				push = 0.0
				aim *= 0.8
		if block>0.36:
			# A compact block can break a repeated run of central smashes.
			push = -1.0 if draw<0.27*block else 0.0
			aim = lerpf(aim,clampf(aim,-0.87,0.87),block)
		# A deep opponent leaves space to deflect an incoming smash.
		if not p.human and difficulty > 0 and incoming == "smash" and choice == "low":
			var space := 1.0
			for other in field[hitter]:
				space = minf(space, Flight.ramp(1.9, 4.2, absf(other.z)))
			if draw < 0.28 + 0.54 * space:
				push = -1.0
				aim *= 0.85
		p.plan = {
			"active": i == 0 or joint, "contested": joint, "mode": choice, "side": side,
			"target": Body.slot(p, goal.p, side, width, choice != "low"),
			"move": since + reaction,
			"jump": since + float(high.t) / rate - 0.296 if choice == "high" and not p.human else INF,
			"press": since + maxf(reaction - 0.045, goal_time - 0.125 + err),
			"aimX": clampf(aim, -1.0, 1.0), "push": push, "attempted": false,
		}
		# Human doubles cover follows the displayed ground contact, not
		# a random choice of interception height made by the CPU planner.
		if p.human and mode == "versus":
			p.plan.target = item.dest
		if p.human and not high.is_empty():
			p.plan["high_side"] = _plan_side(p,high.p,true)
		if p.human and not over.is_empty():
			# On a rising defensive drive the first overhead can be well
			# inside the front court. Commit the guide once per flight so
			# the foot target cannot flicker between two different depths.
			var run := maxf(0.0,main_time - IDEAL - 0.205)
			if gap > run * 5.23 + 0.76 and float(mark.t - over.t) / rate > 0.20:
				p.plan["read_low"] = true
				var low_side := _plan_side(p,mark.p,false)
				p.plan.target = Body.slot(p,mark.p,low_side,width,false)


## Prefer a forehand overhead; low shuttles use whichever side is natural.
func _plan_side(p: Player, point: Vector3, over: bool) -> int:
	return -1 if (point.x - p.x) * p.f < (-0.55 if over else -0.14) else 1


## Which side the shuttle is really on. Close to the body, keep the plan.
func _side_of(p: Player, x: float, over: bool) -> int:
	var rel := (x - p.x) * p.f
	if absf(rel) < (0.60 if over else 0.33):
		return int(p.plan.get("side", 1))
	return -1 if rel < 0.0 else 1


func _open_lane(player: Player, field:Array) -> float:
	var answer := 0.0
	var top := -INF
	for k: float in [-0.95, -0.44, 0.44, 0.95]:
		var nearest := INF
		for p: Player in field[1 - player.team]:
			nearest = minf(nearest, absf(k * width - p.x))
		var value := nearest + _rng.randf() * (1.7 - 0.69 * difficulty)
		if value > top:
			top = value
			answer = k
	return answer


## If a person cannot possibly get there, the CPU partner takes over.
func _hand_over() -> void:
	if size < 2 or _handed or phase != "play":
		return
	var lead: Player = null
	var mate: Player = null
	for p: Player in teams[receiver]:
		if p.lead:
			lead = p
		else:
			mate = p
	if lead == null or mate == null or not lead.human or mate.human:
		return
	if not lead.act.is_empty() or mate.plan.is_empty():
		return
	var m := _guide(lead)
	if m.is_empty():
		return
	var point: Vector3 = m.p
	var over: bool = m.over
	var time := maxf(0.0, float(m.delta))
	var gap := lead.spot().distance_to(Body.slot(lead, point, _side_of(lead, point.x, over), width, over))
	if gap - 1.05 <= 5.23 * time:
		return
	var mate_gap := mate.spot().distance_to(Body.slot(mate, point, _side_of(mate, point.x, over), width, over))
	if mate_gap >= gap:
		return
	_handed = true
	lead.lead = false
	lead.plan.active = false
	mate.lead = true
	mate.plan.active = true
	mate.plan.move = clock + 0.04
	_log("handoff", {"player": mate.id, "from": lead.id})


# Contact ------------------------------------------------------------------------

## The contact this player would get by pressing now:
## {p, delta, mode: high|over|low|mid, over: bool} or {}.
## Pressing early takes the shuttle overhead. Letting that moment pass
## selects the low contact. A jump in time opens the high one.
func _meet(p: Player) -> Dictionary:
	if phase != "play" or receiver != p.team or leg.is_empty():
		return {}
	return _zone(p,leg)


func _zone(p: Player, arc: Dictionary) -> Dictionary:
	var mark: Dictionary = arc.mark
	if mark.is_empty():
		return {}
	var high: Dictionary = arc.high
	var over: Dictionary = arc.over
	if p.plan.has("attack"):
		if p.plan.mode=="high":high=p.plan.attack
		else:over=p.plan.attack
	if not high.is_empty():
		var d := since + float(high.t) / float(arc.rate) - clock
		if d > (0.03 if p.human else -0.04) and Body.altitude(p, clock + maxf(d, 0.0)) > 0.30:
			return {"p": high.p, "delta": d, "mode": "high", "over": true}
	if not over.is_empty():
		var d := since + float(over.t) / float(arc.rate) - clock
		var wanted: bool = p.human or p.plan.get("mode", "over") != "low"
		if wanted and d > (OVER_LAST_CALL if p.human else -0.06):
			return {"p": over.p, "delta": d, "mode": "over", "over": true}
	return _low_zone(arc)


## A suggestion only. The strike itself still checks every legal contact,
## including an interception by somebody who anticipated the drive.
func _guide(p: Player) -> Dictionary:
	var m := _meet(p)
	if p.human and p.plan.get("read_low",false) and m.get("mode","") == "over":
		return _low_meet()
	return m


## At takeoff there must still be time to arrive near the high contact.
## The jump key is never gated by this cue.
func _takeoff(p: Player) -> Vector2:
	if leg.high.is_empty():
		return p.spot()
	var point: Vector3 = leg.high.p
	# Pick the side from the initial read to avoid a marker swapping sides
	# when the player runs across the centre line of the shuttle.
	var side: int = p.plan.get("high_side",_plan_side(p,point,true))
	return Body.slot(p,point,side,width,true)


func _jump_cue(p: Player, remaining: float, dest: Vector2) -> bool:
	if remaining <= 0.17 or clock-p.jump_at <= Body.HOP_TIME or p.lock-clock > remaining-0.20:
		return false
	var run := maxf(0.0,remaining-0.31)
	var carried := Vector2(p.vx,p.vz).dot((dest-p.spot()).normalized())
	# A grounded player can still travel to the marker. Near takeoff
	# only show the prompt for a hit within reach after the jump.
	return dest.distance_to(p.spot()) <= 0.68 + 5.23*run + maxf(0.0,carried)*0.057


func _low_meet() -> Dictionary:
	return _low_zone(leg)


func _low_zone(arc: Dictionary) -> Dictionary:
	var mark: Dictionary = arc.mark
	var point: Vector3 = mark.p
	var over: Dictionary = arc.over
	return {"p": point, "delta": since + float(mark.t) / float(arc.rate) - clock, "over": false,
		"mode": "low" if not over.is_empty() or point.y < 1.08 else "mid"}


func _until(mark: Dictionary) -> float:
	return since + float(mark.t) / float(leg.rate) - clock


func _early_limit() -> float:
	var early: float = EARLY[difficulty]
	return early if assist else minf(early, 0.34)


func _consider(p: Player) -> void:
	if p.regrip and clock-p.held_at >= REGRIP:
		p.regrip = false
	if phase != "play":
		p.tapped = false
		p.jump = false
		p.early_at = -1.0
		return
	# A press just before recovery ends is remembered, not lost.
	if p.human and receiver == p.team and (p.tapped or p.jump) and clock < p.lock and p.lock - clock < 0.12:
		return
	var swing := p.tapped
	var leap := p.jump
	var side := p.tap_side
	var hold := false
	p.tapped = false
	p.jump = false
	if p.human:
		var m := _meet(p)
		if swing:
			p.early_at = -1.0
			if m.is_empty() or float(m.delta) > _early_limit():
				# Too early. Released: an empty swing. Kept down: the safety net.
				swing = false
				p.early_at = clock
				p.early_side = side
		if p.early_at >= 0.0:
			if not p.hit:
				p.early_at = -1.0
				if clock >= p.lock:
					_whiff(p, p.early_side, 0.389 if receiver == p.team else 0.27, "early" if receiver == p.team else "wait")
			elif clock - p.early_at > HOLD_AFTER:
				p.early_at = -1.0
		if not swing and p.hit and not p.regrip and p.early_at < 0.0 and clock - p.held_at > HOLD_AFTER \
				and p.shields < (2 if difficulty == 0 else 1) \
				and p.lead and p.tried != leg_id and not m.is_empty() and float(m.delta) <= HOLD_LEAD:
			swing = true
			hold = true
			side = p.side
	elif bool(p.plan.get("active", false)):
		if clock >= float(p.plan.jump):
			leap = true
			p.plan.jump = INF
		if not bool(p.plan.attempted) and clock >= float(p.plan.press):
			swing = not _mate_has_it(p)
			p.plan.attempted = true
			var m := _guide(p)
			if not m.is_empty():
				var point: Vector3 = m.p
				side = _side_of(p, point.x, bool(m.over))
	if leap:
		_jump(p)
	if not swing or p.lock > clock:
		return
	if hold:
		p.shields += 1
		p.tried = leg_id
	_swing(p, side, hold)


## A CPU partner does not steal a shuttle a person is already swinging at.
func _mate_has_it(p: Player) -> bool:
	if bool(p.plan.get("contested", false)):
		return false
	for q: Player in teams[p.team]:
		if q != p and q.human and bool(q.act.get("waiting", false)) and int(q.act.get("leg", -1)) == leg_id:
			return true
	return false


func _jump(p: Player) -> void:
	if clock < p.lock or clock - p.jump_at < Body.HOP_TIME + 0.048:
		return
	p.jump_at = clock
	_log("jump", {"player": p.id, "where": Vector3(p.x, 0.0, p.z)})


func _whiff(p: Player, side: int, recovery: float, why: String) -> void:
	if p.human:
		stats.miss += 1
	p.whiff_at = clock
	p.act = {"kind": "miss", "style": "miss", "start": clock, "at": clock + 0.095,
		"end": clock + recovery + 0.045, "side": side, "from": p.spot(),
		"quality": 0.0, "over": false}
	p.lock = clock + recovery
	_log("miss", {"player": p.id, "where": Vector3(p.x, 1.47, p.z), "why": why, "leg": leg_id})


## Round a delay to whole ticks, so racket and shuttle meet on one sample.
func _snap(delay: float, remaining: float) -> float:
	return maxf(1.0, minf(floorf((remaining - 0.001) / STEP), roundf(delay / STEP))) * STEP


func _contact(p: Player, m: Dictionary, hold: bool, remaining: float) -> Dictionary:
	var delta: float = m.delta
	var over: bool = m.over
	var preparation:float = p.plan.get("lead",IDEAL) if over else IDEAL
	var error := 0.0 if hold else clampf(preparation - delta, -0.31, 0.31)
	var dt := _snap(clampf(delta + clampf(error * 0.25, -0.05, 0.05), 0.080, 0.47), remaining)
	var point := _ball_in(dt)
	if point.z * p.f > -0.265:
		# Still across the net: wait for the planned contact instead.
		dt = _snap(clampf(delta, 0.080, 0.47), remaining)
		point = _ball_in(dt)
	var natural := _side_of(p, point.x, over)
	var gap := p.spot().distance_to(Body.slot(p, point, natural, width, over))
	var help := 0.162 - 0.037 * difficulty if p.human and assist else 0.088
	return {"dt": dt, "error": error, "point": point, "natural": natural, "gap": gap,
		"reach": 0.39 + help + dt * 2.37, "y": point.y - Body.altitude(p, clock + dt),
		"over": over}


func _ball_in(dt: float) -> Vector3:
	return Flight.sample(leg.path, float(leg.age) + dt * float(leg.rate)).p


## Zero means the visible guide accepts either grip. The base rules use
## the strike sample. A view with a fixed guide can bind to that mark.
func _required_grip(p: Player, _guide_mark: Dictionary, point: Vector3, over: bool, natural: int) -> int:
	var neutral := float(NEUTRAL[difficulty]) + (NEUTRAL_OVER if over else 0.0)
	return natural if absf(point.x - p.x) > neutral else 0


## Plan the last stride without changing the runner or signalling a swing.
## A short block and a running save have distinct preparation and reach.
func _strike_step(p: Player, point: Vector3, y: float, dt: float, side: int, natural: int,
		required: int, over: bool, dive: bool) -> Dictionary:
	var overhead := p.plan.has("attack") and over and not p.human
	var compact := false
	var eye_player := p.id == 0 and mode in ["court", "clinic"]
	var to := Vector2.ZERO
	if dive:
		var direct := Vector2(point.x - p.x, point.z - p.z).length()
		var target := minf(direct, minf(1.21, maxf(1.105, direct - 0.119)))
		var k := target / maxf(direct, 0.01)
		to = Vector2(point.x - (point.x - p.x) * k, point.z - (point.z - p.z) * k)
	else:
		var lead := clampf(1.98 - y, 0.17, 0.7)
		var target := minf(0.555, 0.427 + lead * 0.247)
		var forward := 0.684 if natural < 0 else clampf(1.11 - 0.37 * y, 0.264, 0.522)
		if overhead:
			target = .47 if natural>0 else .33
			forward = .452 if natural>0 else .52
		if _manual_match(p) and required == 0 and (not over or eye_player):
			# The guide accepts both faces here. Block in front of the
			# chest, without spending the step moving away from the cork.
			compact = true
			to = Vector2(p.x, point.z - p.f * 0.67)
		else:
			if side != natural:
				target = 0.14 # jammed against the body
			to = Vector2(point.x - natural * p.f * target, point.z - p.f * forward)
	# In the first person stance, measure the approach against the same
	# depth and lateral offset used to finish the assisted step.
	if eye_player and not _manual_match(p) and not dive:
		to = Body.eye_slot(p, point, width)
	to = Body.bounded(to.x, to.y, p.f, width)
	var step := to - p.spot()
	# In a late block, let the arm finish the reach instead of pulling
	# the entire player a metre across the court in a few frames.
	var budget := dt * (7.38 if dive else 6.85)
	if _manual_match(p):
		# Commit the last step from the speed carried INTO this shot. A
		# cross-court sprint only helps if it is going the right way.
		var approach := Vector2(p.vx, p.vz).dot(step.normalized())
		var drive := Flight.ramp(0.15, 4.42, approach)
		var wrong_foot := Flight.ramp(-0.55, -4.0, approach)
		if dive:
			budget = minf(budget, dt * (4.9 + 2.48 * drive - 1.65 * wrong_foot))
		else:
			budget = minf(budget, dt * (3.90 + 2.95 * drive - 2.04 * wrong_foot))
	if step.length() > budget + (0.09 if dive else 0.243):
		return {}
	return {"to": p.spot() + step.limit_length(budget) if step.length() > budget else to,
		"compact": compact}


func _swing(p: Player, side: int, hold: bool, check_stride := false) -> void:
	var m := _meet(p)
	if m.is_empty():
		_whiff(p, side, 0.389, "wait")
		return
	var remaining := (float(leg.path.end.t) - float(leg.age)) / float(leg.rate)
	if remaining < 0.054:
		_whiff(p, side, 0.389, "late")
		return
	var c := _contact(p, m, hold, remaining)
	if bool(c.over) and float(c.gap) > float(c.reach) + REACH_MARGIN:
		# Overhead is out of range. Let it fall and stretch for the low one.
		var low := _low_meet()
		if float(low.delta) < 0.5:
			var stretched := _contact(p, low, hold, remaining)
			# The player saw the overhead cue. Keep a weak recovery instead
			# of also charging them the whole time between both strike zones.
			if p.human and not hold and assist and float(stretched.error) < -0.11:
				stretched.error = clampf(float(c.error) - LOW_RECOVERY, -0.27, -LOW_RECOVERY)
			c = stretched
	var dt: float = c.dt
	var point: Vector3 = c.point
	var gap: float = c.gap
	var reach: float = c.reach
	var y: float = c.y
	var error: float = c.error
	var natural: int = c.natural
	var over: bool = c.over
	if point.z * p.f > -0.265 or point.y < Flight.MIN_CONTACT:
		_whiff(p, side, 0.389, "early" if point.z * p.f > -0.265 else "late")
		return

	# A dive is a continuation of a running step. The farther the cork
	# is, the more of the approach has to be in the right direction.
	var dive := false
	var step_plan := {}
	var stretch := gap > reach + 0.216
	var can_dive := y < 1.57 and clock - p.jump_at > Body.HOP_TIME and remaining > 0.13
	if check_stride and can_dive and not stretch and not over:
		# The nominal slot can be inside reach while the last stride is
		# still just too long. Don't penalise getting a step closer.
		var run := Vector2(p.vx, p.vz)
		var toward := Vector2(point.x - p.x, point.z - p.z).normalized()
		if run.dot(toward) > 0.4:
			var grip := _required_grip(p, m, point, over, natural)
			step_plan = _strike_step(p, point, y, dt, side, natural, grip, over, false)
			stretch = step_plan.is_empty()
	if stretch and can_dive:
		var delay := _snap(clampf(dt + 0.056, 0.114, 0.4), remaining - 0.005)
		var rescue := _ball_in(delay)
		var toward := Vector2(rescue.x - p.x, rescue.z - p.z)
		# A late reach is not a backwards somersault. Evaluate the cork
		# *at* the dive instant. Inside a racket length use a compact block.
		if toward.length() >= 1.09 and toward.y * p.f >= -0.23 * toward.length():
			dive = true
			dt = delay
			point = rescue
			y = point.y
			over = false
			natural = _side_of(p, point.x, false)
	var chase := Vector2(point.x - p.x, point.z - p.z)
	var direct := chase.length()
	var momentum := Vector2(p.vx, p.vz).dot(chase.normalized())
	var loose := 0.151 - 0.0455 * difficulty if p.human and assist else 0.06
	var overhead := p.plan.has("attack") and over and not p.human
	var ceiling := Shots.REACH_LIMIT if overhead else 2.154 + loose
	var failed := gap > reach + REACH_MARGIN or y > ceiling or y < 0.2
	if dive:
		var extension := Flight.ramp(0.4,4.35,momentum)
		var dive_reach := 1.71 + loose + 0.57*extension
		if difficulty == 0 and assist and p.human:
			dive_reach = 2.28 + loose
		failed = direct > dive_reach or y < 0.115 or y > 1.27
	if failed:
		var why := "far"
		if y < (0.115 if dive else 0.2):
			why = "jump" if point.y >= 0.2 else "late"
		elif not dive and y > ceiling:
			why = "early"
		_whiff(p, side, 0.389, why)
		return

	# Forehand or backhand. Near the body both are right.
	var rel := absf(point.x - p.x)
	var required := _required_grip(p, m, point, over, natural)
	if not p.human or (hold and difficulty == 0):
		side = natural
	var wrong := required != 0 and side != required
	# A weak block close to the chest is possible with either grip.
	# Don't turn a player around or start a full dive for the other face.
	# An overhead leaves room to wrap the racket round the head.
	var block: float = BLOCK_REACH[difficulty] + (0.25 if over else 0.0)
	if wrong and _manual_match(p) and (dive or rel > block):
		_whiff(p, side, 0.389, "side")
		return

	var strict: float = STRICT[difficulty] if p.human else 2.68
	var timing := 0.168 if hold else absf(error)
	var residual := maxf(0.0, gap - reach)
	var base := Body.base(p, gap)
	# Freeze the approach at commitment, before any stroke animation can
	# move the player. Timing and late changes of aim are independent.
	var cost := 0.186 + 0.068 * difficulty
	if p.human and assist and difficulty == 0:
		cost = 0.14
	var quality := 1.0 - timing * strict - cost * (1.0 - base) \
		- 0.23 * clampf(gap - 0.61, 0.0, 1.0) - 0.19 * residual
	var heat := _tempo()
	var incoming: String = leg.kind
	var attack := 0.0
	match incoming:
		"smash":
			attack = 1.0
		"drive":
			attack = 0.58
		"net":
			attack = 0.33
	if hold:
		# The safety net wears thin against attacks and in long rallies.
		var fatigue := 0.43 if p.shields == 2 else 0.0
		quality = minf(0.587 - 0.192 * attack - 0.225 * heat - 0.317 * fatigue,
			quality - 0.09 * attack)
	else:
		quality -= heat * clampf(timing * 1.05 + 0.091 * gap, 0.0, 0.34) \
			+ attack * 0.14 * clampf(gap - 0.24, 0.0, 1.0)
	var soft := hold
	if wrong:
		match difficulty:
			0:
				# One crossed-up stroke is recoverable. Repeated jams
				# leave a short reply which the opponent can put away.
				var repeated := minf(0.368, float(p.wrong_streak) * 0.192)
				quality = minf(quality, 0.483 - repeated - 0.274 * heat - 0.17 * attack)
				soft = true
			1:
				quality = minf(quality * 0.7, 0.388 - 0.328 * heat - 0.226 * attack - minf(0.201, float(p.wrong_streak) * 0.154))
				soft = true
			_:
				quality = minf(quality * 0.5, 0.34)
	if dive and not wrong and not hold:
		# A well-read sprint gets a usable lift. A late reach loses speed.
		var extension := Flight.ramp(0.4, 4.35, momentum)
		var control := 0.47 + 0.17 * extension - 1.9 * timing
		quality = clampf(maxf(quality,control),0.06,0.64)
	quality = clampf(quality, 0.061, 1.0)

	var at := clock + dt
	var air := Body.altitude(p, at)
	var push: float = p.plan.get("push", 0.0)
	var aim_x: float = p.plan.get("aimX", 0.0)
	if p.human:
		var axis := Vector2(p.cx, p.cz) if hold else p.tap_axis
		push = _aim_axis(axis.y, p.vz, p) * p.f
		aim_x = _aim_x(p, _aim_axis(axis.x, p.vx, p), point, natural)
	elif difficulty > 0 and incoming == "smash" and quality < 0.59:
		# Still moving or late to the shuttle: lift rather than risk the tape.
		push = 0.0
	var act := {
		"kind": "dive" if dive else "swing", "style": "clear",
		"start": clock, "at": at, "end": at + (0.682 if dive else 0.342),
		"tip": point, "side": side, "from": p.spot(), "to": p.spot(),
		"aimX": aim_x, "quality": quality, "base": base, "error": error, "hold": hold,
		"wrong": wrong, "soft": soft, "over": over, "air": air, "power": 1.0,
		"waiting": true, "leg": leg_id,
	}
	_style(act, push)

	if step_plan.is_empty() or dive:
		step_plan = _strike_step(p, point, y, dt, side, natural, required, over, dive)
	if step_plan.is_empty():
		_whiff(p, side, 0.389, "late" if chase.y * p.f < -0.05 else "far")
		return
	if step_plan.compact:
		act.compact = true
	act.to = step_plan.to
	if not p.human and p.team==1 and act.style=="smash":
		var front:float=(point.z-act.to.y)*p.f
		var lateral:float=(point.x-act.to.x)*p.f*natural
		var room:=front>=.30 and front<=.59 and lateral>.20 and lateral<.59
		if not room or base<.50 or dt<.116 or y>Shots.REACH_LIMIT:
			act.style="drop" if point.y>2.08 else "drive"
		else:
			var reach_power:=Flight.ramp(.5,.95,base)*Flight.ramp(.107,.17,dt)
			act.power=(1. if air>.2 else .7)*(.74 if natural<0 else 1.)*lerpf(.6,1.,reach_power)
	p.act = act
	if not _mate_has_it(p) and not (live_match and p.team==0):
		for waiting: Player in teams[1 - p.team]:
			waiting.feet.anticipate(at)
	p.lock = at + (0.639 if dive else 0.297)
	_log("swish", {"player": p.id, "dive": dive, "side": side, "where": Vector3(p.x, 0.92, p.z)})


## Running flat out in a direction is movement first, aim second.
func _aim_axis(axis: float, speed: float, p: Player) -> float:
	var running := speed * axis > 0.0 and absf(speed) > 2.2 and clock - p.axis_at > 0.25
	return axis * (0.4 if running else 1.0)


func _aim_x(p: Player, axis: float, point: Vector3, natural: int) -> float:
	if absf(axis) > 0.18:
		return axis
	return clampf(-point.x * 0.219 + natural * p.f * 0.17, -0.68, 0.68)


func _style(act: Dictionary, push: float) -> void:
	var tip: Vector3 = act.tip
	var quality: float = act.quality
	var air: float = act.air
	var dive: bool = act.kind == "dive"
	if bool(act.soft) and not dive:
		act.style = "lift" if tip.y < 1.2 else "clear"
		return
	act.style = Shots.choose_shot(tip.y, absf(tip.z) < 2.18, push, air, quality, dive, bool(act.over))
	act.power = 1.0 if air > 0.20 else 0.45


## A direction chosen during the swing still counts, up to the contact.
func _refresh_aim(p: Player) -> void:
	if clock > float(p.act.at) + 0.000001 or p.act.get("leg", -1) != leg_id:
		return
	if absf(p.cx) < 0.18 and absf(p.cz) < 0.18:
		return
	if absf(p.cx) > 0.18:
		p.act.aimX = p.cx
	if absf(p.cz) > 0.18:
		_style(p.act, p.cz * p.f)


func _arrive() -> void:
	var due: Array = []
	for p: Player in teams[receiver]:
		if bool(p.act.get("waiting", false)) and int(p.act.leg) == leg_id and float(p.act.at) <= clock + 0.000001:
			due.append(p)
	if due.is_empty():
		return
	due.sort_custom(func(a: Player, b: Player) -> bool:
		if a.lead != b.lead:
			return a.lead
		if a.act.quality != b.act.quality:
			return float(a.act.quality) > float(b.act.quality)
		return a.id < b.id)
	var p: Player = due[0]
	p.act.waiting = false
	_send(p, p.act)


# Movement -------------------------------------------------------------------------

func _manual_match(p: Player) -> bool:
	return p.human and difficulty > 0 and mode != "drill"


## Catch the end of a deliberate approach. Never start one on the
## receiver's behalf, continue it after a stop, or oppose player input.
func _finish_step(p: Player, command: Vector2, dest: Vector2, m: Dictionary, speed: float) -> Vector2:
	if not assist or not p.lead or m.is_empty():
		return command
	var gap := dest - p.spot()
	var radius := 0.35 if difficulty == 1 else 0.21
	if gap.length_squared() >= radius * radius:
		return command
	var direction := gap.normalized()
	var steering := not command.is_zero_approx()
	var motion := command if steering else Vector2(p.vx, p.vz)
	if motion.dot(direction) <= 0.045:
		return command
	var align := Flight.ramp(0.0, 0.74, motion.normalized().dot(direction))
	var late := Flight.ramp(0.44, 0.135, float(m.delta))
	var capture := Flight.ramp(radius, radius * 0.69, gap.length())
	var weight := 0.80 if difficulty == 1 else 0.61
	if not steering:
		weight *= Flight.ramp(0.15, 0.05, p.idle)
	return command.lerp(Body.toward(p, dest, speed), align * late * capture * weight)


func _walk(p: Player) -> Vector2:
	var stick := Vector2(p.cx, p.cz)
	var steering := p.human and stick.length() > 0.13
	p.idle = 0.0 if steering else p.idle + STEP
	if phase == "end" or (phase == "point" and clock - since < 0.51):
		return Vector2.ZERO
	if phase != "play":
		return Body.toward(p, p.home, 5.66)

	var speed := 5.23 if p.human else 3.87 + difficulty * 0.68
	var dest := p.home
	var m := _guide(p)
	if bool(p.plan.get("active", false)):
		var side: int = p.plan.side
		var waiting := clock - since < 0.099 if p.human else clock < float(p.plan.move)
		if m.is_empty():
			return Vector2.ZERO
		if waiting and not steering:
			return Vector2.ZERO
		var point: Vector3 = m.p
		if not p.human and p.plan.mode == "high" and clock < float(p.plan.jump) and not is_inf(float(p.plan.jump)):
			return Body.toward(p, p.plan.target, speed)
		if p.human and float(m.delta) < -0.035:
			point = _ball_in(0.076)
		if p.human:
			side = _side_of(p, point.x, bool(m.over))
		dest = Body.slot(p, point, side, width, bool(m.over))
	else:
		dest = _cover(p)

	if _manual_match(p):
		var command := stick.limit_length(1.0) * speed if steering else Vector2.ZERO
		return _finish_step(p, command, dest, m, speed)
	if steering:
		var want := stick * (speed / maxf(1.0, stick.length()))
		if assist and p.lead and not m.is_empty():
			# Steering stays in charge; the last step is helped onto the shuttle.
			var pull := Body.toward(p, dest, speed)
			var late := Flight.ramp(0.47 - difficulty * 0.06, 0.13, float(m.delta))
			var close := late * (0.92 - 0.146 * difficulty)
			var assist_axis := 0.84 - 0.30 * difficulty
			want.x = lerpf(want.x, pull.x, maxf(assist_axis,close) if absf(stick.x) < 0.12 else close)
			want.y = lerpf(want.y, pull.y, maxf(assist_axis,close) if absf(stick.y) < 0.12 else close)
		return want
	if p.human:
		if not assist or p.idle < 0.112:
			return Vector2.ZERO
		speed *= 0.788 - 0.128 * _tempo()
	return Body.toward(p, dest, speed)


## Where to wait while somebody else plays.
func _cover(p: Player) -> Vector2:
	if size == 1:
		return Vector2(0.0, -p.f * 3.43)
	for q: Player in teams[p.team]:
		if q != p and q.lead and not q.plan.is_empty():
			var target: Vector2 = q.plan.target
			# Stay on the open half, but avoid crossing behind the
			# striker when the incoming shuttle is near the centre.
			var side := -1.0 if target.x > 0.0 else 1.0
			if absf(target.x) < 0.83:
				side = 1.0 if p.x >= q.x else -1.0
			var x := side * 1.49
			if absf(target.x - x) < 1.32:
				x = target.x + side * 1.32
			var depth := 2.28 if absf(target.y) > 3.5 else 4.33
			return Vector2(x, -p.f * depth)
	# Recover into a split shape instead of swapping lanes again.
	var mate: Player = teams[p.team][1 - p.id % 2]
	return _split_base(p,mate)


func _split_base(p:Player,mate:Player)->Vector2:
	return Vector2(-1.34 if p.x < mate.x else 1.34, -p.f * (3.08 if p.id == striker else 3.91))


func _pose(p: Player) -> void:
	var windup := 0.0
	var lifted := 0.0
	var backhand := 0.0
	if p.lead:
		var m := _guide(p)
		if not m.is_empty():
			var point: Vector3 = m.p
			windup = Flight.ramp(0.65, 0.155, float(m.delta))
			lifted = Flight.ramp(1.18, 1.82, point.y)
			var side := _side_of(p, point.x, bool(m.over))
			# Once the stroke starts, its own arc controls the hand. A single
			# tap must not pull the ready pose across the body for one tick.
			if p.human and p.hit and p.act.is_empty():
				side = p.side
			backhand = 1.0 if side < 0 else 0.0
	p.ready = lerpf(p.ready, windup, 1.0 - exp(-STEP * (14.0 if windup > 0.0 else 9.0)))
	p.back = lerpf(p.back, backhand, 1.0 - exp(-STEP * 10.0))
	p.high = lerpf(p.high, lifted, 1.0 - exp(-STEP * 10.0))


func _collide() -> void:
	if size < 2:
		return
	for team: Array in teams:
		var a: Player = team[0]
		var b: Player = team[1]
		_separate(a,b,false)


func _separate(a:Player,b:Player,recovering:bool)->void:
	var d := a.spot().distance_to(b.spot())
	if d > 1.18:
		return
	var n := Vector2.RIGHT * a.f if d < 0.001 else (b.spot() - a.spot()) / d
	var both: bool = bool(a.act.get("waiting", false)) and bool(b.act.get("waiting", false)) \
		and int(a.act.leg) == int(b.act.leg)
	if both and d < 0.592 and phase == "play" and a.bump_until < clock and b.bump_until < clock \
			and absf(float(a.act.at) - float(b.act.at)) < 0.114 \
			and maxf(float(a.act.at), float(b.act.at)) - clock < 0.086:
		_bump(a, b, n, d)
		return
	# Yield to the active swing. Never displace its contact point,
	# override a manual run or prevent a genuine doubles collision.
	var aa := a.act.has("to")
	var bb := b.act.has("to")
	if aa and bb:
		return
	var cover_a: bool = not aa and (recovering or not a.plan.get("active", false)) and (not a.human or (assist and difficulty == 0 and a.idle > 0.11))
	var cover_b: bool = not bb and (recovering or not b.plan.get("active", false)) and (not b.human or (assist and difficulty == 0 and b.idle > 0.11))
	var radius := 1.16 if (cover_a or cover_b) and phase == "play" else 0.756
	var shift := minf(0.036, maxf(0.0, radius - d) * 0.144)
	var da := 0.0 if aa or (cover_b and not cover_a) else shift
	var db := 0.0 if bb or (cover_a and not cover_b) else shift
	var pa := Body.bounded(a.x - da * n.x, a.z - da * n.y, a.f, width)
	var pb := Body.bounded(b.x + db * n.x, b.z + db * n.y, b.f, width)
	a.x = pa.x
	a.z = pa.y
	b.x = pb.x
	b.z = pb.y


## Partners tangle. The better swing normally still saves the rally.
func _bump(a: Player, b: Player, n: Vector2, d: float) -> void:
	var qa: float = a.act.quality
	var qb: float = b.act.quality
	var primary := a if qa >= qb else b
	var drop: bool = maxf(qa, qb) < 0.465 and d < 0.425 \
		and not bool(a.act.hold) and not bool(b.act.hold) \
		and not (difficulty == 0 and (a.human or b.human))
	for p: Player in [a, b]:
		p.bump_until = clock + 0.85
		if p == primary and not drop:
			continue
		var s := -1.0 if p == a else 1.0
		var prior := p.act.duplicate()
		prior.erase("previous")
		p.act = {"kind": "bump", "style": "bump", "previous": prior, "start": clock, "at": clock + 0.194,
			"end": clock + 0.551, "side": int(s), "from": p.spot(),
			"to": Body.bounded(p.x + n.x * 0.52 * s, p.z + n.y * 0.49 * s, p.f, width),
			"quality": 0.0, "over": false}
		p.lock = clock + 0.448
	stats.bump += 1
	_log("bump", {"where": Vector3((a.x + b.x) * 0.5, 1.7, (a.z + b.z) * 0.5),
		"team": a.team, "drop": drop})


# Guidance --------------------------------------------------------------------------

## Hints for the player in charge of the shuttle, or null.
func _cue() -> Variant:
	if phase != "play" or (live_match and receiver==1):
		return null
	var lead: Player = null
	for p: Player in teams[receiver]:
		if p.lead:
			lead = p
	if lead == null:
		return null
	var m := _guide(lead)
	if m.is_empty():
		return null
	var point: Vector3 = m.p
	var over: bool = m.over
	var delta: float = m.delta
	var side := _side_of(lead, point.x, over)
	var both := _required_grip(lead, m, point, over, side) == 0
	var high: Dictionary = leg.high
	var over_mark: Dictionary = leg.over
	var low_mark: Dictionary = leg.mark
	var high_in := -1.0 if high.is_empty() else _until(high)
	var takeoff := _takeoff(lead)
	var can_jump := _jump_cue(lead,high_in,takeoff)
	var over_in := -1.0 if over_mark.is_empty() else _until(over_mark)
	var at := Body.slot(lead, point, side, width, over)
	var base := Body.base(lead, lead.spot().distance_to(at))
	if lead.act.get("waiting", false):
		base = lead.act.base
	return {
		"player": lead.id, "team": lead.team, "human": lead.human,
		"rearm": lead.regrip or (lead.hit and lead.shields >= (2 if difficulty == 0 else 1)),
		"x": point.x, "z": point.z, "height": point.y,
		"mode": m.mode, "delta": delta, "press": delta - IDEAL,
		"now": absf(delta - IDEAL) < 0.075,
		"duration": float(low_mark.t) / float(leg.rate),
		"side": side, "both": both,
		"at": at, "base": base,
		"floor": leg.path.end.p,
		"over": over and over_in > OVER_LAST_CALL, "overTime": over_in, "lowTime": _until(low_mark),
		"jump": can_jump, "airTime": high_in, "takeoff": takeoff,
		"launch": can_jump and high_in <= 0.474 and high_in >= 0.221 and lead.lock <= clock \
			and takeoff.distance_to(lead.spot()) < 0.75,
	}
