extends SceneTree
## godot --headless --path pc -s ../tests/gaze_return.gd -- --studio
## Run fixed input branches, not just the pilot's original successful contacts.
const Round=preload("res://play/round.gd")
const Pilot=preload("res://play/pilot.gd")
const View=preload("res://arena/view.gd")
const App=preload("res://main.gd")
const Controls=preload("res://web/controls.gd")
const Handset=preload("res://web/handset.gd")
const STEP=Round.STEP
var failures:=0
var checks:=0

func _initialize():call_deferred("run")

func check(ok:bool,label:String):
	checks+=1
	if ok:return
	if failures<8:printerr("FAIL ",label)
	failures+=1

func visible(lens:View,ball:Vector3)->bool:
	var rel:=lens.basis.transposed()*(View.world(ball)-lens.position)
	if rel.z>=-.036:return false
	# 65 degrees vertical. 16:9 is narrower than 844x390 landscape.
	var screen:=Vector2(rel.x*9./16.,-rel.y)/(-rel.z*tan(deg_to_rad(65.)*.5))
	return absf(screen.x)<=.965 and absf(screen.y)<=.96

func comfort(lens:View,prior:Vector2):
	var speed:=lens.angular_speed
	check(speed.length()<= (3.161 if lens.stable else 4.721),"angular speed")
	check((speed-prior).length()/STEP<= (32.001 if lens.stable else 59.001),"angular acceleration")
	if lens.stable:check(lens.roll==0.,"stable roll")

# The assisted tap must actually be available. Passing cue.delta>0 alone
# doesn't establish reach, e.g. when a previous miss still locks the arm.
func tap(g:Round,side:int):
	var controls:=Controls.new()
	var host={"game":g,"frame":g.frame(),"state":"live","hud":{"touch_assist":true,"edge":0.,"vertical_edge":0.}}
	var event:=InputEventScreenTouch.new()
	event.position=Vector2(1320,760)
	for down in [true,false]:
		event.pressed=down
		controls.handle(host,event,true,side,0.)
	controls.step(host)
	check(g.released,"tap passed the timing gate")

func rally(i:int,until:int,at:=-1):
	# The same indexed games and pilot commands as gaze.gd.
	var g=Round.new({"practice":i%3==0,"size":2 if i%3==2 else 1,
		"level":[26,56,83,60,75][i%5],"seed":637+i,"auto":i%6!=4})
	var pilot=Pilot.new(1+i%3,331+i)
	var lenses=[View.new(),View.new()]
	lenses[1].stable=true
	for n in until+1:
		if n==at:tap(g,1)
		elif at<0 or n<at:pilot.tick(g)
		g.tick()
		var f=g.frame()
		if i==16 and n==at+8:
			check(f.last and f.last.at==f.clock and f.last.player==0 and f.last.kind=="drive","late block hit")
		if i==3 and n==824:check(f.last.at==f.clock and f.last.kind=="lift","lift after low drop")
		if i==7 and n==2028:check(f.last.at==f.clock and f.last.player==0,"wide low pickup")
		if i==40 and n==7594:
			check(f.cue.delta>0. and f.players[0].lock>f.clock+STEP,"save while recovering")
		if i==2 and n==756:check(f.last.at==f.clock and f.last.player==1,"partner behind")
		for lens:View in lenses:
			var before:=lens.angular_speed
			lens.update(f,STEP)
			comfort(lens,before)
			if i==16 and n>=at-2 or i==3 and n>=820 or i==7 and n==2028:
				check(visible(lens,f.ball.p),"clipped %d/%d stable=%s"%[i,n,lens.stable])
			if i==2 and n==756 or i==40 and n==7653:
				check(View.world(f.ball.p).z-lens.position.z>1. and absf(lens.look.x)<.35 and absf(lens.look.y)<.35,
					"stay facing the court on a passed shuttle")

func mobile(reverse:=false):
	var app=App.new()
	root.add_child(app)
	app.set_process(false)
	app.set_process_input(false)
	app._touch=Controls.new()
	app.hud.touch=true
	app.hud.touch_assist=true
	app.hud.direct_move=true
	app.settings.level=46
	var pad=Handset.new()
	pad._target=weakref(app)
	for moved in [false,true]:
		var trace:=PackedVector3Array()
		for stable in [false,true]:
			app.stage.view.stable=stable
			app.start(0,637)
			check(not app.game.automatic,"direct movement")
			pad._event(["down",12,687.,314.,-1])
			pad._event(["up",12,687.,314.,-1])
			var hit:=false
			var incoming:=0
			var approach:=0.
			var follow:=0.
			for n in 545:
				if moved and n==285:pad._event(["start",1,-.72,-.695])
				if moved and n==345:pad._event(["stop",1,0.,0.])
				if moved and reverse:
					if n==317:pad._event(["steer",1,.72,.695])
					if n==322:pad._event(["steer",1,-.72,-.695])
				if n==312:
					pad._event(["down",2,650.,321.,-1])
					pad._event(["up",2,650.,321.,-1])
				var lens=app.stage.view
				var before:Vector2=lens.angular_speed
				app._step()
				comfort(lens,before)
				var f=app.frame
				check(lens.roll==0.,"manual horizon rolled with the stick")
				# Integrate the full angular path, not just the start/end
				# difference. A quick reversal can end where it began.
				if moved and n>413 and n<=437:approach+=lens.angular_speed.length()*STEP
				if moved and n>437 and n<=461:follow+=lens.angular_speed.length()*STEP
				if stable:check(n<trace.size() and trace[n]==f.ball.p,"same shuttle path")
				else:trace.append(f.ball.p)
				if f.phase=="play" and f.receiver==0 and f.cue and f.cue.delta>0.:
					incoming+=1
					if moved:check(visible(lens,f.ball.p),"incoming high clear")
				if f.last and f.last.at==f.clock and f.last.player==0:
					check(visible(lens,f.ball.p),"service or return")
					var replay=app.replay.frames[n%app.replay.CAP].r
					var s=app.stage.stroke
					check(replay.v.basis==lens.basis and replay.s.grip==s.grip and replay.s.sweet==s.sweet,"recorded pose")
					if n>300:
						hit=true
						check(n==437 and f.last.side==-1 and f.last.kind=="drive","backhand block")
				if hit and n>=461:break
				if f.phase in ["point","end"]:break
			check(incoming>150 and hit==moved,"same tap, out of reach unless moving")
			if moved:
				print("Manual view stable=",stable," reverse=",reverse," degrees before/after=",rad_to_deg(approach),"/",rad_to_deg(follow))
				check(rad_to_deg(approach)<9. and rad_to_deg(follow)<13.,"camera whipping through contact")
	app.free()

func run():
	if "--studio" not in OS.get_cmdline_user_args():
		printerr("Pass -- --studio")
		quit(1)
		return
	mobile()
	mobile(true)
	rally(16,3596,3583)
	rally(16,3596,3582)
	rally(3,850)
	rally(7,2028)
	rally(40,7653)
	rally(2,756)
	print("Gaze return checks=",checks," failures=",failures)
	quit(1 if failures else 0)
