import {
  EditorView, keymap, lineNumbers, highlightActiveLine, highlightActiveLineGutter,
  drawSelection, dropCursor, highlightSpecialChars, placeholder,
} from '@codemirror/view';
import { EditorState } from '@codemirror/state';
import { defaultKeymap, history, historyKeymap, indentWithTab } from '@codemirror/commands';
import { markdown, markdownLanguage } from '@codemirror/lang-markdown';
import { languages } from '@codemirror/language-data';
import { syntaxHighlighting, HighlightStyle, bracketMatching, indentOnInput } from '@codemirror/language';
import { searchKeymap, highlightSelectionMatches } from '@codemirror/search';
import { tags } from '@lezer/highlight';

import MarkdownIt from 'markdown-it';
import taskLists from 'markdown-it-task-lists';
import footnote from 'markdown-it-footnote';
import hljs from 'highlight.js/lib/common';
import mermaid from 'mermaid';

import DEMO from './demo.js';

/* ============================================================
   Helpers
   ============================================================ */

const $ = (sel) => document.querySelector(sel);
const hasNative = !!(window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.native);

function post(msg) {
  if (hasNative) {
    try { window.webkit.messageHandlers.native.postMessage(msg); } catch (e) { console.warn('post failed', e); }
  }
}

function lsGet(key, fallback) {
  try { return localStorage.getItem(key) ?? fallback; } catch (e) { return fallback; }
}
function lsSet(key, value) {
  try { localStorage.setItem(key, value); } catch (e) { /* ignore */ }
}

function escapeHtml(s) {
  return String(s).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
}

const numberFmt = new Intl.NumberFormat('tr-TR');

const PLAIN_TEXT_RE = /\.(txt|text)$/i;
function isPlainName(name) { return PLAIN_TEXT_RE.test(String(name || '')); }
const EXPORT_BASE_RE = /\.(md|markdown|mdown|mkd|mkdn|txt|text)$/i;

/* ============================================================
   DOM
   ============================================================ */

const editorPane = $('#editor-pane');
const previewPane = $('#preview-pane');
const previewEl = $('#preview');
const workspace = $('#workspace');
const docTitle = $('#doc-title');
const dirtyDot = $('#dirty-dot');
const statsEl = $('#stats');
const saveStateEl = $('#save-state');
const toastEl = $('#toast');
const dropOverlay = $('#drop-overlay');
const modeBtns = Array.from(document.querySelectorAll('#mode-switch button'));
const themeBtn = $('#btn-theme');
const exportBtn = $('#btn-export');
const exportPdfBtn = $('#btn-export-pdf');
const saveBtn = $('#btn-save');
const divider = $('#divider');

/* ============================================================
   Theme
   ============================================================ */

const media = window.matchMedia('(prefers-color-scheme: dark)');
let theme = lsGet('peach.theme', 'auto'); // auto | light | dark

function resolvedTheme() {
  if (theme === 'auto') return media.matches ? 'dark' : 'light';
  return theme;
}

function applyTheme(rerender = true) {
  const resolved = resolvedTheme();
  const changed = document.documentElement.dataset.theme !== resolved;
  document.documentElement.dataset.theme = resolved;
  if (changed && rerender) {
    mermaidCache.clear();
    mermaidInit();
    renderPreview();
  }
}

function cycleTheme() {
  theme = theme === 'auto' ? 'light' : theme === 'light' ? 'dark' : 'auto';
  lsSet('peach.theme', theme);
  applyTheme(true);
  toast('Tema: ' + (theme === 'auto' ? 'Otomatik' : theme === 'light' ? 'Açık' : 'Koyu'));
  syncThemeButton();
}

function syncThemeButton() {
  themeBtn.title = 'Tema: ' + (theme === 'auto' ? 'Otomatik' : theme === 'light' ? 'Açık' : 'Koyu') + ' (⇧⌘L)';
  themeBtn.dataset.theme = theme;
}

media.addEventListener('change', () => { if (theme === 'auto') applyTheme(true); });

/* ============================================================
   Markdown → HTML
   ============================================================ */

const TR_MAP = { 'ı': 'i', 'İ': 'i', 'ş': 's', 'Ş': 's', 'ğ': 'g', 'Ğ': 'g', 'ü': 'u', 'Ü': 'u', 'ö': 'o', 'Ö': 'o', 'ç': 'c', 'Ç': 'c' };

function slugify(text) {
  let s = String(text);
  for (const [k, v] of Object.entries(TR_MAP)) s = s.split(k).join(v);
  return s.toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '')
    .replace(/[^\p{L}\p{N}\s_-]/gu, '')
    .trim().replace(/[\s_]+/g, '-').replace(/-+/g, '-');
}

