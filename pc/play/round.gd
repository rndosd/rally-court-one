extends "res://play/game.gd"
## First person PC input. A release is ONE strike. Holding never returns a ball.
## Every command and result is on the fixed 120 Hz clock, independent of rendering.
const SET_LENGTH=10
const DEFAULT_POINTS=7
const TAP_SIGNAL=.44  # Visual cue only. Timing is still resolved at contact.
# These are play presets, not speed measurements from a league or a pro.
const PACE_LEVELS = [12, 46, 85]
const PACE_NAMES = ["입문", "동호인", "상급"]
const TARGET_WIDTH=.75
const SHOT_TYPES=["drive","clear","drive","drop","clear","smash","drive","clear","smash","drop"]
const Defender = preload("res://read/defender.gd")
const Tactics = preload("res://read/tactics.gd")
var reading := false:
	set(value):
		if reading!=value:
			reading=value
			reader.begin()
var reader := Defender.new()
var tactics := Tactics.new()
var prep := Vector2.ZERO
var step_result := {}
# Previous incoming stroke and actual contact, held until the next return
# or the umpire's call. No copy of a trajectory, intent or line call.
var _reception := {}
var _return_bases := {}
var _contact_teams := []
var _pursuit := {}
var _launch := {}
var practice := false
var warmup := false
var automatic := true
var adaptive := true
var level := 46
var held := false
var side := 1
var down_at := -1.
var last_down := -1.
var last_up := -1.
var pull := Vector2.ZERO
var raw := Vector2.ZERO
var prepared := false
var service_pending := false
var first_time := -1.
var strike_time := -1.
var released := false
var held_seconds := 0.
var gesture := Vector2.ZERO
# A queued touch may wait for the contact tick after the finger has lifted.
# Freeze its power on finger-up. The ordinary PC mouse/pilot timing is unchanged.
var touch_stroke := false
var _finger_seconds := -1.
const TOUCH_DEADZONE := .31
const TOUCH_SMASH := .40
const OVERHEAD_HEIGHT := 1.675
const MAX_SWING_TIME := .209
var last_speed := 0
var note := ""
var stamp := -10.
var contact_log:Array=[]
var tries := 0
var successes := 0
var won_mask := 0
var targeting := false
var target_side := 0
var landed_mask := 0
var placements := 0
var run := 0
var best_run := 0
var feed_kind := ""
var feed_face := 1
var feed_lane := 1.
var coaching:Dictionary={}
var card:Dictionary={}
var firstround := 0
var practice_seed:=0
var _start_jump := false
var _buttons:Dictionary={}
var _touch_help:=false
var _step_leg:=-1
var _step_axis:=Vector2.ZERO
var _step_since:=0.
var _step_at:=0.
var _extra_step:=0.
var _manual_x := 0.
var _manual_z := 0.
var _real:=0.
var _hit_real:=-1.
var _order:Array=[]
var _toss_origin=Vector3.ZERO
var _last_error:=""
var _missed_grip:=0

static func pace_index(value:int)->int:
	return 0 if value<30 else (1 if value<=76 else 2)

static func pace_name(value:int)->String:
	return PACE_NAMES[pace_index(value)]

static func match_points(value:Variant)->int:
	if value is int and value>=1 and value<=99:return value
	return DEFAULT_POINTS

func _init(opts:Dictionary={}) -> void:
	practice=opts.get("practice",false)
	warmup=practice and bool(opts.get("warmup",false))
	targeting=practice and not warmup and bool(opts.get("targeting",false))
	adaptive=opts.get("adaptive",true)
	automatic=opts.get("auto",true)
	level=clampi(int(opts.get("level",46)),0,100)
	if warmup:
		level=12
		automatic=true
		adaptive=false
	practice_seed=int(opts.get("seed",637))
	firstround=int(opts.get("index",0))
	server=1 if practice else 0
	var count=1 if practice else int(opts.get("size",1))
	var target=SET_LENGTH if practice else match_points(opts.get("points",opts.get("limit",DEFAULT_POINTS)))
	super({"size":count,"humans":[0],"difficulty":1 if level<=76 else 2,
		"mode":"clinic" if practice else "court","seed":practice_seed,
		"limit":target,"assist":true})
	_log("start",{"level":level,"practice":practice})

