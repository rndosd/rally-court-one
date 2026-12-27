extends SceneTree
## Synthetic dispatch only. Replay a short reversal during a 120 Hz manual return.
## godot --headless --path pc -s ../tests/steering.gd -- --trial
const App=preload("res://main.gd")
const Pad=preload("res://web/handset.gd")
const Controls=preload("res://web/controls.gd")
var app:App
var pad:=Pad.new()
var failed:=0

# Capture the same method the web shell uses, without emulating the HUD.
class PhonePanel:
	var arrow:=-1
	var call:=""
	func courtPanel(_page,_points,_level,_direct,_buttons,_active,_grip,_jump,way,_feet,_dx,_dy,prompt,_clear_cork):
		arrow=way
		call=prompt

var panel:=PhonePanel.new()

func prompt()->int:
	app._browser=panel
	pad.sync(app)
	app._browser=null
	check(app.hud.step_way==panel.arrow,"different directions near cork and stick")
	check(app.hud.booked==(panel.call=="예약"),"queued tap and button disagree")
	return panel.arrow

func _initialize():call_deferred("run")

func check(ok:bool,message:String):
	if ok:return
	failed+=1
	printerr("FAIL ",message)

func mouse_echo():
	# A real Chromium stick move of (-31.11,31.11) CSS pixels also arrived
	# at the game as this mouse motion. No right thumb drag took place.
	var echo:=InputEventMouseMotion.new()
	echo.device=32
	echo.screen_relative=Vector2(-34.08531,34.1)
	app._input(echo)

func return_path(ticks:int,duplicates:=false)->PackedVector2Array:
	app.start(0,637)
	var p=app.game.players[0]
	var touch=app._touch
	var path:=PackedVector2Array()
	pad._event(["down",12,687.,314.,-1])
	pad._event(["up",12,687.,314.,-1,35.])
	check(not app.game.service_pending and not app.game.automatic,"manual serve")
	for n in range(0,540,ticks):
		# All events in this interval have already arrived before the draw.
		for i in range(n,n+ticks):
			var stamp:=roundi((i+.25)*1000000./120.)
			match i:
				285:touch.move_stick(1,"start",Vector2(-.72,-.695),stamp)
				312:
					pad._event(["down",2,650.,321.,-1])
					if duplicates:
						mouse_echo()
						check(app.game.held and app.game.pull==Vector2.ZERO,"stick steered a held grip")
					pad._event(["up",2,650.,321.,-1,38.])
					if duplicates:
						mouse_echo()
						check(app.game.held and app.game.pull==Vector2.ZERO,"stick steered a queued tap")
				317:touch.move_stick(1,"steer",Vector2(.72,.695),stamp)
				322:touch.move_stick(1,"steer",Vector2(-.72,-.695),stamp)
				345:touch.move_stick(1,"stop",Vector2.ZERO,stamp)
		touch._frame_end=roundi((n+ticks)*1000000./120.)
		for i in range(n,n+ticks):
			app._carry=(n+ticks-i-1)/120.
			app._step()
			path.append(p.spot())
			var f:=app.frame
			if i>300 and f.last and f.last.at==f.clock and f.last.player==0:
				check(f.last.side==-1 and f.last.kind=="drive" and f.eye.note=="블록","same backhand block")
				return path
			if f.phase in ["point","end"]:break
		if app.frame.phase in ["point","end"]:break
	check(false,"missed return at %d ticks per draw"%ticks)
	return path

func owners():
	var right:=InputEventMouseButton.new()
	right.button_index=MOUSE_BUTTON_RIGHT
	var key:=InputEventKey.new()
	key.physical_keycode=KEY_G
	app.start(0,637)
	pad._event(["down",2,650.,321.,-1])
	pad._event(["move",2,685.,297.,-1])
	var aimed:Vector2=app.game.pull
	check(aimed.x>.5 and aimed.y>.3,"intentional diagonal aim")
	mouse_echo()
	app._input(right)
	app._input(key)
	check(app.game.held and app.game.pull==aimed,"grip must own its aim and release")
	pad._event(["up",2,685.,297.,-1,212.])
	check(not app.game.held and app.game.gesture==aimed,"only the right thumb aimed")
	app.start(0,637)
	right.pressed=true
	app._input(right)
	mouse_echo()
	right.pressed=false
	app._input(right)
	check(not app.game.held and app.game.gesture.x<-.25 and app.game.gesture.y<-.3,"mouse still owns a mouse serve")

# Run the normal live frame loop, including desktop input polling. Studio
# mode skips that poll and can hide a reset of the touch player's stride.
func held_stick(ticks:int):
	app.settings.level=12
	app.start(0,637)
	pad.footwork(app.frame,false)
	pad._event(["down",2,669.,316.,-1])
	pad._event(["up",2,669.,316.,-1,34.])
	var moving:=false
	var struck:=false
	var stopped:=false
	var tapped:=false
	var reserved:=false
	prompt()
	check(app.hud.step_way<0 and not app.hud.booked,"previous cue leaked into serve")
	for i in range(0,640,ticks):
		app._process(app.game.STEP*ticks)
		var f=app.frame
		var arrow:=prompt()
		if f.last and f.last.player==0 and f.last.kind!="serve":
			struck=f.eye.note=="블록" and app.game.leg.path.result=="in"
			check(arrow<0 and not app.hud.booked,"stale guide after contact")
			break
		if f.phase!="play" or f.receiver!=0 or not f.cue:continue
		if app.hud.booked:reserved=true
		if not moving and arrow>=0:
			var angle:=arrow*PI/4.
			pad._event(["start",1,sin(angle),cos(angle)])
			moving=true
		var p=app.game.players[0]
		if moving and f.cue.press<.55 and Vector2(p.vx,p.vz).length()<.25:
			stopped=true
		if not tapped and f.cue.press<=App.Round.TAP_SIGNAL:
			check(panel.call=="지금 탭","missing tap cue before contact")
			var grip:int=f.cue.side
			pad._event(["down",2,669.,316.,grip])
			pad._event(["up",2,669.,316.,grip,38.])
			tapped=true
	check(moving and stopped and struck and reserved and app._touch.mover==1,
		"held stick overshot the marked stance at %d ticks per draw"%ticks)
	pad._event(["stop",1,0.,0.])

func run():
	app=App.new()
	root.add_child(app)
	app.set_process(false)
	app.set_process_input(false)
	app._touch=Controls.new()
	app.hud.touch=true
	app.hud.touch_assist=true
	app.hud.direct_move=true
	app.settings.level=46
	pad._target=weakref(app)
	var reference:=return_path(1)
	check(reference==return_path(1,true),"duplicate mouse input changed the return")
	owners()
	for n in [2,4,8,12,14]:
		check(reference==return_path(n),"position drift at %d ticks per draw"%n)
	for n in [2,8,14]:held_stick(n)
	app.start(0,637)
	var touch=app._touch
	pad._event(["start",1,-1.,0.,4.])
	pad._event(["steer",3,1.,0.,3.])
	check(touch._steering.size()==1 and touch.stick==Vector2.LEFT,"owner and timestamp")
	pad._event(["stop",1,0.,0.,2.])
	check(touch._steer_tick(.006,app.game.STEP)==Vector2.ZERO,"no added frame on release")
	pad._event(["start",2,1.,0.,1.])
	pad._event(["hidden"])
	check(app.state=="pause" and touch.mover<0 and touch._steering.is_empty(),"hidden tab clears queue")
	print("Manual return ticks=",reference.size()," group sizes 1,2,4,8,12,14 failures=",failed)
	app.free()
	quit(1 if failed else 0)
