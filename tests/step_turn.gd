extends SceneTree
## Match posture against observed footwork in game space. No extra camera
## or artificial jump triggers. Report left/right in the athlete's frame.
const Round=preload("res://play/round.gd")
const Pilot=preload("res://play/pilot.gd")
const Motion=preload("res://athlete/motion.gd")
const Body=preload("res://play/body.gd")
const Runner=preload("res://athlete/runner.gd")
var groups={}
var previous={}
var jumps=0
var defects=0
var max_waist=0.
var max_chest=0.
var max_foot=0.
var drift=0.
var tracked:=0
var gaze_error:=0.
var strides:=0
var shoe_angle:=0.
var lunges:=0
var recoveries:=0
var max_spread:=0.
var recent: Array[float]=[]
var last_200: Array[float]=[]
var treads: Array[PackedVector3Array]=[]
var heels:=0
var toe_frames:=0
var roll_pairs:=0
var slip:=0.
var lowest:=INF
var highest:=-INF
var rear_turn:=0.
var retreat:=0

# Actual kit vertices in the shoe bones' coordinates, independent of
# the animation code. The lowest part moves from heel to toe.
func sole_mesh(bone:int)->PackedVector3Array:
	var mesh:=Runner.KIT.surface_get_arrays(0)
	var tread:=PackedVector3Array()
	for i in mesh[Mesh.ARRAY_VERTEX].size():
		if mesh[Mesh.ARRAY_BONES][4*i]!=bone or mesh[Mesh.ARRAY_WEIGHTS][4*i]<.999:continue
		var v:Vector3=Runner.BIND.get_bind_pose(bone)*mesh[Mesh.ARRAY_VERTEX][i]
		if v.y<.026:tread.append(v)
	return tread

func check_plant(p:Dictionary,q:Dictionary,feet):
	var body:=Vector3(p.x*p.f,0.,-p.z*p.f)
	for i in 2:
		var shoe=feet.shoes[i]
		if shoe.duration>0.:continue
		var leg:Dictionary=q.legs[i]
		var pitch:float=leg.shoe.get_euler().x
		if i==1 and shoe.grounded==0. and pitch>.17:heels+=1
		if i==0 and pitch<-.21:toe_frames+=1
		var height:=INF
		for vertex in treads[i]:
			height=minf(height,leg.sole.y+(leg.shoe*vertex).y)
		lowest=minf(lowest,height)
		highest=maxf(highest,height)
		if absf(pitch)<.02:continue
		# Check an actual heel or toe vertex against the flat tread at
		# the simulation's fixed anchor. The ankle itself travels.
		var edge:=Vector3(.039951*(1-2*i),.014577,-.180349) if pitch<0. else Vector3(0,.006,.087)
		var expected:=Vector3(shoe.at.x,0.,-shoe.at.y)+Basis(Vector3.UP,shoe.yaw)*(edge-Vector3(0.,0.,.006))
		var actual:Vector3=body+leg.sole+leg.shoe*edge
		slip=maxf(slip,(actual-expected).slide(Vector3.UP).length())
		roll_pairs+=1

func check(ok:bool,note:String):
	if ok:return
	defects+=1
	if defects<8:printerr("STEP FAIL ",note)

func measure(name:String,p:Dictionary,q:Dictionary):
	if not groups.has(name):groups[name]=[]
	var left=q.legs[0]
	var right=q.legs[1]
	var pair=right.ankle-left.ankle
	var shoulder=rad_to_deg(q.chest.get_euler().y)
	var waist=rad_to_deg(q.waist.get_euler().y)
	groups[name].append([absf(shoulder),absf(waist),absf(right.knee.x-left.knee.x),pair.y,-pair.z,
		right.knee.y-left.knee.y,shoulder,waist])

func alignment(p:Dictionary,f:Dictionary,q:Dictionary,phase:float,speed:float,feet):
	# Use the current visible cork. Exclude paths already behind the player
	# and never count the same paused contact more than once.
	var ball:=Motion.local(p,f.ball.p)
	var angle:=rad_to_deg((-q.head.z).angle_to(ball-q.skull))
	if f.last and f.last.player==p.id and f.last.at==f.clock and p.act and p.act.kind=="swing":
		last_200.append_array(recent)
		recent.clear()
	recent.append(angle)
	if recent.size()>24:recent.pop_front()
	if f.receiver==1 and p.lead and ball.z<-.34:
		gaze_error+=angle
		tracked+=1
	var left:Dictionary=q.legs[0]
	var right:Dictionary=q.legs[1]
	if phase>=.25 and phase<=.75:
		var span:float=right.knee.x-left.knee.x
		max_spread=maxf(max_spread,span)
		check(span>.15 and span<.33,"knees crossed or spread during scissor")
	elif not p.act and p.y==0. and speed>2.65:
		if p.vz*p.f< -absf(p.vx):
			rear_turn+=rad_to_deg(q.chest.get_euler().y)
			retreat+=1
		for i in 2:
			if q.legs[i].sole.y<.00101 and q.legs[1-i].sole.y>.02:
				shoe_angle+=rad_to_deg(absf(angle_difference(q.legs[i].yaw,q.waist.get_euler().y)))
				strides+=1
	elif p.act and p.act.kind=="swing" and p.act.tip.y<1.38 and absf(p.act.tip.z)<2.36:
		var age:float=f.clock-p.act.at
		check_plant(p,q,feet)
		if absf(age)<.00001:
			check(right.ankle.z<left.ankle.z-.2,"net lunge on wrong foot")
			lunges+=1
		elif absf(age-.30)<.00001:
			check(q.anchor.y>.79 and absf(q.chest.get_euler().y)<.36,"lunge recovery")
			recoveries+=1

