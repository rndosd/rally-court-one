extends RefCounted
## Landscape touch menus. The visible face is inset from its tap area.
const Ink=preload("res://ui/ink.gd")
const Round=preload("res://play/round.gd")
const Paper=Ink.Paper
const Lime=Ink.Lime
const Mint=Ink.Mint
const Night=Ink.Night
const Dark=Color(.015,.095,.098,.95)
const Tile=Color("174440")
const Border=Color(.79,.98,.90,.30)
const Muted=Color("c1dbd5")
const H=184.

static func draw_page(h)->bool:
	match h.page:
		"home":_home(h)
		"pause":_pause(h)
		"guide":_guide(h)
		"options":_options(h)
		"score":_score(h)
		"review":_review(h)
		_:return false
	return true

static func _button(h,id:String,x:float,y:float,w:float,text:String,strong:=false):
	var active=h.zone(id,x,y,w,H)
	var fill=Paper if active else (Lime if strong else Dark)
	h.slab(x,y+14,w,H-28,fill,26,Border,2)
	h.label(x+w*.5,y+92,text,47,Night if strong or active else Paper,h.KO,1,w-36)

static func _toggle(h,id:String,x:float,y:float,w:float,text:String,on:bool):
	var active=h.zone(id,x,y,w,H)
	h.slab(x,y+12,w,H-24,Tile if active else Dark,26,Border,2)
	h.label(x+34,y+92,text,42,Paper,h.KO,0,w-192)
	var a=x+w-138
	h.slab(a,y+60,108,64,Lime if on else Color("50716e"),32)
	h.draw_circle(Vector2(a+(76 if on else 32),y+92),23,Night if on else Paper,true,-1,true)

static func _play(h,id:String,x:float,y:float,w:float,title:String,sub:String,primary:=false):
	var active=h.zone(id,x,y,w,H)
	var ink=Night if active or primary else Paper
	var accent=Ink.Pine if active or primary else Mint
	h.slab(x,y+8,w,H-16,Paper if active else (Lime if primary else Dark),24,Border,2)
	h.label(x+38,y+63,title,58,ink,h.KO,0,w-130)
	h.label(x+40,y+124,sub,33,accent,h.Light,0,w-118)
	var p=Vector2(x+w-62,y+92)
	if primary:
		h.draw_circle(p,33,Night,true,-1,true)
		h.draw_colored_polygon(PackedVector2Array([p+Vector2(-9,-15),p+Vector2(14,0),p+Vector2(-9,15)]),Lime)
	else:
		h.line(p.x-5,p.y-16,p.x+11,p.y,ink,6.)
		h.line(p.x+11,p.y,p.x-5,p.y+16,ink,6.)

static func _tools(h):
	for i in 3:
		var x=948.+201*i
		var id=["guide","settings","mute"][i]
		var on=h.zone(id,x,20,196,H)
		var c=Lime if on else Paper
		var cx=x+98
		h.slab(x+8,39,180,146,Dark,25,Border,2)
		h.draw_set_transform(Vector2(cx,86),0.,Vector2.ONE*1.9)
		if i==0:
			h.draw_arc(Vector2.ZERO,14.,0.,TAU,36,c,2.,true)
			h.label(0,0,"?",22,c,h.KO,1)
		elif i==1:h.gear(0.,0.,c)
		else:h.speaker(0.,0.,c,h.options.mute)
		h.draw_set_transform(Vector2.ZERO)
		h.label(cx,148,["조작법","설정","소리 끔" if h.options.mute else "소리 켬"][i],35,c,h.KO,1)

static func _rule(points:int)->String:
	return "21점제  ·  듀스 2점 차  ·  30점 상한" if points==21 else "%d점 선취"%points

# The entire segment is tappable, including the padding around its face.
# Keep the next game's selection independent of the round in progress.
static func _pace(h,x:float,y:float,width:float,height:float):
	var selected=Round.pace_index(h.options.level)
	var step=width/3.
	for i in 3:
		var left=x+step*i
		var on=h.zone("pace"+str(i),left,y,step,height)
		var current=i==selected
		var fill=Paper if on else (Lime if current else Tile)
		h.slab(left+4,y+5,step-8,height-10,fill,20,Border,2)
		var title=Round.pace_name(Round.PACE_LEVELS[i])
		h.label(left+step*.5,y+height*.5,title,42,Night if current or on else Paper,h.KO,1,step-22)

