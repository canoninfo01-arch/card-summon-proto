extends Node2D
# 試作：カードを描く召喚
# 確かめること：①3枚から選ぶのが楽しいか ②腕の差が見えるか ③もう一回やりたくなるか
# 流れ：次の敵の予告 → 3枚配る → 1枚選ぶ → 制限時間内に何度も描く（速さ→数／正確さ→強さ）→ オートバトル

const Shapes = preload("res://scripts/Shapes.gd")

const W := 390.0
const H := 844.0
const BASE_Y := 760.0
const MAX_WAVE := 5
const BASE_HP_MAX := 20
const DRAW_TIME := 7.0
const MAX_SUMMONS := 6
const DRAW_CENTER := Vector2(195, 400)
const DRAW_RADIUS := 115.0
const TOL := 22.0
const MIN_COVERAGE := 0.6
const FAIL_Q := 0.5
const PERFECT_Q := 0.85

const CARDS := {
	"guardian": {"name": "守護者", "letter": "守", "shape": "square", "shape_name": "四角", "desc": "壁\n敵を引きつける", "diff": "易しい",
		"color": Color(0.45, 0.7, 1.0), "hp": 220.0, "atk": 6.0, "range": 6.0, "speed": 45.0, "cd": 1.0, "splash": 0.0, "taunt": true, "radius": 13.0, "row": "front"},
	"striker": {"name": "剣士", "letter": "剣", "shape": "triangle", "shape_name": "三角", "desc": "近接\n一体に大ダメージ", "diff": "易しい",
		"color": Color(1.0, 0.6, 0.3), "hp": 90.0, "atk": 30.0, "range": 6.0, "speed": 75.0, "cd": 0.9, "splash": 0.0, "taunt": false, "radius": 11.0, "row": "front"},
	"mage": {"name": "魔導士", "letter": "魔", "shape": "circle", "shape_name": "円", "desc": "遠距離・範囲\n群れに強い", "diff": "易しい",
		"color": Color(0.75, 0.5, 1.0), "hp": 60.0, "atk": 14.0, "range": 150.0, "speed": 40.0, "cd": 1.5, "splash": 55.0, "taunt": false, "radius": 10.0, "row": "back"},
	"archer": {"name": "弓兵", "letter": "弓", "shape": "bolt", "shape_name": "稲妻", "desc": "遠距離・単体\n射手に強い", "diff": "ふつう",
		"color": Color(0.4, 1.0, 0.5), "hp": 65.0, "atk": 16.0, "range": 190.0, "speed": 45.0, "cd": 0.8, "splash": 0.0, "taunt": false, "radius": 10.0, "row": "back"},
	"dragon": {"name": "竜", "letter": "竜", "shape": "star", "shape_name": "星", "desc": "何でも強い\n数は出にくい", "diff": "難しい",
		"color": Color(1.0, 0.85, 0.2), "hp": 320.0, "atk": 38.0, "range": 120.0, "speed": 50.0, "cd": 1.1, "splash": 45.0, "taunt": false, "radius": 17.0, "row": "mid"},
}

const ENEMIES := {
	"swarm": {"letter": "鬼", "color": Color(1.0, 0.4, 0.35), "hp": 28.0, "atk": 5.0, "range": 6.0, "speed": 55.0, "cd": 0.8, "splash": 0.0, "radius": 9.0, "base_dmg": 1},
	"tank": {"letter": "重", "color": Color(0.75, 0.3, 0.3), "hp": 260.0, "atk": 20.0, "range": 6.0, "speed": 24.0, "cd": 1.3, "splash": 0.0, "radius": 16.0, "base_dmg": 3},
	"shooter": {"letter": "射", "color": Color(1.0, 0.55, 0.75), "hp": 45.0, "atk": 9.0, "range": 150.0, "speed": 40.0, "cd": 1.2, "splash": 0.0, "radius": 10.0, "base_dmg": 1},
}

