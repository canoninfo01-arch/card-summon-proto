extends SceneTree
# 自動プレイ（シミュレーション）。ボットにゲームを何百回も遊ばせ、1ゲーム1行の記録（JSON Lines）を書き出す。
# 集計は tools/report.py。
#
# 実行：godot --headless --path . --script res://tools/sim.gd -- --games=20 --out=sim_out/games.jsonl
#   --games  : ボットの組み合わせ（腕前 × カードの選び方）ごとに何ゲーム回すか
#   --out    : 書き出し先（プロジェクトからの相対パスか絶対パス）
#   --seed   : 乱数の種の起点（同じ値なら同じ結果になる）
#   --strategies : 回す選び方をカンマ区切りで絞る（例：--strategies=random）
#   --skills : 回す腕前をカンマ区切りで絞る（例：--skills=普通,下手）
#   --difficulty : 難しさ（normal / easy。省略時 normal）
#
# ボットは「腕前」と「カードの選び方」の組み合わせ。
#   腕前：なぞった線のぶれ（px）と、7秒で描ける回数。人の記録が集まったら、それに合わせて直す
#   選び方：random（ランダム）/ counter（次の敵に合わせる）/ only_<カード>（そのカードしか買わない。なければ入れ替えて探す）
#          / lean_<カード>（そのカードを先に買い、残りは他のカードで埋める＝〇〇多め）
#   報酬の選び方（ゲームごとに順番に割り当てる）：random / power（カード強化・代償つき優先）/ combo（組み合わせ・召喚ルール優先）/ safe（すぐ効く優先）

# 人の描き損じに近いぶれ方：図形全体のずれ（offset px）・大きさの違い（scale 比）・ゆるい波打ち（wave px）・細かい震え（jitter px）
# 値は描くたびにこの範囲からランダムに選ぶ。
# 「普通」は開発者本人の記録に合わせた（2026-12-10、8ウェーブ版で正確さ平均 89%、1回の描画でほぼ毎回 6回＝上限）。
# 本人の腕前を「普通」と置いて、上手いはその上、下手はその下に置いた仮の値
const SKILLS := {
	"上手い": {"offset": 8.0, "scale": 0.07, "wave": 8.0, "jitter": 2.0, "laps": [6, 6]},
	"普通": {"offset": 15.0, "scale": 0.13, "wave": 13.0, "jitter": 3.0, "laps": [5, 6]},
	"下手": {"offset": 18.0, "scale": 0.15, "wave": 14.5, "jitter": 3.5, "laps": [3, 5]},
}
# 図形ごとの描きにくさ（ぶれの倍率と、7秒で描ける回数の増減）。
# 人の記録（2026-12-09、1ゲーム）では星だけ正確さ 84%（他は 91〜99%）で、1回あたり約1.4秒（稲妻は約1.0秒）かかっていた
const SHAPE_DIFF := {
	"guardian": {"err": 1.0, "laps": 0},
	"striker": {"err": 1.0, "laps": 0},
	"mage": {"err": 1.0, "laps": 0},
	"archer": {"err": 1.0, "laps": 0},
	"dragon": {"err": 1.7, "laps": -1},
	"spear": {"err": 1.0, "laps": 0},
	"priest": {"err": 1.3, "laps": 0},
	"assassin": {"err": 1.3, "laps": 0},
	"golem": {"err": 1.1, "laps": 0},
	"bomber": {"err": 1.1, "laps": 0},
	"ice": {"err": 1.0, "laps": 0},
}

