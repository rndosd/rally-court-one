extends RefCounted
## Continuous hand-led stroke in world metres. The grip carries the frame,
## the hand rotates it through impact, and the follow-through relaxes to guard.
const View = preload("res://arena/view.gd")
const Racket = preload("res://gear/racket.gd")
const HANDLE = .45
const TIP = .0121
const CAP_RADIUS = .01262 # Equator of the rounded cork in gear_bake.py.
var sweet := Vector3.ZERO
var axis := Vector3.UP
var face := Vector3.FORWARD
var grip := Vector3.ZERO
var elbow := Vector3.ZERO
var back := 0.
var squeeze := 0.
var bend := 0.
var dip := 0.
var offset := Vector2.ZERO

var _ready := false
var _anchor := Vector3.ZERO
var _velocity := Vector3.ZERO
var _wind := Vector3.ZERO
var _arc := Quaternion.IDENTITY
var _fore := 0.
var _began := -100.
var _elbow := Vector3.ZERO
var _aim := Vector2.ZERO
var _wound := 0.
var _roll := 0.
var _real := Quaternion.IDENTITY
var _filter := Vector3.ZERO
var _rotation := Quaternion.IDENTITY
var _pivot := Vector3.ZERO
var _guard := Vector3.ZERO
var _blade := Quaternion.IDENTITY
var _stamp := -100.
var _swing_high := 0.
var _swing_low := 0.
var _swing_goal := Vector3.ZERO
var _swing_face := Quaternion.IDENTITY
var _swing_tangent := Vector3.ZERO
var _hand_turn := 0.
var _hand_radius := Vector3.ZERO
var _spin := Vector3.ZERO
var _initial_spin := Vector3.ZERO
var _return_face := Quaternion.IDENTITY

func reset() -> void:
	_ready=false
	_began=-100.
	_stamp=-100.
	_wound=0.
	_roll=0.
	_aim=Vector2.ZERO
	back=0.
	squeeze=0.
	elbow=Vector3.ZERO
	_velocity=Vector3.ZERO
	_spin=Vector3.ZERO

static func _orientation(a:Vector3,n:Vector3)->Quaternion:
	return Racket.frame_basis(a,n).get_rotation_quaternion()

static func _hermite(a:Vector3,b:Vector3,va:Vector3,vb:Vector3,t:float)->Vector3:
	var u := 1.-t
	return a*(1.+2.*t)*u*u + va*t*u*u + b*(1.+2.*u)*t*t - vb*t*t*u

func _swing(q:Quaternion,hand:float,yaw:float,roll:float,pitch:float)->Quaternion:
	var sweep := Quaternion(Vector3.UP,hand*yaw)
	var lift := Quaternion(Vector3.BACK,hand*roll)
	var drive := Quaternion(Vector3.RIGHT,-pitch)
	return (sweep*lift*drive*q).normalized()

# The forearm turns over for forehands and opens for backhands. Wind the
# bevel the other way first, then cross the exact contact face at t=0.
# The two cubics have the same slope there. The twist is local to the
# shaft, so it moves neither the sweet spot nor the hand.
static func _bevel(t:float,during:float)->float:
	var lead:=minf(.022,during*.38)
	if t < -lead:
		return -lead*(2./3.)*smoothstep(-minf(during,.071),-lead,t)
	var limit:=lead if t<0. else .036
	var at:=minf(t,limit)
	return at*(1.-at*at/(3.*limit*limit))*(1.-smoothstep(.044,.188,t))

