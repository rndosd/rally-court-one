extends SceneTree
## godot --headless --path pc -s ../tests/read_chase.gd -- --studio
## All matches start from a real serve. After our first return, change only
## hidden bookkeeping. The referee and the contact solver are out of scope:
## stop before the first CPU press, with every observed flight sample intact.
const Round=preload("res://play/round.gd")
const Pilot=preload("res://play/pilot.gd")
const Motion=preload("res://athlete/motion.gd")
const LAG=15
const VARIANTS=["marks","wrong","hold","quality","landing","result","absent","tail","combined","late"]
var failed:=0
var checked:=0
var pairs:=0
var frames:=0
var jumps:=0
var partner:=0
var leaders:={}
var kinds:={}

func check(ok:bool,label:String):
	checked+=1
	if ok:return
	if failed<48:printerr("FAIL chase ",label)
	failed+=1

func new_game(size:int,seed_n:int)->Round:
	var g=Round.new({"size":size,"level":52,"seed":seed_n})
	g.live_match=true
	g.reading=true
	return g

# Only the separate driver decides when to press. Reuse its serve, grip
# and release timing, replacing the stroke drag with a fixed touch gesture.
func rally(games:Dictionary,size:int,seed_n:int,aim:Vector2)->bool:
	var driver=new_game(size,seed_n)
	var pilot=Pilot.new(1,seed_n)
	var cursor=0
	for k in 1000:
		pilot.tick(driver)
		driver.tick()
		while cursor<pilot.trace.size():
			var cmd=pilot.trace[cursor]
			cursor+=1
			for g in games.values():
				match cmd[1]:
					"down":
						g.press(cmd[2],g.phase=="play")
						if g.phase=="play":g.drag(aim)
					"up":g.release(cmd[2])
					"jump":g.hop()
		for g in games.values():g.tick()
		var base=games.clean
		if base.phase=="point":return false
		if base.phase=="play" and base.receiver==1 and base.since==base.clock and base.leg.kind!="serve":
			return not base.leg.mark.is_empty()
	return false

func change(g:Round,role:String):
	if role in ["marks","combined","late"]:
		for key in ["mark","high","over"]:
			var m:Dictionary=g.leg[key]
			if m.is_empty():continue
			var p:Vector3=m.p
			m.p=Vector3(-2.35 if p.x>=0. else 2.35,p.y,2.05 if p.z>3. else 4.75)
			m.t+=.073
	if role=="absent":
		for key in ["mark","high","over"]:g.leg[key]={}
	if role in ["wrong","combined"]:g.last.wrong=not g.last.wrong
	if role in ["hold","combined"]:g.last.hold=not g.last.hold
	if role in ["quality","combined"]:g.last.quality=.08 if g.last.quality>=.7 else .98
	if role in ["result","combined"]:g.leg.path.result="out"
	if role in ["landing","combined"]:
		var end=g.leg.path.end
		end.p=Vector3(-2.38 if end.p.x>=0. else 2.38,end.p.y,1.2)

# Deny access to unobserved solver samples as well as the named landmarks.
# Each tick restores the complete past plus both interpolation endpoints
# for the upcoming observation. Never change launch, clock or referee time.
func hide_tail(g:Round,source:Round):
	# Packed arrays are reference types. Never poison the clean replay.
	var pos:PackedVector3Array=source.leg.path.pos.duplicate()
	var vel:PackedVector3Array=source.leg.path.vel.duplicate()
	var until:float=(source.clock+Round.STEP-source.since)*source.leg.rate
	var first=floori(until/Round.Flight.STEP)+2
	for i in range(first,pos.size()):
		pos[i]=Vector3(-pos[i].x+.8,.41,3.1)
		vel[i]=Vector3(.31,-1.51,1.23)
	g.leg.path.pos=pos
	g.leg.path.vel=vel

func due(g:Round)->bool:
	for p in g.teams[1]:
		if p.plan.get("active",false) and not p.plan.attempted and p.plan.press<=g.clock+Round.STEP:
			return true
	return false