static func _home(h):
	h.backdrop()
	h.draw_texture_rect(h.Badge,Rect2(57,36,60,60),false)
	h.label(134,66,"R A L L Y",39,Paper,h.Tall)
	h.line(286,48,286,85,Border,3.)
	h.label(312,66,"1인칭 배드민턴",34,Muted)
	var width=h.label(51,167,"COURT",134,Paper,h.Italic)
	h.label(73+width,167,"ONE",134,Lime,h.Italic)
	_tools(h)
	h.slab(618,214,492,180,Dark,26,Border,2)
	h.label(864,245,"경기 난이도",36,Paper,h.KO,1)
	_pace(h,627,269,474,120)
	_play(h,"quick0",56,268,548,"단식 경기","컴퓨터와 1 대 1",true)
	_play(h,"quick1",56,466,548,"복식 경기","2 대 2    ·    컴퓨터와 한 팀")
	_button(h,"quick2",56,664,267,"10구 훈련")
	_button(h,"quickTarget",337,664,267,"코스 도전")
	var active=h.zone("points",618,664,492,H)
	h.slab(618,678,492,156,Tile if active else Dark,26,Border,2)
	h.label(645,725,"목표 점수",38,Paper)
	h.label(855,725,"%d점"%h.points,45,Lime,h.KO,1)
	h.slab(960,696,126,61,Lime,21)
	h.label(1023,726,"변경",34,Night,h.KO,1)
	h.label(864,794,_rule(h.points),34,Muted,h.KO,1,453)
	_play(h,"warmup",1164,268,380,"첫 세 구","처음이라면")
	_play(h,"demo",1164,466,380,"시범 보기","도중에 이어 치기")
	_toggle(h,"directMove",1124,664,420,"직접 이동",h.direct_move)

static func _pause(h):
	h.draw_rect(h.screen(),Color(.008,.05,.05,.34))
	h.backdrop()
	var e=h.frame.eye
	var title=("첫 세 구" if e.warmup else ("사이드라인 도전" if e.target else "10구 훈련")) if e.practice else ("단식 경기" if h.frame.size==1 else "복식 경기")
	h.label(56,86,"잠시 멈춤",75,Paper)
	if e.practice:h.label(60,171,title+"   /   "+Round.pace_name(e.level),42,Mint)
	else:
		h.label(455,86,"%d  –  %d"%h.frame.score,72,Lime,h.KO,1)
		h.label(60,171,title+"   /   "+Round.pace_name(e.level)+"   /   "+_rule(h.points),41,Mint,h.KO,0,854)
	_tools(h)
	_button(h,"resume",56,261,548,"계속하기",true)
	if h.can_review:_button(h,"review",56,460,548,"타점 복기")
	_button(h,"restart",56,659,548,"처음부터" if e.practice else "다시 대결")
	if not e.practice:_toggle(h,"directMove",1124,261,420,"직접 이동",h.direct_move)
	_toggle(h,"touchAssist",1124,460,420,"이동·타이밍" if h.direct_move and not e.practice else "간편 조작",h.touch_assist)
	_button(h,"home",1124,659,420,"메인으로")

static func _panel(h,title:String):
	h.draw_rect(h.screen(),Color(.003,.046,.048,.72))
	h.slab(22,20,1556,860,Color("082e2e"),36,Border,2)
	h.label(79,124,title,64,Paper)
	_button(h,"back",1290,34,240,"닫기",true)