func _prepare(first:bool)->void:
	_clear_response()
	if practice:
		server=1
		difficulty=1 if level<=76 else 2
	super(first)
	reader.begin()
	step_result = {}
	_reception.clear()
	prep = Vector2.ZERO
	_clear()
	prepared=false
	last_down=-1.
	last_up=-1.
	_start_jump=false
	card={}
	first_time=-1.
	strike_time=-1.
	service_pending=server_id==0 and not practice
	_last_error=""
	_hit_real=-1.
	coaching={}
	if practice:
		var count: int=(tries+firstround)%SET_LENGTH
		if targeting:target_side=-1 if count%2==0 else 1
		if count==0 or _order.is_empty():
			_order=[0,1,2,3,4,5,6,7,8,9]
			# The first exchange is repeatable. Keep a warm-up and shuffle later feeds.
			for i in range(9,1,-1):
				var k=_rng.randi_range(1,i)
				var old=_order[i]
				_order[i]=_order[k]
				_order[k]=old
		var route:int=_order[count]
		if warmup:route=[0,2,4][count]
		feed_kind=SHOT_TYPES[route]
		feed_face=[1,-1,1,1,-1,1,-1,1,1,-1][route]
		var lane:float=[.48,-.68,-.61,.58,.83,.56,.76,-.82,-.68,-.68][route]
		feed_lane=lane*lerpf(.89,1.11,level*.01)
		if (practice_seed&1)==0:feed_lane*=-1.
		if warmup:
			feed_lane=[.45,-.49,.62][count]
			if count==2:target_side=-1
		var high=feed_kind in ["smash","clear","drop"]
		var base_z=4.45 if high else 3.48
		serve_from=Vector3(feed_face*(-.65 if route%2==0 else -1.02),Shots.EXTENDED+.46 if feed_kind=="smash" else (1.94 if high else 1.28),base_z)
		var coach=players[1]
		coach.home=Vector2(serve_from.x+.49*feed_face,base_z+(.45 if feed_kind=="smash" else .576))
		coach.lead=true
		coach.plan={"side":feed_face}
		players[0].home=Vector2(0.,-3.56)
		serve_time=clock+STEP*((179 if first else 141)+_rng.randi_range(0,17))
		if warmup:serve_time=clock+STEP*322
	elif service_pending:
		serve_from=Vector3(players[0].home.x-.145,1.122,players[0].home.y+.674)
		serve_time=clock+60.
	else:
		serve_time=clock+STEP*(180 if first else 159)
	if size==2 and not practice:
		# The local player starts in a rear service stance. The partner is
		# forward on the opposite side, in view, without obstructing the diagonal.
		var p0=players[0]
		var mate=players[1]
		if service_pending:
			p0.home=Vector2(p0.home.x,-4.185)
			mate.home=Vector2(-1.39*signf(p0.home.x),-2.31)
			serve_from=Vector3(p0.home.x-.145,1.122,p0.home.y+.674)
		elif server==1:
			p0.home.y=-4.12
			mate.home.y=-2.68
	if first:
		for p in players:
			p.x=p.home.x
			p.z=p.home.y
			p.feet.reset(p.home*p.f)
	if not service_pending and not (live_match and server==0):
		for waiting:Player in teams[receiver]:
			waiting.feet.anticipate(serve_time)

func _clear():
	touch_stroke=false
	_finger_seconds=-1.
	held=false
	raw=Vector2.ZERO
	pull=Vector2.ZERO
	down_at=-1.
	released=false
	held_seconds=0.
	gesture=Vector2.ZERO
	_buttons.clear()

func cancel_input():
	_step_leg=-1
	_clear()
	_manual_x=0.
	_manual_z=0.
	reset_controls()

func steer(axis:Vector2,touch_help:=false,brake:=false):
	_touch_help=touch_help
	if not touch_help or brake:_step_leg=-1
	var v=axis.limit_length()
	_manual_x=v.x
	_manual_z=v.y

func drag(offset:Vector2):
	if not held:return
	# In a match, reversing a saturated drag must immediately turn the face.
	var edge := Vector2(125,102) if live_match else Vector2(250,210)
	raw=(raw+offset).clamp(-edge,edge)
	pull=Vector2(raw.x/125.,-raw.y/102.).clamp(Vector2(-1,-1),Vector2(1,1))

static func touch_kind(y:float,charge:float,height:float,z:float)->String:
	if y>=TOUCH_DEADZONE:
		return "clear" if height>=OVERHEAD_HEIGHT else "lift"
	if y<=-TOUCH_DEADZONE:
		if height>=OVERHEAD_HEIGHT:
			return "smash" if charge>=TOUCH_SMASH else "drop"
		return "net" if absf(z)<2.23 else "drop"
	return "drive"

static func touch_label(kind:String,height:float,charge:float)->String:
	if kind=="drive" and charge<.3:return "블록"
	if kind=="lift" and charge<.3:return "살짝 넘기기"
	if kind=="clear":return "하이 클리어"
	if kind=="drop" and height<OVERHEAD_HEIGHT:return "짧게"
	return Shots.NAMES.get(kind,kind)

func _press_length()->float:
	if _finger_seconds>=0.:return _finger_seconds
	return clampf(clock-down_at,0.,1.6)

func measure_finger(seconds:float):
	if held and touch_stroke:_finger_seconds=clampf(seconds,0.,1.6)

func lift_finger():
	if held and touch_stroke:_finger_seconds=_press_length()

func press(which:int,touch:=false):
	var p=players[0]
	if held or released or phase in ["point","end"] or clock < p.lock-.048:return
	if phase=="serve" and not service_pending:return
	if phase=="play" and receiver!=0:
		return
	held=true
	touch_stroke=touch
	_finger_seconds=-1.
	down_at=clock
	last_down=clock
	last_up=-1.
	side=-1 if which<0 else 1
	if service_pending:side=-1
	raw=Vector2.ZERO
	pull=Vector2.ZERO
	_buttons[which]=true
	if phase=="play" and receiver==0:
		if first_time<0.:first_time=_real-_hit_real
		_log("prepare",{"player":0,"side":side,"leg":leg_id,"response":first_time})

func release(which:int):
	if not held or not _buttons.has(which):return
	held=false
	_buttons.clear()
	last_up=clock
	held_seconds=_press_length()
	gesture=pull
	if absf(gesture.x)<.095:gesture.x=0.
	if absf(gesture.y)<.13:gesture.y=0.
	if service_pending:
		service_pending=false
		serve_time=clock+roundf(maxf(.268,.78-(clock-since))/STEP)*STEP
		if not live_match:
			for waiting:Player in teams[1]:waiting.feet.anticipate(serve_time)
		return
	if phase=="play" and receiver==0:
		released=true
		strike_time=_real-_hit_real

func hop():
	if phase=="play" and receiver==0 and players[0].lead:
		_step_leg=-1
		players[0].jump=true

