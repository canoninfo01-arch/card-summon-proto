// 横型・ターン制（web_yoko/index.html）をボットに遊ばせて確かめる。
// 使い方：node tests/yoko_web_test.js [1行のゲーム数=60]   （コアの数だけ分けて同時に回す）
// 見ること：必ず終わる／場の外に出ない／36体で前衛の逆戻りが10秒に1回以下／勝率／「〇〇だけ出せばいい」になっていないか
const fs = require('fs'), path = require('path'), os = require('os'), { fork } = require('child_process');
const load = () => { const m = { exports: {} }; new Function('module', fs.readFileSync(path.join(__dirname, '../web_yoko/index.html'), 'utf8').match(/<script>([\s\S]*)<\/script>/)[1])(m); return m.exports; };
const rng = (a) => () => { a = (a + 0x6D2B79F5) | 0; let t = Math.imul(a ^ (a >>> 15), 1 | a); t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t; return ((t ^ (t >>> 14)) >>> 0) / 4294967296; };
// 腕前：tools/sim.gd と同じ描き損じ方（半径115のときの px）
const SKILL = { 上手い: [8, 0.07, 8, 2], 普通: [15, 0.13, 13, 3], 下手: [18, 0.15, 14.5, 3.5] }, ERR = { dragon: 1.7, assassin: 1.3 };
const COUNTER = { swarm: ['mage', 'dragon', 'guardian'], shooter: ['archer', 'assassin', 'guardian'], charge: ['guardian', 'striker', 'archer'], tank: ['striker', 'assassin', 'guardian'], mixed: null, boss: null };
function human(guide, role, sk, r) {
  const e = ERR[role] || 1, R = 115, [off, sc, wave, jit] = SKILL[sk], a = r() * 6.283, o = r() * off * e / R, s = 1 + (r() * 2 - 1) * sc * e, amp = r() * wave * e / R, f = 2 + r() * 3, ph = r() * 6.283;
  return guide.map(([x, y], i) => { const t = 6.283 * f * i / guide.length + ph, j = () => (r() * 2 - 1) * jit / R; return [x * s + Math.cos(a) * o + Math.sin(t) * amp + j(), y * s + Math.sin(a) * o + Math.cos(t * 1.3) * amp + j()]; });
}
// 買い物：縦型のボット（tools/sim.gd）の「余りで品物」と同じ。自分のペースで描き切れる枚数まで買い、余りで 癒やし→鍛える→時の砂
const PACE = { 上手い: 0.8, 普通: 1.0, 下手: 1.4 }, TIME = { dragon: 1.4, assassin: 1.2 };
function shopBot(X, g, strat, skill, s, r) {
  const p = PACE[skill], [k, who] = strat.split('_'), want = k === 'counter' ? COUNTER[X.WAVES[g.wave - 1]] || [] : who ? [who] : [];
  const hurt = () => { let l = 0, m = 0; g.allies.forEach((u) => { l += u.max - u.hp; m += u.max; }); return l / m; };
  const cards = () => {
    let left = g.drawSeconds() - 0.4 + [0, 2, -2][s % 3] * p - g.queue2.reduce((a, q) => a + p * (TIME[q.id] || 1), 0), tries = 0;
    if (want.length && !g.shelf.some((o) => want.includes(o.id)) && g.coins >= 8 + g.rerolls) g.reroll();
    for (;;) {
      let can = g.shelf.filter((o) => o.left && o.price <= g.coins);
      if (k === 'only') { can = can.filter((o) => o.id === who); if (!can.length) { if (g.coins >= 4 + g.rerolls && left >= p && tries++ < 20) { g.reroll(); continue; } return; } }
      if (!can.length) return;
      const o = can.find((c) => want.includes(c.id)) || can[Math.floor(r() * can.length)], d = p * (TIME[o.id] || 1);
      if (d > left) return;
      left -= d; g.buy(g.shelf.indexOf(o));
    }
  };
  if (hurt() >= 0.4) g.buyGoods('heal');
  cards(); if (hurt() >= 0.25) g.buyGoods('heal');
  g.buyGoods('train'); if (g.coins >= 4 && g.buyGoods('sand')) cards();
}
function play({ strat, skill, crowd }, n) {
  const X = load(), out = { win: 0, n, waves: [], sec: 0, rev: 0, bad: [], army: 0, acc: 0, casts: 0, wasted: 0 };
  for (let s = 1; s <= n; s++) {
    const r = rng(s * 7919), g = new X.Game(r); g.start(crowd); const last = new Map(); let t = 0;
    while (!['win', 'lose'].includes(g.phase) && t++ < 60000) {
      if (g.phase === 'reward') g.pick(Math.floor(r() * 3));
      if (g.phase === 'shop') {
        shopBot(X, g, strat, skill, s, r);
        g.startDraw(); let tm = 0.4;
        if (g.phase === 'draw') {
          g.prep = 0;
          while (g.phase === 'draw') {
            const id = g.card.id, d = PACE[skill] * (TIME[id] || 1) * (0.8 + r() * 0.4);
            if (tm + d > g.total) { out.wasted += g.queue2.length - g.at; g.time = 0; g.endDraw(); break; }
            tm += d; const q = g.cast(human(X.GUIDE[id], id, skill, r)); if (q && !q.miss) { out.acc += q.q; out.casts++; }
          }
        }
        for (let i = 0; i < 45; i++) g.tick(1 / 30);
        if (g.wave === 8) out.army += g.allies.length;
        if (g.phase !== 'battle') g.fight();
        last.clear();
      }
      const fight = g.phase === 'battle', cur = g.allies.map((u) => [u, u.x, u.y]); g.tick(1 / 30);
      if (!fight) continue;
      for (const [u, x, y] of cur) {
        if (u.y < 60 || u.y > 380 || u.x > 860) out.bad.push('場の外 ' + u.role);
        if (u.row !== 'front') continue;
        out.sec += 1 / 30; const dx = u.x - x, dy = u.y - y;
        if (Math.hypot(dx, dy) > 0.2) { const l = last.get(u.id); if (l && l[0] * dx + l[1] * dy < 0) out.rev++; last.set(u.id, [dx, dy]); }
      }
    }
    if (t >= 60000) out.bad.push('終わらない');
    out.win += g.phase === 'win'; out.waves.push(g.wave);
  }
  return out;
}
if (process.send) process.on('message', (j) => { process.send(play(j, j.games)); });
else (async () => {
  const N = +process.argv[2] || 60, who = ['guardian', 'striker', 'mage', 'archer', 'dragon', 'assassin'];
  const rows = [{ strat: 'random', skill: '普通' }, { strat: 'counter', skill: '普通' }, { strat: 'random', skill: '上手い' }, { strat: 'random', skill: '下手' }, ...who.map((w) => ({ strat: 'lean_' + w, skill: '普通' })), ...who.map((w) => ({ strat: 'only_' + w, skill: '普通' })), { strat: 'random', skill: '普通', crowd: true }];
  const res = Array(rows.length); let next = 0;
  await Promise.all([...Array(os.cpus().length)].map(() => new Promise((done) => {
    const c = fork(__filename); let i; const go = () => { if (next >= rows.length) { c.kill(); done(); return; } i = next++; c.send({ ...rows[i], games: rows[i].crowd ? Math.min(N, 30) : N }); };
    c.on('message', (m) => { res[i] = m; go(); }); go();
  })));
  let ok = true;
  rows.forEach((w, i) => {
    const o = res[i], rev = o.rev / o.sec * 10, lost = {}; o.waves.forEach((v) => { lost[v] = (lost[v] || 0) + 1; });
    console.log(`${(w.crowd ? '36体から' : w.strat).padEnd(15)} ${w.skill} 勝率 ${Math.round(100 * o.win / o.n)}%（${o.n}回） 正確さ${Math.round(100 * o.acc / o.casts)}% 1回${(o.casts / o.waves.reduce((a, b) => a + b, 0)).toFixed(1)}枚 届いたウェーブ ${JSON.stringify(lost)} 逆戻り${rev.toFixed(2)}`);
    if (o.bad.length) { ok = false; console.log('  だめ：', o.bad.slice(0, 3)); }
    if (w.crowd && rev > 1) { ok = false; console.log('  だめ：前衛が行ったり来たりしている'); }
  });
  console.log('横型のテスト：' + (ok ? 'OK' : 'だめ')); process.exit(ok ? 0 : 1);
})();
