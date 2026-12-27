extends SceneTree
## Replay the landscape HUD against CSS control rectangles. Pass the path
## to web_resilience.py's report.json after -- to use a fresh measurement.
const HUD=preload("res://web/hud.gd")
const Ink=preload("res://ui/ink.gd")
const KO=Ink.KO
# [CSS width, CSS height, stick right, stick top, grip left, grip top].
# WebKit GTK, 4b26014, rounded inward to the available space.
const LAYOUTS=[[568,268,141,154,391,188],[480,320,128,190,308,227],
	[667,320,160,190,480,227],[932,430,205,258,674,309],[1024,768,205,508,760,620],
	[844,320,190,190,639,227],[844,390,201,232,609,276]]
var touch_width:=844.
var coach_left:=-1.
var vertical_edge:=0.
var edge:=0.
var frame:Dictionary
var touch_assist:=true
var portrait:=false
var pending_tap:=false
var tap_ready:=true
var active_side:=1
var step_way:=-1
var missed_step:=""
var booked:=false
var tap_lead:=.44
var points:=99
var options={"hints":false}
var cork_pos:=Vector2.ZERO
var cork_size:=11.
var sight:=PackedVector3Array()
var labels:Array[Rect2]=[]
var captions:Array[String]=[]
var panels:Array[Rect2]=[]
var checks:=0
var failures:=0

func _focus(_cue,_eye):pass
func refresh_controls(_state):pass
func jump_visible():return true
func screen()->Rect2:
	return Rect2(-edge,-vertical_edge,1600.+2.*edge,900.+2.*vertical_edge)
func _timing(_t):return "149 ms 늦음"
func slab(x,y,w,h,_c,_r):panels.append(Rect2(x,y,w,h))
func label(x,y,_text:String,px,_c,font,align,width):
	captions.append(_text)
	# Same width limit and font as Ink.label, with a generous line height.
	var size:=roundi(px)
	var length:float=font.get_string_size(_text,HORIZONTAL_ALIGNMENT_LEFT,-1,size).x
	if width>0. and length>width:
		size=maxi(11,floori(px*width/length))
		length=font.get_string_size(_text,HORIZONTAL_ALIGNMENT_LEFT,-1,size).x
	if align==1:x-=length*.5
	labels.append(Rect2(roundf(x),y-size*.65,length,size*1.3))

func check(ok:bool,where:String):
	checks+=1
	if ok:return
	failures+=1
	printerr("FAIL ",where)

