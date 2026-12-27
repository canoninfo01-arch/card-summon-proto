#!/usr/bin/env python3
"""ステージの狙い（docs/stages.json）どおりになっているかを、ボットに遊ばせて調べる。

使い方：GODOT=<godot> python3 tools/stage_check.py <ステージ番号> [--games=60] [--jobs=4] [--out=sim_out/stage] [--reuse]
  --games ：1つの行あたりのゲーム数。60 でも勝率は ±12 ポイントほどぶれる
  --reuse ：もう一度遊ばせず、--out にある記録だけで判定し直す（目標の数字だけ変えたとき）

調べること（腕前「普通」・余りで品物）
  1. 基準（いつもの編成で混ぜる）の勝率が、目標の幅に入っているか
  2. 答え：基準より何ポイント勝ちやすいか（gap の幅に入っているか）
  3. 罠：基準より何ポイント勝ちにくいか／偏り：1種類に頼る選び方が強すぎないか
  4. やさしい・むずかしいの勝率
  5. 山場：山場の波で負ける割合が、ほかの波（ボスを除く）より高いか
判定は3つ。✅ 幅の中 ／ △ 幅の外だが、ぶれの範囲（数を増やして確かめる）／ ⚠ ぶれを入れても外
⚠ が1つでもあれば終了コード 1。測れなかったときは 2。
"""
import collections
import concurrent.futures
import json
import math
import os
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CHUNK = 15  # 1つの Godot に任せるゲーム数（分けて並べて回す）
Z = 1.96


def opt(name, default):
    for a in sys.argv[1:]:
        if a.startswith(f"--{name}="):
            return a.split("=", 1)[1]
    return default


def rows_of(spec):
    base = spec["base"]
    rows = [{"kind": "base", "name": "基準：" + base["name"], "difficulty": "normal", **{k: base[k] for k in ("formation", "strategy", "win")}}]
    for kind, mark in (("answer", "答え："), ("trap", "罠："), ("limit", "偏り：")):
        for r in spec.get(kind + "s", []):
            rows.append({"kind": kind, "difficulty": "normal", **r, "name": mark + r["name"]})
    for d, jp in (("easy", "やさしい"), ("hard", "むずかしい")):
        if d in spec.get("difficulty", {}):
            rows.append({"kind": d, "name": jp + "（基準の編成）", "difficulty": d, "formation": base["formation"], "strategy": base["strategy"], "win": spec["difficulty"][d]})
    return rows


def play(godot, stage, row, games, seed, path):
    if os.path.exists(path):
        os.remove(path)
    cmd = [godot, "--headless", "--path", ROOT, "--script", "res://tools/sim.gd", "--", f"--games={games}", "--skills=普通", "--goods=smart",
           f"--difficulty={row['difficulty']}", f"--stage={stage}", "--formation=" + ",".join(row["formation"]),
           f"--strategies={row['strategy']}", f"--seed={seed}", f"--out={path}"]
    subprocess.run(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=1500, check=False)


def load(paths, want, stage):
    games = []
    for p in paths:
        if os.path.exists(p):
            with open(p, encoding="utf-8") as f:
                games += [json.loads(l) for l in f if l.strip()]
    if len(games) != want:
        sys.exit(stop(f"記録が {len(games)} ゲームしかない（{want} のはず）。GODOT の場所と、先に --import したかを確かめる"))
    # ステージを知らない版のゲームは --stage を無視してステージ1で遊んでしまう。黙って判定しない
    if any(int(g["meta"].get("stage", 1)) != stage for g in games):
        sys.exit(stop(f"この版のゲームにはステージ{stage}がない"))
    return games


def stop(msg):
    print("測れなかった：" + msg)
    return 2


def rate(gs):
    return 100.0 * sum(g["result"] == "win" for g in gs) / len(gs)


def err(p, n):
    p = min(max(p / 100.0, 1.0 / n), 1 - 1.0 / n)
    return 100.0 * Z * math.sqrt(p * (1 - p) / n)


def judge(v, band, e):
    lo, hi = band
    if lo <= v <= hi:
        return "✅"
    return "△" if lo - e <= v <= hi + e else "⚠"


