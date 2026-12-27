extends SceneTree
## Exercise previously intersecting parts on real rallies at 120 Hz.
## Test both edge directions on the deformed surfaces, including grip morphs.
## This catches crossings, not coplanar contact or full containment.
const Game=preload("res://play/game.gd")
const Round=preload("res://play/round.gd")
const Pilot=preload("res://play/pilot.gd")
const Runner=preload("res://athlete/runner.gd")

# CPU match index -> [tick, player, first surface, second surface].
# Include a ready position, serve, high backhand, scissor step and recovery.
const FIXTURES={
	0:[[1422,1,"racket","free"],[4308,1,"forearm","body"],
		[4435,1,"hand","body"],[4435,1,"racket","body"]],
	1:[[5363,2,"shorts_l","shorts_r"]],
	2:[[3536,1,"free_arm","body"]],
	5:[[837,3,"free","body"]],
	8:[[3847,1,"racket","shorts_r"]],
	10:[[2070,1,"free","shorts_l"],[2070,1,"free","leg_l"]]}
const LOW_BACKHAND=[[1570,2,"racket","leg_l"],[1570,2,"strings","leg_l"]]
const BONES={
	"free_arm":[3],"free":[4,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27],
	"forearm":[8,61],"hand":[44,45],"leg_l":[5,6,57,59],
	"shorts_l":[34,35,36],"shorts_r":[37,38,39],"body":[28,29,30,31,32,33,40,56],
	"racket":[42],"strings":[43]}
var checks:=0
var failures:=0

func _initialize():
	call_deferred("run")

func check(ok:bool,what:String):
	if ok:return
	failures+=1
	printerr("FAIL ",what)

func surfaces(actor:Runner,needed:Array)->Dictionary:
	var sk:=actor.skeleton
	var transforms:Array[Transform3D]=[]
	for i in Runner.BIND.get_bind_count():
		transforms.append(sk.get_bone_pose(i)*Runner.BIND.get_bind_pose(i))
	var groups:={}
	for key in needed:groups[key]=PackedVector3Array()
	var labels:={}
	for key in BONES:
		for bone in BONES[key]:labels[bone]=key
	for mesh in [Runner.KIT,Runner.JERSEY,Runner.HAND,Runner.STRINGS]:
		var a=mesh.surface_get_arrays(0)
		var p:PackedVector3Array=a[Mesh.ARRAY_VERTEX]
		var bones:PackedInt32Array=a[Mesh.ARRAY_BONES]
		var weights:PackedFloat32Array=a[Mesh.ARRAY_WEIGHTS]
		var indices:PackedInt32Array=a[Mesh.ARRAY_INDEX]
		var shapes=mesh.surface_get_blend_shape_arrays(0)
		var tags:=PackedStringArray()
		for i in p.size():
			var main:=i*4
			for j in range(main+1,main+4):
				if weights[j]>weights[main]:main=j
			tags.append(labels.get(bones[main],""))
		# Assign a face to the majority region of its three vertices.
		var cache:={}
		for i in range(0,indices.size(),3):
			var a0:=tags[indices[i]]
			var b:=tags[indices[i+1]]
			var region:=b if b==tags[indices[i+2]] else a0
			if not groups.has(region):continue
			for j in range(i,i+3):
				var k:=indices[j]
				if not cache.has(k):
					var local:=p[k]
					for m in shapes.size():
						local+=(shapes[m][Mesh.ARRAY_VERTEX][k]-p[k])*actor.hand.get_blend_shape_value(m)
					var world:=Vector3.ZERO
					for n in range(4*k,4*k+4):
						world+=(transforms[bones[n]]*local)*weights[n]
					# TriangleMesh uses an absolute intersection tolerance.
					# Millimetres retain short edges at the rim and fingertips.
					cache[k]=world*1000.
				groups[region].append(cache[k])
	return groups

func crosses(faces:PackedVector3Array,edges:PackedVector3Array)->bool:
	var tree:=TriangleMesh.new()
	if faces.is_empty() or edges.is_empty() or not tree.create_from_faces(faces):return true
	for i in range(0,edges.size(),3):
		for j in 3:
			if not tree.intersect_segment(edges[i+j],edges[i+(j+1)%3]).is_empty():return true
	return false

func inspect(game,frames:Array,pilot=null):
	var last:int=frames.back()[0]
	for tick in range(last+1):
		if game.is_over():break
		if pilot:pilot.tick(game)
		game.tick()
		for event in frames:
			if tick!=event[0]:continue
			var f=game.frame()
			var p=f.players[event[1]]
			if pilot:
				check(p.act and p.act.get("style")=="lift" and p.act.side<0 and
					roundi((p.act.at-f.clock)*120)==3,"low backhand fixture")
			var actor:=Runner.new(p.id,p.team)
			root.add_child(actor)
			actor.render(p,f)
			var parts:=surfaces(actor,event.slice(2))
			actor.free()
			var a:PackedVector3Array=parts[event[2]]
			var b:PackedVector3Array=parts[event[3]]
			check(not crosses(a,b) and not crosses(b,a),"crossing "+str(event))
			checks+=1

func run():
	var expected:=LOW_BACKHAND.size()
	for i in FIXTURES:
		expected+=FIXTURES[i].size()
		inspect(Game.new({"mode":"cpu","size":1+i%2,"seed":8367+i,
			"difficulty":i%3,"limit":3}),FIXTURES[i])
	var match_seed:=83257
	var g=Round.new({"size":2,"seed":match_seed,"level":52,"auto":false,"points":7})
	g.live_match=true
	g.reading=true
	inspect(g,LOW_BACKHAND,Pilot.new(3,match_seed))
	check(checks==expected,"missing contact poses")
	print("Mesh clearance ",checks," pairs, ",failures," failures")
	quit(1 if failures else 0)