func view(g:Round)->Dictionary:
	var f=g.frame()
	var row={"input":[g.clock,g.since,g.leg.kind,g.leg.rate,g.leg.path.velocity,f.ball],
		"lead":[],"plan":[],"run":[],"jump":[],"feet":[],"pose":[],"rig":[]}
	for cpu in g.teams[1]:
		var p=f.players[cpu.id]
		if p.lead:row.lead.append(p.id)
		row.plan.append(cpu.plan.duplicate(true))
		row.run.append([p.x,p.z,p.vx,p.vz])
		row.jump.append([p.jumpAt,p.y,p.landing])
		row.feet.append([p.feet,p.plants,cpu.feet._split_at])
		row.pose.append(p)
		row.rig.append(Motion.solve(p,f))
	return row

func compare(size:int,seed_n:int,aim:Vector2,enabled:=true):
	var label="%dv%d seed=%d aim=%s"%[size,size,seed_n,aim]
	var games={"clean":new_game(size,seed_n)}
	var changed={}
	for role in VARIANTS:
		games[role]=new_game(size,seed_n)
		changed[role]={}
	if not enabled:
		label+=" reading=off"
		for g in games.values():g.reading=false
	var launched=rally(games,size,seed_n,aim)
	check(launched,label+" valid return")
	if not launched:return
	var base:Round=games.clean
	var kind=base.leg.kind
	kinds[kind]=true
	if base.striker!=0:partner+=1
	var start=base.frame()
	for role in VARIANTS:
		var g=games[role]
		check(g.frame()==start and g.leg==base.leg,label+" identical match "+role)
		if role!="late":change(g,role)
	var at=0
	var jumped=false
	var lead=-1
	var mode=""
	var stop=false
	for k in 400:
		var reference=view(base)
		if k<LAG:check(reference.lead.is_empty(),label+" blind")
		if k==LAG:
			check(reference.lead.size()==1,label+" one assignment")
			if reference.lead:
				lead=reference.lead[0]
				mode=base.players[lead].plan.mode
				leaders[lead]=true
			change(games.late,"late")
		for p in base.teams[1]:
			if p.jump_at>=base.since:jumped=true
		stop=due(base)
		for role in VARIANTS:
			var g=games[role]
			var row=view(g)
			frames+=1
			check(row.input==reference.input,label+" public flight "+role+" +"+str(k))
			for key in row:
				if key!="input" and row[key]!=reference[key] and not changed[role].has(key):
					changed[role][key]=k
			for p in g.teams[1]:
				check(not p.plan.get("attempted",false),label+" pre-swing only")
			if due(g):stop=true
		at=k
		if stop:break
		hide_tail(games.tail,base)
		for g in games.values():g.tick()
		if base.phase!="play":break
	check(stop and at>LAG and at<399 and base.phase=="play",label+" pre-swing span")
	if jumped:jumps+=1
	print(label," ",kind," from=",base.striker," lead=",lead," mode=",mode," jump=",jumped," through +",at)
	for role in VARIANTS:
		pairs+=1
		check(changed[role].is_empty(),label+" "+role+" first changed ticks "+str(changed[role]))

func _initialize():
	compare(1,637,Vector2(28,-62))
	compare(1,441,Vector2(-117,-62))
	compare(1,869,Vector2(100,0))
	compare(2,637,Vector2(-60,62))
	compare(2,441,Vector2(28,-62))
	compare(2,869,Vector2(28,-62),false)
	# Short lift. In the original rules a hidden quality label alone
	# changes this high-ball decision with the same visible trajectory.
	compare(2,48,Vector2(-110,-62))
	compare(2,1603,Vector2(0,-62))
	check(partner>0 and leaders.has(2) and leaders.has(3),"both doubles receivers and a partner return")
	check(jumps>0 and kinds.size()>=3,"jump and multiple physical flights")
	print("Chase: %d pairs, %d paired ticks, %d jumping returns, %d checks, %d failures"%[pairs,frames,jumps,checked,failed])
	quit(1 if failed else 0)
