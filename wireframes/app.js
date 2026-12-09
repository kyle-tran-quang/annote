'use strict';

const $ = (s, r = document) => r.querySelector(s);
const esc = s => String(s).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));

const PROJECT = 'Onboarding redesign';
const PROJECT_SHORT = 'Onboarding';
const FIGMA = 'figma.com/design/EXAMPLE/Onboarding';
const IMG = '~/Annote/Onboarding-redesign/images';   // example path, nothing is written in this wireframe
const HK = '<kbd>⌃</kbd><kbd>⌥</kbd><kbd>Space</kbd>';

// Where an item lives and what it is. These feed the comment that Copy produces.
const frameProps = node => ({ file: 'Onboarding', page: 'Flows', size: '390×844', link: `${FIGMA}?node-id=${node}` });
const buildProps = () => ({ repo: 'onboarding-web', branch: 'single-page-onboarding', files: ['Stepper.tsx', 'Onboarding.tsx', 'onboarding.test.ts'] });

// What the hotkey saves, decided by the frontmost app. "does" is shown before the user presses it.
const SOURCES = {
  figma:    { kind: 'Frame', title: 'Onboarding / Step 2', does: 'the Figma frame you copied a link to', props: () => frameProps('1-3') },
  browser:  { kind: 'Text',  title: 'Guest mode converts better on mobile', does: 'the text you highlighted',
              props: () => ({ site: 'example.com/guest-mode', quote: 'Guest mode converts better on mobile but weakens retention.' }) },
  terminal: { kind: 'Build', title: 'Claude session, 3 files', does: 'your latest Claude session', props: buildProps },
  other:    { kind: 'Image', title: 'Screenshot', does: 'a screenshot of the area you drag', props: () => ({ app: 'Notes', window: 'Untitled', size: '640×420' }) }
};
const APPS = {
  figma:    ['Figma', 'Onboarding.fig', '<div class="canvas"><div class="frame sel">Onboarding / Step 2</div><div class="frame">Step 3</div></div>'],
  browser:  ['Browser', 'guest-mode', '<p>Teams that remove forced sign-up see higher completion. <mark>Guest mode converts better on mobile</mark> but weakens retention.</p>'],
  terminal: ['Terminal', 'onboarding-web', '<pre>$ claude\n&gt; swap the stepper for a single page\n  edited 3 files</pre>'],
  other:    ['Notes', 'Untitled', '<p>Untitled note.</p>']
};
const VIEW_LABEL = { collapsed: 'Collapsed', peek: 'Hover', compose: 'Note card', panel: 'Expanded panel', drop: 'Drag over', nudge: 'Reminder', error: 'Error' };
const ERRORS = {
  perm:    ['Screen recording is off.', 'Open System Settings'],
  figma:   ['Can\'t read this Figma file.', 'Add token'],
  nothing: ['Nothing to save. Copy a Figma frame link first.', null]
};

// Stand-in for System Settings > Desktop & Dock > Hot Corners. The real app reads
// `defaults read com.apple.dock wvous-<tl|tr|bl|br>-corner` and never assumes a corner.
const MAC_ACTIONS = ['Disabled', 'Mission Control', 'Application Windows', 'Desktop', 'Notification Center', 'Launchpad', 'Quick Note', 'Lock Screen', 'Start Screen Saver'];
const CORNERS = { tl: 'Top left', tr: 'Top right', bl: 'Bottom left', br: 'Bottom right' };
const DWELL_MS = 400;       // the pointer must rest in the corner this long, so flinging past it does nothing
const COOLDOWN_MS = 1500;
const TYPING_MS = 2000;     // a corner trigger will not take the keyboard if you typed this recently
let IDLE_MS = 8000;         // an empty note card gives the keyboard back to your app after this long
const DRAFTS = { note: 'draft', panelnote: 'panelDraft', editnote: 'editDraft' };

