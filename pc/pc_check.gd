extends RefCounted
## Only instantiated by the --self-test entry point. Works in the exported
## game without access to the project, a test dataset or a writable profile.
var checks:=0
var failures:=0
var app
var proof:=false

func expect(ok:bool,topic:String):
	checks+=1
	if not ok:
		printerr("FAIL ",topic)
		failures+=1

func key(code:int,down:bool=true):
	var event=InputEventKey.new()
	event.keycode=code
	event.physical_keycode=code
	event.pressed=down
	app._input(event)

func mouse(button:int,down:bool,pos:=Vector2.ZERO):
	var event=InputEventMouseButton.new()
	event.button_index=button
	event.position=pos
	event.pressed=down
	app._input(event)

func picture(title:String):
	if not proof:return
	app.hud.queue_redraw()
	await app.get_tree().process_frame
	await app.get_tree().process_frame
	await RenderingServer.frame_post_draw
	var view=app.get_viewport().get_texture().get_image()
	var filename="user://court-proof-"+title+".png"
	expect(not view.is_empty() and view.get_width()>=800 and view.save_png(filename)==OK,"image "+title)
	print("Screenshot ",ProjectSettings.globalize_path(filename))

func run(instance,show:bool)->bool:
	app=instance
	proof=show
	expect(app.state=="home" and app.mode==0 and app._dummy,"startup")
	await picture("home")
	key(KEY_F1)
	expect(app.state=="guide","keyboard help")
	key(KEY_ESCAPE)
	key(KEY_M)
	expect(app.state=="home" and app.settings.mute,"audio switch")
	key(KEY_M)
	app.do("settings")
	app.do("opt_auto1")
	app.do("opt_stable0")
	expect(not app.settings.auto and app.stage.view.stable,"movement settings")
	app.do("restore")
	key(KEY_ESCAPE)
	var initial=app.settings.duplicate()
	key(KEY_P)
	expect(app.state=="demo" and app.mode==0,"start exhibition")
	for n in 230:app._demo_step()
	app.display()
	expect(app.frame.last and app.frame.last.kind=="serve","autonomous serve")
	await picture("demo")
	key(KEY_SPACE)
	app._process(.086)
	expect(app.demo_pause and app.demo_tick==230,"hold exhibition")
	key(KEY_R)
	key(KEY_I)
	expect(app.state=="review" and app.hud.frame.last and app.hud.frame.last.kind=="serve","exhibition review")
	key(KEY_ESCAPE)
	expect(app.state=="demo" and app.demo_pause,"return still paused")
	key(KEY_2)
	expect(app.frame.size==2 and app.demo_tick==0 and not app.demo_pause,"switch to doubles")
	key(KEY_ESCAPE)
	expect(app.mode==0 and app.settings==initial,"restore original menu")
	key(KEY_P)
	# Synchronize to the charged return, independent of the exhibition seed.
	for n in 600:
		app._demo_step()
		if app.game.rally==2 and app.game.held and app.frame.receiver==0:break
	app.display()
	expect(app.game.rally==2 and app.game.held and app.game.side==-1 and app.frame.receiver==0,"exhibition backhand")
	key(KEY_ENTER)
	expect(app.demo_pending and app.state=="demo","finish active shot before takeover")
	for n in 260:
		if app.state=="live":break
		app._demo_step()
	app.display()
	expect(app.state=="live" and app.demo==null and not app.game.held,"takeover")
	expect(app.game.rally==3 and app.game.receiver==1 and app.frame.last.kind=="clear","continue same exchange")
	expect(app.game.contact_log.is_empty() and app.game.stats.shots==0 and app.game.level==initial.level,"clear demonstration stats")
	await picture("continue")
	var outgoing=app.game.leg_id
	for n in 350:
		app._step()
		if app.game.leg_id!=outgoing or app.game.phase!="play":break
	expect(app.game.leg_id==outgoing+1 and app.game.phase=="play" and app.game.rally==4
		and app.game.receiver==0 and not app.game.held,"own the next return")
	mouse(MOUSE_BUTTON_LEFT,true)
	expect(app.game.held,"accept manual input")
	key(KEY_ESCAPE)
	app.do("home")
	expect(app.settings==initial,"profile retained")
	for mode in 2:
		key(KEY_1+mode)
		key(KEY_ENTER)
		expect(app.state=="live" and app.game.size==mode+1 and app.game.service_pending,"serve setup")
		expect(app.stage.runners.size()==mode*2+1,"roster")
		if mode==1:await picture("doubles")
		key(KEY_V)
		expect(app.settings.minimal,"hide overlay")
		key(KEY_V)
		key(KEY_H)
		expect(not app.settings.hints,"hints off")
		key(KEY_H)
		if mode==0:
			key(KEY_F)
			key(KEY_F,false)
		else:
			mouse(MOUSE_BUTTON_RIGHT,true)
			mouse(MOUSE_BUTTON_RIGHT,false)
		for i in 126:app._step()
		app.display()
		expect(app.frame.phase=="play" and app.frame.last and app.frame.last.player==0 and app.frame.last.kind=="serve","serve")
		var now:float=app.frame.clock
		key(KEY_ESCAPE)
		app._process(.1)
		expect(app.state=="pause" and is_equal_approx(app.game.clock,now),"pause")
		key(KEY_R)
		key(KEY_I)
		expect(app.state=="review" and app.transport.get("made",false),"find contact")
		if app.state=="review":
			expect(absf(app.hud.frame.last.at-app.hud.frame.clock)<.0001,"exact sample")
			key(KEY_RIGHT)
			key(KEY_LEFT)
			expect(app.transport.cursor==app.transport.anchor,"seek")
			key(KEY_X)
			expect(app.transport.speed==.5,"playback speed")
			key(KEY_R)
		expect(app.state=="pause" and app.game.clock==now,"resume from review")
		key(KEY_ENTER)
		expect(app.state=="live","resume")
		key(KEY_ESCAPE)
		app.do("home")
	key(KEY_3)
	key(KEY_ENTER)
	expect(app.mode==2 and app.frame.eye.practice and not app.replay.available(),"start drill")
	var pressed:=-1
	var button:=MOUSE_BUTTON_LEFT
	var captured:=false
	var correction:=false
	for i in 8500:
		var cue=app.frame.cue
		var which:int=app.game.tries
		if which<2 and cue!=null and cue.player==0:
			if which!=pressed and cue.delta<=.321:
				button=MOUSE_BUTTON_LEFT if cue.side>0 else MOUSE_BUTTON_RIGHT
				pressed=which
				if which==0:
					mouse(button,true)
					var drag=InputEventMouseMotion.new()
					drag.screen_relative=Vector2(46.,0.)
					app._input(drag)
					expect(app.game.held and app.game.pull.x>.31,"mouse aim")
				else:
					key(KEY_G if button==MOUSE_BUTTON_RIGHT else KEY_F)
			if app.game.held and cue.press<=.009:
				if which==0:mouse(button,false)
				else:key(KEY_G if button==MOUSE_BUTTON_RIGHT else KEY_F,false)
		app._step()
		if not captured and app.contact_sample and app.contact_sample.f.last.player==0:
			app._step()
			app.display()
			expect(absf(app.hud.frame.clock-app.hud.frame.last.at)<.0001,"hold contact for one draw")
			await picture("return")
			captured=true
		elif i%40==0:app.display()
		if app.game.tries==1 and app.game.level>46:correction=true
		if app.game.is_over():break
	app.display()
	expect(app.game.is_over() and app.game.successes>=1 and captured and correction,"drill scoring and pace")
	expect(app.drills.size()==10 and app.frame.eye.summary.size()==10,"ten archived shots")
	if app.game.is_over() and app.drills.size()==10:
		app._finish()
		await picture("score")
		expect(app.state=="score" and app.bests.top==app.game.successes,"summary")
		var now:float=app.game.clock
		for slot in 10:
			key(KEY_0+(slot+1)%10)
			expect(app.state=="review" and app.transport.get("trial",-1)==slot,"shot "+str(slot+1))
			if app.state!="review":continue
			key(KEY_I)
			expect(app.hud.frame.eye.tries==slot and app.transport.result==app.game.contact_log[slot],"correct bookmark")
			if slot==0:
				expect(app.transport.made,"made return")
				key(KEY_J)
				expect(app.transport.cursor==app.transport.down and app.hud.frame.eye.held,"press bookmark")
				key(KEY_K)
				expect(app.transport.cursor==app.transport.up and not app.hud.frame.eye.held,"release bookmark")
				key(KEY_I)
				await picture("contact")
			if slot>1:expect(not app.transport.made,"missed return")
			key(KEY_BRACKETRIGHT)
			expect(app.transport.trial==(slot+1)%10,"next return")
			key(KEY_BRACKETLEFT)
			expect(app.transport.trial==slot,"previous return")
			key(KEY_R)
			expect(app.state=="score" and app.game.clock==now,"back to result")
		key(KEY_ESCAPE)
		expect(app.state=="home" and app.drills.is_empty() and app.transport.is_empty(),"clean restart")
	print("Rally Court One SELFTEST ","PASS" if failures==0 else "FAIL"," | ",checks," checks | ",failures," failures")
	app=null
	return failures==0
