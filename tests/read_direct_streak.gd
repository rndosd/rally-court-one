extends "read_repeat.gd"
## A recorded regression scenario, not a human or a device measurement.
## Default touch controls. Every stick position, grip and release is fixed.
## No live guidance or future landing data is read to generate commands.
const Controls=preload("res://web/controls.gd")
const Handset=preload("res://web/handset.gd")
const STICK=[
	# tick, horizontal and court-depth axes in hundredths
	[168,-99,-11],[204,-45,-5],[216,0,0],[312,-53,-85],[360,-36,-27],
	[372,0,0],[504,48,88],[540,0,0],[552,95,32],[576,42,15],
	[588,0,0],[732,-94,33],[756,0,0],[774,6,-74],[786,7,-44],
	[798,0,0],[960,-41,89],[972,-32,68],[978,-23,50],[990,0,0],
	[1128,-63,77],[1188,-29,30],[1200,0,0],[1248,63,-77],[1308,26,-31],
	[1320,0,0],[1400,3,100],[1440,5,80],[1450,0,0],[1490,-7,-100],
	[1530,-5,-68],[1540,-2,-40],[1550,0,0],[1692,-14,-61],[1704,-17,-36],
	[1716,0,0],[1824,1,92],[1836,1,68],[1848,0,0],[1872,1,100],
	[1890,2,79],[1896,2,51],[1908,0,0],[2004,0,-100],[2028,0,-58],
]
const SWINGS=[
	# down, up, grip, horizontal and vertical drag (CSS pixels), contact
	[444,468,-1,26,7,480],
	[671,695,1,36,17,707],
	[888,923,-1,22,-29,937],
	[1181,1207,-1,-22,-48,1219],
	[1411,1448,1,-25,-22,1462],
	[1750,1787,1,-35,-3,1801],
	[1932,1965,1,-33,-8,1979],
]
var phone=Handset.new()

func record():
	trace.append([63,["down",4,703.,318.,-1]])
	trace.append([110,["up",4,703.,318.,-1,47000./HZ]])
	var moving:=false
	for row in STICK:
		var axis:=Vector2(row[1],row[2])*.01
		var key="stop" if axis==Vector2.ZERO else ("steer" if moving else "start")
		trace.append([row[0],[key,1,axis.x,axis.y]])
		moving=key!="stop"
	for row in SWINGS:
		downs.append(row[0])
		hits.append(row[5])
		var grip=row[2]
		var x=650. if grip<0 else 750.
		trace.append([row[0],["down",4,x,314.,grip]])
		trace.append([row[0],["move",4,x+53.,281.,grip]])
		trace.append([row[1],["up",4,x+row[3],314.+row[4],grip,(row[1]-row[0])*1000./HZ]])
	# Preserve insertion order for commands on the same 120 Hz tick.
	var ordered=[]
	for row in trace:
		var slot=ordered.size()
		while slot>0 and ordered[slot-1][0]>row[0]:slot-=1
		ordered.insert(slot,row)
	trace=ordered
	check(trace.size()==68,"both thumb streams")

func send(cmd:Array):
	phone._event(cmd[1])

func disable_reading():
	# Pausing clears both held thumbs. For this paired intervention keep
	# the two pointers and gait alive and switch only the read flag.
	app.game.reading=false

func committed(index:int)->bool:
	return index in [3,4,5]

func scan(off:int)->Dictionary:
	if not app._touch:
		app._touch=Controls.new()
		app.hud.touch=true
		app.hud.direct_move=true
		app.hud.touch_assist=true
		phone._target=weakref(app)
	app._touch.clear()
	phone._finger=-1
	var data=super(off)
	check(not app.game.automatic,"manual footwork")
	if off<0:
		check(app.game.score==[0,0] and app.game.rally==16,"continuous direct rally")
		for shot in data.shots:
			check(shot.result.returned_by==1,"all seven returns reached the defender")
	return data
