extends SceneTree
## Look at the front player's guard from the real eye position. Project
## onto a plane at the head, so advancing towards the camera alone cannot
## improve the score. This measures screen overlap, not mesh intersection.
## --compare /absolute/path/to/previous/motion.gd runs both poses per frame.
const Round=preload("res://play/round.gd")
const Pilot=preload("res://play/pilot.gd")
const View=preload("res://arena/view.gd")
const Motion=preload("res://athlete/motion.gd")
var failures:=0
var previous
var strikes:=0
var samples:=0
var fixture:=0
var old_near:=Vector3i.ZERO
var new_near:=Vector3i.ZERO

func check(ok:bool,label:String):
	if ok:return
	if failures<6:printerr("FAIL ",label)
	failures+=1

func project(eye:Vector3,axis:Vector3,p:Vector3)->Vector3:
	var ray:=p-eye
	return eye+ray*axis.length_squared()/ray.dot(axis)

func distances(eye:Vector3,q:Dictionary)->Vector3:
	var face:Vector3=q.skull+q.head*Vector3(0.,.032,-.005)
	var axis:=face-eye
	var tip:=project(eye,axis,q.tip)
	var handle:=project(eye,axis,q.tip-q.racket.y*.586)
	var shaft:=Geometry3D.get_closest_point_to_segment(face,tip,handle)
	var rim:=INF
	for i in 16:
		var a:=float(i)*TAU/16.
		var point:Vector3=q.tip+q.racket*Vector3(.112*cos(a),.139*sin(a),0.)
		rim=minf(rim,face.distance_to(project(eye,axis,point)))
	return Vector3(face.distance_to(tip),face.distance_to(shaft),rim)

func near_face(d:Vector3)->Vector3i:
	return Vector3i(int(d.x<.10),int(d.y<.09),int(d.z<.10))

func play(seed_n:int,limit:int):
	var level:=46 if seed_n in [869,26] else (83 if seed_n%2==0 else 12)
	var g=Round.new({"seed":seed_n,"level":level,"size":2,"points":7,"auto":seed_n%3==0})
	g.live_match=true
	g.reading=true
	var pilot=Pilot.new(1,seed_n)
	var view=View.new()
	for tick in limit:
		if g.is_over():break
		pilot.tick(g)
		g.tick()
		var f=g.frame()
		view.update(f,Round.STEP)
		if f.phase!="play":continue
		var at:bool=f.last and f.last.at==f.clock and f.last.team==1
		var key:bool=seed_n==869 and tick in [283,293,303]
		var sample_tick:bool=tick%4==1 or at
		if not sample_tick and not key:continue
		for id in [2,3]:
			var p:Dictionary=f.players[id]
			if at and f.last.player==id:
				strikes+=1
				var hit:=Motion.solve(p,f)
				check(hit.tip.distance_to(Motion.local(p,f.ball.p))<.0001,"contact")
				if previous:
					var ref:Dictionary=previous.solve(p,f)
					for bone in ["skull","shoulder","elbow","wrist","grip","tip","racket"]:
						check(ref[bone]==hit[bone],"changed contact "+str([seed_n,tick,bone]))
			if p.z>=f.players[5-id].z or p.act or p.ready>=.28:continue
			var q:=Motion.solve(p,f)
			var eye:=Vector3(p.x-view.position.x,view.position.y,-p.z-view.position.z)
			var d:=distances(eye,q)
			check(q.wrist.distance_to(q.grip+q.palm*Motion.CARPUS)<.0002,"hand attachment")
			check(absf(q.wrist.distance_to(q.elbow)-.281)<.0002,"forearm length")
			check(absf(q.grip.distance_to(q.tip)-Motion.SHAFT)<.0002,"grip length")
			if key:
				fixture+=1
				check(id==3 and d.x>.18 and d.y>.17 and d.z>.10,"front guard "+str([tick,d]))
			if not sample_tick:continue
			samples+=1
			new_near+=near_face(d)
			if previous:old_near+=near_face(distances(eye,previous.solve(p,f)))

func _initialize():
	var args:=OS.get_cmdline_user_args()
	if args.has("--compare"):
		var i:=args.find("--compare")+1
		if i<args.size():previous=load(args[i])
		check(previous!=null,"original motion script required")
	if previous:
		for group in [[869,26,6,41],[213,4321,814,985,4633,791,8089,17]]:
			old_near=Vector3i.ZERO
			new_near=Vector3i.ZERO
			samples=0
			for seed_n in group:play(seed_n,3420)
			print("Front ready samples=",samples," head/shaft/rim near face ",old_near," -> ",new_near)
			for j in 3:check(new_near[j]*2<old_near[j],"guard visibility")
	else:
		play(869,1024)
	check(fixture==3 and samples>100 and strikes>0,"guard coverage")
	print("Doubles guard frames=",fixture," contacts=",strikes," failures=",failures)
	quit(1 if failures else 0)
