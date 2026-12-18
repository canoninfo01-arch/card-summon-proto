#!/usr/bin/env python3
"""1ゲーム1行の記録（tools/sim.gd の出力・「記録をコピー」で取った人のプレイ）を集計して、Markdown のレポートにする。

使い方:
    python3 tools/report.py sim_out/games.jsonl [human.jsonl ...] -o sim_out/report.md

見方の考え方（有名ゲームのやり方を参考にした）:
  - 使用率と勝率をセットで見る。勝率が平均から大きく外れたカードを調整候補にする（Clash Royale は勝率45〜55%を許容範囲としている）
  - 「選ばれた回数」と「選んだときの勝率 − 全体の勝率」を並べる（Slay the Spire の集計サイトの見せ方）
  - 「選んだときの勝率」は、勝っているときに選ばれやすいカードほど高く出る偏りがある（Hearthstone の HSReplay で指摘されている）。
    そこでカードの強さは、カードを無作為に選ぶボット（random）と、そのカードばかり選ぶボット（only_〇〇）の結果で比べる
  - 件数が少ない行は当てにならないので、件数を必ず並べる
外部ライブラリは使わない（標準ライブラリだけ）。
"""
import argparse
import collections
import json
import statistics
import sys

CARD_NAME = {"guardian": "守護者", "striker": "剣士", "mage": "魔導士", "archer": "弓兵", "dragon": "竜", "spear": "槍兵", "priest": "僧侶", "assassin": "影の刺客", "golem": "石の巨人", "bomber": "爆弾魔", "ice": "氷の魔女"}
ENEMY_NAME = {"swarm": "鬼（群れ）", "tank": "重（重装）", "shooter": "射（射手）", "charger": "突（突撃）", "boss": "鬼（ボス・大鬼）"}
WAVE_NAME = {"swarm": "群れ", "tank": "重装", "shooter": "射手", "charge": "突撃", "boss": "ボス", "mixed": "混成"}
CARDS = list(CARD_NAME)
REWARD_NAME = {"spring": "癒やしの泉", "wall": "城壁の修理", "drill": "剣士の鍛錬", "book": "大魔導の書", "sand": "時の砂", "twin": "二刀の陣",
               "blessing": "完璧の祝福", "aura": "盾の加護", "formation": "守りの陣形", "recruit": "仕入れ", "select": "品ぞろえ整理", "pact": "竜の血の契約"}
SKILLS = ["上手い", "普通", "下手"]
MIN_N = 10  # これより件数が少ない行には印をつける
EARLY = 2  # どのゲームでも必ず選ぶ序盤のウェーブ数（ウェーブ1で負けることはまだないので2）


def load(paths):
    games = []
    for p in paths:
        with open(p, encoding="utf-8") as f:
            for line in f:
                line = line.strip()
                if line:
                    games.append(expand(json.loads(line)))
    return games


def expand(g):
    """「記録をコピー」の詰めた形（units が cols + rows）を、1体1辞書の形に戻す"""
    us = g.get("units")
    if isinstance(us, dict) and "cols" in us:
        rows = []
        for r in us["rows"]:
            u = dict(zip(us["cols"], r))
            u["gold"] = bool(u.get("gold"))
            u["alive"] = bool(u.get("alive"))
            u["row"] = {"f": "front", "b": "back"}.get(u.get("row"), u.get("row"))
            u["side"] = 0
            rows.append(u)
        g["units"] = rows
    if g.get("compact"):
        for w in g.get("waves", []):
            laps = []
            for l in w.get("laps", []):
                if isinstance(l, list):
                    d = dict(zip(["t", "q", "cov", "pre", "gold", "units"], l))
                    d["gold"] = bool(d["gold"])
                    l = d
                laps.append(l)
            w["laps"] = laps
    return g


def pct(x):
    return "-" if x is None else f"{x * 100:.0f}%"


def rate(xs):
    return sum(xs) / len(xs) if xs else None


def signed(x):
    return "-" if x is None else f"{x * 100:+.0f}"


def few(n):
    return " ⚠" if n < MIN_N else ""


def table(head, rows):
    out = ["| " + " | ".join(head) + " |", "|" + "|".join("---" for _ in head) + "|"]
    for r in rows:
        out.append("| " + " | ".join(str(c) for c in r) + " |")
    return "\n".join(out)


def is_win(g):
    return g["result"] == "win"


