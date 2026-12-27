extends "res://ui/ink.gd"
const Round=preload("res://play/round.gd")
const Shots=preload("res://play/shots.gd")
const names=["단식 경기","복식 경기","리턴 훈련"]
const modes=["단식","복식","훈련"]
const subs=["1 대 1   ·   7점 먼저 따기","2 대 2   ·   CPU 파트너와 한 팀","10구   ·   첫 입력과 타점 확인"]
const Menus=preload("res://web/menus.gd")
const PhoneHUD=preload("res://web/hud.gd")
var touch:=false
var touch_width:=1600.
var coach_left:=-1.
var touch_assist:=true
var direct_move:=false
var points:=7
var editing:=false
var digits:=""
var pending_tap:=false
var tap_ready:=false
var active_side:=0
var step_way:=-1
var missed_step:=""
var booked:=false
var tap_lead:=Round.TAP_SIGNAL
var portrait:=false
var edge:=0.
var vertical_edge:=0.
var page="home"
var choice=0
var frame:Dictionary={}
var options:Dictionary={}
var message=""
var replay_info={}
var can_review=false
var can_reset_read=false
var bests={}
var cork_pos=Vector2(-200,-200)
var cork_size=0.
var sight:=PackedVector3Array()
var demo_hidden:=false
var demo_pause:=false
var demo_pending:=false
var bg_tex=GradientTexture2D.new()

# Project only what the current frame drew. The player and the opponents
# never use these HUD coordinates for tracking or for stroke decisions.
func _mark(point:Vector3,radius:float,focal:float,margin:=0.):
	if point.z>=-.05:return
	var scale_px:float=focal/-point.z
	sight.append(Vector3(800.+point.x*scale_px,450.-point.y*scale_px,radius*scale_px+margin))

func mark_court(stage,camera:Transform3D,focal:float):
	for i in range(stage.size-1,stage.runners.size()):
		var runner=stage.runners[i]
		if not runner.visible:continue
		var relative:Transform3D=camera*runner.transform
		_mark(relative*runner.pose.skull,.122,focal)
		_mark(relative*runner.pose.tip,.13,focal)
	# On a high clear, the rim can be the only part still in view.
	# Introduce its margin gradually to avoid a switch at one viewing angle.
	var up:float=-stage.cam.basis.z.y
	if up>.27:
		var rim:Vector3=stage.racket.transform*Vector3(0.,.13,0.)
		_mark(camera*rim,.006,focal,-PhoneHUD.FADE_RANGE*(1.-smoothstep(.27,.48,up)))

func _ready():
	var g=Gradient.new()
	g.offsets=PackedFloat32Array([0.,.42,1.])
	g.colors=PackedColorArray([Color(.007,.074,.079,.0),Color(.005,.065,.07,.19),Color(.001,.05,.052,.81)])
	bg_tex.gradient=g
	bg_tex.fill_to=Vector2(0.,1.)
	bg_tex.width=4
	bg_tex.height=256

# Keep the touch score and buttons as ordinary CanvasItem commands.
# No render texture, copy, scaling or changes to live hit testing.
var _controls
var _scores
var _details
var _controls_state:Array=[]

func refresh_controls(next:Array):
	if _controls==null:
		_controls=PhoneHUD.Ink.new()
		add_child(_controls)
		_controls.draw.connect(_paint_controls)
		_scores=PhoneHUD.Ink.new()
		_details=PhoneHUD.Ink.new()
		_controls.add_child(_scores)
		_controls.add_child(_details)
		_scores.draw.connect(PhoneHUD.draw_scores.bind(self,_scores))
		_details.draw.connect(PhoneHUD.draw_details.bind(self,_details))
	if not _controls.visible:_controls.show()
	# Only fade the panel crossed by this frame's cork or arrow.
	# Keep the pause hit area in place and its icon faintly visible.
	_scores.self_modulate.a=PhoneHUD.clearance(self,PhoneHUD.score_box(edge))
	_details.self_modulate.a=PhoneHUD.clearance(self,PhoneHUD.detail_box(edge))
	_controls.self_modulate.a=maxf(.12,PhoneHUD.clearance(self,PhoneHUD.PAUSE_BOX))
	if _controls_state!=next:
		_controls_state=next
		_controls.queue_redraw()
		_scores.queue_redraw()
		_details.queue_redraw()

func _paint_controls():
	PhoneHUD.draw_controls(self,_controls)

func _draw():
	if _controls!=null and _controls.visible and (not touch or page!="live" or portrait or frame.is_empty()):
		_controls.hide()
		_controls_state=[]
	boxes.clear()
	if frame.is_empty() or page=="clean":return
	if touch:
		if page=="live":
			PhoneHUD.draw_live(self)
			return
		if portrait and page in ["home","pause","demo"]:return
		if Menus.draw_page(self):return
	match page:
		"home":_home()
		"demo":_demo()
		"live":_game()
		"pause":_pause()
		"guide":_guide()
		"options":_options()
		"review":_review()
		"score":_score()
	if not message.is_empty() and page!="score":
		var w=clampf(KO.get_string_size(message,HORIZONTAL_ALIGNMENT_LEFT,-1,21).x+54.,162.,710.)
		slab(800-w*.5,43,w,49,Dark,24)
		label(800,67,message,21,Lime,KO,1,w-33.)

func _stamp(x:float,y:float):
	draw_texture_rect(Badge,Rect2(x,y,44,44),false)
	label(x+58,y+20,"R A L L Y",24,Paper,Tall)
	line(x+151,y+9,x+151,y+34,Line)
	label(x+167,y+21,"여울 체육공원",18,Soft,Light)

func _demo():
	if touch:
		slab(38,30,177,84,Dark,12)
		label(126,72,"나가기",30,Paper,KO,1)
		_tip("교대 대기" if demo_pending else ("눌러서 계속   ·   여기를 눌러 이어 치기" if demo_pause else "탭으로 멈춤   ·   여기를 눌러 이어 치기"),Lime)
		return
	if demo_hidden and not demo_pause and not demo_pending:return
	var heading="잠시 멈춤" if demo_pause else ("단식 시범" if frame.size==1 else "복식 시범")
	if demo_pending:heading="교대 대기"
	slab(50,45,308,45,Dark,10)
	if demo_pause:
		for x in [71,79]:slab(x,59,4,16,Lime,1)
	else:draw_circle(Vector2(77,67),6,Lime)
	label(98,67,heading,20,Lime)
	line(200,55,200,79,Line)
	label(217,67,"1   단식    2   복식",18,Soft,Light)
	var tip="Enter   이어 치기         Space   "+("계속" if demo_pause else "멈춤")+"         R   타점 복기         V   안내 숨기기         Esc   나가기"
	if demo_pending:tip="이번 콕을 넘긴 뒤에 직접 플레이합니다"
	var w=485. if demo_pending else 812.
	slab(800.-w*.5,807,w,51,Dark,13)
	label(800,832,tip,20,Lime if demo_pending else Paper,KO,1,w-30)

