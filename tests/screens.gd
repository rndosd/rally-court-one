extends SceneTree
const App=preload("res://main.gd")
const Pilot=preload("res://play/pilot.gd")
var app:App
var output:String
var fails:=0
var checks:=0
var proofs:=0
var minimal=false
var clip_num=0

func _initialize():call_deferred("run")
func check(b:bool,name:String):
	checks+=1
	if not b:
		fails+=1
		printerr("FAIL ",name)

func show(name:String):
	if DisplayServer.get_name()=="headless":return
	app.hud.queue_redraw()
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	var img=root.get_texture().get_image()
	check(not img.is_empty(),name+" screen")
	img.save_jpg(output+"/"+name+".jpg",.955)
	proofs+=1
	print(name," ",app.state," ",app.hud.boxes.keys())

func run():
	var args=OS.get_cmdline_user_args()
	output=args[0] if args.size()>0 else "/tmp"
	minimal=args.has("short")
	DirAccess.make_dir_recursive_absolute(output)
	app=App.new()
	root.add_child(app)
	app.set_process(false)
	app._dummy=true
	app.ears.set_capture(true)
	check(app.state=="home","first screen")
	await show("A-title")
	for k in [1,2,0]:
		app.do("choose"+str(k))
		check(app.mode==k,"mode selection")
		if k!=0:await show("B-mode"+str(k))
	app.do("settings")
	await show("C-settings")
	app.do("opt_auto1")
	app.do("opt_hints1")
	app.do("more")
	check(app.state=="options" and not app.settings.auto and not app.settings.hints and app.settings.level==51,"settings change")
	app.do("restore")
	check(app.settings.hints and app.settings.auto,"restore")
	app.do("back")
	app.do("guide")
	await show("D-guide")
	app.do("exit")
	check(app.state=="home","help exit")
	for z in [1,0,2]:
		app.start(z,637)
		var bot=Pilot.new(1)
		if z==2:bot.miss_index=4
		await show("E%d-service"%z)
		var ticks=0
		var strikes=0
		var serial=0
		var marked=false
		while ticks<26000 and not app.game.is_over():
			bot.tick(app.game)
			app._step()
			var f=app.frame
			var changed=app.serial!=serial
			var player_hit=changed and f.last and f.last.player==0 and absf(f.clock-f.last.at)<.004
			serial=app.serial
			var which=0
			if player_hit:
				strikes+=1
				if strikes<4:which=1
			if ticks==49 or (ticks==118 and z!=2) or (ticks==241 and z==2):which=2
			if f.phase=="point" and not marked:
				which=3
				marked=true
			if which:
				app.display()
				await show(("F%d-"%z)+("%04d"%ticks))
			elif ticks%2==0:app.pickup=[]
			if (z==1 or minimal) and strikes>2 and ticks>240:break
			ticks+=1
		app.display()
		var t=app.game.clock
		if app.game.is_over():
			app._finish()
			await show("G%d-final"%z)
		else:
			app.do("pause")
			await show("H%d-pause"%z)
		var previous=app.state
		check(app.replay.available(),"recorded impact %s"%z)
		app.do("review")
		check(app.state=="review","review")
		app.do("impact")
		await show("I%d-review"%z)
		var origin=app.transport.cursor
		app.do("frameBack")
		app.do("frameNext")
		check(app.transport.cursor==origin,"single frame")
		app.do("rate")
		check(app.transport.speed==.5,"speed")
		app.do("exit")
		check(app.state==previous,"return user")
		check(app.game.clock==t,"no clock tick in replay")
		if z==2 and app.state=="score":
			check(app.drills.size()==10,"each return available in gallery")
			app.do("trial3")
			app.do("impact")
			check(app.transport.trial==3 and not app.transport.made,"miss bookmark")
			await show("J3-miss")
			app.do("nextTrial")
			app.do("impact")
			check(app.transport.trial==4 and app.hud.frame.eye.tries==4,"next shot")
			await show("J4-next")
			app.do("exitReview")
			check(app.state=="score","gallery exit")
		app.do("home")
		check(app.state=="home","return to main")
	if not minimal:
		app.do("targets")
		check(app.mode==2 and app.settings.targeting and app.frame.eye.target==-1,"target mode")
		await show("K0-targets")
		app.start(2,637)
		var bot=Pilot.new(4)
		var count=-1
		var result=-1
		for ticks in range(8500):
			if app.game.is_over():break
			bot.tick(app.game)
			app._step()
			var f=app.frame
			if f.phase=="serve" and f.eye.tries!=count and f.eye.tries<2:
				count=f.eye.tries
				app.display()
				await show("K%d-ready"%(count+1))
			elif f.phase=="point" and f.eye.tries!=result and f.eye.tries<3:
				result=f.eye.tries
				app.display()
				await show("K%d-result"%result)
			elif ticks%2==0:app.pickup=[]
		check(app.game.is_over() and app.game.placements>0,"side placement")
		app.display()
		app._finish()
		await show("K3-score")
		app.do("trial1")
		app.do("impact")
		await show("K4-placement")
		app.do("exitReview")
		app.do("home")
		check(app.bests.placement>=1 and app.bests.top>=1,"independent bests")
		app.do("targets")
		check(not app.settings.targeting and not app.frame.eye.target,"reset targets")
	print("UI ",checks," checks, ",proofs," screenshots, ",fails," failures")
	quit(1 if fails else 0)
