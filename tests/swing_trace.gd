extends SceneTree
## Fixed mouse commands through the actual match, including real grip changes.
## Every pose is the same snapshot that powers replay. No custom camera or IK.
## -- --studio /absolute/empty/directory [--film | --stills]
const App=preload("res://main.gd")
const Driver=preload("opponent_capture.gd").MousePilot
const Frame=preload("res://gear/racket.gd")
const View=preload("res://arena/view.gd")
const STEP=1./120.
# One pair per stroke. Preserve both the input trace and the resulting
# flight when comparing visual changes using these fixtures.
const SAMPLES={
	637:[[480,"clear",-1],[1801,"clear",1]],
	869:[[342,"lift",-1],[647,"smash",1]],
	192:[[687,"lift",1],[1063,"drive",1],[1310,"smash",-1]],
	7:[[1425,"drive",-1]]}
const STILL=[-18,-12,-6,-3,0,3,6,12,18,24,30]
var app:App
var folder:String
var capture:=false
var film:=false
var failures:=0
var rows:=[]
var inputs:=[]
var launch:=[]
var check_path:=HashingContext.new()
var baseline:=false
var path_hand:=PackedVector3Array()
var path_tip:=PackedVector3Array()

func _initialize():
	call_deferred("run")

func check(ok:bool,reason:String):
	if not ok:
		printerr("Swing audit ",reason)
		failures+=1

func vec(v:Vector3)->Array:
	return [v.x,v.y,v.z]

# As in swing_compare.py, take the fastest segment in the final 100 ms.
# Subtract translation of the eyes, without rotating the court axes.
static func fastest(path:PackedVector3Array)->int:
	var best:=-1.
	var index:=-1
	for i in range(1,path.size()):
		var speed_sq:=path[i].distance_squared_to(path[i-1])
		if speed_sq>best:
			best=speed_sq
			index=i
	return index

func sample(index:int,tick:int,seq:Array):
	var f=app.frame
	var s=app.stage.stroke
	var v=app.stage.view
	var at:int=seq[0]
	var delta=tick-at
	var name="%s-%s-%d"%[seq[1],"fh" if seq[2]>0 else "bh",at]
	var cork:=View.world(f.ball.p)
	var points={"grip":s.grip,"sweet":s.sweet,"tip":s.sweet+s.axis*Frame.TIP,"ball":cork}
	if delta==-12:
		path_hand.clear()
		path_tip.clear()
	if delta>=-12 and delta<=0:
		path_hand.append(points.grip-v.position)
		path_tip.append(points.tip-v.position)
	if delta==18 and not baseline:
		# These eight fixtures are full strokes, not short blocks.
		check(path_hand.size()==13 and path_tip.size()==13,name+" speed samples")
		check(fastest(path_hand)<fastest(path_tip),name+" hand before head")
		check(fastest(path_tip)>=10,name+" head accelerates into contact")
		check((points.tip-v.position-path_tip[-1]).x*seq[2]<0.,name+" cross-body finish")
	var row={"id":name,"seed":index,"tick":tick,"offset":delta,"clock":f.clock,"side":seq[2],"kind":seq[1],
		"eye":vec(v.position),"direction":vec(s.axis),"normal":vec(s.face),"camera":vec(v.rotation)}
	var px=360./tan(deg_to_rad(app.stage.field_of_view)*.5)
	for key in points:
		var cam:Vector3=v.basis.transposed()*(points[key]-v.position)
		row[key]=vec(points[key])
		row[key+"_px"]=[640.+px*cam.x/maxf(.001,-cam.z),360.-px*cam.y/maxf(.001,-cam.z)]
	var recorded=app.replay.frames[tick%app.replay.CAP]
	check(recorded.f.clock==f.clock and recorded.r.s.sweet==s.sweet and recorded.r.s.grip==s.grip and recorded.r.s.axis==s.axis and recorded.r.v.position==v.position,name+" replay")
	if delta==0:
		var a=f.players[0].act
		if not (f.last and f.last.at==f.clock and f.last.player==0 and f.last.kind==seq[1] and f.last.side==seq[2] and a and a.has("power") and a.has("drag")):
			check(false,name+" fixed contact")
			return
		var frame=Frame.frame_basis(s.axis,s.face)
		var surface=s.sweet+s.face*(s.TIP-s.dip)+frame.x*s.offset.x+s.axis*s.offset.y
		var error=surface.distance_to(cork)*1000.
		check(error<.05,name+" cork/string")
		launch.append({"id":name,"tick":tick,"velocity":vec(f.ball.v),"at":vec(cork),"power":a.power,
			"drag":[a.drag.x,a.drag.y],"contact_mm":error,"kmh":f.eye.speed,"height":cork.y})
	if capture and ((film and delta%2==0) or (not film and delta in STILL)):
		app.display()
		await process_frame
		await RenderingServer.frame_post_draw
		var path=name+"-%02d.png"%(delta+18)
		var image=root.get_texture().get_image()
		check(image.get_size()==Vector2i(1280,720),"capture requires 1280x720")
		check(app.stage.racket.sweet_spot.distance_to(s.sweet)<.00001 and app.stage.racket.grip.distance_to(s.grip)<.00001,name+" rendered grip")
		check(image.save_png(folder.path_join(path))==OK,path)
		row.png=path
	rows.append(row)

func run():
	var args=OS.get_cmdline_user_args()
	if args.size()<2 or args[0]!="--studio" or not args[1].is_absolute_path():
		printerr("Use -- --studio /absolute/fresh-dir [--film | --stills]")
		quit(1)
		return
	film="--film" in args
	baseline="--baseline" in args
	capture=film or "--stills" in args
	folder=args[1].simplify_path()
	if (capture and DisplayServer.get_name()=="headless") or DirAccess.dir_exists_absolute(folder) or DirAccess.make_dir_recursive_absolute(folder)!=OK:
		printerr("Fresh output directory required. Rendering also needs a display.")
		quit(1)
		return
	app=App.new()
	root.add_child(app)
	app.set_process(false)
	app.settings.level=52
	app.settings.minimal=true
	check_path.start(HashingContext.HASH_SHA256)
	for seed_n in SAMPLES:
		app.start(0,seed_n)
		var driver=Driver.new(1,seed_n)
		driver.app=app
		var cursor:=0
		var cases=SAMPLES[seed_n]
		var path=PackedVector3Array()
		for tick in cases.back()[0]+31:
			driver.tick(app.game)
			app._step()
			path.append(app.frame.ball.p)
			var trial=cases[cursor]
			var delta=tick-trial[0]
			if delta>=-18 and delta<=30:
				await sample(seed_n,tick,trial)
				if delta==30:cursor+=1
			app.pickup=[]
			app.contact_sample={}
		check_path.update(path.to_byte_array())
		inputs.append({"seed":seed_n,"count":driver.trace.size(),"hash":hash(driver.trace),"score":app.frame.score})
		driver.app=null
	check(launch.size()==8 and rows.size()==392,"all poses")
	var file=FileAccess.open(folder.path_join("swing.json"),FileAccess.WRITE)
	var digest=check_path.finish().hex_encode()
	file.store_string(JSON.stringify({"hz":120,"projection":[1280,720],"inputs":inputs,"flight_sha256":digest,
		"contacts":launch,"samples":rows,"failures":failures}))
	file.close()
	print("Swing trace ",rows.size()," samples, ",launch.size()," contacts, ",failures," failures, flight ",digest)
	quit(1 if failures else 0)