const WAVE_TYPES := {
	"swarm": "群れの波（弱いのが大量に来る）",
	"tank": "重装の波（硬いのが来る）",
	"shooter": "射手の波（遠くから撃ってくる）",
	"mixed": "混成の波（全部来る）",
}

const DECK := ["guardian", "guardian", "guardian", "striker", "striker", "mage", "mage", "archer", "archer", "dragon"]
const ROW_Y := {"front": 610.0, "mid": 655.0, "back": 700.0}

var phase: String = ""
var phase_wait: float = 0.0
var wave: int = 0
var base_hp: int = BASE_HP_MAX
var allies: Array = []
var enemies: Array = []
var effects: Array = []
var pending: Array = []
var spawn_queue: Array = []
var spawn_timer: float = 0.0
var draw_pile: Array = []
var discard: Array = []
var hand: Array = []
var next_wave_type: String = ""
var chosen: String = ""
var draw_time_left: float = 0.0
var guide_poly_px := PackedVector2Array()
var guide_pts := PackedVector2Array()
var trace := PackedVector2Array()
var tracing: bool = false
var lap_q: Array = []
var rng := RandomNumberGenerator.new()
var font: Font

var ui_root: Control
var top_label: Label
var preview_label: Label
var msg_label: Label
var timer_label: Label
var count_label: Label
var retry_button: Button
var card_buttons: Array[Button] = []


func _ready() -> void:
	rng.randomize()
	_load_font()
	_build_ui()
	_new_game()


func _load_font() -> void:
	# Web 版では端末の日本語フォントが使えないので、CI で入れた IPA ゴシックを使う（SIGIL と同じ方式）
	if ResourceLoader.exists("res://fonts/jp_font.ttf"):
		font = load("res://fonts/jp_font.ttf") as Font
	if font == null:
		font = ThemeDB.fallback_font


# ---------------------------------------------------------------- UI

func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	ui_root = Control.new()
	ui_root.position = Vector2.ZERO
	ui_root.size = Vector2(W, H)
	ui_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var th := Theme.new()
	th.default_font = font
	th.default_font_size = 18
	ui_root.theme = th
	layer.add_child(ui_root)

	top_label = _make_label(Vector2(10, 8), Vector2(370, 30), 17, HORIZONTAL_ALIGNMENT_LEFT)
	preview_label = _make_label(Vector2(10, 40), Vector2(370, 70), 18, HORIZONTAL_ALIGNMENT_CENTER)
	timer_label = _make_label(Vector2(10, 145), Vector2(370, 40), 24, HORIZONTAL_ALIGNMENT_CENTER)
	msg_label = _make_label(Vector2(10, 205), Vector2(370, 80), 24, HORIZONTAL_ALIGNMENT_CENTER)
	count_label = _make_label(Vector2(10, 535), Vector2(370, 50), 32, HORIZONTAL_ALIGNMENT_CENTER)

	for i in 3:
		var b := Button.new()
		b.position = Vector2(10.0 + float(i) * 127.0, 300.0)
		b.size = Vector2(116, 200)
		b.add_theme_font_size_override("font_size", 16)
		b.pressed.connect(_on_card_pressed.bind(i))
		ui_root.add_child(b)
		card_buttons.append(b)

	retry_button = Button.new()
	retry_button.text = "もう一回"
	retry_button.position = Vector2(115, 330)
	retry_button.size = Vector2(160, 64)
	retry_button.add_theme_font_size_override("font_size", 24)
	retry_button.pressed.connect(_new_game)
	ui_root.add_child(retry_button)


func _make_label(pos: Vector2, sz: Vector2, fsize: int, align: HorizontalAlignment) -> Label:
	var l := Label.new()
	l.position = pos
	l.size = sz
	l.horizontal_alignment = align
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", fsize)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 5)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_root.add_child(l)
	return l


func _set_cards_visible(v: bool) -> void:
	for b in card_buttons:
		b.visible = v


