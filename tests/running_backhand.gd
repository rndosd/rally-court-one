extends "step_hint.gd"
## Reproduce one running backhand, changing only when the thumbs
## start, the time the button is held, and the vertical drag.

func play_at(start:int,duration:=5,up:=false,action:="normal")->Dictionary:
	var app=MatchInput.new(7296786,1,12)
	var pad=Handset.new()
	pad._target=weakref(app)
	var dir:=Vector2(-.608497,-.793556)*.73
	var face:=1 if action=="wrong" else -1
	var x:=752. if face==1 else 656.
	var dest:=270. if up else 317.
	var r:={"start":start,"held":duration,"lift":up,"hit":-1,"path":""}
	tap(pad,1,35.)
	for tick in 850:
		if tick%8==0:
			app.hud.frame=app.frame
			pad.sync(app)
		var age:=tick-start
		var walk_age:=age+8 if action=="step_first" else age
		if walk_age==0:
			pad._event(["start",1,0.,0.])
		if age==0:
			pad._event(["down",2,x,317.,face])
			check(app.game.held and app._touch.pending,"booking "+str(r))
		if age==3 and up:pad._event(["move",2,x,dest,face])
		if age==duration:
			pad._event(["up",2,x,dest,face,duration*1000./120.])
			if action=="cancel":app._touch.clear()
		if walk_age in [8,16] and action!="still":
			var amount:=.5 if walk_age==8 else 1.
			pad._event(["steer",1,dir.x*amount,dir.y*amount])
		if tick==501:pad._event(["stop",1,0.,0.])
		app.step()
		var f=app.frame
		if f.last and f.last.at==f.clock and f.last.player==0 and f.last.kind!="serve":
			var a=app.game.players[0].act
			check(r.hit<0 and a.side==face,"changed grip or repeated contact")
			check(a.tip.distance_to(f.ball.p)<.001,"missed the string bed")
			check(a.from.distance_to(a.to)<=(a.at-a.start)*5.37+.00001,"exceeded stride")
			r.hit=tick
			r.shot=f.eye.note
			r.speed=f.eye.speed
			r.velocity=f.ball.v
			r.tip=a.tip
			r.path=app.game.leg.path.result
			if action!="feedback":return r
		if f.phase in ["point","end"]:
			r.why=f.eye.card.why
			if action=="feedback":r.message=PhoneHUD.miss_hint(f.eye)
			break
	return r

func _initialize():
	var args=OS.get_cmdline_user_args()
	if args.size()==2 and args[0]=="--sample":
		var out=FileAccess.open(args[1],FileAccess.WRITE)
		if not out:
			quit(1)
			return
		for tick in range(423,435):
			for held in [5,20,30,40,50,66]:
				for up in [false,true]:
					out.store_line(JSON.stringify(play_at(tick,held,up)))
			out.flush()
		out.close()
	else:
		var previous:=play_at(424)
		check(previous.hit==510 and previous.path=="in","reference")
		for start in range(425,429):
			var block:=play_at(start)
			var lifted:=play_at(start,5,true)
			check(block.hit>=previous.hit and block.hit<=previous.hit+1,"discontinuous contact "+str(block))
			check(block.path=="in" and block.shot=="블록","lost plant "+str(block))
			check(lifted.path=="in" and lifted.shot=="하이 클리어","lost lift "+str(lifted))
			if block.hit>=0 and previous.hit>=0:
				check(block.tip.y<=previous.tip.y and block.tip.y>=Round.OVERHEAD_HEIGHT,"raised contact")
				check(lifted.get("tip") == block.tip and lifted.velocity!=block.velocity,"drag changed contact")
			previous=block
		var low:=play_at(429)
		check(low.hit==526 and low.path=="net","low block "+str(low))
		for start in [429,430]:
			var feedback:=play_at(start,5,false,"feedback")
			check(feedback.get("message","").contains("이동"),"net hint "+str(feedback))
			check(play_at(start,5,false,"step_first").path=="in","early step "+str(start))
		var save:=play_at(431)
		check(save.hit==533 and save.shot=="슈퍼 세이브","late save "+str(save))
		check(play_at(434).hit<0,"late approach")
		for action in ["wrong","cancel","still"]:
			var rejected:=play_at(425,5,false,action)
			check(rejected.hit<0,action+" returned "+str(rejected))
			if action=="wrong":check(rejected.get("why")=="side","grip gate")
	print("Running backhand failures=",failures)
	quit(1 if failures else 0)