const CALLOUT_RE = /^\[!([A-Za-z][\w-]*)\]([+-])?[ \t]*([^\n]*)(?:\n|$)/;
const CALLOUT_ICONS = {
  note: '📝', info: 'ℹ️', abstract: '📋', summary: '📋', tldr: '📋',
  tip: '💡', hint: '💡', important: '❗',
  success: '✅', check: '✅', done: '✅',
  warning: '⚠️', caution: '⚠️', attention: '⚠️',
  question: '❓', help: '❓', faq: '❓',
  danger: '🚨', error: '⛔', failure: '❌', fail: '❌', missing: '❌', bug: '🐛',
  example: '📌', quote: '💬', cite: '💬', todo: '☑️',
  _default: '📝',
};

const md = new MarkdownIt({
  html: true,
  linkify: true,
  typographer: true,
  breaks: false,
});

md.use(taskLists, { enabled: false, label: false });
md.use(footnote);

/* --- wikilinks: [[Note]] or [[Note|label]] --- */

md.inline.ruler.before('link', 'wikilink', (state, silent) => {
  const start = state.pos;
  const src = state.src;
  if (src.charCodeAt(start) !== 0x5B || src.charCodeAt(start + 1) !== 0x5B) return false;
  const end = src.indexOf(']]', start + 2);
  if (end === -1) return false;
  const inner = src.slice(start + 2, end);
  if (!inner || inner.includes('\n') || inner.includes('[') || inner.includes(']')) return false;
  if (!silent) {
    const [target, alias] = inner.split('|');
    const token = state.push('wikilink', 'a', 0);
    token.meta = { target: target.trim(), label: (alias || target).trim() };
  }
  state.pos = end + 2;
  return true;
});

md.renderer.rules.wikilink = (tokens, idx) => {
  const { target, label } = tokens[idx].meta;
  return `<a class="wikilink" href="#" data-target="${escapeHtml(target)}">${escapeHtml(label)}</a>`;
};

/* --- callouts: > [!TYPE] Title --- */

md.core.ruler.after('inline', 'callouts', (state) => {
  const tokens = state.tokens;
  for (let i = 0; i < tokens.length; i++) {
    if (tokens[i].type !== 'blockquote_open') continue;
    let depth = 0;
    let inlineIdx = -1;
    let closeIdx = -1;
    for (let j = i; j < tokens.length; j++) {
      const t = tokens[j].type;
      if (t === 'blockquote_open') depth++;
      else if (t === 'blockquote_close') {
        depth--;
        if (depth === 0) { closeIdx = j; break; }
      } else if (t === 'inline' && depth === 1 && inlineIdx === -1) {
        inlineIdx = j;
      }
    }
    if (inlineIdx === -1 || closeIdx === -1) continue;
    const inline = tokens[inlineIdx];
    const m = CALLOUT_RE.exec(inline.content);
    if (!m) continue;
    const type = m[1].toLowerCase();
    const title = m[3].trim() || (type.charAt(0).toUpperCase() + type.slice(1));
    tokens[i].meta = Object.assign({}, tokens[i].meta, { callout: { type, title } });
    tokens[closeIdx].meta = Object.assign({}, tokens[closeIdx].meta, { calloutClose: true });
    inline.content = inline.content.slice(m[0].length);
    stripInlinePrefix(inline, m[0].length);
  }
});

// Remove the `[!TYPE] Title\n` prefix from the already-parsed inline children.
function stripInlinePrefix(inline, count) {
  if (!inline.children) return;
  const out = [];
  let remaining = count;
  for (const t of inline.children) {
    if (remaining <= 0) { out.push(t); continue; }
    if (t.type === 'text' || t.type === 'code_inline' || t.type === 'html_inline') {
      if (t.content.length <= remaining) { remaining -= t.content.length; continue; }
      t.content = t.content.slice(remaining);
      remaining = 0;
      out.push(t);
    } else if (t.type === 'softbreak' || t.type === 'hardbreak') {
      remaining -= 1;
      continue;
    } else {
      remaining = 0;
      out.push(t);
    }
  }
  inline.children = out;
}

const defaultBlockquoteOpen = md.renderer.rules.blockquote_open ||
  ((tokens, idx, options, env, self) => self.renderToken(tokens, idx, options));
const defaultBlockquoteClose = md.renderer.rules.blockquote_close ||
  ((tokens, idx, options, env, self) => self.renderToken(tokens, idx, options));

