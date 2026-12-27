extends SceneTree
## Actual mobile controls. The first return belongs to the opposite service
## court even if the shuttle is nearer the partner. Test both serving teams.
const Round=preload("res://play/round.gd")
const Controls=preload("res://web/controls.gd")
const Handset=preload("res://web/handset.gd")
const Reader=preload("res://read/defender.gd")
var hud={"touch_assist":true,"direct_move":true,"portrait":false,"edge":0.,"vertical_edge":0.}
var state="live"
var _browser=null
var _touch:Controls
var _carry=0.
var game:Round
var frame:Dictionary
var failures:=0
var returned:=0
var blind:=0

func check(ok:bool,label:String):
	if ok:return
	if failures<6:printerr(label)
	failures+=1

func exercise(seed_n:int,drag:int,reverse:=false):
	game=Round.new({"size":2,"seed":seed_n,"level":46,"auto":false,"points":7})
	game.live_match=true
	game.reading=true
	_touch=Controls.new()
	var phone=Handset.new()
	phone._target=weakref(self)
	frame=game.frame()
	var label="seed=%d drag=%d"%[seed_n,drag]
	var transfer:=not reverse and seed_n==637 and drag==0
	var target:=-1
	var first:=-1
	var replies:={}
	var escaped:=false
	var changed:=false
	for tick in (3600 if reverse else 530):
		if tick==0:phone._event(["down",2,650.,319.,-1])
		if tick==3 and drag!=0:phone._event(["move",2,650.+drag,319.,-1])
		if tick==6:phone._event(["up",2,650.+drag,319.,-1,50.])
		_touch.step(self)
		game.tick()
		frame=game.frame()
		if tick==6:check(signf(game.gesture.x)==signi(drag),label+" service input")
		if frame.phase!="play":
			if replies.size()>=4:break
			continue
		if frame.last.kind=="serve":
			var id:int=frame.last.player
			var home:float=game.players[id].home.x
			var age:=roundi((frame.clock-frame.last.at)/Round.STEP)
			if frame.last.team==0 and age<Reader.DELAY:
				for p in game.teams[1]:
					check(not p.lead and p.plan.is_empty(),label+" service preview")
				blind+=1
				continue
			if frame.last.team==1 and not replies.has(frame.legId):
				# Move away from the incoming serve. The partner must wait.
				replies[frame.legId]=[id,signf(home)]
				phone._event(["start",1,1.,0.])
			if frame.last.team==1 and game.players[0].x>2.:escaped=true
			for p in game.teams[frame.receiver]:
				var diagonal:bool=p.home.x*home<0.
				check(p.lead==diagonal and p.plan.get("active",false)==diagonal,
					label+" wrong service court at tick "+str(tick))
				if diagonal and frame.last.team==0:target=p.id
		elif first<0:
			first=tick
			var actor=game.players[frame.last.player]
			check(target>=0 and actor.id==target,label+" partner intercepted service")
			check(actor.act.tip.distance_to(frame.ball.p)<.00002 and
				actor.act.outgoing.is_equal_approx(frame.ball.v),label+" physical impact")
			returned+=1
			print(label," return ",actor.id," tick ",tick," ",frame.last.kind," grip ",frame.last.side,
				" contact ",frame.ball.p," launch ",frame.ball.v)
			if transfer:phone._event(["start",1,-1.,0.])
			elif not reverse:break
		elif transfer and game.players[1].lead:
			changed=true
			print("Rally handoff after ",tick-first," ticks")
			break
	check(first>=0,label+" missing first return")
	if transfer:check(changed,label+" ordinary rally still locked")
	if reverse:
		var servers:={}
		var sides:={}
		for r in replies.values():
			servers[r[0]]=true
			sides[r[1]]=true
		print("Four opposing serves ",replies)
		check(escaped and replies.size()==4 and servers.size()==2 and sides.size()==2,
			label+" both opposing servers from both service courts")

func _initialize():
	for seed_n in [637,869,1]:
		for drag in [0,56,-56]:exercise(seed_n,drag)
	exercise(637,0,true)
	print("Service returns=",returned," unassigned frames=",blind," failures=",failures)
	quit(1 if failures else 0)