func screen()->Rect2:
	return Rect2(-edge,-vertical_edge,1600.+2.*edge,900.+2.*vertical_edge)

func backdrop():
	# Extend the solid side as far as the court. Stretching the entire
	# gradient would darken the opponent on wide displays.
	if edge>0.:
		draw_rect(Rect2(-edge,-vertical_edge,edge+.5,900.+2.*vertical_edge),grad.gradient.colors[0])
	draw_texture_rect(grad,Rect2(0,-vertical_edge,1600,900.+2.*vertical_edge),false)

func _home():
	var target=choice==2 and options.targeting
	backdrop()
	_stamp(69,53)
	if choice!=2:tag("points",555,477,229,"목표 점수   %d점"%points)
	tag("paceNext",555,536,229,"N    난이도    "+Round.pace_name(options.level))
	label(62,202,"COURT",150,Paper,Italic)
	label(62,318,"ONE",150,Lime,Italic)
	for i in 3:
		var u=327+i*20.
		draw_colored_polygon(PackedVector2Array([Vector2(u,365),Vector2(u+10,365),Vector2(u+44,271),Vector2(u+34,271)]),Color(Lime,.88-.257*i))
	label(74,409,"1인칭 배드민턴",25,Paper,KO)
	tag("warmup",303,386,229,"B     첫 세 구 배우기")
	line(72,451,531,451,Line)
	var options_x=1285.
	tag("demo",1076,49,195,"P     시범 랠리")
	var help=zone("guide",options_x,45,118,51)
	slab(options_x,45,118,51,Lime if help else Dark,12)
	label(options_x+59,70,"조작법",21,Night if help else Paper,KO,1)
	var settings=zone("settings",1416,45,56,51)
	slab(1416,45,56,51,Lime if settings else Dark,12)
	gear(1444,70,Night if settings else Paper)
	var mute=zone("mute",1485,45,56,51)
	slab(1485,45,56,51,Lime if mute else Dark,12)
	speaker(1513,70,Night if mute else Paper,options.mute)
	for i in 3:
		var y=468.+i*82.
		var over=zone("choose"+str(i),69,y,463,74)
		var current=choice==i
		if current:
			slab(69,y,463,74,Lime,11)
		elif over:
			slab(69,y,463,74,Color(1,1,1,.128),10)
		var a=Night if current else Paper
		var b=Pine if current else Fog
		label(88,y+35,"0%d"%(i+1),34,a if current else Mint,Tall)
		label(143,y+23,"사이드라인 도전" if i==2 and target else names[i],24,a)
		label(143,y+51,"10구   ·   좌우 끝 75cm 번갈아 노리기" if i==2 and target else (("컴퓨터와 1 대 1   ·   %d점"%points) if i==0 else subs[i]),17,b,Light)
		if current:arrows(483,y+37,a,2)
		elif over:arrow(490,y+37,Paper)
	slab(69,732,463,2,Line)
	label(73,765,("자동 스텝" if options.auto else "직접 이동")+"   /   "+("맞춤 속도" if choice==2 and options.adaptive else "속도 %d"%options.level),18,Fog,Light)
	if zone("settings2",403,741,130,46):slab(410,745,119,38,Color(1.,1.,1.,.10),8)
	label(531,765,"변경",18,Soft,KO,2)
	var start=zone("start",69,800,463,64)
	slab(69,800,463,64,Paper if start else Color("22504a"),10,Soft if start else Color("549082"),1)
	label(94,830,"훈련 시작" if choice==2 else "경기 시작",26,Night if start else Paper)
	if not touch:key(408,832,"ENTER",32,Soft,start)
	arrow(504,831,Night if start else Lime,7.)
	if choice==2:
		tag("targets",565,649,238,"T    기본 리턴으로" if target else "T    사이드라인 도전")
		var top=bests.get("placement" if target else "top",-1)
		if top>=0:
			slab(1260,809,278,52,Dark,10)
			label(1399,835,("최고 적중" if target else "최고 리턴")+"   %d / 10"%top,22,Lime,KO,1)

	if editing:
		boxes.clear()
		draw_rect(Rect2(-edge,0,1600+2*edge,900),Color(.01,.04,.04,.79))
		slab(482,252,636,396,Pine,22,Mint,1)
		label(800,314,"목표 점수",38,Paper,KO,1)
		label(800,408,digits if digits else str(points),83,Lime if digits else Fog,Tall,1)
		label(800,481,"1~99를 입력하세요  ·  21점은 듀스 적용",22,Soft,KO,1)
		action("cancelPoints",536,541,247,"취소",68)
		action("confirmPoints",816,541,247,"적용",68,true)

func jump_visible()->bool:
	return frame.phase=="play" and frame.receiver==0 and not frame.eye.pending and frame.players[0].lead

