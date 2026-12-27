extends "step_hint.gd"
## Watch the same on-screen cues as a player. A touch starts at the
## centre, then travels towards the rim on subsequent display samples.
## Use --sample FILE or --validation FILE for the two sets of first returns.

func attempt(n:int,together:bool,ramp:int,amount:float,slow:=false,extra:=false)->Dictionary:
	var seed_n:=7211519+n*937 if extra else 777563+n*379
	var count:=1+((n/5)%2 if extra else n%2)
	var interval:int=[2,4,8,14][(n/3 if extra else n/2)%4]
	var serve:=1 if n%4<=1 else -1
	if extra:serve=1 if n%5<3 else -1
	var app=MatchInput.new(seed_n,count,12)
	var pad=Handset.new()
	pad._target=weakref(app)
	var rng=RandomNumberGenerator.new()
	rng.seed=seed_n*331+12
	var lag:=rng.randi_range(25,45) if slow else rng.randi_range(12,30)
	var stop:=clampi(lag+rng.randi_range(-6,6),8,46)
	var offset:=rng.randf_range(-.17,.17)
	var result={"seed":seed_n,"size":count,"every":interval,"lag":lag,"stop":stop,
		"ramp_ticks":ramp,"amp":amount,"both":together,"slow":slow,"start":-1,"steer":-1,
		"first":-1,"press":-1,"hit":-1,"target":-1,"height":0.,"path":"","end":"","turns":0}
	var queue:=[]
	var last:=-1
	var grip:=0
	var x:=0.
	var axis:=Vector2.ZERO
	var direction:=Vector2.ZERO
	var walk:=-1
	var press_at:=-1
	tap(pad,serve,35.)
	for tick in 1300:
		if tick%interval==0:
			app.hud.frame=app.frame
			pad.sync(app)
			var panel=app._browser
			if panel.call and result.first<0:result.first=tick
			if press_at<0 and panel.call=="지금 탭":
				press_at=tick+lag
				grip=panel.grip if panel.grip else (-1 if n%3 else 1)
				x=656. if grip<0 else 752.
				result.signal=tick
			var way:int=panel.way if not together or press_at>=0 else -1
			if way!=last:
				var due:=tick+(lag if last<0 else stop)
				if queue:due=maxi(due,queue.back()[0])
				queue.append([due,way])
				last=way
		while queue and tick>=queue[0][0]:
			var arrow:int=queue.pop_front()[1]
			if arrow<0:
				if walk>=0:pad._event(["stop",1,0.,0.])
				walk=-1
				axis=Vector2.ZERO
			else:
				if walk<0:
					walk=tick
					if result.start<0:result.start=tick
					pad._event(["start",1,0.,0.])
				direction=Vector2(sin(arrow*PI/4.),cos(arrow*PI/4.)).rotated(offset)
				result.turns+=1
		# shell.html ignores less than 8 CSS px of displacement. Even on
		# a slow display, touch down and the button press can arrive together.
		if walk>=0 and (ramp==0 or (tick-walk)%interval==0):
			var travel:=amount if ramp==0 else amount*clampf(float(tick-walk)/ramp,0.,1.)
			var next:=direction*travel if travel*44.>=8. else Vector2.ZERO
			if not axis.is_equal_approx(next):
				axis=next
				pad._event(["steer",1,axis.x,axis.y])
				if result.steer<0:result.steer=tick
		if tick==press_at:
			result.press=tick
			pad._event(["down",2,x,317.,grip])
			result.accepted=app.game.held
		if press_at>=0 and tick==press_at+5:pad._event(["up",2,x,317.,grip,41.667])
		app.step()
		var f=app.frame
		if f.last and f.last.at==f.clock:
			if f.last.team==1:
				result.opp=f.last.kind
				result.target=tick
				result.height=f.ball.p.y
			elif result.target>=0:
				if f.last.player==0:
					result.hit=tick
					result.shot=f.eye.note
					result.speed=f.eye.speed
					result.path=app.game.leg.path.result
				else:result.end="partner"
				break
		if f.phase in ["point","end"]:
			result.end=app.game._last_error if app.game._last_error else app.game.dead.reason
			break
	return result

func collect(path:String,extra:bool):
	var out=FileAccess.open(path,FileAccess.WRITE)
	if not out:
		check(false,"cannot write "+path)
		return
	for n in (144 if extra else 120):
		if extra:
			for slow in [false,true]:
				for z in [[true,9,.86],[true,16,.73],[false,9,.86],[false,16,.73]]:
					out.store_line(JSON.stringify(attempt(n,z[0],z[1],z[2],slow,true)))
		else:
			for z in [[true,0,1.],[true,12,1.],[true,12,.75],[false,12,.75]]:
				out.store_line(JSON.stringify(attempt(n,z[0],z[1],z[2])))
		if n%4==0:out.flush()
	out.close()

func fixed(interval:int,skip_from:=-1)->Dictionary:
	var app=MatchInput.new(779837,1,12)
	var pad=Handset.new()
	pad._target=weakref(app)
	var trace:=[]
	var first:=-1
	var hits:=0
	tap(pad,-1,35.)
	for tick in 526:
		if tick%interval==0 and not (skip_from>=0 and tick>=skip_from and tick<skip_from+12):
			app.hud.frame=app.frame
			pad.sync(app)
			var panel=app._browser
			if first<0 and panel.call=="지금 탭":first=tick
			if first>=0 and tick<370:check(panel.call=="지금 탭","lost signal at "+str(tick))
		if tick==370:
			pad._event(["start",1,0.,0.])
			pad._event(["down",2,656.,317.,-1])
		if tick==375:pad._event(["up",2,656.,317.,-1,41.667])
		if tick==384:pad._event(["steer",1,-.7071,-.7071])
		if tick==441:pad._event(["stop",1,0.,0.])
		app.step()
		var f=app.frame
		if f.last and f.last.player==0 and f.last.at==f.clock:hits+=1
		trace.append([f.ball.p,f.ball.v,app.game.players[0].spot(),f.eye.note,f.eye.speed,f.phase,f.score.duplicate()])
	return {"first":first,"trace":trace,"hits":hits}

func _initialize():
	var args=OS.get_cmdline_user_args()
	if args.size()==2 and args[0] in ["--sample","--validation"]:
		collect(args[1],args[0]=="--validation")
	else:
		var base=fixed(2)
		var late=fixed(14)
		var paused=fixed(2,338)
		var blind=fixed(2,346)
		print("signal ticks ",[base.first,late.first,paused.first,blind.first]," hits ",base.hits)
		check(base.hits==2,"serve and return")
		check(late.first>=0 and late.first<base.first,"earlier cue")
		check(paused.first==base.first,"single dropped frame")
		check(base.first>=346 and base.first<358 and blind.first==358,"next display after the gap")
		check(base.trace==late.trace and base.trace==paused.trace and base.trace==blind.trace,"same inputs changed play")
		var clock_probe=Handset.new()
		for t in [0.,.12,.24]:clock_probe._observe_draw(t)
		check(is_equal_approx(clock_probe._stick_delay,.15),"slow sample cap")
		for t in [-1.,0.,.12,.13,.24]:
			clock_probe._observe_draw(t)
			check(clock_probe._stick_delay==0.,"retained slow samples after interrupt")
		for n in [6,38,86,118]:
			var r=attempt(n,true,12,1.)
			check(r.steer==r.press+14 and r.path=="in","delayed stick "+str(r))
	print("Stick start failures=",failures)
	quit(1 if failures else 0)
