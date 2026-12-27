extends "res://play/pilot.gd"
## Show right until the final mouse motion, then release in the same tick.
var flip := 4
var neutral := false

func command(g,name:String,value):
	if g.phase=="play":
		if name=="drag":return
		if name=="down":
			super(g,name,value)
			if not neutral:super(g,"drag",Vector2(119,-51))
			return
		if name=="up" and slot>=flip and not neutral:
			super(g,"drag",Vector2(-238,0))
	super(g,name,value)
