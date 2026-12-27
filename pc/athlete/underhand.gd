extends RefCounted
## Low returns and short forehand blocks. Work in court metres around the
## shoulder. The elbow, forearm and shaft angles pick one continuous branch
## of the reach circles. Only the follow-through reads the outgoing shuttle.
const Chain=preload("res://athlete/overhead.gd")
const F=preload("res://play/flight.gd")
const UP=Vector3.UP
const A=.31
const B=.281
const GRIP=Vector3(.038,-.046,.052)
const L=UP*.494-GRIP
const NEUTRAL=Vector3(0,.502,-.865)
const READY=1.8326

static func ramp(a:float,b:float,t:float)->float:
	return F.ramp(a,b,t)

static func sweep(start:float,end:float,t:float)->float:
	var u:=clampf((t-start)/(end-start),0.,1.)
	const RISE:=.10
	const BRAKE:=.26
	var first:=minf(u,RISE)
	var last:=maxf(0.,u+BRAKE-1.)
	var distance:=first*first/(2.*RISE)+(u-first)-last*last/(2.*BRAKE)
	return distance/(1.-.5*(RISE+BRAKE))

static func opening(q:Dictionary,pole:Vector3,fore:Vector3,shaft:Vector3,n:Vector3)->Dictionary:
	var U:=pole.normalized()
	var V:=fore.normalized()
	var H:=shaft.normalized()
	var palm:=Chain.lever(H,n,READY)
	return {"basis":Chain.axes(U,V),"bend":U.angle_to(V),"palm":palm}

static func outside(dir:Vector3,base:Vector3,arm:Vector3,theta:float)->Vector3:
	base=base.normalized()
	var n:=arm.slide(base).normalized()
	var u:=n-(dir+base)*(n.dot(dir)/(1.+dir.dot(base)))
	return u.rotated(dir,theta)

static func strike(x:Vector3,n:Vector3,shift:Vector3,h:float)->Dictionary:
	# The shoulder and elbow each keep their continuous side of a
	# circle as the racket opens. Local frame points down the lane.
	var path:=Vector3(62.1,-1.8,120.7)
	path+=Vector3(165.5,59.0,72.3)*n.x
	path+=Vector3(-27.2,13.2,-68.1)*(n.y-.55)
	path+=Vector3(117.9,86.1,126.1)*(x.y+.27)
	path+=Vector3(30.4,8.4,24.7)*(x.x-.45)
	path+=Vector3(42.4,19.0,51.1)*(x.z+.52)
	var early:=ramp(.0,-.054,shift.y)
	var floor:=ramp(-.47,-.78,x.y)
	path.x-=42.0*ramp(-.42,-.75,x.y)*early
	path.y-=14.3*ramp(-.68,-.805,x.y)
	path.x-=16.0*early*(1.-floor)
	path.x+=29.0*early*ramp(.72,.43,-x.z)*ramp(.02,.21,n.x)
	var tight:=ramp(.712,.465,h)
	path=path.lerp(Vector3(-64.0,-80.0,55.0),tight)
	path.x+=14.0*early*ramp(.64,1.03,h)
	path.z+=5.0*early*ramp(.64,1.03,h)
	var shallow:=ramp(.74,.525,h)*ramp(.38,.52,h)
	path.y+=29.0*shallow*ramp(-.24,.0,shift.y)
	path.x-=18.*shallow
	path.z+=8.*shallow
	var tucked:=ramp(.53,.268,-x.z)*ramp(.45,.575,h)*ramp(.817,.65,h)
	path.x+=10.0*tucked
	path.y+=11.0*tucked
	var fence:=ramp(.77,1.03,h)*ramp(.05,.27,n.x)*ramp(.55,.29,x.x)
	var raised:=ramp(1.34,1.53,h)*ramp(.16,.31,n.x)
	path.y-=7.0*raised
	var t:=deg_to_rad(clampf(path.x,-99.,112.-23.*fence+8.0*raised))
	var p:=deg_to_rad(path.y)
	var fold:=deg_to_rad(clampf(path.z,20.,102.0))
	return rig(x,n,shift,t,p,fold,false)