# カードの説明文どおりに「次の敵に合うもの」を選ぶ優先順
# お店の試作：1枚描くのにかかる秒数（腕前ごと）と、図形ごとの倍率。
# 本人の記録（2026-12-10）では簡単な図形 1枚 約 0.9秒、星は約 1.4秒
const PACE := {"上手い": 0.8, "普通": 1.0, "下手": 1.4}
const SHAPE_TIME := {"guardian": 1.0, "striker": 1.0, "mage": 1.0, "archer": 1.0, "dragon": 1.4, "spear": 1.0, "priest": 1.2, "assassin": 1.2, "golem": 1.1, "bomber": 1.1, "ice": 1.0}
# 何枚買うか：just（自分のペースぴったり）／ over（2枚ぶん買いすぎ）／ under（2枚ぶん控えめ）
const BUY_POLICIES := ["just", "over", "under"]
# 品物（時の砂・鍛える・癒やし）の買い方。--goods で選ぶ（省略時 smart）
#   none ：品物は買わない（カードだけ）
#   time ：先に時の砂を買える分買い、伸びた時間に合わせてカードを買う
#   train：先に「鍛える」を買う
#   save ：6ウェーブ目までは利子が最大（25コイン以上）になるよう貯め、7・8ウェーブ目にまとめて使う
#   smart：カードを買ったあと、余ったコインで 癒やし（仲間のHPが25%以上減っていたら）→ 鍛える → 時の砂＋カード
const GOODS_POLICIES := ["none", "time", "train", "save", "smart"]

const COUNTER := {
	"swarm": ["mage", "dragon", "guardian", "archer", "striker"],
	"tank": ["striker", "dragon", "archer", "guardian", "mage"],
	"shooter": ["archer", "dragon", "mage", "striker", "guardian"],
	"charge": ["guardian", "striker", "dragon", "mage", "archer"],
	"boss": ["guardian", "striker", "mage", "dragon", "archer"],
	"mixed": ["dragon", "mage", "guardian", "archer", "striker"],
	"fort": ["archer", "dragon", "striker", "mage", "guardian"],
}

const REWARD_STRATS := ["random", "power", "combo", "safe"]
const REWARD_PREF := {
	"power": ["card", "pact", "rule"],
	"combo": ["combo", "rule", "deck"],
	"safe": ["instant", "card"],
}
const Rewards = preload("res://scripts/Rewards.gd")

const MAX_STEPS := 80000  # 1ゲームの上限（30fps で約22分）。超えたら「終わらないゲーム」として記録する

var main: Node
var started: bool = false
var difficulty: String = "normal"
var formation: Array = ["guardian", "striker", "mage", "archer", "dragon"]
var pact_always: bool = false
var stage: int = 1
var rng := RandomNumberGenerator.new()


