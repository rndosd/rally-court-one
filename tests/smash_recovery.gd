extends SceneTree
## 120 Hz, real singles and doubles. A second acceleration can hide just
## beyond the four launch samples. Include the return to guard, in world
## space, so delaying the same snap cannot make it pass.
const Round=preload("res://play/round.gd")
const Pilot=preload("res://play/pilot.gd")
const Motion=preload("res://athlete/motion.gd")
var failures:=0
var groups:={}
var counted:=0
var launch_samples:=0
var checked:=0
var trajectory:=0.
var joint_error:=0.
var backhand_turns:=0
var max_spread:=0.
var max_turn_change:=0.
var lifts:=0
var lifted:=0
var lift_launch:=0
var lift_peak:=Vector3.ZERO
var lift_late:=0.
var lift_rise:=INF
var lift_rebound:=0.

func world(p:Dictionary,v:Vector3)->Vector3:
	return Vector3(p.x+p.f*v.x,v.y,p.z-p.f*v.z)

func check(ok:bool,label:String):
	if ok:return
	if failures<8:printerr("Opponent follow-through: ",label)
	failures+=1

# Follow each airborne backhand from the end of its own launch to the
# recovery. Check travel and smoothness, not a fixed anatomical angle.
func backhand(row:Dictionary,q:Dictionary,step:int):
	var hip:float=q.waist.get_euler().y
	var chest:float=q.chest.get_euler().y
	var gap:=rad_to_deg(angle_difference(chest,hip))
	if step==4:
		row.turn={"hip":hip,"chest":chest,"start":gap,"peak":gap,"last":gap,"rate":0.,"change":0.}
		return
	var t:Dictionary=row.turn
	var rate:float=gap-t.last
	if step>5:t.change=maxf(t.change,absf(rate-t.rate))
	t.rate=rate
	t.last=gap
	t.peak=maxf(t.peak,gap)
	if step==15:
		check(angle_difference(t.chest,chest)<-.08 and angle_difference(t.hip,hip)>.08,
			row.label+" lost opposing chest and hip rotation")
	if step==31:
		var travel:float=t.peak-t.start
		check(travel>20. and travel<43. and t.peak-gap>25.,
			"%s backhand twist +%.2f, return %.2f deg"%[row.label,travel,t.peak-gap])
		check(t.change<1.5,"%s abrupt twist %.2f deg/tick²"%[row.label,t.change])
		max_spread=maxf(max_spread,travel)
		max_turn_change=maxf(max_turn_change,t.change)
		backhand_turns+=1

func measure(p:Dictionary,f:Dictionary,last:Dictionary,step:int,tag:String,n:int):
	var a:Dictionary=p.act
	var lift:bool=a.style=="lift"
	var q=Motion.solve(p,f)
	var head=world(p,q.tip)
	var wrist=world(p,q.wrist)
	var elbow=world(p,q.elbow)
	if step==-1:
		last[p.id]={"at":a.at,"step":step,"head":head,"wrist":wrist,"elbow":elbow,
			"stroke":0.,"hand":0.,"arm":0.,"late":0.,"fold":0.,"impulse":0.,"axis":Vector3.ZERO}
		return
	var row:Dictionary=last.get(p.id,{})
	if not row or a.at!=row.at or step!=row.step+1:return
	var speed=head.distance_to(row.head)/Round.STEP
	if step==0:
		if not f.last or f.last.at!=f.clock or f.last.player!=p.id or f.last.kind!=a.style:return
		check(a.has("outgoing") and head.distance_to(f.ball.p)<.00002,tag+" missed cork")
		row.impulse=speed
		row.axis=a.outgoing
		row.label=tag
		row.lowest=INF
		if lift:lifts+=1
		else:counted+=1
	elif step<=4:
		var carry:Vector3=head-a.tip
		var error:=rad_to_deg(carry.angle_to(row.axis))
		trajectory=maxf(trajectory,error)
		check(carry.length()>.001 and error<.05,tag+" initial trajectory")
		if lift:lift_launch+=1
		else:launch_samples+=1
	else:
		if step<=20:
			row.stroke=maxf(row.stroke,speed)
		else:
			row.late=maxf(row.late,speed)
		row.hand=maxf(row.hand,wrist.distance_to(row.wrist)/Round.STEP)
		row.arm=maxf(row.arm,elbow.distance_to(row.elbow)/Round.STEP)
		# Check that deceleration hasn't flattened either follow-through.
		if lift:
			var height:float=head.y-a.tip.y
			if step==18:
				# A very late upswing can reach a high peak but still read
				# as a block when the player sees the return at +150 ms.
				lift_rise=minf(lift_rise,height)
				check(height>.42,row.label+" lift rose too late")
			row.fold=maxf(row.fold,height)
			if row.fold-height>.005:
				row.lowest=minf(row.lowest,height)
			if is_finite(row.lowest):
				lift_rebound=maxf(lift_rebound,height-row.lowest)
				check(height-row.lowest<.01,row.label+" second upward flick")
		elif q.tip.y<q.shoulder.y:
			row.fold=maxf(row.fold,(q.shoulder.x-q.tip.x)*a.side)
		if step in [12,25,36]:
			check(q==Motion.solve(p,f),tag+" seek changed the pose")
		joint_error=maxf(joint_error,absf(q.tip.distance_to(q.grip)-Motion.SHAFT))
		joint_error=maxf(joint_error,absf(q.wrist.distance_to(q.elbow)-Motion.LOWER))
		joint_error=maxf(joint_error,absf(q.elbow.distance_to(q.shoulder)-Motion.UPPER))
		joint_error=maxf(joint_error,q.wrist.distance_to(q.grip+q.palm*Motion.CARPUS))
		if step==36:
			if lift:
				lifted+=1
				lift_peak=lift_peak.max(Vector3(row.stroke,row.hand,row.arm))
				lift_late=maxf(lift_late,row.late)
				check(maxf(row.stroke,row.late)<row.impulse,"%s lift impulse %.2f, follow %.2f, late %.2f"%[
					row.label,row.impulse,row.stroke,row.late])
				check(maxf(row.hand,row.arm)<7.5,row.label+" lift arm snap")
				check(row.fold>.17,row.label+" no rising lift")
				return
			checked+=1
			var group="%d%s"%[n,"F" if a.side>0 else "B"]
			if not groups.has(group):groups[group]=[]
			groups[group].append(row)
			check(row.stroke<row.impulse and row.late<row.impulse,
				"%s impact %.2f, follow %.2f, return %.2f m/s"%[row.label,row.impulse,row.stroke,row.late])
			check(maxf(row.hand,row.arm)<row.impulse,row.label+" hand outran impact")
			check(row.fold>.1,row.label+" absent wrap")
	if not lift and step>=4 and step<=31 and a.side<0 and a.air>.07:
		backhand(row,q,step)
	row.head=head
	row.wrist=wrist
	row.elbow=elbow
	row.step=step

