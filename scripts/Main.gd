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
const ENEMY_STOP_Y := 740.0  # 敵が下りてくる一番下（ここから先は仲間を追う）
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
# 最後の儀式：仲間が全滅したとき、または「あきらめる」を押したときに、1ゲーム1回だけ出る。
# 星の魔法陣を1回だけ描き、正確さで当たりやすさが変わる。結果は 完全復活／復活／引き継ぎ／はずれ
const RITUAL_TIME := 6.0
const PACT_OTHER_ATK := 0.9
const PACT_DRAGON_MULT := 1.5  # 竜の血の契約：竜の攻撃とHPの倍率
const RITUAL_SHAPE := "dragon"  # 竜と同じ星の形
# 確率（%）。正確さ 50% 以下は LOW、100% は HIGH、その間はなめらかにつなぐ
const RITUAL_LOW := {"full": 5, "revive": 20, "carry": 40, "miss": 35}
const RITUAL_HIGH := {"full": 25, "revive": 35, "carry": 30, "miss": 10}
const RITUAL_NAMES := {"full": "大当たり！ 完全復活", "revive": "当たり！ 復活", "carry": "小当たり：引き継ぎ", "miss": "はずれ…"}
const RITUAL_REVIVE := {"full": 0.5, "revive": 0.25}  # 倒れた仲間のうち戻る割合
const CARRY_COINS := 6  # 引き継ぎ：次のゲームの最初のコインに足す
const CARRY_PATH := "user://carry.cfg"
# 「完璧！」で描いたとき、この確率で金色の仲間が出る（強さ GOLD_MULT 倍）。上手く描くほど当たりを引ける
const GOLD_CHANCE := 0.25
const GOLD_MULT := 1.5
# 竜の強さの伸び方（正確さ 0% → DRAGON_M0 倍、100% → DRAGON_M0 + DRAGON_SLOPE 倍、完璧ならさらに DRAGON_PERFECT 倍）
const DRAGON_M0 := 0.25
const DRAGON_SLOPE := 1.15
const DRAGON_PERFECT := 1.2
# 難しさ。growth は敵がウェーブごとに強くなる割合（HP と攻撃。8ウェーブ目は 1 + 7 × これ 倍）、
# draw_time は描く時間（秒）。開発者本人の腕前をボットの「普通」と置いて（tools/sim.gd の SKILLS）、自動プレイで
# やさしいは「下手」が約5〜6割、ふつうは「普通」が約7〜8割、むずかしいは「上手い」が約5割・「普通」が約1〜2割勝てるように合わせた
const DIFFICULTIES := {
	"easy": {"name": "やさしい", "desc": "敵が弱め\n描く時間 9秒", "growth": 0.43, "draw_time": 9.0},
	"normal": {"name": "ふつう", "desc": "敵が強くなっていく\n描く時間 7秒", "growth": 0.48, "draw_time": 7.0},
	"hard": {"name": "むずかしい", "desc": "敵がどんどん強くなる\n描く時間 6秒", "growth": 0.63, "draw_time": 6.0},
}

const CARDS := {
	"guardian": {"name": "守護者", "letter": "守", "shape": "square", "shape_name": "四角", "desc": "壁\n敵を引きつける\n突撃を止める", "diff": "易しい",
		"color": Color(0.45, 0.7, 1.0), "hp": 300.0, "atk": 10.0, "range": 6.0, "speed": 45.0, "cd": 1.0, "splash": 0.0, "taunt": true, "radius": 13.0, "row": "front"},
	"striker": {"name": "剣士", "letter": "剣", "shape": "triangle", "shape_name": "三角", "desc": "近接\n単体に強い\n重装に強い", "diff": "易しい",
		"color": Color(1.0, 0.6, 0.3), "hp": 110.0, "atk": 30.0, "range": 6.0, "speed": 75.0, "cd": 0.9, "splash": 0.0, "taunt": false, "radius": 11.0, "row": "front"},
	"mage": {"name": "魔導士", "letter": "魔", "shape": "circle", "shape_name": "円", "desc": "遠距離・範囲\n群れに強い", "diff": "易しい",
		"color": Color(0.75, 0.5, 1.0), "hp": 60.0, "atk": 12.0, "range": 150.0, "speed": 40.0, "cd": 1.5, "splash": 55.0, "taunt": false, "radius": 10.0, "row": "back"},
	"archer": {"name": "弓兵", "letter": "弓", "shape": "bolt", "shape_name": "稲妻", "desc": "遠距離・単体\n射手に強い", "diff": "ふつう",
		"color": Color(0.4, 1.0, 0.5), "hp": 65.0, "atk": 11.5, "range": 190.0, "speed": 45.0, "cd": 0.8, "splash": 0.0, "taunt": false, "radius": 10.0, "row": "back"},
	"dragon": {"name": "竜", "letter": "竜", "shape": "star", "shape_name": "星", "desc": "きれいに\n描くほど\nとても強い", "diff": "難しい",
		"color": Color(1.0, 0.85, 0.2), "hp": 250.0, "atk": 29.0, "range": 120.0, "speed": 50.0, "cd": 1.25, "splash": 38.0, "taunt": false, "radius": 17.0, "row": "mid"},
	# ここから下は、条件を満たすと解放されるカード（UNLOCKS）
	"spear": {"name": "槍兵", "letter": "槍", "shape": "arrow", "shape_name": "矢印", "desc": "近接・長い槍
突撃兵に
とても強い", "diff": "易しい",
		"color": Color(0.95, 0.95, 0.6), "hp": 130.0, "atk": 17.0, "range": 28.0, "speed": 55.0, "cd": 1.0, "splash": 0.0, "taunt": false, "radius": 11.0, "row": "front"},
	"priest": {"name": "僧侶", "letter": "僧", "shape": "heart", "shape_name": "ハート", "desc": "後衛
傷ついた仲間を
回復する", "diff": "ふつう",
		"color": Color(1.0, 0.7, 0.85), "hp": 75.0, "atk": 26.0, "range": 200.0, "speed": 40.0, "cd": 1.2, "splash": 0.0, "taunt": false, "radius": 10.0, "row": "back"},
	"assassin": {"name": "影の刺客", "letter": "影", "shape": "moon", "shape_name": "三日月", "desc": "前衛を
飛び越えて
射手を狙う", "diff": "ふつう",
		"color": Color(0.55, 0.55, 0.7), "hp": 170.0, "atk": 34.0, "range": 6.0, "speed": 95.0, "cd": 0.8, "splash": 0.0, "taunt": false, "radius": 10.0, "row": "front"},
	"golem": {"name": "石の巨人", "letter": "岩", "shape": "mountain", "shape_name": "山", "desc": "前衛・とても硬い
殴った敵を
押し返す", "diff": "ふつう",
		"color": Color(0.7, 0.65, 0.55), "hp": 480.0, "atk": 24.0, "range": 6.0, "speed": 28.0, "cd": 1.6, "splash": 30.0, "taunt": false, "radius": 18.0, "row": "front"},
	"bomber": {"name": "爆弾魔", "letter": "爆", "shape": "hourglass", "shape_name": "砂時計", "desc": "近接
倒れると
まわりを大爆発", "diff": "ふつう",
		"color": Color(1.0, 0.45, 0.2), "hp": 110.0, "atk": 12.0, "range": 6.0, "speed": 80.0, "cd": 0.9, "splash": 0.0, "taunt": false, "radius": 11.0, "row": "front"},
	"ice": {"name": "氷の魔女", "letter": "氷", "shape": "diamond", "shape_name": "ひし形", "desc": "遠距離・範囲
当てた敵を
遅くする", "diff": "易しい",
		"color": Color(0.55, 0.9, 1.0), "hp": 65.0, "atk": 7.0, "range": 170.0, "speed": 40.0, "cd": 1.3, "splash": 45.0, "taunt": false, "radius": 10.0, "row": "back"},
}
# 最初から使えるカード（並べる順）と、解放されるカード。1回のゲームで使うのは FORMATION_SIZE 種類
const START_CARDS := ["guardian", "striker", "mage", "archer", "dragon"]
const ALL_CARDS := ["guardian", "striker", "mage", "archer", "dragon", "spear", "priest", "assassin", "golem", "bomber", "ice"]
const FORMATION_SIZE := 5
# 編成に入れたカードが、最初の品ぞろえに何枚入るか（書いていないものは 2枚）。
# 編成は5種類なので、解放したカードが増えても1種類あたりの出やすさは薄まらない（品ぞろえは いつも 10枚前後）。
# 決め方：ふつうのカード 2枚、壁（守護者）3枚、強くて高いカード（竜・石の巨人、4コイン）1枚
const DECK_COUNT := {"guardian": 3, "dragon": 1, "golem": 1}
# 解放の条件（実績型）。check はゲームの終わりに _check_unlocks で調べる
const UNLOCKS := {
	"spear": {"text": "どれかの\n難しさで\n1回クリア", "check": "clear"},
	"priest": {"text": "仲間を\n30体残して\nクリア", "check": "survive30"},
	"assassin": {"text": "1ゲームで\n完璧！を\n20回", "check": "perfect20"},
	"golem": {"text": "むずかしいで\n5ウェーブ目\nまで行く", "check": "hard5"},
	"bomber": {"text": "最後の儀式で\n当たり以上を\n出す", "check": "ritual_win"},
	"ice": {"text": "1ゲームで\n竜を6体\n呼ぶ", "check": "dragon6"},
}
const UNLOCK_PATH := "user://unlocks.cfg"
# 解放した仲間の強さ（HP・攻撃・回復）の倍率
# ボット「普通」・ふつう・60ゲーム：1.0 だと解放カード入りの編成は平均 71%（基本 76%）、1.2 で平均 77%、多めに出しても混ぜるより弱い（2026-12-18）
const UNLOCK_MULT := 1.2
const SPEAR_VS_DIVE := 2.5
# 長い戦闘の決着：この秒数を過ぎたら、敵の攻撃が RAGE_STEP 秒ごとに 2倍ずつ強くなる。
# 僧侶だけが残ると、敵を倒せず、回復し合ってやられもしないので、戦闘が終わらなかった（2026-12-18 CI）
const RAGE_AFTER := 60.0
const RAGE_STEP := 15.0
# 石の巨人：殴った敵を押し返す距離（ボスは 1/3）
const GOLEM_KNOCK := 26.0
# 影の刺客：攻撃してから この秒数がたつと、また遠くから撃つ敵から見えなくなる（狙われない。範囲攻撃には当たる）。
# 前は射手の群れに一人で走り込み、射手全員から真っ先に撃たれて 9割が倒れていた（2026-12-20）
# ボット「普通」・ふつう・60ゲーム（剣士の代わりではなく弓兵の代わり）：勝率 71% → 81%、1体のダメージ 567 → 706
const ASSASSIN_SEEN := 1.0
# 爆弾魔：倒れたとき、半径 BOMB_RADIUS の敵に 攻撃 × BOMB_MULT のダメージ（鎧は効かない）
const BOMB_RADIUS := 70.0
const BOMB_MULT := 20.0
# 氷の魔女：当てた敵を ICE_TIME 秒、足と攻撃の速さを ICE_SLOW 倍にする
const ICE_TIME := 2.0
const ICE_SLOW := 0.65

