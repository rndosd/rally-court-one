extends RefCounted
## Right-handed player in metres facing -Z, with +X to the racket side.
## Use the same support and swing clock when rendering or seeking a replay.
const Flight=preload("res://play/flight.gd")
const UP=Vector3.UP
const HAND=Vector3(.038,-.046,.052)
const LENGTH=.494
const U=.31
const L=.281
const LEVER=UP*LENGTH-HAND
const READY=1.8326
const Keys=preload("res://athlete/phase_curve.gd")
# Rounded traces from Ramasamy et al., Applied Sciences 15 (2025), 844.
# https://doi.org/10.3390/app15020844 (CC BY 4.0), digitised, retimed.
# These are cue and timing references, not absolute joint coordinates.
static var phase:=PackedFloat32Array([10,30,50,60,70,75,80,85,90,95,100])
static var rotation:=PackedFloat32Array([-82,-112,-147,-158,-161,-159,-154,-143,-123,-93,-62])
static var flexion:=PackedFloat32Array([119,120,120,114,100,88,72,54,36,25,26])
static var separation:=PackedFloat32Array([-43,-41,-32,-26,-17,-11,-5,0,4,7,9])
static var elevation:=PackedFloat32Array([70,71,83,91,97,99,101,102,105,110,113])

static func timing(values:PackedFloat32Array,t:float)->float:
	return Keys.sample(phase,values,100.*(1.+t/.166))

static func ramp(a:float,b:float,t:float)->float:
	return Flight.ramp(a,b,t)

static func coil(p:Dictionary,a:Dictionary,t:float,lead:float,gait:Vector3,hop:float)->Dictionary:
	var side:float=a.side
	var mix:=ramp(-lead,minf(-.056,maxf(-.108,-lead+.086)),t)*(1.-ramp(.18,.335,t))
	if side<0.:
		mix=ramp(-lead,minf(-.055,maxf(-.122,-lead+.083)),t)*(1.-ramp(.16,.335,t))
	var support:float=clampf((p.feet[0].z-p.feet[1].z)*.8,-.24,.24)
	var airborne:=ramp(.045,.30,hop)
	var brace:=lerpf(support,.33*gait.x,airborne)
	var wind:=ramp(-.219,-.119,t)
	var plant:=ramp(-.182,.021,t)
	var chest_turn:=ramp(-.106,.014,t)
	var rise:=ramp(-.142,-.009,t)
	var finish:=ramp(-.02,.136,t)
	var pelvis:=lerpf(-.86,.19,plant)+.26*finish
	var trunk:=pelvis+deg_to_rad(timing(separation,t))+.33*finish
	pelvis+=brace*.31
	trunk+=brace*.27
	if side<0:
		var return_turn:=ramp(.129,.268,t)
		pelvis=lerpf(.42,.18,plant)+.30*finish-.51*return_turn+.24*brace
		trunk=lerpf(1.16,.68,chest_turn)-.55*finish+.36*return_turn+.21*brace
		# The racket shoulder leads across the chest. Turn the hips with
		# it, so the extra yaw is shared instead of twisting the spine.
		var turning:=0.4*(1.-ramp(.055,.271,t))
		pelvis+=turning
		trunk+=turning+0.05*(1.-chest_turn)
	var hips:=Vector3(.04-.145*rise,pelvis,.055*airborne+.035*rise*side)
	var chest:=Vector3(.07+.12*wind-.29*rise-.245*finish,trunk,-.126+.43*rise-.086*finish)
	var shift:Vector3=p.feet[4]
	var root:=Vector3(lerpf(.025,-.02,plant)*side,.878+.047*rise-.069*finish+hop,.037-.052*rise-.049*finish)
	root+=Vector3(shift.x*.72,shift.y,shift.z*.67)
	var tuck:=ramp(-.144,.014,t)
	var counter:=Vector3(-.36,.77,-.53).normalized().slerp(Vector3(-.42,-.81,-.47).normalized(),tuck)
	var fore:=Vector3(.11,.93,-.33).normalized().slerp(Vector3(.63,.55,-.76).normalized(),tuck)
	if side<0:
		var drive:=ramp(-.135,.047,t)
		var folding:=ramp(.017,.183,t)
		counter=Vector3(-0.43,-.74,.61).normalized().slerp(Vector3(-.54,-.69,.38).normalized(),drive)
		counter=counter.slerp(Vector3(-.48,-.76,-.34).normalized(),folding)
		fore=Vector3(-.42,-.63,-.65).normalized().slerp(Vector3(-.67,-.44,-.52).normalized(),drive)
		fore=fore.slerp(Vector3(.12,.26,-.87).normalized(),folding)
	var power:=clampf(a.get("power",1.),.25,1.)
	var height:float=a.tip.y-a.get("air",0.)
	# A braced lower strike keeps more bend. More reach lengthens the arm.
	var flex:=26.+11.*(1.-power)+ramp(2.33,2.19,height)*6.-ramp(2.33,2.397,height)*5.
	var turn_mix:=mix if side>0. else ramp(-lead,minf(-.022,maxf(-.066,-lead+.129)),t)*(1.-ramp(.16,.335,t))
	return {"turn":turn_mix,"mix":mix,"power":power,"flex":flex,"hips":hips,"chest":chest,"root":root,"off_arm":counter,"off_fore":fore}

