extends SceneTree
## godot --headless --path pc -s ../tests/touch_flight.gd
## Touch-only launch probes. The input/UI path is covered by touch.gd.
const Shots = preload("res://play/shots.gd")
const Flight = preload("res://play/flight.gd")
var checks := 0
var failures := 0

func check(ok:bool, message:String):
	checks+=1
	if not ok:
		failures+=1
		printerr("TOUCH FLIGHT FAIL ",message)

func options(kind:String,z:float,y:float,power:float)->Dictionary:
	return {"kind":kind,"from":Vector3(0,y,-z),"f":1.0,"width":Flight.SINGLES,
		"quality":.93,"base":1.,"error":0.,"difficulty":1,"aimX":0.,"power":power,"touch":true}

func launch(o:Dictionary)->Dictionary:
	var s=Shots.launch(o)
	var p=s.path
	# Reconstruct each call from the launch alone, without target or force.
	check(Flight.flight(o.from,p.velocity,o.width)==p,"trajectory or line call overwritten "+o.kind)
	check((not s.mark.is_empty())==(p.result=="in"),"contact on fault "+o.kind)
	if p.result!="in":check(s.over.is_empty() and s.high.is_empty(),"overhead on fault")
	return s

func describe(s:Dictionary)->String:
	var p=s.path
	return "%s depth=%.3fm speed=%.1fkm/h tape=%+.3fm"%[p.result,p.end.p.z,p.speed*s.rate,p.net.margin]

func isolated():
	for kind in Shots.GOAL:
		var o=options(kind,3.4,1.9,1.)
		o.erase("touch")
		var stock=Shots.launch(o)
		o.touch=false
		check(stock==Shots.launch(o),"touch=false "+kind)
		o.touch=true
		if kind in ["serve","save"]:
			check(stock==Shots.launch(o),"service or save "+kind)
		o.erase("power")
		check(stock==Shots.launch(o),"no power "+kind)
		o.power=1.
		o.soft=true
		var soft=Shots.launch(o)
		o.touch=false
		check(soft==Shots.launch(o),"rescued contact "+kind)

func depth_and_speed():
	for kind in ["clear","lift","drive","smash","drop","net"]:
		var y=2.35 if kind in ["clear","smash","drop"] else (.85 if kind in ["lift","net"] else 1.4)
		var o=options(kind,1.2,y,.55)
		var mid=launch(o)
		o.touch=false
		check(mid==Shots.launch(o),"normal stroke "+kind)
		o.touch=true
		o.power=.4 if kind=="smash" else .1
		var light=launch(o)
		o.power=1.
		var strong=launch(o)
		check(strong==Shots.launch(o),"same inputs "+kind)
		print(kind," tap ",describe(light)," normal ",describe(mid)," full ",describe(strong))
		check(light.path.result=="in" and mid.path.result=="in","stable "+kind)
		check(light.path.end.p.z<mid.path.end.p.z and mid.path.end.p.z<strong.path.end.p.z,"depth "+kind)
		check(strong.path.speed*strong.rate>mid.path.speed*mid.rate,"speed "+kind)
		if kind in ["clear","lift"]:
			check(strong.path.result=="out" and strong.path.end.p.z>Flight.BASELINE,"front overhit "+kind)
			o.from.z=-5.9
			var back=launch(o)
			check(back.path.result=="in" and back.path.end.p.z>5.5,"backcourt "+kind)
			print(kind," backcourt full ",describe(back))
		else:check(strong.path.result=="in","clean full "+kind)

func net_risk():
	for kind in ["drop","net"]:
		var o=options(kind,3.1 if kind=="drop" else 1.2,.82,1.)
		o.quality=.73
		o.base=.9
		var clean=launch(o)
		o.error=.11
		var late=launch(o)
		o.power=.55
		var controlled=launch(o)
		print(kind," full ",describe(clean)," late full ",describe(late)," late normal ",describe(controlled))
		check(clean.path.result=="in" and controlled.path.result=="in","controllable "+kind)
		check(late.path.result=="net" and late.path.net.margin<0. and absf(late.path.end.p.z)<.001,"late low "+kind)
		o.from.y=1.52
		o.power=1.
		check(launch(o).path.result=="in","higher contact "+kind)

func quick_taps():
	for z in [.8,2.2,4.2,5.9]:
		for y in [.72,1.25,2.32]:
			for power in [0.,.15,.55]:
				for aim in [-.7,0.,.7]:
					var o=options("drive",z,y,power)
					o.aimX=aim
					var s=launch(o)
					check(s.path.result=="in" and s.path.net.margin>0.,"drive "+str(o))

func sweep(kind:String,z:float):
	var o=options(kind,z,.85 if kind=="lift" else 1.32,0.)
	var prev={}
	var max_step=Vector3.ZERO
	var samples=[]
	for i in 101:
		o.power=i*.01
		var s=launch(o)
		var path=s.path
		var apex=0.
		for pos in path.pos:apex=maxf(apex,pos.y)
		var sample=Vector3(path.end.p.z,path.speed*s.rate,apex)
		if i in [0,18,50,80,100]:samples.append(sample)
		if i<=18:check(path.result=="in" and path.end.p.z<1.9,"short block "+kind)
		if prev:
			var delta=sample-prev.sample
			max_step=max_step.max(delta.abs())
		prev={"sample":sample}
	print(kind," z=",z," depth/speed/apex at 0/18/50/80/100% ",samples," max step ",max_step)
	check(max_step.x<.16 and max_step.y<6. and max_step.z<.15,"stroke continuity "+kind)
	for i in range(1,samples.size()):
		check(samples[i].x>samples[i-1].x and samples[i].y>samples[i-1].y,"increasing strength "+kind)
	if kind=="lift":check(samples[3].z>samples[2].z and samples[2].z>samples[1].z,"lift apex")

func _initialize():
	isolated()
	depth_and_speed()
	net_risk()
	quick_taps()
	for kind in ["drive","lift"]:
		for z in [1.2,3.8]:sweep(kind,z)
	print("touch flight checks=",checks," failures=",failures)
	quit(1 if failures else 0)