func _game():
	var e:Dictionary=frame.eye
	var p=frame.players[0]
	var guide:bool=options.hints or e.warmup
	var held:bool=e.held
	var cue=frame.cue
	var control=frame.phase=="play" and frame.receiver==0 and cue!=null and cue.player==0
	var show=not e.practice or e.tries<1
	if options.minimal and not e.warmup:return
	if e.practice:
		slab(1284,35,277,63,Dark,12)
		var total=3 if e.warmup else 10
		label(1309,62,"연습" if e.warmup else ("코스" if e.target else "리턴"),20,Paper)
		label(1360,61,"%02d"%mini(e.tries+int(frame.phase not in ["point","end"]),total),31,Lime,Tall)
		label(1392,63,"/ %d"%total,22,Fog,Tall)
		line(1450,50,1450,83,Line)
		label(1474,63,"속도",17,Fog,Light)
		label(1539,62,str(e.level),24,Paper,Tall,2)
		for i in total:
			var c=Color(.87,.93,.86,.245)
			if i<e.tries:c=Mint if (e.placed_mask if e.target and (not e.warmup or i==2) else e.won_mask)&(1<<i) else Warm
			elif i==e.tries:c=Lime
			var step_x=230./total
			slab(1307+i*step_x,84,step_x-4,4,c,2)
		if e.target:
			var side="왼쪽" if e.target<0 else "오른쪽"
			slab(48,35,304,62,Dark,12)
			arrow(77,66,Lime,9.,e.target)
			label(99,66,side+"  75 cm",21,Lime)
			line(232,50,232,83,Line)
			label(330,66,"적중  %d"%e.placed,20,Paper,KO,2)
	if frame.phase in ["end","point"]:
		var ok=frame.dead.winner==0 if not e.practice or e.card.is_empty() else e.card.ok
		var bg=Lime if ok else Warm
		draw_texture_rect(bg_tex,Rect2(0,596,1600,304),false)
		var reason=Round.reason(e.card.get("why",""))
		var head=("리턴 성공" if e.practice else "우리 득점") if ok else ("리턴 실패" if e.practice else "상대 득점")
		var desc=""
		if e.practice:
			desc=reason if not ok else Shots.NAMES.get(e.card.style,"리턴")
			if ok:desc+="   ·   "+_timing(e.card.error)
			if e.card.response>=0.:desc+="   ·   첫 입력  %d ms"%roundi(1000*e.card.response)
			if e.adaptive:desc+="   ·   속도  %d → %d"%[e.card.level,e.level]
			if e.target and ok:
				head="코스 적중" if e.card.placed else "리턴 성공   ·   코스 빗나감"
				desc=("왼쪽" if e.target<0 else "오른쪽")+" 라인까지  %d cm    ·    "%roundi(maxf(0.,Round.Flight.SINGLES-e.target*e.card.landing.x)*100.)+desc
				if not e.card.placed:bg=Paper
		else:
			desc="우리   %d    —    %d   상대     /     %d타 랠리"%[frame.score[0],frame.score[1],frame.rally]
			if not ok:desc+="     /     "+reason
		label(800,754,head,42,bg,KO,1)
		label(800,811,desc,24,Paper,KO,1,1080.)
		if can_review:
			key(1410,828,"R",34)
			label(1458,828,"복기",20,Paper)
		return
	if e.pending and touch:
		_tip("손을 떼면 서브" if held else "양쪽 중 한 곳을 눌렀다 놓으세요",Lime)
	elif e.pending:
		slab(637,788,326,65,Dark,13)
		mouse(664,820,24,1)
		label(705,820,"놓아서 서브" if held else "클릭해서 서브",25,Paper)
		label(943,820,"LMB",20,Lime,Tall,2)
	elif frame.phase=="serve":
		if e.serving:return
		if e.warmup:
			var lessons=["오른쪽 콕   ·   왼쪽 버튼을 누르고 연두색 원이 되면 놓기","왼쪽 콕   ·   오른쪽 버튼을 누르고 연두색 원이 되면 놓기","왼쪽 버튼을 누른 채 왼쪽으로 밀고 연두색 원이 되면 놓기"]
			if touch:lessons=["오른쪽 콕   ·   오른쪽을 누르고 연두색 원에서 놓기","왼쪽 콕   ·   왼쪽을 누르고 연두색 원에서 놓기","오른쪽을 누른 채 왼쪽으로 밀고 연두색 원에서 놓기"]
			_tip(lessons[e.tries],Lime)
		elif guide and show and e.practice:
			_guide_row()
		elif not e.practice:
			_tip("파트너 서브" if frame.server==0 else "상대 서브")
	elif control and guide and p.act==null:
		_focus(cue,e)
	elif not control and frame.receiver==0 and frame.size==2 and guide:_tip("파트너 수비")
	elif e.age<.82 and frame.last and frame.last.player==0 and not e.coach.is_empty():
		var note="%s    %d km/h    ·    %s"%[e.note,e.speed,_timing(e.coach.error)]
		var step=e.get("step",{})
		if step and step.at==frame.last.at and step.first>=0.:
			note+="    /    "+_verdict(step)+"   R 복기"
		_tip(note,Lime if frame.last.perfect else Paper)
	elif e.age<.67 and frame.last and frame.last.player!=0 and e.note not in Shots.NAMES.values():
		_tip(e.note,Warm)
	if held and not e.pending and (guide or e.aim.length()>.11):
		var amount:float=e.charge
		var axis:Vector2=e.aim
		var center=Vector2(1190,724) if touch else Vector2(1449,797)
		var size=51.
		draw_circle(center,size,Dark)
		draw_arc(center,size-2.,-.5*PI,-.5*PI+TAU*maxf(.002,amount),60,Lime,4.,true)
		line(center.x-30,center.y,center.x+30,center.y,Line)
		line(center.x,center.y-30,center.x,center.y+30,Line)
		draw_circle(center+Vector2(axis.x,-axis.y).limit_length(1.)*36.,5.,Lime)

func _foot_arrow(radius:float):
	# The stick points up towards the net, including during a lateral
	# camera pan. Keep the entire chevron outside the outline of the cork.
	var axis:=Vector2.UP.rotated(step_way*PI/4.)
	var base:=PhoneHUD.arrow_center(cork_pos,step_way,radius,screen())-axis*23.5
	var neck:=base+axis*23.
	var tip:=base+axis*47.
	var side:=axis.orthogonal()
	var mark:=PackedVector2Array([base-side*6.,neck-side*6.,neck-side*20.,
		tip,neck+side*20.,neck+side*6.,base+side*6.])
	var linework:=mark.duplicate()
	linework.append(mark[0])
	draw_polyline(linework,Color(Night,.97),8.,true)
	draw_colored_polygon(mark,Color("ffda75"))