func play(seed_n:int,n:int,level:int,ticks:int,lifts_only:=false):
	var g=Round.new({"seed":seed_n,"level":level,"size":n,"points":7})
	g.live_match=true
	g.reading=true
	var pilot=Pilot.new(1,seed_n)
	var last={}
	for tick in ticks:
		if g.is_over():break
		pilot.tick(g)
		var clock=g.clock
		g.tick()
		if g.clock==clock:continue
		for player in g.teams[1]:
			var a=player.act
			if not a or a.kind!="swing" or a.style not in ["smash","lift"]:continue
			if lifts_only and a.style!="lift":continue
			if g.phase!="play" and a.style!="lift":continue
			var step:=roundi((g.clock-a.at)/Round.STEP)
			if step< -1 or step>36:continue
			var f=g.frame()
			var tag="seed=%d size=%d level=%d tick=%d id=%d"%[seed_n,n,level,tick,player.id]
			measure(f.players[player.id],f,last,step,tag,n)

func _initialize():
	var deep=OS.get_cmdline_user_args().has("--deep")
	for n in [1,2]:
		for seed_n in ([2,6,21,71,637,869] if deep else [2,6]):
			play(seed_n,n,83 if seed_n in [2,6,21] else 52,5500 if deep else 4200)
		if deep:
			for seed_n in [13,19,32,50,121,147,333,407,861,1187,1220,2414]:
				play(seed_n,n,[12,46,85][seed_n%3],5500,true)
	for key in ["1F","1B","2F","2B"]:
		var rows:Array=groups.get(key,[])
		check(not rows.is_empty(),key+" missing")
		if rows.is_empty():continue
		var msg="%s n=%d (median/max, m/s except fold in metres)"%[key,rows.size()]
		for field in ["impulse","stroke","late","hand","arm","fold"]:
			var values=[]
			for row in rows:values.append(row[field])
			values.sort()
			var median=(values[values.size()>>1]+values[(values.size()-1)>>1])*.5
			msg+=" %s=%.2f/%.2f"%[field,median,values.back()]
		print(msg)
	check(checked>=9 and launch_samples>=checked*4,"insufficient complete swings")
	check(lifted>=8 and lift_launch>=lifted*4,"insufficient complete lifts")
	if deep:check(lifted>=140,"missing extended lift coverage")
	print("Min lift rise at 150 ms (m)=",lift_rise," largest secondary rise (m)=",lift_rebound)
	print("Lift contacts=",lifts," complete=",lifted," launch samples=",lift_launch,
		" head/wrist/elbow max m/s=",lift_peak," late head max m/s=",lift_late)
	check(joint_error<.0002,"grip or arm length")
	check(backhand_turns>0,"no airborne backhand")
	print("Airborne backhands=",backhand_turns," max additional twist (deg)=",max_spread,
		" max change (deg/tick²)=",max_turn_change)
	print("Smash contacts=",counted," complete=",checked," launch samples=",launch_samples,
		" angle error (deg)=",trajectory," joint error (m)=",joint_error," failures=",failures)
	quit(1 if failures else 0)
