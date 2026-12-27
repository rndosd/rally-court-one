extends RefCounted
## The overlay is centred on a 1600 x 900 logical court. Extra width is
## available on both sides. Keep touch centres aligned with web/controls.
const Ink=preload("res://ui/ink.gd")
const Round=preload("res://play/round.gd")
const Dark=Ink.Dark
const Paper=Ink.Paper
const Lime=Ink.Lime
const Mint=Ink.Mint
const Warm=Ink.Warm
const Border=Color(.83,1.,.95,.32)
# Keep the scoring row and thumb controls clear of the striking hand.
const RETURN_STRIP=Rect2(532,784,536,66)
const PAUSE_BOX=Rect2(730,17,140,106)
const FADE_RANGE:=64.

static func score_box(edge:float)->Rect2:
	return Rect2(42.-.83*edge,22,575,112)

static func detail_box(edge:float)->Rect2:
	return Rect2(1055.+.83*edge,22,503,112)

static func coach_box(h,ring_only:=false)->Rect2:
	# The footwork panel is drawn in CSS pixels. Allow for the cutout.
	var w:float=h.touch_width
	var scale:float=w/(1600.+2.*h.edge)
	var height:float=(900.+2.*h.vertical_edge)*scale
	var top:=maxf(.18*height,.5*height-.1975*w+6.)
	var ring:=clampf(height*.18,52.,78.)
	var left:float=h.coach_left if h.coach_left>=0. else maxf(49.,w*.04)
	var width:=ring+(10. if ring_only else 97.)
	return Rect2(left/scale-h.edge,top/scale-h.vertical_edge,width/scale,(ring+12.)/scale)

# Keep the target and the player's feet in place when only the caption
# would cover the shuttle. Leave a small margin before restoring either.
static func coach_visibility(h,previous:String)->String:
	if clearance(h,coach_box(h))>=(.60 if previous=="" else .82):return ""
	if clearance(h,coach_box(h,true))>=(.82 if previous=="fade" else .60):return "ring"
	return "fade"

static func focus_radius(size:float,press:float)->float:
	return clampf(size+9.,18.,58.)+12.*smoothstep(.042,.51,press)

static func arrow_center(cork:Vector2,way:int,radius:float,screen:Rect2)->Vector2:
	# Keep the direction on the same axes as the left thumb even if the
	# marker has to sit beside the ring or at the edge of the view.
	var axis:=Vector2.UP.rotated(way*PI/4.)
	var room:=screen.grow(-34.)
	var reach:=radius+37.5
	var center:=cork+axis*reach
	var point:=center.clamp(room.position,room.end)
	if point.distance_to(cork)>=reach-4.:return point
	# The normal side is clipped. Prefer the side facing the court.
	var inward:=(screen.get_center()-cork).normalized()
	return (cork+inward*reach).clamp(room.position,room.end)

# Measure in the same logical plane as the projected shuttle. Only use the
# current sample. An arc and its arrow need more room than a bare shuttle.
static func clearance(h,box:Rect2)->float:
	var f=h.frame
	if f.phase!="play" or f.receiver!=0 or f.eye.auto:return 1.
	var p:Vector2=h.cork_pos
	var room:=clampf(h.cork_size+23.,34.,72.)
	var gap:=p.distance_to(p.clamp(box.position,box.end))-room
	if h.step_way>=0 and f.cue!=null:
		var rect:Rect2=h.screen()
		var radius:=focus_radius(h.cork_size,f.cue.press) if rect.has_point(p) else 32.
		var mark:=arrow_center(p,h.step_way,radius,rect)
		gap=minf(gap,mark.distance_to(mark.clamp(box.position,box.end))-35.)
	return smoothstep(0.,FADE_RANGE,gap)

static func feedback(f:Dictionary)->bool:
	return f.phase=="play" and f.receiver==1 and f.last!=null and not f.last.is_empty() and f.last.player==0 and f.eye.age<.85

# Fade the repeated instruction in place. Keep the button, ring and
# footwork signals intact. Limit the number of cached background styles.
static func caption_room(h,box:Rect2)->float:
	var alpha:=clearance(h,box)
	for spot:Vector3 in h.sight:
		var p:=Vector2(spot.x,spot.y)
		var gap:=p.distance_to(p.clamp(box.position,box.end))-spot.z
		alpha=minf(alpha,smoothstep(0.,FADE_RANGE,gap))
	return snappedf(alpha,.125)

