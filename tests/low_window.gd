extends "step_hint.gd"
## Send a first tap on each 120 Hz tick between the overhead and low
## release windows. Compare it with waiting for the normal low prompt.

func cross_window(seed_n:int,delay:int,offset:int,swipe:bool,cancel:=false)->Dictionary:
	var app=MatchInput.new(seed_n,1,12)
	var pad=Handset.new()
	pad._target=weakref(app)
	var queue:=[]
	var axis:=-1
	var moving:=false
	var start:=-1
	var tapped:=false
	var first:=-1
	var result:={}
	tap(pad,-1,35.)
	for tick in 800:
		var f=app.frame
		if f.phase=="play" and f.receiver==0 and f.cue:
			app.hud.frame=f
			pad.sync(app)
			var panel=app._browser
			if delay>0 and panel.way!=axis:
				axis=panel.way
				queue.append([tick+delay,axis])
			if queue and tick==queue.front()[0]:
				var way:int=queue.pop_front()[1]
				if way<0:pad._event(["stop",1,0.,0.])
				else:pad._event(["steer" if moving else "start",1,sin(way*PI/4.),cos(way*PI/4.)])
				moving=way>=0
			if panel.call=="지금 탭" and first<0:first=tick
			if first>=0 and not tapped:check(panel.call=="지금 탭","first tap flickered "+str(tick))
			if start<0 and f.cue.mode=="over" and f.cue.press<-.066:start=tick
			if start>=0 and not tapped and tick>=start+offset:
				var face:int=panel.grip if panel.grip!=0 else 1
				if swipe:lift(pad,face)
				else:tap(pad,face,38.)
				tapped=true
				check(app.game.held and app._touch.pending,"first tap not queued")
				tap(pad,-face,180.)
				check(app.game.side==face and not app._touch.can_tap(f),"second tap changed grip")
				if cancel:
					app._touch.clear()
					check(not app.game.held and not app._touch.pending,"cancel pending")
					return {"cancelled":true}
			elif tapped:
				check(not app._touch.can_tap(f),"repeat stroke")
				if app.game.held:check(panel.call=="예약","missing booking")
				elif not result:
					check(f.cue.mode=="low","early overhead swing")
					check(is_equal_approx(app.game.held_seconds,.115 if swipe else .038),"press grew while waiting")
					result={"release":tick,"grip":app.game.side,"drag":app.game.gesture}
		app.step()
		var now=app.frame
		if now.last and now.last.at==now.clock and now.last.team==0 and now.last.kind!="serve":
			result.hit=tick
			result.velocity=now.ball.v
			result.path=app.game.leg.path.result
			return result
		if now.phase in ["point","end"]:
			result.error=now.eye.card.why
			return result
	return result

func _initialize():
	for pair in [[637,22],[490069,12]]:
		for swipe in [false,true]:
			var low:=cross_window(pair[0],pair[1],8,swipe)
			check(low.get("path","")=="in","low reference "+str(low))
			for tick in 8:
				var queued:=cross_window(pair[0],pair[1],tick,swipe)
				check(queued==low,"changed low contact "+str([pair,swipe,tick,queued,low]))
	check(cross_window(637,0,0,false).get("error")=="far","stationary player reached a wide shot")
	check(cross_window(637,22,0,false,true).get("cancelled",false),"missing cancel")
	var pad:=Controls.new()
	var f={"phase":"play","receiver":0,"legId":9,"cue":{"player":0,"mode":"over","press":-.075,"lowTime":.24},
		"eye":{"level":46,"practice":false,"auto":false}}
	check(pad.can_tap(f),"club return")
	for field in ["auto","practice"]:
		f.eye[field]=true
		check(not pad.can_tap(f),"unexpected bridge "+field)
		f.eye[field]=false
	f.eye.level=85
	check(not pad.can_tap(f),"advanced return")
	f.eye.level=12
	f.cue.lowTime=-.01
	check(not pad.can_tap(f),"expired low contact")
	print("Low return window failures=",failures)
	quit(1 if failures else 0)
