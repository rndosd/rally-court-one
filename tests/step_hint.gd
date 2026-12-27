extends SceneTree
## Follow only the displayed eight-way hint. The player never reads an
## intercept coordinate to steer. Use --sweep FILE for stick cases,
## --rush FILE for fast returns or --prompts FILE for both thumb orders.
## --openings FILE compares the first reply and the defence of a high ball.
const Round=preload("res://play/round.gd")
const Handset=preload("res://web/handset.gd")
const Controls=preload("res://web/controls.gd")
const PhoneHUD=preload("res://web/hud.gd")
const CASES=["still","follow","other_grip","early","opposite","diagonal","short","hold","nudge"]
var failures:=0
var repeat_serve:=false
var opening_sweep:=false
var lift_return:=false
var short_ticks:=18

class Coach:
	var frame:Dictionary
	var touch_assist:=true
	var portrait:=false
	var edge:=0.
	var vertical_edge:=0.
	var points:=7
	var options:={"hints":true}
	var step_way:=-1
	var missed_step:=""
	var booked:=false
	var tap_lead:=Round.TAP_SIGNAL
	var touch_width:=0.
	func jump_visible():
		return frame.phase=="play" and frame.receiver==0 and not frame.eye.pending and frame.players[0].lead

class HandsetPanel:
	var way:=-1
	var grip:=0
	var call:=""
	var feet:=""
	func courtReleased(_id):pass
	func courtPanel(_page,_points,_level,_direct,_buttons,_active,face,_jump,arrow,stance,_x,_y,label,_clear=""):
		way=arrow
		grip=face
		call=label
		feet=stance

class MatchInput:
	var game
	var frame:Dictionary
	var _touch:=Controls.new()
	var hud:=Coach.new()
	var settings:Dictionary
	var state="live"
	var _browser:=HandsetPanel.new()
	var _carry=0.

	func _init(seed_n:int,count:int,pace:int):
		game=Round.new({"seed":seed_n,"size":count,"level":pace,"auto":false})
		game.live_match=true
		game.reading=true
		settings={"level":pace}
		frame=game.frame()

	func step():
		_touch.step(self)
		game.tick()
		frame=game.frame()

	func later_serve():
		# Same singles service box as 0–0, with two short rallies played.
		game.score[0]=2
		game.total=6
		frame=game.frame()

func check(ok:bool,what:String):
	if ok:return
	failures+=1
	printerr("FAIL ",what)

func tap(pad,grip:int,ms:float):
	var x:=657. if grip<0 else 750.
	pad._event(["down",2,x,317.,grip])
	pad._event(["up",2,x,317.,grip,ms])

func lift(pad,grip:int):
	var x:=657. if grip<0 else 750.
	pad._event(["down",2,x,317.,grip])
	pad._event(["move",2,x,270.,grip])
	pad._event(["up",2,x,270.,grip,115.])

func observe_reply(app,result:Dictionary):
	for extra in 740:
		app.step()
		var f=app.frame
		if f.phase!="play":return
		if f.last.team!=1:continue
		result.second=f.last.kind
		result.second_height=f.ball.p.y
		result.second_air=app.game.players[f.last.player].act.get("air",-1.)
		return