## The high and low contacts share a boundary in court time. Releasing
## 50 ms late must have a small positive timing error, not send the sensor
## back in time to the second target as the shuttle passes shoulder height.
func _meet(p:Player)->Dictionary:
	if p.id!=0 or phase!="play" or receiver!=0 or leg.is_empty() or leg.mark.is_empty():
		return super(p)
	if not leg.high.is_empty():
		var time=_until(leg.high)
		if time>-.024 and Body.altitude(p,clock+maxf(.0,time))>.299:
			return {"p":leg.high.p,"delta":time,"mode":"high","over":true}
	if not leg.over.is_empty():
		var delta=_until(leg.over)
		# Pick the closest release window. If it was a late block, give
		# it one low contact rather than correcting to a future overhead.
		var gap=_until(leg.mark)-delta
		var cutoff=clampf(.086-.50*gap,-.064,.017)
		if delta>=cutoff and not p.plan.get("read_low",false):
			return {"p":leg.over.p,"delta":delta,"mode":"over","over":true}
	return _low_meet()

func _guide(p:Player)->Dictionary:
	# Assignment, footsteps, ready pose and choice of grip all use this
	# estimate. Only the shared contact solver adjudicates a real swing.
	if live_match and p.team==1:
		if phase!="play" or receiver!=1 or _pursuit.is_empty():return {}
		return _zone(p,_pursuit)
	return super(p)

func _manual_match(p:Player)->bool:
	return p.id==0 and not automatic

# Contact belongs in front of the eyes. Leave a lane across the chest
# instead of asking the player to switch grips near the end of a run.
static func step_gap(point:Vector3,feet:Vector2)->Vector2:
	var gap:=Vector2(point.x-feet.x,point.z-feet.y-.735)
	gap.x-=clampf(gap.x,-.45,.45)
	return gap

# The stick chooses whether and where to approach. A short, committed
# movement earns just the last step, never a run to the next shuttle.
func _finish_step(p:Player,command:Vector2,dest:Vector2,m:Dictionary,speed:float)->Vector2:
	if not _touch_help or p.id!=0 or pace_index(level)==2:
		return super(p,command,dest,m,speed)
	if not p.lead or m.is_empty() or not assist or receiver!=0 or p.act or m.delta<=.025:
		_step_leg=-1
		return command
	if _step_leg!=leg_id:
		_step_leg=leg_id
		_step_axis=Vector2.ZERO
		_step_since=clock
	var gap:=step_gap(m.p,p.spot())
	var dist:=gap.length()
	var moving:=not command.is_zero_approx()
	var easy:=pace_index(level)==0
	var radius:=1.47 if easy else 1.31
	var steering:=command.normalized() if moving else _step_axis
	var inline:=gap.normalized().dot(steering)
	var carried:=not _step_axis.is_zero_approx() and steering.dot(_step_axis)>.5
	if moving and (not carried or clock-_step_at>.09):
		_step_since=clock
		_step_axis=Vector2.ZERO
		carried=false
	if moving and ((inline>.31 and dist>.14) or (carried and dist<.46)):
		_step_axis=steering
		_step_at=clock
		# A brief, decisive push can carry a beginner a little further.
		# Measure only the last continuous direction, never stack flicks.
		_extra_step=0.
		if easy:
			var pressed:=clock-_step_since
			var flick:=smoothstep(.07,.13,pressed)*(1.-smoothstep(.21,.34,pressed))
			var intent:=smoothstep(.63,.92,inline)*smoothstep(.48,.78,command.length()/speed)
			_extra_step=.195*flick*intent*smoothstep(.7,1.7,dist)
	if _step_axis.is_zero_approx():return command
	var elapsed:=clock-_step_at
	var coast:=.235+_extra_step if easy else .205
	if not moving and (elapsed>coast or _step_at-_step_since<.05):
		_step_axis=Vector2.ZERO
		return command
	var stop_zone:=1.-smoothstep(.29,.48,dist)
	var align:=maxf(smoothstep(.24,.74,inline),stop_zone if carried else 0.)
	if align<=0.:return command
	# A short net reply can be just beyond a beginner's full run. Give
	# speed only to a sustained stick already pointing up the court.
	# Fade out before planting, without changing the reach or the clock.
	if easy and moving and not practice and gap.y>.5 \
			and clock-p.jump_at>Body.HOP_TIME and leg.get("kind","")=="net":
		var remaining:=maxf(0.,float(m.delta)-.08)
		var pressure:=smoothstep(.68,1.55,dist-remaining*speed)
		var intent:=smoothstep(.60,.91,inline)*smoothstep(.46,.85,command.length()/speed)
		var stride:=intent*smoothstep(.025,.115,clock-_step_since)
		var boost:=.57*pressure*stride*smoothstep(.96,1.78,dist)*smoothstep(.5,1.5,gap.y)
		boost*=smoothstep(.095,.255,m.delta)
		command*=1.+boost/speed
		speed+=boost
	var guide:=Body.toward(p,p.spot()+gap,speed)
	if not moving:
		if _extra_step>0. and inline<=0.:return command
		return guide*align*(1.-smoothstep(coast*.56,coast,elapsed))
	var slow:=1.-smoothstep(.51,radius,dist)
	var blend:=lerpf(.66 if easy else .51,1.,slow)
	# An aligned stick can brake, but never walk backwards.
	if guide.dot(steering)<0.:guide=Vector2.ZERO
	return command.lerp(guide,align*blend)

