extends "rally_hint.gd"
## A missed low return should not pull the net out of view. Compare
## identical 120 Hz samples with --compare /path/to/previous/view.gd OUTPUT.
const View=preload("res://arena/view.gd")
enum { WATCH, RUN, TAP, STILL_TAP, LATE_TAP, OTHER_GRIP }
var baseline
var output
var points:=0
var contacts:=0
var partners:=0
var lost_net:=0
var worst_dip:=0.

func screen(v,world:Vector3)->Vector2:
	var q:Vector3=v.basis.transposed()*(world-v.position)
	if q.z>=-.036:return Vector2(99.,99.)
	return Vector2(q.x*9./16.,-q.y)/(-q.z*tan(deg_to_rad(65.)*.5))

func measure(history:Array)->Dictionary:
	# Start 32 ticks before the point and follow the next 110 samples.
	var off:=0
	var dip:=0.
	var arc:=0.
	var peak:=0.
	var turn:=0.
	for i in history.size():
		var a:Vector2=history[i][0]
		if absf(history[i][1])>=.96:off+=1
		dip=maxf(dip,-a.y)
		turn=maxf(turn,absf(a.x))
		if i>0:arc+=a.distance_to(history[i-1][0])
		if i>=24:peak=maxf(peak,a.distance_to(history[i-24][0]))
	return {"net_off_ticks":off,"down_deg":rad_to_deg(dip),"yaw_deg":rad_to_deg(turn),
		"max_200ms_deg":rad_to_deg(peak),"total_deg":rad_to_deg(arc)}

func trial(seed_n:int,size_n:int,level:int,mode:int):
	var app=MatchInput.new(seed_n,size_n,level)
	var pad=Handset.new()
	pad._target=weakref(app)
	var user=Thumbs.new(seed_n,false,false)
	var views=[View.new()]
	var samples:=[[],[]]
	if baseline:views.append(baseline.new())
	var row:={"seed":seed_n,"size":size_n,"level":level,"mode":mode}
	var scheduled:=false
	var incoming:=false
	var since_point:=-1
	var same:=true
	tap(pad,-1,35.)
	for tick in 1250:
		if tick%user.interval==0:
			app.hud.frame=app.frame
			pad.sync(app)
			var panel=app._browser
			var call:String=panel.call if mode in [TAP,STILL_TAP,OTHER_GRIP] else ("준비" if panel.call else "")
			var face:int=(-1 if panel.grip>=0 else 1) if mode==OTHER_GRIP else panel.grip
			user.read_panel(tick,call,panel.way if mode not in [WATCH,STILL_TAP] else -1,face)
			if mode==LATE_TAP and not scheduled and panel.call=="지금 탭":
				user.queue.append([tick+63,"tap",1 if face>=0 else -1])
				scheduled=true
		user.act(tick,pad,self)
		app.step()
		var f:Dictionary=app.frame
		for v in views:v.update(f,Round.STEP)
		if f.phase=="play" and f.receiver==0:incoming=true
		if not incoming:continue
		if baseline and views[0].look!=views[1].look:same=false
		if f.phase=="play" and f.receiver==1:
			check(same,"moved camera before contact "+str(row))
			row.player=f.last.player
			if f.last.player==0:
				contacts+=1
				var pt:=screen(views[0],View.world(f.ball.p))
				check(absf(pt.x)<.965 and absf(pt.y)<.96,"contact off screen "+str(row))
			else:partners+=1
			break
		if f.phase in ["point","end"]:since_point+=1
		for i in views.size():
			var v=views[i]
			var h:Array=samples[i]
			h.append([v.look,screen(v,Vector3(0.,1.55,0.)).y])
			if since_point<0 and h.size()>32:h.pop_front()
		if since_point==109:
			points+=1
			row.reason=f.eye.card.why
			row.current=measure(samples[0])
			if baseline:row.previous=measure(samples[1])
			if row.current.net_off_ticks>0:lost_net+=1
			worst_dip=maxf(worst_dip,row.current.down_deg)
			check(row.current.down_deg<27. and row.current.net_off_ticks==0,"floor dive "+str(row))
			break
	check(row.has("current") or row.has("player"),"no result "+str(row))
	if output:output.store_line(JSON.stringify(row))

func _initialize():
	var args:=OS.get_cmdline_user_args()
	if args.has("--compare"):
		var i:=args.find("--compare")+1
		if i+1<args.size():
			baseline=load(args[i])
			output=FileAccess.open(args[i+1],FileAccess.WRITE)
		if not baseline or not output:
			printerr("FAIL pass previous view and output paths")
			quit(1)
			return
	for j in (64 if baseline else 1):
		var level:int=12 if j<20 else [12,46,85][j%3]
		for mode in [WATCH,RUN,TAP,STILL_TAP,LATE_TAP,OTHER_GRIP]:
			trial(3351626+j*379,1 if j<16 else 1+j%2,level,mode)
	if output:output.close()
	check(points>=3 and contacts>=2,"point and contact coverage")
	print("Point view points=",points," net outside=",lost_net," max dip=",worst_dip,
		" own=",contacts," partner=",partners," failures=",failures)
	quit(1 if failures else 0)
