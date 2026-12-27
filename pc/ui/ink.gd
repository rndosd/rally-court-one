extends Node2D
const KO=preload("res://assets/Racket.ttf")
const Light=preload("res://assets/Pretendard-Medium.ttf")
const Italic=preload("res://assets/Sideline.ttf")
const Tall=preload("res://assets/Roster.ttf")
const Badge=preload("res://assets/mark.png")
const Pine=Color("092f31")
const Night=Color("051f23")
const Paper=Color("fffcef")
const Lime=Color("dcf989")
const Warm=Color("ff9666")
const Mint=Color("74d6be")
const Fog=Color("b4cbc1")
const Soft=Color("e2ede5")
const Line=Color(1.,1.,.91,.182)
const Dark=Color(.019,.092,.103,.93)
const WarmInk=Color("92361e")
var boxes:={}
var pointer:=Vector2(-100,-100)
var hover=""
var clicked=""
var page_time=0.
var grad=GradientTexture2D.new()
var styles={}

func _init():
	var g=Gradient.new()
	g.offsets=PackedFloat32Array([0.,.264,.402,.622,1.])
	g.colors=PackedColorArray([Color(.009,.075,.082,.974),Color(.007,.086,.082,.938),Color(.008,.095,.084,.66),Color(.008,.088,.083,.016),Color(.008,.09,.086,.0)])
	grad.gradient=g
	grad.width=1024
	grad.height=4
	grad.fill_to=Vector2(1.,0.)

func label(x:float,y:float,t:String,px:float,c:Color=Paper,font:Font=KO,align:=0,width:=0.)->float:
	var size=roundi(px)
	var length=font.get_string_size(t,HORIZONTAL_ALIGNMENT_LEFT,-1,size).x
	if width>0. and length>width:
		size=maxi(11,floori(px*width/length))
		length=font.get_string_size(t,HORIZONTAL_ALIGNMENT_LEFT,-1,size).x
	if align==1:x-=length*.5
	elif align==2:x-=length
	var pos=Vector2(roundf(x),roundf(y+(font.get_ascent(size)-font.get_descent(size))*.47))
	draw_string(font,pos,t,HORIZONTAL_ALIGNMENT_LEFT,-1,size,c)
	return length

func slab(x:float,y:float,w:float,h:float,c:Color,r:=0,stroke:Color=Color.TRANSPARENT,border:=0):
	if r==0 and not border:
		draw_rect(Rect2(x,y,w,h),c)
		return
	var key=[c,r,stroke,border]
	if not styles.has(key):
		var s=StyleBoxFlat.new()
		s.bg_color=c
		s.set_corner_radius_all(r)
		s.anti_aliasing=true
		s.corner_detail=10
		if border:
			s.border_color=stroke
			s.set_border_width_all(border)
		if styles.size()>90:styles.clear()
		styles[key]=s
	draw_style_box(styles[key],Rect2(x,y,w,h))

func line(x:float,y:float,u:float,v:float,c:Color=Line,w:float=1.5):
	draw_line(Vector2(x,y),Vector2(u,v),c,w,true)

func arrow(x:float,y:float,col:Color,r:=7.,right:=1.):
	line(x-r*.66*right,y-r,x+.37*r*right,y,col,2.8)
	line(x+.37*r*right,y,x-r*.66*right,y+r,col,2.8)

func arrows(x:float,y:float,col:Color,count:int):
	for i in count:arrow(x+i*9.,y,col,8.5)

func zone(id:String,x:float,y:float,w:float,h:float)->bool:
	var b=Rect2(x,y,w,h)
	boxes[id]=b
	return hover==id or clicked==id

func find(pos:Vector2)->String:
	for k in boxes:
		if boxes[k].has_point(pos):return k
	return ""

func key(x:float,y:float,title:String,sz:float=32.,c:Color=Soft,on:=false):
	var w=maxf(sz,Light.get_string_size(title,HORIZONTAL_ALIGNMENT_LEFT,-1,roundi(sz*.49)).x+sz*.54)
	slab(x,y-sz*.44,w,sz*.88,c if on else Color("132f32"),6,c if on else Color("648781"),1)
	label(x+w*.5,y+.25,title,sz*.505,Night if on else c,KO,1)
	return w

func tag(id:String,x:float,y:float,w:float,title:String,default_on=false):
	var active=zone(id,x,y,w,43) or default_on
	slab(x,y,w,43,Lime if active else Dark,9,Color("64877f") if not active else Lime,1)
	label(x+w*.5,y+21,title,19,Night if active else Paper,KO,1,w-18)

func action(id:String,x:float,y:float,w:float,t:String,h:float=62.,main:=false):
	var over=zone(id,x,y,w,h)
	var bg=Lime if main else Color("184141")
	var fg=Night if main else Paper
	if over:
		bg=Paper if main else Color("315a55")
	slab(x,y,w,h,bg,10)
	label(x+24,y+h*.5,t,24,fg,KO,0,w-72)
	arrow(x+w-24,y+h*.5,fg)

func mouse(x:float,y:float,w:float,side:int,ink:Color=Fog,active:Color=Lime):
	var h=w*1.43
	slab(x,y-h*.5,w,h,Color("123533"),roundi(w*.475),ink,2)
	if side!=0:
		var root=x+w*.5
		draw_circle(Vector2(root+w*(-.188 if side>0 else .188),y-h*.233),w*.128,active)
	line(x+w*.5,y-h*.481,x+w*.5,y-h*.055,ink,1.4)
	line(x+1,y-h*.059,x+w-1,y-h*.059,ink,1.4)

func gear(x:float,y:float,c:Color):
	for i in 3:
		var yy=y-9+i*9
		var xx=x+[-6,6,-2][i]
		line(x-14,yy,x+14,yy,c,2.)
		draw_circle(Vector2(xx,yy),3.7,c)
		draw_circle(Vector2(xx,yy),1.35,Night)

func speaker(x:float,y:float,c:Color,mute:bool):
	draw_colored_polygon(PackedVector2Array([Vector2(x-13,y-4),Vector2(x-8,y-4),Vector2(x-1,y-10),Vector2(x-1,y+10),Vector2(x-8,y+4),Vector2(x-13,y+4)]),c)
	if mute:
		line(x+5,y-5,x+14,y+5,c,2.1)
		line(x+5,y+5,x+14,y-5,c,2.1)
	else:
		for r in [7.,12.]:
			draw_arc(Vector2(x-1,y),r,-.8,.8,15,c,2.1,true)

func fraction(n:float,t:String)->String:
	return "—" if n<.0 else "%d %s"%[roundi(n),t]
