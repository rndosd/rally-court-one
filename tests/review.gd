extends SceneTree
## Drive the app through mouse and key events. The input planner is a
## separate game, never the one generating the recording or deciding reads.
const App=preload("res://main.gd")
const Feint=preload("feint.gd")
var app:App
var out_dir:=""
var checks:=0
var failures:=0

func check(ok:bool, title:String):
	checks+=1
	if not ok:
		failures+=1
		printerr("FAIL review ",title)

func key(code:int):
	var e=InputEventKey.new()
	e.keycode=code
	e.pressed=true
	app._input(e)

func click(id:String):
	check(app.hud.boxes.has(id),"visible button "+id)
	if not app.hud.boxes.has(id):return
	var point=app.hud.boxes[id].get_center()
	for pressed in [true,false]:
		var event=InputEventMouseButton.new()
		event.position=point
		event.button_index=MOUSE_BUTTON_LEFT
		event.pressed=pressed
		app._input(event)

func rollover():
	var ring=App.Ring.new()
	# Five returns separated by more than the rolling frame capacity.
	for i in 5:
		for tick in App.Ring.CAP+1:
			var e=[{"type":"hit","player":0,"kind":"drive"}] if tick==15 else []
			ring.push({"eye":{"step":{"at":i}}},{},e)
	var clips=ring.match_clips()
	check(clips.size()==4,"return cap")
	for i in clips.size():
		var c=clips[i]
		check(c.list[c.index].f.eye.step.at==i+1,"archive after ring rollover")
	ring.clear()
	check(not ring.available() and ring.match_clips().is_empty(),"archive clear")

func send(cmd:Array):
	match cmd[1]:
		"down","up":
			var e=InputEventMouseButton.new()
			e.button_index=MOUSE_BUTTON_LEFT if cmd[2]>0 else MOUSE_BUTTON_RIGHT
			e.pressed=cmd[1]=="down"
			app._input(e)
		"drag":
			var e=InputEventMouseMotion.new()
			e.screen_relative=cmd[2]
			app._input(e)
		"jump":key(KEY_SPACE)

func shot(title:String):
	if out_dir.is_empty():return
	await process_frame
	await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().save_png(out_dir+"/"+title+".png")==OK,title)

func _initialize():call_deferred("run")

func run():
	if DisplayServer.get_name()!="headless":
		out_dir=OS.get_cmdline_user_args()[-1]
		DirAccess.make_dir_recursive_absolute(out_dir)
	rollover()
	app=App.new()
	root.add_child(app)
	app.set_process(false)
	app.settings.level=52
	check(app.hud._verdict({"verdict":"invalid","ended_at":-1.})=="판정 대기","no fault disclosure in flight")
	check(app.hud._verdict({"verdict":"read"})=="상대가 읽음","read label")
	await compare(0,true,4)
	await compare(1,true,1)
	await compare(0,false,1)
	print("Match replay · %d checks · %d failures"%[checks,failures])
	quit(1 if failures else 0)

