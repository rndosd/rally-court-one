extends SceneTree
## Two first-person frames of reference for the manual_return test. Only
## recorded handset commands run here. No steering or target lookup by Pilot.
## godot --path pc --resolution 844x390 --fixed-fps 60 --audio-driver Dummy \
##   -s ../tests/direct_capture.gd -- --studio OUTPUT [--dry]
const App=preload("res://main.gd")
const Pad=preload("res://web/handset.gd")
const Touch=preload("res://web/controls.gd")
const RIGHT={
	0:[["down",12,687.,314.,-1],["up",12,687.,314.,-1,35.]],
	348:[["down",2,650.,321.,-1],["up",2,650.,321.,-1,38.]]
}
const LEFT={322:["start",1,-.72,-.695],382:["stop",1,0.,0.]}
const FIRST=241
const LAST=537
var app:App
var folder:String
var dry:bool
var failures:=0

func _initialize():call_deferred("run")

func check(ok:bool,what:String):
	if ok:return
	printerr("FAIL ",what)
	failures+=1

func trial(moved:bool)->Dictionary:
	var pad=Pad.new()
	pad._target=weakref(app)
	app.start(0,637)
	check(not app.game.automatic,"automatic movement")
	var p=app.game.players[0]
	var start:Vector2=p.spot()
	var label:="move" if moved else "stay"
	var rows=[]
	var contact:=-1
	var distance:=-1.
	var cue:=-1
	var outcome:=-1
	var speed:=0
	var incoming=[]
	var left=[]
	var right=[]
	for tick in LAST+1:
		if moved and LEFT.has(tick):
			pad._event(LEFT[tick])
			left.append([tick,LEFT[tick]])
		if RIGHT.has(tick):
			for action in RIGHT[tick]:
				pad._event(action)
				right.append([tick,action])
			if tick==348:
				check(app._touch.pending and (app._touch.mover==1)==moved,"right button ownership")
		app._step()
		var f:=app.frame
		var way=pad.footwork(f,true)
		if way>=0 and cue<0:
			cue=tick
			check(way==5 and f.clock-f.since>=.30,"first movement cue")
		if tick==415:distance=start.distance_to(p.spot())
		if tick>300 and f.last and f.last.at==f.clock and f.last.player==0:
			contact=tick
			check(f.last.side==-1 and f.last.kind=="drive" and f.eye.note=="블록","backhand block")
			speed=roundi(app.game.last_speed)
		if tick>300 and outcome<0 and f.phase in ["point","end"]:outcome=tick
		if tick>=FIRST:
			var pos:Vector3=f.ball.p
			incoming.append([pos.x,pos.y,pos.z])
		if tick<FIRST or (tick-FIRST)%2!=0:continue
		app.display()
		var png="%s-%03d.png"%[label,rows.size()]
		rows.append({"tick":tick,"shown":app.hud.frame.clock,"x":p.x,"z":p.z,
			"distance":start.distance_to(p.spot()),"phase":f.phase,"file":png})
		if not dry:
			await process_frame
			await RenderingServer.frame_post_draw
			var image=root.get_texture().get_image()
			check(image.get_size()==Vector2i(844,390),"landscape size")
			check(image.save_png(folder.path_join(png))==OK,png)
	check(cue>=0 and cue<348 and ((contact>0)==moved),"manual return")
	check(distance>2.5 if moved else distance<.001,"movement from stick")
	print(label," cue ",cue," travel ",distance," contact ",contact," speed ",speed," point ",outcome)
	return {"frames":rows,"left":left,"right":right,"contact":contact,"speed":speed,
		"point":outcome,"distance":distance,"cue":cue,"shuttle":incoming}

func run():
	var args=OS.get_cmdline_user_args()
	dry=args.has("--dry")
	if args.size()<2 or args[0]!="--studio" or (not dry and DisplayServer.get_name()=="headless"):
		quit(1)
		return
	folder=args[1]
	if DirAccess.dir_exists_absolute(folder) or DirAccess.make_dir_recursive_absolute(folder)!=OK:
		printerr("Choose a fresh output directory.")
		quit(1)
		return
	root.content_scale_aspect=Window.CONTENT_SCALE_ASPECT_EXPAND
	app=App.new()
	root.add_child(app)
	app.set_process(false)
	app.set_process_input(false)
	await process_frame
	app._touch=Touch.new()
	app.hud.touch=true
	app.hud.touch_assist=true
	app.hud.direct_move=true
	app._origin=(root.get_visible_rect().size-Vector2(1600,900))*.5
	app.overlay.offset=app._origin
	app.hud.edge=maxf(0.,app._origin.x)
	app.hud.vertical_edge=maxf(0.,app._origin.y)
	app.settings.level=46
	app.settings.quality=false
	app.stage.park.sky_paint.set_shader_parameter("web_detail",1.)
	app._apply()
	var stay=await trial(false)
	var move=await trial(true)
	check(stay.right==move.right and stay.cue==move.cue,"same tap and first cue")
	check(move.left[0][0]-move.cue>=24,"200 ms after first cue")
	check(stay.point>=0 and move.contact>348,"different outcomes")
	var count=move.contact-FIRST+1
	check(stay.shuttle.slice(0,count)==move.shuttle.slice(0,count),"identical incoming flight")
	var data={"hz":120,"seed":637,"level":46,"stay":stay,"move":move,"through_contact":count,
		"failures":failures,"dry":dry}
	var out=FileAccess.open(folder.path_join("direct.json"),FileAccess.WRITE)
	out.store_string(JSON.stringify(data,"\t"))
	out.close()
	print(count," matching shuttle samples. Failures ",failures)
	app.free()
	quit(1 if failures else 0)