# 影の刺客に慌てさせられた敵が受けるダメージの倍率（影が作った隙を、ほかの仲間が突ける）
const PANIC_HURT := 1.5

const ENEMIES := {
	"swarm": {"letter": "鬼", "color": Color(1.0, 0.4, 0.35), "hp": 28.0, "atk": 5.0, "range": 6.0, "speed": 55.0, "cd": 0.8, "splash": 0.0, "radius": 9.0, "base_dmg": 1},
	# armor：遠距離攻撃（矢・魔法・竜の息）で受けるダメージの倍率。重装には前衛が要る、というじゃんけんを作るため
	"tank": {"letter": "重", "color": Color(0.75, 0.3, 0.3), "hp": 260.0, "atk": 20.0, "range": 6.0, "speed": 30.0, "cd": 1.3, "splash": 0.0, "radius": 16.0, "base_dmg": 3, "armor": 0.5},
	# dive：足が速く、後ろの仲間（弓兵・魔導士・竜）めがけて走り込む。近くに守護者がいると止められてそちらと戦う。
	# 「弓兵ばかり」のように前に壁がない並びを崩すための敵（2026-12-14）
	"charger": {"letter": "突", "color": Color(1.0, 0.7, 0.2), "hp": 80.0, "atk": 13.0, "range": 6.0, "speed": 95.0, "cd": 0.7, "splash": 0.0, "radius": 10.0, "base_dmg": 1, "dive": true, "armor": 0.7},
	# ボス（8ウェーブ目）：大鬼。時間ごとに技を切り替える（子分を呼ぶ → 後衛へ突進 → 硬くなる → …）。
	# どれか1種類の仲間だけだと、どこかの技で崩される（子分には範囲攻撃、突進には守護者、硬いときは剣士）
	"boss": {"letter": "鬼", "color": Color(0.8, 0.15, 0.45), "hp": 1700.0, "atk": 30.0, "range": 8.0, "speed": 22.0, "cd": 1.2, "splash": 30.0, "radius": 28.0, "base_dmg": 10, "armor": 0.8},
	"shooter": {"letter": "射", "color": Color(1.0, 0.55, 0.75), "hp": 45.0, "atk": 9.0, "range": 150.0, "speed": 40.0, "cd": 1.2, "splash": 0.0, "radius": 10.0, "base_dmg": 1, "ranged": true},
	# ステージ2の敵：弩兵。射手より遠くから、重い矢をゆっくり撃つ。打たれ弱い
	"ballista": {"letter": "弩", "color": Color(0.85, 0.6, 1.0), "hp": 60.0, "atk": 14.0, "range": 170.0, "speed": 32.0, "cd": 2.4, "splash": 0.0, "radius": 11.0, "base_dmg": 1, "ranged": true},
	# ステージ2のボス：弓の将軍。後ろに陣取って撃つ。技は 弓兵隊を呼ぶ → 矢の雨（後衛を狙って速く撃つ）→ 盾の壁（重装と鬼を呼ぶ）
	"general": {"letter": "将", "color": Color(0.55, 0.25, 0.85), "hp": 650.0, "atk": 12.0, "range": 140.0, "speed": 20.0, "cd": 1.6, "splash": 30.0, "radius": 26.0, "base_dmg": 10, "armor": 1.0, "ranged": true},
}
# ボスの名前（画面上の HP バーに出す）
const BOSS_NAMES := {"boss": "大鬼", "general": "弓の将軍"}

# ステージ。ステージ1をどれかの難しさでクリアすると、ステージ2が選べる。
# waves は 2〜7ウェーブ目にくじ引きで出る敵の種類（同じものを複数書くと出やすい）、boss は8ウェーブ目のボス。
# fixed は出る位置を決めた波（ウェーブ番号 → 種類）。山場はくじ引きにせず、ここに書く。
# panic は、影の刺客がこの距離まで近づくと、遠くから撃つ敵が慌てて撃てなくなる（書いていないステージでは起きない）
const STAGES := {
	1: {"name": "鬼の野原", "waves": ["swarm", "tank", "shooter", "charge", "mixed"], "boss": "boss"},
	2: {"name": "射手の砦", "waves": ["shooter", "charge", "swarm"], "fixed": {4: "fort", 7: "fort"}, "panic": 110.0, "boss": "general"},
}

# 砦の守り：弩兵と射手の数（それぞれ）と、前に出る鬼の数
const FORT_BIG := 7
const FORT_GUNS := 4
const FORT_GUNS_BIG := 11
const FORT_SWARM := 8

const WAVE_TYPES := {
	"swarm": "群れの波（弱いのが大量に来る）",
	"tank": "重装の波（硬い。矢や魔法が効きにくい）",
	"shooter": "射手の波（遠くから撃ってくる）",
	"charge": "突撃の波（速い敵が後衛を狙う）",
	"boss": "ボス：大鬼（子分・突進・硬くなる）",
	"mixed": "混成の波（全部来る）",
	"fort": "砦の守り（射手と弩兵が遠くから撃つ）",
}
const BOSS_TEXT := {"boss": "ボス：大鬼（子分・突進・硬くなる）", "general": "ボス：弓の将軍（弓兵隊・矢の雨・盾の壁）"}

const DECK := ["guardian", "guardian", "guardian", "striker", "striker", "mage", "mage", "archer", "archer", "dragon"]
# ---- お店（試作・第1段階）：ウェーブの前にお店でカードを買い、描く時間の中で買った順に1枚ずつ描く。
# 1枚描くと仲間が1体。時間内に描けなかったカードは消える（買いすぎも買わなすぎも損）。余ったコインは持ち越し
# もらえるコイン（ウェーブごと）。前半は 2ずつ、4ウェーブ目からは 1ずつ増える。
# 序盤はコインが足りず「何を買うか」で迷い、中盤からは描く時間のほうが先に足りなくなって「余りを何に使うか」で迷う
const INCOME := [8, 10, 12, 14, 15, 16, 17, 18]
# お店のカード以外の品物（試作）。コインの使い道を増やし、「描ける分だけ全部買う」以外の選び方を作る
#   sand   ：このウェーブだけ描く時間 +1秒（1つのお店で 2回まで、2回目は 1コイン高い）
#   train  ：お店ごとに選ばれた1種類の仲間を、ずっと攻撃 +20%（1つのお店で 1回）
#   heal   ：仲間全員のHPを全回復（1つのお店で 1回）。陣地HPをなくしたので、陣地の修理の代わり
const GOODS := {
	"sand": {"name": "時の砂", "price": 2, "max": 2},
	"train": {"name": "鍛える", "price": 4, "max": 1},
	"heal": {"name": "癒やし", "price": 2, "max": 1},
}
const GOODS_ORDER := ["sand", "train", "heal"]
const TRAIN_STEP := 0.2
const SAND_STEP := 1.0
# ボスの技：順番・長さ（秒）・説明。技と技のあいだは BOSS_REST 秒休む
const BOSS_SKILLS := [
	{"id": "summon", "time": 0.6, "text": "大鬼が子分を呼んだ！"},
	{"id": "charge", "time": 3.0, "text": "大鬼が後衛へ突進！"},
	{"id": "harden", "time": 4.0, "text": "大鬼が硬くなった！（矢・魔法が効きにくい）"},
]
const GENERAL_SKILLS := [
	{"id": "archers", "time": 0.6, "text": "将軍が弓兵隊を呼んだ！"},
	{"id": "volley", "time": 3.0, "text": "矢の雨！（後衛が狙われる）"},
	{"id": "wall", "time": 0.6, "text": "将軍が盾の壁を呼んだ！"},
]
const GENERAL_ARCHERS := 2
# 盾の壁：重装1体と鬼4体。重装2体だと、矢が効きにくくて「弓で撃ち勝つ」が消えていた
const GENERAL_WALL := ["tank", "swarm", "swarm", "swarm", "swarm"]
const BOSS_REST := 3.0
const BOSS_SUMMON := 8
const INTEREST_MAX := 2
const REROLL_COST := 2  # 入れ替えの値段。同じお店で入れ替えるたびに +1
const CARD_PRICE := {"guardian": 2, "striker": 2, "mage": 2, "archer": 2, "dragon": 4, "spear": 2, "priest": 2, "assassin": 2, "golem": 4, "bomber": 2, "ice": 2}
const FINE_MULT := 1.3  # 上物の強さ
# お店そのものの当たり外れ（weight は出やすさ、n は棚の数、stock は1つの棚に何枚あるか）
const SHOPS := {
	"normal": {"name": "いつもの店", "desc": "", "weight": 55, "n": 5, "stock": 2, "price": 0},
	"bargain": {"name": "掘り出し市", "desc": "おっ！ 全部 1コイン安い", "weight": 14, "n": 5, "stock": 2, "price": -1},
	"master": {"name": "名匠の店", "desc": "おっ！ 上物（1.3倍）。少し高い", "weight": 10, "n": 4, "stock": 2, "price": 1, "fine": true},
	"dragon": {"name": "竜の巣", "desc": "おっ！ 竜が安く並んでいる", "weight": 8, "n": 5, "stock": 2, "price": 0, "dragons": 1},
	"poor": {"name": "品薄の店", "desc": "品が少なく、割高…", "weight": 13, "n": 3, "stock": 1, "price": 1},
}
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
var hand: Array = []
var coins: int = 0
var shop_type: String = ""
var shop_offer: Array = []  # {"id", "price", "fine", "stock", "sold"}
var queue: Array = []  # 買ったカード（描く順）。{"id", "fine", "price", "slot"}
var queue_i: int = 0  # 今描いているカードの番号
var rerolls: int = 0
var shop_interest: int = 0
var shop_income: int = 0
var goods_bought: Dictionary = {}  # このお店で買った品物の数
var heal_snapshot: Array = []  # 癒やしを買う前の仲間のHP（[仲間, HP]）
var train_role: String = ""  # このお店で鍛えられる仲間の種類
var train: Dictionary = {}  # 鍛えた回数（仲間の種類ごと、ずっと続く）
var shop_time_bonus: float = 0.0  # 時の砂で増えた、このウェーブの描く時間
var history: Array = []  # このお店で買った順（「1枚戻す」で戻すため）。{"type": "card"} か {"type": "goods", "id"}
var goods_buttons: Array = []
var card_times: Array = []  # 人が1枚描くのにかかった秒数（目安の表示に使う）
var last_lap_left: float = 0.0
var queue_label: Label
var reroll_button: Button
var undo_button: Button
var start_button: Button
var next_wave_type: String = ""
var stage: int = 1
var unlocked_stages: Array = [1]
var stage_buttons: Array = []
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
var fallen: Array = []  # このゲームで倒れた仲間（最後の儀式で戻すため）
var ritual_used: bool = false
var ritual_reason: String = ""  # "wipe"（全滅）/ "surrender"（あきらめた）
var ritual_outcome: String = ""
var ritual_return: String = ""  # 儀式が終わったら戻る画面（"battle"）
var carry_next: int = 0  # 次のゲームに引き継ぐコイン
var surrender_button: Button
var battle_start_allies: int = 0  # 今の戦闘が始まったときの仲間の数
var battle_t: float = 0.0  # 今の戦闘が始まってからの秒数
var rage_shown: bool = false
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
var sfx: Sfx
var unlocked: Array = []  # 解放済みのカード（最初から使えるものを含む）
var dragons_made: int = 0  # このゲームで呼んだ竜の数（解放の条件）
var formation: Array = []  # このゲームで使うカード（FORMATION_SIZE 種類）
var formation_buttons: Array[Button] = []
var formation_start: Button
var perfect_count: int = 0  # このゲームで「完璧！」を出した回数（解放の条件）
var sound_button: Button
const SETTINGS_PATH := "user://settings.cfg"


