extends SceneTree
## Measure the line of sight to an incoming cork in the visible racket plane.
## This counts strings across the cork centre, not fully invisible shuttles.
const Game=preload("res://play/round.gd")
const Pilot=preload("res://play/pilot.gd")
const Pose=preload("res://arena/stroke.gd")
const View=preload("res://arena/view.gd")
const Stage=preload("res://arena/stage.gd")
var seen=0
var strings=0
var rim=0
var held=0
var hand=0
var contacts=0
var crossings=[0,0]
var sequence=[]
var max_range=0.
var worst_run=0
var errors=0

func _initialize():
	call_deferred("run")

func check(value:bool,msg:String):
	if value:return
	printerr("FAIL ",msg)
	errors+=1

func scan(seed_n:int,size:int):
	var g=Game.new({"size":size,"level":52,"seed":seed_n})
	g.live_match=true
	g.reading=true
	var pilot=Pilot.new(1,seed_n)
	var v=View.new()
	var s=Pose.new()
	var run=0
	var before=crossings[size-1]
	for k in 3600:
		pilot.tick(g)
		g.tick()
		var f=g.frame()
		v.update(f,Game.STEP)
		s.update(f,v,Game.STEP)
		if f.last and f.last.player==0 and f.last.at==g.clock:
			contacts+=1
			max_range=maxf(max_range,v.position.distance_to(View.world(f.ball.p)))
			check(Stage.flight_scale(v.position.distance_to(View.world(f.ball.p)))==1.,"contact scale")
			sequence.append([seed_n,size,k,f.ball.p])
		var p=f.players[0]
		if f.phase!="play" or f.receiver!=0 or not p.lead or p.act:
			run=0
			continue
		var cork=View.world(f.ball.p)
		var ray=cork-v.position
		var den=ray.dot(s.face)
		if absf(den)<.0001:
			run=0
			continue
		var q=(s.sweet-v.position).dot(s.face)/den
		if q<=0. or q>=1.:
			run=0
			continue
		var point=v.position+ray*q-s.sweet
		var r=Vector2(point.dot(s.axis)/.130,point.dot(s.face.cross(s.axis))/.1035).length()
		seen+=1
		if f.eye.held:held+=1
		# Check the actual forehand-to-backhand blend, including its tails.
		# Fixed match ticks no longer identify it when return trajectories change.
		if f.eye.held and f.eye.side<0 and s.back>.04 and s.back<.966:
			crossings[size-1]+=1
			check(r>1.2,"grip clearance %d/%d/%d, r %.4f"%[size,seed_n,k,r])
		if r<1.1:
			if r>=.88:rim+=1
			strings+=1
			run+=1
			if f.eye.held:hand+=1
			if run>worst_run:
				worst_run=run
				print("longest ",size," seed ",seed_n," t ",k," run ",run," held ",f.eye.held," dist ",ray.length())
		else:run=0
	check(crossings[size-1]>before,"no grip change %d/%d"%[size,seed_n])

func run():
	var minimum=1.
	var d=1.
	while d<13.:
		var scale_here=Stage.flight_scale(d)
		var scale_next=Stage.flight_scale(d*1.01)
		check(scale_here>=1. and scale_here<=1.79 and scale_next>=scale_here,"bounded scale")
		if d<=2.05:check(scale_here==1.,"physical near size")
		if d>=8.51:check(scale_here==1.79,"far cap")
		# Compare angular span at a fixed attitude. Greater range must
		# give a smaller image, even when distant visibility is enabled.
		minimum=minf(minimum,1.-log(scale_next/scale_here)/log(1.01))
		d+=.005
	check(minimum>=.5,"perspective slope")
	var start=Time.get_ticks_usec()
	for seed_n in range(637,643):
		for size in [1,2]:scan(seed_n,size)
	check(seen>500 and contacts>20,"sample coverage")
	check(crossings[0]>=100 and crossings[1]>=100,"grip change samples")
	check(float(strings)/seen<.01,"guard occlusion")
	print("Minimum perspective slope ",minimum," maximum contact range ",max_range)
	print("Grip changes (in transition): ",crossings)
	print("Sight samples ",seen," intersections ",strings," blade edge ",rim," held ",hand,"/",held," contacts ",contacts," inputs ",hash(sequence)," elapsed ",(Time.get_ticks_usec()-start)*.001)
	print("Sightline failures ",errors)
	quit(1 if errors else 0)
