extends RefCounted
## A tap owns one incoming shuttle. Releasing the finger freezes the drag,
## while the swing still uses the ordinary 120 Hz press/drag/release path.
const Round=preload("res://play/round.gd")
const LAST_PRESS:=-.066
var stroke := -1
var menu := -1
var pending := false
var active_side := 0
var prior := Vector2.ZERO
var sensitivity := .72
var stick := Vector2.ZERO
var mover := -1
var _steering: Array = []
var _sampled := Vector2.ZERO
var _frame_end := -1
var _since := 0
var _factor := .72
var _game
var _leg := -1
var _grip := 0
var _serving := false
var _wait_low := false
var _halt_step := false

func clear():
	mover = -1
	stick = Vector2.ZERO
	_halt_step = true
	_steering.clear()
	_frame_end = -1
	_cancel_stroke()

func _cancel_stroke():
	if _game != null and _game.held:
		_game.cancel_input()
	_game = null
	stroke = -1
	menu = -1
	pending = false
	active_side = 0
	_leg = -1
	_wait_low = false

func move_stick(index:int,action:String,axis:Vector2,sample:=-1,cancelled:=false):
	if action=="start" and mover<0:
		mover=index
		# A quick centre tap can start and end between simulation ticks.
		if axis.length()<=.12:_halt_step=true
	if index!=mover:return
	var previous:=stick
	if action=="stop":
		stick=Vector2.ZERO
		mover=-1
		if cancelled:
			_halt_step=true
			sample=-1
	else:
		stick=axis.normalized()*clampf((axis.length()-.12)/.88,0.,1.)
	if sample<0:
		_steering.clear()
		_frame_end=-1
		return
	if previous==stick:return
	if _steering.is_empty():
		_sampled=previous
	else:
		sample=maxi(sample,_steering.back()[0])
	if _steering.size()>=32:_sampled=_steering.pop_front()[1]
	_steering.append([sample,stick])

# Use only directions already received. Split a slow frame across its
# pending physics ticks, always applying the latest sample on its last tick.
func _steer_tick(remaining:float,step:float)->Vector2:
	if remaining<step-.0000001:
		_steering.clear()
		_frame_end=-1
		return stick
	if _frame_end<0:_frame_end=Time.get_ticks_usec()
	var cutoff:=_frame_end-roundi(remaining*1000000.)
	while not _steering.is_empty() and _steering[0][0]<=cutoff:
		_sampled=_steering.pop_front()[1]
	if _steering.is_empty():_frame_end=-1
	return _sampled

func _incoming(f:Dictionary)->bool:
	return f.phase == "play" and f.receiver == 0 and f.cue != null and f.cue.player == 0

# The timing helper already owns this incoming shuttle after the first
# press. Use the same gate for the next touch and for button feedback.
func can_tap(f:Dictionary)->bool:
	if not _incoming(f) or f.legId==_leg:return false
	if f.cue.press>=LAST_PRESS:return true
	# A first tap can arrive between the last overhead release and the
	# switch to a low return. Keep one booking through that short gap.
	if f.cue.get("mode","")!="over" or f.eye.auto or f.eye.practice:return false
	return Round.pace_index(f.eye.level)<2 and f.cue.lowTime>=.012 and f.cue.lowTime<=Round.TAP_SIGNAL

func _begin(app,index:int,pos:Vector2,dom:bool,button:=0):
	var f:Dictionary = app.frame
	if _game != null or app.game.held:return
	_serving = f.phase == "serve" and f.eye.pending
	if not _serving and not _incoming(f):return
	var assist:bool = app.hud.touch_assist and not _serving
	if assist and not can_tap(f):return
	_grip = button if button!=0 else (f.cue.side if assist else (-1 if pos.x < 800. else 1))
	app.game.press(_grip,true)
	if not app.game.held:return
	_game = app.game
	_since = Time.get_ticks_usec()
	_factor = .72 if dom else sensitivity
	_leg = f.legId
	pending = assist
	_wait_low = assist and f.cue.press<LAST_PRESS
	active_side = -1 if _serving else _grip
	stroke = index
	prior = pos

