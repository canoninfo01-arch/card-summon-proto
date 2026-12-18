extends SceneTree
# 画面のはみ出しチェック：どの画面でも、文字が枠からはみ出していないか・画面の外に出ていないか・ボタンが重なっていないかを調べる。
# 実行：godot --headless --script res://tests/layout_test.gd
# 問題があれば一覧を出して終了コード 1。長くなりやすい場面（報酬を全部取った・最後のウェーブ など）もわざと作って調べる。

const SCREEN := Vector2(390, 844)
var main: Node
var started: bool = false
var problems: Array = []
var checker = preload("res://tests/ui_check.gd").new()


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
	_check("編成画面")
	# 全部解放した状態（ボタンの文字が一番長い）と、何も解放していない状態の両方を見る
	var keep_unlocked: Array = (main.get("unlocked") as Array).duplicate()
	main.set("unlocked", main.get("ALL_CARDS").duplicate())
	main.set("formation", main.get("START_CARDS").duplicate())  # 前に遊んだ編成が残っていても同じ結果になるように
	main.call("_render_formation")
	_check("編成画面（全部解放）")
	# 5種類そろっているときに別のカードを押した（入れ替え方の案内が出る）
	main.call("_on_formation_pressed", 5)
	_check("編成画面（5種類のときに別のカードを押した）")
	# 1種類外した（ボタンが「あと1種類選んでね」になる）
	main.call("_on_formation_pressed", 0)
	_check("編成画面（4種類）")
	if not bool(main.get("formation_start").disabled):
		checker._add("編成画面（4種類）：「この編成で始める」が押せてしまう", "form4")
	main.call("_on_formation_pressed", 0)
	main.set("unlocked", keep_unlocked)
	main.call("_render_formation")
	main.call("_on_formation_start")  # 編成画面：そのままの編成で始める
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
		main.call("_set_shop_visible", false)
		main.call("_offer_rewards")  # 次の調べもののために報酬の画面へ戻す
	main.call("_open_sub", "recruit")
	_check("品ぞろえに増やすカードを選ぶ")
	main.call("_open_sub", "select")
	_check("品ぞろえから減らすカードを選ぶ")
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
			main.set("shop_interest", 2)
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
	checker.check(main.get("ui_root"), screen)
	problems = checker.problems
