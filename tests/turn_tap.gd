extends "rally_hint.gd"
## First follow the visible stick arrow. Then spend up to three draws
## switching thumbs. --sample FILE records the two phases separately.
## --fixed FILE replays the press tick and grip from a previous sample.
const SWIPES=[Vector2(0,-47),Vector2(0,47),Vector2.ZERO,Vector2(56,-43),Vector2(-45,26)]
const LENGTHS=[14,14,31,26,31]
var fixed
var output
var entries:=0
var reached:=0

func one(i:int,interval:int,delay:int,gesture:=-1)->Dictionary:
	var seed_n:=6731327+i*223
	var count:=1+int(i%3==0)
	var app=MatchInput.new(seed_n,count,12)
	var pad=Handset.new()
	pad._target=weakref(app)
	var user=Thumbs.new(seed_n,false,false)
	var r={"seed":seed_n,"draw":interval,"size":count,"delay":delay,"gesture":gesture,
		"arrow":-1,"call":-1,"press":-1,"grip":0,"hit":-1,"result":""}
	var held:=-1
	var face:=0
	var x:=0.
	if fixed:
		var ref:Dictionary=JSON.parse_string(fixed.get_line())
		for key in ["seed","draw","size","delay","gesture"]:check(ref[key]==r[key],"fixture order "+key)
		held=int(ref.press)
		face=int(ref.grip)
	tap(pad,1 if i%7 in [0,1,2] else -1,35.)
	var incoming:=false
	for tick in 950:
		if tick%interval==0:
			app.hud.frame=app.frame
			pad.sync(app)
			var panel=app._browser
			# Use Thumbs only for walking. Its normal tap would prevent
			# testing a separate reaction time or a deliberate swipe.
			user.read_panel(tick,"준비" if panel.call else "",panel.way,panel.grip)
			if r.arrow<0 and panel.way>=0:r.arrow=tick
			if r.call<0 and panel.call=="지금 탭":
				r.call=tick
				if not fixed:
					held=tick+user.latency+delay
					face=panel.grip if panel.grip else (1 if i%2 else -1)
			if r.call>=0 and tick<held and panel.call:
				check(panel.call=="지금 탭","signal reversed "+str([seed_n,tick]))
		user.act(tick,pad,self)
		if tick==held:
			r.press=tick
			r.grip=face
			if gesture<0:tap(pad,face,38.)
			else:
				x=657. if face<0 else 750.
				pad._event(["down",2,x,317.,face])
		if gesture>=0 and r.press>=0 and tick>held:
			var n:int=LENGTHS[gesture]
			var age:=tick-held
			if age<=n:
				var pos:Vector2=Vector2(x,317.)+SWIPES[gesture]*float(age)/n
				if age==n:pad._event(["up",2,pos.x,pos.y,face,n*1000./120.])
				elif age%3==0:pad._event(["move",2,pos.x,pos.y,face])
		app.step()
		var f=app.frame
		if f.last and f.last.at==f.clock:
			if f.last.team==1:incoming=true
			elif incoming:
				if f.last.player==0:
					r.hit=tick
					r.shot=f.last.kind
					r.velocity=f.ball.v
					r.result=app.game.leg.path.result
				else:r.result="partner"
				break
		if f.phase in ["point","end"]:
			r.result=f.eye.card.why
			break
	check(not r.result.is_empty(),"unfinished return")
	if output:output.store_line(JSON.stringify(r))
	entries+=1
	if r.result=="in":reached+=1
	return r

func _initialize():
	var args=OS.get_cmdline_user_args()
	if args.has("--sample"):
		var path:=args.find("--sample")+1
		if path<args.size():output=FileAccess.open(args[path],FileAccess.WRITE)
		path=args.find("--fixed")+1
		if path>0 and path<args.size():fixed=FileAccess.open(args[path],FileAccess.READ)
		if not output or (args.has("--fixed") and not fixed):
			quit(1)
			return
		for i in range(101,149):
			for dt in [14,8,4,2]:
				for delay in ([dt*3,dt*2,0,29] if dt>=8 else [0,29,45]):
					one(i,dt,delay)
			output.flush()
		for i in range(201,231):
			for dt in [14,4]:
				for gesture in SWIPES.size():one(i,dt,0,gesture)
			output.flush()
		output.close()
		if fixed:fixed.close()
		check(entries==972,"opening coverage")
	else:
		for dt in [14,4,2]:
			var r=one(116,dt,42 if dt==14 else 45)
			check(r.arrow>=0 and r.call>r.arrow and r.press>r.call,"thumb sequence")
			check(r.result=="in" and r.hit>r.press,"late switch "+str(r))
		for gesture in [0,1]:
			var r=one(201,14,0,gesture)
			check(r.shot==("clear" if gesture==0 else "drop"),"swipe "+str(r))
	print("Switch thumbs samples=",entries," in=",reached," failures=",failures)
	quit(1 if failures else 0)
