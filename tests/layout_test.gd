extends SceneTree
# 画面のはみ出しチェック：どの画面でも、文字が枠からはみ出していないか・画面の外に出ていないか・ボタンが重なっていないかを調べる。
# 実行：godot --headless --script res://tests/layout_test.gd
# 問題があれば一覧を出して終了コード 1。長くなりやすい場面（報酬を全部取った・最後のウェーブ など）もわざと作って調べる。

const SCREEN := Vector2(390, 844)
var main: Node
var started: bool = false
var problems: Array = []


func _initialize() -> void:
	main = (load("res://scenes/Main.tscn") as PackedScene).instantiate()
	root.add_child(main)


func _process(_d: float) -> bool:
	if started:
		return false
	started = true
	main.set("sim_mode", true)  # ふわっと出る演出の文字は調べない
	_check("タイトル")
	main.call("_on_difficulty_pressed", "normal")
	_check(_phase_name())

	# 報酬を取れるだけ取って、デッキも増やした状態（下の「報酬：…」の行が一番長くなる）
	# 報酬は 2〜8 ウェーブ目の 7回しか取れない。名前の長いものから 7種類
	var names: Array = []
	var list: Dictionary = main.get("Rewards").LIST
	for id in list:
		names.append([String(list[id]["name"]).length(), id])
	names.sort()
	names.reverse()
	var mods: Dictionary = {}
	for k in 7:
		mods[names[k][1]] = 1
	main.set("mods", mods)
	var deck: Array = main.get("deck")
	deck.append_array(["archer", "archer", "mage", "mage", "striker", "dragon"])
	main.set("wave", 8)
	main.set("base_hp", 20)
	main.call("_update_reward_label")
	main.call("_update_top")
	_check(_phase_name() + "（報酬を7つ取ったあと・8ウェーブ目）")

	# 報酬の3択と、カードを足す・抜く画面
	main.set("mods", {})
	main.set("wave", 3)
	if main.has_method("_set_shop_visible"):
		main.call("_set_shop_visible", false)  # 実際は「描きはじめる」でお店を閉じてから戦い→報酬になる
	main.call("_offer_rewards")
	_check("報酬の3択")
	# 出る報酬は運で決まるので、全部の報酬を3つずつ並べて調べる
	var keep_offer: Array = main.get("reward_offer")
	var all_ids: Array = list.keys()
	for k in range(0, all_ids.size(), 3):
		main.set("reward_offer", all_ids.slice(k, k + 3))
		main.call("_render_rewards")
		_check("報酬の3択（" + ", ".join(all_ids.slice(k, k + 3)) + "）")
	main.set("reward_offer", keep_offer)
	main.call("_render_rewards")
	# 実際の流れ：報酬を選ぶ → すぐお店（足す・抜くのない報酬）。前の画面のボタンが残っていないか
	if main.has_method("_shop_start"):
		var ro: Array = main.get("reward_offer")
		ro[0] = "drill"
		main.call("_pick_reward", 0)
		_check("報酬を選んだあとのお店")
		main.set("phase", "reward")
		main.call("_render_rewards")
		main.call("_set_shop_visible", false)
	main.call("_open_sub", "recruit")
	_check("デッキに足すカードを選ぶ")
	main.call("_open_sub", "select")
	_check("デッキから抜くカードを選ぶ")
	main.call("_on_sub_pressed", 0)  # 1枚抜いて、次の画面へ（実際の流れと同じ順に進める）

	# 描く画面（お店の版なら買ってから）
	if main.has_method("_shop_start"):
		for i in 5:
			main.call("_shop_buy", i)
		_check("お店（買ったあと）")
		# お店の種類は運で決まるので、全部の種類を「利子つき（一番長い）」で調べる
		var keep: String = String(main.get("shop_type"))
		for kind in main.get_script().get_script_constant_map()["SHOPS"]:
			main.set("shop_type", kind)
			main.set("shop_interest", 3)
			main.call("_render_shop")
			_check("お店（" + String(kind) + "・利子つき）")
		main.set("shop_type", keep)
		main.set("shop_interest", 0)
		main.call("_render_shop")
		main.call("_shop_start")
	else:
		main.call("_on_card_pressed", 0)
	_check("描く")
	main.call("_end_draw")
	_check("描き終わり")

	# 終わりの画面（勝ち・負け）
	main.call("_game_over", true)
	_check("全ウェーブ突破")
	main.call("_game_over", false)
	_check("敗北")

	if problems.is_empty():
		print("はみ出しチェック：OK")
		quit(0)
	else:
		print("はみ出しチェック：問題 %d 件" % problems.size())
		for p in problems:
			print(" - " + p)
		quit(1)
	return false


