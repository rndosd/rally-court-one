extends RefCounted
## Transport the outside of the elbow along the shoulder-wrist axis.

const EPS := 1.0e-6
# 최소 회전의 유일한 특이 방향은 REST_AXIS의 반대쪽(등 뒤 안쪽)이다.
const REST_AXIS := Vector3(0.3, 0.2, -1.0)
const REST_POLE := Vector3(.86, -.82, .08)

# guide: 어깨 기준 상완 방향(길이 1 권장), influence: 0..1
static func steer(q: Dictionary, guide: Vector3, mix: float, amount: float):
	var h: Vector3 = q.shoulder
	var axis: Vector3 = (q.wrist-h).normalized()
	var rest := REST_AXIS.normalized()
	var base := _base_pole(axis, rest)
	var arm: Vector3 = q.elbow-h
	var normal := arm.slide(axis)
	var radius := normal.length()
	if radius < EPS: return
	var goal := _blend_pole(axis, base, guide, mix)
	var step := atan2(axis.dot(normal.cross(goal)), normal.dot(goal))
	q.elbow = h + arm.rotated(axis, step*amount)

# rest를 n으로 옮기는 최소 회전을 기준 폴에 적용한다.
static func _base_pole(n: Vector3, rest: Vector3) -> Vector3:
	var p0 := (REST_POLE - rest * REST_POLE.dot(rest)).normalized()
	var k := 1.0 + rest.dot(n)
	if k < EPS:
		return p0
	var p := p0 - (rest + n) * (p0.dot(n) / k)
	return (p - n * p.dot(n)).normalized()

# 투영이 짧거나 기준 폴과 반대일수록 guide 영향을 0으로 줄인다.
static func _blend_pole(n: Vector3, base: Vector3, guide: Vector3, influence: float) -> Vector3:
	var g := guide.limit_length(1.0)
	g -= n * g.dot(n)
	var size := g.length()
	if size < EPS:
		return base
	g /= size
	var side := n.cross(base)
	var c := g.dot(base)
	var fade := smoothstep(0.05, 0.35, size) * smoothstep(-1.0, -0.4, c)
	var angle := atan2(g.dot(side), c) * clampf(influence, 0.0, 1.0) * fade
	return base * cos(angle) + side * sin(angle)
