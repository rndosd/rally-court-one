extends SceneTree
## Compare reproducible mouse and movement inputs in the ten-feed PC practice.
## The reference uses the same simulation cue as pc/play/pilot.gd. These
## automated measurements describe control sensitivity. No human reflex
## or display/input latency is measured. The ten-feed comparisons use a
## fixed level and launch order. Two separate probes check adaptive play.
## Press/release pairs shift together. Their intended offsets can be clipped
## if the reaction floor falls after the intended button-down time.
## Rows ending in ms are first movement, button down, and release medians.
## Movement is a key event, not a rendered footfall. "85" counts legal shots
## at or above 85% game accuracy. It is a test metric, not a distinct score.
## -- --json /path/to/results.json saves the trial data. --mirror repeats the
## same profiles with the opposite lane seed instead of the default seed.
const Round = preload("res://play/round.gd")
const HZ := 120
const SHIFT := 6 # 50 ms
const NORMAL_HOLD := 14
const HOLD_CYCLE := [2, 42, 6, 29, 49, 21, 36, 10, 18, 8] # ticks
const SPREAD := [7, -12, 3, 0, -5, 12, -9, 5, -3, 2]
const REACTION := {"react125":15, "react217":26, "react317":38, "react417":50}
const LEVELS := [15, 50, 90]
const PROFILES := [
	"reference", "early50", "late50", "early100", "late100", "early200", "late200", "spread100",
	"lead_by_hold", "lead_fixed", "wrong", "left_only", "right_only", "both",
	"hold", "spam", "spam_session", "long_charge", "flick", "wrong_up",
	"drag_back", "drag_forwards", "manual", "manual300", "manual450", "stationary",
	"react125", "react217", "react317", "react417", "rhythm", "idle",
]
var failures := 0
var checks := 0
var results := []
var first_feeds := {}
var debug_path := ""


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		if failures < 20:
			printerr("TIMING FAIL · ", message)


func median_ms(times: Array) -> int:
	if times.is_empty():
		return -1
	var sorted := times.duplicate()
	sorted.sort()
	var m := sorted.size() >> 1
	return roundi(500.*(sorted[m]+sorted[(sorted.size()-1)>>1]))


func add_to(counts: Dictionary, key: String) -> void:
	counts[key] = counts.get(key,0)+1


# The response profiles choose a grip from two consecutive shuttle
# positions at the response time. They have a reference contact clock
# for the release but do not see the future x coordinate for the grip.
func read_grip(now: Vector3, previous: Vector3, receiver_x: float) -> int:
	var direction := now - previous
	var distance := absf(direction.z)
	var to_receiver := maxf(.0, now.z + 2.8)
	var ahead := minf(to_receiver, 3.0)
	var horizontal := now.x - receiver_x + direction.x * ahead / maxf(.001,distance)
	return 1 if horizontal>=.0 else -1