static func _caption(h,text:String,at:float,tint:Color,compact:bool,protect:bool):
	var box:=Rect2(490,at-44,520,88) if compact else Rect2(429,at-44,682,88)
	var alpha:=caption_room(h,box) if protect else 1.
	if alpha==0.:return
	h.slab(box.position.x,box.position.y,box.size.x,88,Color(Dark,Dark.a*alpha),27)
	h.label(box.get_center().x,at,text,39,Color(tint,alpha),h.KO,1,box.size.x-42)

# A compact phone may have no gap between its two fixed-size thumb pads.
# On those screens use the space below the score, away from the cork.
static func _thumb_y(h,y:float)->float:
	if h.touch_width>=472.:return y
	return 362. if h.cork_pos.y<290. else 211.

# The lower caption gives just the next action. Use the stance from
# the stick brake. Fast returns can be queued while the feet catch up.
# A small drift while running can put a borderline body shot on one
# side. Suggest the safer grip without restricting either button.
static func grip_hint(f:Dictionary)->int:
	var c:Dictionary=f.cue
	if c.both and absf(c.x-f.players[0].x)<=Round.body_half_width(c.height)-.075:return 0
	return c.side

static func _next_action(f:Dictionary,way:int,lead:float)->String:
	# The early booking window is optional. Give the tap instruction
	# only when the button and the ring both signal the same action.
	if f.cue.press>lead:
		return "왼손 스틱을 화살표 쪽으로" if way>=0 else ""
	var side:=grip_hint(f)
	if way>=0:
		if side==0:return "왼손 밀며 한쪽만 탭"
		return "왼손 밀며 백핸드 탭" if side<0 else "왼손 밀며 포핸드 탭"
	if side==0:return "둘 중 하나만 탭"
	return "백핸드 한 번 탭" if side<0 else "포핸드 한 번 탭"

static func draw_live(h):
	var f=h.frame
	var e=f.eye
	var cue=f.cue
	var incoming=f.phase=="play" and f.receiver==0
	var mine=incoming and cue!=null and cue.player==0
	var spent:bool=mine and h.touch_assist and not e.held and not h.tap_ready
	if mine and not spent and f.players[0].act==null and (h.options.hints or e.warmup):
		h._focus(cue,e)
	if h.portrait:
		if e.held:_aim(h,e)
		return
	# The timing ring and gesture remain live even if all buttons are unchanged.
	var struck:=feedback(f)
	h.refresh_controls([h.edge,h.points,h.touch_assist,h.pending_tap,h.active_side,e.auto,
		f.phase,f.size,f.score[0],f.score[1],h.jump_visible(),mine,e.held,e.pending,
		e.practice,e.warmup,e.tries,e.wins,e.level,e.target,e.won_mask,e.placed_mask,
		f.last.at if struck else -1.])
	if f.phase in ["point","end"]:
		_result(h,f,e)
		return
	if mine and h.booked and h.options.hints:
		var msg:String="예약  ·  왼손은 화살표 쪽" if h.step_way>=0 else e.intent+" 예약"
		var at:=_thumb_y(h,806. if h.cork_pos.y<646. else 224.)
		_caption(h,msg,at,Mint,true,not e.auto and Round.pace_index(e.level)<2)
		return
	if e.held:
		_aim(h,e)
		return
	# The return label used to cover the knuckles just as the stroke
	# crossed the body. Show the actual shot in the existing corner panel.
	if struck or spent or (mine and f.players[0].act!=null):return
	if not e.auto or not h.touch_assist:
		# Leave room on both sides for the two independent thumb controls.
		var hint=("왼손 이동   ·   오른손 탭으로 서브" if not e.auto else "오른손 탭으로 서브") if e.pending else ""
		if mine:hint="탭  블록   ·   위  띄우기   ·   아래  공격" if h.touch_assist else "연두색 원에서 놓기"
		elif f.phase=="play" and f.receiver==0:hint="파트너 수비"
		var coached:bool=not e.auto and h.touch_assist and h.options.hints and Round.pace_index(e.level)<2
		if coached and mine:hint=_next_action(f,h.step_way,h.tap_lead)
		if coached and e.pending:hint="오른손으로 서브"
		if hint and h.touch_width<568.:
			if not coached:
				if e.pending and not e.auto:hint="왼손 이동 · 오른손 탭 서브"
				elif mine and h.touch_assist:hint="탭 블록 · 위 띄우기 · 아래 공격"
			var y:=_thumb_y(h,224. if coached and mine and h.cork_pos.y>646. else 806.)
			_caption(h,hint,y,Lime,true,coached and mine)
		elif hint:
			var y:=224. if coached and mine and h.cork_pos.y>646. else 806.
			_caption(h,hint,y,Lime,false,coached and mine)
		return
	var text="콕이 올 때 탭   ·   좌우로 코스 조절" if h.touch_assist else "콕 쪽을 눌러 좌우 조준   ·   연두색에 놓기"
	var sub="위로 띄우기  ·  정면 블록 / 드라이브  ·  아래 공격 / 짧게"
	var tint=Lime
	if e.pending:
		text="탭으로 서브   ·   올 때 탭   ·   좌우로 코스" if h.touch_assist else "탭으로 서브   ·   좌우로 코스 조절"
	elif f.phase=="serve" and not e.practice:
		text="서브 중" if e.serving else ("파트너 서브" if f.server==0 else "상대 서브")
	elif h.pending_tap:text="자동 타격 준비"
	elif e.warmup and e.tries<3 and (incoming or f.phase=="serve"):
		var action="올 때 탭" if h.touch_assist else "연두색 원에서 놓기"
		text=["오른쪽 콕   ·   "+action,"왼쪽 콕   ·   "+action,"오른쪽을 누르고 왼쪽으로 밀기"][e.tries]
	elif incoming and f.size==2 and not f.players[0].lead:text="파트너 수비"
	elif f.phase=="play" and f.receiver!=0:text="상대 수비"
	if f.phase=="play" and f.receiver==1:
		_return_notice(h,text,43,tint)
		return
	_banner(h,text,sub,tint)

