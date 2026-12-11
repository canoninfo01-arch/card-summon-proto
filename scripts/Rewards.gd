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
const CATEGORY_NAME := {"instant": "すぐ効く", "card": "カード強化", "rule": "召喚ルール", "combo": "組み合わせ", "deck": "デッキ", "pact": "代償つき"}

# max：何回まで取れるか
const LIST := {
	"spring": {"name": "癒やしの泉", "cat": "instant", "rarity": "common", "max": 99, "desc": "仲間全員を\n全回復する\n陣地HP +2"},
	"wall": {"name": "城壁の修理", "cat": "instant", "rarity": "common", "max": 99, "desc": "陣地HP +4"},
	"drill": {"name": "剣士の鍛錬", "cat": "card", "rarity": "common", "max": 2, "desc": "剣士の\nHP +40%\n足の速さ +20%\n（重ねがけ可）"},
	"book": {"name": "大魔導の書", "cat": "card", "rarity": "rare", "max": 1, "desc": "魔導士の\n攻撃 +30%\n範囲 +50%"},
	"sand": {"name": "時の砂", "cat": "rule", "rarity": "common", "max": 2, "desc": "描ける時間\n+1.5秒"},
	"twin": {"name": "二刀の陣", "cat": "rule", "rarity": "rare", "max": 1, "desc": "三角を完璧に描くと\n剣士が2体出る\n（どちらも70%の強さ）"},
	"blessing": {"name": "完璧の祝福", "cat": "rule", "rarity": "legend", "max": 1, "desc": "「完璧！」で\n描くと\n同じ仲間が\nもう1体出る"},
	"aura": {"name": "盾の加護", "cat": "combo", "rarity": "common", "max": 1, "desc": "守護者がいる間\n弓兵と魔導士の\n攻撃 +40%"},
	"formation": {"name": "守りの陣形", "cat": "combo", "rarity": "rare", "max": 1, "desc": "前衛は敵が\n近づくまで待つ\n後衛の攻撃\n+10%"},
	"recruit": {"name": "援軍の契約", "cat": "deck", "rarity": "common", "max": 99, "desc": "デッキに\n好きなカードを\n1枚足す"},
	"select": {"name": "選抜", "cat": "deck", "rarity": "common", "max": 99, "desc": "デッキから\n好きなカードを\n1枚抜く"},
	"pact": {"name": "竜の血の契約", "cat": "pact", "rarity": "rare", "max": 1, "desc": "竜の攻撃と\nHPが2倍\nただし\n陣地HP -6"},
}

# デッキの枚数の決まり（「竜ばかり」のような偏りを作りすぎないため）
const DECK_MIN := 5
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
	match id:
		"wall":
			return int(ctx["base_hp"]) < int(ctx["base_hp_max"])
		"pact":
			return int(ctx["base_hp"]) > 8
		"recruit":
			return not addable(ctx["deck"]).is_empty()
		"select":
			return summon_count(ctx["deck"]) > DECK_MIN
	return true


static func _weighted(rng: RandomNumberGenerator, pool: Array, stage: String, ctx: Dictionary) -> String:
	var total: float = 0.0
	var ws: Array = []
	for id in pool:
		var w: float = RARITY_WEIGHT[stage][LIST[id]["rarity"]]
		if LIST[id]["cat"] == "instant":
			# 陣地が減っている・仲間が傷ついているほど出やすい
			var hp_lost: float = 1.0 - float(ctx["base_hp"]) / float(ctx["base_hp_max"])
			w *= 0.4 + 2.5 * maxf(hp_lost, float(ctx["hurt"]))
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
	for c in ["guardian", "striker", "mage", "archer", "dragon"]:
		var cap: int = COPY_MAX_DRAGON if c == "dragon" else COPY_MAX
		if deck.count(c) < cap:
			out.append(c)
	return out


# デッキの召喚カードの枚数（道具カードは数えない）
static func summon_count(deck: Array) -> int:
	var n: int = 0
	for c in deck:
		if c in ["guardian", "striker", "mage", "archer", "dragon"]:
			n += 1
	return n


# デッキから抜けるカード（種類ごと）
static func removable(deck: Array) -> Array:
	var out: Array = []
	if summon_count(deck) <= DECK_MIN:
		return out
	for c in ["guardian", "striker", "mage", "archer", "dragon"]:
		if deck.has(c):
			out.append(c)
	return out
