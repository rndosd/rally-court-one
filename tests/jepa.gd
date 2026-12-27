extends SceneTree
## Model ablation, not a toggle of live reading. Run via compare_jepa.py.
## Record the first human return in each seeded match, then hold all inputs
## except its lateral preparation/last drag fixed through the CPU response.
const Round = preload("res://play/round.gd")
const Pilot = preload("res://play/pilot.gd")
const SEEDS = [637,869,441,1603]
# Horizontal pixels before button-up, ticks to get there. All paths finish
# at +/-119 px, including the partial and gradual preparations.
const PROFILES = {"full":[119,1], "ramp":[119,15], "half":[60,10], "small":[35,10]}

func game(size:int, match_seed:int):
	var g = Round.new({"size":size,"seed":match_seed,"level":52})
	g.live_match = true
	g.reading = true
	return g

func record(size:int, match_seed:int)->Array:
	var g = game(size,match_seed)
	g.reading = false
	var pilot = Pilot.new(1,match_seed)
	for k in 1900:
		pilot.tick(g)
		g.tick()
		if g.step_result:return pilot.trace
	return []

func play(size:int, match_seed:int, trace:Array, side:int, profile:String, flip:bool)->Dictionary:
	var g = game(size,match_seed)
	g.reading = not OS.get_cmdline_user_args().has("--off")
	var down := -1
	var up := -1
	for cmd in trace:
		if cmd[1]=="down":down=cmd[0]
		if cmd[1]=="up":up=cmd[0]
	if down<0 or up<=down:return {}
	var sender = Pilot.new()
	var cursor := 0
	var moved := 0.
	var pattern:Array = PROFILES[profile]
	var launch := []
	for k in range(up+420):
		while cursor<trace.size() and trace[cursor][0]==k:
			var cmd = trace[cursor]
			cursor += 1
			if k<down or cmd[1] not in ["up","drag"]:
				sender.command(g,cmd[1],cmd[2])
			elif cmd[1]=="up":
				var target := 119.*side*(-1. if flip else 1.)
				sender.command(g,"drag",Vector2(target-moved,0.))
				sender.command(g,"up",cmd[2])
		if k>=down and k<up and k-down<pattern[1]:
			var drag_x:float = side*pattern[0]*float(k-down+1)/pattern[1]
			sender.command(g,"drag",Vector2(drag_x-moved,-51. if k==down else 0.))
			moved = drag_x
		g.tick()
		if not g.step_result:continue
		var s:Dictionary = g.step_result
		if launch.is_empty():
			var v:Vector3 = g.leg.path.velocity
			launch=[k,s.height,s.lane,v.x,v.y,v.z]
		if s.ended_at>=0.:
			return {"size":size,"match_seed":match_seed,"side":side,"profile":profile,
				"flip":flip,"down":down,"up":up,"commands":var_to_bytes(sender.trace).hex_encode().sha256_text(),
				"launch":launch,"step":s,"cpu_in":s.returned_at>=0. and g.leg.path.result=="in"}
	return {}

func _initialize():
	for size in [1,2]:
		for match_seed in SEEDS:
			var trace := record(size,match_seed)
			for side in [-1,1]:
				for profile in PROFILES:
					for flip in [false,true]:
						var sample := play(size,match_seed,trace,side,profile,flip)
						if sample.is_empty():
							printerr("Incomplete trial: ",size," ",match_seed," ",side," ",profile," ",flip)
							quit(1)
							return
						print("JEPA ",JSON.stringify(sample,"",true,true))
	quit()
