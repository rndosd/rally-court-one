extends SceneTree
## Deterministic first-person singles. Run once per viewport:
## godot --path pc --resolution 1280x720 --audio-driver Dummy --fixed-fps 60 -s ../tests/opponent_capture.gd -- --studio pc /tmp/op
## godot --path pc --resolution 844x390 --audio-driver Dummy --fixed-fps 60 -s ../tests/opponent_capture.gd -- --studio mobile /tmp/op
## Both profiles get identical mouse events. Mobile exercises the expanded
## court, touch HUD and low-cost renderer, not the browser's touch timing.
const App=preload("res://main.gd")
const Pilot=preload("res://play/pilot.gd")
const Touch=preload("res://web/controls.gd")
const LEVEL=83
# --film at 60 fps, --jump for takeoff and landing, --detail for
# comparable high clear, scissor, lunge and forehand and backhand drive stills.
var steps=[-19,-8,0,4,14,30]
# Match ticks start at the first app._step(). The separate jump pair
# uses both sides, even when a detail group starts with a clear.
const JUMPS={2:[[580,"smash",-1]],6:[[848,"smash",1]]}
const TRIALS={
	2:JUMPS[2], 6:JUMPS[6],
	10:[[1052,"lift",-1],[1507,"drive",-1]],
	18:[[1327,"drive",1]], 22:[[644,"lift",1]]}
const DETAIL={
	2:[[297,"clear",1],[580,"smash",-1]], 6:JUMPS[6],
	10:[[1052,"lift",-1],[1507,"drive",-1]], 18:[[1327,"drive",1]]}
var app:App
var out:String
var profile:String
var failures:=0
var rows:Array=[]
var command_log:Array=[]

class MousePilot extends Pilot:
	var app
	func command(_g,name:String,value):
		trace.append([roundi(_g._real*120.),name,value])
		match name:
			"down","up":
				var button=InputEventMouseButton.new()
				button.button_index=MOUSE_BUTTON_LEFT if value>0 else MOUSE_BUTTON_RIGHT
				button.pressed=name=="down"
				app._input(button)
			"drag":
				var move_event=InputEventMouseMotion.new()
				move_event.screen_relative=value
				app._input(move_event)
			"jump":app.game.hop()

func _initialize():call_deferred("run")

func check(ok:bool,what:String):
	if ok:return
	failures+=1
	printerr("Opponent capture failed: ",what)

func xy(v:Vector2)->Array:
	return [v.x,v.y]

func xyz(v:Vector3)->Array:
	return [v.x,v.y,v.z]

func capture(seed_n:int,tick:int,trial:Array):
	app.display()
	await process_frame
	await RenderingServer.frame_post_draw
	var f=app.hud.frame
	var cam=app.stage.cam
	var actor=app.stage.runners[0]
	var bed=actor.global_transform*actor.skeleton.get_bone_pose(43)
	var cork=app.stage.shuttle.global_position
	var image=root.get_texture().get_image()
	var size=image.get_size()
	var scale=Vector2(size)/root.get_visible_rect().size
	var delta=tick-trial[0]
	var name="%d-%04d-%s-%s-%d.png"%[seed_n,trial[0],trial[1],"fh" if trial[2]>0 else "bh",steps.find(delta)]
	var row={"png":name,"seed":seed_n,"tick":tick,"clock":f.clock,"offset_ticks":delta,
		"kind":trial[1],"side":trial[2],"rally":f.rally,"width":size.x,"height":size.y,
		"cork_m":xyz(cork),"string_m":xyz(bed.origin),"fov":cam.fov}
	var pose=actor.pose
	var points={"cork":cork,"string":bed.origin,"grip":actor.to_global(pose.grip),
		"head":actor.to_global(pose.skull),"shoulder":actor.to_global(pose.shoulder),
		"elbow":actor.to_global(pose.elbow),"wrist":actor.to_global(pose.wrist)}
	var look:Vector3=actor.global_basis*(-pose.head.z)
	row["head_to_cork_deg"]=rad_to_deg(look.angle_to(cork-points.head))
	row["chest_yaw_deg"]=rad_to_deg(pose.chest.get_euler().y)
	row["hip_yaw_deg"]=rad_to_deg(pose.waist.get_euler().y)
	row["hand_above_shoulder_m"]=pose.grip.y-pose.shoulder.y
	row["knee_span_m"]=pose.legs[1].knee.x-pose.legs[0].knee.x
	for i in 2:
		var side:="left" if i==0 else "right"
		var leg:Dictionary=pose.legs[i]
		points[side+"_knee"]=actor.to_global(leg.knee)
		points[side+"_sole"]=actor.to_global(leg.sole)
		row[side+"_shoe_pitch_deg"]=rad_to_deg(leg.shoe.get_euler().x)
	for label in points:
		var px=cam.unproject_position(points[label])*scale
		row[label+"_px"]=xy(px)
		if label=="string" or label=="head":
			check(actor.visible and Rect2(Vector2.ZERO,Vector2(size)).has_point(px),name+" "+label+" visible in view")
	check(f.clock==app.frame.clock and app.state=="live" and app.game.live_match and f.size==1,name+" live singles")
	check(cam.fov==app.stage.field_of_view and cam.basis.is_equal_approx(app.stage.view.snapshot().basis),name+" unmodified eyes")
	check(size==(Vector2i(844,390) if profile=="mobile" else Vector2i(1280,720)),name+" window")
	check(image.save_png(out+"/"+name)==OK,name+" PNG")
	if delta==0:
		check(f.last and f.last.player==1 and f.last.at==f.clock and f.last.kind==trial[1] and f.last.side==trial[2],name+" shot identity")
		check(cork.distance_to(bed.origin)<.00002,name+" cork against string bed")
		var velocity:Vector3=app.game.leg.path.velocity
		velocity.z*=-1.
		row["launch_deg"]=rad_to_deg(asin(velocity.normalized().y))
		if trial[1]=="smash":
			check(f.players[1].y>.20 and row.launch_deg<0.,name+" airborne downward strike")
		row["face_to_launch_deg"]=rad_to_deg(acos(clampf(absf(bed.basis.z.dot(velocity.normalized())),0.,1.)))
		print(name," contact ",row.cork_px," string ",row.string_px," separation (m) ",cork.distance_to(bed.origin))
	rows.append(row)

