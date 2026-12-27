extends Node
## Court One. Listener on player zero, looking toward positive court z.
## Game sound and movie sound use the same timestamped one-shots and the
## same stereo law. The park is the only loop. No song or score jingles.
const Body = preload("res://play/body.gd")
const FIELD = preload("res://foley/park.ogg")
const PARK_DB := -18.0
const BANK := {
	"smash": preload("res://foley/smash.wav"),
	"smash_far": preload("res://foley/smash_far.wav"),
	"drive": preload("res://foley/drive.wav"),
	"drive_far": preload("res://foley/drive_far.wav"),
	"touch": preload("res://foley/touch.wav"),
	"touch_far": preload("res://foley/touch_far.wav"),
	"edge": preload("res://foley/edge.wav"),
	"edge_far": preload("res://foley/edge_far.wav"),
	"step": preload("res://foley/step.wav"),
	"land": preload("res://foley/land.wav"),
	"brake": preload("res://foley/brake.wav"),
	"push": preload("res://foley/push.wav"),
	"floor": preload("res://foley/floor.wav"),
	"net": preload("res://foley/net.wav"),
	"slide": preload("res://foley/slide.wav"),
	"swish": preload("res://foley/swish.wav"),
	"brush": preload("res://foley/brush.wav"),
	"skirt": preload("res://foley/skirt.wav"),
	"ui": preload("res://foley/ui.wav")
}
const POSITION_STEP := 0.16
const VOICES := 16

class Stride:
	var count: int
	var peak := Vector2.ZERO
	var cut := false
	var air := false
	var last := -1.0
	var landed := -1.0
	var squeak := -1.0
	var sweep := -1.0
	var slide := -1.0

var _park: AudioStreamPlayer
var _voices: Array[AudioStreamPlayer] = []
var _pan_buses := {}
var _cursor := 0
var _strides := {}
var _listener := Vector3.ZERO
var _previous := -1.0
var _serial := -1
var _pass := -1
var _near_step := -1.0
var _paused := false
var _muted := false
var _capture := false
var _marks: Array[Dictionary] = []


func _ready() -> void:
	_park = AudioStreamPlayer.new()
	_park.stream = FIELD
	_park.volume_db = PARK_DB
	add_child(_park)
	# The ambience loops while going from the menu to the next point.
	_sync_park()


func _sync_park() -> void:
	if not _park:
		return
	if _capture:
		_park.stop()
		return
	if not _park.playing and not _park.stream_paused:
		_park.play()
	_park.stream_paused = _paused or _muted


func _init_channels() -> void:
	# Stereo effects on the six side buses keep the sound independent
	# of viewport size, camera position, and any 2D menu transforms.
	_pan_buses[0] = &"Master"
	for index in [-3, -2, -1, 1, 2, 3]:
		var label := StringName("court_%d_%d" % [get_instance_id(), index])
		AudioServer.add_bus()
		var bus := AudioServer.bus_count - 1
		AudioServer.set_bus_name(bus, label)
		var pan := AudioEffectPanner.new()
		pan.pan = index * POSITION_STEP
		AudioServer.add_bus_effect(bus, pan)
		_pan_buses[index] = label
	for i in VOICES:
		var player := AudioStreamPlayer.new()
		add_child(player)
		_voices.append(player)


func _exit_tree() -> void:
	for voice in _voices:
		voice.stop()
		voice.stream = null
		voice.bus = &"Master"
		voice.queue_free()
	_voices.clear()
	for channel in _pan_buses:
		if channel == 0:
			continue
		var index := AudioServer.get_bus_index(_pan_buses[channel])
		if index > 0:
			AudioServer.remove_bus(index)
	_pan_buses.clear()
	if _park:
		_park.stop()
		_park.stream = null


func _stop() -> void:
	for player in _voices:
		player.stop()


func reset() -> void:
	_previous = -1.0
	_serial = -1
	_pass = -1
	_near_step = -1.0
	_strides.clear()
	_stop()


func set_capture(enabled: bool) -> void:
	_capture = enabled
	_marks.clear()
	_stop()
	_sync_park()
	if _capture and (_muted or _paused):
		_record_state()


func set_muted(mute: bool) -> void:
	if _muted == mute:
		return
	_muted = mute
	if mute:
		_stop()
	_sync_park()
	_record_state()