func _ready() -> void:
	rng.randomize()
	sfx = Sfx.new()
	add_child(sfx)
	_load_settings()
	_load_unlocks()
	_load_font()
	_build_ui()
	_show_title()


# 効果音を鳴らす（ボットの自動プレイでは鳴らさない）
func _sfx(id: String, pitch: float = 1.0) -> void:
	if sim_mode or sfx == null:
		return
	sfx.play(id, pitch)


func _load_settings() -> void:
	var cf := ConfigFile.new()
	if cf.load(SETTINGS_PATH) == OK:
		sfx.enabled = bool(cf.get_value("sound", "on", true))


func _on_sound_pressed() -> void:
	sfx.enabled = not sfx.enabled
	sound_button.text = "音：オン" if sfx.enabled else "音：オフ"
	var cf := ConfigFile.new()
	cf.set_value("sound", "on", sfx.enabled)
	cf.save(SETTINGS_PATH)
	_sfx("tap")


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
		b.position = Vector2(10.0 + float(i) * 127.0, 300.0)
		b.size = Vector2(116, 200)
		b.add_theme_font_size_override("font_size", 16)
		b.pressed.connect(_on_card_pressed.bind(i))
		b.pressed.connect(_sfx.bind("tap"))
		ui_root.add_child(b)
		card_buttons.append(b)

	# デッキに足す・抜くカードを選ぶボタン（5種類）
	for i in 5:
		var b := Button.new()
		b.position = Vector2(8.0 + float(i) * 76.0, 300.0)
		b.size = Vector2(70, 112)
		b.add_theme_font_size_override("font_size", 15)
		b.pressed.connect(_on_sub_pressed.bind(i))
		b.pressed.connect(_sfx.bind("tap"))
		b.visible = false
		ui_root.add_child(b)
		sub_buttons.append(b)

	# お店の操作
	# 前列の仲間（y 610、半径 最大 18 ほど）に重ならないよう、ボタンの下端は 584 まで
	for i in GOODS_ORDER.size():
		var gb: Button = _make_button("", Vector2(10.0 + float(i) * 127.0, 418), Vector2(116, 42), _shop_buy_goods.bind(GOODS_ORDER[i]))
		gb.add_theme_font_size_override("font_size", 13)
		goods_buttons.append(gb)
	queue_label = _make_label(Vector2(10, 462), Vector2(370, 64), 16, HORIZONTAL_ALIGNMENT_CENTER)
	reroll_button = _make_button("入れ替え", Vector2(10, 528), Vector2(116, 56), _shop_reroll)
	undo_button = _make_button("1枚戻す", Vector2(137, 528), Vector2(116, 56), _shop_undo)
	start_button = _make_button("描き始める", Vector2(264, 528), Vector2(116, 56), _shop_start)
	_set_shop_visible(false)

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

	# 戦闘中の「あきらめる」（前列の仲間 y 610 に重ならないよう、下端は 580 まで）
	surrender_button = _make_button("あきらめる", Vector2(270, 538), Vector2(110, 42), _on_surrender_pressed)
	surrender_button.add_theme_font_size_override("font_size", 13)
	surrender_button.visible = false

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
		b.pressed.connect(_sfx.bind("tap"))
		b.visible = false
		ui_root.add_child(b)
		diff_buttons.append(b)

	# 音のオン・オフ（タイトルだけに出す）
	sound_button = _make_button("音：オン" if sfx.enabled else "音：オフ", Vector2(140, 662), Vector2(110, 40), _on_sound_pressed)
	sound_button.visible = false

	# 編成画面：使えるカードの中から FORMATION_SIZE 種類を選ぶ（4列×2段）
	for i in ALL_CARDS.size():
		var fb := Button.new()
		fb.position = Vector2(8.0 + float(i % 4) * 95.0, 290.0 + float(i / 4) * 102.0)
		fb.size = Vector2(89, 98)
		fb.add_theme_font_size_override("font_size", 14)
		fb.pressed.connect(_on_formation_pressed.bind(i))
		fb.pressed.connect(_sfx.bind("tap"))
		fb.visible = false
		ui_root.add_child(fb)
		formation_buttons.append(fb)
	formation_start = _make_button("この編成で始める", Vector2(85, 604), Vector2(220, 48), _on_formation_start)
	formation_start.visible = false
	# ステージを選ぶ（編成画面の下）
	for st in STAGES:
		var sb := _make_button("", Vector2(8.0 + float(st - 1) * 190.0, 664), Vector2(184, 64), _on_stage_pressed.bind(int(st)))
		sb.add_theme_font_size_override("font_size", 14)
		sb.visible = false
		stage_buttons.append(sb)


