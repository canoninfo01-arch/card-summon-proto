extends Node2D
# 試作：カードを描く召喚
# 確かめること：①3枚から選ぶのが楽しいか ②腕の差が見えるか ③もう一回やりたくなるか
# 流れ：次の敵の予告 → 3枚配る → 1枚選ぶ → 制限時間内に何度も描く（速さ→数／正確さ→強さ）→ オートバトル
#       → 突破したら報酬を3つから1つ選ぶ（ウェーブ1〜7の後） → 次のウェーブ

const Shapes = preload("res://scripts/Shapes.gd")
const Telemetry = preload("res://scripts/Telemetry.gd")
const Rewards = preload("res://scripts/Rewards.gd")

const W := 390.0
const H := 844.0
const BASE_Y := 760.0
const MAX_WAVE := 8
const BASE_HP_MAX := 20
const DRAW_TIME := 7.0
const MAX_SUMMONS := 6
const DRAW_CENTER := Vector2(195, 400)
const DRAW_RADIUS := 115.0
const TOL := 22.0
const MIN_COVERAGE := 0.6
const FAIL_Q := 0.5
const PERFECT_Q := 0.85
# 「完璧！」で描いたとき、この確率で金色の仲間が出る（強さ GOLD_MULT 倍）。上手く描くほど当たりを引ける
const GOLD_CHANCE := 0.25
const GOLD_MULT := 1.5
# 難しさ。growth は敵がウェーブごとに強くなる割合（HP と攻撃。8ウェーブ目は 1 + 7 × これ 倍）、
# draw_time は描く時間（秒）。開発者本人の腕前をボットの「普通」と置いて（tools/sim.gd の SKILLS）、自動プレイで
# （マスと道具の試作版で、道具と合体のぶん敵を強めた）
# やさしいは「下手」が約5〜6割、ふつうは「普通」が約7〜8割、むずかしいは「上手い」が約5割・「普通」が約1〜2割勝てるように合わせた
const DIFFICULTIES := {
	"easy": {"name": "やさしい", "desc": "敵が弱め\n描く時間 9秒", "growth": 0.53, "draw_time": 9.0},
	"normal": {"name": "ふつう", "desc": "敵が強くなっていく\n描く時間 7秒", "growth": 0.63, "draw_time": 7.0},
	"hard": {"name": "むずかしい", "desc": "敵がどんどん強くなる\n描く時間 6秒", "growth": 0.69, "draw_time": 6.0},
}

const CARDS := {
	"guardian": {"name": "守護者", "letter": "守", "shape": "square", "shape_name": "四角", "desc": "壁\n敵を引きつける", "diff": "易しい",
		"color": Color(0.45, 0.7, 1.0), "hp": 300.0, "atk": 10.0, "range": 6.0, "speed": 45.0, "cd": 1.0, "splash": 0.0, "taunt": true, "radius": 13.0, "row": "front"},
	"striker": {"name": "剣士", "letter": "剣", "shape": "triangle", "shape_name": "三角", "desc": "近接\n一体に大ダメージ\n重装に強い", "diff": "易しい",
		"color": Color(1.0, 0.6, 0.3), "hp": 110.0, "atk": 30.0, "range": 6.0, "speed": 75.0, "cd": 0.9, "splash": 0.0, "taunt": false, "radius": 11.0, "row": "front"},
	"mage": {"name": "魔導士", "letter": "魔", "shape": "circle", "shape_name": "円", "desc": "遠距離・範囲\n群れに強い", "diff": "易しい",
		"color": Color(0.75, 0.5, 1.0), "hp": 60.0, "atk": 12.0, "range": 150.0, "speed": 40.0, "cd": 1.5, "splash": 55.0, "taunt": false, "radius": 10.0, "row": "back"},
	"archer": {"name": "弓兵", "letter": "弓", "shape": "bolt", "shape_name": "稲妻", "desc": "遠距離・単体\n射手に強い", "diff": "ふつう",
		"color": Color(0.4, 1.0, 0.5), "hp": 65.0, "atk": 11.5, "range": 190.0, "speed": 45.0, "cd": 0.8, "splash": 0.0, "taunt": false, "radius": 10.0, "row": "back"},
	"dragon": {"name": "竜", "letter": "竜", "shape": "star", "shape_name": "星", "desc": "何でも強い\n数は出にくい", "diff": "難しい",
		"color": Color(1.0, 0.85, 0.2), "hp": 200.0, "atk": 22.0, "range": 120.0, "speed": 50.0, "cd": 1.3, "splash": 35.0, "taunt": false, "radius": 17.0, "row": "mid"},
}