func _focus(c:Dictionary,e:Dictionary):
	# Cue follows the cork in the same camera sample as the racket. The gap
	# is left open so it never fills in the outline of the real shuttle.
	var coached:bool=touch and touch_assist and not e.auto and Round.pace_index(e.level)<2
	# Keep the ring through an assisted over-to-low transition. Only
	# the fade changes. Timing, travel and contact use the original cue.
	var fade:float=maxf(0.,c.press) if coached and (tap_ready or booked) else c.press
	if fade<-.089:return
	var show_step:bool=coached and step_way>=0 and not portrait and options.hints
	if not screen().has_point(cork_pos):
		# The stick cue stays available. Never draw a false shuttle.
		if show_step:_foot_arrow(32.)
		return
	var advance:=tap_lead-Round.TAP_SIGNAL if coached and (not e.held or booked) else 0.
	var enter=1.-smoothstep(.43+advance,.66+advance,c.press)
	var alpha=enter*smoothstep(-.089,-.022,fade)
	# Let the shuttle separate from the opponent's strings before the
	# timing arc fades in. Keep the full cue on emergency returns.
	if frame.last and frame.last.team==1 and c.press>.12:
		alpha*=smoothstep(.018,.065,frame.clock-frame.last.at)
	if alpha<.003 and not show_step:return
	var valid=not e.held or c.both or c.side==e.side
	var ready=c.press<=.061 and c.press>=-.056
	if coached and not e.held:ready=c.press<=tap_lead
	var paint=Lime if ready else Paper
	if coached and e.held and pending_tap:paint=Mint
	if not valid:paint=Warm
	var radius:=PhoneHUD.focus_radius(cork_size,c.press)
	if show_step:
		_foot_arrow(radius)
		if alpha<.8:
			draw_arc(cork_pos,radius,0.,TAU,36,Color(Night,.7*(.8-alpha)),6.,true)
			draw_arc(cork_pos,radius,0.,TAU,36,Color("ffda75",.8-alpha),3.2,true)
		if alpha<.003:return
	var arc=TAU*clampf(1.-(c.press-.052)/(.59+advance),.065,1.)
	if coached and ready and not e.held:
		draw_arc(cork_pos,radius+6.,0.,TAU,48,Color(Lime,alpha*.55),3.,true)
	draw_arc(cork_pos,radius,-PI*.5,arc-PI*.5,60,Color(Night,.75*alpha),7. if coached else 5.,true)
	draw_arc(cork_pos,radius,-PI*.5,arc-PI*.5,60,Color(paint,alpha),4.2 if coached else 2.8,true)
	if touch and (touch_assist or portrait):return
	if not e.held or not valid or e.warmup:
		var x=cork_pos.x+radius+13.
		if x>1466.:x=cork_pos.x-radius-128.
		var y=clampf(cork_pos.y,39.,856.)
		var show_txt=touch or e.warmup or not valid
		slab(x,y-23,117 if show_txt else 42,46,Color(Dark,alpha*.94),12)
		if touch:arrow(x+19,y,Color(paint,alpha),7,c.side)
		else:mouse(x+11,y,19,c.side,Color(Paper,alpha),Color(paint,alpha))
		if show_txt:
			var txt="포핸드" if c.side>0 else "백핸드"
			if not valid:txt="반대쪽"
			elif ready:txt="놓기" if e.held else ("누르기" if touch else "클릭")
			elif e.held:txt="준비"
			label(x+41,y,txt,19,Color(paint,alpha))

func _tip(t:String,col:Color=Paper):
	var w=clampf(KO.get_string_size(t,HORIZONTAL_ALIGNMENT_LEFT,-1,21).x+56.,155.,680.)
	slab(800-w*.5,788,w,58,Dark,12)
	label(800,817,t,21,col,KO,1)

func _guide_row():
	if touch:
		_tip("콕이 오는 쪽을 누르고 연두색 원에서 놓기",Lime)
		return
	slab(510,781,580,71,Dark,16)
	mouse(541,817,26,1)
	label(581,816,"포핸드",22,Paper)
	mouse(678,817,26,-1)
	label(719,816,"백핸드",22,Paper)
	line(813,801,813,834,Line)
	label(840,816,"콕이 오면 놓기",22,Lime)

func _timing(sec:float)->String:
	var n=absi(roundi(1000.*sec))
	if n<24:return "정타"
	return "%d ms %s"%[n,"빠름" if sec<0 else "늦음"]

func _pause():
	draw_rect(screen(),Color(.026,.087,.082,.38))
	draw_texture_rect(grad,Rect2(0,0,1518,900),false)
	_stamp(69,57)
	label(70,200,"잠시 멈춤",60,Paper)
	var type=("사이드라인 도전" if frame.eye.target else "리턴 훈련") if frame.eye.practice else (("단식" if frame.size==1 else "복식")+"   ·   %d점 경기"%points)
	if frame.eye.warmup:type="첫 세 구 배우기"
	label(73,265,type,23,Mint)
	action("resume",70,337,407,"계속하기",64,true)
	if can_review:action("review",70,413,407,"최근 타점 복기")
	action("guide",70,489,407,"조작법")
	action("settings",70,565,407,"설정")
	action("restart",70,641,407,"처음부터")
	action("home",70,717,407,"메인으로")
	if not touch:
		key(71,839,"ESC")
		label(147,839,"경기 계속하기",18,Fog,Light)

func _header(title:String,tagline:String):
	draw_rect(screen(),Color(.011,.065,.071,.57))
	slab(190,73,1220,754,Color("082d2f"),22,Color("427069"),1)
	label(254,146,title,44,Paper)
	label(450,149,tagline,21,Fog,Light)
	tag("back",1212,126,129,"닫기     ESC")
	line(254,203,1344,203,Line)

func _guide():
	_header("조작법","셔틀콕이 다가오면 준비한 버튼을 놓으세요")
	var data=[
		["왼쪽 클릭", "포핸드", "오른쪽으로 오는 콕을 받습니다."],
		["오른쪽 클릭", "백핸드", "왼쪽 콕을 받습니다. 몸 앞의 낮은 공은 양쪽 모두 가능합니다."],
		["누르고 놓기", "스윙 타이밍", "짧게 누르면 빠른 수비, 길게 준비하면 강한 공격이 나갑니다."],
		["마우스 이동", "코스 선택", "누른 채 좌우로 조준하세요. 위로 밀면 공격, 아래로 당기면 짧은 공입니다."],
		["W A S D", "스텝", "위치를 바꾸세요. 자동 스텝을 켜면 키에서 손을 뗄 때 코스를 따라갑니다."],
		["SPACE", "점프", "높은 콕이 떨어지기 전에 뛰고 정점에서 놓으면 스매시가 나갑니다."],
		["F  /  G", "키보드 스윙", "F는 포핸드, G는 백핸드입니다. 누르고 있는 동안 방향키로 조준하세요."],
		["H   ·   V   ·   R", "보기와 복기", "H는 힌트, V는 화면 표시, R은 최근 타점입니다. Esc로 일시 정지합니다."]]
	if touch:
		data[0]=["오른쪽 누르기","포핸드","오른쪽으로 오는 콕을 받습니다."]
		data[1]=["왼쪽 누르기","백핸드","왼쪽으로 오는 콕을 받습니다. 누른 손을 옮겨도 그립은 유지됩니다."]
		data[3][0]="손가락 이동"
		data[4]=["자동 이동","스텝","설정에서 자동 스텝을 켜면 셔틀콕을 따라갑니다."]
		data[5][0]="점프 누르기"
		data[6]=["좌우로 밀기","방향 바꾸기","여러 번 같은 쪽을 보여 주고 놓기 직전에 방향을 바꿔 보세요."]
		data[7]=["상단 멈춤","타점 복기","잠시 멈추고 최근 타점을 선택해 내 스윙과 상대 첫발을 확인하세요."]
	for i in data.size():
		var item=data[i]
		var y=252.+64*i
		if i<2 and not touch:
			mouse(259,y,21,1 if i==0 else -1)
			label(296,y,item[0],20,Lime)
		else:label(258,y,item[0],20,Lime)
		label(480,y,item[1],22,Paper)
		label(678,y,item[2],19,Soft,Light,0,663)
		line(255,y+31,1341,y+31,Line,1.)
	if touch:label(260,768,"서브는 가볍게 눌렀다 놓으세요. 가로로 돌리면 더 크게 볼 수 있습니다.",20,Mint,Light)
	else:label(260,768,"서브는 눌렀다 놓기     /     메인에서 T 사이드라인 도전     /     F11 전체 화면     ·     M 음소거",20,Mint,Light)

