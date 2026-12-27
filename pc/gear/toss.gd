extends Node3D
## A left hand pinching one feather between the index and thumb. The cork
## points down and the right racket is unobstructed beneath it. Continue to
## pass the release point (not the moving shuttle) while the hand withdraws.
const KIT = preload("res://gear/kit.res")
const Racket = preload("res://gear/racket.gd")
const Finish = preload("res://gear/finish.gdshader")
const HOLD = Vector3(.69,.49,-.54)
const PADS = Vector3(.030,.120,-.054)
const RIM = .030
const HEIGHT = .074
var hand: MeshInstance3D
var arm: MeshInstance3D
var cuff: MeshInstance3D
var skin: ShaderMaterial
var forearm: ShaderMaterial
var wrist := Vector3.ZERO
var pinch := Vector3.ZERO
var home: Basis
var reach: Vector3

func _part(key: String, id: int) -> MeshInstance3D:
	var piece := MeshInstance3D.new()
	piece.name = key.capitalize()
	piece.mesh = KIT.get_item_mesh(KIT.find_item_by_name(key))
	var finish := ShaderMaterial.new()
	finish.shader = Finish
	finish.set_shader_parameter("finish",id)
	piece.material_override = finish
	piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(piece)
	return piece

func _init() -> void:
	name = "Toss"
	hand = _part("pinch",7)
	arm = _part("arm",2)
	cuff = _part("knit",3)
	Racket.bound_limb(hand,Vector3.ZERO,arm)
	skin = hand.material_override
	forearm = arm.material_override
	var radial := HOLD.cross(Vector3.UP).normalized()
	var distal := HOLD.normalized()
	home = Basis(radial,distal,radial.cross(distal))
	reach = home*PADS + Vector3(HOLD.x,0.,HOLD.z).normalized()*RIM - Vector3.UP*HEIGHT
	set_pose(Vector3(-.16,-.235,-.58),Vector3.ZERO,0.)

func set_pose(cork_center: Vector3, eye: Vector3, release: float) -> void:
	var t := clampf(release,0.,1.)
	visible = t<1.
	var leave := smoothstep(.017,.28,t)
	var retreat := smoothstep(.073,1.,t)
	var open := smoothstep(0.,.18,t)
	var relax := smoothstep(.21,.86,t)
	var curl := smoothstep(.081,.70,t)
	hand.set_blend_shape_value(0,open*(1.-relax))
	hand.set_blend_shape_value(1,relax)
	var follow := Vector3(-.042,.007,.016)*leave
	follow += Vector3(-.215,-.457,.229)*retreat
	follow.y -= .017*sin(PI*retreat)
	var pose := Basis(Vector3.UP,.24*curl)*Basis(Vector3.FORWARD,.64*retreat)*home
	wrist = cork_center - reach + follow
	pinch = wrist + pose*PADS
	var world := Transform3D(pose,wrist)
	if is_inside_tree(): global_transform = world
	else: transform = world
	var elbow := eye + Vector3(-.378,-.458,-.104)
	elbow += Vector3(-.153,-.309,.143)*retreat
	var delta := pose.transposed()*(elbow-wrist)
	var distant := maxf(.15,delta.length())
	var lower := delta.normalized()
	if lower.length_squared()<.9: lower=Vector3.DOWN
	var q := Quaternion(Vector3.DOWN,lower)
	if q.w < 0.: q = -q
	skin.set_shader_parameter("joint_q",Vector4(q.x,q.y,q.z,q.w))
	var right := q*Vector3.RIGHT
	var alignment := Basis(right,lower,right.cross(lower)).orthonormalized()
	cuff.transform = Transform3D(alignment,Vector3.ZERO)
	arm.transform = cuff.transform
	forearm.set_shader_parameter("span",clampf((distant-.094)/.174,.62,Racket.MAX_STRETCH))
