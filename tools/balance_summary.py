#!/usr/bin/env python3
"""バランスの確認のまとめ（tools/balance_check.sh の出力を読む）。

python3 tools/balance_summary.py <JSON Lines のフォルダ>

出すもの：
  1. 組み合わせ（難しさ・腕前・カードの選び方・品物の買い方）ごとの勝率と、お店の様子
  2. 1ウェーブごとの流れ（腕前「普通」・ふつう・混ぜる）：所持コイン・買う・描けた・余り・品物
  3. ボス戦（8ウェーブ目）：たどり着いた数・負けた数・陣地ダメージ
  4. 目安（.claude/skills/check-change/SKILL.md）に照らした判定
"""
import collections
import glob
import json
import sys

SKILL_ORDER = {"上手い": 0, "普通": 1, "下手": 2}
DIFF_ORDER = {"easy": 0, "normal": 1, "hard": 2}
NAME = {"guardian": "守護者", "striker": "剣士", "mage": "魔導士", "archer": "弓兵", "dragon": "竜"}


def label(strat):
    if strat == "random":
        return "混ぜる"
    if strat == "counter":
        return "敵に合わせる"
    if strat.startswith("only_"):
        return NAME.get(strat[5:], strat) + "ばかり"
    if strat.startswith("lean_"):
        return NAME.get(strat[5:], strat) + "多め"
    return strat


def load(folder):
    games = []
    for f in sorted(glob.glob(folder + "/*.jsonl")):
        for line in open(f, encoding="utf-8"):
            line = line.strip()
            if line:
                games.append(json.loads(line))
    return games


def key(g):
    m = g["meta"]
    return (m.get("difficulty", "normal"), m["bot_skill"], m["bot_strategy"], m.get("bot_goods", "smart"))


def win(gs):
    return sum(g["result"] == "win" for g in gs) / len(gs)


def main():
    games = load(sys.argv[1])
    if not games:
        print("ゲームの記録がない")
        return 1
    groups = collections.defaultdict(list)
    for g in games:
        groups[key(g)].append(g)

    print("## 組み合わせごとの勝率\n")
    print("| 難しさ | 腕前 | 選び方 | 品物 | 勝率 | ゲーム数 | 余りコイン/波 | 買う/波 | 描けた/波 | 品物/波 |")
    print("|---|---|---|---|---|---|---|---|---|---|")
    order = sorted(groups, key=lambda k: (DIFF_ORDER.get(k[0], 9), SKILL_ORDER.get(k[1], 9), k[2] != "random", k[2], k[3]))
    for k in order:
        gs = groups[k]
        ws = [w for g in gs for w in g["waves"]]
        n = max(1, len(ws))
        left = sum(w.get("coins_left", 0) or 0 for w in ws) / n
        bought = sum(len(w.get("bought", [])) for w in ws) / n
        drawn = sum(w.get("drawn", 0) or 0 for w in ws) / n
        goods = sum(sum((w.get("goods") or {}).values()) for w in ws) / n
        print(f"| {k[0]} | {k[1]} | {label(k[2])} | {k[3]} | {win(gs) * 100:.0f}% | {len(gs)} | {left:.1f} | {bought:.1f} | {drawn:.1f} | {goods:.2f} |")

    base = [g for k, gs in groups.items() if k[0] == "normal" and k[1] == "普通" and k[2] == "random" and k[3] == "smart" for g in gs]
    if base:
        print("\n## 1ウェーブごとの流れ（普通・ふつう・混ぜる・余りで品物）\n")
        print("| ウェーブ | 所持 | 買う | 描けた | 余り | 品物 |")
        print("|---|---|---|---|---|---|")
        per = collections.defaultdict(lambda: collections.defaultdict(list))
        for g in base:
            for w in g["waves"]:
                p = per[w["wave"]]
                p["coins"].append(w.get("coins", 0))
                p["bought"].append(len(w.get("bought", [])))
                p["drawn"].append(w.get("drawn", 0) or 0)
                p["left"].append(w.get("coins_left", 0) or 0)
                p["goods"].append(sum((w.get("goods") or {}).values()))
        for wv in sorted(per):
            p = per[wv]
            a = lambda x: sum(p[x]) / len(p[x])
            print(f"| {wv} | {a('coins'):.1f} | {a('bought'):.1f} | {a('drawn'):.1f} | {a('left'):.1f} | {a('goods'):.2f} |")

    print("\n## ボス戦（8ウェーブ目）\n")
    print("| 難しさ | 腕前 | 選び方 | 品物 | たどり着いた | ボスで負け | 陣地ダメージ平均 |")
    print("|---|---|---|---|---|---|---|")
    for k in order:
        boss = [w for g in groups[k] for w in g["waves"] if w.get("type") == "boss"]
        if not boss:
            continue
        lost = sum(not w.get("cleared") for w in boss)
        dmg = sum(w.get("base_dmg", 0) or 0 for w in boss) / len(boss)
        print(f"| {k[0]} | {k[1]} | {label(k[2])} | {k[3]} | {len(boss)}/{len(groups[k])} | {lost} | {dmg:.1f} |")

    # 目安との照らし合わせ（ゲーム数が少ないと ±10% ほどぶれる）
    print("\n## 目安との照らし合わせ\n")
    notes = []
    rate = {k: win(gs) for k, gs in groups.items() if len(gs) >= 20}
    mix = rate.get(("normal", "普通", "random", "smart"))
    if mix is not None:
        ok = 0.72 <= mix <= 0.88
        notes.append(f"{'✅' if ok else '⚠'} ふつう・普通・混ぜる：{mix * 100:.0f}%（目安 75〜85%、±3 の幅は誤差として許す）")
        for k, r in sorted(rate.items()):
            if k[0] == "normal" and k[1] == "普通" and k[3] == "smart" and k[2].startswith(("lean_", "only_")) and r - mix >= 0.10:
                notes.append(f"⚠ {label(k[2])}が混ぜるより {(r - mix) * 100:.0f} ポイント強い（{r * 100:.0f}% 対 {mix * 100:.0f}%）")
    easy = rate.get(("easy", "普通", "random", "smart"))
    hard = rate.get(("hard", "普通", "random", "smart"))
    if easy is not None and mix is not None and easy < mix:
        notes.append(f"⚠ やさしい（{easy * 100:.0f}%）がふつう（{mix * 100:.0f}%）より勝てていない")
    if hard is not None and mix is not None and hard > mix:
        notes.append(f"⚠ むずかしい（{hard * 100:.0f}%）がふつう（{mix * 100:.0f}%）より勝てている")
    print("\n".join(f"- {n}" for n in notes) if notes else "- 照らし合わせられる組み合わせがない（ゲーム数 20 未満）")
    return 0


if __name__ == "__main__":
    sys.exit(main())
