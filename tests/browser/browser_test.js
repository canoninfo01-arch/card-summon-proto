// 書き出した Web 版を、スマホの画面サイズのブラウザ（Chromium）で開いて、実際に遊ぶテスト。
// 実行：node tests/browser/browser_test.js <書き出したフォルダ か 公開ページの URL> [スクショの出力先]
//   URL（https://…）を渡すと、手元のサーバーを立てずにそのページを開く（公開後の確認に使う）
// 失敗したら終了コード 1。スクショは出力先に保存する（CI では成果物として残す）。
const http = require('http');
const fs = require('fs');
const path = require('path');
const { chromium } = require('playwright');

const TARGET = process.argv[2] || 'build';
const LIVE = /^https?:\/\//.test(TARGET);
const ROOT = LIVE ? '' : path.resolve(TARGET);
const OUT = path.resolve(process.argv[3] || 'browser_out');
const GAME_W = 390; // project.godot の画面の幅（ゲームの座標）
fs.mkdirSync(OUT, { recursive: true });

const TYPES = { '.html': 'text/html', '.js': 'text/javascript', '.wasm': 'application/wasm', '.pck': 'application/octet-stream', '.png': 'image/png' };
const server = http.createServer((req, res) => {
  const p = path.join(ROOT, decodeURIComponent(req.url.split('?')[0]).replace(/^\/$/, '/index.html'));
  if (!p.startsWith(ROOT) || !fs.existsSync(p)) { res.writeHead(404); res.end(); return; }
  res.writeHead(200, { 'Content-Type': TYPES[path.extname(p)] || 'application/octet-stream' });
  fs.createReadStream(p).pipe(res);
});

const problems = [];
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