static func axes(a:Vector3,b:Vector3)->Basis:
	var y:=b.slide(a).normalized()
	return Basis(a,y,a.cross(y)).orthonormalized()

static func lever(v:Vector3,n:Vector3,handle:float)->Basis:
	return axes(v,n)*axes(LEVER.normalized(),Basis(UP,-handle).z).transposed()

static func bones(q:Dictionary)->Dictionary:
	var u:Vector3=(q.elbow-q.shoulder).normalized()
	var v:Vector3=(q.wrist-q.elbow).normalized()
	return {"basis":axes(u,v),"bend":u.angle_to(v),"palm":q.palm}

static func join(a:Dictionary,b:Dictionary,w:float)->Dictionary:
	if w>=1.:return b
	if w<=0.:return a
	return {"basis":a.basis.slerp(b.basis,w),"bend":lerpf(a.bend,b.bend,w),"palm":a.palm.slerp(b.palm,w)}

# Let the strings rotate around the hand. Only at t=0 does the plane
# constrain the shaft. The most comfortable path on the elbow and wrist
# circles before and after this instant is determined by the arm, not the face.
static func impact(h:Vector3,dst:Vector3,n:Vector3,handle:float,flex:float)->Vector3:
	var delta:=dst-h
	var d:=delta.length()
	var axis:=delta/d
	var r:=LEVER.length()
	var reach2:=U*U+L*L+2.*U*L*cos(deg_to_rad(flex))
	var c:=clampf((d*d+r*r-reach2)/(2.*d*r),-.99999,.99999)
	var transverse:=n.slide(axis).normalized()
	var tangent:=axis.cross(transverse)
	var normal:=Basis(UP,-handle).z
	var along:=(normal.dot(LEVER)/r-c*n.dot(axis))/maxf(.001,transverse.dot(n))
	var radial:=sqrt(maxf(.0,1.-c*c))
	along=clampf(along,-radial,radial)
	var cross:=sqrt(maxf(.0,radial*radial-along*along))
	var spoke:=axis*c+transverse*along+tangent*cross
	return dst-r*spoke

static func through(h:Vector3,tip:Vector3,guide:Vector3,n:Vector3,side:float,bend:float,handle:float)->Dictionary:
	var delta:=tip-h
	var d:=delta.length()
	var axis:=delta/d
	var r:=LEVER.length()
	var reach:=sqrt(U*U+L*L+2.*U*L*cos(bend))
	reach=clampf(reach,d-r+.001,U+L-.0015)
	var c:=clampf((d*d+reach*reach-r*r)/(2.*d*reach),-.99999,.99999)
	var lateral:=(guide-h).slide(axis).normalized()
	var line:=axis*c+lateral*sqrt(maxf(0.,1.-c*c))
	var wrist:=line*reach
	var pole:=Vector3(.53*side,-.79,-.39).slide(line).normalized()
	var f:=clampf((U*U+reach*reach-L*L)/(2.*U*reach),-.99999,.99999)
	var arm:=line*f+pole*sqrt(maxf(0.,1.-f*f))
	var fore:=(wrist-arm*U).normalized()
	var palm:=lever((delta-wrist).normalized(),n,handle)
	return {"basis":axes(arm,fore),"bend":arm.angle_to(fore),"palm":palm}

