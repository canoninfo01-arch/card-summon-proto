extends RefCounted
# ウェーブの合間の報酬。ウェーブ1〜7を突破するたびに3つ出て、1つ選ぶ。
# 効果そのものは Main.gd が mods（選んだ報酬の回数）を見て反映する。ここはデータと「どの3つを出すか」だけ。
#
# 出し方のルール
#   ・3つは必ず違う種類から出す（似たものが並ぶと迷う意味がなくなるため）
#   ・珍しさの出やすさは前半（ウェーブ1〜3）と後半（4〜7）で変える
#   ・上限まで取った報酬、今は意味のない報酬は出さない
#   ・陣地や仲間が弱っているときは「すぐ効く」を出やすくする（立て直しの選択肢を残すため）

const RARITY_NAME := {"common": "普通", "rare": "レア", "legend": "伝説"}
const RARITY_WEIGHT := {
	"early": {"common": 70.0, "rare": 27.0, "legend": 3.0},
	"late": {"common": 55.0, "rare": 38.0, "legend": 7.0},
}
const CATEGORY_NAME := {"instant": "すぐ効く", "card": "カード強化", "rule": "召喚ルール", "combo": "組み合わせ", "deck": "品ぞろえ", "pact": "代償つき"}

# max：何回まで取れるか
const LIST := {
	"spring": {"name": "癒やしの泉", "cat": "instant", "rarity": "common", "max": 99, "desc": "仲間全員を\n全回復する"},
	"wall": {"name": "城壁の修理", "cat": "instant", "rarity": "common", "max": 99, "desc": "陣地HP +4"},
	"drill": {"name": "剣士の鍛錬", "cat": "card", "rarity": "common", "max": 2, "desc": "剣士の\nHP +40%\n足の速さ +20%\n（重ねがけ可）"},
	"book": {"name": "大魔導の書", "cat": "card", "rarity": "rare", "max": 1, "desc": "魔導士の\n攻撃 +30%\n範囲 +50%"},
	"sand": {"name": "時の砂", "cat": "rule", "rarity": "common", "max": 2, "desc": "描ける時間\n+1.5秒"},
	"twin": {"name": "二刀の陣", "cat": "rule", "rarity": "rare", "max": 1, "desc": "三角が完璧なら\n剣士が2体出る\n強さは各70%"},
	"blessing": {"name": "完璧の祝福", "cat": "rule", "rarity": "legend", "max": 1, "desc": "「完璧！」で\n描くと\n同じ仲間が\nもう1体出る"},
	"aura": {"name": "盾の加護", "cat": "combo", "rarity": "common", "max": 1, "desc": "守護者がいる間\n弓兵と魔導士の\n攻撃 +40%"},
	"formation": {"name": "守りの陣形", "cat": "combo", "rarity": "rare", "max": 1, "desc": "前衛は敵が\n近づくまで待つ\n後衛の攻撃\n+10%"},
	"recruit": {"name": "仕入れ", "cat": "deck", "rarity": "common", "max": 99, "desc": "品ぞろえに\n好きなカードを\n1枚増やす"},
	"select": {"name": "品ぞろえ整理", "cat": "deck", "rarity": "common", "max": 99, "desc": "品ぞろえから\n好きなカードを\n1枚減らす"},
	"pact": {"name": "竜の血の契約", "cat": "pact", "rarity": "rare", "max": 1, "desc": "竜の攻撃と\nHPが1.5倍\nただし竜以外の\n攻撃 -10%"},
}

# デッキの枚数の決まり（「竜ばかり」のような偏りを作りすぎないため）
const DECK_MIN := 5
# このゲームの編成（Main が _new_game で入れる）。品ぞろえに足せるのも、カード用の報酬が出るのも、この中のカードだけ
static var formation: Array = ["guardian", "striker", "mage", "archer", "dragon"]
# そのカードが編成にないと意味のない報酬
const NEEDS := {"drill": ["striker"], "twin": ["striker"], "book": ["mage"], "pact": ["dragon"], "aura": ["guardian"]}
const COPY_MAX := 4
const COPY_MAX_DRAGON := 2


# ctx: {"wave", "mods", "base_hp", "base_hp_max", "hurt"（仲間のHPの減り具合 0〜1）, "deck"}
static func offer(rng: RandomNumberGenerator, ctx: Dictionary) -> Array:
	var stage: String = "early" if int(ctx["wave"]) <= 3 else "late"
	var candidates: Array = []
	for id in LIST:
		if _available(id, ctx):
			candidates.append(id)
	var out: Array = []
	var used_cats: Array = []
	for i in 3:
		var pool: Array = candidates.filter(func(id: String) -> bool: return not out.has(id) and not used_cats.has(LIST[id]["cat"]))
		if pool.is_empty():
			pool = candidates.filter(func(id: String) -> bool: return not out.has(id))
		if pool.is_empty():
			break
		var id: String = _weighted(rng, pool, stage, ctx)
		out.append(id)
		used_cats.append(LIST[id]["cat"])
	return out


static func _available(id: String, ctx: Dictionary) -> bool:
	var mods: Dictionary = ctx["mods"]
	if int(mods.get(id, 0)) >= int(LIST[id]["max"]):
		return false
	if NEEDS.has(id):
		for c in NEEDS[id]:
			if not formation.has(c):
				return false
	if id == "aura" and not (formation.has("archer") or formation.has("mage")):
		return false
	match id:
		"wall":
			return false  # 陣地HPをなくしたので出さない
		"recruit":
			return not addable(ctx["deck"]).is_empty()
		"select":
			return (ctx["deck"] as Array).size() > DECK_MIN
	return true


static func _weighted(rng: RandomNumberGenerator, pool: Array, stage: String, ctx: Dictionary) -> String:
	var total: float = 0.0
	var ws: Array = []
	for id in pool:
		var w: float = RARITY_WEIGHT[stage][LIST[id]["rarity"]]
		if LIST[id]["cat"] == "instant":
			# 仲間が傷ついているほど出やすい
			w *= 0.4 + 2.5 * float(ctx["hurt"])
		ws.append(w)
		total += w
	var r: float = rng.randf() * total
	for i in pool.size():
		r -= float(ws[i])
		if r <= 0.0:
			return pool[i]
	return pool[pool.size() - 1]


# デッキに足せるカード
static func addable(deck: Array) -> Array:
	var out: Array = []
	for c in formation:
		var cap: int = COPY_MAX_DRAGON if c == "dragon" else COPY_MAX
		if deck.count(c) < cap:
			out.append(c)
	return out


# デッキから抜けるカード（種類ごと）
static func removable(deck: Array) -> Array:
	var out: Array = []
	if deck.size() <= DECK_MIN:
		return out
	for c in formation:
		if deck.has(c):
			out.append(c)
	return out