const ENEMIES := {
	"swarm": {"letter": "鬼", "color": Color(1.0, 0.4, 0.35), "hp": 28.0, "atk": 5.0, "range": 6.0, "speed": 55.0, "cd": 0.8, "splash": 0.0, "radius": 9.0, "base_dmg": 1},
	# armor：遠距離攻撃（矢・魔法・竜の息）で受けるダメージの倍率。重装には前衛が要る、というじゃんけんを作るため
	"tank": {"letter": "重", "color": Color(0.75, 0.3, 0.3), "hp": 260.0, "atk": 20.0, "range": 6.0, "speed": 24.0, "cd": 1.3, "splash": 0.0, "radius": 16.0, "base_dmg": 3, "armor": 0.65},
	"shooter": {"letter": "射", "color": Color(1.0, 0.55, 0.75), "hp": 45.0, "atk": 9.0, "range": 150.0, "speed": 40.0, "cd": 1.2, "splash": 0.0, "radius": 10.0, "base_dmg": 1},
}

const WAVE_TYPES := {
	"swarm": "群れの波（弱いのが大量に来る）",
	"tank": "重装の波（硬い。矢や魔法が効きにくい）",
	"shooter": "射手の波（遠くから撃ってくる）",
	"mixed": "混成の波（全部来る）",
}

const DECK := ["guardian", "guardian", "guardian", "striker", "striker", "mage", "mage", "archer", "archer", "dragon", "heal", "bomb", "peek"]
# 道具（呪文）カード。1ターンにできるのは「道具1枚＋召喚1回」。道具を使ってもターンは終わらない。
# 一番下の段に召喚カードが1枚もないときだけ、道具をもう1枚使える（召喚カードを落とすため）
const ITEMS := {
	"heal": {"name": "癒やしの薬", "letter": "薬", "color": Color(0.5, 1.0, 0.6), "desc": "仲間を全回復\n陣地HP +1"},
	"bomb": {"name": "爆弾", "letter": "爆", "color": Color(1.0, 0.55, 0.3), "desc": "このウェーブの\n敵のHP -40%"},
	"peek": {"name": "遠見の鏡", "letter": "鏡", "color": Color(0.8, 0.7, 1.0), "desc": "上の段が\n2ターン見える"},
}
# カードは 3×3 のマスに並び、一番下の段だけが見える。使った列は上から落ちてくる。
# 一番下の段で同じ召喚カード（同じ★）が隣り合うと自動で合体して★が1つ上がる（★3まで）。★ごとの強さの倍率
const GRID_COLS := 3
const GRID_ROWS := 3
const STAR_MAX := 3
const STAR_MULT := [1.0, 1.0, 1.4, 1.9]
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
var deck: Array = []  # 今のデッキ（報酬で足し引きする）。draw_pile / discard / hand はこの中身が回っている
var draw_pile: Array = []
var discard: Array = []
var hand: Array = []  # 一番下の段のカード id（空き列は ""）。grid から作る
var grid: Array = []  # 列ごとのカード。[0] が一番下。カードは {"id", "star", "n"（合体に使った枚数）}
var chosen_star: int = 1
var bomb_wave: int = -1
var peek_turns: int = 0
var item_used_turn: bool = false
var hidden_buttons: Array[Button] = []
var next_wave_type: String = ""
var chosen: String = ""
var draw_time_left: float = 0.0
var draw_total: float = DRAW_TIME
var mods: Dictionary = {}  # 選んだ報酬 id → 回数
var reward_offer: Array = []
var sub_kind: String = ""  # "recruit"（足す）/ "select"（抜く）
var sub_options: Array = []
var guardian_alive: bool = false
var guide_poly_px := PackedVector2Array()
var guide_pts := PackedVector2Array()
var trace := PackedVector2Array()
var tracing: bool = false
var lap_q: Array = []
var rng := RandomNumberGenerator.new()
var font: Font
# 記録係。1ゲームの記録は telemetry.data、終わったら last_record に入る
var telemetry := Telemetry.new()
var last_record: Dictionary = {}
# 自動プレイ（tools/sim.gd）のときは画面用の演出を省く
var sim_mode: bool = false
var difficulty: String = "normal"
var diff_buttons: Array[Button] = []
var sim_meta: Dictionary = {}

var ui_root: Control
var top_label: Label
var preview_label: Label
var msg_label: Label
var timer_label: Label
var count_label: Label
var retry_button: Button
var copy_button: Button
var card_buttons: Array[Button] = []
var sub_buttons: Array[Button] = []
var reward_label: Label


