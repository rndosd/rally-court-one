extends SceneTree
## Compare the measured swing, impact and subsequent flight. No shot label
## drives the trajectory here. Sample actual matches including both grips.
## Pass --varied for the longer 144-match set with four pilot styles.
const Round = preload("res://play/round.gd")
const Pilot = preload("res://play/pilot.gd")
const Motion = preload("res://athlete/motion.gd")

var rows: Array = []
var failures := 0
var pre_contact := 0
var points := {}
var worst_contact: Dictionary = {}
var biggest_in := 0.
var biggest_out := 0.
var drive_rise := 0.
var drive_turns: Array[float] = []
var forehand_turns: Array[float] = []
var grip_error := 0.
var max_smash_loft := 0.
var samples_checked := 0
var sum_in := 0.
var high_hands: Array = []
var drive_hands: Array = []
var rising := 0
var faces: Array[float] = []
var approaches: Array[float] = []
var speeds := {}

func check(ok: bool, what: String):
	if ok: return
	if failures < 8: printerr(what)
	failures += 1

func measure(p: Dictionary, f: Dictionary) -> Dictionary:
	var q := Motion.solve(p, f)
	grip_error=maxf(grip_error,q.wrist.distance_to(q.grip+q.palm*Motion.CARPUS))
	grip_error=maxf(grip_error,q.grip.distance_to(q.tip-q.racket.y*Motion.SHAFT))
	var tip: Vector3 = q.tip
	var center := Vector3(p.x+tip.x*p.f, tip.y, p.z-tip.z*p.f)
	var normal:Vector3=q.racket.z
	normal=Vector3(normal.x*p.f,normal.y,-normal.z*p.f)
	return {"center":center,"stroke":q.stroke,"frame":f.clock,"normal":normal,
		"head":q.tip.y-q.shoulder.y,"grip":absf(rad_to_deg(q.handle-Motion.READY.x))}

func windup(p: Dictionary, f: Dictionary) -> Dictionary:
	# Compare the ordering of prepared strokes. The sensor reference's
	# time zero is the elbow extension peak, not the game's impact.
	var q := Motion.solve(p,f)
	var leg: Dictionary = q.legs[1]
	var flex: float = PI - (leg.hip-leg.knee).angle_to(leg.ankle-leg.knee)
	return {"at":p.act.at,"stroke":q.stroke,"hand":q.grip.y-q.shoulder.y,
		"head":q.tip.y-q.shoulder.y,"knee":rad_to_deg(flex),
		"upper":rad_to_deg(Vector3.DOWN.angle_to(q.elbow-q.shoulder))}

func compare_cue(cue: Dictionary, row: Dictionary):
	check(cue.stroke==row.clip,"changed clip at contact")
	if cue.stroke=="Drive":
		if row.h<1.53 and row.launch>=18.:
			# Below the tape, the head needs room to come up. Check the
			# hand and upward approach too, then the exit at +100 ms.
			check(cue.head>-.46 and cue.head<-.10 and cue.hand<0. and row.rise>0.,
				"missing low drive preparation "+str(row))
		else:
			check(absf(cue.head)<.22,"drive prepared outside the shoulder band "+str(row))
		if row.side<0: drive_hands.append(cue)
	elif cue.stroke=="HighClear" and row.side>0:
		check(cue.head>.35 and cue.hand>.12,"clear prepared as drive")
		high_hands.append(cue)

func average(group: Array, key: String) -> float:
	var total:=0.
	for cue in group: total+=cue[key]
	return total/maxi(group.size(),1)

