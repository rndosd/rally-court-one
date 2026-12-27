extends SceneTree
## Closing the legs near the apex says little about the last part of the
## jump. Follow both knees from the first sole contact through the load.
const Round=preload("res://play/round.gd")
const Pilot=preload("res://play/pilot.gd")
const Body=preload("res://play/body.gd")
const Motion=preload("res://athlete/motion.gd")
var issues:=0
var landings:=[]
var supports:=0
var max_slip:=0.
var joint_error:=0.
var lunges:=0
var late_steps:=0
var no_support:=0
var previous_feet:={}
var brakes:=0
var heel_speed:=0.
var toe_speed:=0.
var bend_step:=0.

func check(ok:bool,where:String):
	if ok:return
	if issues<8:printerr("Landing check ",where)
	issues+=1

func shoe_marks(player,previous:Dictionary):
	for i in 2:
		var foot=player.feet.shoes[i]
		if foot.duration>0.:
			previous.erase(i)
			continue
		if previous.has(i):
			supports+=1
			max_slip=maxf(max_slip,foot.at.distance_to(previous[i]))
		previous[i]=foot.at

# Measure the shoe's last moving tick in court space. The two tread
# points correspond to the heel and toe used by step_turn.gd.
func braking(p:Dictionary,q:Dictionary,foot,tag:String,age:float):
	var leg=q.legs[1]
	var sole:Vector3=Vector3(p.x*p.f,0.,-p.z*p.f)+leg.sole
	var heel:Vector3=sole+leg.shoe*Vector3(0.,.006,.087)
	var toe:Vector3=sole+leg.shoe*Vector3(-.039951,.014577,-.180349)
	var bend=rad_to_deg((leg.knee-leg.hip).angle_to(leg.ankle-leg.knee))
	var prev:Dictionary=previous_feet.get(p.id,{})
	if prev and prev.at==p.act.at and absf(age)<.016:
		if prev.duration>0. and prev.duration<.084 and foot.duration==0.:
			brakes+=1
			var h=heel.distance_to(prev.heel)/Round.STEP
			var t=toe.distance_to(prev.toe)/Round.STEP
			var change=absf(bend-prev.bend)
			heel_speed=maxf(heel_speed,h)
			toe_speed=maxf(toe_speed,t)
			bend_step=maxf(bend_step,change)
			check(h<4. and t<5. and change<5.,tag+" sudden lunge stop")
	previous_feet[p.id]={"at":p.act.at,"heel":heel,"toe":toe,"bend":bend,"duration":foot.duration}