func _ready() -> void:
	rng.randomize()
	_load_font()
	_build_ui()
	_show_title()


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
		b.position = Vector2(10.0 + float(i) * 127.0, 332.0)
		b.size = Vector2(116, 180)
		b.add_theme_font_size_override("font_size", 16)
		b.pressed.connect(_on_card_pressed.bind(i))
		ui_root.add_child(b)
		card_buttons.append(b)

	# マスの上の2段（ふだんは裏向き。遠見の鏡を使うと見える）。hidden_buttons[列 * 2 + 段 - 1]
	for i in GRID_COLS:
		for r in range(1, GRID_ROWS):
			var hb := Button.new()
			hb.position = Vector2(10.0 + float(i) * 127.0, 332.0 - float(r) * 35.0)
			hb.size = Vector2(116, 31)
			hb.disabled = true
			hb.add_theme_font_size_override("font_size", 14)
			hb.visible = false
			ui_root.add_child(hb)
			hidden_buttons.append(hb)

	# デッキに足す・抜くカードを選ぶボタン（5種類）
	for i in 5:
		var b := Button.new()
		b.position = Vector2(8.0 + float(i) * 76.0, 320.0)
		b.size = Vector2(70, 150)
		b.add_theme_font_size_override("font_size", 15)
		b.pressed.connect(_on_sub_pressed.bind(i))
		b.visible = false
		ui_root.add_child(b)
		sub_buttons.append(b)

	reward_label = _make_label(Vector2(10, 772), Vector2(370, 66), 13, HORIZONTAL_ALIGNMENT_LEFT)
	reward_label.vertical_alignment = VERTICAL_ALIGNMENT_TOP

	retry_button = Button.new()
	retry_button.text = "もう一回"
	retry_button.position = Vector2(115, 330)
	retry_button.size = Vector2(160, 64)
	retry_button.add_theme_font_size_override("font_size", 24)
	retry_button.pressed.connect(_show_title)
	ui_root.add_child(retry_button)

	# 遊んだ記録を JSON でクリップボードに写す（人のプレイも自動プレイと同じ集計にかけるため）
	copy_button = Button.new()
	copy_button.text = "記録をコピー"
	copy_button.position = Vector2(115, 410)
	copy_button.size = Vector2(160, 48)
	copy_button.add_theme_font_size_override("font_size", 18)
	copy_button.pressed.connect(_on_copy_pressed)
	ui_root.add_child(copy_button)

	# タイトル：難しさを選ぶ
	var keys: Array = DIFFICULTIES.keys()
	for i in keys.size():
		var key: String = keys[i]
		var d: Dictionary = DIFFICULTIES[key]
		var b := Button.new()
		b.text = "%s\n%s" % [d["name"], d["desc"]]
		b.position = Vector2(65, 300.0 + float(i) * 120.0)
		b.size = Vector2(260, 105)
		b.add_theme_font_size_override("font_size", 20)
		b.pressed.connect(_on_difficulty_pressed.bind(key))
		b.visible = false
		ui_root.add_child(b)
		diff_buttons.append(b)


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
	if not v:
		for hb in hidden_buttons:
			hb.visible = false


func _popup(text: String, col: Color) -> void:
	if sim_mode:
		return
	var l := _make_label(Vector2(10, 470), Vector2(370, 40), 20, HORIZONTAL_ALIGNMENT_CENTER)
	l.text = text
	l.add_theme_color_override("font_color", col)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(l, "position:y", 400.0, 1.2)
	tw.tween_property(l, "modulate:a", 0.0, 1.2).set_delay(0.5)
	tw.chain().tween_callback(l.queue_free)


func _update_top() -> void:
	if phase == "title":
		top_label.text = ""
		return
	top_label.text = "ウェーブ %d/%d　陣地HP %d/%d　仲間 %d体" % [clampi(wave, 1, MAX_WAVE), MAX_WAVE, base_hp, BASE_HP_MAX, allies.size()]


# ---------------------------------------------------------------- 進行

func _show_title() -> void:
	phase = "title"
	_set_cards_visible(false)
	_set_sub_visible(false)
	retry_button.visible = false
	copy_button.visible = false
	timer_label.text = ""
	count_label.text = ""
	preview_label.text = "図形をなぞって仲間を呼び、\n8つのウェーブを守り切ろう"
	msg_label.text = "難しさを選んでね"
	for b in diff_buttons:
		b.visible = true


func _on_difficulty_pressed(key: String) -> void:
	difficulty = key
	_new_game()


func _new_game() -> void:
	for b in diff_buttons:
		b.visible = false
	preview_label.text = ""
	wave = 0
	base_hp = BASE_HP_MAX
	allies.clear()
	enemies.clear()
	effects.clear()
	pending.clear()
	spawn_queue.clear()
	hand.clear()
	grid = []
	for i in GRID_COLS:
		grid.append([])
	chosen_star = 1
	bomb_wave = -1
	peek_turns = 0
	discard.clear()
	deck = DECK.duplicate()
	draw_pile = deck.duplicate()
	draw_pile.shuffle()
	mods = {}
	reward_offer.clear()
	_set_sub_visible(false)
	_update_reward_label()
	retry_button.visible = false
	copy_button.visible = false
	msg_label.text = ""
	var meta: Dictionary = {"source": "sim" if sim_mode else "human", "time": Time.get_datetime_string_from_system(true), "difficulty": difficulty}
	meta.merge(sim_meta, true)
	telemetry.start_game(meta)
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
	if wave >= 2:
		_offer_rewards()
	else:
		_deal()


# ---------------------------------------------------------------- 報酬