func trial(profile: String, level: int, seed_n: int) -> Dictionary:
	var automatic := not (profile.begins_with("manual") or profile=="stationary")
	var g = Round.new({"practice":true, "auto":automatic, "adaptive":false, "level":level, "seed":seed_n})
	var label := "d%d %s" % [level,profile]
	var latency := 22 # 183 ms earliest move or press. Swing can begin later.
	if profile=="manual300": latency = 36
	if profile=="manual450": latency = 54
	if profile=="long_charge": latency = 1
	var react := REACTION.has(profile)
	if react: latency = REACTION[profile]
	var shift: int = {"early50":-SHIFT,"late50":SHIFT,
		"early100":-2*SHIFT,"late100":2*SHIFT,"early200":-4*SHIFT,"late200":4*SHIFT}.get(profile,0)
	var hold := 2 if profile=="flick" else NORMAL_HOLD
	if profile=="long_charge": hold = 120
	var lead: float
	var drag_y:float={"drag_back":80., "drag_forwards":-80.}.get(profile,0.)
	var lane := 0
	var incoming := []
	var toss := Vector3.ZERO
	var previous := Vector3.ZERO
	var deadline := 0.0
	var face := 1
	var start_tick := 0
	var due := 0.0
	var down := false
	var up := false
	var pressed := 0
	var released := 0
	var next_tap := 0
	var count_tries := 0
	var end_errors := 0
	var finger := 1
	var current_leg := -1
	var first_moves := []
	var commands := []
	for tick in range(HZ*84):
		if g.is_over(): break
		if g.phase=="play" and g.receiver==0 and g.players[0].lead:
			var p=g.players[0]
			if current_leg != g.leg_id:
				current_leg = g.leg_id
				var m: Dictionary = g._guide(p)
				if m.is_empty():
					check(false, label+" cue missing")
					break
				toss = m.p
				if profile=="spread100":
					shift=SPREAD[g.tries]
				if profile in ["lead_by_hold","lead_fixed"]:
					hold=HOLD_CYCLE[g.tries]
				deadline=g.clock + m.delta
				lead=lerpf(.078,.122,smoothstep(.012,.365,float(hold)/HZ))
				if profile=="lead_fixed":
					lead=.100
				# Freeze the original aim and instant for offset trials. A
				# late release must not silently retarget a lower contact.
				due = deadline - lead - g.STEP + shift*g.STEP
				if profile=="rhythm":due = g.clock + .600
				face = 1 if toss.x>=p.x else -1
				if profile=="wrong": face *= -1
				if profile=="left_only": face = 1 # left mouse button
				if profile=="right_only": face = -1
				start_tick=tick
				next_tap=start_tick+latency
				down=false
				up=false
				var end_pos: Vector3 = g.leg.path.end.p
				incoming.append([g.feed_kind,roundi(toss.x*1000.),roundi(toss.z*1000.),
					roundi(end_pos.x*1000.),roundi(end_pos.z*1000.), roundi(m.delta*1000.)])
				commands.append({"move":-1,"press":-1,"release":-1,"face":face,"hold":hold,
					"shift":shift,"over":m.over,"lead":roundi(1000.*lead)})
			var elapsed := tick-start_tick
			if not automatic and profile!="stationary" and elapsed>=latency and not up:
				var own: float = toss.x-p.x
				var target := Vector2(toss.x-clampf(own,-.476,.476)-p.x,toss.z-.697-p.z)
				g.steer(target.normalized() if target.length()>.204 else Vector2.ZERO)
				if commands.back().move<0 and target.length()>.204:
					commands.back().move=elapsed
					first_moves.append(elapsed/float(HZ))
			if react and elapsed==latency-1:
				previous=g.ball().p
			if profile=="spam":
				# Alternate the two buttons every 10 ticks (12 presses/s).
				if tick==next_tap:
					lane=1 if lane<=0 else -1
					g.press(lane)
					pressed+=1
					next_tap+=10
				elif tick==next_tap-7:
					g.release(lane)
					released+=1
			elif profile not in ["spam_session","idle"]:
				var wind_at:float = due - hold*g.STEP
				if profile in ["hold","long_charge"] or react: wind_at=0.0
				if not down and elapsed>=latency and g.clock+g.STEP*.5>=wind_at:
					if react:
						face=read_grip(g.ball().p,previous,p.x)
						commands.back().face=face
					g.press(face if profile!="both" else 1)
					if profile=="both":g.press(-1)
					pressed+=1
					down=true
					commands.back().press=elapsed
					# Fixed drag for each feed, regardless of grip or timing.
					g.drag(Vector2(44. if g.tries%2 else -44.,drag_y))
				if down and not up and react:
					var held_for:float = g.clock-g.down_at
					lead=lerpf(.078,.122,smoothstep(.012,.365,held_for))
					due = deadline - lead - g.STEP
					commands.back().lead=roundi(1000.*lead)
				if down and not up and profile!="hold" and g.clock+g.STEP*.5>=due:
					g.release(-face if profile=="wrong_up" else face)
					if profile=="both":g.release(-face)
					up=true
					released+=1
					commands.back().release=elapsed
					if not automatic: g.steer(Vector2.ZERO)
		elif not automatic:
			g.steer(Vector2.ZERO)
		if profile=="spam_session":
			# Continuous unrelated input. Do not restart its phase at a serve,
			# between feeds, or when the simulation is serving or recovering.
			if tick%10==0:
				finger*=-1
				g.press(finger)
				pressed+=1
			elif tick%10==3:
				g.release(finger)
				released+=1
		g.tick()
		if g.tries>count_tries:
			count_tries = g.tries
			check(g.contact_log.size()==count_tries,label+" attempts logged once")
			if g.contact_log.is_empty() or incoming.is_empty():
				break
			if (g.dead.winner==0)!=g.contact_log[-1].ok:
				end_errors+=1
			check(g.contact_log[-1].get("incoming","")==incoming.back()[0],label+" feed attribution")
			check(g.contact_log[-1].level==level and g.level==level,label+" level fixed")
	check(g.is_over() and g.tries==g.SET_LENGTH and incoming.size()==g.SET_LENGTH,label+" completed")
	if not first_feeds.has(level):
		first_feeds[level]=incoming
	else:
		check(first_feeds[level]==incoming,label+" identical ten launches")
	var contacts:=0
	var good:=0
	var clean:=0
	var speed:=0
	var quality:=0.0
	var shear:=0.0
	var miss:={}
	var styles:={}
	var inputs:=[]
	var strikes:=[]
	var smash_ok:=0
	for c in g.contact_log:
		check(is_finite(c.accuracy) and c.accuracy>=0. and c.accuracy<=1.,label+" finite accuracy")
		if c.response>=0.0:inputs.append(c.response)
		if c.release>=0.0:strikes.append(c.release)
		if c.style!="miss":
			check(c.speed>0 and is_finite(c.error),label+" contact metrics")
			contacts+=1
			speed+=c.speed
			quality+=c.accuracy
			shear+=absf(c.error)
			add_to(styles,c.style)
		if c.ok:
			good+=1
			if c.incoming=="smash":smash_ok+=1
			if c.accuracy>=.85: clean+=1
		else:
			add_to(miss,c.why)
	check(good==g.successes and good==g.score[0],label+" score agrees")
	check(median_ms(inputs)==g.median_response(),label+" first button median")
	check(end_errors==0,label+" point outcome agrees with attempt")
	if profile=="hold":
		check(released==0 and contacts==0,label+" holding never returns")
	if profile=="idle":
		check(pressed==0 and contacts==0 and median_ms(inputs)==-1,label+" no input excluded")
	if react:
		for c in g.contact_log:
			if c.response>=0.:
				check(absf(c.response-latency*g.STEP)<.00002,label+" real first press delay")
	if profile=="wrong_up":
		check(contacts==0, label+" wrong release cannot trigger a stroke")
	if profile not in ["spam","spam_session"]:
		check(pressed<=g.SET_LENGTH and released<=pressed,label+" one input per feed")
	else:
		check(pressed>g.SET_LENGTH,label+" repeated attempts")
	var den:=maxi(contacts,1)
	var row:={"profile":profile,"level":level,"seed":seed_n,"automatic":automatic,
		"in":good,"contacts":contacts,"clean":clean,"smash_in":smash_ok,"mean_kmh":roundi(float(speed)/den),
		"absolute_ms":roundi(1000.*shear/den),"mean_quality":snappedf(quality/den,.0001),
		"first_ms":median_ms(inputs),"release_ms":median_ms(strikes),"move_ms":median_ms(first_moves),
		"presses":pressed,"incorrect_winner":end_errors,"releases":released,"shots":styles,"failures":miss,"input":commands,
		"feeds":incoming,"cards":g.contact_log.duplicate(true)}
	print("%3d %-12s %2d %2d %2d %2d  %3d%% %3dms %3d km/h %4d %4d %4d   "%[
		level,profile,good,contacts,clean,smash_ok,roundi(100.*quality/den),row.absolute_ms,row.mean_kmh,
		row.move_ms,row.first_ms,row.release_ms],miss)
	results.append(row)
	return row