func _popup(text: String, col: Color) -> void:
	var l := _make_label(Vector2(10, 470), Vector2(370, 40), 20, HORIZONTAL_ALIGNMENT_CENTER)
	l.text = text
	l.add_theme_color_override("font_color", col)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(l, "position:y", 400.0, 1.2)
	tw.tween_property(l, "modulate:a", 0.0, 1.2).set_delay(0.5)
	tw.chain().tween_callback(l.queue_free)


func _update_top() -> void:
	top_label.text = "ウェーブ %d/%d　陣地HP %d/%d　仲間 %d体" % [clampi(wave, 1, MAX_WAVE), MAX_WAVE, base_hp, BASE_HP_MAX, allies.size()]


# ---------------------------------------------------------------- 進行

func _new_game() -> void:
	wave = 0
	base_hp = BASE_HP_MAX
	allies.clear()
	enemies.clear()
	effects.clear()
	pending.clear()
	spawn_queue.clear()
	hand.clear()
	discard.clear()
	draw_pile = DECK.duplicate()
	draw_pile.shuffle()
	retry_button.visible = false
	msg_label.text = ""
	_next_wave()


func _next_wave() -> void:
	wave += 1
	if wave > MAX_WAVE:
		wave = MAX_WAVE
		_game_over(true)
		return
	if wave == MAX_WAVE:
		next_wave_type = "mixed"
	else:
		var keys: Array = ["swarm", "tank", "shooter", "mixed"]
		next_wave_type = keys[rng.randi_range(0, keys.size() - 1)]
	_deal()


func _deal() -> void:
	discard.append_array(hand)
	hand.clear()
	for i in 3:
		if draw_pile.is_empty():
			draw_pile = discard.duplicate()
			discard.clear()
			draw_pile.shuffle()
		hand.append(draw_pile.pop_back())
	phase = "deal"
	for i in 3:
		var c: Dictionary = CARDS[hand[i]]
		card_buttons[i].text = "%s\n\n%s\n\n%s\n\n描く：%s\n（%s）" % [c["name"], c["letter"], c["desc"], c["shape_name"], c["diff"]]
		card_buttons[i].add_theme_color_override("font_color", c["color"])
	_set_cards_visible(true)
	preview_label.text = "次の敵：" + String(WAVE_TYPES[next_wave_type])
	msg_label.text = "カードを1枚選ぶ"


func _on_card_pressed(i: int) -> void:
	if phase != "deal":
		return
	chosen = hand[i]
	_start_draw()


func _start_draw() -> void:
	phase = "draw"
	_set_cards_visible(false)
	var c: Dictionary = CARDS[chosen]
	preview_label.text = "%sの魔法陣を、何度もなぞれ\n速さ→数／正確さ→強さ" % c["name"]
	msg_label.text = ""
	var poly: PackedVector2Array = Shapes.polyline(c["shape"])
	guide_poly_px = PackedVector2Array()
	for p in poly:
		guide_poly_px.append(DRAW_CENTER + p * DRAW_RADIUS)
	guide_pts = Shapes.sample(guide_poly_px, 8.0)
	trace = PackedVector2Array()
	tracing = false
	lap_q.clear()
	pending.clear()
	draw_time_left = DRAW_TIME
	count_label.text = "召喚 0"


func _unhandled_input(event: InputEvent) -> void:
	if phase != "draw":
		return
	if event is InputEventScreenTouch:
		var st: InputEventScreenTouch = event
		if st.index != 0:
			return
		if st.pressed:
			tracing = true
			trace = PackedVector2Array([st.position])
		else:
			if tracing:
				_finish_lap(trace)
			tracing = false
			trace = PackedVector2Array()
	elif event is InputEventScreenDrag:
		var sd: InputEventScreenDrag = event
		if tracing and sd.index == 0:
			_add_trace_point(sd.position)


func _add_trace_point(pos: Vector2) -> void:
	if not trace.is_empty():
		var prev: Vector2 = trace[trace.size() - 1]
		var n: int = int(prev.distance_to(pos) / 6.0)
		for k in range(1, n):
			trace.append(prev.lerp(pos, float(k) / float(n)))
	trace.append(pos)