md.renderer.rules.blockquote_open = (tokens, idx, options, env, self) => {
  const c = tokens[idx].meta && tokens[idx].meta.callout;
  if (c) {
    const icon = CALLOUT_ICONS[c.type] || CALLOUT_ICONS._default;
    return `<div class="callout callout-${escapeHtml(c.type)}"><div class="callout-title"><span class="callout-icon">${icon}</span><span>${escapeHtml(c.title)}</span></div><blockquote>`;
  }
  return defaultBlockquoteOpen(tokens, idx, options, env, self);
};

md.renderer.rules.blockquote_close = (tokens, idx, options, env, self) => {
  if (tokens[idx].meta && tokens[idx].meta.calloutClose) return '</blockquote></div>';
  return defaultBlockquoteClose(tokens, idx, options, env, self);
};

/* --- heading ids + anchor links --- */

md.core.ruler.after('callouts', 'heading_ids', (state) => {
  const used = new Map();
  const tokens = state.tokens;
  for (let i = 0; i < tokens.length; i++) {
    if (tokens[i].type !== 'heading_open') continue;
    const inline = tokens[i + 1];
    if (!inline || inline.type !== 'inline') continue;
    const plain = (inline.children || [])
      .filter((t) => t.type === 'text' || t.type === 'code_inline' || t.type === 'html_inline' && !t.content.includes('<a class="heading-anchor"'))
      .map((t) => t.content).join('');
    let slug = slugify(plain) || 'bolum';
    const n = used.get(slug) || 0;
    used.set(slug, n + 1);
    if (n) slug = `${slug}-${n}`;
    tokens[i].attrSet('id', slug);
    if (inline.children) {
      const a = new state.Token('html_inline', '', 0);
      a.content = `<a class="heading-anchor" href="#${slug}" aria-label="Başlık bağlantısı">#</a>`;
      inline.children.push(a);
    }
  }
});

/* --- code highlighting + mermaid fences --- */

function highlightCode(str, lang) {
  if (lang && hljs.getLanguage(lang)) {
    try {
      return `<pre class="hljs"><code class="language-${escapeHtml(lang)}">${hljs.highlight(str, { language: lang, ignoreIllegals: true }).value}</code></pre>`;
    } catch (e) { /* fall through */ }
  }
  return `<pre class="hljs"><code>${md.utils.escapeHtml(str)}</code></pre>`;
}

md.renderer.rules.fence = (tokens, idx) => {
  const token = tokens[idx];
  const info = token.info ? token.info.trim().split(/\s+/g)[0] : '';
  if (info === 'mermaid') {
    return `<div class="mermaid">${md.utils.escapeHtml(token.content)}</div>`;
  }
  return highlightCode(token.content, info);
};

/* ============================================================
   Mermaid
   ============================================================ */

let mermaidSeq = 0;
const mermaidCache = new Map();

function mermaidInit() {
  const dark = resolvedTheme() === 'dark';
  const vars = dark ? {
    darkMode: true, background: '#221d1f',
    primaryColor: '#3a2830', primaryTextColor: '#f0e9e4', primaryBorderColor: '#ff8e72',
    secondaryColor: '#2c2326', secondaryTextColor: '#f0e9e4', secondaryBorderColor: '#463b40',
    tertiaryColor: '#1b1719', tertiaryTextColor: '#f0e9e4', tertiaryBorderColor: '#332b2e',
    lineColor: '#b39a94', textColor: '#f0e9e4', edgeLabelBackground: '#221d1f',
    clusterBkg: '#1b1719', clusterBorder: '#332b2e',
    noteBkgColor: '#3d3320', noteTextColor: '#f0e9e4', noteBorderColor: '#8a733f',
    actorBkg: '#3a2830', actorBorder: '#ff8e72', actorTextColor: '#f0e9e4',
    signalColor: '#b39a94', signalTextColor: '#f0e9e4',
    labelBoxBkgColor: '#3a2830', labelBoxBorderColor: '#ff8e72', labelTextColor: '#f0e9e4', loopTextColor: '#f0e9e4',
    activationBkgColor: '#4a3038', activationBorderColor: '#ff8e72', sequenceNumberColor: '#231f1c',
  } : {
    darkMode: false, background: '#f7f0e7',
    primaryColor: '#ffe4d8', primaryTextColor: '#231f1c', primaryBorderColor: '#d9472f',
    secondaryColor: '#f5ece2', secondaryTextColor: '#231f1c', secondaryBorderColor: '#dccab9',
    tertiaryColor: '#ffffff', tertiaryTextColor: '#231f1c', tertiaryBorderColor: '#ecdfd2',
    lineColor: '#8c7a72', textColor: '#231f1c', edgeLabelBackground: '#f7f0e7',
    clusterBkg: '#fbf5ee', clusterBorder: '#ecdfd2',
    noteBkgColor: '#fff3c4', noteTextColor: '#231f1c', noteBorderColor: '#e2c56b',
    actorBkg: '#ffe4d8', actorBorder: '#d9472f', actorTextColor: '#231f1c',
    signalColor: '#8c7a72', signalTextColor: '#231f1c',
    labelBoxBkgColor: '#ffe4d8', labelBoxBorderColor: '#d9472f', labelTextColor: '#231f1c', loopTextColor: '#231f1c',
    activationBkgColor: '#ffd5c4', activationBorderColor: '#d9472f', sequenceNumberColor: '#ffffff',
  };
  mermaid.initialize({
    startOnLoad: false,
    securityLevel: 'strict',
    theme: 'base',
    fontFamily: '-apple-system, BlinkMacSystemFont, "SF Pro Text", "Helvetica Neue", sans-serif',
    flowchart: { curve: 'basis', padding: 14, useMaxWidth: true },
    sequence: { useMaxWidth: true },
    gantt: { useMaxWidth: true },
    themeVariables: vars,
  });
}