func _measure(elapsed:float=-1.):
	# A slow draw can deliver down and up in the same tick. The browser
	# timestamps give the duration of the gesture before dispatch delays.
	if stroke<0:return
	if elapsed>=0. and is_finite(elapsed):
		_game.measure_finger(elapsed)
	elif OS.has_feature("web"):
		_game.measure_finger((Time.get_ticks_usec()-_since)*.000001)

func _release():
	_game.release(_grip)
	_game = null
	active_side = 0
	pending = false
	_wait_low = false
	stroke = -1

func step(app):
	# Cancelling a queued stroke at a doubles handoff clears game input.
	# Submit the independent movement sample after that cancellation.
	_step_stroke(app)
	if not app.game.automatic and app.state=="live":
		var axis:=stick if _steering.is_empty() else _steer_tick(app._carry,app.game.STEP)
		# A deliberate re-touch at centre or loss of capture must stop
		# the remaining stride, even when the right thumb has a booking.
		app.game.steer(axis,app.hud.touch_assist,_halt_step or (mover>=0 and axis.is_zero_approx()))
		_halt_step=false

func _step_stroke(app):
	if _game == null:return
	var f:Dictionary = app.frame
	if app.state != "live" or app.game != _game or not _game.held or f.legId != _leg:
		_cancel_stroke()
		return
	_measure()
	if _serving:
		if not f.eye.pending:_cancel_stroke()
		return
	if not _incoming(f):
		_cancel_stroke()
		return
	if _wait_low and f.cue.mode=="over":return
	# Keep the button that owns release. Only auto footwork taking the
	# visible shuttle fully across the chest can change a queued grip.
	# The drag controls the outgoing course, never the grip.
	if pending and _game.automatic and not f.cue.both and active_side!=f.cue.side:
		active_side=f.cue.side
		_game.side=active_side
	# cue.press already includes the charge-dependent racket travel time.
	# The decision is consumed by the next fixed tick, not the next render.
	if pending and f.cue.press <= .010:
		_release()

func handle(app, event:InputEvent,dom:=false,button:=0,elapsed:float=-1.):
	if event is InputEventScreenDrag:
		if event.index == stroke and app.state == "live" and _game != null:
			_game.drag((event.position - prior) * _factor)
			prior = event.position
		elif event.index == menu and app.state == "review" and app._dragging:
			app._seek(event.position.x)
		return
	if not event is InputEventScreenTouch:return
	var pos:Vector2 = event.position
	if not event.pressed:
		if event.index == stroke and _game != null:
			if event.canceled or app.state != "live" or app.game != _game:
				_cancel_stroke()
			else:
				_measure(elapsed)
				_game.drag((pos-prior)*_factor)
				stroke = -1
				if pending:_game.lift_finger()
				else:_release()
		if event.index == menu:
			menu = -1
			app._dragging = false
			app.hud.clicked = ""
			app.hud.queue_redraw()
		return
	var gutter:float=app.hud.edge if app.state=="live" else 0.
	var extra:float=app.hud.vertical_edge if app.state=="live" else 0.
	if not Rect2(-gutter,-extra,1600.+2.*gutter,900.+2.*extra).has_point(pos):return
	if app.state == "demo":
		if pos.y <= 155. and pos.x < 240.:app.do("exit")
		elif pos.y >= 740.:app._take_over()
		else:app._pause_demo(not app.demo_pause)
	elif app.state == "live":
		if pos.y < 147. and absf(pos.x - 800.) < 115.:
			app.do("pause")
		elif app.game.automatic and app.hud.touch_assist and pos.y > 550. and pos.y < 705. and absf(pos.x-1449.-app.hud.edge*.65)<119. and app.hud.jump_visible():
			app.game.hop()
		elif button!=0 or (app.game.automatic and (app.hud.touch_assist or not OS.has_feature("web"))):
			_begin(app,event.index,pos,dom,button)
	elif menu < 0:
		menu = event.index
		var id:String = app.hud.find(pos)
		if id.is_empty():return
		app.hud.clicked = id
		if id == "seek":
			app._dragging = true
			app._seek(pos.x)
		else:app.do(id)
