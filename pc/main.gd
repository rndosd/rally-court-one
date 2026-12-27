extends Node3D
const Round=preload("res://play/round.gd")
const Pilot=preload("res://play/pilot.gd")
const Arena=preload("res://arena/stage.gd")
const Ears=preload("res://foley/ears.gd")
const Overlay=preload("res://ui/overlay.gd")
const Review=preload("res://play/review.gd")
const Ring=preload("res://play/ring.gd")
const Default={"reading":true,"mute":false,"auto":true,"stable":false,"adaptive":true,"level":46,"quality":true,"hints":true,"clear":true,"minimal":false,"targeting":false}
const RATES=[.25,.5,1.,.125]
const PROFILE="user://court_one.cfg"
var stage:=Arena.new()
var ears:=Ears.new()
var hud:=Overlay.new()
var overlay:=CanvasLayer.new()
var game:Round
var replay:=Ring.new()
var settings=Default.duplicate()
var bests={"top":-1,"placement":-1}
var mode:=0
var state:="home"
var prior="home"
var return_page="pause"
var serial:=0
var frame:Dictionary={}
var pickup:=[]
var transport:={}
var contact_sample:={}
var _follow_ticks:=0
var drills:Array=[]
var _carry:=0.
var _dragging=false
var _headless=false
var _test=false
var _message=""
var _message_time=.0
var _finish_age=.0
var _seed:=637
var _dummy=false
var _cue_leg:=-1
var demo:Pilot
var demo_tick:=0
var demo_pending:=false
var demo_pause:=false
var demo_origin:=0
var _touch:RefCounted
var _web_lock := false
var _phone
var _adaptive
var _origin:=Vector2.ZERO
var _best_manual={"top":-1,"placement":-1}
var _best_auto={"top":-1,"placement":-1}
var _assisted_drill:=false
var _browser
var _web_scale := 1.
var _web_served := false

func _ready():
	var args=OS.get_cmdline_user_args()
	_test=args.has("--self-test")
	_dummy=_test or args.has("--studio") or args.has("--trial")
	_headless=DisplayServer.get_name()=="headless"
	if OS.has_feature("web"):
		settings.quality=false
		stage.park.sky_paint.set_shader_parameter("web_detail",1.)
		_browser=JavaScriptBridge.get_interface("window")
		_phone=preload("res://web/handset.gd").new()
		_adaptive=preload("res://web/display.gd").new()
		_phone.bind(self)
		get_window().content_scale_aspect=Window.CONTENT_SCALE_ASPECT_EXPAND
		if _browser.courtTouch == true:
			if _browser.courtSurfaceTier==2:_adaptive.start_small()
			_touch=preload("res://web/controls.gd").new()
			hud.touch=true
			hud.direct_move=true
			# First visit only. A saved pace takes precedence in _read().
			settings.level=Round.PACE_LEVELS[0]
			Input.emulate_mouse_from_touch=false
	if not _dummy:_read()
	if _touch:
		settings.minimal=false
	if _browser:settings.quality=false
	add_child(stage)
	if _dummy:ears.set_capture(true)
	add_child(ears)
	overlay.layer=5
	add_child(overlay)
	overlay.add_child(hud)
	hud.options=settings
	_best_manual=bests
	_select_records()
	if _browser:
		stage.park.set_quality(false)
		get_viewport().size_changed.connect(_fit_web)
		_fit_web()
	if not _headless and not OS.has_feature("web"):DisplayServer.window_set_min_size(Vector2i(800,450))
	_apply()
	home()
	if OS.has_feature("web"):_confirm_web_frame()
	if _test:
		set_process_input(false)
		set_process(false)
		call_deferred("_self_test",args.has("--proof"))
	elif args.has("--studio"):
		set_process_input(false)
		set_process(false)
	elif args.has("--demo"):
		do("demo")
	elif args.has("--warmup"):
		start(2,637,true)
	elif args.has("--targets"):
		settings.targeting=true
		start(2)
	elif args.has("--train"):
		settings.targeting=false
		start(2)
	elif args.has("--doubles"):
		start(1)
	elif args.has("--singles"):
		start(0)

