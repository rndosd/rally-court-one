extends RefCounted
## One short circular buffer at 120 Hz. Replaying never asks physics to
## generate an earlier point again or erases the live player's inputs.
const HZ=120
const CAP=HZ*7
const PRE=221
const POST=90
var frames=[]
var ticks=0
var hit=-1
var backstop=-1
var chosen=-1
var made=false
var previous=[]
var previous_at=-1

func _init():
	frames.resize(CAP)

func clear():
	recent.clear()
	pending_hit=-1
	_pending_start=-1
	ticks=0
	hit=-1
	chosen=-1
	backstop=-1
	previous_at=-1
	made=false
	previous=[]
	frames.clear()
	frames.resize(CAP)

func push(frame:Dictionary,state:Dictionary,events:Array):
	var i=ticks
	# Seal before overwriting an open clip's first sample. Normal shots
	# end on the next actual contact or point, including a long clear.
	if pending_hit>=0 and i-_pending_start>=CAP:_seal_return()
	frames[i%CAP]={"f":frame,"r":state}
	ticks+=1
	for e in events:
		if e.type=="hit":
			_seal_return()
			if e.player==0:
				if e.get("kind","")!="serve" and frame.eye.get("step",{}):
					if recent.size()>=RECENT_LIMIT:recent.pop_front()
					pending_hit=i
					_pending_start=_return_start(i)
				hit=i
				chosen=i
				made=true
				backstop=i
			elif e.team==1:
				backstop=i
				if not made:chosen=-1
		elif e.type=="miss" and e.player==0:
			chosen=i
			made=false
		elif e.type=="point":
			_seal_return()
			if e.winner!=0 and backstop>hit:
				made=false
				if chosen<=backstop:chosen=nearest_eye(backstop,i)
			_stash()
	if chosen>=0 and i-chosen==POST:_stash()
	elif chosen>=0 and i-chosen>=CAP-2:
		chosen=-1
		made=false

func nearest_eye(a:int,b:int)->int:
	var best=b
	var span=INF
	for i in range(maxi(maxi(a,b-190),ticks-CAP),b+1):
		var frame=frames[i%CAP].f
		var loc=frame.players[0]
		var dist=frame.ball.p.distance_squared_to(Vector3(loc.x,1.37+loc.y,loc.z))
		if dist<span:
			span=dist
			best=i
	return best

func _stash():
	if chosen<0 or chosen<ticks-CAP:return
	var k=pack()
	previous=k.list
	previous_at=k.index

func pack()->Dictionary:
	if chosen<0 and previous_at>=0:return {"list":previous,"index":previous_at}
	var middle=chosen if chosen>=0 else ticks-1
	if ticks>=CAP and middle-PRE<ticks-CAP and previous_at>=0:
		return {"list":previous,"index":previous_at}
	var first=maxi(0,maxi(ticks-CAP,middle-PRE))
	var segment=[]
	for i in range(first,mini(middle+POST+1,ticks)):
		segment.append(frames[i%CAP])
	return {"list":segment,"index":clampi(middle-first,0,maxi(0,segment.size()-1))}

func available()->bool:
	return chosen>=0 or previous_at>=0

# Keep the last four human returns, including those followed by a miss.
# Records share the original immutable snapshots. Never simulate extra frames
# for a replay opened while the shuttle is still in the air.
const RECENT_LIMIT=4
const READ_PRE=110
var recent:Array=[]
var pending_hit:=-1
var _pending_start:=-1

func _return_start(at:int)->int:
	var oldest=maxi(0,ticks-CAP)
	var start=maxi(oldest,at-READ_PRE)
	var eye:Dictionary=frames[at%CAP].f.eye
	var first:float=eye.get("press_at",-1.)
	for key in ["observed","first"]:
		var stamp:float=eye.step.get(key,-1.)
		if stamp>=0. and (first<0. or stamp<first):first=stamp
	# Keep the frame immediately before the down event as well. The
	# command takes effect in the next sample, even across a hit stop.
	if first>=0.:
		while start>oldest and frames[start%CAP].f.clock>first+.0001:start-=1
	return start

func _seal_return():
	if pending_hit<0:return
	recent.append(_return_clip())
	pending_hit=-1
	_pending_start=-1

func _return_clip()->Dictionary:
	var segment=[]
	for tick in range(_pending_start,ticks):
		segment.append(frames[tick%CAP])
	return {"list":segment,"index":pending_hit-_pending_start}

func match_clips()->Array:
	var result=recent.duplicate()
	if pending_hit>=0:result.append(_return_clip())
	return result
