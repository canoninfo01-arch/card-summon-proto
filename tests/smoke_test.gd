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
		if phase == "deal":
			main.call("debug_auto_draw", draws % 3, 4.0 + float(draws % 5) * 5.0, 3 + draws % 3)
			draws += 1
		elif phase == "reward" or phase == "reward_sub":
			main.call("debug_choose", draws)
			draws += 1
		main.call("_process", 1.0 / 30.0)
		steps += 1
	print("draws=%d steps=%d games=%d" % [draws, steps, games])
	# 4. マス：一番下で同じカードが隣り合うと合体して★2、道具を使うと上から落ちてくる
	main.set("draw_pile", [])
	main.set("discard", [])
	main.set("grid", [[{"id": "mage", "star": 1, "n": 1}], [{"id": "mage", "star": 1, "n": 1}], [{"id": "heal", "star": 1, "n": 1}, {"id": "archer", "star": 1, "n": 1}]])
	var merges: int = main.call("_refill_grid")
	var g: Array = main.get("grid")
	print("grid merges=%d hand=%s" % [merges, str(main.get("hand"))])
	if merges != 1 or int(g[0][0]["star"]) != 2 or int(g[0][0]["n"]) != 2 or not (g[1] as Array).is_empty():
		push_error("合体がおかしい")
		ok = false
	main.set("phase", "deal")
	main.call("_on_card_pressed", 2)  # 道具（癒やしの薬）を使う → 弓兵が落ちてくる
	if String(main.get("hand")[2]) != "archer" or String(main.get("phase")) != "deal":
		push_error("道具を使ったあとの落下がおかしい: " + str(main.get("hand")))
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
	quit(0 if ok else 1)
	return false
