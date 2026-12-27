extends SceneTree
## Run at 120 Hz with the real court simulation and the rendered skeleton.
## godot --headless --path pc -s ../tests/athlete.gd [-- --deep]
const Round = preload("res://play/round.gd")
const Game = preload("res://play/game.gd")
const Runner = preload("res://athlete/runner.gd")
var failed := 0
var poses := 0
var pose_us := 0
var impacts := 0
var jump_hits := 0
var plants := 0
var splits := 0
var crossings := 0
var left_front := 0
var right_front := 0
var finishes := 0
var directions := {}
var variants := {}
var contacts := {}
var max_tip_error := 0.0
var max_drift := 0.0
var max_head_turn := 0.0
var max_chest_turn := 0.0
var max_finish := 0.0
var min_bend := 1.0
var min_gaze := 1.0
var max_gaze := -1.0
var index := 0
var tick := 0
var string_center := Vector3.ZERO

func check(pass_test: bool, metric: String) -> void:
	if pass_test: return
	if failed < 10:
		printerr("Athlete failed at match %d tick %d (%s)" % [index, tick, metric])
	failed += 1

func _init() -> void:
	run.call_deferred()

func geometry() -> void:
	# Measure the actual string bed in its bind space, independent of the
	# animation solver's definitions of impact and handle position.
	var geometry_arrays: Array = Runner.STRINGS.surface_get_arrays(0)
	var points: PackedVector3Array = geometry_arrays[Mesh.ARRAY_VERTEX]
	var ids: PackedInt32Array = geometry_arrays[Mesh.ARRAY_BONES]
	var influence: PackedFloat32Array = geometry_arrays[Mesh.ARRAY_WEIGHTS]
	check(points.size() == 4, "string geometry")
	for i in points.size():
		var bone := ids[4*i]
		check(bone == 43 and influence[4*i] > 0.999, "string skin weights")
		string_center += Runner.BIND.get_bind_pose(bone) * points[i]
	string_center /= points.size()
	check(string_center.length() < 0.00001, "string center")
	check(Runner.HAND.get_blend_shape_count() == 3, "grip controls")
	for clip in ["HighClear", "Drive", "JumpSmash", "Drop", "NetLunge", "Lift", "DefensiveBlock"]:
		check(Runner.BANK.get_meta(clip).size() == 91*7, clip)

func hit(actor: Runner, frame: Dictionary, p: Dictionary) -> void:
	impacts += 1
	var kind: String = frame.last.kind
	contacts[kind] = contacts.get(kind, 0) + 1
	if p.y > 0.2: jump_hits += 1
	if kind != "serve": directions[Vector2i(p.team, frame.last.side)] = true
	var bed := actor.transform * actor.skeleton.get_bone_pose(43)
	var cork: Vector3 = frame.ball.p
	cork.z = -cork.z
	var error := cork.distance_to(bed * string_center)
	max_tip_error = maxf(max_tip_error, error)
	check(error < 0.00002, "cork / strings")
	check(absf(bed.basis.determinant() - 1) < 0.0001, "racket distortion")
	# A recorded frame can be rendered directly after a seek. Nothing in
	# the grip, head, shoes or torso may depend on the previous live pose.
	var replay := Runner.new(p.id, p.team)
	replay.render(p, frame)
	for i in actor.skeleton.get_bone_count():
		check(replay.skeleton.get_bone_pose(i).is_equal_approx(actor.skeleton.get_bone_pose(i)), "seek")
	replay.free()

