extends Node3D
## Brookside outdoor club. Everything inside the fence is 3D, in metres.
const ParkSky = preload("res://park/sky.gdshader")
const Canopy = preload("res://park/canopy.jpg")
const Rubber = preload("res://park/surface.gdshader")
const Netting = preload("res://park/cord.gdshader")
const Fence = preload("res://park/fence.gdshader")
const Grain = preload("res://park/track_diff.jpg")
const Relief = preload("res://park/track_nor.jpg")
const Shade = preload("res://park/shade.png")
const Face = preload("res://assets/Racket.ttf")
const Logo = preload("res://assets/mark.png")
const SUN = Vector3(-.68,.73,.37)
var sun := DirectionalLight3D.new()
var sky_paint := ShaderMaterial.new()
var court_paint := ShaderMaterial.new()
var environment := Environment.new()
var materials := {}
var scoreboard := Node3D.new()
var our_score:Label3D
var their_score:Label3D
var discipline:Label3D
var status:Label3D
var rng := RandomNumberGenerator.new()
var shade_nodes : Array[MeshInstance3D] = []
var heavy := true
var _target := -2
var _size := 0

func _init():
	name="Brookside"
	rng.seed=5134
	_light()
	_surface()
	_net()
	_gate()
	_club()
	_merge_static()
	_board()

# Bake only the rigid boxes and cylinders created above. Keep the court,
# net, fence panels, print, moving contact shadows and scoreboard separate.
func _merge_static():
	var groups:Dictionary={}
	for item in find_children("*","MeshInstance3D",true,false):
		if not (item.mesh is BoxMesh or item.mesh is CylinderMesh):continue
		var placement=item.transform
		var parent=item.get_parent()
		while parent!=self:
			placement=parent.transform*placement
			parent=parent.get_parent()
		# Keep the rear floodlights and back fence out of the far court's AABB.
		# Godot can cull each batch independently for the eye and the sun.
		var rear=item.mesh is CylinderMesh and placement.origin.z>7.
		var key=[item.material_override,item.cast_shadow,rear]
		if not groups.has(key):groups[key]=[]
		groups[key].append([item,placement])
	for key in groups:
		var parts:Array=groups[key]
		if parts.size()<2:continue
		var surface=SurfaceTool.new()
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		for part in parts:
			surface.append_from(part[0].mesh,0,part[1])
			part[0].free()
		_mesh(self,surface.commit(),Vector3.ZERO,key[0],key[1]!=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)

func _light():
	var world=WorldEnvironment.new()
	world.environment=environment
	add_child(world)
	environment.background_mode=Environment.BG_SKY
	sky_paint.shader=ParkSky
	sky_paint.set_shader_parameter("woodland",Canopy)
	sky_paint.set_shader_parameter("focus",.341)
	var sky=Sky.new()
	sky.sky_material=sky_paint
	sky.radiance_size=Sky.RADIANCE_SIZE_128
	sky.process_mode=Sky.PROCESS_MODE_QUALITY
	environment.sky=sky
	environment.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color=Color("#c4deff")
	environment.ambient_light_energy=.57
	environment.ambient_light_sky_contribution=0.
	environment.reflected_light_source=Environment.REFLECTION_SOURCE_DISABLED
	environment.tonemap_mode=Environment.TONE_MAPPER_LINEAR
	environment.tonemap_exposure=1.0
	environment.tonemap_white=2.85
	sun.light_color=Color("#ffe0b7")
	sun.light_energy=.91
	sun.shadow_enabled=true
	sun.shadow_bias=.033
	sun.shadow_normal_bias=1.34
	sun.directional_shadow_max_distance=25.
	sun.directional_shadow_mode=DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.basis=Basis.looking_at(-SUN.normalized(),Vector3.UP)
	add_child(sun)

func _material(color:String, gloss:float=.0) -> StandardMaterial3D:
	var key=color+str(gloss)
	if materials.has(key):
		return materials[key]
	var m=StandardMaterial3D.new()
	m.albedo_color=Color(color)
	m.roughness=.89-gloss*.47
	m.metallic=gloss*.61
	materials[key]=m
	return m

func _mesh(root:Node3D,mesh:Mesh,at:Vector3,m:Material,shadow:=true)->MeshInstance3D:
	var item=MeshInstance3D.new()
	item.mesh=mesh
	item.position=at
	item.material_override=m
	if not shadow:item.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(item)
	return item

