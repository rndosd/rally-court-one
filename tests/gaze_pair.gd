extends SceneTree
## Optional measurement. Run the same live frames through each camera.
## godot --headless --path pc -s ../tests/gaze_pair.gd -- /absolute/old/view.gd
const Round=preload("res://play/round.gd")
const Pilot=preload("res://play/pilot.gd")
const View=preload("res://arena/view.gd")
const STEP=Round.STEP
const WINDOW=24 # 200 ms, including contact for the approach window.

class Sample:
	var lens
	var script_ref
	var stable:bool
	var ticks:=0
	var inbound:=0
	var lost:=0
	var contacts:=0
	var off_contact:=0
	var clipped:=0
	var reversals:=0
	var before:=PackedFloat64Array()
	var after:=PackedFloat64Array()
	var yaw:=PackedFloat64Array()
	var last_yaw:=0.
	var was_receiving:=false
	var recent:Array[float]=[]
	var outside:Array[bool]=[]
	var follow:=-1

	func _init(camera,steady:bool):
		script_ref=camera
		stable=steady

	func start():
		lens=script_ref.new()
		lens.stable=stable
		last_yaw=0.
		was_receiving=false
		recent.clear()
		outside.clear()
		follow=-1

	func record(f):
		ticks+=1
		lens.update(f,STEP)
		var p=f.players[0]
		var receive:bool=f.phase=="play" and f.receiver==0 and p.lead
		var rel:Vector3=lens.basis.transposed()*(View.world(f.ball.p)-lens.position)
		var s:=Vector2(rel.x*9./16.,-rel.y)/(maxf(.001,-rel.z)*tan(deg_to_rad(65.)*.5))
		var hidden:=absf(s.x)>.965 or absf(s.y)>.96 or rel.z>-.036
		if receive and f.cue and f.cue.player==0 and f.cue.delta>0. and p.lock-f.clock<.048:
			inbound+=1
			if hidden:lost+=1
		var speed:=rad_to_deg(lens.angular_speed.x)
		if f.phase=="play":yaw.append(absf(speed))
		if receive and speed*last_yaw<0. and absf(speed-last_yaw)>1.5:reversals+=1
		last_yaw=speed
		recent.append(rad_to_deg(lens.angular_speed.length())*STEP)
		outside.append(hidden)
		if recent.size()>WINDOW:
			recent.pop_front()
			outside.pop_front()
		if follow>0:
			follow-=1
			if follow==0:after.append(recent.reduce(sum))
		if f.last and f.last.player==0 and absf(f.last.at-f.clock)<.00001:
			contacts+=1
			if hidden:off_contact+=1
			if was_receiving:
				before.append(recent.reduce(sum))
				clipped+=outside.count(true)
				follow=WINDOW
		was_receiving=receive

	static func sum(a:float,b:float)->float:return a+b

	static func p95(values:PackedFloat64Array)->float:
		if values.is_empty():return -1.
		values.sort()
		var i:=(values.size()-1)*.95
		return snappedf(lerpf(values[floori(i)],values[ceili(i)],fmod(i,1.)),.0001)

	func stats():
		return {"stable":stable,"camera":script_ref.resource_path.get_base_dir(),
			"ticks":ticks,"contacts":contacts,"off_contact":off_contact,"inbound":inbound,"lost":lost,
			"returns":before.size(),"clipped":clipped,"follow":after.size(),"reversals":reversals,
			"before_deg_p95":p95(before),"after_deg_p95":p95(after),"yaw_dps_p95":p95(yaw)}

func _initialize():
	var sources:Array=[View]
	var args=OS.get_cmdline_user_args()
	if args.size():
		var old=load(args[0])
		if not old is GDScript or not old.can_instantiate():
			printerr("Expected a camera script")
			quit(2)
			return
		sources.push_front(old)
	var samples:Array[Sample]=[]
	for src in sources:
		for stable in [false,true]:samples.append(Sample.new(src,stable))
	for j in 54:
		var seed_n:=18641003+797*j
		var level:int=[46,46,12,12,85,85][j%6]
		var g=Round.new({"size":1+j%2,"level":level,"seed":seed_n,"auto":false})
		g.live_match=true
		g.reading=true
		var pilot=Pilot.new(1 if j%6<3 else 1+(j/2)%3,seed_n)
		for sample in samples:sample.start()
		for k in 4800:
			if g.is_over():break
			pilot.tick(g)
			var clock=g.clock
			g.tick()
			if g.clock==clock:continue
			var f=g.frame()
			for sample in samples:sample.record(f)
	for sample in samples:print(JSON.stringify(sample.stats()))
	quit()
