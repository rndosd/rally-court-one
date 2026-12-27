extends SceneTree
const Round = preload("res://play/round.gd")
const Pilot = preload("res://play/pilot.gd")
const View = preload("res://arena/view.gd")
const Step = Round.STEP
var failures=0
var total=0
var visible=0
var attacks=0
var frameoff=0
var balls=0
var worst=0.
var peak={}
var contact_x:=[]
var contact_y:=[]
var rates:=[]
var velocities:=[]
var yaw_s:=[]
var cases:=[]
var lanes={}
var count_in=0
var hidden_in=0
var bad=[]
var loops=0

func rate(v:Array,n:float):
	if v.is_empty():return 0.
	v.sort()
	return v[roundi((v.size()-1)*n)]

func check(ok:bool,label):
	if not ok:
		failures+=1
		if failures<=3:printerr("FAIL ",label)

func record(key:String,x:float,info):
	if not peak.has(key) or x>peak[key][0]:peak[key]=[x,info]

func _init():
	var deep="--deep" in OS.get_cmdline_user_args()
	for i in (18 if deep else 6):
		var game=Round.new({"practice":i%3==0,"size":2 if i%3==2 else 1,"level":[26,56,83,60,75][i%5],"seed":637+i,"auto":i%6!=4})
		var pilot=Pilot.new(1+i%3,331+i)
		var lens=View.new()
		var stamp=0
		var v=Vector2.ZERO
		var previous=Vector3.ZERO
		var speeds=[]
		var glimpse=Vector2.ZERO
		var saved=0
		var once=false
		var ai=""
		var was=false
		lens.stable=i%2==1
		for n in (9600 if deep else 4500):
			pilot.tick(game)
			game.tick()
			var f=game.frame()
			var old=lens.look
			lens.update(f,Step)
			var rel=lens.basis.transposed()*(View.world(f.ball.p)-lens.position)
			var screen=Vector2(rel.x,-rel.y)/(maxf(.001,-rel.z)*tan(deg_to_rad(65.)*.5))
			screen.x*=9./16.
			var gone=absf(screen.x)>.965 or absf(screen.y)>.96
			var p=f.players[0]
			var detail="%s/%s  %.3f  %s  %.2f,%.2f"%[i,n,f.clock,f.ball.kind,screen.x,screen.y]
			var angular=lens.look-old
			if n>1:
				var speed=angular.length()/Step
				var d=lens.position-previous
				record("angle",speed,detail)
				record("acc",(angular-v).length()/Step,detail)
				record("head",d.length()/Step,detail)
				if speed>0.001:rates.append(speed)
				if d.length()>.0005:velocities.append(d.length()/Step)
				yaw_s.append(absf(angular.x)/Step)
			v=angular
			previous=lens.position
			if f.phase=="play" and f.receiver==0 and p.lead:
				var gap=f.cue.delta if f.cue!=null else -1.
				if gap>0.:
					count_in+=1
					if gone:
						hidden_in+=1
						if hidden_in<4:print("Lost inbound ",detail," gap ",gap)
				if (p.act!=null and p.act.has("tip") and absf(p.act.at-f.clock)<.123) or gap>.028:
					attacks+=1
					if gone:frameoff+=1
			if f.phase=="play" and f.last and f.last.player==0 and f.legId!=stamp:
				var leg_in=ai
				stamp=f.legId
				total+=1
				if not gone:visible+=1
				else:
					bad.append(detail)
				contact_x.append(absf(screen.x))
				contact_y.append(absf(screen.y))
				if p.act and p.act.has("tip"):check(View.world(p.act.tip).distance_to(View.world(f.ball.p))<.0002,detail)
				check(is_finite(screen.x) and is_finite(screen.y),detail)
				record("screen",maxf(absf(screen.x),absf(screen.y)),detail)
			if f.phase=="play" and f.receiver==0:ai=f.ball.kind
			if game.is_over():break
		loops+=1
	print("Eyes: ",loops," sessions ",visible," / ",total," impacts in frame, approaching ",count_in-hidden_in," / ",count_in,", off ",frameoff," / ",attacks)
	print("XY p50 p95 max: ",[rate(contact_x,.5),rate(contact_x,.95),rate(contact_x,1.)]," ",[rate(contact_y,.5),rate(contact_y,.95),rate(contact_y,1.)])
	print("speeds p95 ",rate(rates,.95)," yaw ",rate(yaw_s,.95)," positional ",rate(velocities,.95))
	print(peak," problems ",bad.slice(0,7))
	check(total>12,"not enough contact samples")
	check(visible==total,"clipped contacts")
	print(failures," failures")
	quit(1 if failures else 0)
