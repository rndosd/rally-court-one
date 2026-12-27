extends SceneTree
const Round = preload("res://play/round.gd")
const Pilot = preload("feint.gd")
var failures := 0

func check(value:bool, label:String):
	if not value:
		failures+=1
		printerr("FAIL ",label)

func match_game(size:int, enabled:bool):
	var g=Round.new({"size":size,"seed":637,"level":52})
	g.live_match=true
	g.reading=enabled
	return g

func probe(size:int, neutral:bool):
	var honest=match_game(size,true)
	var reverse=match_game(size,true)
	var off=match_game(size,false)
	var pilot=Pilot.new(1,637)
	pilot.flip=1
	pilot.neutral=neutral
	var trace_index=0
	var contact=-1
	var compared=0
	for k in 730:
		if contact<0:
			pilot.tick(reverse)
			while trace_index<pilot.trace.size():
				var cmd=pilot.trace[trace_index]
				trace_index+=1
				var sender=preload("res://play/pilot.gd").new()
				sender.command(off,cmd[1],cmd[2])
				if cmd[1]!="drag" or cmd[2].x>0:
					sender.command(honest,cmd[1],cmd[2])
		for g in [reverse,honest,off]:g.tick()
		if contact>=0:continue
		if reverse.step_result:
			contact=k
			var step=reverse.step_result
			check(not off.step_result.is_empty() and off.step_result.dx==0.,"off waits")
			check(step.lane==off.step_result.lane and step.height==off.step_result.height,"same input")
			check(step.dx==honest.step_result.dx and step.first==honest.step_result.first,"same first step")
			if neutral:check(step.first<0,"neutral waits")
			else:
				check(step.wrong and not honest.step_result.wrong and step.dx>.15,"wrong foot")
				check(step.seen<=k+1-15,"observation delay")
				check(absf(reverse.players[step.id].x-off.players[step.id].x-step.dx)<.001,"matched recovery")
			print("size ",size," neutral ",neutral," contact ",k," dx ",step.dx," lane ",step.lane)
		elif reverse.last_up>0 and reverse.receiver==0:
			compared+=1
			for p in reverse.teams[1]:
				var other=honest.players[p.id]
				check(p.spot()==other.spot() and p.feet.pose()==other.feet.pose(),"pre-impact leak")
			check(reverse.reader.offset==honest.reader.offset,"prediction leak")
	check(contact>0 and compared>=8,"contact and pre-impact frames")
	var results=[]
	for g in [reverse,honest,off]:
		var returns=0
		for e in g.history:
			if e.type=="hit" and e.team==1 and e.t>(contact+1)/120.:returns+=1
		results.append(returns)
	print("CPU returns (feint, honest, off) ",results)
	check(results==([0,1,1] if size==1 and not neutral else [1,1,1]),"matched defence")

# Isolate trust from variations in reach, preparation length and recovery position.
func repeat_same():
	var trust=.62
	var distances=[]
	for shot in 5:
		var g=match_game(1,true)
		g.reader.trust[1]=trust
		var pilot=Pilot.new(1,637)
		pilot.flip=1 if shot>=2 else 4
		for k in 481:
			pilot.tick(g)
			g.tick()
		var first=g.frame().eye.step
		check(first.at==g.clock and first.ended_at<0.,"same contact tick")
		for tick in 350:
			if g.step_result.ended_at>=0.:break
			check(g.reader.trust[1]==trust and g.step_result.trust_after==trust,"no in-flight trust")
			g.tick()
		check(g.step_result.ended_at==g.clock and g.step_result.at==first.at,"wait for actual outcome")
		check(g.step_result.dx==first.dx and first.trust_after==trust,"immutable contact")
		trust=g.reader.trust[1]
		distances.append(g.step_result.dx)
	print("Matched right, right, feint x3 ",distances)
	check(distances[0]<distances[1] and distances[1]<distances[2] and distances[2]>distances[3] and distances[3]>distances[4],"caution")

func _initialize():
	for size in [1,2]:
		probe(size,false)
	probe(1,true)
	repeat_same()
	var g=match_game(1,true)
	var pilot=Pilot.new(1,637)
	var levels=[]
	var brakes=0
	for k in 2600:
		pilot.tick(g)
		g.tick()
		if g.step_result and g.step_result.at==g.clock:
			check(g.step_result.trust_after==g.step_result.trust_before,"no learning at launch")
		if g.step_result and g.step_result.ended_at==g.clock:
			levels.append(g.reader.trust[1])
			print("shot ",pilot.slot," ",g.step_result)
		if g.reader.brake_id>=0 and g.frame().players[g.reader.brake_id].get("brake",0.)>.5:
			brakes+=1
	check(levels.size()>=5 and levels[2]>levels[0] and levels[2]>levels[3] and levels[3]>levels[4],"learning")
	check(brakes>0,"braking pose")
	g.reset_read()
	check(g.reader.trust[1]==.62 and g.reader.queue.is_empty(),"reset")
	print("Reading ",levels," errors ",failures)
	quit(1 if failures else 0)
