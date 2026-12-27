extends SceneTree
## Real touch events, unmodified feeds and fixed simulation ticks. Never set
## the contact height, direction of launch or landing in a gesture test.
const Round=preload("res://play/round.gd")
const Controls=preload("res://web/controls.gd")
const Display=preload("res://web/display.gd")
const POS=Vector2(1425,780)
var frame:Dictionary
var game:Round
var state="live"
var hud={"vertical_edge":0.,"edge":0.,"touch_assist":true}
var controls=Controls.new()
var checks=0
var failures=0

func check(ok:bool,what:String):
	checks+=1
	if not ok:
		failures+=1
		printerr("FAIL ",what)

func tick():
	controls.step(self)
	game.tick()
	frame=game.frame()

func feed(route:int):
	controls.clear()
	game=Round.new({"practice":true,"index":route,"seed":637,"level":36})
	frame=game.frame()
	for i in 580:
		tick()
		if frame.phase=="play" and frame.cue and frame.clock-frame.since>=.16:break

func finger(pos:Vector2,pressed:bool):
	var e=InputEventScreenTouch.new()
	e.position=pos
	e.pressed=pressed
	controls.handle(self,e)

func swing(route:int,dy:float,n:int,extra:=0,dx:=0.)->Dictionary:
	feed(route)
	for i in extra:tick()
	finger(POS,true)
	var drag=InputEventScreenDrag.new()
	drag.position=POS+Vector2(dx,dy)
	controls.handle(self,drag)
	for i in n:tick()
	var label=frame.eye.intent
	var level=frame.eye.charge
	finger(drag.position,false)
	var message="route %d y %d hold %d"%[route,dy,n]
	check(controls.pending,message+" queued")
	check(not label.is_empty(),message+" no hint")
	for i in 460:
		tick()
		if frame.eye.held:
			check(is_equal_approx(level,frame.eye.charge),message+" power changed after finger up")
		if game.coaching:break
	check(not game.coaching.is_empty(),message+" missed")
	if game.coaching.is_empty():return {}
	var card=game.coaching.duplicate()
	card.label=game.note
	card.end=game.leg.path.end.p
	card.call=game.leg.path.result
	card.tip=game.leg.path.from
	card.launch=game.leg.path.velocity
	check(is_equal_approx(level,card.power),message+" displayed charge differs at contact")
	check(label==card.label,message+" cue "+label+" hit "+card.label)
	print(message," ",label," -> ",card.label," y=%.2f charge=%.2f "%[card.height,card.power],card.call," ",card.end)
	return card

func manual_grip(route:int,correct:bool):
	feed(route)
	hud.touch_assist=false
	for i in 240:
		if frame.cue.press<.215:break
		tick()
	var natural:int=frame.cue.side
	var grip=natural if correct else -natural
	var pos=Vector2(800.+grip*200.,780.)
	finger(pos,true)
	var drag=InputEventScreenDrag.new()
	drag.position=Vector2(800.-grip*200.,780.)
	controls.handle(self,drag)
	while frame.cue and frame.cue.press>.005:tick()
	check(game.held and game.side==grip,"cross-body drag changed grip")
	finger(drag.position,false)
	for i in 380:
		tick()
		if game.coaching or game.phase=="point":break
	if correct:
		check(game.coaching and game.coaching.side==natural and game.coaching.aim*grip<-.6,"manual grip or course")
		print("MANUAL ",game.coaching.get("side",0)," route ",route," opposite side aim ",game.coaching.get("aim",0))
	else:
		check(not game.coaching.get("ok",false) and game.card.why=="side","wrong grip accepted on wide ball")
	hud.touch_assist=true

func duration():
	# Input delivery and HUD updates at different frame rates must leave
	# the same charge when the real press has the same duration.
	var results=[]
	for hz in [30,60,120]:
		feed(1)
		finger(POS,true)
		for i in 120/hz*roundi(.2*hz):
			if i%(120/hz)==0:game.measure_finger(float(i)/120.)
			tick()
		game.measure_finger(.2)
		finger(POS,false)
		for i in 320:
			tick()
			if game.coaching:break
		results.append([game.coaching.get("style",""),game.coaching.get("power",-1),game.leg.path.velocity])
	check(results[0]==results[1] and results[0]==results[2] and results[0][0]=="drive","render cadence changed touch power")

