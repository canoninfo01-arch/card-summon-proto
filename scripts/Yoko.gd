extends Node2D
# 横型の試作：戦闘画面だけ。仲間は左から、敵は右から来る。
# 狙い：仲間が行ったり来たりせず、隊列のまま前へ押していく動きを気持ちよく見せる
# 動きの決まり：①前へ進む ②届いたら止まって戦う ③戦闘中は持ち場へ戻らない ④前衛は後衛を置いていかない
# 負けは「仲間の全滅」だけ（最後の儀式・あきらめるボタンはなし）
# 仲間と敵の強さは縦型（Main.gd）の表をそのまま読む。お店・描く画面・報酬はまだない

const Base = preload("res://scripts/Main.gd")
const W := 844.0
const H := 390.0
const TOP := 84.0
const BOTTOM := 356.0
const MAX_WAVE := 8
const HOME_X := {"front": 250.0, "mid": 175.0, "back": 105.0}
const LEAD := 170.0        # 前衛が、後ろの仲間（平均の位置）より前に出てよい距離
const SIGHT := 420.0       # 仲間が前へ進み始める、敵との距離
const LANE := 1.5          # 前衛が正面の敵を優先する強さ
const RETARGET := 0.6      # 狙う相手を選び直す間隔（秒）。短いとふらふらする
const FIRST := ["guardian", "striker", "mage", "archer", "guardian", "striker"]
const JOIN := 7            # 1ウェーブごとに加わる仲間（お店の代わり）
const JOIN_ROLES := ["guardian", "guardian", "striker", "striker", "mage", "archer", "archer", "dragon", "assassin"]
const GROWTH := 0.48
const WAVES := ["swarm", "swarm", "shooter", "charge", "tank", "mixed", "shooter", "boss"]
const WAVE_NAMES := {"swarm": "群れ", "shooter": "射手", "charge": "突撃", "tank": "重装", "mixed": "混成", "boss": "大鬼"}

var phase := "title"
var wave := 0
var wait := 0.0
var battle_t := 0.0
var spawn_t := 0.0
var speed := 1
var allies: Array = []
var enemies: Array = []
var spawn_queue: Array = []
var effects: Array = []
var back_line := -1.0
var next_id := 0
var rng := RandomNumberGenerator.new()
var font: Font
var sim_mode := false
var title_buttons: Array = []
var speed_button: Button


func _ready() -> void:
	rng.randomize()
	get_window().content_scale_size = Vector2i(int(W), int(H))
	font = load("res://fonts/jp_font.ttf") if ResourceLoader.exists("res://fonts/jp_font.ttf") else ThemeDB.fallback_font
	title_buttons = [
		_button("最初から遊ぶ", Rect2(212, 230, 200, 56), start.bind(false)),
		_button("大人数で見る（36体）", Rect2(432, 230, 200, 56), start.bind(true)),
	]
	speed_button = _button("はやさ ×1", Rect2(724, 10, 108, 44), _on_speed)
	_show_title(true)


