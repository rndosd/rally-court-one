extends "rally_hint.gd"
## Optional projection check against web_resilience.py report.json.
## A centred stick with 44 CSS px travel and a 28 px finger radius are
## assumptions. A human can place a thumb anywhere in the runway.
const View=preload("res://arena/view.gd")
const Stage=preload("res://arena/stage.gd")

class Layout:
	var touch_width:float
	var coach_left:float
	var edge:float
	var vertical_edge:float
	var step_way:int
	var frame:Dictionary
	var cork_pos:Vector2
	var cork_size:float
	var scale:float
	var centre:Vector2
	var stick:Vector2
	var grips:Rect2
	var mode:=""
	var counts:={"samples":0,"tap":0,"outside":0,"tap_outside":0,"tap_without_arrow":0,
		"left_thumb":0,"right_thumb":0,"grip_area":0,"ring_only":0,"fade":0,"tap_fade":0}

	func _init(row):
		var w:float=row.css[0]
		var h:float=row.css[1]
		centre=Vector2(w,h)*.5
		scale=minf(w/1600.,h/900.)
		touch_width=w
		coach_left=row.get("coach_left",maxf(w*.04,row.insets[0]+5.))
		edge=centre.x/scale-800.
		vertical_edge=centre.y/scale-450.
		var left=row.targets.stick
		var right=row.targets.serve
		stick=Vector2(left.x+left.width*.5,left.y+left.height*.5)
		grips=Rect2(right.x,right.y,right.width,right.height)
		counts.css=row.css
		counts.insets=row.insets

	func screen()->Rect2:
		return Rect2(-edge,-vertical_edge,1600.+2.*edge,900.+2.*vertical_edge)

	func record(app,axis:Vector2,projection:Vector2,radius:float):
		var panel=app._browser
		frame=app.frame
		step_way=app.hud.step_way
		var tap_now:bool=panel.call=="지금 탭"
		var pos:=centre+projection*centre.y
		var size:=radius*centre.y
		cork_pos=Vector2(800,450)+(pos-centre)/scale
		cork_size=size/scale
		counts.samples+=1
		if tap_now:counts.tap+=1
		if not screen().has_point(cork_pos):
			counts.outside+=1
			if tap_now:
				counts.tap_outside+=1
				if step_way<0:counts.tap_without_arrow+=1
		mode=PhoneHUD.coach_visibility(self,mode) if panel.feet or panel.way>=0 else ""
		if mode=="ring":counts.ring_only+=1
		if mode=="fade":
			counts.fade+=1
			if tap_now:counts.tap_fade+=1
		if pos.distance_to(pos.clamp(grips.position,grips.end))<=size:counts.grip_area+=1
		if not axis.is_zero_approx() and pos.distance_to(stick+Vector2(axis.x,-axis.y)*44.)<=size+28.:
			counts.left_thumb+=1
		if tap_now:
			# Include either recommended button on a body shot.
			for side in [-1,1]:
				if panel.grip!=0 and side!=panel.grip:continue
				var centre_x:float=grips.get_center().x+side*(grips.size.x+8.)*.25
				if pos.distance_to(Vector2(centre_x,grips.get_center().y))<=size+28.:
					counts.right_thumb+=1
					break

class Observer:
	var layouts:=[]
	var view
	func advance(f):view.update(f,Round.STEP)
	func show(app,axis:Vector2):
		var f=app.frame
		if not app._browser.call or f.players[0].act or not f.cue or f.cue.lowTime<0.:
			for layout in layouts:layout.mode=""
			return
		var rel:Vector3=view.basis.transposed()*(View.world(f.ball.p)-view.position)
		var k:=1./(maxf(.001,-rel.z)*tan(deg_to_rad(65.)*.5))
		var projection:=Vector2(rel.x,-rel.y)*k
		var radius:=k*Stage.flight_scale(rel.length())*.056
		for layout in layouts:layout.record(app,axis,projection,radius)

func _initialize():
	var args=OS.get_cmdline_user_args()
	var report=JSON.parse_string(FileAccess.get_file_as_string(args[0])) if args.size() else null
	if not report is Dictionary or not report.get("layouts",[]):
		printerr("Expected web_resilience.py report.json")
		quit(2)
		return
	var observer:=Observer.new()
	for row in report.layouts:observer.layouts.append(Layout.new(row))
	for i in range(225,273):
		for both in [true,false]:
			observer.view=View.new()
			rally(3351247+i*379,1+i%2,i%3==0,both,observer)
	for layout in observer.layouts:
		print(JSON.stringify(layout.counts))
		check(layout.counts.tap>0 and layout.counts.samples>layout.counts.tap,"no prompts")
	quit(1 if failures else 0)
