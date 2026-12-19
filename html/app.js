'use strict';
// 競馬アプリ（窓口の全画面と、スマホのアプリで同じものを使う）
const RES = 'vvil_keiba';
const params = new URLSearchParams(location.search);
const PHONE = params.get('mode') === 'phone';
const STATUS = { open: T('発売中'), won: T('的中'), lost: T('はずれ'), refund: T('返還'), cancelled: T('中止'), official: T('確定') };

const $ = (s, el = document) => el.querySelector(s);
const esc = (s) => String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const yen = (n) => Math.floor(n || 0).toLocaleString('ja-JP');

const S = { tab: 'races', meta: null, race: null, kind: 'win', picks: [], amount: 100, mineCache: null };

async function post(name, data) {
  const r = await fetch(`https://${RES}/${name}`, { method: 'POST', headers: { 'Content-Type': 'application/json; charset=UTF-8' }, body: JSON.stringify(data || {}) });
  return r.json();
}
async function call(fn, ...args) {
  try {
    const r = await post('call', { fn, args });
    return r && r.ok ? [r.a, r.b] : [false, T('通信できませんでした')];
  } catch (e) {
    return [false, T('通信できませんでした')];
  }
}

let toastTimer;
function toast(msg, err) {
  const t = $('#toast');
  t.textContent = msg;
  t.className = 'toast' + (err ? ' err' : '');
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => t.classList.add('hidden'), 3500);
}

function fmtTime(ts) {
  const d = new Date(ts * 1000);
  return `${String(d.getHours()).padStart(2, '0')}:${String(d.getMinutes()).padStart(2, '0')}`;
}
function fmtDate(ymd) {
  if (LANG !== 'ja') return `${ymd.slice(0, 4)}-${ymd.slice(4, 6)}-${ymd.slice(6, 8)}`;
  const d = new Date(+ymd.slice(0, 4), +ymd.slice(4, 6) - 1, +ymd.slice(6, 8));
  return `${d.getMonth() + 1}月${d.getDate()}日（${'日月火水木金土'[d.getDay()]}${T('）')}`;
}
function nowSec() { return Math.floor(Date.now() / 1000) + (S.skew || 0); }
function raceBadge(r) {
  if (r.status === 'official') return `<span class="badge official">${T('確定')}</span>`;
  if (r.status === 'cancelled') return `<span class="badge cancelled">${T('中止')}</span>`;
  const left = r.closeAt - nowSec();
  if (left <= 0) return `<span class="badge closed">${T('締切')}</span>`;
  if (left < 900) return `<span class="badge soon">${T('締切まで')}${Math.ceil(left / 60)}${T('分')}</span>`;
  return `<span class="badge open">${T('発売中')}</span>`;
}

function openUrl(url) {
  try {
    if (window.invokeNative) { window.invokeNative('openUrl', url); return true; }
  } catch (e) { /* 使えない */ }
  return false;
}

function liveCard() {
  if (!S.meta || !S.meta.live) return '';
  return `<div class="card live"><div class="txt">${T('ライブ中継はブラウザで見られます。')}<div class="url">${esc(S.meta.live)}</div></div><button id="liveBtn">${T('中継を見る')}</button></div>`;
}
function bindLive() {
  const b = $('#liveBtn');
  if (b) b.onclick = () => { if (!openUrl(S.meta.live)) toast(T('この画面では開けません。上のアドレスをブラウザで開いてください')); };
}

// ---------------------------------------------------------------- レース一覧
async function loadMeta() {
  const [meta] = await call('list');
  if (!meta) return toast(T('読み込めませんでした'), true);
  S.meta = meta;
  S.skew = meta.now - Math.floor(Date.now() / 1000);
  document.querySelectorAll('.admin-only').forEach((el) => el.classList.toggle('hidden', !meta.admin));
  const m = meta.money || {};
  $('#money').textContent = `${T('銀行 ')}${money(m.bank)}${T(' / 現金 ')}${money(m.cash)}`;
}

