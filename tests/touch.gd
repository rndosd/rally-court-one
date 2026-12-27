extends SceneTree
## Inject screen events through Main._input and its fixed-tick update.
const App = preload("res://main.gd")
const Controls = preload("res://web/controls.gd")
const Handset = preload("res://web/handset.gd")
const RIGHT = Vector2(1425,780)
const LEFT = Vector2(175,780)
const JUMP = Vector2(1449,627)
const PAUSE = Vector2(800,70)
var app:App
var checks := 0
var failures := 0

func _initialize():
	call_deferred("run")

func check(ok:bool,what:String):
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ",what)

func finger(pos:Vector2,down:bool,index:=0,canceled:=false):
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = pos
	event.pressed = down
	event.canceled = canceled
	app._input(event)

func drag(pos:Vector2,index:=0):
	var event := InputEventScreenDrag.new()
	event.index = index
	event.position = pos
	app._input(event)

func tap(pos:Vector2,index:=0):
	finger(pos,true,index)
	finger(pos,false,index)

func incoming()->bool:
	var f := app.frame
	return f.phase=="play" and f.receiver==0 and f.cue!=null and f.cue.player==0

func ticks(n:int):
	for i in n:
		app._step()

func training(seed_n:int,lesson:=false):
	app.start(2,seed_n,lesson,false)
	var count := 0
	var previous := -1
	var up_at := -1
	for n in 9000:
		if app.game.is_over():break
		var f := app.frame
		if incoming() and f.legId!=previous and f.clock-f.since>=.19+(count%4)*.031:
			previous = f.legId
			count += 1
			finger(RIGHT,true)
			up_at = n + 8 + count%5
		if n==up_at:finger(RIGHT,false)
		app._step()
	print("TOUCH training ",seed_n," taps=",count," in=",app.game.successes,"/",app.game.tries)
	for card in app.game.contact_log:
		if not card.ok:print("miss ",card.why," ",card.incoming)
	check(app.game.is_over() and app.game.tries==(3 if lesson else 10),"set completed")
	check(count==app.game.tries and app.game.successes>=count-1,"tap returns")

func match_play(mode:int,seed_n:int):
	app.start(mode,seed_n)
	tap(RIGHT)
	var count := 0
	var previous := -1
	var up_at := -1
	var partner := -1
	var total := 0
	var longest := 0
	var streak := 0
	for n in 9000:
		var f := app.frame
		if f.phase=="end" or (count>=12 and (f.legId!=previous or f.phase=="point")):break
		if f.phase=="play" and f.receiver==0 and f.cue and f.cue.player==1 and partner!=f.legId:
			partner=f.legId
			tap(RIGHT,2)
			check(not app.game.held,"no shot on partner's turn")
		if f.phase=="point":streak=0
		if f.eye.pending:tap(LEFT)
		if incoming() and f.legId!=previous and f.clock-f.since>=.185+(count%5)*.022:
			previous = f.legId
			count += 1
			finger(LEFT,true)
			up_at = n + 9 + count%4
		if n==up_at:finger(LEFT,false)
		app._step()
		if app.game.contact_log.size()>total:
			total = app.game.contact_log.size()
			streak += 1
			longest=maxi(streak,longest)
	print("TOUCH match ",mode," taps=",count," contacts=",total," longest=",longest," best rally=",app.game.best)
	check(total>=3 and total<=count and longest>=3,"consecutive match contacts")
	if mode==1:check(partner>=0,"observed CPU partner defence")

func first_feed():
	app.start(2,637,true)
	for i in 550:
		if incoming() and app.frame.cue.press<.49:break
		app._step()
	check(incoming(),"first lesson cue")
	app.display()