func _fit_web():
	# Keep the original vertical field of view on wide devices. Expand the
	# 3D court and centre both the HUD and its input plane in the extra space.
	var view=get_viewport()
	_origin=(view.get_visible_rect().size-Vector2(1600,900))*.5
	overlay.offset=_origin
	hud.edge=maxf(0.,_origin.x)
	hud.vertical_edge=maxf(0.,_origin.y)
	if _touch:
		# Convert a CSS pixel to the logical court input plane. Keep a
		# short thumb swipe equivalent across DPRs, tablets and phones.
		hud.touch_width=_browser.courtCSSWidth
		hud.coach_left=_browser.courtCoachLeft if _browser.courtCoachLeft!=null else -1.
		_touch.sensitivity=1.584*minf(hud.touch_width/1600.,_browser.courtCSSHeight/900.)
	hud.queue_redraw()
	var dims=get_window().size
	var native:=int(_browser.courtNativePixels) if _browser.courtNativePixels!=null else 0
	_adaptive.configure(dims.x*dims.y,_touch!=null,native)
	if state in ["live","demo"] and _adaptive.in_stroke(frame,game):
		_adaptive.pending=true
	else:_adaptive.apply(self)

func _select_records():
	bests=_best_auto if (_touch and hud.touch_assist) or _assisted_drill else _best_manual
	hud.bests=bests

func _set_points(value:int):
	if value<1 or value>99 or state!="home":return
	hud.points=value
	_save()
	hud.queue_redraw()

func _confirm_web_frame():
	# callMain can finish well before the park, athlete and menu reach WebGL.
	await RenderingServer.frame_post_draw
	if _browser.courtFirstFrame!=null:_browser.courtFirstFrame()

func _read():
	var cfg=ConfigFile.new()
	if cfg.load(PROFILE)!=OK:return
	for k in Default:
		var value=cfg.get_value("settings",k,settings[k])
		if typeof(value)==typeof(Default[k]):settings[k]=value
	hud.points=Round.match_points(cfg.get_value("match","points",7))
	if _touch:
		hud.touch_assist=cfg.get_value("web","touch_assist",true)!=false
		hud.direct_move=cfg.get_value("web","direct_move",true)!=false
	for category in _best_auto:
		var best=cfg.get_value("assisted",category,-1)
		if typeof(best)==TYPE_INT:_best_auto[category]=clampi(best,-1,10)
	settings.level=clampi(settings.level,0,100)
	for category in bests:
		var top=cfg.get_value("records",category,-1)
		if typeof(top)==TYPE_INT:bests[category]=clampi(top,-1,10)

func _save():
	if _dummy:return
	var cfg=ConfigFile.new()
	for k in settings:cfg.set_value("settings",k,settings[k])
	cfg.set_value("match","points",hud.points)
	for category in _best_manual:cfg.set_value("records",category,_best_manual[category])
	for category in _best_auto:cfg.set_value("assisted",category,_best_auto[category])
	if _touch:
		cfg.set_value("web","touch_assist",hud.touch_assist)
		cfg.set_value("web","direct_move",hud.direct_move)
	cfg.save(PROFILE)

func _auto_step()->bool:
	# The lesson and practice keep their fixed feeds. A match uses the same
	# manual stance and braking as WASD, independently of timing assistance.
	if _touch:return mode==2 or not hud.direct_move
	return settings.auto

func _apply():
	ears.set_muted(settings.mute)
	stage.enhanced=settings.clear
	stage.view.stable=settings.stable
	if not _headless and not _browser:stage.park.set_quality(settings.quality)
	if game!=null and demo==null and not game.warmup:
		game.automatic=_auto_step()
		game.adaptive=settings.adaptive
		if game.live_match:game.reading=settings.reading
	hud.queue_redraw()

func _cursor_mode(captured:bool):
	_web_lock=false
	if _touch:
		_touch.clear()
		return
	if _headless or _dummy and not OS.get_cmdline_user_args().has("--trial"):return
	if _browser and captured:
		Input.mouse_mode=Input.MOUSE_MODE_HIDDEN
	else:Input.mouse_mode=Input.MOUSE_MODE_CAPTURED if captured else Input.MOUSE_MODE_VISIBLE
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)

func _page(page:String):
	_follow_ticks=0
	_message=""
	_message_time=.0
	_dragging=false
	hud.hover=""
	hud.boxes.clear()
	hud.clicked=""
	if state=="live" and page!="live" and game!=null:
		game.cancel_input()
	state=page
	if _browser:
		_adaptive.restart_clock()
		_browser.courtPage=page
	hud.message=""
	hud.page=page
	hud.page_time=0.
	hud.can_review=replay.available()
	_cursor_mode(page in ["live","demo"])
	ears.set_paused(not page in ["live","home","score","demo"] or (page=="demo" and demo_pause))
	stage.show_board=page!="home" and (not _touch or page=="demo")
	hud.queue_redraw()

func home():
	_assisted_drill=false
	_select_records()
	demo=null
	demo_pending=false
	demo_pause=false
	_seed=637
	mode=clampi(mode,0,2)
	replay.clear()
	contact_sample={}
	transport={}
	hud.replay_info={}
	drills.clear()
	stage.reset()
	pickup=[]
	ears.reset()
	_page("home")
	_title()