func update(f:Dictionary,view:View,dt:float)->void:
	var p:Dictionary=f.players[0]
	var e:Dictionary=f.eye
	var clock:float=f.clock
	if _ready and absf(clock-_stamp)<.0000001:return
	var position=view.position
	var a=p.act
	var holding=bool(e.held)
	var serving=bool(e.serving)
	var initial=not _ready
	var active=bool(a!=null and not a.is_empty() and a.has("at") and a.kind in ["serve","swing","dive","miss"])
	var fore:float=-1. if serving else (e.side if holding else 1.)
	var left=1. if fore<0. else 0.
	var rel:Vector3=View.world(f.ball.p)-position
	var lift=smoothstep(-.18,.91,rel.y) if f.phase=="play" and f.receiver==0 else 0.
	var style:float=e.charge if holding else 0.
	_wound=lerpf(_wound,style,1.-exp(-dt*19.))
	_roll=lerpf(_roll,lift if holding else .0,1.-exp(-dt*10.6))
	_aim=_aim.lerp(e.aim if holding else Vector2.ZERO,1.-exp(-dt*15.))
	# On the split step lift into a neutral central guard. This reads only
	# the visible approach of the shuttle and does not guess the grip.
	var incoming=f.phase=="play" and f.receiver==0 and p.lead
	var guard=(1.-smoothstep(2.16,5.5,-rel.z)) if incoming else 0.
	var anticip=rel+View.world(f.ball.v)*.075
	var follow=clampf(anticip.x*.32,-.319,.282)*guard
	var sink=clampf(-anticip.y-.103,.0,.65)*guard
	var rest=Vector3(.389,-.347,-.722).lerp(Vector3(.171,-.172,-.699),guard)
	var long_axis=Vector3(.175,.88,-.414).lerp(Vector3(.136,.892,-.368),guard)
	long_axis+=Vector3(.59*follow,-.32*sink,-.02*guard)
	rest+=Vector3(follow,-.29*sink,-.1*sink)
	var normal=Vector3(-.405,.15,-1.)
	# For a fast descending shuttle, spread into a low defensive guard before
	# the player picks a bevel. Use the line already visible in the air.
	if incoming and not holding:
		var vel=View.world(f.ball.v)
		var imminent=rel+.107*vel
		var fast=smoothstep(7.,16.,vel.z)*smoothstep(.061,.652,-imminent.y)*guard
		var lean=clampf(imminent.x*1.57,-1.,1.)
		var wide=fast*absf(lean)
		rest+=Vector3(fast*lean*.366,-.076*fast,.012*wide)
		long_axis+=Vector3(fast*lean*.72,-.51*wide,-.045*fast)
		normal=normal.lerp(Vector3(-.22*lean,.355,-1.),fast)
		# Leave the net in view while tracking a high arc. Bring the
		# neutral guard back up as the gaze turns steeply overhead.
		var high_guard:float=guard*smoothstep(.135,1.22,rel.y)*(1.-fast)
		var below_arc:=1.-smoothstep(.26,.675,view.rotation.x)
		rest.y-=.18*below_arc*high_guard*(1.-smoothstep(-.025,.26,follow))
	var guard_raise:=0.
	if holding:
		var expected=rel+View.world(f.ball.v)*.11-view.velocity*.022
		var wide=clampf((fore*expected.x-.163)*.69,.0,.503)*(1.-smoothstep(2.47,3.87,-rel.z))
		var down=clampf(-expected.y+.005,.0,.68)*(1.-smoothstep(1.86,3.4,-rel.z))
		rest=Vector3(.394-.667*left+fore*wide,-.145+.202*_roll-.51*down,-.68-.24*down)
		rest+=Vector3(fore*_wound*.132,_wound*(.063+.133*_roll),_wound*.099)
		long_axis=Vector3(.38-.97*left+fore*wide*.45,.80-.118*left-.66*down,-.34-.066*wide)
		# A right-handed forehand opens away from the direction of the
		# strike. The thumb grip starts closer to the chest, with the
		# head cocked to the left. Rotate about the hand, not the eyes.
		normal=Vector3(-fore*.135,.16,-1.)
		rest.x-=.038*_wound+.038*left
		rest.y+=.036*_wound*(1.-left)-.028*left
		# Leave the head low while changing bevels across the sightline.
		# Once settled, keep room for a wide reach and sink into low shots.
		var settled:=1.-smoothstep(.025,.18,absf(left-back))
		guard_raise=settled*(1.-1.5*wide)*(1.-(1.-_roll)*smoothstep(.18,.58,_wound))
	rest+=Vector3(.025*sin(clock*2.04),.016*sin(clock*2.67),.011*sin(clock*2.389))
	rest+=Vector3(view.velocity.x*-.009,view.bob*-.5,clampf(view.velocity.z,-4.,4.)*.008)
	rest+=Vector3(.063*_aim.x,.041*_aim.y,0.)
	if serving:
		rest=Vector3(.333,-.391,-.611)+Vector3(_wound*.059,.0,.016)
		long_axis=Vector3(-.13,.673,-.486)
		normal=Vector3(-.67,.33,-1.)
	var body=Basis.from_euler(Vector3(view.rotation.x*.474,view.rotation.y*.55,0.))
	var angle_ready=_orientation(body*long_axis,body*normal)
	var palm_ready=body*rest-angle_ready*Vector3.UP*HANDLE
	if holding and not serving and not active:
		var coil:=Basis(Vector3.UP,-fore*(.094+.20*_wound))
		angle_ready=_orientation(body*coil*long_axis,body*coil*normal)
		palm_ready+=body*Vector3(0.,.22+.035*_roll-.054*left,-.135)*guard_raise
		# Show the same early cue the defender reads. Rotate about the grip
		# before filtering, so a late reversal feeds into the wind-up smoothly.
		var prep:Vector2=e.get("prep",Vector2.ZERO)
		if prep!=Vector2.ZERO:
			var turn:=Basis.from_euler(Vector3(.072*prep.y,-.122*prep.x,0.))
			angle_ready=_orientation(body*turn*coil*long_axis,body*turn*coil*normal)
			palm_ready+=body*Vector3(.021*prep.x,.015*prep.y,0.)
	# Two cascaded low-pass stages keep a grip change continuous, even when a
	# button arrives just after the start of a new fixed-physics step.
	var ease:=1. if initial else 1.-exp(-dt*28.)
	_filter=_filter.lerp(palm_ready,ease)
	_rotation=_rotation.slerp(angle_ready,ease).normalized()
	_guard=_guard.lerp(_filter,ease)
	_blade=_blade.slerp(_rotation,ease).normalized()
	var dest:Vector3=_guard+position
	# Keep a small arc below the sightline as the thumb rotates into a
	# backhand grip. The hand and head cross together. No new target is
	# inferred from the shuttle and both settled grips stay unchanged.
	if incoming and holding and not active:
		var crossing:=4.*back*(1.-back)
		dest-=view.basis.y*(.056*crossing*crossing)
	if _ready and not active:
		dest=grip+(dest-grip).limit_length(.076)
	var orientation:=_blade
	bend=.0
	dip=.0
	offset=Vector2.ZERO
	var charge:=style
	if active:
		var start:float=a.start
		var until:float=a.at-clock
		var during=maxf(.0083,float(a.at)-start+dt)
		var hand:float=a.get("side",1)
		# A hairpin is a held block. Soften the wrist before contact and
		# abbreviate the follow-through to let a slow shuttle leave the bed.
		var push:=.16 if a.style=="net" else (.315 if a.style=="drop" else 1.)
		var is_service:bool=a.kind=="serve"
		var real:bool=a.has("tip") and not a.get("miss",false)
		var power:float=a.get("power",.4)
		var stroke:bool=real and not is_service and a.kind!="dive"
		if a.get("touch",false) and a.style in ["drive","lift","clear"]:
			# Let a lightly lifted shuttle leave before the rim catches it.
			push=lerpf(.28 if a.style=="drive" else .40,1.,smoothstep(.04,.58,power))
		var timing=clampf(float(a.get("error",.0))/.162,-1.,1.)
		var diff=1.-float(a.get("quality",.767))
		offset=Vector2(timing*.047*hand,(.5*timing-diff*.73)*.043).limit_length(.064)
		var post=maxf(0.,-until)
		var before=clampf(1.-until/during,0.,1.)
		var force=1.-smoothstep(.008,.094,absf(until))
		charge=clampf(force*.84+.16,.0,1.)*lerpf(.51,1.,push)
		dip=(.0024+.002*power)*exp(-absf(until)*109.)*lerpf(.46,1.,push) if real else .0
		bend=clampf(-.007*clampf(until/.043,.0,1.)*smoothstep(.0,.62,before)+.008*exp(-post*20.)*sin(post*98.),-.009,.01)*lerpf(.19,1.,push)
		if start!=_began or initial:
			_began=start
			_anchor=grip if not initial else dest
			_arc=_real if not initial else orientation
			_fore=back
			_pivot=position
			_wind=_velocity.limit_length(8.)
			_initial_spin=_spin.limit_length(11.)
			_swing_goal=View.world(a.tip) if real else position+Vector3(hand*.446,-.25,-.725)
			var struck=_swing_goal-position
			var contact_y=_swing_goal.y-float(a.get("air",p.y))-1.467
			_swing_high=smoothstep(-.06,.634,contact_y)
			_swing_low=1.-smoothstep(-.58,.075,contact_y)
			var compact=1.-smoothstep(.09,.425,absf(struck.x))
			var dir_x=lerpf(.809,.335,_swing_high)-.144*compact
			if hand<0.:dir_x=lerpf(.908,.632,_swing_high)
			var dir_y=lerpf(.391,.947,_swing_high)-.538*_swing_low
			if is_service:
				dir_x=.878
				dir_y=-.024
			var dir=Vector3(hand*dir_x,dir_y,-.42-.106*_swing_high+.052*_swing_low)
			if real and not is_service:
				var shoulder=Vector3(.165,-.234,-.038)
				var proposed=Vector3(a.to.x,position.y,-a.to.y+.056)
				var line=_swing_goal-proposed-shoulder
				var extension=smoothstep(.958,1.363,line.length())
				dir=dir.normalized().slerp(line.normalized(),extension*.492)
			if not real:dir=Vector3(.79*hand,.451,-.38)
			var turn=clampf(float(a.get("aimX",0.)),-1.,1.)*.268
			var normal_y=lerpf(.134,-.13,_swing_high)+.381*_swing_low
			if a.style in ["drop","drive","smash"]:normal_y-=.112
			_swing_face=_orientation(dir,Vector3(turn,normal_y,-1.))
			if real:
				# At steep incidence, lead with the cork instead of cutting through
				# the feathers. Open the bevel in the windup, never bend the flight.
				var trajectory=View.world(f.ball.v)+Vector3.DOWN*9.81*during*1.16
				var arriving=Vector3.UP if is_service else -trajectory.normalized()
				var plane=_swing_face*Vector3.FORWARD
				var angle=plane.angle_to(arriving)
				if angle>1.202:
					var outward=plane.cross(arriving).normalized()
					if outward.length_squared()>.99:
						_swing_face=(Quaternion(outward,minf(.827,angle-1.202))*_swing_face).normalized()
			# Let the butt clear the ribs on a cramped forehand. For a
			# low thumb block, extend the shaft sideways from the wrist.
			# Both turns lie in the string plane, preserving its normal.
			if stroke and compact>0.:
				var open:=lerpf(.126,.316,_swing_high) if hand>0. else -.5*smoothstep(.02,.52,_swing_low)
				_swing_face*=Quaternion(Vector3.FORWARD,compact*open)
			var b=Basis(_swing_face)
			var shoulder=Vector3(.175,-.24,-.045)
			var far=(_swing_goal-position-b.y*HANDLE-shoulder).length()
			var reach=smoothstep(.61,1.,far)
			var displacement=(_swing_goal+b.z*TIP-b.x*offset.x-b.y*(HANDLE+offset.y)-_anchor)
			_hand_turn=0.
			if stroke:
				_return_face=_swing_face
				# Rotate the grip around the playing shoulder. Reserve the
				# fastest part of the swing for the head coming through.
				_hand_radius=_anchor+displacement-position-shoulder
				_hand_turn=hand*(3.55 if hand>0. else 3.05)*(.82+.22*power)
				_hand_turn*=lerpf(1.-.28*reach,.98,_swing_high)
				var cut:=Vector3(0.,.25+1.45*_swing_low-1.55*_swing_high,-1.28+.81*reach)
				_swing_tangent=Vector3.UP.cross(_hand_radius)*_hand_turn+cut
				var factor:=minf(1.,1.16*displacement.length()/maxf(.001,during*_swing_tangent.length()))
				_hand_turn*=factor*push
				_swing_tangent*=factor
				# Carry lateral reach into a short defensive contact rather
				# than reversing the hand in a single physics tick.
				var rush:=smoothstep(4.,9.,displacement.length()/during)*(1.-smoothstep(.075,.112,during))
				_swing_tangent.x+=displacement.x/during*.33*rush
			else:
				var forward=Vector3(-hand*.96,.37+1.1*_swing_low-1.3*_swing_high,-2.76+1.9*reach)
				if is_service:forward=Vector3(1.47,1.88,-1.31)
				_swing_tangent=forward*(.78+.31*power)+displacement.limit_length(.684)*2.7
			_swing_tangent*=push
		var basis=Basis(_swing_face)
		var to=_swing_goal+basis.z*(TIP-dip)-basis.x*offset.x-basis.y*(HANDLE+offset.y)
		var hard=1. if a.style=="smash" else .0
		var high=_swing_high
		var low=_swing_low
		var yaw=lerpf(6.9,10.8,power)*(1.-.54*high)*(1. if hand>0. else .85)
		var roll=lerpf(4.7,7.,power)*(1.+.16*low-.53*high)
		var pitch=high*(8.1+2.3*hard)*(1. if hand>0. else .73)
		if stroke:
			yaw=lerpf(lerpf(7.1,10.6,power),lerpf(6.9,11.,power),high)*(1. if hand>0. else .84)
			roll=lerpf(4.4,7.5,power)*(1.+.26*low-.39*high)
			pitch=high*(9.6+4.0*hard)*(1. if hand>0. else .73)
		if is_service:
			yaw=5.3
			roll=4.8
		# For a low return let the leading hand sink under the incoming
		# cork, saving shaft travel for the upward pass through the bed.
		var scoop:=smoothstep(.38,.86,low) if stroke and a.style in ["lift","drive"] else 0.
		yaw*=push
		roll*=push
		pitch*=push
		var twist:=0.
		if stroke:
			# Subtract the axial component contributed by the shoulder arc.
			# Keep a strong drive compact even with a faster pronation.
			var along:=Vector3(-pitch,hand*yaw,hand*roll).dot(basis.y)
			var target:=hand*lerpf(7.7,14.6,power)*push
			twist=(target-along)*_bevel(-until,during)
		if until>.00001:
			var head_progress=before-.60*scoop*before*(1.-before)
			var rise=smoothstep(.0,1.,head_progress)
			var sweep=16.*before*before*(1.-before)*(1.-before)
			var room:=smoothstep(.047,.122,during)
			var retract=Vector3(hand*.008,.009+.018*high,.011)*sweep
			if stroke:
				# The hand leads inward as the head stays loaded outside.
				# Both this bow and its derivative vanish at the endpoints.
				retract=Vector3(-hand*.038,.045*high-.044*low,-.038)*push*sweep*room
			dest=_hermite(_anchor,to,_wind*during,_swing_tangent*during,before)+retract
			var blend=_arc.slerp(_swing_face,rise).normalized()
			if stroke:
				# Carry the angular velocity already visible at release.
				var carried:Vector3=_initial_spin*during*before*(1.-before)*(1.-before)
				var amount:=carried.length()
				if amount>.00001:blend=Quaternion(carried/amount,amount)*blend
			var windup=-during*before*before*(1.-before)
			var load=(.165+.082*high if hand>0. else .293)*sweep*push*room if stroke else 0.
			orientation=_swing(blend,hand,yaw*windup-load*(1.-.35*high),roll*windup-.34*load*low,pitch*windup-.30*load*high)
			if stroke:orientation=orientation*Quaternion(Vector3.UP,twist)
			left=lerpf(_fore,1. if hand<.0 else .0,smoothstep(.0,.88,before))
		else:
			var k=clampf(post/maxf(.1,a.end-a.at),.0,1.)
			var fade=smoothstep(.066,.98,k)
			var travel=post*exp(-post*10.)
			var arc=(1.-exp(-post*19.6))/19.6
			var through=Vector3(-hand*(.112+.06*power),-.018+.064*low-.099*high,.071)
			if stroke:
				fade=smoothstep(.215 if hand>0. else .192,1.,k)
				through.x=-hand*lerpf(.087,.132,power)
				through.y=-.021+.133*low-(.148+.052*hard)*high
				through.z=.037
			if is_service:through=Vector3(.147,.125,.054)
			var impulse=through*smoothstep(0.,.156,post)*lerpf(.145 if stroke else .42,1.,push)
			if post<=dt*.55:_pivot=position
			var correction=(position-_pivot)*smoothstep(.0,.093,post)
			var end=to+_swing_tangent*travel+impulse+correction
			var lift_arc=arc
			var drive_arc=arc
			if stroke:
				var angle=_hand_turn*(1.-exp(-post*4.9))/4.9
				var radial=Vector3.UP.cross(_hand_radius)*_hand_turn
				end+=_hand_radius.rotated(Vector3.UP,angle)-_hand_radius-radial*travel
				# Forehands wrap further across the body. Backhands uncoil
				# from the chest into a shorter outward extension.
				var settle=lerpf(5.35,8.65,high) if hand>0. else lerpf(7.1,10.8,high)
				arc=(1.-exp(-post*settle))/settle
				lift_arc=(1.-exp(-post*12.))/12.
				drive_arc=(1.-exp(-post*9.))/9.
			dest=end.lerp(dest,fade)
			var finish=_swing(_swing_face,hand,yaw*arc,roll*lift_arc,pitch*drive_arc)
			if stroke:
				finish=finish*Quaternion(Vector3.UP,twist)
				# Follow the same quaternion branch throughout the recovery.
				if orientation.dot(_return_face)<0.:orientation=-orientation
				_return_face=orientation
				orientation=finish.slerpni(_return_face,fade).normalized()
			else:orientation=finish.slerp(orientation,fade).normalized()
			if real and post>.00001:
				# A glancing return can slide onto the taut outer strings.
				# Let the grip yield only along the face normal until the
				# rounded cap clears the bed. The rotation is unaffected.
				var frame=Basis(orientation)
				var local=frame.transposed()*(View.world(f.ball.p)-dest)-Vector3.UP*HANDLE
				# A sliced block can still overlap the rim with the centre
				# just outside the ellipse. Account for the cork's radius
				# and ease the last few millimetres clear of the feathers.
				if -CAP_RADIUS<local.z and local.z<.07 and absf(local.y)<.216 and post<.068:
					var uv=Vector2(local.x/(.1035*(1.+.044*local.y/.130)),local.y/.130)
					var cover:=1.-smoothstep(1.16,1.68,uv.length())
					var leave:=1.-smoothstep(.029,.07,local.z)
					dest+=frame.z*((CAP_RADIUS+local.z)*cover*leave)
			left=lerpf(1. if hand<.0 else .0,left,fade)
	else:_began=-100.
	if initial:
		_ready=true
		back=left
		squeeze=charge
	var prior=grip
	if not initial:
		var change:Quaternion=orientation*_real.inverse()
		if change.w<0.:change=-change
		var imaginary:=Vector3(change.x,change.y,change.z)
		_spin=imaginary.normalized()*2.*atan2(imaginary.length(),change.w)/maxf(dt,.001)
	_real=orientation
	var b=Basis(_real)
	axis=b.y
	face=-b.z
	grip=dest
	sweet=grip+axis*HANDLE
	if not initial and clock!=_stamp:
		_velocity=(grip-prior)/maxf(dt,.001)
	_stamp=clock
	back=lerpf(back,left,1. if active else ease)
	squeeze=lerpf(squeeze,charge,1.-exp(-dt*36.))
	var palm=grip-position
	var cuff=Vector3(.235+.18*palm.x,-.531+.23*clampf(palm.y,-.36,.22),-.049+.036*back)
	cuff=cuff.lerp(body*Vector3(.214,-.558,-.092),.41)
	var adjusted=palm+(cuff-palm).limit_length(.45)
	adjusted.z=maxf(adjusted.z,-.402)
	adjusted.y=minf(adjusted.y,-.352)
	adjusted.x=clampf(adjusted.x,-.172,.577)
	# As the racket rises overhead, the elbow comes up beneath it. Releasing
	# the upper arm from the low guard lets the wrist snap through the clear.
	var lifted=smoothstep(-.286,.115,palm.y)
	var raised=Vector3(.115+.54*palm.x,-.056,-.211)
	adjusted=adjusted.lerp(raised,lifted)
	# A forehand taken across the waist needs the elbow to follow the
	# grip left. Otherwise the hand folds back against the forearm.
	var across:=smoothstep(.0,.32,-palm.x)*smoothstep(.20,.40,-palm.y)*smoothstep(.29,.75,axis.x)
	adjusted+=Vector3(-.156,-.044,.052)*across
	if not initial:adjusted=_elbow.lerp(adjusted,1.-exp(-dt*49.))
	# Keep the forearm on the wrist side of the string bed during cross-body drives.
	var depth:=face.dot(adjusted-palm)+.116
	adjusted-=face*maxf(0.,depth)*smoothstep(.0,.102,depth)*.754
	var reach_delta=adjusted-palm
	var fore_len=reach_delta.length()
	if fore_len>.48:
		adjusted=palm+reach_delta*((.48+.044*tanh((fore_len-.48)/.044))/fore_len)
	# Keep the elbow just below the lower frame edge even in a low save.
	var screen=view.basis.transposed()*adjusted
	var limit=-.074+.656*screen.z
	screen.y=minf(screen.y,limit)
	adjusted=view.basis*screen
	_elbow=adjusted
	elbow=position+adjusted

func apply(racket:Node3D):
	racket.set_pose(sweet,axis,face,elbow,back,squeeze)
	racket.set_flex(bend,dip,offset)

func snapshot()->Dictionary:
	return {"sweet":sweet,"axis":axis,"face":face,"elbow":elbow,"back":back,"squeeze":squeeze,
		"bend":bend,"dip":dip,"offset":offset,"grip":grip}