func inspect(layout:Array,mode:String):
	var w:float=layout[0]
	var h:float=layout[1]
	var scale:=minf(w/1600.,h/900.)
	touch_width=w
	edge=maxf(0.,w/scale*.5-800.)
	vertical_edge=maxf(0.,h/scale*.5-450.)
	var practice:=mode=="training"
	var miss:=mode.begins_with("miss-")
	missed_step="방금 오른쪽 뒤 · 스틱 이동" if mode in ["miss-step","miss-off"] else ""
	var point:=practice or mode=="result" or miss
	var serve:=mode=="serve"
	var coached:=mode.begins_with("coach-")
	options.hints=coached or (miss and mode!="miss-off")
	step_way=5 if mode in ["coach-move","coach-early","coach-tap","coach-both"] else -1
	tap_lead=.9 if mode in ["coach-tap","coach-both"] else .44
	booked=mode in ["coach-early","coach-queued"]
	touch_assist=not practice
	cork_pos=Vector2(810,735. if mode in ["aim-low","coach-low"] else 210.)
	var e={"pending":serve,"auto":practice,"held":mode.begins_with("aim"),
		"practice":practice,"aim":Vector2(.9,-.8),"intent":"드라이브","charge":.75,
		"warmup":false,"tries":4,"wins":2,"level":46,"target":0,"won_mask":1,"placed_mask":0,
		"card":{"error":.149,"ok":false,"why":"watch","response":1.336},"adaptive":true}
	if miss:
		e.card={"reception":true,"why":mode.trim_prefix("miss-"),"grip":1}
		if mode=="miss-net":e.card={"why":"net","stretched":true}
		if mode in ["miss-step","miss-off"]:e.card.why="far"
		e.response=.22 if mode in ["miss-far","miss-step","miss-side","miss-off"] else -1.
	frame={"eye":e,"phase":"point" if point else ("serve" if serve else "play"),
		"receiver":0,"cue":null if serve or point else {"player":0},
		"players":[{"act":null,"lead":true}],"last":null,"size":1,"score":[98,99],
		"dead":{"winner":1},"rally":123}
	if coached:
		frame.players[0].merge({"x":.4,"z":-3.1})
		var both:=mode in ["coach-body","coach-both"]
		frame.cue.merge({"x":.43 if both else -1.2,"height":1.24,
			"z":-4.2,"press":.8 if mode in ["coach-move","coach-tap","coach-both"] else .3,
			"side":1 if both else -1,"both":both})
	labels.clear()
	captions.clear()
	panels.clear()
	HUD.draw_live(self)
	var tag:="%dx%d %s"%[w,h,mode]
	check(not labels.is_empty() and not panels.is_empty(),tag+" missing text")
	if miss:
		var tip:=missed_step if missed_step else HUD.miss_hint(e)
		check(not tip.is_empty() and captions.has(tip)==options.hints,tag+" hint setting")
		check(" ".join(captions).contains("상대 득점"),tag+" score")
	var boxes:=labels.duplicate()
	if w<568. or (point and (w<720. or vertical_edge>0.)):boxes.append_array(panels)
	for rect:Rect2 in boxes:
		var box:=Rect2((rect.position+Vector2(edge,vertical_edge))*scale,rect.size*scale)
		check(box.end.y<=layout[5] or box.end.x<=layout[4],tag+" grip "+str(box))
		if not practice:check(box.end.y<=layout[3] or box.position.x>=layout[2],tag+" stick "+str(box))
		if mode.begins_with("aim") or coached:check(not rect.grow(10.).has_point(cork_pos),tag+" cork")

func inspect_high():
	frame={"phase":"play","receiver":0,"eye":{"auto":false},"cue":{"press":.58}}
	step_way=-1
	var cue_box:=Rect2(429,762,682,88)
	cork_pos=Vector2(789,172)
	sight.append(Vector3(800,750,12))
	check(HUD.caption_room(self,cue_box)==0.,"face on edge")
	sight[0]=Vector3(800,718,12)
	check(HUD.caption_room(self,cue_box)==.5,"caption fades")
	sight[0]=Vector3(800,650,12)
	check(HUD.caption_room(self,cue_box)==1.,"free court")
	sight.append(Vector3(840,800,14))
	check(HUD.caption_room(self,cue_box)==0.,"doubles receive")
	sight.clear()
	cork_pos=cue_box.get_center()
	check(HUD.caption_room(self,cue_box)==0.,"clear caption over shuttle")
	var scores:=HUD.score_box(edge)
	var info:=HUD.detail_box(edge)
	var panels_above:=[scores,info,HUD.PAUSE_BOX,HUD.coach_box(self)]
	for box:Rect2 in panels_above:
		cork_pos=box.get_center()
		step_way=-1
		check(HUD.clearance(self,box)==0.,"covered shuttle")
		cork_pos=Vector2(box.get_center().x,box.end.y+89.)
		step_way=0
		check(HUD.clearance(self,box)==0.,"covered arrow")
	step_way=-1
	var coach:=HUD.coach_box(self)
	var ring:=HUD.coach_box(self,true)
	var scale:=touch_width/(1600.+edge*2.)
	coach_left=touch_width*.04
	check(is_equal_approx((HUD.coach_box(self).position.x+edge)*scale,coach_left),"no cutout")
	coach_left=64.
	check(is_equal_approx((HUD.coach_box(self).position.x+edge)*scale,coach_left),"wide cutout")
	coach_left=-1.
	cork_pos=ring.get_center()
	check(HUD.coach_visibility(self,"")=="fade","protect shuttle over foot target")
	cork_pos=Vector2(coach.end.x,coach.get_center().y)
	check(HUD.coach_visibility(self,"fade")=="ring","keep feet when only caption overlaps")
	cork_pos.x+=75.
	check(HUD.coach_visibility(self,"ring")=="ring" and HUD.coach_visibility(self,"")=="","avoid caption flicker")
	cork_pos.x+=44.
	check(HUD.coach_visibility(self,"ring")=="","restore foot caption")
	cork_pos=Vector2(347.,76.)
	step_way=5
	check(HUD.clearance(self,scores)==0. and HUD.clearance(self,info)==1.,"left panels")
	frame.receiver=1
	check(HUD.clearance(self,scores)==1.,"restore score after return")
	var rect:=screen()
	var inner:=rect.grow(-28.)
	for axis in 8:
		for radius in [18.,34.,70.]:
			for u in [-.1,.01,.5,.99,1.1]:
				for v in [-.1,.02,.5,.98,1.1]:
					var p:=rect.position+rect.size*Vector2(u,v)
					var center:=HUD.arrow_center(p,axis,radius,rect)
					check(inner.has_point(center) and p.distance_to(center)>=radius+32.,
						"clipped arrow %s %s %s"%[p,center,axis])

