extends RefCounted
# 魔法陣の形と、なぞった線の採点。
# 採点の考え方は SIGIL の DrawSystem.gd（お手本の点のうち、なぞった線の近くにある割合）を下敷きにして、
# 「なぞった点のうち、お手本の近くにある割合」も掛け合わせた。落書きで塗りつぶして稼げないようにするため。

# 中心(0,0)・半径およそ1の折れ線
static func polyline(id: String) -> PackedVector2Array:
	var pts := PackedVector2Array()
	match id:
		"square":
			pts = PackedVector2Array([Vector2(-0.8, -0.8), Vector2(0.8, -0.8), Vector2(0.8, 0.8), Vector2(-0.8, 0.8), Vector2(-0.8, -0.8)])
		"triangle":
			pts = PackedVector2Array([Vector2(0.0, -1.0), Vector2(0.92, 0.75), Vector2(-0.92, 0.75), Vector2(0.0, -1.0)])
		"circle":
			for i in 33:
				var a: float = TAU * float(i) / 32.0 - PI / 2.0
				pts.append(Vector2(cos(a), sin(a)) * 0.9)
		"bolt":
			pts = PackedVector2Array([Vector2(-0.25, -1.0), Vector2(0.55, -0.25), Vector2(-0.45, 0.2), Vector2(0.35, 1.0)])
		"star":
			for i in 6:
				var a: float = -PI / 2.0 + TAU * float((i * 2) % 5) / 5.0
				pts.append(Vector2(cos(a), sin(a)))
	return pts

# 折れ線を一定間隔の点に分ける
static func sample(poly: PackedVector2Array, step: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	if poly.size() < 2:
		return out
	for i in range(poly.size() - 1):
		var a: Vector2 = poly[i]
		var b: Vector2 = poly[i + 1]
		var n: int = maxi(1, int(a.distance_to(b) / step))
		for k in n:
			out.append(a.lerp(b, float(k) / float(n)))
	out.append(poly[poly.size() - 1])
	return out

# coverage：お手本の点のうち、なぞった線の近くにある割合（描き切れたか）
# precision：なぞった点のうち、お手本の近くにある割合（はみ出していないか）
# quality：coverage × precision²。これが「正確さ」
#   precision を2乗するのは、図形の内側をぐちゃぐちゃに塗る落書きが 6割近く取れてしまったため（2026-12-09 テストで判明）
static func score(trace: PackedVector2Array, guide: PackedVector2Array, tol: float) -> Dictionary:
	if trace.size() < 4 or guide.is_empty():
		return {"coverage": 0.0, "precision": 0.0, "quality": 0.0}
	var covered: int = 0
	for g in guide:
		for t in trace:
			if g.distance_to(t) < tol:
				covered += 1
				break
	var near: int = 0
	for t in trace:
		for g in guide:
			if t.distance_to(g) < tol:
				near += 1
				break
	var cov: float = float(covered) / float(guide.size())
	var pre: float = float(near) / float(trace.size())
	return {"coverage": cov, "precision": pre, "quality": cov * pre * pre}
