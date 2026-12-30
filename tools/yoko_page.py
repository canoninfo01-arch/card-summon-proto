#!/usr/bin/env python3
"""横型の試作を、claude.ai の自分だけのページとして出せる形に組み直す（1ファイル 32MB までなので本体を分ける）。
使い方：godot --headless --export-release Yoko build_yoko/index.html のあと  python3 tools/yoko_page.py build_yoko build_yoko/page"""
import os, shutil, sys
src, out = sys.argv[1], sys.argv[2]
os.makedirs(out, exist_ok=True)
data = open(f"{src}/index.wasm", "rb").read()
half = 20 * 1024 * 1024
parts = [data[i:i + half] for i in range(0, len(data), half)]
for i, p in enumerate(parts):
    open(f"{out}/engine{i}.wasm", "wb").write(p)
shutil.copy(f"{src}/index.pck", f"{out}/pack.wasm")
for f in ("index.js", "index.audio.worklet.js", "index.audio.position.worklet.js", "index.png"):
    shutil.copy(f"{src}/{f}", f"{out}/{f}")
html = open(f"{src}/index.html", encoding="utf-8").read()
html = html.replace('<html lang="en">', '<html lang="ja">').replace("<title>Card Summon Proto</title>", """<title>横型の試作</title>
<meta name="claude:search" content="横型のカード召喚ゲームの試作。仲間が左から、敵が右から来て自動で戦う戦闘画面。最初から遊ぶか、36体の大人数で見るかを選べる。スマホは横向きで遊ぶ。">""")
html = html.replace("</style>", """#turn { display: none; position: absolute; left: 0; right: 0; bottom: 12%; z-index: 2; text-align: center; font: 18px sans-serif; pointer-events: none; }
@media (orientation: portrait) { #turn { display: block; } }
</style>""", 1).replace('<div id="status">', '<div id="turn">スマホを横向きにすると大きくなります</div>\n\t\t<div id="status">', 1)
shim = """<script>
// 分けた本体をつないで、Godot には1つのファイルに見せる
const realFetch = window.fetch.bind(window);
window.fetch = async (url, opt) => {
	const u = String(url.url || url);
	const names = u.endsWith('index.wasm') ? %s : u.endsWith('index.pck') ? ['pack.wasm'] : null;
	if (!names) return realFetch(url, opt);
	const rs = await Promise.all(names.map((n) => realFetch(n)));
	const bad = rs.find((r) => !r.ok);
	if (bad) return bad;
	const blob = new Blob(await Promise.all(rs.map((r) => r.arrayBuffer())), { type: 'application/wasm' });
	return new Response(blob, { headers: { 'Content-Type': 'application/wasm' } });
};
</script>
""" % [f"engine{i}.wasm" for i in range(len(parts))]
a = '<script src="index.js"></script>'
assert a in html
open(f"{out}/index.html", "w", encoding="utf-8").write(html.replace(a, shim + a))
