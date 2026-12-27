extends SceneTree
## Run with --resolution 800x450 --path pc -s ../tests/venue.gd -- --studio
const App=preload("res://main.gd")
class Original extends "res://park/venue.gd":
	func _merge_static():pass

func _initialize():call_deferred("run")

# Compare emitted triangles per finish and shadow mode, including the static
# scoreboard. The net, court and printed labels have no boxes/cylinders.
func geometry(park:Node3D)->Dictionary:
	var counts={}
	for part in park.find_children("*","MeshInstance3D",true,false):
		if not (part.mesh is CylinderMesh or part.mesh is BoxMesh or part.mesh is ArrayMesh):continue
		var mat:StandardMaterial3D=part.material_override
		var key=[mat.albedo_color,mat.roughness,mat.metallic,part.cast_shadow]
		counts[key]=counts.get(key,0)+part.mesh.get_faces().size()
	return counts

func run():
	if DisplayServer.get_name()=="headless" or not OS.get_cmdline_user_args().has("--studio"):
		printerr("Run on a display with -- --studio")
		quit(1)
		return
	print("renderer ",RenderingServer.get_video_adapter_name()," ",root.size)
	var failed=false
	var before={}
	var structure={}
	var capture=OS.get_cmdline_user_args().has("--save")
	for merged in [false,true]:
		var app=App.new()
		if not merged:
			var stage=app.stage
			stage.park.free()
			stage.park=Original.new()
			stage.park.sun.directional_shadow_mode=DirectionalLight3D.SHADOW_ORTHOGONAL
			stage.park.sun.directional_shadow_max_distance=18.
			stage.add_child(stage.park)
			stage.move_child(stage.park,0)
		root.add_child(app)
		var park=app.stage.park
		if merged:
			if geometry(park)!=structure:
				printerr("Material/shadow triangle counts changed")
				failed=true
		else:structure=geometry(park)
		print("merged=",merged," mesh nodes=",park.find_children("*","MeshInstance3D",true,false).size())
		for quality in [false,true]:
			park.set_quality(quality)
			for mode in 2:
				app._demonstrate(mode)
				var samples=[]
				var ticks=[680,890,1064] if mode==0 else [366,832,948]
				for i in range(ticks[-1]):
					app.demo.tick(app.game)
					app._step()
					if not i+1 in ticks:
						app.pickup=[]
						app.contact_sample={}
						continue
					app.display()
					for j in 4:await RenderingServer.frame_post_draw
					var calls=root.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE,Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME)
					var primitives=root.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE,Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME)
					samples.append([calls,primitives])
					var img=root.get_texture().get_image()
					var path="user://venue_%d_%d_%d_%d.png"%[int(merged),int(quality),mode,i+1]
					if capture and img.save_png(path)!=OK:failed=true
					var key=[quality,mode,i+1]
					if not merged:
						before[key]=[img,calls,hash(app.demo.trace)]
						continue
					var ref=before[key]
					var metrics=img.compute_image_metrics(ref[0],false)
					print("sample ",key," MAE=",metrics.mean," max=",metrics.max)
					if metrics.mean>.001 or hash(app.demo.trace)!=ref[2] or calls>=ref[1]:failed=true
				print("quality=",quality," mode=",mode," trace=",hash(app.demo.trace)," calls/primitives=",samples)
		app.free()
		await process_frame
	if capture:print(ProjectSettings.globalize_path("user://"))
	print("venue passed=",not failed)
	quit(1 if failed else 0)