func _title():
	# A live view of the same park seen at service. Put the players on
	# the open side of the main menu rather than loading a second scene.
	game=Round.new({"size":2 if mode==1 else 1,"seed":_seed,"practice":mode==2,"targeting":settings.targeting})
	hud.choice=mode
	frame=game.frame()
	hud.frame=frame
	stage.reset()
	stage.advance(frame,Round.STEP)
	_map_title()
	hud.queue_redraw()

func _map_title():
	var info=stage.snapshot()
	var t=frame.clock
	var x=1.366 if mode==1 else .844
	var z=4.61 if mode==1 else 3.64
	var v=Vector3(x,1.665+.009*sin(t*1.13),z)
	info.v.position=v
	info.v.basis=Basis.from_euler(Vector3(-.081+.006*sin(t*.73),.449+.017*cos(t*.508),.007))
	var shift=v-stage.view.position+Vector3(-.106,.146,-.162)
	info.s.sweet+=shift
	info.s.elbow+=shift
	info.grip=v+Vector3(-.139,-.26,-.649)
	if mode<2:
		frame.ball.p=stage.view.world(info.grip)
	else:
		var coin=v+Vector3(.125,-.108+.055*sin(t*1.28),-.807)
		frame.ball.p=stage.view.world(coin)
		frame.ball.n=Vector3(.26,-.82,.31).normalized()
	stage.draw(frame,info)
	stage.left.visible=mode<2

func start(k:int,seed_n:int=-1,lesson:bool=false,targets:Variant=null,showcase:bool=false):
	demo=null
	demo_pending=false
	demo_pause=false
	mode=clampi(k,0,2)
	hud.choice=mode
	_assisted_drill=k==2 and _touch!=null and hud.touch_assist
	_select_records()
	_seed=seed_n if seed_n>=0 else (637 if _dummy else randi_range(2,900000))
	game=Round.new({"size":2 if mode==1 else 1,"practice":mode==2,"seed":_seed,"warmup":lesson,
		"points":7 if showcase else hud.points,
		"level":Pilot.DEMO_LEVELS[mode] if showcase else settings.level,"auto":showcase or _auto_step(),"adaptive":settings.adaptive,
		"targeting":settings.targeting if targets==null else bool(targets)})
	game.live_match=not showcase and not game.practice
	game.reading=game.live_match and settings.reading
	serial=game.serial
	replay.clear()
	contact_sample={}
	hud.replay_info={}
	drills.clear()
	stage.reset()
	ears.reset()
	pickup=[]
	_carry=0.
	_cue_leg=-1
	_finish_age=0.
	transport.clear()
	_page("demo" if showcase else "live")
	frame=game.frame()
	hud.frame=frame
	stage.render(frame,Round.STEP)
	hud.queue_redraw()

## A short game played from the same inputs, seeds and rates as the movie.
## The two examples never write settings, match records or training results.
func _demonstrate(k:int):
	var seed_n:int=Pilot.DEMO_SEEDS[k]
	start(k,seed_n,false,false,true)
	demo=Pilot.new(1,seed_n)
	demo_tick=0
	hud.demo_hidden=false
	hud.demo_pause=false
	hud.demo_pending=false
	hud.queue_redraw()

func _pause_demo(value:bool):
	demo_pause=value
	hud.demo_pause=value
	ears.set_paused(value)
	hud.queue_redraw()

func _take_over():
	# Latch a request through an incoming ball. Never pass a charged swing
	# or a partly pressed mouse button to a player who did not initiate it.
	if game.phase=="serve" or (game.phase=="play" and (game.receiver==0 or game.clock-game.since>.18)):
		demo_pending=true
		hud.demo_pending=true
		_pause_demo(false)
		return
	demo=null
	demo_pending=false
	demo_pause=false
	game.cancel_input()
	game.take_over()
	game.limit=hud.points
	game.reading=settings.reading
	game.automatic=_auto_step()
	game.level=settings.level
	game.difficulty=1 if game.level<=76 else 2
	game.contact_log.clear()
	game.coaching={}
	frame.eye.coach={}
	if not contact_sample.is_empty():contact_sample.f.eye.coach={}
	game.first_time=-1.
	game.strike_time=-1.
	for k in game.stats:game.stats[k]=0
	replay.clear()
	_page("live")
	_message_for("직접 플레이   ·   "+("자동 스텝" if game.automatic else ("왼손 이동" if _touch else "WASD 이동")))

