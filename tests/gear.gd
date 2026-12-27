extends SceneTree
## Offline geometry and animation invariants. No window or user input required.
const Racket = preload("res://gear/racket.gd")
const Shuttle = preload("res://gear/shuttle.gd")
const Toss = preload("res://gear/toss.gd")
const KIT = preload("res://gear/kit.res")
var failures := 0
var checks := 0
var samples := 0
var max_error := 0.
var max_wrist_step := 0.
var min_clearance := INF
var max_palm_turn := 0.
var min_pad := INF
var max_pad := -INF
var plate := Node3D.new()
var racket := Racket.new()
var bird := Shuttle.new()
var toss := Toss.new()

func check(condition: bool, description: String) -> void:
	checks += 1
	if condition: return
	if failures < 10: printerr("Equipment failed ",description)
	failures += 1

func _initialize() -> void:
	call_deferred("run")

func bounds(hand: MeshInstance3D, joint: Vector3, arm: MeshInstance3D) -> void:
	# Non-negative normalized blends stay inside the hull of all targets.
	# Rotating a flex vertex cannot increase its distance to the wrist.
	var palm := hand.custom_aabb.grow(.00001)
	var base := hand.mesh.surface_get_arrays(0)
	var colours: PackedColorArray = base[Mesh.ARRAY_COLOR]
	var shapes := hand.mesh.surface_get_blend_shape_arrays(0)
	shapes.append(base)
	var valid := true
	var radius := 0.
	for shape in shapes:
		var vertices: PackedVector3Array = shape[Mesh.ARRAY_VERTEX]
		for i in vertices.size():
			if not palm.has_point(vertices[i]): valid = false
			if colours[i].a > 0.: radius = maxf(radius,vertices[i].distance_to(joint))
	var reach := radius*Vector3.ONE
	check(valid and palm.has_point(joint-reach) and palm.has_point(joint+reach),"all wrist rotations")
	valid = true
	for p in arm.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
		for stretch in [.62,Racket.MAX_STRETCH]:
			var point: Vector3 = p
			if point.y > .094: point.y = .094+(point.y-.094)*stretch
			if not arm.custom_aabb.has_point(point): valid = false
	check(valid,"deformed forearm bounds")

func geometry() -> void:
	bounds(racket.hand,Racket.WRIST,racket.arm)
	bounds(toss.hand,Vector3.ZERO,toss.arm)
	check(KIT.get_item_list().size()==9,"kit parts")
	check(bird.contour.visible,"distance contrast default")
	bird.set_contrast(false)
	check(!bird.contour.visible,"distance contrast off")
	bird.set_contrast(true)
	check(bird.contour.visible,"distance contrast on")
	for i in KIT.get_item_list():
		var mesh = KIT.get_item_mesh(i)
		var label = KIT.get_item_name(i)
		var a: Array = mesh.surface_get_arrays(0)
		var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var n: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
		var rgba: PackedColorArray = a[Mesh.ARRAY_COLOR]
		var indices: PackedInt32Array = a[Mesh.ARRAY_INDEX]
		check(v.size() > 30 and v.size() == n.size() and v.size() == rgba.size(),label+" vertex arrays")
		check(indices.size()%3==0,label+" faces")
		var valid := true
		for k in indices:
			if k<0 or k>=v.size(): valid=false
		check(valid,label+" indices")
		for k in v.size():
			if !v[k].is_finite() or !n[k].is_finite() or absf(n[k].length()-1.) > .002: valid=false
		check(valid,label+" vector data")
		var box: AABB = mesh.get_aabb()
		if label=="frame":
			check(box.end.y < .137 and box.end.y >.135,"head height")
			check(box.size.x < .222 and box.size.x > .218,"head breadth")
			check(box.size.z > .016 and box.size.z < .021,"tube depth")
		elif label=="wrap":
			check(absf(box.position.y+Racket.BASE)<.00001,"butt")
		elif label=="quill":
			check(absf(box.end.y-Shuttle.TIP)<.00002,"cork")
			check(absf(-box.position.y-Shuttle.SKIRT)<.00002,"tail")
			check(absf(box.size.z-Shuttle.SPAN)<.00007,"skirt diameter")
		elif label=="pinch":
			check(mesh.get_blend_shape_count()==2,"left thumb and index controls")
		elif label=="grasp":
			check(mesh.get_blend_shape_count()==5,"finger controls")
			var shapes: Array = mesh.surface_get_blend_shape_arrays(0)
			shapes.push_front(a)
			for shape in shapes:
				# Every closed or relaxed pad stays on the tapered octagon.
				var pos: PackedVector3Array = shape[Mesh.ARRAY_VERTEX]
				var radii := [INF,INF,INF,INF]
				for p in pos:
					if p.y < -.041 or p.y > .04: continue
					var j := 0 if p.y> .020 else (1 if p.y>0. else (2 if p.y>-.017 else 3))
					radii[j]=minf(radii[j],Vector2(p.x,p.z).length())
				for r in radii:
					min_pad=minf(min_pad,r)
					max_pad=maxf(max_pad,r)
					check(r>.0135 and r<.016,"finger pad radius")