def main():
    pos = [a for a in sys.argv[1:] if not a.startswith("--")]
    if not pos:
        print(__doc__)
        return 2
    stage = int(pos[0])
    with open(os.path.join(ROOT, "docs/stages.json"), encoding="utf-8") as f:
        spec = json.load(f)["stages"].get(str(stage))
    if spec is None:
        return stop(f"docs/stages.json にステージ{stage}がない。先に狙いを決める")
    n = int(opt("games", "60"))
    out = os.path.abspath(opt("out", os.path.join(ROOT, "sim_out/stage")))
    os.makedirs(out, exist_ok=True)
    rows = rows_of(spec)
    plan = []
    for i, r in enumerate(rows):
        r["files"] = []
        for c, start in enumerate(range(0, n, CHUNK)):
            p = os.path.join(out, f"s{stage}_{i}_{c}.jsonl")
            r["files"].append(p)
            plan.append((r, min(CHUNK, n - start), 100 + c, p))
    if "--reuse" not in sys.argv:
        with concurrent.futures.ThreadPoolExecutor(int(opt("jobs", str(os.cpu_count() or 2)))) as ex:
            for j in [ex.submit(play, os.environ.get("GODOT", "godot"), stage, r, k, s, p) for r, k, s, p in plan]:
                j.result()
    for r in rows:
        r["games"] = load(r["files"], n, stage)

    print(f"## ステージ{stage}「{spec['name']}」\n\n狙い：{spec['concept']}\n")
    print("| 行 | 勝率 | 基準との差 | 目標 | 判定 |\n|---|---|---|---|---|")
    base = rate(rows[0]["games"])
    marks = []
    for r in rows:
        v = rate(r["games"])
        e = err(v, n)
        if "gap" in r:
            d = v - base
            m = judge(d, r["gap"], math.hypot(e, err(base, n)))
            print(f"| {r['name']} | {v:.0f}% | {d:+.0f} | 差 {r['gap'][0]:+d}〜{r['gap'][1]:+d} | {m} |")
        else:
            m = judge(v, r["win"], e)
            print(f"| {r['name']} | {v:.0f}% | | {r['win'][0]}〜{r['win'][1]}% | {m} |")
        marks.append(m)

    # 山場：基準の編成で、波の種類ごとに「その波で負けた割合」を見る（1ウェーブ目とボスは除く）
    met, lost = collections.Counter(), collections.Counter()
    for w in (w for g in rows[0]["games"] for w in g["waves"] if w["wave"] > 1 and w["type"] != "boss"):
        met[w["type"]] += 1
        lost[w["type"]] += not w.get("cleared")
    boss = [w for g in rows[0]["games"] for w in g["waves"] if w["type"] == "boss"]
    print("\n| 波 | 出た数 | そこで負けた |\n|---|---|---|")
    for t in sorted(met, key=lambda t: -lost[t] / met[t]):
        print(f"| {t}{'（山場）' if t == spec.get('peak') else ''} | {met[t]} | {100 * lost[t] / met[t]:.0f}% |")
    if boss:
        print(f"| ボス | {len(boss)} | {100 * sum(not w.get('cleared') for w in boss) / len(boss):.0f}% |")
    peak = spec.get("peak")
    if peak:
        other_met = sum(met[t] for t in met if t != peak)
        p = lost[peak] / met[peak] if met[peak] else 0.0
        q = sum(lost[t] for t in met if t != peak) / other_met if other_met else 0.0
        ok = p > q
        marks.append("✅" if ok else "⚠")
        print(f"\n{marks[-1]} 山場の波で負ける割合 {100 * p:.0f}%、ほかの波 {100 * q:.0f}%（山場のほうが高いのが目標）")
    print(f"\n{marks.count('✅')} 合格 ／ {marks.count('△')} 保留（ゲーム数を増やす）／ {marks.count('⚠')} 外れ　（1行 {n} ゲーム）")
    return 1 if "⚠" in marks else 0


if __name__ == "__main__":
    sys.exit(main())
