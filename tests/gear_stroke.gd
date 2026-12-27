extends SceneTree
## Validate the render pose at the same 120 Hz at which the match is played.
## Includes fast defensive returns, hand changes, services, and misses.
const Round = preload("res://play/round.gd")
const Pilot = preload("res://play/pilot.gd")
const View = preload("res://arena/view.gd")
const Stroke = preload("res://arena/stroke.gd")
const Racket = preload("res://gear/racket.gd")
const Shuttle = preload("res://gear/shuttle.gd")
var racket := Racket.new()
var frames := 0
var contacts := 0
var failures := 0
var worst := {}
var prior := {}
var sample := Vector2i.ZERO
var styles := {}
var feathers: PackedVector3Array

func _initialize() -> void:
	call_deferred("run")

func record(label:String, value:float, ceiling:float) -> void:
	if not worst.has(label) or value>worst[label]: worst[label]=value
	if not is_finite(value) or value>ceiling:
		if failures<6: printerr("Gear ",label," ",value," > ",ceiling," at game / tick ",sample)
		failures+=1

func inspect(f:Dictionary, lens:View, s:Stroke) -> void:
	frames+=1
	var palm := racket.hand.global_basis
	var wrist := racket.wrist
	var forearm := wrist.direction_to(s.elbow)
	var q := palm.get_rotation_quaternion()
	record("bend_deg",rad_to_deg((palm*Racket.PALM).angle_to(-forearm)),66.)
	record("join_mm",wrist.distance_to(racket.arm.global_position)*1000.,.01)
	# The elbow should remain beyond the frame; the butt must clear the cuff.
	var local := lens.basis.transposed()*(s.elbow-lens.position)
	var limit := local.z*tan(deg_to_rad(65.)*.5)
	var outside := maxf(absf(local.x)+limit*16./9.,absf(local.y)+limit)
	record("elbow_inset_mm",(.052-outside)*1000.,0.)
	var butt := s.sweet-s.axis*Racket.BASE
	var top := s.sweet+s.axis*Racket.TIP
	var close := Geometry3D.get_closest_point_to_segment(lens.position,butt,top)
	record("eye_inset_mm",(.19-close.distance_to(lens.position))*1000.,0.)
	var pair := Geometry3D.get_closest_points_between_segments(butt,s.sweet-s.axis*.13,
		wrist+forearm*.03,wrist+forearm*.094)
	record("cuff_inset_mm",(.052-pair[0].distance_to(pair[1]))*1000.,0.)
	var step := Vector3.ZERO
	if prior:
		step=wrist-prior.wrist
		record("turn_deg",rad_to_deg(q.angle_to(prior.rotation)),29.)
		record("wrist_mm",step.length()*1000.,155.)
		record("jerk_mm",(step-prior.step).length()*1000.,46.)
		record("head_mm",s.sweet.distance_to(prior.sweet)*1000.,204.)
	prior={"rotation":q,"wrist":wrist,"step":step,"sweet":s.sweet}
	var a=f.players[0].act
	if not a or not a.has("tip"): return
	var dt:float=f.clock-a.at
	if absf(dt)>.0001:
		# Check every stroke, including the first sample after contact.
		if dt>0. and dt<.068: contact_surface(f,s,true)
		return
	contacts+=1
	styles[a.style]=styles.get(a.style,0)+1
	# Test the displaced strings, including timing offset, against the cork.
	var pose := s.snapshot()
	var cork:Vector3=pose.sweet+pose.face*(Shuttle.TIP-pose.dip)
	cork+=racket.global_basis.x*pose.offset.x+pose.axis*pose.offset.y
	record("contact_mm",cork.distance_to(View.world(f.ball.p))*1000.,.05)
	record("target_mm",cork.distance_to(View.world(a.tip))*1000.,.05)
	contact_surface(f,s)

func contact_surface(f:Dictionary, s:Stroke, departing:=false) -> void:
	# The cork centre can be correct even while the skirt crosses the bed
	# on a steep overhead. Test the actual feather vertices in racket space.
	var n := View.world(f.ball.n).normalized()
	var rotation := Quaternion(Vector3.UP,n)*Quaternion(Vector3.UP,f.clock*11.49)
	var local := racket.global_basis.transposed()
	var turn := local*Basis(rotation)
	var origin := local*(View.world(f.ball.p)-s.sweet)
	var skirt := -INF
	var cork := -INF
	for pt in feathers:
		var v := origin+turn*pt
		# Continuous envelope of the string displacement in strings.gdshader.
		var inboard := 1.-Vector2(v.x/(.1035*(1.+.044*v.y/.130)),v.y/.130).length()
		if inboard<0.: continue
		var d := (Vector2(v.x,v.y)-s.offset)/Vector2(.093,.115)
		var depth := v.z-s.dip*exp(-4.*d.length_squared())*smoothstep(.0,.4,inboard)
		if pt.y<-.014: skirt=maxf(skirt,depth)
		else: cork=maxf(cork,depth)
	if departing:
		if is_finite(skirt): record("departing_skirt_mm",skirt*1000.,0.)
		if is_finite(cork): record("departing_cork_mm",cork*1000.,0.)
	else:
		record("skirt_inset_mm",skirt*1000.,0.)
		record("cork_surface_mm",absf(cork)*1000.,1.25)

func run() -> void:
	root.add_child(racket)
	feathers=Shuttle.KIT.get_item_mesh(Shuttle.KIT.find_item_by_name("quill")).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var deep := "--deep" in OS.get_cmdline_user_args()
	var stroke := Stroke.new()
	var lens := View.new()
	for i in (18 if deep else 6):
		var g := Round.new({"practice":i%3==0,"size":2 if i%3==2 else 1,
			"level":[26,56,83,60,75][i%5],"seed":637+i,"auto":i%6!=4})
		var pilot := Pilot.new(1+i%3,331+i)
		stroke.reset()
		lens.reset()
		lens.stable=i%2==1
		prior={}
		for n in (9600 if deep else 3500):
			sample=Vector2i(i,n)
			pilot.tick(g)
			g.tick()
			var f := g.frame()
			lens.update(f,Round.STEP)
			stroke.update(f,lens,Round.STEP)
			stroke.apply(racket)
			inspect(f,lens,stroke)
			if g.is_over(): break
	if contacts<20 or styles.size()<4 or not styles.has("serve"):
		failures+=1
		printerr("Too few shot variations ",styles)
	print("Gear stroke ",frames," ticks, ",contacts," contacts, ",failures," failures ",styles)
	for label in worst: worst[label]=snappedf(worst[label],.0001)
	print("Max ",worst)
	quit(0 if failures==0 else 1)
