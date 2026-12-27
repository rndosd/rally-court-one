extends SceneTree
## Convert the offline vertex stream to a single Godot resource.
## Run after gear_bake.py. The game has no scripts or plugins to run at import time.

func _initialize() -> void:
	var args = OS.get_cmdline_user_args()
	if args.is_empty():
		printerr("Pass the parts.dat file written by gear_bake.py")
		quit(1)
		return
	var lib := MeshLibrary.new()
	var f := FileAccess.open(args[0],FileAccess.READ)
	while f.get_position() < f.get_length():
		var part := f.get_buffer(16).get_string_from_ascii()
		var count := f.get_32()
		var tri := f.get_32()
		var shapes := f.get_32()
		f.get_32()
		var mesh := ArrayMesh.new()
		mesh.resource_name=part
		var base := []
		base.resize(Mesh.ARRAY_MAX)
		base[Mesh.ARRAY_VERTEX] = f.get_buffer(12*count).to_vector3_array()
		base[Mesh.ARRAY_NORMAL] = f.get_buffer(12*count).to_vector3_array()
		var color := f.get_buffer(4*count)
		var rgba := PackedColorArray()
		rgba.resize(count)
		for j in count:
			var k := j*4
			rgba[j]=Color8(color[k],color[k+1],color[k+2],color[k+3])
		base[Mesh.ARRAY_COLOR] = rgba
		base[Mesh.ARRAY_INDEX] = f.get_buffer(12*tri).to_int32_array()
		var targets:Array[Array] = []
		if shapes > 0:
			mesh.blend_shape_mode=Mesh.BLEND_SHAPE_MODE_NORMALIZED
			for j in shapes:
				mesh.add_blend_shape(["Release","Relax"][j] if part=="pinch" else ["Back","Bevel","Open","BackOpen","BevelOpen"][j])
				var target := []
				target.resize(Mesh.ARRAY_MAX)
				target[Mesh.ARRAY_VERTEX] = f.get_buffer(12*count).to_vector3_array()
				target[Mesh.ARRAY_NORMAL] = f.get_buffer(12*count).to_vector3_array()
				targets.append(target)
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,base,targets)
		assert(mesh.get_surface_count()==1)
		var id := lib.get_last_unused_item_id()
		lib.create_item(id)
		lib.set_item_name(id,part)
		lib.set_item_mesh(id,mesh)
		print(part," ",mesh.get_aabb()," ",mesh.get_blend_shape_count()," shapes")
	f.close()
	if lib.get_item_list().size()!=9:
		quit(2)
		return
	var dst = args[1] if args.size()>1 else "res://gear/kit.res"
	quit(ResourceSaver.save(lib,dst,ResourceSaver.FLAG_COMPRESS))
