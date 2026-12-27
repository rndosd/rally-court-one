extends SceneTree
## godot --headless --path pc -s ../tests/stroke_cues.gd
## Measure the far player in local metres. Transform the string bed back
## to game coordinates to compare its follow-through with the actual shot.
const Motion=preload("res://athlete/motion.gd")
const Round=preload("res://play/round.gd")
const Pilot=preload("res://play/pilot.gd")
const CLIPS={"smash":"JumpSmash","lift":"Lift","clear":"HighClear","drop":"Drop","net":"NetLunge"}
var checks:=0
var failures:=0
var contacts:=0
var follows:=0
var max_angle:=0.
var max_wrist:=0.
var max_tip:=0.
var max_racket:=0.
var max_handle:=0.
var totals={}
var face=[]

func check(ok:bool,label:String):
	checks+=1
	if ok:return
	if failures<10:printerr("STROKE FAIL ",label)
	failures+=1

func world(p:Dictionary,v:Vector3)->Vector3:
	return Vector3(p.x+p.f*v.x,v.y,p.z-p.f*v.z)

func staged():
	var g=Round.new({"seed":637})
	g.live_match=true
	for i in 180:g.tick()
	var f=g.frame()
	f.phase="play"
	f.clock=1.93
	var p=f.players[1]
	var neutral=Motion.solve(p,f)
	f.players[0].act={"kind":"swing","start":1.81,"at":1.99,"style":"smash","tip":Vector3.ONE}
	f.eye.aim=Vector2.RIGHT
	check(neutral==Motion.solve(p,f),"responded to human wind-up")
	f.players[0].act.at=2.04
	f.eye.aim=Vector2.LEFT
	check(neutral==Motion.solve(p,f),"responded to changed timing or aim")
	f.last={"team":0,"at":f.clock-.12}
	check(neutral==Motion.solve(p,f),"guard inside 125 ms")
	f.last=null
	p.ready=.84
	var clips={}
	for style in ["smash","lift","drive","clear","drop","net"]:
		for side in [1,-1]:
			var h=2.31 if style=="smash" else 2.05 if style in ["clear","drop"] else (1.26 if style=="drive" else .92)
			p.high=1. if h>=1.7 else .0
			p.back=1. if side<0 else .0
			var tip=Vector3(p.x+side*.48*p.f,h,p.z+.61*p.f)
			if style=="smash":
				var reach=Vector2(.47,.452) if side>0 else Vector2(.33,.52)
				tip=Vector3(p.x+side*reach.x*p.f,h,p.z+reach.y*p.f)
			p.act={"kind":"swing","style":style,"side":side,"tip":tip,"start":1.8,"at":2.,"end":2.342}
			f.clock=1.95 if style=="smash" else 1.9
			var load=Motion.solve(p,f)
			clips[load.stroke]=true
			check(load.stroke==CLIPS.get(style,"Drive"),"grip / "+style)
			# The sensor reference uses the elbow-extension peak, not
			# contact. Require only the ordering of the two gestures.
			if side==1 and style=="clear":
				check(load.grip.y-load.shoulder.y>.2,"clear hand raised")
			if side==-1 and style=="drive":
				check(absf(load.grip.y-load.shoulder.y)<.16,"compact drive hand")
			p.act.outgoing=Vector3(6.,5.,-18.)
			check(load==Motion.solve(p,f),"leaked direction before contact")
			f.clock=2.
			check(world(p,Motion.solve(p,f).tip).distance_to(tip)<.00001,"contact")
			f.clock=2.20 if style=="smash" else 2.15
			var finish=Motion.solve(p,f)
			match style:
				"smash":
					check(load.tip.y>2. and load.wrist.y>1.64 and load.shoulder.y>1.36,"high coil")
					check(load.elbow.y>load.shoulder.y and load.elbow.z<load.wrist.z,"elbow leads head")
					check(finish.tip.y<1.42 and finish.tip.x*side<-.32,"smash finish")
				"lift":
					check(load.tip.y<.75 and load.anchor.y<.79,"low coil")
					check(finish.tip.y>1.48,"lift finish")
				"drive":
					check(absf(load.tip.y-load.shoulder.y)<.1 and absf(finish.tip.y-load.tip.y)<.2,"compact block")
			f.clock=2.033
			for velocity in [Vector3(7.,4.,-15.),Vector3(-5.,-3.,-27.)]:
				p.act.outgoing=velocity
				var carry=world(p,Motion.solve(p,f).tip)-tip
				check(carry.normalized().dot(velocity.normalized())>.9999,"mirrored follow "+style)
	check(clips.size()==6,"bank coverage")

