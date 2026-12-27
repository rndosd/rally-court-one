extends RefCounted

# Monotone piecewise cubic Hermite interpolation (PCHIP) over non-uniform keys.
static func sample(times: PackedFloat32Array, values: PackedFloat32Array, t: float) -> float:
	var n: int = mini(times.size(), values.size())
	if n == 0:
		return 0.0
	if n == 1 or t <= times[0]:
		return values[0]
	if t >= times[n - 1]:
		return values[n - 1]

	# Binary search for times[lo] <= t < times[hi].
	var lo: int = 0
	var hi: int = n - 1
	while hi - lo > 1:
		var mid: int = (lo + hi) >> 1
		if times[mid] <= t:
			lo = mid
		else:
			hi = mid

	var y0: float = values[lo]
	var y1: float = values[hi]
	var h: float = times[hi] - times[lo]
	if h <= 0.0:
		return y1

	var m0: float = _tangent(times, values, lo, n)
	var m1: float = _tangent(times, values, hi, n)
	var s: float = (t - times[lo]) / h
	var r: float = 1.0 - s

	# Hermite basis.
	var y: float = y0 * (1.0 + 2.0 * s) * r * r
	y += y1 * s * s * (3.0 - 2.0 * s)
	y += h * s * r * (m0 * r - m1 * s)

	# Guard against rounding overshoot.
	return clampf(y, minf(y0, y1), maxf(y0, y1))


# Weighted harmonic mean of adjacent slopes; zero at ends and extrema.
static func _tangent(times: PackedFloat32Array, values: PackedFloat32Array, i: int, n: int) -> float:
	if i <= 0 or i >= n - 1:
		return 0.0
	var h0: float = times[i] - times[i - 1]
	var h1: float = times[i + 1] - times[i]
	if h0 <= 0.0 or h1 <= 0.0:
		return 0.0
	var d0: float = (values[i] - values[i - 1]) / h0
	var d1: float = (values[i + 1] - values[i]) / h1
	if d0 == 0.0 or d1 == 0.0 or (d0 > 0.0) != (d1 > 0.0):
		return 0.0
	var w0: float = 2.0 * h1 + h0
	var w1: float = h1 + 2.0 * h0
	return (w0 + w1) / (w0 / d0 + w1 / d1)
