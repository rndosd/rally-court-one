extends SceneTree
## Exercise the actual match, including service, human grip/release, transfer
## of responsibility, and the CPU's next contact. Only the recorder uses Pilot.
const Round = preload("res://play/round.gd")
const Pilot = preload("res://play/pilot.gd")
const Reader = preload("res://read/defender.gd")
const App = preload("res://main.gd")
var app:App
var partner_returns:=0
const SEEDS = [637,869,441,1603]
var failures := 0
var cohorts := 0

func check(condition:bool, what:String):
	if condition:return
	if failures<12:printerr("FAIL ",what)
	failures+=1

func match_game(size:int, seed_n:int, enabled:bool):
	var g = Round.new({"size":size,"seed":seed_n,"level":52})
	g.live_match=true
	g.reading=enabled
	return g

func record(size:int, seed_n:int)->Array:
	var g=match_game(size,seed_n,false)
	var pilot=Pilot.new(1,seed_n)
	for k in 1900:
		pilot.tick(g)
		g.tick()
		if g.step_result:return pilot.trace
	return []

func stance(g)->Array:
	var row=[g.reader.offset,g.reader.cue]
	for p in g.teams[1]:
		row.append([p.spot(),p.vx,p.vz,p.feet.pose(),p.ready,p.back,p.high,p.jump_at,
			p.act.duplicate(true),p.feet._split_at,p.feet.contacts])
	return row

# +/- signs are in screen coordinates. Each group receives the same timed
# commands, except for the explicitly labelled changes in lateral drag.
func compare(size:int,seed_n:int,trace:Array,direction:int):
	var games={}
	for role in ["late","honest","off","neutral","early","last_tick"]:
		games[role]=match_game(size,seed_n,role!="off")
	var down=0
	var up=0
	for cmd in trace:
		if cmd[1]=="down":down=cmd[0]
		if cmd[1]=="up":up=cmd[0]
	var sender=Pilot.new()
	var cursor=0
	var contact=-1
	var frozen:Dictionary
	for k in range(up+350):
		while cursor<trace.size() and trace[cursor][0]==k:
			var cmd=trace[cursor]
			cursor+=1
			for role in games:
				var g=games[role]
				if k<down:sender.command(g,cmd[1],cmd[2])
				elif cmd[1]=="down":
					g.press(cmd[2])
					g.drag(Vector2(0 if role=="neutral" else 119*direction,-51))
				elif cmd[1]=="up":
					if role in ["late","off"]:g.drag(Vector2(-238*direction,0))
					g.release(cmd[2])
				elif cmd[1]!="drag":sender.command(g,cmd[1],cmd[2])
		if k==down+5:games.early.drag(Vector2(-238*direction,0))
		if k==up-1:games.last_tick.drag(Vector2(-238*direction,0))
		var done=true
		for g in games.values():
			g.tick()
			if not g.step_result or g.step_result.ended_at<0.:done=false
		if k<down:continue
		if contact<0 and games.late.step_result:
			contact=k
			frozen=games.late.frame().eye.step
			for role in games:
				check(games[role].step_result.get("at",-1.)==frozen.at,"same contact time "+role)
			check(games.late.leg.path.velocity==games.off.leg.path.velocity,"same launch with reading on/off")
			check(games.late.leg.path.velocity==games.last_tick.leg.path.velocity,"one-tick reversal launch")
			check(games.late.leg.path.velocity==games.early.leg.path.velocity,"early reversal launch")
			check(games.off.step_result.dx==0. and games.off.step_result.verdict=="off","off waits")
			check(games.neutral.step_result.first<0. and games.neutral.step_result.dx==0.,"vertical only")
			check(games.early.step_result.verdict!="wrong","early reversal visible")
			check(games.honest.step_result.dx==frozen.dx,"late drag cannot rewrite displacement")
			if frozen.cue!=0:
				check(absf(frozen.perceived-frozen.observed-.125)<1e-5,"delay")
				check(frozen.seen<=k+1-15,"latest pose")
			if frozen.dx!=0.:
				var actual=games.late.players[frozen.id].x-games.off.players[frozen.id].x
				check(absf(frozen.dx-actual)<.001,"same no-read recovery")
			if frozen.first>=0.:
				check(frozen.first==frozen.lift_at and frozen.first>=frozen.perceived,"actual shoe")
				check(frozen.dx*direction>=.12 and frozen.body_dx*direction>=.12,"committed step")
		if contact>=0 and k-contact<Reader.DELAY:
			for g in games.values():no_preview(g)
		if contact>=0 and k-contact==Reader.DELAY:
			for g in games.values():assigned(g)
		if contact<0 or k-contact<Reader.DELAY:
			check(stance(games.late)==stance(games.honest),"private final direction")
			check(stance(games.late)==stance(games.last_tick),"private final pose")
			check(games.late.reader.brake_id<0,"no anticipatory brake")
		if done:break
	check(contact>=0,"return missing")
	if contact<0:return
	var result=games.late.step_result
	check(frozen.ended_at<0. and frozen.brake_at<0.,"immutable replay")
	check(result.ended_at>result.at,"outcome documented")
	if result.brake_at>=0.:
		check(result.verdict=="wrong" and result.brake_at-result.at>=.125-1e-6,"delayed brake")
		if result.recovered_at>=0.:check(result.recovered_at>result.brake_at,"recovery order")
	if result.verdict=="cover":check(result.lead!=result.id,"partner owns defence")
	print("case ",size,"/",seed_n,"/",direction," late ",result.verdict,
		" dx %.3f"%result.dx," right/wrong/off returns ",
		int(games.honest.step_result.returned_at>=0.),int(result.returned_at>=0.),int(games.off.step_result.returned_at>=0.),
		" brake %.0f reverse %.0f"%[elapsed(result,result.brake_at),elapsed(result,result.recovered_at)],
		" early ",games.early.step_result.verdict," partner ",result.returned_by)
	cohorts+=1

