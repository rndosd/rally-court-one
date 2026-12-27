extends SceneTree
## godot --headless --path pc -s ../tests/read_causality.gd -- --studio
## Reconstruct the 40 Hz model input and the first moving shoe without using
## the reader's samples, reference bodies or reported onset as ground truth.
const App=preload("res://main.gd")
const Round=preload("res://play/round.gd")
const Review=preload("res://play/review.gd")
const Feint=preload("feint.gd")
const Controls=preload("res://web/controls.gd")
const Handset=preload("res://web/handset.gd")
const HZ=120
const LAG=15
const SEED=637
var app:App
var phone:=Handset.new()
var checks:=0
var failures:=0
var samples:=0

func _initialize():call_deferred("run")

func check(ok:bool,label:String):
	checks+=1
	if ok:return
	if failures<12:printerr("FAIL causal read ",label)
	failures+=1

# Record one uninterrupted match, then replay its exact control events. The
# planner never touches a measured round. Both runs read the first three shots.
func record()->Array:
	var g=Round.new({"seed":SEED,"size":1,"level":52})
	g.live_match=true
	g.reading=true
	var pilot=Feint.new(1,SEED)
	for k in 2600:
		pilot.tick(g)
		g.tick()
		if pilot.slot==4 and g.step_result and g.step_result.at==g.clock:
			return pilot.trace
	return []

# Fixed incoming clear, manual footwork and the two mobile grip buttons. With
# no stick motion the same high contact is available throughout every variant.
func feed():
	app._touch.clear()
	app.settings.level=46
	app.start(0,SEED)
	var g=app.game
	g.service_pending=false
	var p=g.players[0]
	p.x=0.
	p.z=-3.45
	p.feet.reset(p.spot())
	g._send(g.players[1],{"kind":"swing","style":"clear","tip":Vector3(-1.45,2.13,3.6),
		"side":1,"aimX":.31,"quality":.94,"base":1.,"power":.89,"error":.0,"over":true})
	var cue=g.frame().cue
	p.x=cue.x
	p.z=cue.z-.704
	p.feet.reset(p.spot())
	app.frame=g.frame()
	app.hud.frame=app.frame
	app.stage.reset()
	app.stage.advance(app.frame,Round.STEP)
	check(g.live_match and not g.automatic and app.frame.cue.both,"manual touch feed")

# Inspect only public poses from earlier simulation frames. This fixture has
# one sustained grip per observation interval. Exposure ends on release.
func observe(f:Dictionary,o:Dictionary):
	var tick=roundi(f.clock*HZ)
	var p=f.players[0]
	if tick%3==0 and f.eye.held and p.lead and not p.act:
		var xy=f.eye.prep
		o.history[tick]=PackedFloat32Array([xy.x,xy.y,f.eye.side,f.eye.charge,0,0,0,0])
	var stamp=tick-LAG
	if o.history.has(stamp):
		o.seen=stamp
		o.window=o.window.slice(8)
		o.window.append_array(o.history[stamp])
		samples+=1
	var reader=app.game.reader
	check(reader.seen==o.seen and reader.window==o.window,"public history at %d"%tick)

