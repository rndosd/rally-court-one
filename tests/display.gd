extends SceneTree
## Replay elapsed wall times, independent of rendering or simulated game speed.
const Display=preload("res://web/display.gd")
var checks:=0
var failures:=0

func check(ok:bool,what:String):
	checks+=1
	if not ok:
		failures+=1
		printerr("FAIL ",what)

func boot():
	var d:=Display.new()
	d.configure(2048*946,true)
	check(d.tier==3,"bounded landscape start")
	for t in [0,16667,33334,50001]:
		check(not d.measure(false,t),"warm-up probe")
	check(d.measure(false,66668) and d.tier==0,"restore full width with headroom")
	d=Display.new()
	d.configure(1170*842,true)
	check(d.tier==0,"portrait starts at native resolution")
	for t in [0,210000,226667,470000]:
		check(not d.measure(false,t),"isolated compilation stall")
	d.restart_clock()
	check(not d.measure(false,50000000),"discard hidden time")
	check(not d.measure(false,50200000) and d.measure(false,50400000),"sustained frame pressure")
	check(d.tier==4,"portrait retains at least 360k samples")
	d.configure(844*390,true)
	check(d.tier==2 and not d.pending,"bound reduction on small screens")
	d=Display.new()
	d.configure(1920*1080,false)
	check(d.tier==0 and not d.measure(false,0) and d.startup_left==0,"desktop keeps full start")

func first_touch():
	var native:=2048*946
	for usec in [8333,16667,33333,66667,210000]:
		var d:=Display.new()
		d.start_small()
		d.configure(928*429,true,native)
		check(d.tier==0 and d.surface==2,"provisional single pass")
		check(not d.measure(false,0) and not d.measure(false,333333),"one shader stall")
		d.restart_clock()
		for i in range(12):
			check(not d.measure(true,350000+i*16667),"no resize in first stroke")
		var elapsed:=0
		var changed:=false
		for i in range(10):
			if d.measure(false,600000+i*usec):
				elapsed=i
				changed=true
				break
		var expected:=0 if usec<=16667 else (1 if usec==33333 else 2)
		check(changed and d.surface==expected and d.startup_left==0,"startup pressure %d"%usec)
		if expected==0:check(elapsed==4 and d.tier==0,"restore on four fast frames")
		d.configure([native,1536*710,928*429][expected],true,native)
		check(d.surface==expected and d.startup_left==0,"no repeated probe")
		if expected==1:check(d.tier==2,"intermediate court budget")

func pressure():
	var d:=Display.new()
	d.configure(1920*1080,true)
	var now:=0
	for i in 230:
		now+=42000
		check(not d.measure(true,now),"do not allocate in flight")
	check(d.pending,"measured load requests a change")
	d.restart_clock()
	check(not d.measure(true,now+30000000),"pause did not flush queued change")
	check(d.measure(false,now+30016000) and not d.pending,"allocate at break")
	var prior:=d.tier
	for i in 155:
		check(not d.measure(false,now+30032000+i*16667),"cooldown after a change")
	check(d.tier==prior,"no flicker")
	for i in 2400:
		d.measure(false,now+33000000+i*16667)
	check(d.tier==0 and not d.boosted,"recover full quality within budget")
	d.configure(1280*720,true)
	for i in 500:d.sample(1./60.)
	check(d.tier==0 and d.boosted,"extra headroom enables AA")
	d.configure(2048*946,true)
	check(not d.boosted,"rotation invalidates AA budget")

func backing():
	# Same 844x390 CSS court. The two thumbs stay in CSS coordinates.
	var native:=2048*946
	var d:=Display.new()
	d.configure(native,true,native)
	d.measure(false,0)
	check(not d.measure(false,210000) and d.surface==0,"one stall leaves canvas alone")
	check(d.measure(false,420000) and d.surface==2,"two severe stalls reduce backing")
	d.configure(928*429,true,native)
	check(d.tier==0 and d.startup_left==0,"one pass at the lowest backing without reprobe")
	var now:=420000
	for i in 4200:
		now+=16667
		if d.measure(false,now):
			var pixels:int=[native,1536*710,928*429][d.surface]
			var restored:=d.surface==1 and d._last_tier<2
			d.configure(pixels,true,native)
			if restored:check(d.tier==2,"cap the first 3D frame after enlarging the backing")
	check(d.surface==0 and d.tier==0 and not d.boosted,"return to full 3D and native UI")
	d.configure(844*390,true)
	for i in 60:d.measure(false,now+200000*(i+1))
	check(d.tier==2 and d.surface==0,"small touch screens keep all UI pixels")
	d=Display.new()
	d.configure(native,true)
	for i in 3:d.measure(false,i*107000)
	check(d.surface==1 and d.tier==5,"moderate sustained stalls choose the middle budget")
	d.configure(1536*710,true,native)
	for i in 65:
		check(not d.measure(true,300000+i*120000),"hold pending resize until a safe break")
	check(d.pending and d.measure(false,8300000) and d.surface==2,"flush extreme load at a break")
	d.configure(960*540,true,native)
	check(d.tier==1,"retain minimum samples on a larger CSS viewport")
	d.configure(928*429,true,native)
	check(d.tier==0,"do not downscale a small backing twice")
	d=Display.new()
	d.configure(native,false)
	for i in 80:d.measure(false,i*230000)
	check(d.tier==5 and d.surface==0,"keep the desktop canvas")

func strokes():
	var f={"phase":"serve","clock":1.,"serveTime":61.,"eye":{"pending":true,"held":false,"serving":true}}
	check(not Display.in_stroke(f),"before input")
	check(Display.in_stroke(f,{"held":true,"service_pending":true}),"press since last draw")
	check(Display.in_stroke(f,{"held":false,"service_pending":false}),"release since last draw")
	f.eye.held=true
	check(Display.in_stroke(f),"service preparation")
	f.eye.held=false
	f.eye.pending=false
	check(Display.in_stroke(f),"service after release")
	f.eye.serving=false
	f.serveTime=1.45
	check(Display.in_stroke(f),"opponent winds up")
	f.phase="play"
	check(Display.in_stroke(f),"rally")
	f.phase="point"
	check(not Display.in_stroke(f),"safe break")

func idle():
	var before:=OS.low_processor_usage_mode
	var d:=Display.new()
	d.startup_left=0
	var app={"game":null,"state":"home","demo_pause":false,"transport":{"playing":false},"frame":{"phase":"play"}}
	for test in [["home",true],["live",false],["pause",true],["guide",true],["demo",false],["review",true]]:
		app.state=test[0]
		d.process(app)
		check(OS.low_processor_usage_mode==test[1],str(test[0])+" idle")
	app.transport.playing=true
	d.process(app)
	check(not OS.low_processor_usage_mode,"review playback resumes rendering")
	app.state="demo"
	app.demo_pause=true
	d.process(app)
	check(OS.low_processor_usage_mode,"paused demo")
	d.refresh()
	for i in 3:
		d.process(app)
		check(not OS.low_processor_usage_mode,"present the restored landscape frame")
	d.process(app)
	check(OS.low_processor_usage_mode,"stop redrawing after restoration")
	OS.low_processor_usage_mode=before

func _initialize():
	boot()
	first_touch()
	pressure()
	backing()
	strokes()
	idle()
	print("Display checks=",checks," failures=",failures)
	quit(1 if failures else 0)