func set_paused(value: bool) -> void:
	if value == _paused:
		return
	_paused = value
	if _paused:
		_stop()
	_sync_park()
	_record_state()


func _record_state() -> void:
	if _capture:
		_marks.append({"type":"state", "park": not (_paused or _muted), "offset":0.0})


## The movie driver calls this once at the end of each output frame.
## Time is wall time, not the game's slowed or paused simulation clock.
func get_marks(seconds: float = -1.0) -> Array[Dictionary]:
	var t := _previous if seconds < 0.0 else seconds
	var out := _marks
	_marks = []
	for mark in out:
		mark.seconds = maxf(0.0, t + mark.offset)
		mark.erase("offset")
	return out


func _sound(key: String, kind: String, id: int, spot: Vector3, db: float, pitch: float, offset := 0.0) -> void:
	if _muted or (_paused and kind != "ui"):
		return
	var relative := spot - _listener
	var distance := relative.length()
	var pan := relative.x / maxf(0.94, distance) * 0.63
	var channel := clampi(roundi(pan / POSITION_STEP), -3, 3)
	var stereo := channel * POSITION_STEP
	# Panner outputs 1-pan, 1+pan. Preserve power across the centre.
	var gain := linear_to_db(1.0 / sqrt(1.0 + stereo * stereo))
	var loss := minf(13.5, 1.08*maxf(distance-1.28, 0.0))
	var level := minf(-2.6, db - loss) + gain
	if _capture:
		_marks.append({"key":key, "type":kind, "player":id, "stereo":stereo,
			"distance":distance, "db":level, "pitch":pitch, "offset":offset})
		return
	if not is_inside_tree():
		return
	if _voices.is_empty():
		_init_channels()
	var voice := _voices[_cursor]
	_cursor = (_cursor + 1) % _voices.size()
	voice.bus = _pan_buses[channel]
	voice.stream = BANK[key]
	voice.pitch_scale = pitch
	voice.volume_db = level
	voice.play()


func ui() -> void:
	_sound("ui","ui",-1,_listener,-15.0,1.0)

func coach() -> void:
	# This cue is only heard in the optional introduction to mouse release.
	_sound("ui","coach",-1,_listener,-16.0,1.23)


func _point(p: Dictionary, height: float) -> Vector3:
	return Vector3(p.x,height+p.y,p.z)


func _action(event: Dictionary, now: float) -> void:
	var id: int = event.get("player", -1)
	var spot: Vector3 = event.get("where", _listener)
	var t := clampf(float(event.get("t", now))-now, -0.031, 0.0)
	var variation := sin(1.711*float(event.get("id", 1))) * 0.033
	match event.type:
		"hit":
			var speed: float = event.speed / 3.6 # km/h to metres per second
			var effort := clampf((speed - 8.0) / 34.0, 0.0, 1.0)
			var quality: float = event.quality
			var weak := bool(event.wrong) or bool(event.hold) or quality < 0.25
			var key := "drive"
			var db := -7.6 + 4.7*effort + (quality-1.0)*2.1
			if weak:
				key = "edge"
				db -= 3.6
			elif event.kind == "smash":
				key = "smash"
			elif event.kind in ["net","drop","serve"] or speed < 14.5:
				key = "touch"
				db -= 1.5
			var pitch := 0.957 + 0.079*effort + variation
			if spot.distance_to(_listener) > 3.8:
				key += "_far"
				pitch *= 0.976
			_sound(key, "hit", id, spot, db, pitch, t)
		"jump":
			_sound("push", "jump", id, spot,-14.5,1.08+variation,t)
		"point":
			var at_net: bool = event.reason == "net"
			_sound("net" if at_net else "floor","point",id,spot,-13.4,1.02+variation,t)
		"bump":
			_sound("slide","bump",id,spot,-14.0,0.92+variation,t)