func _phase_name() -> String:
	return {"deal": "カードを選ぶ", "shop": "お店", "reward": "報酬の3択"}.get(String(main.get("phase")), String(main.get("phase")))


func _check(screen: String) -> void:
	var boxes: Array = []
	for c in _all_controls(main.get("ui_root")):
		if not c.is_visible_in_tree():
			continue
		var r: Rect2 = c.get_global_rect()
		var what: String = _describe(c)
		if r.position.x < -1 or r.position.y < -1 or r.end.x > SCREEN.x + 1 or r.end.y > SCREEN.y + 1:
			problems.append("%s：%s が画面の外にはみ出している（%s）" % [screen, what, str(r)])
		if c is Label:
			_check_label(screen, c, what)
		elif c is Button:
			_check_button(screen, c, what)
			boxes.append(c)
	for i in boxes.size():
		for j in range(i + 1, boxes.size()):
			var a: Rect2 = boxes[i].get_global_rect().grow(-1)
			var b: Rect2 = boxes[j].get_global_rect().grow(-1)
			if a.intersects(b):
				problems.append("%s：ボタンが重なっている（%s と %s）" % [screen, _describe(boxes[i]), _describe(boxes[j])])


func _check_label(screen: String, l: Label, what: String) -> void:
	if l.text.strip_edges() == "":
		return
	var need_h: float = float(l.get_line_count()) * float(l.get_line_height()) + float(l.get_theme_constant("line_spacing")) * float(maxi(0, l.get_line_count() - 1))
	if need_h > l.size.y + 2.0:
		problems.append("%s：%s の文字が枠の高さに収まらない（%d行・必要 %d px／枠 %d px）" % [screen, what, l.get_line_count(), int(need_h), int(l.size.y)])
	if l.autowrap_mode == TextServer.AUTOWRAP_OFF and l.get_minimum_size().x > l.size.x + 2.0:
		problems.append("%s：%s の文字が枠の幅に収まらない" % [screen, what])


func _check_button(screen: String, b: Button, what: String) -> void:
	if b.text.strip_edges() == "":
		return
	var font: Font = b.get_theme_font("font")
	var fs: int = b.get_theme_font_size("font_size")
	var sz: Vector2 = font.get_multiline_string_size(b.text, HORIZONTAL_ALIGNMENT_CENTER, -1, fs)
	if sz.x > b.size.x - 4.0 or sz.y > b.size.y - 2.0:
		problems.append("%s：%s の文字がボタンに収まらない（必要 %dx%d／ボタン %dx%d）" % [screen, what, int(sz.x), int(sz.y), int(b.size.x), int(b.size.y)])


func _describe(c: Control) -> String:
	var t: String = c.text if (c is Label or c is Button) else c.name
	t = t.replace("\n", " ").strip_edges()
	if t.length() > 18:
		t = t.substr(0, 18) + "…"
	return "%s「%s」" % ["文字" if c is Label else "ボタン", t]


func _all_controls(n: Node) -> Array:
	var out: Array = []
	for ch in n.get_children():
		if ch is Control:
			out.append(ch)
		out.append_array(_all_controls(ch))
	return out
