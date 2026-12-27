extends SceneTree
## Render the three athletes in the actual court lighting, at 1.636 m eye height.
## godot --path pc --resolution 1280x720 --fixed-fps 60 --audio-driver Dummy -s ../tools/athlete_stills.gd -- /absolute/output
const Runner=preload("res://athlete/runner.gd")
const Venue=preload("res://park/venue.gd")
const Game=preload("res://play/game.gd")
const Round=preload("res://play/round.gd")
const Shuttle=preload("res://gear/shuttle.gd")
var venue
var camera:=Camera3D.new()
var output:String
var samples:={}
var players:=[]
var shuttle:=Shuttle.new()

func _init():
	run.call_deferred()

func view(frame:Dictionary,tag:String,id:int,offset:Vector3,fov:float=44.0):
	venue.refresh(frame,"랠리","복식")
	for p in frame.players:
		players[p.id].visible=id==p.id or (id<0 and p.id!=0)
		if players[p.id].visible:players[p.id].render(p,frame)
	if id<0:
		camera.position=Vector3(frame.players[0].x,1.636,-frame.players[0].z)
		camera.look_at(Vector3(0,1.14,-2.9))
	else:
		var player=players[id]
		var at:Vector3=player.position
		var height:=0.85+float(frame.players[id].y)*0.77 if tag.begins_with("save") else 1.07+float(frame.players[id].y)*0.81
		# Stay clear of the white tape on close-ups by moving to the side.
		if at.z+offset.z>-0.12 and frame.players[id].team==1 and offset.z>0:
			var z:=maxf(0.16,-at.z-0.31)
			offset=Vector3(-sqrt(maxf(0.0,offset.z*offset.z-z*z)),1.29,z)
		camera.position=at+offset
		camera.look_at(at+Vector3(0,height,0))
	camera.fov=fov
	var p:Vector3=frame.ball.p
	shuttle.position=Vector3(p.x,p.y,-p.z)
	var n:Vector3=frame.ball.n
	shuttle.quaternion=Quaternion(Vector3.UP,Vector3(n.x,n.y,-n.z).normalized())
	shuttle.visible=frame.phase=="play" or frame.serverId==id
	await process_frame
	await RenderingServer.frame_post_draw
	var path:=output.path_join(tag+".jpg")
	var ok:=root.get_texture().get_image().save_jpg(path,0.97)
	if ok!=OK:quit(1)

func run():
	output=OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(output)
	venue=Venue.new()
	root.add_child(venue)
	root.add_child(camera)
	camera.current=true
	root.add_child(shuttle)
	shuttle.set_contrast(false)
	for i in 4:
		var actor:=Runner.new(i,int(i>1))
		players.append(actor)
		root.add_child(actor)
	var game:=Round.new({"size":2,"seed":8368})
	var start:=game.frame()
	await view(start,"opening",-1,Vector3.ZERO,68)
	for i in [1,2,3]:
		await view(start,"shirt"+str(i),i,Vector3(0,1.57,2.27 if i>1 else -2.27),47)
		await view(start,"rear"+str(i),i,Vector3(0,1.52,-2.27 if i>1 else 2.27),47)
	var feed:=Round.new({"practice":true,"seed":626})
	var coach:=Runner.new(1,1)
	root.add_child(coach)
	var mate=players[1]
	mate.visible=false
	players[1]=coach
	for i in 340:
		feed.tick()
		var f:=feed.frame()
		var t:=roundi((f.serveTime-f.clock)*120.)
		if t in [123,103,88,60,26,8,0,-17] and not samples.has("coach"+str(t)):
			await view(f,"coach"+str(t),1,Vector3(0,1.43,2.30),51)
			samples["coach"+str(t)]=true
			if t==-17:break
	samples.clear()
	players[1]=mate
	coach.free()
	for n in 8:
		var scene:=Game.new({"mode":"cpu","size":2,"seed":8368+n,"difficulty":n%3,"limit":4})
		var seq:=[]
		var follow:=[]
		for tick in 13000:
			if scene.is_over():break
			var clock:=scene.clock
			scene.tick()
			if clock==scene.clock:continue
			var f:=scene.frame()
			seq.append(f)
			if seq.size()>31:seq.pop_front()
			for item in follow.duplicate():
				var delta:int=roundi((f.clock-item.clock)*120.0)
				if delta in [7,16,28,46]:
					samples[item.tag+"-post"+str(delta)]=[f,item.id]
				if delta>=46:follow.erase(item)
			if f.last and f.last.at==f.clock:
				var k:int=f.last.player
				var p=f.players[k]
				if p.team!=1:continue
				var tag:String=f.last.kind
				if tag=="smash":tag+=("air" if p.y>0.4 else "low")+("R" if p.act.side>0 else "L")
				if tag=="lift":tag+=("R" if p.act.side>0 else "L")
				if samples.has(tag):continue
				samples[tag]=[f,k]
				if tag in ["smashairR","liftL","liftR","save","serve"]:
					for j in [27,18,10,6,3]:
						if seq.size()>j:samples[tag+"-pre"+str(j)]=[seq[-1-j],k]
					follow.append({"clock":f.clock,"tag":tag,"id":k})
		if samples.has("smashairR") and samples.has("liftL") and samples.has("save") and samples.has("serve"):break
	for tag in samples:
		var p=samples[tag]
		await view(p[0],tag,p[1],Vector3(0,1.56,2.47),59)
		if "-" not in tag:
			await view(p[0],tag+"-court",-1,Vector3.ZERO,68)
			await view(p[0],tag+"-side",p[1],Vector3(-2.83,1.46,0.62),62)
	print("Captured ",samples.size()," sample poses")
	quit()