func _box(root:Node3D,at:Vector3,dims:Vector3,color:String,metal:=0.,shadow:=true)->MeshInstance3D:
	var box=BoxMesh.new()
	box.size=dims
	return _mesh(root,box,at,_material(color,metal),shadow)

func _stick(root:Node3D,a:Vector3,b:Vector3,r:float,c:String,metal:=.35,segs:=12)->MeshInstance3D:
	var mesh=CylinderMesh.new()
	mesh.height=a.distance_to(b)
	mesh.top_radius=r
	mesh.bottom_radius=r
	mesh.radial_segments=segs
	mesh.rings=0
	var item=_mesh(root,mesh,(a+b)*.5,_material(c,metal))
	item.quaternion=Quaternion(Vector3.UP,(b-a).normalized())
	return item

func _root(at:Vector3,yaw:float=0.)->Node3D:
	var root=Node3D.new()
	root.position=at
	root.rotation.y=yaw
	add_child(root)
	return root

func _panel(root:Node3D,at:Vector3,size:Vector2,paint:Material)->MeshInstance3D:
	var board=QuadMesh.new()
	board.size=size
	return _mesh(root,board,at,paint,false)

func _label(root:Node3D,at:Vector3,title:String,px:float,col:String,align=HORIZONTAL_ALIGNMENT_CENTER)->Label3D:
	var l=Label3D.new()
	l.font=Face
	l.font_size=100
	l.pixel_size=px/100.
	l.modulate=Color(col)
	l.text=title
	l.outline_size=0
	l.horizontal_alignment=align
	l.double_sided=false
	l.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	l.render_priority=3
	l.position=at
	l.texture_filter=BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	root.add_child(l)
	return l

func _surface():
	var deck=PlaneMesh.new()
	deck.size=Vector2(15.,20.5)
	court_paint.shader=Rubber
	court_paint.set_shader_parameter("court",Grain)
	court_paint.set_shader_parameter("dimple",Relief)
	court_paint.set_shader_parameter("shade",Shade)
	if OS.has_feature("web"):court_paint.set_shader_parameter("line_coverage",.72)
	court_paint.set_shader_parameter("target_width",preload("res://play/round.gd").TARGET_WIDTH)
	_mesh(self,deck,Vector3.ZERO,court_paint,false)
	# Shallow curbs lead to a darker apron beyond the playing surface.
	for s in [-1,1]:
		_box(self,Vector3(5.85*s,.063,0),Vector3(.18,.14,18.45),"b1b09d")
		_box(self,Vector3(0,.055,9.13*s),Vector3(11.64,.12,.22),"bab6a3")
		_box(self,Vector3(6.44,-.001,s*2),Vector3(1,.016,19),"7e8966")
		_box(self,Vector3(-6.44,-.001,s*2),Vector3(1,.016,19),"767e5d")
	# A grounded contact patch complements the directional shadows at shoe level.
	var am=StandardMaterial3D.new()
	am.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
	am.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
	var fade=Gradient.new()
	fade.offsets=PackedFloat32Array([0.,.43,1.])
	fade.colors=PackedColorArray([Color(0.015,.04,.053,.56),Color(.02,.041,.047,.36),Color(0.,.01,.01,0.)])
	var gradient=GradientTexture2D.new()
	gradient.fill=GradientTexture2D.FILL_RADIAL
	gradient.fill_from=Vector2(.5,.5)
	gradient.fill_to=Vector2(1.,.5)
	gradient.gradient=fade
	am.albedo_texture=gradient
	var quad=PlaneMesh.new()
	quad.size=Vector2(1.,1.)
	for i in 5:shade_nodes.append(_mesh(self,quad,Vector3.ZERO,am,false))

func _net():
	var veil=ShaderMaterial.new()
	veil.shader=Netting
	# Give the tape a centre vertex at the regulation 1.524 m height.
	# A four-corner quad has no interior vertex for the shader to lower.
	var tape:=_panel(self,Vector3(0,1.17,0),Vector2(6.10,.76),veil)
	tape.mesh.subdivide_width=11
	for s in [-1,1]:
		var pole=_root(Vector3(s*3.05,0,0))
		_box(pole,Vector3(.135*s,.076,0),Vector3(.34,.144,.545),"143c42",.5)
		_box(pole,Vector3(.124*s,.154,0),Vector3(.302,.04,.503),"20666b",.3)
		for z in [-.18,.18]:
			_stick(pole,Vector3(.28*s,.064,z),Vector3(.34*s,.064,z),.057,"10292e",.2)
			_stick(pole,Vector3(0,.385,0),Vector3(.205*s,.163,z),.018,"344955")
		_stick(pole,Vector3(0,.146,0),Vector3(0,1.54,0),.036,"2b4c54",.54,20)
		_stick(pole,Vector3(0,1.19,0),Vector3(0,1.568,0),.032,"eae9d7",.33,20)
		_stick(pole,Vector3(0,.139,0),Vector3(0,.626,0),.057,"e67740",.05,20)
		for y in [.558,.592,1.157,1.181]:
			var r=.058 if y<1. else .037
			_stick(pole,Vector3(0,y,0),Vector3(0,y+.018,0),r,"fce5bb")
		_stick(pole,Vector3(0,1.544,0),Vector3(0,1.574,0),.041,"275459",.4)
		for y in [.79,1.516]:
			_stick(pole,Vector3(-.047*s,y,0),Vector3(.073*s,y,0),.014,"e6e8d8")
		_stick(pole,Vector3(0,1.51,0),Vector3(.053*s,.89,.011),.003,"efeddb")

