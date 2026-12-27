extends RefCounted
## Only input and status cross this bridge. The court, rackets, shuttle,
## contacts and opponents are all simulated by the same match as the PC.
const Round=preload("res://play/round.gd")
const PhoneHUD=preload("res://web/hud.gd")
const SHORT_FLIGHT:=1.46
var _target:WeakRef
var _callback
var _last:=[]
var _pad_start:=Vector2.ZERO
var _finger:=-1
var _way:=Vector2i.ZERO
var _hint_at:=-1.
var _brake_time:=0.
var _latched_lead:=0.
var _coach:=""
var _last_draw:=-1.
var _previous_interval:=0.
var _stick_delay:=0.
var _step_leg:=-1
var _seen_way:=-1
var _seen_at:=0.
var _followed:=false
var _confirmed:=false

func bind(app):
	_target=weakref(app)
	_callback=JavaScriptBridge.create_callback(_event)
	app._browser.courtInput=_callback
	app.hud.portrait=app._browser.courtPortrait==true

func _interrupt(app,pause:bool):
	_finger=-1
	_step_leg=-1
	_forget_step()
	_observe_draw(-1.)
	_way=Vector2i.ZERO
	_hint_at=-1.
	_brake_time=0.
	_latched_lead=0.
	_coach=""
	_last=[]
	if app._touch:app._touch.clear()
	app.hud.clicked=""
	app._dragging=false
	app.hud.queue_redraw()
	if pause:
		if app.state=="live":app.do("pause")
		elif app.state=="demo":app._pause_demo(true)
		elif app.state=="review":app.transport.playing=false

func _event(args:Array):
	var app=_target.get_ref()
	if not app or args.is_empty():return
	var id:String=str(args[0])
	if id=="viewport":
		if app._touch:app._fit_web()
		return
	if id=="layout":
		var portrait:bool=args[1]==true
		if app.hud.portrait!=portrait:
			app.hud.portrait=portrait
			_interrupt(app,portrait)
			if not portrait and app._adaptive:app._adaptive.refresh()
		return
	if id=="hidden":
		_interrupt(app,true)
		return
	if id=="setPoints" and app.state=="home" and args.size()==2:
		var value:String=str(args[1])
		if value.is_valid_int() and value.length()<=2 and value.to_int() in range(1,100):
			app._set_points(value.to_int())
		return
	if not app._touch or app.hud.portrait:return
	var direct:bool=app.state=="live" and not app.game.automatic
	var buttons:bool=direct or not app.hud.touch_assist
	if id in ["start","steer","stop"]:
		if direct and args.size() in [4,5,6]:
			var age:=float(args[4]) if args.size()>=5 else -1.
			var sample:=-1
			if age>=0. and is_finite(age):
				sample=Time.get_ticks_usec()-roundi(minf(age,120.)*1000.)
			var cancelled:bool=args.size()==6 and args[5]==true
			app._touch.move_stick(int(args[1]),id,Vector2(float(args[2]),float(args[3])),sample,cancelled)
		return
	if id in ["down","move","up","cancel"]:
		if app.state!="live" or not buttons or args.size() not in [5,6]:return
		var button:=int(args[4])
		if button not in [-1,1]:return
		var index:int=int(args[1])+1000
		var point:=Vector2(float(args[2]),float(args[3]))
		if id=="down":
			if _finger!=-1:return
			_finger=index
			_pad_start=point
		if index!=_finger:return
		var event
		if id=="move":
			event=InputEventScreenDrag.new()
		else:
			event=InputEventScreenTouch.new()
			event.pressed=id=="down"
			event.canceled=id=="cancel"
			if not event.pressed:_finger=-1
		event.index=index
		# Suppress thumb jitter without clipping a deliberate course reversal.
		# Keep the full horizontal course at 56 CSS px, independent of DPR.
		var drag:=point-_pad_start
		drag.x*=smoothstep(6.,13.,absf(drag.x))
		drag.y*=smoothstep(6.,13.,absf(drag.y))
		event.position=Vector2(1200,780)+drag*Vector2(3.1,2.2)
		var elapsed:=float(args[5])*.001 if id=="up" and args.size()==6 else -1.
		app._touch.handle(app,event,true,button,elapsed)
		if id=="down" and app._touch.stroke!=index:_end_stroke(app)
		return
	if id=="jump" and app.state=="live" and buttons:
		if app.hud.jump_visible():app.game.hop()
		return