func _options():
	_header("설정","경기 도중에도 시점과 표시 옵션을 바꿀 수 있습니다")
	var rows=[
		["reading","상대 읽기","경기에서 상대가 내 준비 동작을 보고 먼저 움직입니다.","켜짐","꺼짐"],
		["auto","스텝","자동으로 이동하고 WASD로 위치를 보정합니다.","자동","직접"],
		["hints","타점 힌트","콕 옆에 버튼과 놓을 타이밍을 표시합니다.","표시","숨김"],
		["stable","안정 시점","기울기와 발걸음 흔들림을 줄입니다.","켜짐","꺼짐"],
		["clear","먼 콕 강조","멀리 있는 셔틀콕의 크기와 윤곽만 강조합니다.","켜짐","꺼짐"],
		["adaptive","맞춤 속도","10구 훈련에서 다음 공부터 속도를 조절합니다.","맞춤","고정"],
		["quality","그래픽","저사양은 동적 그림자와 가장자리 보정을 끕니다.","기본","저사양"],
		["mute","경기 소리","타격, 발소리, 주변 소리를 조절합니다.","음소거","켜짐"]]
	for i in rows.size():
		var row=rows[i]
		var y=241.+54*i
		if row[0]=="quality" and OS.has_feature("web"):
			label(258,y,"그래픽",23,Paper)
			label(490,y,"기기에서 측정한 프레임 시간에 따라 선명도를 조절합니다.",19,Fog,Light)
			label(1200,y,"자동",20,Lime,KO,1)
			continue
		label(258,y,row[1],23,Paper)
		label(490,y,row[2],19,Fog,Light,0,545)
		var selected=options[row[0]]
		for j in 2:
			var x=1064.+143*j
			var pick=(j==0)==selected
			var active=zone("opt_"+row[0]+str(j),x,y-21,134,42)
			slab(x,y-21,134,42,Lime if pick else (Color("366059") if active else Color("173e3d")),8)
			label(x+67,y,row[3+j],20,Night if pick else Paper,KO,1)
	line(256,657,1342,657,Line)
	label(258,707,"다음 경기 속도",23,Paper)
	for i in 3:
		tag("pace"+str(i),490.+143.*i,686,134,Round.PACE_NAMES[i],Round.pace_index(options.level)==i)
	tag("less",1064,686,66,"−")
	label(1202,708,"%d"%options.level,32,Lime,Tall,1)
	tag("more",1273,686,66,"+")
	tag("restore",257,752,151,"기본값 복원")
	if can_reset_read:tag("resetRead",424,752,199,"상대 기억 초기화")
	label(1344,774,"설정은 이 PC에 저장됩니다",17,Fog,Light,2)

func _score():
	var e=frame.eye
	var clinic=e.practice
	var ok=frame.winner==0
	draw_rect(screen(),Color(.01,.065,.068,.57))
	slab(277,83,1046,734,Color("082d2f"),21,Color("426e62"),1)
	if e.warmup:
		_lesson_result(e)
		return
	label(340,158,("사이드라인 도전 완료" if e.target else "리턴 훈련 완료") if clinic else ("승리" if ok else "패배"),44,Paper)
	label(1256,153,("맞춤 속도  %d"%e.level if e.adaptive else "고정 속도  %d"%e.level) if clinic else modes[choice]+" 경기   ·   %d점"%frame.limit,23,Mint,KO,2)
	var good=0
	var accuracy=0.
	for c in e.summary:
		if c.ok:
			good+=1
			accuracy+=c.accuracy
	var avg="—" if good==0 else "%d%%"%roundi(100.*accuracy/good)
	var cols=[["리턴 성공","%d / 10"%e.wins],["첫 입력 중앙값",fraction(e.ms,"ms")],["평균 타구 품질",avg],["최장 연속 성공","%d구"%e.best]] if clinic else [["최종 점수","%d  –  %d"%frame.score],["최장 랠리","%d타"%frame.best],["내 리턴",str(good)],["평균 타구 품질",avg]]
	if e.target:cols=[["코스 적중","%d / 10"%e.placed],cols[0],cols[1],cols[2]]
	line(342,206,1259,206,Line)
	for i in cols.size():
		var x=346.+236*i
		label(x,248,cols[i][0],19,Fog,Light)
		label(x,297,cols[i][1],38,Lime if i==0 else Paper)
	if clinic:
		for i in 10:
			var c=e.summary[i]
			var x=343.+(i%5)*185.
			var y=356.+floorf(i/5.)*119.
			var active=zone("trial"+str(i),x,y,171,105)
			slab(x,y,171,105,Color("28524a") if active else Color("143c3c"),9,Lime if active else Line,2 if active else 1)
			label(x+16,y+24,"%02d   %s"%[i+1,Shots.NAMES[c.incoming]],19,Paper)
			arrow(x+151,y+24,Lime if active else Fog,5.)
			var status=_timing(c.error) if c.ok else Round.reason(c.why)
			if e.target and c.ok:status=("왼쪽" if c.target<0 else "오른쪽")+(" 적중" if c.placed else " 빗나감")
			label(x+16,y+54,status,17,Mint if c.ok and (not e.target or c.placed) else Warm,KO,0,142.)
			label(x+16,y+81,"입력  "+fraction(c.response*1000.,"ms"),16,Soft,Light)
		label(344,607,"위에서 한 구를 골라 다시 보세요. 숫자키 1~9와 0으로도 선택할 수 있어요.",20,Lime)
		label(344,639,"첫 입력은 상대 타격부터 버튼을 누르기까지 걸린 시간입니다. 미입력은 중앙값에서 제외합니다.",18,Fog,Light,0,920)
		label(344,665,"코스는 콕이 지정된 쪽 단식 사이드라인 안쪽 75cm에 떨어지면 적중입니다." if e.target else "빠름과 늦음은 권장 시점과 버튼을 놓은 시점의 차이입니다.",18,Fog,Light)
	else:
		var names2=["스매시","슈퍼 세이브","정타","헛스윙"]
		var values=[frame.stats.smash,frame.stats.save,frame.stats.perfect,frame.stats.miss]
		for i in 4:
			var y=382.+66*i
			line(344,y-31,1257,y-31,Line,1.)
			label(345,y,names2[i],22,Soft)
			label(1252,y,str(values[i]),30,Paper,Tall,2)
		label(344,653,"다시 시작하면 같은 모드에서 새로운 경기가 시작됩니다.",19,Fog,Light)
	action("restart",343,697,319,"한 번 더",63,true)
	if can_review:action("review",679,697,271,"타점 복기")
	action("home",967,697,292,"메인으로")