func _gate():
	var meshpaint=ShaderMaterial.new()
	meshpaint.shader=Fence
	for k in [-1,1]:
		for i in 2:
			var deep=i==0
			var span=11.71 if deep else 18.32
			var n=6 if deep else 9
			var rot=(0. if k<0 else PI) if deep else -k*PI/2.
			var root=_root(Vector3(0,0,9.14*k) if deep else Vector3(5.84*k,0,0),rot)
			_panel(root,Vector3(0,1.81,0),Vector2(span,3.39),meshpaint)
			for j in n+1:
				var x=span*(float(j)/n-.5)
				_stick(root,Vector3(x,.08,.008),Vector3(x,3.54,.008),.034,"225149")
				_stick(root,Vector3(x,3.518,.008),Vector3(x,3.566,.008),.042,"356853")
			for h in [.229,1.092,3.489]:
				_stick(root,Vector3(-span*.5,h,0),Vector3(span*.5,h,0),.025,"225149",.28)
			# Low windbreak, with sewn-in contrast headings.
			var curtain=_material("15433f" if deep else "20524b")
			curtain.cull_mode=BaseMaterial3D.CULL_DISABLED
			_panel(root,Vector3(0,.732,.037),Vector2(span,1.12),curtain)
			for y in [.21,1.28]:
				_box(root,Vector3(0,y,.043),Vector3(span,.025,.014),"537567",.0,false)
			for j in n:
				var x=span*((j+.5)/float(n)-.5)
				if j%3==1:
					_label(root,Vector3(x,.774,.057),"R A L L Y",.225,"d3e8c2")
				elif j%3==2:
					_label(root,Vector3(x,.722,.057),"여 울 체 육 공 원",.147,"b7cfc2")

func _bench(at:Vector3,yaw:float):
	var root=_root(at,yaw)
	for x in [-.74,.74]:
		for z in [-.19,.19]:
			_box(root,Vector3(x,.207,z),Vector3(.05,.4,.06),"163638",.59)
		_box(root,Vector3(x,.407,0),Vector3(.06,.04,.49),"173b3a",.54)
		_box(root,Vector3(x,.636,-.21),Vector3(.054,.48,.045),"173b3a",.46).rotation.x=-.15
	for i in 5:_box(root,Vector3(0,.45,(i-2)*.095),Vector3(1.91,.044,.088),"bd7741")
	for i in 3:_box(root,Vector3(0,.598+i*.107,-.217-.016*i),Vector3(1.91,.084,.03),"cd8952").rotation.x=-.15
	# Racket cover and two water bottles on the bench
	_box(root,Vector3(.43,.549,.04),Vector3(.71,.154,.335),"132f3c").rotation.y=-.13
	_box(root,Vector3(.43,.63,.04),Vector3(.706,.016,.295),"477a75").rotation.y=-.13
	for v in [-.33,-.49]:
		_stick(root,Vector3(v,.47,.05),Vector3(v,.715,.05),.041,"cee3e6")
		_stick(root,Vector3(v,.56,.05),Vector3(v,.633,.05),.042,"179390")
		_stick(root,Vector3(v,.717,.05),Vector3(v,.75,.05),.021,"eb8744")