func _process(_delta: float) -> bool:
	if started:
		return false
	started = true
	var args: Dictionary = _parse_args()
	var games: int = int(args.get("games", "20"))
	var out_path: String = String(args.get("out", "sim_out/games.jsonl"))
	var seed0: int = int(args.get("seed", "1"))
	difficulty = String(args.get("difficulty", "normal"))
	# --formation：使うカード5種類（カンマ区切り）。省略時は最初から使える5種類
	pact_always = String(args.get("pact", "")) == "always"
	if args.has("stage"):
		stage = int(args["stage"])
	if args.has("formation"):
		formation = Array(String(args["formation"]).split(","))
	if not out_path.is_absolute_path():
		out_path = ProjectSettings.globalize_path("res://" + out_path)
	DirAccess.make_dir_recursive_absolute(out_path.get_base_dir())
	var f := FileAccess.open(out_path, FileAccess.WRITE)
	if f == null:
		push_error("書き出せない: " + out_path)
		quit(1)
		return false

	main = (load("res://scenes/Main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	main.set("sim_mode", true)

	var strategies: Array = ["random", "counter"]
	for card in ["guardian", "striker", "mage", "archer", "dragon"]:
		strategies.append("only_" + card)
		strategies.append("lean_" + card)
	if args.has("strategies"):
		strategies = Array(String(args["strategies"]).split(","))

	var t0: int = Time.get_ticks_msec()
	var n: int = 0
	var stuck_games: int = 0
	var goods_pols: Array = ["smart"]
	if args.has("goods"):
		goods_pols = Array(String(args["goods"]).split(","))
	var skills: Array = SKILLS.keys()
	if args.has("skills"):
		skills = Array(String(args["skills"]).split(","))
	for skill in skills:
		for strat in strategies:
			for gpol in goods_pols:
				for i in games:
					var s: int = seed0 * 100000 + n
					var rec: Dictionary = _play(skill, strat, REWARD_STRATS[n % REWARD_STRATS.size()], BUY_POLICIES[(n / REWARD_STRATS.size()) % BUY_POLICIES.size()], s, gpol)
					f.store_line(JSON.stringify(rec))
					if (rec["anomalies"] as Array).size() > 0:
						stuck_games += 1
					n += 1
	f.close()
	print("sim: %d ゲーム / %.1f 秒 / 異常のあったゲーム %d → %s" % [n, float(Time.get_ticks_msec() - t0) / 1000.0, stuck_games, out_path])
	quit(0)
	return false


func _play(skill: String, strat: String, rstrat: String, bpol: String, s: int, gpol: String = "smart") -> Dictionary:
	seed(s)
	rng.seed = s
	main.get("rng").seed = s + 7
	main.set("difficulty", difficulty)
	main.set("sim_meta", {"bot_skill": skill, "bot_strategy": strat, "bot_reward": rstrat, "bot_buy": bpol, "bot_goods": gpol, "seed": s})
	main.set("formation", formation.duplicate())
	main.set("stage", stage)
	main.call("_new_game")
	var sk: Dictionary = SKILLS[skill]
	var steps: int = 0
	while String(main.get("phase")) != "end":
		if steps >= MAX_STEPS:
			var rec: Dictionary = main.get("telemetry").call("finish", "timeout", int(main.get("wave")), int(main.get("base_hp")), [])
			(rec["anomalies"] as Array).append({"type": "timeout", "wave": int(main.get("wave"))})
			return rec
		if String(main.get("phase")) == "shop":
			_shop(skill, strat, bpol, gpol)
			_draw_queue(skill, sk)
		elif String(main.get("phase")) == "deal":
			var idx: int = _choose(main.get("hand"), String(main.get("next_wave_type")), strat)
			var laps: Array = sk["laps"]
			main.call("_on_card_pressed", idx)
			var diff: Dictionary = SHAPE_DIFF[String(main.get("chosen"))]
			var n_laps: int = maxi(1, rng.randi_range(int(laps[0]), int(laps[1])) + int(diff["laps"]))
			# 描く時間が長い難しさでは、そのぶん多めになぞれる（7秒で n 周なら 9秒でおよそ 1.3n 周）
			n_laps = maxi(1, roundi(float(n_laps) * float(main.get_script().get_script_constant_map()["DIFFICULTIES"][difficulty]["draw_time"]) / 7.0))
			for k in n_laps:
				main.call("_finish_lap", _human_trace(main.get("guide_pts"), main.get("DRAW_CENTER"), sk, float(diff["err"])))
			main.call("_end_draw")
		elif String(main.get("phase")) == "ritual":
			# 最後の儀式：星を1回だけなぞる
			main.call("_finish_lap", _human_trace(main.get("guide_pts"), main.get("DRAW_CENTER"), sk, float(SHAPE_DIFF["dragon"]["err"])))
		elif String(main.get("phase")) == "reward":
			main.call("debug_choose", _choose_reward(main.get("reward_offer"), rstrat))
		elif String(main.get("phase")) == "reward_sub":
			main.call("debug_choose", _choose_sub(main.get("sub_kind"), main.get("sub_options"), main.get("deck"), strat))
		main.call("_process", 1.0 / 30.0)
		steps += 1
	return main.get("last_record")


# お店で買う。自分のペースで描き切れる枚数（の見込み）まで、選び方の好みの順に買う
# 仲間全員の減ったHPの割合（0〜1）
func _hurt_ratio() -> float:
	var lost: float = 0.0
	var mx: float = 0.0
	for u in main.get("allies"):
		lost += float(u["max_hp"]) - float(u["hp"])
		mx += float(u["max_hp"])
	return lost / mx if mx > 0.0 else 0.0


func _goods(id: String) -> bool:
	if not main.has_method("_shop_buy_goods") or not bool(main.call("_goods_can_buy", id)):
		return false
	main.call("_shop_buy_goods", id)
	return true


func _shop(skill: String, strat: String, bpol: String, gpol: String = "smart") -> void:
	var pace: float = PACE[skill]
	var w: int = int(main.get("wave"))
	var keep: int = 0  # 残しておきたいコイン
	if gpol != "none" and _hurt_ratio() >= 0.4:
		_goods("heal")
	match gpol:
		"time":
			if int(main.get("coins")) >= 2 + 8:
				_goods("sand")
			if int(main.get("coins")) >= 3 + 8:
				_goods("sand")
		"train":
			_goods("train")
		"save":
			if w >= 7:
				_goods("sand")
				_goods("sand")
				_goods("train")
			else:
				keep = mini(25, int(main.get("coins")) - 6)  # カード3枚ぶん（6コイン）は使う
	_buy_cards(pace, strat, bpol, keep)
	if gpol == "smart":
		if _hurt_ratio() >= 0.25:
			_goods("heal")
		_goods("train")
		# 時の砂を買って、伸びた1秒でもう1枚描く
		if int(main.get("coins")) >= 2 + 2 and _goods("sand"):
			_buy_cards(pace, strat, bpol, 0)
	main.call("_shop_start")


func _buy_cards(pace: float, strat: String, bpol: String, keep: int) -> void:
	var target: float = float(main.call("_draw_seconds")) - 0.4
	if bpol == "over":
		target += 2.0 * pace
	elif bpol == "under":
		target -= 2.0 * pace
	for q in main.get("queue"):
		target -= pace * float(SHAPE_TIME[String(q["id"])])
	var want: Array = []
	if strat == "counter":
		want = COUNTER[String(main.get("next_wave_type"))]
	elif strat.begins_with("only_") or strat.begins_with("lean_"):
		want = [strat.substr(5)]
	# 欲しいカードが棚に1枚もなければ、1回だけ入れ替える
	if not want.is_empty():
		var has: bool = false
		for o in main.get("shop_offer"):
			if want.has(o["id"]):
				has = true
		var cost: int = int(main.get("REROLL_COST")) + int(main.get("rerolls"))
		if not has and int(main.get("coins")) >= cost + 6:
			main.call("_shop_reroll")
	var used: float = 0.0
	while true:
		var offer: Array = main.get("shop_offer")
		var cand: Array = []
		for i in offer.size():
			if not bool(offer[i]["sold"]) and int(offer[i]["price"]) <= int(main.get("coins")) - keep:
				cand.append(i)
		# 「〇〇ばかり」は本当にそのカードしか買わない。棚になければ、コインがあるうちは入れ替えて探す
		if strat.begins_with("only_"):
			cand = cand.filter(func(i: int) -> bool: return want.has(String(offer[i]["id"])))
			if cand.is_empty():
				var rc: int = int(main.get("REROLL_COST")) + int(main.get("rerolls"))
				var nxt: float = pace * float(SHAPE_TIME[want[0]])
				if int(main.get("coins")) >= rc + 2 and used + nxt <= target:
					main.call("_shop_reroll")
					continue
				break
		if cand.is_empty():
			break
		var pick: int = cand[rng.randi_range(0, cand.size() - 1)]
		for card in want:
			var found: bool = false
			for i in cand:
				if offer[i]["id"] == card:
					pick = i
					found = true
					break
			if found:
				break
		var dt: float = pace * float(SHAPE_TIME[String(offer[pick]["id"])])
		if used + dt > target:
			break
		used += dt
		main.call("_shop_buy", pick)


# 買った順に描く。1枚ごとに、ペース × 図形の倍率 × ばらつき の秒数がかかる。時間を超えたら残りは描けない
func _draw_queue(skill: String, sk: Dictionary) -> void:
	var total: float = float(main.get("draw_total"))
	var t: float = 0.4
	while String(main.get("phase")) == "draw":
		var id: String = main.get("chosen")
		var dt: float = float(PACE[skill]) * float(SHAPE_TIME[id]) * rng.randf_range(0.8, 1.2)
		if t + dt > total:
			break
		t += dt
		main.set("draw_time_left", total - t)
		main.call("_finish_lap", _human_trace(main.get("guide_pts"), main.get("DRAW_CENTER"), sk, float(SHAPE_DIFF[id]["err"])))
	if String(main.get("phase")) == "draw":
		main.set("draw_time_left", 0.0)
		main.call("_end_draw")


# お手本の点列から、人が描いたような線を作る
func _human_trace(guide: PackedVector2Array, center: Vector2, sk: Dictionary, err: float = 1.0) -> PackedVector2Array:
	var off := Vector2.from_angle(rng.randf() * TAU) * rng.randf() * float(sk["offset"]) * err
	var sc: float = 1.0 + rng.randf_range(-1.0, 1.0) * float(sk["scale"]) * err
	var amp: float = rng.randf() * float(sk["wave"]) * err
	var freq: float = rng.randf_range(2.0, 5.0)
	var phase: float = rng.randf() * TAU
	var jit: float = sk["jitter"]
	var n: int = guide.size()
	var out := PackedVector2Array()
	for i in n:
		var g: Vector2 = guide[i]
		var p: Vector2 = center + (g - center) * sc + off
		var a: float = TAU * freq * float(i) / float(n) + phase
		p += Vector2(sin(a), cos(a * 1.3)) * amp
		p += Vector2(rng.randf_range(-jit, jit), rng.randf_range(-jit, jit))
		out.append(p)
	return out


func _choose_reward(offer: Array, rstrat: String) -> int:
	# --pact=always：竜の血の契約が出たら必ず取る（契約の強さを測るため）
	if pact_always and offer.has("pact"):
		return offer.find("pact")
	if REWARD_PREF.has(rstrat):
		for cat in REWARD_PREF[rstrat]:
			for i in offer.size():
				if Rewards.LIST[offer[i]]["cat"] == cat:
					return i
	return rng.randi_range(0, offer.size() - 1)


# デッキに足す：「〇〇ばかり」ならそのカード、他はランダム。抜く：「〇〇ばかり」ならそれ以外で一番多いもの、他は一番多いもの
func _choose_sub(kind: String, options: Array, deck: Array, strat: String) -> int:
	var fav: String = strat.substr(5) if strat.begins_with("only_") or strat.begins_with("lean_") else ""
	if kind == "recruit":
		if fav != "" and options.has(fav):
			return options.find(fav)
		return rng.randi_range(0, options.size() - 1)
	var best: int = 0
	var best_n: int = -1
	for i in options.size():
		var c: String = options[i]
		if c == fav:
			continue
		if deck.count(c) > best_n:
			best_n = deck.count(c)
			best = i
	return best


func _choose(hand: Array, wave_type: String, strat: String) -> int:
	if strat == "counter":
		for card in COUNTER[wave_type]:
			var i: int = hand.find(card)
			if i != -1:
				return i
	elif strat.begins_with("only_") or strat.begins_with("lean_"):
		var i: int = hand.find(strat.substr(5))
		if i != -1:
			return i
	return rng.randi_range(0, hand.size() - 1)


func _parse_args() -> Dictionary:
	var d: Dictionary = {}
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--") and a.contains("="):
			var kv: PackedStringArray = a.substr(2).split("=", true, 1)
			d[kv[0]] = kv[1]
	return d