async function renderMermaid(root) {
  const nodes = Array.from(root.querySelectorAll('.mermaid'));
  if (!nodes.length) return;
  const todo = [];
  for (const n of nodes) {
    const code = n.textContent;
    if (!code.trim()) { n.remove(); continue; }
    const cached = mermaidCache.get(code);
    if (cached) {
      n.innerHTML = cached;
      n.setAttribute('data-processed', 'true');
    } else {
      n.id = 'mmd-' + (++mermaidSeq);
      todo.push([n, code]);
    }
  }
  if (!todo.length) return;
  try {
    await mermaid.run({ nodes: todo.map((t) => t[0]), suppressErrors: true });
  } catch (e) {
    console.warn('[peach] mermaid:', e);
  }
  for (const [n, code] of todo) {
    const svg = n.querySelector('svg');
    if (svg) {
      n.setAttribute('data-processed', 'true');
      mermaidCache.set(code, n.innerHTML);
    } else {
      n.classList.add('mermaid-error');
      n.setAttribute('data-processed', 'true');
      n.textContent = 'Mermaid diyagramı çizilemedi:\n' + code.trim().slice(0, 400);
    }
  }
}

/* ============================================================
   CodeMirror editor
   ============================================================ */

const mdHighlight = HighlightStyle.define([
  // code tokens (inside fenced blocks)
  { tag: [tags.keyword, tags.controlKeyword, tags.moduleKeyword, tags.operatorKeyword, tags.definitionKeyword, tags.tagName], class: 'cm-tok-kw' },
  { tag: [tags.string, tags.special(tags.string), tags.regexp, tags.character, tags.attributeValue], class: 'cm-tok-str' },
  { tag: [tags.comment, tags.lineComment, tags.blockComment, tags.docComment], class: 'cm-tok-com' },
  { tag: [tags.number, tags.integer, tags.float, tags.bool, tags.null, tags.atom, tags.unit], class: 'cm-tok-num' },
  { tag: [tags.typeName, tags.className, tags.namespace, tags.standard(tags.name)], class: 'cm-tok-type' },
  { tag: [tags.propertyName, tags.attributeName, tags.constant(tags.name)], class: 'cm-tok-attr' },
  { tag: [tags.function(tags.variableName), tags.function(tags.propertyName), tags.macroName], class: 'cm-tok-fn' },
  { tag: [tags.operator, tags.punctuation, tags.bracket, tags.separator, tags.angleBracket], class: 'cm-tok-op' },
  { tag: [tags.meta, tags.annotation], class: 'cm-tok-meta' },
  // markdown tokens
  { tag: tags.strong, class: 'cm-strong' },
  { tag: tags.emphasis, class: 'cm-em' },
  { tag: tags.strikethrough, class: 'cm-strike' },
  { tag: tags.link, class: 'cm-link' },
  { tag: tags.url, class: 'cm-url' },
  { tag: tags.monospace, class: 'cm-mono' },
  { tag: tags.quote, class: 'cm-quote' },
  { tag: tags.list, class: 'cm-list' },
  { tag: tags.contentSeparator, class: 'cm-hr' },
  { tag: tags.processingInstruction, class: 'cm-meta' },
  { tag: tags.labelName, class: 'cm-label' },
  { tag: tags.heading1, class: 'cm-h1' },
  { tag: tags.heading2, class: 'cm-h2' },
  { tag: tags.heading3, class: 'cm-h3' },
  { tag: tags.heading4, class: 'cm-h4' },
  { tag: tags.heading5, class: 'cm-h5' },
  { tag: tags.heading6, class: 'cm-h6' },
]);

