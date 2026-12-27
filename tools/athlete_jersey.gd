extends SceneTree
## Offline vector print. x=0/1280 is the invisible front seam, x=640 the spine.
const COLORS := [
	["#046077","#069690","#102c45","#8bfbd9","#fffff6","7"],
	["#e03f23","#ff6637","#a4262b","#ffcd75","#fff9e7","3"],
	["#cc2820","#ee4f23","#842236","#ffb365","#fff4d6","6"]]
const NUMBERS := {
	"7": "M4 0H102V29L51 175H14L65 31H0Z",
	"3": "M4 0H87L102 15V68L86 84L102 100V157L84 175H0V144H62L67 139V106L60 99H23V68H62L67 63V36L62 31H4Z",
	"6": "M101 0H26L5 22L0 155L18 175H85L102 157V83L85 66H38L39 38L45 31H101Z M38 96H63L68 101V139L63 144H38L34 139L35 101Z"}
const CLUB := "M0 46V0H30L36 6V21L29 27L38 46H25L17 29H12V46ZM12 10V19H23V10Z M42 46L54 0H71L84 46H71L69 37H56L54 46ZM58 27H67L62 10Z M90 46V0H102V35H122V46Z M127 46V0H139V35H159V46Z M156 0H170L177 17L184 0H197L183 28V46H171V28Z"
const MARK := "M0 34L22 0H32L10 34Z M16 34L38 0H48L26 34Z M32 34L54 0H64L42 34Z"

func _init():
	for i in COLORS.size():
		var c=COLORS[i]
		var svg='<svg xmlns="http://www.w3.org/2000/svg" width="1280" height="640"><defs><linearGradient id="dy" x2="0%%" y2="100%%"><stop offset="0" stop-color="%s"/><stop offset="0.46" stop-color="%s"/><stop offset="1" stop-color="%s"/></linearGradient></defs>'%[c[2],c[0],c[1]]
		svg+='<rect width="1280" height="640" fill="url(#dy)"/>'
		for x in [0,640,1280]:
			svg+='<g transform="translate(%d 640) scale(1 -1)">'%x
			# Contrast yoke, a narrow binding and inset side stripes.
			svg+='<path d="M-310 0H310V129L159 87L0 60L-159 87L-310 129Z" fill="%s"/>'%c[4]
			svg+='<path d="M-310 136L-159 94L0 68L159 94L310 136V149L159 104L0 76L-159 104L-310 149Z" fill="%s"/>'%c[3]
			for side in [1,-1]:
				svg+='<g transform="scale(%d 1)">'%side
				svg+='<path d="M320 152L235 198L259 630H320Z" fill="%s"/>'%c[2]
				svg+='<path d="M236 199L213 211L252 630H264Z" fill="%s"/>'%c[4]
				svg+='<path d="M202 222L209 218L242 625H235Z" fill="%s"/></g>'%c[3]
			for n in 11:
				var x0:=-320+n*65
				var y0:=roundi(528-45*cos(n*0.71))
				svg+='<path d="M%d %d l134 -104 -100 126 -66 40Z" fill="%s" fill-opacity="0.33"/>'%[x0,y0,c[3]]
				svg+='<path d="M%d %d l133 -104 -112 118 -58 45Z" fill="%s" fill-opacity="0.51"/>'%[x0+7,y0+39,c[2]]
			svg+='<path d="M-320 618H320V640H-320Z" fill="%s"/>'%c[2]
			if x==640:
				svg+='<g transform="translate(-102 133) skewX(-8) scale(1.07 1)"><path d="%s" fill-rule="evenodd" fill="%s"/></g>'%[CLUB,c[4]]
				svg+='<g transform="translate(-76 200) scale(1.48 1.33)"><path transform="translate(5 5)" d="%s" fill-rule="evenodd" fill="%s"/><path d="%s" fill-rule="evenodd" fill="%s"/></g>'%[NUMBERS[c[5]],c[2],NUMBERS[c[5]],c[4]]
			else:
				svg+='<path transform="translate(77 156) scale(.87)" d="%s" fill="%s"/>'%[MARK,c[4]]
				svg+='<path transform="translate(-133 154) scale(.44 .40)" d="%s" fill-rule="evenodd" fill="%s"/>'%[NUMBERS[c[5]],c[4]]
				svg+='<g transform="translate(-123 278) skewX(-10) scale(1.34 1.33)"><path d="%s" fill-rule="evenodd" fill="%s"/></g>'%[CLUB,c[4]]
				svg+='<path d="M-35 359H35L22 366H-49Z" fill="%s"/>'%c[3]
			svg+='</g>'
		svg+='</svg>'
		var image:=Image.new()
		var result:=image.load_svg_from_string(svg,2.0)
		assert(result==OK)
		image.resize(1280,640,Image.INTERPOLATE_LANCZOS)
		image.convert(Image.FORMAT_RGB8)
		image.generate_mipmaps()
		var texture:=ImageTexture.create_from_image(image)
		result=ResourceSaver.save(texture,"res://athlete/print%d.res"%i,ResourceSaver.FLAG_COMPRESS)
		assert(result==OK)
	quit()