static func arm(q:Dictionary,whole:Dictionary,t:float,side:float,dst:Vector3,n:Vector3,out:Vector3):
	var handle:=READY+(-.31 if side>0. else .38)
	var h:Vector3=q.shoulder
	var through_mix:=ramp(-.067 if side>0. else -.078,-.01666,t)
	var sweep:=ramp(.034,.229,t)
	var release:float=(whole.flex-26.)*ramp(-.047,-.004,t)
	var bend:=deg_to_rad(timing(flexion,t)+release+30.*ramp(.002,.088,t))
	var strike:={}
	if through_mix>0. and sweep<1.:
		var s:=maxf(-.01666667,t)
		var pull:=-lerpf(.442,.61,whole.power)*tanh(s/.017)
		var root:=dst-n*pull
		# The head comes up behind the hand, crests and then snaps
		# down. Extrapolating the launch backwards would force the
		# wrist to overextend at the top of a high jump.
		root.y+=n.y*pull*.78*ramp(.025,.503,pull)
		var w0:=impact(h,dst,n,handle,whole.flex)
		var guide:=w0+Vector3(-.012*side,.005,.063)*(-s/.01667)
		if t>0.:
			var away:=out if out!=Vector3.ZERO else n
			var room:=(dst-h).dot(away)
			var reach:=sqrt(maxf(0.,room*room+1.092*1.092-(dst-h).length_squared()))-room
			var free:=clampf(reach,.020,.248)
			root=dst+away*free*(1.-exp(-lerpf(14.,22.,whole.power)*minf(t,.039)/free))
			guide=w0+(away+Vector3(-.17*side,-.14,0.))*.195*(1.-exp(-62.*t))
		var near:=maxf(-.01666667,t)
		var near_bend:=deg_to_rad(timing(flexion,near)+release+30.*ramp(.002,.088,t))
		# During the upswing, keep the elbow alive instead of hyperextending.
		if t<0.:
			var radius:=sqrt(U*U+L*L+2.*U*L*cos(near_bend))+LEVER.length()-.010
			var v:=root-h
			var span:=sqrt(maxf(.001,radius*radius-v.y*v.y))
			# Preserve the downward tangent. Shorten the horizontal reach
			# as a high contact approaches anatomical extension.
			root=h+UP*v.y+v.slide(UP).limit_length(span)
		strike=through(h,root,guide,n,side,near_bend,handle)
		if t<near:strike.bend=bend
	if through_mix<1.:
		var wind:=clampf((-timing(rotation,minf(-.05,t))-82.)/79.,0.,1.)
		var lift:=deg_to_rad(timing(elevation,t)-86.)
		var u:=Vector3(.91*cos(lift),sin(lift)+.19,lerpf(.31,-.12,ramp(-.108,-.016,t))).normalized()
		if side<0.:u=Vector3(-0.52,.05+0.486*wind,-0.78).normalized()
		var hinge:=Vector3(.03*side,.84,.65).slide(u).normalized()
		if side<0.:hinge=Vector3(-0.45,.929,.194).slide(u).normalized()
		var head:=Vector3(.2*side,.98,.07).normalized().slerp(Vector3(.14*side,.16,.96).normalized(),wind)
		if side<0.:
			head=Vector3(-.76,.582,-.18).normalized().slerp(Vector3(-.58,.220,.77).normalized(),wind)
		var palm:=lever(head,Vector3(-.8*side,.23,-.36),handle)
		var draw:={"basis":axes(u,hinge),"bend":bend,"palm":palm}
		if through_mix>0.:
			var transition:=ramp(-.078 if side>0. else -.087,-.01666,t)
			var palm_path:=palm.slerp(strike.palm,transition)
			strike=join(draw,strike,through_mix)
			strike.palm=palm_path
		else:
			strike=draw
	if sweep>0.:
		var u:=Vector3(-.09*side,-.84,-.51).normalized()
		var lower:=Vector3(-.55*side,.12,-.82).normalized()
		var tail:=Vector3(-.77*side,-.46,-.44).normalized()
		var palm:=lever(tail,Vector3(.74*side,-.84,-.19),handle)
		var finish:={"basis":axes(u,lower),"bend":u.angle_to(lower),"palm":palm}
		strike=join(strike,finish,sweep)
	if whole.mix<1.:strike=join(bones(q),strike,whole.mix)
	var frame:Basis=strike.basis
	var palm:Basis=strike.palm
	q.elbow=h+frame.x*U
	q.wrist=q.elbow+(frame.x*cos(strike.bend)+frame.y*sin(strike.bend))*L
	q.palm=palm
	q.handle=lerpf(READY,handle,whole.mix)
	q.racket=palm*Basis(UP,-q.handle)
	q.grip=q.wrist-palm*HAND
	q.tip=q.grip+palm.y*LENGTH
