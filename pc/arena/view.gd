extends RefCounted
## Court positions are metres. Rotation belongs to the head, not to the
## racket. The target is taken from visible movement, never from a future path.
const HEIGHT=1.636
var position:=Vector3.ZERO
var rotation:=Vector3.ZERO
var basis:=Basis.IDENTITY
var velocity:=Vector3.ZERO
var look:=Vector2.ZERO
var stable:=false
var tracking:=1.
var bob:=0.
var initialized:=false
var last_dir:=Vector3.FORWARD
var kinematic:=Vector3.ZERO
var t:=0.
var roll:=0.
var swing_drop:=0.
var _last:=-1.
var angular_speed:=Vector2.ZERO

static func world(v:Vector3)->Vector3:
	return Vector3(v.x,v.y,-v.z)

func reset():
	initialized=false
	_last=-1.
	t=0.
	angular_speed=Vector2.ZERO
	rotation=Vector3.ZERO
	look=Vector2.ZERO
	last_dir=Vector3.FORWARD
	roll=0.
	swing_drop=0.
	bob=0.

func update(f:Dictionary,dt:float)->void:
	if is_equal_approx(f.clock,_last) and initialized:return
	var p=f.players[0]
	var direct:bool=not f.eye.get("auto",true)
	var ball:Vector3=world(f.ball.p)
	var aim:Vector3=ball
	var speed=Vector2(p.vx,p.vz).length()
	var playing=f.phase=="play"
	var a=p.act
	var drop=.0
	var reach=0.
	var down=0.
	var since:float=f.clock-f.since
	var hi=bool(f.eye.serving)
	if a and a.has("tip"):
		var d=absf(float(f.clock)-a.at)
		var low=float(a.tip.y)-float(p.y)
		var h=1.-smoothstep(.02,.39,d)
		drop=clampf(1.328-low,.0,.945)*.536*h
		if a.kind=="dive":drop=maxf(drop,.522*h)
		reach=clampf((a.tip.x-p.x)*.11,-.14,.14)*h
		down=smoothstep(.0,1.,h)
	elif playing and f.receiver==0 and p.lead:
		var diff=Vector3(p.x,1.45,-p.z).distance_to(ball)
		var h=1.-smoothstep(.85,2.3,diff)
		drop=.22*clampf(1.66-ball.y,.0,1.)*h
	var grounded=1.-smoothstep(.02,.135,p.y)
	var locomotion=clampf(speed/4.45,0.,1.)*grounded
	t+=dt*(8.9+speed*1.73)
	swing_drop=lerpf(swing_drop,drop,1.-exp(-dt*19.))
	bob=lerpf(bob,locomotion*(.017*sin(t)-.026)+.0034*sin(f.clock*2.39),1.-exp(-dt*24.))
	var micro=0. if stable or direct else 1.
	if direct:reach*=.85
	var target=Vector3(p.x+reach,HEIGHT+float(p.y)*(.67 if stable else .89)+bob*micro-swing_drop,-p.z+.056)
	target.x+=clampf(p.vx*.009,-.042,.042)*micro
	target.z+=down*.008
	# More room in front of the eyes at the last step. Keep this constant
	# through contact so the view never zooms to follow a particular shot.
	if direct:target.z+=0.22
	if hi:target.y-=.009
	if not initialized:
		position=target
		velocity=Vector3.ZERO
	else:
		var k=1.-exp(-dt*(24. if direct else (21.8 if stable else 28.)))
		var step=(target-position).limit_length(maxf(.042,.29+dt*7.))*k
		position+=step
		velocity=step/maxf(.001,dt)
	var relative:Vector3=aim-position
	var passed=smoothstep(-.129,.59,relative.z)
	if hi:
		relative=Vector3(-.127,-.272,-1.096)
	elif f.phase in ["point","end"]:
		relative=relative.lerp(Vector3(-.34*position.x,-.43,-5.52),smoothstep(.09,.664,since))
	elif not playing:
		relative=relative.lerp(Vector3(-.47*position.x,-.25,-5.),.395)
	elif direct:
		# Ease past the shoulder continuously. The old front/back switch
		# snapped to a different vector when crossing a fixed depth.
		var forward:=smoothstep(-.83,.02,relative.z)
		var safe_depth:=-sqrt(maxf(0.,-relative.z)**2+(0.55+.27*absf(relative.x))**2)
		relative.z=lerpf(minf(relative.z,-.05),safe_depth,forward)
		relative.x=lerpf(relative.x,clampf(relative.x,-1.07,1.07),forward)
		relative.y=lerpf(relative.y,clampf(relative.y,-.50,1.27),forward)
	elif relative.z>-.339:
		# Never wrench the head around when a shuttle has passed, or when
		# the doubles partner is returning from a metre behind the player.
		relative.z=minf(-.339,-.38-.63*absf(relative.x))
		relative.x=clampf(relative.x,-1.07,1.07)
		relative.y=clampf(relative.y,-.41,1.27)
	var span=maxf(.407,-relative.z)
	var horizontal=maxf(.48,Vector2(relative.x,span).length())
	var turn=clampf(-atan2(relative.x,span),-1.14,1.14)
	var nod=clampf(atan2(relative.y,horizontal),-.751,1.31)
	var near=1.-smoothstep(.64,3.937,horizontal)
	var top=smoothstep(.27,.95,nod)
	var focus=.876-.281*near+.081*top
	var pan=turn*focus
	var tilt=nod*(.851-.208*near+.20*top)-.024
	if playing and f.receiver==0 and p.lead:
		# Use the observed depth, before the behind-head clamp. Dip for
		# a block close to the body and let go as it passes the shoulder.
		var depth:=position.z-ball.z
		var centre:=1.-smoothstep(.45,.62,absf(relative.x))
		if depth<.65:
			var front:=smoothstep(-.10,.20,depth)*(1.-smoothstep(.32,.65,depth))
			tilt-=.22*front*centre*smoothstep(-.12,.28,position.y-ball.y)
		elif a and a.has("tip") and tilt<-.24:
			# With the arm extended, brake early enough to see the rise
			# after impact. Keep a low cork within the vertical field.
			var edge:=atan2(relative.y,.90*depth)+deg_to_rad(25.)
			var brake:=centre*smoothstep(.65,.84,depth)
			tilt=lerpf(tilt,clampf(edge,tilt,-.24),brake)
	var halfway=atan2(position.x,6.8)
	var blend=smoothstep(1.06,1.32,absf(nod))
	pan=lerpf(pan,halfway,blend*.75)
	if not direct and f.phase=="play" and f.receiver==1 and since<.198:
		# Give the swing a few frames of follow-through before tracking the return.
		var ease=smoothstep(.017,.203,since)
		pan=lerpf(look.x,pan,ease)
		tilt=lerpf(look.y,tilt,ease)
	if not playing and hi:
		tilt=-.164
		pan=.09
	if playing and f.receiver==0 and not p.lead:
		pan=clampf(pan,-.57,.57)
		tilt=clampf(tilt,-.24,.65)
	if direct:
		pan=lerpf(pan,turn*.712,.586*smoothstep(.43,.79,absf(turn))*smoothstep(.32,.72,near))
	elif absf(turn)>.59 and near>.53:pan=lerpf(pan,turn*.712,.586)
	if passed>0. and not hi:
		pan=lerpf(pan,halfway,passed)
		tilt=lerpf(tilt,-.074,passed)
	if direct:
		_look_manual(f,Vector2(pan,tilt),turn,nod,position.z-ball.z,dt)
	else:
		# Lower the angular velocity, not the ability to look up, in comfort mode.
		var rate=1.-exp(-dt*(12.8 if stable else 17.5))
		var desired=Vector2(pan,tilt)*tracking
		if not initialized:look=desired
		else:
			var angular=(desired-look)*rate
			var limit=3.16 if stable else 4.72
			var want=(angular/dt).limit_length(limit)
			angular_speed=angular_speed.move_toward(want,dt*(32. if stable else 59.))
			look+=angular_speed*dt
	var bank=clampf(-.0049*p.vx+look.x*.018-.012*reach,-.029,.029)*micro
	roll=lerpf(roll,bank,1.-exp(-dt*8.64))
	rotation=Vector3(look.y,look.x,roll)
	basis=Basis.from_euler(rotation)
	kinematic=Vector3(p.x,HEIGHT+p.y,-p.z)
	initialized=true
	_last=f.clock