const seed = () => ({
  mode: 'notch', app: 'figma', view: 'collapsed', tab: 'timeline', editing: null, focus: null, noteFocus: false,
  // Read from this Mac on 2026-12-07: top left, top right and bottom left unset, bottom right set to 14. That 14 is Quick Note is from memory.
  mac: { tl: 'Disabled', tr: 'Disabled', bl: 'Disabled', br: 'Quick Note' },
  corner: 'off', errCorner: 'bl', composeId: null, errorKind: 'perm', nextId: 114, nextInbox: 3,
  draft: '', panelDraft: '', editDraft: '', clip: null,
  entries: [
    { id: 111, kind: 'Image', title: 'Screenshot', why: '', day: 'Mon', props: { app: 'Notes', window: 'Untitled', size: '640×420' } },
    { id: 112, kind: 'Frame', title: 'Onboarding / Step 2', why: 'Moved the button above the fold because users missed it on mobile.', day: 'Tue', props: frameProps('1-2') },
    { id: 113, kind: 'Build', title: 'Claude session, 3 files', why: 'Replaced the stepper with a single page. Fewer drop-offs in the prototype.', day: 'Tue', props: buildProps() }
  ],
  inbox: [
    { id: 'i1', kind: 'Frame', title: 'Onboarding / Step 2', meta: 'Changed 14 minutes ago', props: frameProps('1-2') },
    { id: 'i2', kind: 'Build', title: 'Claude session, 3 files', meta: 'Message: "swap stepper for single page"', props: buildProps() }
  ]
});
let S = seed();
let lastKeyAt = 0;
const timers = {};
const island = $('#island');

/* ---------- the comment: built only from where an item lives and what it is ---------- */

const NOTE_MAX = 280, QUOTE_MAX = 140;   // a copied comment is a few lines, never a paragraph
const oneLine = (s, n) => { const t = String(s).replace(/\s+/g, ' ').trim(); return t.length > n ? t.slice(0, n - 3).trimEnd() + '...' : t; };

function comment(e) {
  const p = e.props || {}, n = '#' + e.id;
  if (e.kind === 'Note') return `${n} Note: ${oneLine(e.why, NOTE_MAX)}`;
  const head = {
    Frame: `${n} Figma frame "${e.title}"${p.size ? ` (${p.size})` : ''}${p.file ? ` in ${p.file}${p.page ? ', page ' + p.page : ''}` : ''}`,
    Text:  `${n} Text from ${p.site || 'a web page'}`,
    Build: `${n} Claude session${p.repo ? ' in ' + p.repo : ''}${p.branch ? ' on ' + p.branch : ''}`,
    Image: p.dropped ? `${n} Image file "${p.dropped}"`
      : `${n} Screenshot of ${p.app || 'an app'}${p.window ? `, window "${p.window}"` : ''}${p.size ? ` (${p.size})` : ''}`
  }[e.kind] || `${n} ${e.kind}: ${e.title}`;
  const lines = [head];
  if (p.link) lines.push(`Link: ${p.link}`);
  if (p.quote) lines.push(`Quote: "${oneLine(p.quote, QUOTE_MAX)}"`);
  if (p.files?.length) lines.push(`Changed: ${p.files.join(', ')}`);
  if (e.kind === 'Frame' || e.kind === 'Image') lines.push(`Image: ${IMG}/${e.id}.png`);
  if (e.why) lines.push(`Note: ${oneLine(e.why, NOTE_MAX)}`);
  return lines.join('\n');
}
function copyText(text, msg = 'Copied') {
  S.clip = { text };
  navigator.clipboard?.writeText(text)?.catch(() => {});   // the real clipboard when the browser allows it
  $('#clipbox').textContent = text;
  toast(msg);
}

/* ---------- state ---------- */

function setView(v) {
  S.view = v;
  clearTimeout(timers.idle); clearTimeout(timers.nudge);
  if (v === 'compose') armIdle(IDLE_MS);
  if (v === 'nudge') timers.nudge = setTimeout(() => { if (S.view === 'nudge') setView('collapsed'); }, 6000);
  render();
}
const composeEntry = () => S.entries.find(e => e.id === S.composeId);
const userAppFocus = () => $('#scratch').focus();
const inIsland = () => island.contains(document.activeElement);

