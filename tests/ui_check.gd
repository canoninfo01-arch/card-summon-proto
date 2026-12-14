extends RefCounted
# 画面の見た目の確認（はみ出しチェックと、通しプレイの確認で共通）
# ・画面の外にはみ出していないか
# ・文字が枠／ボタンに収まっているか
# ・見えているボタン同士が重なっていないか
# ・見えている文字が、見えているボタンの上に重なっていないか（前の画面の表示の消し忘れなど）

const SCREEN := Vector2(390, 844)
var problems: Array = []
var seen: Dictionary = {}


func _add(msg: String, key: String) -> void:
	if seen.has(key):
		return
	seen[key] = true
	problems.append(msg)


func _add_simple(msg: String) -> void:
	_add(msg, msg.substr(msg.find("：")))


func check(ui_root: Node, screen: String) -> void:
	var buttons: Array = []
	var labels: Array = []
	for c in _all_controls(ui_root):
		if not c.is_visible_in_tree():
			continue
		var r: Rect2 = c.get_global_rect()
		var what: String = _describe(c)
		if r.position.x < -1 or r.position.y < -1 or r.end.x > SCREEN.x + 1 or r.end.y > SCREEN.y + 1:
			_add("%s：%s が画面の外にはみ出している（%s）" % [screen, what, str(r)], "out|" + what)
		if c is Label:
			_check_label(screen, c, what)
			if c.text.strip_edges() != "":
				labels.append(c)
		elif c is Button:
			_check_button(screen, c, what)
			buttons.append(c)
	for i in buttons.size():
		for j in range(i + 1, buttons.size()):
			var a: Rect2 = buttons[i].get_global_rect().grow(-1)
			var b: Rect2 = buttons[j].get_global_rect().grow(-1)
			if a.intersects(b):
				_add("%s：ボタンが重なっている（%s と %s）" % [screen, _describe(buttons[i]), _describe(buttons[j])], "bb|" + _describe(buttons[i]) + _describe(buttons[j]))
	for l in labels:
		var tr: Rect2 = text_rect(l)
		for b in buttons:
			if tr.grow(-2).intersects(b.get_global_rect()):
				_add("%s：%s がボタン %s の上に重なっている" % [screen, _describe(l), _describe(b)], "lb|" + _describe(l) + _describe(b))


# 文字が実際に描かれる範囲（枠の中で、揃え方に合わせて置かれた文字のかたまり）
func text_rect(l: Label) -> Rect2:
	var r: Rect2 = l.get_global_rect()
	var font: Font = l.get_theme_font("font")
	var fs: int = l.get_theme_font_size("font_size")
	var sz: Vector2 = font.get_multiline_string_size(l.text, l.horizontal_alignment, r.size.x, fs)
	var w: float = minf(sz.x, r.size.x)
	var h: float = float(l.get_line_count()) * float(l.get_line_height()) + float(l.get_theme_constant("line_spacing")) * float(maxi(0, l.get_line_count() - 1))
	var x: float = r.position.x
	if l.horizontal_alignment == HORIZONTAL_ALIGNMENT_CENTER:
		x += (r.size.x - w) / 2.0
	elif l.horizontal_alignment == HORIZONTAL_ALIGNMENT_RIGHT:
		x += r.size.x - w
	var y: float = r.position.y
	if l.vertical_alignment == VERTICAL_ALIGNMENT_CENTER:
		y += (r.size.y - h) / 2.0
	elif l.vertical_alignment == VERTICAL_ALIGNMENT_BOTTOM:
		y += r.size.y - h
	return Rect2(x, y, w, h)


func _check_label(screen: String, l: Label, what: String) -> void:
	if l.text.strip_edges() == "":
		return
	var need_h: float = float(l.get_line_count()) * float(l.get_line_height()) + float(l.get_theme_constant("line_spacing")) * float(maxi(0, l.get_line_count() - 1))
	if need_h > l.size.y + 2.0:
		_add_simple("%s：%s の文字が枠の高さに収まらない（%d行・必要 %d px／枠 %d px）" % [screen, what, l.get_line_count(), int(need_h), int(l.size.y)])
	if l.autowrap_mode == TextServer.AUTOWRAP_OFF and l.get_minimum_size().x > l.size.x + 2.0:
		_add_simple("%s：%s の文字が枠の幅に収まらない" % [screen, what])


func _check_button(screen: String, b: Button, what: String) -> void:
	if b.text.strip_edges() == "":
		return
	var font: Font = b.get_theme_font("font")
	var fs: int = b.get_theme_font_size("font_size")
	var sz: Vector2 = font.get_multiline_string_size(b.text, HORIZONTAL_ALIGNMENT_CENTER, -1, fs)
	if sz.x > b.size.x - 4.0 or sz.y > b.size.y - 2.0:
		_add_simple("%s：%s の文字がボタンに収まらない（必要 %dx%d／ボタン %dx%d）" % [screen, what, int(sz.x), int(sz.y), int(b.size.x), int(b.size.y)])


func _describe(c: Control) -> String:
	var t: String = c.text if (c is Label or c is Button) else c.name
	t = t.replace("\n", " ").strip_edges()
	if t.length() > 18:
		t = t.substr(0, 18) + "…"
	return "%s「%s」" % ["文字" if c is Label else "ボタン", t]


func _all_controls(n: Node) -> Array:
	var out: Array = []
	for ch in n.get_children():
		if ch is Control:
			out.append(ch)
		out.append_array(_all_controls(ch))
	return out
