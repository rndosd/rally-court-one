extends "rally_hint.gd"
## Replay the same visible stick and button cues with two render poses.
## Use --compare /path/to/prior.gd and --range 12 49 for a longer run.
const View=preload("res://arena/view.gd")
const Stroke=preload("res://arena/stroke.gd")
const Racket=preload("res://gear/racket.gd")
const Motion=preload("res://athlete/motion.gd")
const HALF_FOV:=.63707026 # tan(65 degrees / 2)
const FAR_SIDE:=Vector3(-1.,1.,-1.)
var versions:=[Stroke]
var totals:=[]
var contacts:=0
var ready:=0
var visible:=0
var raised:=0
var calls:=0

# Intersect an eye ray with the string bed, not the screen-space bounding box.
func covered(view,arm,basis:Basis,point:Vector3)->bool:
	var ray:Vector3=point-view.position
	var den:=ray.dot(basis.z)
	if absf(den)<.00001:return false
	var t:float=(arm.sweet-view.position).dot(basis.z)/den
	if t<=0. or t>1.:return false
	var plane:Vector3=basis.transposed()*(view.position+ray*t-arm.sweet)
	if absf(plane.y)>.13:return false
	var width:=.1035*(1.+.044*plane.y/.13)
	return Vector2(plane.x/width,plane.y/.13).length_squared()<1.

# Is any of the eight rim samples inside a 16:9 view?
func rim_present(view,arm,basis:Basis)->bool:
	for i in 8:
		var a:=i*PI/4.
		var world:Vector3=arm.sweet+basis*Vector3(.1035*sin(a),.13*cos(a),0.)
		var p:Vector3=view.basis.transposed()*(world-view.position)
		if p.z<-.05 and absf(p.x)<-p.z*HALF_FOV*16./9. and absf(p.y)<=-p.z*HALF_FOV:return true
	return false

func sample(seed_i:int):
	var seed_n:=3351247+seed_i*379
	var size:=2 if seed_i%3==0 else 1
	var level:=46 if seed_i%4==0 else 12
	var app=MatchInput.new(seed_n,size,level)
	var user=Thumbs.new(seed_n,false,seed_i%2==1)
	var pad=Handset.new()
	pad._target=weakref(app)
	var view=View.new()
	var arms:=[]
	for model in versions:arms.append(model.new())
	tap(pad,-1,35.)
	for tick in 4600:
		if tick%user.interval==0:
			app.hud.frame=app.frame
			pad.sync(app)
			var panel=app._browser
			user.read_panel(tick,panel.call,panel.way,panel.grip)
		user.act(tick,pad,self)
		app.step()
		var f=app.frame
		view.update(f,Round.STEP)
		for arm in arms:arm.update(f,view,Round.STEP)
		if f.phase in ["point","end"]:break
		if f.phase!="play" or not f.last:continue
		if f.last.at==f.clock:
			if f.last.player==0:
				contacts+=1
				for i in arms.size():
					var arm=arms[i]
					var gap:float=arm.sweet.distance_to(View.world(f.ball.p))
					totals[i].gap=maxf(gap,totals[i].gap)
					check(arm.sweet.distance_to(arms[0].sweet)<.0001,"moved contact")
					check(arm.grip.distance_to(arms[0].grip)<.0001,"moved grip at contact")
			continue
		if tick%3 or f.receiver!=0 or not f.cue or f.cue.player!=0 or f.players[0].act:continue
		var prompt:String=app._browser.call
		if prompt not in ["준비","지금 탭"]:continue
		ready+=1
		if view.rotation.x>.32:raised+=1
		if prompt=="지금 탭":calls+=1
		var p:Dictionary=f.players[f.last.player]
		var pose:Dictionary=Motion.solve(p,f)
		var base:=Vector3(p.x,0.,-p.z)
		var head:Vector3=base+FAR_SIDE*pose.skull
		var chest:Vector3=base+FAR_SIDE*pose.torso
		var tip:Vector3=base+FAR_SIDE*pose.tip
		var line:Vector3=view.basis.transposed()*(head-view.position)
		var on_screen:=line.z<-.1 and absf(line.y/line.z)<.62 and absf(line.x/line.z)<1.1
		if on_screen:visible+=1
		for i in arms.size():
			var arm=arms[i]
			var basis:=Racket.frame_basis(arm.axis,arm.face)
			var s:Dictionary=totals[i]
			if on_screen and (covered(view,arm,basis,head) or covered(view,arm,basis,chest) or covered(view,arm,basis,tip)):
				s.opponent+=1
			if covered(view,arm,basis,View.world(f.ball.p)):s.cork+=1
			if not rim_present(view,arm,basis):
				s.below+=1
				if prompt=="지금 탭":s.below_tap+=1
			check(absf(arm.sweet.distance_to(arm.grip)-Stroke.HANDLE)<.00001,"grip length")

func _initialize():
	var args=OS.get_cmdline_user_args()
	if args.has("--compare"):versions.append(load(args[args.find("--compare")+1]))
	for model in versions:totals.append({"gap":0.,"opponent":0,"below":0,"below_tap":0,"cork":0})
	var ids=[15,21,46,58]
	if args.has("--range"):
		var at:=args.find("--range")
		ids=range(int(args[at+1]),int(args[at+2]))
	for i in ids:sample(i)
	check(visible>100 and raised>50 and calls>50 and contacts>5,"coverage")
	var now:Dictionary=totals[0]
	check(now.opponent<.065*visible,"racket in front of opponent")
	check(now.below<.005*ready and now.below_tap==0,"racket below frame")
	check(now.cork==0 and now.gap<.025,"shuttle clearance")
	print(JSON.stringify({"seeds":ids.size(),"ready":ready,"rival":visible,"look_up":raised,"tap":calls,
		"contacts":contacts,"versions":totals,"failures":failures}))
	quit(1 if failures else 0)