func compare(level:int, rows:Dictionary) -> void:
	var ref:Dictionary=rows.reference
	var displaced:=0
	for i in mini(ref.cards.size(),rows.late50.cards.size()):
		var c:Dictionary=rows.late50.cards[i]
		if ref.input[i].over and ref.cards[i].ok and (c.why=="early" or (c.ok and c.error<-.02)):
			displaced+=1
	check(displaced==0,"d%d late overheads keep their timing sign" % level)
	print("  offsets up to 100 ms / on-time · ",rows.spread100.clean,"/",ref.clean," clean · lead by hold/fixed ",
		rows.lead_by_hold.absolute_ms,"/",rows.lead_fixed.absolute_ms," ms")
	check(ref["in"]>rows.hold["in"],"reference clears held input at "+str(level))
	check(ref.contacts>rows.wrong.contacts,"requires hand choice at "+str(level))
	check(ref.contacts>rows.early200.contacts,"requires timing at "+str(level))
	check(ref.clean>rows.spam.clean,"targeted releases beat mashing at "+str(level))
	check(ref.clean>rows.spam_session.clean,"targeted releases beat sustained spam at "+str(level))
	check(ref.clean>rows.spread100.clean,"ten varied offsets reduce precision at "+str(level))
	check(rows.manual.clean>rows.stationary.clean,"footwork matters at "+str(level))
	check(rows.lead_by_hold.absolute_ms<rows.lead_fixed.absolute_ms,"charge-specific lead at "+str(level))
	check(rows.drag_back.shots!=rows.drag_forwards.shots,"drag changes shot selection at "+str(level))
	for pair in [["early50",-SHIFT],["late50",SHIFT]]:
		var shifted:Dictionary = rows[pair[0]]
		var matched:=0
		for i in mini(shifted.input.size(),ref.input.size()):
			var a:Dictionary=ref.input[i]
			var b:Dictionary=shifted.input[i]
			if a.press<0 or b.press<0 or a.release<0 or b.release<0:continue
			if b.press-a.press==pair[1] and b.release-a.release==pair[1]:
				matched+=1
		check(matched>=ref.input.size()/2,"six-tick matched presses at "+str(level)+" "+pair[0])