// An empty note card hands the keyboard back after a while. A card with text in it never closes by itself.
function armIdle(ms) {
  clearTimeout(timers.idle);
  if (S.view !== 'compose' || S.draft.trim()) return;
  timers.idle = setTimeout(() => { if (S.view === 'compose' && !S.draft.trim()) closeCompose('idle'); }, ms);
}

function addEntry(fields) {
  const e = { id: S.nextId++, kind: 'Image', title: '', why: '', day: 'Today', props: {}, ...fields };
  S.entries.push(e);
  return e;
}

function capture(appKey = S.app, viaCorner = false) {
  if (S.view === 'compose') return closeCompose('save');   // hotkey while the card is open: keep the note and close
  flushPanelNote();
  const src = SOURCES[appKey] || SOURCES.other;
  const e = addEntry({ kind: src.kind, title: src.title, props: src.props() });   // saved before anything else happens
  S.composeId = e.id; S.draft = '';
  S.noteFocus = !(viaCorner && Date.now() - lastKeyAt < TYPING_MS);   // never grab the keyboard from someone mid-sentence
  S.focus = S.noteFocus ? 'note' : null;
  setView('compose');
}

// save: Return, clicking away, or the hotkey. Text is kept.  skip: Esc. Text is dropped.  idle: timed out while empty.
function closeCompose(mode, copy = false) {
  const e = composeEntry();
  const text = S.draft.trim();
  if (e) {
    if (mode !== 'skip' && text) e.why = text;
    if (copy) copyText(comment(e), 'Saved and copied');
    else toast(mode !== 'skip' && text ? 'Saved with your note' : 'Saved');
  }
  S.draft = ''; S.composeId = null; S.focus = null;
  setView('collapsed');
  userAppFocus();
}
function undo() {
  S.entries = S.entries.filter(e => e.id !== S.composeId);
  S.composeId = null; S.draft = ''; S.focus = null;
  toast('Deleted');
  setView('collapsed');
  userAppFocus();
}

function openPanel(tab, takeFocus = true) {
  flushPanelNote();
  S.tab = tab || (S.inbox.length ? 'inbox' : 'timeline');
  S.editing = null; S.focus = takeFocus ? 'panelnote' : null;
  setView('panel');
}
function addPanelNote() {
  const t = S.panelDraft.trim();
  if (t) addEntry({ kind: 'Note', title: 'Note', why: t });
  S.panelDraft = '';
  return !!t;
}
function flushPanelNote() { if (S.view === 'panel') addPanelNote(); }
function closePanel(keepText) {
  if (keepText) { if (addPanelNote()) toast('Note saved'); } else S.panelDraft = '';
  S.editing = null; S.focus = null;
  setView('collapsed');
  userAppFocus();
}
function settle() { if (S.view === 'compose') closeCompose('save'); else if (S.view === 'panel') closePanel(true); }
function passiveCapture() {
  S.inbox.push({ id: 'i' + S.nextInbox++, kind: 'Frame', title: 'Onboarding / Step 4', meta: 'Changed just now', props: frameProps('1-4') });
  toast('Added to Inbox');
  render();
}

/* ---------- hot corner: the corner list comes from macOS, never from this file ---------- */

const isFree = c => S.mac[c] === 'Disabled';
let cornerCool = 0;
function cornerFire() {
  if (Date.now() < cornerCool) return;
  cornerCool = Date.now() + COOLDOWN_MS;
  if (S.view === 'compose') return;     // a note card is already open
  capture(S.app, true);
}
function setCorner(c) {
  if (c !== 'off' && !isFree(c)) return;   // macOS already uses it
  S.corner = c;
  render();
}
// The user changed System Settings. If that took our corner, turn ours off and say why.
function setMac(c, action) {
  S.mac[c] = action;
  if (S.corner === c && action !== 'Disabled') {
    settle();
    S.corner = 'off'; S.errorKind = 'corner'; S.errCorner = c;
    return setView('error');
  }
  render();
}

/* ---------- summary ---------- */

