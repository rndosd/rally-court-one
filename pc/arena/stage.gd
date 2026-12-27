extends Node3D
const Park=preload("res://park/venue.gd")
const Runner=preload("res://athlete/runner.gd")
const Gear=preload("res://gear/racket.gd")
const Bird=preload("res://gear/shuttle.gd")
const Hold=preload("res://gear/toss.gd")
const View=preload("res://arena/view.gd")
const Stroke=preload("res://arena/stroke.gd")
var park:=Park.new()
var cam:=Camera3D.new()
var racket:=Gear.new()
var shuttle:=Bird.new()
var _close_finish:Material=shuttle.feather.material_override
var _flight_finish:=ShaderMaterial.new()
var left:=Hold.new()
var runners:=[]
var view:=View.new()
var stroke:=Stroke.new()
var size:=0
var enhanced:=true
var clarity:=true
var team:int
var clock:=0.
var grip_origin:=Vector3.ZERO
var cap:=Vector3.ZERO
var grip_at:=-9.
var delta_pitch:=0.
var delta_yaw:=0.
var last_i:=-1
var field_of_view:=65.
var show_board:=true

func _init():
	name="OnCourt"
	_flight_finish.shader=preload("res://arena/flight_feathers.gdshader")
	# Both baselines fit inside 14 m. Keep the entire court in a single
	# shadow map with room for the backswing and the far fence.
	park.sun.directional_shadow_mode=DirectionalLight3D.SHADOW_ORTHOGONAL
	park.sun.directional_shadow_max_distance=18.
	add_child(park)
	cam.name="Eyes"
	cam.set_perspective(field_of_view,.036,60.)
	cam.current=true
	add_child(cam)
	add_child(shuttle)
	add_child(left)
	add_child(racket)

func roster(f:Dictionary):
	if f.size==size:return
	for player in runners:
		remove_child(player)
		player.queue_free()
	runners=[]
	size=f.size
	for i in range(1,f.players.size()):
		var athlete=Runner.new(i,f.players[i].team)
		add_child(athlete)
		runners.append(athlete)

func reset():
	view.reset()
	stroke.reset()
	grip_at=-9.
	delta_pitch=.0
	delta_yaw=.0
	last_i=-1

## Advance the player's head and hand at the physics rate. Drawing is separate.
func advance(f:Dictionary,dt:float):
	view.update(f,dt)
	stroke.update(f,view,dt)
	if f.eye.serving:
		var p=f.players[0]
		grip_origin=Vector3(p.x-.145,1.308,-p.z-.626)
		grip_at=f.clock

func snapshot()->Dictionary:
	return {"v":view.snapshot(),"s":stroke.snapshot(),"grip":grip_origin,"since":grip_at}

static func board_line(f:Dictionary)->String:
	var e:Dictionary=f.eye
	if f.phase=="serve":
		if e.target!=0:return ("왼쪽" if e.target<0 else "오른쪽")+"   ·   75 cm"
		if e.warmup:return "준비   ·   %d / 3"%(e.tries+1)
		if e.practice:return "준비  ·  %02d / 10"%mini(e.tries+1,10)
		if f.serverId==0:return "내 서브"
		return "파트너 서브" if f.server==0 else "상대 서브"
	if f.phase=="point" or f.phase=="end":
		if e.target!=0:return "코스 적중  %d / %d"%[e.placed,e.tries]
		if e.practice:return "리턴  %d / %d"%[e.wins,e.tries]
		if f.phase=="end":return "경기 종료"
		return "우리 득점" if f.dead.winner==0 else "상대 득점"
	if f.last!=null:
		if e.note not in ["서브","클리어","언더 클리어","드라이브","스매시","드롭","헤어핀","슈퍼 세이브"]:return e.note
		return "%s   %d km/h"%[e.note,e.speed]
	return "경기 준비"

const NEAR=2.05
const FAR=8.51
const MAGNIFY=1.79

# Ease in log distance so the angular diameter keeps growing as the bird
# approaches. Across the main interval a 1% decrease in range increases its
# projected span by at least 0.5%. Keep real scale throughout contact.
static func flight_scale(d:float)->float:
	if d<=NEAR:return 1.
	if d>=FAR:return MAGNIFY
	var u:=log(d/NEAR)/log(FAR/NEAR)
	const EDGE=.15
	var t:=u-EDGE*.5
	if u<EDGE:t=u*u/(2.*EDGE)
	elif u>1.-EDGE:t=1.-EDGE-(1.-u)*(1.-u)/(2.*EDGE)
	return pow(MAGNIFY,t/(1.-EDGE))

func draw(f:Dictionary,record:Dictionary={}):
	roster(f)
	clock=f.clock
	var v=record.v if not record.is_empty() else view.snapshot()
	var s=record.s if not record.is_empty() else stroke.snapshot()
	cam.fov=field_of_view
	cam.transform=Transform3D(v.basis,v.position)
	park.scoreboard.visible=show_board
	park.refresh(f,board_line(f),"훈련" if f.eye.practice else ("단식" if size==1 else "복식"))
	for i in runners.size():
		var runner=runners[i]
		var p:Dictionary=f.players[i+1]
		runner.render(p,f)
		var d=cam.position.distance_to(runner.position+Vector3.UP*1.21)
		runner.visible=d>.527
	shuttle.position=View.world(f.ball.p)
	var d=cam.position.distance_to(shuttle.position)
	var factor=flight_scale(d) if enhanced else 1.
	var finish:Material=_flight_finish if enhanced and d>NEAR else _close_finish
	if shuttle.feather.material_override!=finish:shuttle.feather.material_override=finish
	if f.ball.grounded:shuttle.position.y=maxf(shuttle.position.y,.025*factor)
	shuttle.scale=Vector3.ONE*factor
	var n=View.world(f.ball.n).normalized()
	var spin=clock*11.49
	if f.ball.held:spin=.22
	elif f.ball.grounded:spin=minf(clock,f.since+.17)*11.49
	shuttle.quaternion=Quaternion(Vector3.UP,n)*Quaternion(Vector3.UP,spin)
	shuttle.visible=d>.23
	# The contour shader discards the whole pass below 2.5 metres.
	shuttle.set_contrast(enhanced and d>2.5)
	racket.set_pose(s.sweet,s.axis,s.face,s.elbow,s.back,s.squeeze)
	racket.set_flex(s.bend,s.dip,s.offset)
	var since:float=record.since if not record.is_empty() else grip_at
	var where:Vector3=record.grip if not record.is_empty() else grip_origin
	if f.eye.serving or clock-since<.096:
		var r:float=f.eye.toss if f.eye.serving else .87+1.65*maxf(0.,clock-since)
		left.set_pose(where,cam.position,r)
	else:left.visible=false

func render(f:Dictionary,dt:float):
	advance(f,dt)
	draw(f)