func scan(label:String,enabled:bool,trace:Array,final:=Vector2.ZERO,reveal:=-1)->Dictionary:
	var mobile=trace.is_empty()
	app.settings.reading=true if not mobile else enabled
	var down=-1
	if mobile:feed()
	else:
		app.settings.level=52
		app.start(0,SEED)
		for cmd in trace:
			if cmd[1]=="down":down=cmd[0]
	var g=app.game
	var seen={"history":{},"seen":-1,"window":PackedFloat32Array()}
	seen.window.resize(64)
	var sender=App.Pilot.new()
	var cursor=0
	var up=-1
	var hit=-1
	var step={}
	var rows=[]
	var shots=[]
	var early={}
	var early_copy={}
	var flight=[]
	var kind=""
	var before=[]
	var exposed=-1
	for k in (270 if mobile else 2600):
		if mobile:
			var cue=app.frame.cue
			if cue and down<0 and cue.press<=.8:
				down=k
				phone._event(["down",4,735.,320.,1])
				phone._event(["move",4,788.,288.,1])
				check(g.held and app._touch.pending,label+" queued")
			if down>=0 and k-down==reveal:
				phone._event(["move",4,735.+final.x,320.+final.y,1])
			if cue and down>=0 and up<0 and cue.press<=.010:
				up=k
				# In hidden variants only the finger-up coordinates change.
				phone._event(["up",4,735.+final.x,320.+final.y,1,1000.*(up-down)/HZ])
				check(g.held and app._touch.stroke==-1,label+" frozen finger")
		else:
			if k==down:g.reading=enabled
			while cursor<trace.size() and trace[cursor][0]==k:
				var cmd=trace[cursor]
				sender.command(g,cmd[1],cmd[2])
				if cmd[1]=="up":up=k
				cursor+=1
		if k==down:
			before=[g.reader.trust.duplicate(),g.reader._confirmations.duplicate(),g.tactics._history.duplicate()]
		app._step()
		app.pickup=[]
		app.contact_sample={}
		var f=app.frame
		if f.eye.step and f.eye.step.at==f.clock:shots.append(f.eye.step)
		if down<0 or k<down:continue
		var cpu=g.players[1]
		check(before==[g.reader.trust,g.reader._confirmations,g.tactics._history],label+" no premature learning")
		if reveal>=0 and k-down>=reveal and exposed<0 and roundi(f.clock*HZ)%3==0:
			exposed=k-down
		if hit<0 and not enabled:check(g.reader.seen<0 and g.reader.offset==0.,label+" disabled")
		if f.eye.step and f.eye.step.at==f.clock:
			hit=k
			step=f.eye.step
			kind=g.leg.kind
			var clip=app.replay.match_clips().back()
			early=Review.analyze(clip.list,clip.index)
			early_copy=early.duplicate(true)
			check(early.end==clip.index and early.cork.size()==1 and early.brake_at<0,label+" no future")
			check(step.seen==seen.seen,label+" last evidence")
			check(up>=down and is_equal_approx(f.eye.release_at,up/float(HZ)),label+" release time")
		elif hit<0 and enabled:observe(f,seen)
		if hit>=0 and k-hit<LAG:
			check(not cpu.plan and not cpu.lead and not cpu.act and g.reader.brake_id<0,label+" blind")
		if hit>=0 and k-hit==LAG:
			check(cpu.lead and not cpu.plan.is_empty(),label+" delayed response")
		var shoes=[]
		for shoe in cpu.feet.shoes:shoes.append(Vector2(shoe.at.x,shoe.lift))
		rows.append({"clock":f.clock,"p":f.players[1],"shoes":shoes,"split":cpu.feet._split_at,
			"offset":g.reader.offset,"cue":g.reader.cue,"plan":cpu.plan.duplicate(true)})
		flight.append([f.ball.p,f.ball.v])
		if hit>=0 and k-hit>=LAG+12:break
		if f.phase in ["point","end"]:break
	check(hit>up and step and step.enabled==enabled,label+" contact")
	if step.is_empty() or rows.size()<=hit-down+LAG:
		check(false,label+" complete trial")
		return {}
	var clip=app.replay.match_clips().back()
	var report=Review.analyze(clip.list,clip.index)
	check(early==early_copy and early.onset==report.onset and early.impact==report.impact,label+" immutable")
	check(shot_count(shots,mobile),label+" prior history")
	if mobile:check(clip.list[clip.index].f.players[0].act.get("touch",false),label+" real touch path")
	else:check(sender.trace==trace,label+" exact command sequence")
	var at=hit-down
	var ball=flight[at]
	check(report.impact==Vector2(ball[0].x,ball[0].z),label+" replay impact")
	for i in rows.size():
		var index=clip.index+i-at
		var live=rows[i]
		check(index>=0 and index<clip.list.size(),label+" clip span")
		if index<0 or index>=clip.list.size():continue
		var recorded=clip.list[index].f
		check(recorded.clock==live.clock and recorded.players[1]==live.p,label+" full replay defender")
		check(report.travel[index]==Vector2(live.p.x,live.p.z),label+" replay position")
	# Keep the same fixed replay and flight comparison window. Continue the
	# live round separately until the observed return or actual line call.
	check(step.ended_at<0. and step.trust_before==step.trust_after,label+" unchanged belief on launch")
	for tick in 350:
		if g.step_result.ended_at>=0.:break
		check(before==[g.reader.trust,g.reader._confirmations,g.tactics._history],label+" awaiting outcome")
		app._step()
		app.pickup=[]
		app.contact_sample={}
	var settled=g.frame().eye.step
	check(settled.at==step.at and settled.ended_at==g.clock,label+" resolved same stroke")
	check(settled.returned_at==g.clock or g.phase in ["point","end"],label+" real return or court call")
	check(step.ended_at<0. and early==early_copy and step.trust_before==step.trust_after,label+" frozen launch after outcome")
	if enabled and step.cue!=0:
		check(settled.trust_after==g.reader.trust[step.cue],label+" measured learning")
	else:
		check(g.reader.trust==before[0],label+" no unobserved learning")
	var first="%.1f ms"%((step.first-step.at)*1000.) if step.first>=0 else "none"
	var belief="%.6f -> %.6f"%[step.trust_before,settled.trust_after] if enabled else "off"
	print(label," ",kind," v=",ball[1]," first=",first," dx_mm=%.3f"%(step.dx*1000.),
		" verdict=",step.verdict," trust=",belief)
	return {"rows":rows,"at":at,"up":up-down,"step":step,"settled":settled,"clip":clip,"report":report,
		"flight":flight,"kind":kind,"shots":shots,"v":ball[1],"exposed":exposed}

func shot_count(shots:Array,mobile:bool)->bool:
	if mobile:return shots.size()==1
	if shots.size()!=4:return false
	for i in 3:
		if shots[i].cue!=1 or shots[i].lane<=.15:return false
	return true