func _offer_rewards() -> void:
	var hurt: float = 0.0
	if not allies.is_empty():
		var lost: float = 0.0
		for u in allies:
			lost += 1.0 - float(u["hp"]) / float(u["max_hp"])
		hurt = lost / float(allies.size())
	reward_offer = Rewards.offer(rng, {"wave": wave, "mods": mods, "base_hp": base_hp, "base_hp_max": BASE_HP_MAX, "hurt": hurt, "deck": deck})
	if reward_offer.is_empty():
		_deal()
		return
	phase = "reward"
	telemetry.reward_offered(reward_offer)
	for i in 3:
		var b: Button = card_buttons[i]
		if i >= reward_offer.size():
			b.visible = false
			continue
		var r: Dictionary = Rewards.LIST[reward_offer[i]]
		b.visible = true
		b.text = "%s\n［%s］\n\n%s" % [r["name"], Rewards.RARITY_NAME[r["rarity"]], r["desc"]]
		b.add_theme_color_override("font_color", _rarity_color(String(r["rarity"])))
	preview_label.text = "次の敵：" + String(WAVE_TYPES[next_wave_type])
	msg_label.text = "報酬を1つ選ぶ"


func _rarity_color(r: String) -> Color:
	match r:
		"rare":
			return Color(0.45, 0.8, 1.0)
		"legend":
			return Color(1.0, 0.8, 0.2)
	return Color(0.9, 0.9, 0.9)


func _pick_reward(i: int) -> void:
	var id: String = reward_offer[i]
	mods[id] = int(mods.get(id, 0)) + 1
	match id:
		"spring":
			for u in allies:
				u["hp"] = u["max_hp"]
			base_hp = mini(BASE_HP_MAX, base_hp + 2)
		"wall":
			base_hp = mini(BASE_HP_MAX, base_hp + 4)
		"pact":
			base_hp -= 6
		"recruit", "select":
			_open_sub(id)
			return
	_refresh_all()
	telemetry.reward_picked(id, "")
	_after_reward()


func _open_sub(id: String) -> void:
	phase = "reward_sub"
	sub_kind = id
	sub_options = Rewards.addable(deck) if id == "recruit" else Rewards.removable(deck)
	_set_cards_visible(false)
	msg_label.text = "デッキに足すカードを選ぶ" if id == "recruit" else "デッキから抜くカードを選ぶ"
	for i in 5:
		var b: Button = sub_buttons[i]
		if i >= sub_options.size():
			b.visible = false
			continue
		var c: Dictionary = CARDS[sub_options[i]]
		b.visible = true
		b.text = "%s\n\n%s\n\n今%d枚" % [c["name"], c["letter"], deck.count(sub_options[i])]
		b.add_theme_color_override("font_color", c["color"])


func _on_sub_pressed(i: int) -> void:
	if phase != "reward_sub" or i >= sub_options.size():
		return
	var c: String = sub_options[i]
	if sub_kind == "recruit":
		deck.append(c)
		draw_pile.append(c)
		draw_pile.shuffle()
	else:
		deck.erase(c)
		if draw_pile.has(c):
			draw_pile.erase(c)
		elif discard.has(c):
			discard.erase(c)
		else:
			_remove_from_grid(c)
	telemetry.reward_picked(sub_kind, c)
	_after_reward()


func _after_reward() -> void:
	_set_sub_visible(false)
	_update_reward_label()
	_deal()


func _set_sub_visible(v: bool) -> void:
	for b in sub_buttons:
		b.visible = v


func _update_reward_label() -> void:
	if reward_label == null:
		return
	var names: Array = []
	for id in mods:
		var n: int = mods[id]
		names.append(String(Rewards.LIST[id]["name"]) + ("×%d" % n if n > 1 else ""))
	var counts: Array = []
	for c in CARDS.keys() + ITEMS.keys():
		if deck.count(c) > 0:
			counts.append("%s%d" % [_card_info(c)["letter"], deck.count(c)])
	reward_label.text = "報酬：" + ("、".join(names) if not names.is_empty() else "なし") + "\nデッキ：" + " ".join(counts)


func _deal() -> void:
	var merges: int = _refill_grid()
	phase = "deal"
	item_used_turn = false
	telemetry.wave_dealt(wave, next_wave_type, hand)
	telemetry.merged(merges)
	preview_label.text = "次の敵：" + String(WAVE_TYPES[next_wave_type])
	msg_label.text = ("合体！\n" if merges > 0 else "") + "召喚1枚＋道具1枚まで"
	_render_grid()


static func is_item(id: String) -> bool:
	return ITEMS.has(id)


func _card_info(id: String) -> Dictionary:
	return ITEMS[id] if ITEMS.has(id) else CARDS[id]


func _draw_card() -> String:
	if draw_pile.is_empty():
		draw_pile = discard.duplicate()
		discard.clear()
		draw_pile.shuffle()
	if draw_pile.is_empty():
		return ""
	return draw_pile.pop_back()


# 空いたところに上から落とし、一番下の段で隣り合う同じカードを合体させる（合体で空いたらまた落とす）。合体した回数を返す
func _refill_grid() -> int:
	var merges: int = 0
	while true:
		for col in GRID_COLS:
			while (grid[col] as Array).size() < GRID_ROWS:
				var id: String = _draw_card()
				if id == "":
					break
				grid[col].append({"id": id, "star": 1, "n": 1})
		var merged: bool = false
		for col in GRID_COLS - 1:
			if (grid[col] as Array).is_empty() or (grid[col + 1] as Array).is_empty():
				continue
			var a: Dictionary = grid[col][0]
			var b: Dictionary = grid[col + 1][0]
			if is_item(a["id"]) or a["id"] != b["id"] or int(a["star"]) != int(b["star"]) or int(a["star"]) >= STAR_MAX:
				continue
			a["star"] = int(a["star"]) + 1
			a["n"] = int(a["n"]) + int(b["n"])
			(grid[col + 1] as Array).pop_front()
			merges += 1
			merged = true
			break
		if not merged:
			break
	_sync_hand()
	return merges