func _make_button(text: String, pos: Vector2, sz: Vector2, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.position = pos
	b.size = sz
	b.add_theme_font_size_override("font_size", 16)
	b.pressed.connect(cb)
	b.pressed.connect(_sfx.bind("tap"))
	ui_root.add_child(b)
	return b


func _set_shop_visible(v: bool) -> void:
	for c in [queue_label, reroll_button, undo_button, start_button]:
		c.visible = v
	for c in goods_buttons:
		c.visible = v
	if not v:
		_set_sub_visible(false)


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
	if phase == "title" or phase == "formation":
		top_label.text = ""
		return
	top_label.text = "ウェーブ %d/%d　仲間 %d体（全滅で負け）" % [clampi(wave, 1, MAX_WAVE), MAX_WAVE, allies.size()]


# ---------------------------------------------------------------- 進行

func _show_title() -> void:
	phase = "title"
	_set_cards_visible(false)
	_set_sub_visible(false)
	_set_shop_visible(false)
	# 前のゲームの仲間・敵を消す（残っていると、難しさのボタンの後ろに丸が重なって見えていた）
	allies.clear()
	enemies.clear()
	effects.clear()
	retry_button.visible = false
	copy_button.visible = false
	timer_label.text = ""
	count_label.text = ""
	preview_label.text = "図形をなぞって仲間を呼び、\n8つのウェーブを守り切ろう"
	msg_label.text = "難しさを選んでね"
	for b in diff_buttons:
		b.visible = true
	sound_button.visible = true
	for b in formation_buttons:
		b.visible = false
	for b in stage_buttons:
		b.visible = false
	formation_start.visible = false
	surrender_button.visible = false


func _on_difficulty_pressed(key: String) -> void:
	difficulty = key
	sound_button.visible = false
	for b in diff_buttons:
		b.visible = false
	_show_formation()


# ---------------------------------------------------------------- 編成と解放

func _show_formation() -> void:
	phase = "formation"
	preview_label.text = "お店に並ぶのは、選んだ%d種類だけ\n解放した仲間は %.1f倍強い" % [FORMATION_SIZE, UNLOCK_MULT]
	_render_formation()
	formation_start.visible = true


func _render_formation() -> void:
	msg_label.text = "編成：%d種類を選ぶ（%d/%d）" % [FORMATION_SIZE, formation.size(), FORMATION_SIZE]
	for i in ALL_CARDS.size():
		var id: String = ALL_CARDS[i]
		var b: Button = formation_buttons[i]
		var c: Dictionary = CARDS[id]
		b.visible = true
		if unlocked.has(id):
			b.disabled = false
			b.text = "%s%s\n%s\n%s" % ["✔ " if formation.has(id) else "", c["name"], c["letter"], c["shape_name"]]
			b.modulate = Color(1, 1, 1) if formation.has(id) else Color(0.6, 0.6, 0.6)
		else:
			b.disabled = true
			b.text = "？？？\n%s" % String(UNLOCKS[id]["text"])
			b.modulate = Color(1, 1, 1)
	# 5種類そろっていないときは、押せない理由をボタンに書く（押しても反応しないので壊れて見えていた）
	var left: int = FORMATION_SIZE - formation.size()
	formation_start.disabled = left != 0
	for i in stage_buttons.size():
		var st: int = i + 1
		var sb: Button = stage_buttons[i]
		sb.visible = true
		if unlocked_stages.has(st):
			sb.disabled = false
			sb.text = "%sステージ%d\n%s" % ["✔ " if stage == st else "", st, STAGES[st]["name"]]
			sb.modulate = Color(1, 1, 1) if stage == st else Color(0.6, 0.6, 0.6)
		else:
			sb.disabled = true
			sb.text = "ステージ%d ？？？\nステージ%dをクリア" % [st, st - 1]
			sb.modulate = Color(1, 1, 1)
	formation_start.text = "この編成で始める" if left == 0 else "あと%d種類選んでね" % left


func _on_formation_pressed(i: int) -> void:
	if phase != "formation":
		return
	var id: String = ALL_CARDS[i]
	if not unlocked.has(id):
		return
	if formation.has(id):
		formation.erase(id)
	elif formation.size() < FORMATION_SIZE:
		formation.append(id)
	else:
		# 5種類そろっているときに別のカードを押したら、入れ替え方を教える
		_render_formation()
		msg_label.text = "5種類まで。先に外したい\nカードを押してね"
		_sfx("miss")
		return
	_render_formation()


func _on_stage_pressed(st: int) -> void:
	if phase != "formation" or not unlocked_stages.has(st):
		return
	stage = st
	_render_formation()


func _on_formation_start() -> void:
	if phase != "formation" or formation.size() != FORMATION_SIZE:
		return
	for b in formation_buttons:
		b.visible = false
	for b in stage_buttons:
		b.visible = false
	formation_start.visible = false
	_save_unlocks()
	_new_game()


# 編成から最初の品ぞろえを作る（守護者 3枚・竜 1枚・ほか 2枚）
func _formation_deck() -> Array:
	var out: Array = []
	for id in ALL_CARDS:
		if formation.has(id):
			for k in int(DECK_COUNT.get(id, 2)):
				out.append(id)
	return out


func _load_unlocks() -> void:
	unlocked = START_CARDS.duplicate()
	formation = START_CARDS.duplicate()
	unlocked_stages = [1]
	stage = 1
	var cf := ConfigFile.new()
	if cf.load(UNLOCK_PATH) != OK:
		return
	for st in cf.get_value("unlock", "stages", [1]):
		if STAGES.has(int(st)) and not unlocked_stages.has(int(st)):
			unlocked_stages.append(int(st))
	var cur: int = int(cf.get_value("unlock", "stage", 1))
	if unlocked_stages.has(cur):
		stage = cur
	for id in cf.get_value("unlock", "cards", []):
		if CARDS.has(id) and not unlocked.has(id):
			unlocked.append(id)
	var f: Array = cf.get_value("unlock", "formation", [])
	f = f.filter(func(id) -> bool: return unlocked.has(id))
	if f.size() == FORMATION_SIZE:
		formation = f


func _save_unlocks() -> void:
	if sim_mode:
		return
	var cf := ConfigFile.new()
	cf.set_value("unlock", "cards", unlocked)
	cf.set_value("unlock", "formation", formation)
	cf.set_value("unlock", "stages", unlocked_stages)
	cf.set_value("unlock", "stage", stage)
	cf.save(UNLOCK_PATH)


# ゲームの終わりに、解放の条件を満たしたカードを調べる。新しく解放したものを返す
func _check_unlocks(win: bool) -> Array:
	var got: Array = []
	for id in UNLOCKS:
		if unlocked.has(id):
			continue
		var ok: bool = false
		match String(UNLOCKS[id]["check"]):
			"clear":
				ok = win
			"survive30":
				ok = win and allies.size() >= 30
			"perfect20":
				ok = perfect_count >= 20
			"hard5":
				ok = difficulty == "hard" and (win or wave >= 5)
			"ritual_win":
				ok = ritual_outcome == "full" or ritual_outcome == "revive"
			"dragon6":
				ok = dragons_made >= 6
		if ok:
			unlocked.append(id)
			got.append(id)
	if not got.is_empty():
		_save_unlocks()
	return got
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
	discard.clear()
	deck = _formation_deck()
	Rewards.formation = formation.duplicate()
	perfect_count = 0
	dragons_made = 0
	coins = 0
	fallen.clear()
	ritual_used = false
	ritual_reason = ""
	ritual_outcome = ""
	surrender_button.visible = false
	var carried: int = _take_carry()
	coins += carried
	train = {}
	shop_time_bonus = 0.0
	queue.clear()
	shop_offer.clear()
	card_times.clear()
	draw_pile = deck.duplicate()
	draw_pile.shuffle()
	mods = {}
	reward_offer.clear()
	_set_sub_visible(false)
	_update_reward_label()
	retry_button.visible = false
	copy_button.visible = false
	msg_label.text = ""
	var meta: Dictionary = {"source": "sim" if sim_mode else "human", "time": Time.get_datetime_string_from_system(true), "difficulty": difficulty, "formation": formation.duplicate(), "stage": stage}
	meta.merge(sim_meta, true)
	telemetry.start_game(meta)
	if carried > 0:
		telemetry.carry_in(carried)
	_next_wave()


func _next_wave() -> void:
	wave += 1
	if wave > MAX_WAVE:
		wave = MAX_WAVE
		_game_over(true)
		return
	if wave == MAX_WAVE:
		next_wave_type = "boss"
	elif wave == 1:
		# 最初は仲間が2〜3体しかいない。全滅で負けなので、いちばんやさしい群れの波から始める
		next_wave_type = "swarm"
	elif (STAGES[stage].get("fixed", {}) as Dictionary).has(wave):
		next_wave_type = String(STAGES[stage]["fixed"][wave])
	else:
		var keys: Array = STAGES[stage]["waves"]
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
	_render_rewards()


func _render_rewards() -> void:
	for i in 3:
		var b: Button = card_buttons[i]
		if i >= reward_offer.size():
			b.visible = false
			continue
		var r: Dictionary = Rewards.LIST[reward_offer[i]]
		b.visible = true
		b.text = "%s\n［%s］\n\n%s" % [r["name"], Rewards.RARITY_NAME[r["rarity"]], r["desc"]]
		b.add_theme_color_override("font_color", _rarity_color(String(r["rarity"])))
	preview_label.text = "次の敵：" + _wave_text(next_wave_type)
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
	_sfx("reward")
	match id:
		"spring":
			for u in allies:
				u["hp"] = u["max_hp"]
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
	msg_label.text = "品ぞろえに増やすカードを選ぶ\n（お店に並びやすくなる）" if id == "recruit" else "品ぞろえから減らすカードを選ぶ\n（お店に並びにくくなる）"
	for i in 5:
		var b: Button = sub_buttons[i]
		if i >= sub_options.size():
			b.visible = false
			continue
		var c: Dictionary = CARDS[sub_options[i]]
		b.visible = true
		b.disabled = false  # お店で売り切れ・コイン不足で押せなくなった状態が残らないように
		b.text = "%s\n%s\n今%d枚" % [c["name"], c["letter"], deck.count(sub_options[i])]
		b.add_theme_color_override("font_color", c["color"])


func _on_sub_pressed(i: int) -> void:
	if phase == "shop":
		_shop_buy(i)
		return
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
			hand.erase(c)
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
	for c in ALL_CARDS:
		if deck.count(c) > 0:
			counts.append("%s%d" % [CARDS[c]["letter"], deck.count(c)])
	reward_label.text = "報酬：" + ("、".join(names) if not names.is_empty() else "なし") + "\n品ぞろえ（お店に並ぶ割合）：" + " ".join(counts)


func _deal() -> void:
	# 試作：手札3枚の代わりにお店を開く
	phase = "shop"
	# 利子：持っているコイン 5枚ごとに +1（最大 +3）。買いすぎてコインを無駄にすると、次のウェーブの収入も減る
	shop_interest = mini(INTEREST_MAX, coins / 5)
	shop_income = _income()
	coins += shop_income + shop_interest
	rerolls = 0
	queue.clear()
	history.clear()
	goods_bought = {}
	shop_time_bonus = 0.0
	var roles: Array = formation
	train_role = roles[rng.randi_range(0, roles.size() - 1)]
	var total: int = 0
	for k in SHOPS:
		total += _shop_weight(k)
	var r: int = rng.randi_range(1, total)
	for k in SHOPS:
		r -= _shop_weight(k)
		if r <= 0:
			shop_type = k
			break
	_stock_shop()
	var ids: Array = []
	for o in shop_offer:
		ids.append(o["id"])
	telemetry.wave_dealt(wave, next_wave_type, ids)
	telemetry.shop_opened(shop_type, coins)
	preview_label.text = "次の敵：" + _wave_text(next_wave_type)
	_set_cards_visible(false)  # 報酬の3択のボタンを消す（消し忘れると、お店の品物に重なって見えていた）
	_set_shop_visible(true)
	_render_shop()


# 竜を編成に入れていなければ、竜の巣は出ない
func _shop_weight(k: String) -> int:
	if k == "dragon" and not formation.has("dragon"):
		return 0
	return int(SHOPS[k]["weight"])


func _stock_shop() -> void:
	var sh: Dictionary = SHOPS[shop_type]
	shop_offer.clear()
	for k in int(sh.get("dragons", 0)):
		shop_offer.append({"id": "dragon", "price": 3, "fine": false, "stock": int(sh["stock"]), "sold": false})
	while shop_offer.size() < int(sh["n"]):
		var id: String = deck[rng.randi_range(0, deck.size() - 1)]
		if id == "dragon" and int(sh.get("dragons", 0)) > 0:
			continue  # 竜の巣では、安い竜の棚と別に定価の竜を並べない（まぎらわしいため）
		shop_offer.append({"id": id, "price": maxi(1, int(CARD_PRICE[id]) + int(sh["price"])), "fine": bool(sh.get("fine", false)), "stock": int(sh["stock"]), "sold": false})


# 今の描く時間（時の砂を含む）
func _draw_seconds() -> float:
	return float(DIFFICULTIES[difficulty]["draw_time"]) + 1.5 * float(mods.get("sand", 0)) + shop_time_bonus


func _render_shop() -> void:
	var sh: Dictionary = SHOPS[shop_type]
	msg_label.text = "%s\n%s" % [sh["name"], sh["desc"]] if String(sh["desc"]) != "" else String(sh["name"])
	msg_label.text += "\n（収入 +%d" % shop_income + ("・利子 +%d）" % shop_interest if shop_interest > 0 else "）")
	for i in sub_buttons.size():
		var b: Button = sub_buttons[i]
		if i >= shop_offer.size():
			b.visible = false
			continue
		var o: Dictionary = shop_offer[i]
		var c: Dictionary = CARDS[o["id"]]
		b.visible = true
		if bool(o["sold"]):
			b.text = "%s\n%s\n買った" % [c["name"], c["letter"]]
			b.disabled = true
		else:
			b.text = "%s\n%s\n%s%dコイン\n残り%d" % [c["name"], c["letter"], "上物\n" if bool(o["fine"]) else "", int(o["price"]), int(o["stock"])]
			b.disabled = int(o["price"]) > coins
		b.add_theme_color_override("font_color", c["color"])
	var letters: Array = []
	for q in queue:
		letters.append(String(CARDS[q["id"]]["letter"]) + ("+" if bool(q["fine"]) else ""))
	var line1: String = "描く順：" + ("→".join(letters) if not letters.is_empty() else "まだ買っていない") + "（%d枚）" % queue.size()
	var line2: String = "所持 %dコイン　描く時間 %.1f秒" % [coins, _draw_seconds()]
	if card_times.size() >= 3:
		var avg: float = 0.0
		for t in card_times:
			avg += float(t)
		avg /= float(card_times.size())
		line2 += "　あなたのペースなら 約%d枚" % int((_draw_seconds() - 0.3) / avg)
	queue_label.text = line1 + "\n" + line2
	var cost: int = REROLL_COST + rerolls
	reroll_button.text = "入れ替え\n%dコイン" % cost
	reroll_button.disabled = coins < cost
	undo_button.disabled = history.is_empty()
	for i in GOODS_ORDER.size():
		var gid: String = GOODS_ORDER[i]
		var gb: Button = goods_buttons[i]
		var label: String = String(GOODS[gid]["name"])
		match gid:
			"sand":
				label += " +1秒"
			"train":
				label = "%sを鍛える" % String(CARDS[train_role]["name"])
			"heal":
				label += " 全回復"
		var left: int = int(GOODS[gid]["max"]) - int(goods_bought.get(gid, 0))
		gb.text = label + "\n" + ("%dコイン" % _goods_price(gid) if left > 0 else "買った")
		gb.disabled = not _goods_can_buy(gid)


func _shop_buy(i: int) -> void:
	if phase != "shop" or i >= shop_offer.size():
		return
	var o: Dictionary = shop_offer[i]
	if bool(o["sold"]) or int(o["price"]) > coins:
		return
	coins -= int(o["price"])
	_sfx("coin")
	o["stock"] = int(o["stock"]) - 1
	o["sold"] = int(o["stock"]) <= 0
	queue.append({"id": o["id"], "fine": o["fine"], "price": o["price"], "slot": i})
	history.append({"type": "card"})
	_render_shop()


func _income() -> int:
	return int(INCOME[clampi(wave - 1, 0, INCOME.size() - 1)])


func _goods_price(id: String) -> int:
	return int(GOODS[id]["price"]) + int(goods_bought.get(id, 0))


# 仲間全員の減ったHPの合計
func _hurt_total() -> float:
	var t: float = 0.0
	for u in allies:
		t += float(u["max_hp"]) - float(u["hp"])
	return t


func _goods_can_buy(id: String) -> bool:
	if int(goods_bought.get(id, 0)) >= int(GOODS[id]["max"]):
		return false
	if id == "heal" and _hurt_total() <= 0.0 and int(goods_bought.get("heal", 0)) == 0:
		return false
	return coins >= _goods_price(id)


func _shop_buy_goods(id: String) -> void:
	if phase != "shop" or not _goods_can_buy(id):
		return
	var price: int = _goods_price(id)
	coins -= price
	_sfx("coin")
	goods_bought[id] = int(goods_bought.get(id, 0)) + 1
	history.append({"type": "goods", "id": id, "price": price})
	_apply_goods(id, 1)
	telemetry.goods_bought(id)
	_render_shop()


func _apply_goods(id: String, sign: int) -> void:
	match id:
		"sand":
			shop_time_bonus += SAND_STEP * float(sign)
		"train":
			train[train_role] = int(train.get(train_role, 0)) + sign
		"heal":
			# 1枚戻すで元に戻せるよう、回復する前のHPを覚えておく
			if sign > 0:
				heal_snapshot.clear()
				for u in allies:
					heal_snapshot.append([u, float(u["hp"])])
					u["hp"] = u["max_hp"]
			else:
				for pair in heal_snapshot:
					pair[0]["hp"] = pair[1]
				heal_snapshot.clear()


func _shop_undo() -> void:
	if phase != "shop" or history.is_empty():
		return
	var h: Dictionary = history.pop_back()
	if String(h["type"]) == "goods":
		var gid: String = h["id"]
		coins += int(h["price"])
		goods_bought[gid] = int(goods_bought.get(gid, 0)) - 1
		_apply_goods(gid, -1)
		telemetry.goods_bought(gid, -1)
		_render_shop()
		return
	var q: Dictionary = queue.pop_back()
	coins += int(q["price"])
	var slot: int = int(q["slot"])
	if slot >= 0 and slot < shop_offer.size() and shop_offer[slot]["id"] == q["id"]:
		shop_offer[slot]["stock"] = int(shop_offer[slot]["stock"]) + 1
		shop_offer[slot]["sold"] = false
	_render_shop()


func _shop_reroll() -> void:
	var cost: int = REROLL_COST + rerolls
	if phase != "shop" or coins < cost:
		return
	coins -= cost
	rerolls += 1
	for q in queue:
		q["slot"] = -1  # 入れ替えた後は、戻しても棚には戻らない（コインは戻る）
	_stock_shop()
	_render_shop()


func _shop_start() -> void:
	if phase != "shop":
		return
	_set_shop_visible(false)
	var ids: Array = []
	var cnt: Dictionary = {}
	for q in queue:
		ids.append(q["id"])
		cnt[q["id"]] = int(cnt.get(q["id"], 0)) + 1
	var top: String = ""
	for id in cnt:
		if top == "" or int(cnt[id]) > int(cnt[top]):
			top = id
	telemetry.shop_done(ids, coins, rerolls)
	telemetry.card_chosen(top)
	queue_i = 0
	if queue.is_empty():
		phase = "result"
		phase_wait = 1.2
		msg_label.text = "何も買わなかった…"
		return
	chosen = queue[0]["id"]
	_start_draw()


func _set_guide(id: String) -> void:
	var poly: PackedVector2Array = Shapes.polyline(CARDS[id]["shape"])
	guide_poly_px = PackedVector2Array()
	for p in poly:
		guide_poly_px.append(DRAW_CENTER + p * DRAW_RADIUS)
	guide_pts = Shapes.sample(guide_poly_px, 8.0)


func _update_draw_label() -> void:
	var c: Dictionary = CARDS[chosen]
	var nxt: String = ""
	if queue_i + 1 < queue.size():
		nxt = "　次：" + String(CARDS[queue[queue_i + 1]["id"]]["name"])
	preview_label.text = "%s（%d/%d枚目）%s\n%sをなぞれ" % [c["name"], queue_i + 1, queue.size(), nxt, c["shape_name"]]


func _on_card_pressed(i: int) -> void:
	if phase == "reward":
		if i < reward_offer.size():
			_pick_reward(i)
		return
	if phase != "deal":
		return
	chosen = hand[i]
	telemetry.card_chosen(chosen)
	_start_draw()


func _start_draw() -> void:
	phase = "draw"
	_set_cards_visible(false)
	msg_label.text = ""
	_set_guide(chosen)
	_update_draw_label()
	trace = PackedVector2Array()
	tracing = false
	lap_q.clear()
	pending.clear()
	draw_total = _draw_seconds()
	draw_time_left = draw_total
	last_lap_left = draw_total
	count_label.text = "召喚 0"


func _unhandled_input(event: InputEvent) -> void:
	if phase != "draw" and phase != "ritual":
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
	if phase == "ritual":
		var rr: Dictionary = Shapes.score(t, guide_pts, TOL)
		if float(rr["coverage"]) < MIN_COVERAGE:
			_popup("描き切れていない…（%d%%）" % int(float(rr["coverage"]) * 100.0), Color(0.7, 0.7, 0.7))
			_sfx("miss")
			return
		_ritual_drawn(float(rr["quality"]))
		return
	if phase != "draw" or queue_i >= queue.size():
		return
	var r: Dictionary = Shapes.score(t, guide_pts, TOL)
	var cov: float = r["coverage"]
	if cov < MIN_COVERAGE:
		telemetry.lap_missed(cov)
		_popup("描き切れていない…（%d%%）" % int(cov * 100.0), Color(0.7, 0.7, 0.7))
		_sfx("miss")
		return
	var q: float = r["quality"]
	lap_q.append(q)
	var fine: float = FINE_MULT if bool(queue[queue_i]["fine"]) else 1.0
	if not sim_mode:
		card_times.append(last_lap_left - draw_time_left)
		if card_times.size() > 12:
			card_times.pop_front()
	last_lap_left = draw_time_left
	var perfect: bool = q >= PERFECT_Q
	if perfect:
		perfect_count += 1
	var gold: bool = perfect and rng.randf() < GOLD_CHANCE
	var made: Array = []
	# 二刀の陣：「完璧！」で描けたときだけ剣士が2体（どちらも 70% の強さ）。前は毎回2体で、仲間が増えすぎた
	if chosen == "striker" and perfect and int(mods.get("twin", 0)) > 0:
		made.append(_make_ally(chosen, q, gold, 0.7 * fine))
		made.append(_make_ally(chosen, q, false, 0.7 * fine))
	else:
		made.append(_make_ally(chosen, q, gold, fine))
	if perfect and int(mods.get("blessing", 0)) > 0:
		made.append(_make_ally(chosen, q, false, fine))
	pending.append_array(made)
	telemetry.lap(q, cov, float(r["precision"]), gold, made.size())
	var u: Dictionary = made[0]
	var head: String = ""
	var col := Color(0.85, 0.95, 1.0)
	if gold:
		_sfx("gold")
	elif perfect:
		_sfx("perfect")
	elif q < FAIL_Q:
		_sfx("miss")
	else:
		_sfx("lap", 0.8 + 0.4 * q)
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
	queue_i += 1
	if queue_i >= queue.size():
		_end_draw()
	else:
		chosen = queue[queue_i]["id"]
		_set_guide(chosen)
		_update_draw_label()


func _end_draw() -> void:
	if phase != "draw":
		return
	phase = "result"
	phase_wait = 1.6
	tracing = false
	trace = PackedVector2Array()
	timer_label.text = ""
	var n: int = pending.size()
	var wasted: int = queue.size() - queue_i
	telemetry.draw_done(queue_i, wasted, maxf(draw_time_left, 0.0))
	if n == 0:
		msg_label.text = "召喚できなかった…"
	else:
		var sum: float = 0.0
		for q in lap_q:
			sum += float(q)
		var tail: String = ""
		if wasted > 0:
			tail = "\n%d枚 描けなかった…" % wasted
		elif draw_time_left > 0.5:
			tail = "\n全部描けた！（%.1f秒あまり）" % draw_time_left
		msg_label.text = "%d体 召喚！ 正確さ %d%%%s" % [n, int(sum / float(lap_q.size()) * 100.0), tail]
	allies.append_array(pending)
	pending.clear()
	_arrange_homes()


func _start_battle() -> void:
	phase = "battle"
	_sfx("boss" if next_wave_type == "boss" else "battle")
	surrender_button.visible = true
	surrender_button.text = "あきらめる" if ritual_used else "あきらめる\n（最後の儀式）"
	msg_label.text = ""
	count_label.text = ""
	preview_label.text = "ウェーブ %d：%s" % [wave, _wave_text(next_wave_type)]
	spawn_queue = _build_wave(next_wave_type, wave)
	spawn_timer = 0.5
	telemetry.reset_streaks()
	battle_start_allies = allies.size()
	battle_t = 0.0
	rage_shown = false
	telemetry.battle_started(allies.size())


func _wave_text(kind: String) -> String:
	if kind == "boss":
		return String(BOSS_TEXT[STAGES[stage]["boss"]])
	return String(WAVE_TYPES[kind])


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
		"boss":
			# ボスは順番を混ぜない：子分が先に来て、そのあとボス、後ろから射手
			for i in 4:
				q.append("swarm")
			q.append(String(STAGES[stage]["boss"]))
			for i in 3:
				q.append("shooter")
			return q
		"fort":
			# 山場。2回目（FORT_BIG ウェーブ目から）は、弩兵と射手がぐっと増える
			var guns: int = FORT_GUNS_BIG if n >= FORT_BIG else FORT_GUNS
			for i in guns:
				q.append("ballista")
			for i in guns:
				q.append("shooter")
			for i in FORT_SWARM:
				q.append("swarm")
		"charge":
			for i in 3 + n:
				q.append("charger")
			for i in 3:
				q.append("swarm")
		_:
			for i in 6 + n * 2:
				q.append("swarm")
			for i in 1 + int(n / 3):
				q.append("charger")
			for i in 1 + int(n / 2):
				q.append("tank")
			for i in 2 + int(n / 2):
				q.append("shooter")
	q.shuffle()
	return q


func _wave_cleared() -> void:
	_sfx("clear")
	for u in allies:
		var mx: float = u["max_hp"]
		var hp: float = u["hp"]
		u["hp"] = minf(mx, hp + (mx - hp) * 0.5)
	_arrange_homes()
	telemetry.wave_finished(true, allies.size())
	surrender_button.visible = false
	phase = "cleared"
	phase_wait = 1.4
	msg_label.text = "ウェーブ %d 突破！" % wave


func _game_over(win: bool) -> void:
	phase = "end"
	_sfx("win" if win else "lose")
	surrender_button.visible = false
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
		msg_label.text = "%s 突破！\n仲間 %d体が生き残った" % [String(STAGES[stage]["name"]), allies.size()]
	else:
		var head: String = "仲間が全滅した…"
		if ritual_reason == "wipe":
			head = "仲間が全滅した…"
		elif ritual_reason == "surrender":
			head = "あきらめた…"
		msg_label.text = "%s\nウェーブ %d で敗北" % [head, wave]
		if ritual_outcome == "carry":
			msg_label.text += "\n次は +%dコインで始まる" % CARRY_COINS
	var got: Array = [] if sim_mode else _check_unlocks(win)
	var new_stage: bool = false
	if win and not sim_mode and STAGES.has(stage + 1) and not unlocked_stages.has(stage + 1):
		unlocked_stages.append(stage + 1)
		_save_unlocks()
		new_stage = true
	if not got.is_empty():
		var names: Array = []
		for id in got:
			names.append(String(CARDS[id]["name"]))
		preview_label.text = "新しい仲間が使えるようになった！\n" + "・".join(names)
		_sfx("jackpot")
	if new_stage:
		preview_label.text = (preview_label.text + "\n" if preview_label.text != "" else "") + "ステージ%d「%s」に行けるようになった！" % [stage + 1, STAGES[stage + 1]["name"]]
		_sfx("jackpot")
	retry_button.visible = true
	copy_button.visible = not sim_mode


func _on_copy_pressed() -> void:
	# 仲間が多いと記録が長くなり、チャットに貼ると途中で切れるので、詰めた形で写す（tools/report.py が元に戻す）
	DisplayServer.clipboard_set(JSON.stringify(Telemetry.compact(last_record)))
	copy_button.text = "コピーした"
	get_tree().create_timer(1.5).timeout.connect(func() -> void: copy_button.text = "記録をコピー")


# ---------------------------------------------------------------- 最後の儀式

func _on_surrender_pressed() -> void:
	if phase != "battle":
		return
	_lose_or_ritual("surrender")


func _lose_or_ritual(reason: String) -> void:
	ritual_reason = reason
	surrender_button.visible = false
	if ritual_used:
		_game_over(false)
		return
	ritual_used = true
	_sfx("ritual")
	ritual_return = "battle"
	phase = "ritual"
	tracing = false
	trace = PackedVector2Array()
	_set_guide(RITUAL_SHAPE)
	draw_time_left = RITUAL_TIME
	msg_label.text = ("仲間が全滅した…" if reason == "wipe" else "あきらめる…？") + "\n最後の儀式"
	preview_label.text = "星の魔法陣を1回だけなぞれ\nうまく描けるほど当たりやすい"
	count_label.text = ""


# 描いた正確さで当たりやすさを決めて、結果を引く
func _ritual_drawn(q: float) -> void:
	if phase != "ritual":
		return
	tracing = false
	trace = PackedVector2Array()
	timer_label.text = ""
	var t: float = clampf((q - 0.5) / 0.5, 0.0, 1.0)
	var total: float = 0.0
	var w: Dictionary = {}
	for k in RITUAL_LOW:
		w[k] = lerpf(float(RITUAL_LOW[k]), float(RITUAL_HIGH[k]), t)
		total += float(w[k])
	var r: float = rng.randf() * total
	ritual_outcome = "miss"
	for k in w:
		r -= float(w[k])
		if r <= 0.0:
			ritual_outcome = k
			break
	var revived: int = 0
	if RITUAL_REVIVE.has(ritual_outcome):
		revived = _revive(float(RITUAL_REVIVE[ritual_outcome]))
	elif ritual_outcome == "carry":
		_save_carry(CARRY_COINS)
	telemetry.ritual(ritual_reason, q, ritual_outcome, revived)
	match ritual_outcome:
		"full", "revive":
			_sfx("jackpot")
		"carry":
			_sfx("coin")
		_:
			_sfx("miss")
	var line: String = "正確さ %d%%\n%s" % [int(q * 100.0), RITUAL_NAMES[ritual_outcome]]
	if revived > 0:
		line += "\n仲間 %d体が戻ってきた！" % revived
	msg_label.text = line
	preview_label.text = ""
	phase = "ritual_result"
	phase_wait = 2.2


# 倒れた仲間のうち ratio の割合を戻す（強い順ではなく、ばらばらに選ぶ）
func _revive(ratio: float) -> int:
	var n: int = int(round(fallen.size() * ratio))
	fallen.shuffle()
	for i in n:
		var u: Dictionary = fallen.pop_back()
		u["hp"] = float(u["max_hp"])
		u["cd"] = 0.0
		u["pos"] = Vector2(rng.randf_range(150.0, 240.0), BASE_Y - 20.0)
		allies.append(u)
	_arrange_homes()
	return n


func _ritual_finish() -> void:
	if ritual_outcome in ["full", "revive"] and not allies.is_empty():
		ritual_reason = ""
		msg_label.text = ""
		preview_label.text = "ウェーブ %d：%s" % [wave, _wave_text(next_wave_type)]
		phase = "battle"
		surrender_button.visible = true
		surrender_button.text = "あきらめる"
		return
	_game_over(false)


# 引き継ぎ：次のゲームの最初のコイン。ボットの自動プレイでは使わない（ゲームどうしが混ざるため）
func _save_carry(n: int) -> void:
	if sim_mode:
		return
	var cf := ConfigFile.new()
	cf.set_value("carry", "coins", n)
	cf.save(CARRY_PATH)


func _take_carry() -> int:
	if sim_mode:
		return 0
	var cf := ConfigFile.new()
	if cf.load(CARRY_PATH) != OK:
		return 0
	var n: int = int(cf.get_value("carry", "coins", 0))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(CARRY_PATH))
	return n