func compare(mode:int, reading:bool, flip:int):
	var driver=App.Round.new({"size":mode+1,"level":52,"seed":637})
	driver.live_match=true
	driver.reading=reading
	var pilot=Feint.new(1,637)
	pilot.flip=flip
	app.settings.reading=reading
	app.start(mode,637)
	check(app.replay.match_clips().is_empty(),"new match")
	var count=0
	var hit=-1
	var held_report={}
	var prefix="feint" if flip>1 else ("doubles" if reading else "off")
	for k in 5000:
		pilot.tick(driver)
		driver.tick()
		while pilot.trace and pilot.trace[0][0]==k:send(pilot.trace.pop_front())
		app._step()
		var step=app.frame.eye.step
		if step and step.at==app.game.clock:
			count+=1
			print(prefix," #",count," ",step.verdict)
			if count==flip:
				hit=k
				app.display()
				await shot(prefix+"-live")
				key(KEY_R)
				check(app.transport.step.at==step.at,"early review")
				check(app.transport.report.end==app.transport.anchor,"no future trajectory")
				check(app.transport.report.recovered_at<0,"no future recovery")
				check(app.transport.report.cork.size()==1 and app.transport.report.ended_at<0,"contact only")
				held_report=app.transport.report
				if mode==1:
					check(held_report.step.verdict=="pending" and held_report.step.lead==-1,"no doubles assignment at contact")
					key(KEY_I)
					await shot("doubles-pending")
				key(KEY_R)
		if mode==1 and hit>=0 and k-hit in [14,15]:
			key(KEY_R)
			var early=app.transport.report
			check(early.cork.size()==k-hit+1 and early.cork[-1]==Vector2(app.frame.ball.p.x,app.frame.ball.p.z),"record ends at current shuttle")
			check(early.returned_at<0 and early.ended_at<0,"no future shot outcome")
			if k-hit==14:
				check(early.step.lead==-1 and early.step.verdict=="pending","still pending after 14 ticks")
			else:
				check(early.step.lead==2 and early.step.verdict=="cover","assignment visible after 15 ticks")
				check(held_report.step.lead==-1 and held_report.step.verdict=="pending" and held_report.cork.size()==1,"immutable contact report")
			key(KEY_R)
		if hit>=0 and (k>=hit+120 or app.frame.phase=="point" or app.frame.receiver==0):break
		app.pickup=[]
	if hit<0:
		check(false,"could not reach selected contact")
		return
	var snapshot=app.game.clock
	var trust=app.game.reader.trust.duplicate()
	key(KEY_R)
	var r=app.transport
	check(not r.step.is_empty(),"step available")
	if r.step.is_empty():return
	var a=r.report
	print(prefix," review ",r.step)
	check(a.travel.size()==a.end+1 and a.cork.size()==a.end-r.anchor+1,"recorded path bounds")
	check(absf(a.travel[r.anchor].x-a.base.x-r.step.dx)<.0001,"lateral comparison")
	check(r.clips.size()==flip,"retained returns")
	for cmd in [[KEY_C,"observed"],[KEY_O,"onset"],[KEY_F,"reverse"],[KEY_B,"brake_at"],[KEY_U,"recovered_at"]]:
		var index=a[cmd[1]]
		var prev=r.cursor
		key(cmd[0])
		check(r.cursor==(index if index>=0 else prev),"seek "+cmd[1])
		if index>=0:
			check(app.hud.frame.clock==r.list[index].f.clock,"exact snapshot")
			if flip>1:
				if cmd[0]==KEY_O or cmd[0]==KEY_U:
					for p in r.ground:check(p.y<779.,"feet above controls")
				await shot(prefix+"-"+cmd[1])
	key(KEY_I)
	check(r.cursor==r.anchor and app.hud.frame.clock==r.step.at,"impact")
	await shot(prefix+"-impact")
	if flip>1:
		if not out_dir.is_empty():
			click("firstStep")
			check(r.cursor==r.onset,"mouse first step")
			click("impact")
			check(r.cursor==r.anchor,"mouse impact")
			click("seek")
			check(absf(r.cursor-(r.count-1)*.5)<.01,"mouse scrub")
			key(KEY_I)
		check(r.step.verdict=="wrong" and r.step.dx>0 and r.step.lane<0,"wrong foot")
		var synthetic=r.list.duplicate()
		# An early lean in the opposite direction must not override the
		# later cue the opponent actually used.
		var first_held=r.down
		while first_held<r.anchor and not synthetic[first_held].f.eye.held:first_held+=1
		check(first_held<r.anchor,"held frame recorded")
		synthetic[first_held]=synthetic[first_held].duplicate(true)
		synthetic[first_held].f.eye.prep.x=-1.
		check(App.Review.analyze(synthetic,r.anchor).shown==r.step.cue,"cue overrides initial lean")
		check(a.reverse==r.up and a.shown==1,"same-tick reverse and release")
		check(a.observed<a.perceived and a.perceived<=r.onset,"delayed cue")
		check(a.brake_at>r.anchor and a.recovered_at>=a.brake_at,"brake and turn")
		app.stage.cam.fov=81.
		key(KEY_V)
		check(not r.detail,"compact")
		check(app.stage.cam.basis.is_equal_approx(r.list[r.anchor].r.v.basis) and app.stage.cam.fov==app.stage.field_of_view,"original view")
		await shot("compact")
		key(KEY_V)
		check(is_equal_approx(app.stage.cam.fov,r.framing.x),"restore analysis FOV")
		key(KEY_BRACKETLEFT)
		check(app.transport.step.at<r.step.at,"previous return")
		key(KEY_I)
		await shot("previous")
		key(KEY_BRACKETRIGHT)
		check(app.transport.step.at==r.step.at,"next return")
	if mode==1:
		check(r.step.verdict=="cover" and r.step.id!=r.step.returned_by,"separate doubles cover")
	if not reading:check(r.onset<0 and r.step.verdict=="off","no read")
	app.stage.cam.fov=81.
	key(KEY_R)
	check(is_equal_approx(app.stage.cam.fov,app.stage.field_of_view),"exit restores live FOV")
	check(app.stage.cam.basis.is_equal_approx(app.stage.view.snapshot().basis),"exit restores live pose")
	check(app.state=="live" and app.game.clock==snapshot and app.game.reader.trust==trust,"resume")