function digest() {
  const withNote = S.entries.filter(e => e.why);
  return {
    shipped: withNote.filter(e => e.kind === 'Build'),
    decided: withNote.filter(e => e.kind !== 'Build'),
    noNote: S.entries.filter(e => !e.why)
  };
}
const cite = list => list.map(e => '#' + e.id).join(', ');
function summaryMarkdown() {
  const d = digest();
  const line = e => `- ${oneLine(e.why, NOTE_MAX)} (#${e.id}${e.props?.link ? ', ' + e.props.link : ''})`;
  const sec = (h, l) => l.length ? `**${h}**\n${l.map(line).join('\n')}\n\n` : '';
  return `Week 49, ${PROJECT}\n\n${sec('Shipped', d.shipped)}${sec('Decided', d.decided)}` + (d.noNote.length ? `No note: ${cite(d.noNote)}\n` : '');
}

/* ---------- views ---------- */

const doesNow = () => (SOURCES[S.app] || SOURCES.other).does;

function composeHTML() {
  const e = composeEntry(); if (!e) return '';
  const foot = S.noteFocus
    ? '<span><kbd>Return</kbd> save</span><span><kbd>⌘Return</kbd> save and copy</span><span><kbd>Esc</kbd> skip</span>'
    : '<span>Click the note to type.</span>';
  return `<div class="row between"><strong class="trunc">Saved: ${esc(e.title)}</strong>
      <span class="row"><button data-act="copycard">Copy</button><button class="linkbtn" data-act="undo">Undo</button></span></div>
    <input id="note" class="notefield" autocomplete="off" placeholder="Add a note" value="${esc(S.draft)}">
    <div class="foot">${foot}</div>`;
}

function inboxHTML() {
  return S.inbox.map(i => `<div class="entry"><div class="grow"><div>${esc(i.kind)}: ${esc(i.title)}</div><div class="muted">${esc(i.meta)}</div></div>
    <button data-act="accept" data-id="${i.id}">Save</button><button data-act="reject" data-id="${i.id}">Skip</button></div>`).join('');
}
function entryRow(e) {
  const needs = !e.why;
  let top;
  if (S.editing === e.id) top = `<input id="editnote" class="notefield" placeholder="Add a note" value="${esc(S.editDraft)}">`;
  else top = needs ? '<span class="muted">No note</span>' : `<strong>${esc(e.why)}</strong>`;
  const what = e.kind === 'Note' ? 'Note' : `${e.kind}: ${e.title}`;
  const add = needs && S.editing !== e.id ? `<button class="linkbtn" data-act="edit" data-id="${e.id}">Add note</button>` : '';
  return `<div class="entry"><div class="grow">${top}<div class="muted">#${e.id} ${esc(what)}</div></div>${add}<button data-act="copy" data-id="${e.id}">Copy</button></div>`;
}
function timelineHTML() {
  const sorted = [...S.entries].sort((a, b) => b.id - a.id);
  const days = [];
  sorted.forEach(e => { let d = days.find(x => x.day === e.day); if (!d) { d = { day: e.day, items: [] }; days.push(d); } d.items.push(e); });
  return days.map(d => `<div class="day">${esc(d.day)}</div>${d.items.map(entryRow).join('')}`).join('');
}
function summaryHTML() {
  const d = digest();
  const line = (h, l) => l.length ? `<div class="sec"><b>${h}</b><span>${l.map(e => `${esc(e.why)} <span class="cite">#${e.id}</span>`).join('<br>')}</span></div>` : '';
  const none = !d.shipped.length && !d.decided.length ? '<div class="muted pad">No notes yet.</div>' : '';
  return `${line('Shipped', d.shipped)}${line('Decided', d.decided)}${none}${d.noNote.length ? `<div class="sec muted">No note: ${cite(d.noNote)}</div>` : ''}
    <div class="row" style="margin-top:8px"><button data-act="copysummary">Copy</button></div>`;
}
function panelHTML() {
  const inboxN = S.inbox.length;
  if (!inboxN && S.tab === 'inbox') S.tab = 'timeline';
  const tabs = [...(inboxN ? [['inbox', 'Inbox ' + inboxN]] : []), ['timeline', 'Timeline'], ['summary', 'Summary']];
  const body = S.tab === 'inbox' ? inboxHTML() : S.tab === 'summary' ? summaryHTML() : timelineHTML();
  return `<div class="row between head"><strong>${PROJECT}</strong>
      <span class="row">${tabs.map(t => `<button class="${S.tab === t[0] ? 'on' : ''}" data-act="tab" data-v="${t[0]}">${t[1]}</button>`).join('')}</span></div>
    <input id="panelnote" class="notefield" autocomplete="off" placeholder="Add a note" value="${esc(S.panelDraft)}">
    <div class="body">${body}</div>
    <div class="foot"><span>${HK} saves ${doesNow()}</span><span><kbd>Esc</kbd> close</span></div>`;
}