func boundaries():
	app.start(0,637)
	tap(Vector2(-100,780))
	check(app.game.service_pending and not app.game.held,"ignore letterbox")
	finger(LEFT,true)
	finger(LEFT,false,0,true)
	check(app.game.service_pending and not app.game.held,"cancel serve")
	app.hud.edge=180.
	finger(Vector2(-100,780),true)
	check(app.game.held,"wide court edge accepts grip")
	finger(Vector2(-100,780),false,0,true)
	app.hud.edge=0.
	tap(RIGHT)
	check(not app.game.service_pending and not app._touch.pending,"tap serves")
	for i in 300:
		if app.frame.phase=="play":break
		app._step()
	tap(LEFT)
	check(not app.game.held and not app._touch.pending,"ignore opponent turn")

	first_feed()
	var touch = app._touch
	finger(LEFT,true,3)
	check(touch.pending and touch.active_side==app.frame.cue.side and app.game.held,"assist chooses visible grip")
	finger(RIGHT,true,4)
	drag(RIGHT+Vector2(-130,-80),4)
	finger(RIGHT,false,4)
	check(touch.stroke==3 and app.game.pull==Vector2.ZERO,"second finger cannot steer")
	var target := LEFT+Vector2(158,-102)
	drag(target,3)
	finger(target,false,3)
	check(touch.pending and touch.stroke==-1 and app.game.pull.x>.8 and app.game.pull.y>.65,"tap queues course and power")
	tap(RIGHT)
	check(touch.pending and touch.stroke==-1 and app.game.pull.x>.8,"duplicate tap ignored")
	for i in 180:
		app._step()
		if not touch.pending:break
	check(not app.game.held and not touch.pending and touch.active_side==0,"auto release")
	check(app.game.gesture.x>.8 and app.game.gesture.y>.65,"drag reaches normal gesture")
	for i in 1200:
		if app.game.tries>=2:break
		app._step()
	check(app.game.tries==2 and app.game.contact_log[1].response<0.,"no second return without input")

	first_feed()
	finger(RIGHT,true)
	finger(RIGHT,false,0,true)
	check(not touch.pending and not app.game.held,"system cancellation")
	finger(LEFT,true)
	tap(JUMP,1)
	check(touch.stroke==0 and app.game.players[0].jump,"jump preserves stroke ownership")
	tap(PAUSE,1)
	check(app.state=="pause" and not touch.pending and not app.game.held,"pause cancels pending")
	finger(LEFT,false)
	first_feed()
	tap(RIGHT)
	var dummy = app._dummy
	app._dummy=false
	app._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	app._dummy=dummy
	check(app.state=="pause" and not touch.pending and not app.game.held,"focus out cancels released tap")

	first_feed()
	finger(RIGHT,true)
	ticks(115)
	check(not touch.pending and touch.stroke==-1,"held finger consumed once")
	for i in 800:
		if incoming() and app.game.tries==1:break
		app._step()
	drag(LEFT)
	finger(LEFT,false)
	check(incoming() and app.game.tries==1 and not app.game.held and not touch.pending,"stale finger cannot steer next feed")
	tap(RIGHT)
	app.start(1,869)
	check(not touch.pending and not app.game.held and app.game.service_pending,"new game clears pending")

	first_feed()
	app.hud.touch_assist=false
	finger(LEFT,true)
	check(not touch.pending and app.game.held and app.game.side==-1,"manual grip")
	drag(RIGHT)
	ticks(60)
	check(app.game.held and app.game.side==-1,"manual crossing and timing")
	finger(RIGHT,false)
	check(not app.game.held and app.game.released,"manual release")
	app.hud.touch_assist=true