func _sync_hand() -> void:
	hand.clear()
	for col in GRID_COLS:
		hand.append(String(grid[col][0]["id"]) if not (grid[col] as Array).is_empty() else "")


func _remove_from_grid(id: String) -> void:
	for col in GRID_COLS:
		for k in (grid[col] as Array).size():
			var card: Dictionary = grid[col][k]
			if card["id"] != id:
				continue
			if int(card["n"]) > 1:
				card["n"] = int(card["n"]) - 1
				card["star"] = maxi(1, int(card["star"]) - 1)
			else:
				(grid[col] as Array).remove_at(k)
			_sync_hand()
			return


func _stars(n: int) -> String:
	return "★".repeat(n) if n > 1 else ""


func _render_grid() -> void:
	for i in GRID_COLS:
		var b: Button = card_buttons[i]
		if (grid[i] as Array).is_empty():
			b.visible = false
		else:
			var card: Dictionary = grid[i][0]
			var c: Dictionary = _card_info(card["id"])
			if is_item(card["id"]):
				b.text = "道具\n%s\n\n%s\n\n%s%s" % [c["name"], c["letter"], c["desc"], "" if can_use_item() else "\n\n（次のターン）"]
			else:
				b.text = "%s %s\n\n%s\n\n%s\n\n描く：%s（%s）" % [c["name"], _stars(int(card["star"])), c["letter"], c["desc"], c["shape_name"], c["diff"]]
			b.add_theme_color_override("font_color", c["color"])
			b.visible = true
		for r in range(1, GRID_ROWS):
			var hb: Button = hidden_buttons[i * (GRID_ROWS - 1) + r - 1]
			hb.visible = (grid[i] as Array).size() > r
			if hb.visible:
				if peek_turns > 0:
					var hc: Dictionary = grid[i][r]
					hb.text = "%s %s" % [_card_info(hc["id"])["name"], _stars(int(hc["star"]))]
				else:
					hb.text = "？"


func _on_card_pressed(i: int) -> void:
	if phase == "reward":
		if i < reward_offer.size():
			_pick_reward(i)
		return
	if phase != "deal" or i >= GRID_COLS or (grid[i] as Array).is_empty():
		return
	var card: Dictionary = grid[i][0]
	if is_item(card["id"]):
		if can_use_item():
			_use_item(i)
		return
	(grid[i] as Array).pop_front()
	for k in int(card["n"]):
		discard.append(card["id"])
	chosen = card["id"]
	chosen_star = int(card["star"])
	if peek_turns > 0:
		peek_turns -= 1
	_sync_hand()
	telemetry.card_chosen(chosen, chosen_star)
	_start_draw()


# このターンに道具を使えるか（1枚まで。召喚カードが見えていないときは例外）
func can_use_item() -> bool:
	if not item_used_turn:
		return true
	for id in hand:
		if id != "" and not is_item(id):
			return false
	return true


func _use_item(i: int) -> void:
	item_used_turn = true
	var card: Dictionary = (grid[i] as Array).pop_front()
	var id: String = card["id"]
	discard.append(id)
	match id:
		"heal":
			for u in allies:
				u["hp"] = u["max_hp"]
			base_hp = mini(BASE_HP_MAX, base_hp + 1)
		"bomb":
			bomb_wave = wave
		"peek":
			peek_turns = 2
	telemetry.item_used(id)
	_popup(String(ITEMS[id]["name"]) + "を使った", ITEMS[id]["color"])
	var merges: int = _refill_grid()
	msg_label.text = ("合体！\n" if merges > 0 else "") + "召喚を1枚選ぶ"
	telemetry.merged(merges)
	_render_grid()


