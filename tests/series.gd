extends SceneTree
const Round=preload("res://play/round.gd")
const Pilot=preload("res://play/pilot.gd")
func _init():
	var args=OS.get_cmdline_user_args()
	var file=FileAccess.open(args[0],FileAccess.WRITE)
	var kind=int(args[1])
	var seed0=int(args[2])
	var amount=int(args[3])
	var rank=int(args[4])
	var frames=int(args[5])
	var style=int(args[6])
	for i in amount:
		var seed_n=seed0+i
		var game=Round.new({"practice":false,"size":kind,"level":rank,"seed":seed_n})
		var pilot=Pilot.new(style,seed_n)
		var events=[]
		var prev=0
		var points=0
		var who={}
		var score=0
		for t in frames*2:
			pilot.tick(game)
			game.tick()
			if game.serial!=prev:
				for event in game.history:
					if event.id<=prev:continue
					if event.type=="hit":
						events.append([t>>1,event.player,event.kind,roundi(event.speed),event.side])
						if event.player==0 and event.kind!="serve":score+=2
						if event.player==1:score+=4
						if event.player==0 and event.kind=="smash":score+=4
						who[event.player]=true
					if event.type=="point":
						points+=1
						events.append([t>>1,-1,event.reason,event.winner,0])
					if event.type=="jump" and event.player==0:score+=3
				prev=game.serial
			if game.is_over():break
		file.store_line(JSON.stringify({"seed":seed_n,"score":score-12*points+who.size()*6,"pts":points,"events":events}))
	print("Checked ",amount," games")
	file.close()
	quit()
