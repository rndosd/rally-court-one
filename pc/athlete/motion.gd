extends RefCounted
## Sample a stroke in body space, then solve both feet, shoulder, elbow,
## wrist and grip around this frame's physical target. No history is required.
const Elbow=preload("res://athlete/elbow.gd")
const Capture=preload("res://athlete/capture.gd")
const Flex=preload("res://athlete/underhand.gd")
const Smash=preload("res://athlete/overhead.gd")
const BANK=preload("res://athlete/bank.res")
const CARPUS:=Vector3(0.038,-0.046,0.052)
# Midpoint between distal thumb and index joints in the closed off-hand.
const PINCH:=Vector3(0.02232,0.12556,0.05492)
const FEATHER_GRIP:=0.064
const SHAFT:=0.494
const UPPER:=0.31
const LOWER:=0.281
const UP:=Vector3.UP
const DOWN:=Vector3.DOWN
const REFERENCE:=Vector3(0,0.6,-0.8)
const STANDARD:=Vector3(0.5061,0.9774,-0.2269)
const READY:=Vector3(1.8326,0,0)
const Flight=preload("res://play/flight.gd")
const Body=preload("res://play/body.gd")

static func ramp(a:float,b:float,x:float)->float:
	return Flight.ramp(a,b,x)

static func curve(t:float,a:float,b:float,c:float,d:float)->float:
	return ramp(a,b,t)*(1-ramp(c,d,t))

static func local(p:Dictionary,v:Vector3)->Vector3:
	return Vector3((v.x-p.x)*p.f,v.y,(p.z-v.z)*p.f)

static func blend(a:Vector3,b:Vector3,w:float)->Vector3:
	var axis:=a.cross(b)
	var n:=axis.length()
	if n<0.0001:return a
	return a.rotated(axis/n,atan2(n,a.dot(b))*w).normalized()

static func peak(a:float,b:float,span:float)->float:
	var r:=maxf(0.0,span-absf(a-b))
	return maxf(a,b)+r*r/(4*span)

static func hinge(a:Vector3,b:Vector3,hint:Vector3,l:float,m:float)->Vector3:
	var diff:=b-a
	var d:=maxf(0.001,diff.length())
	var axis:=diff/d
	var k:=clampf((l*l+d*d-m*m)/(2*d),0.02,d-0.012)
	var r:=sqrt(maxf(.0,l*l-k*k))
	var pole:=hint.slide(axis)
	if pole.length_squared()<0.0001:pole=Vector3(0.1,-0.7,0.8).slide(axis)
	return a+axis*k+pole.normalized()*r

static func read(rows:PackedVector3Array,at:float,field:int)->Vector3:
	var cursor:=clampf(45.0+60.0*at,0.0,89.9999)
	var k:=int(cursor)
	return rows[k*7+field].lerp(rows[k*7+7+field],cursor-k)

static func basis_from_axis(v:Vector3,q:Vector3)->Basis:
	return Basis(v.cross(q).normalized(),q.slide(v).normalized(),-v)

## The forearm, fist and rigid racket form a virtual link. Invert its
## squared length analytically to determine shaft tilt. This preserves
## the wrist position on the handle even on a rushed backhand.
static func swing(q:Dictionary,angles:Vector3,handle:float):
	var line:Vector3=q.tip-q.shoulder
	var distance:=maxf(0.05,line.length())
	var aim:=line/distance
	var reach:=-peak(-1.10,-peak(0.438,distance,0.05),0.052)
	q.shoulder+=aim*(distance-reach)
	var spin:=Quaternion(REFERENCE,aim)
	var pole:=spin*Vector3(sin(angles.x),-0.8*cos(angles.x),-0.6*cos(angles.x))
	var radial:=spin*Vector3(sin(angles.z),0.8*cos(angles.z),0.6*cos(angles.z))
	var flat:=Vector3(-0.013,0.0,-0.066).normalized()
	var dot:=-LOWER*flat.dot(CARPUS)
	var h:=SHAFT-CARPUS.y
	var neutral:=atan2(dot,LOWER*h)
	var base:=LOWER*LOWER+h*h+CARPUS.x*CARPUS.x+CARPUS.z*CARPUS.z
	var diameter:=2.0*Vector2(dot,LOWER*h).length()
	var cap:=deg_to_rad(sqrt((1.148-reach)/0.000045)-5)
	var bend:=-peak(-angles.y,-cap,deg_to_rad(6))
	var length:=-peak(-sqrt(base+diameter*cos(bend-neutral)),-reach-UPPER+0.018,0.026)
	var tilt:=neutral+acos(clampf((length*length-base)/diameter,-1,1))
	var along:=(UPPER*UPPER+reach*reach-length*length)/(2*reach)
	var radius:=sqrt(maxf(0.0,UPPER*UPPER-along*along))
	q.elbow=q.shoulder+aim*along+pole*radius
	var forward:=flat*sin(tilt)+UP*cos(tilt)
	var virtual:=(UP*SHAFT-CARPUS+forward*LOWER).normalized()
	var dir:Vector3=(q.tip-q.elbow).normalized()
	radial=Quaternion(aim,dir)*radial
	var palm:=basis_from_axis(dir,radial)*basis_from_axis(virtual,UP).transposed()
	q.palm=palm
	q.racket=palm*Basis(UP,-handle)
	q.grip=q.tip-palm.y*SHAFT
	q.wrist=q.grip+palm*CARPUS

# When the natural clip would meet a cross-court pass edge-on, let
# the wrist and the forearm turn together. Constrain the new wrist to
# the shoulder's reach sphere. Start with the clip's own elbow plane.
static func present(q:Dictionary,plane:Vector3,w:float,reverse:bool,turn:float,pickup:bool,bias:Vector3):
	var lever:=UP*SHAFT-CARPUS
	var radius:=lever.length()
	var normal:=Basis(UP,-q.handle).z
	var offset:=normal.dot(lever)/radius
	var arm:Vector3=q.tip-q.shoulder
	var length:=arm.length()
	var forward:=arm/length
	var former:Vector3=(q.tip-q.wrist).normalized()
	# A near-axial approach has no stable projection in the string plane.
	# Carry the stroke's intended shaft direction through that pole.
	var tangent:=(former+.22*forward+bias).slide(plane)
	if tangent.length_squared()<.00001:return
	var goal:=tangent.normalized()*sqrt(1.-offset*offset)+plane*offset
	var room:=UPPER+LOWER-.021
	var edge:=(length*length+radius*radius-room*room)/(2.*length*radius)
	edge=clampf(minf(edge,forward.dot(former)),-1.,1.)
	if goal.dot(forward)<edge:
		var flat:=goal.slide(forward)
		if flat.length_squared()<.00001:return
		goal=forward*edge+flat.normalized()*sqrt(1.-edge*edge)
	var pull:=turn*(1.-.59*ramp(.31,.125,(arm-goal*radius).length()))
	var spoke:=former.lerp(goal,pull*w).normalized()
	var palm:Basis=Basis(Quaternion(former,spoke))*q.palm
	var face:=palm*normal
	var along:=face.slide(spoke).dot(plane)
	var side:=face.cross(plane).dot(spoke)
	# Stay on the same playing face during pronation. The other
	# face is used for a low backhand and a forehand drive.
	var spin:=atan2(side,along)
	if reverse:
		# Measure about a biased axis to keep the wrap at ±PI away
		# from the approach on a low, rising drive.
		var relative:=Vector2(along,side).rotated(-1.)
		spin=1.+atan2(relative.y,maxf(.14,relative.x))
	spin=clampf(spin,-1.80,2.22 if reverse else 1.8)
	palm=Basis(spoke,spin*w)*palm
	var grip:Vector3=q.tip-palm.y*SHAFT
	var wrist:=grip+palm*CARPUS
	var target:Vector3=wrist-q.shoulder
	var d:=target.length()
	# At a singular hinge retain the unmodified, valid swing.
	if d<UPPER-LOWER+.005 or d>=UPPER+LOWER:return
	var axis:=target/d
	var old:Vector3=(q.wrist-q.shoulder).normalized()
	var hint:Vector3=Quaternion(old,axis)*(q.elbow-q.shoulder)
	if pickup:hint+=(Vector3(0.,-.15,.22)-.41*palm.y)*w
	hint=hint.slide(axis)
	if hint.length_squared()<.00001:return
	var k:=(UPPER*UPPER-LOWER*LOWER+d*d)/(2.*d)
	q.elbow=q.shoulder+axis*k+hint.normalized()*sqrt(maxf(0.,UPPER*UPPER-k*k))
	q.palm=palm
	q.racket=palm*Basis(UP,-q.handle)
	q.grip=grip
	q.wrist=wrist

