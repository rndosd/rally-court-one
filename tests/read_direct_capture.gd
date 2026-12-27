extends "read_direct_streak.gd"
## The mobile review is drawn by the actual game, including its own shot,
## timeline and first-step controls. Record matching on/off pairs at the
## same incoming shot, switching only at the start of each test stroke.
var folder:String
var rows=[]
var reference=[]

func save(name:String):
	await process_frame
	await RenderingServer.frame_post_draw
	var image=root.get_texture().get_image()
	check(image.save_png(folder.path_join(name+".png"))==OK,"save "+name)

func capture(target:int,enabled:bool):
	app._touch.clear()
	phone._finger=-1
	app.settings.reading=true
	app.start(0,SEED)
	var prefix="on" if enabled else "off"
	var g=app.game
	var cursor=0
	var impact={}
	var same=[]
	for k in range(hits[target]+400):
		if k==downs[target] and not enabled:disable_reading()
		while cursor<trace.size() and trace[cursor][0]==k:
			send(trace[cursor])
			cursor+=1
		app._step()
		var f=app.frame
		if k<=hits[target]:same.append([f.ball.p,f.ball.v,g.players[0].spot()])
		if k==hits[target]:
			check(f.last and f.last.player==0 and f.last.at==f.clock,"same impact tick")
			impact={"at":f.clock,"velocity":f.ball.v,"position":f.ball.p,"side":f.last.side}
		app.pickup=[]
		app.contact_sample={}
		if impact and f.eye.step and f.eye.step.ended_at>=0.:break
	if not impact:
		check(false,"missing return")
		return
	if enabled:reference=same
	else:check(reference==same,"all prior court positions, velocities and manual steps")
	var clips=app.replay.match_clips()
	check(clips.size()==mini(target+1,app.replay.RECENT_LIMIT),"settled return count")
	app._review(-1,clips.size()-1)
	var r=app.transport
	if app.state!="review" or not r.step:
		check(false,"missing review")
		return
	check(r.step.at==impact.at and r.step.enabled==enabled and r.step.ended_at>r.step.at,"review outcome")
	check(r.report.shown==1 and r.report.reverse==r.up and r.step.lane<-.15,"visible right to left")
	var name="%s-%d-"%[prefix,target+1]
	if enabled and committed(target):
		check(r.onset>=0 and r.onset<r.anchor,"same clip contains first step")
		app.do("firstStep")
		check(r.cursor==r.onset and app.hud.frame.clock==r.step.first,"first-step button")
		await save(name+"first")
	else:check(r.onset<0,"no invented first step")
	app.do("impact")
	check(r.cursor==r.anchor and app.hud.frame.clock==impact.at,"impact button")
	check(app.hud.frame.ball.p==impact.position and app.hud.frame.ball.v==impact.velocity,"same return")
	var cam=app.stage.cam
	var v=app.hud.frame
	var defender=v.players[r.step.id]
	var cork=cam.unproject_position(app.stage.shuttle.global_position)
	var shoes=cam.unproject_position(Vector3(defender.x,0.,-defender.z))
	print("review logical y ",cork.y," feet ",shoes.y," fov=",cam.fov)
	check(cork.y>180. and cork.y<564.,"cork above controls")
	check(shoes.y>156. and shoes.y<577.,"feet above controls")
	await save(name+"impact")
	rows.append({"reading":enabled,"shot":target+1,"tick":hits[target],"matched":same.size(),"side":impact.side,
		"velocity":[impact.velocity.x,impact.velocity.y,impact.velocity.z],"height":impact.position.y,
		"dx_m":r.step.dx,"first_ms":roundi((r.step.first-r.step.at)*1000.) if r.onset>=0 else null,
		"verdict":r.step.verdict,"trust_before":r.step.trust_before,"trust_after":r.step.trust_after})
	print(name,r.step.verdict," onset=",r.onset," contact=",r.anchor," dx=",r.step.dx)

func run():
	var args=OS.get_cmdline_user_args()
	if args.size()!=2 or args[0]!="--studio" or DisplayServer.get_name()=="headless":
		quit(1)
		return
	folder=args[1]
	if DirAccess.dir_exists_absolute(folder) or DirAccess.make_dir_recursive_absolute(folder)!=OK:
		quit(1)
		return
	record()
	root.content_scale_aspect=Window.CONTENT_SCALE_ASPECT_EXPAND
	app=App.new()
	root.add_child(app)
	await process_frame
	app._touch=Controls.new()
	app.hud.touch=true
	app.hud.direct_move=true
	app.hud.touch_assist=true
	app.settings.level=LEVEL
	app._origin=(root.get_visible_rect().size-Vector2(1600,900))*.5
	app.overlay.offset=app._origin
	app.hud.edge=maxf(0.,app._origin.x)
	app.hud.vertical_edge=maxf(0.,app._origin.y)
	app.settings.quality=false
	app.stage.park.sky_paint.set_shader_parameter("web_detail",1.)
	app._apply()
	phone._target=weakref(app)
	for target in range(3,7):
		await capture(target,true)
		await capture(target,false)
	check(rows.size()==8,"four comparison pairs")
	var out=FileAccess.open(folder.path_join("review.json"),FileAccess.WRITE)
	out.store_string(JSON.stringify({"checks":checks,"failures":failures,"returns":rows},"\t"))
	out.close()
	print("Direct review ",checks," checks, ",failures," failures")
	app.free()
	quit(1 if failures else 0)