func sample_display():
	var d=Display.new()
	d.wide_touch=true
	for t in [0,240000,257000,350000]:check(not d._startup(t,false),"isolated first-frame stalls")
	d.resized()
	check(not d._startup(1000000,false),"resized display clock")
	check(not d._startup(1070000,false) and d._startup(1290000,false) and d.tier==3,"moderate start")
	d=Display.new()
	d.wide_touch=true
	for t in [0,200000]:check(not d._startup(t,false),"wait for consecutive misses")
	check(d._startup(400000,false) and d.tier==5,"very slow start")
	d=Display.new()
	d.wide_touch=true
	for t in [0,200000,400000]:check(not d._startup(t,true),"start during rally")
	d=Display.new()
	for i in 180:check(not d.update(.04,true),"3D buffer changed during shuttle flight")
	check(d.pending and d.update(.04,false),"allocation at break")
	d=Display.new()
	d.can_boost=true
	for i in 140:d.sample(1./60.)
	for dt in [2.,.06,.21,.05]:d.sample(dt)
	check(d.tier==0 and not d.boosted,"isolated shader stall")
	for i in 170:d.sample(1./27.)
	check(d.tier>0,"sustained slow frames")
	var low=d.tier
	for i in 180:d.sample(1./60.)
	check(d.tier==low,"avoid quality flicker")
	for i in 2600:d.sample(1./60.)
	check(d.tier==0 and d.boosted,"recover and add antialiasing")
	for i in 1000:d.sample(1./20.)
	check(d.tier==Display.SCALES.size()-1 and not d.boosted,"bounded slowest tier")

func _initialize():
	var high=-1
	var low=-1
	var near=-1
	for route in 10:
		feed(route)
		if not frame.cue:continue
		print("FEED ",route," ",game.feed_kind," cue=%.3f z=%.3f t=%.3f"%[frame.cue.height,frame.cue.z,frame.cue.press])
		if frame.cue.press<.43:continue
		if frame.cue.height>=1.7:
			if high<0:high=route
		elif absf(frame.cue.z)<2.23:
			if near<0:near=route
		elif low<0:low=route
	check(high>=0 and low>=0,"two heights")
	for route in [low,high]:
		if route<0:continue
		var rising="하이 클리어" if route==high else "언더 클리어"
		var light="하이 클리어" if route==high else "살짝 넘기기"
		var expected=[[light,rising],["블록","드라이브"],["드롭","스매시"]] if route==high else [[light,rising],["블록","드라이브"],["짧게","짧게"]]
		for i in 3:
			var y=(i-1)*80.
			var tap=swing(route,y,9)
			var strong=swing(route,y,34)
			if not tap or not strong:continue
			check(tap.label==expected[i][0] and strong.label==expected[i][1],"technique "+str(expected[i]))
			if i<=1:
				check(strong.end.z>tap.end.z+.35,"strong shot deeper")
				check(strong.speed>tap.speed,"strong shot faster")
	if near>=0:
		var net=swing(near,80.,9)
		if net:check(net.label=="헤어핀","short by tape")
	if high>=0:
		var early=swing(high,80.,9)
		var later=swing(high,80.,9,11)
		if early and later:
			check(early.power==later.power and early.launch==later.launch,"queue length affects drop")
		var left=swing(high,-80.,24,0,-128.)
		var right=swing(high,-80.,24,0,128.)
		if left and right:check(left.end.x<-1. and right.end.x>1.,"diagonal course")
	manual_grip(0,true)
	manual_grip(4,true)
	manual_grip(0,false)
	duration()
	sample_display()
	print("touch intents checks=",checks," failures=",failures)
	quit(1 if failures else 0)
