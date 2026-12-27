extends RefCounted
## Eight frames at 40 Hz, oldest first. The input contract is documented in
## tools/read_model.md. No action, game or destination is passed to this net.
const Weights=preload("res://read/weights.gd")
const HISTORY:=8
const STRIDE:=8
const OUTPUTS:=2

static func _dense(x:PackedFloat32Array, w:PackedFloat32Array, size:int, active:=true)->PackedFloat32Array:
	var values:=PackedFloat32Array()
	values.resize(size)
	var index:=0
	for i in size:
		var dot:=0.
		for j in x.size():
			dot+=w[index]*x[j]
			index+=1
		dot+=w[index]
		index+=1
		values[i]=tanh(dot) if active else dot
	return values

# Mirror around the current preparation. One set of weights serves both
# directions of both axes. The reader has no built-in crosscourt preference.
static func _axis(window:PackedFloat32Array, axis:int)->Vector2:
	var last:=window[56+axis]
	if absf(last)<=.017:return Vector2.ZERO
	var face:=signf(last)
	var x:=PackedFloat32Array()
	x.resize(12)
	var count:=0
	for i in HISTORY:
		var j:=i*STRIDE
		if absf(window[j+2])<.5:continue
		x[i]=window[j+axis]*face
		count+=1
	var support:=smoothstep(.017,.162,absf(last))*smoothstep(.5,2.5,float(count))
	x[8]=3.*(x[7]-x[6])
	x[9]=3.*(x[6]-x[5])
	x[10]=float(count)/HISTORY
	x[11]=window[59]
	var h:=_dense(x,Weights.L0,12)
	var z:=_dense(h,Weights.L1,8)
	var predicted:=_dense(z,Weights.L2,8)
	var result:=_dense(predicted,Weights.L3,OUTPUTS,false)
	var aim:=clampf(result[0],-1.,1.)*face*support
	var trust:=clampf(1.-result[1],0.,1.)*smoothstep(.025,.395,absf(aim))*support
	return Vector2(aim,trust)

## x positive right, y positive push/long, z strongest evidence in [0,1].
static func predict(window:PackedFloat32Array)->Vector3:
	if window.size()!=HISTORY*STRIDE or absf(window[58])<.5:return Vector3.ZERO
	for value in window:
		if not is_finite(value):return Vector3.ZERO
	var lateral:=_axis(window,0)
	var depth:=_axis(window,1)
	return Vector3(lateral.x,depth.x,maxf(lateral.y,depth.y))
