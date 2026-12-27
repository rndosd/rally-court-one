extends "step_hint.gd"
## A flick commits a beginner to one approach. The left thumb can brake
## or reverse it while the right thumb keeps its original booking.

func approach(action:String,ticks:=18,scale:=1.)->Dictionary:
	var app=MatchInput.new(637,1,12)
	var pad=Handset.new()
	pad._target=weakref(app)
	tap(pad,-1,35.)
	var start:=-1
	var axis:=Vector2.ZERO
	var p=app.game.players[0]
	var leave:=Vector2.ZERO
	var result:={"extra":0.,"coast":0.}
	for tick in 650:
		app.hud.frame=app.frame
		pad.sync(app)
		var panel=app._browser
		if start<0 and panel.way>=0:
			start=tick+16
			axis=Vector2(sin(panel.way*PI/4.),cos(panel.way*PI/4.))
		if start>=0:
			var age:=tick-start
			if age==0:pad._event(["start",1,axis.x*scale,axis.y*scale])
			if age==3:tap(pad,-1,38.)
			if age==ticks:
				leave=p.spot()
				result.extra=app.game._extra_step
				pad._event(["stop",1,0.,0.,-1.,action=="cancel"])
			if age==ticks+3:
				if action in ["centre","retap"]:pad._event(["start",3,0.,0.])
				if action=="retap":pad._event(["stop",3,0.,0.])
				if action=="reverse":pad._event(["start",3,-axis.x,-axis.y])
				if action=="jump":pad._event(["jump"])
			if age==ticks+4 and action!="release":
				check(app.game._step_axis.is_zero_approx() or app.game._step_leg!=app.frame.legId,
					"old stride still active "+action)
				check(app._touch.pending and app.game.held,"lost right thumb "+action)
			if age==ticks+48:
				result.coast=(p.spot()-leave).dot(axis)
				return result
		app.step()
	check(false,"no arrow")
	return result

func _initialize():
	var args=OS.get_cmdline_user_args()
	if args.has("--sample"):
		var dest:=args.find("--sample")+1
		var out=FileAccess.open(args[dest],FileAccess.WRITE) if dest<args.size() else null
		if not out:
			quit(1)
			return
		for i in 72:
			for duration in [7,13,18,22,31,52]:
				short_ticks=duration
				var r=receive(1878021+i*773,1+i%2,12,"short")
				r.duration=duration
				out.store_line(JSON.stringify(r))
		out.close()
	else:
		var full:=approach("release")
		check(full.extra>.15 and full.extra<=.1951 and full.coast>1.,"missing stride "+str(full))
		for stop in ["centre","retap","reverse","cancel","jump"]:
			var cut:=approach(stop)
			check(cut.coast<full.coast-.5,stop+" ignored "+str(cut))
		for pair in [[7,1.],[52,1.],[18,.44]]:
			var normal:=approach("release",pair[0],pair[1])
			check(normal.extra==0.,"unexpected extra step "+str(pair))
		for id in [304586,311408,315956]:
			var moved:=receive(id,1,12,"short")
			check(moved.path=="in","missed short push "+str(moved))
			var other:=receive(id,1,12,"opposite")
			check(other.hit<0,"helped wrong direction "+str(other))
	print("Short step failures=",failures)
	quit(1 if failures else 0)