static func _guide(h):
	_panel(h,"조작법")
	_toggle(h,"directMove",803,34,454,"직접 이동",h.direct_move)
	var guide=[
		["서브와 코스","탭으로 서브해요. 좌우로 코스, 누른 시간으로 세기 조절."],
		["간편 조작","콕이 올 때 탭하면 그립과 타이밍은 자동이에요."],
		["위로 밀기","높은 콕은 하이 클리어로 높고 멀리 보내요."],
		["위로 · 낮은 콕","짧게 눌러 살짝 넘기고, 길게 눌러 언더 클리어."],
		["정면","짧게 눌러 속도를 죽이는 블록, 길게 눌러 드라이브."],
		["아래로 밀기","높은 콕은 살짝 눌러 드롭, 길게 눌러 스매시."],
		["아래 · 낮은 콕","짧게 보내거나 네트 앞에서 헤어핀을 노려요."]]
	if not h.touch_assist:
		guide[1]=["수동 조작","왼쪽 백핸드, 오른쪽 포핸드. 연두색 원에서 놓기."]
	if h.direct_move:
		guide[0]=["경기 이동","왼손 스틱으로 이동해요. 화살표는 발을 옮길 방향이에요."]
		if h.touch_assist:
			guide[0]=["왼손 이동","흰 발을 원에 맞춰요. 마지막 한 걸음은 도와줘요."]
			guide[1]=["오른손","빛나는 버튼을 한 번 탭해요. 예약되면 기다려요."]
	for i in guide.size():
		var y=262.+91*i
		h.line(82,y-45,1520,y-45,Border,2.)
		h.label(86,y,"%02d"%(i+1),45,Mint,h.Tall)
		h.label(194,y,guide[i][0],42,Lime,h.KO,0,262)
		h.label(477,y,guide[i][1],42,Paper,h.KO,0,1041)

static func _options(h):
	_panel(h,"설정")
	_button(h,"restore",862,34,390,"기본값 복원")
	if h.can_reset_read:_button(h,"resetRead",412,34,408,"상대 기억 초기화")
	var rows=[["assist","이동·타이밍" if h.direct_move else "간편 조작"],["hints","타점 힌트"],["stable","안정 시점"],
		["reading","상대 읽기"],["clear","먼 콕 강조"],["adaptive","맞춤 속도"],
		["mute","음소거"]]
	for i in rows.size():
		var option=rows[i][0]
		var enabled=h.touch_assist if option=="assist" else h.options[option]
		var id="touchAssist" if option=="assist" else "opt_"+option+("1" if enabled else "0")
		_toggle(h,id,65.+496.*(i%3),238.+205.*floorf(i/3.),477,rows[i][1],enabled)
	h.slab(561,648,477,184,Dark,26,Border,2)
	h.label(799,680,"다음 경기 난이도",36,Paper,h.KO,1)
	_pace(h,567,705,465,120)
	# Keep fine adjustment available beside the three presets.
	var x=1057.
	h.slab(x,660,477,160,Dark,26,Border,2)
	h.label(x+238,699,"세부 속도",34,Mint,h.KO,1)
	h.label(x+238,765,str(h.options.level),64,Paper,h.Tall,1)
	for i in 2:
		var active=h.zone("less" if i==0 else "more",x+239*i,648,238,H)
		var cx=x+(68 if i==0 else 409)
		h.draw_circle(Vector2(cx,740),45,Paper if active else Tile,true,-1,true)
		h.label(cx,738,"−" if i==0 else "+",57,Night if active else Lime,h.KO,1)
	if h.message and h.message.contains("기억"):
		h.slab(332,58,930,133,Dark,28)
		h.label(797,124,h.message,40,Lime,h.KO,1,900)