static func prepare(p:Dictionary,g:Dictionary)->float:
	# A far-side split stance can follow a visible contact. Never time the
	# guard from the other team's queued swing, release or serve countdown.
	if p.team==1 and not p.human:
		if g.phase!="play" or not g.last or g.last.team!=0:return 0.0
		return curve(g.clock-g.last.at,0.125,0.190,0.235,0.350)
	var w:=0.0
	if g.phase=="serve" and p.team!=g.server:
		w=ramp(0.84,0.09,g.serveTime-g.clock)
	for other in g.players:
		if other.team==p.team or not other.act:continue
		var a:Dictionary=other.act
		if a.kind in ["serve","swing","dive"]:
			w=maxf(w,curve(g.clock,a.start,a.at,a.at+0.061,a.at+0.276))
	return w

static func pressure(anchor:Vector3,waist:Basis,leg:Dictionary,side:float)->Vector3:
	var foot:Basis=leg.shoe
	var guide:=waist.slerp(Basis(UP,leg.yaw),.61)*Vector3(side*.29,0.,-1.)
	var knee:=hinge(anchor+leg.origin,leg.ankle,guide,.443,.440)
	var shin:Vector3=(knee-leg.ankle).normalized()
	var angle:=shin.angle_to(foot.y)
	var danger:=peak(.0,angle-deg_to_rad(52.0),.07)
	var back:=(-shin).slide(UP).normalized()
	return (UP*0.167+back*0.187)*danger

static func feet(q:Dictionary,p:Dictionary,hop:float,low:float,land_age:float=4.,take:Dictionary={}):
	var feet_data:PackedVector3Array=p.feet
	var waist:Basis=q.waist
	var legs:=[]
	var load:=curve(land_age,-0.13,-.015,0.142,0.292)
	for i in 2:
		var angle:Vector3=feet_data[2+i]
		var shoe:=Basis.from_euler(angle)
		var ankle:=feet_data[i]+UP*hop
		var sole:=ankle-shoe*Vector3(0,0.091,0.006)
		# Footwork has already raised the ankle over the heel/toe
		# patch. A second pitch offset here would lift a planted shoe.
		sole.y=maxf(sole.y,-.0006)
		var root:=waist*Vector3((2*i-1)*0.103,0,0)
		legs.append({"ankle":ankle,"sole":sole,"shoe":shoe,"yaw":angle.y,"origin":root})
	var anchor:Vector3=q.anchor
	# Never move a plant to make the knee fit. Yield at the hip first.
	for n in 2:
		for leg in legs:
			var d:Vector3=leg.ankle-leg.origin-anchor
			d.y=0.0
			var room:=0.577+0.04*low
			if d.length()>room:anchor+=d.normalized()*(d.length()-room)
	if load>0.:
		# Reach down with the left leg, absorb the landing on that
		# support, then push off. The stance stays within leg reach below.
		var stance:=lerpf(0.946,0.84,ramp(-.012,0.052,land_age))
		stance+=0.054*ramp(0.052,.139,land_age)
		var support:=peak(anchor.y-hop,stance,.027)
		anchor.y=lerpf(anchor.y,support+hop,load)
	var saving:bool=p.team==1 and not p.human and low>.0 and hop==0. and p.act.get("kind","")=="swing"
	for iteration in (3 if saving else 1):
		if iteration>0:
			var l:=pressure(anchor,waist,legs[0],-1.)
			var r:=pressure(anchor,waist,legs[1],1.)
			var load_leg:=l.length()+r.length()
			if load_leg<.00001:break
			var pressure_step:=((l*l.length()+r*r.length())/load_leg).limit_length(0.0370)
			anchor+=pressure_step*ramp(.0,.12,low)
		for leg in legs:
			var d:Vector3=leg.ankle-leg.origin-anchor
			var top:float=leg.ankle.y-leg.origin.y+sqrt(maxf(0.195,0.877*0.877-d.x*d.x-d.z*d.z))
			anchor.y=-peak(-anchor.y,-top,0.025)
	for i in 2:
		var leg:Dictionary=legs[i]
		leg.hip=anchor+leg.origin
		var pole:=Vector3(0.29*(i*2-1),0,-1)
		var guide:=waist.slerp(Basis(UP,leg.yaw),0.61)*pole
		if p.team==1 and not p.human and (hop>0. or p.landing>0. or load>0.):
			# Both thighs pass through the same forward plane during a
			# scissor. Fade back to the shoe axes while absorbing the landing.
			var gather:=maxf(ramp(.0,.21,hop),.54*p.landing)
			gather=maxf(gather,load)
			var knee_lane:=Basis(UP,.43*waist.get_euler().y+.09*leg.yaw)
			guide=guide.lerp(knee_lane*Vector3.FORWARD,gather)
		if saving and i==1 and p.act.side>0.:
			var corner:=ramp(.67,.31,p.act.tip.y)*ramp(.0,.42,low)
			guide=guide.lerp(Vector3(0.28,0.,-1.),corner*0.93)
		if saving and i==1 and p.act.side<0.:
			var out:=ramp(.86,.49,p.act.tip.y)*ramp(.0,.61,low)
			guide=guide.lerp(Vector3(.53,.0,-1.),out*0.87)
		if take:
			guide=guide.lerp(take.knee[i],.27*take.load)
		leg.knee=hinge(leg.hip,leg.ankle,guide,0.443,0.440)
		if leg.knee.y<0.085:
			# Rotate the bend plane about the hip-ankle line until the
			# kneecap clears the surface, preserving both bone lengths.
			var axis:Vector3=(leg.ankle-leg.hip).normalized()
			var mid:Vector3=leg.hip+axis*axis.dot(leg.knee-leg.hip)
			var radial:Vector3=leg.knee-mid
			var up:=UP.slide(axis)
			if up.length()>0.0001:
				var x:=clampf((0.085-mid.y)/(up.length()*radial.length()),-1,1)
				var side:=up.cross(axis).normalized()
				if side.dot(radial)<0:side=-side
				leg.knee=mid+radial.length()*(side*sqrt(maxf(0,1-x*x))+up.normalized()*x)
	q.legs=legs
	q.anchor=anchor

static func watch(v:Vector3,focused:=false)->Vector2:
	if focused:
		# Keep a small angular dead radius around the face. A body shot
		# can pass just inches from the eye line in a single fixed tick.
		var depth:=Vector2(.34,maxf(0.,-v.z)).length()
		return Vector2(clampf(atan2(v.y,Vector2(v.x,depth).length()),-.75,1.),
			clampf(atan2(-v.x,depth),-1.16,1.16))
	var z:=Vector2(0.68,maxf(0,-v.z)).length()
	return Vector2(clampf(atan2(v.y,Vector2(v.x*0.73,z).length()),-0.62,0.87),clampf(atan2(-v.x,z),-0.98,0.98))

# The bank has high forehands and low backhands. Select the action first,
# then adapt its path to the grip without swapping the hand on the rig.
static func return_clip(style:String,rel:float)->String:
	match style:
		"smash":return "JumpSmash"
		"lift":return "Lift"
		"clear":return "HighClear" if rel>=1.53 else "Lift"
		"drop":return "Drop" if rel>=1.53 else "NetLunge"
		"net":return "NetLunge"
	return "Drive"

# Carry the head forwards through the cork even on a short backhand.
# This is the hitter's own swing plane. It only needs the contact and
# chosen stroke, never a simulated exit velocity, landing or other input.
static func swing_plane(a:Dictionary,p:Dictionary)->Vector3:
	var tip:Vector3=a.tip
	var depth:=absf(tip.z)
	var pitch:=0.07
	# A short cross-court touch can angle farther off the forward
	# axis than a deep drive. Only the hitter's own plan is available.
	var short:bool=a.style in ["net","drop"]
	var cut:=1.4 if short else .56
	var plant:=float(a.get("base",1.))
	var span:=depth+(2.55-.9*plant if short else 3.8)
	var lateral:=clampf((a.get("aimX",0.)*lerpf(1.5,2.15,plant)-tip.x)*p.f/span,-cut,cut)
	if short:lateral*=lerpf(.83,1.,ramp(.0,.63,plant))
	match a.style:
		"smash":
			pitch=-clampf((tip.y-1.5)*0.26,0.07,0.29)
		"clear","lift":
			pitch=clampf(.40-.085*(tip.y-1.2)+.46*ramp(5.5,.45,depth),.34,1.02)
		"net":
			# Crossing the court lengthens the pass over the tape.
			# A balanced net reply from deeper in court needs a steeper entry.
			var run:=maxf(.67,depth)*sqrt(1.+lateral*lateral)
			pitch=clampf(atan2(1.705-tip.y,run)+.1+.12*ramp(.75,1.55,depth)*plant,.14,1.03)
		"drop":
			pitch=clampf((1.93-tip.y)/maxf(1.,depth)+.155,.11,.36)
		"drive":
			pitch=clampf((1.71-tip.y)/maxf(1.,depth)+.03,-.07,.48)
	return Vector3(lateral,0.,-1.).normalized()*cos(pitch)+Vector3.UP*sin(pitch)