func _start_draw() -> void:
	phase = "draw"
	_set_cards_visible(false)
	var c: Dictionary = CARDS[chosen]
	preview_label.text = "%s%sの魔法陣を、何度もなぞれ\n速さ→数／正確さ→強さ" % [c["name"], (" " + _stars(chosen_star)) if chosen_star > 1 else ""]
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
	draw_total = float(DIFFICULTIES[difficulty]["draw_time"]) + 1.5 * float(mods.get("sand", 0))
	draw_time_left = draw_total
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
		telemetry.lap_missed(cov)
		_popup("描き切れていない…（%d%%）" % int(cov * 100.0), Color(0.7, 0.7, 0.7))
		return
	var q: float = r["quality"]
	lap_q.append(q)
	var perfect: bool = q >= PERFECT_Q
	var gold: bool = perfect and rng.randf() < GOLD_CHANCE
	var made: Array = []
	# 二刀の陣：「完璧！」で描けたときだけ剣士が2体（どちらも 70% の強さ）。前は毎回2体で、仲間が増えすぎた
	var sm: float = STAR_MULT[chosen_star]
	if chosen == "striker" and perfect and int(mods.get("twin", 0)) > 0:
		made.append(_make_ally(chosen, q, gold, 0.7 * sm))
		made.append(_make_ally(chosen, q, false, 0.7 * sm))
	else:
		made.append(_make_ally(chosen, q, gold, sm))
	if perfect and int(mods.get("blessing", 0)) > 0:
		made.append(_make_ally(chosen, q, false, sm))
	pending.append_array(made)
	telemetry.lap(q, cov, float(r["precision"]), gold, made.size())
	var u: Dictionary = made[0]
	var head: String = ""
	var col := Color(0.85, 0.95, 1.0)
	if gold:
		head = "金色の召喚！ "
		col = Color(1.0, 0.8, 0.1)
	elif perfect:
		head = "完璧！ "
		col = Color(1.0, 0.9, 0.3)
	elif q < FAIL_Q:
		head = "儀式失敗… "
		col = Color(0.65, 0.65, 0.7)
	var extra: String = " ×%d体" % made.size() if made.size() > 1 else ""
	_popup("%s正確さ %d%% → HP %d / 攻 %d%s" % [head, int(q * 100.0), int(u["max_hp"]), int(u["atk"]), extra], col)
	count_label.text = "召喚 %d" % pending.size()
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
		msg_label.text = "%d体 召喚！\n平均の正確さ %d%%" % [n, int(sum / float(lap_q.size()) * 100.0)]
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
	telemetry.reset_streaks()
	telemetry.battle_started(allies.size())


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
	telemetry.wave_finished(true, allies.size())
	phase = "cleared"
	phase_wait = 1.4
	msg_label.text = "ウェーブ %d 突破！" % wave


func _game_over(win: bool) -> void:
	phase = "end"
	if not win:
		telemetry.wave_finished(false, allies.size())
	var alive_ids: Array = []
	for u in allies:
		alive_ids.append(u["id"])
	last_record = telemetry.finish("win" if win else "lose", wave, base_hp, alive_ids, deck, mods)
	_set_cards_visible(false)
	timer_label.text = ""
	count_label.text = ""
	preview_label.text = ""
	if win:
		msg_label.text = "全ウェーブ突破！\n仲間 %d体が生き残った" % allies.size()
	else:
		msg_label.text = "陣地が落ちた…\nウェーブ %d で敗北" % wave
	retry_button.visible = true
	copy_button.visible = not sim_mode


func _on_copy_pressed() -> void:
	# 仲間が多いと記録が長くなり、チャットに貼ると途中で切れるので、詰めた形で写す（tools/report.py が元に戻す）
	DisplayServer.clipboard_set(JSON.stringify(Telemetry.compact(last_record)))
	copy_button.text = "コピーした"
	get_tree().create_timer(1.5).timeout.connect(func() -> void: copy_button.text = "記録をコピー")


# ---------------------------------------------------------------- ユニット

# factor：二刀の陣などで1体あたりの強さを下げるときの倍率
func _make_ally(role: String, q: float, gold: bool = false, factor: float = 1.0) -> Dictionary:
	var c: Dictionary = CARDS[role]
	# 正確さ 0% → 0.35倍、100% → 1.3倍
	var m: float = (0.35 + 0.95 * q) * factor * (GOLD_MULT if gold else 1.0)
	var col: Color = c["color"]
	if q < FAIL_Q:
		col = col.darkened(0.45)
	var u: Dictionary = {
		"side": 0, "role": role, "letter": c["letter"], "color": col, "q": q, "gold": gold,
		"pos": Vector2(rng.randf_range(150.0, 240.0), BASE_Y - 20.0), "home": Vector2(W / 2.0, 650.0),
		# b_ で始まるのは報酬をかける前の値。報酬を取ったら _apply_stats で今の値を作り直す
		"b_hp": float(c["hp"]) * m, "b_atk": float(c["atk"]) * m, "b_speed": c["speed"], "b_splash": c["splash"],
		"hp": 0.0, "max_hp": 0.0, "atk": 0.0,
		"range": c["range"], "speed": c["speed"], "cd": 0.0, "cd_max": c["cd"], "splash": c["splash"],
		"taunt": c["taunt"], "radius": float(c["radius"]) * (0.85 + 0.3 * q) * (1.2 if gold else 1.0), "row": c["row"], "flash": 0.0, "base_dmg": 0,
	}
	_apply_stats(u, true)
	telemetry.new_unit(u, wave)
	return u


# 報酬によるカードごとの倍率
func _role_mod(role: String) -> Dictionary:
	var r: Dictionary = {"hp": 1.0, "atk": 1.0, "speed": 1.0, "splash": 1.0}
	match role:
		"striker":
			var n: int = mods.get("drill", 0)
			r["hp"] = 1.0 + 0.4 * float(n)
			r["speed"] = 1.0 + 0.2 * float(n)
		"mage":
			if int(mods.get("book", 0)) > 0:
				r["atk"] = 1.3
				r["splash"] = 1.5
		"dragon":
			if int(mods.get("pact", 0)) > 0:
				r["atk"] = 2.0
				r["hp"] = 2.0
	return r