func match_run(seed_n: int, count: int, level: int, length: int, role:=1, direct:=false):
	var g = Round.new({"seed":seed_n, "level":level, "size":count, "points":7,"auto":not direct})
	g.live_match = true
	g.reading = true
	var pilot = Pilot.new(role, seed_n)
	var before = {}
	var windups = {}
	var latest = {}
	var drives = {}
	var strikes = {}
	# Finish observing the last stroke even when it lands on the cut.
	# The extra steps cannot admit another contact to the sample.
	for tick in length+12:
		if g.is_over(): break
		pilot.tick(g)
		var clock = g.clock
		g.tick()
		if g.clock == clock: continue
		for player in g.teams[1]:
			var a = player.act
			if a.is_empty() or a.kind != "swing": continue
			var dt = roundi((g.clock-a.at)/Round.STEP)
			if tick>=length and dt<=0: continue
			if dt==-12 and a.at-a.start>=.15 and a.air<.04:
				var pose=g.frame()
				windups[player.id]=windup(pose.players[player.id],pose)
			# A low drive is still a drive. Check what the player can see
			# on both sides of impact, regardless of the clip name.
			if a.style=="drive" and dt in [-6,12]:
				var pose=g.frame()
				var head:float=measure(pose.players[player.id],pose).head
				if dt==-6:
					drives[player.id]={"at":a.at,"head":head}
				elif strikes.has(player.id) and strikes[player.id].at==a.at:
					strikes[player.id].finish=head
			if dt < -4 or dt > 4: continue
			var f = g.frame()
			var p = f.players[player.id]
			if dt < 0:
				check(not p.act.has("outgoing"), "pre-contact launch disclosed")
				pre_contact += 1
				if dt==-4 and a.style=="drive" and a.at-a.start<.09:
					if drives.has(p.id) and drives[p.id].at==a.at:
						drives[p.id].entry=measure(p,f).center
				if dt == -2: before[p.id] = [measure(p, f),p.act]
				if dt == -1: latest[p.id] = measure(p,f).center
				continue
			if not f.last or f.last.player != p.id or absf(f.last.at-a.at) > .00001: continue
			var sample = measure(p, f)
			if dt == 0:
				var path = g.leg.path
				var v: Vector3 = path.velocity
				var high: float = path.from.y
				for pt in path.pos: high = maxf(high, pt.y)
				check(p.act.has("outgoing") and p.act.outgoing.is_equal_approx(v*float(g.leg.rate)), "velocity mismatch")
				check(sample.center.distance_to(path.from)<.0001 and sample.center.distance_to(f.ball.p)<.0001, "off strings")
				if not before.has(p.id): continue
				var prev = before[p.id][0]
				check(not before[p.id][1].has("outgoing"), "aliased old snapshot")
				var approach: Vector3 = sample.center - prev.center
				var face:=rad_to_deg(acos(clampf(absf(sample.normal.dot(v.normalized())),0.,1.)))
				var speed:float=sample.center.distance_to(latest[p.id])/Round.STEP
				var row = {"seed":seed_n,"level":level,"size":count,"tick":tick,"role":role,"direct":direct,
					"player":p.id,"at":a.at,"lead_ms":1000.*(a.at-a.start),
					"kind":f.last.kind,"clip":sample.stroke,"side":a.side,"h":path.from.y,"z":path.from.z,
					"net":path.net.get("margin",-1.),"end":path.end.p.z,"apex":high,
					"launch":rad_to_deg(asin(v.normalized().y)),"angle_in":rad_to_deg(approach.angle_to(v)),
					"face":face,"speed":speed,"after":0.,"handle":sample.grip,
					"rise":approach.y,"rise_out":0.,"error":0.,"result":path.result,"frames":0}
				if drives.has(p.id) and drives[p.id].at==a.at:
					row["load"]=drives[p.id].head
					# Two 60 Hz intervals. A last-moment reversal can hide
					# behind a correct final approach and follow-through.
					if drives[p.id].has("entry"):
						var previous:Vector3=prev.center-drives[p.id].entry
						var turn:=rad_to_deg(previous.angle_to(approach))
						row["turn"]=turn
						if a.side<0: drive_turns.append(turn)
						else: forehand_turns.append(turn)
						check(previous.length()>.01 and turn<45.,"rushed drive reversed "+str(row))
				strikes[p.id] = row
				rows.append(row)
				if windups.has(p.id) and windups[p.id].at==a.at:
					row["windup"]=windups[p.id]
					compare_cue(row.windup,row)
			elif strikes.has(p.id) and strikes[p.id].at==a.at:
				var row = strikes[p.id]
				var travel: Vector3 = sample.center - a.tip
				var angle = rad_to_deg(travel.angle_to(g.leg.path.velocity))
				row.error = maxf(row.error, angle)
				row.rise_out = travel.y
				if dt==1:row.after=travel.length()/Round.STEP
				row.frames += 1
				check(travel.length()>.0001 and angle<.05, "mismatched travel "+str(row))

