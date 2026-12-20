extends SceneTree
# 通しプレイの見た目チェック：実際の遊び方と同じ順に画面を進めながら（タイトル → お店 → 描く → バトル → 報酬 → … → 終わり → タイトル）、
# 画面が切り替わるたび・操作するたびに、ボタンの重なり・文字の重なり・はみ出しを調べる。
# 前の画面の表示の消し忘れ（報酬のボタンがお店に重なって残る など）は、画面を飛ばして調べるはみ出しチェックでは見つからないので、これで見つける。
# 実行：godot --headless --script res://tests/flow_test.gd
# 問題があれば一覧を出して終了コード 1。

const GAMES := 12  # やさしい・ふつう・むずかしい を4回ずつ

var main: Node
var checker = preload("res://tests/ui_check.gd").new()
var rng := RandomNumberGenerator.new()
var started: bool = false
var checks: int = 0


func _initialize() -> void:
	main = (load("res://scenes/Main.tscn") as PackedScene).instantiate()
	root.add_child(main)


func _check(where: String) -> void:
	checks += 1
	var screen: String = "%s（%s・ウェーブ%d）" % [where, String(main.get("difficulty")), int(main.get("wave"))]
	checker.check(main.get("ui_root"), screen)
	# 持ち場にいる仲間（丸）が、見えているボタンに重なっていないか（戦闘中は動き回るので見ない）
	if String(main.get("phase")) == "battle":
		return
	for u in main.get("allies"):
		var home: Vector2 = u["home"]
		var r: float = float(u["radius"])
		var circle := Rect2(home - Vector2(r, r), Vector2(r, r) * 2.0)
		for c in checker._all_controls(main.get("ui_root")):
			if c is Button and c.is_visible_in_tree() and c.get_global_rect().grow(-1).intersects(circle):
				checker._add("%s：仲間「%s」の丸がボタン %s に重なっている" % [screen, String(u["letter"]), checker._describe(c)], "ub|" + checker._describe(c))


func _process(_d: float) -> bool:
	if started:
		return false
	started = true
	main.set("sim_mode", true)
	rng.seed = 12345
	var diffs: Array = ["easy", "normal", "hard"]
	for g in GAMES:
		_check("タイトル")
		main.call("_on_difficulty_pressed", diffs[g % diffs.size()])
		# 1ゲームおきに、全部解放して新しいカードを含む編成で遊ぶ（槍兵・僧侶・影の刺客の画面も通す）
		if g % 2 == 1:
			var all: Array = (main.get("ALL_CARDS") as Array).duplicate()
			main.set("unlocked", all.duplicate())
			all.shuffle()
			main.set("formation", all.slice(0, 5))
			# ステージ2（射手の砦・弓の将軍）も通す
			main.set("unlocked_stages", [1, 2])
			main.call("_on_stage_pressed", 2 if g % 4 == 1 else 1)
			main.call("_render_formation")
			_check("編成画面（新しいカード入り）")
		main.call("_on_formation_start")
		_play_one_game(g)
		print("ゲーム %d：%s ウェーブ %d まで・仲間 %d体" % [g + 1, String(main.get("difficulty")), int(main.get("wave")), (main.get("allies") as Array).size()])
		_check("終わりの画面")
		main.call("_show_title")
	print("通しプレイの見た目チェック：%d ゲーム・%d 回調べた" % [GAMES, checks])
	if checker.problems.is_empty():
		print("通しプレイの見た目チェック：OK")
		quit(0)
	else:
		print("通しプレイの見た目チェック：問題 %d 件" % checker.problems.size())
		for p in checker.problems:
			print(" - " + p)
		quit(1)
	return false


