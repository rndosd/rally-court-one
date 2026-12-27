extends SceneTree
## godot --headless --path pc -s ../tests/match_points.gd
const Round = preload("res://play/round.gd")
var checks := 0
var failures := 0

class Court extends "res://main.gd":
	func _read(): pass
	func _save(): pass

func check(ok:bool, detail:String):
	checks+=1
	if not ok:
		failures+=1
		printerr("POINTS FAIL · ",detail)

func options():
	for size in [1,2]:
		for n in [1,3,5,7,11,15,21,99]:
			var g=Round.new({"points":n,"size":size})
			check(g.limit==n and g.frame().eye.points==n and g.size==size,"target "+str(n))
		for invalid in [null,false,true,-1,0,100,1.5,"5","abc",[],{}]:
			var g=Round.new({"points":invalid,"size":size,"limit":1})
			check(g.limit==7 and g.frame().eye.points==7,"invalid "+str(invalid))
	check(Round.new().limit==7 and Round.new({"limit":1}).limit==1,"default and legacy")
	for warmup in [true,false]:
		var g=Round.new({"practice":true,"warmup":warmup,"points":1})
		for i in range(120*90):
			if g.is_over():break
			g.tick()
		var count=3 if warmup else 10
		check(g.is_over() and g.tries==count and g.frame().eye.points==count,"fixed drills "+str(count))

# Set only the prior score and service. A real CPU serve lands untouched.
func next_point(target:int,home:int,away:int,ends:bool):
	var g=Round.new({"points":target,"seed":637})
	g.live_match=true
	g.reading=true
	g.score[0]=home
	g.score[1]=away
	g.server=1
	g._prepare(false)
	for i in range(120*10):
		g.tick()
		if g.phase in ["point","end"]:break
	var label=str(target)+" at "+str(g.score)
	check(g.score==[home,away+1] and g.server==1,"rally "+label)
	check(g.is_over()==ends and g.winner()==(1 if ends else -1),"winner "+label)
	if ends:
		for i in 240:g.tick()
		check(g.score==[home,away+1] and g.is_over(),"final score stable "+label)

func mouse(app:Court,down:bool):
	var event=InputEventMouseButton.new()
	event.button_index=MOUSE_BUTTON_LEFT
	event.pressed=down
	app._input(event)

func key(app:Court,code:int):
	var event=InputEventKey.new()
	event.keycode=code
	event.unicode=code
	event.pressed=true
	app._input(event)

func enter_points(app:Court,n:int):
	app.do("points")
	for digit in str(n):key(app,digit.unicode_at(0))
	key(app,KEY_ENTER)
	check(not app.hud.editing and app.hud.points==n,"keyboard target "+str(n))

func play(app:Court,mode:int,target:int):
	enter_points(app,target)
	app.do("quick"+str(mode))
	var g=app.game
	check(g.live_match and g.service_pending and g.size==mode+1 and g.limit==target,"live start")
	if g.limit!=target:return
	var count=0
	var pilot=preload("res://play/pilot.gd").new(1,637)
	var switches=0
	var prev_server=0
	# Allow the full nine rallies in a 5–4 finish, including changes of serve.
	for i in range(120*maxi(120,22*(2*target-1))):
		if g.is_over():break
		if count>0:pilot.tick(g)
		elif g.service_pending:
			mouse(app,true)
			mouse(app,false)
			check(not g.service_pending,"mouse serves")
		var before=g.phase
		var score=g.score.duplicate()
		app._step()
		if before=="point" and g.phase=="serve":
			check(g.players[g.server_id].team==g.server and g.service_pending==(g.server_id==0),"service owner")
		if g.phase!=before and g.phase in ["point","end"]:
			var won=g.dead.winner
			count+=1
			if won!=prev_server:switches+=1
			prev_server=won
			score[won]+=1
			check(g.score==score and g.server==won,"one point and service to winner")
			check(g.is_over()==(g.score[won]==target),"race to "+str(target))
		elif g.score!=score:check(false,"unexpected score outside rally end")
	print("match size=",g.size," target=",target," score=",g.score," changes=",switches)
	check(g.is_over() and count==g.score[0]+g.score[1] and switches>=(1 if target==1 else 2),"match complete")
	if not g.is_over():return
	app.display()
	app._finish()
	check(app.state=="score" and app.hud.frame.winner==g.dead.winner and app.hud.frame.eye.points==target,"result")
	key(app,KEY_ENTER)
	check(app.state=="live" and app.game!=g and app.game.score==[0,0] and app.game.winner()==-1
		and app.game.limit==target and app.game.size==mode+1 and app.game.service_pending,"restart")
	key(app,KEY_ESCAPE)
	check(app.state=="pause","pause on Escape")
	app.do("home")
	check(app.state=="home","back to title")


func pace_select(app):
	check(Round.pace_index(29)==0 and Round.pace_index(30)==1,"entry boundary")
	check(Round.pace_index(76)==1 and Round.pace_index(77)==2,"hard boundary")
	var points=app.hud.points
	for i in 3:
		app.do("pace"+str(i))
		check(app.settings.level==Round.PACE_LEVELS[i],"direct pace selection")
		key(app,KEY_N)
		check(app.settings.level==Round.PACE_LEVELS[(i+1)%3],"pace cycle")
	check(app.hud.points==points,"pace changed target")
	app.do("pace0")
	app.start(0,637)
	check(app.game.level==12 and app.game.difficulty==1,"beginner start")
	app.do("pace2")
	check(app.settings.level==12,"in-play shortcut")
	app.do("pause")
	app.do("settings")
	app.do("pace2")
	check(app.settings.level==85 and app.game.level==12,"next game only")
	app.do("less")
	check(app.settings.level==80 and app.game.level==12,"fine adjustment")
	app.do("back")
	app.do("restart")
	check(app.game.level==80 and app.game.difficulty==2,"apply on restart")
	app.do("pause")
	app.do("home")
	app.do("pace1")
	check(app.settings.level==46 and app.hud.points==points,"return to default")

func _initialize():call_deferred("run")

func run():
	options()
	for n in [1,5,15,99]:next_point(n,n-1,n-1,true)
	next_point(21,19,20,true)
	for n in range(20,30):
		next_point(21,n,n,n==29)
		if n<29:
			next_point(21,n+1,n,false)
			next_point(21,n,n+1,true)
	var app=Court.new()
	root.add_child(app)
	app.set_process(false)
	app.set_process_input(false)
	app._dummy=true
	app.ears.set_capture(true)
	pace_select(app)
	for n in [15,21,99]:enter_points(app,n)
	play(app,0,1)
	play(app,0,5)
	play(app,1,5)
	app.free()
	await process_frame
	print("match points checks=",checks," failures=",failures)
	quit(1 if failures else 0)
