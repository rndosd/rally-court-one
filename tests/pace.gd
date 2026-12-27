extends SceneTree
## godot --headless --path pc -s ../tests/pace.gd
## Controlled opponent returns, not human reaction or device timing.
## Per stroke, use a single launch at all levels. No AI shot selection,
## jump, steering or manual repositioning once the shuttle leaves the CPU.
## press0 is the unheld HUD countdown at impact. held0 is the first 120 Hz
## sample at or past zero while holding forehand from the same impact tick.
## delta0 is the initial predicted contact. hit is the real return event
## when released at held0 (same rule, not the same absolute release tick).
const Round = preload("res://play/round.gd")
const SEED := 637
const LEVELS := [12, 46, 76, 77, 85]
const HEIGHTS := {"lift":0.94, "drive":1.30, "clear":1.96, "smash":2.38}
const GRIP := 1
var failures := 0
var checks := 0

func check(ok:bool, msg:String):
	checks+=1
	if not ok:
		failures+=1
		printerr("PACE FAIL ",msg)

func place(p, x:float, z:float):
	p.x=x
	p.z=z
	p.feet.reset(p.spot()*p.f)

func sample_launch(kind:String, level:int, reference:Dictionary)->Dictionary:
	var g:=Round.new({"seed":SEED,"level":level})
	g.live_match=true
	g.reading=true
	g.service_pending=false
	g.rally=1
	place(g.players[0],0.,-3.5)
	place(g.players[1],.85,4.10)
	var shot:={"kind":"swing","style":kind,"tip":Vector3(.38,HEIGHTS[kind],3.40),
		"aimX":.12,"quality":.94,"power":.92,"base":1.,"error":0.,
		"side":GRIP,"over":HEIGHTS[kind]>=1.675}
	g._send(g.players[1],shot)
	var tag:="%s/%d"%[kind,level]
	var f:=g.frame()
	check(g.size==1 and g.automatic and not g.practice and g.level==level,tag+" setup")
	check(g.difficulty==(1 if level<=76 else 2),tag+" difficulty")
	check(g.striker==1 and g.receiver==0 and g.rally==2 and g.leg.path.result=="in",tag+" feed")
	check(f.cue!=null and f.cue.player==0,tag+" visible cue")
	if f.cue==null:return {}
	var c:Dictionary=f.cue
	var contact:=Vector3(c.x,c.height,c.z)
	if reference.is_empty():
		reference.path=g.leg.path
		reference.contact=contact
		reference.mode=c.mode
	else:
		check(g.leg.path==reference.path,tag+" changed raw physics")
		check(c.mode==reference.mode and contact.is_equal_approx(reference.contact),tag+" changed contact")
	var rate:float=g.leg.rate
	var feed:float=g._feed_rate(g.players[1],kind)
	var base:=rate/feed
	var mark:Dictionary=g.leg.over if c.mode=="over" else g.leg.mark
	check(absf(float(c.delta)*rate-float(mark.t))<.00001,tag+" solver time")
	check(absf(c.delta-c.press-.078)<.00001,tag+" unheld lead")
	check(c.side==GRIP and c.press>0.,tag+" grip")
	var started:float=g._real
	var first_leg:=g.leg_id
	var held_zero:=-1.
	var hit:=-1.
	g.press(GRIP)
	for tick in range(4*120):
		if g.phase!="play":break
		if g.leg_id!=first_leg:
			if g.striker==0:hit=g._real-started
			break
		if held_zero<0.:
			var cue=g.frame().cue
			if cue==null:break
			if cue.press<=0.:
				held_zero=g._real-started
				g.release(GRIP)
		g.tick()
	check(held_zero>0. and held_zero<c.press,tag+" held lead")
	check(hit>held_zero and absf(hit-c.delta)<2.1*Round.STEP,tag+" actual hit")
	print("%s\t%d\t%d\t%s\t%.4f\t%.4f\t%.4f\t%.1f\t%.1f\t%.1f\t%.1f\t%.1f"%[
		kind,level,g.difficulty,c.mode,feed,base,rate,reference.path.speed*rate,
		c.press*1000.,held_zero*1000.,c.delta*1000.,hit*1000.])
	return {"feed":feed,"base":base,"rate":rate,"delta":c.delta,"press":c.press}

func _initialize():
	print("Seed 637, singles, CPU first reply, auto steps, forehand, no jump, quality .94, power .92, base 1, aimX .12, error 0")
	print("shot\tlevel\tdiff\tmode\tfeed\tbase\trate\tkm/h\tpress0_ms\theld0_ms\tdelta0_ms\thit_ms")
	for kind in HEIGHTS:
		var reference:={}
		var rows:={}
		var previous:={}
		for level in LEVELS:
			var row:=sample_launch(kind,level,reference)
			if row.is_empty():continue
			if previous:
				check(row.press<previous.press and row.delta<previous.delta,kind+" pace order")
			rows[level]=row
			previous=row
		if rows.size()!=LEVELS.size():continue
		check(is_equal_approx(rows[12].base,rows[76].base) and is_equal_approx(rows[77].base,rows[85].base),kind+" within-tier rate")
		check(rows[77].base>rows[76].base,kind+" tier increment")
		# Hold tier 1 fixed at the level-77 feed multiplier, then compare
		# with the tier-2 observation. This middle value is counterfactual.
		var predicted:float=rows[76].delta*rows[76].feed/rows[77].feed
		print("%s from=%s landing=%s target=%s 76->77 feed_only_ms=%.2f tier_only_ms=%.2f tier_rate_gain_pct=%.2f"%[
			kind,reference.path.from,reference.path.end.p,reference.contact,
			1000.*(predicted-rows[76].delta),1000.*(rows[77].delta-predicted),
			100.*(rows[77].base/rows[76].base-1.)])
	print("PACE checks=",checks," failures=",failures)
	quit(1 if failures else 0)