func _walk(p:Player)->Vector2:
	# Both defenders continue their pre-contact recovery until the outgoing
	# shuttle is perceptible. In particular, the partner cannot follow a
	# new lead's planned interception before seeing which way the ball went.
	if _delayed(p) and _return_bases.has(p.id):
		var prior:Vector2 = _return_bases[p.id]
		var want := Body.toward(p,prior,3.87+difficulty*.68)
		return reader.carry(step_result,p,clock,want) if striker==0 else want
	if practice and phase=="play" and receiver==1:
		return Vector2.ZERO
	if phase=="point" and clock-since>.44:
		var safe=Vector2(0.,-p.f*3.52) if practice else p.home
		return Body.toward(p,safe,3.82)
	if p.id==0 and automatic and phase=="play" and p.lead and Vector2(p.cx,p.cz).length()<.1:
		var m=_guide(p)
		if not m.is_empty():
			if clock-since<.084:return Vector2.ZERO
			var at:Vector3=m.p
			# Decide a stance once. Re-evaluating the side on every step oscillates.
			var natural:int=p.plan.get("frame_side",p.plan.get("side",1))
			if m.get("mode","")=="low" and not leg.over.is_empty():
				natural=p.plan.get("low_side",natural)
			var d=Body.bounded(at.x-natural*.47,at.z-.704,p.f,width)
			var speed=lerpf(4.56,5.3,level*.01)
			return Body.toward(p,d,speed)
	if p.id==0 and automatic and phase=="play" and not p.lead and absf(p.cx)+absf(p.cz)<.1:
		return Body.toward(p,_cover(p),3.73)
	return super(p)

func reset_read():
	_reception.clear()
	reader = Defender.new()
	reader.begin()
	tactics = Tactics.new()

func _cover(p:Player)->Vector2:
	var base := super(p)
	if p.id == reader.defender and reading and phase == "play" and receiver == 0:
		base.x += reader.offset
	return base

func _collide():
	super()
	var team := reader.shadows
	if phase!="play" or receiver!=0 or team.is_empty():return
	# Both reference defenders recover, then use the same separation pass
	# as the real team. Their cover lanes are recomputed in player order.
	for q:Player in team:
		var base := Vector2(0.,3.43) if size==1 else _split_base(q,team[1-q.id%2])
		Body.move(q,clock,STEP,Body.toward(q,base,3.87+difficulty*.68),width)
	if size==2:_separate(team[0],team[1],true)

func _arrive():
	# Contact is resolved after foot animation. Include the last real shoe
	# sample, even when display refresh skips that 120 Hz tick.
	if receiver==0 and reader.defender>=0:
		reader.measure(players[reader.defender],clock)
	super()

func _observe_prep():
	var human := players[0]
	var visible := held and human.lead and human.act.is_empty()
	prep = prep.lerp(pull,.169) if visible else Vector2.ZERO
	if not reading:return
	reader.sample(roundi(clock*120),prep,side if visible else 0,Flight.ramp(.008,.396,_press_length()))
	if reader.defender < 0 and reader.offset != 0.:
		reader.commit(teams[1])

func tick():
	_real+=STEP
	var p=players[0]
	p.cx=_manual_x
	p.cz=_manual_z
	p.hit=held
	p.side=side
	if phase=="serve" and service_pending:
		serve_time=clock+60.
	super()
	if live_match and phase=="play":
		if receiver==0:_observe_prep()
		elif striker==0 and step_result:reader.follow(step_result,players[step_result.id],clock)

func _clear_response():
	_contact_teams.clear()
	_return_bases.clear()
	_launch.clear()

func _delayed(p:Player)->bool:
	return not _contact_teams.is_empty() and p.team==1 and clock-since<Defender.REACTION-1e-6

func take_over():
	# A demonstration assigns the next return immediately. Throw away
	# that assignment before capturing the visible players, so neither
	# defender inherits a target from the demonstration. Keep the flight,
	# time since launch, feet and any ongoing follow-through.
	live_match=true
	if phase=="play" and receiver==1:
		_clear_response()
		_plan()
		_save_contact()

func _save_contact():
	# Store positions before the outgoing flight is launched. No act, aim,
	# input, previous plan, mark or landing is copied into this observation.
	_contact_teams=[[],[]]
	for p:Player in players:
		var pose:=Player.new()
		pose.team=p.team
		pose.id=p.id
		pose.f=p.f
		pose.x=p.x
		pose.z=p.z
		pose.vx=p.vx
		pose.vz=p.vz
		pose.lock=p.lock if p.team==1 else 0.
		_contact_teams[p.team].append(pose)
		if p.team==1:
			_return_bases[p.id]=super._cover(p) if phase=="play" else p.home

func _hand_over():
	# Called at the start of each tick, before jumps, swings, cover or
	# footsteps. Neither CPU has a flight plan during the blind interval.
	if not _contact_teams.is_empty():
		if phase!="play" or receiver!=1:
			_clear_response()
		elif not _delayed(teams[1][0]):
			# The very first displayed sample is now 15 ticks old. Velocity
			# is in solver units, rate converts to the court clock as in ball().
			_pursuit=Shots.anticipate(_launch.p,_launch.v,_launch.rate,_launch.kind,difficulty)
			_assign(_contact_teams,_pursuit)
			_set_attack(_contact_teams[1],_pursuit)
			if _pursuit.kind!="serve":_choose_course(_contact_teams)
			for seen:Player in _contact_teams[1]:
				var cpu:=players[seen.id]
				cpu.lead=seen.lead
				cpu.plan=seen.plan
				if cpu.lead and striker==0 and step_result and step_result.at==since:
					reader.assign_lead(step_result,cpu.id)
			_clear_response()
	super()

func _learning_opponent(p:Player)->bool:
	return live_match and p.team==1 and _touch_help and not automatic and pace_index(level)==0

func _attack_rate(p:Player)->float:
	# A hanging lift down the middle can make a jump almost certain.
	# Ease into the rally before the feet commit to an overhead.
	if rally>1 and _learning_opponent(p):return lerpf(.32,.60,_tempo())
	return 1.