func _apply_stats(u: Dictionary, fresh: bool) -> void:
	var rm: Dictionary = _role_mod(u["role"])
	var new_max: float = float(u["b_hp"]) * float(rm["hp"])
	if fresh or float(u["max_hp"]) <= 0.0:
		u["hp"] = new_max
	else:
		u["hp"] = float(u["hp"]) / float(u["max_hp"]) * new_max
	u["max_hp"] = new_max
	u["atk"] = float(u["b_atk"]) * float(rm["atk"])
	u["speed"] = float(u["b_speed"]) * float(rm["speed"])
	u["splash"] = float(u["b_splash"]) * float(rm["splash"])


func _refresh_all() -> void:
	for u in allies:
		_apply_stats(u, false)
	for u in pending:
		_apply_stats(u, false)


# 戦闘中に変わる攻撃の倍率（組み合わせの報酬）
func _dyn_atk(u: Dictionary) -> float:
	if int(u["side"]) != 0:
		return 1.0
	var f: float = 1.0
	var role: String = u["role"]
	if int(mods.get("aura", 0)) > 0 and (role == "archer" or role == "mage") and guardian_alive:
		f *= 1.4
	if int(mods.get("formation", 0)) > 0 and String(u["row"]) == "back":
		f *= 1.1
	return f


func _make_enemy(kind: String) -> Dictionary:
	var e: Dictionary = ENEMIES[kind]
	var mult: float = 1.0 + float(DIFFICULTIES[difficulty]["growth"]) * float(wave - 1)
	var hp: float = float(e["hp"]) * mult
	if bomb_wave == wave:
		hp *= 0.6
	var u: Dictionary = {
		"side": 1, "role": kind, "letter": e["letter"], "color": e["color"], "q": 1.0,
		"pos": Vector2(rng.randf_range(30.0, W - 30.0), 100.0), "home": Vector2.ZERO,
		"hp": hp, "max_hp": hp, "atk": float(e["atk"]) * mult,
		"range": e["range"], "speed": e["speed"], "cd": 0.0, "cd_max": e["cd"], "splash": e["splash"],
		"taunt": false, "radius": e["radius"], "row": "", "flash": 0.0, "base_dmg": e["base_dmg"],
	}
	telemetry.new_unit(u, wave)
	return u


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
	telemetry.tick(delta)
	_update_effects(delta)
	_update_top()
	if not sim_mode:
		queue_redraw()


func step_battle(delta: float) -> void:
	spawn_timer -= delta
	if spawn_timer <= 0.0 and not spawn_queue.is_empty():
		var kind: String = spawn_queue.pop_front()
		enemies.append(_make_enemy(kind))
		spawn_timer = 0.45
	guardian_alive = false
	for u in allies:
		if u["role"] == "guardian" and float(u["hp"]) > 0.0:
			guardian_alive = true
			break
	var danger: bool = false
	for e in enemies:
		var ep: Vector2 = e["pos"]
		if float(e["hp"]) > 0.0 and ep.y >= Telemetry.DANGER_Y:
			danger = true
			break
	for u in allies:
		var state: String = _update_unit(u, enemies, delta, true)
		telemetry.ally_state(u, state, danger, delta, wave, enemies)
	for e in enemies:
		_update_unit(e, allies, delta, false)
	_separate(allies)
	_separate(enemies)
	_clamp_x(allies)
	_clamp_x(enemies)
	telemetry.check_bounds(allies, W, H, wave)
	telemetry.check_bounds(enemies, W, H, wave)
	for e in enemies:
		var p: Vector2 = e["pos"]
		if p.y >= BASE_Y and float(e["hp"]) > 0.0:
			telemetry.leak(e, allies, wave)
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


# 戻り値はこの瞬間の様子："move"（動いた）/ "attack"（攻撃した）/ "wait"（射程内で次の攻撃待ち）/ "idle"（狙う相手がいない）
func _update_unit(u: Dictionary, foes: Array, delta: float, is_ally: bool) -> String:
	if float(u["hp"]) <= 0.0:
		return "dead"
	u["cd"] = float(u["cd"]) - delta
	u["flash"] = maxf(float(u["flash"]) - delta, 0.0)
	var pos: Vector2 = u["pos"]
	var speed: float = u["speed"]
	var target: Dictionary = _pick_target(u, foes, is_ally)
	if target.is_empty():
		var dest: Vector2 = u["home"] if is_ally else Vector2(pos.x, BASE_Y + 30.0)
		u["pos"] = pos.move_toward(dest, speed * delta)
		return "idle"
	var tpos: Vector2 = target["pos"]
	var reach: float = float(u["range"]) + float(u["radius"]) + float(target["radius"])
	if pos.distance_to(tpos) > reach:
		u["pos"] = pos.move_toward(tpos, speed * delta)
		return "move"
	elif float(u["cd"]) <= 0.0:
		u["cd"] = u["cd_max"]
		_attack(u, target, foes)
		return "attack"
	return "wait"