# 指を離したら1回分として採点する
func _finish_lap(t: PackedVector2Array) -> void:
	if phase != "draw" or lap_q.size() >= MAX_SUMMONS:
		return
	var r: Dictionary = Shapes.score(t, guide_pts, TOL)
	var cov: float = r["coverage"]
	if cov < MIN_COVERAGE:
		_popup("描き切れていない…（%d%%）" % int(cov * 100.0), Color(0.7, 0.7, 0.7))
		return
	var q: float = r["quality"]
	lap_q.append(q)
	var u: Dictionary = _make_ally(chosen, q)
	pending.append(u)
	var head: String = ""
	var col := Color(0.85, 0.95, 1.0)
	if q >= PERFECT_Q:
		head = "完璧！ "
		col = Color(1.0, 0.9, 0.3)
	elif q < FAIL_Q:
		head = "儀式失敗… "
		col = Color(0.65, 0.65, 0.7)
	_popup("%s正確さ %d%% → HP %d / 攻 %d" % [head, int(q * 100.0), int(u["max_hp"]), int(u["atk"])], col)
	count_label.text = "召喚 %d" % lap_q.size()
	if lap_q.size() >= MAX_SUMMONS:
		_end_draw()


func _end_draw() -> void:
	if phase != "draw":
		return
	phase = "result"
	phase_wait = 1.6
	tracing = false
	trace = PackedVector2Array()
	timer_label.text = ""
	var n: int = pending.size()
	if n == 0:
		msg_label.text = "召喚できなかった…"
	else:
		var sum: float = 0.0
		for q in lap_q:
			sum += float(q)
		msg_label.text = "%d体 召喚！\n平均の正確さ %d%%" % [n, int(sum / float(n) * 100.0)]
	allies.append_array(pending)
	pending.clear()
	_arrange_homes()


func _start_battle() -> void:
	phase = "battle"
	msg_label.text = ""
	count_label.text = ""
	preview_label.text = "ウェーブ %d：%s" % [wave, String(WAVE_TYPES[next_wave_type])]
	spawn_queue = _build_wave(next_wave_type, wave)
	spawn_timer = 0.5


func _build_wave(kind: String, n: int) -> Array:
	var q: Array = []
	match kind:
		"swarm":
			for i in 10 + n * 3:
				q.append("swarm")
		"tank":
			for i in 1 + n:
				q.append("tank")
			for i in 4:
				q.append("swarm")
		"shooter":
			for i in 3 + n:
				q.append("shooter")
			for i in 3:
				q.append("swarm")
		_:
			for i in 6 + n * 2:
				q.append("swarm")
			for i in 1 + int(n / 2):
				q.append("tank")
			for i in 2 + int(n / 2):
				q.append("shooter")
	q.shuffle()
	return q


func _wave_cleared() -> void:
	for u in allies:
		var mx: float = u["max_hp"]
		var hp: float = u["hp"]
		u["hp"] = minf(mx, hp + (mx - hp) * 0.5)
	_arrange_homes()
	phase = "cleared"
	phase_wait = 1.4
	msg_label.text = "ウェーブ %d 突破！" % wave


func _game_over(win: bool) -> void:
	phase = "end"
	_set_cards_visible(false)
	timer_label.text = ""
	count_label.text = ""
	preview_label.text = ""
	if win:
		msg_label.text = "全ウェーブ突破！\n仲間 %d体が生き残った" % allies.size()
	else:
		msg_label.text = "陣地が落ちた…\nウェーブ %d で敗北" % wave
	retry_button.visible = true


# ---------------------------------------------------------------- ユニット

