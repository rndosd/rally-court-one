extends SceneTree
const App=preload("res://main.gd")
var app:App
var checks=0
var failures=0
var output=""
var drawn=0

func _initialize():
	call_deferred("run")

func key(code:int):
	var k=InputEventKey.new()
	k.pressed=true
	k.keycode=code
	app._input(k)

func mouse(which:int,value:bool):
	var event=InputEventMouseButton.new()
	event.button_index=which
	event.pressed=value
	app._input(event)

func check(ok:bool,label:String):
	checks+=1
	if not ok:
		printerr("FAIL ",label)
		failures+=1

func shot(path:String):
	if DisplayServer.get_name()=="headless":return
	app.hud.queue_redraw()
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	var img=root.get_texture().get_image()
	check(img.save_jpg(output+"/"+path+".jpg",.94)==OK,"capture "+path)
	drawn+=1

func run():
	var args=OS.get_cmdline_user_args()
	app=App.new()
	root.add_child(app)
	app.set_process(false)
	app.set_process_input(false)
	output=args[0] if args else "/tmp"
	DirAccess.make_dir_recursive_absolute(output)
	await shot("A-home")
	var user=app.settings.duplicate()
	key(KEY_B)
	check(app.game.warmup and app.game.level==12 and app.game.automatic,"begin")
	var seen={}
	var held=0
	var did={}
	var charge=0
	var audio=0
	for n in 5200:
		var slot=app.game.tries
		if app.game.is_over():break
		var f=app.frame
		var c=f.cue
		var name=""
		if f.phase=="serve" and not seen.get(slot,false):
			seen[slot]=true
			name="B%d-ready"%slot
		if c and c.player==0:
			if c.press<.399 and not did.has(slot):
				did[slot]=true
				held=MOUSE_BUTTON_RIGHT if slot==1 else MOUSE_BUTTON_LEFT
				mouse(held,true)
				charge=0
				name="C%d-start"%slot
				check((c.side<0)==(slot==1),"grip prompt "+str(slot))
			if held:
				charge+=1
				if slot==2 and charge<21:
					var drag=InputEventMouseMotion.new()
					drag.screen_relative=Vector2(-7,0)
					app._input(drag)
				if c.press<.012:
					mouse(held,false)
					held=0
				elif c.press<.058 and not seen.get(slot+10,false):
					seen[slot+10]=true
					name="D%d-release"%slot
		if f.phase=="point" and not seen.has(slot+20):
			seen[slot+20]=true
			name="E%d-result"%slot
		app._step()
		if n%24==0 or name!="":
			app.display()
			for mark in app.ears.get_marks():
				if mark.type=="coach":audio+=1
		if name!="":
			await shot(name)
			if app.frame.cue and app.frame.cue.player==0:
				var p=app.hud.cork_pos
				check(Rect2(0,0,1600,900).has_point(p),"cue positioned")
				if DisplayServer.get_name()!="headless":
					var actual=app.stage.cam.unproject_position(app.stage.shuttle.position)
					check(actual.distance_to(p)<1.5,"projected cue "+str(p)+" vs "+str(actual))
	app.display()
	check(audio==3,"one cue per feed")
	print("Intro shots ",app.game.tries," returns ",app.game.successes," placed ",app.game.placements," cues ",audio)
	check(app.game.is_over() and app.game.tries==3,"three rallies")
	check(app.game.successes==3 and app.game.placements==1,"guided targets")
	if app.game.is_over():
		app._finish()
		check(app.bests.top==-1 and app.bests.placement==-1,"exclude from records")
		await shot("F-summary")
		key(KEY_3)
		key(KEY_I)
		check(app.state=="review" and app.transport.trial==2 and app.transport.made,"replay available")
		check(app.transport.result.drag.x<-.9,"replay drag")
		await shot("G-impact")
		key(KEY_J)
		await shot("H-press")
		key(KEY_K)
		await shot("I-release")
		key(KEY_R)
		key(KEY_ENTER)
		check(app.state=="live" and not app.game.warmup and app.game.practice and not app.game.targeting,"continue")
		check(app.settings==user,"settings intact")
		app.do("home")
		key(KEY_B)
		for tick in 4400:
			app._step()
			if app.game.is_over():break
		check(app.game.is_over() and app.game.successes==0 and app.game.tries==3,"all missed")
		app._finish()
		check(app.hud.frame.eye.summary.size()==3,"missed trials on result screen")
		await shot("J-miss")
	print("Intro ",checks," checks · ",drawn," screenshots · ",failures," failures")
	quit(int(failures>0))