# Smooth pose fit in shoulder space. Inputs are placement, intended
# direction and height, with extra forearm rotation for cross-court cuts.
static func guide(x:Vector3,n:Vector3,shift:Vector3,h:float)->Dictionary:
	var path:=Vector3(4.69,41.61,52.06)
	path+=Vector3(21.15,62.45,9.8)*(n.x-.10)
	path+=Vector3(18.04,-42.74,-11.17)*(n.y-.627)
	path+=Vector3(11.09,-19.61,23.18)*(x.x+.49)
	path+=Vector3(-52.12,-6.21,-6.27)*(x.y+.235)
	path+=Vector3(24.43,7.36,34.95)*(x.z+.36)
	path+=Vector3(-0.85,14.42,-3.91)*ramp(.756,.28,h)
	path+=Vector3(3.39,-26.83,-3.07)*ramp(.967,1.399,h)
	var low:=ramp(.51,.33,h)
	var side:=maxf(ramp(.29,.63,n.x),ramp(.072,.32,n.x)*low)
	side*=1.-ramp(.0,.045,shift.y)
	var cut:=ramp(.004,-.33,n.x)*ramp(.863,1.26,h)
	path+=Vector3(14.0,22.0,0.)*side+Vector3(-14.,-3.,43.)*cut
	var t:=deg_to_rad(clampf(path.x,-78.,93.))
	var p:=deg_to_rad(clampf(path.y,-69.,108.))
	var fold:=deg_to_rad(clampf(path.z,24.,102.))
	return rig(x,-n,shift,t,p,fold,true)

# First solve in the planned plane, then transport the elbow pole as
# the wrist moves through impact. Both segments retain their rest lengths.
static func rig(x:Vector3,n:Vector3,shift:Vector3,t:float,p:float,fold:float,backhand:bool)->Dictionary:
	var target:=x+shift*0.680
	var d:=target.length()
	var axis:=target/d
	var r:=sqrt(L.length_squared()+B*B+2.*B*L.length()*cos(fold))
	r=clampf(r,d-A+.018,d+A-.019)
	var c:=clampf((d*d+A*A-r*r)/(2.*d*A),-.99999,.99999)
	var pole:=outside(axis,Vector3(.62,-.39,-.715),Vector3(.50,-.7,.59),t)
	if backhand:pole=outside(axis,Vector3(-.55,-.39,-.60),Vector3(.66,-.4,-.78),t)
	var u:=axis*c+pole*sqrt(maxf(.0,1.-c*c))
	var rest:=target-A*u
	var dir:=rest.normalized()
	var f:=clampf((r*r+B*B-L.length_squared())/(2.*r*B),-.99999,.99999)
	var radial:=outside(dir,Vector3(.62,-.3,-.71),Vector3(-.63,-.18,-.75),p)
	if backhand:radial=outside(dir,Vector3(-.78,-.33,-.21),Vector3(-.34,-.11,-1.),p)
	var v:=dir*f+radial*sqrt(maxf(.0,1.-f*f))
	var head:=(rest-B*v).normalized()
	var stored:=Chain.axes(head,v)*Chain.axes(L.normalized(),NEUTRAL.normalized()).transposed()
	var face0:=stored*Basis(UP,-READY).z
	var roll0:=atan2(head.dot(face0.cross(n)),face0.slide(head).dot(n))
	var angle:=0.424 if backhand else .42
	var hold:=READY-clampf(roll0,-angle,angle)
	var palm:=Chain.lever(head,n,hold)
	if shift.length_squared()>.000000001:
		var diff:=x+shift
		var range:=diff.length()
		var right:=diff/range
		var radius:=L.length()
		var w0:=target-head*radius
		var lever:=(head*radius+shift*0.1344).normalized()
		var along:=(range*range+radius*radius)/(2.*radius*range)
		var lo:=minf(.9999,along-.574*.574/(2.*radius*range))
		var hi:=minf(.9999,along-.219*.219/(2.*radius*range))
		var proj:=clampf(lever.dot(right),lo,hi)
		lever=right*proj+lever.slide(right).normalized()*sqrt(maxf(0.,1.-proj*proj))
		var wrist:=diff-lever*radius
		var line:=wrist.normalized()
		var aim:=Quaternion(w0.normalized(),line)*u
		var arm:=wrist.length()
		var start:=clampf((arm*arm+A*A-B*B)/(2.*arm*A),-.99999,.99999)
		u=line*start+aim.slide(line).normalized()*sqrt(maxf(.0,1.-start*start))
		v=(wrist-A*u).normalized()
		palm=Basis(Quaternion(head,lever))*palm
	return {"basis":Chain.axes(u,v),"bend":u.angle_to(v),"handle":hold,"palm":palm}

