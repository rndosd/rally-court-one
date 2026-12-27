extends SceneTree
## godot --headless --path pc -s ../tests/body_swing.gd -- --studio [/absolute/fresh-dir]
## For 1280x720 game stills omit --headless and add --resolution 1280x720 before
## -s and --stills after the output directory. --all-stills covers every route.
## --film records every 120 Hz sample from button down to 200 ms past contact.
## Feed matches body_grip.gd. Only the button value changes within each pair.
## --baseline records earlier motion without requiring the new follow-through,
## axial roll and hand lead. Grip, replay, contact and flight checks always run.
const App=preload("res://main.gd")
const Round=preload("res://play/round.gd")
const Controls=preload("res://web/controls.gd")
const Handset=preload("res://web/handset.gd")
const Frame=preload("res://gear/racket.gd")
const View=preload("res://arena/view.gd")
const SEED=637
const HZ=120
const HOLD=28
const POST=24
const STILL=[-12,-6,-3,0,3,8,18]
const START=Vector2(735,320)
const DRAGS={"up":Vector2(14,-32),"flat":Vector2(14,0),"down":Vector2(14,32)}
var app:App
var phone:=Handset.new()
var folder:=""
var capture:=false
var capture_all:=false
var film:=false
var baseline:=false
var checks:=0
var failures:=0

func _initialize():
	call_deferred("run")

func check(ok:bool,label:String):
	checks+=1
	if ok:return
	if failures<15:printerr("Body swing: ",label)
	failures+=1

func feed(high:bool):
	app._touch.clear()
	app.start(0,SEED)
	var g:Round=app.game
	g.service_pending=false
	var p=g.players[0]
	p.x=0.
	p.z=-3.45
	p.feet.reset(p.spot())
	g._send(g.players[1],{"kind":"swing","style":"clear" if high else "drive",
		"tip":Vector3(-1.45,2.13 if high else 1.19,3.6),"side":1,"aimX":.31,
		"quality":.94,"base":1.,"power":.89,"error":.0,"over":high})
	var cue=g.frame().cue
	# Place the defender once. Every subsequent tick uses the live match.
	p.x=cue.x
	p.z=cue.z-.704
	p.feet.reset(p.spot())
	app.frame=g.frame()
	app.hud.frame=app.frame
	app.stage.reset()
	app.stage.render(app.frame,Round.STEP)
	check(not g.automatic and g.live_match and app.frame.cue.both,"body feed")
	check((cue.height>=Round.OVERHEAD_HEIGHT)==high,"incoming height")

func pointer(id:String,side:int,pos:Vector2):
	# Same CSS-pixel displacement, pointer, elapsed time and game ticks.
	var event=[id,4,pos.x,pos.y,side]
	if id=="up":event.append(HOLD*1000./HZ)
	phone._event(event)

func measure(tick:int,previous:Dictionary,label:String)->Dictionary:
	var f=app.frame
	var s=app.stage.stroke
	var rec=app.replay.frames[(app.replay.ticks-1)%app.replay.CAP]
	check(rec.f.clock==f.clock and rec.r.s==s.snapshot() and rec.r.v==app.stage.view.snapshot(),label+" replay")
	# Drive the actual hand mesh and cuff transforms at simulation frequency.
	var r=app.stage.racket
	s.apply(r)
	check(is_equal_approx(s.axis.length(),1.) and absf(s.axis.dot(s.face))<.00001,label+" frame axes")
	var gap:float=maxf(r.hand.global_position.distance_to(s.grip),r.grip.distance_to(s.grip))
	gap=maxf(gap,(r.hand.global_transform*Frame.WRIST).distance_to(r.cuff.global_position))
	gap=maxf(gap,r.wrist.distance_to(r.arm.global_position))
	gap=maxf(gap,absf(s.sweet.distance_to(s.grip)-Frame.GRIP))
	check(gap<.00001,label+" hand connection")
	var q=Frame.frame_basis(s.axis,s.face)
	var cork=View.world(f.ball.p)
	var bed=s.sweet+s.face*(s.TIP-s.dip)+q.x*s.offset.x+s.axis*s.offset.y
	var row={"tick":tick,"clock":f.clock,"grip":s.grip,"wrist":r.wrist,"elbow":s.elbow,
		"tip":s.sweet+s.axis*Frame.TIP,"sweet":s.sweet,"axis":s.axis,"face":s.face,
		"eye":app.stage.view.position,"cork":cork,"bed":bed,"back":s.back,
		"gap_mm":1000.*gap,"twist_deg":0.,"sweep_deg":0.}
	if not previous.is_empty():
		# Parallel transport the old face along the shortest change of shaft
		# direction. The residual signed angle is roll about the new shaft.
		var carried:Vector3=Quaternion(previous.axis,s.axis)*previous.face
		row.twist_deg=rad_to_deg(carried.signed_angle_to(s.face,s.axis))
		row.sweep_deg=rad_to_deg(previous.axis.angle_to(s.axis))
		check(is_finite(row.twist_deg) and is_finite(row.sweep_deg),label+" angles")
	return row

