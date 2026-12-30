extends SceneTree
# 横型の試作の確認：①必ず終わる ②場の外に出ない ③前衛が行ったり来たりしない（36体で、逆戻りが10秒に1回以下）
# 実行：godot --headless --script res://tests/yoko_test.gd

func _process(_d: float) -> bool:
	var y: Node = (load("res://scenes/Yoko.tscn") as PackedScene).instantiate()
	root.add_child(y)
	y.set("sim_mode", true)
	var ok := true
	for crowd in [false, true]:
		var wins := 0
		var reached: Array = []
		var sec := {}
		var rev := {}
		for g in 20:
			y.get("rng").seed = g + 1
			y.call("start", crowd)
			var last := {}
			var t := 0
			while not String(y.get("phase")) in ["win", "lose"] and t < 60000:
				t += 1
				var fight: bool = y.get("phase") == "battle"
				var cur: Array = y.get("allies")
				var before: Array = cur.map(func(u: Dictionary) -> Vector2: return u["pos"])
				y.call("tick", 1.0 / 30.0)
				if not fight:
					last.clear()
					continue
				for i in cur.size():
					var u: Dictionary = cur[i]
					var d: Vector2 = u["pos"] - before[i]
					sec[u["row"]] = float(sec.get(u["row"], 0.0)) + 1.0 / 30.0
					if d.length() > 0.2:
						if last.has(u["id"]) and (last[u["id"]] as Vector2).dot(d) < 0.0:
							rev[u["row"]] = int(rev.get(u["row"], 0)) + 1
						last[u["id"]] = d
					if u["pos"].x > 860.0 or u["pos"].x < -100.0 or u["pos"].y < 60.0 or u["pos"].y > 380.0:
						push_error("場の外に出た: %s %s" % [u["role"], u["pos"]])
						ok = false
			if t >= 60000:
				push_error("終わらない")
				ok = false
			wins += int(y.get("phase") == "win")
			reached.append(int(y.get("wave")))
		reached.sort()
		var line := "%s：20回中 %d回突破、届いたウェーブ %s" % ["36体から" if crowd else "最初から", wins, str(reached)]
		for row in sec:
			var r: float = float(rev.get(row, 0)) / float(sec[row]) * 10.0
			line += "｜%s 逆戻り10秒に%.2f回" % [row, r]
			if row == "front" and r > 1.0:
				push_error("前衛が行ったり来たりしている")
				ok = false
		print(line)
	print("横型のテスト：" + ("OK" if ok else "だめ"))
	quit(0 if ok else 1)
	return true
