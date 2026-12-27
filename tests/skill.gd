extends SceneTree
## Headless PC controls and shot placement, using the game's own input code.
## godot --headless --single-threaded-scene --path pc -s ../tests/skill.gd
## This is scripted play with access to the simulation's contact cue. It
## measures neither a person's reaction nor mouse, OS or display latency.
## timing.gd covers the fine offsets, sustained presses, spam and adaptation.
## Random inputs are independent of the feed's direction, type and flight time.
## A lane is the outer 75 cm of the chosen sideline. It is a test metric.
const App = preload("res://main.gd")
const Round = preload("res://play/round.gd")
const SEED := 637
const HZ := 120
const AXES := [KEY_A, KEY_D, KEY_W, KEY_S, KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN]
var app: App
var held_keys := {}
var failures := 0
var checks := 0
var sets := 0


func check(ok: bool, reason: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("SKILL FAIL · ", reason)


func key(code: Key, down: bool) -> InputEventKey:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.pressed = down
	return e


# The app polls continuous axes through Input, unlike swing and hop events.
# Send a change only when a key crosses its edge, including releases.
func axes(walk: Vector2, aim: Vector2) -> void:
	var want := [walk.x<0, walk.x>0, walk.y>0, walk.y<0, aim.x<0, aim.x>0, aim.y<0, aim.y>0]
	var changed := false
	for i in AXES.size():
		if held_keys.get(AXES[i], false) != want[i]:
			held_keys[AXES[i]] = want[i]
			Input.parse_input_event(key(AXES[i], want[i]))
			changed = true
	if changed: Input.flush_buffered_events()


func grip(face: int, down: bool, keyboard: bool) -> void:
	if keyboard:
		app._input(key(KEY_F if face>0 else KEY_G,down))
	else:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT if face>0 else MOUSE_BUTTON_RIGHT
		e.pressed = down
		app._input(e)


func average(data: Array) -> float:
	return data.reduce(func(a,b): return a+b, 0.)/maxi(data.size(),1)


func trial(level: int, profile: String) -> Dictionary:
	sets += 1
	var manual := profile.begins_with("wasd")
	var keyboard := profile in ["fg","arrows"] or manual
	var aiming := {"left":Vector2.LEFT,"arrows":Vector2.LEFT,"right":Vector2.RIGHT,
		"forward":Vector2.UP,"leap":Vector2.UP,"early_leap":Vector2.UP,"short":Vector2.DOWN}
	var aim: Vector2 = aiming.get(profile,Vector2.ZERO)
	var rng := RandomNumberGenerator.new()
	rng.seed = 19464
	var g := Round.new({"practice":true,"auto":not manual,"level":level,"adaptive":false,"seed":SEED})
	app.game = g
	var leg := -1
	var face := 1
	var first_mark := .0
	var jumped := false
	var pressed := false
	var released := false
	var random_down := .0
	var random_up := .0
	var jump_lead := .705 if profile=="early_leap" else .325
	var targets := []
	var smashes := []
	var contacts := []
	var placements := []
	var depths := []
	var heights := []
	var speeds := []
	var quality := []
	var active_steps := 0
	var airborne := 0
	var wide := 0
	var low_clears := 0
	var hits := 0
	for tick in range(85*HZ):
		if g.is_over(): break
		var walk := Vector2.ZERO
		var p := g.players[0]
		if g.phase=="play" and g.receiver==0:
			var cue: Dictionary = g._guide(p)
			if cue.is_empty(): break
			if leg!=g.leg_id:
				leg = g.leg_id
				first_mark = cue.delta
				jumped = false
				pressed = false
				released = false
				face = 1 if cue.p.x>=p.x else -1
				if profile=="opposite": face *= -1
				if profile=="random":
					face = 1 if rng.randi_range(0,1)==1 else -1
					random_down = rng.randf_range(.175,1.45)
					random_up = random_down+rng.randf_range(.035,.38)
					aim = Vector2(rng.randi_range(-1,1),rng.randi_range(-1,1))
				targets.append([g.feed_kind, cue.p, roundi(cue.delta*HZ)])
				if g.feed_kind=="smash": smashes.append(cue.delta*1000.)
			var elapsed: float = g.clock-g.since
			var elapsed_ticks := roundi(elapsed*HZ)
			if manual and not released and elapsed_ticks>=(48 if profile=="wasd_late" else 21):
				# A digital key per axis. Brake close to the predicted stance.
				var dx: float = cue.p.x-p.x-face*.47
				var dz: float = cue.p.z-p.z-.71
				walk = Vector2(signf(dx) if absf(dx)>.16 else 0., signf(dz) if absf(dz)>.16 else 0.)
			if profile in ["leap","early_leap"] and not jumped and not g.leg.high.is_empty() and g._until(g.leg.high)<=jump_lead:
				app._input(key(KEY_SPACE,true))
				app._input(key(KEY_SPACE,false))
				jumped = true
			# Anchor late releases to the first target. A following low
			# opportunity must not silently extend this input's delay.
			var remaining: float = first_mark+.28-elapsed if profile=="late" else cue.delta
			var down: bool = elapsed>=random_down if profile=="random" else remaining<=.26
			if profile!="idle" and not pressed and elapsed_ticks>=21 and down:
				grip(face,true,keyboard)
				pressed = true
			if pressed and not released and g.held:
				var lead := lerpf(.078,.122,smoothstep(.012,.365,g.clock-g.down_at))
				var up: bool = elapsed>=random_up if profile=="random" else remaining<=lead+.01
				if up:
					grip(face,false,keyboard)
					released = true
				elif not keyboard and aim!=Vector2.ZERO:
					var motion := InputEventMouseMotion.new()
					motion.screen_relative = aim*7.15
					app._input(motion)
		if manual or profile=="arrows":
			axes(walk,aim if profile=="arrows" and g.held else Vector2.ZERO)
		app._inputs()
		var before := g.leg_id
		g.tick()
		if p.cx!=0. or p.cz!=0.: active_steps += 1
		if g.leg_id!=before and g.striker==0:
			var end: Vector3 = g.leg.path.end.p
			var shot := g.coaching
			contacts.append([shot.style,shot.side,shot.ok,end,shot.height,shot.speed])
			if shot.ok:
				hits += 1
				quality.append(shot.accuracy)
				placements.append(end.x)
				depths.append(end.z)
				# One un-aimed flight is scored against both lane targets.
				# At most one side can count per flight.
				var lateral := absf(end.x) if profile=="mouse" else end.x*aim.x
				if lateral>=g.width-.75: wide += 1
				if g.feed_kind=="clear" and shot.height<1.6: low_clears += 1
			if g.feed_kind=="clear":
				heights.append(shot.height)
				speeds.append(shot.speed)
				if p.act.get("air",0.)>.17: airborne += 1
	axes(Vector2.ZERO,Vector2.ZERO)
	check(g.is_over() and g.tries==Round.SET_LENGTH and hits==g.successes,
		"%d %s ten completed feeds and score"%[level,profile])
	return {"hits":hits,"path":contacts,"feeds":targets,"axis":active_steps,"wide":wide,"low":low_clears,
		"quality":roundi(100.*average(quality)),
		"x":average(placements),"z":average(depths),"smash_ms":roundi(average(smashes)),
		"height":average(heights),"kmh":roundi(average(speeds)),"air":airborne}


func compare(level:int) -> void:
	var rows := {}
	for name in ["mouse","fg","wasd","wasd_late","left","arrows","right","short","forward","leap","early_leap",
			"idle","opposite","late","random"]:
		rows[name] = trial(level,name)
	var ref: Dictionary = rows.mouse
	var label := "level %d "%level
	check(rows.values().all(func(r):return r.feeds==ref.feeds),label+"identical incoming flights")
	check(ref.path==rows.fg.path and rows.left.path==rows.arrows.path,label+"equivalent PC input events")
	check(rows.wasd.axis>0,label+"WASD reached motion polling")
	check(ref.hits>=6 and rows.idle.hits==0,label+"playable cue and no free hits")
	for name in ["opposite","late","random"]:
		check(ref.hits>=rows[name].hits+3,label+"targeted input beats "+name)
	print("L%d smash %dms · auto/FG/WASD/+225ms %d/%d/%d/%d · auto quality %d%% · idle/reversed/late/random %d/%d/%d/%d (%d late low clears)"%
		[level,ref.smash_ms,ref.hits,rows.fg.hits,rows.wasd.hits,rows.wasd_late.hits,ref.quality,
		rows.idle.hits,rows.opposite.hits,rows.late.hits,rows.random.hits,rows.late.low])
	print("  left/right %.2f/%.2fm · outer 75cm %d→%d/20 · short/forward %.2f/%.2fm · standing/early/jump %.2f/%.2f/%.2fm %d/%d/%d km/h · air %d"%
		[rows.left.x,rows.right.x,ref.wide,rows.left.wide+rows.right.wide,rows.short.z,rows.forward.z,
		rows.forward.height,rows.early_leap.height,rows.leap.height,rows.forward.kmh,rows.early_leap.kmh,
		rows.leap.kmh,rows.leap.air])


func _initialize() -> void:
	print("Fixed PC events · 10 feeds/row · seed ",SEED," · no human or hardware latency measurement")
	# Outside the tree: no lobby, settings I/O, audio, drawing or render loop.
	app = App.new()
	app.state = "live"
	for node in [app.stage,app.hud,app.overlay,app.ears]: app.add_child(node)
	for level in [16,App.Default.level,91]: compare(level)
	app.free()
	print("Skill · ",sets," sets · ",checks," checks · ",failures," failures")
	quit(int(failures>0))