func _make_ally(role: String, q: float) -> Dictionary:
	var c: Dictionary = CARDS[role]
	# 正確さ 0% → 0.35倍、100% → 1.3倍
	var m: float = 0.35 + 0.95 * q
	var col: Color = c["color"]
	if q < FAIL_Q:
		col = col.darkened(0.45)
	var hp: float = float(c["hp"]) * m
	return {
		"side": 0, "role": role, "letter": c["letter"], "color": col, "q": q,
		"pos": Vector2(rng.randf_range(150.0, 240.0), BASE_Y - 20.0), "home": Vector2(W / 2.0, 650.0),
		"hp": hp, "max_hp": hp, "atk": float(c["atk"]) * m,
		"range": c["range"], "speed": c["speed"], "cd": 0.0, "cd_max": c["cd"], "splash": c["splash"],
		"taunt": c["taunt"], "radius": float(c["radius"]) * (0.85 + 0.3 * q), "row": c["row"], "flash": 0.0, "base_dmg": 0,
	}


func _make_enemy(kind: String) -> Dictionary:
	var e: Dictionary = ENEMIES[kind]
	var mult: float = 1.0 + 0.2 * float(wave - 1)
	var hp: float = float(e["hp"]) * mult
	return {
		"side": 1, "role": kind, "letter": e["letter"], "color": e["color"], "q": 1.0,
		"pos": Vector2(rng.randf_range(30.0, W - 30.0), 100.0), "home": Vector2.ZERO,
		"hp": hp, "max_hp": hp, "atk": float(e["atk"]) * mult,
		"range": e["range"], "speed": e["speed"], "cd": 0.0, "cd_max": e["cd"], "splash": e["splash"],
		"taunt": false, "radius": e["radius"], "row": "", "flash": 0.0, "base_dmg": e["base_dmg"],
	}


func _arrange_homes() -> void:
	var rows := {"front": [], "mid": [], "back": []}
	for u in allies:
		var key: String = u["row"]
		var list: Array = rows[key]
		list.append(u)
	for key in rows:
		var list: Array = rows[key]
		var n: int = list.size()
		for i in n:
			var u: Dictionary = list[i]
			var x: float = W * (float(i) + 0.5) / float(n)
			u["home"] = Vector2(x, float(ROW_Y[key]))


# ---------------------------------------------------------------- 毎フレーム

func _process(delta: float) -> void:
	match phase:
		"draw":
			draw_time_left -= delta
			timer_label.text = "残り %.1f 秒" % maxf(draw_time_left, 0.0)
			if draw_time_left <= 0.0:
				if tracing:
					_finish_lap(trace)
				_end_draw()
		"result":
			phase_wait -= delta
			if phase_wait <= 0.0:
				_start_battle()
		"battle":
			step_battle(delta)
		"cleared":
			phase_wait -= delta
			if phase_wait <= 0.0:
				_next_wave()
		_:
			# 配る画面・終了画面でも、仲間は持ち場に戻る
			for u in allies:
				var p: Vector2 = u["pos"]
				var home: Vector2 = u["home"]
				u["pos"] = p.move_toward(home, float(u["speed"]) * delta)
	_update_effects(delta)
	_update_top()
	queue_redraw()


func step_battle(delta: float) -> void:
	spawn_timer -= delta
	if spawn_timer <= 0.0 and not spawn_queue.is_empty():
		var kind: String = spawn_queue.pop_front()
		enemies.append(_make_enemy(kind))
		spawn_timer = 0.45
	for u in allies:
		_update_unit(u, enemies, delta, true)
	for e in enemies:
		_update_unit(e, allies, delta, false)
	_separate(allies)
	_separate(enemies)
	for e in enemies:
		var p: Vector2 = e["pos"]
		if p.y >= BASE_Y and float(e["hp"]) > 0.0:
			base_hp -= int(e["base_dmg"])
			e["hp"] = 0.0
			effects.append({"type": "burst", "pos": p, "ttl": 0.4, "max": 0.4, "color": Color(1.0, 0.3, 0.2)})
	allies = allies.filter(func(u: Dictionary) -> bool: return float(u["hp"]) > 0.0)
	enemies = enemies.filter(func(u: Dictionary) -> bool: return float(u["hp"]) > 0.0)
	if base_hp <= 0:
		base_hp = 0
		_game_over(false)
		return
	if spawn_queue.is_empty() and enemies.is_empty():
		_wave_cleared()