func _demo_step():
	var prior_leg=game.leg_id
	demo.tick(game)
	_step()
	demo_tick+=1
	if demo_pending:
		if game.phase in ["point","end"] or (prior_leg!=game.leg_id and game.receiver==1):_take_over()
	elif demo_tick>=Pilot.DEMO_TICKS[mode]:
		var hidden=hud.demo_hidden
		var remainder=_carry
		_demonstrate(1-mode)
		hud.demo_hidden=hidden
		_carry=remainder

func _message_for(text:String):
	_message=text
	_message_time=1.3
	hud.message=text
	hud.queue_redraw()

func _step():
	if _touch and state=="live":_touch.step(self)
	game.tick()
	frame=game.frame()
	stage.advance(frame,Round.STEP)
	var events=[]
	if serial!=game.serial:
		for e in game.history:
			if e.id>serial:events.append(e)
		serial=game.serial
		pickup.append_array(events)
	var pose=stage.snapshot()
	replay.push(frame,pose,events)
	if game.practice and game.tries>drills.size():
		drills.append(replay.pack())
	# A 60 Hz monitor can skip a 120 Hz contact, even on a perfect return.
	# Keep both the camera and the racket at this exact sample for one draw.
	if frame.last and absf(frame.clock-frame.last.at)<.0001:
		contact_sample={"f":frame,"r":pose}
		if _browser and not _web_served and state=="live" and frame.last.player==0:
			_browser.performance.mark("court-first-hit")
			_web_served=true
	if game.warmup and frame.receiver==0 and frame.cue and frame.cue.player==0 and frame.cue.press<=.16 and _cue_leg!=frame.legId:
		_cue_leg=frame.legId
		ears.coach()
	if game.is_over():_finish_age+=Round.STEP
	else:_finish_age=0.

# A low refresh rate can put a whole return between two draws. Show the
# exact contact with its original camera. Ease back over the next two
# draws on an outgoing shot only, without changing the 120 Hz simulation.
func _presentation()->Dictionary:
	if contact_sample:
		_follow_ticks=0
		var f:Dictionary=contact_sample.f
		var age:=roundi((frame.clock-f.clock)/Round.STEP)
		if age<=3:return contact_sample
		if f.last.player==0 and f.last.kind!="serve" and age<=13 and frame.phase=="play" and f.legId==frame.legId:
			_follow_ticks=mini(4,age-1)
			return contact_sample
	elif _follow_ticks>0:
		var lag:=_follow_ticks
		_follow_ticks=(lag>>1) if lag>2 else 0
		if frame.phase=="play" and frame.receiver==1 and replay.ticks>lag:
			var prior:Dictionary=replay.frames[(replay.ticks-1-lag)%Ring.CAP]
			if prior.f.legId==frame.legId:return prior
		_follow_ticks=0
	return {}

func display():
	var sample:=_presentation()
	var shown:Dictionary=sample.f if sample else frame
	if sample:stage.draw(shown,sample.r)
	else:stage.draw(shown)
	contact_sample={}
	var camera:=stage.cam.transform.affine_inverse()
	var to_ball:=camera*stage.shuttle.position
	var half_fov:=tan(deg_to_rad(stage.cam.fov)*.5)
	var scale_px:float=(450.+_origin.y)/(maxf(.01,-to_ball.z)*half_fov)
	hud.cork_pos=Vector2(800.,450.)+Vector2(to_ball.x,-to_ball.y)*scale_px
	hud.cork_size=scale_px*stage.shuttle.scale.x*.056
	ears.render(frame,pickup)
	pickup=[]
	hud.frame=shown
	if _touch:
		hud.sight.clear()
		if shown.phase=="play" and shown.receiver==0 and not shown.eye.auto and hud.touch_assist and settings.hints:
			hud.mark_court(stage,camera,(450.+_origin.y)/half_fov)
		hud.pending_tap=_touch.pending
		hud.tap_ready=_touch.can_tap(shown)
		hud.active_side=_touch.active_side
	hud.can_review=replay.available()
	hud.queue_redraw()

func _finish():
	if hud.frame.phase!="end":display()
	hud.frame=frame
	if mode==2 and not game.warmup:
		var category="placement" if game.targeting else "top"
		var result=game.placements if game.targeting else game.successes
		if result>bests[category]:
			bests[category]=result
			_save()
	_page("score")

