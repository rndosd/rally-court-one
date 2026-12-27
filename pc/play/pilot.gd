extends RefCounted
## Drives the in-court demonstration and the recorded match via input commands.
## Objects and scores are owned by the game. Dropping this driver gives the
## current rally to the player without resetting the shuttle, hand or camera.
var made={}
var aim=Vector2.ZERO
var pressing=0
var reach:=.336
var pending:=-1.
var role:=0
var slot:=0
var move:=Vector2.ZERO
var manual:=false
var trace=[]
var rng:=RandomNumberGenerator.new()
var miss_index:=-1
var feed:int=0
var strategy:=0
const DEMO_SEEDS=[192,26]
const DEMO_LEVELS=[52,51]
const DEMO_TICKS=[2232,1692]
var jumping:=false
var press_jitter:=.0
var latency:=.19
var walk:=-1.
var wobble:=0.
var last_kind:=""
var landed:=0

func _init(mode:int=0,seed_n:=451):
	strategy=mode
	rng.seed=seed_n

func command(g,name:String,value):
	trace.append([roundi(g._real*120),name,value])
	match name:
		"down":g.press(value)
		"up":g.release(value)
		"move":g.steer(value)
		"drag":g.drag(value)
		"jump":g.hop()

func tick(g):
	if g.service_pending:
		if not g.held and g.clock-g.since>.52:
			command(g,"down",1)
		elif g.held and g.clock-g.since>.91:command(g,"up",1)
		return
	if g.phase!="play":return
	var p=g.players[0]
	if g.receiver==1 or not p.lead:
		if not g.automatic:
			var v=Vector2(-p.x,-3.485-p.z)
			command(g,"move",v.normalized() if v.length()>.17 else Vector2.ZERO)
		return
	var m=g._guide(p)
	if m.is_empty():return
	var point:Vector3=m.p
	var own=point.x-p.x
	var side=-1 if own<0. else 1
	if role!=g.leg_id:
		role=g.leg_id
		var ref=[[.75,-.13],[-.88,.61],[.51,-.94],[-.92,.14],[.94,.81],[-.64,-.83],[.86,.78],[-.554,.09]]
		var pair=ref[slot%ref.size()]
		aim=Vector2(pair[0]*117,-pair[1]*96)
		if strategy==0:aim=Vector2.ZERO
		if strategy==2:aim=Vector2(121.*(1 if slot%2 else -1),-102.)
		if strategy==3:aim=Vector2(117.*(-1 if slot%2 else 1),94. if slot%2==0 else -93.)
		if strategy==4:aim=Vector2(132.*g.target_side,-8.)
		slot+=1
		wobble=rng.randf_range(-press_jitter,press_jitter)
		jumping=false
		pressing=0
		reach=(.347 if slot%3 else .24) if strategy>0 else .25
		if strategy>0 and slot%4==2:reach=.506
		pending=.0
		last_kind=g.leg.kind
	var elapsed:float=g._real-g._hit_real
	if elapsed<latency:return
	if not g.automatic:
		var v=Vector2(point.x-clampf(own,-.476,.476)-p.x,point.z-.697-p.z)
		command(g,"move",v.normalized() if v.length()>.224 and not made.has(g.leg_id) else Vector2.ZERO)
	if strategy>0 and not g.leg.high.is_empty() and not jumping and g.rally>1 and slot%3==2:
		var dh=g._until(g.leg.high)
		if dh>.26 and dh<.327 and p.spot().distance_to(Vector2(g.leg.high.p.x,g.leg.high.p.z-.6))<1.3:
			command(g,"jump",true)
			jumping=true
	if not g.held and not made.has(g.leg_id) and m.delta<reach+wobble:
		made[g.leg_id]=true
		var which=side if slot!=miss_index else -side
		command(g,"down",which)
		pressing=which
		pending=aim.length()
	if g.held:
		if pending>.0:
			var delta=aim.normalized()*minf(pending,7.7)
			command(g,"drag",delta)
			pending-=delta.length()
		var lead=lerpf(.078,.122,smoothstep(.012,.365,g.clock-g.down_at))
		if m.delta<lead+wobble+.006:command(g,"up",pressing)