func receive(seed_n:int,count:int,pace:int,mode:String,delay:int=0,tap_delay:int=0,interval:int=0,serve_grip:int=-1)->Dictionary:
	var app=MatchInput.new(seed_n,count,pace)
	if repeat_serve:app.later_serve()
	var pad=Handset.new()
	pad._target=weakref(app)
	var p=app.game.players[0]
	var start:Vector2=p.spot()
	# Deterministic errors for a pair. No changes to the match RNG.
	var rng=RandomNumberGenerator.new()
	rng.seed=seed_n*331+pace
	var every:int=1 if delay>0 else [2,4,8][(seed_n/3)%3]
	if interval>0:every=interval
	var go:=delay if delay>0 else rng.randi_range(12,30)
	var stop:=delay if delay>0 else clampi(go+rng.randi_range(-6,6),8,36)
	var offset:=0. if delay>0 else rng.randf_range(-.17,.17)
	var push:=1. if delay>0 else rng.randf_range(.81,1.)
	var lead:=.35 if delay>0 else .35+rng.randf_range(-.052,.052)
	var result={"seed":seed_n,"size":count,"level":pace,"mode":mode,"fps":120./every,
		"ticks_per_draw":every,"service":serve_grip,
		"go":go,"stop":stop,"offset":offset,"push":push,"first":-1,"hint":-1,"tap":-1,
		"hit":-1,"path":"","reason":"","commands":0,"step":0.}
	var previous:=-1
	var direction:=-1
	var pending:Array=[]
	var axis:=Vector2.ZERO
	var scheduled:=-1
	tap(pad,serve_grip,35.)
	for tick in 2500:
		var f=app.frame
		var incoming:bool=f.phase=="play" and f.receiver==0 and f.cue!=null and f.cue.player==0
		if opening_sweep and not result.has("initial") and f.phase=="play" and f.receiver==0 and f.last and f.last.team==1:
			result.initial=f.last.kind
			result.air=app.game.players[f.last.player].act.get("air",-1.)
			result.height=f.ball.p.y
			result.velocity=f.ball.v.length()
			result.lift=lift_return
		if incoming and result.first<0:result.first=tick
		if tick%every==0:
			var ready:bool=incoming and not f.eye.held and app._touch.can_tap(f)
			var arrow:=-1
			if mode in ["separate","together"]:
				app.hud.frame=f
				pad.sync(app)
				var panel=app._browser
				if ready and panel.call:
					var tip:=PhoneHUD._next_action(f,panel.way,app.hud.tap_lead)
					var now:bool=f.cue.press<=app.hud.tap_lead
					check(panel.call==("지금 탭" if now else "준비"),"button and ring disagree")
					check(tip.contains("탭")==now,"early tap caption "+str([tick,tip,panel.call]))
				if incoming and ready and scheduled>=0 and tick<scheduled:
					check(panel.call=="지금 탭","tap cue flickered "+str(result))
				if scheduled<0 and panel.call=="지금 탭":
					scheduled=tick+go
					result.grip=panel.grip if panel.grip!=0 else (1 if seed_n%3==1 else -1)
					result.signal=tick
				if scheduled>=0 or mode=="separate":arrow=panel.way
			else:arrow=pad.footwork(f,incoming and (ready or f.eye.held))
			if arrow>=0 and result.hint<0:result.hint=tick
			if arrow!=previous:
				var due:=tick+(go if previous<0 else stop)
				if pending:due=maxi(due,pending.back()[0])
				pending.append([due,arrow])
				previous=arrow
			if ready and scheduled<0 and mode not in ["separate","together"]:
				if tap_delay>0:
					if f.cue.press<=Round.TAP_SIGNAL:scheduled=tick+tap_delay
				elif tick>=result.first+go and (mode=="early" or f.cue.press<=lead):
					scheduled=tick
				if scheduled>=0:result.grip=f.cue.side*(-1 if mode=="other_grip" else 1)
		if tick==scheduled and mode!="no_press":
			result.tap=tick
			if lift_return:lift(pad,result.grip)
			else:tap(pad,result.grip,38.)
		while pending and pending[0][0]<=tick:direction=pending.pop_front()[1]
		var next:=Vector2.ZERO
		if incoming and direction>=0 and mode!="still":
			next=Vector2(sin(direction*PI/4.),cos(direction*PI/4.)).rotated(offset)*push
			if mode=="opposite":next=-next
			if mode=="diagonal":next=next.rotated(PI/4.)
			if mode=="short" and tick>=result.hint+go+short_ticks:next=Vector2.ZERO
			if mode=="nudge":next*=.56
			if mode=="hold":next=Vector2(sin(direction*PI/4.),cos(direction*PI/4.))
		# Test braking without using the cue to stop or correct course.
		if mode=="hold" and not axis.is_zero_approx():next=axis
		if not next.is_equal_approx(axis):
			var event:="stop" if next==Vector2.ZERO else ("start" if axis==Vector2.ZERO else "steer")
			pad._event([event,1,next.x,next.y])
			axis=next
			result.commands+=1
		app.step()
		var now=app.frame
		if p.act and p.act.kind=="swing" and p.act.has("to") and result.step==0.:
			result.step=p.act.from.distance_to(p.act.to)
		if now.last and now.last.at==now.clock and result.first>=0 and now.last.player<count:
			if now.last.player==0:
				result.hit=tick
				result.shot=now.eye.note
				result.speed=now.eye.speed
				result.path=app.game.leg.path.result
				if lift_return and result.path=="in":observe_reply(app,result)
			else:result.reason="partner"
			break
		if now.phase in ["point","end"]:
			result.reason=app.game._last_error if app.game._last_error else app.game.dead.reason
			if mode in ["other_grip","still","no_press"]:result.tip=PhoneHUD.miss_hint(now.eye)
			break
	result.distance=start.distance_to(p.spot())
	return result