(async () => {
  let url = TARGET;
  if (!LIVE) {
    await new Promise((r) => server.listen(0, '127.0.0.1', r));
    url = `http://127.0.0.1:${server.address().port}/index.html`;
  }
  const browser = await chromium.launch({ args: ['--enable-unsafe-swiftshader', '--use-angle=swiftshader'] });
  const page = await browser.newPage({ viewport: { width: 390, height: 844 }, deviceScaleFactor: 2 });
  page.on('console', (m) => {
    const t = m.text();
    if (m.type() === 'error' || /SCRIPT ERROR|Parse Error|Failed to load/.test(t)) problems.push('コンソール: ' + t);
  });
  page.on('pageerror', (e) => problems.push('ページのエラー: ' + e.message));

  const t0 = Date.now();
  await page.goto(url);
  // Main.gd が window.__game を書き出し始めたら起動完了（Web 版で GDScript が動いている証拠）
  await page.waitForFunction(() => !!window.__game, null, { timeout: 120000, polling: 500 })
    .catch(() => { problems.push('120秒たっても起動しなかった'); });
  console.log(`起動まで ${((Date.now() - t0) / 1000).toFixed(1)} 秒`);
  await sleep(1500);

  const canvas = await page.$('canvas');
  const box = await canvas.boundingBox();
  const k = box.width / GAME_W;
  const at = (x, y) => [box.x + x * k, box.y + y * k];
  const tap = async (x, y) => { const [px, py] = at(x, y); await page.mouse.click(px, py); await sleep(700); };
  const shots = {};
  const shot = async (name) => { const b = await page.screenshot({ path: path.join(OUT, name + '.png') }); shots[name] = b; return b; };
  const same = (a, b) => Buffer.compare(shots[a], shots[b]) === 0;

  // ゲームの状態（Main.gd が window.__game に書き出す）
  const state = () => page.evaluate(() => window.__game || null);
  const waitPhase = async (phases, ms, what) => {
    try {
      await page.waitForFunction((ps) => window.__game && ps.includes(window.__game.phase), phases, { timeout: ms, polling: 200 });
      return true;
    } catch (e) {
      const st = await state();
      problems.push(`${what}：${ms / 1000}秒待っても画面が「${phases.join('／')}」にならない（今は ${st ? st.phase : '状態なし'}）`);
      return false;
    }
  };

  await shot('1_title');
  if (!(await waitPhase(['title'], 10000, 'タイトル'))) throw new Error('タイトルが出ない');
  // 「ふつう」のボタン（タイトルの2つ目）
  await tap(195, 472);
  // 編成画面：そのままの編成で「この編成で始める」
  if (await waitPhase(['formation', 'deal', 'shop'], 10000, '難しさを選んだあと')) {
    const f = await state();
    if (f && f.phase === 'formation') {
      await shot('2a_formation');
      await tap(195, 628);
    }
  }
  await waitPhase(['deal', 'shop'], 10000, '編成のあと');
  await shot('2_choose');

  // カードを選ぶ（手札の1枚目）。お店の版なら1つ目の棚を2回買って「描き始める」
  let st = await state();
  if (st && st.phase === 'shop') {
    await tap(43, 395);
    await tap(43, 395);
    await tap(322, 556);
  } else {
    await tap(68, 400);
  }
  if (await waitPhase(['draw'], 10000, 'カードを選んだあと')) {
    // お手本の図形どおりに、指（マウス）でなぞる。最大6回、描く画面が終わるまで
    for (let lap = 0; lap < 6; lap++) {
      st = await state();
      if (!st || st.phase !== 'draw' || !st.guide.length) break;
      // 点を全部送ると 1周に数秒かかって時間切れになるので、4つに1つに間引く（ゲーム側が間を埋める）
      const pts = st.guide.filter((_, i) => i % 4 === 0).concat([st.guide[0]]);
      const [sx, sy] = at(pts[0][0], pts[0][1]);
      await page.mouse.move(sx, sy);
      await page.mouse.down();
      for (const [gx, gy] of pts.slice(1)) {
        const [px, py] = at(gx, gy);
        await page.mouse.move(px, py);
      }
      await page.mouse.up();
      await sleep(150);
      if (lap === 0) await shot('3_draw');
    }
    st = await state();
    console.log(`なぞったあと：召喚 ${st.summoned} 体（仲間 ${st.allies} 体）`);
    if (st.summoned + st.allies === 0) problems.push('お手本どおりになぞったのに、1体も召喚されなかった');
  }

  // バトルを最後まで見て、次のウェーブ（報酬の3択か、カードを選ぶ画面）に進むか
  if (await waitPhase(['battle'], 20000, '描き終わったあと')) {
    await sleep(3000);
    await shot('4_battle');
    if (await waitPhase(['reward', 'deal', 'shop', 'end'], 120000, 'バトル')) {
      st = await state();
      console.log(`バトルのあと：ウェーブ ${st.wave}、画面 ${st.phase}、仲間 ${st.allies}体`);
      await shot('5_next_wave');
      // 報酬を選んで、2ウェーブ目のお店へ（前の画面のボタンが残っていないかをスクショで見られるように）
      if (st.phase === 'reward') {
        await tap(68, 400);
        // 「足す・抜く」の報酬なら、カードを選ぶ画面が出るので1枚選ぶ
        if (await waitPhase(['reward_sub', 'shop', 'deal'], 10000, '報酬を選んだあと') && (await state()).phase === 'reward_sub') {
          await sleep(300);
          await tap(43, 375);
        }
        if (await waitPhase(['shop', 'deal'], 10000, '報酬を選んだあと')) {
          await sleep(500);
          await shot('6_shop_wave2');
        }
      }
    }
  }

  await browser.close();
  if (!LIVE) server.close();
  if (problems.length) {
    console.log('ブラウザのテスト：問題あり');
    for (const p of problems) console.log(' - ' + p);
    process.exit(1);
  }
  console.log('ブラウザのテスト：OK（スクショ → ' + OUT + '）');
})().catch((e) => { console.log('ブラウザのテストが落ちた: ' + e.stack); process.exit(1); });