# Identical launch, different public history. Compare the observed delay
# from the first affected 40 Hz pose to a difference in defender movement.
func compare_reveal(late:Dictionary,early:Dictionary):
	if late.is_empty() or early.is_empty():return
	check(late.flight==early.flight and late.up==early.up,"same launch despite earlier reversal")
	var changed=-1
	var visible=-1
	for i in mini(late.at,early.at):
		if changed<0 and late.rows[i]!=early.rows[i]:changed=i
		if late.rows[i].p!=early.rows[i].p:
			visible=i
			break
	print("reversal sample=",early.exposed," decision=",changed," public pose=",visible)
	check(early.exposed>=0 and changed-early.exposed==LAG,"first altered observation")
	check(visible>=changed and visible<early.at,"delayed correction reaches the defender pose")
	check(early.step.verdict=="read" and early.step.dx<-.12,"visible withdrawal")

func compare_pair(on:Dictionary,off:Dictionary):
	if on.is_empty() or off.is_empty():return
	check(on.flight==off.flight and on.at==off.at and on.up==off.up,"matched release and flight")
	check(on.shots.slice(0,-1)==off.shots.slice(0,-1),"same prefix")
	check(off.report.onset<0 and off.step.dx==0. and off.step.verdict=="off","disabled reader")
	var step=on.step
	check(step.cue==1 and step.lane<-.15 and step.verdict=="wrong","opposite lane")
	check(on.settled.trust_after<step.trust_before,"caution")
	check(on.report.perceived-on.report.observed==LAG,"recorded lag")
	check(on.report.reverse==on.clip.index+on.up-on.at,"last drag in review")
	var neutral=off.rows[off.at].p
	check(absf(on.report.base.x-neutral.x)<.00001,"independent neutral x")
	# Ignore bare recovery. Find the first moving shoe relative to the two
	# actual shoes before weight transfer, and extra motion vs. the off run.
	var start=[]
	var onset=-1
	for i in range(on.at+1):
		var r=on.rows[i]
		if start.is_empty() and r.offset!=0.:start=r.shoes
		if start.is_empty() or r.p.vx<=.10 or r.p.x-off.rows[i].p.x<.012:continue
		for j in 2:
			if r.shoes[j].y>.002 and (r.shoes[j].x-start[j].x)*r.p.f>.002:
				onset=i
				break
		if onset>=0:break
	check(onset>=0 and onset<on.at,"independent first moving shoe")
	if onset<0:return
	var row=on.rows[onset]
	check(step.first==row.clock and step.lift_at==row.clock,"first shoe timestamp")
	check(on.report.onset==on.clip.index+onset-on.at,"first shoe replay index")
	check(on.clip.list[on.report.onset].f.players[1].feet==row.p.feet,"first shoe replay pose")

func run():
	if not OS.get_cmdline_user_args().has("--studio"):
		printerr("Use -- --studio")
		quit(2)
		return
	app=App.new()
	root.add_child(app)
	app.set_process(false)
	var trace=record()
	check(not trace.is_empty(),"four-shot fixture")
	if trace:
		var on=scan("fourth",true,trace)
		var off=scan("fourth/off",false,trace)
		compare_pair(on,off)
	app._touch=Controls.new()
	app.hud.touch=true
	app.hud.direct_move=true
	app.hud.touch_assist=true
	phone._target=weakref(app)
	var right=scan("right",true,[],Vector2(53,-32))
	var left=scan("left",true,[],Vector2(-53,-32))
	var drive=scan("drive",true,[],Vector2(-53,0))
	var smash=scan("smash",true,[],Vector2(-53,32))
	var baseline=scan("left/off",false,[],Vector2(-53,-32))
	# One tick later misses a 40 Hz observation and must not gain time.
	var early=scan("shown",true,[],Vector2(-53,-32),41)
	var next=scan("shown+1",true,[],Vector2(-53,-32),42)
	compare_reveal(left,early)
	compare_reveal(left,next)
	if early and next:check(next.exposed-early.exposed==3,"40 Hz phase")
	compare_pair(left,baseline)
	check(right.get("kind")=="clear" and left.get("kind")=="clear" and drive.get("kind")=="drive" and smash.get("kind")=="smash","distinct launches")
	if right:
		for other in [left,drive,smash]:
			if other.is_empty():continue
			check(other.v!=right.v and other.v.x<0. and right.v.x>0.,"different outgoing velocity")
			check(right.at==other.at and right.up==other.up and right.flight.slice(0,right.at)==other.flight.slice(0,other.at),"same approach")
			check(right.rows.slice(0,right.at+LAG)==other.rows.slice(0,other.at+LAG),"independent movement through contact +14")
			check(right.rows[right.at+LAG].plan!=other.rows[other.at+LAG].plan,"response differs at +15")
	print("Causal read: %d samples, %d checks, %d failures"%[samples,checks,failures])
	quit(1 if failures else 0)