func prompt_cases():
	# Even when already standing in range, give one command at the
	# same threshold on the button, under the court, and at the cork.
	var near={"players":[{"x":0.,"z":-3.}],"cue":{"x":.10,"z":-2.3,"height":1.4,
		"side":1,"both":true,"press":Round.TAP_SIGNAL+Round.STEP}}
	check(PhoneHUD._next_action(near,-1,Round.TAP_SIGNAL)=="","double instruction at rest")
	check(PhoneHUD._next_action(near,6,Round.TAP_SIGNAL).contains("왼손"),"lost first step")
	near.cue.press=Round.TAP_SIGNAL
	check(PhoneHUD._next_action(near,-1,Round.TAP_SIGNAL)=="둘 중 하나만 탭","body signal")
	# For this first clear, two thumbs together used to move too late.
	# The runner who already followed the arrow must not be hurried.
	for pair in [[490827,1,12],[578376,2,46]]:
		var first=receive(pair[0],pair[1],pair[2],"separate")
		var both=receive(pair[0],pair[1],pair[2],"together")
		check(first.path=="in" and both.path=="in","two thumb orders "+str([first,both]))
		check(first.hint<first.signal and both.hint==both.signal,"gesture order "+str(pair))
		check(first.tap>both.tap and first.hit==both.hit,"different contact tick "+str(pair))
		check(first.tap==first.signal+first.go and both.tap==both.signal+both.go,"tap delay")
		# A few centimetres of drift put this doubles return just to
		# the right of the body. Both buttons remain legal at centre.
		if pair[1]==2:check(both.grip==1 and first.grip==1,"drifting body shot")
	var pad=Handset.new()
	var f={"phase":"play","receiver":0,"clock":1.5,"since":1.,"eye":{"level":46},
		"cue":{"player":0,"duration":1.15,"press":.42,"x":-2.1,"z":-2.3},
		"players":[{"x":0.,"z":-3.,"act":null}]}
	check(pad.footwork(f,true)==6,"late first frame lost the direction")
	f.cue.press=.18
	check(pad.footwork(f,true)==6,"stationary player lost the direction")
	f.cue.press=.02
	check(pad.footwork(f,true)==-1,"direction at impact")
	pad.footwork(f,false)
	f.eye.level=85
	f.cue.press=.42
	check(pad.footwork(f,true)==-1,"advanced hint after a slow frame")