func _update_unit(u: Dictionary, foes: Array, delta: float, is_ally: bool) -> void:
	if float(u["hp"]) <= 0.0:
		return
	u["cd"] = float(u["cd"]) - delta
	u["flash"] = maxf(float(u["flash"]) - delta, 0.0)
	var pos: Vector2 = u["pos"]
	var speed: float = u["speed"]
	var target: Dictionary = _pick_target(u, foes, is_ally)
	if target.is_empty():
		var dest: Vector2 = u["home"] if is_ally else Vector2(pos.x, BASE_Y + 30.0)
		u["pos"] = pos.move_toward(dest, speed * delta)
		return
	var tpos: Vector2 = target["pos"]
	var reach: float = float(u["range"]) + float(u["radius"]) + float(target["radius"])
	if pos.distance_to(tpos) > reach:
		u["pos"] = pos.move_toward(tpos, speed * delta)
	elif float(u["cd"]) <= 0.0:
		u["cd"] = u["cd_max"]
		_attack(u, target, foes)


func _pick_target(u: Dictionary, foes: Array, is_ally: bool) -> Dictionary:
	var pos: Vector2 = u["pos"]
	var aggro: float = 320.0 if is_ally else maxf(140.0, float(u["range"]) + 40.0)
	var best: Dictionary = {}
	var best_d: float = INF
	for f in foes:
		if float(f["hp"]) <= 0.0:
			continue
		var fp: Vector2 = f["pos"]
		var d: float = pos.distance_to(fp)
		if not is_ally and bool(f["taunt"]):
			d -= 70.0  # 守護者は狙われやすい
		if d < best_d and d < aggro:
			best_d = d
			best = f
	return best


func _attack(u: Dictionary, target: Dictionary, foes: Array) -> void:
	var dmg: float = u["atk"]
	var tpos: Vector2 = target["pos"]
	var splash: float = u["splash"]
	var col: Color = u["color"]
	if float(u["range"]) > 40.0:
		effects.append({"type": "shot", "from": u["pos"], "to": tpos, "ttl": 0.15, "max": 0.15, "color": col})
	if splash > 0.0:
		effects.append({"type": "ring", "pos": tpos, "r": splash, "ttl": 0.25, "max": 0.25, "color": col})
		for f in foes:
			var fp: Vector2 = f["pos"]
			if fp.distance_to(tpos) <= splash:
				_damage(f, dmg)
	else:
		_damage(target, dmg)


func _damage(f: Dictionary, dmg: float) -> void:
	if float(f["hp"]) <= 0.0:
		return
	f["hp"] = float(f["hp"]) - dmg
	f["flash"] = 0.1
	if float(f["hp"]) <= 0.0:
		effects.append({"type": "burst", "pos": f["pos"], "ttl": 0.35, "max": 0.35, "color": f["color"]})


func _separate(units: Array) -> void:
	var n: int = units.size()
	for i in n:
		var a: Dictionary = units[i]
		for j in range(i + 1, n):
			var b: Dictionary = units[j]
			var pa: Vector2 = a["pos"]
			var pb: Vector2 = b["pos"]
			var min_d: float = float(a["radius"]) + float(b["radius"])
			var d: float = pa.distance_to(pb)
			if d < min_d:
				var dir: Vector2 = (pb - pa).normalized() if d > 0.01 else Vector2(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0)).normalized()
				var push: Vector2 = dir * (min_d - d) * 0.5
				a["pos"] = pa - push
				b["pos"] = pb + push


func _update_effects(delta: float) -> void:
	for fx in effects:
		fx["ttl"] = float(fx["ttl"]) - delta
	effects = effects.filter(func(fx: Dictionary) -> bool: return float(fx["ttl"]) > 0.0)


# ---------------------------------------------------------------- 描画

