extends SceneTree
## Give the same input tape to the regular event handler and render loop.
## Times are quantized to the first display frame after each command. This
## models polling delay only, without sleeping or measuring a particular PC.
const App=preload("res://main.gd")
const Round=preload("res://play/round.gd")
const Pilot=preload("res://play/pilot.gd")
var app:App
var feeds:=[]
var checks:=0
var failures:=0

func check(ok:bool,label:String):
	checks+=1
	if not ok:
		failures+=1
		if failures<10:printerr("FAIL ",label)

func _initialize():
	call_deferred("run")

func tape():
	var g=Round.new({"practice":true,"adaptive":false,"level":46,"seed":637})
	var pilot=Pilot.new(0,637)
	for i in range(120*75):
		if g.phase=="play" and g.receiver==0 and g.tries==feeds.size():
			feeds.append(roundi(g.since*120.))
		pilot.tick(g)
		g.tick()
		if g.is_over():break
	check(g.successes==10,"reference 10 feeds")
	check(feeds.size()==10 and pilot.trace.size()==20,"ten feed windows")
	return pilot.trace

func dispatch(cmd:Array):
	var mouse=InputEventMouseButton.new()
	mouse.button_index=MOUSE_BUTTON_LEFT if cmd[2]==1 else MOUSE_BUTTON_RIGHT
	mouse.pressed=cmd[1]=="down"
	Input.parse_input_event(mouse)
	Input.flush_buffered_events()

func trial(rate:int,commands:Array,relative:=false):
	app.settings.adaptive=false
	app.settings.level=46
	app.start(2,637)
	var i:=0
	var hits:={}
	var shown:={}
	var max_err:=.0
	var worst_late:=0
	var clip:=0
	var displayed:=-1
	var delayed:=0
	for n in range(75*rate):
		if app.state=="score":break
		var tick=roundi(app.game.clock*120.)
		check(tick==floori(float(n*120)/rate+.000001),"clock drift at %d Hz, frame %d"%[rate,n])
		while i<commands.size():
			var due:int=commands[i][0]
			if relative:
				var feed:=i>>1
				if app.game.tries!=feed or app.game.phase!="play" or app.game.receiver!=0:break
				due+=roundi(app.game.since*120.)-feeds[feed]
			if due*rate>n*120:break
			worst_late=maxi(worst_late,tick-due)
			dispatch(commands[i])
			i+=1
		app._process(1./rate)
		var f=app.hud.frame
		var seen:=roundi(f.clock*120.)
		var age:=roundi(app.frame.clock*120.)-seen
		check(seen>=displayed and age>=0,"monotone, observed samples")
		displayed=seen
		if age>0 and absf(f.since-f.clock)>.0001:
			check(age<=4 and f.legId==app.frame.legId and f.receiver==1,"bounded follow-through")
			delayed+=1
		if age>0:
			var snap=app.replay.frames[(app.replay.ticks-1-age)%app.replay.CAP]
			check(snap.f.clock==f.clock and app.stage.racket.sweet_spot.is_equal_approx(snap.r.s.sweet)
				and app.stage.racket.grip.is_equal_approx(snap.r.s.grip) and app.stage.cam.position.is_equal_approx(snap.r.v.position),
				"rendered hand, racket and camera agree with replay")
		if f.phase!="play" or not f.last or f.last.player!=0:continue
		hits[f.legId]=true
		if absf(f.last.at-f.clock)>.0001:continue
		shown[f.legId]=true
		max_err=maxf(max_err,app.stage.shuttle.position.distance_to(app.stage.view.world(f.ball.p)))
		if not Rect2(0,0,1600,900).has_point(app.hud.cork_pos):clip+=1
	var scores:=[]
	var quality:=0.
	var errs:=[]
	for c in app.game.contact_log:
		scores.append(c.style)
		quality+=c.accuracy
		errs.append(roundi(c.error*1000.))
	check(i==commands.size(),"tape consumed")
	check(app.state=="score" and app.game.tries==10 and app.drills.size()==10,"ten trials")
	check(hits.size()==shown.size() and shown.size()==10,"each contact rendered at %d Hz"%rate)
	check(clip==0 and max_err<.0001,"contact visible and synchronized")
	check(worst_late<=ceili(120./rate),"input delay within display interval")
	check(app.game.successes>=9 and quality>8.3,"small polling shifts remain playable")
	print("%3d Hz · %d/10 in · %d/%d shown · quality %.2f%% · extra wait ≤%d ticks · errors ms "%[
		rate,app.game.successes,shown.size(),hits.size(),quality*10.,worst_late],errs)
	if rate==15:check(delayed>0,"exercised a slow follow-through")
	return [scores,errs]

func run():
	app=App.new()
	root.add_child(app)
	app.set_process(false)
	app.set_process_input(true)
	var commands=tape()
	var ref=trial(120,commands)
	for rate in [15,20,28,30,60,144]:
		var observed=trial(rate,commands)
		if rate>120:check(ref==observed,"same tick input at 144 Hz")
	# One polling tick can alter a lift and shift the next feed by a second.
	# Also play the original gestures relative to each actual feed, keeping
	# polling delay. No strike time, score or trajectory is injected.
	for rate in [24,25]:trial(rate,commands,true)
	print("Cadence · ",checks," checks · ",failures," failures")
	quit(int(failures>0))
