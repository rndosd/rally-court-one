extends SceneTree
## godot --path pc --resolution 1280x720 --fixed-fps 60 --audio-driver Dummy \
##     -s ../tests/opponent_compare.gd -- --studio /absolute/output
## Run the same script with each project. --headless verifies the sample
## times, eyes and physical contact without taking screenshots.
const App=preload("res://main.gd")
const Pilot=preload("res://play/pilot.gd")
const SIZE=Vector2i(1280,720)
const HZ=120
const STEP=2
const BEFORE=12
const AFTER=18
# A tick is numbered from the first app._step(), starting at zero.
# High, airborne replies now use an overhead stroke. Require the actual
# player, stroke and grip at each contact even after a schedule change.
const TRIALS={
	"clear":{"size":2,"level":83,"seed":2,"impact":297,"striker":2,"kind":"clear","side":1},
	"jump":{"size":2,"level":12,"seed":9,"impact":650,"striker":3,"kind":"smash","side":-1},
	"net":{"size":1,"level":83,"seed":192,"impact":1980,"striker":1,"kind":"net","side":1},
	"drive":{"size":2,"level":12,"seed":33,"impact":1505,"striker":3,"kind":"drive","side":-1}}
const TURNS={
	"single":{"size":1,"level":83,"seed":2,"impact":580,"striker":1,"kind":"smash","side":-1},
	"pair":{"size":2,"level":83,"seed":16,"impact":578,"striker":3,"kind":"smash","side":-1}}
const DRIVES={
	"single-drive":{"size":1,"level":83,"seed":10,"impact":1507,"striker":1,"kind":"drive","side":-1},
	"pair-drive":{"size":2,"level":46,"seed":869,"impact":1057,"striker":2,"kind":"drive","side":-1}}
const LIFTS={
	"single-lift":{"size":1,"level":83,"seed":24,"impact":1664,"striker":1,"kind":"lift","side":1},
	"pair-lift":{"size":2,"level":83,"seed":12,"impact":1637,"striker":3,"kind":"lift","side":-1}}
const WAIST={
	"single-rise":{"size":1,"level":83,"seed":21,"impact":689,"striker":1,"kind":"lift","side":1},
	"pair-rise":{"size":2,"level":83,"seed":2,"impact":634,"striker":3,"kind":"lift","side":-1}}
var app:App
var out:String
var headless:=false
var errors:=0
var scale:Vector2

func _initialize():
	call_deferred("run")

func check(ok:bool,what:String):
	if ok:return
	printerr("Opponent comparison failed: ",what)
	errors+=1

func xy(v:Vector2)->Array:
	return [v.x,v.y]

func xyz(v:Vector3)->Array:
	return [v.x,v.y,v.z]

func project(v:Vector3)->Vector2:
	return app.stage.cam.unproject_position(v)*scale

# Centre and size refer to the athlete's physical position. The changing
# arm pose cannot change the crop used for either half of the comparison.
func fixed_crop(bounds:Rect2,height:float)->Array:
	var span:=2*clampi(ceili(height*.59),128,356)
	span=2*clampi(ceili((span+maxf(bounds.size.x,bounds.size.y))*.5),128,360)
	var centre:=bounds.get_center()
	var x:=clampi(2*roundi((centre.x-span*.5)*.5),0,SIZE.x-span)
	var y:=clampi(2*roundi((centre.y-span*.5)*.5),0,SIZE.y-span)
	return [x,y,span,span]

