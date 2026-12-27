extends "gear_stroke.gd"
## Exercise the actual queued touch with fixed overhand and underhand feeds.
## Both grips are legal near the body. Do not force a mark to hit the bed.
const Controls=preload("res://web/controls.gd")
const Handset=preload("res://web/handset.gd")
var game:Round
var frame:Dictionary
var state:="live"
var hud={"vertical_edge":0.,"edge":0.,"touch_assist":true,"portrait":false}
var _touch=Controls.new()
var _browser=null
var pad=Handset.new()
var trial:=0

func exercise(high:bool,dx:float,side:int,hold:int,course:Vector2):
	trial+=1
	_touch.clear()
	# Same feed as body_grip.gd. Only the receiver's initial stance differs.
	game=Round.new({"seed":637,"level":46,"auto":false})
	game.live_match=true
	game.reading=true
	game.service_pending=false
	var p=game.players[0]
	p.x=0.
	p.z=-3.45
	p.feet.reset(p.spot())
	game._send(game.players[1],{"kind":"swing","style":"clear" if high else "drive",
		"tip":Vector3(-1.45,2.13 if high else 1.19,3.6),"side":1,"aimX":.31,
		"quality":.94,"base":1.,"power":.89,"error":.0,"over":high})
	var cue=game.frame().cue
	p.x=cue.x-dx
	p.z=cue.z-.704
	p.feet.reset(p.spot())
	p.plan.side=1 if dx>=0 else -1
	var stroke:=Stroke.new()
	var lens:=View.new()
	var contact:=contacts
	var down:=-1
	prior={}
	frame=game.frame()
	for n in 400:
		sample=Vector2i(trial,n)
		if down<0 and frame.cue and frame.cue.press<=.45:
			down=n
			pad._event(["down",2,700.,300.,side])
			pad._event(["move",2,700.+course.x,300.+course.y,side])
		if down>=0 and n-down==hold:
			pad._event(["up",2,700.+course.x,300.+course.y,side])
		_touch.step(self)
		game.tick()
		frame=game.frame()
		lens.update(frame,Round.STEP)
		stroke.update(frame,lens,Round.STEP)
		stroke.apply(racket)
		inspect(frame,lens,stroke)
		if contacts>contact and frame.clock-frame.last.at>.40:break
		if frame.phase in ["point","end"]:break
	if contacts!=contact+1:
		failures+=1
		if failures<10:printerr("FAIL missed touch ",trial," ",[high,dx,side,hold,course]," ",game.note)

func run():
	pad._target=weakref(self)
	root.add_child(racket)
	feathers=Shuttle.KIT.get_item_mesh(Shuttle.KIT.find_item_by_name("quill")).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var deep:bool="--deep" in OS.get_cmdline_user_args()
	for high in [false,true]:
		for side in [-1,1]:
			for dx in ([.0,side*.58,-side*.17] if deep else [.0]):
				for hold in ([0,13,28,44] if deep else [2,34]):
					for y in [-48.,.0,48.]:
						for x in ([-48.,.0,48.] if deep else [.0]):
							exercise(high,dx,side,hold,Vector2(x,y))
	print("Touch strokes ",trial," cases, ",frames," ticks, ",contacts," contacts, ",failures," failures ",styles)
	for key in worst:worst[key]=snappedf(worst[key],.0001)
	print("Max ",worst)
	quit(0 if failures==0 else 1)