func _end_stroke(app):
	if _finger<0:return
	var pointer:=_finger-1000
	_finger=-1
	if app._browser and app._browser.courtReleased!=null:
		app._browser.courtReleased(pointer)

# An eight-way cue on the same court axes as the stick. A queued tap
# still leaves the left thumb free. Never steer or read the landing.
func footwork(f:Dictionary,shown:bool)->int:
	if not shown or f.phase!="play" or f.receiver!=0 or f.cue==null or f.cue.player!=0 or f.players[0].act:
		_way=Vector2i.ZERO
		_hint_at=-1.
		_brake_time=0.
		_latched_lead=0.
		return -1
	var level:=Round.pace_index(f.eye.level)
	var wait:=.15 if level==0 else .30
	# A late first draw can leave little time even on a long flight.
	var late:bool=_hint_at<0. and _brake_time==0. and f.cue.press<.55
	var quick:bool=late or f.cue.get("duration",2.)<.97
	# A drive, or a short reply when the beginner is still at the
	# back, needs a first step as soon as it leaves the strings.
	var p:Dictionary=f.players[0]
	if level==0 and not quick and f.cue.get("duration",2.)<SHORT_FLIGHT:
		quick=Round.step_gap(Vector3(f.cue.x,0.,f.cue.z),Vector2(p.x,p.z)).length()>3.1
	if quick:wait=0.
	var appear:=.155 if quick and _hint_at<0. else .55
	var grace:=.135 if quick else .30
	# If the player has not started, keep showing where the stick goes.
	# A runner who did start still needs the earlier braking prompt.
	if _brake_time==0. and _hint_at>=0.:grace=.030
	if level==2 or f.clock-f.since<wait or f.cue.press<(appear if _way==Vector2i.ZERO else grace):
		_way=Vector2i.ZERO
		return -1
	var dx:float=f.cue.x-p.x
	var dz:float=f.cue.z-p.z
	var vx:float=p.get("vx",0.)
	var vz:float=p.get("vz",0.)
	# Use the response to THIS arrow as a rough allowance for letting
	# go, plus a short coast after release. A player already running
	# when the arrow appeared has no measurable start response.
	if vx*vx+vz*vz>.25 and _brake_time==0.:
		_brake_time=.18 if _hint_at<0. else clampf(f.clock-_hint_at+.03,.105,.295)
	# Drop each axis before the runner crosses the comfortable stance.
	# Only count speed towards the cue. Don't reverse the arrow merely
	# because a runner might overshoot.
	var side:=1 if dx>0. else -1
	var reach:=maxf(.65 if side==_way.x else .85,.44+maxf(0.,vx*side)*_brake_time)
	var front:=maxf(1. if _way.y==1 else 1.15,.70+maxf(0.,vz)*_brake_time)
	var back:=minf(.58 if _way.y==-1 else .45,.70+minf(0.,vz)*_brake_time)
	_way.x=side if absf(dx)>reach else 0
	if dz>front:_way.y=1
	elif dz<back:_way.y=-1
	else:_way.y=0
	# Each axis alone can look close enough while the combined distance
	# still costs a step. Start only in the overlap of the two hold zones,
	# so the next sample can keep this arrow until the player responds.
	if level==0 and _way==Vector2i.ZERO and _hint_at<0. and _brake_time==0.:
		if absf(dx)>.65 and (dz>1. or dz<.58):
			var gap:=Round.step_gap(Vector3(f.cue.x,0.,f.cue.z),Vector2(p.x,p.z))
			if gap.length_squared()>.47*.47:
				_way=Vector2i(side,1 if dz>1. else -1)
	if _way==Vector2i.ZERO:return -1
	if _hint_at<0.:_hint_at=f.clock
	return posmod(roundi(atan2(_way.x,_way.y)*4./PI),8)

