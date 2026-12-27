extends SceneTree
## godot --headless --path pc -s ../tests/read_long.gd -- --studio
## Long preparation, a late valid return, and a fault called after 1.5 s.
## Each assertion compares live samples with the actual match-review transport.
const App=preload("res://main.gd")
const Ring=preload("res://play/ring.gd")
const Review=preload("res://play/review.gd")
const HZ=120
var app:App
var checks:=0
var failures:=0

func check(ok:bool,why:String):
	checks+=1
	if ok:return
	if failures<24:printerr("FAIL long review ",why)
	failures+=1

func _initialize():call_deferred("run")

func scan(seed_n:int,down:int,touch:bool,verdict:String):
	var label=str(seed_n)+" "
	app.start(0,seed_n)
	var g=app.game
	var hit=-1
	var up=-1
	var live={}
	var early={}
	var frozen={}
	var onset=-1
	var observed=-1
	for k in 960:
		if k==63:g.press(1)
		if k==110:g.release(1)
		if k==down:
			g.press(-1,touch)
			g.drag(Vector2(119,-40 if touch else -51))
		if k>down and up<0 and g.held and app.frame.cue and app.frame.cue.press<=(.006 if touch else .005):
			up=k
			g.drag(Vector2(-238,0))
			g.release(-1)
		app._step()
		app.pickup=[]
		app.contact_sample={}
		var f=app.frame
		if k>=down:live[k]=[f.clock,f.players[1].feet,f.ball.p]
		var s=f.eye.step
		if not s:continue
		if s.at==f.clock:
			hit=k
			onset=k-roundi((s.at-s.first)*HZ)
			observed=k-roundi((s.at-s.observed)*HZ)
			check(s.cue==1 and s.lane<-.15 and s.first>=0. and s.wrong,label+" real feint")
			var clip=app.replay.match_clips().back()
			early=Review.analyze(clip.list,clip.index)
			frozen=early.duplicate(true)
			check(early.onset>=0 and early.observed>=0,label+" early onset")
			check(early.end==clip.index and early.ended_at<0 and early.cork.size()==1,label+" no future")
		if s.ended_at<0.:continue
		check(s.ended_at==f.clock and s.verdict==verdict,label+" real outcome")
		check(early==frozen and early.step.ended_at<0,label+" unchanged early view")
		if not touch:check(hit-onset>110,label+" early step fixture")
		else:check(k-hit>180,label+" late result fixture")
		app.do("review")
		var r=app.transport
		check(app.state=="review" and not r.report.is_empty(),label+" match review")
		if r.report.is_empty():return
		var a=r.report
		check(r.down>=0 and r.up>=0 and r.up==a.reverse,label+" press and last-tick reversal")
		check(r.onset>=0 and a.observed>=0 and a.perceived-a.observed==15,label+" full preparation")
		check(r.cursor<=a.observed and r.cursor<=r.onset,label+" playback begins before first step")
		check(r.step==s and a.ended_at==a.end and a.ended_at==r.count-1,label+" settled review")
		check(r.step.wrong==(verdict=="wrong"),label+" actual call, including fault")
		for event in [["heldAt",down],["observed",observed],["firstStep",onset],["releasedAt",up],["impact",hit],["end",k]]:
			app.do(event[0])
			var shown=app.hud.frame
			check(live.get(event[1],[])==[shown.clock,shown.players[1].feet,shown.ball.p],label+" seek "+event[0])
		print(label,"down/up/hit=",down,"/",up,"/",hit," first=-",hit-onset," observed=-",hit-observed,
			" result=+",k-hit," ",verdict," replay=",r.step.verdict," onset=",r.onset," end=",a.ended_at)
		app.do("exitReview")
		return
	check(false,label+" fixture never settled")

# An interrupted input stream may never send a closing event. A later
# write must not replace the oldest sample in an archived clip.
func rollover():
	var ring=Ring.new()
	var impact=Ring.CAP+28
	for k in range(impact+Ring.CAP+10):
		var eye={"step":{"at":impact/float(HZ)},"press_at":(impact-173)/float(HZ)}
		var hits=[{"type":"hit","kind":"drive","player":0}] if k==impact else []
		ring.push({"clock":k/float(HZ),"eye":eye},{},hits)
	var clips=ring.match_clips()
	check(clips.size()==1,"one archived return")
	var clip=clips[0]
	check(clip.index>=173 and clip.list.size()<=Ring.CAP,"wrapped press retained")
	for i in clip.list.size():
		check(roundi(clip.list[i].f.clock*HZ)==impact+i-clip.index,"contiguous wrapped clip")
	ring.clear()
	check(ring.match_clips().is_empty(),"reset")

func run():
	if not OS.get_cmdline_user_args().has("--studio"):
		printerr("Use -- --studio")
		quit(2)
		return
	app=App.new()
	root.add_child(app)
	app.set_process(false)
	app.settings.reading=true
	app.settings.level=52
	scan(637,322,false,"wrong")
	scan(611,406,true,"wrong")
	scan(1603,442,true,"invalid")
	rollover()
	app.free()
	await process_frame
	print("Long review: %d checks, %d failures"%[checks,failures])
	quit(1 if failures else 0)