func _play_one_game(g: int) -> void:
	var last_phase: String = ""
	var frames: int = 0
	while frames < 60000:
		var phase: String = main.get("phase")
		if phase != last_phase:
			_check("画面「%s」に切り替わった直後" % phase)
			last_phase = phase
		match phase:
			"end":
				return
			"shop":
				_shop()
			"reward":
				var offer: Array = main.get("reward_offer")
				main.call("_on_card_pressed", rng.randi_range(0, offer.size() - 1))
				_check("報酬を選んだあと")
			"reward_sub":
				var opts: Array = main.get("sub_options")
				# 足す・抜くのカードは全部押せるはず（前の画面の「押せない」が残っていないか）
				var subs: Array = main.get("sub_buttons")
				for k in opts.size():
					if bool(subs[k].disabled):
						checker._add("足す・抜くの画面（ウェーブ%d）：%s が押せなくなっている" % [int(main.get("wave")), checker._describe(subs[k])], "dis|" + checker._describe(subs[k]))
				main.call("_on_sub_pressed", rng.randi_range(0, opts.size() - 1))
				_check("足す・抜くを選んだあと")
			"deal":
				main.call("_on_card_pressed", rng.randi_range(0, 2))
			"ritual":
				# 最後の儀式：お手本どおりに1回なぞる（ときどき時間切れまで待つ）
				if rng.randf() < 0.7:
					main.call("_finish_lap", main.get("guide_pts"))
					_check("最後の儀式を描いたあと")
		main.call("_process", 1.0 / 30.0)
		frames += 1
		if phase == "battle" and frames % 90 == 0:
			_check("バトル中")
			# ときどき「あきらめる」も押す（あきらめる→儀式→続き／終わり の流れを通す）
			var sb: Button = main.get("surrender_button")
			if sb != null and sb.visible and int(main.get("wave")) >= 3 and rng.randf() < 0.03:
				main.call("_on_surrender_pressed")
				_check("あきらめたあと")
	var al: Array = main.get("allies")
	var en: Array = main.get("enemies")
	var info: Array = []
	for e in en:
		info.append("%s(%d,%d hp%d)" % [e["role"], int(e["pos"].x), int(e["pos"].y), int(e["hp"])])
	for u in al:
		info.append("味方%s(%d,%d)" % [u["role"], int(u["pos"].x), int(u["pos"].y)])
	push_error("ゲームが終わらない（%d フレーム）画面=%s 仲間=%d 敵=%d 残り=%d %s" % [frames, String(main.get("phase")), al.size(), en.size(), (main.get("spawn_queue") as Array).size(), " ".join(info)])


# お店：何枚か買う・ときどき入れ替える・ときどき1枚戻す → 描き始める → 1枚ずつ描く
func _shop() -> void:
	if rng.randf() < 0.3 and not bool(main.get("reroll_button").disabled):
		main.call("_shop_reroll")
		_check("お店で入れ替えたあと")
	var want: int = rng.randi_range(0, 7)
	for k in 12:
		var offer: Array = main.get("shop_offer")
		if (main.get("queue") as Array).size() >= want:
			break
		var i: int = rng.randi_range(0, offer.size() - 1)
		if bool(offer[i]["sold"]) or int(offer[i]["price"]) > int(main.get("coins")):
			continue
		main.call("_on_sub_pressed", i)
		_check("お店で買ったあと")
	# 品物（時の砂・鍛える・癒やし）もときどき買う
	if main.has_method("_shop_buy_goods"):
		for gid in ["sand", "train", "heal"]:
			if rng.randf() < 0.4:
				main.call("_shop_buy_goods", gid)
				_check("お店で品物を買ったあと")
	if rng.randf() < 0.3 and not (main.get("history") as Array).is_empty() if main.get("history") != null else false:
		main.call("_shop_undo")
		_check("お店で1枚戻したあと")
	main.call("_shop_start")
	_check("描き始めた直後")
	var guide: PackedVector2Array = main.get("guide_pts")
	while String(main.get("phase")) == "draw":
		var noise: float = rng.randf_range(2.0, 25.0)
		var t := PackedVector2Array()
		for gp in main.get("guide_pts"):
			t.append(gp + Vector2(rng.randf_range(-noise, noise), rng.randf_range(-noise, noise)))
		main.call("_finish_lap", t)
		_check("1枚描いたあと")
		if rng.randf() < 0.2:
			break  # 描き切れずに時間切れ
	if String(main.get("phase")) == "draw":
		main.call("_end_draw")
		_check("時間切れ")