func two_thumbs():
	var pad=Handset.new()
	pad._target=weakref(app)
	app.home()
	app.do("directMove")
	app.start(0,637)
	var touch=app._touch
	check(not app.game.automatic and app.hud.touch_assist,"timing assist independent of manual movement")
	tap(LEFT)
	check(app.game.service_pending,"left court cannot serve in manual mode")
	pad._event(["start",7,0.03,-0.02])
	check(touch.stick==Vector2.ZERO and touch.mover==7,"stick centre and owner")
	pad._event(["down",10,490.,235.,-1])
	pad._event(["steer",7,1.,1.])
	pad._event(["start",8,-1.,0.])
	pad._event(["stop",8,0.,0.])
	check(touch.mover==7 and touch.stick.is_equal_approx(Vector2.ONE.normalized()),"bounded diagonal and third touch")
	pad._event(["cancel",10,490.,235.,-1])
	check(not app.game.held and touch.mover==7 and app.game.service_pending,"cancel stroke keeps stick")
	pad._event(["down",11,570.,260.,1])
	pad._event(["up",11,570.,260.,1])
	check(not app.game.service_pending and touch.mover==7,"thumb serves while moving")
	for n in 250:
		app._step()
		if app.game.phase=="play":break
	var player=app.game.players[0]
	var here:Vector2=player.spot()
	# The server keeps the planted foot until the service action finishes.
	for n in 80:
		if player.act.get("kind","")!="serve":break
		app._step()
	ticks(24)
	var travel:Vector2=player.spot()-here
	check(travel.x>.2 and travel.y>.2,"moves right and toward net during play")
	pad._event(["stop",7,0.,0.])
	ticks(2)
	check(touch.mover<0 and player.cx==0. and player.cz==0.,"release stick stops steering")
	for n in 450:
		if incoming():break
		app._step()
	check(incoming(),"manual singles incoming shuttle")
	if incoming():
		var button:int=-app.frame.cue.side
		pad._event(["down",21,550.,230.,button])
		pad._event(["start",20,-1.,0.])
		pad._event(["move",21,550.-button*56.,164.,button])
		ticks(3)
		check(app.game.side==button and player.cx<0. and app.game.pull.x*button<-.9 and app.game.pull.y>.9,"two simultaneous axes, initial grip locked")
		pad._event(["stop",20,0.,0.])
		check(app.game.held and touch.stick==Vector2.ZERO,"lifting stick keeps grip")
		pad._event(["up",21,550.-button*56.,164.,button])
		check(touch.pending and touch.stroke==-1 and touch.active_side==button,"manual grip and assisted release")
		pad._event(["start",20,-1.,0.])
		pad._event(["layout",true])
		check(app.state=="pause" and not touch.pending and touch.mover<0 and not app.game.held,"rotation cancels both")
		pad._event(["layout",false])
		check(app.state=="pause" and not app.hud.portrait,"rotation leaves match paused")
		app.do("directMove")
		check(app.game.automatic,"can switch back to one hand while paused")
		app.do("directMove")
	app.start(1,869)
	check(not app.game.automatic,"direct doubles")
	app.start(2,637)
	check(app.game.automatic,"training preserves auto steps")
	app._demonstrate(0)
	check(app.game.automatic,"demo keeps auto steps")

func manual_return():
	# Replay exactly the same service and single backhand tap twice. No
	# target lookup or autopilot. Only the 0.5 s left-thumb movement changes.
	var pad=Handset.new()
	pad._target=weakref(app)
	app.hud.touch_assist=true
	app.hud.direct_move=true
	app.settings.level=46
	for moved in [false,true]:
		app.start(0,637)
		var p=app.game.players[0]
		var start_pos:Vector2=p.spot()
		pad._event(["down",12,687.,314.,-1])
		pad._event(["up",12,687.,314.,-1])
		var hit:=false
		var travel:=0.
		var first:=-1
		for n in 545:
			if moved and n==285:pad._event(["start",1,-.72,-.695])
			if moved and n==345:pad._event(["stop",1,0.,0.])
			if n==312:
				check(app._touch.can_tap(app.frame),"show buttons before tapping")
				pad._event(["down",2,650.,321.,-1])
				pad._event(["up",2,650.,321.,-1])
				check(app._touch.pending and (app._touch.mover==1)==moved,"right tap independent of left")
			app._step()
			if n==415:travel=start_pos.distance_to(p.spot())
			var f=app.frame
			var way=pad.footwork(f,true)
			if way>=0 and first<0:
				first=n
				check(way==5 and f.clock-f.since>=.30,"delayed down-left cue for the left thumb")
			if n==312:check(way==5,"queued right tap leaves the left footwork cue visible")
			if n>312 and f.receiver==0 and f.cue!=null:
				check(not app._touch.can_tap(f),"never advertise a second stroke on the same shuttle")
			if n>300 and f.last and f.last.at==f.clock and f.last.player==0:
				hit=true
				check(f.last.side==-1 and f.last.kind=="drive" and f.eye.note=="블록","stationary tap is a backhand block")
				break
			if f.phase in ["point","end"]:break
		check(travel>2.5 if moved else travel<.001,"steps respond only to left thumb")
		check(hit==moved,"out of reach unless player steps back and left")
		check(first>=0 and first<312,"show direction before the tap")
		print("TOUCH fixed backhand tap, travel=",snappedf(travel,.001)," m hit=",hit)

