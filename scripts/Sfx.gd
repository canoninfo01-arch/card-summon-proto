class_name Sfx
extends Node
# 仮の効果音。音のファイルは使わず、起動時に簡単な電子音を合成して持っておく。
# あとで本物の音に差し替えるときは、SOUNDS の代わりに res://sounds/<名前>.wav を読むようにすればよい。
#
# 1つの音は「音符」の並び。音符は [始めの高さHz, 終わりの高さHz, 長さ秒, 波の形, 大きさ]。
# 波の形：sine（やわらかい）/ square（ピコピコ）/ saw（ざらざら）/ noise（ザッ）

const RATE := 22050
const SOUNDS := {
	"tap": [[1200, 1200, 0.03, "square", 0.25]],
	"lap": [[620, 760, 0.10, "sine", 0.5]],
	"perfect": [[1047, 1047, 0.06, "sine", 0.45], [1319, 1319, 0.06, "sine", 0.45], [1568, 1568, 0.12, "sine", 0.45]],
	"gold": [[1047, 1047, 0.05, "square", 0.3], [1319, 1319, 0.05, "square", 0.3], [1568, 1568, 0.05, "square", 0.3], [2093, 2093, 0.22, "sine", 0.45]],
	"miss": [[240, 150, 0.16, "square", 0.3]],
	"coin": [[1320, 1320, 0.05, "square", 0.25], [1760, 1760, 0.12, "square", 0.25]],
	"battle": [[0, 0, 0.12, "noise", 0.35], [110, 80, 0.25, "saw", 0.35]],
	"boss": [[70, 55, 0.7, "saw", 0.5]],
	"hit": [[0, 0, 0.03, "noise", 0.15]],
	"enemy_die": [[700, 250, 0.07, "square", 0.18]],
	"ally_die": [[330, 140, 0.22, "sine", 0.35]],
	"clear": [[523, 523, 0.09, "square", 0.3], [659, 659, 0.09, "square", 0.3], [784, 784, 0.09, "square", 0.3], [1047, 1047, 0.25, "sine", 0.4]],
	"reward": [[784, 1047, 0.15, "sine", 0.4]],
	"ritual": [[220, 880, 0.9, "sine", 0.45]],
	"jackpot": [[784, 784, 0.06, "square", 0.3], [1047, 1047, 0.06, "square", 0.3], [1319, 1319, 0.06, "square", 0.3], [1568, 1568, 0.06, "square", 0.3], [2093, 2093, 0.4, "sine", 0.45]],
	"win": [[523, 523, 0.14, "square", 0.3], [659, 659, 0.14, "square", 0.3], [784, 784, 0.14, "square", 0.3], [1047, 1047, 0.5, "sine", 0.45]],
	"lose": [[392, 392, 0.22, "sine", 0.4], [330, 330, 0.22, "sine", 0.4], [262, 200, 0.5, "sine", 0.4]],
}
# 同じ音を続けて鳴らす間隔の下限（秒）。戦闘中の「当たった」「倒した」が鳴りすぎないように
const MIN_GAP := {"hit": 0.07, "enemy_die": 0.05, "ally_die": 0.12, "lap": 0.03}

var enabled: bool = true
var streams: Dictionary = {}
var players: Array[AudioStreamPlayer] = []
var last_time: Dictionary = {}
var next_player: int = 0


func _ready() -> void:
	for id in SOUNDS:
		streams[id] = _make(SOUNDS[id])
	for i in 10:
		var p := AudioStreamPlayer.new()
		p.volume_db = -6.0
		add_child(p)
		players.append(p)


func play(id: String, pitch: float = 1.0) -> void:
	if not enabled or not streams.has(id):
		return
	var now: float = Time.get_ticks_msec() / 1000.0
	if now - float(last_time.get(id, -10.0)) < float(MIN_GAP.get(id, 0.0)):
		return
	last_time[id] = now
	var p: AudioStreamPlayer = players[next_player]
	next_player = (next_player + 1) % players.size()
	p.stream = streams[id]
	p.pitch_scale = pitch
	p.play()


func _make(notes: Array) -> AudioStreamWAV:
	var data := PackedByteArray()
	var phase: float = 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 1
	for n in notes:
		var f0: float = float(n[0])
		var f1: float = float(n[1])
		var dur: float = float(n[2])
		var shape: String = n[3]
		var vol: float = float(n[4])
		var count: int = int(dur * RATE)
		for i in count:
			var t: float = float(i) / float(count)
			var f: float = lerpf(f0, f1, t)
			phase = fmod(phase + f / RATE, 1.0)
			var v: float = 0.0
			match shape:
				"sine":
					v = sin(phase * TAU)
				"square":
					v = 1.0 if phase < 0.5 else -1.0
				"saw":
					v = phase * 2.0 - 1.0
				_:
					v = rng.randf_range(-1.0, 1.0)
			# すぐ立ち上がって、だんだん消える。最初と最後の数ミリ秒はプツッと鳴らないよう絞る
			var env: float = exp(-3.0 * t) * minf(1.0, float(i) / 40.0) * minf(1.0, float(count - i) / 80.0)
			var s: int = int(clampf(v * vol * env, -1.0, 1.0) * 30000.0)
			data.append(s & 0xff)
			data.append((s >> 8) & 0xff)
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = data
	return w