func elapsed(step:Dictionary,t:float)->float:
	return (t-step.at)*1000. if t>=0. else -1.

func boundaries():
	var g=match_game(1,637,true)
	g.press(1)
	g.drag(Vector2(250,-210))
	g.drag(Vector2(-40,20))
	check(g.pull.is_equal_approx(Vector2(.68,82./102.)),"immediate reversal from saturation")
	var r=Reader.new()
	r.begin()
	for i in 90:
		r.sample(i,Vector2(.95,.4),1 if i<40 else 0,.75)
		if i<21:check(r.offset==0.,"need three delayed poses")
		if i==54:check(r.offset>.2,"no immediate release leak")
	check(r.offset==0.,"release loses weight")
	r.begin()
	for i in 110:
		r.sample(i,Vector2(.93 if i<36 else -.93,0.),1,.75)
	check(r.offset<-.25 and r.cue==-1,"sustained reversal changes side")
	r.begin()
	for i in 110:r.sample(i,Vector2(.1,.95),1,.8)
	check(r.offset==0.,"vertical confidence isolated")

func miss_and_retry():
	# Replay a real rally with an extra, deliberately too-early swing.
	var g=match_game(1,637,true)
	var pilot=Pilot.new(0,637)
	var pressed=false
	var missed=false
	for tick in 640:
		if not pressed and g.phase=="play" and g.receiver==0:
			g.press(1)
			g.drag(Vector2(118,0))
			pressed=true
		elif pressed and not missed:
			if g.clock-g.last_down>.258:
				g.release(1)
				missed=true
		else:pilot.tick(g)
		g.tick()
		if g.step_result:break
	check(missed and g.stats.miss==1,"early swing registered once")
	check(not g.step_result.is_empty(),"retry reaches contact")
	check(g.reader.trust[1]==.62,"stale whiff cannot train")
	if g.step_result:
		check(g.step_result.observed<0 or g.step_result.observed>=g.last_down,"retry has own window")
		for tick in 350:
			if g.step_result.ended_at>=0.:break
			g.tick()
		check(g.step_result.ended_at>=0. and g.reader.trust[1]==.62,"no stale training after outcome")

