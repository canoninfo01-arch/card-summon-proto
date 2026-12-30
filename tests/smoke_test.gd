extends SceneTree
# ヘッドレスで「選ぶ→描く→バトル」を最後まで回すスモークテスト。
# 実行：godot --headless --path . --script res://tests/smoke_test.gd
# 失敗したら終了コード 1。
# _initialize の時点ではノードの _ready がまだ走らないので、本体のテストは最初の _process で行う。

const Shapes = preload("res://scripts/Shapes.gd")

var main: Node
var ok: bool = true
var started: bool = false


func _initialize() -> void:
	# 1. 採点：お手本どおりは高く、落書きは低く出るか
	# 乱数の種を固定する（でたらめな線が毎回変わると、たまに点数が高く出て失敗していた）
	seed(7)
	var guide: PackedVector2Array = Shapes.sample(Shapes.polyline("square"), 0.07)
	var perfect: Dictionary = Shapes.score(guide, guide, 0.19)
	var wobbly := PackedVector2Array()
	for g in guide:
		wobbly.append(g + Vector2(randf_range(-0.1, 0.1), randf_range(-0.1, 0.1)))
	var mid: Dictionary = Shapes.score(wobbly, guide, 0.19)
	var scribble := PackedVector2Array()
	for i in 200:
		scribble.append(Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)))
	var bad: Dictionary = Shapes.score(scribble, guide, 0.19)
	print("score perfect=%.2f wobbly=%.2f scribble=%.2f" % [float(perfect["quality"]), float(mid["quality"]), float(bad["quality"])])
	if float(perfect["quality"]) < 0.95 or float(bad["quality"]) > 0.45:
		push_error("採点がおかしい")
		ok = false

	var scene: PackedScene = load("res://scenes/Main.tscn")
	if scene == null:
		push_error("Main.tscn を読めない")
		quit(1)
		return
	main = scene.instantiate()
	root.add_child(main)