# A centred touchdown still needs a move event. Count game time between
# displayed samples, not wall time spent compiling a shader or in a menu.
# Require two longer intervals so one dropped frame cannot advance a cue.
func _observe_draw(clock:float):
	if clock<0. or _last_draw<0. or clock<_last_draw:
		_previous_interval=0.
		_stick_delay=0.
	elif clock>_last_draw:
		var interval:=clock-_last_draw
		var sustained:=minf(interval,_previous_interval)
		_stick_delay=clampf(1.8*(sustained-4.*Round.STEP),0.,.15)
		_previous_interval=interval
	_last_draw=clock

func _forget_step():
	_seen_way=-1
	_followed=false
	_confirmed=false

# Remember a direction the player actually saw, never the landing point.
# Keep it across a whiff, but drop it at a stop prompt or change of turn.
func _recall(f:Dictionary,enabled:bool,way:int,feet:String,offset:Vector2,stick:Vector2)->String:
	if not enabled or f.legId!=_step_leg:
		_forget_step()
		_step_leg=f.legId if enabled else -1
	if not enabled:return ""
	if f.phase in ["point","end"]:
		if not _confirmed:return ""
		var direction:String=["앞쪽","오른쪽 앞","오른쪽","오른쪽 뒤","뒤쪽","왼쪽 뒤","왼쪽","왼쪽 앞"][_seen_way]
		return "방금 "+direction+(" · 한 발 더" if _followed else " · 스틱 이동")
	if f.phase!="play" or f.receiver!=0 or (f.cue!=null and f.cue.player!=0):
		_forget_step()
		return ""
	if feet.is_empty() or f.players[0].act:return ""
	if feet in ["손 떼기","멈춤","준비"] or offset.length_squared()<100.:
		_forget_step()
		return ""
	if way>=0 and way!=_seen_way:
		_forget_step()
		_seen_way=way
		_seen_at=f.clock
	if _seen_way<0:return ""
	var axis:=Vector2(sin(_seen_way*PI/4.),cos(_seen_way*PI/4.))
	if axis.dot(offset.normalized())<.87:
		_forget_step()
		return ""
	if stick.dot(axis)>.32:_followed=true
	if way>=0 and f.clock-_seen_at>=.075:_confirmed=true
	return ""

