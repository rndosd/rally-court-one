extends SceneTree
## Real app frames, deterministic mouse command planner. Explicit --studio
## disables profile writes. A second draw of the same frozen frame without
## the bird provides a background reference, never a gameplay image.
const App=preload("res://main.gd")
const Pilot=preload("res://play/pilot.gd")
var app:App
var output:String
var failed=false

func _initialize():call_deferred("run")

func draw_cost()->Dictionary:
	var t=Time.get_ticks_usec()
	await RenderingServer.frame_post_draw
	var ms=(Time.get_ticks_usec()-t)*.001
	return {"ms":ms,"calls":RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)}

func run():
	var args=OS.get_cmdline_user_args()
	if not "--studio" in args or DisplayServer.get_name()=="headless":
		quit(1)
		return
	output=args[-1]
	DirAccess.make_dir_recursive_absolute(output)
	app=App.new()
	root.add_child(app)
	app.set_process(false)
	app.settings.level=52
	app.settings.minimal=true
	app.start(0,637)
	var pilot=Pilot.new(1,637)
	var stage=app.stage
	var table=[]
	for k in 502:
		pilot.tick(app.game)
		app._step()
		if k not in [310,325,355,400,430,445,475,496,501]:
			app.contact_sample={}
			app.pickup=[]
			continue
		app.display()
		await process_frame
		await RenderingServer.frame_post_draw
		var bird=stage.shuttle
		var pos=stage.cam.unproject_position(bird.position)*Vector2(root.size)/Vector2(1600.,900.)
		var d=stage.cam.position.distance_to(bird.position)
		var img=root.get_texture().get_image()
		if img.save_png(output+"/%03d.png"%k)!=OK:failed=true
		var frames=[]
		for n in 3:
			var cost=await draw_cost()
			frames.append(cost)
		bird.visible=false
		await RenderingServer.frame_post_draw
		var bg=root.get_texture().get_image()
		bird.visible=true
		var bright=0
		var changed=0
		var contrast=0.
		for y in range(int(pos.y)-70,int(pos.y)+71):
			for x in range(int(pos.x)-70,int(pos.x)+71):
				var delta=img.get_pixel(x,y).get_luminance()-bg.get_pixel(x,y).get_luminance()
				if delta>.20:bright+=1
				if absf(delta)>.10:changed+=1
				contrast+=absf(delta)
		var result={"tick":k,"d":d,"px":pos,"scale":bird.scale.x,"bright":bright,"changed":changed,"contrast":contrast,"draw":frames}
		print(result)
		table.append(result)
	var file=FileAccess.open(output+"/metrics.json",FileAccess.WRITE)
	file.store_string(JSON.stringify({"resolution":root.size,"trace":hash(pilot.trace),"data":table},"  "))
	file.close()
	quit(1 if failed else 0)
