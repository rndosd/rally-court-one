extends RefCounted
## Read only recorded snapshots. A clip can end before any post-contact
## event. In particular, no trajectory is extrapolated to the ground.
const HZ=120

static func locate(list:Array, stamp:float)->int:
	if stamp<0. or stamp<list.front().f.clock-.0001 or stamp>list.back().f.clock+.0001:
		return -1
	var index=clampi(roundi((stamp-list.front().f.clock)*HZ),0,list.size()-1)
	# Real time and the game clock can diverge during hit stop.
	while index>0 and list[index-1].f.clock>=stamp-.0001:index-=1
	while index<list.size()-1 and list[index].f.clock<stamp-.0001:index+=1
	return index

static func analyze(list:Array, anchor:int)->Dictionary:
	var at:Dictionary=list[anchor].f
	var last:Dictionary=at.eye.get("step",{})
	if last.is_empty() or absf(last.at-at.clock)>.0001:return {}
	var end=anchor
	for i in range(anchor+1,list.size()):
		var f:Dictionary=list[i].f
		var step:Dictionary=f.eye.get("step",{})
		if not step.is_empty() and step.at==last.at:last=step
		end=i
		if f.legId!=at.legId or f.phase!="play":break
	var first=locate(list,last.first)
	var data={"step":last,"onset":first,"end":end}
	for k in ["observed","perceived","brake_at","recovered_at","returned_at","ended_at"]:
		data[k]=locate(list,last.get(k,-1.))
	# Neutral reference is a lateral difference only, not a predicted path.
	var p=at.players[last.id]
	data.base=Vector2(p.x-last.dx,p.z)
	data.impact=Vector2(at.ball.p.x,at.ball.p.z)
	var travel=PackedVector2Array()
	var cork=PackedVector2Array()
	for i in range(end+1):
		var f=list[i].f
		var player=f.players[last.id]
		travel.append(Vector2(player.x,player.z))
		if i>=anchor:cork.append(Vector2(f.ball.p.x,f.ball.p.z))
	# Reconstruct player input *only in review*. The final drag and release
	# can occur in the same tick, leaving no held frame at that position.
	data.reverse=-1
	# The first visible lean need not be the one that survived the
	# opponent's delayed read. Prefer the actual evidence when available.
	data.shown=last.get("cue",0)
	var previous=0
	var up=locate(list,at.eye.release_at)
	if up>=0:
		up=mini(up+1,anchor)
		for j in range(maxi(0,locate(list,at.eye.press_at)+1),up+1):
			var eye=list[j].f.eye
			if eye.held and absf(eye.prep.x)>=.25 and data.shown==0:
				data.shown=int(signf(eye.prep.x))
			var x=at.eye.coach.drag.x if j==up else eye.aim.x
			if absf(x)<.095:continue
			var direction=int(signf(x))
			if previous*direction<0:data.reverse=j
			previous=direction
	data.travel=travel
	data.cork=cork
	data.start=maxi(0,mini(first if first>=0 else anchor,anchor-42))
	if data.observed>=0:data.start=mini(data.start,data.observed)
	return data

# Project a ground marker with the recorded eye pose, not the live camera.
static func project_feet(camera:Dictionary, center:Vector3, fov:float)->PackedVector2Array:
	var arc=PackedVector2Array()
	var focal=450./tan(deg_to_rad(fov)*.5)
	var inverse=camera.basis.inverse()
	for i in 33:
		var angle=TAU*i/32.
		var v=inverse*(center+Vector3(cos(angle),0,sin(angle))*.47-camera.position)
		if v.z>-.1:return PackedVector2Array()
		arc.append(Vector2(800,450)+Vector2(v.x,-v.y)*(focal/-v.z))
	return arc

# One constant framing adjustment per clip so that jumps in the replay
# never trigger a zoom. Original positions, animation and camera motion stay
# intact. The original field of view and pitch are restored with V.
static func framing(list:Array, anchor:int, step:Dictionary, fov:float, touch:=false)->Vector2:
	var high=0.
	var low=0.
	var onset=locate(list,step.first)
	if onset<0:onset=anchor
	# On the phone the scrubber begins at 591 of 900 UI units. Frame
	# the first step and contact above it, before the departing cork
	# climbs away. Apply one fixed pitch and FOV throughout the clip.
	var tail:=2 if touch else 25
	for i in range(maxi(0,onset-3),mini(list.size(),anchor+tail)):
		var camera=list[i].r.v
		var player=list[i].f.players[step.id]
		var ground=Vector3(player.x,0.,-player.z)
		var cork:Vector3=list[i].f.ball.p
		var inverse=camera.basis.inverse()
		for point in [ground,Vector3(cork.x,cork.y,-cork.z),ground+Vector3.UP*2.]:
			var v=inverse*(point-camera.position)
			if v.z>=-.1:continue
			var angle=atan2(v.y,-v.z)
			high=maxf(high,angle)
			low=minf(low,angle)
	var wide=fov
	var below:=.21 if touch else .64
	var tilt:=.45 if touch else .17
	while wide<=83.:
		var half=tan(deg_to_rad(wide)*.5)
		var lower=maxf(-tilt,high-atan(half*.55))
		var upper=minf(tilt,low+atan(half*below))
		if lower<=upper:return Vector2(wide,clampf(0.,lower,upper))
		wide+=2.
	var center:float=(high+low)*.5
	if touch:
		var half:=tan(deg_to_rad(83.)*.5)
		center-=.5*(atan(half*.55)-atan(half*below))
	return Vector2(83.,clampf(center,-tilt,tilt))
