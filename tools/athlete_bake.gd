extends SceneTree
## Bake the original Rally athlete into four portable surfaces and a compact motion bank.
## Offline only, after importing Rally-Athlete.glb as res://athlete.glb at 60 Hz.
## The game itself reads the .res files in res://athlete and never needs the source GLB.
const LIB := "res://athlete/"
const FWD := Vector3(0,0.6,-0.8)
const STROKES := ["JumpSmash","HighClear","Drop","Drive","DefensiveBlock","Lift","NetLunge"]
var actor:Node3D
var sk:Skeleton3D
var skin:Skin
var joints:=PackedVector3Array()
var bind:=Skin.new()
var bank:=Resource.new()

func _init():
	call_deferred("run")

func frame(a:Vector3,b:Vector3,c:Vector3,lower:=false) -> Basis:
	var n := (b-a).cross(c-b).normalized()
	var y := (c-b if lower else b-a).normalized()
	return Basis(n,y,n.cross(y))

func save(asset:Resource,path:String):
	var error=ResourceSaver.save(asset,LIB+path+".res",ResourceSaver.FLAG_COMPRESS|ResourceSaver.FLAG_BUNDLE_RESOURCES)
	assert(error==OK,"Save failed "+path)

func bone(i:int) -> Transform3D:
	# Convert skin-space deformation back to a true joint transform.
	return sk.get_bone_pose(i)*skin.get_bind_pose(i)*bind.get_bind_pose(i).affine_inverse()

func pivot(i:int,p:Vector3,b:=Basis.IDENTITY):
	bind.set_bind_pose(i,Transform3D(b,p).affine_inverse())

func build_skin():
	var file:=FileAccess.open("res://athlete.bin",FileAccess.READ)
	file.seek(8)
	for i in file.get_32():
		joints.append(Vector3(file.get_float(),file.get_float(),file.get_float()))
	assert(joints.size()==37 and sk.get_bone_count()==62)
	for i in sk.get_bone_count():
		assert(skin.get_bind_name(i)==sk.get_bone_name(i))
		bind.add_bind(i,skin.get_bind_pose(i))
	pivot(1,joints[1])
	for side in 2:
		var j:=3+side*7
		var k:=2+side*5
		pivot(k,joints[j],frame(joints[j],joints[j+1],joints[j+2]))
		pivot(k+1,joints[j+1],frame(joints[j],joints[j+1],joints[j+2],true))
		pivot(k+2,joints[j+2])
		pivot(k+3,joints[j+4],Basis(Quaternion(Vector3.DOWN,(joints[j+5]-joints[j+4]).normalized())))
		pivot(k+4,joints[j+5],Basis(Quaternion(Vector3.DOWN,(joints[j+6]-joints[j+5]).normalized())))
		var shoulder:=bone(k).origin
		for ring in 5:
			pivot(46+side*5+ring,shoulder)
	pivot(27,joints[4],frame(joints[3],joints[4],joints[5],true))
	var base:=skin.get_bind_pose(32).affine_inverse().origin
	for i in range(28,32):pivot(i,base)
	for i in range(33,40):pivot(i,base)
	pivot(44,Vector3.ZERO)
	pivot(45,Vector3.ZERO)
	# A single additional transform styles the crown without moving the
	# eyebrows, temples, eyes or headband along with it.
	bind.add_bind(62,bind.get_bind_pose(41))
	save(bind,"bind")