def report(games):
    sim = [g for g in games if g["meta"].get("source") == "sim"]
    human = [g for g in games if g["meta"].get("source") == "human"]
    L = []
    L.append("# card-summon-proto 自動プレイレポート\n")
    L.append(f"記録 {len(games)} ゲーム（自動プレイ {len(sim)}・人 {len(human)}）。⚠ は件数が {MIN_N} 未満で当てにならない行。\n")

    # ------------------------------------------------ 1. 全体
    L.append("## 1. 腕前とカードの選び方ごとの勝率\n")
    L.append("勝率が 100% や 0% に張り付いていたら、その腕前には簡単すぎ・難しすぎ。上手い人と下手な人の差が大きいほど「腕の差が見える」。\n")
    strategies = sorted({g["meta"]["bot_strategy"] for g in sim}, key=lambda s: (s != "random", s != "counter", s))
    rows = []
    for sk in SKILLS:
        gs = [g for g in sim if g["meta"]["bot_skill"] == sk]
        if not gs:
            continue
        qs = [l["q"] for g in gs for w in g["waves"] for l in w["laps"]]
        row = [sk, pct(rate([is_win(g) for g in gs])), pct(statistics.mean(qs) if qs else None)]
        for st in strategies:
            sg = [g for g in gs if g["meta"]["bot_strategy"] == st]
            row.append(pct(rate([is_win(g) for g in sg])) + few(len(sg)))
        rows.append(row)
    head = ["腕前", "勝率", "平均の正確さ"] + [label_strategy(s) for s in strategies]
    L.append(table(head, rows) + "\n")

    # 負けたウェーブ
    lost = collections.Counter(g["wave_reached"] for g in sim if not is_win(g))
    if lost:
        L.append("負けたウェーブ：" + "、".join(f"ウェーブ{w}で {n}回" for w, n in sorted(lost.items())) + "\n")

    # 「〇〇ばかり」チェック：1種類に頼る選び方が、混ぜる選び方（ランダム）より勝てていたら不合格
    L.append("**「〇〇ばかり」チェック**：1種類のカードに頼る選び方が、いろいろ混ぜる選び方（ランダム）より 5 ポイント以上勝てていたら ❌。"
             "「とりあえずこれだけ出せばいい」カードがあるという意味。\n")
    rows = []
    for sk in SKILLS:
        gs = [g for g in sim if g["meta"]["bot_skill"] == sk]
        mix = rate([is_win(g) for g in gs if g["meta"]["bot_strategy"] == "random"])
        best, best_c = None, ""
        for c in CARDS:
            r = rate([is_win(g) for g in gs if g["meta"]["bot_strategy"] == "only_" + c])
            if r is not None and (best is None or r > best):
                best, best_c = r, c
        if mix is None or best is None:
            continue
        ok = best - mix <= 0.05
        rows.append([sk, pct(mix), f"{CARD_NAME[best_c]}ばかり {pct(best)}", "✅" if ok else "❌"])
    if rows:
        L.append(table(["腕前", "混ぜる（ランダム）", "一番強い「〇〇ばかり」", "判定"], rows) + "\n")

    # ------------------------------------------------ 2. カード
    L.append("## 2. カードの強さ\n")
    L.append("- **ばかり勝率**：そのカードがあれば必ず選ぶボットの勝率（腕前ごと）。カードそのものの強さを一番素直に表す")
    L.append(f"- **序盤に選んだ時の勝率差**：カードを無作為に選ぶボットで、最初の{EARLY}ウェーブのうちにそのカードを選んだゲームの勝率 − 全体の勝率（ポイント）。±5 を超えたら目立って強い／弱い。"
             "全ウェーブで数えると、長く生き残ったゲームほど選ぶ回数が増えて、どのカードも勝率が高く見えてしまうため、どのゲームでも必ず選ぶ序盤だけで比べる")
    L.append("- **1体あたり**：召喚した1体が、戦闘で与えたダメージ・受けたダメージ・倒した数の平均。生存率はゲーム終了時に生きていた割合\n")
    rnd = [g for g in sim if g["meta"]["bot_strategy"] == "random"]
    base = rate([is_win(g) for g in rnd])
    units = collections.defaultdict(list)
    for g in sim:
        for u in g["units"]:
            units[u["role"]].append(u)
    rows = []
    for c in CARDS:
        row = [CARD_NAME[c]]
        for sk in SKILLS:
            sg = [g for g in sim if g["meta"]["bot_strategy"] == "only_" + c and g["meta"]["bot_skill"] == sk]
            row.append(pct(rate([is_win(g) for g in sg])) + few(len(sg)))
        with_c = [g for g in rnd if c in early_cards(g)]
        diff = None if base is None or not with_c else rate([is_win(g) for g in with_c]) - base
        mark = " 🔺" if diff is not None and diff > 0.05 else (" 🔻" if diff is not None and diff < -0.05 else "")
        row.append(signed(diff) + mark + few(len(with_c)))
        us = units[c]
        if us:
            row += [f"{statistics.mean(u['dmg_dealt'] for u in us):.0f}", f"{statistics.mean(u['dmg_taken'] for u in us):.0f}",
                    f"{statistics.mean(u['kills'] for u in us):.1f}", pct(rate([u['alive'] for u in us])), str(len(us))]
        else:
            row += ["-"] * 5
        rows.append(row)
    L.append(table(["カード"] + [f"ばかり勝率（{s}）" for s in SKILLS] + ["序盤に選んだ時の勝率差", "与ダメ/体", "被ダメ/体", "撃破/体", "生存率", "召喚数"], rows) + "\n")

    # 選択率（人と、敵に合わせて選ぶボット）
    picks = [g for g in games if g["meta"].get("source") == "human" or g["meta"].get("bot_strategy") == "counter"]
    if picks:
        offered, picked = collections.Counter(), collections.Counter()
        for g in picks:
            for w in g["waves"]:
                for c in set(w["hand"]):
                    offered[c] += 1
                if w["card"]:
                    picked[w["card"]] += 1
        src = "人のプレイ" if human else "敵に合わせて選ぶボット"
        L.append(f"**選択率**（{src}）：手札に来たときに選ばれた割合\n")
        L.append(table(["カード", "手札に来た", "選ばれた", "選択率"],
                       [[CARD_NAME[c], offered[c], picked[c], pct(picked[c] / offered[c] if offered[c] else None)] for c in CARDS]) + "\n")

    # ------------------------------------------------ 3. 相性
    L.append("## 3. 相性：この敵の波に、このカードを選んだら\n")
    L.append("カードを無作為に選ぶボットの記録から。突破率は「その波を突破できた割合」、陣地ダメは「その波で陣地が受けたダメージの平均」。\n")
    cell = collections.defaultdict(list)
    for g in rnd:
        for w in g["waves"]:
            if w["card"]:
                cell[(w["type"], w["card"])].append(w)
    rows = []
    for wt in WAVE_NAME:
        row = [WAVE_NAME[wt]]
        for c in CARDS:
            ws = cell[(wt, c)]
            if ws:
                row.append(f"{pct(rate([w['cleared'] for w in ws]))} / {statistics.mean(w['base_dmg'] for w in ws):.1f}{few(len(ws))}")
            else:
                row.append("-")
        rows.append(row)
    L.append(table(["波 ＼ カード（突破率 / 陣地ダメ）"] + [CARD_NAME[c] for c in CARDS], rows) + "\n")

    dmg = collections.defaultdict(lambda: collections.defaultdict(float))
    summoned = collections.Counter()
    for g in sim:
        for a, row in g["damage"].items():
            for b, v in row.items():
                dmg[a][b] += v
        for u in g["units"]:
            summoned[u["role"]] += 1
    L.append("**誰が誰にダメージを与えたか**（味方の1体あたり）\n")
    L.append(table(["味方 ＼ 敵"] + [ENEMY_NAME[e] for e in ENEMY_NAME],
                   [[CARD_NAME[c]] + [f"{dmg[c][e] / summoned[c]:.0f}" if summoned[c] else "-" for e in ENEMY_NAME] for c in CARDS]) + "\n")
    L.append("**敵が誰にダメージを与えたか**（全ゲームの合計に占める割合）\n")
    rows = []
    for e in ENEMY_NAME:
        tot = sum(dmg[e][c] for c in CARDS)
        rows.append([ENEMY_NAME[e]] + [pct(dmg[e][c] / tot) if tot else "-" for c in CARDS])
    L.append(table(["敵 ＼ 味方"] + [CARD_NAME[c] for c in CARDS], rows) + "\n")

    # ------------------------------------------------ 4. 無双
    L.append("## 4. 無双：1体で味方全体のダメージの何割を出したか\n")
    L.append("ゲームごとに一番ダメージを出した1体（MVP）を数える。1体で 40% 以上出したゲームは「無双」とする。\n")
    mvp, solo = collections.Counter(), collections.Counter()
    for g in sim:
        us = g["units"]
        tot = sum(u["dmg_dealt"] for u in us)
        if not us or tot <= 0:
            continue
        top = max(us, key=lambda u: u["dmg_dealt"])
        mvp[top["role"]] += 1
        if top["dmg_dealt"] / tot >= 0.4:
            solo[top["role"]] += 1
    L.append(table(["カード", "MVP回数", "無双回数", "召喚数"], [[CARD_NAME[c], mvp[c], solo[c], summoned[c]] for c in CARDS]) + "\n")

    # ------------------------------------------------ 5. 構成
    L.append("## 5. 構成：2枚の組み合わせと勝率\n")
    L.append(f"カードを無作為に選ぶボットの記録から。最初の{EARLY}ウェーブで両方のカードを選んだゲームの勝率 − 全体の勝率。同じカードを2回選んだ場合も1行にする。{MIN_N}ゲーム未満の組み合わせは除く。\n")
    pairs = collections.defaultdict(list)
    for g in rnd:
        cs = sorted(early_cards(g, distinct=False), key=CARDS.index)
        if len(cs) == EARLY:
            pairs[tuple(cs)].append(is_win(g))
    ranked = sorted(((k, rate(v), len(v)) for k, v in pairs.items() if len(v) >= MIN_N), key=lambda x: -x[1])
    if ranked and base is not None:
        L.append(table(["組み合わせ", "勝率", "全体との差", "ゲーム数"],
                       [[f"{CARD_NAME[k[0]]}＋{CARD_NAME[k[1]]}", pct(r), signed(r - base), n] for k, r, n in ranked]) + "\n")
    else:
        L.append("件数が足りない。`--games` を増やすと出る。\n")

    # ------------------------------------------------ 報酬
    if any(g.get("rewards") for g in sim):
        L.append("## 報酬：ウェーブの合間の3択\n")
        L.append("- **選択率**：出されたときに選ばれた割合（報酬をランダムに選ぶボットを除く。人の記録があれば人を優先）")
        L.append("- **選んだ時の勝率差**：報酬をランダムに選ぶボットで、その報酬が出たゲームのうち「選んだゲームの勝率 − 見送ったゲームの勝率」。"
                 "同じ場面に出た報酬どうしで比べるので、長く生き残ったゲームほど報酬が多いという偏りを受けない。+10 を超えたら強すぎ、−10 を下回ったら弱すぎ\n")
        RN = REWARD_NAME
        offered, picked = collections.Counter(), collections.Counter()
        src = human if any(g.get("rewards") for g in human) else [g for g in sim if g["meta"].get("bot_reward") != "random"]
        for g in src:
            for r in g.get("rewards", []):
                for o in r["offer"]:
                    offered[o] += 1
                picked[r["pick"]] += 1
        rr = [g for g in sim if g["meta"].get("bot_reward") == "random"]
        took, skipped = collections.defaultdict(list), collections.defaultdict(list)
        for g in rr:
            for r in g.get("rewards", []):
                for o in r["offer"]:
                    (took if o == r["pick"] else skipped)[o].append(is_win(g))
        rows = []
        for rid in RN:
            t, sk_ = rate(took[rid]), rate(skipped[rid])
            diff = None if t is None or sk_ is None else t - sk_
            mark = " 🔺" if diff is not None and diff > 0.10 else (" 🔻" if diff is not None and diff < -0.10 else "")
            rows.append([RN[rid], offered[rid], pct(picked[rid] / offered[rid] if offered[rid] else None),
                         signed(diff) + mark + few(min(len(took[rid]), len(skipped[rid]))), len(took[rid]) + len(skipped[rid])])
        L.append(table(["報酬", "出た回数", "選択率", "選んだ時の勝率差", "比べたゲーム数"], rows) + "\n")
        strat = collections.defaultdict(list)
        for g in sim:
            strat[(g["meta"]["bot_skill"], g["meta"].get("bot_reward", ""))].append(is_win(g))
        L.append("**報酬の選び方ごとの勝率**（random：ランダム / power：カード強化 / combo：組み合わせ / safe：すぐ効く）\n")
        rs = ["random", "power", "combo", "safe"]
        L.append(table(["腕前"] + rs, [[sk] + [pct(rate(strat[(sk, r)])) for r in rs] for sk in SKILLS if any(strat[(sk, r)] for r in rs)]) + "\n")
        laps = [l for g in sim for w in g["waves"] for l in w["laps"]]
        perf = [l for l in laps if l["q"] >= 0.85]
        golds = [l for l in laps if l.get("gold")]
        gu = [u for g in sim for u in g["units"] if u.get("gold")]
        nu = [u for g in sim for u in g["units"] if not u.get("gold") and u["q"] >= 0.85]
        if laps:
            line = f"**金色の召喚**：描いた回数のうち「完璧！」{pct(len(perf) / len(laps))}、金色 {pct(len(golds) / len(laps))}。"
            if gu and nu:
                line += f"金色の仲間の与ダメ/体 {statistics.mean(u['dmg_dealt'] for u in gu):.0f}（同じく完璧で普通の色 {statistics.mean(u['dmg_dealt'] for u in nu):.0f}）"
            L.append(line + "\n")

    # ------------------------------------------------ 6. 異常
    L.append("## 6. おかしな動きの検知\n")
    an = [(g, a) for g in sim for a in g["anomalies"]]
    by_type = collections.Counter(a["type"] for _, a in an)
    L.append(f"- 敵が迫っているのに 2秒以上何もしなかった仲間（stuck）：**{by_type['stuck']} 件**（{len({id(g) for g, a in an if a['type'] == 'stuck'})} ゲーム）")
    L.append(f"- 画面の外に出たユニット（offscreen）：**{by_type['offscreen']} 件**")
    L.append(f"- 終わらなかったゲーム（timeout）：**{by_type['timeout']} 件**\n")
    stuck = [a for _, a in an if a["type"] == "stuck"]
    if stuck:
        xs = collections.Counter(bucket_x(a["x"]) for a in stuck)
        L.append("止まっていた仲間の位置（横）：" + "、".join(f"{k} {xs[k]}件" for k in ["左端", "左", "中央", "右", "右端"] if xs[k]))
        rs = collections.Counter(CARD_NAME.get(a["role"], a["role"]) for a in stuck)
        L.append("　役割：" + "、".join(f"{k} {n}件" for k, n in rs.most_common()))
        ds = [a["nearest_enemy"] for a in stuck if a["nearest_enemy"] >= 0]
        if ds:
            L.append(f"　そのとき一番近い敵までの距離：中央値 {statistics.median(ds):.0f}px（仲間が敵を狙う範囲は 320px）\n")
    idle = [u for g in sim for u in g["units"]]
    if idle:
        tot_bt = sum(u["battle_time"] for u in idle)
        tot_idle = sum(u["idle_danger"] for u in idle)
        L.append(f"仲間が戦闘にいた時間のうち、敵が迫っているのに何もしていなかった割合：**{pct(tot_idle / tot_bt if tot_bt else None)}**\n")
    # 出番のなかった仲間：戦場に 20秒以上いて、与えたダメージが 30 未満
    L.append("**出番のなかった仲間**：戦場に 20秒以上いたのに、与えたダメージが 30 未満だった割合（味方が強すぎて先に倒し切った・届かなかった、など）\n")
    rows = []
    for name, gs in [("自動プレイ（ランダムに選ぶ）", rnd), ("人", human)]:
        c = collections.defaultdict(lambda: [0, 0])
        for g in gs:
            for u in g["units"]:
                if u["battle_time"] >= 20:
                    c[u["role"]][1] += 1
                    if u["dmg_dealt"] < 30:
                        c[u["role"]][0] += 1
        if c:
            rows.append([name] + [pct(c[k][0] / c[k][1]) + few(c[k][1]) if c[k][1] else "-" for k in CARDS])
    if rows:
        L.append(table(["", *[CARD_NAME[k] for k in CARDS]], rows) + "\n")
    leaks = [l for g in sim for l in g["leaks"]]
    if leaks:
        xs = collections.Counter(bucket_x(l["x"]) for l in leaks)
        L.append(f"陣地まで届いた敵：{len(leaks)} 体（1ゲーム平均 {len(leaks) / len(sim):.1f}）。届いた位置：" +
                 "、".join(f"{k} {xs[k]}" for k in ["左端", "左", "中央", "右", "右端"] if xs[k]))
        far = [l for l in leaks if l["nearest_ally"] > 150]
        L.append(f"　そのうち、一番近い仲間が 150px 以上離れていた（誰も止めに行かなかった）もの：{len(far)} 体（{pct(len(far) / len(leaks))}）\n")

    # ------------------------------------------------ お店（試作）
    sw = [w for g in sim for w in g["waves"] if "shop" in w]
    if sw:
        SHOP_NAME = {"normal": "いつもの店", "bargain": "掘り出し市", "master": "名匠の店", "dragon": "竜の巣", "poor": "品薄の店"}
        L.append("## お店と時間の配分（試作）\n")
        L.append("- 何枚買うか：just＝自分のペースぴったり／over＝2枚ぶん買いすぎ／under＝2枚ぶん控えめ（ボットごとに順番に割り当て）\n")
        rows = []
        for pol in ["just", "over", "under"]:
            gs = [g for g in sim if g["meta"].get("bot_buy") == pol]
            ws = [w for g in gs for w in g["waves"] if "drawn" in w]
            if gs and ws:
                rows.append([pol, pct(rate([is_win(g) for g in gs])), f"{statistics.mean(len(w['bought']) for w in ws):.1f}",
                             f"{statistics.mean(w['drawn'] for w in ws):.1f}", f"{statistics.mean(w['wasted'] for w in ws):.2f}",
                             f"{statistics.mean(w['time_left'] for w in ws):.1f}秒", len(gs)])
        L.append(table(["買い方", "勝率", "買った枚数", "描けた枚数", "描けずに消えた枚数", "余った時間", "ゲーム数"], rows) + "\n")
        rows = []
        for k, nm in SHOP_NAME.items():
            ws = [w for w in sw if w["shop"] == k]
            if ws:
                rows.append([nm, pct(len(ws) / len(sw)), f"{statistics.mean(len(w.get('bought', [])) for w in ws):.1f}",
                             f"{statistics.mean(w['base_dmg'] for w in ws):.2f}"])
        L.append(table(["お店", "出た割合", "買った枚数", "そのウェーブの陣地ダメージ"], rows) + "\n")

    # ------------------------------------------------ 7. 人のプレイ
    if human:
        L.append("## 7. 人のプレイ\n")
        qs = [l["q"] for g in human for w in g["waves"] for l in w["laps"]]
        laps = [len(w["laps"]) for g in human for w in g["waves"] if w["card"]]
        L.append(f"{len(human)} ゲーム、勝率 {pct(rate([is_win(g) for g in human]))}、正確さの平均 {pct(statistics.mean(qs) if qs else None)}、"
                 f"1回の描画で描けた回数の平均 {statistics.mean(laps) if laps else 0:.1f}\n")
        L.append("ボットの腕前（tools/sim.gd の SKILLS）は、この数字に近いものを「普通」に合わせ直す。\n")
        DIFF_NAME = {"easy": "やさしい", "normal": "ふつう", "hard": "むずかしい"}
        for d in DIFF_NAME:
            hd = [g for g in human if g["meta"].get("difficulty", "normal") == d]
            if hd:
                L.append(f"- 難しさ「{DIFF_NAME[d]}」：{len(hd)} ゲーム、勝率 {pct(rate([is_win(g) for g in hd]))}")
        L.append("")
        for sk in SKILLS:
            bq = [l["q"] for g in sim if g["meta"]["bot_skill"] == sk for w in g["waves"] for l in w["laps"]]
            if bq and qs:
                L.append(f"- ボット「{sk}」の正確さの平均 {pct(statistics.mean(bq))}（人 {pct(statistics.mean(qs))}）")
        L.append("")
    return "\n".join(L)


def early_cards(g, distinct=True):
    cs = [w["card"] for w in g["waves"][:EARLY] if w["card"]]
    return set(cs) if distinct else cs


def bucket_x(x):
    if x < 60:
        return "左端"
    if x < 150:
        return "左"
    if x < 240:
        return "中央"
    if x < 330:
        return "右"
    return "右端"


def label_strategy(s):
    if s == "random":
        return "ランダムに選ぶ"
    if s == "counter":
        return "敵に合わせる"
    if s.startswith("only_"):
        return CARD_NAME.get(s[5:], s[5:]) + "ばかり"
    return s


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("inputs", nargs="+")
    ap.add_argument("-o", "--out")
    a = ap.parse_args()
    text = report(load(a.inputs))
    if a.out:
        with open(a.out, "w", encoding="utf-8") as f:
            f.write(text)
        print("report:", a.out)
    else:
        sys.stdout.write(text)


if __name__ == "__main__":
    main()