const editorTheme = EditorView.theme({
  '&': { height: '100%', backgroundColor: 'var(--bg)', color: 'var(--text)', fontSize: '14px' },
  '.cm-scroller': { fontFamily: 'var(--mono)', lineHeight: '1.72', overflow: 'auto' },
  '.cm-content': { padding: '30px 22px 170px 6px', caretColor: 'var(--accent)' },
  '.cm-line': { padding: '0 10px' },
  '.cm-gutters': { backgroundColor: 'var(--bg)', color: 'var(--text-3)', border: 'none', paddingLeft: '14px' },
  '.cm-lineNumbers .cm-gutterElement': { padding: '0 8px 0 4px', minWidth: '26px', fontSize: '11.5px' },
  '.cm-activeLine': { backgroundColor: 'var(--active-line)', borderRadius: '4px' },
  '.cm-activeLineGutter': { backgroundColor: 'transparent', color: 'var(--text-2)' },
  '.cm-selectionBackground, &.cm-focused > .cm-scroller > .cm-selectionLayer .cm-selectionBackground, .cm-content ::selection': { backgroundColor: 'var(--selection) !important' },
  '.cm-cursor, .cm-dropCursor': { borderLeftColor: 'var(--accent)' },
  '.cm-placeholder': { color: 'var(--text-3)', fontStyle: 'italic' },
  '.cm-searchMatch': { backgroundColor: 'color-mix(in srgb, #facc15 38%, transparent)', borderRadius: '3px' },
  '.cm-searchMatch.cm-searchMatch-selected': { backgroundColor: 'color-mix(in srgb, #facc15 68%, transparent)' },
  '.cm-panels': { backgroundColor: 'var(--bg-subtle)', color: 'var(--text)' },
  '.cm-panels.cm-panels-top': { borderBottom: '1px solid var(--border)' },
  '.cm-panels.cm-panels-bottom': { borderTop: '1px solid var(--border)' },
  '.cm-textfield': { backgroundColor: 'var(--bg-elev)', color: 'var(--text)', border: '1px solid var(--border-strong)', borderRadius: '6px' },
  '.cm-button': { backgroundImage: 'none', backgroundColor: 'var(--bg-elev)', color: 'var(--text)', border: '1px solid var(--border-strong)', borderRadius: '6px', cursor: 'default' },
  '.cm-tooltip': { backgroundColor: 'var(--bg-elev)', border: '1px solid var(--border)', borderRadius: '8px', boxShadow: 'var(--shadow)', color: 'var(--text)' },
}, { dark: false });

function createState(content, plain = false) {
  const languageExt = plain ? [] : [
    markdown({ base: markdownLanguage, codeLanguages: languages }),
    syntaxHighlighting(mdHighlight),
  ];
  return EditorState.create({
    doc: content,
    extensions: [
      lineNumbers(),
      highlightActiveLineGutter(),
      highlightSpecialChars(),
      history(),
      drawSelection(),
      dropCursor(),
      EditorState.allowMultipleSelections.of(true),
      indentOnInput(),
      bracketMatching(),
      highlightActiveLine(),
      highlightSelectionMatches(),
      EditorView.lineWrapping,
      ...languageExt,
      keymap.of([...defaultKeymap, ...historyKeymap, ...searchKeymap, indentWithTab]),
      editorTheme,
      EditorView.contentAttributes.of({ spellcheck: 'false', autocorrect: 'off', autocapitalize: 'off' }),
      EditorView.updateListener.of((u) => { if (u.docChanged) onDocChanged(); }),
      placeholder(plain ? 'Metin yazmaya başla…' : 'Markdown yazmaya başla…'),
    ],
  });
}

const view = new EditorView({
  parent: $('#editor'),
  state: createState(''),
});

/* ============================================================
   Document state
   ============================================================ */

const doc = { path: null, name: 'Yeni Belge.md', dir: null, plain: false };
let baseline = '';
let pendingSave = null;
let dirtyNow = false;
let metaTimer = null;
let renderTimer = null;

