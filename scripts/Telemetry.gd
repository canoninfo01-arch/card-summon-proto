extends RefCounted
# ゲームの中で起きたことを記録する係。
# 自動プレイ（tools/sim.gd）でも、人のプレイ（終了画面の「記録をコピー」）でも、同じ形の 1ゲーム分の記録を作る。
# 集計は tools/report.py が行う。
#
# 記録するもの
#   waves    : ウェーブごとの敵の種類・選んだカード・なぞった回数と正確さ・陣地へのダメージ
#   units    : ユニットごとの与ダメージ・被ダメージ・撃破数・生存・「何もしていなかった時間」
#   damage   : 誰（役割）が誰（役割）に何ダメージ与えたか（実際に削った量。倒した後の余り分は数えない）
#   kills    : 誰が誰を倒したか
#   leaks    : 陣地まで届いた敵（どこから来たか・一番近い仲間はどれだけ離れていたか）
#   anomalies: おかしな動き（敵が迫っているのに動かない仲間・画面外に出たユニット）
#   rewards  : ウェーブの合間の報酬（出された3つ・選んだもの・デッキに足した／抜いたカード）
#   deck_final / mods : ゲーム終了時のデッキと、取った報酬の回数

const VERSION := 2
# 敵がこの高さより下（陣地寄り）にいる間を「敵が迫っている」とみなす
const DANGER_Y := 480.0
# 敵が迫っているのに、この秒数以上ずっと何もしていなかったら異常として記録する
const STUCK_SEC := 2.0

var data: Dictionary = {}
var t: float = 0.0
var _next_id: int = 0
var _units: Dictionary = {}  # id -> 統計
var _wave: Dictionary = {}
var _reward: Dictionary = {}  # 次のウェーブの記録に付ける報酬


func start_game(meta: Dictionary) -> void:
	t = 0.0
	_next_id = 0
	_units.clear()
	_wave = {}
	_reward = {}
	data = {
		"v": VERSION,
		"meta": meta,
		"result": "",
		"wave_reached": 0,
		"base_hp": 0,
		"duration": 0.0,
		"waves": [],
		"units": [],
		"damage": {},
		"kills": {},
		"leaks": [],
		"anomalies": [],
		"rewards": [],
		"deck_final": [],
		"mods": {},
	}


func tick(delta: float) -> void:
	t += delta


# ---------------------------------------------------------------- ウェーブ

func wave_dealt(wave: int, wave_type: String, hand: Array) -> void:
	_wave = {"wave": wave, "type": wave_type, "hand": hand.duplicate(), "card": "", "laps": [], "misses": 0,
		"allies_before": 0, "allies_after": 0, "base_dmg": 0, "cleared": false, "battle_time": 0.0}
	if not _reward.is_empty():
		_wave["reward"] = _reward
		_reward = {}
	data["waves"].append(_wave)


func reward_offered(ids: Array) -> void:
	_reward = {"offer": ids.duplicate(), "pick": "", "card": ""}


func reward_picked(id: String, card: String) -> void:
	_reward["pick"] = id
	_reward["card"] = card
	data["rewards"].append({"wave": int(data["waves"].size()) + 1, "offer": _reward["offer"], "pick": id, "card": card})


func shop_opened(kind: String, coins: int) -> void:
	_wave["shop"] = kind
	_wave["coins"] = coins


func shop_done(bought: Array, coins_left: int, rerolls: int) -> void:
	_wave["bought"] = bought.duplicate()
	_wave["coins_left"] = coins_left
	if rerolls > 0:
		_wave["rerolls"] = rerolls


func draw_done(drawn: int, wasted: int, time_left: float) -> void:
	_wave["drawn"] = drawn
	_wave["wasted"] = wasted
	_wave["time_left"] = snappedf(time_left, 0.01)


func card_chosen(card: String) -> void:
	_wave["card"] = card


func lap(q: float, coverage: float, precision: float, gold: bool = false, units: int = 1) -> void:
	var l: Dictionary = {"t": snappedf(t, 0.01), "q": snappedf(q, 0.001), "cov": snappedf(coverage, 0.001), "pre": snappedf(precision, 0.001)}
	if gold:
		l["gold"] = true
	if units != 1:
		l["units"] = units
	_wave["laps"].append(l)


func lap_missed(coverage: float) -> void:
	_wave["misses"] = int(_wave["misses"]) + 1


# お店で買った品物（戻したら -1）
func goods_bought(id: String, n: int = 1) -> void:
	if _wave.is_empty():
		return
	var d: Dictionary = _wave.get("goods", {})
	d[id] = int(d.get(id, 0)) + n
	if int(d[id]) <= 0:
		d.erase(id)
	_wave["goods"] = d