func _club():
	for s in [-1,1]:
		_bench(Vector3(s*4.76,0,-3.42),-.42*s)
		_bench(Vector3(s*4.81,0,4.07),-.5*s)
		for z in [-7.91,7.91]:
			var f=_root(Vector3(5.67*s,0,z),-s*.44)
			_stick(f,Vector3(0,.18,0),Vector3(0,6.25,0),.064,"c3c8c0",.7,24)
			_stick(f,Vector3(0,.12,0),Vector3(0,1.32,0),.097,"255650",.45,24)
			_box(f,Vector3(0,6.19,0),Vector3(1.12,.066,.13),"9eada3",.63)
			for x in [-.29,.29]:
				_box(f,Vector3(x,6.46,.124),Vector3(.512,.37,.131),"53605e",.72).rotation.x=-.51
				_box(f,Vector3(x,6.425,.188),Vector3(.469,.31,.016),"ebecd9",.71).rotation.x=-.51
		var flag=_root(Vector3(s*3.82,2.16,-8.95),0.)
		_box(flag,Vector3.ZERO,Vector3(1.74,1.45,.03),"c45630" if s>0 else "0d5758",0.,false)
		_label(flag,Vector3(0,.268,.021),"Y E O U L",.186,"eaeac6")
		_label(flag,Vector3(0,-.164,.021),"01" if s>0 else "여 울",.452,"fff8df")
		for n in 3:
			_box(flag,Vector3(-.55+n*.119,-.554,.021),Vector3(.032,.132,.011),"f0e2a6",0.,false).rotation.z=-.41
	# A little depth along the sides of the court
	for i in 64:
		var x=rng.randf_range(-5.56,5.56)
		var z=rng.randf_range(-8.9,8.9)
		if absf(x)<3.54 and absf(z)<7.35:continue
		_box(self,Vector3(x,.003,z),Vector3(.023,.002,.058),["d89541","bb7e34","c69942","817b42"][i%4],0.,false).rotation.y=rng.randf_range(-3.,3.)

func _board():
	# Board hangs above the left edge of the doubles lane. One view for
	# players and spectators, and no label between the eye and the cork.
	add_child(scoreboard)
	scoreboard.position=Vector3(-3.946,3.05,-2.89)
	scoreboard.rotation.y=.55
	_box(scoreboard,Vector3.ZERO,Vector3(2.82,1.18,.132),"07212a",.22)
	_box(scoreboard,Vector3(0,0,.075),Vector3(2.722,1.08,.024),"081e25",.02)
	_box(scoreboard,Vector3(0,.566,.073),Vector3(2.816,.041,.027),"dfec9e")
	for s in [-1,1]:
		_stick(scoreboard,Vector3(1.03*s,-.555,-.092),Vector3(1.03*s,-2.98,-.092),.03,"1e3937")
		_box(scoreboard,Vector3(1.03*s,-2.949,-.092),Vector3(.32,.06,.34),"173634")
	our_score=_label(scoreboard,Vector3(-.882,.128,.098),"00",.52,"e5ff8d")
	their_score=_label(scoreboard,Vector3(.882,.128,.098),"00",.52,"ffaf80")
	discipline=_label(scoreboard,Vector3(0,.14,.098),"단식",.217,"f2f9ed")
	status=_label(scoreboard,Vector3(0,-.306,.098),"서비스 준비",.215,"e2eee5")
	_box(scoreboard,Vector3(0,-.104,.094),Vector3(2.354,.011,.003),"5a8873",0.,false)

func set_quality(on:bool):
	heavy=on
	sun.shadow_enabled=on
	get_viewport().msaa_3d=Viewport.MSAA_2X if on else Viewport.MSAA_DISABLED

func refresh(frame:Dictionary,detail:String,mode:String):
	if scoreboard.visible:
		our_score.text="%02d"%frame.score[0]
		their_score.text="%02d"%frame.score[1]
		discipline.text=mode
		status.text=detail
	if _size!=frame.size:
		_size=frame.size
		court_paint.set_shader_parameter("doubles",_size==2)
	if _target!=frame.eye.target:
		_target=frame.eye.target
		court_paint.set_shader_parameter("target_side",float(_target))
	for i in 4:
		var shadow=shade_nodes[i]
		shadow.visible=i<frame.players.size()
		if not shadow.visible: continue
		var p:Dictionary=frame.players[i]
		shadow.position=Vector3(p.x,.003,-p.z)
		shadow.scale=Vector3(.864-p.y*.166,1.,.525-p.y*.13)
		shadow.transparency=clampf(.122+p.y*.77,0.,.85)
	var cork=shade_nodes[4]
	var pos:Vector3=frame.ball.p
	cork.position=Vector3(pos.x,.005,-pos.z)
	var radius=clampf(.087+.089*pos.y,.093,.368)
	cork.scale=Vector3(radius,1.,radius*.87)
	cork.transparency=clampf(.218+.218*pos.y,0.,.9)
