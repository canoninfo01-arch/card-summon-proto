// 軽い版（web_yoko/index.html）の確認：必ず終わる・場の外に出ない・36体で前衛の逆戻りが10秒に1回以下
const fs = require('fs'), path = require('path');
const m = { exports: {} };
new Function('module', fs.readFileSync(path.join(__dirname, '../web_yoko/index.html'), 'utf8').match(/<script>([\s\S]*)<\/script>/)[1])(m);
let ok = true;
for (const crowd of [false, true]) {
  let wins = 0, sec = 0, rev = 0; const N = 100;
  for (let s = 1; s <= N; s++) {
    let a = s * 7919;
    const g = new m.exports.Game(() => { a = (a + 0x6D2B79F5) | 0; let t = Math.imul(a ^ (a >>> 15), 1 | a); t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t; return ((t ^ (t >>> 14)) >>> 0) / 4294967296; });
    g.start(crowd); const last = new Map(); let t = 0;
    while (!['win', 'lose'].includes(g.phase) && t++ < 60000) {
      const fight = g.phase === 'battle', cur = g.allies.map((u) => [u, u.x, u.y]); g.tick(1 / 30);
      if (!fight) { last.clear(); continue; }
      for (const [u, x, y] of cur) {
        if (u.y < 60 || u.y > 380 || u.x > 860) { ok = false; console.log('場の外', u.role); }
        if (u.row !== 'front') continue;
        sec += 1 / 30; const dx = u.x - x, dy = u.y - y;
        if (Math.hypot(dx, dy) > 0.2) { const l = last.get(u.id); if (l && l[0] * dx + l[1] * dy < 0) rev++; last.set(u.id, [dx, dy]); }
      }
    }
    if (t >= 60000) { ok = false; console.log('終わらない'); }
    wins += g.phase === 'win';
  }
  const r = rev / sec * 10; if (r > 1) ok = false;
  console.log(`${crowd ? '36体から' : '最初から'}：${N}回中 ${wins}回突破、前衛の逆戻り 10秒に${r.toFixed(2)}回`);
}
console.log('横型（軽い版）のテスト：' + (ok ? 'OK' : 'だめ')); process.exit(ok ? 0 : 1);
