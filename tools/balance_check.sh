#!/bin/bash
# バランスの確認：ボットにたくさん遊ばせて、結果を tools/balance_summary.py でまとめる。
# 使い方：tools/balance_check.sh [quick|full] [出力先フォルダ] [1つの組み合わせのゲーム数]
#   quick：腕前「普通」・ふつうで、混ぜる・敵に合わせる・〇〇多め・〇〇ばかり（CI のバランスの見張りと同じ顔ぶれ）。4本並べて約8分
#   full ：quick に加えて、腕前（上手い・下手）×品物の買い方、難しさ（やさしい・むずかしい）も見る。約4分（ゲーム数が少なめ）
# Godot は環境変数 GODOT（なければ godot）を使う。プロジェクトのフォルダで実行する。
set -u
MODE=${1:-quick}
OUT=${2:-sim_out/balance}
N=${3:-}
G=${GODOT:-godot}
mkdir -p "$OUT"
run() { "$G" --headless --path . --script res://tools/sim.gd -- "$@" > /dev/null 2>&1; }

if [ "$MODE" = "quick" ]; then
  N=${N:-60}
  i=0
  for s in random,only_guardian,lean_guardian only_striker,lean_striker,only_mage only_archer,lean_archer,lean_mage counter,only_dragon,lean_dragon; do
    i=$((i+1))
    run --games=$N --skills=普通 --strategies=$s --seed=$((700+i*1000)) --out=$OUT/q$i.jsonl &
  done
  wait
else
  N=${N:-40}
  run --games=$N --skills=普通 --strategies=random --goods=none,time,train,save,smart --seed=11 --out=$OUT/a_normal.jsonl &
  run --games=$((N*3/4)) --skills=上手い,下手 --strategies=random --goods=none,time,train,save,smart --seed=12 --out=$OUT/b_skills.jsonl &
  run --games=$N --skills=普通 --strategies=counter,lean_guardian,lean_striker,lean_mage,lean_archer,lean_dragon --goods=smart --seed=13 --out=$OUT/c_strat.jsonl &
  ( run --games=$N --skills=普通 --strategies=random --goods=smart --difficulty=easy --seed=14 --out=$OUT/d_easy.jsonl
    run --games=$N --skills=普通 --strategies=random --goods=smart --difficulty=hard --seed=15 --out=$OUT/d_hard.jsonl
    run --games=$N --skills=普通 --strategies=only_guardian,only_striker,only_mage,only_archer,only_dragon --goods=smart --seed=16 --out=$OUT/e_only.jsonl ) &
  wait
fi
python3 tools/balance_summary.py "$OUT"
