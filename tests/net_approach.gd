extends "rally_hint.gd"
## Short net shots. Isolate the requested speed at the same feet, then
## play complete points using only the directions and taps on screen.
const SPEED:=5.23
const FORWARD:=Vector2(0.,1.)
const GAP:=4.5
const TESTS:=[
	# Seed, both thumbs at once, slower reaction, minimum good returns.
	[3366407,false,false,8],
	[3374366,true,false,8],
	[3395590,false,false,4],
	[3431595,true,true,8],
]

func sample(shot:String,stick:Vector2,config:Dictionary)->Vector2:
	var game=Round.new({"level":config.get("level",12),"auto":false,"practice":config.get("drill",false)})
	game.assist=config.get("assist",true)
	game.receiver=0
	game.leg={"kind":shot}
	game.clock=10.
	var p=game.players[0]
	p.lead=true
	p.jump_at=9.96 if config.get("air",false) else -5.
	var to:Vector2=p.spot()+config.get("direction",FORWARD)*config.get("gap",GAP)
	var guide:={"p":Vector3(to.x,1.,to.y+.735),"delta":config.get("time",.55)}
	game.steer(stick,config.get("touch",true))
	var velocity:=Vector2.ZERO
	for i in range(config.get("ticks",18)):
		var input:=stick*SPEED
		if i>0 and config.has("then"):input=config.then*SPEED
		velocity=game._finish_step(p,input,to,guide,SPEED)
		game.clock+=Round.STEP
	return velocity

func same(stick:Vector2,config:Dictionary={}):
	check(sample("net",stick,config)==sample("lift",stick,config),"extra step "+str([stick,config]))

func recorded_run():
	# Recorded on 76a6de6. No cue can move the release or the tap in
	# this test. The first player used to miss after the short reply.
	var app=MatchInput.new(3366407,1,12)
	var pad=Handset.new()
	pad._target=weakref(app)
	var user=Thumbs.new(3366407,false,false)
	user.queue=[
		[294,"walk",Vector2(-.558487892,-.724482536)],
		[377,"walk",Vector2(-.907197118,-.117375955)],
		[385,"walk",Vector2.ZERO],[418,"tap",-1],
		[622,"tap",1],[622,"walk",Vector2(.749577582,.570680141)],
		[703,"walk",Vector2.ZERO],
	]
	var shots:=[]
	tap(pad,-1,35.)
	for tick in 820:
		user.act(tick,pad,self)
		app.step()
		var f=app.frame
		if f.last and f.last.at==f.clock:
			shots.append([f.last.player,f.last.kind,app.game.leg.path.result])
			if shots.size()==5:break
	check(user.queue.is_empty(),"unused movement")
	check(shots.size()==5 and shots[3]==[1,"net","in"] and shots[4]==[0,"save","in"],
		"recorded approach "+str(shots))

func diagonal():
	# Neither axis alone asks for a step. The first direction should
	# survive a stationary frame, then release as soon as we brake.
	for axis in [[.79,1.08,1],[-.79,1.08,7],[.84,.455,3],[-.84,.455,5]]:
		var pad=Handset.new()
		var f={"phase":"play","receiver":0,"clock":1.5,"since":1.,"eye":{"level":12},
			"cue":{"player":0,"duration":1.7,"press":1.1,"x":axis[0],"z":axis[1]-3.},
			"players":[{"x":0.,"z":-3.,"act":null}]}
		for i in 8:
			check(pad.footwork(f,true)==axis[2],"diagonal flicker "+str(axis))
			f.clock+=Round.STEP
		f.players[0].vx=3.*signf(axis[0])
		f.players[0].vz=3.*signf(axis[1]-.735)
		# Accelerate into the diagonal for 80 ms from a standstill.
		f.players[0].x+=f.players[0].vx*.04
		f.players[0].z+=f.players[0].vz*.04
		f.clock+=.08
		check(pad.footwork(f,true)==-1,"brake "+str(axis))
		f.players[0].vx=0.
		f.players[0].vz=0.
		check(pad.footwork(f,true)==-1,"repeat arrow after stopping")
		pad.footwork(f,false)
		f.players[0].x=0.
		f.players[0].z=-3.
		f.eye.level=46
		check(pad.footwork(f,true)==-1,"unexpected club arrow")
		f.eye.level=12
		f.cue.x=.70
		f.cue.z=-1.96
		check(pad.footwork(f,true)==-1,"already in range")
	for both in [true,false]:
		for shot in [[3447892,false,2],[3411508,true,8]]:
			var r:=rally(shot[0],2,shot[1],both)
			check(r.steps.size()>shot[2] and r.steps[shot[2]].way>=0 and r.steps[shot[2]].result=="in",
				"diagonal return "+str(r))

func _initialize():
	recorded_run()
	diagonal()
	var idle:=Vector2.ZERO
	same(idle)
	same(-FORWARD)
	same(Vector2.RIGHT)
	same(FORWARD*.38)
	same(FORWARD.rotated(1.02))
	for conf in [{"air":true},{"touch":false},{"level":46},{"level":85},{"drill":true},{"assist":false},
			{"gap":.87},{"time":1.28},{"time":.09},{"ticks":3},{"then":idle},{"then":-FORWARD},
			{"direction":-FORWARD}]:
		same(FORWARD,conf)
	var fast:=sample("net",FORWARD,{})
	check(fast.length()>SPEED+.45 and fast.length()<=SPEED+.5701,"run upper bound")
	var mid:=sample("net",FORWARD,{"ticks":10})
	check(mid.length()>SPEED+.01 and mid.length()<fast.length(),"gradual approach")
	var ease:=sample("net",FORWARD,{"time":.18})
	check(ease.length()>SPEED and ease.length()<fast.length()-.10,"ease before hitting")
	for side in [-1.,1.]:
		var angled:=FORWARD.rotated(side*.37)
		var a:=sample("net",angled,{})
		var b:=sample("lift",angled,{})
		check(a.length()>b.length() and absf(a.angle_to(b))<.00001,"preserve stick heading")
	for conf in TESTS:
		var r:=rally(conf[0],1,conf[2],conf[1])
		check(r.returns>=conf[3],"short reply "+str(r))
	print("Approach failures=",failures)
	quit(1 if failures else 0)