func classification():
	for scenario in ["short","fault","middle","retreat","no_lift"]:
		var g=match_game(1,637,true)
		var r=g.reader
		var p=g.players[1]
		r.cue=1
		r.commit(g.teams[1])
		p.x+=.03 if scenario=="short" else .25
		p.vx=2.
		if scenario!="no_lift":
			p.feet.shoes[0].lift=.03
			p.feet.shoes[0].at.x-=.08
		r.measure(p,1.)
		if scenario=="retreat":p.vx=-1.
		var result=r.finish(1.1,p,.15 if scenario=="middle" else -.7,1.7,true,1)
		check(r.trust[1]==.62 and result.verdict!="invalid","fault cannot be known at contact")
		r.settle(result,1.9,scenario!="fault")
		check(not result.wrong and r.trust[1]==.62,scenario+" cannot earn a wrong foot")
	# Both players begin inside the separation radius. An ordinary split
	# must not look like anticipation even though the hips visibly move.
	var pair=match_game(2,637,true)
	pair.phase="play"
	pair.receiver=0
	pair.striker=2
	for p in pair.teams[1]:
		p.x=.08*(1 if p.id==2 else -1)
		p.z=3.5
	pair.reader.cue=1
	pair.reader.commit(pair.teams[1])
	for i in 16:
		pair.clock+=Round.STEP
		for p in pair.teams[1]:
			Round.Body.move(p,pair.clock,Round.STEP,Round.Body.toward(p,pair._cover(p),4.55),pair.width)
		pair._collide()
		for j in 2:
			var p=pair.teams[1][j]
			check(p.spot()==pair.reader.shadows[j].spot(),"doubles separation")
			check(p.feet!=pair.reader.shadows[j].feet,"independent foot state")
	check(pair.players[2].x>.4,"collision test actually moved")
	# A defensive bias must not lock forever or flip to a negative guess.
	var r=Reader.new()
	r.trust[1]=.2
	for shot in 2:
		r.begin()
		for tick in 55:r.sample(tick,Vector2(.95,0),1,.5)
		var p=Round.Player.new()
		var result=r.finish(1.,p,.9,1.9,true,1)
		check(r._confirmations[1]==shot and r.trust[1]==.2,"no in-flight confirmations")
		r.settle(result,1.9,true)
		check(r.trust[-1]==.62,"independent opposite trust")
		if shot==0:check(r.trust[1]==.2,"one observation not enough")
	check(r.trust[1]>.2,"stale caution can recover")

func no_preview(g):
	check(g._cue()==null,"no future interception in hints")
	for p in g.teams[1]:
		check(not p.lead and p.plan.is_empty(),"no early receiver, jump or swing")
		check(g._return_bases.has(p.id),"both players recover before reading")

func assigned(g):
	var receivers=0
	for p in g.teams[1]:
		if p.plan.get("active",false):receivers+=1
	check(receivers==(0 if g.leg.mark.is_empty() else 1),"one CPU receiver after delay")
	check(g._return_bases.is_empty() and g._contact_teams.is_empty(),"clear previous recovery")

# For a CPU partner there is no human control to turn. Change just that
# partner's tactical aim, leaving the regular swing and launch intact.
func partner(seed_n:int):
	var left=match_game(2,seed_n,true)
	var right=match_game(2,seed_n,true)
	var pilot=Pilot.new(1,seed_n)
	var cursor=0
	var contact=-1
	var first=-1
	var success=[-1,-1]
	var sender=Pilot.new()
	var prior_trust={}
	for tick in 3200:
		if contact<0:
			pilot.tick(left)
			while cursor<pilot.trace.size():
				var cmd=pilot.trace[cursor]
				cursor+=1
				sender.command(right,cmd[1],cmd[2])
			if left.players[1].lead and left.phase=="play":
				prior_trust=left.reader.trust.duplicate()
				left.players[1].plan.aimX=-.78
				right.players[1].plan.aimX=.78
		left.tick()
		right.tick()
		if left.players[1].act.get("waiting",false):
			for p in left.teams[1]:check(p.feet._split_at<=left.clock,"partner swing time leak")
		if contact<0 and left.striker==1 and left.phase=="play" and left.leg.kind!="serve":
			contact=tick
			check(right.striker==1 and right.since==left.since,"same partner contact")
			check(left.leg.path.velocity!=right.leg.path.velocity,"different partner launches")
			check(left.reader.trust==prior_trust and right.reader.trust==prior_trust,"partner cannot train")
			check(left.reader.defender==-1 and right.reader.defender==-1,"clear old read")
		if contact>=0:
			if tick-contact<Reader.DELAY:
				no_preview(left)
				no_preview(right)
			elif tick-contact==Reader.DELAY:
				assigned(left)
				assigned(right)
			if first<0 and stance(left)!=stance(right):first=tick-contact
			for g in [left,right]:
				var i=0 if g==left else 1
				if success[i]<0:
					if g.hitter==1:
						success[i]=1
						check(g.reader.queue.is_empty() and g.reader.defender<0 and g.reader.offset==0.,"new reception")
						check(g._return_bases.is_empty() and g._contact_teams.is_empty(),"no stale assignment")
					elif g.phase!="play":success[i]=0
			if not success.has(-1):
				partner_returns+=success[0]+success[1]
				print("partner ",seed_n," contact ",contact," first ",first," returns ",success)
				break
	check(contact>=0 and first>=Reader.DELAY and not success.has(-1),"partner full rally")