# 最後の儀式（全滅・あきらめたとき）
func ritual(reason: String, q: float, outcome: String, revived: int) -> void:
	data["ritual"] = {"wave": int(data["waves"].size()), "reason": reason, "q": snappedf(q, 0.01), "outcome": outcome, "revived": revived}


# 前のゲームから引き継いだコイン
func carry_in(coins: int) -> void:
	data["carry_in"] = coins


# ボスが技を使った回数（技ごと）
func boss_skill(id: String) -> void:
	if _wave.is_empty():
		return
	var d: Dictionary = _wave.get("boss_skills", {})
	d[id] = int(d.get(id, 0)) + 1
	_wave["boss_skills"] = d


func battle_started(ally_count: int) -> void:
	_wave["allies_before"] = ally_count
	_wave["battle_start"] = t


func wave_finished(cleared: bool, ally_count: int) -> void:
	if _wave.is_empty():
		return
	_wave["cleared"] = cleared
	_wave["allies_after"] = ally_count
	if _wave.has("battle_start"):
		_wave["battle_time"] = snappedf(t - float(_wave["battle_start"]), 0.01)
		_wave.erase("battle_start")


# ---------------------------------------------------------------- ユニット

func new_unit(u: Dictionary, wave: int) -> void:
	_next_id += 1
	u["id"] = _next_id
	_units[_next_id] = {
		"id": _next_id, "side": u["side"], "role": u["role"], "q": snappedf(float(u["q"]), 0.001),
		"wave_born": wave, "wave_died": 0, "dmg_dealt": 0.0, "dmg_taken": 0.0, "kills": 0,
		"battle_time": 0.0, "idle_danger": 0.0, "_streak": 0.0, "_flagged": false,
		"home_x": 0.0, "row": u["row"], "gold": bool(u.get("gold", false)),
	}


func damage(src: Dictionary, dst: Dictionary, amount: float, killed: bool, wave: int) -> void:
	var a: Dictionary = _units.get(src.get("id", 0), {})
	var b: Dictionary = _units.get(dst.get("id", 0), {})
	if not a.is_empty():
		a["dmg_dealt"] = float(a["dmg_dealt"]) + amount
	if not b.is_empty():
		b["dmg_taken"] = float(b["dmg_taken"]) + amount
	_add(data["damage"], String(src["role"]), String(dst["role"]), amount)
	if killed:
		if not a.is_empty():
			a["kills"] = int(a["kills"]) + 1
		if not b.is_empty():
			b["wave_died"] = wave
		_add(data["kills"], String(src["role"]), String(dst["role"]), 1.0)


# 僧侶の回復。記録の上では「与えたダメージ」の欄に入れる（働きの大きさを比べられるように）
func heal(src: Dictionary, amount: float) -> void:
	var a: Dictionary = _units.get(src.get("id", 0), {})
	if not a.is_empty():
		a["dmg_dealt"] = float(a["dmg_dealt"]) + amount
	data["healed"] = float(data.get("healed", 0.0)) + amount


func leak(e: Dictionary, allies: Array, wave: int) -> void:
	var p: Vector2 = e["pos"]
	var nearest: float = INF
	var nearest_role: String = ""
	for u in allies:
		var d: float = p.distance_to(u["pos"])
		if d < nearest:
			nearest = d
			nearest_role = u["role"]
	data["leaks"].append({"wave": wave, "role": e["role"], "x": roundf(p.x), "base_dmg": e["base_dmg"],
		"nearest_ally": -1.0 if nearest == INF else roundf(nearest), "nearest_role": nearest_role})
	_wave["base_dmg"] = int(_wave["base_dmg"]) + int(e["base_dmg"])


# 仲間1体の、この瞬間の様子。state は Main._update_unit が返す "move" / "attack" / "wait" / "idle"
func ally_state(u: Dictionary, state: String, danger: bool, delta: float, wave: int, enemies: Array) -> void:
	var s: Dictionary = _units.get(u.get("id", 0), {})
	if s.is_empty():
		return
	s["battle_time"] = float(s["battle_time"]) + delta
	var home: Vector2 = u["home"]
	s["home_x"] = roundf(home.x)
	if state == "idle" and danger:
		s["idle_danger"] = float(s["idle_danger"]) + delta
		s["_streak"] = float(s["_streak"]) + delta
		if float(s["_streak"]) >= STUCK_SEC and not bool(s["_flagged"]):
			s["_flagged"] = true
			var p: Vector2 = u["pos"]
			var nearest: float = INF
			for e in enemies:
				if float(e["hp"]) > 0.0:
					nearest = minf(nearest, p.distance_to(e["pos"]))
			data["anomalies"].append({"type": "stuck", "wave": wave, "role": u["role"], "row": u["row"],
				"x": roundf(p.x), "y": roundf(p.y), "nearest_enemy": -1.0 if nearest == INF else roundf(nearest), "t": snappedf(t, 0.01)})
	else:
		s["_streak"] = 0.0