func _swing(p: Dictionary, state: Stride, now: float) -> void:
	if not p.act:
		return
	var a: Dictionary = p.act
	if a.kind not in ["swing","serve","miss","dive"]:
		return
	var age: float = now-a.at
	var side: float = a.side * p.f
	var hand := _point(p,1.39) + Vector3(side*0.62,0,p.f*0.35)
	# There can be 35–380 ms between commitment and contact. Trigger the
	# air sound off the actual racket pass, not the button-down event.
	if a.start != state.sweep and age >= -0.082 and age < 0.022:
		state.sweep = a.start
		var soft: bool = a.style in ["net","drop","serve","save"] or a.get("compact", false)
		var force: float = clampf(a.quality + (0.23 if a.style=="smash" else 0.0),0.0,1.0)
		if a.kind=="miss":
			force = 0.73
		var db := (-22.0 if soft else -18.6) + force*4.3 - (2.7 if p.id!=0 else 0.0)
		var rate := 0.93 + 0.17*force + 0.047*sin(a.start*21.53)
		var spot: Vector3 = hand.lerp(a.get("tip",hand),0.45)
		_sound("brush" if soft else "swish", "miss" if a.kind=="miss" else "swish",
			p.id, spot, db, rate, clampf(-.082-age,-.016,0.0))
	if a.kind == "dive" and state.slide != a.start and age > .082:
		state.slide = a.start
		_sound("slide","dive",p.id,_point(p,.29),-13.0,.97+side*.024)


func _foot(p: Dictionary, state: Stride, now: float, play: bool) -> void:
	var delta: int = p.plants - state.count
	state.count = p.plants
	var velocity := Vector2(p.vx,p.vz)
	var jump: float = now-p.jumpAt
	if jump >= 0.0 and jump < Body.HOP_TIME:
		state.air = true
		state.peak = Vector2.ZERO
		state.cut = false
		return
	var peak := state.peak.length_squared()
	if peak > 7.84 and velocity.dot(state.peak) < 0.64*peak:
		state.cut = true
	if velocity.length_squared() > peak:
		state.peak = velocity
	if delta <= 0:
		return
	var speed := state.peak.length()
	var cutting := state.cut
	state.peak = velocity
	state.cut = false
	var own: bool = p.id == 0
	var foot := 0 if p.feet[0].y < p.feet[1].y else 1
	var sole: Vector3 = p.feet[foot]
	var spot := Vector3(p.x + sole.x*p.f,0.0,p.z - sole.z*p.f)
	var key := "step"
	var intensity := clampf((speed-1.10)*.25,0.0,1.0)
	var db := -22.6 + 5.9*intensity
	if state.air:
		state.air = false
		state.landed = now
		key = "land"
		db = -12.2
	elif now-state.landed < .112:
		if not own:
			return
		db = -22.6
	elif not play or now-state.last < (.088 if own else .128):
		return
	elif not own and (not p.lead or now-_near_step < .051):
		return
	elif cutting and now-state.squeak > .25:
		key = "brake"
		state.squeak = now
		db = -16.9
	elif speed < (1.09 if own else 2.47):
		# Quiet double plant at the split step, only from our own feet.
		if not own or delta < 2:
			return
		db = -25.5
	if key == "step":
		if now - state.last < .132:
			db -= 6.1
		if p.act and absf(p.act.at-now) < .075:
			db -= 3.5
		db += 1.4*sin(p.plants*3.56)
	var rate := .907 + foot*.092 + .061*intensity + .077*sin(p.plants*2.51)
	_sound(key, "step" if key!="land" else "land", p.id, spot, db if own else db-4.0, rate)
	state.last = now
	_near_step = now


func render(frame: Dictionary, new_events: Array) -> void:
	if frame.is_empty() or frame.players.is_empty():
		return
	var now: float = frame.clock
	if now < _previous-.001:
		reset()
	var players: Array = frame.players
	_listener = _point(players[0], 1.64)
	for event in new_events:
		var n: int = event.get("id",_serial+1)
		if n <= _serial:
			continue
		_serial = n
		_action(event,now)
	if now <= _previous+.00001:
		return
	var skip := _previous >= 0.0 and now-_previous > .139
	_previous = now
	var play: bool = frame.phase == "play"
	for p in players:
		if skip or not _strides.has(p.id):
			var initial := Stride.new()
			initial.count = p.plants
			_strides[p.id] = initial
		var state: Stride = _strides[p.id]
		_swing(p, state, now)
		_foot(p,state,now,play)
	if play and frame.legId != _pass and frame.last and frame.last.team == 1:
		var ball: Dictionary = frame.ball
		var distance: float = ball.p.distance_to(_listener)
		var speed: float = ball.v.length()
		if distance < 2.25 and speed > 6.6 and ball.v.z < 0.0:
			_pass = frame.legId
			_sound("skirt", "air", frame.last.player, ball.p, -24.0 + minf(5.0,speed*.19),
				clampf(.93+speed*.009, 1.,1.23))