function welcomeHTML() {
  return `
  <div class="welcome">
    <div class="w-mark">🍑</div>
    <h1>Merhaba, ben Peach.</h1>
    <p class="lead">Markdown ve metin dosyalarını aç, yaz; anında güzel bir sayfaya dönüşsün. PDF'leri oku, belgelerini PDF olarak dışa aktar.</p>
    <div class="hints">
      <div class="hint"><span>Dosya aç</span><span class="keys"><kbd>⌘</kbd><kbd>O</kbd></span></div>
      <div class="hint"><span>Kaydet</span><span class="keys"><kbd>⌘</kbd><kbd>S</kbd></span></div>
      <div class="hint"><span>Görünümü değiştir</span><span class="keys"><kbd>⌘</kbd><kbd>1</kbd> <kbd>2</kbd> <kbd>3</kbd></span></div>
      <div class="hint"><span>Temayı değiştir</span><span class="keys"><kbd>⇧</kbd><kbd>⌘</kbd><kbd>L</kbd></span></div>
      <div class="hint"><span>HTML olarak dışa aktar</span><span class="keys"><kbd>⇧</kbd><kbd>⌘</kbd><kbd>E</kbd></span></div>
      <div class="hint"><span>PDF olarak dışa aktar</span><span class="keys"><kbd>⇧</kbd><kbd>⌘</kbd><kbd>P</kbd></span></div>
      <div class="hint"><span>Yeni belge</span><span class="keys"><kbd>⌘</kbd><kbd>N</kbd></span></div>
      <div class="hint"><span>Yeni metin belgesi (.txt)</span><span class="keys"><kbd>⌥</kbd><kbd>⌘</kbd><kbd>N</kbd></span></div>
    </div>
    <p class="w-foot">Bir .md, .txt veya .pdf dosyasını bu pencereye sürükleyip bırakabilirsin.</p>
  </div>`;
}


function scheduleRender() {
  clearTimeout(renderTimer);
  renderTimer = setTimeout(renderPreview, 130);
}

async function renderPreview() {
  const src = view.state.doc.toString();
  if (!src.trim()) {
    previewEl.innerHTML = welcomeHTML();
    return;
  }
  if (doc.plain) {
    previewEl.innerHTML = `<pre class="plain-text">${escapeHtml(src)}</pre>`;
    return;
  }
  previewEl.innerHTML = md.render(src);
  await renderMermaid(previewEl);
}

function onDocChanged() {
  scheduleRender();
  clearTimeout(metaTimer);
  metaTimer = setTimeout(() => updateMeta(false), 120);
}

function updateStats(text) {
  const words = text.trim() ? text.trim().split(/\s+/).length : 0;
  const chars = text.length;
  const minutes = words ? Math.max(1, Math.round(words / 200)) : 0;
  statsEl.innerHTML = `${numberFmt.format(words)} kelime<span class="dot">·</span>${numberFmt.format(chars)} karakter<span class="dot">·</span>~${minutes} dk okuma`;
}

function updateDirtyUI() {
  dirtyDot.classList.toggle('show', dirtyNow);
  if (dirtyNow) {
    saveStateEl.textContent = 'Kaydedilmedi';
  } else if (doc.path) {
    saveStateEl.innerHTML = '<span class="saved-check">✓</span> Kaydedildi';
  } else {
    saveStateEl.textContent = 'Yeni belge';
  }
}

function updateMeta(force) {
  const text = view.state.doc.toString();
  const dirty = text !== baseline;
  if (dirty !== dirtyNow || force) {
    dirtyNow = dirty;
    updateDirtyUI();
    post({ type: 'change', dirty });
  }
  updateStats(text);
}

function loadDocument(payload) {
  const p = payload || {};
  doc.path = p.path || null;
  doc.name = p.name || 'Yeni Belge.md';
  doc.dir = p.dir || null;
  doc.plain = p.plain === true || isPlainName(doc.name);
  const content = typeof p.content === 'string' ? p.content : '';
  clearTimeout(renderTimer);
  view.setState(createState(content, doc.plain));
  view.scrollDOM.scrollTop = 0;
  baseline = content;
  pendingSave = null;
  dirtyNow = false;
  docTitle.textContent = doc.name;
  docTitle.title = doc.path || doc.name;
  previewPane.scrollTop = 0;
  updateMeta(true);
  renderPreview();
  try { view.focus(); } catch (e) { /* ignore */ }
}

function newDocument(name) {
  const n = (typeof name === 'string' && name.trim()) ? name.trim() : 'Yeni Belge.md';
  loadDocument({ path: null, name: n, dir: null, content: '' });
}

function requestSave(saveAs) {
  pendingSave = view.state.doc.toString();
  post({ type: 'save', content: pendingSave, saveAs: !!saveAs, name: doc.name });
}

function onSaved(p) {
  if (p && p.path) doc.path = p.path;
  if (p && p.name) doc.name = p.name;
  if (p && typeof p.dir === 'string') doc.dir = p.dir;
  const plainNow = isPlainName(doc.name);
  let formatChanged = false;
  if (plainNow !== doc.plain) {
    doc.plain = plainNow;
    const content = view.state.doc.toString();
    view.setState(createState(content, doc.plain));
    baseline = content;
    pendingSave = null;
    formatChanged = true;
  }
  if (pendingSave !== null) {
    baseline = pendingSave;
    pendingSave = null;
  }
  docTitle.textContent = doc.name;
  docTitle.title = doc.path || doc.name;
  const dirty = view.state.doc.toString() !== baseline;
  dirtyNow = dirty;
  updateDirtyUI();
  post({ type: 'change', dirty });
  if (formatChanged) renderPreview();
  toast('Kaydedildi');
}