func sample(player,p:Dictionary,f:Dictionary,pending:Dictionary,tag:String):
	var land_age:float=f.clock-p.jumpAt-Body.HOP_TIME
	var net=p.act and p.act.kind=="swing" and p.act.tip.y<1.38 and absf(p.act.tip.z)<2.36
	if net:
		var pose=Motion.solve(p,f)
		braking(p,pose,player.feet.shoes[1],tag,f.clock-p.act.at)
		if not f.last or f.last.at!=f.clock or f.last.player!=p.id:return
		lunges+=1
		var shoes=player.feet.shoes
		if shoes[1].duration>0.:
			check(false,tag+" late front heel")
			late_steps+=1
			if shoes[0].duration>0.:no_support+=1
		check(pose.tip.distance_to(Motion.local(p,f.ball.p))<.00002,tag+" lunge contact")
		check(pose.legs[1].ankle.z<pose.legs[0].ankle.z,tag+" front foot")
	if land_age<0. or land_age>.176:return
	if land_age<Round.STEP:
		pending[p.id]={"jump":p.jumpAt,"label":tag,"marks":{},"ticks":0,
			"first":0.,"peak":0.,"span":0.,"spread":0.,
			"loaded":0.,"right_down":false,"push":false}
	var row:Dictionary=pending.get(p.id,{})
	if not row or row.jump!=p.jumpAt:return
	var q=Motion.solve(p,f)
	var left=q.legs[0]
	var right=q.legs[1]
	var gap:float=right.knee.x-left.knee.x
	var flex=rad_to_deg((left.knee-left.hip).angle_to(left.ankle-left.knee))
	if row.ticks==0:
		check(left.sole.y<.01 and right.sole.y>.02,tag+" lead foot")
		row.first=flex
		row.span=gap
	for leg in q.legs:
		joint_error=maxf(joint_error,absf(leg.hip.distance_to(leg.knee)-.443))
		joint_error=maxf(joint_error,absf(leg.ankle.distance_to(leg.knee)-.44))
	# Count compression while the left shoe actually bears the landing.
	# A high bend on the next recovery stride cannot replace this check.
	if player.feet.shoes[1].duration==0.:row.right_down=true
	if player.feet.shoes[0].duration>0.:
		if not row.push:check(row.right_down,tag+" first support lost")
		row.push=true
	if not row.push:row.loaded=maxf(row.loaded,flex)
	shoe_marks(player,row.marks)
	if row.ticks<=18:
		check(gap>.2,tag+" knees too close")
		row.spread=maxf(row.spread,gap)
	row.peak=maxf(row.peak,flex)
	row.ticks+=1
	if row.ticks==21:
		landings.append(row)
		# These are game-space guardrails on the visible pose. The
		# laboratory's landing task does not define the model's stance.
		check(row.first>10. and row.first<46.,row.label+" initial bend")
		check(row.loaded>row.first+10. and row.peak<84.,row.label+" load")
		check(row.span>.21 and row.span<.45 and row.spread<.53,row.label+" width")
		pending.erase(p.id)

func play(seed_n:int,n:int,level:int,length:int):
	var g=Round.new({"seed":seed_n,"level":level,"size":n,"points":7})
	g.live_match=true
	g.reading=true
	var pilot=Pilot.new(1,seed_n)
	var pending:={}
	previous_feet.clear()
	for tick in length:
		if g.is_over():break
		pilot.tick(g)
		var clock=g.clock
		g.tick()
		if g.clock==clock:continue
		if g.phase!="play":
			pending.clear()
			continue
		for player in g.teams[1]:
			var offset=g.clock-player.jump_at-Body.HOP_TIME
			var a=player.act
			var hit=a and a.kind=="swing" and absf(a.at-g.clock)<.035
			if not hit and (offset<0. or offset>.176):continue
			var f=g.frame()
			var tag="%d/%d/%d tick=%d id=%d"%[seed_n,n,level,tick,player.id]
			sample(player,f.players[player.id],f,pending,tag)

func _initialize():
	var deep=OS.get_cmdline_user_args().has("--deep")
	for n in [1,2]:
		for seed_n in ([2,6,869,21,71,637,4,19,611,441] if deep else [2,6,869,637,19,611]):
			play(seed_n,n,83 if seed_n in [2,6,21] else 52,5500 if deep else 2500)
	check(landings.size()>=4 and supports>80,"insufficient support samples")
	check(max_slip<.00001 and joint_error<.012,"foot or leg length")
	check(lunges>=4 and late_steps==0 and no_support==0,"grounded lunge")
	check(brakes>=(12 if deep else 2),"insufficient final steps")
	print("Short plants=",brakes," peak heel/toe m/s=",heel_speed,"/",toe_speed," bend deg/tick=",bend_step)
	for field in ["first","loaded","peak","span","spread"]:
		var values=[]
		for sample_row in landings:values.append(sample_row[field])
		if values.is_empty():continue
		values.sort()
		var median=(values[values.size()>>1]+values[(values.size()-1)>>1])*.5
		print("%s min/median/max %.3f %.3f %.3f"%[field,values[0],median,values.back()])
	print("Landings=",landings.size()," anchors=",supports," drift m=",max_slip,
		" leg error m=",joint_error," lunges=",lunges," late front=",late_steps,
		" both feet up=",no_support," failures=",issues)
	quit(1 if issues else 0)
