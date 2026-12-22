'use strict';
const $ = id => document.getElementById(id);
let bg = null;
overwolf.windows.getMainWindow && (bg = overwolf.windows.getMainWindow());
overwolf.windows.getCurrentWindow(r => {
  const id = r.window.id;
  $('min').onclick = () => overwolf.windows.minimize(id);
  $('close').onclick = () => overwolf.windows.close(id);
});
function set(id, on, text) { $(id).classList.toggle('on', !!on); $(id + 'T').textContent = text; }
function tick() {
  const s = bg && bg.vwStatus ? bg.vwStatus() : null;
  if (!s) return;
  set('game', s.game, s.game ? 'Running' : 'Not running');
  set('feat', s.features, s.features ? (s.round ? 'Round ' + s.round + ' · ' + s.players + ' players' : 'Ready') : (s.game ? 'Connecting…' : 'Waiting for the game'));
  set('pc', s.pc, s.pc ? 'Connected' : 'Open VALOWISH on this PC');
  set('phone', s.code && s.phone, !s.code ? 'Set your live code' : (s.phone ? 'Relaying' : (s.error || 'Starts with your next match')));
  if (document.activeElement !== $('code') && !$('code').value) $('code').value = s.code || '';
}
$('save').onclick = () => { if (bg && bg.vwSetCode) bg.vwSetCode($('code').value); tick(); };
setInterval(tick, 1000);
tick();
