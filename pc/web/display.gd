extends RefCounted
## Adapt the 3D buffer first. Only sustained extremes can also resize the
## touch canvas. Never change CSS controls or the 120 Hz simulation clock.
const SCALES = [1., .90, .80, .71, .63, .55]
var tier := 0
var surface := 0
var age := 0.
var seconds := 0.
var frames := 0
var misses := 0
var fast_windows := 0
var slow_windows := 0
var cooldown := 0.
var pending := false
var boosted := false
var can_boost := false
var startup_left := 8
var startup_last := -1
var startup_interval := 0
var wide_touch := false
var _fast_start := 0
var _last_frame := -1
var _last_tier := SCALES.size()-1
var _pixels := 0
var _surface_limit := 0
var _repaint := 0
var _provisional := false

# The shell sets the first canvas size before the engine can measure a
# frame. Only that initial size is provisional, never a later load decision.
func start_small():
	surface=2
	_provisional=true

# Resizing a WebGL canvas or exposing a hidden one can discard its last
# buffer. Let the viewport resize and present before suspending idle draws.
func refresh():
	_repaint=3

func restart_clock():
	startup_last=-1
	startup_interval=0
	_fast_start=0
	_last_frame=-1

# Avoid drawing several full 2MP frames before the first timing samples.
# On small screens keep enough samples for the distant shuttle and lines.
func configure(pixels:int,touch:bool,full_pixels:=0):
	resized()
	refresh()
	wide_touch=touch
	# Compare the native budget, not the buffer we just chose. Otherwise
	# resizing from inside a probe would continually restart that probe.
	var native:=maxi(pixels,full_pixels)
	_surface_limit=2 if touch and native>720000 else 0
	surface=mini(surface,_surface_limit)
	if surface==0:_provisional=false
	can_boost=pixels<=1750000
	if not can_boost:boosted=false
	# On the smallest touch canvas avoid resampling the 3D court twice.
	# Apply the recovery cap after the larger backing actually arrives.
	if surface==1 and _last_tier<2:tier=2
	var floor_tier:=0 if surface==2 else 2
	_last_tier=SCALES.size()-1
	while _last_tier>floor_tier and pixels*SCALES[_last_tier]*SCALES[_last_tier]<360000:
		_last_tier-=1
	# Reprobe after a substantial orientation/viewport change, not after
	# every browser toolbar animation.
	if touch and (_pixels==0 or native>_pixels*1.5 or _pixels>native*1.5):
		startup_left=8
		while tier<_last_tier and pixels*SCALES[tier]*SCALES[tier]>1150000:
			tier+=1
	_pixels=native
	tier=mini(_last_tier,tier)
	if tier>0:boosted=false

# Use the same probe in either orientation. Four smooth frames can lift
# the provisional cap. One shader stall cannot lower it.
func _startup(now:int,airborne:bool)->bool:
	if _provisional and airborne:
		# A quick serve can arrive during the initial probe. Resume with
		# fresh intervals at a break instead of changing the live surface.
		startup_last=-1
		startup_interval=0
		_fast_start=0
		return false
	if not wide_touch or airborne or startup_left<=0:
		startup_left=0
		return false
	var gap:=now-startup_last
	var prior:=startup_interval
	startup_interval=0
	var first:=startup_last<0
	startup_last=now
	if first:return false
	startup_left-=1
	_fast_start=_fast_start+1 if gap>0 and gap<18600 else 0
	if gap>=60000 and gap<=5000000:startup_interval=gap
	if _fast_start>=4 and (tier>0 or _provisional):
		tier=0
		if _provisional:surface=0
	elif prior>0 and startup_interval>0:
		var pressure:=mini(prior,gap)
		var target:=5 if pressure>=100000 else 3
		if pressure>=100000 and not _provisional:
			surface=mini(_surface_limit,2 if pressure>=170000 else 1)
		tier=mini(_last_tier,maxi(tier,target))
		boosted=false
	elif _provisional and startup_left==0:
		# A 30 Hz browser may never give us four 60 Hz intervals. Raise
		# the UI budget and let ordinary samples tune the court separately.
		surface=1
		tier=mini(2,_last_tier)
	else:return false
	_provisional=false
	startup_left=0
	resized()
	return true