# ---------------------------------------------------------------- ユニット

# factor：二刀の陣などで1体あたりの強さを下げるときの倍率
func _make_ally(role: String, q: float, gold: bool = false, factor: float = 1.0) -> Dictionary:
	var c: Dictionary = CARDS[role]
	if role == "dragon":
		dragons_made += 1
	# 正確さ 0% → 0.35倍、100% → 1.3倍
	var m: float = 0.35 + 0.95 * q
	# 竜は星（一番描きにくい形）なので、きれいに描くほど大きく伸びる。完璧ならさらに強い
	if role == "dragon":
		m = DRAGON_M0 + DRAGON_SLOPE * q
		if q >= PERFECT_Q:
			m *= DRAGON_PERFECT
	# 解放した仲間は少し強い（解放して強くなっていく楽しさ）
	if not START_CARDS.has(role):
		m *= UNLOCK_MULT
	m *= factor * (GOLD_MULT if gold else 1.0)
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
				r["atk"] = PACT_DRAGON_MULT
				r["hp"] = PACT_DRAGON_MULT
	# 竜の血の契約の代償：竜以外の攻撃 -10%（前は陣地HP -6）
	if role != "dragon" and int(mods.get("pact", 0)) > 0:
		r["atk"] = float(r.get("atk", 1.0)) * PACT_OTHER_ATK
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
	var role: String = u["role"]
	var f: float = 1.0 + TRAIN_STEP * float(train.get(role, 0))
	if int(mods.get("aura", 0)) > 0 and (role == "archer" or role == "mage") and guardian_alive:
		f *= 1.4
	if int(mods.get("formation", 0)) > 0 and String(u["row"]) == "back":
		f *= 1.1
	return f