static func _return_notice(h,text:String,size:int,tint:Color):
	var r:=RETURN_STRIP
	h.slab(r.position.x,r.position.y,r.size.x,r.size.y,Dark,24)
	h.label(r.get_center().x,r.get_center().y,text,size,tint,h.KO,1,r.size.x-40.)

static func _banner(h,text:String,sub:String,tint:Color,y:=706):
	h.slab(332,y,936,157,Dark,30)
	h.label(800,y+44,text,45,tint,h.KO,1,887)
	h.label(800,y+111,sub,38,Paper,h.KO,1,887)

static func draw_controls(h,pad):
	var mine=h.frame.phase=="play" and h.frame.receiver==0 and h.frame.cue!=null and h.frame.cue.player==0
	var f=h.frame
	var e=f.eye
	var rect:=PAUSE_BOX
	pad.slab(rect.position.x,rect.position.y,rect.size.x,rect.size.y,Dark,24,Border,2)
	for x in [779,807]:pad.slab(x,48,14,44,Paper,3)
	if f.phase in ["point","end"]:
		return
	if not e.auto or not h.touch_assist:return
	var span=625.+h.edge*.65
	if h.jump_visible():
		var x=1449.+h.edge*.65
		pad.slab(x-100,572,200,110,Dark,44,Border,2)
		pad.label(x,627,"점프",42,Paper,h.KO,1)
	for side in [-1,1]:
		var x=800.+side*span
		var pressed=(h.pending_tap or e.held) and h.active_side==side
		var title="백핸드" if side<0 else "포핸드"
		if h.touch_assist and not pressed:title="탭"
		if e.pending:title="서브"
		if pressed and e.pending:title="준비"
		pad.slab(x-132,709,264,142,Lime if pressed else Dark,58,Mint if mine else Border,3)
		if pressed and not e.pending:
			pad.label(x,754,title,43,Ink.Night,h.KO,1)
			pad.label(x,804,"자동 그립" if h.touch_assist else "연두색에 놓기",31,Ink.Night,h.KO,1,218)
		else:pad.label(x,780,title,46,Ink.Night if pressed else Paper,h.KO,1)

