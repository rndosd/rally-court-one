extends SceneTree
## Build-time only, in a disposable project under Godot 4.7.2. Repack
## the original resources. Add one set of distant triangle indices to
## two skinned meshes, keeping the original surface streams intact.
const MAGIC:=0x43435352 # RSCC, little-endian
const ZSTD:=FileAccess.COMPRESSION_ZSTD
const BLOCK:=262144
const GEAR_BLOCK:=524288
# Godot weighs this geometric error against the projected pixel size.
const ERROR_METRES:=.0115
const RACKET_PANEL:=42. # See athlete/team.gdshader.

func unpack(data:PackedByteArray)->PackedByteArray:
	if data.size()<24 or data.decode_u32(0)!=MAGIC or data.decode_u32(4)!=ZSTD or data.decode_u32(data.size()-4)!=MAGIC:
		return PackedByteArray()
	var step:=data.decode_u32(8)
	var size:=data.decode_u32(12)
	if step not in [4096,BLOCK,GEAR_BLOCK] or size==0:return PackedByteArray()
	var count:=floori(float(size)/step)+1
	var at:=16+4*count
	if at>data.size()-4:return PackedByteArray()
	var raw:=PackedByteArray()
	for i in count:
		var length:=data.decode_u32(16+4*i)
		if at+length>data.size()-4:return PackedByteArray()
		var expected:=mini(step,size-i*step)
		if expected>0:
			var part:=data.slice(at,at+length).decompress(expected,ZSTD)
			if part.size()!=expected:return PackedByteArray()
			raw.append_array(part)
		at+=length
	return raw if at==data.size()-4 else PackedByteArray()

func pack(raw:PackedByteArray,step:int)->PackedByteArray:
	var count:=floori(float(raw.size())/step)+1
	var data:=PackedByteArray()
	data.resize(16+4*count)
	data.encode_u32(0,MAGIC)
	data.encode_u32(4,ZSTD)
	data.encode_u32(8,step)
	data.encode_u32(12,raw.size())
	for i in count:
		var part:=raw.slice(i*step,mini((i+1)*step,raw.size())).compress(ZSTD)
		data.encode_u32(16+4*i,part.size())
		data.append_array(part)
	data.append_array("RSCC".to_ascii_buffer())
	return data

# The racket can be nearly edge-on. Replace its simplified triangles
# with all original ones and reject triangles bridging two panel IDs.
func retain_racket(arrays:Array,far:PackedInt32Array)->PackedInt32Array:
	var uv:PackedVector2Array=arrays[Mesh.ARRAY_TEX_UV]
	var full:PackedInt32Array=arrays[Mesh.ARRAY_INDEX]
	var keep:=PackedInt32Array()
	var panels:={}
	for original in [false,true]:
		var indices:=full if original else far
		for i in range(0,indices.size(),3):
			var id:=uv[indices[i]].x
			if uv[indices[i+1]].x!=id or uv[indices[i+2]].x!=id:return PackedInt32Array()
			if original and not panels.has(id):return PackedInt32Array()
			panels[id]=true
			var racket:bool=id==RACKET_PANEL
			if (original and not racket) or (not original and racket):continue
			keep.append(indices[i])
			keep.append(indices[i+1])
			keep.append(indices[i+2])
	if not panels.has(RACKET_PANEL):return PackedInt32Array()
	return keep

func add_lod(path:String)->bool:
	var base:=ResourceLoader.load(path,"ArrayMesh",ResourceLoader.CACHE_MODE_IGNORE) as ArrayMesh
	if not base or base.get_surface_count()!=1 or base.get_blend_shape_count()!=0:return false
	var original:Dictionary=base.get("_surfaces")[0]
	if original.has("lods") or original.primitive!=Mesh.PRIMITIVE_TRIANGLES:return false
	var arrays:=base.surface_get_arrays(0)
	var gen:=ImporterMesh.new()
	gen.add_surface(Mesh.PRIMITIVE_TRIANGLES,arrays)
	var poses:=[]
	poses.resize(original.bone_aabbs.size())
	poses.fill(Transform3D.IDENTITY)
	gen.generate_lods(60.,25.,poses)
	if gen.get_surface_lod_count(0)==0 or gen.get_surface_lod_size(0,0)>ERROR_METRES:return false
	var far:=gen.get_surface_lod_indices(0,0)
	for i in far:
		if i<0 or i>=original.vertex_count:return false
	if far.is_empty() or far.size()%3!=0:return false
	if path=="res://athlete/kit.res":
		far=retain_racket(arrays,far)
	if far.is_empty() or far.size()>=original.index_count:return false
	var mesh:=ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays,[],{ERROR_METRES:far})
	# Only use the generated index buffer. Adding a surface from decoded
	# arrays can re-encode normals and weights even at full resolution.
	var revised:=original.duplicate()
	revised.lods=mesh.get("_surfaces")[0].lods
	mesh.clear_surfaces()
	mesh.set("_surfaces",[revised])
	mesh.resource_name=base.resource_name
	for k in base.get_meta_list():mesh.set_meta(k,base.get_meta(k))
	var uid:=ResourceLoader.get_resource_uid(path)
	if ResourceSaver.save(mesh,path,ResourceSaver.FLAG_COMPRESS)!=OK:return false
	if uid!=ResourceLoader.get_resource_uid(path):return false
	var saved:=ResourceLoader.load(path,"ArrayMesh",ResourceLoader.CACHE_MODE_IGNORE) as ArrayMesh
	print(path," ",original.index_count/3," -> ",far.size()/3," faces")
	if not saved or saved.get_surface_count()!=1 or saved.get("_surfaces")[0]!=revised:return false
	revised.erase("lods")
	return revised==original

func prepare(name:String,with_lod:bool)->bool:
	var path:="res://"+name
	if with_lod and name in ["athlete/kit.res","athlete/jersey.res"] and not add_lod(path):return false
	var data:=FileAccess.get_file_as_bytes(path)
	var raw:=unpack(data)
	if raw.is_empty():return false
	var step:=GEAR_BLOCK if name=="gear/kit.res" else BLOCK
	# Leave an exact multiple alone so no empty end block has to be encoded.
	if raw.size()%step==0:return true
	var output:=pack(raw,step)
	if output.size()>=data.size():return true
	if unpack(output)!=raw:return false
	var file:=FileAccess.open(path,FileAccess.WRITE)
	if not file:return false
	file.store_buffer(output)
	file.close()
	return FileAccess.get_file_as_bytes(path)==output and ResourceLoader.load(path)!=null

func _initialize():
	var names:=OS.get_cmdline_user_args()
	# Reproduce the previous packed files for web_asset_check.py.
	var base_only:=not names.is_empty() and names[0]=="--base-only"
	if base_only:names.remove_at(0)
	if names.is_empty() or ProjectSettings.get_setting("application/config/name")!="CourtResourceStaging":
		printerr("Use the web asset preparation tool with a staging project.")
		quit(1)
		return
	for name in names:
		var local:=name.get_base_dir() in ["athlete","gear"] and name.simplify_path()==name
		if not local or not name.ends_with(".res") or not prepare(name,not base_only):
			printerr("Cannot repack ",name)
			quit(1)
			return
	quit()