func recall_cases():
	var offset:=Vector2(-17,-14)
	var left:=offset.normalized()
	var eye={"card":{"why":"far","reception":true},"level":12,"response":.25}
	var f={"clock":1.,"legId":3,"phase":"play","receiver":0,"players":[{"act":null}],"cue":{"player":0}}
	var directions:=["앞쪽","오른쪽 앞","오른쪽","오른쪽 뒤","뒤쪽","왼쪽 뒤","왼쪽","왼쪽 앞"]
	for way in 8:
		var pad=Handset.new()
		var target:=Vector2(0,16).rotated(-way*PI/4.)
		f.phase="play"
		for t in [1.,1.1]:
			f.clock=t
			pad._recall(f,true,way,directions[way],target,Vector2.ZERO)
		f.phase="point"
		check(pad._recall(f,true,-1,"",Vector2.ZERO,Vector2.ZERO)=="방금 "+directions[way]+" · 스틱 이동","direction "+str(way))
		f.phase="serve"
		check(pad._recall(f,true,-1,"",Vector2.ZERO,Vector2.ZERO)=="","service recap")
		f.phase="point"
		check(pad._recall(f,true,-1,"",Vector2.ZERO,Vector2.ZERO)=="","recycled leg ID")
	for mode in ["still","followed","opposite","brief","stop","next","changed","disabled","partner","disagree"]:
		var pad=Handset.new()
		var axis:=left if mode=="followed" else (-left if mode=="opposite" else Vector2.ZERO)
		f.legId=3
		f.phase="play"
		f.cue.player=0
		for t in [1.,1.04,1.10]:
			f.clock=t
			if mode=="brief" and t>1.06:break
			var live:=pad._recall(f,true,5,"왼쪽 뒤",offset,axis)
			check(live=="","retrospective hint during play")
		match mode:
			"stop":pad._recall(f,true,-1,"손 떼기",Vector2(2,3),axis)
			"changed":pad._recall(f,true,3,"오른쪽 뒤",Vector2(17,-14),axis)
			"disagree":pad._recall(f,true,-1,"목표 위치",-offset,axis)
			"partner":
				f.cue.player=1
				pad._recall(f,true,-1,"",Vector2.ZERO,axis)
			"next":f.legId+=1
		f.phase="point"
		var step:=pad._recall(f,mode!="disabled",-1,"",Vector2.ZERO,axis)
		var advice:=PhoneHUD.miss_hint(eye,step)
		if mode in ["still","opposite"]:check(advice=="방금 왼쪽 뒤 · 스틱 이동","recall direction "+mode)
		elif mode=="followed":check(advice=="방금 왼쪽 뒤 · 한 발 더","short of the stance")
		else:check(step=="" and not advice.contains("방금"),"stale direction "+mode)
		eye.response=-1.
		check(PhoneHUD.miss_hint(eye,step).contains("지금 탭"),"a missed button needs a tap cue")
		eye.response=.25
		eye.level=85
		check(PhoneHUD.miss_hint(eye,step)=="","advanced recap")
		eye.level=12

func recall_return():
	# An ordinary stationary backhand tap. Read only the last on-screen
	# direction and test both the point break and the following serve.
	var app=MatchInput.new(3351626,1,12)
	var pad=Handset.new()
	pad._target=weakref(app)
	tap(pad,-1,35.)
	var due:=-1
	var grip:=0
	var point:=false
	var served:=false
	var seen:=false
	for tick in 920:
		if tick%2==0:
			app.hud.frame=app.frame
			pad.sync(app)
			var panel=app._browser
			if panel.way==5 and panel.feet=="왼쪽 뒤":seen=true
			if due<0 and panel.call=="지금 탭":
				due=tick+19
				grip=panel.grip
			if app.frame.phase=="point":
				if not point:
					var tip:=PhoneHUD.miss_hint(app.frame.eye,app.hud.missed_step)
					check(seen and grip==-1 and tip=="방금 왼쪽 뒤 · 스틱 이동","wrong footwork recap "+tip)
					point=true
			else:
				check(app.hud.missed_step=="","recap leaked into play")
				if point:
					served=true
					break
		if tick==due:tap(pad,grip,38.)
		app.step()
	check(point and served,"no serve after footwork recap")

func miss_cases():
	var waiting=receive(637,1,12,"no_press",18)
	check(waiting.tap<0 and waiting.get("tip","").contains("지금 탭"),"no press "+str(waiting))
	var still=receive(637,1,12,"still",18)
	check(still.get("tip","").contains("이동"),"stationary "+str(still))
	var wrong=receive(490069,1,46,"other_grip",15,20)
	check(wrong.grip==1 and wrong.get("tip","").contains("백핸드"),"wrong grip "+str(wrong))
	var eye={"card":{"why":"side","grip":1,"reception":true},"level":12,"side":1,"response":.25}
	check(PhoneHUD.miss_hint(eye).contains("포핸드"),"new press changed advice")
	eye.level=85
	check(PhoneHUD.miss_hint(eye)=="","advanced hint")
	eye.level=12
	eye.response=-1.
	eye.card.why="tangle"
	check(PhoneHUD.miss_hint(eye)=="","collision advice")
	for reason in ["team","out","net"]:
		eye.card={"why":reason}
		check(PhoneHUD.miss_hint(eye)=="","unexpected grip advice "+reason)