# ウェーブが変わったら「止まっている」判定をやり直す
func reset_streaks() -> void:
	for id in _units:
		var s: Dictionary = _units[id]
		s["_streak"] = 0.0
		s["_flagged"] = false


func check_bounds(units: Array, w: float, h: float, wave: int) -> void:
	for u in units:
		var p: Vector2 = u["pos"]
		if p.x < -5.0 or p.x > w + 5.0 or p.y < -5.0 or p.y > h + 5.0:
			var s: Dictionary = _units.get(u.get("id", 0), {})
			if not s.is_empty() and not s.has("_out"):
				s["_out"] = true
				data["anomalies"].append({"type": "offscreen", "wave": wave, "role": u["role"], "x": roundf(p.x), "y": roundf(p.y), "t": snappedf(t, 0.01)})


# ---------------------------------------------------------------- まとめ

func finish(result: String, wave: int, base_hp: int, alive_ids: Array, deck: Array = [], mods: Dictionary = {}) -> Dictionary:
	data["result"] = result
	data["deck_final"] = deck.duplicate()
	data["mods"] = mods.duplicate()
	data["wave_reached"] = wave
	data["base_hp"] = base_hp
	data["duration"] = snappedf(t, 0.01)
	var list: Array = []
	for id in _units:
		var s: Dictionary = _units[id]
		if int(s["side"]) != 0:
			continue  # 敵の個体ごとの記録は数が多いので残さない（役割ごとの合計は damage / kills にある）
		var out: Dictionary = {}
		for k in s:
			if not String(k).begins_with("_"):
				out[k] = s[k]
		out["dmg_dealt"] = roundf(float(s["dmg_dealt"]))
		out["dmg_taken"] = roundf(float(s["dmg_taken"]))
		out["battle_time"] = snappedf(float(s["battle_time"]), 0.01)
		out["idle_danger"] = snappedf(float(s["idle_danger"]), 0.01)
		out["alive"] = alive_ids.has(id)
		list.append(out)
	data["units"] = list
	for table in [data["damage"], data["kills"]]:
		for a in table:
			for b in table[a]:
				table[a][b] = roundf(float(table[a][b]))
	return data


# 「記録をコピー」用に短くした記録。units を「列名＋行の配列」にして、数字の桁も減らす。
# 元の形には tools/report.py の expand() で戻す
const LAP_COLS := ["t", "q", "cov", "pre", "gold", "units"]
const COMPACT_COLS := ["id", "role", "q", "gold", "wave_born", "wave_died", "alive", "battle_time", "dmg_dealt", "dmg_taken", "kills", "idle_danger", "home_x", "row"]


static func compact(rec: Dictionary) -> Dictionary:
	var out: Dictionary = rec.duplicate(true)
	var rows: Array = []
	for u in rec.get("units", []):
		var r: Array = []
		for c in COMPACT_COLS:
			var v: Variant = u.get(c, 0)
			match c:
				"q":
					v = snappedf(float(v), 0.01)
				"gold", "alive":
					v = 1 if bool(v) else 0
				"battle_time", "idle_danger":
					v = snappedf(float(v), 0.1)
				"dmg_dealt", "dmg_taken", "home_x":
					v = int(roundf(float(v)))
				"row":
					v = String(v).left(1)
			r.append(v)
		rows.append(r)
	out["units"] = {"cols": COMPACT_COLS, "rows": rows}
	# なぞった1周ずつも [t, q, cov, pre, gold, units] の配列にする
	for w in out.get("waves", []):
		var laps: Array = []
		for l in w.get("laps", []):
			laps.append([snappedf(float(l.get("t", 0.0)), 0.1), snappedf(float(l.get("q", 0.0)), 0.01),
				snappedf(float(l.get("cov", 0.0)), 0.01), snappedf(float(l.get("pre", 0.0)), 0.01),
				1 if bool(l.get("gold", false)) else 0, int(l.get("units", 1))])
		w["laps"] = laps
	out["compact"] = 1
	return out


func _add(table: Dictionary, a: String, b: String, v: float) -> void:
	if not table.has(a):
		table[a] = {}
	table[a][b] = float(table[a].get(b, 0.0)) + v