function renderRaces() {
  const races = (S.meta && S.meta.races || []).filter((r) => r.status !== 'official');
  let html = liveCard();
  if (!races.length) html += `<div class="empty">${T('いま発売中のレースはありません。')}</div>`;
  let lastDay = '', lastVenue = '';
  const sorted = races.slice().sort((a, b) => a.date.localeCompare(b.date) || a.venue.localeCompare(b.venue) || a.no - b.no);
  for (const r of sorted) {
    if (r.date !== lastDay) { html += `<h3>${fmtDate(r.date)}</h3>`; lastDay = r.date; lastVenue = ''; }
    if (r.venue !== lastVenue) { html += `<h3>${esc(r.venue)}</h3>`; lastVenue = r.venue; }
    html += `<div class="card race" data-id="${esc(r.id)}"><div class="no">${r.no}R<small>${fmtTime(r.post)}</small></div>
      <div class="main"><div class="name">${esc(r.name)}</div><div class="sub">${r.runners}${T('頭')}</div></div>${raceBadge(r)}</div>`;
  }
  $('#view').innerHTML = html;
  bindLive();
  document.querySelectorAll('.race').forEach((el) => { el.onclick = () => openRace(el.dataset.id); });
}

// ---------------------------------------------------------------- レース（馬券を買う）
async function openRace(id) {
  const [r] = await call('race', id);
  if (!r) return toast(T('レースを読み込めませんでした'), true);
  S.race = r; S.picks = [];
  S.tab = 'race';
  renderRace();
}

function kindOf(id) { return (S.meta.kinds || []).find((k) => k.id === id); }