func _lesson_result(e:Dictionary):
	label(340,158,"첫 세 구 완료",44,Paper)
	label(1256,153,"리턴 성공   %d / 3"%e.wins,24,Mint,KO,2)
	line(342,206,1259,206,Line)
	var captions=["포핸드   ·   왼쪽 버튼","백핸드   ·   오른쪽 버튼","코스   ·   왼쪽으로 밀기"]
	for i in 3:
		var x=342.+i*310.
		var c=e.summary[i]
		var ok=c.ok if i!=2 else c.placed
		var active=zone("trial"+str(i),x,255,294,243)
		slab(x,255,294,243,Color("265247") if active else Color("143c3c"),12,Lime if active else Line,1)
		label(x+24,295,"0%d"%(i+1),28,Mint,Tall)
		label(x+24,353,captions[i],22,Paper)
		var text=Round.reason(c.why)
		if c.ok:text=_timing(c.error) if i!=2 else ("코스 적중" if c.placed else "코스 빗나감")
		label(x+24,403,text,24,Lime if ok else Warm)
		label(x+24,463,"다시 보기",18,Soft,Light)
		arrow(x+260,463,Lime,6.)
	label(343,561,"원하는 공을 골라 눌렀을 때와 놓았을 때를 비교해 보세요.",23,Paper)
	label(343,611,"J   누른 순간        K   놓은 순간        I   타점        R   돌아오기",20,Mint)
	action("practice",343,697,319,"10구 훈련 시작",63,true)
	action("restart",679,697,271,"한 번 더")
	action("home",967,697,292,"메인으로")

func _review():
	var r=replay_info
	if r.step:
		_match_review(r)
		return
	var pct=float(r.cursor)/maxf(1.,r.count-1.)
	var hit=float(r.anchor)/maxf(1.,r.count-1.)
	draw_texture_rect(bg_tex,Rect2(0,605,1600,295),false)
	slab(46,45,222,61,Dark,11)
	label(72,74,"타점 복기",23,Lime)
	label(243,74,"× 0.125" if r.speed==.125 else "× %.2f"%r.speed,25,Paper,Tall,2)
	if r.trial>=0:
		var result=r.result
		var msg="%02d / %d     %s     ·     %s"%[r.trial+1,r.trials,Shots.NAMES.get(result.incoming,""),_timing(result.error) if result.ok else Round.reason(result.why)]
		slab(282,45,399,61,Dark,11)
		label(481,74,msg,21,Mint if result.ok else Warm,KO,1,371.)
		if result.get("target",0):
			var sign_x=result.target
			var hint=("왼쪽" if sign_x<0 else "오른쪽")+(" 적중" if result.placed else " 빗나감")
			if result.ok:hint+="   ·   라인까지 %.2f m"%maxf(0.,Round.Flight.SINGLES-sign_x*result.landing.x)
			slab(696,45,383,61,Dark,11)
			label(887,74,hint,21,Mint if result.placed else Warm,KO,1,360.)
		tag("prevTrial",833,805,151,"[   이전 공")
		tag("nextTrial",999,805,151,"다음 공   ]")
		if result.ok or result.style!="miss":_placement_map(result)
	elif r.clips.size()>1:
		_clip_nav(r)
	tag("exitReview",1385,48,159,"돌아가기   R")
	var p=frame.players[0]
	var t=(r.cursor-r.anchor)/120.
	var pos=frame.ball.p
	var hand="준비"
	if p.act and p.act.has("side"):hand="포핸드" if p.act.side>0 else "백핸드"
	elif frame.eye.held:hand="포핸드" if frame.eye.side>0 else "백핸드"
	var head="라켓 접촉" if r.made else "수비 시점"
	label(79,708,"%s     %+.0f ms    /    높이  %.2f m    /    %s"%[head,t*1000.,pos.y,hand],23,Paper)
	var w=1442.
	if r.down>=0:tag("heldAt",1093,685,198,"J   누른 순간",roundi(r.cursor)==r.down)
	if r.up>=0:tag("releasedAt",1304,685,217,"K   놓은 순간",roundi(r.cursor)==r.up)
	if r.down>=0 and r.up>=0:
		label(1069,708,"준비  %d ms"%roundi(1000.*(r.up-r.down)/120.),20,Mint,KO,2)
	var bar=zone("seek",79,739,w,39)
	slab(79,755,w,7,Color(1,1,1,.28),3)
	slab(79,755,maxf(.5,w*pct),7,Lime,3)
	if r.down>=0 and r.up>=0:
		var x0=79+w*float(r.down)/maxf(1.,r.count-1.)
		var x1=79+w*float(r.up)/maxf(1.,r.count-1.)
		line(x0,750,x1,750,Mint,3.)
		line(x0,747,x0,770,Mint,3.)
		line(x1,747,x1,770,Mint,3.)
	line(79+w*hit,743,79+w*hit,774,Warm,3.)
	draw_circle(Vector2(79+w*pct,758),9 if bar else 7,Paper)
	tag("play",79,805,184,"재생   SPACE" if not r.playing else "멈춤   SPACE")
	tag("frameBack",276,805,103,"이전   ,")
	tag("frameNext",390,805,103,"다음   .")
	tag("impact",506,805,141,"타점   I")
	tag("rate",661,805,156,"속도   X")
	label(1515,826,"한 칸  1/120초",20,Soft,Light,2)

