extends RefCounted
## Retarget one recorded whole stroke at a time, in metres and court seconds.
## The 21-node take has a pelvis but no root path, racket, or contact time.
## The game owns the planted shoes, actual contact and final string plane.
const Takes=preload("res://athlete/takes.gd")
const Flight=preload("res://play/flight.gd")
const UP=Vector3.UP

static func ramp(a:float,b:float,t:float)->float:
	return Flight.ramp(a,b,t)

static func node(row:PackedVector3Array,j:int,frame:int,u:float)->Vector3:
	var i:=frame*Takes.NODES+j
	return row[i].lerp(row[i+Takes.NODES],u)*.001

static func frame_from(across:Vector3,up:Vector3)->Basis:
	var x:=across.normalized()
	var z:=x.cross(up).normalized()
	return Basis(x,z.cross(x),z)

static func leg(data:PackedVector3Array,index:int)->Vector3:
	var arm:=data[index+1]-data[index]
	var axis:=(data[index+2]-data[index]).normalized()
	return arm.slide(axis).normalized()

static func sample(t:float,lead:float,clear:bool,height:float,air:float)->Dictionary:
	var available:=ramp(.095,.180,lead)
	var fade:=ramp(-lead,-minf(.090,lead*.42),t)*(1.-ramp(.115,.24,t))
	var mix:=available*fade
	if mix<=.0001:return {}
	# Align peak extension just before contact. These are game offsets.
	var phase:=t+(.025 if clear else .017)
	var index:=clampf(Takes.CENTER+phase*Takes.RATE,0.,Takes.FRAMES-1.)
	var i:=mini(floori(index),Takes.FRAMES-2)
	var raw:=Takes.clear_take if clear else Takes.drive_take
	var yaw:=-.035 if clear else .761
	var face:=Basis(UP,yaw)
	var data:=PackedVector3Array()
	data.resize(Takes.NODES)
	for j in Takes.NODES:
		data[j]=face*node(raw,j,i,index-i)
	var hips:=frame_from(data[1]-data[4],UP)
	var spine:Vector3=(data[7]+data[8]+data[9]*2.+data[10]*2.)/6.
	var neck:=data[12]-data[10]
	var shoulder:Vector3=(data[14]-data[18])*.85+(data[13]-data[17])*.15
	var chest:=frame_from(shoulder,spine)
	var support:=(data[3]+data[6])*.5
	var lengths:=.5*(data[1].distance_to(data[2])+data[2].distance_to(data[3])
		+data[4].distance_to(data[5])+data[5].distance_to(data[6]))
	var extension:=clampf(-support.y/lengths,.74,.968)
	var root_height:=.091+.883*extension
	# Lunge depth and airborne scissor remain specific to this court.
	var legs:=mix*(1.-ramp(.028,.19,air))*ramp(.97,1.31,height)
	return {"mix":mix,"load":legs,"hips":hips,"chest":chest,
		"roll":clampf(-atan2(neck.x,neck.y),-.29,.29),
		"root":Vector3(-support.x,root_height,-support.z),
		"knee":[leg(data,4),leg(data,1)],
		"upper":(data[15]-data[14]).normalized(),"lower":(data[16]-data[15]).normalized(),
		"off_arm":(data[19]-data[18]).normalized(),"off_fore":(data[20]-data[19]).normalized()}

static func place(q:Dictionary,c:Dictionary,t:float,handle:float,carpus:Vector3,shaft:float):
	# The swing plane still has an elbow circle around the shoulder-wrist
	# line. Match its pole even when both the hand and racket are fixed.
	var wrist:Vector3=q.wrist
	var h:Vector3=q.shoulder
	var line:Vector3=(wrist-h).normalized()
	var elbow:Vector3=q.elbow-h
	var bend:=elbow.slide(line)
	var projected:Vector3=c.upper.slide(line)
	if bend.length_squared()>.0001 and projected.length_squared()>.0001:
		var turn:=atan2(line.dot(bend.cross(projected)),bend.dot(projected))
		var fade:=ramp(.0,.32,minf(bend.length()/.31,projected.length()))
		var pole:=sin(turn)*.55*float(c.mix)*fade
		q.elbow=h+elbow.rotated(line,pole)
	# Keep the approach, the contact and the first four departing samples
	# identical to the in-game racket constraint. Move the arm and shaft
	# together toward the recorded directions outside this short interval.
	var ease:=1.-ramp(-.114,-.034,t) if t<0. else ramp(.035,.151,t)
	var weight:=ease*.58*float(c.mix)
	if weight<=0.:return
	var upper:Vector3=(q.elbow-h).normalized()
	var lower:Vector3=(wrist-q.elbow).normalized()
	var a:Vector3=upper.lerp(c.upper,weight).normalized()
	var b:Vector3=lower.lerp(c.lower,weight).normalized()
	q.elbow=h+a*.31
	q.wrist=q.elbow+b*.281
	q.palm=Basis(Quaternion(lower,b).slerp(Quaternion.IDENTITY,.56))*q.palm
	q.racket=q.palm*Basis(UP,-handle)
	q.grip=q.wrist-q.palm*carpus
	q.tip=q.grip+q.palm.y*shaft