# Schedule the plant, turn and overhead as one movement. The live opponent
# gets only the delayed launch and the court positions it has already seen.
func _set_attack(field:Array, prediction:Dictionary):
	for cpu:Player in field:
		var plan:=cpu.plan
		if not plan.get("active",false) or plan.mode=="low":continue
		var jumping:bool=plan.mode=="high"
		var mark:Dictionary=prediction.get("jump" if jumping else "standing",{})
		var origin:Dictionary=prediction[plan.mode]
		if origin.is_empty():continue
		var old:float=float(origin.t)/prediction.rate
		var before:float=float(plan.press)-since-old+IDEAL
		var start:=maxf(float(plan.move),cpu.lock)-since
		for attempt in (2 if jumping else 1):
			if attempt==1:
				jumping=false
				mark=prediction.get("standing",{})
			if mark.is_empty():continue
			var elapsed:float=float(mark.t)/prediction.rate
			var spot:=Body.slot(cpu,mark.p,plan.side,width,true)
			var run:float=elapsed-start-(.34 if jumping else .15)
			if run<0. or cpu.spot().distance_to(spot)>run*(3.83+difficulty*.57)+.38:continue
			var lead:=.174 if plan.side>0 else .185
			plan.mode="high" if jumping else "over"
			plan.jump=since+elapsed-.296 if jumping else INF
			plan.attack=mark
			plan.lead=lead
			plan.target=spot
			plan.press=since+maxf(start-.045,elapsed-lead+before)
			if attempt==1:plan.push=1.
			break
		if not plan.has("attack") and plan.mode=="high":
			plan.jump=INF
			plan.mode="over"
			if not prediction.over.is_empty():
				plan.target=Body.slot(cpu,prediction.over.p,plan.side,width,true)
				plan.press=since+maxf(start-.045,float(prediction.over.t)/prediction.rate-IDEAL+before)

func _choose_course(field:Array):
	for cpu:Player in field[1]:
		if not cpu.lead:continue
		var plan := cpu.plan
		var mark:Dictionary = _pursuit[plan.mode] if plan.mode != "low" else _pursuit.mark
		if plan.has("attack"):mark=plan.attack
		var human:Player = field[0][0]
		var choice := tactics.choose({"jump":.46 if plan.has("attack") and plan.mode=="high" else .0,"aim":plan.aimX,"push":plan.push,"touch":mark.p,
			"mode":plan.mode,"player":human.spot(),"velocity":Vector2(human.vx,human.vz),
			"partner":field[0][1].spot() if size==2 else null,
			"pressure":cpu.spot().distance_to(plan.target)/maxf(.1,float(mark.t)/_pursuit.rate*5.),
			"level":level,"rally":rally,"width":width,"aggression":level*.01})
		plan.aimX = choice.aim
		plan.push = choice.push
		plan.intent = choice.intent
		plan.family = choice.family
		break

func _record_defence(kind:String,point:Vector3,ok:bool):
	tactics.observe(kind,point.x/width,absf(point.z)/6.7,ok)

func _plan():
	_pursuit={}
	if practice and receiver==1:
		for p in players:
			p.plan={}
			p.lead=false
		return
	if live_match and receiver==1:
		# Same position and velocity as ball() at age zero, before applying
		# the court clock scale. Keep only values, never the path or marks.
		_launch={"p":leg.path.pos[0],"v":leg.path.vel[0],"rate":leg.rate,"kind":leg.kind}
		_clear_roles()
		return
	super()
	if receiver==1 and not live_match and not leg.mark.is_empty():
		_set_attack(teams[1],Shots.anticipate(leg.path.pos[0],leg.path.vel[0],leg.rate,leg.kind,difficulty))
	if receiver==0:
		reader.begin()
		prep = Vector2.ZERO
		var p=players[0]
		if not leg.mark.is_empty():
			var m=_guide(p)
			if not m.is_empty():
				var tip:Vector3=m.p
				var natural=1 if tip.x-p.x>=-.17 else -1
				p.plan.frame_side=natural
				p.plan.low_side=-1 if leg.mark.p.x-p.x<-.17 else 1
				p.plan.side=natural
		_hit_real=_real
		last_down=-1.
		last_up=-1.
		first_time=-1.
		strike_time=-1.
		_last_error=""
		if held: _clear()

func _feed_rate(p:Player,kind:String)->float:
	# Match exchanges build pace with court coverage. Practice adjusts only between feeds.
	if p.team==0:return 1.
	var target=lerpf(.71,1.125,level*.01)
	if kind=="serve":return clampf(target,.81,1.1)
	# Match the old training window after raising the feeder's contact.
	# The two routes now reach the contact guide in 75.5–75.8% of the
	# former time at equal pace. Keep the shared flight and hit solver.
	if practice and kind=="smash":target*=.757
	if practice and tries>0:
		# Independent of the player's score or the random number of footfalls.
		var noise=RandomNumberGenerator.new()
		noise.seed=practice_seed+tries*17047
		target*=noise.randf_range(.96,1.04)
	return target