func sync(app):
	var hud=app.hud
	hud.step_way=-1
	hud.missed_step=""
	hud.booked=false
	hud.tap_lead=Round.TAP_SIGNAL
	var page:String=app.state
	if page!="live":_finger=-1
	elif _finger>=0 and app._touch.stroke!=_finger:_end_stroke(app)
	var f:Dictionary=hud.frame
	_observe_draw(f.get("clock",-1.) if page=="live" and not hud.portrait else -1.)
	if f.is_empty():return
	var e:Dictionary=f.eye
	var active:="wait"
	var jump:=false
	var direct:bool=app._touch!=null and page=="live" and not app.game.automatic
	var grip:=0
	var buttons:bool=direct or (app._touch!=null and page=="live" and not hud.touch_assist)
	if buttons:
		jump=hud.jump_visible()
		if e.pending:active="serve"
		elif f.phase=="play" and f.receiver==0 and f.cue!=null and f.cue.player==0:
			if e.held or not hud.touch_assist or app._touch.can_tap(f):
				active="aim" if e.held else "ready"
				grip=e.side if e.held else (0 if f.cue.both or not hud.options.hints else f.cue.side)
			else:jump=false
	var way:=footwork(f,direct and active in ["ready","aim"] and hud.options.hints and not hud.portrait)
	# Use the very same stance as the last step, never the floor impact.
	# The two small integer coordinates keep the browser bridge quiet.
	var dx:=0
	var dy:=0
	var feet:=""
	var call:=""
	var assisted:bool=direct and active in ["ready","aim"] and hud.options.hints and not hud.portrait and hud.touch_assist
	if assisted and Round.pace_index(e.level)!=2:
		var p:Dictionary=f.players[0]
		var gap:=Round.step_gap(Vector3(f.cue.x,0.,f.cue.z),Vector2(p.x,p.z))
		var distance:=gap.length()
		# Keep the footprint visible even after the directional prompt
		# ends. In the last frames show distance, not another turn.
		if way>=0 or _hint_at>=0. or distance<.36 or f.clock-f.since>=.12:
			var offset:=gap.limit_length(2.)*13.
			dx=roundi(offset.x)
			dy=roundi(-offset.y)
			if distance<.35:
				feet="멈춤" if app._touch.mover>=0 else "준비"
				way=-1
			elif way>=0:
				feet=["앞으로","오른쪽 앞","오른쪽","오른쪽 뒤","뒤로","왼쪽 뒤","왼쪽","왼쪽 앞"][way]
			elif app._touch.mover>=0 and _hint_at>=0. and distance<=1.05:
				feet="손 떼기"
			elif distance<=.53:
				feet="준비"
			else:
				feet="목표 위치"
		# Keep the same countdown when a prompt becomes a reservation.
		if _latched_lead>0.:hud.tap_lead=_latched_lead
		if active=="ready":
			grip=PhoneHUD.grip_hint(f)
			if _latched_lead==0.:
				var beginner:=Round.pace_index(e.level)==0
				if way>=0 and _brake_time==0.:
					# A long approach may require both thumbs to start together.
					var run:=.46
					if beginner:
						var far:=3.15 if f.cue.get("duration",2.)<SHORT_FLIGHT else 3.60
						run+=.34*smoothstep(far,5.2,distance)
					hud.tap_lead+=clampf((distance-.38)/3.5,0.,run)
					if beginner:hud.tap_lead+=_stick_delay*smoothstep(.76,1.42,distance)
				elif beginner and way<0 and _hint_at>=0. and _brake_time>0. and distance<=1.05:
					# After following an arrow into the braking zone, allow
					# time to switch attention to the other thumb.
					hud.tap_lead+=.12+_stick_delay
				if hud.tap_lead>Round.TAP_SIGNAL and f.cue.press<=hud.tap_lead:
					_latched_lead=hud.tap_lead
			call="지금 탭" if f.cue.press<=hud.tap_lead else "준비"
		elif app._touch.pending and app._touch.stroke<0:
			call="예약"
		# Use the very same arrow for the left thumb and the court.
		# A queued tap leaves movement available until the swing starts.
		if active=="ready" or call=="예약":hud.step_way=way
		hud.booked=call=="예약"
	var remember:bool=direct and hud.touch_assist and hud.options.hints and not hud.portrait \
			and not e.practice and Round.pace_index(e.level)<2
	hud.missed_step=_recall(f,remember,way,feet,Vector2(dx,-dy),app._touch.stick if remember else Vector2.ZERO)
	if assisted and (way>=0 or not feet.is_empty()) and hud.touch_width>0.:
		_coach=PhoneHUD.coach_visibility(hud,_coach)
	else:_coach=""
	var summary=[page,hud.points,app.settings.level,direct,buttons,active,grip,jump,way,feet,dx,dy,call,_coach]
	if summary!=_last and app._browser.courtPanel!=null:
		_last=summary
		app._browser.courtPanel(page,hud.points,app.settings.level,direct,buttons,active,grip,jump,way,feet,dx,dy,call,_coach)
