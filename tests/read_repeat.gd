extends SceneTree
## godot --headless --path pc -s ../tests/read_repeat.gd -- --studio
## Same mouse events as read_capture.gd, continued across points in a real
## singles match. Never inject trust. Disable reads at just one target press
## per control run, because an earlier difference can change the next rally.
const App=preload("res://main.gd")
const Feint=preload("feint.gd")
const Review=preload("res://play/review.gd")
const SEED=637
const LEVEL=52
const HZ=120
var app:App
var checks:=0
var failures:=0
var trace=[]
var downs=[]
var hits=[]

func _initialize():call_deferred("run")

func check(ok:bool,label:String):
	checks+=1
	if ok:return
	if failures<16:printerr("FAIL repeat ",label)
	failures+=1

func record():
	var g=App.Round.new({"seed":SEED,"level":LEVEL})
	g.live_match=true
	g.reading=true
	var pilot=Feint.new(1,SEED)
	pilot.flip=4
	for k in 4000:
		pilot.tick(g)
		g.tick()
		var s=g.step_result
		if s and s.at==g.clock:
			downs.append(roundi(g.last_down*HZ))
			hits.append(k)
			if hits.size()==7:
				trace=pilot.trace
				return

func send(cmd:Array):
	match cmd[1]:
		"down","up":
			var e=InputEventMouseButton.new()
			e.button_index=MOUSE_BUTTON_LEFT if cmd[2]>0 else MOUSE_BUTTON_RIGHT
			e.pressed=cmd[1]=="down"
			app._input(e)
		"drag":
			var e=InputEventMouseMotion.new()
			e.screen_relative=cmd[2]
			app._input(e)
		"jump":
			var e=InputEventKey.new()
			e.pressed=true
			e.keycode=KEY_SPACE
			app._input(e)

func disable_reading():
	app.do("settings")
	app.do("opt_reading1")
	app.do("back")
	app.do("resume")
	check(app.state=="live" and not app.game.reading,"settings switch")

func committed(index:int)->bool:
	return index<6

func scan(off:int)->Dictionary:
	app.settings.reading=true
	app.start(0,SEED)
	var g=app.game
	var limit=7 if off<0 else off+1
	var cursor=0
	var shots=[]
	var contact={}
	var flight=PackedVector3Array()
	var stance=PackedVector3Array()
	var peak=0.
	var load_at=-1
	var trust=0.
	var shoes={}
	for k in range(hits[limit-1]+400):
		if k==downs[shots.size()]:
			if off==shots.size():disable_reading()
			peak=0.
			load_at=-1
			trust=g.reader.trust[1]
			shoes={}
		while cursor<trace.size() and trace[cursor][0]==k:
			send(trace[cursor])
			cursor+=1
		app._step()
		app.pickup=[]
		app.contact_sample={}
		var f=app.frame
		flight.append(f.ball.p)
		flight.append(f.ball.v)
		var human=f.players[0]
		stance.append(Vector3(human.x,human.y,human.z))
		var i=shots.size()
		if k<downs[i]:continue
		var p=f.players[1]
		if k<=hits[i]:
			shoes[f.clock]=p.feet
			if g.reader.offset>0.:
				if load_at<0:load_at=k
				peak=maxf(peak,g.reader.offset)
		var s=f.eye.step
		if not s or (s.at!=f.clock and contact.is_empty()):continue
		if s.at==f.clock:
			check(k==hits[i] and f.last.player==0,"exact return")
			check(s.trust_after==s.trust_before and s.ended_at<0.,"unsettled contact")
			contact={"x":p.x,"tip":f.ball.p,"velocity":f.ball.v,"side":f.last.side,
				"hold":roundi((f.eye.release_at-f.eye.press_at)*HZ),"step":s}
		if s.ended_at<0.:
			check(g.reader.trust[1]==trust,"no in-flight learning")
			continue
		check(s.ended_at==g.clock and s.at==contact.step.at,"one settled outcome")
		check(contact.step.ended_at<0. and contact.step.trust_before==contact.step.trust_after,"frozen launch")
		var clip=app.replay.match_clips().back()
		var report=Review.analyze(clip.list,clip.index)
		check(report.step==s and report.ended_at==report.end,"settled replay")
		check(report.impact==Vector2(contact.tip.x,contact.tip.z),"impact in replay")
		check(s.returned_by==1 or (f.dead and f.dead.winner==0),"real CPU return or our point")
		if i>=3:
			var up=Review.locate(clip.list,clip.list[clip.index].f.eye.release_at)
			check(up>=0 and report.reverse==up+1 and report.shown==1,"right until release")
		if s.first>=0.:
			check(report.onset>=0 and report.onset<clip.index,"first and contact share clip")
			check(clip.list[report.onset].f.players[1].feet==shoes.get(s.first),"live and replay shoes")
		else:check(report.onset<0,"no invented first step")
		# Offset is a recovery target shift, not actual displacement. The
		# latter is measured independently against the no-read run.
		var decision=load_at+1-roundi(s.perceived*HZ) if load_at>=0 else -1
		shots.append({"impact":contact,"result":s,"peak":peak,"extra":decision,"switch":trust})
		if i==off or off<0:
			print("shot=",i+1," ",s.verdict," tick=",hits[i]," hold=",contact.hold," trust=",trust,
				"->",g.reader.trust[1]," extra_ticks=",decision," target_peak_mm=%.2f"%(peak*1000.),
				" first_ms=",roundi((s.first-s.at)*1000.) if s.first>=0. else "none",
				" dx_mm=%.3f"%(1000.*s.dx)," returned_by=",s.returned_by)
		if shots.size()==limit:break
		contact={}
	check(shots.size()==limit,"all requested returns")
	return {"shots":shots,"flight":flight,"stance":stance}