func measure(actor: Runner, frame: Dictionary, p: Dictionary, old: Dictionary) -> Dictionary:
	var start := Time.get_ticks_usec()
	actor.render(p, frame)
	pose_us += Time.get_ticks_usec()-start
	poses += 1
	var q := actor.pose
	var sk := actor.skeleton
	var tip := actor.transform * sk.get_bone_pose(43).origin
	var hand := sk.get_bone_pose(44)
	var wrist := hand * Runner.CARPUS
	check(wrist.distance_to(q.wrist) < 0.00001, "grip anchor")
	check(absf(wrist.distance_to(sk.get_bone_pose(8).origin) - 0.281) < 0.0002, "forearm")
	check(absf(q.elbow.distance_to(q.shoulder) - 0.31) < 0.0002, "upper arm")
	check(q.torso.distance_to(q.anchor) < 0.545, "torso")
	check(q.skull.is_finite() and tip.is_finite(), "finite pose")
	min_bend = minf(min_bend, q.chest.y.y)
	min_gaze = minf(min_gaze, q.head.z.y)
	max_gaze = maxf(max_gaze, q.head.z.y)
	if frame.last and frame.last.at == frame.clock and frame.last.player == p.id:
		hit(actor, frame, p)
	var soles := PackedVector3Array()
	for leg in 2:
		var shoe := sk.get_bone_pose(59+leg)
		var sole := actor.transform * shoe.origin
		soles.append(sole)
		var knee: Vector3 = q.legs[leg].knee
		check(knee.y > 0.079, "knee clearance")
		check(absf(knee.distance_to(q.legs[leg].hip) - 0.443) < 0.012, "thigh")
		check(absf(knee.distance_to(q.legs[leg].ankle) - 0.440) < 0.012, "shin")
		check(sole.y >= -0.0008, "ground")
		if old and sole.y < 0.00101 and old.soles[leg].y < 0.00101:
			plants += 1
			max_drift = maxf(max_drift, sole.distance_to(old.soles[leg]))
	if p.y < 0.001:
		if minf(soles[0].y,soles[1].y) > 0.024 and p.feet[5].z < 0.18: splits += 1
		var d: Vector3 = q.legs[1].ankle - q.legs[0].ankle
		if d.x < -0.025 and absf(d.z) > 0.18: crossings += 1
		if d.z > 0.18: left_front += 1
		if d.z < -0.18: right_front += 1
	var head := sk.get_bone_pose(41).basis.get_rotation_quaternion()
	var body: Quaternion = q.chest.get_rotation_quaternion()
	if old:
		max_head_turn = maxf(max_head_turn, old.head.angle_to(head))
		max_chest_turn = maxf(max_chest_turn, old.body.angle_to(body))
		if old.active and not p.act:
			finishes += 1
			max_finish = maxf(max_finish, tip.distance_to(old.tip))
	return {"soles": soles, "head": head, "body": body, "active": p.act!=null, "tip": tip}

func play() -> void:
	var game := Game.new({"mode":"cpu", "size":1+index%2, "seed":8367+index, "difficulty":index%3, "limit":3})
	var actors: Array[Runner] = []
	var previous: Array[Dictionary] = []
	for p in game.frame().players:
		var actor := Runner.new(p.id,p.team)
		root.add_child(actor)
		variants[actor.number] = true
		actors.append(actor)
		previous.append({})
	for i in 9000:
		if game.is_over(): break
		tick = i
		var clock := game.clock
		game.tick()
		if game.clock == clock: continue
		var frame := game.frame()
		for p in frame.players:
			previous[p.id] = measure(actors[p.id], frame, p, previous[p.id])
	for actor in actors: actor.free()