func _serve():
	if service_pending:return
	if not practice and server_id!=0:
		super()
		return
	var p=players[server_id]
	var t=serve_time-clock
	if practice and t>=.855-STEP:
		_toss_origin=Vector3(p.x+.09*feed_face,1.126,p.z-.34)
	var jump=practice and feed_kind=="smash"
	if jump and not _start_jump and t<=.29167:
		_jump(p)
		_start_jump=true
	var lead=.225 if practice else .268
	if not prepared and t<=lead+.000001:
		var style=feed_kind if practice else "serve"
		var over=serve_from.y>1.7
		var hand=feed_face if practice else -1
		var to=p.home
		p.act={"kind":"swing" if practice else "serve","style":style,"from":p.spot(),"to":to,
			"at":serve_time,"start":clock,"end":serve_time+.38,"tip":serve_from,"side":hand,
			"quality":.968,"base":1.,"power":1. if jump else .84,"over":over,
			"aimX":feed_lane if practice else (-1. if serve_from.x>0. else 1.)*clampf(.61+gesture.x*-.225,.32,.89),
			"error":0.,"air":Body.altitude(p,serve_time)}
		p.lock=serve_time+.295
		prepared=true
		_log("swish",{"player":p.id,"side":hand,"dive":false,"where":serve_from})
	if t>.000001:return
	prepared=false
	_send(p,p.act)

func ball()->Dictionary:
	if phase!="serve":return super()
	if practice:
		var t=maxf(0.,serve_time-clock)
		var p=players[1]
		var start=Vector3(p.x+.09*feed_face,1.126,p.z-.34) if t>=.855 else _toss_origin
		var u=clampf(1.-t/.855,0.,1.)
		var b=start.lerp(serve_from,u)
		b.y+=4.*u*(1.-u)*(.961 if feed_kind=="smash" else .943)
		var d=serve_from-start+Vector3.UP*(3.844 if feed_kind=="smash" else 3.772)*(1.-2.*u)
		return {"p":b,"v":d/.855 if u>0. else Vector3.ZERO,"n":Vector3.DOWN,
			"trail":PackedVector3Array(),"held":u<=.0,"grounded":false,"kind":"serve"}
	if server_id!=0:return super()
	var p=players[0]
	var start=Vector3(p.x-.145,1.308,p.z+.626)
	var t=clampf((clock-serve_time+.195)/.195,.0,1.)
	var b=start.lerp(serve_from,t*t)
	return {"p":b,"v":Vector3(0,-1.907*t,.492*t),"n":Vector3.DOWN,
		"trail":PackedVector3Array(),"held":t<=0.,"grounded":false,"kind":"serve"}

static func body_half_width(height:float)->float:
	return .273 if height<1.66 else .364

# Use the same guide that was shown at release. Timing shifts the actual
# collision point, but must not retrospectively change a legal grip.
static func _body_grip(p:Player,at:Vector3)->int:
	var dx:=at.x-p.x
	var half_width:=body_half_width(at.y)
	return 0 if absf(dx)<=half_width else (-1 if dx<0 else 1)

func _required_grip(p:Player,m:Dictionary,point:Vector3,over:bool,natural:int)->int:
	if p.id==0 and p.human:return _body_grip(p,m.p)
	return super(p,m,point,over,natural)

func _swing(p:Player,hand:int,hold:bool,check_stride:=false)->void:
	super(p,hand,hold,check_stride)
	# Give both thumbs time to learn the approach on the opening serve.
	# Choose the standing clear before the first wind-up frame, after
	# the normal reach checks. Leave drops and low defences alone.
	if total==1 and striker==0 and _learning_opponent(p) and p.act.get("style")=="smash" \
			and p.act.start==clock and p.act.air<=.20:
		_style(p.act,0.)

func _consider(p:Player):
	if p.id!=0:
		if _delayed(p):return
		super(p)
		return
	if p.jump:
		p.jump=false
		_jump(p)
	if not released or phase!="play":return
	if clock<p.lock and p.lock-clock<.06:return
	released=false
	if clock<p.lock or receiver!=0:return
	var m=_meet(p)
	if m.is_empty():
		_whiff(p,side,.34,"wait")
		return
	p.tap_axis=gesture
	var ahead:float=m.delta
	var gate=lerpf(.296,.208,level*.01)
	if ahead>gate or ahead<-.081:
		_whiff(p,side,.32,"early" if ahead>gate else "late")
		return
	var expected:=_body_grip(p,m.p)
	if expected!=0 and side!=expected:
		_whiff(p,side,.33,"side")
		return
	_swing(p,side,false,_assisted_stride())
	if not p.act.get("waiting",false):return
	# The last step stays behind the strike: bringing the eye to the
	# cork would make a first-person block go behind the camera.
	var a=p.act
	var tip:Vector3=a.tip
	var body=p.spot()
	var drift=tip.x-body.x
	var dest=Body.eye_slot(p,tip,width)
	if a.kind=="dive":dest=Body.bounded(tip.x-clampf(drift,-.78,.78),tip.z-.754,1.,width)
	var reach_time:float=a.at-clock
	var moved=body+(dest-body).limit_length(reach_time*5.37)
	if tip.z-moved.y<.304 or absf(tip.x-moved.x)>1.1:
		_whiff(p,side,.358,"late" if tip.z-moved.y<.304 else "far")
		return
	a.to=moved
	a.charge=Flight.ramp(.008,.396,held_seconds)
	a.drag=gesture
	a.side=side
	var strength=clampf(.41+.54*a.charge+.19*maxf(0.,gesture.y),.29,1.)
	a.power=a.charge if touch_stroke else strength
	a.touch=touch_stroke
	a.aimX=gesture.x if gesture.x!=0. else clampf(-tip.x*.15+side*.127,-.45,.45)
	if a.kind=="dive":
		a.style="save"
	elif touch_stroke:
		a.style=touch_kind(gesture.y,a.charge,tip.y,tip.z)
	elif gesture.y<-.309:
		a.style="net" if absf(tip.z)<2.23 and tip.y<1.5 else "drop"
	elif tip.y>=OVERHEAD_HEIGHT:
		a.style="smash" if a.quality>.52 and (a.air>.17 or gesture.y>.39 or held_seconds>=.36) else "clear"
	elif tip.y<1.078:
		a.style="net" if absf(tip.z)<1.73 and held_seconds<.155 else "lift"
	else:
		a.style="lift" if gesture.y>.12 and held_seconds>.304 else "drive"
	a.quality=clampf(float(a.quality)-maxf(0.,held_seconds-.63)*.315,.1,1.)
	a.end=float(a.at)+(.55 if a.kind=="dive" else .364)
	p.act=a