func _placement_map(card:Dictionary):
	var x=1386.
	var y=134.
	var w=136.
	var ratio=w/(2.*Round.Flight.SINGLES)
	var h=Round.Flight.BASELINE*ratio
	var x0=x+w*.5
	slab(x-26,y-17,w+52,h+134,Dark,13)
	draw_rect(Rect2(x,y,w,h),Color("20615b"))
	if card.target:
		var lane=Round.TARGET_WIDTH*ratio
		draw_rect(Rect2(x if card.target<0 else x+w-lane,y,lane,h),Color("829c51"))
	draw_rect(Rect2(x,y,w,h),Soft,false,1.5)
	var service=y+h-1.98*ratio
	line(x,service,x+w,service,Soft,1.)
	line(x0,y,x0,service,Soft,1.)
	line(x,y+h,x+w,y+h,Paper,3.)
	var point=Vector2(x0+clampf(card.landing.x*ratio,-w*.5-8,w*.5+8),y+h-clampf(card.landing.z*ratio,-8,h+8))
	draw_circle(point,9,Night)
	draw_circle(point,6,Lime if card.ok and (not card.target or card.placed) else Warm)
	label(x0,y+h+24,"낙하지점" if card.why!="net" else "네트 접촉",18,Paper,KO,1)
	line(x-5,y+h+44,x+w+5,y+h+44,Line)
	label(x+2,y+h+79,"드래그",18,Fog)
	var center=Vector2(x+w-28.,y+h+79.)
	draw_circle(center,25.,Color("1c4645"))
	var vec=Vector2(card.drag.x,-card.drag.y).limit_length(1.)
	if vec.length()>.04:
		var tail=center-vec*10.
		var tip=center+vec*18.
		line(tail.x,tail.y,tip.x,tip.y,Lime,2.5)
		for s in [-1,1]:
			var end=tip-vec.normalized().rotated(.53*s)*8.
			line(tip.x,tip.y,end.x,end.y,Lime,2.5)
	else:draw_circle(center,4,Lime)

# Regular match replay. The overview and timing markers always describe
# the selected return, while the dots follow the exact frame being drawn.
const ReadBlue=Color("74deff")
const ReadPanel=Color(.015,.079,.087,.95)
const VERDICTS={"wrong":"역동작","wait":"상대 대기","central":"중앙 코스","read":"상대가 읽음",
	"off":"읽기 꺼짐","cover":"복식 커버","invalid":"판정 제외","corrected":"동작 철회","pending":"판정 대기"}

func _verdict(s:Dictionary)->String:
	# A missing interception may already be known to the simulation.
	# Never describe an impending fault before it happens on court.
	if s.get("verdict","")=="invalid" and s.get("ended_at",-1.)<0.:return VERDICTS.pending
	return VERDICTS.get(s.get("verdict",""),"첫발 분석")

func _clip_nav(r:Dictionary):
	var y=832 if r.step else 805
	tag("prevTrial",833,y,153,"[   이전 타구")
	label(1042,y+21,"%d / %d"%[r.clip+1,r.clips.size()],20,Paper,KO,1)
	tag("nextTrial",1096,y,153,"다음 타구   ]")

func _match_review(r:Dictionary):
	var a=r.report
	var s=r.step
	var i=roundi(r.cursor)
	var at=r.list[r.anchor].f
	var col=Warm if s.get("verdict","")=="wrong" else ReadBlue
	tag("exitReview",1385,38,170,"돌아가기   R")
	tag("analysis",1190,38,180,"원래 시점   V" if r.detail else "분석 보기   V")
	if not r.detail:return
	if r.ground.size()>1 and r.onset>=0 and i>=r.onset:
		draw_polyline(r.ground,Night,5.,true)
		draw_polyline(r.ground,col,2.6,true)
	var course=signf(s.lane) if absf(s.lane)>Round.Defender.CENTRE else 0.
	var extra="상대가 첫발을 보류했어요"
	if not s.enabled:extra="읽기 꺼짐   ·   추가 이동 없음"
	elif s.verdict=="invalid":
		extra=Round.reason(at.eye.coach.why) if a.ended_at>=0 else "셔틀이 날아가는 중이에요"
	elif s.verdict=="pending":extra="복식 수비 담당이 아직 정해지지 않았어요"
	elif s.verdict=="corrected":extra="상대가 움직임을 거뒀어요"
	elif r.onset>=0:
		extra="몸 이동 %.1f cm   /   복귀 대비 %.1f cm 추가"%[absf(s.body_dx)*100.,absf(s.dx)*100.]
	elif s.cue==0:extra="한쪽으로 향한 준비 동작이 부족했어요"
	elif s.trust_before<.38:extra="같은 준비를 보고도 신중하게 기다렸어요"
	var grip="포핸드" if at.last.side>0 else "백핸드"
	slab(40,24,1129,91,ReadPanel,13)
	slab(40,24,6,91,col,3)
	label(67,53,_verdict(s),29,col,KO,0,148.)
	label(67,88,"%d타  /  %s"%[at.rally,"복식" if at.size==2 else "단식"],18,Fog,Light)
	line(221,43,221,95,Line)
	_route(248,53,"준비",a.shown,Paper)
	_route(382,53,"첫발",signf(s.dx) if r.onset>=0 else 0.,col)
	_route(516,53,"코스",course,Lime)
	label(248,88,extra,19,col,Light,0,383.)
	line(648,43,648,95,Line)
	label(674,53,"내 타점   %.2f m    ·    %s"%[s.height,_timing(at.last.error)],23,Lime,KO,0,304.)
	label(674,88,"%s   %s    /    %d km/h"%[grip,at.eye.note,at.eye.speed],20,Paper,Light)
	line(989,43,989,95,Line)
	label(1078,50,"타점 기준",17,Fog,Light,1)
	label(1078,86,"%+.0f ms"%((frame.clock-s.at)*1000.),30,Paper,Tall,1)
	_court_trace(r,i,col)
	_match_controls(r,i,col)

func _route(x:float,y:float,title:String,direction:float,tint:Color):
	label(x,y,title,22,tint)
	var center=x+70
	if direction==0:
		label(center,y,"중앙" if title=="코스" else "—",18,tint,Light,1)
		return
	line(center-16,y,center+16,y,tint,3.)
	arrow(center+13*direction,y,tint,8.,direction)

func _map_point(origin:Vector2, p:Vector2)->Vector2:
	return origin+Vector2(p.x,-p.y)*30.