static func draw_scores(h,pad):
	var f=h.frame
	var e=f.eye
	var rect:=score_box(h.edge)
	var left:=rect.position.x
	pad.slab(left,rect.position.y,rect.size.x,rect.size.y,Dark,25)
	if e.practice:
		var total=3 if e.warmup else 10
		var turn=mini(total,e.tries+int(f.phase not in ["point","end"]))
		pad.label(left+26,67,"첫 세 구" if e.warmup else ("코스 도전" if e.target else "10구 훈련"),40,Paper)
		pad.label(left+548,67,"%d / %d구"%[turn,total],47,Lime,h.KO,2)
		for i in total:
			var color=Border
			if i<e.tries:
				var mask=e.placed_mask if e.target and (not e.warmup or i==2) else e.won_mask
				color=Mint if mask&(1<<i) else Warm
			elif i==e.tries and f.phase not in ["point","end"]:color=Lime
			var stride=529./total
			pad.slab(left+25+i*stride,106,stride-7,9,color,4)
	else:
		pad.label(left+27,78,"우리" if f.size==2 else "나",40,Paper)
		pad.label(left+188,78,str(f.score[0]),75,Lime,h.Tall,1)
		pad.line(left+264,78,left+300,78,Border,6.)
		pad.label(left+371,78,str(f.score[1]),75,Paper,h.Tall,1)
		pad.label(left+548,78,"상대",40,Paper,h.KO,2)

static func draw_details(h,pad):
	var f=h.frame
	var e=f.eye
	var rect:=detail_box(h.edge)
	var right:=rect.end.x
	var mode="간편" if h.touch_assist else "수동"
	if not e.auto:mode="이동 보조" if h.touch_assist and Round.pace_index(e.level)<2 else "직접 이동"
	var detail=("단식" if f.size==1 else "복식")+"  ·  %d점"%h.points
	if e.practice:
		detail="리턴 %d회"%e.wins
		if e.target:detail=("왼쪽" if e.target<0 else "오른쪽")+" 75 cm"
	pad.slab(rect.position.x,rect.position.y,rect.size.x,rect.size.y,Dark,25)
	if feedback(f):
		var side="백핸드" if f.last.side<0 else "포핸드"
		if f.last.kind=="serve":side=mode
		pad.label(right-430,78,side,37,Mint,h.KO,1,136)
		pad.line(right-357,44,right-357,112,Border,2.)
		pad.label(right-177,53,e.note,37,Paper,h.KO,1,313)
		pad.label(right-177,100,"%d km/h"%e.speed,42,Lime,h.KO,1,313)
		return
	pad.label(right-430,53,mode,32,Mint,h.KO,1,136)
	pad.label(right-430,100,Round.pace_name(e.level),37,Lime,h.KO,1,130)
	pad.line(right-357,44,right-357,112,Border,2.)
	pad.label(right-177,78,detail,42,Paper,h.KO,1,313)

static func miss_hint(e:Dictionary,missed_step:="")->String:
	if Round.pace_index(e.level)==2:return ""
	if e.card.get("stretched",false):return "네트 · 먼저 이동 후 탭"
	if not e.card.get("reception",false):return ""
	# The match knows about accepted presses, not when a finger actually
	# touched the glass. Give a next action without inferring intent.
	if e.card.why=="tangle":return ""
	if e.response<0.:return "‘지금 탭’에 한 번 누르기"
	match e.card.why:
		"side":
			if e.card.get("grip",0)<0:return "왼쪽 백핸드로 탭"
			if e.card.get("grip",0)>0:return "오른쪽 포핸드로 탭"
		"far":return missed_step if missed_step else "화살표가 뜨면 바로 이동"
		"early":return "조금 늦게 탭"
		"late":return "조금 일찍 탭"
	return ""

static func _result(h,f,e):
	var ok=f.dead.winner==0
	var text="우리 득점" if ok else "상대 득점"
	var sub="%d  –  %d   ·   %d타 랠리"%[f.score[0],f.score[1],f.rally]
	if e.practice and e.card:
		var c=e.card
		ok=c.ok
		text="리턴 성공" if ok else "리턴 실패"
		sub=h._timing(c.error) if ok else Round.reason(c.why)
		if ok and e.target:
			ok=c.placed
			text="코스 적중" if ok else "리턴 성공   ·   코스 빗나감"
		if c.response>=0.:sub+="   ·   첫 입력 %d ms"%roundi(1000.*c.response)
		if e.adaptive:sub+="   ·   속도 %d"%e.level
	elif not ok:
		var tip:=miss_hint(e,h.missed_step) if h.touch_assist and h.options.hints else ""
		if tip:
			sub=text+"   ·   "+sub
			text=tip
		else:sub+="   ·   "+Round.reason(e.card.get("why",""))
	# Both DOM grips are still visible during the point break.
	var above:bool=(h.touch_width<720. or h.vertical_edge>0.) and (not e.auto or not h.touch_assist)
	_banner(h,text,sub,Lime if ok else Warm,260 if above else 706)