func _process(dt:float):
	if _browser:
		_adaptive.process(self)
		if state not in ["live","demo"] or demo_pause:_phone.sync(self)
	if OS.has_feature("web") and not _touch and state in ["live","demo"]:
		# Browsers can consume Escape when releasing pointer lock.
		if Input.mouse_mode==Input.MOUSE_MODE_CAPTURED:_web_lock=true
		elif _web_lock:
			_web_lock=false
			if state=="live":do("pause")
			else:_pause_demo(true)
	hud.page_time+=dt
	_message_time=maxf(0.,_message_time-dt)
	hud.message=_message if _message_time>0. else ""
	if state=="home" and (not _browser or _adaptive.startup_left>0):
		# No countdown or automatic serve in the lobby.
		game.serve_time+=minf(dt,.05)
		game.clock+=minf(dt,.05)
		frame=game.frame()
		hud.frame=frame
		stage.advance(frame,maxf(.0001,minf(dt,.05)))
		_map_title()
	elif state in ["live","demo"]:
		if state=="demo" and demo_pause:return
		_carry=minf(_carry+dt,.12)
		var count=0
		while _carry>=Round.STEP-.0000001:
			_carry-=Round.STEP
			if state=="demo":_demo_step()
			else:
				_inputs()
				_step()
			count+=1
		if count:display()
		if _finish_age>=1.18:_finish()
		# Match the DOM buttons to the court being drawn in this frame.
		if _browser:_phone.sync(self)
	elif state=="review":
		if transport.playing:
			transport.cursor+=dt*120.*transport.speed
			if transport.cursor>=transport.count-1:
				transport.cursor=transport.count-1.
				transport.playing=false
			_show_recording()
	if state not in ["live","demo"] and not _headless:
		_hover(get_viewport().get_mouse_position()-_origin)
	if hud.message!=_message:
		_message=""
		hud.queue_redraw()
	elif state=="review" and not _browser:hud.queue_redraw()

func _inputs():
	if _test or OS.get_cmdline_user_args().has("--studio"):return
	# A direct touch match gets exactly one steering sample in Controls.step.
	# Even a neutral keyboard sample would clear its braking history.
	if not _touch or game.automatic:
		var x=float(Input.is_physical_key_pressed(KEY_D))-float(Input.is_physical_key_pressed(KEY_A))
		var z=float(Input.is_physical_key_pressed(KEY_W))-float(Input.is_physical_key_pressed(KEY_S))
		game.steer(Vector2(x,z))
	if game.held and not game.touch_stroke:
		var aim=Vector2(float(Input.is_key_pressed(KEY_RIGHT))-float(Input.is_key_pressed(KEY_LEFT)),
			float(Input.is_key_pressed(KEY_DOWN))-float(Input.is_key_pressed(KEY_UP)))
		game.drag(aim*7.15)

func _hover(pos:Vector2):
	var now=hud.find(pos)
	if now!=hud.hover:
		hud.hover=now
		if not _dummy:Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND if now!="" else Input.CURSOR_ARROW)
		hud.queue_redraw()