function buildExportHTML(title) {
  const css = document.getElementById('preview-styles').textContent;
  const body = previewEl.innerHTML;
  return `<!doctype html>
<html lang="tr" data-theme="${resolvedTheme()}">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${escapeHtml(title)}</title>
<style>${css}
html, body { height: auto; background: var(--bg); }
body { margin: 0; }
.peach-export { max-width: 820px; margin: 0 auto; padding: 56px 28px 110px; }
</style>
</head>
<body>
<article class="markdown-body peach-export">
${body}
</article>
</body>
</html>`;
}

const PRINT_CSS = `
@page { size: A4; margin: 15mm 14mm 17mm; }
html, body { height: auto; background: #fff !important; }
body { margin: 0; }
html, body, .peach-print, .peach-print * { -webkit-print-color-adjust: exact; print-color-adjust: exact; }
.peach-print { max-width: none; margin: 0; padding: 0; font-family: "Helvetica Neue", Helvetica, Arial, sans-serif; font-size: 11pt; line-height: 1.68; }
.peach-print h1 { font-size: 1.85em; margin: 0 0 .5em; }
.peach-print h2 { font-size: 1.36em; }
.peach-print h1, .peach-print h2, .peach-print h3, .peach-print h4, .peach-print h5, .peach-print h6 { font-family: "Helvetica Neue", Helvetica, Arial, sans-serif; letter-spacing: -.012em; break-after: avoid; page-break-after: avoid; }
.peach-print .heading-anchor { display: none !important; }
.peach-print pre, .peach-print table, .peach-print .callout, .peach-print .mermaid, .peach-print blockquote, .peach-print img, .peach-print .task-list-item, .peach-print tr { break-inside: avoid; page-break-inside: avoid; }
.peach-print pre { white-space: pre-wrap; word-break: break-word; overflow: visible; box-shadow: none; font-size: 9.5pt; line-height: 1.55; }
.peach-print table { display: table; width: 100%; overflow: visible; font-size: .9em; }
.peach-print th { white-space: normal; }
.peach-print img { max-width: 100%; }
.peach-print .mermaid { background: #f8f2ea; overflow: visible; }
.peach-print .mermaid svg { max-width: 100%; height: auto; }
.peach-print a { color: #b83a24; }
.peach-print pre.plain-text { margin: 0; padding: 0; background: transparent; border: 0; border-radius: 0; color: var(--text); font-family: var(--mono); font-size: 10pt; line-height: 1.65; white-space: pre-wrap; overflow-wrap: anywhere; }
`;

function buildPrintHTML(title) {
  const css = document.getElementById('preview-styles').textContent;
  const body = previewEl.innerHTML;
  return `<!doctype html>
<html lang="tr" data-theme="light">
<head>
<meta charset="utf-8">
<title>${escapeHtml(title)}</title>
<style>${css}</style>
<style>${PRINT_CSS}</style>
</head>
<body>
<article class="markdown-body peach-print">
${body}
</article>
</body>
</html>`;
}

async function prepareExport() {
  clearTimeout(renderTimer);
  await renderPreview();
}

function exportBaseName() {
  return doc.name.replace(EXPORT_BASE_RE, '') || 'belge';
}

async function exportHTML() {
  const src = view.state.doc.toString();
  if (!src.trim()) { toast('Dışa aktarılacak içerik yok'); return; }
  await prepareExport();
  const base = exportBaseName();
  const html = buildExportHTML(base);
  post({ type: 'export', html, name: base + '.html' });
}

async function exportPDF() {
  const src = view.state.doc.toString();
  if (!src.trim()) { toast('Dışa aktarılacak içerik yok'); return; }
  await prepareExport();
  const base = exportBaseName();
  const html = buildPrintHTML(base);
  post({ type: 'exportPDF', html, name: base + '.pdf' });
}

/* ============================================================
   View modes, split divider, scroll sync
   ============================================================ */

let mode = lsGet('peach.mode', 'split');
let splitRatio = parseFloat(lsGet('peach.split', '0.5')) || 0.5;

function applySplit(r) {
  splitRatio = Math.min(0.8, Math.max(0.2, r));
  if (mode === 'split') {
    editorPane.style.flex = `0 0 ${(splitRatio * 100).toFixed(2)}%`;
    previewPane.style.flex = '1 1 0';
  }
}