func compare(on:Dictionary,off:Dictionary,index:int):
	if off.shots.size()<=index:return
	var a=on.shots[index]
	var b=off.shots[index]
	var n=2*(hits[index]+1)
	check(on.flight.slice(0,n)==off.flight.slice(0,n),"identical entire flight history through launch")
	check(on.stance.slice(0,n>>1)==off.stance.slice(0,n>>1),"same player steps through launch")
	check(on.shots.slice(0,index)==off.shots.slice(0,index),"identical past outcomes")
	check(a.switch==b.switch and a.switch==a.result.trust_before,"same learned history")
	for key in ["tip","velocity","side","hold"]:
		check(a.impact[key]==b.impact[key],"matched "+key)
	check(b.result.verdict=="off" and b.result.first<0. and b.result.dx==0. and b.peak==0.,"off waits")
	check(absf(a.impact.x-b.impact.x-a.result.dx)<.00001,"actual displacement against off")
	check(a.result.id==1 and a.result.cue==1 and a.result.lane<-.15,"same opponent and left return")
	check(roundi((a.result.perceived-a.result.observed)*HZ)==15 and a.extra>=0,"delayed evidence")
	if committed(index):
		check(a.result.verdict=="wrong" and a.result.first>=0.,"committed feint")
		check(is_equal_approx(a.result.trust_after,maxf(.14,a.switch*.56)),"settled loss of trust")
	else:
		check(a.result.verdict=="wait" and a.result.first<0. and a.result.trust_after==a.switch,"cautious wait")

func run():
	if not OS.get_cmdline_user_args().has("--studio"):
		printerr("Use -- --studio")
		quit(2)
		return
	record()
	check(hits.size()==7 and not trace.is_empty(),"seven returns recorded")
	if failures:
		quit(1)
		return
	app=App.new()
	root.add_child(app)
	app.set_process(false)
	app.settings.level=LEVEL
	var on=scan(-1)
	if on.shots.size()<7:
		quit(1)
		return
	for i in 3:
		var s=on.shots[i].result
		check(s.lane>.15 and s.cue==1 and s.verdict in ["read","wait"],"three right returns")
	for i in range(3,7):
		compare(on,scan(i),i)
		if i>3:
			var a=on.shots[i-1]
			var b=on.shots[i]
			check(b.switch==a.result.trust_after,"continuous memory")
			check(b.switch<a.switch if committed(i-1) else b.switch==a.switch,"learn only from a first step")
			if committed(i-1):check(b.peak<a.peak and b.extra>=a.extra,"reduced or delayed loading")
	check(on.shots[6].extra>on.shots[3].extra,"more evidence required after repeated feints")
	app.free()
	await process_frame
	print("Repeated feint: %d checks, %d failures"%[checks,failures])
	quit(1 if failures else 0)
