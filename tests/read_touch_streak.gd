extends "read_repeat.gd"
## godot --headless --path pc -s ../tests/read_touch_streak.gd -- --studio
## Native Handset bridge events. Automatic feet, manual release and grip.
## One uninterrupted singles rally, using the same comparison as the mouse.
const Controls=preload("res://web/controls.gd")
const Handset=preload("res://web/handset.gd")
const STROKES=[
	# down, up, grip, final horizontal and vertical drag, impact
	[437,469,-1.0,65,-31,481],
	[569,601,1.0,67,-72,613],
	[757,774,-1.0,101,-35,783],
	[1017,1049,1.0,-71,-47,1061],
	[1250,1282,-1.0,-97,-63,1294],
	[1583,1615,1.0,-100,-49,1627],
	[1932,1963,1,-101,20,1975],
]
const SERVE=Vector2(703,318)
const SCALE=Vector2(3.1,2.2)*.72
var phone=Handset.new()

func record():
	trace.append([63,["down",4,SERVE.x,SERVE.y,-1]])
	trace.append([110,["up",4,SERVE.x,SERVE.y,-1,47000./HZ]])
	for row in STROKES:
		var grip=row[2]
		var start=Vector2(654 if grip<0 else 751,318)
		var shown=start+Vector2(119,-51)/SCALE
		var final=start+Vector2(row[3],row[4])/SCALE
		downs.append(row[0])
		hits.append(row[5])
		trace.append([row[0],["down",4,start.x,start.y,grip]])
		trace.append([row[0],["move",4,shown.x,shown.y,grip]])
		trace.append([row[1],["up",4,final.x,final.y,grip,(row[1]-row[0])*1000./HZ]])

func send(cmd:Array):
	phone._event(cmd[1])

func committed(index:int)->bool:
	return index in [3,5]

func scan(off:int)->Dictionary:
	if not app._touch:
		app._touch=Controls.new()
		app.hud.touch=true
		app.hud.direct_move=false
		app.hud.touch_assist=false
		phone._target=weakref(app)
	app._touch.clear()
	var data=super(off)
	if off<0:
		check(app.game.score==[0,0] and app.game.rally==16,"continuous 16-shot rally")
		for shot in data.shots:
			check(shot.result.returned_by==1,"all seven returns reached the same defender")
	return data