# When the player steers, the court is the primary reference for movement.
# Allow the cork to travel across the view instead of turning with each step.
# Only the currently visible direction and velocity inform the corrections.
func _look_manual(f:Dictionary,target:Vector2,turn:float,nod:float,depth:float,dt:float):
	var player=f.players[0]
	var incoming:bool=f.phase=="play" and player.lead and f.receiver==0
	var close:=smoothstep(2.38,.7,depth)
	if not f.eye.serving:
		# Release both axes toward the court when a wide shuttle passes
		# the shoulder. A reachable low block keeps its full follow.
		var lateral:=absf(f.ball.p.x-position.x) if incoming else 0.
		var front:=smoothstep(-.62,.05,depth-.8*smoothstep(1.,1.7,lateral))
		var low:=smoothstep(-.08,.27,-nod)
		var pickup:=smoothstep(1.35,.53,depth)*smoothstep(.21,-.23,nod)
		var pan:=target.x*(.26+low*.28+pickup*.25)
		# A rising cork can cross the upper half of the screen without
		# dragging the court sideways during a last-second correction.
		var margin:=lerpf(.397,.565,smoothstep(-.045,.30,nod))
		var edge:=maxf(0.,absf(turn)-margin)
		target.x=lerpf(atan2(position.x,6.8)*.34,signf(target.x)*maxf(absf(pan),edge),front)
		# Hold the horizon through an overhead. Allow room for a rising
		# shuttle and start looking down early for a falling low return.
		var tilt:=target.y*(.40 if target.y>0. else .97)
		if incoming:
			var high:=smoothstep(.02,.39,nod)
			if not player.act or not player.act.has("tip"):high*=.82
			tilt=lerpf(tilt,maxf(tilt,.27),close*high)
			tilt-=.201*smoothstep(2.61,.7,depth)*smoothstep(.46,-.20,nod)*smoothstep(.05,1.65,-f.ball.v.y)
		tilt-=pickup*.045
		target.y=lerpf(-.06,clampf(tilt,nod-.33,nod+.08),front)
		if f.phase=="play" and f.receiver==1:
			target=look.lerp(target,smoothstep(.03,.225,f.clock-f.since))
	target*=tracking
	# Once the last low contact has passed, let the shuttle fall out
	# of view. Brake towards the net instead of looking down at the floor.
	# Keep tracking a live arm all the way through the swing.
	var passed_low:bool=incoming and f.get("cue") and f.cue.get("lowTime",1.)<=0. \
		and (not player.act or player.act.kind=="miss")
	if passed_low or f.phase in ["point","end"]:
		var settle:=0. if passed_low else smoothstep(0.,.45,f.clock-f.since)
		target=look.lerp(Vector2(atan2(position.x,6.8)*.34,-.06)*tracking,.16+.84*settle)
	if not initialized:
		look=target
		return
	# Spend the extra turning speed only on a low block or wide pickup.
	var urgent:=0.
	var wide:=0.
	if incoming:
		var side:=smoothstep(.41,.91,absf(turn))
		urgent=maxf(smoothstep(.48,-.08,nod)*close,side*smoothstep(2.6,1.5,depth))
		wide=maxf(side,urgent*smoothstep(.30,.75,absf(turn)))
	var rate:=1.-exp(-dt*(8.3 if stable else 10.))
	var want:Vector2=(target-look)*rate/dt
	# Ease the head through the stroke if the cork is already framed.
	# Keep the full correction for a low or lateral pickup.
	if incoming and player.act and player.act.has("tip"):
		var framed:=1.-smoothstep(.19,.43,absf(nod-look.y))
		framed*=1.-smoothstep(.36,.71,absf(turn-look.x))
		var settle:=1.-smoothstep(.035,.17,absf(f.clock-player.act.at))
		want*=1.-.8*settle*framed
	var retreat:=smoothstep(0.6,-.40,depth) if incoming else 0.
	var peripheral:=smoothstep(.32,.64,absf(turn-look.x))
	var yaw:=lerpf(.48,lerpf(.96,1.18,peripheral),wide)
	# Let the incoming shuttle move inside the view before turning the
	# court. A steep descent just ahead needs the original pitch response
	# until the player has actually committed to a stroke.
	if incoming:
		var centred:=1.-smoothstep(.34,.64,absf(turn-look.x))
		var calm:=centred*(1.-smoothstep(.10,.37,absf(nod-look.y)))
		if not player.act or not player.act.has("tip"):
			calm*=1.-smoothstep(.45,1.5,-f.ball.v.y)*smoothstep(2.5,1.3,depth)
		yaw*=1.-.38*centred
		want*=1.-.42*calm
	want.x=clampf(want.x,-yaw,yaw)
	# The calmer pan still needs some vertical speed for a rising clear.
	var lift:=smoothstep(0.2,0.46,nod-look.y) if incoming else 0.
	var track:=maxf(urgent,0.22*lift)
	var speed:=lerpf(1.12,1.86,track)
	speed=lerpf(speed,1.12,retreat)
	want=want.limit_length(speed*(0.9 if stable else 1.))
	var accel:=lerpf(11.0,17.0,track)
	# Soften small reversals even below the acceleration limit.
	var blend_time:=lerpf(.044,.008,smoothstep(.06,.47,track))
	var error:=want-angular_speed
	angular_speed+=(error*minf(1.,dt/blend_time)).limit_length(dt*accel)
	look+=angular_speed*dt

func snapshot()->Dictionary:
	return {"position":position,"basis":basis,"rotation":rotation}
