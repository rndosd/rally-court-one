extends SceneTree
## Peak linear speed of each marker on full forehand smashes in real games.
## Compare the order, not absolute elite speed or a professional's identity.
## Rambely et al., ISBS 2005, table 1. See THIRD_PARTY.md.
const Round=preload("res://play/round.gd")
const Pilot=preload("res://play/pilot.gd")
const Motion=preload("res://athlete/motion.gd")
const MARKERS=["shoulder","elbow","wrist","rim"]
const HZ=120.
var trials=[]
var chunks=[]
const PHASE=[-10,-6,-3,0]
# Reference curves are in a different coordinate system. Record the
# signed chest-to-pelvis twist and elbow flexion on the game clock.
var phase_samples: Array=[]

func world(p:Dictionary,v:Vector3)->Vector3:
	return Vector3(p.x+p.f*v.x,v.y,p.z-p.f*v.z)

func capture(seed_n:int):
	var g=Round.new({"seed":seed_n,"level":83,"size":1,"points":7})
	g.live_match=true
	var pilot=Pilot.new(1,seed_n)
	var history=[]
	for tick in 9500:
		if g.is_over():break
		pilot.tick(g)
		g.tick()
		var p=g.players[1]
		if not p.act or p.act.get("style")!="smash" or p.act.get("side",0)<0 or p.act.tip.y<1.98:
			history=[]
			continue
		var dt=roundi((g.clock-p.act.at)*HZ)
		if dt>0 or dt< -18:continue
		var f=g.frame()
		history.append(f)
		if dt==0:
			if f.last and f.last.at==g.clock and f.last.player==p.id and history.size()>=14:
				chunks.append(history)
			history=[]

func run(history:Array):
	var poses=[]
	var sequence=[]
	for f in history:
		var p=f.players[1]
		var q=Motion.solve(p,f)
		var pose={}
		q.rim=q.tip+q.racket.y*.122
		for marker in MARKERS:pose[marker]=world(p,q[marker])
		var dt:=roundi((f.clock-p.act.at)*HZ)
		if dt in PHASE:
			var twist:=angle_difference(q.waist.get_euler().y,q.chest.get_euler().y)
			var elbow:float=(q.elbow-q.shoulder).angle_to(q.wrist-q.elbow)
			sequence.append(Vector2(rad_to_deg(twist),rad_to_deg(elbow)))
		poses.append(pose)
	if sequence.size()==PHASE.size():phase_samples.append(sequence)
	var summary={}
	for marker in MARKERS:
		var speed=[]
		for i in range(1,poses.size()):
			speed.append(poses[i][marker].distance_to(poses[i-1][marker])*HZ)
		var t=1000.*(speed.find(speed.max())+.5-speed.size())/HZ
		summary[marker]=[t,speed.max(),speed[-1]]
		if "--detail" in OS.get_cmdline_user_args() and trials.size()==0:
			print(marker," ",speed.map(func(v):return snappedf(v,.1)))
	trials.append(summary)

func median(numbers:Array)->float:
	var data=numbers.duplicate()
	data.sort()
	return (data[(data.size()-1)>>1]+data[data.size()>>1])*.5

func _initialize():
	for seed_n in [2,6,21,637,869,71]:capture(seed_n)
	for sample in chunks:run(sample)
	print("Full forehand smashes n=",trials.size())
	if trials.is_empty():
		quit(1)
		return
	var time={}
	for marker in MARKERS:
		time[marker]=median(trials.map(func(t):return t[marker][0]))
		var peak=median(trials.map(func(t):return t[marker][1]))
		var contact=median(trials.map(func(t):return t[marker][2]))
		print("%s peak %+.1f ms   max %.2f m/s    contact %.2f m/s"%[marker,time[marker],peak,contact])
	# Median timing bands allow a few fixed ticks of variation. Do not
	# impose elite speed on a standing return or a short backhand.
	var ok=trials.size()>=6 and time.shoulder<time.wrist and time.elbow<time.wrist and time.wrist<time.rim
	ok=ok and absf(time.shoulder+75.)<30. and absf(time.elbow+80.)<35.
	ok=ok and absf(time.wrist+34.)<20. and absf(time.rim+9.)<14.
	# The torso unwinds while the elbow is still flexed. Extension
	# finishes later, in the final three intervals before contact.
	var release=[]
	var bend=[]
	for i in PHASE.size():
		var sum:=Vector2.ZERO
		for sample in phase_samples:sum+=sample[i]
		var avg:=sum/maxi(phase_samples.size(),1)
		release.append(avg.x)
		bend.append(avg.y)
		print("%+.1f ms mean chest minus pelvis %+.1f deg, elbow %.1f deg" % [
			1000.*PHASE[i]/HZ,avg.x,avg.y])
	ok=ok and phase_samples.size()==trials.size()
	ok=ok and release[0]<-18. and release[1]< -5. and absf(release[2])<8. and release[3]>2.
	ok=ok and release[1]>release[0] and release[2]>release[1] and release[3]>release[2]
	ok=ok and bend[1]>bend[2]+10. and bend[2]>bend[3]+18.
	print("Stroke chain timing ", "OK" if ok else "FAIL")
	quit(0 if ok else 1)