func sample(t:float, dir:float, lift:float, old:Vector3) -> Vector3:
	var a := smoothstep(0.,.46,t)*(1.-smoothstep(.56,1.,t))
	var through := smoothstep(.44,.78,t)*(1.-smoothstep(.78,1.,t))
	var ease := sin(PI*t)
	var neutral := Vector3(.34,-.24,-.66)
	var point := neutral.lerp(Vector3(dir*.44,lift,-.67),a)
	point += Vector3(-dir*.165*through,.095*through,.09*ease*(1.-a))
	var axis := Vector3(.155,.9,-.31).normalized().slerp(Vector3(dir*.895,.265+lift*.42,-.407).normalized(),a)
	var n := Vector3(-dir*.29*through,.09,-1.)
	n=n.slide(axis).normalized()
	var elbow := Vector3(.255,-.49,-.075).lerp(Vector3(.245,-.32+lift*.38,-.155),a)
	var back := a if dir<0. else 0.
	var squeeze := smoothstep(.34,.49,t)*(1.-smoothstep(.51,.73,t))
	racket.set_pose(point,axis,n,elbow,back,squeeze)
	racket.set_flex(.008*sin(t*TAU)*ease,.006*squeeze)
	bird.position = point+n*Shuttle.TIP
	bird.quaternion = Quaternion(Vector3.UP,-n)
	samples+=1
	check(racket.global_transform.is_finite() and racket.arm.global_transform.is_finite(),"finite basis")
	check(absf(racket.global_basis.determinant()-1.)<.00001 and absf(racket.arm.global_basis.determinant()-1.)<.00001,"positive rotation")
	var frame := racket.global_basis
	check((-frame.z).dot(n)>.9999 and frame.y.dot(axis)>.9999,"normal and axis")
	check(absf(racket.grip.distance_to(point)-.45)<.000001,"sweet spot distance")
	var wrist:Vector3 = racket.hand.global_transform*Racket.WRIST
	var join_error := wrist.distance_to(racket.cuff.global_position)
	join_error = maxf(join_error,racket.arm.global_position.distance_to(wrist))
	join_error = maxf(join_error,racket.wrist.distance_to(wrist))
	max_error = maxf(max_error,join_error)
	check(join_error<.00001,"joint continuity")
	check(racket.arm.global_basis.y.dot(wrist.direction_to(elbow))>.9999,"elbow guide")
	check((bird.position+bird.basis.y*Shuttle.TIP).distance_to(racket.strings.global_position)<.000001,"cork point")
	if old.is_finite():
		var step := wrist.distance_to(old)
		max_wrist_step=maxf(max_wrist_step,step)
		check(step<.064,"wrist step")
	var hand_dir := (racket.hand.global_basis*Racket.PALM).normalized()
	max_palm_turn=maxf(max_palm_turn,rad_to_deg(hand_dir.angle_to(-racket.arm.global_basis.y)))
	var stem_start := point-axis*.53
	var stem_end := point-axis*.131
	var band_start := wrist.lerp(elbow,.03/wrist.distance_to(elbow))
	var band_end := wrist.lerp(elbow,.094/wrist.distance_to(elbow))
	var pair := Geometry3D.get_closest_points_between_segments(stem_start,stem_end,band_start,band_end)
	var gap := pair[0].distance_to(pair[1])
	min_clearance=minf(min_clearance,gap)
	check(gap>.051,"cuff and stem")
	return wrist

func service() -> void:
	var eye := Vector3(-1.162,1.627,3.512)
	var cork := eye+Vector3(-.145,-.319,-.682)
	toss.set_pose(cork,eye,0.)
	var start := toss.global_transform
	var previous := toss.wrist
	var held := toss.pinch-cork
	check(absf(held.y-Shuttle.SKIRT)<.001,"pinch on feather tip")
	check(absf(Vector2(held.x,held.z).length()-Shuttle.SPAN*.50)<.002,"pinch on skirt")
	for n in range(121):
		toss.set_pose(cork,eye,n/120.)
		check(toss.visible==(n<120),"release visibility")
		check(toss.hand.global_transform.is_finite() and toss.arm.global_transform.is_finite(),"toss basis")
		check(toss.cuff.global_position.distance_to(toss.wrist)<.00001,"left cuff")
		check(toss.arm.global_position.distance_to(toss.wrist)<.00001,"left seam")
		check(toss.wrist.distance_to(previous)<.012,"continuous withdrawal")
		if n==18: check(toss.pinch.distance_to(cork+held)>.016,"release by .15")
		previous=toss.wrist
	check(toss.wrist.y<eye.y-.67,"left hand exits below the net")
	toss.set_pose(cork,eye,0.)
	check(toss.visible and toss.global_transform.is_equal_approx(start),"repeat service")

func run() -> void:
	root.add_child(plate)
	plate.add_child(racket)
	plate.add_child(bird)
	plate.add_child(toss)
	plate.transform=Transform3D(Basis(Vector3.UP,.71),Vector3(2.,0.,-3.))
	bird.top_level=true
	geometry()
	service()
	for dir in [-1.,1.]:
		for lift in [-.32,-.12,.08,.34,.62]:
			var prev := Vector3.INF
			for i in range(121):
				prev=sample(i/120.,dir,lift,prev)
	for axis in [Vector3.ZERO,Vector3.UP,Vector3.FORWARD,Vector3.RIGHT]:
		var frame := Racket.frame_basis(axis,axis)
		check(frame.is_finite() and absf(frame.determinant()-1.)<.00001,"collinear fallback")
	print("Gear ",samples," poses, ",checks," checks, ",failures," failures")
	print("grip pad ",snappedf(min_pad*1e3,.01),"–",snappedf(max_pad*1e3,.01)," mm, seam ",snappedf(max_error*1e3,.0001)," mm, wrist step ",snappedf(max_wrist_step*1e3,.1)," mm, shaft clearance ",snappedf(min_clearance*1e3,.1)," mm, palm angle ",snappedf(max_palm_turn,.1))
	quit(0 if failures==0 else 1)