func _make_enemy(kind: String) -> Dictionary:
	var e: Dictionary = ENEMIES[kind]
	var mult: float = 1.0 + float(DIFFICULTIES[difficulty]["growth"]) * float(wave - 1)
	var hp: float = float(e["hp"]) * mult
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
		"ritual":
			draw_time_left -= delta
			timer_label.text = "残り %.1f 秒" % maxf(draw_time_left, 0.0)
			if draw_time_left <= 0.0:
				if tracing:
					_finish_lap(trace)
				if phase == "ritual":
					_ritual_drawn(0.0)
		"ritual_result":
			phase_wait -= delta
			if phase_wait <= 0.0:
				_ritual_finish()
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
	_publish_web_state(delta)
	_update_effects(delta)
	_update_top()
	if not sim_mode:
		queue_redraw()


# Web 版のときだけ、今の状態をブラウザの window.__game に書き出す（tests/browser のテストが読む）
var _web_timer: float = 0.0
func _publish_web_state(delta: float) -> void:
	if not OS.has_feature("web"):
		return
	_web_timer -= delta
	if _web_timer > 0.0:
		return
	_web_timer = 0.2
	var g: Array = []
	if phase == "draw" or phase == "ritual":
		for p in guide_pts:
			g.append([roundf(p.x), roundf(p.y)])
	var st: Dictionary = {"phase": phase, "wave": wave, "allies": allies.size(), "summoned": pending.size(), "base_hp": base_hp, "guide": g}
	JavaScriptBridge.eval("window.__game = " + JSON.stringify(st) + ";", true)


