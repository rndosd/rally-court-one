extends SceneTree
## Headless script-only probe. A stand-in window receives display flags.
## These timings exclude the DOM bridge, WebGL, frame pacing and input.
## Pass -- --studio. For A/B, pass the same absolute -s path to both projects.
const App=preload("res://main.gd")
const Display=preload("res://web/display.gd")
const Phone=preload("res://web/handset.gd")
const FRAMES=600

func _initialize():call_deferred("run")

func run():
	if not OS.get_cmdline_user_args().has("--studio"):
		printerr("Pass -- --studio to keep the run separate from saved games")
		quit(1)
		return
	var app=App.new()
	root.add_child(app)
	app.set_process(false)
	var was_idle:=OS.low_processor_usage_mode
	app._browser={"courtScale":1.,"courtAA":false,"courtPanel":null,"courtPage":"home","courtSurfaceTier":null}
	app._adaptive=Display.new()
	app._phone=Phone.new()
	var measured:bool=app._adaptive.has_method("configure")
	if measured:app._adaptive.configure(2048*946,true)
	else:app._adaptive.wide_touch=true
	for i in 16:app._process(1./60.)
	var prev:float=app.frame.clock
	var updates:=0
	var start:=Time.get_ticks_usec()
	for i in FRAMES:
		app._process(1./60.)
		if app.frame.clock!=prev:updates+=1
		prev=app.frame.clock
	var duration:=Time.get_ticks_usec()-start
	print("Web lobby script only ",JSON.stringify({"loops":FRAMES,"scene_updates":updates,
		"elapsed_us":duration,"idle":OS.low_processor_usage_mode}))
	var ok:=not measured or (OS.low_processor_usage_mode and updates==0)
	app.start(0,637)
	app._process(1./60.)
	ok=ok and not OS.low_processor_usage_mode and app.frame.clock>0.
	app.do("pause")
	app._process(1./60.)
	ok=ok and (not measured or OS.low_processor_usage_mode)
	app.do("resume")
	app._process(1./60.)
	ok=ok and not OS.low_processor_usage_mode
	OS.low_processor_usage_mode=was_idle
	app._browser=null
	app.free()
	if not ok:printerr("FAIL web lobby draw / resume")
	quit(0 if ok else 1)
