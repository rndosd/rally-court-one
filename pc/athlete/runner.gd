extends Node3D
## In-court players. All bones are in an athlete's own metre-scaled space,
## looking along -Z. A team rotation is applied once, at the top of the rig.
const Motion = preload("res://athlete/motion.gd")
const BIND = preload("res://athlete/bind.res")
const KIT = preload("res://athlete/kit.res")
const JERSEY = preload("res://athlete/jersey.res")
const HAND = preload("res://athlete/rackethand.res")
const STRINGS = preload("res://athlete/strings.res")
const BANK = preload("res://athlete/bank.res")
const SHIRTS = [preload("res://athlete/print0.res"),preload("res://athlete/print1.res"),preload("res://athlete/print2.res")]
const TEAM = preload("res://athlete/team.gdshader")
const CONTACT = preload("res://athlete/contact.gdshader")
const CARPUS := Vector3(0.038,-0.046,0.052)
const FINGERS := [4,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26]
var skeleton := Skeleton3D.new()
var hand:MeshInstance3D
var fingers_a:Array
var fingers_b:Array
var shadows:Array[MeshInstance3D]=[]
var pose:Dictionary={}
var number:int

func _init(id:int=1,team:int=1):
	name="Athlete%d"%id
	var kit := 0 if team==0 else (2 if id==3 else 1)
	number = [7,3,6][kit]
	rotation.y = PI if team else 0.0
	skeleton.name="Player"
	add_child(skeleton)
	for i in BIND.get_bind_count():
		skeleton.add_bone("link%d"%i)
	var shirt:=StandardMaterial3D.new()
	shirt.albedo_texture=SHIRTS[kit]
	shirt.roughness=0.84
	shirt.metallic_specular=0.14
	shirt.texture_filter=BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	shirt.cull_mode=BaseMaterial3D.CULL_DISABLED
	var palette:=ShaderMaterial.new()
	palette.shader=TEAM
	palette.set_shader_parameter("kit",kit)
	var net:=StandardMaterial3D.new()
	net.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
	net.cull_mode=BaseMaterial3D.CULL_DISABLED
	net.albedo_texture=STRINGS.get_meta("strings")
	net.albedo_color=Color(1,1,1,0.89)
	_surface("Kit",KIT,palette)
	_surface("Jersey",JERSEY,shirt)
	hand=_surface("Grip",HAND,palette)
	_surface("Strings",STRINGS,net).cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fingers_a=BANK.get_meta("rest")
	fingers_b=BANK.get_meta("open")
	var patch:=PlaneMesh.new()
	patch.size=Vector2(0.35,0.53)
	for i in 2:
		var mat:=ShaderMaterial.new()
		mat.shader=CONTACT
		var mesh:=MeshInstance3D.new()
		mesh.name="Plant%d"%i
		mesh.mesh=patch
		mesh.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mesh.material_override=mat
		add_child(mesh)
		shadows.append(mesh)

func _surface(label:String,mesh:ArrayMesh,mat:Material)->MeshInstance3D:
	var part:=MeshInstance3D.new()
	part.name=label
	part.skin=BIND
	part.mesh=mesh
	part.skeleton=NodePath("..")
	part.material_override=mat
	part.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
	part.custom_aabb=AABB(Vector3(-1.75,-0.1,-1.95),Vector3(3.5,3.75,3.68))
	skeleton.add_child(part)
	return part

func bone(i:int,b:Basis,at:Vector3):
	skeleton.set_bone_pose(i,Transform3D(b,at))

func segment(i:int,start:Vector3,end:Vector3,rest:=0.0):
	var d:=end-start
	var b:=Basis(Quaternion(Vector3.UP,d.normalized()))
	if rest>0.0:b.y*=d.length()/rest
	bone(i,b,start)

# At a crossover the shorts gather between the thighs. Use one
# separating plane through the upper legs. Squeeze the cloth locally,
# keeping both knee paths and the edge of the waistband unchanged.
func _inseam(q:Dictionary)->Vector3:
	var left:Dictionary=q.legs[0]
	var right:Dictionary=q.legs[1]
	var a:Vector3=(left.knee-left.hip).normalized()
	var b:Vector3=(right.knee-right.hip).normalized()
	var hips:Vector3=right.hip-left.hip
	var across:Vector3=q.waist.x
	var common:=(a+b).normalized()
	var side:=(hips+(b-a)*.168).normalized()
	side=(side-common*(.6*side.dot(common))).normalized()
	var opening:=side.dot(hips+(b-a)*.19)
	var inward:=maxf(across.dot(a),-across.dot(b))
	var fold:=0.125*maxf(.0,inward-0.076)+0.54*maxf(.0,.224-opening)
	var scissor:=smoothstep(.33,.78,absf(a.y-b.y))
	fold+=0.009*scissor
	return side*minf(.025,fold)