func examine(p:Dictionary,f:Dictionary,feet):
	var age=f.clock-p.jumpAt
	var phase=age/Body.HOP_TIME
	var q=Motion.solve(p,f)
	var speed=Vector2(p.vx,p.vz)*p.f
	if not previous or f.clock>previous.clock:alignment(p,f,q,phase,speed.length(),feet)
	if previous:
		max_waist=maxf(max_waist,previous.q.waist.get_rotation_quaternion().angle_to(q.waist.get_rotation_quaternion()))
		max_chest=maxf(max_chest,previous.q.chest.get_rotation_quaternion().angle_to(q.chest.get_rotation_quaternion()))
		for i in 2:
			var old=previous.q.legs[i].sole
			var now=q.legs[i].sole
			var d=(now-old-Vector3((p.x-previous.p.x),0.,previous.p.z-p.z)).length()
			if old.y<.00101 and now.y<.00101:drift=maxf(drift,d)
			if phase>0. and phase<1.1:max_foot=maxf(max_foot,d)
	previous={"p":p,"q":q,"clock":f.clock}
	if phase>0. and phase<=1.:
		if absf(phase-.25)<.0066:measure("takeoff",p,q)
		if absf(phase-.75)<.0066:measure("descent",p,q)
		if f.last and f.last.player==p.id and f.last.at==f.clock and f.last.kind=="smash":
			jumps+=1
			measure("smash",p,q)
			check(q.legs[1].knee.y>q.legs[0].knee.y,"racket knee below trailing knee")
	elif phase>=1. and phase<1.+Round.STEP/Body.HOP_TIME:
		measure("landing",p,q)
		check(q.legs[0].sole.y<.01 and q.legs[1].sole.y>.02,"landing order")
	elif p.act and p.act.kind=="swing" and p.act.tip.y<1.38 and absf(p.act.tip.z)<2.36 and absf(p.act.at-f.clock)<.045:
		measure("lunge",p,q)
	elif not p.act and speed.length()>2.65:
		if absf(speed.x)>absf(speed.y):measure("side",p,q)
		elif speed.y<0:measure("back",p,q)
		else:measure("forward",p,q)
	elif not p.act and speed.length()<.15:measure("idle",p,q)

func play(seed_n:int):
	var g=Round.new({"seed":seed_n,"level":83,"size":1,"points":7})
	g.live_match=true
	g.reading=true
	var pilot=Pilot.new(1,seed_n)
	previous={}
	recent.clear()
	for i in 3900:
		pilot.tick(g)
		g.tick()
		if g.is_over():break
		if g.phase!="play":
			previous={}
			recent.clear()
			continue
		var f=g.frame()
		examine(f.players[1],f,g.players[1].feet)

func _initialize():
	for i in 2:treads.append(sole_mesh(59+i))
	for seed_n in [2,6,21,869]:play(seed_n)
	for name in groups:
		var avg=[]
		for i in 8:
			var total=0.
			for row in groups[name]:total+=row[i]
			avg.append(snappedf(total/groups[name].size(),.001))
		print(name," n=",groups[name].size(),"  ",avg)
	check(jumps>=4 and groups.has("side") and groups.has("back") and groups.has("lunge"),"coverage")
	check(drift<.0001,"planted drift")
	check(max_waist<.29 and max_chest<.26 and max_foot<.22,"joint continuity")
	check(lunges>=6 and recoveries>=6 and max_spread>.15,"lunge / jump coverage")
	check(tracked>4000 and gaze_error/tracked<8.,"head tracking")
	check(retreat>1000 and rear_turn/retreat< -20.,"racket shoulder not withdrawn")
	check(heels>=6 and toe_frames>=80 and roll_pairs>=200,"heel / toe contacts")
	check(slip<.001 and lowest>=-.0008 and highest<.005,"rolling sole moved or floated")
	last_200.sort()
	var p95:=last_200[ceili(.95*last_200.size())-1] if last_200 else INF
	check(last_200.size()>900 and p95<21.,"close tracking")
	print("Last 200ms n=%d p95 gaze %.2f deg, rear yaw %.2f deg" % [
		last_200.size(),p95,rear_turn/maxi(1,retreat)])
	print("Heel landings %d, toe frames %d, rolling anchors %d, slip %.5f mm, clearance %.3f..%.3f mm" % [
		heels,toe_frames,roll_pairs,1000.*slip,1000.*lowest,1000.*highest])
	check(strides>1600 and shoe_angle/strides<18.,"turn over supporting shoe")
	print("Incoming n=%d face to cork %.3f deg, steps n=%d hip to planted shoe %.3f deg, knees max %.1f cm, lunges %d returns %d" % [
		tracked,gaze_error/maxi(1,tracked),strides,shoe_angle/maxi(1,strides),100.*max_spread,lunges,recoveries])
	print("Footwork jumps=",jumps," max turn (pelvis, chest) deg/tick ",rad_to_deg(max_waist)," / ",rad_to_deg(max_chest)," max shoe jump=",max_foot," plant drift=",drift," defects=",defects)
	quit(1 if defects else 0)
