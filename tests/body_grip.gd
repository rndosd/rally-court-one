extends SceneTree
## godot --headless --path pc -s ../tests/body_grip.gd
## Fix a real incoming trajectory and move the receiver relative to its
## displayed target. Timing still changes the true collision sample.
const Round=preload("res://play/round.gd")
const Controls=preload("res://web/controls.gd")
var game:Round
var frame:Dictionary
var state="live"
var hud={"vertical_edge":0.,"edge":0.,"touch_assist":true}
var controls=Controls.new()
var checks:=0
var failures:=0

func check(ok:bool,label:String):
	checks+=1
	if ok:return
	if failures<15:printerr("GRIP FAIL ",label)
	failures+=1

func feed(high:bool,level:int,auto_step:bool,x:=.0)->Round:
	var g:=Round.new({"seed":637,"level":level,"auto":auto_step})
	g.live_match=true
	g.reading=true
	g.service_pending=false
	g.players[0].x=x
	g.players[0].z=-3.45
	g.players[0].feet.reset(g.players[0].spot())
	g._send(g.players[1],{"kind":"swing","style":"clear" if high else "drive",
		"tip":Vector3(-1.45,2.13 if high else 1.19,3.6),"side":1,"aimX":.31,
		"quality":.94,"base":1.,"power":.89,"error":.0,"over":high})
	return g

func attempt(high:bool,level:int,dx:float,late:float,grip:int,auto_step:bool)->Dictionary:
	var g=feed(high,level,auto_step)
	var cue=g.frame().cue
	var p=g.players[0]
	check((cue.height>=1.66)==high,"fixture height "+str(cue.height))
	p.x=cue.x-dx
	p.z=cue.z-.704
	p.feet.reset(p.spot())
	p.plan.side=1 if dx>=0 else -1
	g.clock=cue.press+late-Round.STEP
	g.leg.age=g.clock*g.leg.rate
	g.press(grip)
	var shown=g.frame().cue
	var both=absf(dx)<=(.364 if high else .273)
	check(shown.both==both,"cue "+str(dx))
	g.release(grip)
	g.tick()
	var a=p.act
	if not both and dx*grip<0:
		check(a.get("kind","")=="miss" and g._last_error=="side","wrong wide grip")
	else:
		var name=str([high,level,dx,late,grip,auto_step])
		check(a.get("waiting",false),"not swinging "+name+" "+g._last_error)
		check(a.get("side",0)==grip and not a.get("wrong",true) and not a.get("soft",true),"unfair "+name)
		if both and a.get("waiting",false):
			var leg_id=g.leg_id
			for i in 32:
				g.tick()
				if g.leg_id!=leg_id:break
			check(g.striker==0 and g.leg_id!=leg_id,"no actual return "+name)
	return a

func finger(pos:Vector2,down:bool):
	var e=InputEventScreenTouch.new()
	e.pressed=down
	e.position=pos
	controls.handle(self,e)

func crossing(assist:bool,drag_x:float):
	controls.clear()
	var target=feed(false,46,true).frame().cue.x
	game=feed(false,46,true,target+.12)
	hud.touch_assist=assist
	frame=game.frame()
	check(frame.cue.both and frame.cue.side==-1,"backhand at tap")
	var pos=Vector2(450,780)
	finger(pos,true)
	var drag=InputEventScreenDrag.new()
	drag.position=pos+Vector2(drag_x,0)
	controls.handle(self,drag)
	check(game.side==-1 and controls.active_side==-1,"drag switched grip")
	if assist:finger(drag.position,false)
	var crossed=false
	for i in 400:
		if not frame.cue:break
		if frame.cue.side==1 and not frame.cue.both:crossed=true
		if not assist and frame.cue.press<=.01:finger(drag.position,false)
		controls.step(self)
		game.tick()
		frame=game.frame()
		if game.players[0].act:break
	var a=game.players[0].act
	print("crossed=",crossed," assisted=",assist," drag=",drag_x," side=",a.get("side",0)," result=",a.get("kind","")," why=",game._last_error)
	check(crossed,"automatic footwork crossed chest")
	if assist:
		check(a.get("waiting",false) and a.side==1 and not a.wrong,"automatic grip missed new side")
		check(game.gesture.x*drag_x>0 and game.held_seconds==0.,"drag and charge retained")
	else:
		check(game.side==-1 and game._last_error=="side","manual selection changed")

func _initialize():
	for high in [false,true]:
		var limit=.364 if high else .273
		for level in [12,46,85]:
			for auto_step in [true,false]:
				for sign_x in [-1.,1.]:
					for late in [-.04,0.,.04]:
						for dx in [0.,limit-.001,limit]:
							var fore=attempt(high,level,sign_x*dx,late,1,auto_step)
							var back=attempt(high,level,sign_x*dx,late,-1,auto_step)
							check(fore.get("quality",-1.)==back.get("quality",-2.),"unequal quality")
					attempt(high,level,sign_x*(limit+.001),0.,-int(sign_x),auto_step)
					attempt(high,level,sign_x*.57,0.,-int(sign_x),auto_step)
	for assist in [true,false]:
		for drag_x in [-300.,600.]:crossing(assist,drag_x)
	print("body grip checks=",checks," failures=",failures)
	quit(1 if failures else 0)