function islandHTML() {
  const inboxN = S.inbox.length;
  switch (S.view) {
    case 'collapsed':
      return S.mode === 'island'
        ? `<div class="pill">${PROJECT_SHORT}${inboxN ? ` <span class="count">${inboxN}</span>` : ''}</div>`
        : `<div class="pill notch">${inboxN ? `<span class="count">${inboxN}</span>` : ''}</div>`;
    case 'peek':
      return `<div class="row between"><strong>${PROJECT}</strong><span class="muted">Click to open</span></div>
        <div class="tip">${HK} saves ${doesNow()}</div>`;
    case 'compose': return composeHTML();
    case 'panel': return panelHTML();
    case 'drop': return `<div class="dropover" data-act="dodrop" title="Click to simulate the drop">Drop to save</div>`;
    case 'nudge': return `<div class="nudge">40 minutes since your last save.
      <div class="muted">${HK} saves what's on screen</div>
      <div class="foot" style="justify-content:center"><button class="linkbtn" data-act="snooze">Snooze</button></div></div>`;
    case 'error': {
      const [msg, btn] = S.errorKind === 'corner'
        ? [`${CORNERS[S.errCorner]} now runs ${S.mac[S.errCorner]} in macOS. Annote's corner is off.`, 'Open System Settings']
        : ERRORS[S.errorKind];
      return `<div class="errbox">${esc(msg)}<div class="row" style="justify-content:center;margin-top:6px">${btn ? `<button data-act="openfix">${btn}</button>` : ''}<button class="linkbtn" data-act="close">Dismiss</button></div></div>`;
    }
  }
  return '';
}

function renderAside() {
  document.querySelectorAll('#seg-mode button').forEach(b => b.classList.toggle('on', b.dataset.mode === S.mode));
  document.querySelectorAll('#seg-app button').forEach(b => b.classList.toggle('on', b.dataset.app === S.app));
  document.querySelectorAll('select[data-mac]').forEach(s => { s.value = S.mac[s.dataset.mac]; });
  $('#seg-corner').innerHTML = ['off', 'tl', 'tr', 'bl', 'br'].map(c => {
    if (c === 'off') return `<button data-corner="off" class="${S.corner === 'off' ? 'on' : ''}">Off</button>`;
    const free = isFree(c);
    return `<button data-corner="${c}" class="${S.corner === c ? 'on' : ''}" ${free ? '' : `disabled title="Used by macOS: ${esc(S.mac[c])}"`}>${CORNERS[c]}${free ? '' : ` (${esc(S.mac[c])})`}</button>`;
  }).join('');
  document.querySelectorAll('.corner').forEach(z => z.classList.toggle('active', z.dataset.corner === S.corner));
}