func reset_window():
	frames=0
	seconds=0.
	misses=0

func resized():
	restart_clock()
	reset_window()
	cooldown=.85
	slow_windows=0
	fast_windows=0

func _select()->bool:
	var average=seconds/maxi(frames,1)
	var slow=average>.026 or (average>.020 and misses*4>=frames)
	var fast=average<.0186 and misses*12<frames
	var severe=average>.050 and misses*4>=frames*3
	slow_windows=slow_windows+1 if slow else 0
	fast_windows=fast_windows+1 if fast else 0
	reset_window()
	# A single cold shader build is not a reason to drop resolution.
	if slow_windows>=2:
		if boosted:boosted=false
		elif tier<_last_tier:tier=mini(_last_tier,tier+(2 if severe else 1))
		elif severe and average>.080 and surface<_surface_limit:surface+=1
		else:return false
	elif fast_windows>=5:
		if tier>0:tier-=1
		elif surface>0:
			# Increase UI resolution first. Offset the jump in shading cost.
			surface-=1
			tier=mini(2,_last_tier)
		elif can_boost and not boosted:boosted=true
		else:return false
	else:return false
	resized()
	return true

func sample(dt:float)->bool:
	if dt<=0. or dt>1.:return false
	age+=dt
	if age<1.8:return false
	if cooldown>0.:
		cooldown-=dt
		return false
	frames+=1
	seconds+=dt
	if dt>.023:misses+=1
	if seconds<.85 or frames<4:return false
	return _select()

func update(dt:float,airborne:bool,now:=Time.get_ticks_usec())->bool:
	if startup_left>0 and _startup(now,airborne):return true
	if not pending:pending=sample(dt)
	if not pending or airborne:return false
	pending=false
	return true

# The simulation delta can be capped or smoothed. Sample elapsed real time
# even after warmup. Focus, resize and page changes restart the clock.
func measure(locked:bool,now:=Time.get_ticks_usec())->bool:
	var elapsed:=0. if _last_frame<0 else (now-_last_frame)*.000001
	_last_frame=now
	return update(elapsed,locked,now)

static func in_stroke(f:Dictionary,game=null)->bool:
	if f.is_empty():return false
	if f.phase=="play":return true
	if f.phase=="serve":
		# A down/up pair may already have reached the game since the last
		# displayed tick. Don't allocate between that input and the swing.
		var held:bool=game.held if game!=null else f.eye.held
		var waiting:bool=game.service_pending if game!=null else f.eye.pending
		return held or (not waiting and (f.eye.serving or f.serveTime-f.clock<.60))
	return false

func process(app):
	# Draw the home scene during the initial probe, then leave the last
	# frame on screen. Input, UI invalidation and screen rotation stay live.
	var moving:bool=app.state=="live" or (app.state=="demo" and not app.demo_pause)
	var probe:bool=app.state=="home" and startup_left>0
	var idle:bool=not (moving or probe or _repaint>0 or (app.state=="review" and app.transport.playing))
	if _repaint>0:_repaint-=1
	if OS.low_processor_usage_mode!=idle:
		OS.low_processor_usage_mode=idle
		restart_clock()
	if (moving or probe) and measure(moving and in_stroke(app.frame,app.game)):apply(app)

func apply(app):
	pending=false
	var viewport:Viewport=app.get_viewport()
	viewport.scaling_3d_scale=SCALES[tier]
	# Multisampling costs extra attachments. Add it only with clear headroom.
	viewport.msaa_3d=Viewport.MSAA_2X if boosted else Viewport.MSAA_DISABLED
	if app._browser:
		app._browser.courtScale=SCALES[tier]
		app._browser.courtAA=boosted
		if wide_touch and app._browser.courtSurfaceTier!=null and app._browser.courtSurfaceTier!=surface:
			app._browser.courtSurface(surface)
