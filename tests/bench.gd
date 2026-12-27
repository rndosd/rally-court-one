extends SceneTree
## Fixed demo inputs. Measure real draw intervals, not game clock or simulated FPS.
const App=preload("res://main.gd")
const Pilot=preload("res://play/pilot.gd")
var app:App

func _initialize():
	call_deferred("run")

func stats(samples:Array)->Dictionary:
	if samples.is_empty():return {}
	samples.sort()
	var n=samples.size()
	return {"n":n,"mean":samples.reduce(func(a,b):return a+b,0.)/n,
		"p95":samples[ceili(n*.95)-1],"p99":samples[ceili(n*.99)-1]}

func run():
	if not OS.get_cmdline_user_args().has("--studio") or DisplayServer.get_name()=="headless":
		printerr("Use a display and -- --studio")
		quit(1)
		return
	app=App.new()
	root.add_child(app)
	print(RenderingServer.get_video_adapter_name()," ",root.size)
	var close=OS.get_cmdline_user_args().has("--close")
	for mode in 2:
		if close and mode==0:continue
		app._demonstrate(mode)
		var intervals=[]
		var path=PackedVector3Array()
		var samples=[]
		var inputs=[]
		var calls=[]
		var nearest=INF
		var previous=0
		var clips=[[330,356],[432,458]] if mode==0 else [[165,195],[457,479]]
		if close:clips=[[409,426]]
		for frame in range(clips[-1][1]):
			var show=false
			var collect=false
			for span in clips:
				if frame>=span[0]-5 and frame<span[1]:
					show=true
					collect=frame>=span[0]
			var received=0
			var handled=0
			for tick in 2:
				var count=app.demo.trace.size()
				var before=Time.get_ticks_usec()
				app.demo.tick(app.game)
				if received==0 and app.demo.trace.size()>count:received=before
				app._step()
				if received>0 and handled==0:handled=Time.get_ticks_usec()
				path.append(app.frame.ball.p)
			if not show:
				app.pickup=[]
				app.contact_sample={}
				continue
			app.display()
			await RenderingServer.frame_post_draw
			var now=Time.get_ticks_usec()
			if collect:
				intervals.append((now-previous)*.001)
				if received>0:inputs.append((now-received)*.001)
				calls.append(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
				samples.append([frame,now-previous,handled-received,now-handled if received else 0,calls[-1]])
				if mode==1:
					nearest=minf(nearest,app.game.players[0].spot().distance_to(app.game.players[1].spot()))
			previous=now
		var digest=HashingContext.new()
		digest.start(HashingContext.HASH_SHA256)
		digest.update(path.to_byte_array())
		print("RAW ",JSON.stringify({"mode":mode,"ticks":path.size(),"trace":hash(app.demo.trace),"path":digest.finish().hex_encode(),"rally":app.frame.rally,"samples":samples}))
		var result=stats(intervals)
		print("mode ",mode," trace ",hash(app.demo.trace)," ms ",result," fps ",1000./result.mean,
			" input ",stats(inputs)," calls ",stats(calls)," partner ",nearest)
		for action in ["review","impact","exitReview"]:
			var start=Time.get_ticks_usec()
			app.do(action)
			await RenderingServer.frame_post_draw
			print(action," ",app.state," ",(Time.get_ticks_usec()-start)*.001)
	quit()