# The head is the last link to accelerate. Its speed peaks just before
# impact. A compact drive uses a shorter lever than a full clear. The net
# and drop retain the slower guiding touch.
static func stroke_travel(style:String,age:float)->float:
	var reach:=.0
	var rate:=.027
	match style:
		"smash":reach=.392
		"clear":reach=.315
		"drive":
			reach=.23+.01*ramp(-.027,-.0083,age)
			rate=.022
		"lift":reach=.216
		_:return .32*(1.-exp(3.*age/.32))
	return reach*(tanh(.014/rate)-tanh((age+.014)/rate))

# Integrate a ramp up, constant speed, and a longer braking phase.
# Enter and leave the sweep with zero blend velocity. A smoothstep
# concentrated too much of the displacement into the middle of the arc.
static func sweep_progress(u:float)->float:
	const RISE:=.10
	const BRAKE:=.26
	var start:=minf(u,RISE)
	var end:=maxf(0.,u+BRAKE-1.)
	var distance:=start*start/(2.*RISE)+(u-start)-end*end/(2.*BRAKE)
	return distance/(1.-.5*(RISE+BRAKE))

static func solve(p:Dictionary,g:Dictionary)->Dictionary:
	var a:Dictionary=p.act if p.act!=null else {}
	var t:float=g.clock
	var age:float=t-a.at if a else 2.0
	var lead:float=maxf(a.at-a.start,0.01) if a else 0.1
	var kind:String=a.get("kind","")
	var style:String=a.get("style","")
	var side:float=a.get("side",1.0)
	var serve:=kind=="serve"
	var passing:bool=g.phase=="serve" and g.serverId==p.id
	var coach:bool=passing and g.get("eye",{}).get("practice",false)
	var toss:float=t-g.serveTime+0.855
	var miss:=kind=="miss"
	var dive:=kind=="dive"
	var strike:=kind=="swing" or miss or dive
	var active:=strike or serve
	var interrupted:=kind=="bump"
	var dst:=local(p,a.tip) if a.has("tip") else Vector3(side*0.68,1.14,-0.79)
	var rel:float=a.tip.y-a.get("air",0.0) if a.has("tip") else 1.14
	var high:=ramp(1.53,1.96,rel) if strike and side>0 else 0.0
	var low:=ramp(1.31,0.6,rel) if strike else 0.0
	var under:=ramp(1.56,0.95,rel) if kind=="swing" and side>0 else 0.0
	var pulse:=sin(t*4.15+p.id*0.91)
	var gait:Vector3=p.feet[5]
	var shift:Vector3=p.feet[4]
	var hop:float=p.y
	var power:float=p.ready
	var aim:float=p.back
	var raised:float=p.high*power
	var wind:=curve(age,-lead,-lead*0.48,-lead*0.46,0.014) if active else 0.0
	var reach:=curve(age,-minf(lead,0.13),0.0,0.018,0.202) if active else 0.0
	var contact:=curve(age,-minf(lead,0.092),0.0,0.0,0.111) if active else 0.0
	var follow:=curve(age,-0.01,0.119,0.148,0.337) if active else 0.0
	var finish:float=minf(a.end-a.at,0.34) if a else 0.34
	var use:=curve(age,-lead,-minf(lead*0.10,0.065),0.105,finish) if active else 0.0
	if dive:
		contact=curve(age,-minf(lead,0.162),0.0,0.0,0.148)
	var rush:=1.0-ramp(0.082,0.239,lead)
	var lunge:=curve(age,-minf(lead,0.165),0.019,0.063,0.317)*low if strike else 0.0
	var dive_down:=curve(age,-lead,0.113,0.271,0.646) if dive else 0.0
	var guard:=prepare(p,g)*(1-use)
	var end:bool=g.phase in ["point","end"]
	var rest:=ramp(0.084,0.583,t-g.since) if end else 0.0
	if g.phase=="point":rest*=1-ramp(1.06,1.46,t-g.since)
	var wait:=float(passing)
	if passing:wait=curve(t,g.since,g.since+0.29,g.serveTime-0.142,g.serveTime)
	if coach:
		wait=curve(t,g.since,g.since+0.17,g.serveTime-0.79,g.serveTime-0.34)
		if g.since<0.001:wait=1.0-ramp(0.065,0.515,toss)
	var running:=gait.z*(1-ramp(0.0,0.32,hop))
	var pump:=gait.y*running
	var tracking:float=aim*power
	# Shift weight towards the cork as the left hand crosses the body.
	# Keep the reach through release, then ease back into the follow-through.
	var offering:=curve(age,-0.417,-0.144,-0.121,0.095) if serve and not p.human else 0.0
	var unbalance:=curve(age,-lead,-0.025,0.07,0.32) if interrupted else 0.0
	# The defender commits in court coordinates. Keep this a weight shift
	# over the planted feet, leaving travel and the timing of the step to
	# footwork. Hand the body back to the stroke before impact.
	var planted:=(1.0-ramp(0.0,0.16,hop))*(1.0-use)*(1.0-unbalance)*(1.0-rest)*(1.0-wait)
	var lean:Vector2=p.get("lean",Vector2.ZERO)
	lean=lean.limit_length()*planted
	var lateral:float=lean.x*p.f
	var forward:float=lean.y*p.f
	var loaded:=lean.length()
	var brake:=clampf(p.get("brake",0.0),0.0,1.0)*planted
	var idle:=Vector3(-0.249-0.095*guard-0.056*running+0.17*rest+0.021*pulse,
		0.12+0.61*gait.x-0.14*pump+0.054*pulse,0.068*gait.x)
	idle+=Vector3(0.238,-0.71,-0.136)*raised*(1-aim)
	idle.y+=0.44*tracking
	idle.x-=0.08*(power-raised)
	idle.y-=0.73*wait
	idle.x+=0.148*wait
	var rival:bool=p.team==1 and not p.human
	if rival:
		# Leave the off-hand in reach of the feathers while swapping service boxes.
		idle.y+=.20*gait.x*(1.-wait)
		# A rear-court shuffle opens the racket shoulder as the hips turn.
		var retreat:=running*ramp(.45,2.8,-p.get("vz",0.)*p.f)*ramp(.03,.52,-gait.x)
		idle.y-=.36*retreat*(1.-wait)
		idle.z+=.048*gait.x
	var choice:="Drive"
	if side<0:choice="NetLunge" if style in ["drop","net"] else ("Lift" if style=="lift" else "DefensiveBlock")
	elif high>0.0:choice="JumpSmash" if style=="smash" else ("Drop" if style=="drop" else "HighClear")
	var opponent:bool=rival and kind=="swing"
	if opponent:
		choice=return_clip(style,rel)
		# Use the ongoing preparation. A player already set on both feet
		# does not need to restart a partial backswing at commitment.
		rush*=1.-.52*power*float(a.get("base",1.))*ramp(.084,.135,lead)
	var mirrored:=opponent and ((side<0 and choice in ["HighClear","JumpSmash","Drop","Drive"]) or (side>0 and choice in ["Lift","NetLunge"]))
	var rows:PackedVector3Array=BANK.get_meta(choice)
	var grip_rows:PackedVector3Array=BANK.get_meta("Drive" if side>0 else "DefensiveBlock") if mirrored else rows
	# Scale the coil to the actual time available. No cue before commitment,
	# and zero influence on the string centre at the physical contact.
	var coil:=curve(age,-lead,-minf(0.128,lead*0.39),-minf(0.085,lead*0.36),0.0) if opponent else 0.0
	var exit_arc:=curve(age,0.0,0.11,0.156,minf(0.31,finish)) if opponent else 0.0
	# On rushed contacts shorten the backswing to protect the elbow.
	coil*=1.0-0.29*rush
	# Only the hitter's measured launch is available, starting on the
	# contact frame. Game Z and body Z have opposite signs.
	var launch:=Vector3.ZERO
	if opponent and age>=0.0 and a.has("outgoing"):
		var v:Vector3=a.outgoing
		launch=Vector3(v.x*p.f,v.y,-v.z*p.f)
	var direction:=launch.normalized()
	var attack:=opponent and choice=="JumpSmash"
	var overhead:=attack and side>0
	# Recruit the trunk before the distal joints. Compress this phase
	# continuously when the opponent reaches the shot late.
	var torso_turn:=curve(age,-minf(.115,lead),-minf(.034,lead*.29),-.025,.098) if overhead else 0.
	var wrist_turn:=curve(age,-minf(.064,lead*.72),-.004,.025,.141) if overhead else 0.
	var scoop:=opponent and choice=="Lift"
	var block:=opponent and choice=="Drive"
	# MultiSenseBadminton, CC0. Prepare a clear higher than a
	# backhand drive. The sensor zero is peak elbow extension
	# speed, so use the ordering rather than the actual timestamps.
	var high_clear:=opponent and choice=="HighClear" and side>0
	var compact_drive:=block and side<0
	# A rushed forehand uses the existing guard. Taking the racket out
	# for a full windup here can reverse it just before the strings meet.
	var short_drive:=ramp(.156,.115,lead) if block and side>0 and age<0. else 0.
	var low_clear:=ramp(.144,.094,lead)*ramp(1.68,1.47,rel) if side>0. and style=="clear" and opponent else 0.
	coil*=1.-0.98*low_clear*ramp(1.12,1.5,rel)
	# At full stretch a late low lift has little room for a separate
	# backswing. Keep the pickup compact before guiding it to the cork.
	var tight:=ramp(.116,.082,lead)*ramp(.72,.42,rel) if scoop else 0.
	coil*=1.-.30*tight
	var plane:=swing_plane(a,p) if opponent else Vector3.ZERO
	var rising:=ramp(.21,.38,asin(plane.y)) if block else 0.
	# Swing cadence is set by the available approach time. On a late
	# command blend from the prepared racket instead of restarting a clip.
	var sample_at:=clampf(age*(1-0.29*rush*ramp(0.0,-0.07,age)),-0.45,0.46)
	var chest_angles:=idle
	var waist_angles:=Vector3(0.016,0.78*gait.x-0.074-0.29*raised*(1-aim),-shift.x*0.52)
	var from_clip:=use if strike else 0.0
	var peak_chest:=read(rows,sample_at,0)
	var peak_waist:=read(rows,sample_at,1)
	if mirrored:
		peak_chest.y*=-1
		peak_waist.y*=-1
	if strike:
		var turn:=lerpf(1.0,0.64,rush*wind)
		peak_chest.y*=turn
		peak_chest.x+=ramp(0.89,1.66,rel)*0.17*(1-high)
		peak_chest.x-=0.168*ramp(0.805,0.372,rel)
		peak_chest.z+=0.122*side*low
		if side<0 and rel>1.44:peak_chest.z+=0.26*reach
		# Blend less of a full-body rotation into the last few ticks
		# of an off-balance reach.
		var posture:=from_clip
		if opponent:posture*=1.-.23*ramp(.137,.081,lead)*(1.-float(a.get("base",1.)))
		if scoop:
			# Keep the pelvis under the current support during a rushed
			# counter-step. Do not wind through the full standing lift.
			var brief:=ramp(.137,.082,lead)*ramp(.45,.71,rel)
			posture*=1.-brief*.22
		if opponent and side<0. and rel<1.53 and style!="drive":
			posture*=1.-0.47*ramp(.138,.082,lead)*(1.-tracking)
		if scoop and side>0. and rel<1.53:
			posture*=1.-0.47*ramp(.125,.084,lead)*ramp(1.38,1.01,rel)*ramp(.78,.91,rel)
		chest_angles=idle.lerp(peak_chest,posture*.92)
		waist_angles=waist_angles.lerp(peak_waist,posture*.74)
	if attack:
		chest_angles+=Vector3(0.094*coil-0.102*exit_arc,0,0.155*coil)
		if overhead:
			# The pelvis leads the chest. Keep the coil until mid-swing
			# and release the elbow late (Appl. Sci. 15, 844, Fig. 5–7).
			var load:=curve(age,-minf(lead,.132),-.072,-.063,-.019)
			chest_angles.y+=.105*torso_turn-.103*load*ramp(.10,.137,lead)
			chest_angles.x-=.145*curve(age,-minf(lead,.117),-.046,-.041,.009)
			waist_angles.y+=.19*curve(age,-minf(.128,lead),-.048,-.04,.068)
			chest_angles.z-=.15*torso_turn
	elif scoop:
		chest_angles.x+=-0.116*coil+0.192*exit_arc
	elif block:
		chest_angles.y*=1.0-0.39*(coil+exit_arc)
		if compact_drive:chest_angles.y+=.085*coil
		chest_angles.x+=rising*(-.11*coil+.12*exit_arc)
	elif high_clear:
		# Release the trunk just before the arm straightens. Avoid
		# adding extra turn to an already full overhead backswing.
		chest_angles.y*=1.-.34*from_clip
		chest_angles.y+=.12*curve(age,-minf(.125,lead),-.045,-.034,.066)*(1.-rush)
	chest_angles.y-=0.37*direction.x*exit_arc
	waist_angles.y-=0.14*direction.x*exit_arc
	chest_angles.x+=0.11*direction.y*exit_arc
	if serve:
		chest_angles=idle.lerp(Vector3(-0.19,-0.528*wind+0.17*follow,-0.08),use)
		chest_angles.x-=0.135*offering
		chest_angles.z-=0.085*offering
	if dive:
		var chase:=atan2(-dst.x,maxf(0.03,-dst.z))
		chest_angles=chest_angles.lerp(Vector3(-1.29,chase+0.35,0),dive_down)
		waist_angles.y=lerpf(waist_angles.y,chase,dive_down)
	if interrupted:
		chest_angles.z+=0.34*unbalance*side
		chest_angles.x+=0.22*unbalance
	# Show the shoulder leading the hips. A wrong-footed defender drops
	# into both knees and folds forward to push back off the loaded leg.
	chest_angles+=Vector3(-0.052*loaded-0.116*forward-0.156*brake,-0.16*lateral,-0.126*lateral)
	waist_angles+=Vector3(-0.045*brake,-0.095*lateral,-0.044*lateral)
	var step:=0.
	if rival:
		# Lead with the planted foot and hips. Let the shoulders keep
		# rotating through the stroke, with a smaller turn on a flat drive.
		var air_turn:=ramp(.04,.31,hop)
		var on_ground:=1.-air_turn
		var heading:=gait.x
		waist_angles.y+=heading*(.22+.33*from_clip)*on_ground
		waist_angles.y=lerpf(waist_angles.y,heading,.67*air_turn)
		chest_angles.y+=heading*(.32*from_clip*on_ground+.20*air_turn)
		waist_angles.z+=.084*air_turn
		# The planted foot keeps its old bearing during a cut. Turn the
		# hips with that foot until the new support comes down. A net
		# lunge leads with the right shoe on either side of the court.
		if opponent and rel<1.38 and absf(a.tip.z)<2.36:
			step=ramp(.1,.43,p.feet[0].z-p.feet[1].z)*curve(age,-lead,0.,.05,.26)
		var running_load:=maxf(running,p.landing*.5)
		var stance:=lerpf(.27*running_load,.43,maxf(lunge,step))*on_ground*(1.-wait)
		if stance>0.:
			var support:=clampf(.5+3.*(p.feet[0].y-p.feet[1].y),.15,.85)
			var toe:=lerpf(p.feet[2].y,p.feet[3].y,lerpf(support,.9,step))
			var pivot:=clampf(toe-waist_angles.y,-.5,.5)*stance
			waist_angles.y+=pivot
			chest_angles.y+=pivot*(.38-.23*from_clip)
		# The backhand mirrors the smash clip, but the airborne scissor
		# still turns the hips the other way. Share a little of that
		# separation after launch, fading back to the step before landing.
		if attack and side<0 and direction!=Vector3.ZERO:
			var unwind:=angle_difference(waist_angles.y,chest_angles.y)
			unwind*=air_turn*curve(age,.034,.13,.18,.287)
			chest_angles.y-=.16*unwind
			waist_angles.y+=.04*unwind
	# Convert the support and scissor into an offset on the same clock
	# as the shoulder, arm, wrist and racket. No preceding pose is cached.
	var short_back:=opponent and side<0. and rel<1.53 and style in ["lift","clear","net","drop"]
	var back_load:=.0
	var back_deep:=ramp(1.47,.295,rel)
	var short_fore:=opponent and side>0. and rel<(1.585 if style=="clear" else 1.53)
	var front:=.0
	var gather_arm:=.0
	var support_arm:=.0
	var advance:=Vector3.ZERO
	if short_fore:
		front=curve(age,-minf(.142,lead),.005,.060,.262)
		var position:=dst
		if a.has("to"):
			position-=Vector3((a.to.x-p.x)*p.f,0.,(p.z-a.to.y)*p.f)
		# Keep a late lunge underneath the player until the lead shoe plants.
		var soften:=maxf(ramp(0.59,.485,rel),float(style=="clear"))
		advance=(dst-position).slide(UP).limit_length(.166)*curve(age,-lead,lerpf(-.031,-.022,soften),-.015,.022)*lerpf(.65,0.43,soften)
		var depth:=position.x-position.z
		advance*=1.-0.300*ramp(1.08,1.32,depth)
		gather_arm=ramp(1.02,.75,depth)*0.550+.60*ramp(1.20,.85,rel)*ramp(1.32,1.10,depth)
		support_arm=curve(age,-lead,-.017,.025,.244)*gather_arm
		chest_angles=chest_angles.lerp(Vector3(-.133,-.428,.211),front)
		chest_angles.z+=.066759*support_arm
		chest_angles.x+=.090712*support_arm
		var deep_lift:=ramp(.70,.43,rel)
		var brace:=curve(age,-lead,-.013,.03,.22)
		var lower_lean:=deep_lift*brace*ramp(.64,.904,depth)
		chest_angles=chest_angles.lerp(Vector3(-0.34,-0.4,-.09),lower_lean)
		waist_angles=waist_angles.lerp(Vector3(.016,-.24,.03),front*.47)
		support_arm*=1.-lower_lean*0.55
		var recoil:=curve(age,-lead,-.018,-.012,.018)*ramp(.54,.97,rel)
		chest_angles.y-=0.01*recoil
		advance+=Vector3(-.027,.0,.037)*recoil
		var folded:=ramp(1.14,.743,depth)
		advance+=Vector3(-.82,.0,.68)*0.019*folded*curve(age,-lead,-.024,-.013,.039)
		support_arm+=0.2*folded*brace
		var short_step:=ramp(1.01,.833,depth)*float(style=="clear")*ramp(.87,1.13,rel)*ramp(1.49,1.32,rel)
		advance+=Vector3(-0.08,0.,0.06)*short_step*curve(age,-lead,-.027,.015,.156)
	if short_back:
		back_load=curve(age,-minf(.172,lead),-.001,.035,0.284)
		var folded:=curve(age,-minf(.138,lead),-.059,.003,.115)
		var cut:=curve(age,-minf(.126,lead),-.001,.032,.245)
		var push:=ramp(-.028,.079,age)
		var low_scoop:=ramp(.697,.256,rel)
		var angle:=lerpf(.59,.82,back_deep)+.055*folded-.115*push
		angle-=0.17*low_scoop
		var press_y:float=lerpf(.132,0.59,back_deep)+.08*folded-.087*push
		press_y+=0.3*low_scoop-.045*folded
		chest_angles=chest_angles.lerp(Vector3(-press_y,angle,.063),back_load)
		waist_angles=waist_angles.lerp(Vector3(-.231*low_scoop,lerpf(.32,.44,back_deep)-.08*push,.021),back_load*.66)
		advance+=Vector3(.026,-.03*back_deep,-.03*back_deep)*cut
		advance+=Vector3(-.026,-0.06,0.031)*low_scoop*cut
	var full:=attack and rel>2.13
	var transfer_pose:Dictionary={}
	if full:
		transfer_pose=Smash.coil(p,a,age,lead,gait,hop)
		chest_angles=idle.lerp(transfer_pose.chest,transfer_pose.turn)
		var base_hips:=Vector3(.016,.78*gait.x-.074-.29*raised*(1.-aim),-shift.x*.52)
		waist_angles=base_hips.lerp(transfer_pose.hips,transfer_pose.turn)
	# Reach on the backhand with the shoulder girdle. A high clear
	# needs headroom for the string bed to face upward.
	var back_high:=ramp(1.91,2.25,rel)*reach if opponent and side<0. and style in ["clear","drop"] else 0.
	chest_angles.x*=1.-.33*back_high
	chest_angles.z+=.17*back_high
	var clear_low:=ramp(2.06,1.905,rel)*curve(age,-minf(.164,lead),-.024,.010,.174) if high_clear and not short_fore else 0.
	clear_low*=1.-0.096*ramp(-.033,.003,age)
	chest_angles.x+=lerpf(.167,0.134,ramp(1.845,1.768,rel))*clear_low
	chest_angles.y-=.142*clear_low
	var chest:=Basis.from_euler(chest_angles)
	var waist:=Basis.from_euler(waist_angles)
	var take:Dictionary={}
	if (high_clear and not short_fore) or compact_drive:
		take=Capture.sample(age,lead,high_clear,rel,a.get("air",0.))
	if take:
		chest=chest.slerp(take.chest,.48*take.mix)
		waist=waist.slerp(take.hips,.47*take.mix)
		chest_angles=chest.get_euler()
	if compact_drive:
		var swing_turn:=curve(age,-lead,-minf(.049,lead*.49),.012,.104)
		chest=Basis(UP,0.24*swing_turn)*chest
		chest_angles=chest.get_euler()
	var anchor:=Vector3(0.009*pulse,0.859+0.011*pulse+hop,0.0)+shift
	anchor.y+=0.054*rest+0.071*high*reach-0.046*guard-0.07*p.landing
	anchor.y-=0.114*lunge+0.088*ramp(0.73,0.21,rel)*reach+0.04*power*(1-use)
	anchor.x+=0.042*side*lunge-0.069*under*reach
	anchor.x+=0.02*offering
	anchor.z-=0.035*offering
	anchor.z+=0.081*wait-0.087*lunge+0.125*under*reach
	anchor+=Vector3(0.078*lateral,-0.029*loaded-0.066*brake,-0.057*forward+0.036*brake)
	if attack:
		anchor+=Vector3(0.023*side,0.038,0.044)*coil+Vector3(-0.026*side,-0.034,-0.037)*exit_arc
		if overhead:anchor+=Vector3(0.,-.092,-.065)*torso_turn
	elif scoop:
		anchor+=Vector3(0.042*side,-0.098,-0.051)*coil+Vector3(0,0.037,-0.021)*exit_arc
	elif high_clear:
		anchor.y+=.085*coil*(1.-rush)
	elif block:
		anchor.z-=0.026*coil
		anchor.y-=.046*coil*rising
	if step>0.:
		# Brake over the front foot after the heel contacts the floor.
		# Let the leg absorb the load before driving back to centre.
		var press:=step*curve(age,-.062,.02,.056,.189)
		var plant:Vector3=p.feet[1]
		anchor+=(plant-anchor).slide(UP).limit_length(.34)*(.10*press)
		anchor.y+=.048*step*coil-.022*press*ramp(.33,.81,rel)
	if dive:
		anchor.y=lerpf(anchor.y,0.348,dive_down)
	if full:
		var home:=Vector3(.009*pulse,.859+.011*pulse+hop-.07*p.landing-.04*power,0.)+shift
		anchor=home.lerp(transfer_pose.root,transfer_pose.mix)
	anchor.y+=.033*back_high
	if take:
		anchor.y=lerpf(anchor.y,take.root.y+hop+shift.y,.47*take.load)
		anchor+=(take.root.slide(UP) as Vector3).limit_length(.127)*(.23*take.load)
	anchor+=Vector3(-0.0785,.0,0.0766)*support_arm
	if opponent and side<0.:
		anchor+=Vector3(.018,0.05,0.128)*curve(age,-lead,-.031,.04,.221)*ramp(1.13,.56,rel)
	anchor+=advance+Vector3(-.058,-.031,0.095)*clear_low
	var q:={"anchor":anchor,"waist":waist,"chest":chest,"stroke":choice}
	var land_age:float=t-p.get("jumpAt",-8.)-Body.HOP_TIME if rival else 4.
	feet(q,p,hop,lunge,land_age,take)
	anchor=q.anchor
	var torso:=anchor+chest.y*0.503
	var shoulder:=torso+chest*Vector3(0.194,-0.018+0.032*reach*high,0)
	var spare:=torso+chest*Vector3(-0.194,-0.018,0)
	var shrug:=chest*Vector3(.007,.063,-.037)*back_high
	shoulder+=shrug
	torso+=shrug*.12
	spare+=shrug*.12
	var target:=dst
	if (age<0 or short_fore or short_back) and a.has("to"):
		target-=Vector3((a.to.x-p.x)*p.f,0.0,(p.z-a.to.y)*p.f)
	if full:
		shoulder+=chest*Vector3(0.,.016,-.018)*transfer_pose.mix
	if active and not full:
		var need:=target-shoulder
		var extend:=need.normalized()*clampf(need.length()-1.085,0.,.220)
		if opponent and not attack:
			# Reach the shoulder through the plane before stretching the
			# forearm on a wide backhand or an overhead clear.
			var through:=ramp(.32,.73,need.dot(plane))*ramp(.43,.68,need.length())
			var weight:=.13
			if side<0:weight=.18+.07*ramp(1.35,1.92,rel)
			# Lead sideways on a high pass instead of lifting the
			# whole upper body along the intended launch angle.
			var reach_dir:=plane.lerp(plane.slide(UP).normalized(),.72*ramp(1.42,1.82,rel))
			extend+=reach_dir*through*weight*(1.-front)*(1.-.9*back_load)*(1.-0.19*clear_low)
		if extend.length_squared()>0.:
			var extension:=extend*reach
			extension=anchor+(torso+extension-anchor).limit_length(0.543)-torso
			shoulder+=extension
			spare+=extension
			torso+=extension
	q.torso=torso
	q.shoulder=shoulder
	q.spare=spare
	var ball:=local(p,g.ball.p)
	var neck:=torso+chest*Vector3(0,0.073,-0.014)
	var centre:=neck+Vector3(0,.10,-.04) if rival else neck
	var eye:=watch(ball-centre,rival)
	var track:=.145 if rival else .173
	if a.has("tip") and age>=0 and age<track:
		eye=watch(dst-centre,rival).lerp(eye,ramp(.008 if rival else .016,track,age))
	var gaze:=ramp(0.0,0.31,t-g.since) if g.phase=="serve" else (1-ramp(0.21,1.1,t-g.since) if end else 1.0)
	var head_angles:=Vector3(
		0.70*eye.x*gaze+0.18*chest_angles.x-0.053*follow-0.14*rest+0.018*pulse,
		0.74*eye.y*gaze+0.25*chest_angles.y,
		0.21*chest_angles.z+0.06*gait.x)
	if rival:
		# Counter-rotate against the chest to keep a moving shuttle
		# centred. Use this frame only so seeking a replay is identical.
		head_angles.x=lerpf(head_angles.x,eye.x,.65*gaze)
		head_angles.y=lerpf(head_angles.y,eye.y,.68*gaze)
		head_angles.y=clampf(head_angles.y,chest_angles.y-1.30,chest_angles.y+1.30)
	if take:head_angles.z=lerpf(head_angles.z,take.roll,.4*take.mix)
	var head:=Basis.from_euler(head_angles)
	var skull:=neck+head*Vector3(0,0.101,-0.044)
	q.skull=skull
	q.head=head
	var upper:=Vector3(-0.414,-0.90,-0.138-0.32*pump).normalized()
	var lower:=Vector3(-0.131,0.32+0.09*guard,-0.876).normalized()
	upper=blend(upper,Vector3(-0.28,0.68,-0.69),raised*(1-aim)*0.62)
	lower=blend(lower,Vector3(0.25,0.88,-0.26),raised*(1-aim)*0.85)
	var recover:=.0 if full else from_clip*(1.0-0.42*rush)
	upper=blend(upper,read(rows,sample_at,5),recover)
	lower=blend(lower,read(rows,sample_at,6),recover)
	if attack and not full:
		upper=blend(upper,Vector3(-0.53,0.41,-0.74).normalized(),0.68*coil)
		lower=blend(lower,Vector3(-0.18,0.83,-0.52).normalized(),0.65*coil)
	upper=blend(upper,chest*Vector3(-0.480,-.86,.09),rest)
	lower=blend(lower,chest*Vector3(-.26,-.87,-.41),rest)
	if loaded>0.0 or brake>0.0:
		upper=(upper+Vector3(-0.12*lateral-0.44*brake,0.20*brake,-0.12*forward)).normalized()
		lower=(lower+Vector3(-0.15*lateral-0.36*brake,0.14*loaded,0)).normalized()
	if full:
		upper=blend(upper,transfer_pose.off_arm,transfer_pose.mix)
		lower=blend(lower,transfer_pose.off_fore,transfer_pose.mix)
	if take:
		upper=blend(upper,take.off_arm,.72*take.mix)
		lower=blend(lower,take.off_fore,.72*take.mix)
	if rival:
		var defend:float=power*aim*(1.-p.high)*(1.-wait)*(1.-rest)
		if compact_drive:
			defend=maxf(defend,curve(age,-lead,-minf(.055,lead*.66),.015,.139)*0.8)
		elif active:defend*=1.-use
		upper=blend(upper,Vector3(-.735,-.63,.23),defend*0.61)
		lower=blend(lower,Vector3(-.595,.035,-.78),defend*0.51)
	if compact_drive:
		var across:=curve(age,-lead,-minf(.071,lead*.53),.032,.185)*ramp(1.65,1.38,rel)
		upper=blend(upper,Vector3(-.76,-.56,.35),across*0.84)
		lower=blend(lower,Vector3(-.6,.03,.42),across*0.55)
	if opponent and style=="clear" and side<0.:
		var fold:=curve(age,-lead,-.174,-.105,-.015)*ramp(1.65,2.10,rel)*ramp(.14,.27,lead)
		upper=blend(upper,Vector3(-.75,-.37,-.51),0.45*fold)
		lower=blend(lower,Vector3(-.41,.01,-.91),0.55*fold)
	var outer:=spare+upper*0.327
	var free:=outer+lower*0.305
	if wait>0.0:
		var guide:=ball+Vector3(-0.107,0.013,0.07)
		if coach:
			# The feeder releases above the service hand. Stop tracking
			# the cork at release, then let the hand complete a small arc.
			guide=ball+Vector3(-0.091,-0.013,0.031)
			guide.y=-peak(-guide.y,-1.49,0.24)
			guide.x=lerpf(guide.x,-0.311,ramp(0.046,0.362,toss))
			guide.z=lerpf(guide.z,-0.57,ramp(0.023,0.292,toss))
		guide=spare+(guide-spare).limit_length(0.625)
		free=free.lerp(guide,wait)
		var catching:=wait
		if coach:catching*=1.0-ramp(0.0,0.139,toss)
		elif serve:catching*=1.0-ramp(-0.146,-0.068,age)
		var axis:Vector3=(free-spare).normalized()
		var bend:=Quaternion(Vector3.FORWARD,axis)*Vector3(-0.78,-0.98,0)
		var pole:=blend((outer-spare).slide(axis).normalized(),bend,wait)
		outer=hinge(spare,free,pole,0.327,0.305)
		if catching>0.0:
			var rest_free:=free
			# Adjust the hand then its elbow. Repeating this resolves the
			# moving finger target without pulling a joint out of its socket.
			# A service reaches farther across the body than a coach's toss.
			for k in (12 if not coach and not p.human else 4):
				var y:Vector3=(free-outer).normalized()
				var x:Vector3=(outer-spare).cross(y).normalized()
				var pinch:=Basis(x,y,x.cross(y))*PINCH
				var goal:=ball+UP*FEATHER_GRIP-pinch
				goal=spare+(goal-spare).limit_length(0.625)
				free=rest_free.lerp(goal,catching)
				outer=hinge(spare,free,pole,0.327,0.305)
	if dive:
		free=free.lerp(spare+Vector3(-0.30,-0.34,-0.07),dive_down)
		free.y=maxf(free.y,0.092)
		outer=outer.lerp(hinge(spare,free,Vector3(-1,0.12,0.1),0.333,0.306),dive_down)
	q.outer=outer
	q.free=free
	q.open=clampf(0.14+0.64*raised+0.63*lunge+0.34*guard-0.25*rest,0,1)
	q.open=minf(1.0,q.open+0.22*brake)
	if coach:q.open=lerpf(q.open,ramp(0.0,0.113,toss),wait)
	elif passing:q.open*=1.0-wait
	var line:=Vector3(-0.013,0.208+0.032*guard+0.012*pulse,-0.685)
	line+=Vector3(-0.31,-0.15,0.01)*tracking+Vector3(0,-0.07,0.14*pump)*running
	line=line.lerp(Vector3(0.248,0.56,-0.111),raised*(1-aim))
	if rival:
		# Bring up the backhand guard as well. Do not accelerate from
		# waist level to a high return in the final few ticks.
		line=line.lerp(Vector3(-.47,.50,-.36),raised*aim)
		# Let a visible high preparation start before a stroke is
		# chosen. A clear and a smash share this lifted elbow cue.
		var lift_guard:=ramp(.28,.92,raised)
		if block or choice=="NetLunge":
			var release:=0.5 if block and side>0. else (0.43 if compact_drive else .67)
			lift_guard*=1.-ramp(-lead,-minf(.103,release*lead),age)
		line=line.lerp(Vector3(.365,.78,.045).lerp(Vector3(-.47,.776,-.275),aim),.94*lift_guard)
	line=line.lerp(Vector3(0.223,-0.081,-0.715),power*(1-p.high)*(1-aim)*0.82)
	if rival:
		var prepare_low:float=power*(1-p.high)
		line=line.lerp(Vector3(-.512,-.254,-.458),0.81*prepare_low*aim)
	line=line.lerp(chest*Vector3(0.46,-.66,-0.55),rest)
	line=line.lerp(Vector3(0.418,-0.13,-0.47) if coach else Vector3(0.5,-.36,-0.61),wait)
	var angles:Vector3=STANDARD+Vector3(0.26,0.12,0.35)*power*(1-p.high)*(1-aim)
	if rival:
		angles.x+=.56*ramp(.28,.92,raised)*(1.-aim)
	var handling:=ramp(.1,.77,running)*(1.-use)*(1.-rest)*(1.-wait)*(1.-power)
	angles.x+=0.34*handling
	line.x+=0.14*handling
	# Open the doubles guard from the shoulder as we approach the net.
	# Leave a wide running arm alone and yield to the actual stroke.
	if rival and g.get("size",1)==2:
		var front_court:=ramp(4.94,2.60,absf(p.z))
		var room:=ramp(.45,.10,shoulder.x+line.x-skull.x)
		var guard_room:=front_court*room*(1.-power)*(1.-use)*(1.-wait)*(1.-rest)
		line=Basis(UP,-.36*guard_room)*line
	# Add the read after opening the guard. Using its reach to compute
	# room would close the guard on the same side as the first step.
	line+=Vector3(0.186*lateral+0.084*brake,-0.141*forward-0.072*brake,-0.045*forward)
	var handle:=READY
	angles.x+=.25*rest
	angles.z-=0.84*rest
	if full:
		q.tip=shoulder+line
		q.handle=READY.x
		q.angles=angles
		q.relax=.68*(1.-curve(age,-minf(lead,.106),-.01,.029,.19))
		q.thumb=0.
		q.bevel=0.
		if transfer_pose.mix<1.:swing(q,angles,READY.x)
		Smash.arm(q,transfer_pose,age,side,dst,plane,direction)
		return q
	if short_fore or short_back:
		q.tip=shoulder+line
		q.handle=READY.x
		q.angles=angles
		q.relax=.68*(1.-curve(age,-minf(lead,.106),-.01,.029,.19))
		q.thumb=0.
		q.bevel=0.
		swing(q,angles,READY.x)
		var pull:=stroke_travel(style,clampf(age,-.01667 if style!="drive" else -.03334,0.))
		if style=="lift":
			var snap:=.106+.34*ramp(.49,.26,rel) if short_back else .113+.43*ramp(.56,.33,rel)
			pull*=1.+snap*(1.-ramp(.0083,.0166,-age))
		var speed:=.90*stroke_travel(style,-.001)*1000.
		if short_back:Flex.back(q,age,lead,dst,plane,direction,style,pull,speed,target,rel,tracking)
		else:Flex.arm(q,age,lead,dst,plane,direction,style,pull,speed,front,target,rel)
		return q
	if strike:
		var clip:=read(rows,sample_at,2)
		if mirrored:clip.x*=-1
		var style_load:=read(grip_rows,sample_at,3)
		var transfer:=read(grip_rows,sample_at,4)
		# Both sides of a string bed play. Turn the handle through the
		# closer bevel on a low forehand to avoid an extra half spin.
		if choice=="Drive" or (mirrored and side>0):transfer.x=READY.x+(READY.x-transfer.x)*0.295
		var weight:=from_clip*(1-0.33*wind*rush)
		line=line.lerp(clip,weight*(1-0.73*wind*rush))
		angles=angles.lerp(style_load,weight)
		handle=handle.lerp(transfer,weight)
	if serve:
		line=line.lerp(Vector3(.635,-.425,-.486),wind)
		line=line.lerp(Vector3(0.03,0.32,-0.89),follow)
		angles=angles.lerp(Vector3(0.48,1.21,1.35),use)
		handle.x+=0.48*use
	if dive:
		var chase:=Vector3(dst.x,0,minf(-0.18,dst.z)).normalized()
		line=line.lerp(Vector3(chase.x*0.68,0.008,chase.z*0.40-0.53),dive_down)
	var guard_tip:=shoulder+line
	var tip:=guard_tip
	if strike:
		# When an expected overhead turns into a body shot, shorten
		# the backswing rather than jerking the elbow backwards.
		var late:=rush*wind*(1.0-contact)
		var drawn:=Vector3(0.247,0.56,-0.115)
		tip=tip.lerp(shoulder+drawn,late*raised*(1.0-high)*(1.0-aim))

	if active:
		# Retarget the forward pass of the original clip continuously.
		# Preserve the tangent at impact for a decisive follow-through.
		var force:=lerpf(1.0,0.58,rush)
		var pass_v:=(read(rows,sample_at,2)-read(rows,0,2))*force
		if mirrored:pass_v.x*=-1
		if age<0:pass_v*=lerpf(1.0,0.23,ramp(0.0,-0.068,age))
		if serve:pass_v=Vector3(-0.28,2.8,-5.0)*age
		if dive:pass_v=Vector3(-0.38*side,2.4,-4.3)*age
		if side<0 and high==0.0:pass_v.y+=2.44*age
		var guided:=target+pass_v
		if under>0:
			var anticipated:=Vector3(0.511,-0.223,-0.646)
			tip=tip.lerp(shoulder+anticipated,0.52*under*wind*(1-rush))
		# The smash unwinds across the body. A lift starts below the
		# cork and rises through it. A block stays in front of the ribs.
		if attack:
			var cocked:=Vector3(0.368,0.785,0.124) if side>0 else Vector3(-0.559,0.744,-0.251)
			tip=tip.lerp(shoulder+cocked,coil)
			tip=tip.lerp(shoulder+Vector3(-0.433*side,-0.298,-0.729),exit_arc*0.77)
		elif mirrored and side<0 and not block:
			tip=tip.lerp(shoulder+Vector3(-0.511,0.51,-0.285),coil)
		elif scoop:
			var down:=clampf(0.607+(0.92-rel)*0.56,0.39,0.82)
			tip=tip.lerp(shoulder+Vector3(0.55*side,-down,-0.329),coil)
			tip=tip.lerp(shoulder+Vector3(0.237*side,0.342,-0.771),exit_arc*0.84)
		elif high_clear:
			tip+=Vector3(0.,.11,.034)*coil
		elif block:
			var load_y:=lerpf(.024 if compact_drive else .032,-.38,rising)
			var load_weight:=coil*(1.-.87*short_drive*(1.-rising))
			if age<0.:
				var shoulder_band:=curve(age,-lead,-minf(.106,.7*lead),-.063,-.022)
				load_weight=maxf(load_weight,shoulder_band*ramp(.103,.15,lead)*.8)
			tip=tip.lerp(shoulder+Vector3(.415*side,load_y,-.564),load_weight)
			tip=tip.lerp(shoulder+Vector3(.171*side,lerpf(-.024,.25,rising),-.769),exit_arc*.82)
		tip+=Vector3(0.33*direction.x,0.22*direction.y,0.0)*exit_arc
		tip=tip.lerp(guided,contact)
		if opponent and age<0.0 and age>-.083:
			var guide:=ramp(-minf(lead*lerpf(.63,.59,tight),.066),-minf(lead*.19,.017),age)
			# On a short backhand finish drawing back before the last
			# two visible intervals. Use only the hitter's chosen plane.
			if compact_drive and lead<.14:
				var early:=ramp(-minf(lead,.083),-minf(lead*.4,.024),age)
				guide=lerpf(guide,early,ramp(.14,.084,lead))
			if choice=="NetLunge" and side<0. and rel<.76:
				# Descend from guard in one continuous turn rather than
				# adding overlapping clip, contact and guidance ramps.
				var reach_down:=ramp(.165,.082,lead)*ramp(.76,.46,rel)
				tip=tip.lerp(guard_tip,reach_down)
				guide=lerpf(guide,ramp(-minf(lead,.083),-.013,age),reach_down)
			var pull:=stroke_travel(style,age)
			if short_drive>0.:
				# Complete the turn before the last two 60 Hz intervals.
				# Fold the backswing for a body shot, preserving the last
				# seven centimetres of travel and the impact speed.
				var entry:=ramp(-minf(lead,.083),-.031,age)
				guide=lerpf(guide,lerpf(entry,entry*entry,.64),short_drive)
				var close:=ramp(.87,.55,(dst-shoulder).length())
				var extra:=maxf(0.,pull-.070)
				pull=lerpf(pull,pull-extra+.075*(1.-exp(-extra/.075)),short_drive*close)
			if low_clear>0.:
				guide=lerpf(guide,ramp(-minf(lead,.083),-.021,age),low_clear*0.22)
			if compact_drive or high_clear or low_clear>0.:
				# Keep the shaft out in front if a full backswing would
				# run out of room directly beside the head.
				var short:=ramp(.162,.094,lead)
				if high_clear:short=lerpf(short,1.,ramp(2.13,1.94,rel))
				var limit:=0.11 if compact_drive else .095-.048*clear_low
				var budget:=maxf(0.,pull-.100)
				pull=lerpf(pull,pull-budget+limit*(1.-exp(-budget/limit)),short)
			if high_clear:pull-=minf(maxf(0.,pull-.12),0.016)*ramp(-.016666,-.037,age)*clear_low
			if attack:guide=ramp(-minf(lead*.71,.083),-.033,age)
			tip=tip.lerp(dst-plane*pull,guide)
		if absf(age)<0.00001 and not miss:tip=dst
	# Cap an idle reach before solving, not the pose at contact.
	if contact<1:
		var span:=tip-shoulder
		# The normal ready radius can push a folded racket past the
		# intended plane on a late forehand or a low clear in the air.
		var folded:=short_drive
		if side>0 and style=="clear" and age<0.:folded=ramp(.14,.094,lead)*ramp(1.73,1.54,rel)
		var minimum:=lerpf(.457,.30,folded*ramp(-.083,-.043,age))
		var cap:=clampf(span.length(),minimum,1.085)
		var safe:=shoulder+span.normalized()*cap
		var outward:=1.-contact
		if opponent and age<0.:outward=maxf(outward,1.-ramp(-.03,0.,age))
		tip=tip.lerp(safe,outward)
	# A smash needs room to unwind. From the fifth tick aim for a
	# compact finish relative to the moving shoulder, not a distant
	# clip already turning away. Rejoin the clip before returning to guard.
	# A low lift needs a rising finish on the racket side. A low clear
	# can share the preparation clip but already has a different exit.
	var rising_lift:=scoop and style=="lift" and direction!=Vector3.ZERO and age>.034
	var fade_end:=.215 if attack else (.24 if rising_lift else .169)
	if rising_lift and age<.30:
		var arc:=shoulder+Vector3(.25*side+.10*direction.x,.18*ramp(.40,1.,rel),-.70)
		tip=arc.lerp(tip,ramp(.20,.30,age))
	if attack and direction!=Vector3.ZERO and age>.034 and age<.284:
		var arc:=shoulder+Vector3(-.18*side+.17*direction.x,-.235+.1*direction.y,-.73)
		tip=arc.lerp(tip,ramp(.185,.284,age))
	if direction!=Vector3.ZERO and age>0.00001 and age<fade_end:
		# Start tangent to the departing cork, decelerate, then let the
		# arm turn across the body. Limit travel by the arm's reach sphere.
		var lever:=dst-shoulder
		var axial:=lever.dot(direction)
		var room:=maxf(1.085,lever.length()+0.046)
		var travel:=sqrt(maxf(0.,room*room-lever.length_squared()+axial*axial))-axial
		# The initial return is no faster than the final approach.
		var speed:=.90*stroke_travel(style,-.001)*1000.
		var room_left:=clampf(travel,.001,.31)
		var carry:=room_left*(1.-exp(-speed*age/room_left))
		var blend:=ramp(.034,fade_end,age)
		if (attack and age>.034) or rising_lift:blend=sweep_progress((age-.034)/(fade_end-.034))
		tip=tip.lerp(dst+direction*carry,1.-blend)
	if rising_lift:
		# A waist-high pickup has room to roll the strings above the
		# shoulder earlier. Keep the lateral sweep and the wrist timing.
		# Hold that rise until the arm returns, avoiding a second upswing.
		tip.y+=.20*ramp(.65,.90,rel)*curve(age,.034,.17,.20,.30)
	if serve:
		tip.x+=0.144*curve(age,-0.32,-0.096,-0.048,0.0)
		angles.z-=0.78*curve(age,-.31,-.108,.017,.175)
		angles.x+=0.28*curve(age,-.295,-.12,.024,.188)
		angles.y-=0.15*curve(age,-.31,-.11,.020,.166)
	# Strike the cork with the playing face instead of the upper rim.
	# Turn the handle over a broad window around contact so this also
	# affects the windup and follow-through.
	var prep:=curve(age,-minf(lead,0.164),0.0,0.047,0.252) if active else 0.0
	if kind=="swing" and side>0:
		var extra:=prep*ramp(1.74,1.34,rel)
		var sweep:=ramp(1.31,0.58,rel)
		angles.x+=extra*(0.29+1.09*sweep+0.484*ramp(0.69,0.36,rel))
		angles.z+=extra*(-0.09-0.23*sweep+0.81*ramp(0.60,0.32,rel))
		angles.y-=extra*0.115*sweep
	if kind=="swing" and side>0. and not rival:
		var waist_high:=ramp(1.70,1.11,rel)*curve(age,-minf(.135,lead),-.048,.016,.12)
		angles.x+=0.47*waist_high
		angles.z-=0.46*waist_high
	if dive and side>0:angles.x+=0.83*prep
	if kind=="swing" and side<0:angles.z-=0.34*prep*ramp(0.63,0.22,rel)
	if overhead:
		angles.x+=.96*torso_turn-.5*wrist_turn
		angles.y+=1.04*curve(age,-minf(lead*.58,.048),-.016,.009,.12)
		angles.y-=.18*curve(age,-minf(lead,.13),-.086,-.051,-.026)*ramp(.10,.137,lead)
		angles.z+=.3*wrist_turn
	elif compact_drive:
		angles.y+=.47*prep
		angles.z-=.68*coil
	elif high_clear:
		angles.y+=.16*prep-lerpf(.028,0.069,ramp(1.845,1.768,rel))*clear_low
	var reverse:=opponent and ((side<0 and choice in ["Lift","NetLunge"]) or (side>0 and block))
	if opponent:
		var bevel:=-.37 if reverse else (.38 if side<0 else -.16)
		if high_clear:bevel=.13
		if overhead:bevel=-.31
		handle.x=READY.x+bevel*prep
	else:
		var bias:=0.0
		if serve:bias=-0.54
		elif dive:bias=-0.96 if side>0 else 1.02
		elif side<0:bias=lerpf(-0.095,1.235,ramp(0.58,1.99,rel))+0.23*ramp(1.30,0.84,rel)
		elif high>0.0:bias=lerpf(-0.31,0.01,ramp(1.53,1.91,rel))
		else:bias=clampf((1.016-rel)*1.21,-0.52,0.64)+0.42*curve(rel,0.42,0.66,0.78,1.04)-0.07*ramp(0.43,0.33,rel)
		handle.x-=prep*bias
	q.tip=tip
	q.thumb=handle.y
	q.bevel=handle.z
	q.relax=(1-curve(age,-minf(lead,0.106),-0.01,0.029,0.19))*(0.68+0.24*handle.y)
	q.angles=angles
	q.handle=handle.x
	if interrupted and a.has("previous") and t-a.start<0.208:
		var frozen:=g.duplicate()
		frozen.clock=a.start
		var prior:=p.duplicate()
		prior.x=a.from.x
		prior.z=a.from.y
		prior.act=a.previous
		# A doubles collision can interrupt a stroke. Reconstruct
		# its pose at the collision for a smooth, replayable transition.
		var old:=solve(prior,frozen)
		var fade:=ramp(0.0,0.208,t-a.start)
		for k in ["anchor","torso","shoulder","spare","head","chest","waist","skull","angles","tip"]:
			q[k]=old[k].slerp(q[k],fade) if old[k] is Basis else old[k].lerp(q[k],fade)
		for k in ["handle","thumb","bevel","relax","open"]:
			q[k]=lerpf(old[k],q[k],fade)
		var u:=blend((old.outer-old.spare).normalized(),upper,fade)
		var v:=blend((old.free-old.outer).normalized(),lower,fade)
		q.outer=q.spare+u*0.327
		q.free=q.outer+v*0.305
		feet(q,p,hop,0.0,land_age)
	swing(q,q.angles,q.handle)
	# Let the wrist turn with the slower arc, retaining the impact bevel.
	var turn_age:=.034+(age-.034)*.40 if rising_lift else age
	if opponent and -.115<turn_age and turn_age<.117:
		var correction:=1.
		if attack:correction=.55*ramp(2.04,1.64,rel)
		var meet:=curve(turn_age,-minf(.115,lead),-.003,.029,.117)
		# Preserve the grip a little longer on a rushed drive to avoid
		# rolling the racket while the forearm is still folding.
		if block:
			if side>0.:
				meet*=1.-lerpf(.22,.51,ramp(.084,.106,lead))*ramp(-.009,-.059,age)*ramp(.148,.11,lead)
			else:
				meet*=1.-.25*ramp(-.012,-.044,age)*ramp(.135,.082,lead)
		var pickup:=side>0 and choice in ["Lift","NetLunge"]
		# Keep a pickup outside the ribs. A low overhead and a high
		# backhand drive both need the shaft to stay above the grip.
		var bias:=Vector3(1.15,.1,0.) if pickup else Vector3.ZERO
		if style=="clear" and scoop and side>0.:
			var tuck:=low_clear*ramp(-.002,-0.054,age)
			meet*=1.-0.34*tuck
			correction*=1.-0.4*low_clear
			bias*=1.-0.64*low_clear
		if choice=="NetLunge" and side>0.:
			bias=Vector3(.54,-.38,-.41)
		if back_high>0. and style=="clear":bias=Vector3(-.33,-.07,.42)*back_high
		if scoop and side<0.:bias=Vector3(.0,-.23,-.12)*ramp(.51,.25,rel)
		if high_clear:
			var tight_swing:=ramp(2.08,1.68,rel)
			bias=Vector3(0.44,0.59,0.04).lerp(Vector3(0.095,.46,.13),ramp(-.0,-.031,age))*tight_swing
			var low_arc:=ramp(1.84,1.743,rel)*ramp(.15,.096,lead)*ramp(.04,.26,plane.x)*ramp(-0.065,-0.007,age)
			bias.x+=0.61*low_arc
			meet*=1.-0.085*ramp(.0,-.035,age)*tight_swing
		if compact_drive:
			bias=Vector3(0.,.47,0.)*ramp(1.36,1.6,rel)
			bias.y+=0.19*curve(age,-minf(lead,.085),-.043,-.023,.012)
		present(q,-plane if reverse else plane,meet,reverse,correction,pickup,bias)
	if take:Capture.place(q,take,age,q.handle,CARPUS,SHAFT)
	if opponent and side>0. and (style=="clear" or block or choice=="NetLunge"):
		var elbow_mix:=curve(age,-minf(lead,.154),-minf(lead*0.55,.069),.049,.181)
		if elbow_mix>0.:
			Elbow.steer(q,take.get("upper",Vector3.ZERO),.7*take.get("mix",0.),elbow_mix)
	return q
