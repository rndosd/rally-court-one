extends SceneTree
## -- --studio [--gif] /absolute/empty/output
## Generate the input once, then replay it through the actual mouse handlers.
const App=preload("res://main.gd")
const Pilot=preload("feint.gd")
const SEED=637
const LEVEL=52
const FPS=10
var app:App
var output:String
var trace:Array=[]
var contacts:Array=[]
var toggle_at:=-1
var launch:Array=[]
var records:=[]
var sequence:="ffconcat version 1.0\n"
var saved:=0

func _initialize():
	call_deferred("run")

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

func key(code):
	var e=InputEventKey.new()
	e.keycode=code
	e.pressed=true
	app._input(e)

func prepare(args:PackedStringArray)->bool:
	if args.size()<2 or not args.has("--studio") or DisplayServer.get_name()=="headless":
		return false
	var path=args[-1]
	if not path.is_absolute_path() or path.contains("://"):return false
	output=path.simplify_path()
	if DirAccess.make_dir_recursive_absolute(output)!=OK:return false
	var folder=DirAccess.open(output)
	if folder==null:return false
	folder.include_hidden=true
	return folder.get_files().is_empty() and folder.get_directories().is_empty()

func plan()->bool:
	var driver=App.Round.new({"level":LEVEL,"seed":SEED})
	driver.live_match=true
	driver.reading=true
	var pilot=Pilot.new(1,SEED)
	pilot.flip=4
	for k in 5000:
		pilot.tick(driver)
		driver.tick()
		var step=driver.step_result
		if not step or step.at!=driver.clock:continue
		contacts.append(k)
		if contacts.size()<4:
			if step.lane<=.15:return false
			continue
		trace=pilot.trace
		for cmd in trace:
			if cmd[1]=="down":toggle_at=cmd[0]
		return toggle_at>contacts[2] and step.lane<-.15 and step.verdict=="wrong"
	return false

func save(title:String,seconds:float)->bool:
	await process_frame
	await RenderingServer.frame_post_draw
	var path=output.path_join(title+".jpg")
	if FileAccess.file_exists(path):return false
	if root.get_texture().get_image().save_jpg(path,.95)!=OK:return false
	sequence+="file %s.jpg\nduration %.2f\n"%[title,seconds]
	saved+=1
	return true

func capture(enabled:bool)->bool:
	app.settings.reading=true
	app.start(0,SEED)
	var cursor=0
	var count=0
	var at:int=contacts.back()
	var prefix="" if enabled else "off-"
	var shots=[]
	for k in range(at+360):
		if k==toggle_at:
			# Identical history through three honest returns. Use the same
			# pause/settings/resume path before the fourth button press.
			key(KEY_ESCAPE)
			app.do("settings")
			app.do("opt_reading0" if enabled else "opt_reading1")
			key(KEY_ENTER)
			key(KEY_ENTER)
			if app.state!="live" or app.game.reading!=enabled:return false
		while cursor<trace.size() and trace[cursor][0]==k:
			send(trace[cursor])
			cursor+=1
		app._step()
		var step:Dictionary=app.frame.eye.step
		var impact=step and step.at==app.frame.clock
		if impact:
			if count>=4 or k!=contacts[count]:return false
			var velocity:Vector3=app.frame.ball.v
			if enabled:launch.append(velocity)
			elif launch[count]!=velocity:return false
			shots.append({"tick":k,"lane":step.lane,"height":step.height,"verdict":step.verdict,
				"velocity":[velocity.x,velocity.y,velocity.z]})
			count+=1
		# Show all three setups, then an event-relative slow-motion window.
		var slow=k>=at-65 and k<=at+85 and (k-at)%5==0
		if (enabled and (impact or slow)) or (not enabled and k==at):
			app.display()
			var seconds=.7 if k<at-65 else (.4 if impact else 1./FPS)
			if not await save("%04d"%k if enabled else "off-live",seconds):return false
		else:app.pickup=[]
		if count==4 and step.ended_at>=0.:break
	if count!=4 or cursor!=trace.size():return false
	key(KEY_R)
	if app.state!="review":return false
	var r=app.transport
	if not r.step or r.step.at!=app.game.step_result.at or r.step.ended_at<0.:return false
	if r.report.shown!=1 or r.report.reverse!=r.up or r.step.lane>=-.15:return false
	if enabled:
		if r.step.verdict!="wrong" or not (r.onset>=0 and r.onset<r.anchor \
				and r.anchor<r.report.brake_at and r.report.brake_at<r.report.recovered_at):return false
	elif r.step.verdict!="off" or r.step.dx!=0. or r.onset>=0:return false
	var marks=[[KEY_O,"onset",r.onset],[KEY_I,"contact",r.anchor],
		[KEY_B,"brake",r.report.brake_at],[KEY_U,"turn",r.report.recovered_at]]
	for mark in marks:
		if not enabled and mark[0]!=KEY_I:continue
		key(mark[0])
		if r.cursor!=mark[2] or app.hud.frame.clock!=r.list[mark[2]].f.clock:return false
		if not await save(prefix+mark[1],1.2):return false
	print("Fourth return ",prefix,r.step)
	records.append({"reading_at_fourth":enabled,"shots":shots,"fourth":r.step})
	key(KEY_R)
	return app.state=="live"

func write_file(name:String,contents:String)->bool:
	var file=FileAccess.open(output.path_join(name),FileAccess.WRITE)
	if not file:return false
	file.store_string(contents)
	file.close()
	return true

func encode()->bool:
	var filters="fps=10,scale=960:-2:flags=lanczos,split[a][b];[a]palettegen[p];[b][p]paletteuse=dither=bayer:bayer_scale=3:diff_mode=rectangle"
	var log=[]
	var status=OS.execute("ffmpeg",["-nostdin","-n","-v","error","-f","concat","-safe","1",
		"-i",output.path_join("frames.ffconcat"),"-vf",filters,"-loop","0",output.path_join("first-step.gif")],log,true)
	if status!=0:printerr("FFmpeg ",status," ",log)
	return status==0

func run():
	var args=OS.get_cmdline_user_args()
	if not prepare(args):
		printerr("A display and a new or empty absolute folder are required. -- --studio [--gif] /absolute/output")
		quit(1)
		return
	if not plan():
		printerr("Could not produce three right returns and a fourth left reversal")
		quit(1)
		return
	app=App.new()
	root.add_child(app)
	app.set_process(false)
	app.settings.level=LEVEL
	app.settings.hints=false
	for enabled in [true,false]:
		if not await capture(enabled):
			printerr("Capture or verification failed. Reading ",enabled," tick ",app.game._real*120.)
			quit(1)
			return
	var data={"seed":SEED,"level":LEVEL,"toggle_tick":toggle_at,"commands":trace,"runs":records}
	if not write_file("comparison.json",JSON.stringify(data,"\t")) or \
			not write_file("frames.ffconcat",sequence+"file off-contact.jpg\n"):
		quit(1)
		return
	if args.has("--gif") and not encode():
		quit(1)
		return
	print("Capture verified ",contacts," · ",saved," stills · ",output)
	quit()