func _process(_delta: float) -> bool:
	if started:
		return false
	started = true
	if main == null or main.get("top_label") == null:
		push_error("Main の _ready が走っていない")
		quit(1)
		return false
	# 2. タイトル画面から難しさを選んで始まるか
	if String(main.get("phase")) != "title":
		push_error("最初がタイトル画面になっていない: " + String(main.get("phase")))
		ok = false
	main.call("_on_difficulty_pressed", "easy")
	main.call("_on_formation_start")  # 編成画面：そのままの編成で始める
	if String(main.get("phase")) == "title" or String(main.get("difficulty")) != "easy":
		push_error("難しさを選んでも始まらない")
		ok = false
	# 3. ゲームを3回、最後まで回す（正確さを変えながら）
	var games: int = 0
	var steps: int = 0
	var draws: int = 0
	while steps < 150000 and games < 3:
		var phase: String = main.get("phase")
		if phase == "end":
			print("GAME %d: wave=%d base_hp=%d allies=%d" % [games, int(main.get("wave")), int(main.get("base_hp")), (main.get("allies") as Array).size()])
			games += 1
			main.call("_new_game")
			continue
		if phase == "shop":
			main.call("debug_shop_auto", 3 + draws % 4, 4.0 + float(draws % 5) * 5.0)
			draws += 1
		elif phase == "reward" or phase == "reward_sub":
			main.call("debug_choose", draws)
			draws += 1
		main.call("_process", 1.0 / 30.0)
		steps += 1
	print("draws=%d steps=%d games=%d" % [draws, steps, games])
	# 4. お店：買うとコインが減り、戻すと返ってくる
	main.set("allies", [])
	main.call("_deal")
	var c0: int = main.get("coins")
	main.call("_shop_buy", 0)
	var c1: int = main.get("coins")
	main.call("_shop_undo")
	if String(main.get("phase")) != "shop" or c1 >= c0 or int(main.get("coins")) != c0:
		push_error("お店の買う・戻すがおかしい: %d %d %d" % [c0, c1, int(main.get("coins"))])
		ok = false

	# 5. 「記録をコピー」の詰めた形が、元より短く、仲間の数が変わらないか
	var rec: Dictionary = main.get("last_record")
	var full: String = JSON.stringify(rec)
	var small: String = JSON.stringify(main.get("Telemetry").compact(rec))
	var back: Dictionary = JSON.parse_string(small)
	print("record full=%d compact=%d" % [full.length(), small.length()])
	if small.length() >= full.length() or (back["units"]["rows"] as Array).size() != (rec["units"] as Array).size():
		push_error("記録の詰め方がおかしい")
		ok = false
	if games < 3:
		push_error("ゲームが最後まで進まなかった")
		ok = false
	# 6. 攻撃しない仲間（僧侶）だけでも、戦闘が必ず終わるか（2026-12-18 CI で、回復し合って終わらなかった）
	main.call("_new_game")
	main.set("phase", "battle")
	var al: Array = []
	for k in 3:
		al.append(main.call("_make_ally", "priest", 1.0))
	main.set("allies", al)
	main.call("_arrange_homes")
	main.set("next_wave_type", "swarm")
	main.call("_start_battle")
	# 敵は攻撃のとても弱い1体だけ。僧侶の回復が上回るので、怒りがなければ絶対に終わらない
	var e: Dictionary = main.call("_make_enemy", "swarm")
	e["atk"] = 1.0
	main.set("spawn_queue", [])
	main.set("enemies", [e])
	var t: float = 0.0
	while String(main.get("phase")) == "battle" and t < 300.0:
		main.call("step_battle", 1.0 / 30.0)
		t += 1.0 / 30.0
	print("priests only: phase=%s after %.0f s" % [String(main.get("phase")), t])
	if String(main.get("phase")) == "battle":
		push_error("僧侶だけの戦闘が終わらない")
		ok = false
	# 7. 解放カードの技：爆弾魔は倒れると周りの敵を削る・氷の魔女は敵を遅くする・石の巨人は敵を押し返す
	main.call("_new_game")
	main.set("phase", "battle")
	var bomb: Dictionary = main.call("_make_ally", "bomber", 1.0)
	bomb["pos"] = Vector2(195, 500)
	bomb["hp"] = 0.0
	var near: Dictionary = main.call("_make_enemy", "tank")
	near["pos"] = Vector2(215, 500)
	var hp0: float = near["hp"]
	main.set("enemies", [near])
	main.call("_explode", bomb)
	print("bomb: tank hp %.0f -> %.0f" % [hp0, float(near["hp"])])
	if float(near["hp"]) >= hp0:
		push_error("爆弾魔の爆発が敵に当たらない")
		ok = false
	var ice: Dictionary = main.call("_make_ally", "ice", 1.0)
	var golem: Dictionary = main.call("_make_ally", "golem", 1.0)
	var e2: Dictionary = main.call("_make_enemy", "tank")
	e2["pos"] = Vector2(195, 400)
	golem["pos"] = Vector2(195, 430)
	main.call("_damage", ice, e2, 1.0)
	main.call("_damage", golem, e2, 1.0)
	print("ice slow_t=%.1f  golem push y=%.0f" % [float(e2.get("slow_t", 0.0)), (e2["pos"] as Vector2).y])
	if float(e2.get("slow_t", 0.0)) <= 0.0 or (e2["pos"] as Vector2).y >= 400.0:
		push_error("氷の魔女の足止め・石の巨人の押し返しが効かない")
		ok = false
	# 8. 影の刺客だけ（敵から見えない）でも、戦闘が必ず終わるか
	main.call("_new_game")
	main.set("phase", "battle")
	var al2: Array = []
	for k in 2:
		al2.append(main.call("_make_ally", "assassin", 0.2))
	main.set("allies", al2)
	main.call("_arrange_homes")
	main.call("_start_battle")
	var e3: Dictionary = main.call("_make_enemy", "tank")
	e3["hp"] = 5000.0
	e3["max_hp"] = 5000.0
	main.set("spawn_queue", [])
	main.set("enemies", [e3])
	var t3: float = 0.0
	while String(main.get("phase")) == "battle" and t3 < 400.0:
		main.call("step_battle", 1.0 / 30.0)
		t3 += 1.0 / 30.0
	print("assassins only: phase=%s after %.0f s" % [String(main.get("phase")), t3])
	if String(main.get("phase")) == "battle":
		push_error("影の刺客だけの戦闘が終わらない")
		ok = false
	# 9. ステージ2のボス（弓の将軍）が出て、技（弓兵隊・矢の雨・盾の壁）を使うか
	main.call("_new_game")
	main.set("stage", 2)
	main.set("wave", 8)
	main.set("phase", "battle")
	var al3: Array = []
	for k in 12:
		al3.append(main.call("_make_ally", ["guardian", "striker", "archer", "mage"][k % 4], 1.0))
	main.set("allies", al3)
	main.call("_arrange_homes")
	main.set("next_wave_type", "boss")
	main.call("_start_battle")
	var seen_general: bool = false
	var skills: Dictionary = {}
	var t4: float = 0.0
	while String(main.get("phase")) == "battle" and t4 < 40.0:
		main.call("step_battle", 1.0 / 30.0)
		t4 += 1.0 / 30.0
		for en in main.get("enemies"):
			if String(en["role"]) == "general":
				seen_general = true
				if String(en.get("skill", "")) != "":
					skills[String(en["skill"])] = true
	print("stage2 boss: general=%s skills=%s" % [seen_general, skills.keys()])
	if not seen_general or skills.size() < 3:
		push_error("ステージ2のボスが出ない・技を使わない")
		ok = false
	# 10. ステージ2の山場「砦の守り」は、くじ引きではなく必ず4・7ウェーブ目だけに出るか
	for g in 5:
		main.call("_new_game")
		var forts: Array = []
		for w in range(2, 8):
			main.set("wave", w - 1)
			main.call("_next_wave")
			if String(main.get("next_wave_type")) == "fort":
				forts.append(w)
		if forts != [4, 7]:
			push_error("砦の守りの出る位置がおかしい: %s" % str(forts))
			ok = false
	# 11. 影の刺客が懐に入ると、ステージ2の射手は撃てない。離れていれば撃つ。ステージ1ではいつでも撃つ
	for c in [[2, 30.0, false], [2, 120.0, true], [1, 30.0, true]]:
		main.set("stage", c[0])
		main.set("phase", "battle")
		var sh: Dictionary = main.call("_make_enemy", "shooter")
		sh["pos"] = Vector2(195, 400)
		var sha: Dictionary = main.call("_make_ally", "assassin", 1.0)
		sha["pos"] = Vector2(195, 400.0 + float(c[1]))
		var gd: Dictionary = main.call("_make_ally", "guardian", 1.0)
		gd["pos"] = Vector2(320, 400)
		main.set("allies", [sha, gd])
		var state: String = main.call("_update_unit", sh, [sha, gd], 1.0 / 30.0, false)
		print("panic: stage=%d 距離=%.0f → %s" % [c[0], c[1], state])
		if (state == "attack") != bool(c[2]):
			push_error("影の刺客が懐に入ったときの、射手の動きがおかしい")
			ok = false
	main.set("stage", 1)
	quit(0 if ok else 1)
	return false