func _input(event:InputEvent):
	if _browser and (_browser.courtEditing==true or hud.portrait):return
	if hud.editing:
		if event is InputEventKey and event.pressed:
			if event.keycode==KEY_ESCAPE:hud.editing=false
			elif event.keycode in [KEY_ENTER,KEY_KP_ENTER]:do("confirmPoints")
			elif event.keycode==KEY_BACKSPACE:hud.digits=hud.digits.left(-1)
			elif event.unicode>=48 and event.unicode<=57 and hud.digits.length()<2:hud.digits+=char(event.unicode)
			hud.queue_redraw()
		if not event is InputEventMouseButton:return
	if _origin!=Vector2.ZERO and (event is InputEventScreenTouch or event is InputEventScreenDrag or event is InputEventMouse):
		event=event.duplicate()
		event.position-=_origin
	if _touch and (event is InputEventScreenTouch or event is InputEventScreenDrag):
		_touch.handle(self,event)
		return
	# A web stick drag can also arrive as a mouse movement even with
	# emulate_mouse_from_touch off. Only the grip owns this stroke, through
	# the gap between lifting the finger and assisted contact.
	var finger:bool=state=="live" and game.held and game.touch_stroke
	if finger and event is InputEventMouse:return
	if event is InputEventKey:
		if event.echo:return
		var code=event.keycode
		var which=event.physical_keycode if event.physical_keycode else code
		if finger and which in [KEY_F,KEY_G]:return
		if event.pressed:
			if code==KEY_F11 and not _headless:
				var fs=DisplayServer.window_get_mode() in [DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN,DisplayServer.WINDOW_MODE_FULLSCREEN]
				DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED if fs else DisplayServer.WINDOW_MODE_FULLSCREEN)
				return
			if which==KEY_M:
				do("mute")
				return
			if code==KEY_ESCAPE:
				do("exit")
				return
			if state=="demo":
				match which:
					KEY_1,KEY_2:
						var hidden=hud.demo_hidden
						_demonstrate(which-KEY_1)
						hud.demo_hidden=hidden
					KEY_SPACE:_pause_demo(not demo_pause)
					KEY_ENTER,KEY_KP_ENTER:_take_over()
					KEY_R:do("review")
					KEY_V:
						hud.demo_hidden=not hud.demo_hidden
						hud.queue_redraw()
				return
			if state=="live":
				match which:
					KEY_SPACE:game.hop()
					KEY_H:do("hint")
					KEY_V:do("hud")
					KEY_R:do("review")
					KEY_F1:do("guide")
					KEY_F:game.press(1)
					KEY_G:game.press(-1)
				return
			if state=="review":
				match code:
					KEY_SPACE:do("play")
					KEY_I:do("impact")
					KEY_O:do("firstStep")
					KEY_C:do("observed")
					KEY_F:do("reverse")
					KEY_B:do("brake_at")
					KEY_U:do("recovered_at")
					KEY_V:do("analysis")
					KEY_J:do("heldAt")
					KEY_K:do("releasedAt")
					KEY_R:do("exitReview")
					KEY_X:do("rate")
					KEY_COMMA,KEY_LEFT:do("frameBack")
					KEY_PERIOD,KEY_RIGHT:do("frameNext")
					KEY_BRACKETLEFT,KEY_PAGEUP:do("prevTrial")
					KEY_BRACKETRIGHT,KEY_PAGEDOWN:do("nextTrial")
				return
			if state=="home":
				match code:
					KEY_UP,KEY_LEFT:do("choose"+str((mode+2)%3))
					KEY_DOWN,KEY_RIGHT:do("choose"+str((mode+1)%3))
					KEY_1:do("choose0")
					KEY_2:do("choose1")
					KEY_3:
						if settings.targeting:
							settings.targeting=false
							_change()
						do("choose2")
					KEY_T:do("targets")
					KEY_B:do("warmup")
					KEY_P:do("demo")
					KEY_N:do("paceNext")
					KEY_F1:do("guide")
					KEY_ENTER,KEY_KP_ENTER,KEY_SPACE:do("start")
			elif state=="score" and drills and code>=KEY_0 and code<=KEY_9:
				do("trial"+str(9 if code==KEY_0 else code-KEY_1))
			elif code==KEY_ENTER or code==KEY_KP_ENTER:
				if state=="score":do("practice" if game.warmup else "restart")
				elif state=="pause":do("resume")
				elif state in ["guide","options"]:do("back")
			elif code==KEY_R and state in ["pause","score"]:do("review")
		elif state=="live":
			if which==KEY_F:game.release(1)
			if which==KEY_G:game.release(-1)
		return
	if state=="demo":return
	if event is InputEventMouseMotion:
		if state=="live":
			if game.held:
				var motion:Vector2=event.screen_relative
				if _browser:motion/=_web_scale
				game.drag(motion)
		else:
			_hover(event.position)
			if state=="review" and _dragging:_seek(event.position.x)
	elif event is InputEventMouseButton:
		var which=1 if event.button_index==MOUSE_BUTTON_LEFT else -1
		if event.button_index not in [MOUSE_BUTTON_LEFT,MOUSE_BUTTON_RIGHT]:return
		if state=="live":
			if event.pressed:
				if _browser and _browser.courtPixelScale!=null:
					_web_scale=maxf(.01,float(_browser.courtPixelScale))
				game.press(which)
			else:game.release(which)
			return
		if not event.pressed:
			hud.clicked=""
			_dragging=false
			hud.queue_redraw()
			return
		if event.button_index==MOUSE_BUTTON_RIGHT:
			do("exit")
			return
		var id=hud.find(event.position)
		if id!="":
			hud.clicked=id
			if id=="seek":
				_dragging=true
				_seek(event.position.x)
			else:do(id)

func _seek(x:float):
	transport.cursor=clampf((x-79.)/1442.,0.,1.)*(transport.count-1)
	transport.playing=false
	_show_recording()

func _notification(what:int):
	if _adaptive and what in [NOTIFICATION_APPLICATION_FOCUS_OUT,NOTIFICATION_APPLICATION_FOCUS_IN]:
		_adaptive.restart_clock()
	if what==NOTIFICATION_APPLICATION_FOCUS_OUT and is_node_ready() and not _dummy:
		if _touch:_touch.clear()
		if state=="live":do("pause")
		if state=="demo":_pause_demo(true)
		if state=="review":transport.playing=false

func _change():
	_apply()
	_save()
	if state=="live":hud.queue_redraw()