func parts():
	var packed:=ArrayMesh.new()
	var pos:=PackedVector3Array()
	var normals:=PackedVector3Array()
	var ink:=PackedColorArray()
	var attr:=PackedVector2Array()
	var bones:=PackedInt32Array()
	var weights:=PackedFloat32Array()
	var faces:=PackedInt32Array()
	for obj in actor.find_children("*","MeshInstance3D"):
		var mesh:ArrayMesh=obj.mesh
		var raw:=mesh.surface_get_arrays(0)
		var label:=String(obj.name).trim_prefix("Kit_")
		var mat:StandardMaterial3D=obj.get_active_material(0)
		if label in ["Jersey","Strings","RacketHand"]:
			var src:=ArrayMesh.new()
			for i in mesh.get_blend_shape_count():src.add_blend_shape(mesh.get_blend_shape_name(i))
			src.blend_shape_mode=mesh.blend_shape_mode
			src.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,raw,mesh.surface_get_blend_shape_arrays(0))
			if label=="Strings":
				var image:=mat.albedo_texture.get_image()
				image.generate_mipmaps()
				src.set_meta("strings",ImageTexture.create_from_image(image))
			save(src,label.to_lower())
			continue
		var count:int=raw[Mesh.ARRAY_VERTEX].size()
		var first:=pos.size()
		pos.append_array(raw[Mesh.ARRAY_VERTEX])
		normals.append_array(raw[Mesh.ARRAY_NORMAL])
		bones.append_array(raw[Mesh.ARRAY_BONES])
		weights.append_array(raw[Mesh.ARRAY_WEIGHTS])
		ink.append_array(raw[Mesh.ARRAY_COLOR])
		var section=raw[Mesh.ARRAY_BONES][0]
		for i in count:
			var panel:float=section
			if section==41:
				var local:Vector3=bind.get_bind_pose(41)*pos[first+i]
				var c:=ink[first+i]
				if c.r<0.052 and c.b<0.08 and (local.y>0.076 or local.z> -0.084):
					panel=62.0
					for j in 4:
						if bones[(first+i)*4+j]==41:bones[(first+i)*4+j]=62
					var delta:=smoothstep(0.08,0.184,local.y)
					for j in 4:
						var n:=(first+i)*4+j
						if bones[n]==62 and weights[n]>0.999:
							bones[n+1]=41
							weights[n]=delta
							weights[n+1]=1-delta
							break
			attr.append(Vector2(panel,0))
		for i in raw[Mesh.ARRAY_INDEX]:
			faces.append(first+i)
	var arrays:=[]
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX]=pos
	arrays[Mesh.ARRAY_NORMAL]=normals
	arrays[Mesh.ARRAY_TEX_UV]=attr
	arrays[Mesh.ARRAY_COLOR]=ink
	arrays[Mesh.ARRAY_BONES]=bones
	arrays[Mesh.ARRAY_WEIGHTS]=weights
	arrays[Mesh.ARRAY_INDEX]=faces
	packed.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	save(packed,"kit")
	print("Joined ",pos.size()," vertices · ",faces.size()/3," triangles")

func extract():
	var anim:AnimationPlayer=actor.find_children("*","AnimationPlayer")[0]
	var rows=JSON.parse_string(FileAccess.get_file_as_string("res://strokes.json"))
	var worst:=0.0
	var hand:MeshInstance3D=actor.find_child("Kit_RacketHand",true,false)
	for key in STROKES:
		var source:Dictionary=rows.filter(func(x):return x.key==key)[0]
		var tape:=PackedVector3Array()
		anim.play(key)
		anim.pause()
		for tick in 91:
			anim.seek(tick/60.0,true)
			sk.force_update_all_bone_transforms()
			var row:Array=source.rows[tick]
			var tip:=bone(42).origin
			worst=maxf(worst,(tip+sk.get_bone_pose(0).origin).distance_to(Vector3(row[6],row[7],row[8])))
			var shoulder:=bone(7).origin
			var elbow:=bone(8).origin
			var wrist:=bone(61).origin
			var shaft:=bone(42).basis
			var palm:=bone(44).basis
			var axis:=(tip-shoulder).normalized()
			var aim:=(tip-elbow).normalized()
			var from_ref:=Quaternion(FWD,axis)
			var pole:=from_ref.inverse()*(elbow-shoulder).slide(axis).normalized()
			var radial:=from_ref.inverse()*(Quaternion(aim,axis)*palm.y.slide(aim).normalized())
			var tilt:=(wrist-elbow).angle_to(palm.y)
			var swivel:=atan2(pole.x,-pole.y*0.8-pole.z*0.6)
			var turn:=atan2(radial.x,radial.y*0.8+radial.z*0.6)
			var handle:=(shaft.inverse()*palm).get_euler().y
			if handle< -1.1:handle+=TAU
			var chest:=bone(32).basis.orthonormalized()
			var spare:=bone(2).origin
			var outer:=bone(3).origin
			var off_wrist:=bone(4).origin
			var root:=bone(40).basis.orthonormalized()
			tape.append(chest.get_euler())
			tape.append(root.get_euler())
			tape.append(tip-shoulder)
			tape.append(Vector3(swivel,tilt,turn))
			tape.append(Vector3(handle,hand.get_blend_shape_value(0),hand.get_blend_shape_value(1)))
			tape.append((outer-spare).normalized())
			tape.append((off_wrist-outer).normalized())
			if (key=="Drive" and tick==0) or (key=="JumpSmash" and tick==32):
				var fingers:Array[Transform3D]=[]
				var ref:=bone(3).orthonormalized()
				ref.origin=off_wrist
				for i in [4,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26]:
					fingers.append(ref.affine_inverse()*bone(i))
				bank.set_meta("open" if tick else "rest",fingers)
			if tick in [0,35,45,56]:
				print(key," ",tick," ",(tape[-5]*100).round()," ",(tape[-4]*57.3).round()," ",(tape[-3]*57.3).round())
		bank.set_meta(key,tape)
	print("Racket error compared with studio motion ",worst," m")
	assert(worst<0.0002)
	save(bank,"bank")

func run():
	actor=load("res://athlete.glb").instantiate()
	root.add_child(actor)
	sk=actor.find_children("*","Skeleton3D")[0]
	skin=actor.find_child("Kit_Skin",true,false).skin
	build_skin()
	parts()
	extract()
	quit()