func step_battle(delta: float) -> void:
	battle_t += delta
	if battle_t > RAGE_AFTER and not rage_shown:
		rage_shown = true
		msg_label.text = "敵が怒り出した！"
	spawn_timer -= delta
	if spawn_timer <= 0.0 and not spawn_queue.is_empty():
		var kind: String = spawn_queue.pop_front()
		enemies.append(_make_enemy(kind))
		spawn_timer = 0.45
	var spawned: Array = []
	for e in enemies:
		if BOSS_NAMES.has(String(e["role"])) and float(e["hp"]) > 0.0:
			spawned.append_array(_boss_tick(e, delta))
	enemies.append_array(spawned)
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
	# 陣地HPはない。下の線まで来た敵は止まって、仲間を追いかける（_pick_target）
	for u in allies:
		if float(u["hp"]) <= 0.0:
			fallen.append(u)
			if String(u["role"]) == "bomber":
				_explode(u)
	allies = allies.filter(func(u: Dictionary) -> bool: return float(u["hp"]) > 0.0)
	enemies = enemies.filter(func(u: Dictionary) -> bool: return float(u["hp"]) > 0.0)
	if spawn_queue.is_empty() and enemies.is_empty():
		_wave_cleared()
		return
	# 全員やられたら、その場で負け（最後の儀式がまだなら、儀式へ）
	if allies.is_empty():
		_lose_or_ritual("wipe")


# 戻り値はこの瞬間の様子："move"（動いた）/ "attack"（攻撃した）/ "wait"（射程内で次の攻撃待ち）/ "idle"（狙う相手がいない）
func _update_unit(u: Dictionary, foes: Array, delta: float, is_ally: bool) -> String:
	if float(u["hp"]) <= 0.0:
		return "dead"
	# 氷の魔女に当てられた敵は、しばらく足も攻撃も遅い
	var slow: float = 1.0
	if float(u.get("slow_t", 0.0)) > 0.0:
		u["slow_t"] = float(u["slow_t"]) - delta
		slow = ICE_SLOW
	u["cd"] = float(u["cd"]) - delta * slow
	u["flash"] = maxf(float(u["flash"]) - delta, 0.0)
	var pos: Vector2 = u["pos"]
	var speed: float = float(u["speed"]) * slow
	# 僧侶は攻撃しない。射程の中で一番傷ついた仲間を回復する
	if is_ally and String(u["role"]) == "priest":
		return _priest(u, delta)
	var target: Dictionary = _pick_target(u, foes, is_ally)
	if target.is_empty():
		var dest: Vector2 = u["home"] if is_ally else Vector2(pos.x, ENEMY_STOP_Y)
		u["pos"] = pos.move_toward(dest, speed * delta)
		return "idle"
	var tpos: Vector2 = target["pos"]
	var reach: float = float(u["range"]) + float(u["radius"]) + float(target["radius"])
	if pos.distance_to(tpos) > reach:
		u["pos"] = pos.move_toward(tpos, speed * delta)
		return "move"
	elif not is_ally and _panicked(u):
		return "wait"
	elif float(u["cd"]) <= 0.0:
		u["cd"] = u["cd_max"]
		if String(u["role"]) == "assassin":
			u["seen_until"] = battle_t + ASSASSIN_SEEN
		_attack(u, target, foes)
		return "attack"
	return "wait"


# 僧侶：持ち場に立ったまま、射程の中で一番HPの減っている仲間を回復する
func _priest(u: Dictionary, delta: float) -> String:
	u["pos"] = (u["pos"] as Vector2).move_toward(u["home"], float(u["speed"]) * delta)
	var best: Dictionary = {}
	var best_lost: float = 0.0
	for a in allies:
		if a == u or float(a["hp"]) <= 0.0:
			continue
		var lost: float = float(a["max_hp"]) - float(a["hp"])
		if lost > best_lost and (a["pos"] as Vector2).distance_to(u["pos"]) <= float(u["range"]):
			best_lost = lost
			best = a
	if best.is_empty():
		return "idle"
	if float(u["cd"]) > 0.0:
		return "wait"
	u["cd"] = u["cd_max"]
	var amount: float = minf(best_lost, float(u["atk"]) * _dyn_atk(u))
	best["hp"] = float(best["hp"]) + amount
	effects.append({"type": "shot", "from": u["pos"], "to": best["pos"], "ttl": 0.2, "max": 0.2, "color": Color(0.5, 1.0, 0.6)})
	telemetry.heal(u, amount)
	return "attack"


func _pick_target(u: Dictionary, foes: Array, is_ally: bool) -> Dictionary:
	var pos: Vector2 = u["pos"]
	# 影の刺客：射手がいれば、どこにいても一番近い射手を狙う
	if is_ally and String(u["role"]) == "assassin":
		var sb: Dictionary = {}
		var sd: float = INF
		for f in foes:
			if float(f["hp"]) > 0.0 and bool(ENEMIES[f["role"]].get("ranged", false)):
				var d0: float = pos.distance_to(f["pos"])
				if d0 < sd:
					sd = d0
					sb = f
		if not sb.is_empty():
			return sb
	var aggro: float = 320.0 if is_ally else maxf(140.0, float(u["range"]) + 40.0)
	# 前衛は出すぎない：持ち場から縦に 200 以内の敵だけに向かう。後衛（弓兵・魔導士）が撃つ間を作るため。
	# 以前は前衛も 320 まで走っていき、足の速い剣士が後衛の届く前に敵を倒し切っていた
	# （人のプレイ 2回で、弓兵・魔導士の全員がほぼダメージ 0）
	if is_ally and String(u["row"]) == "front":
		aggro = 200.0
	# 守りの陣形：前衛は持ち場の近くまで来た敵にしか向かわない（後衛が先に撃てるように）
	if is_ally and String(u["row"]) == "front" and int(mods.get("formation", 0)) > 0:
		aggro = 160.0
	if not is_ally and (bool(ENEMIES[u["role"]].get("dive", false)) or bool(u.get("diving", false))):
		return _pick_dive_target(u, foes)
	# 矢の雨：将軍は後衛（前衛以外）の一番近い者を、どれだけ離れていても狙う
	if not is_ally and String(u.get("skill", "")) == "volley":
		var vb: Dictionary = {}
		var vd: float = INF
		for f in foes:
			if float(f["hp"]) > 0.0 and String(f["row"]) != "front" and not _hidden(f):
				var dv: float = pos.distance_to(f["pos"])
				if dv < vd:
					vd = dv
					vb = f
		if not vb.is_empty():
			return vb
	# 下の線まで来た敵は、どれだけ離れていても一番近い仲間を追う（陣地HPがないので、居座らせない）
	if not is_ally and (u["pos"] as Vector2).y >= ENEMY_STOP_Y - 30.0:
		aggro = INF
	var best: Dictionary = {}
	var best_d: float = INF
	for f in foes:
		if float(f["hp"]) <= 0.0:
			continue
		if not is_ally and float(u["range"]) > 40.0 and _hidden(f):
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


# 影の刺客は、攻撃した直後の少しの間しか、遠くから撃つ敵（射手・弩兵・将軍）に見えない。
# 近くで戦う敵からは見える（全部の敵から見えなくすると、影の刺客ばかり出すのが一番強くなった）
func _hidden(f: Dictionary) -> bool:
	return String(f["role"]) == "assassin" and int(f["side"]) == 0 and battle_t >= float(f.get("seen_until", -1.0))


# 影の刺客に懐に入られた、遠くから撃つ敵（ステージ2だけ）。1体でもまとめて黙らせられるので、少し混ぜるだけでも効く
func _panicked(e: Dictionary) -> bool:
	var reach: float = float(STAGES[stage].get("panic", 0.0))
	if reach <= 0.0 or not bool(ENEMIES[e["role"]].get("ranged", false)):
		return false
	for a in allies:
		if String(a["role"]) == "assassin" and float(a["hp"]) > 0.0 and (a["pos"] as Vector2).distance_to(e["pos"]) <= reach:
			return true
	return false


