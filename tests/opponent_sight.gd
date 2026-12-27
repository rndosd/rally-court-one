extends SceneTree
## Sample genuine first-person camera and skeleton transforms leading up
## to a return. Count obstruction by the touch HUD separately from clipping.
const Round=preload("res://play/round.gd")
const Pilot=preload("res://play/pilot.gd")
const View=preload("res://arena/view.gd")
const Motion=preload("res://athlete/motion.gd")
const HUD=preload("res://web/hud.gd")
const ASPECT=844./390.
const HALF=450.*ASPECT
const ORIGIN=Vector2(800.,450.)
const SCALE=450./tan(deg_to_rad(65.)*.5)
const RANGE=Rect2(800.-HALF,0.,HALF*2.,900.)
# Capture the slabs requested by the real landscape draw routine without
# creating a viewport. At contact the receiver has changed and the next
# incoming hint can already be visible. A grip or stick layout may instead
# show a shorter message, or none on the partner's return.
class NoticeProbe extends RefCounted:
	var frame:Dictionary
	var options={"hints":false}
	var portrait=false
	var edge=0.
	var touch_width=844.
	var vertical_edge=0.
	var points=5
	var touch_assist=true
	var pending_tap=false
	var booked=false
	var tap_ready=true
	var active_side=0
	var KO=null
	var Tall=null
	var messages={}
	var areas:Array[Rect2]=[]
	func refresh_controls(_state):pass
	func jump_visible():return false
	func slab(x,y,w,h,_c,_r):
		var rect=Rect2(x,y,w,h)
		if not areas.has(rect):areas.append(rect)
	func label(x,y,text,_size,_color,_font=null,_align=0,_width=0.):
		messages[text]=Vector2(x,y)
	func line(_x,_y,_xx,_yy,_c,_width):pass
	func shot_panel(f:Dictionary)->bool:
		# Use the same direct touch layout as the mobile match. A message
		# over the lower grip would be drawn by draw_live, before draw_details.
		frame=f.duplicate()
		frame.eye=f.eye.duplicate()
		frame.eye.auto=false
		touch_assist=true
		messages.clear()
		areas.clear()
		HUD.draw_live(self)
		if not areas.is_empty():return false
		HUD.draw_details(self,self)
		var right=HUD.detail_box(edge)
		if areas!=[right]:return false
		var hand="백핸드" if f.last.side<0 else "포핸드"
		for text in [hand,frame.eye.note,"%d km/h"%frame.eye.speed]:
			if not messages.has(text) or not right.has_point(messages[text]):return false
		frame.eye.age=.85
		return not HUD.feedback(frame)
	func capture(f:Dictionary):
		areas.clear()
		frame=f.duplicate()
		frame.eye=f.eye.duplicate()
		for automatic in [true,false]:
			frame.eye.auto=automatic
			for assist in [true,false]:
				touch_assist=assist
				HUD.draw_live(self)
	func covers(point:Vector2)->bool:
		for area in areas:
			if area.has_point(point):return true
		return false

var notice=NoticeProbe.new()
var history=[]
var results={}
var missed={}
var current_seed:=0
var shots=0
var defects=0
var feet:=0
var outside:=0
var covered:=0
var committed:=0
var own:=0

func project(v:View,player:Dictionary,local:Vector3)->Vector2:
	var world=Vector3(player.x,0.,-player.z)+local.rotated(Vector3.UP,PI)
	var p=v.basis.inverse()*(world-v.position)
	return ORIGIN+Vector2(p.x,-p.y)*(SCALE/maxf(-p.z,.001))

func sample(frame:Dictionary,v:View):
	var data={"frame":frame}
	for p in frame.players:
		if p.team==0:continue
		var q=Motion.solve(p,frame)
		var result={}
		for bone in ["tip","grip","wrist","elbow","shoulder","skull","torso","anchor"]:
			result[bone]=project(v,p,q[bone])
		data[p.id]={"upper":result,"ready":p.act and p.act.kind=="swing",
			"soles":[project(v,p,q.legs[0].sole),project(v,p,q.legs[1].sole)]}
	history.append(data)
	if history.size()>31:history.pop_front()

func examine(f:Dictionary):
	if history.size()<31:return
	var last=f.last
	if last.kind in ["serve","save"]:return
	shots+=1
	var name=last.kind
	if not results.has(name):results[name]=[0,0,0,0,0,0]
	var row=results[name]
	for i in [0,10,18,24,30]:
		notice.capture(history[i].frame)
		var sample=history[i][last.player]
		var points=sample.upper
		if i==24 and sample.ready:committed+=1
		# Report feet separately. The first-person camera follows the cork
		# and may leave the floor while looking at a high incoming shot.
		for pt in sample.soles:
			feet+=1
			if not RANGE.has_point(pt):outside+=1
			elif notice.covers(pt):covered+=1
		row[0]+=1
		var delta=points.tip.y-points.shoulder.y
		if i==10:row[4]+=delta
		if i==24:row[5]+=delta
		for bone in points:
			var pt=points[bone]
			if not RANGE.has_point(pt):
				row[1]+=1
				missed[bone]=missed.get(bone,0)+1
			if notice.covers(pt):
				row[2]+=1
				print("Behind notice seed=",current_seed," size=",f.size," tick=",roundi(history[i].frame.clock*120.)-1," ",name," ",bone," ",pt)
			if Rect2(730,17,140,106).has_point(pt):row[3]+=1

func play(seed_n:int,n:int):
	current_seed=seed_n
	var g=Round.new({"seed":seed_n,"level":83 if seed_n in [2,6] else 52,"size":n,"points":5})
	g.live_match=true
	g.reading=true
	var pilot=Pilot.new(1,seed_n)
	var view=View.new()
	history=[]
	for tick in 5500:
		if g.is_over():break
		pilot.tick(g)
		g.tick()
		var f=g.frame()
		view.update(f,Round.STEP)
		if f.last and f.last.at==f.clock and f.last.player==0 and f.last.kind!="serve":
			own+=1
			if not notice.shot_panel(f):
				defects+=1
				printerr("Own shot panel ",seed_n," ",tick," ",f.last.kind)
		if f.phase=="play" and f.receiver==1:
			sample(f,view)
		elif f.last and f.last.at==g.clock and f.last.team==1:
			sample(f,view)
			examine(f)
			history=[]
		else:history=[]

func _initialize():
	for n in [1,2]:
		for seed_n in [2,6,637,869]:play(seed_n,n)
	for name in results:
		var row=results[name]
		var units=390./900.*5./row[0]
		print(name, " probes=",row[0]," clips=",row[1]," behind bottom=",row[2]," pause=",row[3]," racket vs shoulder in css px before 167/50ms=",Vector2(row[4],row[5])*units)
		defects+=row[1]+row[2]+row[3]
	print("Committed at -50 ms ",committed,"/",shots," shoe projections ",feet,
		" outside ",outside," behind bottom ",covered)
	print("opponent sight contacts=",shots," own feedback=",own," clipped=",missed," defects=",defects)
	quit(0 if shots>=15 and own>=10 and results.has("lift") and results.has("smash") and committed>=shots*.95 and defects==0 else 1)