function renderRace() {
  const r = S.race, k = kindOf(S.kind);
  const closed = r.status !== 'open' || nowSec() >= r.closeAt;
  let html = `<button class="back">${T('‹ もどる')}</button>
    <div class="racehead"><div class="big">${esc(r.venue)} ${r.no}R ${esc(r.name)}</div>
    <div class="sub">${fmtDate(r.date)} ${fmtTime(r.post)}${T(' 発走 ・ ')}${r.runners}${T('頭 ')}${esc(r.class || '')}</div></div>`;
  if (r.result) html += resultBlock(r);
  if (!closed) {
    html += '<div class="kinds">' + S.meta.kinds.map((x) => `<button data-k="${x.id}" class="${x.id === S.kind ? 'on' : ''}">${x.label}</button>`).join('') + '</div>';
  }
  if (!closed && k.waku) {
    const alive = {};
    for (const h of r.horses) if (!h.scratched) alive[h.waku] = (alive[h.waku] || 0) + 1;
    html += '<div class="wakugrid">' + [1, 2, 3, 4, 5, 6, 7, 8].map((w) => {
      const n = S.picks.filter((p) => p === w).length;
      return `<button class="w${w} ${n ? 'sel' : ''}" data-w="${w}" ${alive[w] ? '' : 'disabled'}>${w}${T('枠')}${n > 1 ? '×2' : ''}</button>`;
    }).join('') + '</div>';
  }
  html += '<table class="horses">';
  for (const h of r.horses) {
    const idx = S.picks.indexOf(h.num);
    const pickable = !closed && !k.waku && !h.scratched;
    html += `<tr class="${pickable ? 'pick' : ''} ${idx >= 0 && !k.waku ? 'sel' : ''} ${h.scratched ? 'scr' : ''}" data-n="${h.num}">
      <td><span class="waku w${h.waku}">${h.waku}</span></td><td class="num">${h.num}</td>
      <td>${esc(h.name)}${h.scratched ? ` <small>${T('取消・除外')}</small>` : ''}<div class="jockey">${esc(h.jockey || '')}</div></td>
      <td class="odds">${h.odds ? h.odds.toFixed(1) : '-'}${h.pop ? `<br><small>${h.pop}${T('番人気')}</small>` : ''}</td>
      <td class="order">${idx >= 0 && !k.waku && k.ordered && k.picks > 1 ? (idx + 1) + T('着') : ''}</td></tr>`;
  }
  html += '</table>';
  if (!closed) {
    const need = k.picks;
    const label = S.picks.length ? S.picks.join(k.ordered ? ' → ' : ' - ') : '';
    const est = (S.kind === 'win' && S.picks.length === 1) ? (() => { const h = r.horses.find((x) => x.num === S.picks[0]); return h && h.odds ? `${T('（今のオッズなら 約')}${money(Math.floor(S.amount * h.odds))}${T('）')}` : ''; })() : '';
    const b = S.meta.bet;
    html += `<div class="slip"><div class="picked">${k.label} ${label || `<span style="color:#7d9786">${k.waku ? T('枠') : T('馬')}${T('を')}${need}${T('つ選んでください')}${k.ordered && need > 1 ? T('（選んだ順が着順）') : ''}</span>`}</div>
      <div class="amount"><input id="amt" type="number" min="${b.min}" step="${b.unit}" value="${S.amount}"><span>${T('円')}</span></div>
      <div class="quick"><button data-a="100">+100</button><button data-a="1000">+1,000</button><button data-a="10000">${T('+1万')}</button><button data-a="100000">${T('+10万')}</button><button data-a="0">${T('クリア')}</button></div>
      <button class="buy" id="buy" ${S.picks.length === need ? '' : 'disabled'}>${money(S.amount)}${T(' 買う')}</button>
      <div class="hint">${T('払戻金は100円あたりの金額で計算。締切は発走の')}${Math.round(b.closeBefore / 60)}${T('分前。')}${est}</div></div>`;
  } else if (!r.result) {
    html += `<div class="card" style="margin-top:10px">${T('締め切りました。結果が出たら、当たった分は自動で銀行に入ります。')}</div>`;
  }
  $('#view').innerHTML = html;
  $('.back').onclick = () => { S.tab = 'races'; S.race = null; refresh(); };
  document.querySelectorAll('.kinds button').forEach((el) => { el.onclick = () => { S.kind = el.dataset.k; S.picks = []; renderRace(); }; });
  document.querySelectorAll('tr.pick').forEach((el) => {
    el.onclick = () => {
      const n = +el.dataset.n, i = S.picks.indexOf(n);
      if (i >= 0) S.picks.splice(i, 1); else if (S.picks.length < k.picks) S.picks.push(n);
      renderRace();
    };
  });
  document.querySelectorAll('.wakugrid button').forEach((el) => {
    el.onclick = () => {
      const w = +el.dataset.w;
      const n = S.picks.filter((p) => p === w).length;
      const alive = r.horses.filter((h) => h.waku === w && !h.scratched).length;
      // 1回目で選ぶ。同じ枠に2頭以上いれば、2回目で「同じ枠どうし」。それ以外は外す
      if (S.picks.length < k.picks && (n === 0 || (n === 1 && alive >= 2))) S.picks.push(w);
      else { const i = S.picks.lastIndexOf(w); if (i >= 0) S.picks.splice(i, 1); }
      S.picks.sort((a, b) => a - b);
      renderRace();
    };
  });
  const amt = $('#amt');
  if (amt) amt.onchange = () => { S.amount = Math.max(0, Math.floor((+amt.value || 0) / 100) * 100); renderRace(); };
  document.querySelectorAll('.quick button').forEach((el) => {
    el.onclick = () => { const a = +el.dataset.a; S.amount = a ? S.amount + a : 0; renderRace(); };
  });
  const buy = $('#buy');
  if (buy) buy.onclick = async () => {
    buy.disabled = true;
    const [ok, msg] = await call('bet', { raceId: r.id, kind: S.kind, picks: S.picks, amount: S.amount });
    toast(msg || (ok ? T('買いました') : T('買えませんでした')), !ok);
    if (ok) { S.picks = []; await loadMeta(); }
    renderRace();
  };
}

function resultBlock(r) {
  const p = (r.result && r.result.payouts) || {};
  let html = '<div class="card"><div class="pay">';
  for (const k of S.meta.kinds) {
    for (const x of (p[k.id] || [])) html += `<div class="k">${k.label}</div><div>${esc(x.combo)}</div><div class="y">${money(x.yen)}</div>`;
  }
  html += '</div>';
  if (r.result && r.result.scratched && r.result.scratched.length) html += `<div class="hint">${T('取消・除外: ')}${r.result.scratched.join(', ')}${T('番（含む馬券は返還）')}</div>`;
  return html + '</div>';
}