func run():
	var args=OS.get_cmdline_user_args()
	var jump_only=args.size()==4 and args[3]=="--jump"
	var detail:=args.size()==4 and args[3]=="--detail"
	if detail:
		steps=[-12,-8,-6,0,4,12,24,36]
		args=args.slice(0,3)
	elif jump_only or (args.size()==4 and args[3]=="--film"):
		steps=range(-42,55,2) if jump_only else range(-24,31,2)
		args=args.slice(0,3)
	if args.size()!=3 or args[0]!="--studio" or args[1] not in ["pc","mobile"] or DisplayServer.get_name()=="headless":
		printerr("Run with a display and -- --studio pc|mobile OUTPUT_DIR")
		quit(1)
		return
	profile=args[1]
	out=args[2].path_join(profile)
	if DirAccess.make_dir_recursive_absolute(out)!=OK:
		quit(1)
		return
	app=App.new()
	root.add_child(app)
	app.set_process(false)
	app.settings.level=LEVEL
	app.settings.auto=true
	app.hud.direct_move=false
	if profile=="mobile":
		root.content_scale_aspect=Window.CONTENT_SCALE_ASPECT_EXPAND
		await process_frame
		app._touch=Touch.new()
		app.hud.touch=true
		app.hud.touch_assist=true
		app._origin=(root.get_visible_rect().size-Vector2(1600,900))*.5
		app.overlay.offset=app._origin
		app.hud.edge=maxf(0.,app._origin.x)
		app.hud.vertical_edge=maxf(0.,app._origin.y)
		app.settings.quality=false
		app.stage.park.sky_paint.set_shader_parameter("web_detail",1.)
		app._apply()
	var scenes=DETAIL if detail else (JUMPS if jump_only else TRIALS)
	for seed_n in scenes:
		app.start(0,seed_n)
		var planner=MousePilot.new(1,seed_n)
		planner.app=app
		var next=0
		var trials=scenes[seed_n]
		for tick in trials.back()[0]+steps.back()+1:
			planner.tick(app.game)
			app._step()
			var trial=trials[next]
			var delta=tick-trial[0]
			if delta in steps:
				await capture(seed_n,tick,trial)
				if delta==steps.back():
					var impact=rows[rows.size()-steps.size()+steps.find(0)]
					for j in range(rows.size()-steps.size(),rows.size()):
						var row=rows[j]
						row.impact_px=impact.cork_px
						row.impact_m=impact.cork_m
						row.offset_ms=1000.*(row.clock-impact.clock)
						check(absf(row.offset_ms-row.offset_ticks*1000./120.)<.001,"recorded interval")
					next+=1
			app.contact_sample={}
			app.pickup=[]
		check(next==trials.size(),"all strokes")
		command_log.append({"seed":seed_n,"inputs":planner.trace.size(),"trace_hash":hash(planner.trace)})
		planner.app=null
	var file=FileAccess.open(out+"/frames.json",FileAccess.WRITE)
	if not file:
		quit(1)
		return
	file.store_string(JSON.stringify({"profile":profile,"level":LEVEL,"inputs":command_log,
		"coordinates":"Image pixels from upper left. impact_px is the contact still's cork, repeated for the group. string_px is bone 43 (string centre) in each image. Metres use Godot world axes.",
		"failures":failures,"frames":rows},"  "))
	file.close()
	print("Opponent ",profile," ",rows.size()," stills, ",failures," failures")
	quit(1 if failures else 0)