func _pick_target(u: Dictionary, foes: Array, is_ally: bool) -> Dictionary:
	var pos: Vector2 = u["pos"]
	var aggro: float = 320.0 if is_ally else maxf(140.0, float(u["range"]) + 40.0)
	# 前衛は出すぎない：持ち場から縦に 200 以内の敵だけに向かう。後衛（弓兵・魔導士）が撃つ間を作るため。
	# 以前は前衛も 320 まで走っていき、足の速い剣士が後衛の届く前に敵を倒し切っていた
	# （人のプレイ 2回で、弓兵・魔導士の全員がほぼダメージ 0）
	if is_ally and String(u["row"]) == "front":
		aggro = 200.0
	# 守りの陣形：前衛は持ち場の近くまで来た敵にしか向かわない（後衛が先に撃てるように）
	if is_ally and String(u["row"]) == "front" and int(mods.get("formation", 0)) > 0:
		aggro = 160.0
	var best: Dictionary = {}
	var best_d: float = INF
	for f in foes:
		if float(f["hp"]) <= 0.0:
			continue
		var fp: Vector2 = f["pos"]
		var d: float = pos.distance_to(fp)
		# 仲間は「持ち場から縦に aggro 以内まで来た敵」なら、横にどれだけ離れていても、自分が今どこにいても向かう。
		# 以前は今いる位置からの直線距離で判定していたので、
		#   ・画面の端の仲間から、反対側の端を通る敵が範囲外になる（2026-12-09 の自動プレイで 22件、うち 15件が左右の端）
		#   ・上の方まで敵を追った前衛から、陣地に迫る敵が範囲外になり、素通りして持ち場へ歩いて戻る
		# ことで、敵が陣地に迫っていても向かわなかった
		var home: Vector2 = u["home"]
		var near: float = absf(fp.y - home.y) if is_ally else d
		if not is_ally and bool(f["taunt"]):
			d -= 70.0  # 守護者は狙われやすい
		if d < best_d and near < aggro:
			best_d = d
			best = f
	return best


func _attack(u: Dictionary, target: Dictionary, foes: Array) -> void:
	var dmg: float = float(u["atk"]) * _dyn_atk(u)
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
				_damage(u, f, dmg)
	else:
		_damage(u, target, dmg)


func _damage(src: Dictionary, f: Dictionary, dmg: float) -> void:
	if float(f["hp"]) <= 0.0:
		return
	if float(src["range"]) > 40.0 and int(f["side"]) == 1:
		dmg *= float(ENEMIES[f["role"]].get("armor", 1.0))
	var dealt: float = minf(dmg, float(f["hp"]))
	f["hp"] = float(f["hp"]) - dmg
	f["flash"] = 0.1
	telemetry.damage(src, f, dealt, float(f["hp"]) <= 0.0, wave)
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


# 押し合いで画面の横から出ないようにする（2026-12-09 の自動プレイで 4件、画面外に押し出されていた）
func _clamp_x(units: Array) -> void:
	for u in units:
		var p: Vector2 = u["pos"]
		var r: float = u["radius"]
		u["pos"] = Vector2(clampf(p.x, r, W - r), p.y)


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
			var ratio: float = clampf(draw_time_left / draw_total, 0.0, 1.0)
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
		if bool(u.get("gold", false)):
			ring = Color(1.0, 0.75, 0.05)
			draw_arc(p, r + 3.0, 0.0, TAU, 24, ring, 3.5)
			draw_arc(p, r + 7.0, 0.0, TAU, 24, Color(1.0, 0.9, 0.4, 0.5), 1.5)
		elif q >= PERFECT_Q:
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

# 報酬・デッキの足し引きの画面で i 番目を選ぶ
func debug_choose(i: int) -> void:
	if phase == "reward":
		_pick_reward(i % reward_offer.size())
	elif phase == "reward_sub":
		_on_sub_pressed(i % sub_options.size())


# カードを選び、お手本に noise px のぶれを足した線を laps 回なぞったことにする
func debug_auto_draw(card_index: int, noise: float, laps: int) -> void:
	debug_use_items()
	_on_card_pressed(debug_summon_index(card_index))
	for i in laps:
		var t := PackedVector2Array()
		for gp in guide_pts:
			t.append(gp + Vector2(rng.randf_range(-noise, noise), rng.randf_range(-noise, noise)))
		_finish_lap(t)
	_end_draw()


# 一番下の段の道具を、使えるだけ使う（テスト・自動プレイ用）
func debug_use_items() -> void:
	for guard in 20:
		var idx: int = -1
		for i in hand.size():
			if hand[i] != "" and is_item(hand[i]):
				idx = i
				break
		if idx == -1 or not can_use_item():
			return
		_on_card_pressed(idx)


# 一番下の段の召喚カードのうち k 番目（数を超えたら回す）の列
func debug_summon_index(k: int) -> int:
	var idx: Array = []
	for i in hand.size():
		if hand[i] != "" and not is_item(hand[i]):
			idx.append(i)
	return idx[k % idx.size()] if not idx.is_empty() else 0
