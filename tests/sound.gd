extends SceneTree
## Check the real ten-shot practice and its recorded movie cues. The optional
## -- --device pass records the actual Godot master bus. It also works with
## --headless --audio-driver Dummy. Do not use --fixed-fps for that pass.
const Ears = preload("res://foley/ears.gd")
const Round = preload("res://play/round.gd")
const Pilot = preload("res://play/pilot.gd")
var checks := 0
var failures := 0
var calls := 0
var impacts := 0
var plants := 0
var spatial := 0


func check(ok: bool, label: String) -> void:
	checks+=1
	if not ok:
		failures+=1
		if failures<9: printerr("SOUND FAIL ",label)


func _initialize() -> void:
	call_deferred("run")


func play(ears: Node, rate: int, scripted: bool) -> void:
	ears.reset()
	var g=Round.new({"practice":true,"auto":true,"adaptive":false,"level":46,"seed":637})
	var pilot=Pilot.new(1)
	var result:=[]
	var strikes:=0
	var done:=0
	var floors:=0
	var jumps:=0
	var landings:=0
	var serial:=-1
	for i in range(80*rate):
		for tick in range(120/rate):
			if scripted: pilot.tick(g)
			g.tick()
			for event in g.history:
				if event.id<=serial: continue
				serial=event.id
				if event.type=="hit": strikes+=1
		var frame:Dictionary=g.frame()
		ears.render(frame,g.history)
		var out:Array=ears.get_marks(i/float(rate))
		for mark in out:
			check(mark.seconds>=0. and mark.seconds<=i/float(rate)+1.e-6,"valid mark time")
			check(Ears.BANK.has(mark.key),"sample exists")
			check(absf(mark.stereo)<=.5 and mark.pitch>=.45 and mark.pitch<=2.0,"pan and rate")
			check(mark.db<=-2.59 and mark.db>=-55.,"headroom")
			match mark.type:
				"hit":
					done+=1
					check(mark.distance>0.,"impact source")
					if mark.stereo!=0.:spatial+=1
				"point":floors+=1
				"step":
					plants+=1
					var p=frame.players[mark.player]
					check(p.y<.001,"shoe grounded")
				"jump":jumps+=1
				"land":landings+=1
			calls+=1
		result.append_array(out)
		ears.render(frame,g.history)
		check(ears.get_marks(i/float(rate)).is_empty(),"no retrigger on frozen frame")
		if g.is_over():break
	check(g.is_over() and g.tries==g.SET_LENGTH,"ten feeds")
	check(done==strikes and done>=g.SET_LENGTH,"one impact per contact")
	check(floors==g.SET_LENGTH,"one floor or net sound per feed")
	check(jumps>0 and jumps==landings,"one landing per jump")
	check(JSON.parse_string(JSON.stringify(result)).size()==result.size(),"movie marks serialize")
	if not scripted:check(strikes==g.SET_LENGTH,"no return sounds when idle")
	impacts+=done


func controls(ears: Node) -> void:
	ears.set_muted(true)
	ears.ui()
	var muted:Array=ears.get_marks(1.)
	check(muted.size()==1 and muted[0].type=="state" and not muted[0].park,"mute transition")
	ears.set_muted(false)
	ears.set_paused(true)
	ears.ui()
	var paused:Array=ears.get_marks(2.)
	check(paused.size()==3 and paused[0].park and not paused[1].park and paused[2].type=="ui","pause and UI")
	ears.set_paused(false)
	check(ears.get_marks(3.)[0].park,"resume field")
	ears.reset()
	var hit:={"type":"hit","id":1,"player":0,"where":Vector3(.81,1.63,-3.01),
		"speed":181.,"wrong":false,"hold":false,"quality":1.,"kind":"smash","t":.0}
	var frame:Dictionary=Round.new({"practice":true}).frame()
	ears.render(frame,[hit])
	hit=hit.duplicate()
	hit.id=2
	hit.where=Vector3(-.81,1.63,-3.01)
	ears.render(frame,[hit])
	hit=hit.duplicate()
	hit.id=3
	hit.where=Vector3(-.81,1.63,4.2)
	ears.render(frame,[hit])
	hit=hit.duplicate()
	hit.id=4
	hit.speed=89.
	ears.render(frame,[hit])
	var marks:Array=ears.get_marks(5.)
	check(marks.size()==4,"spatial comparison")
	if marks.size()!=4:return
	check(marks[0].stereo>0. and marks[1].stereo<0.,"forehand and backhand pan")
	check(marks[2].key=="smash_far" and marks[2].db<marks[1].db-4.,"distant impact")
	check(marks[2].db>marks[3].db+1.,"power difference")


func measure(ears: Node, recorder: AudioEffectCapture, side: int) -> Vector2:
	await create_timer(.14).timeout
	recorder.clear_buffer()
	if side!=0:
		ears._sound("smash","hit",0,ears._listener+Vector3(side,0,0),-5.,1.)
	await create_timer(.22).timeout
	var data:=recorder.get_buffer(recorder.get_frames_available())
	check(data.size()>=1024,"audio bus produced frames")
	var peak:=Vector2.ZERO
	for x in data:peak=peak.max(x.abs())
	return peak


func device(ears: Node) -> void:
	ears.set_capture(false)
	var monitor:=AudioEffectCapture.new()
	monitor.buffer_length=.8
	var slot:=AudioServer.get_bus_effect_count(0)
	AudioServer.add_bus_effect(0,monitor,slot)
	var park:Vector2=await measure(ears,monitor,0)
	ears.set_muted(true)
	var muted:Vector2=await measure(ears,monitor,0)
	ears.set_muted(false)
	var left:Vector2=await measure(ears,monitor,-1)
	var right:Vector2=await measure(ears,monitor,1)
	ears.set_paused(true)
	var stopped:Vector2=await measure(ears,monitor,0)
	AudioServer.remove_bus_effect(0,slot)
	check(park.x>.001 and park.y>.001,"wind in both channels")
	check(muted.length()<.00001 and stopped.length()<.00001,"full mute")
	check(left.x>1.5*left.y and right.y>1.5*right.x,"stereo separation")
	check(maxf(left.x,right.y)<1.,"dry peak")
	print("Master peak ",left," / ",right," · mute ",muted," · pause ",stopped)


func run() -> void:
	var buses:=AudioServer.bus_count
	var ears:=Ears.new()
	ears.set_capture(true)
	root.add_child(ears)
	check(Ears.FIELD.loop and Ears.FIELD.get_length()>40.,"continuous park loop")
	for sample in Ears.BANK.values():
		check(sample.get_length()>0. and sample.get_length()<.5,"one-shot length")
		check(not sample.stereo and sample.mix_rate==48000,"mono 48k")
	controls(ears)
	play(ears,60,true)
	play(ears,30,false)
	check(spatial>0 and plants>0,"directional effects")
	if OS.get_cmdline_user_args().has("--device"):
		await device(ears)
	ears.queue_free()
	await create_timer(.25).timeout
	await process_frame
	await process_frame
	check(AudioServer.bus_count==buses,"all panners removed")
	print("Sound · ",checks," checks · ",calls," cues · ",impacts," impacts · ",plants," steps · ",failures," failures")
	quit(int(failures>0))