func do(id:String):
	if id in ["pace0","pace1","pace2","paceNext"]:
		if state not in ["home","options","score"] or hud.editing:return
		var index=(Round.pace_index(settings.level)+1)%3 if id=="paceNext" else id.right(1).to_int()
		# Keep an active rally and its replay on the original speed.
		settings.level=Round.PACE_LEVELS[index]
		ears.ui()
		_save()
		hud.queue_redraw()
		return
	if id=="points" and state=="home":
		if _browser:
			# Opening the numeric keypad consumes the release in the browser.
			if _touch:_touch.clear()
			hud.clicked=""
			_browser.courtAskPoints(hud.points)
		else:
			hud.editing=true
			hud.digits=""
			hud.queue_redraw()
		return
	if id=="cancelPoints" or id=="confirmPoints":
		if id=="confirmPoints" and hud.digits.to_int()>0:_set_points(hud.digits.to_int())
		hud.editing=false
		hud.queue_redraw()
		return
	if id=="directMove" and _touch and state in ["home","pause","options","guide"]:
		_touch.clear()
		hud.direct_move=not hud.direct_move
		_change()
		return
	if id=="touchAssist" and _touch:
		_touch.clear()
		hud.touch_assist=not hud.touch_assist
		if game and game.practice and state!="home" and hud.touch_assist:_assisted_drill=true
		_select_records()
		_change()
		return
	if id in ["quick0","quick1","quick2","quickTarget"] and state=="home":
		ears.ui()
		var k=0 if id=="quick0" else (1 if id=="quick1" else 2)
		start(k,-1,false,id=="quickTarget")
		return
	if state!="live" and id!="mute":ears.ui()
	if id.begins_with("trial") and state=="score":
		_review(int(id.substr(5)))
		return
	if id.begins_with("choose"):
		var k=clampi(int(id.right(1)),0,2)
		if k==mode and hud.clicked==id:start(k)
		else:
			mode=k
			_title()
		return
	if id.begins_with("opt_"):
		var which=id.substr(4,id.length()-5)
		settings[which]=id.ends_with("0")
		if which=="hints" and settings.hints:settings.minimal=false
		_change()
		return
	match id:
		"demo":
			demo_origin=mode
			_demonstrate(1 if mode==1 else 0)
		"settings","settings2","guide":
			if state=="live":
				_page("pause")
			prior=state
			hud.can_reset_read=prior=="pause" and game.live_match
			_page("guide" if id=="guide" else "options")
		"targets":
			if state=="home":
				settings.targeting=not settings.targeting if mode==2 else true
				mode=2
				_change()
				_title()
		"back":
			_page(prior)
			if prior=="home":_title()
		"mute":
			settings.mute=not settings.mute
			_change()
			_message_for("음소거" if settings.mute else "경기 소리 켜짐")
		"hint":
			if game.warmup:
				_message_for("첫 세 구는 타점 힌트와 함께 연습해요")
				return
			settings.hints=settings.minimal or not settings.hints
			if settings.hints:settings.minimal=false
			_change()
			_message_for("타점 힌트 켜짐" if settings.hints else "타점 힌트 꺼짐")
		"hud":
			if game.warmup:
				_message_for("입문을 마치면 화면 표시를 숨길 수 있어요")
				return
			settings.minimal=not settings.minimal
			_change()
			_message_for("화면 표시 숨김" if settings.minimal else "화면 표시 켜짐")
		"warmup":start(2,637,true)
		"practice":start(2,-1,false,false)
		"start":start(mode)
		"restart":
			if game.warmup:start(2,637,true)
			else:start(mode,-1,false,game.targeting)
		"resume":
			stage.draw(frame)
			hud.frame=frame
			_page("live")
		"exit":
			match state:
				"demo":
					mode=demo_origin
					home()
				"live":do("pause")
				"pause":do("resume")
				"review":do("exitReview")
				"guide","options":do("back")
				"score":home()
				"home":
					if not _browser:get_tree().quit()
		"pause":_page("pause")
		"home":home()
		"less","more":
			settings.level=clampi(int(settings.level)+(-5 if id=="less" else 5),0,100)
			_change()
		"resetRead":
			if prior=="pause" and game.live_match:
				game.reset_read()
				_message_for("상대가 기억한 준비 동작을 지웠어요")
		"restore":
			for k in Default:settings[k]=Default[k]
			if _browser:settings.quality=false
			if _touch:
				hud.touch_assist=true
				hud.direct_move=true
				_select_records()
			_change()
			_message_for("기본 설정을 복원했어요")
		"review":_review(drills.size()-1 if state=="score" else -1)
		"prevTrial","nextTrial":
			if transport.get("trial",-1)>=0:
				var trial=posmod(transport.trial+(1 if id=="nextTrial" else -1),drills.size())
				_review(trial)
			elif transport.get("clips",[]).size()>1:
				var next=posmod(transport.clip+(1 if id=="nextTrial" else -1),transport.clips.size())
				_review(-1,next)
		"analysis":
			if transport.get("step",{}):
				transport.detail=not transport.detail
				_show_recording()
		"play":
			if transport.cursor>=transport.count-1:transport.cursor=0.
			transport.playing=not transport.playing
			_show_recording()
		"frameBack","frameNext","impact":
			transport.playing=false
			if id=="impact":transport.cursor=transport.anchor
			else:transport.cursor=clampi(roundi(transport.cursor)+(-1 if id=="frameBack" else 1),0,transport.count-1)
			_show_recording()
		"heldAt","releasedAt","firstStep","observed","reverse","perceived","brake_at","recovered_at","end":
			var idx=transport.report.get(id,-1)
			if id=="heldAt":idx=transport.down
			if id=="releasedAt":idx=transport.up
			if id=="firstStep":idx=transport.onset
			if idx>=0:
				transport.playing=false
				transport.cursor=idx
				_show_recording()
		"rate":
			transport.index=(transport.index+1)%RATES.size()
			transport.speed=RATES[transport.index]
			_show_recording()
		"exitReview":
			stage.draw(frame)
			hud.frame=frame
			transport={}
			hud.replay_info={}
			_page(return_page)
	hud.queue_redraw()

