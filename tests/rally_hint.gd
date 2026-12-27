extends "step_hint.gd"
## A beginner reacts to the visible prompts without re-centring between
## shots. Run --sample FILE for longer rallies and a second, slower group.

class Thumbs:
	var rng:=RandomNumberGenerator.new()
	var interval:int
	var slow:bool
	var together:bool
	var queue:=[]
	var last_arrow:=-1
	var playing:=false
	var booked:=false
	var axis:=Vector2.ZERO
	var grip:=1
	var latency:=0
	var stop:=0
	var drift:=0.
	var magnitude:=1.

	func _init(id:int,slower:bool,both:bool):
		rng.seed=id*331+12
		slow=slower
		together=both
		interval=[2,4,8][(id/3)%3]
		grip=1 if id%3==1 else -1

	func next_return():
		latency=rng.randi_range(25,45) if slow else rng.randi_range(12,30)
		stop=clampi(latency+rng.randi_range(-6,6),8,46)
		drift=rng.randf_range(-.25,.25) if slow else rng.randf_range(-.17,.17)
		magnitude=rng.randf_range(.72,1.) if slow else rng.randf_range(.81,1.)
		booked=false

	# No ball, feet, timers or predicted contact enter the decision.
	func read_panel(tick:int,call:String,way:int,face:int):
		if call!="" and not playing:next_return()
		playing=call!=""
		if call=="지금 탭" and not booked:
			queue.append([tick+latency,"tap",grip if face==0 else face])
			booked=true
		if together and not booked:way=-1
		if last_arrow==way:return
		var next:=Vector2.ZERO
		if way>=0:next=Vector2(sin(way*PI/4.),cos(way*PI/4.)).rotated(drift)*magnitude
		var due:=tick+(latency if last_arrow<0 else stop)
		for action in queue:
			if action[1]=="walk":due=maxi(due,action[0])
		queue.append([due,"walk",next])
		last_arrow=way

	func act(tick:int,pad,host):
		var i:=0
		while i<queue.size():
			var a=queue[i]
			if tick<a[0]:
				i+=1
				continue
			if a[1]=="walk":
				var next:Vector2=a[2]
				var command:="stop" if next==Vector2.ZERO else ("start" if axis==Vector2.ZERO else "steer")
				pad._event([command,1,next.x,next.y])
				axis=next
			else:
				grip=a[2]
				host.tap(pad,grip,38.)
			queue.remove_at(i)

func rally(seed_n:int,count:int,slow:bool,together:bool,observer=null)->Dictionary:
	var app=MatchInput.new(seed_n,count,12)
	var pad=Handset.new()
	pad._target=weakref(app)
	var user=Thumbs.new(seed_n,slow,together)
	var result={"seed":seed_n,"size":count,"slow":slow,"mode":"together" if together else "separate",
		"ticks_per_draw":user.interval,"steps":[],"end":"","returns":0}
	var row:={}
	tap(pad,-1,35.)
	for tick in 5900:
		if tick%user.interval==0:
			app.hud.frame=app.frame
			pad.sync(app)
			if observer:observer.show(app,user.axis)
			var panel=app._browser
			user.read_panel(tick,panel.call,panel.way,panel.grip)
			if row:
				if panel.call=="지금 탭" and row.call<0:row.call=tick
				if panel.way>=0 and row.way<0:row.way=tick
		user.act(tick,pad,self)
		if row and row.queued<0 and app.game.held:row.queued=tick
		app.step()
		# Log the rally only after the inputs for this tick are complete.
		var f=app.frame
		if observer:observer.advance(f)
		if f.last and f.last.at==f.clock:
			if f.last.team==1:
				row={"when":tick,"incoming":f.last.kind,"call":-1,"way":-1,"queued":-1,"result":""}
				result.steps.append(row)
			elif row:
				row.result=app.game.leg.path.result if f.last.player==0 else "partner"
				if row.result=="in":result.returns+=1
				row={}
		if f.phase in ["point","end"]:
			result.end=f.eye.card.why
			break
		if result.returns>=8:break
	return result

func _initialize():
	var args=OS.get_cmdline_user_args()
	if args.has("--sample"):
		var dest:=args.find("--sample")+1
		var out=FileAccess.open(args[dest],FileAccess.WRITE) if dest<args.size() else null
		if not out:
			quit(1)
			return
		for i in range(1,225):
			for both in [true,false]:
				var r:=rally(3351247+i*379,1 if i<=144 else 1+i%2,i>144,both)
				out.store_line(JSON.stringify(r))
			if i%4==0:out.flush()
		out.close()
	else:
		# 60, 30 and 15 displayed samples per second. Each rally includes
		# a long approach that previously missed the short reply.
		for seed_n in [3352384,3356932,3361480]:
			for both in [true,false]:
				var r:=rally(seed_n,1,false,both)
				check(r.returns==8,"short reply "+str(r))
				for shot in r.steps:
					check(shot.call>=0 and shot.queued>shot.call,"book after visible cue "+str(shot))
	print("Rally guidance failures=",failures)
	quit(1 if failures else 0)