func _button(text: String, r: Rect2, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.position = r.position
	b.size = r.size
	b.add_theme_font_override("font", font)
	b.add_theme_font_size_override("font_size", 17)
	b.pressed.connect(cb)
	add_child(b)
	return b


func _show_title(v: bool) -> void:
	for b in title_buttons:
		b.visible = v
	speed_button.visible = not v


func _on_speed() -> void:
	speed = speed % 3 + 1
	speed_button.text = "はやさ ×%d" % speed


func start(crowd: bool) -> void:
	allies.clear()
	enemies.clear()
	effects.clear()
	wave = 5 if crowd else 0
	if crowd:
		for i in 36:
			_join(["guardian", "striker", "mage", "archer", "dragon", "assassin", "guardian", "striker", "archer"][i % 9])
	else:
		for role in FIRST:
			_join(role)
	_show_title(false)
	_next_wave(false)


func _next_wave(join: bool) -> void:
	wave += 1
	if join:
		for i in JOIN:
			_join(JOIN_ROLES[rng.randi_range(0, JOIN_ROLES.size() - 1)])
	_arrange()
	phase = "ready"
	wait = 1.8


func _join(role: String) -> void:
	allies.append(_make(Base.CARDS[role], role, 0, Vector2(-20.0 - rng.randf() * 60.0, rng.randf_range(TOP, BOTTOM)), 1.0))


func _make(c: Dictionary, role: String, side: int, pos: Vector2, mult: float) -> Dictionary:
	next_id += 1
	# 仲間は、縦型で正確さ 90% で描いたときと同じ強さ
	var m: float = mult
	if side == 0:
		m = 1.2 * (1.0 if Base.START_CARDS.has(role) else float(Base.UNLOCK_MULT))
	return {"id": next_id, "role": role, "side": side, "letter": c["letter"], "color": c["color"], "pos": pos, "home": pos,
		"hp": float(c["hp"]) * m, "max_hp": float(c["hp"]) * m, "atk": float(c["atk"]) * m, "range": float(c["range"]),
		"speed": float(c["speed"]), "cd": 0.0, "cd_max": float(c["cd"]), "splash": float(c["splash"]), "taunt": bool(c.get("taunt", false)),
		"radius": float(c["radius"]), "row": String(c.get("row", "")), "armor": float(c.get("armor", 1.0)), "dive": bool(c.get("dive", false)),
		"flash": 0.0, "target": {}, "think": 0.0, "pushed": 0.0, "fighting": false}


# 列ごとに、前後2〜3列に分けて縦に並べる
func _arrange() -> void:
	for row in HOME_X:
		var list: Array = allies.filter(func(u: Dictionary) -> bool: return u["row"] == row)
		var per := 9
		for i in list.size():
			var col: int = i / per
			var in_col: int = mini(per, list.size() - col * per)
			list[i]["home"] = Vector2(float(HOME_X[row]) - 26.0 * col, TOP + (BOTTOM - TOP) * (float(i % per) + 0.5) / float(in_col))


func _build_wave(kind: String, n: int) -> Array:
	var q: Array = []
	var add := func(role: String, k: int) -> void:
		for i in k:
			q.append(role)
	match kind:
		"swarm": add.call("swarm", 10 + n * 3)
		"tank":
			add.call("tank", 1 + n)
			add.call("swarm", 4)
		"shooter":
			add.call("shooter", 3 + n)
			add.call("swarm", 3)
		"charge":
			add.call("charger", 3 + n)
			add.call("swarm", 3)
		"boss":
			add.call("swarm", 4)
			add.call("boss", 1)
			add.call("shooter", 3)
			return q
		_:
			add.call("swarm", 6 + n * 2)
			add.call("charger", 1 + n / 3)
			add.call("tank", 1 + n / 2)
			add.call("shooter", 2 + n / 2)
	for i in range(q.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var t: String = q[i]
		q[i] = q[j]
		q[j] = t
	return q


func _process(delta: float) -> void:
	if not sim_mode:
		for i in speed:
			tick(minf(delta, 0.05))
		queue_redraw()


func tick(delta: float) -> void:
	match phase:
		"ready", "clear":
			for u in allies:
				u["pos"] = (u["pos"] as Vector2).move_toward(u["home"], 260.0 * delta)
			wait -= delta
			if wait <= 0.0:
				if phase == "clear":
					_next_wave(true)
				else:
					phase = "battle"
					battle_t = 0.0
					spawn_t = 0.0
					spawn_queue = _build_wave(WAVES[wave - 1], wave)
		"battle":
			step(delta)
	for fx in effects:
		fx["ttl"] -= delta
	effects = effects.filter(func(f: Dictionary) -> bool: return f["ttl"] > 0.0)


func step(delta: float) -> void:
	battle_t += delta
	spawn_t -= delta
	if spawn_t <= 0.0 and not spawn_queue.is_empty():
		var kind: String = spawn_queue.pop_front()
		enemies.append(_make(Base.ENEMIES[kind], kind, 1, Vector2(W + 20.0, rng.randf_range(TOP + 10.0, BOTTOM - 10.0)), 1.0 + GROWTH * float(wave - 1)))
		spawn_t = 0.45
	var sum := 0.0
	var n := 0
	for u in allies:
		if u["row"] != "front":
			sum += (u["pos"] as Vector2).x
			n += 1
	back_line = sum / n if n > 0 else -1.0
	for u in allies:
		_update(u, enemies, delta)
	for e in enemies:
		_update(e, allies, delta)
	_spread(allies)
	_spread(enemies)
	allies = allies.filter(func(u: Dictionary) -> bool: return u["hp"] > 0.0)
	enemies = enemies.filter(func(u: Dictionary) -> bool: return u["hp"] > 0.0)
	if allies.is_empty():
		_end(false)
	elif enemies.is_empty() and spawn_queue.is_empty():
		if wave >= MAX_WAVE:
			_end(true)
			return
		for u in allies:
			u["hp"] = float(u["hp"]) + (float(u["max_hp"]) - float(u["hp"])) * 0.5
			u["target"] = {}
		_arrange()
		phase = "clear"
		wait = 1.6


func _end(win: bool) -> void:
	phase = "win" if win else "lose"
	_show_title(true)


func _reach(u: Dictionary, t: Dictionary) -> float:
	return float(u["range"]) + float(u["radius"]) + float(t["radius"])


func _update(u: Dictionary, foes: Array, delta: float) -> void:
	if u["hp"] <= 0.0:
		return
	u["cd"] -= delta
	u["think"] -= delta
	u["pushed"] = maxf(u["pushed"] - delta, 0.0)
	u["flash"] = maxf(u["flash"] - delta, 0.0)
	var pos: Vector2 = u["pos"]
	var t: Dictionary = u["target"]
	var alive: bool = not t.is_empty() and t["hp"] > 0.0
	# 届いている相手は、倒すまで変えない。届いていないときだけ、ときどき選び直す
	if not alive or (u["think"] <= 0.0 and pos.distance_to(t["pos"]) > _reach(u, t)):
		t = _choose(u, foes)
		u["target"] = t
		u["think"] = RETARGET
	var ally: bool = u["side"] == 0
	u["fighting"] = false
	if t.is_empty():
		if not ally:
			u["pos"] = pos + Vector2(-float(u["speed"]) * delta, 0.0)
		return
	var tp: Vector2 = t["pos"]
	if pos.distance_to(tp) <= _reach(u, t):
		u["fighting"] = true
		if u["cd"] <= 0.0:
			u["cd"] = u["cd_max"]
			_attack(u, t, foes)
		return
	var step_v: Vector2 = pos.direction_to(tp) * float(u["speed"]) * delta
	if ally and u["row"] == "front" and u["role"] != "assassin" and back_line >= 0.0 and step_v.x > 0.0:
		# 後ろの仲間を置いていかない
		step_v.x = clampf(back_line + LEAD - pos.x, 0.0, step_v.x)
		if step_v.x <= 0.01:
			return  # 後ろを待つ間は、上下にも動かない（ふらふらして見える）
	if u["pushed"] > 0.0:
		step_v.y = 0.0  # 押された直後は、押し返さない
	if absf(tp.x - pos.x) > 200.0:
		step_v.y *= 0.3  # 遠いうちは、ほぼまっすぐ前へ進む
	u["pos"] = pos + step_v


func _choose(u: Dictionary, foes: Array) -> Dictionary:
	var pos: Vector2 = u["pos"]
	var ally: bool = u["side"] == 0
	var best: Dictionary = {}
	var best_d := INF
	if not ally and pos.x < 60.0:
		u["chase"] = true  # すれ違って左端まで来た敵は、最後まで追う
	var sight: float = SIGHT if ally else (INF if u.get("chase", false) else maxf(150.0, float(u["range"]) + 50.0))
	if u["dive"] or (ally and u["role"] == "assassin"):
		sight = 900.0
	for f in foes:
		if f["hp"] <= 0.0:
			continue
		var fp: Vector2 = f["pos"]
		if ally and fp.x > W - 10.0:
			continue  # まだ画面に入っていない敵は狙わない
		var d: float = pos.distance_to(fp)
		if d > sight:
			continue
		if ally and u["row"] == "front" and u["role"] != "assassin":
			d += absf(fp.y - pos.y) * LANE  # 自分の正面の敵を先に相手する（上下に振られない）
		if ally and u["role"] == "assassin" and f["range"] > 40.0:
			d -= 1000.0  # 影の刺客は、遠くから撃つ敵を先に狙う
		if not ally and f["taunt"]:
			d -= 70.0 if not u["dive"] or d > 90.0 else 2000.0  # 突撃兵も、守護者のそばでは止められる
		if u["dive"] and f["row"] != "front":
			d -= 1000.0
		if d < best_d:
			best_d = d
			best = f
	return best


func _attack(u: Dictionary, t: Dictionary, foes: Array) -> void:
	var dmg: float = u["atk"]
	if u["side"] == 1 and battle_t > Base.RAGE_AFTER:
		dmg *= pow(2.0, (battle_t - Base.RAGE_AFTER) / Base.RAGE_STEP)
	if u["range"] > 40.0:
		effects.append({"type": "shot", "from": u["pos"], "to": t["pos"], "ttl": 0.15, "max": 0.15, "color": u["color"]})
	if u["splash"] > 0.0:
		effects.append({"type": "ring", "pos": t["pos"], "r": u["splash"], "ttl": 0.25, "max": 0.25, "color": u["color"]})
		for f in foes:
			if (f["pos"] as Vector2).distance_to(t["pos"]) <= u["splash"]:
				_hurt(u, f, dmg)
	else:
		_hurt(u, t, dmg)


func _hurt(u: Dictionary, f: Dictionary, dmg: float) -> void:
	if f["hp"] <= 0.0:
		return
	if u["range"] > 40.0:
		dmg *= float(f["armor"])
	f["hp"] -= dmg
	f["flash"] = 0.1
	if f["hp"] <= 0.0:
		effects.append({"type": "burst", "pos": f["pos"], "ttl": 0.35, "max": 0.35, "color": f["color"]})


# 重なりをほどく。押すのは上下だけ・少しずつ（前後に押すと、行ったり来たりして見える）。戦っている者は動かさない
func _spread(units: Array) -> void:
	for i in units.size():
		var a: Dictionary = units[i]
		for j in range(i + 1, units.size()):
			var b: Dictionary = units[j]
			var gap: Vector2 = b["pos"] - a["pos"]
			var over: float = float(a["radius"]) + float(b["radius"]) - gap.length()
			if over <= 3.0:
				continue
			var way: float = signf(gap.y) if absf(gap.y) > 0.5 else (1.0 if int(a["id"]) < int(b["id"]) else -1.0)
			var push: float = minf(over * 0.1, 0.6)
			if not a["fighting"]:
				a["pushed"] = 0.5
				a["pos"] = Vector2(a["pos"].x, clampf(a["pos"].y - way * push, TOP, BOTTOM))
			if not b["fighting"]:
				b["pushed"] = 0.5
				b["pos"] = Vector2(b["pos"].x, clampf(b["pos"].y + way * push, TOP, BOTTOM))


# ---------------------------------------------------------------- 描く

func _text(s: String, p: Vector2, size: int, col := Color.WHITE, width := -1.0) -> void:
	draw_string(font, p, s, HORIZONTAL_ALIGNMENT_CENTER if width > 0.0 else HORIZONTAL_ALIGNMENT_LEFT, width, size, col)


func _draw() -> void:
	draw_rect(Rect2(0, 0, W, H), Color(0.09, 0.1, 0.2))
	draw_rect(Rect2(0, TOP - 22.0, W, H), Color(0.15, 0.2, 0.2))
	for i in 7:
		draw_line(Vector2(i * 140.0 + 40.0, TOP - 22.0), Vector2(i * 140.0 - 30.0, H), Color(1, 1, 1, 0.035), 3.0)
	var all: Array = allies + enemies
	all.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["pos"].y < b["pos"].y)
	for u in all:
		_draw_unit(u)
	for fx in effects:
		var a: float = clampf(fx["ttl"] / fx["max"], 0.0, 1.0)
		var col: Color = fx["color"]
		col.a = a
		match String(fx["type"]):
			"shot": draw_line(fx["from"], fx["to"], col, 2.0)
			"ring": draw_arc(fx["pos"], float(fx["r"]) * (1.15 - 0.3 * a), 0.0, TAU, 28, col, 2.0)
			"burst": draw_circle(fx["pos"], 16.0 * (1.0 - a) + 4.0, col)
	if phase in ["title", "win", "lose"]:
		draw_rect(Rect2(0, 0, W, H), Color(0, 0, 0, 0.6))
		var head: String = {"title": "横型の試作（戦闘だけ）", "win": "8ウェーブ突破！", "lose": "全滅…  ウェーブ %d まで" % wave}[phase]
		_text(head, Vector2(0, 130), 34, Color.WHITE, W)
		_text("仲間は左から、敵は右から。全員やられたら終わり" if phase == "title" else "仲間 %d体" % allies.size(), Vector2(0, 176), 17, Color(0.85, 0.85, 0.9), W)
		return
	_text("ウェーブ %d/%d  %s" % [wave, MAX_WAVE, WAVE_NAMES[WAVES[wave - 1]]], Vector2(16, 38), 20)
	_text("仲間 %d体" % allies.size(), Vector2(300, 38), 20, Color(0.5, 1.0, 0.65))
	_text("敵 %d体" % (enemies.size() + (spawn_queue.size() if phase == "battle" else 0)), Vector2(450, 38), 20, Color(1.0, 0.6, 0.55))
	if phase == "clear":
		_text("ウェーブ %d 突破！" % wave, Vector2(0, 200), 30, Color.WHITE, W)


func _draw_unit(u: Dictionary) -> void:
	var p: Vector2 = u["pos"]
	var r: float = u["radius"]
	draw_circle(p + Vector2(0, r * 0.75), r * 0.85, Color(0, 0, 0, 0.22))
	draw_circle(p, r, Color.WHITE if u["flash"] > 0.0 else u["color"])
	draw_arc(p, r, 0.0, TAU, 24, Color(1, 1, 1, 0.85) if u["side"] == 0 else Color(0.35, 0.0, 0.0), 1.8)
	draw_string(font, Vector2(p.x - r, p.y + r * 0.4), u["letter"], HORIZONTAL_ALIGNMENT_CENTER, r * 2.0, int(r * 1.15), Color(0, 0, 0, 0.85))
	var bw: float = clampf(float(u["max_hp"]) / 8.0, 12.0, 46.0)
	draw_rect(Rect2(p.x - bw / 2.0, p.y - r - 7.0, bw, 4), Color(0, 0, 0, 0.7))
	draw_rect(Rect2(p.x - bw / 2.0, p.y - r - 7.0, bw * clampf(u["hp"] / u["max_hp"], 0.0, 1.0), 4), Color(0.3, 1.0, 0.45) if u["side"] == 0 else Color(1.0, 0.35, 0.3))