function render() {
  $('#screen').dataset.mode = S.mode;
  const active = document.activeElement;
  const hadFocus = island.contains(active);
  const keepId = hadFocus && active.id ? active.id : null;
  if (hadFocus && !['compose', 'panel'].includes(S.view)) userAppFocus();
  const [name, bar, html] = APPS[S.app];
  $('#appname').textContent = name; $('#winbar').textContent = bar; $('#winbody').innerHTML = html;
  const v = S.view;
  island.className = 'island ' + (v === 'collapsed' ? 'collapsed' : v === 'peek' ? 'peek' : 'open');
  island.innerHTML = islandHTML();
  $('#viewlabel').textContent = VIEW_LABEL[v];
  renderAside();
  // Typing survives re-renders: put focus back where it was, or on the panel's note field.
  const want = S.focus || (keepId && ['compose', 'panel'].includes(v) ? keepId : null);
  let el = want && document.getElementById(want);
  if (!el && hadFocus && v === 'panel') el = document.getElementById('panelnote');
  if (el) { el.focus(); if (el.setSelectionRange) el.setSelectionRange(el.value.length, el.value.length); }
  S.focus = null;
}

let toastT;
function toast(msg) {
  const t = $('#toast'); t.textContent = msg; t.classList.add('show');
  clearTimeout(toastT); toastT = setTimeout(() => t.classList.remove('show'), 2200);
}

/* ---------- events ---------- */

function act(a, d) {
  switch (a) {
    case 'undo': undo(); break;
    case 'copycard': closeCompose('save', true); break;
    case 'tab': S.tab = d.v; S.editing = null; render(); break;
    case 'accept': {
      const i = S.inbox.find(x => x.id === d.id);
      if (i) { addEntry({ kind: i.kind, title: i.title, props: i.props }); S.inbox = S.inbox.filter(x => x !== i); toast('Saved'); }
      render(); break;
    }
    case 'reject': S.inbox = S.inbox.filter(x => x.id !== d.id); render(); break;
    case 'edit': S.editing = +d.id; S.editDraft = ''; S.focus = 'editnote'; render(); break;
    case 'copy': { const e = S.entries.find(x => x.id === +d.id); if (e) copyText(comment(e)); break; }
    case 'copysummary': copyText(summaryMarkdown()); break;
    case 'snooze': toast('Snoozed for 1 hour'); setView('collapsed'); break;
    case 'openfix': toast('Opens System Settings'); setView('collapsed'); break;
    case 'close': setView('collapsed'); break;
    case 'dodrop': {
      const e = addEntry({ kind: 'Image', title: 'Dropped file', props: { dropped: 'step-2.png' } });
      S.composeId = e.id; S.draft = ''; S.noteFocus = true; S.focus = 'note'; setView('compose'); break;
    }
  }
}

island.addEventListener('click', ev => {
  const b = ev.target.closest('[data-act]');
  if (b) { ev.stopPropagation(); if (!b.disabled) act(b.dataset.act, b.dataset); return; }
  if (S.view === 'collapsed' || S.view === 'peek') openPanel();
});
island.addEventListener('mouseenter', () => {
  if (S.view === 'collapsed') setView('peek');
  if (S.view === 'compose') clearTimeout(timers.idle);
});
island.addEventListener('mouseleave', () => {
  if (S.view === 'peek') setView('collapsed');
  if (S.view === 'compose') armIdle(3000);
});
island.addEventListener('focusin', ev => {
  if (ev.target.id === 'note' && S.view === 'compose' && !S.noteFocus) {
    S.noteFocus = true;
    S.focus = 'note'; render();
  }
});
island.addEventListener('input', ev => {
  const id = ev.target.id, k = DRAFTS[id];
  if (!k) return;
  S[k] = ev.target.value;
  if (id === 'note') (S.draft.trim() ? clearTimeout(timers.idle) : armIdle(IDLE_MS));
});
island.addEventListener('keydown', ev => {
  if (ev.key !== 'Enter') return;
  const id = ev.target.id;
  if (id === 'note') { ev.preventDefault(); closeCompose('save', ev.metaKey); }
  if (id === 'panelnote') { ev.preventDefault(); if (addPanelNote()) { toast('Note saved'); S.tab = 'timeline'; S.focus = 'panelnote'; render(); } }
  if (id === 'editnote') {
    ev.preventDefault();
    const e = S.entries.find(x => x.id === S.editing), t = S.editDraft.trim();
    if (e && t) e.why = t;
    S.editing = null; S.editDraft = ''; S.focus = 'panelnote'; render();
  }
});