# Side view of the selected stroke. These are icon slopes, never a
# calculated launch angle, target, projected landing or predicted result.
const PITCH={"하이 클리어":-.65,"언더 클리어":-.82,"드라이브":0.,"블록":0.,
	"살짝 넘기기":-.19,
	"스매시":.55,"드롭":.22,"짧게":-.21,"헤어핀":-.26}

static func _pitch(h,center:Vector2,angle:float):
	var axis=Vector2.RIGHT.rotated(angle)
	var tail=center-axis*65.
	var tip=center+axis*65.
	h.line(tail.x,tail.y,tail.x+128.,tail.y,Border,4.)
	if angle!=0.:
		h.draw_arc(tail,43.,minf(0.,angle),maxf(0.,angle),12,Mint,5.,true)
	h.draw_circle(tail,10.,Paper,true,-1,true)
	h.draw_line(tail,tip-axis*9.,Lime,9.,true)
	var root=tip-axis*28.
	var wing=axis.orthogonal()*18.
	h.draw_colored_polygon(PackedVector2Array([tip,root+wing,root-wing]),Lime)

static func _aim(h,e):
	# Left is the actual finger input. The separate side-view symbol
	# follows only the intent selected by the gameplay code.
	var axis=Vector2(e.aim.x,0. if e.pending else -e.aim.y)
	if absf(axis.x)<.095:axis.x=0.
	if absf(axis.y)<.13:axis.y=0.
	var intent:String="서브" if e.pending else e.get("intent","")
	if intent.is_empty():
		intent="띄우기" if axis.y<0. else ("공격 / 짧게" if axis.y>0. else "정면")
	var serving=intent=="서브"
	if serving:axis.y=0.
	var course="기본" if axis.x==0. else ("오른쪽" if axis.x>0. else "왼쪽")
	if not e.auto or not h.touch_assist:
		var y:=_thumb_y(h,778. if h.cork_pos.y<629. else 223.)
		h.slab(490,y-61,520,122,Dark,23)
		h.label(750,y-13,course+"  ·  "+intent,42,Lime,h.KO,1,478)
		h.slab(544,y+25,412,13,Border,6)
		if e.charge>0.:h.slab(544,y+25,412*e.charge,13,Mint,6)
		return
	# Move the whole strip above a low incoming cork, clear of both
	# the focus ring and the pause / score row. No camera offset needed.
	var y=775.
	if Rect2(334,684,932,182).grow(90.).has_point(h.cork_pos):y=250.
	h.slab(334,y-91,932,182,Dark,32,Border,2)
	var center=Vector2(434,y)
	h.draw_circle(center,70.,Ink.Pine)
	h.line(375,y,493,y,Border,4.)
	if not serving:h.line(434,y-59,434,y+59,Border,4.)
	var p=center+axis*52.
	h.draw_line(center,p,Mint,7.,true)
	h.draw_circle(p,13.,Mint,true,-1,true)
	h.label(530,y-34,course,48,Mint,h.KO,0,135)
	h.line(687,y-57,687,y-10,Border,3.)
	h.label(716,y-34,intent,56,Lime,h.KO,0,327)
	if serving:
		h.label(530,y+38,"좌우로 코스를 정하고 놓기",40,Paper,h.KO,0,681)
		return
	h.label(530,y+38,"힘",40,Paper)
	var amount=clampf(e.charge,0.,1.)
	h.slab(595,y+26,432,24,Border,10)
	if amount>0.:h.slab(595,y+26,maxf(3.,432.*amount),24,Mint,10)
	if intent in ["드롭","스매시"]:
		var mark=595.+432.*Round.TOUCH_SMASH
		h.line(mark,y+20,mark,y+56,Paper,5.)
	if PITCH.has(intent):
		_pitch(h,Vector2(1149,y),PITCH[intent])
	else:
		h.label(1149,y,"조준",39,Paper,h.KO,1)
