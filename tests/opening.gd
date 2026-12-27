extends "step_hint.gd"
## Real serve, delayed read, plant, backswing and launch. In the 2–0
## fixture only the scoreboard and stroke count differ from the opener.
const Reader=preload("res://read/defender.gd")

func answer(seed_n:int,size:int,level:int,assisted:bool,auto_feet:bool,later:bool)->Dictionary:
	var app=MatchInput.new(seed_n,size,level)
	app.hud.touch_assist=assisted
	app.game.automatic=auto_feet
	if later:app.later_serve()
	var pad=Handset.new()
	pad._target=weakref(app)
	var expected:=""
	var delayed:=0
	var pose:={}
	if auto_feet and assisted:
		# Assisted automatic play has no DOM grip buttons.
		var event=InputEventScreenTouch.new()
		event.index=2
		event.position=Vector2(1200,780)
		for down in [true,false]:
			event.pressed=down
			app._touch.handle(app,event)
	else:tap(pad,-1,35.)
	check(not app.game.service_pending,"missing serve")
	for tick in 510:
		app.step()
		var f=app.frame
		if f.phase!="play":continue
		if f.receiver==0:
			check(delayed==Reader.DELAY,"serve observation "+str(delayed))
			check(expected==f.last.kind,"prepared "+expected+" launched "+f.last.kind)
			return {"kind":f.last.kind,"clock":f.clock,"pose":pose,"where":f.ball.p,"v":f.ball.v}
		for p in app.game.teams[1]:
			if f.clock-f.since<Reader.REACTION-1e-6:
				if p.id==size:delayed+=1
				check(not p.lead and not p.plan,"early service read")
				continue
			if not p.lead:continue
			var a=p.act
			if not a.get("waiting",false):continue
			if expected.is_empty():
				expected=a.style
				pose={"from":a.from,"to":a.to,"at":a.at,"side":a.side,"tip":a.tip,"air":a.air}
			check(expected==a.style,"changed stroke during the wind-up")
			check(a.at==pose.at and a.tip==pose.tip,"moved contact")
	check(false,"no first return "+str(seed_n))
	return {}

func _initialize():
	for item in [[481731,1,"smash"],[484384,2,"smash"],[504471,1,"drop"],[480594,2,"clear"],[480973,1,"lift"]]:
		var seed_n:int=item[0]
		var size:int=item[1]
		var offer=answer(seed_n,size,12,true,false,false)
		var unaided=answer(seed_n,size,12,false,false,false)
		check(unaided.get("kind")==item[2],"unassisted "+str(item))
		if item[2]=="smash":
			check(offer.get("kind")=="clear" and offer.get("pose")==unaided.get("pose"),"opening preparation "+str(item))
			check(offer.get("where")==unaided.get("where") and offer.get("v")!=unaided.get("v"),"clear flight "+str(item))
		else:
			check(offer==unaided,"unrelated first shot changed "+str(item))
		if size==1:
			check(answer(seed_n,size,12,true,false,true)==unaided,"later service "+str(item))
	for level in [30,46,85]:
		check(answer(481731,1,level,true,false,false)==answer(481731,1,level,false,false,false),"other preset "+str(level))
	check(answer(481731,1,12,true,true,false)==answer(481731,1,12,false,true,false),"automatic feet")
	print("Opening service failures=",failures)
	quit(1 if failures else 0)
