extends Node3D
## All dimensions in metres. The root is the sweet spot, +Y goes up the
## handle and -Z is the striking face. No camera-space overlays or billboards.
const KIT = preload("res://gear/kit.res")
const Finish = preload("res://gear/finish.gdshader")
const Weave = preload("res://gear/strings.gdshader")
const GRIP = .450
const WRIST = Vector3(.038,-.046,.052)
const PALM = Vector3(0,.502,-.865)
const TIP = .13631
const BASE = .53
const MAX_STRETCH = 3.42
const BED = Vector2(.0975,.124)

var wrist := Vector3.ZERO
var grip := Vector3.ZERO
var sweet_spot := Vector3.ZERO
var hand: MeshInstance3D
var shaft: MeshInstance3D
var strings := MeshInstance3D.new()
var arm: MeshInstance3D
var cuff: MeshInstance3D
var hoop: MeshInstance3D
var skin: ShaderMaterial
var forearm: ShaderMaterial
var spring: ShaderMaterial
var weave: ShaderMaterial

func _part(key:String, id:int) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.name = key.capitalize()
	part.mesh = KIT.get_item_mesh(KIT.find_item_by_name(key))
	var mat := ShaderMaterial.new()
	mat.shader = Finish
	mat.set_shader_parameter("finish",id)
	part.material_override = mat
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(part)
	return part

# finish.gdshader rotates only the flex mask at the wrist. Across every
# blend target the rotating vertices lie within 62 mm of the joint.
# The forearm stretches only along its local Y beyond the 94 mm cuff.
static func bound_limb(palm_mesh: MeshInstance3D, joint: Vector3, sleeve: MeshInstance3D) -> void:
	var radius := Vector3.ONE*.064
	palm_mesh.custom_aabb = palm_mesh.mesh.get_aabb().merge(AABB(joint-radius,2.*radius))
	var box := sleeve.mesh.get_aabb()
	box.size.y += (MAX_STRETCH-1.)*(box.end.y-.094)
	sleeve.custom_aabb = box.grow(.002)

func _init() -> void:
	name = "Racket"
	hoop = _part("frame",0)
	shaft = _part("shaft",4)
	spring = shaft.material_override
	shaft.extra_cull_margin = .016
	_part("wrap",5)
	hand = _part("grasp",1)
	skin = hand.material_override
	arm = _part("arm",2)
	forearm = arm.material_override
	bound_limb(hand,WRIST,arm)
	cuff = _part("knit",3)
	var mat := PlaneMesh.new()
	mat.orientation = PlaneMesh.FACE_Z
	mat.size = Vector2(.216,.263)
	mat.subdivide_width = 17
	mat.subdivide_depth = 23
	strings.name = "StringBed"
	strings.mesh = mat
	weave = ShaderMaterial.new()
	weave.shader = Weave
	weave.render_priority = 4
	strings.material_override = weave
	strings.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	strings.extra_cull_margin = .016
	add_child(strings)
	set_pose(Vector3.ZERO,Vector3.UP,Vector3.FORWARD,Vector3(.22,-.68,.24))

static func frame_basis(axis: Vector3, normal: Vector3) -> Basis:
	var y := axis.normalized()
	if y.length_squared() < .9:
		y = Vector3.UP
	var x := normal.cross(y)
	if x.length_squared() < .000001:
		x = (Vector3.FORWARD if absf(y.z) < .92 else Vector3.UP).cross(y)
	x = x.normalized()
	return Basis(x,y,x.cross(y))

func set_pose(sweet: Vector3, axis: Vector3, normal: Vector3, elbow: Vector3, backhand: float = 0.0, squeeze: float = 0.0) -> void:
	var frame := frame_basis(axis,normal)
	sweet_spot = sweet
	grip = sweet - frame.y*GRIP
	var world := Transform3D(frame,sweet)
	if is_inside_tree(): global_transform = world
	else: transform = world
	var back := clampf(backhand,0.,1.)
	var force := clampf(squeeze,0.,1.)
	# Slide from the forehand bevel to the thumb grip around the shaft.
	# Allow a small roll based on the forearm plane so the wrist never flips.
	var delta := frame.transposed()*(elbow-grip)
	var fore_angle := atan2(delta.x,maxf(delta.z,.212))
	var roll := .68*fore_angle + lerpf(.072,-.087,back)
	var palm := Basis(Vector3.UP,roll)
	hand.transform = Transform3D(palm,Vector3.DOWN*GRIP)
	var ring := hand.transform*WRIST
	wrist = world*ring
	var thumb := back*(.70+.26*force)
	var bevel := back-thumb
	var open := (1.-force)*(.63+.135*back)
	hand.set_blend_shape_value(0,thumb*(1.-open))
	hand.set_blend_shape_value(1,bevel*(1.-open))
	hand.set_blend_shape_value(2,(1.-back)*open)
	hand.set_blend_shape_value(3,thumb*open)
	hand.set_blend_shape_value(4,bevel*open)

	# Rotate the proximal carpal vertices onto the *same* axis as the cuff.
	# The finger web, thumb and nails are fixed to the bevels by a flex mask.
	var from_wrist := frame.transposed()*(elbow-wrist)
	var length := maxf(.1,from_wrist.length())
	var direction := from_wrist.normalized()
	if direction.length_squared() < .9:
		direction = -(palm*PALM.normalized())
	var q := Quaternion(PALM.normalized(),palm.transposed()*-direction)
	if q.w<0.: q = -q
	skin.set_shader_parameter("joint_q",Vector4(q.x,q.y,q.z,q.w))
	var right := palm*(q*Vector3.RIGHT)
	var lower := Basis(right,direction,right.cross(direction)).orthonormalized()
	cuff.transform = Transform3D(lower,ring)
	# The wrist end never scales with reach. Leave a continuous skin surface
	# under the rolled edge of the sweatband, even for a long perspective arm.
	arm.transform = cuff.transform
	forearm.set_shader_parameter("span",clampf((length-.094)/.174,.62,MAX_STRETCH))

func set_flex(bend_m: float=0., dip_m: float=0., offset: Vector2=Vector2.ZERO) -> void:
	# Positive values move toward the player. Only the middle of each span
	# moves, leaving the hand, ferrule, eyelets and sweet-spot frame intact.
	spring.set_shader_parameter("bend",clampf(bend_m,-.014,.014))
	weave.set_shader_parameter("dip",clampf(dip_m,-.014,.014))
	weave.set_shader_parameter("offset",offset.limit_length(.12))
