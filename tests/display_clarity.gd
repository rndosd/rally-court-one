extends SceneTree
## Native GL proxy only. Capture identical Pilot ticks without real-time pacing.
## Run one absolute copy of this script against both imported project snapshots.
## godot --path pc --audio-driver Dummy --rendering-method gl_compatibility \
##   -s /absolute/tests/display_clarity.gd -- --studio --out /new/directory
## Default scales .55,1.0. Pass --scales .55,.71,1.0 for the startup scale too.
## Use --headless and replace --out ... with --plan to check geometry only.
const App=preload("res://main.gd")
const Pilot=preload("res://play/pilot.gd")
const SIZE=Vector2i(2048,946) # 844 x 390 CSS, DPR 3 with a 2048 px cap.
# Sample the return before the rising view clips the near service line.
# Use identical poses and all six line segments in both captures.
const TICKS=[[225,284,320],[246,310]]
var app:App
var surface:=SubViewport.new()
var output:=""
var rows:=[]
var failures:=0

func _initialize():call_deferred("run")

func check(ok:bool,message:String):
	if ok:return
	failures+=1
	printerr("FAIL ",message)

func point(p:Vector3)->Array:
	var xy:=app.stage.cam.unproject_position(p)
	return [xy.x,xy.y]

func coords(p:Vector3)->Array:
	return [p.x,p.y,p.z]

func geometry(mode:int,tick:int)->Dictionary:
	var cam:=app.stage.cam
	var ball:=app.stage.shuttle
	var centre:=cam.unproject_position(ball.position)
	var edge:=cam.unproject_position(ball.position+cam.basis.x*.11*ball.scale.x)
	var radius:=ceili(centre.distance_to(edge))+8
	var lines:={}
	for sign_x in [-1.,1.]:
		var side:="_left" if sign_x<0. else "_right"
		for z in [-5.92,-2.]:
			var label:="long" if z< -3. else "short"
			lines[label+side]=[point(Vector3(.94*sign_x,0.,z)),point(Vector3(2.28*sign_x,0.,z))]
		lines["sideline"+side]=[point(Vector3(2.57*sign_x,0.,-4.6)),point(Vector3(2.57*sign_x,0.,-2.7))]
	check(cam.is_current() and ball.visible and not cam.is_position_behind(ball.position),"visible shuttle")
	check(Rect2(Vector2.ZERO,Vector2(SIZE)).grow(-radius).has_point(centre),"shuttle fits in frame")
	for key in lines:
		for xy in lines[key]:
			check(Rect2(Vector2.ZERO,Vector2(SIZE)).grow(-10).has_point(Vector2(xy[0],xy[1])),"line %s at tick %d"%[key,tick])
	check(absf(app.stage.clock-app.frame.clock)<.0001,"no held frame")
	return {"mode":mode,"tick":tick,"seed":Pilot.DEMO_SEEDS[mode],"trace":hash(app.demo.trace),
		"clock":app.frame.clock,"camera":[coords(cam.position),coords(cam.basis.x),coords(cam.basis.y),coords(cam.basis.z)],
		"fov":cam.fov,"ball":coords(ball.position),"axis":coords(ball.basis.y),
		"shuttle":point(ball.position),"radius":radius,"distance_m":cam.position.distance_to(ball.position),"lines":lines}

func capture(filename:String):
	await process_frame
	await RenderingServer.frame_post_draw
	var image:=surface.get_texture().get_image()
	if image==null or image.is_empty() or image.get_size()!=SIZE:
		check(false,"unexpected GL readback for "+filename)
		return
	check(image.save_png(output.path_join(filename))==OK,"save "+filename)