# ボスの技を進める。新しく出した子分を返す
func _boss_tick(b: Dictionary, delta: float) -> Array:
	var out: Array = []
	b["skill_t"] = float(b.get("skill_t", BOSS_REST)) - delta
	if float(b["skill_t"]) > 0.0:
		return out
	var skill: String = String(b.get("skill", ""))
	if skill != "":
		# 技を終えて休む
		_boss_end_skill(b)
		b["skill"] = ""
		b["skill_t"] = BOSS_REST
		return out
	var i: int = int(b.get("skill_i", 0))
	var list: Array = GENERAL_SKILLS if String(b["role"]) == "general" else BOSS_SKILLS
	var sk: Dictionary = list[i % list.size()]
	b["skill_i"] = i + 1
	b["skill"] = sk["id"]
	b["skill_t"] = sk["time"]
	if not sim_mode:
		msg_label.text = String(sk["text"])
	telemetry.boss_skill(String(sk["id"]))
	match String(sk["id"]):
		"summon":
			var bp: Vector2 = b["pos"]
			for k in BOSS_SUMMON:
				var m: Dictionary = _make_enemy("swarm")
				m["pos"] = Vector2(clampf(bp.x + rng.randf_range(-60.0, 60.0), 20.0, W - 20.0), bp.y + rng.randf_range(-10.0, 20.0))
				out.append(m)
			effects.append({"type": "ring", "pos": bp, "r": 70.0, "ttl": 0.5, "max": 0.5, "color": Color(1.0, 0.4, 0.35)})
		"charge":
			b["diving"] = true
			b["speed"] = float(ENEMIES["boss"]["speed"]) * 3.0
		"harden":
			b["armor_now"] = 0.25
		"archers", "wall":
			var bp2: Vector2 = b["pos"]
			var called: Array = GENERAL_WALL
			if String(sk["id"]) == "archers":
				called = []
				for k in GENERAL_ARCHERS:
					called.append("shooter")
			for kind in called:
				var m2: Dictionary = _make_enemy(kind)
				var dy: float = rng.randf_range(-10.0, 10.0) if kind == "shooter" else rng.randf_range(40.0, 60.0)
				m2["pos"] = Vector2(clampf(bp2.x + rng.randf_range(-80.0, 80.0), 20.0, W - 20.0), bp2.y + dy)
				out.append(m2)
			effects.append({"type": "ring", "pos": bp2, "r": 70.0, "ttl": 0.5, "max": 0.5, "color": Color(0.7, 0.4, 1.0)})
		"volley":
			b["cd_max"] = float(ENEMIES["general"]["cd"]) * 0.5
	return out


func _boss_end_skill(b: Dictionary) -> void:
	b["diving"] = false
	b["speed"] = ENEMIES[b["role"]]["speed"]
	b["cd_max"] = ENEMIES[b["role"]]["cd"]
	b.erase("armor_now")
	if not sim_mode and phase == "battle":
		msg_label.text = ""


# 突撃兵の狙い：近く（90px 以内）に守護者がいれば止められてそちらと戦う。いなければ後ろの仲間（前衛以外）の一番近い者へ走る。
# 後ろの仲間がいなければ普通の敵と同じく近くの仲間を狙う
func _pick_dive_target(u: Dictionary, foes: Array) -> Dictionary:
	var pos: Vector2 = u["pos"]
	var wall: Dictionary = {}
	var wall_d: float = 90.0
	var back: Dictionary = {}
	var back_d: float = INF
	var any: Dictionary = {}
	var any_d: float = maxf(140.0, float(u["range"]) + 40.0)
	for f in foes:
		if float(f["hp"]) <= 0.0:
			continue
		var d: float = pos.distance_to(f["pos"])
		if bool(f["taunt"]) and d < wall_d:
			wall_d = d
			wall = f
		if String(f["row"]) != "front" and d < back_d:
			back_d = d
			back = f
		if d < any_d:
			any_d = d
			any = f
	if not wall.is_empty():
		return wall
	if not back.is_empty():
		return back
	return any


func _attack(u: Dictionary, target: Dictionary, foes: Array) -> void:
	var dmg: float = float(u["atk"]) * _dyn_atk(u)
	if int(u["side"]) == 1 and battle_t > RAGE_AFTER:
		dmg *= pow(2.0, (battle_t - RAGE_AFTER) / RAGE_STEP)
	# 槍兵は、飛び込んでくる敵（突撃兵、突進中のボス）に強い
	if String(u["role"]) == "spear" and int(target["side"]) == 1 and (bool(ENEMIES[target["role"]].get("dive", false)) or bool(target.get("diving", false))):
		dmg *= SPEAR_VS_DIVE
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
		dmg *= float(f.get("armor_now", ENEMIES[f["role"]].get("armor", 1.0)))
	if int(f["side"]) == 1 and _panicked(f):
		dmg *= PANIC_HURT
	var dealt: float = minf(dmg, float(f["hp"]))
	f["hp"] = float(f["hp"]) - dmg
	f["flash"] = 0.1
	telemetry.damage(src, f, dealt, float(f["hp"]) <= 0.0, wave)
	if float(f["hp"]) <= 0.0:
		_sfx("enemy_die" if int(f["side"]) == 1 else "ally_die", rng.randf_range(0.9, 1.1))
	elif int(f["side"]) == 1:
		_sfx("hit", rng.randf_range(0.85, 1.15))
	if float(f["hp"]) <= 0.0:
		effects.append({"type": "burst", "pos": f["pos"], "ttl": 0.35, "max": 0.35, "color": f["color"]})
	elif int(f["side"]) == 1:
		match String(src["role"]):
			"ice":
				f["slow_t"] = ICE_TIME
			"golem":
				var away: Vector2 = (f["pos"] as Vector2) - (src["pos"] as Vector2)
				if away.length() < 0.01:
					away = Vector2(0, -1)
				var k: float = GOLEM_KNOCK / (3.0 if BOSS_NAMES.has(String(f["role"])) else 1.0)
				f["pos"] = (f["pos"] as Vector2) + away.normalized() * k


# 爆弾魔が倒れたときの大爆発（半径 BOMB_RADIUS の敵すべて。近接扱いなので重装の鎧は効かない）
func _explode(u: Dictionary) -> void:
	var dmg: float = float(u["atk"]) * _dyn_atk(u) * BOMB_MULT
	var p: Vector2 = u["pos"]
	effects.append({"type": "ring", "pos": p, "r": BOMB_RADIUS, "ttl": 0.45, "max": 0.45, "color": Color(1.0, 0.55, 0.15)})
	effects.append({"type": "burst", "pos": p, "ttl": 0.45, "max": 0.45, "color": Color(1.0, 0.8, 0.3)})
	for e in enemies:
		if (e["pos"] as Vector2).distance_to(p) <= BOMB_RADIUS:
			_damage(u, e, dmg)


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
	# ボスの大きな HP バー（画面上）
	for e in enemies:
		if BOSS_NAMES.has(String(e["role"])) and float(e["hp"]) > 0.0:
			var ratio_b: float = clampf(float(e["hp"]) / float(e["max_hp"]), 0.0, 1.0)
			var bn: String = String(BOSS_NAMES[e["role"]])
			draw_string(font, Vector2(14, 128), bn, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(1.0, 0.6, 0.7))
			var bx: float = 22.0 + 15.0 * float(bn.length())
			draw_rect(Rect2(bx, 116, 376.0 - bx, 12), Color(0, 0, 0, 0.7))
			draw_rect(Rect2(bx, 116, (376.0 - bx) * ratio_b, 12), Color(0.9, 0.2, 0.45))
	if phase == "draw" or phase == "result" or phase == "ritual" or phase == "ritual_result":
		draw_rect(Rect2(0, 0, W, H), Color(0, 0, 0, 0.6))
		# 最後の儀式の魔法陣は紫で見せる
		var gcol := Color(0.85, 0.6, 1.0, 0.95) if phase.begins_with("ritual") else Color(1.0, 0.9, 0.5, 0.9)
		draw_polyline(guide_poly_px, Color(1, 1, 1, 0.12), TOL * 2.0)
		draw_polyline(guide_poly_px, gcol, 3.0)
		if trace.size() >= 2:
			draw_polyline(trace, Color(0.5, 1.0, 1.0), 5.0)
		if phase == "draw" or phase == "ritual":
			var ratio: float = clampf(draw_time_left / (RITUAL_TIME if phase == "ritual" else draw_total), 0.0, 1.0)
			draw_rect(Rect2(20, 190, 350, 8), Color(1, 1, 1, 0.15))
			draw_rect(Rect2(20, 190, 350.0 * ratio, 8), Color(1.0, 0.8, 0.3))


func _draw_unit(u: Dictionary) -> void:
	var p: Vector2 = u["pos"]
	var r: float = u["radius"]
	var col: Color = u["color"]
	if float(u["flash"]) > 0.0:
		col = Color.WHITE
	if phase == "battle" and _hidden(u):
		col.a = 0.45  # 敵から見えていない影の刺客は、うすく描く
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
		if float(u.get("slow_t", 0.0)) > 0.0:
			draw_arc(p, r + 2.5, 0.0, TAU, 24, Color(0.55, 0.9, 1.0, 0.9), 2.0)
		if phase == "battle" and _panicked(u):
			# 影の刺客に懐に入られて慌てている（撃てない）
			draw_string(font, Vector2(p.x + r * 0.6, p.y - r * 0.6), "！", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(1.0, 0.95, 0.3))
		match String(u.get("skill", "")):
			"harden":
				draw_arc(p, r + 4.0, 0.0, TAU, 32, Color(0.75, 0.8, 0.9), 5.0)
			"charge":
				draw_arc(p, r + 4.0, 0.0, TAU, 32, Color(1.0, 0.6, 0.1), 3.0)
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
	_on_card_pressed(card_index)
	for i in laps:
		var t := PackedVector2Array()
		for gp in guide_pts:
			t.append(gp + Vector2(rng.randf_range(-noise, noise), rng.randf_range(-noise, noise)))
		_finish_lap(t)
	_end_draw()


# お店で、買える物を前から n 枚買って描き始め、1枚ずつお手本に noise px のぶれを足した線でなぞる（テスト用）
func debug_shop_auto(n: int, noise: float) -> void:
	for i in shop_offer.size():
		if queue.size() >= n:
			break
		_shop_buy(i)
	_shop_start()
	for k in n + 2:
		if phase != "draw":
			break
		var t := PackedVector2Array()
		for gp in guide_pts:
			t.append(gp + Vector2(rng.randf_range(-noise, noise), rng.randf_range(-noise, noise)))
		_finish_lap(t)
	_end_draw()