func inspect_court():
	# Use the same court-to-camera transform as a defender looking up.
	# A doubles partner does not count as an opponent.
	var h=preload("res://ui/overlay.gd").new()
	var view:=Transform3D(Basis(Vector3.RIGHT,.50),Vector3(0.,1.6,4.))
	var far:=Transform3D(Basis(Vector3.UP,PI),Vector3(0.,0.,-4.))
	var player={"visible":true,"transform":far,"pose":{"skull":Vector3(0.,1.6,0.),"tip":Vector3(.35,2.,0.)}}
	var actors=[null,{"visible":false},player]
	var gear={"transform":view*Transform3D(Basis.IDENTITY,Vector3(.2,-.48,-.7))}
	var stage={"size":2,"cam":view,"runners":actors,"racket":gear}
	h.frame={"phase":"play","receiver":0,"eye":{"auto":false},"cue":{"press":.4}}
	h.cork_pos=Vector2(800,170)
	h.mark_court(stage,view.affine_inverse(),700.)
	check(h.sight.size()==3 and h.sight[1].x<h.sight[0].x,"opponent and rim projection")
	check(HUD.caption_room(h,Rect2(429,762,682,88))==0.,"court clear for the player")
	h.sight.clear()
	stage.cam=Transform3D(Basis.IDENTITY,view.origin)
	h.mark_court(stage,stage.cam.affine_inverse(),700.)
	check(h.sight.size()==2 and HUD.caption_room(h,Rect2(429,762,682,88))==1.,"caption below net")
	h.free()

func _initialize():
	inspect_court()
	var layouts:=LAYOUTS.duplicate()
	var args=OS.get_cmdline_user_args()
	if args.size():
		var report=JSON.parse_string(FileAccess.get_file_as_string(args[0]))
		if not report is Dictionary or not report.has("layouts") or report.layouts.is_empty():
			printerr("Expected a web_resilience.py report")
			quit(2)
			return
		layouts.clear()
		for row in report.layouts:
			var stick=row.targets.stick
			var serve=row.targets.serve
			layouts.append([row.css[0],row.css[1],stick.x+stick.width,stick.y,serve.x,serve.y])
	for layout in layouts:
		for mode in ["serve","incoming","aim-high","aim-low","result","training",
				"miss-far","miss-step","miss-side","miss-watch","miss-off","miss-net",
				"coach-move","coach-low","coach-body","coach-early","coach-queued",
				"coach-tap","coach-both"]:
			inspect(layout,mode)
		inspect_high()
	print("Thumb space ",layouts.size()," sizes, ",checks," checks, ",failures," failures")
	quit(1 if failures else 0)