func _initialize():
	var args=OS.get_cmdline_user_args()
	if args.has("--prompts") or args.has("--openings"):
		# Only the screen cues determine when to start moving and tap.
		# One player waits for the tap signal before using either thumb.
		opening_sweep=args.has("--openings")
		var dest:=args.find("--openings" if opening_sweep else "--prompts")+1
		var out=FileAccess.open(args[dest],FileAccess.WRITE) if dest<args.size() else null
		if not out:
			quit(1)
			return
		# The second set also covers skipped frames and both serve buttons.
		for i in range(1,625):
			var seed_n:=480215+i*379
			var every:int=0 if i<=384 else [2,4,8,12,14][(seed_n/3)%5]
			var grip:=1 if i>384 and seed_n%5<3 else -1
			if opening_sweep:
				# Replay the same opening. Only the second run swipes up.
				for swipe in range(2 if i<=240 else 1):
					lift_return=swipe==1
					out.store_line(JSON.stringify(receive(seed_n,1+i%2,12,"together",0,0,every,grip)))
				continue
			for mode in ["separate","together"]:
				var r=receive(seed_n,1+i%2,12 if (i/2)%2==0 else 46,mode,0,0,every,grip)
				out.store_line(JSON.stringify(r))
		out.close()
	elif args.has("--rush"):
		# Keep all seven fast opponents after the beginner's opening.
		repeat_serve=true
		# Paired sweep. On every fast first return, press 20 ticks after
		# the first visible tap signal, even between rendered frames.
		var dest:=args.find("--rush")+1
		var out=FileAccess.open(args[dest],FileAccess.WRITE) if dest<args.size() else null
		if not out:
			quit(1)
			return
		for pair in [[490069,46],[481731,12],[484005,46],[488553,46],[493859,12],[515083,12],[518873,46]]:
			for interval in [1,2,4,8]:
				for delay in range(1,33):
					out.store_line(JSON.stringify(receive(pair[0],1,pair[1],"hold",delay,20,interval)))
				out.flush()
		out.close()
	elif args.has("--sweep"):
		var out=FileAccess.open(args[args.find("--sweep")+1],FileAccess.WRITE)
		if not out:
			quit(1)
			return
		for i in 216:
			var level:int=[12,46,85][(i/2)%3]
			if level==85:continue # No movement hints at this level.
			for mode in CASES:
				out.store_line(JSON.stringify(receive(302312+i*379,1+i%2,level,mode)))
			out.flush()
		out.close()
	else:
		prompt_cases()
		miss_cases()
		recall_cases()
		recall_return()
		for delay in [12,18,24]:
			for mode in ["follow","early","hold","nudge","still","opposite"]:
				var r=receive(637,1,12,mode,delay)
				check(r.tap>=0 and r.hint>=0,"missing prompt "+str(r))
				if mode in ["follow","early","hold","nudge"]:
					check(r.hit>=0 and r.shot=="블록" and r.path=="in","stop and block "+str(r))
					check(r.commands<=3,"unnecessary reversal "+str(r))
					if mode=="hold":check(r.commands==1,"stick changed direction")
				else:
					check(r.hit<0,"reach without moving towards the shot")
					if mode=="still":check(r.distance<.001,"tap moved the feet")
		var expert=receive(637,1,85,"follow",18)
		check(expert.hint<0 and expert.commands==0,"no advanced hint")
		# A fast return can open inside the tap window. The previous
		# wait suppressed every movement hint until it was too late.
		var quick=receive(490069,1,46,"early")
		check(quick.hint>=0 and quick.tap>=0 and quick.path=="in","fast return "+str(quick))
		# Same returning smash, same grip and tap. One tick earlier on
		# the stick must not turn a viable running save into a miss.
		for first_step in [14,15,16,20,26]:
			var block=receive(490069,1,46,"hold",first_step,20)
			check(block.first==block.hint and block.tap==block.first+20,"late arrow "+str(block))
			check(block.commands==1 and block.grip==-1,"changed input "+str(block))
			if first_step<26:
				check(block.path=="in" and block.hit>=0,"lost return "+str(block))
				check(block.shot==("블록" if first_step==14 else "슈퍼 세이브"),"choice "+str(block))
			else:
				check(block.hit<0 and block.reason=="far","impossible reach "+str(block))
		for mode in ["still","opposite","other_grip"]:
			var negative=receive(490069,1,46,mode,15,20)
			check(negative.hit<0,"unearned return "+str(negative))
	print("Step guidance failures=",failures)
	quit(1 if failures else 0)