func live(seed_n:int):
	var g=Round.new({"seed":seed_n,"level":52,"size":1,"points":4})
	g.live_match=true
	g.reading=true
	var pilot=Pilot.new(1,seed_n)
	var prev={}
	for i in 12000:
		if g.is_over():break
		pilot.tick(g)
		var clock=g.clock
		g.tick()
		if clock==g.clock or not g.players[1].act or g.players[1].act.kind!="swing":continue
		var f=g.frame()
		var p=f.players[1]
		var a=p.act
		var age=g.clock-a.at
		var q=Motion.solve(p,f)
		check(absf(q.elbow.distance_to(q.shoulder)-Motion.UPPER)<.0002,"upper arm")
		check(absf(q.wrist.distance_to(q.elbow)-Motion.LOWER)<.0002,"forearm")
		check(absf(q.tip.distance_to(q.grip)-Motion.SHAFT)<.0002,"grip")
		check(q.tip.is_finite() and q.wrist.is_finite() and q.skull.is_finite(),"finite")
		if prev and prev.at==a.at:
			max_wrist=maxf(max_wrist,q.wrist.distance_to(prev.pose.wrist))
			max_tip=maxf(max_tip,q.tip.distance_to(prev.pose.tip))
			var prior:Quaternion=prev.pose.racket.get_rotation_quaternion()
			max_racket=maxf(max_racket,rad_to_deg(prior.angle_to(q.racket.get_rotation_quaternion())))
		max_handle=maxf(max_handle,absf(rad_to_deg(q.handle-Motion.READY.x)))
		prev={"at":a.at,"pose":q}
		if age<-.00001:check(not a.has("outgoing"),"pre-contact velocity")
		if absf(age)<.00001 and g.striker==1:
			contacts+=1
			check(world(p,q.tip).distance_to(f.ball.p)<.00002,"cork")
			check(a.get("outgoing",Vector3.ZERO)==g.leg.path.velocity*float(g.leg.rate),"launch")
			var v=g.leg.path.velocity.normalized()
			face.append(absf(q.racket.z.dot(Vector3(v.x*p.f,v.y,-v.z*p.f))))
		if age>.00001 and age<.034 and g.striker==1:
			follows+=1
			var carry=world(p,q.tip)-a.tip
			var angle=rad_to_deg(carry.angle_to(g.leg.path.velocity))
			max_angle=maxf(max_angle,angle)
			check(carry.length()>.001 and angle<.05,"departure axis "+str(angle))
			check(q==Motion.solve(p,f),"seek")
		if a.style in ["smash","drive","lift"] and absf(age+.05)<.001:
			if not totals.has(a.style):totals[a.style]=[]
			totals[a.style].append([q.anchor.y-p.y,q.shoulder.y-p.y,q.elbow.y-p.y,q.wrist.y-p.y,q.tip.y-p.y])

# A rushed doubles clear can put the shaft almost parallel to the
# intended launch. The face must not flip through that projection pole.
func low_clears(seed_n:int,level:int,ticks:int):
	var g=Round.new({"seed":seed_n,"level":level,"size":2,"points":7})
	g.live_match=true
	g.reading=true
	var pilot=Pilot.new(1,seed_n)
	var prev={}
	var samples:=0
	for i in ticks:
		if g.is_over():break
		pilot.tick(g)
		g.tick()
		for player in g.teams[1]:
			var a=player.act
			if not a or a.kind!="swing" or a.side<0 or a.style!="clear":continue
			if a.tip.y-a.air>1.8 or a.at-a.start>.1:continue
			if g.clock<a.at-.1 or g.clock>a.at+.1:continue
			var f=g.frame()
			var p=f.players[player.id]
			var q=Motion.solve(p,f)
			var old=prev.get(p.id,{})
			if old and old.at==a.at:
				var rotation=q.racket.get_rotation_quaternion().angle_to(old.racket)
				check(rad_to_deg(rotation)<35.,"low clear racket flip")
				check(q.wrist.distance_to(old.wrist)<.22,"low clear wrist jump")
			prev[p.id]={"at":a.at,"wrist":q.wrist,"racket":q.racket.get_rotation_quaternion()}
			if absf(g.clock-a.at)<.00001 and g.striker==p.id:
				samples+=1
				var v=g.leg.path.velocity.normalized()
				check(world(p,q.tip).distance_to(f.ball.p)<.00002,"low clear cork")
				check(absf(q.racket.z.dot(Vector3(v.x*p.f,v.y,-v.z*p.f)))>.85,"low clear edge hit")
	check(samples>0,"low clear coverage "+str(seed_n))

func _initialize():
	staged()
	low_clears(19,46,4120)
	low_clears(637,85,4500)
	for seed_n in [637,869]:live(seed_n)
	for style in totals:
		var avg=[]
		for i in 5:
			var h=0.
			for sample in totals[style]:h+=sample[i]
			avg.append(roundi(1000*h/totals[style].size()))
		print(style," -50ms n=",totals[style].size()," hip/shoulder/elbow/wrist/strings (mm) ",avg)
	check(contacts>=10 and follows>=contacts*3,"match coverage")
	check(max_wrist<.22 and max_tip<.285,"arm continuity")
	check(max_racket<35. and max_handle<25.,"racket / grip discontinuity")
	check(not face.is_empty() and face.min()>.85,"edge hit")
	print("minimum face cosine ",face.min()," peak racket deg/tick ",max_racket," grip turn deg ",max_handle)
	print("Stroke cues contacts=",contacts," follow frames=",follows," max angle=",max_angle,
		" deg, wrist/tip m per tick=",max_wrist,"/",max_tip," checks=",checks," failures=",failures)
	quit(1 if failures else 0)