func save_still(row:Dictionary,filename:String):
	app.display()
	await process_frame
	await RenderingServer.frame_post_draw
	check(app.stage.racket.grip.distance_to(row.grip)<.00001,filename+" drawn grip")
	check(app.stage.racket.sweet_spot.distance_to(row.sweet)<.00001,filename+" drawn strings")
	var image=root.get_texture().get_image()
	check(image.get_size()==Vector2i(1280,720),"expected 1280x720")
	check(image.save_png(folder.path_join(filename))==OK,filename+" write")
	row.png=filename

func scan(high:bool,route:String,side:int)->Dictionary:
	var label="%s-%s-%s"%["high" if high else "low",route,"fh" if side>0 else "bh"]
	feed(high)
	var g:Round=app.game
	var drag:Vector2=DRAGS[route]
	var down:=-1
	var hit:=-1
	var rows:=[]
	var flight:=PackedVector3Array()
	var contact:={}
	var schedule:={}
	for tick in 480:
		var cue=app.frame.cue
		if down<0 and cue and cue.press<=.32:
			down=tick
			check(cue.both,label+" both grips")
			pointer("down",side,START)
			check(g.held and g.side==side and app._touch.active_side==side,label+" button")
		if down>=0:
			if tick==down+8:pointer("move",side,START+drag)
			if tick==down+HOLD:
				pointer("up",side,START+drag)
				check(app._touch.pending and app._touch.stroke==-1,label+" queued")
		app._step()
		var f=app.frame
		flight.append(f.ball.p)
		flight.append(f.ball.v)
		if down>=0:
			var row=measure(tick,{} if rows.is_empty() else rows.back(),label)
			rows.append(row)
			var a=g.players[0].act
			if f.last and f.last.at==f.clock and f.last.player==0:
				check(hit<0 and a and a.kind=="swing",label+" single return")
				hit=tick
				var err:float=1000.*row.bed.distance_to(row.cork)
				check(err<.05,label+" cork/string")
				check(f.last.side==side and a.side==side and not a.wrong and not a.soft,label+" fair grip")
				if not baseline:
					# On a wide phone the court expands horizontally. The same
					# hand must also fit in the narrower desktop frustum.
					var v=app.stage.view
					for key in ["wrist","grip","sweet","tip"]:
						var local:Vector3=v.basis.transposed()*(row[key]-v.position)
						var edge:float=-local.z*tan(deg_to_rad(app.stage.field_of_view)*.5)
						check(-local.z>app.stage.cam.near and absf(local.y)<edge and absf(local.x)<edge*16./9.,label+" in view "+key)
				check(row.back==(1. if side<0 else 0.),label+" bevel")
				check(a.touch and a.over==high and is_equal_approx(g.held_seconds,HOLD/float(HZ)),label+" input")
				var expected={"up":"clear" if high else "lift","flat":"drive","down":"smash" if high else "drop"}
				check(a.style==expected[route] and (a.tip.y>=Round.OVERHEAD_HEIGHT)==high,label+" shot family")
				check(a.drag.x>.1 and a.aimX==a.drag.x,label+" non-neutral course")
				check(app.contact_sample and app.contact_sample.r.s==app.stage.stroke.snapshot(),label+" exact contact")
				schedule={"down":down,"move":down+8,"up":down+HOLD,"release":g.last_up,
					"contact":tick,"drag_css":drag,"gesture":a.drag,"power":a.power,"aim":a.aimX}
				contact={"at":f.clock,"point":f.ball.p,"velocity":f.ball.v,"error_mm":err,
					"quality":a.quality,"kind":a.style,"over":a.over,"call":g.leg.path.result}
			if film:
				await save_still(row,label+"-tick-%03d.png"%(tick-down))
			elif capture and (capture_all or route=="flat") and a and a.has("at"):
				var offset=roundi((f.clock-a.at)*HZ)
				if offset in STILL:await save_still(row,label+"-%02d.png"%(offset+12))
		app.pickup=[]
		app.contact_sample={}
		if hit>=0 and tick==hit+POST:break
		if g.phase in ["point","end"] and hit<0:break
	check(hit>=0 and hit-down>=18 and rows.size()==hit-down+POST+1,label+" complete window")
	if hit<0 or hit-down<18 or rows.size()!=hit-down+POST+1:return {}
	var path:=HashingContext.new()
	path.start(HashingContext.HASH_SHA256)
	path.update(flight.to_byte_array())
	var metrics=summary(rows,hit-down)
	if not baseline:
		check(metrics.lead_ms>0.,label+" hand first")
		check(metrics.tip_x_cm*side<0.,label+" head follow-through")
		check(metrics.grip_x_100_cm*side<0.,label+" early grip follow-through")
		check(metrics.twist_in*side>0. and metrics.twist_out*side>0.,label+" continuous bevel roll")
	print("%s %s y=%.3fm gap=%.5fmm cork=%.5fmm grip/tip ΔX=%+.1f/%+.1fcm lead=%.1fms roll=%+.1f/%+.1f° sweep=%.1f/%.1f°"%[
		label,contact.kind,contact.point.y,metrics.max_gap_mm,contact.error_mm,metrics.grip_x_cm,metrics.tip_x_cm,metrics.lead_ms,
		metrics.twist_in,metrics.twist_out,metrics.sweep_in,metrics.sweep_out])
	return {"name":label,"side":side,"input":schedule,"contact":contact,"metrics":metrics,
		"flight_sha256":path.finish().hex_encode(),"samples":rows}