// Clicking anywhere on the desktop outside the island ends the card or panel. Typed text is kept.
$('#screen').addEventListener('mousedown', ev => {
  if (island.contains(ev.target)) return;
  settle();
});
// Stand-in for pasting into an agent: the box at the bottom is "your app".
$('#scratch').addEventListener('paste', ev => {
  if (!S.clip) return;
  ev.preventDefault();
  const t = ev.target;
  t.setRangeText(S.clip.text, t.selectionStart, t.selectionEnd, 'end');
});

// Esc only counts while the island has the keyboard. While your app has it, only the hotkeys are ours.
document.addEventListener('keydown', ev => {
  lastKeyAt = Date.now();
  const ca = ev.ctrlKey && ev.altKey;
  if (ca && ev.code === 'Space') { ev.preventDefault(); capture(ev.shiftKey ? 'other' : S.app); return; }
  if (ca && ev.code === 'Enter') { ev.preventDefault(); S.view === 'panel' ? closePanel(true) : openPanel(); return; }
  if (ev.key === 'Escape' && inIsland()) {
    if (S.view === 'compose') { ev.preventDefault(); closeCompose('skip'); }
    else if (S.view === 'panel') {
      ev.preventDefault();
      if (S.editing != null) { S.editing = null; S.focus = 'panelnote'; render(); } else closePanel(false);
    }
  }
}, true);

/* ---------- review controls ---------- */

function jump(j) {
  S.editing = null;
  if (j === 'compose') { if (S.view !== 'compose') capture(); return; }
  if (['collapsed', 'peek', 'drop', 'nudge'].includes(j)) { if (S.view === 'compose') closeCompose('save'); return setView(j); }
  if (['inbox', 'timeline', 'summary'].includes(j)) { if (j === 'inbox' && !S.inbox.length) passiveCapture(); return openPanel(j); }
  if (j === 'err-corner') { S.corner = 'bl'; return setMac('bl', 'Mission Control'); }
  if (j.startsWith('err-')) { S.errorKind = j.slice(4); return setView('error'); }
}
document.querySelectorAll('[data-jump]').forEach(b => b.addEventListener('click', () => jump(b.dataset.jump)));
document.querySelectorAll('#seg-mode button').forEach(b => b.addEventListener('click', () => { S.mode = b.dataset.mode; render(); }));
document.querySelectorAll('#seg-app button').forEach(b => b.addEventListener('click', () => { S.app = b.dataset.app; render(); }));
document.querySelectorAll('[data-do]').forEach(b => b.addEventListener('click', () => {
  const d = b.dataset.do;
  if (d === 'hotkey') capture();
  if (d === 'shot') capture('other');
  if (d === 'toggle') S.view === 'panel' ? closePanel(true) : openPanel();
  if (d === 'passive') passiveCapture();
  if (d === 'corner') { if (S.corner === 'off') toast('Choose a corner first'); else { cornerCool = 0; cornerFire(); } }
  if (d === 'reset') { S = seed(); $('#clipbox').textContent = ''; render(); toast('Reset'); }
}));
document.querySelectorAll('select[data-mac]').forEach(sel => {
  sel.innerHTML = MAC_ACTIONS.map(a => `<option>${a}</option>`).join('');
  sel.addEventListener('change', () => setMac(sel.dataset.mac, sel.value));
});
$('#seg-corner').addEventListener('click', ev => {
  const b = ev.target.closest('button[data-corner]');
  if (b && !b.disabled) setCorner(b.dataset.corner);
});
document.querySelectorAll('.corner').forEach(z => {
  let t;
  z.addEventListener('mouseenter', ev => {
    if (z.dataset.corner !== S.corner || ev.buttons !== 0) return;   // a drag into a corner is not a trigger
    z.classList.add('dwell');
    t = setTimeout(() => { z.classList.remove('dwell'); cornerFire(); }, DWELL_MS);
  });
  z.addEventListener('mouseleave', () => { clearTimeout(t); z.classList.remove('dwell'); });
});

render();
