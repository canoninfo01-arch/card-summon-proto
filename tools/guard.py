"""バランスの見張り：自動プレイの結果から、困った偏りがないかを調べて知らせる。
実行：python3 tools/guard.py sim_out/guard/*.jsonl [--strict]

調べること（腕前「普通」、難しさ「ふつう」）
1. 「〇〇ばかり」：1種類のカードに頼る選び方が、混ぜる選び方（ランダム）より THRESH ポイント以上勝っていたら警告
   （「とりあえずこれだけ出せばいい」を作らない、という方針のため）
2. 難しさ：混ぜる選び方の勝率が WIN_BAND の外なら警告（開発者本人＝「普通」が 7〜8割勝てるように合わせている）

GitHub Actions の中では警告を ::warning:: で出す（画面の上に黄色で出る）。--strict のときだけ、警告があれば終了コード 1。
1つの組み合わせが 30 ゲームだと ±9 ポイントほどぶれるので、しきい値はそのぶん広めにしてある。
"""
import json
import os
import sys

THRESH = 10      # ポイント
WIN_BAND = (0.55, 0.92)
MIN_N = 20
NAME = {"guardian": "守護者", "striker": "剣士", "mage": "魔導士", "archer": "弓兵", "dragon": "竜"}


def _label(k):
    if k == "random":
        return "混ぜる（ランダム）"
    if k == "counter":
        return "敵に合わせる"
    if k.startswith("only_"):
        return NAME.get(k[5:], k) + "ばかり"
    if k.startswith("lean_"):
        return NAME.get(k[5:], k) + "多め"
    return k


def main():
    paths = [a for a in sys.argv[1:] if not a.startswith("--")]
    strict = "--strict" in sys.argv
    games = []
    for p in paths:
        with open(p, encoding="utf-8") as f:
            games += [json.loads(l) for l in f if l.strip()]
    games = [g for g in games if g["meta"].get("bot_skill") == "普通" and g["meta"].get("difficulty", "normal") == "normal"]

    by = {}
    for g in games:
        by.setdefault(g["meta"]["bot_strategy"], []).append(g["result"] == "win")
    rate = {k: sum(v) / len(v) for k, v in by.items() if len(v) >= MIN_N}

    lines = ["## バランスの見張り（腕前「普通」・難しさ「ふつう」）", ""]
    lines.append("| 選び方 | 勝率 | ゲーム数 |")
    lines.append("|---|---|---|")
    for k in sorted(by, key=lambda k: (k != "random", k)):
        label = _label(k)
        lines.append(f"| {label} | {sum(by[k]) / len(by[k]) * 100:.0f}% | {len(by[k])} |")
    lines.append("")

    warns = []
    if "random" not in rate:
        warns.append(f"混ぜる選び方（random）のゲームが {MIN_N} 未満で、見張れなかった")
    else:
        mix = rate["random"]
        if not (WIN_BAND[0] <= mix <= WIN_BAND[1]):
            warns.append(f"難しさ：「普通」の勝率が {mix * 100:.0f}%（目安 {WIN_BAND[0] * 100:.0f}〜{WIN_BAND[1] * 100:.0f}%）")
        for k, r in rate.items():
            if k.startswith(("only_", "lean_")) and (r - mix) * 100 >= THRESH:
                warns.append(f"「{_label(k)}」が混ぜる選び方より {(r - mix) * 100:.0f} ポイント勝っている（{r * 100:.0f}% 対 {mix * 100:.0f}%）")

    if warns:
        lines.append("⚠ 気になる点：")
        lines += [f"- {w}" for w in warns]
    else:
        lines.append("✅ 気になる偏りはなし")
    text = "\n".join(lines) + "\n"
    print(text)
    if os.environ.get("GITHUB_ACTIONS"):
        for w in warns:
            print(f"::warning title=バランスの見張り::{w}")
        summary = os.environ.get("GITHUB_STEP_SUMMARY")
        if summary:
            with open(summary, "a", encoding="utf-8") as f:
                f.write(text)
    sys.exit(1 if (strict and warns) else 0)


if __name__ == "__main__":
    main()
