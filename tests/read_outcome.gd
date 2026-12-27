extends SceneTree
## Only the next real contact or a scored point may validate a first step.
## Run from the project with -s ../tests/read_outcome.gd.
const Round = preload("res://play/round.gd")
const Feint = preload("feint.gd")
var checks:=0
var failures:=0
var frames:=0

# Change a private prediction for one call only, after physics has chosen
# the exact shot. Restore it before any court movement, scoring or return.
class Hidden extends Round:
	var mask:=false
	var altered:=0
	var saved:={}
	func _plan():
		super()
		if mask and striker==0 and leg.kind!="serve":
			saved={"mark":leg.mark,"result":leg.path.result}
			leg.mark={"p": Vector3(1.,1.,4.),"t":.7} if leg.mark.is_empty() else {}
			leg.path.result="out" if leg.path.result=="in" else "in"
			altered+=1
	func _send(p:Player,a:Dictionary):
		super(p,a)
		if saved:
			leg.mark=saved.mark
			leg.path.result=saved.result
			saved={}

func check(ok:bool,why:String):
	checks+=1
	if ok:return
	if failures<10:printerr("FAIL outcome ",why)
	failures+=1

func game(size:int,masked:bool):
	var g=Hidden.new({"size":size,"seed":637,"level":52,"points":1})
	g.mask=masked
	g.live_match=true
	g.reading=true
	return g

func memory(g)->Array:
	return [g.reader.trust.duplicate(),g.reader._confirmations.duplicate(),
		g.tactics._history.duplicate(),g.tactics._side.duplicate(),g.tactics._length,
		g.tactics._turn,g.tactics._recent.duplicate()]

func trial(size:int,flip:int,reset:bool):
	var base=game(size,false)
	var other=game(size,true)
	var pilot=Feint.new(1,637)
	pilot.flip=flip
	var cursor=0
	var frozen={}
	var prior=memory(base)
	var outcome=false
	for tick in 910:
		pilot.tick(base)
		while cursor<pilot.trace.size():
			var cmd=pilot.trace[cursor]
			cursor+=1
			# Replay the actual event, including the final reversal.
			match cmd[1]:
				"down":other.press(cmd[2])
				"up":other.release(cmd[2])
				"drag":other.drag(cmd[2])
				"jump":other.hop()
		for g in [base,other]:g.tick()
		if not base.step_result:continue
		var result=base.step_result
		if frozen.is_empty():
			frozen=base.frame().eye.step
			check(other.altered==1 and other.step_result==result,"private prediction at launch")
			check(result.ended_at<0. and result.trust_after==result.trust_before,"unsettled launch")
		check(other.step_result==result and memory(base)==memory(other),"no predicted label or learned outcome")
		if result.ended_at<0.:
			frames+=1
			check(memory(base)==prior and result.verdict!="invalid","memory held until actual outcome")
			if reset and is_equal_approx(base.clock-result.at,.05):
				base.reset_read()
				other.reset_read()
			continue
		outcome=true
		var returned=result.returned_by>=0
		check(result.ended_at==base.clock,"resolution tick")
		check(result.returned_at==base.clock and base.last.player==result.returned_by if returned else base.is_over(),"actual return or final point")
		check(frozen.ended_at<0. and frozen.trust_after==frozen.trust_before,"unchanged replay frame")
		check(base._reception.is_empty(),"no stale reception")
		if reset:
			check(memory(base)==prior,"reset discards in-flight evidence")
		else:
			check(base.tactics._history.size()==1,"one completed reception")
			check(base.tactics._turn==1 and base.tactics._recent.size()==1,"one course committed")
			check(base.reader.trust[1]==result.trust_after and result.trust_after!=result.trust_before,"one real update")
		var once=memory(base)
		var final=result.duplicate()
		base._settle_reception(true)
		base.reader.settle(result,base.clock+.01,false)
		check(result==final and memory(base)==once,"duplicate settlement ignored")
		print("size ",size," reverse ",flip==1," reset ",reset," returned ",returned," trust ",result.trust_after)
		break
	check(outcome,"outcome present")

func _initialize():
	for size in [1,2]:
		for flip in [1,4]:trial(size,flip,false)
	trial(1,1,true)
	print("In-flight samples ",frames," outcome checks ",checks," failures ",failures)
	quit(1 if failures else 0)