func _draw() -> void:
	draw_rect(Rect2(0, 0, W, H), Color(0.05, 0.05, 0.12))
	draw_rect(Rect2(0, BASE_Y, W, H - BASE_Y), Color(0.14, 0.11, 0.06))
	draw_line(Vector2(0, BASE_Y), Vector2(W, BASE_Y), Color(0.95, 0.8, 0.3, 0.7), 3.0)
	for u in allies:
		_draw_unit(u)
	for e in enemies:
		_draw_unit(e)
	for fx in effects:
		_draw_effect(fx)
	if phase == "draw" or phase == "result":
		draw_rect(Rect2(0, 0, W, H), Color(0, 0, 0, 0.6))
		draw_polyline(guide_poly_px, Color(1, 1, 1, 0.12), TOL * 2.0)
		draw_polyline(guide_poly_px, Color(1.0, 0.9, 0.5, 0.9), 3.0)
		if trace.size() >= 2:
			draw_polyline(trace, Color(0.5, 1.0, 1.0), 5.0)
		if phase == "draw":
			var ratio: float = clampf(draw_time_left / DRAW_TIME, 0.0, 1.0)
			draw_rect(Rect2(20, 190, 350, 8), Color(1, 1, 1, 0.15))
			draw_rect(Rect2(20, 190, 350.0 * ratio, 8), Color(1.0, 0.8, 0.3))


func _draw_unit(u: Dictionary) -> void:
	var p: Vector2 = u["pos"]
	var r: float = u["radius"]
	var col: Color = u["color"]
	if float(u["flash"]) > 0.0:
		col = Color.WHITE
	var is_ally: bool = int(u["side"]) == 0
	draw_circle(p, r, col)
	if is_ally:
		var q: float = u["q"]
		var ring := Color(1, 1, 1, 0.8)
		if q >= PERFECT_Q:
			ring = Color(1.0, 0.85, 0.2)
			draw_arc(p, r + 3.0, 0.0, TAU, 24, ring, 2.0)
		draw_arc(p, r, 0.0, TAU, 24, ring, 1.5)
	else:
		draw_arc(p, r, 0.0, TAU, 24, Color(0.3, 0.0, 0.0), 2.0)
	var letter: String = u["letter"]
	var fs: int = int(r * 1.15)
	draw_string(font, Vector2(p.x - r, p.y + r * 0.4), letter, HORIZONTAL_ALIGNMENT_CENTER, r * 2.0, fs, Color(0, 0, 0, 0.85))
	# HPバーの長さは最大HPに比例（強い個体ほど長い）
	var mx: float = u["max_hp"]
	var bw: float = clampf(mx / 8.0, 12.0, 46.0)
	var ratio: float = clampf(float(u["hp"]) / mx, 0.0, 1.0)
	var y: float = p.y - r - 7.0
	draw_rect(Rect2(p.x - bw / 2.0, y, bw, 4), Color(0, 0, 0, 0.7))
	draw_rect(Rect2(p.x - bw / 2.0, y, bw * ratio, 4), Color(0.3, 1.0, 0.45) if is_ally else Color(1.0, 0.35, 0.3))


func _draw_effect(fx: Dictionary) -> void:
	var a: float = clampf(float(fx["ttl"]) / float(fx["max"]), 0.0, 1.0)
	var col: Color = fx["color"]
	col.a = a
	match String(fx["type"]):
		"shot":
			draw_line(fx["from"], fx["to"], col, 2.0)
		"ring":
			draw_arc(fx["pos"], float(fx["r"]) * (1.15 - 0.3 * a), 0.0, TAU, 28, col, 2.0)
		"burst":
			draw_circle(fx["pos"], 16.0 * (1.0 - a) + 4.0, col)


# ---------------------------------------------------------------- テスト用（tests/smoke_test.gd から呼ぶ）

# カードを選び、お手本に noise px のぶれを足した線を laps 回なぞったことにする
func debug_auto_draw(card_index: int, noise: float, laps: int) -> void:
	_on_card_pressed(card_index)
	for i in laps:
		var t := PackedVector2Array()
		for gp in guide_pts:
			t.append(gp + Vector2(rng.randf_range(-noise, noise), rng.randf_range(-noise, noise)))
		_finish_lap(t)
	_end_draw()