func _dot(p:Vector2, radius:float, color:Color):
	draw_circle(p,radius+2.,Night,true,-1,true)
	draw_circle(p,radius,color,true,-1,true)

func _trace(path:PackedVector2Array, origin:Vector2, start:int, stop:int, color:Color, width:float):
	if start>=stop:return
	var points=PackedVector2Array()
	for j in range(start,stop+1,3):points.append(_map_point(origin,path[j]))
	if (stop-start)%3:points.append(_map_point(origin,path[stop]))
	draw_polyline(points,color,width,true)

func _court_trace(r:Dictionary,i:int,col:Color):
	var a=r.report
	var s=r.step
	var x=40. if r.map_left else 1298.
	var origin=Vector2(x+130.,446.)
	var half=30.*(Round.Flight.SINGLES if frame.size==1 else Round.Flight.DOUBLES)
	var depth=30.*Round.Flight.BASELINE
	var bounds=Rect2(origin-Vector2(half,depth),Vector2(2.*half,2.*depth))
	slab(x,195,260,510,ReadPanel,13)
	label(x+21,219,"상대",18,col)
	var result="관찰 중"
	if a.returned_at>=0:result="상대 리턴" if s.get("returned_by",s.id)==s.id else "동료 리턴"
	elif a.ended_at>=0:result="리턴 없음"
	label(x+239,219,result,18,Paper,Light,2)
	draw_rect(bounds,Color("19534e"))
	draw_rect(bounds,Color("8bb7ad"),false,1.5)
	for sign_z in [-1,1]:
		var z=origin.y+sign_z*1.98*30.
		line(origin.x-half,z,origin.x+half,z,Fog,1.)
		line(origin.x,z,origin.x,origin.y+sign_z*depth,Fog,1.)
		if frame.size==2:
			var far=origin.y+sign_z*(depth-.76*30.)
			line(origin.x-half,far,origin.x+half,far,Fog,1.)
			var side=origin.x+sign_z*Round.Flight.SINGLES*30.
			line(side,bounds.position.y,side,bounds.end.y,Fog,1.)
	line(origin.x-half-7,origin.y,origin.x+half+7,origin.y,Paper,3.)
	# Dark trails show the whole recorded exchange. Saturated traces are
	# clipped at the cursor, including when scrubbing backwards.
	var limit=clampi(i,0,a.end)
	_trace(a.cork,origin,0,a.cork.size()-1,Color(Lime,.44),2.5)
	_trace(a.cork,origin,0,limit-r.anchor,Lime,3.5)
	_trace(a.travel,origin,a.start,a.end,Color(col,.5),3.)
	_trace(a.travel,origin,a.start,limit,col,4.)
	if frame.size==2:
		for p in frame.players:
			if p.id==s.id:continue
			_dot(_map_point(origin,Vector2(p.x,p.z)),4.,Fog if p.team else Mint)
	if r.onset>=0:
		var base=_map_point(origin,a.base)
		var target=_map_point(origin,a.travel[r.anchor])
		draw_dashed_line(base,target,Paper,2.,4.)
		draw_arc(base,6.,0,TAU,24,Paper,2.,true)
	if a.recovered_at>=0:
		var turn=_map_point(origin,a.travel[a.recovered_at])
		draw_arc(turn,9.,0,TAU,24,col,2.,true)
	_dot(_map_point(origin,a.travel[limit]),6.,col)
	var impact=_map_point(origin,a.impact)
	draw_arc(impact,9.,0,TAU,24,Lime,2.,true)
	_dot(impact,3.,Lime)
	if i>=r.anchor:_dot(_map_point(origin,a.cork[limit-r.anchor]),4.5,Lime)
	_dot(Vector2(x+24,676),5.,Lime)
	label(x+37,676,"타점",18,Paper)
	draw_arc(Vector2(x+100,676),6.,0,TAU,24,Paper,2.,true)
	label(x+113,676,"복귀 기준",17,Paper,Light)
	_dot(Vector2(x+199,676),5.,col)
	label(x+211,676,"상대",17,Paper,Light)

func _match_controls(r:Dictionary,i:int,col:Color):
	var a=r.report
	slab(0,779,1600,121,ReadPanel)
	var events=[["observed","단서  C",a.observed,Mint],["firstStep","첫발  O",r.onset,col],
		["reverse","반전  F",a.reverse,Paper],
		["impact","타점  I",r.anchor,Lime],["brake_at","제동  B",a.brake_at,Warm],
		["recovered_at","전환  U",a.recovered_at,ReadBlue]]
	var width=1442.
	zone("seek",79,780,width,39)
	slab(79,796,width,7,Color(1,1,1,.25),3)
	var cursor=79.+width*r.cursor/maxf(1.,r.count-1.)
	slab(79,796,maxf(.5,cursor-79.),7,Lime,3)
	if r.down>=0 and r.up>=r.down:
		var x0=79.+width*r.down/maxf(1.,r.count-1.)
		var x1=79.+width*r.up/maxf(1.,r.count-1.)
		line(x0,811,x1,811,Mint,3.)
		line(x0,805,x0,817,Mint,3.)
		line(x1,805,x1,817,Mint,3.)
	for n in events.size():
		var event=events[n]
		var x=40.+256*n
		var idx=event[2]
		var tint=event[3]
		var available=idx>=0
		var active=available and zone(event[0],x,128,242,48)
		slab(x,128,242,48,Color("315a55") if active or i==idx else ReadPanel,8)
		label(x+15,152,event[1],20,tint if available else Fog)
		var time="%+.0f ms"%((r.list[idx].f.clock-r.step.at)*1000.) if available else "—"
		label(x+228,152,time,20,Paper if available else Fog,Light,2)
		if available:
			var mark=79.+width*idx/maxf(1.,r.count-1.)
			line(mark,786,mark,805,tint,3.)
			draw_circle(Vector2(mark,786),4.,tint)
	_dot(Vector2(cursor,799),8.,Paper)
	tag("play",79,832,165,"멈춤   SPACE" if r.playing else "재생   SPACE")
	tag("rate",258,832,119,"× %s   X"%str(r.speed))
	tag("frameBack",391,832,86,"이전   ,")
	tag("frameNext",490,832,86,"다음   .")
	tag("heldAt",592,832,103,"누름  J",r.down==i)
	tag("releasedAt",708,832,103,"놓음  K",r.up==i)
	if r.clips.size()>1:_clip_nav(r)
	tag("end",1322,832,199,"마지막 장면")
