extends SceneTree
## Reproduce both recorded exchanges, including the handover during a stroke.
const App=preload("res://main.gd")
const Pilot=preload("res://play/pilot.gd")
const EXPECT=[
	[142,294,478,629,688,822,869,965,1151,1298,1409,1574,1631,1745,1836,1908,2038,2124,2206],
	[142,296,501,651,707,816,857,986,1036,1173,1267,1324,1456,1491,1577,1665]]
var app:App
var checks:=0
var failures:=0
var images:=0

func check(ok:bool,title:String):
	checks+=1
	if not ok:
		failures+=1
		if failures<8:printerr("FAIL ",title)

func key(k:int):
	var event=InputEventKey.new()
	event.keycode=k
	event.physical_keycode=k
	event.pressed=true
	app._input(event)

func shot(name:String):
	if DisplayServer.get_name()=="headless":return
	var output=OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(output)
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	var img=root.get_texture().get_image()
	check(img.save_jpg(output+"/"+name+".jpg",.945)==OK,"write image")
	images+=1

func _initialize():call_deferred("run")

func run():
	app=App.new()
	root.add_child(app)
	app.set_process(false)
	app.set_process_input(false)
	await shot("A-title")
	app.settings.auto=false
	app.settings.level=84
	var initial=app.settings.duplicate()
	var records=app.bests.duplicate()
	key(KEY_P)
	var saved=[]
	for k in 2:
		var seen=[]
		check(app.state=="demo" and app.mode==k and app.game.automatic,"new example")
		key(KEY_M)
		check(app.game.automatic,"mute preserves automatic movement")
		key(KEY_M)
		if k==1:await shot("C-doubles")
		for n in Pilot.DEMO_TICKS[k]:
			if n==420:
				var tick=app.game.clock
				var before=app.stage.snapshot()
				key(KEY_SPACE)
				app._process(.1)
				check(app.demo_pause and app.game.clock==tick,"time held")
				key(KEY_R)
				key(KEY_I)
				check(app.state=="review" and app.hud.frame.last.player==0,"interactive rewind")
				key(KEY_R)
				check(app.state=="demo" and app.demo_pause and app.stage.snapshot()==before,"back to exact pose")
				key(KEY_SPACE)
			if n==458 and k==0:key(KEY_V)
			app._demo_step()
			var f=app.frame
			if f.last and absf(f.clock-f.last.at)<.0001:seen.append(n+1)
			if n%2==1:app.display()
			if n+1==EXPECT[0][2] and k==0:
				check(app.hud.demo_hidden,"unobstructed view")
				await shot("B-contact")
				key(KEY_V)
			if n+1==EXPECT[1][4] and k==1:await shot("D-partner")
		check(seen==EXPECT[k],"timing of every stroke "+str(seen))
		saved.append(seen.size())
	check(app.mode==0 and app.demo_tick==0,"repeat from serve")
	check(initial==app.settings and records==app.bests,"no score or settings writes")
	for t in [[0,1],[0,265],[0,476],[0,1103],[0,2175],[1,395],[1,536],[1,1545],[1,1651]]:
		key(KEY_1+t[0])
		for n in t[1]:app._demo_step()
		app.display()
		var game=app.game
		var old_pos=app.stage.shuttle.position
		var old_time=game.clock
		key(KEY_ENTER)
		check(app.game==game and app.stage.shuttle.position==old_pos and game.clock==old_time,"no reset")
		if t[1]==476:await shot("E-pending")
		for wait in 450:
			if app.state=="live":break
			app._demo_step()
		app.display()
		check(app.state=="live" and app.demo==null and not app.game.automatic and app.game==game,"handover "+str(t))
		check(game.level==84 and not game.held and game.stats.shots==0 and game.contact_log.is_empty(),"clean controls")
		check(game.phase=="point" or (game.receiver==1 and game.clock-game.since<=.180001),"time to react")
		if t[1]==476:await shot("F-live")
		if game.phase=="play":
			var before_id=game.leg_id
			var contact_tick=-1
			for n in 350:
				if game.phase!="play" or game.leg_id!=before_id:break
				if game.clock-game.since<.125-.00001:
					for cpu in game.teams[1]:
						check(cpu.plan.is_empty() and game._guide(cpu).is_empty(),"no exhibition target during delay")
				app._step()
				if game.receiver==0:
					contact_tick=n
					break
			print("Takeover ",t," next return tick=",contact_tick," phase=",game.phase)
			check(contact_tick>=0 and game.phase=="play" and game.leg_id==before_id+1 and
				app.frame.last.team==1 and not game.held,"opponent returns the same shuttle after handover")
		key(KEY_ESCAPE)
		app.do("home")
		key(KEY_P)
	key(KEY_ESCAPE)
	check(app.state=="home" and app.settings==initial and app.bests==records,"return to lobby")
	app.settings.minimal=true
	app.do("opt_hints0")
	check(not app.settings.minimal and app.settings.hints,"enabling hint restores hidden overlay")
	print("Showcase · contacts ",saved," · 9 takeovers · ",checks," checks · ",images," images · ",failures," failures")
	quit(int(failures>0))