// ---------------------------------------------------------------- 自分の馬券
async function renderMine() {
  const [rows] = await call('mine');
  const list = rows || [];
  let html = '';
  if (!list.length) html = `<div class="empty">${T('まだ馬券を買っていません。')}</div>`;
  let won = 0, spent = 0;
  for (const b of list) { spent += b.amount; won += b.payout || 0; }
  if (list.length) html += `<div class="card"><div class="ticket"><div><div class="t2">${T('最近')}${list.length}${T('枚の合計')}</div><div class="t1">${T('購入 ')}${money(spent)}${T(' / 払戻 ')}${money(won)}</div></div></div></div>`;
  for (const b of list) {
    const k = kindOf(b.kind);
    const st = b.status;
    const right = st === 'won' ? `<div class="plus">+${money(b.payout)}</div>` : st === 'refund' ? `<div>${money(b.payout)}${T(' 返還')}</div>` : '';
    html += `<div class="card ticket"><div><div class="t1">${esc(b.race)}</div><div class="t2">${k ? k.label : b.kind} ${esc(b.combo)}${T(' ・ ')}${money(b.amount)}</div></div>
      <div class="r"><span class="badge ${st}">${STATUS[st] || st}</span>${right}</div></div>`;
  }
  $('#view').innerHTML = html;
}

// ---------------------------------------------------------------- 結果
async function renderResults() {
  const races = (S.meta && S.meta.races || []).filter((r) => r.status === 'official').sort((a, b) => b.post - a.post).slice(0, 30);
  let html = liveCard();
  if (!races.length) html += `<div class="empty">${T('まだ確定したレースはありません。')}</div>`;
  for (const r of races) {
    html += `<div class="card race" data-id="${esc(r.id)}"><div class="no">${r.no}R<small>${esc(r.venue)}</small></div>
      <div class="main"><div class="name">${esc(r.name)}</div><div class="sub">${fmtDate(r.date)} ${fmtTime(r.post)}</div></div>${raceBadge(r)}</div>`;
  }
  $('#view').innerHTML = html;
  bindLive();
  document.querySelectorAll('.race').forEach((el) => { el.onclick = () => openRace(el.dataset.id); });
}