static func _score(h):
	var f=h.frame
	var e=f.eye
	h.draw_rect(h.screen(),Color(.006,.071,.075,.89))
	var title=("첫 세 구 완료" if e.warmup else ("사이드라인 도전" if e.target else "10구 훈련 완료")) if e.practice else ("승리" if f.winner==0 else "패배")
	h.label(65,110,title,67,Paper,h.KO,0,510)
	if e.practice:
		h.label(665,111,Round.pace_name(e.level),43,Mint,h.KO,1)
		var total=3 if e.warmup else 10
		h.label(1535,76,"리턴 성공   %d / %d"%[e.wins,total],53,Lime,h.KO,2)
		h.label(1535,152,"코스 적중   %d / 10"%e.placed if e.target and not e.warmup else "공을 골라 타점을 다시 보세요",38,Muted,h.Light,2)
		var width=477. if e.warmup else 280.
		for i in mini(total,e.summary.size()):
			var c=e.summary[i]
			var x=64.+(i%5)*(width+18.)
			var y=321. if e.warmup else 227.+201.*floorf(i/5.)
			var on=h.zone("trial"+str(i),x,y,width,H)
			var ok=c.placed if c.get("target",0) else c.ok
			var reason=h._timing(c.error) if c.ok else Round.reason(c.why)
			if c.ok and c.get("target",0):reason="코스 적중" if c.placed else "빗나감"
			h.slab(x,y,width,H,Tile if on else Dark,22,Border,2)
			h.label(x+width*.5,y+52,"%02d"%(i+1),54,Mint,h.Tall,1)
			h.label(x+width*.5,y+127,reason,40,Lime if ok else Ink.Warm,h.KO,1,width-20.)
	else:
		h.label(65,194,("단식" if f.size==1 else "복식")+"   /   "+Round.pace_name(e.level)+"   /   "+_rule(h.points),41,Mint,h.KO,0,1450)
		h.label(1534,110,"우리 팀   %d   –   %d   상대 팀"%f.score if f.size==2 else "나   %d   –   %d   컴퓨터"%f.score,60,Lime,h.KO,2)
		var stats=[["최장 랠리",f.best,"타"],["스매시",f.stats.smash,"회"],["정타",f.stats.perfect,"회"],["헛스윙",f.stats.miss,"회"]]
		for i in 4:
			var x=244.+370*i
			h.label(x,327,stats[i][0],44,Mint,h.KO,1)
			h.label(x,458,str(stats[i][1])+stats[i][2],70,Paper,h.KO,1)
			if i>0:h.line(x-185,300,x-185,480,Border,2.)
		h.label(590,594,"다음 대결 난이도",40,Paper,h.KO,2)
		_pace(h,629,534,723,120)
	_button(h,"restart",64,660,477,"한 번 더" if e.practice else "다시 대결",true)
	if e.warmup:_button(h,"practice",561,660,477,"10구 훈련")
	elif h.can_review:_button(h,"review",561,660,477,"타점 복기")
	_button(h,"home",1058,660,477,"메인으로")

static func _review(h):
	var r=h.replay_info
	var step=r.step
	var title="타점 복기" if r.made else "수비 복기"
	var detail="콕 높이  %.2f m"%h.frame.ball.p.y
	if r.trial>=0:
		title="%d / %d구"%[r.trial+1,r.trials]
		detail=h._timing(r.result.error) if r.result.ok else Round.reason(r.result.why)
		if r.result.get("target",0) and r.result.ok:
			detail+="   ·   "+("코스 적중" if r.result.placed else "코스 빗나감")
	elif step:
		title="타점  %.2f m"%step.height
		detail="상대 대기" if step.enabled else "읽기 꺼짐"
		if step.first>=0.:
			detail="첫발   %s %.0f ms 전"%["오른쪽" if step.dx>0. else "왼쪽",(step.at-step.first)*1000.]
			if step.get("verdict","")=="wrong":detail+="   ·   역동작"
	h.slab(41,38,962,119,Dark,22)
	h.label(74,97,title,43,Lime,h.KO,0,305)
	h.label(413,97,detail,38,Paper,h.KO,0,555)
	_button(h,"exitReview",1246,5,309,"돌아가기",true)
	h.draw_texture_rect(h.bg_tex,Rect2(0,507,1600,393),false)
	var t=maxf(1.,r.count-1.)
	var cursor=79.+1442.*r.cursor/t
	h.zone("seek",43,562,1514,122)
	h.slab(45,591,1510,77,Dark,22)
	h.slab(79,624,1442,11,Border,5)
	h.slab(79,624,maxf(.5,cursor-79.),11,Lime,5)
	for i in [r.down,r.up,r.onset,r.anchor]:
		if i>=0:
			var x=79.+1442.*i/t
			h.line(x,609,x,650,Ink.Warm if i==r.anchor else Mint,6.)
	h.draw_circle(Vector2(cursor,629),19,Paper,true,-1,true)
	var buttons=[["play","멈춤" if r.playing else "재생"],["rate","×"+str(r.speed)]]
	if r.down>=0:buttons.append(["heldAt","누름"])
	if r.up>=0:buttons.append(["releasedAt","놓음"])
	if r.onset>=0:buttons.append(["firstStep","첫발"])
	buttons.append(["impact","타점" if r.made else "수비"])
	if r.trial>=0:buttons.append_array([["prevTrial","이전 공"],["nextTrial","다음 공"]])
	var span=1520./buttons.size()
	for i in buttons.size():
		var b=buttons[i]
		_button(h,b[0],48.+i*span,685,span-16,b[1],b[0]=="impact")
