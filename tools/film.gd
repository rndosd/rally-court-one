extends SceneTree
## Capture only the output of a real running match. --studio suppresses user
## settings and audio playback. One output frame corresponds to two 120 Hz ticks.
const App=preload("res://main.gd")
const Pilot=preload("res://play/pilot.gd")
var app:App
var output:String
var fps=60.
var marks=[]
var shots=[]
var cursor=0
var archive=[]
var capture=true
var index=0
var snippets=[]
var still=false

func _initialize():call_deferred("run")

func run():
	var args=OS.get_cmdline_user_args()
	output=args[0]
	DirAccess.make_dir_recursive_absolute(output)
	capture=not args.has("--dry")
	still=args.has("--stills")
	app=App.new()
	root.add_child(app)
	app.set_process(false)
	app._dummy=true
	app.ears.set_capture(true)
	app.settings.hints=false
	if args.has("--showcase"):
		# Replay the exact in-game demonstration, with its normal V option.
		# The two modes have fixed seeds, levels, and handover times.
		for k in 2:
			await clip(k,Pilot.DEMO_TICKS[k]>>1,Pilot.DEMO_SEEDS[k],Pilot.DEMO_LEVELS[k],1,-1,false,0,true)
	for config in args:
		if not config.begins_with("clip="):continue
		var fields=config.substr(5).split(",")
		var z=int(fields[0])
		var length=int(fields[1])
		var seed_n=int(fields[2])
		var level=int(fields[3])
		var strategy=int(fields[4])
		var missed=int(fields[5]) if fields.size()>5 else -1
		var assist=bool(int(fields[6])) if fields.size()>6 else false
		var start=int(fields[7]) if fields.size()>7 else 0
		await clip(z,length,seed_n,level,strategy,missed,assist,start,false,args.has("--direct") and z<2)
	var data={"fps":fps,"frames":cursor,"marks":marks,"events":shots,"charts":snippets,"inputs":archive}
	var out=FileAccess.open(output+"/film.json",FileAccess.WRITE)
	out.store_string(JSON.stringify(data,"\t"))
	out.close()
	print("Film ",cursor," frames, ",marks.size()," sound cues, ",shots.size()," events, ",archive.size()," clips")
	quit()

func clip(z:int,length:int,seed_n:int,level:int,strategy:int,missed:int,show:bool,start:int,showcase:=false,direct:=false):
	var pilot=Pilot.new(strategy,seed_n)
	pilot.miss_index=missed
	app.settings.level=level
	app.settings.hints=show
	app.settings.minimal=not show
	app.settings.auto=not direct
	app.settings.targeting=z==3
	if showcase:
		app._demonstrate(z)
		pilot=app.demo
		app.hud.demo_hidden=true
	else:
		app.start(mini(2,z),seed_n,z==4)
	app.ears.set_capture(true)
	var selected=[]
	snippets.append({"start":cursor,"length":length,"mode":z,"seed":seed_n,"level":level,"strategy":strategy,"miss":missed,"hud":show,"skip":start,
		"showcase":showcase,"direct":direct,"reading":app.game.reading})
	for k in range(length+start):
		var contact=false
		for step in 2:
			if showcase and app.demo_tick+1<Pilot.DEMO_TICKS[z]:
				app._demo_step()
			else:
				# Record the final frame before rolling over to the next
				# demonstration. Its first frame is captured by the next clip.
				pilot.tick(app.game)
				app._step()
		for e in app.pickup:
			if e.type in ["hit","miss","prepare","point","jump"]:
				var pos=app.contact_sample.f.ball.p if e.type=="hit" and app.contact_sample else app.frame.ball.p
				var entry={"tick":roundi(e.t*120.),"frame":cursor,"clip":index,"local":k,"type":e.type,"player":e.get("player",-1),
					"kind":e.get("kind",e.get("why","")),"speed":roundi(e.get("speed",0.)),"face":e.get("side",0),
					"where":[pos.x,pos.y,pos.z],"quality":e.get("quality",0.),"response":e.get("response",-1.)}
				if k>=start:shots.append(entry)
				if e.type in ["hit","miss"]:
					contact=true
					if e.get("player",-1)==0:selected.append(k)
					print(index," ",k," ",cursor," ",e.type," ",e.get("player",-1)," ",entry.kind," ",entry.speed," ",entry.face)
		if k<start:
			app.pickup=[]
			continue
		if capture and (not still or contact or k%42==0):
			app.display()
			await process_frame
			await RenderingServer.frame_post_draw
			var image=root.get_texture().get_image()
			var err=image.save_jpg(output+"/%05d.jpg"%cursor,.932)
			if err!=OK:
				printerr("FAIL writing image ",cursor)
				quit(1)
				return
		else:
			app.ears.render(app.frame,app.pickup)
			app.pickup=[]
		marks.append_array(app.ears.get_marks(cursor/fps))
		cursor+=1
		if cursor%120==0:print("Frame ",cursor)
	archive.append(pilot.trace)
	print("Local swings ",index," ",selected)
	index+=1
