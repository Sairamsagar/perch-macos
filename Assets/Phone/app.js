'use strict';
const main = document.getElementById('main'), link = document.getElementById('link');
let state = null, version = '', open = '', busy = false, failures = 0, timer = 0, waiting = false, shownIds = '', steady = 0;
const drafts = {};
const standalone = matchMedia('(display-mode: standalone)').matches || navigator.standalone === true;
const apple = /iPhone|iPad/.test(navigator.userAgent) || (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1);
function el(tag, props, ...kids) {
  const e = document.createElement(tag);
  for (const k in props || {}) {
    if (k === 'on') e.addEventListener('click', props.on);
    else if (k === 'class') e.className = props[k];
    else e[k] = props[k];
  }
  for (const k of kids.flat()) if (k !== null && k !== undefined && k !== false) e.append(k);
  return e;
}
async function call(path, body) {
  const r = await fetch(path, body === undefined ? { credentials: 'same-origin' } : { method: 'POST', credentials: 'same-origin', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body) });
  if (r.status === 204) return null;
  const data = await r.json().catch(() => ({}));
  if (!r.ok) { const e = new Error(data.error || 'Something went wrong.'); e.status = r.status; throw e; }
  if (path.startsWith('/api/state')) version = r.headers.get('X-Version') || '';
  return data;
}
async function load() {
  clearTimeout(timer);
  if (!document.hidden) {
    try { const next = await call('/api/state?v=' + version); failures = 0; link.textContent = ''; if (next) { state = next; draw(); } }
    catch (e) {
      if (e.status === 401) { state = null; version = ''; pairing(); return; }
      if (e.status) { main.replaceChildren(el('p', { class: 'warn', textContent: e.message })); version = ''; }
      else { failures++; link.textContent = 'Can’t reach your Mac'; }
    }
  }
  timer = setTimeout(load, Math.min(30000, 3000 * Math.pow(2, failures)));
}
// Coming back must not clear a code being typed.
document.addEventListener('visibilitychange', () => { if (!document.hidden && !main.querySelector('.code')) load(); });
function name() { return apple ? (/iPad/.test(navigator.userAgent) ? 'iPad' : 'iPhone') : /Android/.test(navigator.userAgent) ? 'Android phone' : 'Browser'; }
function pairing(message) {
  const given = location.hash.slice(1);
  const code = el('input', { class: 'code', autocomplete: 'off', autocapitalize: 'characters', spellcheck: false, maxLength: 9, value: given, ariaLabel: 'Pairing code' });
  const note = el('p', { class: 'warn', textContent: message || '' });
  const button = el('button', {
    class: 'go', textContent: 'Pair this phone', on: async () => {
      button.disabled = true;
      try { await call('/api/pair', { code: code.value, name: name() }); history.replaceState(null, '', '/'); load(); }
      catch (e) { note.textContent = e.message; button.disabled = false; }
    }
  });
  main.replaceChildren(el('div', { class: 'card' }, el('div', { class: 'name', textContent: 'Pair this phone' }),
    el('p', { class: 'hint', textContent: 'Type the code shown in Quindeo’s settings on your Mac.' }),
    apple && !standalone && el('p', { class: 'hint', textContent: 'For alerts, first tap Share, then Add to Home Screen, and pair from the Quindeo icon.' }), code, note, el('div', { class: 'row' }, button)));
}
function ago(t) { const s = Math.max(0, Date.now() / 1000 - t); return s < 60 ? 'now' : s < 3600 ? Math.floor(s / 60) + ' min' : s < 86400 ? Math.floor(s / 3600) + ' h' : Math.floor(s / 86400) + ' d'; }
async function act(button, path, body, after) {
  if (busy) return;
  busy = true; button.disabled = true;
  try { const r = await call(path, body); if (after) after(r); version = ''; busy = false; load(); }
  catch (e) { busy = false; button.disabled = false; alert(e.status ? e.message : 'Your Mac did not answer. Check whether it arrived before you try again.'); if (e.status === 409) { version = ''; load(); } }
}
function request(r) {
  const d = drafts[r.id] || (drafts[r.id] = { values: {}, note: null }), kids = [];
  const project = r.folder.split('/').filter(Boolean).pop() || r.folder;
  kids.push(el('div', { class: 'top' }, el('b', { textContent: project }), el('span', { class: 'needs', textContent: r.agent + ' needs you' })), el('div', { class: 'name', textContent: r.name }), el('div', { class: 'place', textContent: r.folder }));
  if (r.questions.length) {
    for (const q of r.questions) {
      kids.push(el('div', { class: 'text', textContent: q.text }));
      const own = el('input', { value: d.values[q.id] || '', placeholder: 'Your answer', ariaLabel: q.text });
      own.addEventListener('input', () => { d.values[q.id] = own.value; });
      for (const o of q.options) {
        const pick = el('input', { type: 'radio', name: r.id + q.id, checked: d.values[q.id] === o });
        pick.addEventListener('change', () => { d.values[q.id] = o; own.value = o; });
        kids.push(el('label', {}, pick, el('span', { textContent: o })));
      }
      kids.push(own);
    }
  } else if (r.edits.length) {
    for (const f of r.edits) {
      const box = el('pre', {});
      for (const [k, t] of f.lines) box.append(el('span', { class: k === '+' ? 'add' : k === '-' ? 'del' : k === '~' ? 'gap' : '', textContent: (k === '~' ? '⋯' : k + ' ' + t) + '\n' }));
      kids.push(el('div', { class: 'text', textContent: f.path + '  +' + f.added + ' −' + f.removed }), box);
    }
    kids.push(el('details', {}, el('summary', { textContent: 'Full request' }), el('pre', { textContent: r.details })));
  } else kids.push(el('pre', { textContent: r.details }));
  if (!r.whole) kids.push(el('p', { class: 'warn', textContent: 'This is too long to show in full here. Read and allow it on your Mac.' }));
  const no = el('button', { textContent: 'Deny', on: () => act(no, '/api/answer', { id: r.id, yes: false, note: d.note || '' }) });
  const yes = el('button', { class: 'go', textContent: r.questions.length ? 'Send answer' : r.allow, disabled: !r.whole, on: () => Date.now() > steady && act(yes, '/api/answer', { id: r.id, yes: true, values: d.values }) });
  if (r.canNote) {
    const note = el('textarea', { value: d.note || '', placeholder: 'Tell the agent why, or what to do instead', ariaLabel: 'Note to the agent', hidden: d.note === null });
    note.addEventListener('input', () => { d.note = note.value; });
    const more = el('button', { class: 'quiet', textContent: 'Deny with a note…', hidden: d.note !== null, on: () => { d.note = ''; note.hidden = false; more.hidden = true; note.focus(); } });
    kids.push(more, note);
  }
  kids.push(el('div', { class: 'row' }, no, yes));
  return el('section', { class: 'card need' }, kids);
}
function session(s) {
  const shown = open === s.id, where = s.agent + (s.host ? ' on ' + s.host : '');
  const mark = s.status === 'Working' ? el('span', { class: 'working', textContent: 'Working' }) : s.status === 'Needs you' ? el('span', { class: 'needs', textContent: 'Needs you' }) : el('span', { textContent: ago(s.time) });
  const kids = [el('button', { class: 'open', ariaExpanded: String(shown), on: () => { open = shown ? '' : s.id; draw(); } }, el('div', { class: 'top' }, el('span', {}, el('b', { textContent: s.project }), ' ' + where), mark), el('div', { class: 'title', textContent: s.title }))];
  if (shown) {
    if (s.last) kids.push(el('div', { class: 'text', textContent: s.last }));
    if (s.queued) kids.push(el('p', { class: 'hint', textContent: s.queued + (s.queued === 1 ? ' message waits' : ' messages wait') + ' for this turn to end.' }));
    if (s.reply) {
      const box = el('textarea', { value: drafts[s.id] || '', placeholder: s.status === 'Working' ? 'Send when this turn ends' : 'Reply', ariaLabel: 'Reply' });
      box.addEventListener('input', () => { drafts[s.id] = box.value; });
      const send = el('button', { class: 'go', textContent: s.status === 'Working' ? 'Queue' : 'Send', on: () => { if (box.value.trim()) act(send, '/api/reply', { session: s.id, text: box.value }, () => { delete drafts[s.id]; }); } });
      kids.push(box, el('div', { class: 'row' }, send));
    } else kids.push(el('p', { class: 'hint', textContent: 'This session can’t take replies from Quindeo.' }));
  }
  return el('section', { class: 'card' }, kids);
}
function draw() {
  const typing = document.activeElement;
  // New activity must not close the keyboard in the middle of a sentence.
  if (typing && typing.isConnected && main.contains(typing) && /^(TEXTAREA|INPUT)$/.test(typing.tagName) && typing.type !== 'radio') {
    if (!waiting) { waiting = true; typing.addEventListener('blur', () => setTimeout(() => { waiting = false; if (state) draw(); }, 500), { once: true }); }
    return;
  }
  // A request that just moved under the finger can't be allowed by that tap.
  const ids = state.requests.map(r => r.id).join();
  if (ids !== shownIds) { shownIds = ids; steady = Date.now() + 700; }
  const y = scrollY, kids = [];
  kids.push(el('h2', { textContent: state.requests.length ? 'Needs you' : 'Nothing needs you' }), state.requests.map(request));
  kids.push(el('h2', { textContent: 'Sessions' }), state.sessions.length ? state.sessions.map(session) : el('p', { class: 'hint', textContent: 'No recent sessions.' }));
  kids.push(settings());
  main.replaceChildren(...kids.flat());
  scrollTo(0, y);
}
function settings() {
  const kids = [], can = 'serviceWorker' in navigator && 'PushManager' in window && 'Notification' in window;
  if (can) { const b = el('button', { class: 'quiet', textContent: state.alerts ? 'Turn alerts off' : 'Turn alerts on', on: () => alerts(b) }); kids.push(b); }
  else if (apple && !standalone) kids.push(el('p', { class: 'hint', textContent: 'For alerts, tap Share, then Add to Home Screen, open Quindeo from there and pair again.' }));
  const u = el('button', { class: 'quiet', textContent: 'Unpair this phone', on: () => { if (confirm('Unpair this phone?')) act(u, '/api/unpair', {}); } });
  kids.push(u);
  return el('div', { class: 'row' }, kids);
}
async function alerts(button) {
  button.disabled = true;
  try {
    const reg = await navigator.serviceWorker.register('/sw.js'); await navigator.serviceWorker.ready;
    const old = await reg.pushManager.getSubscription();
    if (state.alerts) { if (old) await old.unsubscribe(); await call('/api/alerts', {}); }
    else {
      if (await Notification.requestPermission() !== 'granted') throw new Error('Allow notifications for Quindeo in your phone’s settings.');
      if (old) await old.unsubscribe();
      const raw = atob(state.key.replace(/-/g, '+').replace(/_/g, '/')), key = Uint8Array.from(raw, c => c.charCodeAt(0));
      const sub = (await reg.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: key })).toJSON();
      await call('/api/alerts', { endpoint: sub.endpoint, key: sub.keys.p256dh, auth: sub.keys.auth });
    }
    version = ''; load();
  } catch (e) { alert(e.message); }
  button.disabled = false;
}
load();