func capture(key:String,trial:Dictionary,tick:int,index:int)->Dictionary:
	app.display()
	if not headless:
		await process_frame
		await RenderingServer.frame_post_draw
	var f=app.hud.frame
	var cam=app.stage.cam
	var actor=app.stage.runners[trial.striker-1]
	var pose=actor.pose
	var p=f.players[trial.striker]
	var bed=actor.global_transform*actor.skeleton.get_bone_pose(43)
	var cork=app.stage.shuttle.global_position
	var feet=Vector3(p.x,0.,-p.z)
	var centre=project(feet+Vector3.UP*(1.22+.7*p.y))
	var name="%s/%03d.png"%[key,index]
	var row={"png":name,"tick":tick,"offset":tick-trial.impact,"clock":f.clock,
		"rally":f.rally,"track_px":xy(centre),"root_px":xy(project(feet)),"root_m":xyz(feet),
		"cork_px":xy(project(cork)),"string_px":xy(project(bed.origin)),
		"cork_m":xyz(cork),"string_m":xyz(bed.origin),"fov":cam.fov,
		"camera_m":xyz(cam.position),"camera_forward":xyz(-cam.basis.z),"camera_up":xyz(cam.basis.y),
		"projected_3m":absf(project(feet).y-project(feet+Vector3.UP*3.).y)}
	for bone in ["skull","shoulder","elbow","wrist","grip","anchor"]:
		row[bone+"_px"]=xy(project(actor.to_global(pose[bone])))
	for i in 2:
		row["shoe%d_px"%i]=xy(project(actor.to_global(pose.legs[i].sole)))
	if trial.kind=="smash":
		row.chest_yaw=rad_to_deg(pose.chest.get_euler().y)
		row.hip_yaw=rad_to_deg(pose.waist.get_euler().y)
		row.separation_deg=absf(wrapf(row.chest_yaw-row.hip_yaw,-180.,180.))
	check(f.clock==app.frame.clock and f.size==trial.size and app.game.live_match and app.state=="live",name+" match")
	check(actor.visible and p.team==1 and cam.fov==app.stage.field_of_view,name+" opponent")
	check(cam.basis.is_equal_approx(app.stage.view.snapshot().basis),name+" camera")
	if tick==trial.impact:
		check(f.last and f.last.at==f.clock and f.last.player==trial.striker and
			f.last.kind==trial.kind and f.last.side==trial.side,name+" shot")
		check(cork.distance_to(bed.origin)<.001,name+" contact")
		if trial.kind=="smash":
			check(p.y>.20 and app.game.leg.path.velocity.y<0.,name+" airborne downward strike")
		row.contact_mm=cork.distance_to(bed.origin)*1000.
		# Positions are in Godot world axes. Velocity is in game axes.
		row.velocity=xyz(app.game.leg.path.velocity*app.game.leg.rate)
	if not headless:
		var image=root.get_texture().get_image()
		check(image.get_size()==SIZE,name+" resolution")
		check(image.save_png(out.path_join(name))==OK,name+" PNG")
	return row

func record(key:String,trial:Dictionary)->Dictionary:
	check(DirAccess.make_dir_recursive_absolute(out.path_join(key))==OK,key+" directory")
	app.settings.level=trial.level
	app.start(trial.size-1,trial.seed)
	var pilot=Pilot.new(1,trial.seed)
	var rows:=[]
	var height:=0.
	var bounds:=Rect2()
	for tick in trial.impact+AFTER+1:
		pilot.tick(app.game)
		app._step()
		var delta=tick-trial.impact
		if delta>=-BEFORE and delta%STEP==0:
			var row=await capture(key,trial,tick,rows.size())
			var point=Vector2(row.track_px[0],row.track_px[1])
			bounds=Rect2(point,Vector2.ZERO) if rows.is_empty() else bounds.expand(point)
			rows.append(row)
			height=maxf(height,row.projected_3m)
		# Do not carry a skipped display's contact into a later draw.
		app.contact_sample={}
		app.pickup=[]
	var hit=rows[BEFORE/STEP]
	check(hit.has("contact_mm"),key+" contact sample")
	for row in rows:
		check(absf((row.clock-hit.clock)*HZ-row.offset)<.0001,key+" interval")
	var result=trial.duplicate()
	result.fixed_crop_px=fixed_crop(bounds,height)
	result.trace_hash=hash(pilot.trace)
	result.frames=rows
	print(key," tick ",trial.impact," hit ",hit.get("contact_mm",-1.)," mm, crop ",result.fixed_crop_px)
	return result

func run():
	var args=OS.get_cmdline_user_args()
	var trials:=TRIALS
	var groups_by_flag={"--turn":TURNS,"--drive":DRIVES,"--lift":LIFTS,"--rise":WAIST}
	if args.size()==3 and args[2] in groups_by_flag:
		trials=groups_by_flag[args[2]]
		args=args.slice(0,2)
	if args.size()!=2 or args[0]!="--studio" or not args[1].is_absolute_path():
		printerr("Use -- --studio /absolute/output [--turn|--drive|--lift|--rise]")
		quit(2)
		return
	out=args[1].simplify_path()
	if DirAccess.dir_exists_absolute(out) or DirAccess.make_dir_recursive_absolute(out)!=OK:
		printerr("Use a new output directory")
		quit(2)
		return
	headless=DisplayServer.get_name()=="headless"
	app=App.new()
	root.add_child(app)
	app.set_process(false)
	app.settings.auto=true
	app.settings.reading=true
	app.hud.points=7
	scale=Vector2(SIZE)/root.get_visible_rect().size
	var groups:={}
	for key in trials:
		groups[key]=await record(key,trials[key])
	var file=FileAccess.open(out.path_join("frames.json"),FileAccess.WRITE)
	if not file:
		quit(1)
		return
	file.store_string(JSON.stringify({"width":SIZE.x,"height":SIZE.y,"fps":HZ/STEP,"headless":headless,
		"coordinates":"Upper-left origin, [x,y] px. Crop boxes [left,top,width,height].",
		"errors":errors,"cases":groups},"  "))
	file.close()
	app.free()
	quit(1 if errors else 0)