func _leg(i:int,q:Dictionary,fold:Vector3):
	var f:Dictionary=q.legs[i]
	var sign_x:=i*2-1
	var ankle:Vector3=f.ankle
	var knee:Vector3=f.knee
	var hip:Vector3=f.hip
	var thigh:Vector3=knee-hip
	var shin:Vector3=ankle-knee
	var a:=Basis(Quaternion(Vector3.DOWN,thigh.normalized()))
	var b:=Basis(Quaternion(Vector3.DOWN,shin.normalized()))
	a.y*=thigh.length()/0.443
	b.y*=shin.length()/0.440
	bone(5+5*i,a,hip)
	bone(6+5*i,b,knee)
	var waist:Basis=q.waist
	var shoe:Basis=f.shoe
	var base:=Vector3(sign_x*0.103,0,0)
	var opening:=waist.slerp(shoe,0.46)
	opening=Basis(Quaternion(-opening.y,thigh.normalized()))*opening
	for j in range(1,4):
		var seam:=waist.slerp(opening,j/3.0)
		if not fold.is_zero_approx():
			var n:=fold.normalized()
			seam.x*=1.-absf(seam.x.dot(n))*fold.length()*9.7*0.35
			seam.z*=1.-absf(seam.z.dot(n))*fold.length()*9.7*0.35
		bone(33+i*3+j,seam,hip+fold*sign_x*0.65-seam*base)
	segment(57+i,ankle,knee,0.44)
	bone(59+i,shoe,f.sole)
	var shadow:=shadows[i]
	var opacity:=0.59*(1.0-smoothstep(0.0,0.22,ankle.y-0.091))
	shadow.visible=opacity>0.003
	if shadow.visible:
		shadow.rotation.y=f.yaw
		shadow.position=f.sole+shoe*Vector3(0,0,-0.047)
		shadow.position.y=0.008
		shadow.material_override.set_shader_parameter("alpha",opacity)

func _arm(i:int,q:Dictionary):
	var n:=2+5*i
	var shoulder:Vector3=q.shoulder if i else q.spare
	var elbow:Vector3=q.elbow if i else q.outer
	var wrist:Vector3=q.wrist if i else q.free
	var lower:=wrist-elbow
	var upper:=elbow-shoulder
	var side:=upper.cross(lower).normalized()
	if side.length_squared()<0.5:side=upper.cross(Vector3.FORWARD).normalized()
	var sleeve:Basis=q.chest
	var delta:=Basis(Quaternion(sleeve.x*(2*i-1),upper.normalized()))*sleeve
	var seam:Vector3=q.torso+sleeve*Vector3(0.194*(2*i-1),-0.018,0)
	for j in 5:
		var u:=j*0.25
		var line:=sleeve.slerp(delta,u)
		line.y*=0.87+0.13*u
		bone(46+i*5+j,line,seam.lerp(shoulder,smoothstep(0.1,0.85,u))+sleeve.y*(-0.012*sin(PI*u)))
	var a:=Basis(side,upper/0.26342,side.cross(upper.normalized()))
	var b:=Basis(side,lower/0.27228,side.cross(lower.normalized()))
	bone(n,a,shoulder)
	bone(n+1,b,elbow)
	if i==0:
		var fore:=b.orthonormalized()
		var palm:=Transform3D(fore,wrist)
		for j in FINGERS.size():
			var local:Transform3D=fingers_a[j]
			local=local.interpolate_with(fingers_b[j],q.open)
			skeleton.set_bone_pose(FINGERS[j],palm*local)
		var twist:=skeleton.get_bone_pose(4).basis*BIND.get_bind_pose(4).basis
		var lower_axis:Vector3=twist*BIND.get_bind_pose(27).basis.inverse().y
		var turn:=Basis(Quaternion(lower_axis.normalized(),lower.normalized()))*twist*BIND.get_bind_pose(27).basis.inverse()
		turn.y*=lower.length()/0.27228
		bone(27,turn,elbow)

func render(player:Dictionary,frame:Dictionary):
	position=Vector3(player.x,0,-player.z)
	var q:=Motion.solve(player,frame)
	pose=q
	bone(1,q.head,q.skull)
	bone(41,q.head,q.skull)
	var hair:=Basis.IDENTITY
	var rise_top:=Vector3.ZERO
	if number==7:
		hair.y=Vector3(-0.176,1.035,-0.05)
		rise_top=Vector3(0.011,-0.008,-0.003)
	elif number==6:
		hair.y=Vector3(0.031,0.81,0.12)
		rise_top=Vector3(0.001,0.018,-0.010)
	else:
		hair.y=Vector3(0.109,0.98,0.09)
		rise_top=Vector3(-0.008,-0.003,-0.009)
	bone(62,q.head*hair,q.skull+q.head*rise_top)
	var rise:Vector3=q.torso-q.anchor
	var chest:Basis=q.chest
	var waist:Basis=q.waist
	var torso:=Basis(Quaternion(chest.y,rise.normalized()))*chest
	var scale_y:=rise.length()/0.503
	for j in 4:
		var u:=j/3.0
		var ring:=waist.slerp(torso,u)
		var h:=maxf(0.0,(0.083+0.659*u)*0.626-0.046)
		ring.y*=scale_y
		bone(28+j,ring,q.anchor+(torso.y*scale_y-ring.y)*h)
	torso.y*=scale_y
	var collar:=torso
	collar.x*=0.99
	collar.z*=1.045
	bone(32,collar,q.anchor+chest.y*0.003)
	bone(33,waist,q.anchor)
	bone(40,waist,q.anchor)
	segment(56,q.torso+chest*Vector3(0,0.039,-0.012),q.skull+q.head*Vector3(0,0.013,0.018),0.128)
	var fold:=_inseam(q)
	for side in 2:
		_leg(side,q,fold)
		_arm(side,q)
	bone(42,q.racket,q.tip)
	bone(43,q.racket,q.tip)
	bone(44,q.palm,q.grip)
	var lower:Vector3=q.palm.inverse()*(q.wrist-q.elbow).normalized()
	var align:=Basis(Quaternion(Vector3(0,0.502,-0.865).normalized(),lower))
	bone(45,q.palm*align,q.grip+q.palm*(CARPUS-align*CARPUS))
	segment(61,q.wrist,q.elbow)
	hand.set_blend_shape_value(0,q.thumb)
	hand.set_blend_shape_value(1,q.bevel)
	hand.set_blend_shape_value(2,q.relax)
