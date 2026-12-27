extends SceneTree
## godot --headless --single-threaded-scene --path pc -s ../tests/targets.gd
## Fixed 120 Hz pilot inputs. No hardware or human response times are measured.
const Round = preload("res://play/round.gd")
const Pilot = preload("res://play/pilot.gd")
const SEED := 637
const LEVEL := 46
const EPS := .0001 # 0.1 mm, safely beyond the single-precision line tolerance
var checks := 0
var failures := 0


# Use the actual menu, review buffer and key handlers without a disk profile.
class Court extends "res://main.gd":
	func _read(): pass
	func _save(): pass


class CappedPilot extends Pilot:
	var cap := 5
	func command(g,name:String,value):
		# Stop aiming at the selected lane once the quota is reached.
		if name=="drag" and g.placements>=cap:
			value = Vector2(-value.x,value.y)
		super(g,name,value)


func check(ok: bool, detail: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		if failures<15: printerr("TARGET FAIL · ",detail)


func boundaries() -> void:
	check(is_equal_approx(Round.TARGET_WIDTH,.75),"75 cm width")
	for side in [-1,1]:
		for pair in [[1.84-EPS,false],[1.84,true],[1.84+EPS,true],
				[2.59-EPS,true],[2.59,true],[2.59+EPS,false]]:
			var at := Vector3(side*pair[0],.014,3.3)
			check(Round.inside_lane(at,side)==pair[1],"lateral edge "+str(at))
			check(not Round.inside_lane(at,-side),"opposite edge "+str(at))
		for pair in [[-EPS,false],[.0,false],[EPS,true],[6.70-EPS,true],[6.70,true],[6.70+EPS,false]]:
			var at := Vector3(side*2.1,.014,pair[0])
			check(Round.inside_lane(at,side)==pair[1],"depth edge "+str(at))
	check(not Round.inside_lane(Vector3(2.1,.014,4.),0),"no target")
	# Unit fixtures isolate a line call from geometry. Even a nominal spot
	# inside the strip must not earn a placement after a fault. Full rallies
	# below use only public input commands and the real flight solver.
	for call in ["in","net","out","short"]:
		var g := Round.new({"practice":true,"targeting":true,"adaptive":false})
		g.hitter = 0
		g.striker = 0
		g.receiver = 1
		g.last = {"kind":"drive"}
		g.leg = {"path":{"result":call,"end":{"p":Vector3(-2.2,.014,3.2)}}}
		g.coaching = {"ok":call=="in","accuracy":.96}
		g._point()
		check(g.card.placed==(call=="in") and g.placements==int(call=="in"),"line call "+call)


# A second game receives the exact button and drag tape. It never computes
# its own aim from the target, which would confound the flight comparison.
func send_tape(command: Array, g: Round, mirror: bool) -> void:
	var value=command[2]
	match command[1]:
		"down": g.press(value)
		"up": g.release(value)
		"drag": g.drag(Vector2(-value.x,value.y) if mirror else value)
		"move": g.steer(value)
		"jump": g.hop()
		_: check(false,"unhandled pilot command")


func same_leg(a:Round,b:Round) -> bool:
	return not b.leg.is_empty() and a.leg_id==b.leg_id and a.leg.kind==b.leg.kind and a.leg.rate==b.leg.rate \
		and a.leg.path.pos==b.leg.path.pos and a.leg.path.vel==b.leg.path.vel \
		and a.leg.path.end==b.leg.path.end and a.leg.path.result==b.leg.path.result


func threshold(cap:int) -> void:
	var g := Round.new({"practice":true,"adaptive":false,"targeting":true,"seed":SEED,"level":LEVEL})
	var pilot := CappedPilot.new(4)
	pilot.cap=cap
	for tick in range(120*85):
		if g.is_over():break
		pilot.tick(g)
		g.tick()
	check(g.is_over() and g.placements==cap and g.successes>cap,"stopped at "+str(cap)+" placements")
	check(g.winner()==int(cap<5),"win requires five placements")


# The second feed must have the trajectory of its new fixed level. A HUD
# value that changes while keeping the previous speed must fail this check.
func adjusted_second(result:Dictionary) -> void:
	if result.feeds.size()<2 or result.cards.is_empty():
		check(false,"missing adaptive comparison")
		return
	var level: int = result.cards[0].after
	var g := Round.new({"practice":true,"adaptive":false,"targeting":false,"seed":SEED,"level":level})
	for tick in range(120*12):
		g.tick()
		if g.phase=="play" and g.tries==1:
			check([g.leg.kind,g.leg.rate,g.leg.path.pos]==result.feeds[1],"adapted feed at level "+str(level))
			return
	check(false,"fixed level comparison did not launch")


func practice(strategy:int, adaptive:bool, compare_tape:bool=false) -> Dictionary:
	var opts := {"practice":true,"auto":true,"level":LEVEL,"seed":SEED,"adaptive":adaptive,"targeting":true}
	var g := Round.new(opts)
	var pilot := Pilot.new(strategy)
	var mirror := Round.new(opts) if compare_tape else null
	opts.targeting = false
	var regular := Round.new(opts) if compare_tape else null
	var shots := 0
	var feeds := []
	var marks := 0
	var returns := 0
	var lanes := 0
	var won := 0
	var next_level := LEVEL
	var cards := []
	var label := "pilot %d adaptive %s "%[strategy,adaptive]
	for tick in range(120*85):
		if g.is_over(): break
		var leg := g.leg_id
		var count := g.tries
		var cursor: int = pilot.trace.size()
		pilot.tick(g)
		if compare_tape:
			for i in range(cursor,pilot.trace.size()):
				send_tape(pilot.trace[i],regular,false)
				send_tape(pilot.trace[i],mirror,true)
			regular.tick()
			mirror.tick()
		g.tick()
		if g.leg_id!=leg:
			shots+=1
			if compare_tape:
				check(same_leg(g,regular),"all trajectory samples unchanged at shot "+str(shots))
			if g.striker==1:
				var side := -1 if count%2==0 else 1
				var eye: Dictionary = g.frame().eye
				check(g.target_side==side and eye.target==side,label+"alternating target")
				check(g.level==next_level and eye.level==next_level,label+"level at launch")
				feeds.append([g.leg.kind,g.leg.rate,g.leg.path.pos])
		if g.tries==count: continue
		var side := -1 if count%2==0 else 1
		var p: Vector3 = g.leg.path.end.p
		var valid:bool = g.striker==0 and g.leg.path.result=="in"
		var aimed:bool = valid and side*p.x>=1.84 and side*p.x<=2.59 and p.z>0. and p.z<=6.70
		if valid:
			won+=1
			returns |= 1<<count
		if aimed:
			lanes+=1
			marks |= 1<<count
		var card := g.card
		var eye: Dictionary = g.frame().eye
		check(card.ok==valid and card.placed==aimed and card.target==side,label+"joint placement result")
		check(card.landing==p and card.incoming==g.feed_kind and eye.card==card,label+"result card")
		check(g.score[0]==won and eye.wins==won and g.successes==won and eye.won_mask==returns,label+"legal returns")
		check(g.placements==lanes and eye.placed==lanes and g.landed_mask==marks and eye.placed_mask==marks,
			label+"placement count and bits")
		check((marks & returns)==marks and g.won_mask==returns,label+"placements require legal returns")
		if compare_tape:
			check(regular.successes==won and regular.won_mask==returns and regular.placements==0 \
				and regular.target_side==0 and regular.landed_mask==0,label+"ordinary score")
		check(card.level==next_level,label+"level before adjustment")
		if adaptive:
			var change := (5 if card.accuracy>.851 else 2) if aimed else -6
			next_level = clampi(next_level+change,0,100)
		check(card.after==next_level and g.level==next_level,label+"next adjustment")
		cards.append(card.duplicate(true))
	check(g.is_over() and g.tries==10 and feeds.size()==10,label+"complete")
	check(g.contact_log==cards and g.frame().eye.summary==cards,label+"full result history")
	check(g.winner()==(0 if lanes>=5 else 1),label+"placement winner")
	if compare_tape:
		check(regular.is_over() and regular.history==g.history and regular.score==g.score,"identical fixed-level events")
		check(regular.winner()==(0 if won>=5 else 1),"ordinary winner")
		check(mirror.is_over() and mirror.successes>0 and mirror.placements==0,"only reversing drag x")
	return {"hits":lanes,"returns":won,"feeds":feeds,"level":next_level,"cards":cards,"shots":shots}


func match_controls(size:int) -> void:
	var opts := {"size":size,"practice":false,"targeting":true,"seed":SEED,"level":LEVEL,"limit":1}
	var g := Round.new(opts)
	opts.targeting = false
	var regular := Round.new(opts)
	var pilot := Pilot.new(1)
	var shots := 0
	for tick in range(120*36):
		if g.is_over():break
		var cursor: int = pilot.trace.size()
		var leg := g.leg_id
		pilot.tick(g)
		for i in range(cursor,pilot.trace.size()):send_tape(pilot.trace[i],regular,false)
		g.tick()
		regular.tick()
		if g.leg_id!=leg:
			shots+=1
			check(same_leg(g,regular),"match identical shot "+str(shots))
	check(shots>=2 and not g.targeting and g.target_side==0 and g.placements==0,"singles/doubles no target")
	check(g.frame()==regular.frame() and g.history==regular.history,"singles/doubles identical game")


func key(app:Court, code:int) -> void:
	var event := InputEventKey.new()
	event.keycode=code
	event.physical_keycode=code
	event.pressed=true
	app._input(event)


func review() -> void:
	var app := Court.new()
	root.add_child(app)
	app.set_process(false)
	app.set_process_input(false)
	app._dummy=true
	app.ears.set_capture(true)
	app.settings.adaptive=false
	key(app,KEY_T)
	check(app.mode==2 and app.settings.targeting,"T enters the challenge")
	key(app,KEY_ENTER)
	var pilot := Pilot.new(4)
	pilot.miss_index=4
	for tick in range(120*85):
		if app.game.is_over():break
		pilot.tick(app.game)
		app._step()
	app.display()
	app._finish()
	var cards: Array = app.game.contact_log.duplicate(true)
	var clock: float = app.game.clock
	check(app.state=="score" and app.drills.size()==10 and cards.size()==10,"ten review cards")
	check(app.bests.placement==app.game.placements and app.bests.top==-1,"challenge record separate")
	for i in mini(cards.size(),10):
		key(app,KEY_0+(i+1)%10)
		check(app.state=="review" and app.transport.get("trial",-1)==i,"review number "+str(i+1))
		if app.state!="review":continue
		key(app,KEY_I)
		var card: Dictionary = cards[i]
		var paint = app.stage.park.court_paint
		check(app.transport.result==card and app.hud.replay_info.result==card,"review placement and landing")
		check(app.hud.frame.eye.tries==i and app.hud.frame.eye.target==card.target,"review feed matches shot")
		check(paint.get_shader_parameter("target_side")==float(card.target) \
			and paint.get_shader_parameter("target_width")==.75,"review court stripe")
		check(app.transport.made==(card.style!="miss"),"review contact or miss")
		key(app,KEY_R)
	check(app.state=="score" and app.game.clock==clock and app.game.contact_log==cards,"review never rewrites results")
	key(app,KEY_ESCAPE)
	key(app,KEY_T)
	key(app,KEY_ENTER)
	check(not app.game.targeting and app.game.target_side==0 and app.drills.is_empty(),"T returns to regular practice")
	check(app.stage.park.court_paint.get_shader_parameter("target_side")==0.,"target paint removed")
	app.free()


func _initialize() -> void: call_deferred("run")


func run() -> void:
	boundaries()
	var direct := practice(4,false,true)
	var reverse := practice(3,false)
	var adaptive := practice(4,true)
	var off := practice(3,true)
	check(direct.feeds==reverse.feeds,"same ten incoming paths")
	check(direct.hits>=5 and reverse.hits==0 and reverse.returns>0,"direction matters beyond in-court returns")
	check(mini(adaptive.feeds.size(),off.feeds.size())>=2 and adaptive.feeds[0]==off.feeds[0] \
		and adaptive.feeds[1][1]>off.feeds[1][1],"applied speed on next feed")
	adjusted_second(adaptive)
	adjusted_second(off)
	for cap in [4,5]:threshold(cap)
	for size in [1,2]:match_controls(size)
	review()
	print("Targets · fixed seed ",SEED," · on/off placements ",direct.hits,"/",reverse.hits,
		" · returns ",direct.returns,"/",reverse.returns," · unchanged shots ",direct.shots,
		" · adaptive levels ",adaptive.level,"/",off.level," · ",checks," checks · ",failures," failures")
	quit(int(failures>0))