func mouse(action:String,value):
	if action=="drag":
		var move=InputEventMouseMotion.new()
		move.screen_relative=value
		app._input(move)
	else:
		var button=InputEventMouseButton.new()
		button.button_index=MOUSE_BUTTON_LEFT if value>0 else MOUSE_BUTTON_RIGHT
		button.pressed=action=="down"
		app._input(button)

# Fixed mouse events through main.gd. These are not artificial flight results.
func trial(side:int,flip:int,release:=484,vertical:=-51,belief:=.62)->Dictionary:
	app.start(0,637)
	var g=app.game
	g.reader.trust[side]=belief
	var states=[]
	var contact=-1
	var fault=release>500
	for tick in 950:
		if tick==63:mouse("down",1)
		if tick==110:mouse("up",1)
		if tick==(370 if fault else 396):
			mouse("down",-1)
			mouse("drag",Vector2((125 if fault else 119)*side,vertical))
		if tick==flip:mouse("drag",Vector2((-250 if fault else -238)*side,0))
		if tick==release:mouse("up",-1)
		app._step()
		app.pickup=[]
		if g.step_result and contact<0:contact=tick
		if g.phase=="serve" or g.receiver==0:
			check(g.players[1].feet._split_at<=g.clock,"no future split step")
		if tick>=480 and (contact<0 or tick-contact<Reader.DELAY):
			states.append([stance(g),app.frame.players[1].get("lean"),app.frame.players[1].get("brake")])
		if contact>=0:
			if g.step_result.ended_at>=0.:break
			check(g.reader.trust[side]==belief,"mouse trust awaits a return or point")
			check(g.step_result.verdict!="invalid","no early fault call")
			check(g.tactics._history.is_empty(),"no in-flight learning")
	check(contact>=0,"mouse launch")
	check(contact>=0 and g.step_result.ended_at==g.clock,"actual mouse outcome")
	if fault:check(g.phase=="point","mouse fault settled at point")
	return {"poses":states,"contact":contact,"step":g.step_result,"fault":g.dead.get("reason","")}

func mouse_cases():
	for side in [-1,1]:
		var honest=trial(side,-1)
		var late=trial(side,484)
		var boundary=trial(side,483)
		var withdrawn=trial(side,468)
		var seen=trial(side,444)
		check(honest.poses==late.poses and late.poses==boundary.poses,"±125 ms input isolation")
		check(honest.step.lane*late.step.lane<0. and late.step.verdict=="wrong","same setup different final aim")
		check(withdrawn.step.verdict=="corrected" and not withdrawn.step.wrong,"withdrawn first step")
		check(seen.step.cue==-side and seen.step.verdict=="read","early reversal re-read")
		var twice=trial(side,484,484,-51,late.step.trust_after)
		var third=trial(side,484,484,-51,twice.step.trust_after)
		check(absf(late.step.dx)>absf(twice.step.dx) and absf(twice.step.dx)>absf(third.step.dx),"repeat caution")
		print("mouse ",side," repeated dx ",[late.step.dx,twice.step.dx,third.step.dx])
	for kind in ["out","net"]:
		var shot=trial(1,-1,507,-102) if kind=="out" else trial(1,506,506,102)
		check(shot.fault==kind and shot.step.verdict=="invalid","actual "+kind)
		check(not shot.step.wrong and shot.step.trust_before==.62 and shot.step.trust_after==.62,"fault cannot train")
		check(app.game.reader.trust[1]==.62 and app.game._return_bases.is_empty(),"fault cleanup")
		check(app.game.tactics._history.is_empty(),"fault cannot train attack tactics")
		print("fault ",kind," actual ",shot.fault," tick ",shot.contact)

func _initialize():call_deferred("run")

func run():
	app=App.new()
	root.add_child(app)
	app.set_process(false)
	app.set_process_input(false)
	app.settings.level=52
	app.settings.auto=true
	app.settings.reading=true
	mouse_cases()
	for seed_n in [637,869,441,1603,19,55,155,163]:partner(seed_n)
	print("Partner returns ",partner_returns," / 16")
	boundaries()
	classification()
	miss_and_retry()
	for size in [1,2]:
		for seed_n in SEEDS:
			var trace=record(size,seed_n)
			check(not trace.is_empty(),"no trace %d/%d"%[size,seed_n])
			if trace.is_empty():continue
			for direction in [1,-1]:compare(size,seed_n,trace,direction)
	app.free()
	await process_frame
	print("Match groups ",cohorts," errors ",failures)
	quit(1 if failures else 0)
