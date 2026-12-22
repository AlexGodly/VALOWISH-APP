// VALOWISH Live (Overwolf add-on): reads VALORANT's live scoreboard through
// Overwolf game events and sends it
//   - to the VALOWISH app on this PC (http://127.0.0.1:47391, never leaves the PC)
//   - to your phone, when you set your live code: a Supabase Realtime broadcast
//     on your private channel. Messages pass through; nothing is stored.
'use strict';

const VALORANT = 21640;
const FEATURES = ['gep_internal', 'me', 'game_info', 'match_info', 'kill', 'death', 'counters'];
const LOCAL = 'http://127.0.0.1:47391';
const SUPABASE = 'https://nbmcwhsxyvpmriyeozvh.supabase.co';
const KEY = 'sb_publishable_ViOtA4xlEHtICam3vvOkbQ_6K_vnjfI';

const state = { round: 0, score: { won: 0, lost: 0 }, phase: '', map: '', mode: '', me: '', match: '', ping: null, scoreboard: {}, roster: {} };
const status = { game: false, features: false, pc: false, phone: false, lastSent: 0, error: '' };
let sendTimer = null, relayAt = 0;

function code() { return (localStorage.getItem('vw_code') || '').trim(); }
function parse(v) { if (typeof v !== 'string') return v; try { return JSON.parse(v); } catch (e) { return v; } }

function payload() {
  const players = Object.values(state.scoreboard).filter(Boolean).map(p => {
    const r = Object.values(state.roster).find(x => x && x.player_id === p.player_id) || {};
    return Object.assign({}, r, p);
  });
  return { v: 1, at: Date.now(), round: state.round, score: state.score, phase: state.phase, map: state.map, mode: state.mode, me: state.me, match: state.match, ping: state.ping, players };
}

function scheduleSend() {
  if (sendTimer) return;
  sendTimer = setTimeout(() => { sendTimer = null; send(); }, 800);
}

async function send(extra) {
  const body = Object.assign(payload(), extra || {});
  status.lastSent = Date.now();
  // This PC.
  try {
    const r = await fetch(LOCAL + '/live', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body) });
    const j = await r.json();
    status.pc = true;
    if (j && j.code && !code()) localStorage.setItem('vw_code', j.code);
  } catch (e) { status.pc = false; }
  // Your phone (at most every 3 seconds).
  const c = code();
  if (c && (Date.now() - relayAt > 3000 || (extra && extra.ended))) {
    relayAt = Date.now();
    try {
      const r = await fetch(SUPABASE + '/realtime/v1/api/broadcast', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', apikey: KEY },
        body: JSON.stringify({ messages: [{ topic: 'vwlive-' + c, event: 'board', payload: body }] })
      });
      status.phone = r.ok;
      status.error = r.ok ? '' : 'Phone relay answered ' + r.status;
    } catch (e) { status.phone = false; status.error = 'Phone relay unreachable'; }
  }
}

function onInfo(info) {
  const i = (info && info.info) || {};
  const mi = i.match_info || {};
  for (const k of Object.keys(mi)) {
    const v = parse(mi[k]);
    if (k.startsWith('scoreboard_')) state.scoreboard[k] = v && typeof v === 'object' && Object.keys(v).length ? v : null;
    else if (k.startsWith('roster_')) state.roster[k] = v && typeof v === 'object' && Object.keys(v).length ? v : null;
    else if (k === 'round_number') state.round = parseInt(v, 10) || state.round;
    else if (k === 'score' && v && typeof v === 'object') state.score = { won: +v.won || 0, lost: +v.lost || 0 };
    else if (k === 'round_phase') state.phase = String(v || '');
    else if (k === 'map') state.map = String(v || '');
    else if (k === 'match_id') state.match = String(v || '');
    else if (k === 'game_mode' && v && typeof v === 'object') state.mode = String(v.mode || '');
  }
  if (i.me && i.me.player_id) state.me = String(i.me.player_id);
  const perf = i.counters || i.performance || {};
  if (perf.ping != null) state.ping = parseInt(perf.ping, 10) || null;
  scheduleSend();
}

function reset() {
  state.round = 0; state.score = { won: 0, lost: 0 }; state.phase = ''; state.scoreboard = {}; state.roster = {}; state.match = '';
}

function onEvents(e) {
  for (const ev of (e && e.events) || []) {
    if (ev.name === 'match_start') { reset(); scheduleSend(); }
    if (ev.name === 'match_end') { send({ ended: true }); setTimeout(reset, 5000); }
  }
}

function setFeatures(tries) {
  overwolf.games.events.setRequiredFeatures(FEATURES, r => {
    status.features = !!(r && r.success);
    if (!status.features && tries < 30) setTimeout(() => setFeatures(tries + 1), 3000);
    if (status.features) overwolf.games.events.getInfo(g => g && g.res && onInfo({ info: g.res }));
  });
}

function onGame(g) {
  const running = !!(g && g.isRunning && Math.floor((g.id || 0) / 10) === VALORANT);
  if (running && !status.game) setFeatures(0);
  if (!running && status.game) { send({ ended: true }); reset(); }
  status.game = running;
}

overwolf.games.events.onInfoUpdates2.addListener(onInfo);
overwolf.games.events.onNewEvents.addListener(onEvents);
overwolf.games.onGameInfoUpdated.addListener(e => onGame(e && e.gameInfo));
overwolf.games.getRunningGameInfo(onGame);

// Hello to VALOWISH on this PC every 30 s (it shows "add-on connected" and gives the live code).
setInterval(() => fetch(LOCAL + '/hello').then(r => r.json()).then(j => { status.pc = true; if (j && j.code && !code()) localStorage.setItem('vw_code', j.code); }).catch(() => { status.pc = false; }), 30000);

// The status window asks for this.
window.vwStatus = () => Object.assign({}, status, { code: code(), players: Object.values(state.scoreboard).filter(Boolean).length, round: state.round });
window.vwSetCode = c => { localStorage.setItem('vw_code', String(c || '').trim().toLowerCase()); send(); };

// The dock button opens the status window.
overwolf.extensions.onAppLaunchTriggered.addListener(() => overwolf.windows.obtainDeclaredWindow('status', w => w && w.window && overwolf.windows.restore(w.window.id)));