static func ramp_pose(a:Dictionary,b:Dictionary,w:float)->Dictionary:
	if w>=1.:return b
	if w<=0.:return a
	var u:Vector3=a.basis.x.slerp(b.basis.x,w)
	var f:Vector3=a.basis.x*cos(a.bend)+a.basis.y*sin(a.bend)
	var g:Vector3=b.basis.x*cos(b.bend)+b.basis.y*sin(b.bend)
	var v:=f.slerp(g,w)
	return {"basis":Chain.axes(u.normalized(),v),"bend":u.angle_to(v),"palm":a.palm.slerp(b.palm,w)}

static func arm(q:Dictionary,t:float,lead:float,dst:Vector3,n:Vector3,out:Vector3,style:String,pull:float,speed:float,weight:float,target:Vector3,rel:float):
	var drive:=style=="drive"
	var net:=style=="net" or style=="drop"
	var lift:=style=="lift"
	var load:=ramp(-lead,minf(-.01666,maxf(-.103,-lead+.14)),t)*(1.-ramp(.174,.337,t))
	if drive:load=ramp(-lead,minf(-.033,maxf(-.107,-lead+.103)),t)*(1.-ramp(.191,.337,t))
	var press:=ramp(-minf(lead*.85,.084),-maxf(.01666,lerpf(0.033,.01666,ramp(.09,.131,lead))) if drive else -.01666,t)
	press=1.-(1.-press)*ramp(.073,.148,lead)
	var deep:=ramp(.94,.29,rel)
	var exit:=sweep(.034,0.237+.05*deep,t) if lift else ramp(.034,.147 if drive else .169,t)
	var pose:={}
	var handle:=READY
	var shoulder:Vector3=q.shoulder
	if press>0. and exit<1.:
		var point:=Vector3.ZERO
		var estimate:=target-Vector3(.074,1.244-.16*ramp(.94,.25,rel),-.007)
		var socket:=estimate.lerp(dst-shoulder,ramp(-.073,-.033 if drive else -.017,t)*(1.-ramp(.034,0.193,t)))
		if t<-.016666 and not drive:
			var early:=ramp(-.016666,-.038,t)*ramp(.31,0.64,rel)
			socket.z=lerpf(socket.z,minf(socket.z,-0.51),early)
			socket.x=lerpf(socket.x,maxf(socket.x,0.51),early)
		if t<0.:
			var clipped:=.90 if not drive else 0.812
			if lift:clipped-=.37*ramp(.53,.29,rel)*ramp(-.028,-.012,t)
			point-=n*(pull-clipped*maxf(.0,pull-0.0670))
		if t>0.:
			var away:=n if out==Vector3.ZERO else out
			var limit:=.13 if lift else .17
			point+=away*limit*(1.-exp(-speed*minf(t,.04)/limit))
		pose=strike(socket,n,point,rel)
		handle=pose.handle
	if press<1.:
		var ready:=opening(q,Vector3(.56,-.74,.13),Vector3(.23,-.36,-.84),Vector3(.86,-.33,-.31),Vector3(.0,.44,-.89))
		if lift:
			ready=opening(q,Vector3(.59,-.82,.12),Vector3(.24,-.49,-.82),Vector3(.83,-.638,-.31),Vector3(.0,.52,-.86))
		if drive:
			var slope:=ramp(.27,.376,n.y)
			slope+=0.12*slope
			ready=opening(q,Vector3(.6,-.68,-.13),Vector3(.31,-.12,-.87),Vector3(.85,.60-.76*slope,-.22),Vector3(.0,.12,-.95))
		if not pose:pose=ready
		else:pose=ramp_pose(ready,pose,press)
		handle=lerpf(READY,handle,press)
	if exit>0.:
		var finish:=opening(q,Vector3(.24,-.77,-.51),Vector3(-.08,.26-0.15*deep,-.94),Vector3(.49,.92-0.3*deep,-.61),Vector3(-.34,.55,-.94))
		if lift:
			var high:=1.-ramp(.77,.46,rel)
			finish=opening(q,Vector3(.21,-.77+.09*high,-.51-.15*high),Vector3(-.08,.26-.15*deep+.17*high,-.94),Vector3(.49-.08*high,.92-.3*deep,-.61+.12*high),Vector3(-.34,.55,-.94))
		if drive:
			finish=opening(q,Vector3(.38,-.8,-.48),Vector3(-.11,.04,-.91),Vector3(.62,.775,-.5),Vector3(-.02,.07,-1.))
		elif net:
			finish=opening(q,Vector3(.28,-.79,-.46),Vector3(.1,.04,-.96),Vector3(.68,.51,-.5),Vector3(-.05,.62,-.81))
		if not pose:pose=finish
		else:pose=ramp_pose(pose,finish,exit)
		handle=lerpf(handle,READY,exit)
	set_pose(q,pose,handle,load)