func step_hint():
	var pad=Handset.new()
	var f={"clock":2.,"since":1.8,"phase":"play","receiver":0,"players":[{"x":0.,"z":-3.,"act":null}],
		"eye":{"held":false,"level":12},"cue":{"player":0,"x":0.,"z":-1.5,"press":.7}}
	for i in 8:
		var v:=Vector2.UP.rotated(i*PI/4.)*2.
		f.cue.x=v.x
		f.cue.z=-3.+.7-v.y
		check(pad.footwork(f,true)==i,"stick direction "+str(i))
	f.eye.level=46
	check(pad.footwork(f,true)<0,"club takes longer than beginner")
	f.clock=2.2
	f.cue.z=-2.30
	f.cue.x=.96
	check(pad.footwork(f,true)==2,"one step to the right")
	f.cue.x=.71
	f.cue.press=.42
	check(pad.footwork(f,true)==2,"hold a visible cue across the threshold")
	f.cue.x=.63
	check(pad.footwork(f,true)<0,"arriving cancels the cue")
	f.cue.x=1.1
	check(pad.footwork(f,true)<0,"too late to create a new direction")
	f.cue.press=.8
	check(pad.footwork(f,false)<0,"no cue with hints disabled")
	f.eye.level=85
	check(pad.footwork(f,true)<0,"expert reads the rally unaided")
	f.eye.level=12
	f.cue.player=1
	check(pad.footwork(f,true)<0,"leave the partner alone")
	f.cue.player=0
	f.cue.x=1.02
	f.eye.held=true
	check(pad.footwork(f,true)==2,"right thumb may press before movement")
	f.clock+=.15
	f.players[0].vx=4.
	check(pad.footwork(f,true)<0,"release before crossing a nearby contact")
	f.players[0].vx=-4.
	check(pad.footwork(f,true)==2,"running away still needs a direction")
	check(pad.footwork(f,false)<0 and pad._hint_at<0. and pad._brake_time==0.,"discard response after this approach")

func browser_gestures():
	var pad=Handset.new()
	pad._target=weakref(app)
	app.hud.touch_assist=true
	app.hud.direct_move=true
	var touch=app._touch
	# A blocked main thread can batch a long press or deliver a tap late.
	# Use DOM duration for power, still use the match tick for release.
	for duration in [35.,368.]:
		app.start(0,637)
		pad._event(["down",2,688.,323.,-1,0.])
		if duration<50.:ticks(15)
		pad._event(["up",2,694.,317.,-1,duration])
		check(is_equal_approx(app.game.held_seconds,duration*.001),"DOM time survives input batching")
		check(app.game.gesture==Vector2.ZERO,"tiny tap drift leaves course centred")
	app.start(0,637)
	pad._event(["start",1,-1.,0.])
	pad._event(["down",2,688.,323.,-1,0.])
	pad._event(["hidden"])
	check(app.state=="pause" and touch.mover<0 and pad._finger<0 and not app.game.held,"hidden page drops both thumbs")
	app.home()
	touch.menu=4
	app.hud.clicked="quick0"
	pad._event(["layout",true])
	check(touch.menu<0 and app.hud.clicked.is_empty(),"rotation during a menu press clears its owner")
	pad._event(["layout",false])
	app.start(0,637)
	pad._event(["down",3,688.,323.,-1,0.])
	pad._event(["up",3,688.,323.,-1,40.])
	for i in 400:
		app._step()
		if incoming():break
	check(incoming(),"jump fixture")
	if not incoming():return
	app.hud.frame=app.frame
	pad._event(["start",1,-.7,-.7])
	pad._event(["down",2,650.,320.,-1,0.])
	pad._event(["jump"])
	check(app.game.players[0].jump and touch.mover==1 and touch.stroke==1002,"jump while steering and holding")
	pad._event(["up",2,650.,320.,-1,42.])
	pad._event(["down",3,750.,320.,1,0.])
	check(pad._finger<0 and touch.pending and touch.active_side==-1,"duplicate rejected without reserving another thumb")
	pad._event(["hidden"])