func _initialize():
	var args=OS.get_cmdline_user_args()
	var deep=args.has("--deep")
	var varied=args.has("--varied")
	if varied:
		for i in 144:
			match_run(10000+i*313,1+i%2,[12,46,85][(i/2)%3],8400,(i/6)%4,(i/24)%2==0)
	else:
		var seeds=[2,6,637,869] if not deep else [2,6,637,869,21,71,806,74,69,131,541,611,1633,38,44,101]
		for n in [1,2]:
			for seed_n in seeds:
				match_run(seed_n,n,83 if seed_n%2==0 else 52,14500 if deep else 4300)
		if not deep:
			# Keep both 83 ms backhand preparations in the short run.
			# These matches are already covered by the deep seed set.
			match_run(611,2,52,2588)
			match_run(541,1,52,12787)
		if deep:
			# Rushed forehands, a rising drive on each grip, and a
			# shoulder-height clear on a jump. Include a final-tick hit.
			match_run(10313,2,12,707,0,true)
			match_run(35666,1,85,5882)
			match_run(12191,2,12,2021,1,true)
			match_run(53507,2,12,3208,3)
			match_run(47873,2,12,4041,0)
	for r in rows:
		# Distinguish a high contact from a drive turning into a lob.
		# A low drive must sometimes rise to clear the tape. Use both
		# height gained and initial angle, not a fixed world height.
		var rise:float = r.apex-r.h
		if r.kind=="drive":
			drive_rise=maxf(drive_rise,rise)
			check(r.clip=="Drive" and rise<1.2 and r.launch<32., "looping drive "+str(r))
			if r.launch>=18.:
				rising+=1
				check(r.get("load",0.)<-.10 and r.get("finish",0.)>.06,
					"flat block on rising drive "+str(r))
		if r.kind=="smash":
			max_smash_loft=maxf(max_smash_loft,rise)
			check(r.clip=="JumpSmash" and rise<.12 and r.rise<0., "smash/pop-up "+str(r))
		if r.kind=="lift":
			check(r.clip=="Lift" and r.rise>0. and r.launch>0., "flat lift "+str(r))
		if r.kind=="clear":
			check(r.clip in ["HighClear","Lift"] and r.rise>0. and r.launch>0., "incorrect clear "+str(r))
		check(r.angle_in<45., "reverse contact "+str(r))
		check(r.handle<25.,"racket spun in hand")
		check(r.after>0. and r.after<r.speed+.05,"racket accelerated after contact "+str(r))
		approaches.append(r.angle_in)
		faces.append(r.face)
		if not speeds.has(r.kind):speeds[r.kind]=[]
		speeds[r.kind].append(r)
		sum_in+=r.angle_in
		if r.angle_in>biggest_in:
			biggest_in=r.angle_in
			worst_contact=r
		biggest_out=maxf(biggest_out,r.error)
		samples_checked+=r.frames
		var key = r.kind + ("_bh" if r.side<0 else "_fh")
		if not points.has(key): points[key]=[]
		points[key].append(r)
	for key in points:
		var samples=points[key]
		var msg="%s n=%d " % [key,samples.size()]
		for k in ["launch","apex","h","angle_in","rise","error","face","speed","after"]:
			var data=[]
			for r in samples: data.append(r[k])
			msg+=" %s=[%.3f,%.3f]"%[k,data.min(),data.max()]
		print(msg)
	if args.has("--output"):
		var out=FileAccess.open(args[args.find("--output")+1],FileAccess.WRITE)
		out.store_string(JSON.stringify(rows))
		out.close()
	for kind in ["drive","smash","lift"]:
		for grip in ["_fh","_bh"]: check(points.has(kind+grip),"missing "+kind+grip)
	var mean_in:=sum_in/maxi(rows.size(),1)
	faces.sort()
	approaches.sort()
	var p95:=ceili(.95*faces.size())-1
	if worst_contact:
		print("Max approach %.3f deg at size=%d level=%d seed=%d tick=%d %s side=%d" % [
			biggest_in,worst_contact["size"],worst_contact.level,worst_contact.seed,worst_contact.tick,
			worst_contact.kind,worst_contact.side])
	check(mean_in<8. and biggest_in<27. and approaches[p95]<16., "approach vs flight")
	check(faces[p95]<20. and faces.max()<36., "edge-on return")
	print("P95 approach %.3f deg, face %.3f deg, max face %.3f deg. Rising drives %d" % [
		approaches[p95],faces[p95],faces.max(),rising])
	for kind in speeds:
		print("%s n=%d last / next tick %.3f / %.3f m/s" % [kind,speeds[kind].size(),
			average(speeds[kind],"speed"),average(speeds[kind],"after")])
	if deep:
		check(rising>=4,"missing steep drives")
		var prior:=INF
		for kind in ["smash","clear","drive","lift","drop"]:
			var speed:=average(speeds[kind],"speed")
			check(speed<prior-.8,"stroke speed hierarchy")
			prior=speed
		check(high_hands.size()>=30 and drive_hands.size()>=3,"prepared stroke coverage")
		check(average(high_hands,"hand")>average(drive_hands,"hand")+.25,"clear / drive setup")
		check(average(high_hands,"upper")>average(drive_hands,"upper")+20.,"clear / drive upper arm")
		for group in [high_hands,drive_hands]:
			if group.size():
				print("%s n=%d at -100 ms: grip above shoulder %.2f cm, upper arm %.2f deg, knee flexion %.2f deg" % [
					group[0].stroke, group.size(), average(group,"hand")*100., average(group,"upper"), average(group,"knee")])
	print("Mean pre-contact approach vs initial flight %.3f deg" % mean_in)
	check(samples_checked>=rows.size()*3.8 and pre_contact>=rows.size()*3.8,"insufficient leading or trailing samples")
	check(drive_turns.size()>=2,"missing rushed backhand drives")
	if deep or varied:
		check(forehand_turns.size()>=2,"missing rushed forehand drives")
		print("Rushed forehand drives=",forehand_turns.size()," max approach turn (deg)=",forehand_turns.max())
	check(grip_error<.0002,"wrist or racket detached from grip")
	print("Rushed backhand drives=",drive_turns.size()," max approach turn (deg)=",drive_turns.max(),
		" peak grip error (m)=",grip_error)
	print("Max pre/post angle (deg) ",biggest_in," / ",biggest_out,"  drive/smash rise (m) ",drive_rise," / ",max_smash_loft,"   post samples ",samples_checked)
	print("Stroke flight contacts=",rows.size()," pre-contact=",pre_contact," failures=",failures)
	quit(1 if failures else 0)