static func back(q:Dictionary,t:float,lead:float,dst:Vector3,n:Vector3,out:Vector3,style:String,pull:float,speed:float,target:Vector3,rel:float,tracking:float):
	var lift:=style=="lift"
	var clear:=style=="clear"
	var room:=ramp(.32,.48,-target.x)
	var enter:=-lerpf(lerpf(0.019,0.029,room),.043,ramp(.088,.155,lead))
	var blind:=ramp(.121,.084,lead)*(1.-ramp(.04,.64,tracking))
	var stop:=lerpf(minf(enter,maxf(-.107,-lead+.142)),-.0156,0.98*blind)
	var u:=clampf((t+lead)/(lead+stop),.0,1.)
	var load:=lerpf(ramp(.0,1.,u),u,0.6*blind)*(1.-ramp(.174,.337,t))
	var press:=ramp(-minf(lead*.88,.112),enter,t)
	press=1.-(1.-press)*ramp(.073,.154,lead)
	var deep:=ramp(1.16,.32,rel)
	var exit:=sweep(.034,.235+(0.281-.235)*deep,t) if lift else ramp(.034,.211 if clear else .178,t)
	var pose:={}
	var handle:=READY
	var shoulder:Vector3=q.shoulder
	if press>0. and exit<1.:
		var point:=Vector3.ZERO
		var estimate:=target-Vector3(.068-.151*deep,1.305-.325*deep,-.211-.136*deep)
		estimate.x=maxf(estimate.x,-0.604)
		var socket:=estimate.lerp(dst-shoulder,ramp(-.076,enter,t)*(1.-ramp(.034,.196,t)))
		if t<0.:
			var early:=ramp(enter,enter-.033,t)
			socket.z=lerpf(socket.z,minf(socket.z,-0.373),early)
			socket.x=lerpf(socket.x,clampf(socket.x,-0.565,-.395),early)
			var hold:=pull-0.773*maxf(.0,pull-.067)
			var build:=1.4*maxf(.0,-t-.016667)
			var close:=(1.-ramp(.365,.485,-target.x))*ramp(.77,.51,rel)
			var recoil:=n
			recoil.x*=1.-0.76*close
			point-=recoil.normalized()*(hold+minf(.091,build))
			point.x-=0.05*close*ramp(-.016666,-.037,t)
			var scoop:=ramp(.82,.48,rel)*ramp(-.017,-.034,t)
			socket.x+=0.07*ramp(.50,.26,rel)*ramp(-.01667,-.036,t)*ramp(.45,.63,-target.x)
			socket.z-=0.05*scoop*ramp(-.085,-.041,t)
			var knee:Vector3=q.legs[0].knee
			var clearance:=shoulder+socket+point-knee
			var space:=0.157+.064*ramp(-.016666,-.037,t)
			var away:=maxf(.0,space-clearance.length())
			# A deep backhand can load on the near side of the lead knee.
			# Route the strings outside it, easing off before impact. The
			# shoulder, wrist and grip are still solved as a single chain.
			var across:=ramp(.31,.14,Vector2(clearance.x,clearance.y).length())
			var arc:=across*ramp(-.17,-.04,clearance.z)*ramp(-.012,-.031,t)
			var ease:=ramp(-.0084,-.018,t)
			var around:=across*ease*ramp(-.21,-.06,clearance.z)
			point.x-=.112*arc
			point.y+=.065*arc
			point.z-=away*ease*(1.-.65*around)
			point.z+=.01*arc*ramp(-.013,-.045,t)-.03*arc*ramp(-.043,-.027,t)
		if t>0.:
			var away:=n if out==Vector3.ZERO else out
			var limit:=.148 if lift else .17
			point+=away*limit*(1.-exp(-speed*minf(t,.04)/limit))
		pose=guide(socket,n,point,rel)
		handle=pose.handle
	if press<1.:
		var down:=ramp(.115,.175,lead)*ramp(.59,.82,rel)*ramp(1.32,1.1,rel) if lift else .0
		var ready:=opening(q,Vector3(.35,-.59-0.1*down,-.78),Vector3(-.73,-.26-.32*down,-.64),Vector3(-.92,.05-.37*deep-0.49*down,-.10),Vector3(-.045,-.72,.69))
		if not pose:pose=ready
		else:pose=ramp_pose(ready,pose,press)
		handle=lerpf(READY,handle,press)
	if exit>0.:
		var up:=1. if lift or clear else .0
		var carry:=ramp(.61,.89,rel)*ramp(1.37,1.14,rel) if lift else .0
		var recede:=0.305*ramp(.64,.31,rel)-0.135*carry
		var closing:=opening(q,Vector3(.39,-.66+.21*up-.67*recede,-.76),Vector3(-.52,.13+.186*up-recede,-.94),Vector3(-.71,.37+.461*up-.92*recede,-.48),Vector3(.23,-.751,.837))
		if not pose:pose=closing
		else:pose=ramp_pose(pose,closing,exit)
		handle=lerpf(handle,READY,exit)
	if t<-.01667 and blind>0.:
		var early:=blind*0.085*ramp(-lead,-lead*.75,t)*ramp(-.016666,-lead*.68,t)
		load=clampf(load+(1.-load)*early,.0,1.)
	set_pose(q,pose,handle,load)

static func set_pose(q:Dictionary,pose:Dictionary,handle:float,load:float):
	var shoulder:Vector3=q.shoulder
	if load<1.:pose=ramp_pose(Chain.bones(q),pose,load)
	var frame:Basis=pose.basis
	var palm:Basis=pose.palm
	q.elbow=shoulder+frame.x*A
	q.wrist=q.elbow+(frame.x*cos(pose.bend)+frame.y*sin(pose.bend))*B
	q.palm=palm
	q.handle=lerpf(READY,handle,load)
	q.racket=palm*Basis(UP,-q.handle)
	q.grip=q.wrist-palm*GRIP
	q.tip=q.grip+palm.y*.494