func _review(trial:int=-1, clip:int=-1):
	if trial>=drills.size():return
	if trial<0 and not replay.available():
		_message_for("타구가 끝나면 복기할 수 있어요")
		return
	if state!="review":return_page=state
	var data=drills[trial] if trial>=0 else replay.pack()
	if data.list.is_empty():return
	var clips:Array=[]
	if game.live_match:
		clips=replay.match_clips()
		# Keep the default miss/serve review and offer earlier returns too.
		if not clips.is_empty():
			var latest:Dictionary=clips.back()
			if data.list[data.index].f.clock!=latest.list[latest.index].f.clock:
				clips.append(data)
			if clip<0:clip=clips.size()-1
			data=clips[clip]
	var at:Dictionary=data.list[data.index].f
	if trial<0 and game.practice and at.eye.tries<game.contact_log.size():trial=at.eye.tries
	var contact=at.last!=null and at.last.player==0 and absf(at.clock-at.last.at)<.0084
	var first=data.list[0].f.clock
	# A command issued between ticks appears in the snapshot of the next tick.
	var down_at=roundi((at.eye.press_at-first)*120.)+1 if at.eye.press_at>=first-.00001 else -1
	var up_at=roundi((at.eye.release_at-first)*120.)+1 if at.eye.release_at>=first-.00001 else -1
	var report=Review.analyze(data.list,data.index) if contact and game.live_match else {}
	var step:Dictionary=report.get("step",{})
	var onset:int=report.get("onset",-1)
	transport={"step":step,"onset":onset,"list":data.list,"count":data.list.size(),"index":0,"anchor":data.index,
		"report":report,"clips":clips,"clip":clip,"detail":true,
		"cursor":maxf(.0,data.index-87.),"playing":true,"speed":RATES[0],"made":contact,
		"trial":trial,"trials":3 if game.warmup else 10,"result":game.contact_log[trial] if trial>=0 else {},
		"down":mini(down_at,data.index),"up":mini(up_at,data.index)}
	if report:
		transport.cursor=minf(transport.cursor,report.start)
		var who=at.players[step.id]
		var camera=data.list[data.index].r.v
		var relative=camera.basis.inverse()*(Vector3(who.x,1.,-who.z)-camera.position)
		transport.map_left=relative.x>=0.
		transport.framing=Review.framing(data.list,data.index,step,stage.field_of_view,hud.touch)
	_page("review")
	_show_recording()

func _show_recording():
	var item=transport.list[clampi(roundi(transport.cursor),0,transport.count-1)]
	stage.draw(item.f,item.r)
	if transport.step and transport.detail:
		var p=item.f.players[transport.step.id]
		var camera=item.r.v.duplicate()
		camera.basis=camera.basis*Basis(Vector3.RIGHT,transport.framing.y)
		stage.cam.basis=camera.basis
		stage.cam.fov=transport.framing.x
		transport.ground=Review.project_feet(camera,Vector3(p.x,.01,-p.z),stage.cam.fov)
	hud.frame=item.f
	hud.replay_info=transport
	hud.queue_redraw()

func _self_test(proof:bool):
	var check=preload("res://pc_check.gd").new()
	var passed=await check.run(self,proof and not _headless)
	get_tree().quit(0 if passed else 1)