func run():
	var args:=OS.get_cmdline_user_args()
	var plan:=args.has("--plan")
	if not args.has("--studio") or (not plan and (not args.has("--out") or args.find("--out")+1>=args.size())):
		printerr("Pass -- --studio --out /new/directory or -- --studio --plan")
		quit(1)
		return
	var scales:=[]
	var which:=args.find("--scales")
	var labels:=args[which+1] if which>=0 and which+1<args.size() else ".55,1.0"
	for label in labels.split(","):
		var scale:=label.to_float()
		if scale not in [.55,.63,.71,.80,.90,1.] or scale in scales:
			printerr("Use distinct scales from .55,.63,.71,.80,.90,1.0")
			quit(1)
			return
		scales.append(scale)
	if not plan:
		output=args[args.find("--out")+1]
		if DisplayServer.get_name()=="headless" or RenderingServer.get_current_rendering_method()!="gl_compatibility":
			printerr("Capture requires native GL Compatibility with a display")
			quit(1)
			return
		if not output.is_absolute_path() or DirAccess.dir_exists_absolute(output) or DirAccess.make_dir_recursive_absolute(output)!=OK:
			printerr("Use a new, absolute output directory")
			quit(1)
			return
	# The offscreen viewport has actual backing pixels and no 2D stretch.
	# It does not depend on monitor size, window decorations or desktop DPR.
	surface.size=SIZE
	surface.own_world_3d=true
	surface.scaling_3d_mode=Viewport.SCALING_3D_MODE_BILINEAR
	surface.render_target_update_mode=SubViewport.UPDATE_ALWAYS
	root.add_child(surface)
	app=App.new()
	surface.add_child(app)
	app.set_process(false)
	app.set_process_input(false)
	app.overlay.visible=false
	app.stage.park.set_quality(false)
	app.stage.park.sky_paint.set_shader_parameter("web_detail",1.)
	var paint:=app.stage.park.court_paint
	var coverage:=0.
	if paint.shader.code.contains("uniform float line_coverage"):
		# Mirror the web-only uniform in park/venue.gd. Fail if it changes.
		check(FileAccess.get_file_as_string("res://park/venue.gd").contains('"line_coverage",.72'),"review line coverage")
		coverage=.72
		paint.set_shader_parameter("line_coverage",coverage)
	check(surface.msaa_3d==Viewport.MSAA_DISABLED and not app.stage.park.sun.shadow_enabled,"web AA/shadow policy")
	check(surface.get_visible_rect().size==Vector2(SIZE),"fixed backing size")
	for mode in 2:
		app._demonstrate(mode)
		var seen:=[]
		for tick in range(1,TICKS[mode].back()+1):
			app._demo_step()
			if app.frame.last and absf(app.frame.clock-app.frame.last.at)<.0001:seen.append(tick)
			if tick not in TICKS[mode]:continue
			app.display()
			check(app.mode==mode and app.demo_tick==tick and app.frame.phase=="play","demo tick")
			var pose:=geometry(mode,tick)
			if plan:
				print("POSE ",JSON.stringify(pose))
				continue
			for scale in scales:
				var name:="m%d-t%d-s%d"%[mode,tick,roundi(scale*100)]
				surface.scaling_3d_scale=scale
				check(is_equal_approx(surface.scaling_3d_scale,scale),"3D scale")
				await capture(name+".png")
				app.stage.shuttle.visible=false
				await capture(name+"-background.png")
				app.stage.shuttle.visible=true
				rows.append({"image":name,"scale":scale,"pose":pose})
		check(seen==[142,[294,296][mode]],"opening contacts "+str(seen))
	if not plan and failures==0:
		var data={"schema":1,"measurement":"native-gl-proxy","size":[SIZE.x,SIZE.y],
			"engine":Engine.get_version_info().string,"renderer":RenderingServer.get_current_rendering_method(),
			"adapter":RenderingServer.get_video_adapter_name(),"msaa":surface.msaa_3d,
			"surface_sha256":FileAccess.get_sha256("res://park/surface.gdshader"),
			"venue_sha256":FileAccess.get_sha256("res://park/venue.gd"),
			"pilot_sha256":FileAccess.get_sha256("res://play/pilot.gd"),"coverage":coverage,"shots":rows}
		var file:=FileAccess.open(output.path_join("clarity.json"),FileAccess.WRITE)
		if file==null:check(false,"write metadata")
		else:
			file.store_string(JSON.stringify(data,"\t",true,true)+"\n")
			file.close()
	print("Native GL clarity plan=",plan," coverage=",coverage," pairs=",rows.size()," failures=",failures)
	surface.free()
	quit(1 if failures else 0)