function setMode(next, remember = true) {
  mode = ['edit', 'split', 'preview'].includes(next) ? next : 'split';
  workspace.dataset.mode = mode;
  modeBtns.forEach((b) => b.classList.toggle('active', b.dataset.mode === mode));
  if (remember) lsSet('peach.mode', mode);
  if (mode === 'split') applySplit(splitRatio);
  else { editorPane.style.flex = ''; previewPane.style.flex = ''; }
  requestAnimationFrame(() => {
    try { view.requestMeasure(); } catch (e) { /* ignore */ }
    if (mode !== 'edit') renderPreview();
    if (mode !== 'preview') view.focus();
  });
}

let suppressScroll = { editor: 0, preview: 0 };
function syncScroll(from) {
  if (mode !== 'split') return;
  const to = from === 'editor' ? 'preview' : 'editor';
  const now = performance.now();
  if (now < suppressScroll[from]) return;
  const src = from === 'editor' ? view.scrollDOM : previewPane;
  const dst = from === 'editor' ? previewPane : view.scrollDOM;
  const maxSrc = src.scrollHeight - src.clientHeight;
  const maxDst = dst.scrollHeight - dst.clientHeight;
  if (maxSrc <= 0 || maxDst <= 0) return;
  suppressScroll[to] = now + 120;
  dst.scrollTop = (src.scrollTop / maxSrc) * maxDst;
}
view.scrollDOM.addEventListener('scroll', () => syncScroll('editor'), { passive: true });
previewPane.addEventListener('scroll', () => syncScroll('preview'), { passive: true });

let dragging = false;
divider.addEventListener('mousedown', (e) => {
  if (e.button !== 0) return;
  dragging = true;
  document.body.classList.add('resizing');
  e.preventDefault();
});
window.addEventListener('mousemove', (e) => {
  if (!dragging) return;
  const rect = workspace.getBoundingClientRect();
  applySplit((e.clientX - rect.left) / rect.width);
});
window.addEventListener('mouseup', () => {
  if (!dragging) return;
  dragging = false;
  document.body.classList.remove('resizing');
  lsSet('peach.split', String(splitRatio));
  try { view.requestMeasure(); } catch (err) { /* ignore */ }
});

/* ============================================================
   Preview interactions
   ============================================================ */

previewEl.addEventListener('click', (e) => {
  const a = e.target.closest('a');
  if (!a) return;
  e.preventDefault();
  const wiki = a.dataset ? a.dataset.target : null;
  const href = a.getAttribute('href') || '';
  if (wiki) { post({ type: 'openWiki', target: wiki, dir: doc.dir }); return; }
  if (href.startsWith('#')) {
    const id = href.slice(1);
    const el = previewEl.querySelector('[id="' + id.replace(/"/g, '\\"') + '"]');
    if (el) el.scrollIntoView({ behavior: 'smooth', block: 'start' });
    return;
  }
  if (/^(https?:|mailto:)/i.test(href)) { post({ type: 'openExternal', href }); return; }
  post({ type: 'openRelative', href, dir: doc.dir });
});

/* ============================================================
   Toast, overlay, buttons
   ============================================================ */

let toastTimer = null;
function toast(message) {
  toastEl.textContent = message;
  toastEl.classList.add('show');
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => toastEl.classList.remove('show'), 1700);
}

function setDragOverlay(show) {
  dropOverlay.classList.toggle('show', !!show);
}

modeBtns.forEach((b) => b.addEventListener('click', () => setMode(b.dataset.mode)));
themeBtn.addEventListener('click', cycleTheme);
exportBtn.addEventListener('click', exportHTML);
exportPdfBtn.addEventListener('click', exportPDF);
saveBtn.addEventListener('click', () => requestSave(false));

/* ============================================================
   Boot
   ============================================================ */

syncThemeButton();
mermaidInit();
setMode(mode, false);
document.documentElement.dataset.theme = resolvedTheme();
updateMeta(true);
renderPreview();

window.peach = {
  loadDocument,
  newDocument,
  requestSave,
  saved: onSaved,
  exportHTML,
  exportPDF,
  setMode,
  cycleTheme,
  setDragOverlay,
  focusEditor: () => { try { view.focus(); } catch (e) { /* ignore */ } },
  getContent: () => view.state.doc.toString(),
  toast: (m) => toast(typeof m === 'string' ? m : (m && m.message) || ''),
};

post({ type: 'ready' });

if (location.hash === '#demo' && !hasNative) {
  loadDocument({ path: null, name: 'Peach Demo.md', dir: null, content: DEMO });
}