func partner_handoff():
	# A queued right-thumb stroke must be cancelled when the partner
	# takes the shuttle. The left thumb keeps steering on that same tick.
	var pad=Handset.new()
	pad._target=weakref(app)
	app.hud.direct_move=true
	app.hud.touch_assist=true
	app.settings.level=46
	app.start(1,637)
	var g=app.game
	var p=g.players[0]
	var mate=g.players[1]
	g.service_pending=false
	p.x=0.
	p.z=-3.45
	p.feet.reset(p.spot())
	mate.x=-2.5
	mate.z=-1.
	mate.feet.reset(mate.spot())
	g._send(g.players[2],{"kind":"swing","style":"clear","tip":Vector3(-1.45,2.13,3.6),
		"side":1,"aimX":.31,"quality":.94,"base":1.,"power":.89,"error":.0,"over":true})
	app.frame=g.frame()
	pad._event(["start",1,-.7,.71])
	pad._event(["down",2,750.,320.,1])
	pad._event(["up",2,750.,320.,1,38.])
	check(incoming() and g.held and app._touch.pending,"queued doubles stroke")
	var axis:Vector2=app._touch.stick
	for i in 150:
		app._step()
		if mate.lead:break
	check(mate.lead and g.held,"partner takes the next return")
	app._step()
	check(not g.held and not app._touch.pending,"handoff cancels stroke")
	check(not g.automatic and app._touch.mover==1 and Vector2(p.cx,p.cz).is_equal_approx(axis),
		"handoff preserves left thumb on cancellation tick")

func css_resize():
	# At the pixel cap, two CSS sizes can share one WebGL backing size.
	# Both the short hint and swipe sensitivity must follow the CSS size.
	var pad=Handset.new()
	pad._target=weakref(app)
	app._adaptive=preload("res://web/display.gd").new()
	app._browser={"courtCSSWidth":800,"courtCSSHeight":450,"courtNativePixels":398112,
		"courtSurfaceTier":null,"courtCoachLeft":32.}
	for w in [800,480,800]:
		app._browser.courtCSSWidth=w
		app._browser.courtCSSHeight=w*9./16.
		app._browser.courtCoachLeft=maxf(w*.04,5.)
		pad._event(["viewport"])
		check(app.hud.touch_width==w,"same backing updates thumb space")
		check(is_equal_approx(app.hud.coach_left,w*.04),"same backing updates foot guide")
		check(is_equal_approx(app._touch.sensitivity,1.584*w/1600.),"same backing updates swipe scale")
	app._browser=null
	app._adaptive=null

func run():
	app=App.new()
	root.add_child(app)
	app.set_process(false)
	app.set_process_input(false)
	app._touch=Controls.new()
	app.hud.touch=true
	app.hud.touch_assist=true
	boundaries()
	training(637,true)
	training(637)
	training(869)
	match_play(0,637)
	match_play(1,869)
	two_thumbs()
	step_hint()
	manual_return()
	browser_gestures()
	partner_handoff()
	css_resize()
	print("TOUCH checks=",checks," failures=",failures)
	quit(1 if failures else 0)