func _assisted_stride()->bool:
	return _touch_help and touch_stroke and not automatic and assist and pace_index(level)<2

func _contact(p:Player,m:Dictionary,hold:bool,remaining:float)->Dictionary:
	if p.id!=0:return super(p,m,hold,remaining)
	var lead=lerpf(.078,.122,Flight.ramp(.012,.365,held_seconds))
	var lag:float=lead-float(m.delta)
	var dt:=_snap(clampf(lead-lag*.54,.067,MAX_SWING_TIME),remaining)
	var contact:=_strike_sample(p,dt,lag,m.over)
	if m.mode!="over" or hold or not _assisted_stride() or clock-p.jump_at<=Body.HOP_TIME:return contact
	# Preserve the existing low block or dive when the high mark is out of reach.
	if contact.gap>contact.reach+REACH_MARGIN or contact.y<OVERHEAD_HEIGHT:return contact
	var toward:=Vector2(contact.point.x-p.x,contact.point.z-p.z).normalized()
	if Vector2(p.vx,p.vz).dot(toward)<=.4:return contact
	var grip:=_body_grip(p,m.p)
	if _can_plant(p,contact,grip):return contact
	# A runner about to plant can meet the falling shuttle a few ticks
	# later. Keep the grip, the actual flight and the cost of waiting.
	for tick in range(1,floori(LOW_RECOVERY/STEP)+1):
		var delay:=dt+tick*STEP
		if delay>=minf(MAX_SWING_TIME,remaining-.001):break
		var cost:=tick*STEP if lag>0. else -tick*STEP
		var next:=_strike_sample(p,delay,lag+cost,true)
		if next.y<OVERHEAD_HEIGHT:break
		if _can_plant(p,next,grip):return next
	return contact

func _can_plant(p:Player,c:Dictionary,grip:int)->bool:
	if c.gap>c.reach+REACH_MARGIN:return false
	return not _strike_step(p,c.point,c.y,c.dt,side,c.natural,grip,true,false).is_empty()

func _strike_sample(p:Player,dt:float,lag:float,over:bool)->Dictionary:
	var point=_ball_in(dt)
	var natural=_side_of(p,point.x,over)
	var required=Body.bounded(point.x-natural*.475,point.z-.704,1.,width)
	return {"dt":dt,"error":lag,"point":point,"natural":natural,"gap":p.spot().distance_to(required),
		"reach":.468+dt*2.36,"y":point.y-Body.altitude(p,clock+dt),"over":over}

func _whiff(p:Player,face:int,recovery:float,why:String):
	super(p,face,recovery,why)
	if p.id==0:
		_last_error=why
		_missed_grip=face if why=="side" else 0
		note=reason(why)
		stamp=clock

func _settle_reception(valid:bool, returned_by:=-1):
	if not live_match or receiver!=1:return
	# Keep the selected course on the existing plan until there is an
	# outcome. A doubles partner may have played this shot instead.
	var learn:=striker!=0 or not _reception.is_empty()
	for cpu:Player in teams[1]:
		if cpu.plan.has("family"):
			if valid and learn:tactics.commit(cpu.plan.aimX,cpu.plan.family)
			cpu.plan.erase("family")
	if striker!=0 or not step_result or step_result.ended_at>=0.:return
	reader.settle(step_result,clock,valid,returned_by,learn)
	if valid and _reception.get("incoming","")!="":
		_record_defence(_reception.incoming,_reception.point,true)
	_reception.clear()

func _send(p:Player,a:Dictionary):
	_clear_response()
	if live_match and p.team==0:
		_save_contact()
		if p.id==0 and a.style!="serve":
			_reception={"incoming":leg.kind if p.lead else "","point":ball().p}
	elif p.team==1:
		# The opponent made real contact. Resolve before the next flight.
		_settle_reception(true,p.id)
	super(p,a)
	if live_match and p.id==0 and a.style!="serve":
		# Use the departing cork's heading at contact, never a drag or landing.
		var v:Vector3 = leg.path.velocity
		var lane:float = (a.tip.x + v.x*(3.43-a.tip.z)/maxf(.01,v.z))/width
		for q:Player in teams[1]:q.feet.anticipate(clock)
		var cpu:Player = players[reader.defender] if reader.defender>=0 else teams[1][0]
		step_result = reader.finish(clock,cpu,lane,a.tip.y,reading,1 if size==1 else -1)
	elif p.team==0:
		if live_match:
			for q:Player in teams[1]:q.feet.anticipate(clock)
		reader.begin()
	_pause=.0
	var event:Dictionary=history[history.size()-1]
	if event.type!="hit":
		for i in range(history.size()-1,-1,-1):
			if history[i].type=="hit":
				event=history[i]
				break
	last_speed=roundi(float(event.get("speed",0.)))
	note=touch_label(a.style,a.tip.y,a.charge) if a.get("touch",false) else Shots.NAMES.get(a.style,a.style)
	stamp=clock
	if p.id==0 and a.style!="serve":
		coaching={"response":first_time,"release":strike_time,"side":side,"accuracy":float(a.quality),"drag":a.get("drag",gesture),
			"error":float(a.error),"style":a.style,"speed":last_speed,"at":clock,"aim":a.aimX,
			"height":a.tip.y,"power":a.get("power",1.),"ok":leg.path.result=="in","why":"" if leg.path.result=="in" else leg.path.result}
		if not practice:
			contact_log.append(coaching.duplicate())
			if contact_log.size()>130:contact_log.pop_front()