func practice() -> void:
	var game := Round.new({"practice":true, "seed":626})
	var actor := Runner.new(1, 1)
	root.add_child(actor)
	var grip_error := 0.0
	var held_frames := 0
	var release_frames := 0
	var tossed := 0
	var previous: Dictionary = {}
	for i in 11000:
		if game.is_over(): break
		tick = i
		var clock := game.clock
		game.tick()
		if game.clock == clock: continue
		var frame := game.frame()
		var p: Dictionary = frame.players[1]
		previous = measure(actor, frame, p, previous)
		if frame.last and frame.last.at == frame.clock: tossed += 1
		if frame.phase != "serve": continue
		var sk := actor.skeleton
		var fingers := sk.get_bone_pose(14).origin.lerp(sk.get_bone_pose(17).origin, 0.5)
		var b: Vector3 = frame.ball.p
		var error := (actor.transform * fingers).distance_to(Vector3(b.x,b.y+0.064,-b.z))
		if frame.ball.held and frame.clock-frame.since > 0.196:
			grip_error = maxf(grip_error, error)
			held_frames += 1
		var dt: float = frame.serveTime - frame.clock
		if dt > 0.49 and dt < 0.53:
			check(error > 0.4, "coach follows loose shuttle")
			release_frames += 1
	check(tossed == 10 and held_frames > 60 and release_frames > 10, "ten coaching feeds")
	check(grip_error < 0.004, "coach grip")
	print("Coach: %d feeds, %d settled holds, closest upper feather ring within %.3f mm of grip center" % [
		tossed, held_frames, grip_error*1000])
	actor.free()

func service_rotation() -> void:
	var max_error := 0.0
	var held_frames := 0
	var serves := 0
	# Exercise both service boxes for all three visible doubles players.
	# Start each sequence with the outgoing team still at its old locations.
	for team in 2:
		for score in range(2 if team == 0 else 0, 4):
			var game := Round.new({"size":2, "seed":869, "level":51})
			game.clock = 2.0
			game.server = team
			game.score[team] = score
			game._prepare(false)
			var id := game.server_id
			var actor := Runner.new(id, team)
			root.add_child(actor)
			var previous := {}
			for i in 185:
				tick = i
				game.tick()
				var frame := game.frame()
				var p: Dictionary = frame.players[id]
				previous = measure(actor, frame, p, previous)
				if frame.phase == "play":
					check(frame.last.player == id and frame.last.kind == "serve", "rotating server")
					serves += 1
					break
				if not frame.ball.held or frame.clock-frame.since < 0.316: continue
				var sk := actor.skeleton
				var pinch := sk.get_bone_pose(14).origin.lerp(sk.get_bone_pose(17).origin, 0.5)
				var b: Vector3 = frame.ball.p
				var error := (actor.transform * pinch).distance_to(Vector3(b.x,b.y+0.064,-b.z))
				max_error = maxf(max_error,error)
				held_frames += 1
			actor.free()
	check(serves == 6 and held_frames >= 500, "both service boxes")
	check(max_error < 0.004, "service hand grip")
	print("PC doubles: %d services, %d settled holds, max feather grip error %.3f mm" % [
		serves, held_frames, max_error*1000])

func run() -> void:
	geometry()
	var count := 12 if "--deep" in OS.get_cmdline_user_args() else 2
	for i in count:
		index = i
		play()
	index = count
	practice()
	index += 1
	service_rotation()
	check(variants.size() == 3, "distinct shirts")
	check(directions.size() == 4 and jump_hits > 0, "forehand and backhand on each team, jump hits")
	check(plants > 100 and max_drift < 0.0001, "planted shoe drift")
	check(splits > 0 and crossings > 0 and min(left_front, right_front) > 0, "footwork")
	check(min_bend < 0.85 and max_gaze - min_gaze > 0.44, "torso bend and gaze")
	check(finishes > 0 and max_finish < 0.14, "recovery snap")
	check(max_head_turn < 0.25 and max_chest_turn < 0.26, "head / torso snap")
	print("Athletes: %d poses, %.1f us per actor, %d hits (%d airborne), %s" % [
		poses, float(pose_us)/poses, impacts, jump_hits, contacts])
	print("Max errors: strings %.6f mm, %d planted foot pairs %.6f mm, %d recoveries %.3f m/tick" % [
		max_tip_error*1000, plants, max_drift*1000, finishes, max_finish])
	print("Split frames %d, cross %d, left/right lead %d/%d, max head/torso %.1f/%.1f deg/tick, failures %d" % [
		splits, crossings, left_front, right_front, rad_to_deg(max_head_turn), rad_to_deg(max_chest_turn), failed])
	quit(1 if failed else 0)