// ---------------------------------------------------------------- 管理
async function renderAdmin() {
  const [, st] = await call('admin', 'status');
  const open = (S.meta.races || []).filter((r) => r.status === 'open');
  const feed = st || {};
  let html = `<h3>${T('自動取り込み')}</h3><div class="card">
    ${feed.feedUrl ? (feed.feedOk ? T('動いています') : T('止まっています（') + esc(feed.feedErr || T('取り込み役に届きません')) + T('）')) : T('使っていません')}
    ${feed.feedOk && feed.feedErr ? `<div class="hint">${T('最後のエラー: ')}` + esc(feed.feedErr) + '</div>' : ''}
    <div class="btns"><button class="btn sub" id="refresh">${T('読み直す')}</button></div>
    <div class="hint">${T('止まっているときは、下で手で登録・確定できます。')}</div></div>

    <h3>${T('結果を入れる（発売中・締切のレース）')}</h3><div class="card">
    <label class="f">${T('レース')}<select id="rid">${open.map((r) => `<option value="${esc(r.id)}">${fmtDate(r.date)} ${esc(r.venue)}${r.no}R ${esc(r.name)}</option>`).join('')}</select></label>
    <label class="f">${T('払戻金（1行に「券種 組番 100円あたりの金額」）')}</label><textarea class="f" id="paytext" placeholder="${T('単勝 10 480円 3番人気')}&#10;${T('複勝 10 240円 ...')}&#10;${T('3連単 10-9-16 39,270円 ...')}"></textarea>
    <label class="f">${T('取消・除外の馬番（あれば。例: 3, 12）')}<input id="scr"></label>
    <div class="btns"><button class="btn sub" id="preview">${T('読み取りを確かめる')}</button><button class="btn" id="commit">${T('確定して精算')}</button></div>
    <div id="prev"></div>
    <div class="btns"><button class="btn sub" id="setscr">${T('取消・除外だけ更新')}</button><button class="btn warn" id="cancel">${T('このレースを中止（全額返還）')}</button></div></div>

    <h3>${T('レースを手で登録')}</h3><div class="card">
    <div class="row2"><label class="f">${T('日付')}<input id="ndate" placeholder="20261220"></label><label class="f">${T('発走')}<input id="ntime" placeholder="15:40"></label></div>
    <div class="row2"><label class="f">${T('場')}<input id="nvenue" placeholder="${T('中山')}"></label><label class="f">R<input id="nno" type="number" min="1" max="12" placeholder="11"></label></div>
    <label class="f">${T('レース名')}<input id="nname" placeholder="${T('有馬記念')}"></label>
    <label class="f">${T('出走馬（1行に「馬番 馬名」。取消は名前の後に「取消」）')}</label><textarea class="f" id="nhorses" placeholder="1 ○○○○&#10;2 △△△△"></textarea>
    <div class="btns"><button class="btn" id="add">${T('登録')}</button></div>
    <div class="hint">${T('枠番は頭数から自動で付きます。')}</div></div>`;
  $('#view').innerHTML = html;
  const rid = () => $('#rid') && $('#rid').value;
  $('#refresh').onclick = async () => { const [ok, m] = await call('admin', 'refresh'); toast(m, !ok); setTimeout(() => { loadMeta().then(renderAdmin); }, 1500); };
  $('#preview').onclick = async () => {
    const [ok, d] = await call('admin', 'parseResult', { text: $('#paytext').value, scratched: $('#scr').value });
    if (!ok) { $('#prev').innerHTML = ''; return toast(d, true); }
    $('#prev').innerHTML = resultBlock({ result: d });
  };
  $('#commit').onclick = async () => {
    if (!rid()) return toast(T('レースがありません'), true);
    const [ok, m] = await call('admin', 'setResult', { id: rid(), text: $('#paytext').value, scratched: $('#scr').value });
    toast(m, !ok); if (ok) { await loadMeta(); renderAdmin(); }
  };
  $('#setscr').onclick = async () => { const [ok, m] = await call('admin', 'scratch', { id: rid(), nums: $('#scr').value }); toast(m, !ok); };
  $('#cancel').onclick = async () => {
    if (!rid()) return;
    const b = $('#cancel');
    if (!b.dataset.armed) { b.dataset.armed = '1'; b.textContent = T('もう一度押すと中止します'); return; }
    const [ok, m] = await call('admin', 'cancel', { id: rid() }); toast(m, !ok); if (ok) { await loadMeta(); renderAdmin(); }
  };
  $('#add').onclick = async () => {
    const [ok, m] = await call('admin', 'addRace', { date: $('#ndate').value, time: $('#ntime').value, venue: $('#nvenue').value, no: $('#nno').value, name: $('#nname').value, horses: $('#nhorses').value });
    toast(m, !ok); if (ok) { await loadMeta(); renderAdmin(); }
  };
}

// ---------------------------------------------------------------- 画面の切り替え
async function refresh() {
  document.querySelectorAll('#tabs button').forEach((b) => b.classList.toggle('on', b.dataset.tab === S.tab || (S.tab === 'race' && b.dataset.tab === 'races')));
  if (S.tab === 'race' && S.race) return renderRace();
  if (S.tab === 'mine') return renderMine();
  if (S.tab === 'results') return renderResults();
  if (S.tab === 'admin') return renderAdmin();
  return renderRaces();
}

document.querySelectorAll('#tabs button').forEach((b) => {
  b.onclick = async () => { S.tab = b.dataset.tab; S.race = null; await loadMeta(); refresh(); };
});
$('#close').onclick = () => post('close');
document.addEventListener('keydown', (e) => { if (e.key === 'Escape' && !PHONE) post('close'); });

function applyText() {
  document.documentElement.lang = LANG;
  document.querySelectorAll('[data-t]').forEach((el) => { el.textContent = T(el.dataset.t); });
}

async function show(mode) {
  applyText();
  $('#app').classList.remove('hidden');
  S.tab = mode === 'admin' ? 'admin' : 'races';
  S.race = null;
  await loadMeta();
  refresh();
}

window.addEventListener('message', (e) => {
  const d = e.data || {};
  if (d.type === 'open') { LANG = d.lang || LANG; show(d.mode); }
  else if (d.type === 'close') $('#app').classList.add('hidden');
});

// 締切までの残り時間を更新
setInterval(() => { if (!$('#app').classList.contains('hidden') && (S.tab === 'races')) renderRaces(); }, 30000);

document.body.classList.add(PHONE ? 'phone' : 'window');
if (PHONE) show('races');