func _point():
	_clear_response()
	var missed:=live_match and receiver==0 and players[0].lead
	super()
	_settle_reception(dead.winner==0)
	if missed and dead.winner==1:
		_record_defence(leg.kind,dead.where,false)
	reader.begin()
	if practice:
		tries+=1
		var won=dead.winner==0
		if won:
			successes+=1
			won_mask|=1<<(tries-1)
			run+=1
			best_run=maxi(run,best_run)
		else:run=0
		if coaching.is_empty():
			coaching={"response":first_time,"release":strike_time,"side":side if first_time>=0 else 0,
				"accuracy":0.,"error":0.,"style":"miss","speed":0,"at":clock,"height":.0,
				"ok":false,"why":_last_error if not _last_error.is_empty() else "watch"}
		card=coaching.duplicate()
		card.incoming=feed_kind
		card.level=level
		card.target=target_side
		card.landing=dead.where
		card.placed=won and target_side!=0 and inside_lane(dead.where,target_side)
		if not card.has("drag"):card.drag=gesture
		if card.placed:
			placements+=1
			landed_mask|=1<<(tries-1)
		if adaptive:
			var up=(5 if card.accuracy>.851 else 2) if won and (not targeting or card.placed) else -6
			level=clampi(level+up,0,100)
		card.after=level
		contact_log.append(card)
		limit=3 if warmup else SET_LENGTH
		phase="end" if tries>=limit else "point"
	else:
		card={"ok":dead.winner==0,"why":_last_error if not _last_error.is_empty() else dead.reason}
		# Remember who was receiving before the point cleared the roles.
		# A partner's miss or an outgoing fault needs no grip prompt.
		if missed and dead.winner==1 and _touch_help and not automatic:
			card.reception=true
			# Another press after a whiff must not flip the advice.
			if _last_error=="side":card.grip=-_missed_grip
		elif live_match and _touch_help and not automatic and dead.player==0 and dead.reason=="net":
			# A short return on the stretch benefits from starting the run
			# sooner. Do not recommend holding longer and missing the step.
			if last.kind in ["drive","lift"] and not last.over and last.base<.15 \
					and last.error<=-LOW_RECOVERY and coaching.get("power",1.)<.3:
				card.stretched=true
	_clear()

static func inside_lane(where:Vector3,sign_x:int)->bool:
	var x=where.x*sign_x
	return where.z>0. and where.z<=Flight.BASELINE+.000001 and x>=Flight.SINGLES-TARGET_WIDTH-.000001 and x<=Flight.SINGLES+.000001

func winner()->int:
	if practice and phase=="end":
		if warmup:return 0 if successes>=2 else 1
		return 0 if (placements if targeting else successes)>=5 else 1
	return super()

func median_response()->int:
	var values=[]
	for c in contact_log:
		if c.response>=0.:values.append(c.response)
	if values.is_empty():return -1
	values.sort()
	var i=values.size()>>1
	var m=(float(values[i])+float(values[(values.size()-1)>>1]))*.5
	return roundi(1000.*m)

func _refresh_aim(_p:Player):
	# Movement after release never redirects a shot.
	pass

static func reason(why:String)->String:
	return {"early":"조금 빨랐어요","late":"타점이 늦었어요","side":"반대 그립으로","far":"한 걸음 더",
	"jump":"착지 후 스윙","watch":"스윙을 놓쳤어요","net":"네트에 걸렸어요","out":"라인 밖이에요",
	"miss":"헛스윙","team":"파트너 수비","wait":"상대 차례예요","smash":"스매시 득점","tangle":"동선이 겹쳤어요"}.get(why,"랠리 종료")

func frame()->Dictionary:
	var f=super()
	var cue=f.cue
	if cue!=null and cue.player==0:
		cue.press=cue.delta-lerpf(.078,.122,Flight.ramp(.012,.365,_press_length() if held else 0.))
		cue.side=1 if cue.x>=players[0].x else -1
		cue.now=absf(cue.press)<=.066
	var service_progress=0. if service_pending else clampf((clock-serve_time+.195)/.226,.0,1.)
	var before=phase=="serve" and server_id==0
	var charge:=Flight.ramp(.008,.396,_press_length()) if held else .0
	var intent:=""
	if held and touch_stroke:
		if service_pending:intent="서브"
		elif cue!=null and cue.player==0:
			intent=touch_label(touch_kind(pull.y,charge,cue.height,cue.z),cue.height,charge)
	f["eye"]={"held":held,"side":side,"charge":charge,"intent":intent,
		"press_at":last_down,"release_at":last_up,
		"aim":pull,"pending":service_pending,"serving":before,"toss":service_progress,
		"practice":practice,"warmup":warmup,"points":3 if warmup else limit,"auto":automatic,"adaptive":adaptive,"level":level,
		"target":target_side,"placed":placements,"placed_mask":landed_mask,
		"summary":contact_log if phase=="end" else [],"tries":tries,"wins":successes,"best":best_run,"won_mask":won_mask,
		"speed":last_speed,"note":note,"age":clock-stamp,"card":card,"coach":coaching,
		"response":first_time,"release":strike_time,"ms":median_response(),"feed":feed_kind}
	if live_match:
		f.eye.prep = prep
		f.eye.step = step_result.duplicate() if step_result else {}
		reader.apply_pose(f.players,step_result)
	return f
