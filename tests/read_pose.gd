extends SceneTree
## Frame-only cues. Exercise both sides of a read without depending on an AI
## decision or the random serve order. Seek, reverse, brake, and then hit.
const Round=preload("res://play/round.gd")
const Motion=preload("res://athlete/motion.gd")
const View=preload("res://arena/view.gd")
const Stroke=preload("res://arena/stroke.gd")
var failed:=0
var samples:=0
var max_plant:=0.
var max_step:=0.
var max_turn:=0.

func check(ok:bool,what:String):
	if ok:return
	if failed<8:printerr("FAIL read pose ",what)
	failed+=1

func fixture(size:int)->Dictionary:
	var f:=Round.new({"size":size,"seed":637}).frame()
	f.phase="play"
	f.clock=2.
	f.receiver=0
	f.eye.serving=false
	f.eye.held=true
	f.eye.charge=.57
	f.eye.erase("prep")
	f.ball.p=Vector3(f.players[0].x,1.53,f.players[0].z+2.)
	for p in f.players:
		p.erase("lean")
		p.erase("brake")
	return f

func defender(f:Dictionary,p:Dictionary):
	var neutral:=Motion.solve(p,f)
	p.lean=Vector2.ZERO
	p.brake=0.
	check(neutral==Motion.solve(p,f),"legacy pose")
	for axis in [Vector2.LEFT,Vector2.RIGHT,Vector2.UP,Vector2.DOWN]:
		var last:=neutral
		for n in 61:
			var load_weight:=smoothstep(0.,18.,n)*(1.-smoothstep(22.,46.,n))
			p.lean=axis*load_weight
			p.brake=smoothstep(22.,34.,n)*(1.-smoothstep(34.,60.,n))
			var q:=Motion.solve(p,f)
			samples+=1
			for i in 2:
				var leg:Dictionary=q.legs[i]
				max_plant=maxf(max_plant,leg.sole.distance_to(neutral.legs[i].sole))
				check(absf(leg.hip.distance_to(leg.knee)-.443)<.001,"thigh")
				check(absf(leg.knee.distance_to(leg.ankle)-.440)<.001,"shin")
			check(absf(q.grip.distance_to(q.tip)-Motion.SHAFT)<.0001,"shaft")
			check(absf(q.wrist.distance_to(q.elbow)-Motion.LOWER)<.0001,"forearm")
			max_step=maxf(max_step,q.tip.distance_to(last.tip))
			if n==18:
				var d:Vector3=q.anchor-neutral.anchor
				check(Vector2(d.x,-d.z).dot(axis)*p.f>.046,"weight direction")
				if axis.x:
					check((q.skull.x-neutral.skull.x)*axis.x*p.f>.12,"shoulder lead")
					check((q.tip.x-neutral.tip.x)*axis.x*p.f>.25,"racket lead")
				else:
					check((neutral.tip.y-q.tip.y)*axis.y*p.f>.11,"racket height")
				check(q==Motion.solve(p,f),"replay seek")
			if n==34:
				check(q.anchor.y<neutral.anchor.y-.05 and q.open>neutral.open,"brace")
			last=q
		check(last==neutral,"settled")
	# An incoming command can overlap the recovery, including a very late hit.
	var tip:=Vector3(p.x-.61*p.f,1.25,p.z+.72*p.f)
	p.act={"kind":"swing","style":"drive","at":f.clock,"start":f.clock-.066,
		"end":f.clock+.31,"side":-1,"tip":tip}
	var impact:=Motion.solve(p,f)
	p.lean=Vector2(.6,.8)
	p.brake=1.
	check(impact==Motion.solve(p,f) and impact.tip==Motion.local(p,tip),"contact")

func hand(f:Dictionary):
	var lens:=View.new()
	lens.update(f,Round.STEP)
	for grip in [-1,1]:
		f.eye.side=grip
		f.eye.erase("prep")
		var legacy:=Stroke.new()
		legacy.update(f,lens,Round.STEP)
		var held:=Stroke.new()
		f.eye.prep=Vector2.ZERO
		held.update(f,lens,Round.STEP)
		check(held.snapshot()==legacy.snapshot(),"neutral grip")
		for axis in [Vector2.LEFT,Vector2.RIGHT,Vector2.UP,Vector2.DOWN]:
			var cue:=Stroke.new()
			f.eye.prep=axis
			cue.update(f,lens,Round.STEP)
			var moved:=cue.sweet-held.sweet
			check(Vector2(moved.x,moved.y).dot(axis)>.018,"visible preparation")
			check(cue.face.angle_to(held.face)>.036,"face indication")
			check(cue.grip.distance_to(held.grip)<.03,"quiet grip")
		# Flip the input while holding. Compare against a simultaneous
		# unmodified stroke at release and the exact point of contact.
		for n in 50:
			f.clock+=Round.STEP
			f.eye.prep=Vector2.RIGHT if n<25 else Vector2.LEFT
			var face:=held.face
			held.update(f,lens,Round.STEP)
			max_turn=maxf(max_turn,rad_to_deg(held.face.angle_to(face)))
			f.eye.erase("prep")
			legacy.update(f,lens,Round.STEP)
		var p:Dictionary=f.players[0]
		p.act={"kind":"swing","style":"drive","start":f.clock,"at":f.clock+12.*Round.STEP,
			"end":f.clock+.41,"side":grip,"to":Vector2(p.x,p.z),
			"tip":Vector3(p.x+grip*.61,1.28,p.z+.72)}
		f.eye.held=false
		for n in 12:
			f.clock+=Round.STEP
			held.update(f,lens,Round.STEP)
			legacy.update(f,lens,Round.STEP)
		check(held.sweet.is_equal_approx(legacy.sweet) and held.face.is_equal_approx(legacy.face),"grip at impact")
		p.act=null
		f.eye.held=true

func _initialize():
	for size in [1,2]:
		var f:=fixture(size)
		for p in f.players:
			if p.team==1:defender(f,p)
	hand(fixture(1))
	check(max_plant<.000001,"foot slide")
	check(max_step<.041,"racket snap")
	check(max_turn<1.6,"face snap")
	print("Read pose: %d samples, max planted drift %.5f mm, racket %.2f mm/tick, face %.2f deg/tick, failures %d" % [
		samples,max_plant*1000.,max_step*1000.,max_turn,failed])
	quit(1 if failed else 0)