func summary(rows:Array,at:int)->Dictionary:
	var out={"max_gap_mm":0.,"sweep_in":0.,"sweep_out":0.,"twist_in":0.,"twist_out":0.}
	var point=rows[at]
	var follow=rows[at+18]
	var early=rows[at+12]
	# A short drop may already be recovering by +150 ms. Keep both samples.
	out.grip_x_100_cm=100.*((early.grip-early.eye).x-(point.grip-point.eye).x)
	for key in ["grip","tip"]:
		out[key+"_x_cm"]=100.*((follow[key]-follow.eye).x-(point[key]-point.eye).x)
		var peak:=-1.
		for tick in range(at-12,at):
			var a=rows[tick]
			var b=rows[tick+1]
			var speed:float=(a[key]-a.eye).distance_to(b[key]-b.eye)*HZ
			if speed>peak:
				peak=speed
				out[key+"_peak_ms"]=(tick+.5-at)*1000./HZ
		out[key+"_peak_mps"]=peak
	out.lead_ms=out.tip_peak_ms-out.grip_peak_ms
	for i in rows.size():
		var row=rows[i]
		row.offset=i-at
		out.max_gap_mm=maxf(out.max_gap_mm,row.gap_mm)
		if row.offset<=-4 or row.offset>4:continue
		var phase="_in" if row.offset<=0 else "_out"
		out["sweep"+phase]+=row.sweep_deg
		out["twist"+phase]+=row.twist_deg
	return out

func compare(a:Dictionary,b:Dictionary):
	if a.is_empty() or b.is_empty():return
	var key:String=a.name
	check(a.input==b.input,key+" gesture and times")
	for k in ["kind","point","at","quality","over","velocity","call"]:
		check(a.contact[k]==b.contact[k],key+" unequal "+k)
	check(a.flight_sha256==b.flight_sha256,key+" flight")
	check(a.samples.size()==b.samples.size(),key+" equal windows")

func encode(x):
	if x is Vector3:return [x.x,x.y,x.z]
	if x is Vector2:return [x.x,x.y]
	if x is Array:return x.map(encode)
	if x is Dictionary:
		var result={}
		for k in x:result[k]=encode(x[k])
		return result
	return x

func run():
	var args=OS.get_cmdline_user_args()
	baseline=args.has("--baseline")
	capture_all=args.has("--all-stills")
	film=args.has("--film")
	capture=film or capture_all or args.has("--stills")
	if args.is_empty() or args[0]!="--studio":
		printerr("Use -- --studio [/absolute/fresh-dir] [--stills | --all-stills | --film]")
		quit(2)
		return
	if args.size()>1 and not args[1].begins_with("--"):folder=args[1].simplify_path()
	if capture and (folder.is_empty() or DisplayServer.get_name()=="headless"):
		printerr("Stills need a display and an output directory")
		quit(2)
		return
	if not folder.is_empty() and (not folder.is_absolute_path() or DirAccess.dir_exists_absolute(folder) or DirAccess.make_dir_recursive_absolute(folder)!=OK):
		printerr("Expected a new absolute output directory")
		quit(2)
		return
	app=App.new()
	root.add_child(app)
	app._touch=Controls.new()
	app.hud.touch=true
	app.hud.direct_move=true
	app.hud.touch_assist=true
	app.settings.level=46
	phone._target=weakref(app)
	var sources={}
	for path in ["arena/stroke.gd","web/controls.gd","web/handset.gd","play/round.gd"]:
		sources[path]=FileAccess.get_sha256("res://"+path)
	print("Body swings 120Hz stroke SHA-256 ",sources["arena/stroke.gd"]," baseline=",baseline)
	var trials=[]
	for high in [false,true]:
		for route in DRAGS:
			var front=await scan(high,route,1)
			var back=await scan(high,route,-1)
			compare(front,back)
			trials.append_array([front,back])
	if not folder.is_empty():
		var file=FileAccess.open(folder.path_join("body-swing.json"),FileAccess.WRITE)
		check(file!=null,"output JSON")
		if file:
			file.store_string(JSON.stringify(encode({"hz":HZ,"seed":SEED,"checks":checks,"failures":failures,
				"sha256":sources,"baseline":baseline,
				"metrics":"Eye-relative lateral shift to +150 ms and grip at +100 ms. Peak segment speeds in the last 100 ms before contact. Signed shaft roll and total shaft sweep over the 4 ticks either side of contact, in degrees.",
				"trials":trials})))
			file.close()
	print("Paired body swings ",trials.size()," checks=",checks," failures=",failures)
	quit(1 if failures else 0)