## Reach the next feed through ordinary input. Capture the flight at the same
## instant in both sessions, even when the first point has a different length.
func second_feed(seed_n:int, initial:int, adaptive:bool, return_first:bool) -> Dictionary:
	var g=Round.new({"practice":true,"auto":true,"adaptive":adaptive,"level":initial,"seed":seed_n})
	var down:=false
	var up:=false
	var grip:=1
	for i in range(12*HZ):
		if g.phase=="play" and g.receiver==0:
			var cue:Dictionary=g._guide(g.players[0])
			if cue.is_empty():return {}
			if g.tries==1:
				return {"level":g.level,"difficulty":g.difficulty,"kind":g.feed_kind,
					"lane":g.feed_lane,"rate":g.leg.rate,"delta":cue.delta,
					"first_ok":g.contact_log[0].ok,"after":g.contact_log[0].after}
			if return_first and not down and cue.delta<=.214:
				grip=1 if cue.p.x>=g.players[0].x else -1
				g.press(grip)
				down=true
			if down and not up and cue.delta<=.097:
				g.release(grip)
				up=true
		g.tick()
	return {}


## A level reached by adaptation must have the same contact window and pace
## as starting at that level. Use the actual next level, so reward tuning
## can change independently of this regression test.
func adaptive_boundary(seed_n:int, rising:bool) -> void:
	var start:=76 if rising else 77
	var moved:=second_feed(seed_n,start,true,rising)
	var label:="adaptive from "+str(start)+" "
	check(not moved.is_empty(),label+"launched next feed")
	if moved.is_empty():return
	check(moved.first_ok==rising and moved.after==moved.level,label+"result applied")
	check((moved.level>76)==rising,label+"crossed the level boundary")
	var fixed:=second_feed(seed_n,moved.level,false,rising)
	check(not fixed.is_empty(),label+"fixed comparison launched")
	if fixed.is_empty():return
	check(fixed.level==moved.level and fixed.difficulty==moved.difficulty,label+"same difficulty")
	check(fixed.kind==moved.kind and is_equal_approx(fixed.lane,moved.lane),label+"same route")
	check(is_equal_approx(fixed.rate,moved.rate) and is_equal_approx(fixed.delta,moved.delta),
		label+"same second feed speed and time to contact")
	print("Adaptive ",start," → ",moved.level," · ",moved.kind," · contact ",
		roundi(1000.*moved.delta)," ms / fixed ",roundi(1000.*fixed.delta)," ms")


func _initialize() -> void:
	var args:=OS.get_cmdline_user_args()
	var seed_n:=638 if args.has("--mirror") else 637
	if args.has("--json") and args.find("--json")+1<args.size():
		debug_path=args[args.find("--json")+1]
	print("Automated fixed-cue test, seed ",seed_n," · ten feeds per profile at 120 Hz")
	print("Lvl profile      in hit 85 SM   mean  |lag|    out   move down   up   misses")
	var at:=Time.get_ticks_msec()
	for level in LEVELS:
		var rows:={}
		for profile in PROFILES:
			rows[profile]=trial(profile,level,seed_n)
		compare(level,rows)
	adaptive_boundary(seed_n,true)
	adaptive_boundary(seed_n,false)
	if not debug_path.is_empty():
		var file:=FileAccess.open(debug_path,FileAccess.WRITE)
		if file:
			file.store_string(JSON.stringify(results))
			file.close()
		else:
			check(false,"could not write test report")
	print("Timing · ",results.size()," sets · ", checks," checks · ",failures," failures · ",
		snappedf(.001*(Time.get_ticks_msec()-at),.01)," s")
	quit(int(failures>0))
