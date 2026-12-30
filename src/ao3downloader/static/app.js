'use strict';

/* ------------------------------------------------------------------------- *
 *  Constants & tiny helpers
 * ------------------------------------------------------------------------- */

const GENERIC_TAG_KINDS = ['fandom', 'character', 'relationship', 'freeform'];
const SCALAR_FILTER_FIELDS = [
  'query', 'title', 'creators', 'revised_at', 'complete', 'crossover', 'word_count',
  'words_from', 'words_to', 'date_from', 'date_to', 'language_id', 'rating_id', 'hits',
  'kudos_count', 'comments_count', 'bookmarks_count', 'sort_column', 'sort_direction', 'format',
  'reading_status',
];
const LIST_FILTER_FIELDS = [
  'fandom_names', 'character_names', 'relationship_names', 'freeform_names', 'other_tag_names',
  'excluded_tag_names', 'exclude_fandom_names', 'exclude_character_names',
  'exclude_relationship_names', 'exclude_freeform_names', 'archive_warning_ids',
  'exclude_archive_warning_ids', 'category_ids', 'exclude_category_ids', 'exclude_rating_ids',
  'fandom_ids', 'character_ids', 'relationship_ids', 'freeform_ids', 'exclude_fandom_ids',
  'exclude_character_ids', 'exclude_relationship_ids', 'exclude_freeform_ids',
  'genre_names', 'exclude_genre_names',
];

const READING_STATUSES = [
  { value: '', label: 'All' },
  { value: 'unread', label: 'Unread' },
  { value: 'reading', label: 'Reading' },
  { value: 'finished', label: 'Finished' },
];

const FORMAT_DESCRIPTIONS = {
  html: 'Web page (official AO3 HTML or full-work fallback)',
  epub: 'EPUB e-book',
  pdf: 'PDF document',
  mobi: 'Kindle (legacy MOBI)',
  azw3: 'Kindle (AZW3)',
};

const LIBRARY_SORT_COLUMNS = [
  { value: '_score', label: 'Last updated' },
  { value: 'downloaded_at', label: 'Last downloaded' },
  { value: 'last_read', label: 'Last read' },
  { value: 'title_to_sort_on', label: 'Title' },
  { value: 'authors_to_sort_on', label: 'Author' },
  { value: 'fandom', label: 'Fandom' },
  { value: 'revised_at', label: 'Date updated' },
  { value: 'created_at', label: 'Date posted' },
  { value: 'word_count', label: 'Word count' },
  { value: 'chapters', label: 'Chapters' },
  { value: 'hits', label: 'Hits' },
  { value: 'kudos_count', label: 'Kudos' },
  { value: 'comments_count', label: 'Comments' },
  { value: 'bookmarks_count', label: 'Bookmarks' },
];

const ICONS = {
  search: '<svg class="icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="11" cy="11" r="7"/><path d="m20 20-3.5-3.5"/></svg>',
  filter: '<svg class="icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M4 6h16M7 12h10M10 18h4"/></svg>',
  download: '<svg class="icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M12 3v12"/><path d="m7 10 5 5 5-5"/><path d="M5 21h14"/></svg>',
  external: '<svg class="icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M15 3h6v6"/><path d="M10 14 21 3"/><path d="M18 13v6a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2h6"/></svg>',
  refresh: '<svg class="icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M21 12a9 9 0 0 1-15.5 6.3L3 16"/><path d="M3 21v-5h5"/><path d="M3 12a9 9 0 0 1 15.5-6.3L21 8"/><path d="M21 3v5h-5"/></svg>',
  trash: '<svg class="icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M3 6h18"/><path d="M8 6V4h8v2"/><path d="M19 6l-1 14H6L5 6"/><path d="M10 11v6M14 11v6"/></svg>',
  link: '<svg class="icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M10 13a5 5 0 0 0 7.1.1l3-3a5 5 0 0 0-7.1-7.1l-1.5 1.5"/><path d="M14 11a5 5 0 0 0-7.1-.1l-3 3A5 5 0 0 0 11 21l1.5-1.5"/></svg>',
  book: '<svg class="icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M4 19.5v-15A2.5 2.5 0 0 1 6.5 2H20v20H6.5a2.5 2.5 0 0 1 0-5H20"/></svg>',
  queue: '<svg class="icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M12 3v12"/><path d="m7 10 5 5 5-5"/><path d="M5 21h14"/></svg>',
  alert: '<svg class="icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M12 9v4"/><path d="M12 17h.01"/><path d="M10.3 3.7 1.8 18a2 2 0 0 0 1.7 3h17a2 2 0 0 0 1.7-3L13.7 3.7a2 2 0 0 0-3.4 0z"/></svg>',
  save: '<svg class="icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M6 3h12v18l-6-4-6 4z"/></svg>',
  check: '<svg class="icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="m5 12 4.5 4.5L19 7"/></svg>',
};

function esc(value) {
  return String(value ?? '').replace(/[&<>"']/g, (ch) => ({
    '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;',
  })[ch]);
}

function fmtNum(value) {
  if (value === null || value === undefined || value === '') return '—';
  const n = Number(value);
  return Number.isFinite(n) ? n.toLocaleString() : esc(value);
}

function fmtBytes(bytes) {
  const n = Number(bytes);
  if (!Number.isFinite(n)) return '—';
  if (n < 1024) return `${n} B`;
  if (n < 1024 * 1024) return `${(n / 1024).toFixed(1)} KB`;
  if (n < 1024 * 1024 * 1024) return `${(n / (1024 * 1024)).toFixed(1)} MB`;
  return `${(n / (1024 * 1024 * 1024)).toFixed(1)} GB`;
}

function fmtDate(value) {
  if (!value) return '—';
  const str = String(value);
  let date = null;
  if (/^\d{4}-\d{2}-\d{2}$/.test(str)) {
    date = new Date(`${str}T00:00:00`);
  } else {
    date = new Date(str);
  }
  if (!date || Number.isNaN(date.getTime())) return esc(str);
  const opts = /^\d{4}-\d{2}-\d{2}$/.test(str)
    ? { year: 'numeric', month: 'short', day: 'numeric' }
    : { year: 'numeric', month: 'short', day: 'numeric', hour: '2-digit', minute: '2-digit' };
  return date.toLocaleString(undefined, opts);
}

function fmtChapters(work) {
  const cur = work.chapters_current;
  const total = work.chapters_total;
  if (cur === null || cur === undefined) return '—';
  if (total === null || total === undefined) return `${cur}/?`;
  return `${cur}/${total}`;
}

function fmtDateTimeShort(iso) {
  if (!iso) return '—';
  const date = new Date(iso);
  if (Number.isNaN(date.getTime())) return esc(iso);
  return date.toLocaleString(undefined, {
    month: 'short', day: 'numeric', hour: '2-digit', minute: '2-digit',
  });
}

function emptyFilters() {
  const f = {};
  for (const key of SCALAR_FILTER_FIELDS) f[key] = '';
  f.single_chapter = false;
  f.source = '';
  f.page = 1;
  for (const key of LIST_FILTER_FIELDS) f[key] = [];
  return f;
}

function normalizeFilters(raw) {
  const f = emptyFilters();
  if (!raw || typeof raw !== 'object') return f;
  if (raw.source) f.source = String(raw.source).trim().toLowerCase();
  for (const key of SCALAR_FILTER_FIELDS) {
    const value = raw[key];
    if (value !== null && value !== undefined && value !== '') f[key] = String(value).trim();
  }
  if (!f.rating_id && raw.rating_ids) {
    const value = Array.isArray(raw.rating_ids) ? raw.rating_ids[0] : raw.rating_ids;
    if (value) f.rating_id = String(value).trim();
  }
  f.single_chapter = raw.single_chapter === true || ['1', 'true', 'yes', 'on', 't'].includes(String(raw.single_chapter).toLowerCase());
  for (const key of LIST_FILTER_FIELDS) {
    let value = raw[key];
    if (value === null || value === undefined || value === '') continue;
    if (typeof value === 'string') value = value.split(',');
    if (!Array.isArray(value)) value = [value];
    const items = [];
    for (const item of value) {
      const text = String(item ?? '').trim();
      if (text && !items.includes(text)) items.push(text);
    }
    f[key] = items;
  }
  const page = Number(raw.page);
  f.page = Number.isFinite(page) && page >= 1 ? Math.floor(page) : 1;
  return f;
}

function countActiveFilters(filters) {
  const f = normalizeFilters(filters);
  let count = 0;
  for (const key of SCALAR_FILTER_FIELDS) {
    if (!['sort_column', 'sort_direction', 'page', 'format'].includes(key) && f[key]) count += 1;
  }
  if (f.single_chapter) count += 1;
  for (const key of LIST_FILTER_FIELDS) if (f[key].length) count += 1;
  return count;
}

function emptyFFNFilters() {
  return {
    source: 'ffn',
    query: '',
    category_id: '',
    category_path: '',
    fandom_names: [],
    match: 'any',
    genres: [],
    exclude_genres: [],
    language_id: '',
    rating: '',
    status: '',
    words: '',
    sort: '',
    character_ids: [],
    format_filter: 'any',
    page: 1,
  };
}

function normalizeFFNFilters(raw) {
  const f = emptyFFNFilters();
  if (!raw || typeof raw !== 'object') return f;
  for (const key of ['query', 'category_id', 'category_path', 'match', 'language_id', 'rating', 'status', 'words', 'sort', 'format_filter']) {
    if (raw[key] !== null && raw[key] !== undefined && raw[key] !== '') f[key] = String(raw[key]).trim();
  }
  if (!['any', 'title', 'summary'].includes(f.match)) f.match = 'any';
  if (!['any', 'crossovers', 'no_crossovers'].includes(f.format_filter)) f.format_filter = 'any';
  for (const key of ['fandom_names', 'genres', 'exclude_genres', 'character_ids']) {
    let value = raw[key];
    if (value === null || value === undefined || value === '') continue;
    if (typeof value === 'string') value = value.split(',');
    if (!Array.isArray(value)) value = [value];
    const items = [];
    for (const item of value) {
      const text = String(item ?? '').trim();
      if (text && !items.includes(text)) items.push(text);
    }
    f[key] = items;
  }
  const page = Number(raw.page);
  f.page = Number.isFinite(page) && page >= 1 ? Math.floor(page) : 1;
  return f;
}

function countFFNFilters(filters) {
  const f = normalizeFFNFilters(filters);
  let count = 0;
  if (f.query) count += 1;
  if (f.category_id) count += 1;
  if (f.category_path) count += 1;
  if (f.match && f.match !== 'any') count += 1;
  if (f.language_id) count += 1;
  if (f.rating) count += 1;
  if (f.status) count += 1;
  if (f.words) count += 1;
  if (f.sort) count += 1;
  if (f.format_filter && f.format_filter !== 'any') count += 1;
  for (const key of ['fandom_names', 'genres', 'exclude_genres', 'character_ids']) if (f[key].length) count += 1;
  return count;
}

function emptyWattpadFilters() {
  return {
    source: 'wattpad',
    query: '',
    category_id: '',
    page: 1,
  };
}

function normalizeWattpadFilters(raw) {
  const f = emptyWattpadFilters();
  if (!raw || typeof raw !== 'object') return f;
  f.query = String(raw.query ?? raw.keywords ?? '').trim();
  let category = raw.category_id ?? raw.category ?? raw.categoryid ?? '';
  if (Array.isArray(category)) category = category[0] ?? '';
  f.category_id = String(category ?? '').trim();
  const page = Number(raw.page);
  f.page = Number.isFinite(page) && page >= 1 ? Math.floor(page) : 1;
  return f;
}

function countWattpadFilters(filters) {
  const f = normalizeWattpadFilters(filters);
  let count = 0;
  if (f.query) count += 1;
  if (f.category_id) count += 1;
  return count;
}

function emptySearchFilters(source) {
  const id = String(source || 'ao3').toLowerCase();
  if (id === 'ffn') return emptyFFNFilters();
  if (id === 'wattpad') return emptyWattpadFilters();
  return emptyFilters();
}

function normalizeSearchFilters(source, raw) {
  const id = String(source || 'ao3').toLowerCase();
  if (id === 'ffn') return normalizeFFNFilters(raw);
  if (id === 'wattpad') return normalizeWattpadFilters(raw);
  return normalizeFilters(raw);
}

function countSearchFilters(source, filters) {
  const id = String(source || 'ao3').toLowerCase();
  if (id === 'ffn') return countFFNFilters(filters);
  if (id === 'wattpad') return countWattpadFilters(filters);
  return countActiveFilters(filters);
}

function isActiveJob(job) {
  return job.status === 'queued' || job.status === 'running';
}

function isPendingJob(job) {
  return job.status === 'queued' || job.status === 'running' || job.status === 'paused';
}

function sourceList() {
  const sources = (state.meta && state.meta.sources) || [];
  if (sources.length) return sources;
  return [{
    id: 'ao3',
    name: 'Archive of Our Own',
    enabled: true,
    formats: (state.meta && state.meta.formats) || ['html', 'epub', 'pdf', 'mobi', 'azw3'],
  }];
}

function sourceInfo(source) {
  const id = String(source || 'ao3').toLowerCase();
  return sourceList().find((entry) => entry.id === id) || null;
}

function enabledSources() {
  return sourceList().filter((entry) => entry.enabled !== false);
}

function sourceLabel(source) {
  const id = String(source || 'ao3').toLowerCase();
  const info = sourceInfo(id);
  if (id === 'ffn') return 'FanFiction.Net';
  if (id === 'wattpad') return 'Wattpad';
  if (id === 'local') return 'Local';
  return (info && info.name) || 'AO3';
}

function sourceButtonLabel(source) {
  const id = String(source || 'ao3').toLowerCase();
  if (id === 'ffn') return 'FanFiction.Net';
  if (id === 'wattpad') return 'Wattpad';
  if (id === 'ao3') return 'AO3';
  return sourceLabel(id);
}

function sourceBadge(source) {
  const id = String(source || 'ao3').toLowerCase();
  if (id === 'ffn') return '<span class="badge badge-outline source-badge" title="FanFiction.Net">FFN</span>';
  if (id === 'wattpad') return '<span class="badge badge-outline source-badge" title="Wattpad">WP</span>';
  if (id === 'ao3') return '<span class="badge badge-outline source-badge" title="Archive of Our Own">AO3</span>';
  return '';
}

function sourceFormats(source) {
  const id = String(source || 'ao3').toLowerCase();
  const info = sourceInfo(id);
  if (info && Array.isArray(info.formats) && info.formats.length) return info.formats;
  return ['ffn', 'wattpad'].includes(id) ? ['html'] : ((state.meta && state.meta.formats) || ['html', 'epub', 'pdf', 'mobi', 'azw3']);
}

function sourceDefaults(source) {
  const id = String(source || 'ao3').toLowerCase();
  const info = sourceInfo(id);
  return {
    formats: sourceFormats(id),
    bulkLimit: info?.bulk_limit ?? state.meta?.bulk_limit ?? 50,
    bulkMax: info?.bulk_max ?? state.meta?.bulk_max ?? 200,
    bulkCollectMax: info?.bulk_collect_max ?? state.meta?.bulk_collect_max ?? 10000,
    minInterval: info?.min_interval ?? state.meta?.min_interval ?? 5,
  };
}

function readerHref(workOrId, source = null) {
  let id = workOrId;
  let src = source;
  if (workOrId && typeof workOrId === 'object') {
    id = workOrId.id;
    src = workOrId.source || src || 'ao3';
  }
  src = String(src || 'ao3').toLowerCase();
  return src === 'ao3' ? `#/read/${id}` : `#/read/${src}/${id}`;
}

function libraryWorkApi(source, id, suffix = '') {
  const src = String(source || 'ao3').toLowerCase();
  return src === 'ao3'
    ? `/api/library/works/${id}${suffix}`
    : `/api/library/works/${src}/${id}${suffix}`;
}

function libraryWorkKey(work) {
  return `${String(work.source || 'ao3').toLowerCase()}:${work.id}`;
}

function parseLibraryWorkKey(key) {
  const text = String(key || '');
  const idx = text.indexOf(':');
  if (idx < 0) return { source: 'ao3', id: Number(text) };
  return { source: text.slice(0, idx), id: Number(text.slice(idx + 1)) };
}

/* ------------------------------------------------------------------------- *
 *  API, notifications, modal
 * ------------------------------------------------------------------------- */

async function api(path, { method = 'GET', body, params, signal } = {}) {
  const url = new URL(path, window.location.origin);
  if (params) {
    for (const [k, v] of Object.entries(params)) {
      if (v !== undefined && v !== null) url.searchParams.set(k, v);
    }
  }
  const options = { method, headers: {} };
  if (signal) options.signal = signal;
  if (body !== undefined) {
    options.headers['Content-Type'] = 'application/json';
    options.body = JSON.stringify(body);
  }
  let response;
  try {
    response = await fetch(url, options);
  } catch (err) {
    if (err && err.name === 'AbortError') throw err;
    throw new Error('Could not reach the AO3Downloader server. Is it still running?');
  }
  let data = null;
  const text = await response.text();
  if (text) {
    try { data = JSON.parse(text); } catch (err) { data = null; }
  }
  if (!response.ok) {
    let detail = data && data.detail;
    if (detail && typeof detail !== 'string') detail = JSON.stringify(detail);
    const error = new Error(detail || `Request failed (HTTP ${response.status})`);
    error.status = response.status;
    throw error;
  }
  return data;
}

async function apiDownload(path, { method = 'POST', body, signal } = {}) {
  const url = new URL(path, window.location.origin);
  const options = { method, headers: {} };
  if (signal) options.signal = signal;
  if (body !== undefined) {
    options.headers['Content-Type'] = 'application/json';
    options.body = JSON.stringify(body);
  }
  let response;
  try {
    response = await fetch(url, options);
  } catch (err) {
    if (err && err.name === 'AbortError') throw err;
    throw new Error('Could not reach the AO3Downloader server. Is it still running?');
  }
  if (!response.ok) {
    let detail = null;
    try {
      const text = await response.text();
      if (text) {
        const data = JSON.parse(text);
        if (data && data.detail) detail = typeof data.detail === 'string' ? data.detail : JSON.stringify(data.detail);
      }
    } catch (err) { /* ignore */ }
    const error = new Error(detail || `Request failed (HTTP ${response.status})`);
    error.status = response.status;
    throw error;
  }
  return { blob: await response.blob(), headers: response.headers };
}

function triggerBlobDownload(blob, filename) {
  const url = URL.createObjectURL(blob);
  const link = document.createElement('a');
  link.href = url;
  link.download = filename;
  document.body.appendChild(link);
  link.click();
  link.remove();
  window.setTimeout(() => URL.revokeObjectURL(url), 10000);
}

function toast(message, type = 'info', options = {}) {
  const root = document.getElementById('toast-root');
  if (!root) return;
  const el = document.createElement('div');
  el.className = `toast ${type}`;
  el.setAttribute('role', type === 'error' ? 'alert' : 'status');
  el.innerHTML = `<span class="toast-dot"></span><div class="toast-msg"></div>`;
  el.querySelector('.toast-msg').textContent = message;
  if (options.action && options.action.label) {
    const action = document.createElement('button');
    action.type = 'button';
    action.className = 'toast-action';
    action.textContent = options.action.label;
    action.addEventListener('click', () => {
      try { options.action.run(); } finally { el.remove(); }
    });
    el.appendChild(action);
  }
  const closeBtn = document.createElement('button');
  closeBtn.type = 'button';
  closeBtn.className = 'toast-close';
  closeBtn.setAttribute('aria-label', 'Dismiss');
  closeBtn.textContent = '×';
  closeBtn.addEventListener('click', () => el.remove());
  el.appendChild(closeBtn);
  root.appendChild(el);
  const timeout = options.duration || (type === 'error' ? 7000 : 4500);
  window.setTimeout(() => el.remove(), timeout);
}

let modalState = null;

function openModal({
  title, subtitle = '', bodyHtml = '', footHtml = '', size = '', onClose = null,
}) {
  const root = document.getElementById('modal-root');
  const shell = document.querySelector('.app-shell');
  const prevFocus = document.activeElement;
  closeModal();
  root.innerHTML = `
    <div class="modal-backdrop">
      <div class="modal ${size}" role="dialog" aria-modal="true" aria-labelledby="modal-title">
        <div class="modal-head">
          <div>
            <div class="modal-title" id="modal-title">${esc(title)}</div>
            ${subtitle ? `<div class="modal-subtitle">${esc(subtitle)}</div>` : ''}
          </div>
          <button type="button" class="modal-close" data-modal-close aria-label="Close">×</button>
        </div>
        <div class="modal-body">${bodyHtml}</div>
        <div class="modal-foot">${footHtml}</div>
      </div>
    </div>`;
  const backdrop = root.querySelector('.modal-backdrop');
  const modalEl = root.querySelector('.modal');
  if (shell) shell.inert = true;
  let closed = false;
  const close = () => {
    if (closed) return;
    closed = true;
    root.innerHTML = '';
    if (shell) shell.inert = false;
    if (modalState && modalState.close === close) modalState = null;
    if (onClose) { try { onClose(); } catch (err) { console.error(err); } }
    if (prevFocus && typeof prevFocus.focus === 'function') {
      try { prevFocus.focus(); } catch (err) { /* ignore */ }
    }
  };
  const modal = {
    root,
    modalEl,
    body: modalEl.querySelector('.modal-body'),
    foot: modalEl.querySelector('.modal-foot'),
    close,
    isOpen: () => !closed,
  };
  modalState = modal;
  modalEl.querySelector('[data-modal-close]').addEventListener('click', close);
  backdrop.addEventListener('mousedown', (event) => {
    if (event.target === backdrop) close();
  });
  // Allow callers to bind extra close buttons anywhere in the modal.
  modalEl.querySelectorAll('[data-close]').forEach((btn) => btn.addEventListener('click', close));
  window.setTimeout(() => {
    const focusTarget = modalEl.querySelector('input:not([type=hidden]), textarea, select') ||
      modalEl.querySelector('[data-modal-close]');
    if (focusTarget && modal.isOpen()) focusTarget.focus();
  }, 30);
  return modal;
}

function closeModal() {
  if (modalState) modalState.close();
}

function confirmDialog({ title, message, confirmLabel = 'Confirm', danger = false }) {
  return new Promise((resolve) => {
    let settled = false;
    const finish = (value) => {
      if (settled) return;
      settled = true;
      resolve(value);
    };
    const modal = openModal({
      title,
      bodyHtml: `<p class="summary-text" style="margin-top:0">${esc(message)}</p>`,
      footHtml: `<button type="button" class="btn" data-confirm-cancel>Cancel</button>
        <button type="button" class="btn ${danger ? 'btn-danger-solid' : 'btn-primary'}" data-confirm-ok>${esc(confirmLabel)}</button>`,
      onClose: () => finish(false),
    });
    modal.modalEl.querySelector('[data-confirm-cancel]').addEventListener('click', () => {
      finish(false);
      closeModal();
    });
    modal.modalEl.querySelector('[data-confirm-ok]').addEventListener('click', () => {
      finish(true);
      closeModal();
    });
  });
}

/* ------------------------------------------------------------------------- *
 *  Global state
 * ------------------------------------------------------------------------- */

const state = {
  meta: null,
  auth: { authenticated: false, username: null, cookie_count: 0 },
  presets: [],
  view: 'search',
  jobs: [],
  jobStatuses: {},
  jobCompleted: null, // null until the first poll, which is only a baseline
  queuePaused: false,
  queueOpen: {},
  jobDetails: {},
  jobDetailsLoading: {},
  queueRenderKey: null,
  autocompleteCache: new Map(),
  search: {
    source: 'ao3',
    filters: emptyFilters(),
    results: null,
    total: 0,
    page: 1,
    pages: 0,
    loading: false,
    error: null,
    search_url: null,
    selected: new Set(),
    selectedTitles: new Map(),
    pendingRun: false,
    controller: null,
    requestId: 0,
    panel: null,
    ensurePanel: null,
    resultsEl: null,
  },
  library: {
    filters: emptyFilters(),
    results: null,
    total: 0,
    page: 1,
    pages: 0,
    loading: false,
    error: null,
    dirty: false,
    requestId: 0,
    facets: null,
    panel: null,
    ensurePanel: null,
    resultsEl: null,
    selected: new Map(), // "source:id" -> work, so a selection can span pages
    continueReading: [],
  },
  reader: {
    workId: null,
    source: 'ao3',
    data: null,
    loading: false,
    error: null,
    chapterIndex: 0,
    fontSize: 18,
    restoring: false,
    restorePercent: 0,
    saving: null,
    renderToken: 0,
    saveTimer: null,
    scrollMax: 0,
    scrollRaf: 0,
    resizeRaf: 0,
    progressBar: null,
    pageLabel: null,
    lastProgressScale: null,
    lastProgressText: null,
    resizeObserver: null,
    el: null,
    pendingAnchor: null,
  },
};

/* ------------------------------------------------------------------------- *
 *  Theme, drawer, navigation, chrome
 * ------------------------------------------------------------------------- */

function syncThemeColor() {
  const theme = document.documentElement.dataset.theme;
  const meta = document.querySelector('meta[name="theme-color"]');
  if (meta) meta.setAttribute('content', theme === 'dark' ? '#0d1015' : '#f4f5f7');
}

function applyTheme(theme) {
  document.documentElement.dataset.theme = theme;
  try { localStorage.setItem('ao3-theme', theme); } catch (err) { /* ignore */ }
  syncThemeColor();
}

function toggleTheme() {
  const next = document.documentElement.dataset.theme === 'dark' ? 'light' : 'dark';
  applyTheme(next);
}

function openDrawer(panelEl) {
  if (!panelEl) return;
  document.querySelectorAll('.filters-panel.open').forEach((p) => p.classList.remove('open'));
  panelEl.classList.add('open');
  const backdrop = document.getElementById('drawer-backdrop');
  if (backdrop) backdrop.hidden = false;
  document.body.classList.add('drawer-open');
  document.body.style.overflow = 'hidden';
}

function closeDrawer() {
  document.querySelectorAll('.filters-panel.open').forEach((p) => p.classList.remove('open'));
  const backdrop = document.getElementById('drawer-backdrop');
  if (backdrop) backdrop.hidden = true;
  document.body.classList.remove('drawer-open');
  document.body.style.overflow = '';
}

function navigate(view) {
  if (!['search', 'library', 'queue', 'settings'].includes(view)) view = 'search';
  if (window.location.hash !== `#/${view}`) {
    window.location.hash = `#/${view}`;
  } else if (state.view !== view) {
    handleRoute();
  }
}

function updateChrome() {
  const activeView = state.view === 'read' ? 'library' : state.view;
  document.querySelectorAll('.nav-item[data-view]').forEach((el) => {
    el.classList.toggle('active', el.dataset.view === activeView);
  });
  const authEl = document.getElementById('sidebar-auth');
  if (authEl) {
    authEl.classList.toggle('logged-in', Boolean(state.auth.authenticated));
    const text = authEl.querySelector('.auth-text');
    if (text) {
      text.textContent = state.auth.authenticated
        ? `Logged in as ${state.auth.username || 'AO3 user'}`
        : 'Guest mode';
      text.title = text.textContent;
    }
  }
  const activeCount = state.jobs.filter(isPendingJob).length;
  for (const id of ['queue-badge', 'queue-badge-mobile']) {
    const badge = document.getElementById(id);
    if (!badge) continue;
    badge.textContent = String(activeCount);
    badge.hidden = activeCount === 0;
  }
}

function parseRoute() {
  const hash = (window.location.hash || '#/search').replace(/^#\/?/, '');
  const parts = hash.split(/[/?]/);
  if (parts[0] === 'read') {
    if (parts[1] && /^\d+$/.test(parts[1])) {
      return { view: 'read', workId: Number(parts[1]), source: 'ao3' };
    }
    if (parts[1] && /^[a-z0-9_-]+$/i.test(parts[1]) && parts[2] && /^\d+$/.test(parts[2])) {
      return { view: 'read', workId: Number(parts[2]), source: parts[1].toLowerCase() };
    }
  }
  const view = ['search', 'library', 'queue', 'settings'].includes(parts[0]) ? parts[0] : 'search';
  return { view, workId: null, source: null };
}

function handleRoute() {
  const route = parseRoute();
  const previousView = state.view;
  const previousWorkId = state.reader.workId;
  const previousSource = state.reader.source;
  if (previousView === 'read' && (route.view !== 'read' || route.workId !== previousWorkId || route.source !== previousSource)) {
    persistReaderProgress({ keepalive: true });
  }
  if (route.view !== 'read') {
    if (state.reader.resizeObserver) {
      state.reader.resizeObserver.disconnect();
      state.reader.resizeObserver = null;
    }
    if (state.reader.data) {
      state.reader.data = null;
      state.reader.workId = null;
    }
    // Reset before replacing the view so the new DOM is laid out at the top.
    window.scrollTo({ top: 0, behavior: 'auto' });
  }
  state.view = route.view;
  state.readerRouteWorkId = route.workId;
  state.readerRouteSource = route.source || 'ao3';
  closeDrawer();
  closeModal();
  renderCurrentView();
}

function renderCurrentView() {
  const root = document.getElementById('view');
  if (!root) return;
  root.innerHTML = '';
  state.search.panel = null;
  state.search.ensurePanel = null;
  state.search.resultsEl = null;
  state.library.panel = null;
  state.library.ensurePanel = null;
  state.library.resultsEl = null;
  if (state.view === 'search') renderSearchView(root);
  else if (state.view === 'library') renderLibraryView(root);
  else if (state.view === 'queue') renderQueueView(root);
  else if (state.view === 'settings') renderSettingsView(root);
  else if (state.view === 'read') {
    renderReaderView(root, state.readerRouteWorkId, state.readerRouteSource || 'ao3');
  }
  document.title = `${({
    search: state.search.source === 'ffn'
      ? 'Search FanFiction.Net'
      : state.search.source === 'wattpad' ? 'Search Wattpad' : 'Search AO3',
    library: 'Library', queue: 'Queue', settings: 'Settings', read: 'Reader',
  })[state.view]} · AO3 Downloader`;
  updateChrome();
}

/* ------------------------------------------------------------------------- *
 *  Token input (chips with autocomplete)
 * ------------------------------------------------------------------------- */

function libraryFacetsFor(kind) {
  const facets = state.library.facets;
  if (!facets) return [];
  if (kind === 'fandom') return facets.fandoms || [];
  if (kind === 'character') return facets.characters || [];
  if (kind === 'relationship') return facets.relationships || [];
  if (kind === 'freeform') return facets.freeform || [];
  if (kind === 'genre') return facets.genres || [];
  if (kind === 'tag') {
    const all = [];
    const seen = new Set();
    for (const key of ['fandoms', 'characters', 'relationships', 'freeform', 'genres', 'warnings', 'categories']) {
      for (const item of facets[key] || []) {
        if (!seen.has(item.name)) {
          seen.add(item.name);
          all.push(item);
        }
      }
    }
    return all;
  }
  return [];
}

function suggestionsFor(kind, source, query) {
  if (source === 'library') {
    const q = query.trim().toLowerCase();
    const items = libraryFacetsFor(kind);
    const filtered = q
      ? items.filter((item) => item.name.toLowerCase().includes(q))
      : items;
    return Promise.resolve(filtered.slice(0, 12).map((item) => ({
      name: item.name,
      count: item.count,
    })));
  }
  const q = query.trim();
  if (!q) return Promise.resolve([]);
  const cacheKey = `${source}:${kind}:${q.toLowerCase()}`;
  if (state.autocompleteCache.has(cacheKey)) {
    return Promise.resolve(state.autocompleteCache.get(cacheKey));
  }
  return api('/api/autocomplete', { params: { type: kind, q, source } })
    .then((data) => {
      const results = (data.results || []).map((name) => ({ name }));
      state.autocompleteCache.set(cacheKey, results);
      return results;
    })
    .catch(() => []);
}

class TokenInput {
  constructor({ field, kind, source, values, placeholder, maxValues = null, onChange = null }) {
    this.field = field;
    this.kind = kind;
    this.source = source;
    this.maxValues = maxValues;
    this.onChange = onChange;
    this.values = [];
    this.suggestions = [];
    this.activeIndex = -1;
    this.debounceTimer = null;
    this.suggestionRequest = 0;
    this.hideTimer = null;
    for (const value of values || []) this.addInternal(value);

    this.wrap = document.createElement('div');
    this.wrap.className = 'token-field';
    this.wrap.dataset.tokenField = field;
    this.wrap.dataset.tokenKind = kind;
    this.box = document.createElement('div');
    this.box.className = 'token-wrap';
    this.input = document.createElement('input');
    this.input.type = 'text';
    this.input.placeholder = placeholder || 'Type to search…';
    this.input.autocomplete = 'off';
    this.input.setAttribute('aria-label', placeholder || field);
    this.suggest = document.createElement('div');
    this.suggest.className = 'suggestions hidden';
    this.suggest.setAttribute('role', 'listbox');
    this.wrap.appendChild(this.box);
    this.wrap.appendChild(this.suggest);

    this.box.addEventListener('click', (event) => {
      if (event.target === this.box) this.input.focus();
    });
    this.input.addEventListener('input', () => this.onInput());
    this.input.addEventListener('keydown', (event) => this.onKeyDown(event));
    this.input.addEventListener('focus', () => {
      if (this.input.value.trim()) this.onInput();
    });
    this.input.addEventListener('blur', () => {
      this.hideTimer = window.setTimeout(() => this.hideSuggestions(), 140);
    });
    this.renderChips();
    this.wrap.tokenInput = this;
  }

  addInternal(value) {
    const text = String(value ?? '').trim();
    if (!text) return false;
    if (this.values.some((v) => v.toLowerCase() === text.toLowerCase())) return false;
    this.values.push(text);
    return true;
  }

  getValues() {
    return [...this.values];
  }

  // Text typed but not confirmed with Enter still counts when filters are applied.
  commitPending() {
    if (this.input.value.trim()) this.addValue(this.input.value.replace(/[,;]+$/, ''));
  }

  notifyChange() {
    if (typeof this.onChange === 'function') this.onChange(this.getValues());
  }

  renderChips() {
    if (this.input.parentNode !== this.box) this.box.appendChild(this.input);
    this.box.querySelectorAll('.chip').forEach((chip) => chip.remove());
    for (const value of this.values) {
      const chip = document.createElement('span');
      chip.className = 'chip';
      const label = document.createElement('span');
      label.className = 'chip-label';
      label.textContent = value;
      label.title = value;
      const remove = document.createElement('button');
      remove.type = 'button';
      remove.setAttribute('aria-label', `Remove ${value}`);
      remove.textContent = '×';
      remove.addEventListener('mousedown', (event) => event.preventDefault());
      remove.addEventListener('click', () => {
        this.values = this.values.filter((v) => v !== value);
        this.renderChips();
        this.notifyChange();
        this.input.focus();
      });
      chip.appendChild(label);
      chip.appendChild(remove);
      this.box.insertBefore(chip, this.input);
    }
    this.box.appendChild(this.input);
  }

  addValue(rawValue) {
    const text = String(rawValue ?? '').trim();
    if (!text) return;
    // Drop pending lookups so their suggestions cannot reopen the list.
    window.clearTimeout(this.debounceTimer);
    this.suggestionRequest += 1;
    if (this.maxValues && this.values.length >= this.maxValues) {
      this.values = [];
    }
    this.input.value = '';
    this.hideSuggestions();
    if (this.addInternal(text)) {
      this.renderChips();
      this.notifyChange();
    } else {
      toast(`"${text}" is already selected.`, 'info', { duration: 2200 });
    }
  }

  onInput() {
    const query = this.input.value;
    if (query.endsWith(',') || query.endsWith(';')) {
      this.addValue(query.slice(0, -1));
      return;
    }
    window.clearTimeout(this.debounceTimer);
    const requestId = ++this.suggestionRequest;
    const fetchNow = () => {
      suggestionsFor(this.kind, this.source, this.input.value).then((items) => {
        if (requestId !== this.suggestionRequest || document.activeElement !== this.input) return;
        this.suggestions = items.filter(
          (item) => !this.values.some((v) => v.toLowerCase() === item.name.toLowerCase()),
        );
        this.activeIndex = -1;
        this.renderSuggestions();
      });
    };
    if (this.source === 'library') {
      fetchNow();
    } else {
      if (!this.input.value.trim()) {
        this.suggestions = [];
        this.renderSuggestions();
        return;
      }
      this.debounceTimer = window.setTimeout(fetchNow, 240);
    }
  }

  renderSuggestions() {
    this.suggest.innerHTML = '';
    if (this.input.parentNode !== this.box) this.box.appendChild(this.input);
    if (!this.suggestions.length) {
      if (this.input.value.trim() && this.source === 'library') {
        const empty = document.createElement('div');
        empty.className = 'suggestion-empty';
        empty.textContent = 'No matching tags in your library. Press Enter to add anyway.';
        this.suggest.appendChild(empty);
        this.suggest.classList.remove('hidden');
      } else if (this.input.value.trim() && this.source !== 'library') {
        const empty = document.createElement('div');
        empty.className = 'suggestion-empty';
        empty.textContent = 'No suggestions — press Enter to add what you typed.';
        this.suggest.appendChild(empty);
        this.suggest.classList.remove('hidden');
      } else {
        this.suggest.classList.add('hidden');
      }
      return;
    }
    this.suggestions.forEach((item, index) => {
      const row = document.createElement('div');
      row.className = `suggestion${index === this.activeIndex ? ' active' : ''}`;
      row.setAttribute('role', 'option');
      const name = document.createElement('span');
      name.textContent = item.name;
      row.appendChild(name);
      if (item.count !== undefined) {
        const small = document.createElement('small');
        small.textContent = `${item.count}`;
        row.appendChild(small);
      }
      row.addEventListener('mousedown', (event) => {
        event.preventDefault();
        this.addValue(item.name);
      });
      this.suggest.appendChild(row);
    });
    this.suggest.classList.remove('hidden');
  }

  hideSuggestions() {
    this.suggest.classList.add('hidden');
  }

  onKeyDown(event) {
    if (event.key === 'Enter' || event.key === ',' || event.key === ';') {
      const raw = this.input.value;
      event.preventDefault();
      event.stopPropagation();
      if (event.key === 'Enter' && this.activeIndex >= 0 && this.suggestions[this.activeIndex]) {
        this.addValue(this.suggestions[this.activeIndex].name);
      } else {
        this.addValue(raw.replace(/[,;]+$/, ''));
      }
      return;
    }
    if (event.key === 'Backspace' && !this.input.value && this.values.length) {
      this.values.pop();
      this.renderChips();
      this.notifyChange();
      return;
    }
    if (event.key === 'ArrowDown' || event.key === 'ArrowUp') {
      if (this.suggest.classList.contains('hidden') || !this.suggestions.length) return;
      event.preventDefault();
      const delta = event.key === 'ArrowDown' ? 1 : -1;
      this.activeIndex = (this.activeIndex + delta + this.suggestions.length) % this.suggestions.length;
      this.renderSuggestions();
      const active = this.suggest.querySelector('.suggestion.active');
      if (active) active.scrollIntoView({ block: 'nearest' });
      return;
    }
    if (event.key === 'Escape') {
      event.stopPropagation();
      this.hideSuggestions();
    }
  }
}

/* ------------------------------------------------------------------------- *
 *  Filter panel (shared by AO3 search and local library)
 * ------------------------------------------------------------------------- */

function tokenPlaceholderMap(mode) {
  return {
    fandom_names: mode === 'library' ? 'Add fandom from library…' : 'Add fandom…',
    character_names: 'Add character…',
    relationship_names: 'Add relationship…',
    freeform_names: 'Add additional tag…',
    other_tag_names: 'Other tags to include…',
    excluded_tag_names: 'Other tags to exclude…',
    exclude_fandom_names: 'Fandoms to exclude…',
    exclude_character_names: 'Characters to exclude…',
    exclude_relationship_names: 'Relationships to exclude…',
    exclude_freeform_names: 'Additional tags to exclude…',
    genre_names: 'Add genre from library…',
    exclude_genre_names: 'Genres to exclude…',
  };
}

const TOKEN_FIELDS = [
  { field: 'fandom_names', kind: 'fandom' },
  { field: 'character_names', kind: 'character' },
  { field: 'relationship_names', kind: 'relationship' },
  { field: 'freeform_names', kind: 'freeform' },
  { field: 'other_tag_names', kind: 'tag' },
  { field: 'excluded_tag_names', kind: 'tag' },
  { field: 'exclude_fandom_names', kind: 'fandom' },
  { field: 'exclude_character_names', kind: 'character' },
  { field: 'exclude_relationship_names', kind: 'relationship' },
  { field: 'exclude_freeform_names', kind: 'freeform' },
];

function isMobileFilterLayout() {
  return typeof window.matchMedia === 'function'
    && window.matchMedia('(max-width: 920px)').matches;
}

function ensureFilterPanelForLayout() {
  if (state.view === 'search' && state.search.ensurePanel) state.search.ensurePanel();
  else if (state.view === 'library' && state.library.ensurePanel) state.library.ensurePanel();
}

class FilterPanel {
  constructor(mode, initialFilters, { onApply, onReset }) {
    this.mode = mode;
    this.onApply = onApply;
    this.onReset = onReset;
    this.filters = normalizeFilters(initialFilters);
    this.page = this.filters.page || 1;
    this.selectedPresetId = null;
    this.tokenInputs = [];
    this.el = document.createElement('aside');
    this.el.className = 'filters-panel';
    this.el.id = `${mode}-filters-panel`;
    this.el.setAttribute('aria-label', 'Filters');
    this.el.addEventListener('keydown', (event) => {
      if (event.key === 'Enter' && event.target.matches('input[data-filter], select[data-filter]')) {
        event.preventDefault();
        this.apply();
      }
    });
    this.render();
  }

  setFilters(filters) {
    this.filters = normalizeFilters(filters);
    this.page = this.filters.page || 1;
    this.render();
  }

  tokenSource() {
    return this.mode === 'library' ? 'library' : 'ao3';
  }

  presetSource() {
    if (this.mode !== 'library') return 'ao3';
    return String(this.filters.source || 'ao3').toLowerCase();
  }

  tokenHtml(field, kind) {
    return `
      <div class="field">
        <label for="${this.mode}-token-${field}">${esc(({
          genre_names: 'Genres', exclude_genre_names: 'Genres', fandom_names: 'Fandoms', character_names: 'Characters', relationship_names: 'Relationships',
          freeform_names: 'Additional Tags', other_tag_names: 'Other tags to include',
          excluded_tag_names: 'Other tags to exclude', exclude_fandom_names: 'Fandoms',
          exclude_character_names: 'Characters', exclude_relationship_names: 'Relationships',
          exclude_freeform_names: 'Additional Tags',
        })[field] || field)}</label>
        <div data-token-field="${field}" data-token-kind="${kind}"></div>
      </div>`;
  }

  render() {
    const f = this.filters;
    const meta = state.meta;
    const mode = this.mode;
    const panelPresets = state.presets.filter((preset) => (
      String(preset.source || 'ao3') === this.presetSource()
    ));
    const presetOptions = panelPresets.map((preset) => (
      `<option value="${preset.id}" ${String(preset.id) === String(this.selectedPresetId) ? 'selected' : ''}>${esc(preset.name)}</option>`
    )).join('');
    const sortColumns = mode === 'library' ? LIBRARY_SORT_COLUMNS : meta.sort_columns;
    const exclusionsActive = (
      f.excluded_tag_names.length || f.exclude_fandom_names.length ||
      f.exclude_character_names.length || f.exclude_relationship_names.length ||
      f.exclude_freeform_names.length || f.exclude_rating_ids.length ||
      f.exclude_archive_warning_ids.length || f.exclude_category_ids.length ||
      f.exclude_genre_names.length
    );
    const moreActive = Boolean(
      f.complete || f.crossover || f.single_chapter || f.words_from || f.words_to ||
      f.date_from || f.date_to || f.language_id || (mode === 'library' && f.format),
    );
    const advancedActive = Boolean(
      f.title || f.creators || f.revised_at || f.word_count || f.hits ||
      f.kudos_count || f.comments_count || f.bookmarks_count,
    );

    const warningsHtml = meta.warnings.map((w) => `
      <label class="check-row" for="${mode}-warn-${w.id}">
        <input type="checkbox" id="${mode}-warn-${w.id}" data-list-field="archive_warning_ids" value="${w.id}"
          ${f.archive_warning_ids.includes(w.id) ? 'checked' : ''} />
        <span>${esc(w.name)}</span>
      </label>`).join('');
    const categoriesHtml = meta.categories.map((c) => `
      <label class="check-row" for="${mode}-cat-${c.id}">
        <input type="checkbox" id="${mode}-cat-${c.id}" data-list-field="category_ids" value="${c.id}"
          ${f.category_ids.includes(c.id) ? 'checked' : ''} />
        <span>${esc(c.name)}</span>
      </label>`).join('');
    const excludeRatingsHtml = meta.ratings.map((r) => `
      <label class="check-row" for="${mode}-ex-rating-${r.id}">
        <input type="checkbox" id="${mode}-ex-rating-${r.id}" data-list-field="exclude_rating_ids" value="${r.id}"
          ${f.exclude_rating_ids.includes(r.id) ? 'checked' : ''} />
        <span>${esc(r.name)}</span>
      </label>`).join('');
    const excludeWarningsHtml = meta.warnings.map((w) => `
      <label class="check-row" for="${mode}-ex-warn-${w.id}">
        <input type="checkbox" id="${mode}-ex-warn-${w.id}" data-list-field="exclude_archive_warning_ids" value="${w.id}"
          ${f.exclude_archive_warning_ids.includes(w.id) ? 'checked' : ''} />
        <span>${esc(w.name)}</span>
      </label>`).join('');
    const excludeCategoriesHtml = meta.categories.map((c) => `
      <label class="check-row" for="${mode}-ex-cat-${c.id}">
        <input type="checkbox" id="${mode}-ex-cat-${c.id}" data-list-field="exclude_category_ids" value="${c.id}"
          ${f.exclude_category_ids.includes(c.id) ? 'checked' : ''} />
        <span>${esc(c.name)}</span>
      </label>`).join('');

    const languageOptions = meta.languages.map((lang) => (
      `<option value="${esc(lang.code)}" ${f.language_id === lang.code ? 'selected' : ''}>${esc(lang.name)}</option>`
    )).join('');

    this.el.innerHTML = `
      <div class="filters-mobile-head">
        <span class="panel-title">Filters</span>
        <button type="button" class="icon-btn" data-filter-close aria-label="Close filters">×</button>
      </div>

      <div class="filter-presets">
        <select class="select" data-preset-select aria-label="Load preset">
          <option value="">${panelPresets.length ? 'Presets…' : 'No saved presets'}</option>
          ${presetOptions}
        </select>
        <button type="button" class="icon-btn" data-preset-save title="Save current filters as preset" aria-label="Save preset">${ICONS.save}</button>
        <button type="button" class="icon-btn" data-preset-delete title="Delete selected preset" aria-label="Delete preset">${ICONS.trash}</button>
      </div>

      <div class="filter-section">
        <div class="filter-section-title">Sort</div>
        <div class="form-grid">
          <div class="field">
            <label for="${mode}-sort-column">Sort by</label>
            <select class="select" id="${mode}-sort-column" data-filter="sort_column">
              ${sortColumns.map((col) => `<option value="${esc(col.value)}" ${((f.sort_column || (mode === 'library' ? '_score' : '')) === col.value) ? 'selected' : ''}>${esc(col.label)}</option>`).join('')}
            </select>
          </div>
          <div class="field">
            <label for="${mode}-sort-direction">Direction</label>
            <select class="select" id="${mode}-sort-direction" data-filter="sort_direction">
              <option value="desc" ${((f.sort_direction || 'desc') === 'desc') ? 'selected' : ''}>Descending</option>
              <option value="asc" ${f.sort_direction === 'asc' ? 'selected' : ''}>Ascending</option>
            </select>
          </div>
        </div>
      </div>

      <div class="filter-section filter-section-stack">
        ${mode === 'library' ? '' : `<div class="field">
          <label for="${mode}-query">Search within results</label>
          <input class="input" id="${mode}-query" type="text" data-filter="query" value="${esc(f.query)}"
            placeholder="Words or tags…" />
        </div>`}
        ${this.tokenHtml('fandom_names', 'fandom')}
        ${mode === 'library' ? this.tokenHtml('genre_names', 'genre') : ''}
      </div>

      <div class="filter-section filter-section-stack">
        <div class="filter-section-title">Include</div>
        <div class="field">
          <label for="${mode}-rating">Rating</label>
          <select class="select" id="${mode}-rating" data-filter="rating_id">
            <option value="">Any rating</option>
            ${meta.ratings.map((r) => `<option value="${r.id}" ${f.rating_id === r.id ? 'selected' : ''}>${esc(r.name)}</option>`).join('')}
          </select>
        </div>
        <div class="field">
          <span class="field-label">Warnings</span>
          <div class="check-list">${warningsHtml}</div>
        </div>
        <div class="field">
          <span class="field-label">Categories</span>
          <div class="check-grid">${categoriesHtml}</div>
        </div>
        ${this.tokenHtml('character_names', 'character')}
        ${this.tokenHtml('relationship_names', 'relationship')}
        ${this.tokenHtml('freeform_names', 'freeform')}
        ${this.tokenHtml('other_tag_names', 'tag')}
      </div>

      <div class="filter-section">
        <details ${exclusionsActive ? 'open' : ''}>
          <summary>Exclude filters</summary>
          <div class="filter-section-stack">
            <span class="field-label">Exclude ratings</span>
            <div class="check-list">${excludeRatingsHtml}</div>
            <span class="field-label">Exclude warnings</span>
            <div class="check-list">${excludeWarningsHtml}</div>
            <span class="field-label">Exclude categories</span>
            <div class="check-grid">${excludeCategoriesHtml}</div>
            ${this.tokenHtml('excluded_tag_names', 'tag')}
            ${this.tokenHtml('exclude_fandom_names', 'fandom')}
            ${this.tokenHtml('exclude_character_names', 'character')}
            ${this.tokenHtml('exclude_relationship_names', 'relationship')}
            ${this.tokenHtml('exclude_freeform_names', 'freeform')}
            ${mode === 'library' ? this.tokenHtml('exclude_genre_names', 'genre') : ''}
          </div>
        </details>
      </div>

      <div class="filter-section">
        <details ${moreActive ? 'open' : ''}>
          <summary>More filters</summary>
          <div class="filter-section-stack">
            <div class="field">
              <span class="field-label">Completion status</span>
              <div class="check-list">
                <label class="check-row"><input type="radio" name="${mode}-complete" data-filter="complete" value="" ${f.complete === '' ? 'checked' : ''} /><span>All works</span></label>
                <label class="check-row"><input type="radio" name="${mode}-complete" data-filter="complete" value="T" ${f.complete === 'T' ? 'checked' : ''} /><span>Complete works only</span></label>
                <label class="check-row"><input type="radio" name="${mode}-complete" data-filter="complete" value="F" ${f.complete === 'F' ? 'checked' : ''} /><span>Works in progress only</span></label>
              </div>
            </div>
            <div class="field">
              <span class="field-label">Crossovers</span>
              <div class="check-list">
                <label class="check-row"><input type="radio" name="${mode}-crossover" data-filter="crossover" value="" ${f.crossover === '' ? 'checked' : ''} /><span>Include crossovers</span></label>
                <label class="check-row"><input type="radio" name="${mode}-crossover" data-filter="crossover" value="F" ${f.crossover === 'F' ? 'checked' : ''} /><span>Exclude crossovers</span></label>
                <label class="check-row"><input type="radio" name="${mode}-crossover" data-filter="crossover" value="T" ${f.crossover === 'T' ? 'checked' : ''} /><span>Only crossovers</span></label>
              </div>
            </div>
            <label class="check-row">
              <input type="checkbox" data-filter="single_chapter" ${f.single_chapter ? 'checked' : ''} />
              <span>Single chapter works only</span>
            </label>
            <div class="field">
              <span class="field-label">Word count</span>
              <div class="range-row">
                <input class="input" type="number" min="0" data-filter="words_from" value="${esc(f.words_from)}" placeholder="From" aria-label="Word count from" />
                <input class="input" type="number" min="0" data-filter="words_to" value="${esc(f.words_to)}" placeholder="To" aria-label="Word count to" />
              </div>
            </div>
            <div class="field">
              <span class="field-label">Date updated</span>
              <div class="range-row">
                <input class="input" type="date" data-filter="date_from" value="${esc(f.date_from)}" aria-label="Updated from" />
                <input class="input" type="date" data-filter="date_to" value="${esc(f.date_to)}" aria-label="Updated to" />
              </div>
            </div>
            <div class="field">
              <label for="${mode}-language">Language</label>
              <select class="select" id="${mode}-language" data-filter="language_id">
                <option value="">Any language</option>
                ${languageOptions}
              </select>
            </div>
            ${mode === 'library' ? `
            <div class="field">
              <label for="library-format">File format</label>
              <select class="select" id="library-format" data-filter="format">
                <option value="">Any format</option>
                ${meta.formats.map((fmt) => `<option value="${fmt}" ${f.format === fmt ? 'selected' : ''}>${fmt.toUpperCase()}</option>`).join('')}
              </select>
            </div>` : ''}
          </div>
        </details>
      </div>

      <div class="filter-section">
        <details ${advancedActive ? 'open' : ''}>
          <summary>Advanced search fields</summary>
          <div class="filter-section-stack">
            <div class="field">
              <label for="${mode}-title">Title</label>
              <input class="input" id="${mode}-title" type="text" data-filter="title" value="${esc(f.title)}" placeholder="Title contains…" />
            </div>
            <div class="field">
              <label for="${mode}-creators">${mode === 'library' ? 'Author' : 'Creator / author'}</label>
              <input class="input" id="${mode}-creators" type="text" data-filter="creators" value="${esc(f.creators)}" placeholder="Author name…" />
            </div>
            <div class="field">
              <label for="${mode}-word-count">Word count expression</label>
              <input class="input" id="${mode}-word-count" type="text" data-filter="word_count" value="${esc(f.word_count)}" placeholder="&gt;1000 or 1000-5000" />
            </div>
            <div class="field">
              <label for="${mode}-revised-at">Date expression</label>
              <input class="input" id="${mode}-revised-at" type="text" data-filter="revised_at" value="${esc(f.revised_at)}" placeholder="e.g. 2 weeks ago" />
            </div>
            <div class="form-grid">
              <div class="field">
                <label for="${mode}-hits">Hits</label>
                <input class="input" id="${mode}-hits" type="text" data-filter="hits" value="${esc(f.hits)}" placeholder="&gt;100" />
              </div>
              <div class="field">
                <label for="${mode}-kudos">Kudos</label>
                <input class="input" id="${mode}-kudos" type="text" data-filter="kudos_count" value="${esc(f.kudos_count)}" placeholder="&gt;50" />
              </div>
              <div class="field">
                <label for="${mode}-comments">Comments</label>
                <input class="input" id="${mode}-comments" type="text" data-filter="comments_count" value="${esc(f.comments_count)}" placeholder="&gt;10" />
              </div>
              <div class="field">
                <label for="${mode}-bookmarks">Bookmarks</label>
                <input class="input" id="${mode}-bookmarks" type="text" data-filter="bookmarks_count" value="${esc(f.bookmarks_count)}" placeholder="&gt;20" />
              </div>
            </div>
          </div>
        </details>
      </div>

      <div class="filter-actions">
        <button type="button" class="btn btn-primary" data-filter-apply>Apply filters</button>
        <button type="button" class="btn btn-secondary" data-filter-reset>Reset</button>
      </div>`;

    // Token inputs
    this.tokenInputs = [];
    const placeholders = tokenPlaceholderMap(mode);
    this.el.querySelectorAll('[data-token-field]').forEach((mount) => {
      const field = mount.dataset.tokenField;
      const kind = mount.dataset.tokenKind;
      const token = new TokenInput({
        field,
        kind,
        source: this.tokenSource(),
        values: this.filters[field] || [],
        placeholder: placeholders[field] || 'Add tag…',
      });
      token.input.id = `${mode}-token-${field}`;
      mount.replaceWith(token.wrap);
      this.tokenInputs.push(token);
    });

    // Actions
    this.el.querySelector('[data-filter-apply]').addEventListener('click', () => this.apply());
    this.el.querySelector('[data-filter-reset]').addEventListener('click', () => this.reset());
    this.el.querySelectorAll('[data-filter-close]').forEach((btn) => {
      btn.addEventListener('click', closeDrawer);
    });

    // Preset controls
    const presetSelect = this.el.querySelector('[data-preset-select]');
    presetSelect.addEventListener('change', () => {
      this.selectedPresetId = presetSelect.value || null;
      if (!this.selectedPresetId) return;
      const preset = state.presets.find((p) => String(p.id) === String(this.selectedPresetId));
      if (!preset) return;
      const loaded = this.mode === 'library'
        ? normalizeFilters({ ...preset.filters, source: preset.source || 'ao3', page: 1 })
        : normalizeFilters({ ...preset.filters, page: 1 });
      this.filters = loaded;
      this.page = 1;
      this.render();
      closeDrawer();
      this.onApply(loaded);
    });
    this.el.querySelector('[data-preset-save]').addEventListener('click', () => this.savePresetDialog());
    this.el.querySelector('[data-preset-delete]').addEventListener('click', () => this.deleteSelectedPreset());
  }

  values() {
    const f = emptyFilters();
    const scope = this.el;
    scope.querySelectorAll('[data-filter]').forEach((el) => {
      const field = el.dataset.filter;
      if (!field) return;
      if (el.type === 'checkbox') {
        f[field] = el.checked;
      } else if (el.type === 'radio') {
        if (el.checked) f[field] = el.value;
      } else {
        f[field] = (el.value || '').trim();
      }
    });
    scope.querySelectorAll('[data-list-field]:checked').forEach((el) => {
      const field = el.dataset.listField;
      const value = el.value;
      if (f[field] && !f[field].includes(value)) f[field].push(value);
    });
    for (const token of this.tokenInputs) {
      token.commitPending();
      f[token.field] = token.getValues();
    }
    // The library has these controls outside the panel: carry their values over.
    if (this.mode === 'library') {
      for (const key of ['source', 'reading_status', 'query']) f[key] = this.filters[key];
    }
    f.page = this.page || 1;
    return normalizeFilters(f);
  }

  apply() {
    const f = this.values();
    f.page = 1;
    this.filters = f;
    this.page = 1;
    closeDrawer();
    this.onApply(f);
  }

  reset() {
    const empty = emptyFilters();
    this.filters = empty;
    this.page = 1;
    this.selectedPresetId = null;
    this.render();
    closeDrawer();
    this.onReset(empty);
  }

  savePresetDialog() {
    const filters = this.values();
    filters.page = 1;
    const modal = openModal({
      title: 'Save filter preset',
      subtitle: 'Save the current filters so you can reuse them later.',
      bodyHtml: `
        <div class="field">
          <label for="preset-name-input">Preset name</label>
          <input class="input" id="preset-name-input" type="text" maxlength="80" placeholder="e.g. Long M/M fics, complete" />
        </div>
        <div class="modal-note error hidden" data-preset-error style="margin-top:12px"></div>`,
      footHtml: `<button type="button" class="btn" data-close>Cancel</button>
        <button type="button" class="btn btn-primary" data-preset-submit>Save preset</button>`,
    });
    const input = modal.modalEl.querySelector('#preset-name-input');
    const errorBox = modal.modalEl.querySelector('[data-preset-error]');
    const submitBtn = modal.modalEl.querySelector('[data-preset-submit]');
    const submit = async () => {
      const name = input.value.trim();
      if (!name) {
        errorBox.textContent = 'Enter a name for the preset.';
        errorBox.classList.remove('hidden');
        input.focus();
        return;
      }
      submitBtn.disabled = true;
      errorBox.classList.add('hidden');
      try {
        const preset = await api('/api/presets', { method: 'POST', body: { name, filters, source: this.presetSource() } });
        state.presets.push(preset);
        state.presets.sort((a, b) => a.name.localeCompare(b.name));
        this.selectedPresetId = preset.id;
        this.filters = filters;
        this.page = 1;
        this.render();
        closeModal();
        toast(`Preset "${preset.name}" saved.`, 'success');
      } catch (err) {
        errorBox.textContent = err.message;
        errorBox.classList.remove('hidden');
        submitBtn.disabled = false;
      }
    };
    submitBtn.addEventListener('click', submit);
    input.addEventListener('keydown', (event) => {
      if (event.key === 'Enter') { event.preventDefault(); submit(); }
    });
  }

  async deleteSelectedPreset() {
    if (!this.selectedPresetId) {
      toast('Select a preset from the dropdown first.', 'info');
      return;
    }
    const preset = state.presets.find((p) => String(p.id) === String(this.selectedPresetId));
    if (!preset) return;
    const ok = await confirmDialog({
      title: 'Delete preset?',
      message: `Delete the saved preset "${preset.name}"? This does not affect downloads.`,
      confirmLabel: 'Delete preset',
      danger: true,
    });
    if (!ok) return;
    try {
      await api(`/api/presets/${preset.id}`, { method: 'DELETE' });
      state.presets = state.presets.filter((p) => p.id !== preset.id);
      this.selectedPresetId = null;
      this.filters = this.values();
      this.page = this.filters.page || 1;
      this.render();
      toast(`Preset "${preset.name}" deleted.`, 'success');
    } catch (err) {
      toast(err.message, 'error');
    }
  }
}

class FFNFiltersPanel {
  constructor(initialFilters, { onApply, onReset }) {
    this.onApply = onApply;
    this.onReset = onReset;
    this.filters = normalizeFFNFilters(initialFilters);
    this.page = this.filters.page || 1;
    this.selectedPresetId = null;
    this.tokenInputs = [];
    this.el = document.createElement('aside');
    this.el.className = 'filters-panel';
    this.el.id = 'ffn-filters-panel';
    this.el.setAttribute('aria-label', 'FanFiction.Net filters');
    this.el.addEventListener('keydown', (event) => {
      if (event.key === 'Enter' && event.target.matches('input[data-ffn-filter]')) {
        event.preventDefault();
        this.apply();
      }
    });
    this.render();
  }

  setFilters(filters) {
    this.filters = normalizeFFNFilters(filters);
    this.page = this.filters.page || 1;
    this.render();
  }

  render() {
    const f = this.filters;
    const ffMeta = (sourceInfo('ffn') && sourceInfo('ffn').filter_options) || {};
    const ratings = ffMeta.ratings || [{ id: 'K', name: 'K' }, { id: 'K+', name: 'K+' }, { id: 'T', name: 'T' }, { id: 'M', name: 'M' }];
    const statuses = ffMeta.statuses || [{ id: 'in_progress', name: 'In-Progress' }, { id: 'complete', name: 'Complete' }];
    const wordFilters = ffMeta.word_filters || [];
    const sortColumns = ffMeta.sort_columns || [{ value: '', label: 'Relevance' }, { value: 'dateupdate', label: 'Updated' }, { value: 'datesubmit', label: 'Published' }];
    const languages = ffMeta.languages || [{ id: '1', code: 'en', name: 'English' }];
    const genres = ffMeta.genres || [];
    const matches = ffMeta.match || [{ value: 'any', label: 'Any' }, { value: 'title', label: 'Title' }, { value: 'summary', label: 'Summary' }];
    const panelPresets = state.presets.filter((preset) => String(preset.source || 'ao3') === 'ffn');
    const presetOptions = panelPresets.map((preset) => (
      `<option value="${preset.id}" ${String(preset.id) === String(this.selectedPresetId) ? 'selected' : ''}>${esc(preset.name)}</option>`
    )).join('');
    const genreHtml = genres.map((genre) => `
      <label class="check-row">
        <input type="checkbox" data-ffn-genre value="${esc(genre.name)}" ${f.genres.includes(genre.name) ? 'checked' : ''} />
        <span>${esc(genre.name)}</span>
      </label>`).join('');

    this.el.innerHTML = `
      <div class="filters-mobile-head">
        <span class="panel-title">FanFiction.Net filters</span>
        <button type="button" class="icon-btn" data-filter-close aria-label="Close filters">×</button>
      </div>
      <div class="filter-presets">
        <select class="select" data-preset-select aria-label="Load preset">
          <option value="">${panelPresets.length ? 'Presets…' : 'No saved presets'}</option>
          ${presetOptions}
        </select>
        <button type="button" class="icon-btn" data-preset-save title="Save current filters as preset" aria-label="Save preset">${ICONS.save}</button>
        <button type="button" class="icon-btn" data-preset-delete title="Delete selected preset" aria-label="Delete preset">${ICONS.trash}</button>
      </div>
      <div class="filter-section filter-section-stack">
        <div class="field">
          <label for="ffn-query">Keywords</label>
          <input class="input" id="ffn-query" type="text" data-ffn-filter="query" value="${esc(f.query)}" placeholder="Title, summary, or keywords…" />
        </div>
        <div class="field">
          <label for="ffn-match">Match</label>
          <select class="select" id="ffn-match" data-ffn-filter="match">
            ${matches.map((item) => `<option value="${esc(item.value)}" ${f.match === item.value ? 'selected' : ''}>${esc(item.label)}</option>`).join('')}
          </select>
        </div>
        <div class="field">
          <label for="ffn-token-fandom">Fandom</label>
          <div data-ffn-token-field="fandom_names"></div>
        </div>
        <p class="hint">FanFiction.Net search needs keywords, a fandom, or a category URL path below (for example <span class="mono">/book/Harry-Potter/</span>). You can also paste a category URL in the URL bar above.</p>
      </div>
      <div class="filter-section filter-section-stack">
        <div class="field">
          <label for="ffn-category-id">Category ID (optional)</label>
          <input class="input" id="ffn-category-id" type="text" inputmode="numeric" data-ffn-filter="category_id" value="${esc(f.category_id)}" placeholder="e.g. 224" />
        </div>
        <div class="field">
          <label for="ffn-category-path">Category URL path (optional)</label>
          <input class="input" id="ffn-category-path" type="text" data-ffn-filter="category_path" value="${esc(f.category_path)}" placeholder="/book/Harry-Potter/" />
        </div>
      </div>
      <div class="filter-section filter-section-stack">
        <div class="field">
          <label for="ffn-rating">Rating</label>
          <select class="select" id="ffn-rating" data-ffn-filter="rating">
            <option value="">Any rating</option>
            ${ratings.map((r) => `<option value="${esc(r.id)}" ${f.rating === r.id ? 'selected' : ''}>${esc(r.name)}</option>`).join('')}
          </select>
        </div>
        <div class="field">
          <label for="ffn-status">Status</label>
          <select class="select" id="ffn-status" data-ffn-filter="status">
            <option value="">Any status</option>
            ${statuses.map((s) => `<option value="${esc(s.id)}" ${f.status === s.id ? 'selected' : ''}>${esc(s.name)}</option>`).join('')}
          </select>
        </div>
        <div class="field">
          <label for="ffn-language">Language</label>
          <select class="select" id="ffn-language" data-ffn-filter="language_id">
            <option value="">Any language</option>
            ${languages.map((lang) => `<option value="${esc(lang.id)}" ${String(f.language_id) === String(lang.id) ? 'selected' : ''}>${esc(lang.name)}</option>`).join('')}
          </select>
        </div>
        <div class="field">
          <label for="ffn-words">Length</label>
          <select class="select" id="ffn-words" data-ffn-filter="words">
            <option value="">Any length</option>
            ${wordFilters.map((w) => `<option value="${esc(w.id)}" ${f.words === w.id ? 'selected' : ''}>${esc(w.name)}</option>`).join('')}
          </select>
        </div>
        <div class="field">
          <label for="ffn-sort">Sort by</label>
          <select class="select" id="ffn-sort" data-ffn-filter="sort">
            ${sortColumns.map((col) => `<option value="${esc(col.value)}" ${f.sort === col.value ? 'selected' : ''}>${esc(col.label)}</option>`).join('')}
          </select>
        </div>
        <div class="field">
          <label for="ffn-format-filter">Crossovers</label>
          <select class="select" id="ffn-format-filter" data-ffn-filter="format_filter">
            <option value="any" ${f.format_filter === 'any' ? 'selected' : ''}>Include crossovers</option>
            <option value="no_crossovers" ${f.format_filter === 'no_crossovers' ? 'selected' : ''}>Exclude crossovers</option>
            <option value="crossovers" ${f.format_filter === 'crossovers' ? 'selected' : ''}>Only crossovers</option>
          </select>
        </div>
      </div>
      <div class="filter-section filter-section-stack">
        <div class="field">
          <span class="field-label">Genres (choose up to two)</span>
          <div class="check-grid">${genreHtml}</div>
        </div>
        <div class="field">
          <label for="ffn-character-ids">Character IDs (comma-separated, optional)</label>
          <input class="input" id="ffn-character-ids" type="text" data-ffn-filter="character_ids" value="${esc((f.character_ids || []).join(', '))}" placeholder="e.g. 1, 3" />
        </div>
      </div>
      <div class="filter-actions">
        <button type="button" class="btn btn-primary" data-filter-apply>Apply filters</button>
        <button type="button" class="btn btn-secondary" data-filter-reset>Reset</button>
      </div>`;

    this.el.querySelector('[data-filter-apply]').addEventListener('click', () => this.apply());
    this.el.querySelector('[data-filter-reset]').addEventListener('click', () => this.reset());
    this.el.querySelectorAll('[data-filter-close]').forEach((btn) => btn.addEventListener('click', closeDrawer));
    const presetSelect = this.el.querySelector('[data-preset-select]');
    presetSelect.addEventListener('change', () => {
      this.selectedPresetId = presetSelect.value || null;
      if (!this.selectedPresetId) return;
      const preset = state.presets.find((p) => String(p.id) === String(this.selectedPresetId));
      if (!preset) return;
      const loaded = normalizeFFNFilters({ ...preset.filters, page: 1 });
      this.filters = loaded;
      this.page = 1;
      this.render();
      closeDrawer();
      this.onApply(loaded);
    });
    this.el.querySelector('[data-preset-save]').addEventListener('click', () => this.savePresetDialog());
    this.el.querySelector('[data-preset-delete]').addEventListener('click', () => this.deleteSelectedPreset());
    this.tokenInputs = [];
    const fandomHost = this.el.querySelector('[data-ffn-token-field="fandom_names"]');
    if (fandomHost) {
      const fandomInput = new TokenInput({
        field: 'fandom_names',
        kind: 'fandom',
        source: 'ffn',
        values: f.fandom_names || [],
        placeholder: 'Search FanFiction.Net fandom…',
        maxValues: 1,
        onChange: () => {
          const idInput = this.el.querySelector('#ffn-category-id');
          const pathInput = this.el.querySelector('#ffn-category-path');
          if (idInput) idInput.value = '';
          if (pathInput) pathInput.value = '';
        },
      });
      fandomInput.input.id = 'ffn-token-fandom';
      fandomHost.appendChild(fandomInput.wrap);
      this.tokenInputs.push(fandomInput);
    }
  }

  values() {
    const f = emptyFFNFilters();
    // Commit first: a new fandom clears the category fields read below.
    this.tokenInputs.forEach((token) => token.commitPending());
    this.el.querySelectorAll('[data-ffn-filter]').forEach((el) => {
      const field = el.dataset.ffnFilter;
      if (field === 'character_ids') {
        f.character_ids = String(el.value || '').split(',').map((v) => v.trim()).filter(Boolean);
      } else {
        f[field] = String(el.value || '').trim();
      }
    });
    f.genres = [...this.el.querySelectorAll('[data-ffn-genre]:checked')].map((el) => el.value);
    f.fandom_names = this.tokenInputs.flatMap((token) => token.getValues());
    f.page = this.page || 1;
    return normalizeFFNFilters(f);
  }

  apply() {
    const f = this.values();
    f.page = 1;
    this.filters = f;
    this.page = 1;
    closeDrawer();
    this.onApply(f);
  }

  reset() {
    const empty = emptyFFNFilters();
    this.filters = empty;
    this.page = 1;
    this.selectedPresetId = null;
    this.render();
    closeDrawer();
    this.onReset(empty);
  }

  savePresetDialog() {
    const filters = this.values();
    filters.page = 1;
    const modal = openModal({
      title: 'Save FanFiction.Net filter preset',
      subtitle: 'Save these filters for reuse on FanFiction.Net searches.',
      bodyHtml: `
        <div class="field">
          <label for="preset-name-input">Preset name</label>
          <input class="input" id="preset-name-input" type="text" maxlength="80" placeholder="e.g. Long complete fics" />
        </div>
        <div class="modal-note error hidden" data-preset-error style="margin-top:12px"></div>`,
      footHtml: `<button type="button" class="btn" data-close>Cancel</button>
        <button type="button" class="btn btn-primary" data-preset-submit>Save preset</button>`,
    });
    const input = modal.modalEl.querySelector('#preset-name-input');
    const errorBox = modal.modalEl.querySelector('[data-preset-error]');
    const submitBtn = modal.modalEl.querySelector('[data-preset-submit]');
    const submit = async () => {
      const name = input.value.trim();
      if (!name) {
        errorBox.textContent = 'Enter a name for the preset.';
        errorBox.classList.remove('hidden');
        input.focus();
        return;
      }
      submitBtn.disabled = true;
      errorBox.classList.add('hidden');
      try {
        const preset = await api('/api/presets', {
          method: 'POST',
          body: { name, filters, source: 'ffn' },
        });
        state.presets.push(preset);
        state.presets.sort((a, b) => a.name.localeCompare(b.name));
        this.selectedPresetId = preset.id;
        this.filters = filters;
        this.page = 1;
        this.render();
        closeModal();
        toast(`Preset "${preset.name}" saved.`, 'success');
      } catch (err) {
        errorBox.textContent = err.message;
        errorBox.classList.remove('hidden');
        submitBtn.disabled = false;
      }
    };
    submitBtn.addEventListener('click', submit);
    input.addEventListener('keydown', (event) => {
      if (event.key === 'Enter') { event.preventDefault(); submit(); }
    });
  }

  async deleteSelectedPreset() {
    if (!this.selectedPresetId) {
      toast('Select a preset from the dropdown first.', 'info');
      return;
    }
    const preset = state.presets.find((p) => String(p.id) === String(this.selectedPresetId));
    if (!preset) return;
    const ok = await confirmDialog({
      title: 'Delete preset?',
      message: `Delete the saved preset "${preset.name}"? This does not affect downloads.`,
      confirmLabel: 'Delete preset',
      danger: true,
    });
    if (!ok) return;
    try {
      await api(`/api/presets/${preset.id}`, { method: 'DELETE' });
      state.presets = state.presets.filter((p) => p.id !== preset.id);
      this.selectedPresetId = null;
      this.filters = this.values();
      this.page = this.filters.page || 1;
      this.render();
      toast(`Preset "${preset.name}" deleted.`, 'success');
    } catch (err) {
      toast(err.message, 'error');
    }
  }
}

class WattpadFiltersPanel {
  constructor(initialFilters, { onApply, onReset }) {
    this.onApply = onApply;
    this.onReset = onReset;
    this.filters = normalizeWattpadFilters(initialFilters);
    this.page = this.filters.page || 1;
    this.selectedPresetId = null;
    this.el = document.createElement('aside');
    this.el.className = 'filters-panel';
    this.el.id = 'wattpad-filters-panel';
    this.el.setAttribute('aria-label', 'Wattpad filters');
    this.el.addEventListener('keydown', (event) => {
      if (event.key === 'Enter' && event.target.matches('input[data-wattpad-filter]')) {
        event.preventDefault();
        this.apply();
      }
    });
    this.render();
  }

  setFilters(filters) {
    this.filters = normalizeWattpadFilters(filters);
    this.page = this.filters.page || 1;
    this.render();
  }

  render() {
    const f = this.filters;
    const wpMeta = (sourceInfo('wattpad') && sourceInfo('wattpad').filter_options) || {};
    const categories = wpMeta.categories || [];
    const panelPresets = state.presets.filter((preset) => String(preset.source || 'ao3') === 'wattpad');
    const presetOptions = panelPresets.map((preset) => (
      `<option value="${preset.id}" ${String(preset.id) === String(this.selectedPresetId) ? 'selected' : ''}>${esc(preset.name)}</option>`
    )).join('');
    this.el.innerHTML = `
      <div class="filters-mobile-head">
        <span class="panel-title">Wattpad filters</span>
        <button type="button" class="icon-btn" data-filter-close aria-label="Close filters">×</button>
      </div>
      <div class="filter-presets">
        <select class="select" data-preset-select aria-label="Load preset">
          <option value="">${panelPresets.length ? 'Presets…' : 'No saved presets'}</option>
          ${presetOptions}
        </select>
        <button type="button" class="icon-btn" data-preset-save title="Save current filters as preset" aria-label="Save preset">${ICONS.save}</button>
        <button type="button" class="icon-btn" data-preset-delete title="Delete selected preset" aria-label="Delete preset">${ICONS.trash}</button>
      </div>
      <div class="filter-section filter-section-stack">
        <div class="field">
          <label for="wattpad-query">Keywords</label>
          <input class="input" id="wattpad-query" type="text" data-wattpad-filter="query" value="${esc(f.query)}" placeholder="Title, description, or tags…" />
        </div>
        <div class="field">
          <label for="wattpad-category">Category</label>
          <select class="select" id="wattpad-category" data-wattpad-filter="category_id">
            <option value="">All categories</option>
            ${categories.map((cat) => `<option value="${esc(cat.id)}" ${String(f.category_id) === String(cat.id) ? 'selected' : ''}>${esc(cat.name)}</option>`).join('')}
          </select>
        </div>
        <p class="hint">Wattpad searches need keywords or a category. Downloaded stories include the cover and inline images for the reader and EPUB export.</p>
      </div>
      <div class="filter-actions">
        <button type="button" class="btn btn-primary" data-filter-apply>Apply filters</button>
        <button type="button" class="btn btn-secondary" data-filter-reset>Reset</button>
      </div>`;
    this.el.querySelector('[data-filter-apply]').addEventListener('click', () => this.apply());
    this.el.querySelector('[data-filter-reset]').addEventListener('click', () => this.reset());
    this.el.querySelectorAll('[data-filter-close]').forEach((btn) => btn.addEventListener('click', closeDrawer));
    const presetSelect = this.el.querySelector('[data-preset-select]');
    presetSelect.addEventListener('change', () => {
      this.selectedPresetId = presetSelect.value || null;
      if (!this.selectedPresetId) return;
      const preset = state.presets.find((p) => String(p.id) === String(this.selectedPresetId));
      if (!preset) return;
      const loaded = normalizeWattpadFilters({ ...preset.filters, page: 1 });
      this.filters = loaded;
      this.page = 1;
      this.render();
      closeDrawer();
      this.onApply(loaded);
    });
    this.el.querySelector('[data-preset-save]').addEventListener('click', () => this.savePresetDialog());
    this.el.querySelector('[data-preset-delete]').addEventListener('click', () => this.deleteSelectedPreset());
  }

  values() {
    const f = emptyWattpadFilters();
    this.el.querySelectorAll('[data-wattpad-filter]').forEach((el) => {
      f[el.dataset.wattpadFilter] = String(el.value || '').trim();
    });
    f.page = this.page || 1;
    return normalizeWattpadFilters(f);
  }

  apply() {
    const f = this.values();
    f.page = 1;
    this.filters = f;
    this.page = 1;
    closeDrawer();
    this.onApply(f);
  }

  reset() {
    const empty = emptyWattpadFilters();
    this.filters = empty;
    this.page = 1;
    this.selectedPresetId = null;
    this.render();
    closeDrawer();
    this.onReset(empty);
  }

  savePresetDialog() {
    const filters = this.values();
    filters.page = 1;
    const modal = openModal({
      title: 'Save Wattpad filter preset',
      subtitle: 'Save these filters for reuse on Wattpad searches.',
      bodyHtml: `
        <div class="field">
          <label for="preset-name-input">Preset name</label>
          <input class="input" id="preset-name-input" type="text" maxlength="80" placeholder="e.g. Romantic fantasy" />
        </div>
        <div class="modal-note error hidden" data-preset-error style="margin-top:12px"></div>`,
      footHtml: `<button type="button" class="btn" data-close>Cancel</button>
        <button type="button" class="btn btn-primary" data-preset-submit>Save preset</button>`,
    });
    const input = modal.modalEl.querySelector('#preset-name-input');
    const errorBox = modal.modalEl.querySelector('[data-preset-error]');
    const submitBtn = modal.modalEl.querySelector('[data-preset-submit]');
    const submit = async () => {
      const name = input.value.trim();
      if (!name) {
        errorBox.textContent = 'Enter a name for the preset.';
        errorBox.classList.remove('hidden');
        input.focus();
        return;
      }
      submitBtn.disabled = true;
      errorBox.classList.add('hidden');
      try {
        const preset = await api('/api/presets', {
          method: 'POST',
          body: { name, filters, source: 'wattpad' },
        });
        state.presets.push(preset);
        state.presets.sort((a, b) => a.name.localeCompare(b.name));
        this.selectedPresetId = preset.id;
        this.filters = filters;
        this.page = 1;
        this.render();
        closeModal();
        toast(`Preset "${preset.name}" saved.`, 'success');
      } catch (err) {
        errorBox.textContent = err.message;
        errorBox.classList.remove('hidden');
        submitBtn.disabled = false;
      }
    };
    submitBtn.addEventListener('click', submit);
    input.addEventListener('keydown', (event) => {
      if (event.key === 'Enter') { event.preventDefault(); submit(); }
    });
  }

  async deleteSelectedPreset() {
    if (!this.selectedPresetId) {
      toast('Select a preset from the dropdown first.', 'info');
      return;
    }
    const preset = state.presets.find((p) => String(p.id) === String(this.selectedPresetId));
    if (!preset) return;
    const ok = await confirmDialog({
      title: 'Delete preset?',
      message: `Delete the saved preset "${preset.name}"? This does not affect downloads.`,
      confirmLabel: 'Delete preset',
      danger: true,
    });
    if (!ok) return;
    try {
      await api(`/api/presets/${preset.id}`, { method: 'DELETE' });
      state.presets = state.presets.filter((p) => p.id !== preset.id);
      this.selectedPresetId = null;
      this.filters = this.values();
      this.page = this.filters.page || 1;
      this.render();
      toast(`Preset "${preset.name}" deleted.`, 'success');
    } catch (err) {
      toast(err.message, 'error');
    }
  }
}

/* ------------------------------------------------------------------------- *
 *  Work card rendering helpers
 * ------------------------------------------------------------------------- */

function ratingBadge(rating) {
  if (!rating) return '';
  return `<span class="badge rating-badge" data-rating="${esc(rating)}">${esc(rating)}</span>`;
}

function completeBadge(complete) {
  if (complete === true) return '<span class="badge badge-success">Complete</span>';
  if (complete === false) return '<span class="badge badge-warning">WIP</span>';
  return '';
}

// With `field`, every tag is a button that adds itself to that filter field.
function tagListHtml(label, tags, { max = 8, className = '', showLabel = true, field = '' } = {}) {
  if (!tags || !tags.length) return '';
  const extras = tags.slice(max);
  const chips = tags.map((tag, idx) => {
    const cls = `tag ${className}${idx >= max ? ' tag-extra' : ''}`;
    return field
      ? `<button type="button" class="${cls} tag-filter" data-action="filter-tag" data-field="${field}" data-value="${esc(tag)}" title="Filter by ${esc(tag)}">${esc(tag)}</button>`
      : `<span class="${cls}">${esc(tag)}</span>`;
  }).join('');
  const more = extras.length
    ? `<button type="button" class="tag tag-more" data-action="toggle-tags" data-extra="${extras.length}">+${extras.length} more</button>`
    : '';
  return `<div class="tag-list${extras.length ? ' collapsed' : ''}">
    ${showLabel ? `<span class="tag-list-label">${esc(label)}</span>` : ''}${chips}${more}
  </div>`;
}

function workTagsHtml(work, { filterable = false } = {}) {
  const genres = work.genres || workSourceMeta(work).genres || [];
  const field = (name) => (filterable ? name : '');
  return [
    tagListHtml('Fandoms', work.fandoms, { max: 5, className: 'tag-fandom', field: field('fandom_names') }),
    tagListHtml('Genres', genres, { max: 4 }),
    tagListHtml('Warnings', work.archive_warnings, { max: 4, className: 'tag-warning' }),
    tagListHtml('Relationships', work.relationships, { max: 5, field: field('relationship_names') }),
    tagListHtml('Characters', work.characters, { max: 6, field: field('character_names') }),
    tagListHtml('Additional Tags', work.additional_tags, { max: 8, field: field('freeform_names') }),
  ].join('');
}

function addTagFilter(filters, { field, value }) {
  if (field === 'creators') return { ...filters, creators: value };
  const current = filters[field] || [];
  return current.includes(value) ? filters : { ...filters, [field]: [...current, value] };
}

function filtersButtonHtml(count) {
  return `<button type="button" class="btn btn-sm btn-secondary mobile-filter-btn" data-action="open-filters">${ICONS.filter} Filters${count ? ` (${count})` : ''}</button>`;
}

// Share of the whole work already read, and a label for the current position.
function readingPosition(work) {
  const progress = work.progress;
  if (!progress) return null;
  const chapter = Number(progress.chapter_index) || 0;
  const scroll = Math.max(0, Math.min(100, Number(progress.scroll_percent) || 0));
  const total = Math.max(Number(work.chapters_current) || 0, chapter + 1);
  return {
    label: progress.chapter_title || `Chapter ${chapter + 1}`,
    percent: work.reading_status === 'finished' ? 100 : Math.round(((chapter + scroll / 100) / total) * 100),
  };
}

function readingProgressHtml(work) {
  const position = readingPosition(work);
  if (!position) return '';
  return `<div class="reading-progress">
      <div class="reading-progress-head">
        <span>${esc(position.label)}</span><span>${position.percent}%</span>
      </div>
      <div class="progress"><div class="progress-bar" style="width:${Math.max(2, position.percent)}%"></div></div>
    </div>`;
}

function summaryBlock(summary) {
  if (!summary) return '';
  const long = summary.length > 260;
  return `<p class="summary-text${long ? ' clamped' : ''}">${esc(summary)}</p>
    ${long ? '<button type="button" class="summary-toggle" data-action="toggle-summary">More</button>' : ''}`;
}

function workSourceMeta(work) {
  return (work && typeof work.source_meta === 'object' && work.source_meta) ? work.source_meta : {};
}

function searchWorkCard(work) {
  const source = String(work.source || state.search.source || 'ao3').toLowerCase();
  const authors = work.authors || [];
  const authorHtml = authors.length
    ? authors.map((a) => `<span>${esc(a)}</span>`).join(', ')
    : '<em>Anonymous</em>';
  const url = work.url || (source === 'ffn'
    ? `https://www.fanfiction.net/s/${work.id}/1/`
    : source === 'wattpad' ? `https://www.wattpad.com/story/${work.id}` : `https://archiveofourown.org/works/${work.id}`);
  const selected = state.search.selected.has(work.id);
  const owned = work.library_formats || [];
  const meta = workSourceMeta(work);
  const stats = [];
  if (work.word_count !== null && work.word_count !== undefined) stats.push(`<span class="stat-item"><strong>${fmtNum(work.word_count)}</strong> words</span>`);
  if (work.chapters_current !== null && work.chapters_current !== undefined) stats.push(`<span class="stat-item"><strong>${esc(fmtChapters(work))}</strong> chapters</span>`);
  if (work.kudos !== null && work.kudos !== undefined) stats.push(`<span class="stat-item"><strong>${fmtNum(work.kudos)}</strong> kudos</span>`);
  if (work.hits !== null && work.hits !== undefined) stats.push(`<span class="stat-item"><strong>${fmtNum(work.hits)}</strong> hits</span>`);
  if (work.comments !== null && work.comments !== undefined) stats.push(`<span class="stat-item"><strong>${fmtNum(work.comments)}</strong> comments</span>`);
  if (work.bookmarks !== null && work.bookmarks !== undefined) stats.push(`<span class="stat-item"><strong>${fmtNum(work.bookmarks)}</strong> bookmarks</span>`);
  if (meta.favorites !== null && meta.favorites !== undefined) stats.push(`<span class="stat-item"><strong>${fmtNum(meta.favorites)}</strong> favs</span>`);
  if (meta.follows !== null && meta.follows !== undefined) stats.push(`<span class="stat-item"><strong>${fmtNum(meta.follows)}</strong> follows</span>`);
  if (meta.reviews !== null && meta.reviews !== undefined) stats.push(`<span class="stat-item"><strong>${fmtNum(meta.reviews)}</strong> reviews</span>`);
  if (work.updated_at) stats.push(`<span class="stat-item">Updated <strong>${fmtDate(work.updated_at)}</strong></span>`);
  if (work.language) stats.push(`<span class="stat-item">${esc(work.language)}</span>`);

  return `
    <article class="work-card${selected ? ' selected' : ''}" data-work-id="${work.id}" data-work-source="${esc(source)}">
      <div class="work-select">
        <input type="checkbox" class="result-select" data-work-id="${work.id}" data-work-source="${esc(source)}" aria-label="Select ${esc(work.title)}" ${selected ? 'checked' : ''} />
      </div>
      <div class="work-body">
        <div class="work-head">
          <div style="min-width:0">
            <div class="work-title-line">
              <a class="work-title" href="${esc(url)}" target="_blank" rel="noopener noreferrer">${esc(work.title)}</a>
              ${sourceBadge(source)}
              ${owned.length ? `<span class="badge badge-success" title="Downloaded as ${esc(owned.join(', ').toUpperCase())}">In library</span>` : ''}
              ${work.restricted ? '<span class="badge badge-outline" title="Restricted to logged-in AO3 users">Restricted</span>' : ''}
            </div>
            <div class="work-authors">by ${authorHtml}</div>
          </div>
        </div>
        <div class="detail-meta">
          ${ratingBadge(work.rating)}
          ${completeBadge(work.complete)}
        </div>
        ${workTagsHtml(work, { filterable: source === 'ao3' })}
        ${summaryBlock(work.summary)}
        <div class="work-stats">${stats.join('')}</div>
        <div class="work-foot">
          <div class="work-actions">
            ${owned.includes('html') ? `<a class="btn btn-primary btn-sm" href="${readerHref(work.id, source)}">${ICONS.book} Read</a>` : ''}
            <button type="button" class="btn ${owned.length ? '' : 'btn-primary'} btn-sm" data-action="download-work" data-work-id="${work.id}" data-work-source="${esc(source)}" data-title="${esc(work.title)}">${ICONS.download} Download</button>
            <a class="btn btn-ghost btn-sm" href="${esc(url)}" target="_blank" rel="noopener noreferrer">${ICONS.external} ${esc(sourceLabel(source))}</a>
          </div>
        </div>
      </div>
    </article>`;
}

function formatOrder(fmt) {
  const order = (state.meta && state.meta.formats) || ['html', 'epub', 'pdf', 'mobi', 'azw3'];
  const index = order.indexOf(fmt);
  return index === -1 ? 99 : index;
}

function readLabel(work) {
  return { reading: 'Continue reading', finished: 'Read again' }[work.reading_status] || 'Read';
}

function libraryWorkCard(work) {
  const lib = state.library;
  const source = String(work.source || 'ao3').toLowerCase();
  const workKey = libraryWorkKey(work);
  const selected = lib.selected.has(workKey);
  const authors = work.authors || [];
  const authorHtml = authors.length
    ? authors.map((a) => `<button type="button" class="link-btn" data-action="filter-tag" data-field="creators" data-value="${esc(a)}" title="Show works by ${esc(a)}">${esc(a)}</button>`).join(', ')
    : '<em>Anonymous</em>';
  const meta = workSourceMeta(work);
  const stats = [];
  if (work.word_count !== null && work.word_count !== undefined) stats.push(`<span class="stat-item"><strong>${fmtNum(work.word_count)}</strong> words</span>`);
  if (work.chapters_current !== null && work.chapters_current !== undefined) stats.push(`<span class="stat-item"><strong>${esc(fmtChapters(work))}</strong> chapters</span>`);
  if (work.kudos !== null && work.kudos !== undefined) stats.push(`<span class="stat-item"><strong>${fmtNum(work.kudos)}</strong> kudos</span>`);
  if (work.hits !== null && work.hits !== undefined) stats.push(`<span class="stat-item"><strong>${fmtNum(work.hits)}</strong> hits</span>`);
  if (work.comments !== null && work.comments !== undefined) stats.push(`<span class="stat-item"><strong>${fmtNum(work.comments)}</strong> comments</span>`);
  if (work.bookmarks !== null && work.bookmarks !== undefined) stats.push(`<span class="stat-item"><strong>${fmtNum(work.bookmarks)}</strong> bookmarks</span>`);
  if (meta.favorites !== null && meta.favorites !== undefined) stats.push(`<span class="stat-item"><strong>${fmtNum(meta.favorites)}</strong> favs</span>`);
  if (meta.follows !== null && meta.follows !== undefined) stats.push(`<span class="stat-item"><strong>${fmtNum(meta.follows)}</strong> follows</span>`);
  if (meta.reviews !== null && meta.reviews !== undefined) stats.push(`<span class="stat-item"><strong>${fmtNum(meta.reviews)}</strong> reviews</span>`);
  if (work.updated_at) stats.push(`<span class="stat-item">Updated <strong>${fmtDate(work.updated_at)}</strong></span>`);
  if (work.first_downloaded_at) stats.push(`<span class="stat-item">Downloaded <strong>${fmtDate(work.first_downloaded_at)}</strong></span>`);
  if (work.language) stats.push(`<span class="stat-item">${esc(work.language)}</span>`);

  const files = [...(work.files || [])].sort((a, b) => formatOrder(a.format) - formatOrder(b.format));
  const htmlFile = files.find((file) => file.format === 'html');
  const epubFile = files.find((file) => file.format === 'epub');
  const convertedEpub = Boolean(epubFile && epubFile.origin === 'converted');
  const fileChips = files.map((file) => (
    `<a class="file-chip" href="${esc(file.open_url)}" target="_blank" rel="noopener" title="${file.origin === 'converted' ? 'Converted ' : ''}Open ${esc(file.format.toUpperCase())} (${fmtBytes(file.size)})">${ICONS.download} ${esc(file.format)}</a>`
  )).join('');

  const readAction = htmlFile
    ? `<a class="btn btn-sm btn-primary" href="${readerHref(work)}">${readLabel(work)}</a>`
    : '';
  const convertAction = htmlFile && !epubFile
    ? `<button type="button" class="btn btn-sm" data-action="convert-epub" data-work-id="${work.id}" data-work-source="${esc(source)}">Convert EPUB</button>`
    : '';

  return `
    <article class="work-card${selected ? ' selected' : ''}" data-work-id="${work.id}" data-work-source="${esc(source)}">
      <div class="work-select">
        <input type="checkbox" class="library-select" data-work-id="${work.id}" data-work-source="${esc(source)}" aria-label="Select ${esc(work.title)}" ${selected ? 'checked' : ''} />
      </div>
      <div class="work-body">
        <div class="work-head">
          <div style="min-width:0">
            <div class="work-title-line">
              <button type="button" class="work-title link-btn" data-action="open-library-work" data-work-id="${work.id}" data-work-source="${esc(source)}">${esc(work.title)}</button>
              ${sourceBadge(source)}
              ${work.restricted ? '<span class="badge badge-outline" title="Restricted AO3 work">Restricted</span>' : ''}
            </div>
            <div class="work-authors">by ${authorHtml}</div>
          </div>
        </div>
        <div class="detail-meta">
          ${ratingBadge(work.rating)}
          ${completeBadge(work.complete)}
          ${work.reading_status === 'finished' ? `<span class="badge badge-info">Finished reading</span>` : ''}
          ${files.map((file) => `<span class="badge badge-neutral">${esc(file.format.toUpperCase())}</span>`).join('')}
        </div>
        ${workTagsHtml(work, { filterable: true })}
        ${summaryBlock(work.summary)}
        <div class="work-stats">${stats.join('')}</div>
        ${work.reading_status === 'reading' ? readingProgressHtml(work) : ''}
        ${work.folder ? `<div class="folder-path" title="${esc(work.folder)}">${ICONS.book} <span class="mono">${esc(work.folder)}</span></div>` : ''}
        <div class="work-foot">
          <div class="file-row">${fileChips || '<span class="muted">No files</span>'}</div>
          <div class="work-actions">
            ${readAction}
            ${convertAction}
            <button type="button" class="btn btn-sm" data-action="open-library-work" data-work-id="${work.id}" data-work-source="${esc(source)}">Details</button>
            <button type="button" class="btn btn-sm" data-action="more-formats" data-work-id="${work.id}" data-work-source="${esc(source)}">Add format</button>
            <button type="button" class="btn btn-sm" data-action="update-work" data-work-id="${work.id}" data-work-source="${esc(source)}">${ICONS.refresh} Update</button>
            <button type="button" class="btn btn-sm btn-danger" data-action="delete-work" data-work-id="${work.id}" data-work-source="${esc(source)}" title="Delete work" aria-label="Delete ${esc(work.title)}">${ICONS.trash}</button>
          </div>
        </div>
      </div>
    </article>`;
}

/* ------------------------------------------------------------------------- *
 *  Search view
 * ------------------------------------------------------------------------- */

function clearSearchResults() {
  const s = state.search;
  // Invalidate any search still in flight: its answer belongs to old filters.
  s.requestId += 1;
  if (s.controller) {
    try { s.controller.abort(); } catch (err) { /* ignore */ }
    s.controller = null;
  }
  s.loading = false;
  s.results = null;
  s.total = 0;
  s.page = 1;
  s.pages = 0;
  s.error = null;
  s.search_url = null;
  s.selected.clear();
  s.selectedTitles.clear();
}

function setSearchSource(source) {
  const id = String(source || 'ao3').toLowerCase();
  const info = sourceInfo(id);
  if (!info || info.enabled === false) {
    toast(`${sourceLabel(id)} is not enabled on this server.`, 'error');
    return;
  }
  const s = state.search;
  if (s.source === id) return;
  s.source = id;
  try { localStorage.setItem('ao3-search-source', id); } catch (err) { /* ignore */ }
  s.filters = emptySearchFilters(id);
  clearSearchResults();
  s.panel = null;
  s.ensurePanel = null;
  renderCurrentView();
}

function renderSearchView(root) {
  const s = state.search;
  const enabled = enabledSources();
  if (!enabled.some((entry) => entry.id === s.source)) {
    s.source = (enabled[0] && enabled[0].id) || 'ao3';
  }
  const source = s.source;
  const info = sourceInfo(source);
  const label = sourceLabel(source);
  const isFFN = source === 'ffn';
  const isWattpad = source === 'wattpad';
  if (!(s.filters && s.filters.source === source)) s.filters = normalizeSearchFilters(source, s.filters);
  const sourceButtons = enabled.length > 1
    ? `<div class="source-switch" role="group" aria-label="Search source">
        ${enabled.map((entry) => `<button type="button" class="btn btn-sm ${entry.id === source ? 'btn-primary' : ''}" data-source-switch="${esc(entry.id)}">${esc(sourceButtonLabel(entry.id))}</button>`).join('')}
      </div>`
    : '';
  const wrap = document.createElement('div');
  wrap.className = 'view-inner';
  wrap.innerHTML = `
    <div class="page-header">
      <div>
        <h1 class="page-title">${isFFN ? 'Search FanFiction.Net' : isWattpad ? 'Search Wattpad' : 'Search AO3'}</h1>
        <p class="page-subtitle">${isFFN
          ? 'Find public stories on FanFiction.Net, filter by category/genre/status, and download them as assembled HTML.'
          : isWattpad
            ? 'Find public Wattpad stories, filter by category, and download them as assembled HTML with their cover and inline images.'
            : 'Find works on Archive of Our Own, filter them like on AO3, and download in any available format.'}</p>
      </div>
      ${sourceButtons ? `<div class="page-actions">${sourceButtons}</div>` : ''}
    </div>
    <form class="card url-bar" id="search-url-form" autocomplete="off">
      <span class="url-bar-icon" aria-hidden="true">${ICONS.link}</span>
      <input class="input input-lg" id="search-url-input" type="text"
        placeholder="${isFFN
          ? 'Paste a FanFiction.Net story, category, or search link, or story ID…'
          : isWattpad
            ? 'Paste a Wattpad story link or story ID…'
            : 'Paste an AO3 work link, search URL, or work ID…'}"
        aria-label="${esc(label)} URL or work ID" />
      <button type="submit" class="btn btn-primary btn-lg">Open URL</button>
    </form>
    <div class="workspace">
      <div id="ao3-filter-slot"></div>
      <section class="results-panel" id="ao3-results" aria-live="polite"></section>
    </div>`;
  root.appendChild(wrap);

  wrap.querySelectorAll('[data-source-switch]').forEach((btn) => {
    btn.addEventListener('click', () => setSearchSource(btn.dataset.sourceSwitch));
  });

  const buildPanel = () => {
    let panel;
    if (isFFN) {
      panel = new FFNFiltersPanel(s.filters, {
        onApply: (filters) => {
          s.filters = normalizeFFNFilters({ ...filters, page: 1 });
          s.page = 1;
          runSearch({ resetPage: false, clearSelection: true });
        },
        onReset: (empty) => {
          s.filters = normalizeFFNFilters(empty);
          clearSearchResults();
          renderSearchResults();
        },
      });
    } else if (isWattpad) {
      panel = new WattpadFiltersPanel(s.filters, {
        onApply: (filters) => {
          s.filters = normalizeWattpadFilters({ ...filters, page: 1 });
          s.page = 1;
          runSearch({ resetPage: false, clearSelection: true });
        },
        onReset: (empty) => {
          s.filters = normalizeWattpadFilters(empty);
          clearSearchResults();
          renderSearchResults();
        },
      });
    } else {
      panel = new FilterPanel('ao3', s.filters, {
        onApply: (filters) => {
          s.filters = normalizeFilters({ ...filters, page: 1 });
          s.page = 1;
          runSearch({ resetPage: false, clearSelection: true });
        },
        onReset: (empty) => {
          s.filters = emptyFilters();
          clearSearchResults();
          renderSearchResults();
        },
      });
    }
    s.panel = panel;
    const slot = wrap.querySelector('#ao3-filter-slot');
    if (slot) slot.replaceWith(panel.el);
    return panel;
  };
  s.ensurePanel = () => s.panel || buildPanel();
  if (!isMobileFilterLayout()) s.ensurePanel();
  s.resultsEl = wrap.querySelector('#ao3-results');

  const urlForm = wrap.querySelector('#search-url-form');
  const urlInput = wrap.querySelector('#search-url-input');
  urlForm.addEventListener('submit', async (event) => {
    event.preventDefault();
    const raw = urlInput.value.trim();
    if (!raw) {
      toast(`Paste a ${label} URL or work ID first.`, 'info');
      return;
    }
    if (/^\d+$/.test(raw)) {
      urlInput.value = '';
      openDownloadModal(source, Number(raw), `Work ${raw}`);
      return;
    }
    const submitBtn = urlForm.querySelector('button[type=submit]');
    submitBtn.disabled = true;
    try {
      const parsed = await api('/api/search/parse-url', { method: 'POST', body: { url: raw } });
      if (parsed.kind === 'work') {
        const rawLower = String(raw).toLowerCase();
        const workSource = parsed.source
          || (rawLower.includes('fanfiction.net') ? 'ffn' : rawLower.includes('wattpad.com') ? 'wattpad' : 'ao3');
        urlInput.value = '';
        openDownloadModal(workSource, parsed.work_id, `Work ${parsed.work_id}`);
        return;
      }
      const targetSource = parsed.source || 'ao3';
      delete parsed.kind;
      delete parsed.source;
      const targetInfo = sourceInfo(targetSource);
      if (!targetInfo || targetInfo.enabled === false) {
        const envHint = targetSource === 'ffn'
          ? ' Set FFN_ENABLED=true for FanFiction.Net.'
          : targetSource === 'wattpad' ? ' Set WATTPAD_ENABLED=true for Wattpad.' : '';
        toast(`${sourceLabel(targetSource)} is not enabled on this server.${envHint}`, 'error');
        return;
      }
      const filters = normalizeSearchFilters(targetSource, parsed);
      urlInput.value = '';
      if (targetSource !== s.source) {
        s.source = targetSource;
        try { localStorage.setItem('ao3-search-source', targetSource); } catch (err) { /* ignore */ }
        s.filters = filters;
        clearSearchResults();
        s.page = filters.page || 1;
        s.pendingRun = true;
        renderCurrentView();
        return;
      }
      s.filters = filters;
      s.page = filters.page || 1;
      if (s.panel) s.panel.setFilters(filters);
      toast('Loaded filters from URL.', 'success');
      runSearch({ resetPage: false, clearSelection: true });
    } catch (err) {
      toast(err.message, 'error');
    } finally {
      submitBtn.disabled = false;
    }
  });

  s.resultsEl.addEventListener('click', onSearchResultsClick);
  s.resultsEl.addEventListener('change', onSearchResultsChange);

  if (s.pendingRun) {
    s.pendingRun = false;
    runSearch({ resetPage: false, clearSelection: true });
  } else {
    renderSearchResults();
  }
}

function searchSkeletonHtml() {
  let html = '';
  for (let i = 0; i < 3; i += 1) {
    html += `<div class="skeleton skeleton-card">
      <div class="skeleton-line w-60 h-18"></div>
      <div class="skeleton-line w-40"></div>
      <div class="skeleton-line w-80"></div>
      <div class="skeleton-line w-60"></div>
    </div>`;
  }
  return html;
}

function renderSearchResults() {
  const s = state.search;
  const container = s.resultsEl;
  if (!container) return;
  if (s.loading) {
    container.innerHTML = `
      <div class="results-toolbar">
        <div class="results-meta">
          ${filtersButtonHtml(countSearchFilters(s.source, s.filters))}
          <span class="search-loading-label"><span class="spinner"></span> Searching ${esc(sourceLabel(s.source))}…</span>
        </div>
        <div class="results-actions">
          <button type="button" class="btn btn-sm btn-danger" data-action="stop-search">Stop search</button>
        </div>
      </div>
      <div class="results-list">${searchSkeletonHtml()}</div>`;
    return;
  }
  if (s.error) {
    container.innerHTML = `
      <div class="results-toolbar">
        <div class="results-meta">
          ${filtersButtonHtml(countSearchFilters(s.source, s.filters))}
        </div>
      </div>
      <div class="empty-state">
        <div class="empty-icon">${ICONS.alert}</div>
        <div class="empty-title">Could not load results</div>
        <div class="empty-text">${esc(s.error)}</div>
        <button type="button" class="btn btn-primary" data-action="retry-search">Try again</button>
      </div>`;
    return;
  }
  const results = s.results;
  if (results === null) {
    container.innerHTML = `
      <div class="results-toolbar">
        <div class="results-meta">
          ${filtersButtonHtml(countSearchFilters(s.source, s.filters))}
        </div>
      </div>
      <div class="empty-state">
        <div class="empty-icon">${ICONS.search}</div>
        <div class="empty-title">Find your next read</div>
        <div class="empty-text">${s.source === 'ffn'
          ? 'Enter keywords, choose a fandom, or enter a category URL path, then press <strong>Apply filters</strong>. You can also paste a FanFiction.Net story, category, or search link above.'
          : s.source === 'wattpad'
            ? 'Enter keywords or choose a category, then press <strong>Apply filters</strong>. You can also paste a Wattpad story link above.'
            : 'Pick a fandom or fill in any filters, then press <strong>Apply filters</strong>. You can also paste an AO3 search URL or work link above.'}</div>
      </div>`;
    return;
  }
  const works = results;
  const selectedCount = s.selected.size;
  const pageInfo = s.pages > 0 ? `Page ${s.page} of ${s.pages}` : '';
  const selectAllChecked = works.length > 0 && works.every((w) => s.selected.has(w.id));
  const someSelected = works.some((w) => s.selected.has(w.id));

  let html = `
    <div class="results-toolbar">
      <div class="results-meta">
        ${filtersButtonHtml(countSearchFilters(s.source, s.filters))}
        <label class="check-row" style="align-items:center">
          <input type="checkbox" id="select-all-results" ${selectAllChecked ? 'checked' : ''} ${works.length ? '' : 'disabled'} />
          <span>Select page</span>
        </label>
        <span><strong>${fmtNum(s.total)}</strong> result${s.total === 1 ? '' : 's'}</span>
        ${pageInfo ? `<span class="muted">· ${pageInfo}</span>` : ''}
        ${s.search_url ? `<a class="btn btn-ghost btn-sm" href="${esc(s.search_url)}" target="_blank" rel="noopener noreferrer">${ICONS.external} Open on ${esc(sourceLabel(s.source))}</a>` : ''}
      </div>
      <div class="results-actions">
        <button type="button" class="btn btn-sm" data-action="download-selected" ${selectedCount ? '' : 'disabled'}>${ICONS.download} Download selected${selectedCount ? ` (${selectedCount})` : ''}</button>
        <button type="button" class="btn btn-sm btn-primary" data-action="download-all" ${s.total ? '' : 'disabled'}>Download all results</button>
      </div>
    </div>`;

  if (!works.length) {
    html += `
      <div class="empty-state">
        <div class="empty-icon">${ICONS.search}</div>
        <div class="empty-title">No works found</div>
        <div class="empty-text">No ${esc(sourceLabel(s.source))} works match these filters. Try removing a filter or broadening the search.</div>
      </div>`;
  } else {
    html += `<div class="results-list">${works.map(searchWorkCard).join('')}</div>`;
  }
  if (s.pages > 1) {
    html += `
      <div class="pagination">
        <button type="button" class="btn btn-sm" data-action="search-page" data-page="${s.page - 1}" ${s.page <= 1 ? 'disabled' : ''}>← Previous</button>
        <span class="pagination-info">Page ${s.page} of ${s.pages}</span>
        <button type="button" class="btn btn-sm" data-action="search-page" data-page="${s.page + 1}" ${s.page >= s.pages ? 'disabled' : ''}>Next →</button>
      </div>`;
  }
  container.innerHTML = html;
  const selectAll = container.querySelector('#select-all-results');
  if (selectAll) selectAll.indeterminate = someSelected && !selectAllChecked;
}

function updateSearchSelectionUi() {
  const s = state.search;
  const container = s.resultsEl;
  if (!container) return;
  container.querySelectorAll('.result-select').forEach((checkbox) => {
    const id = Number(checkbox.dataset.workId);
    const checked = s.selected.has(id);
    checkbox.checked = checked;
    const card = checkbox.closest('.work-card');
    if (card) card.classList.toggle('selected', checked);
  });
  const button = container.querySelector('[data-action="download-selected"]');
  if (button) {
    button.disabled = s.selected.size === 0;
    button.innerHTML = `${ICONS.download} Download selected${s.selected.size ? ` (${s.selected.size})` : ''}`;
  }
  const selectAll = container.querySelector('#select-all-results');
  if (selectAll) {
    const boxes = [...container.querySelectorAll('.result-select')];
    const checkedCount = boxes.filter((b) => b.checked).length;
    selectAll.checked = boxes.length > 0 && checkedCount === boxes.length;
    selectAll.indeterminate = checkedCount > 0 && checkedCount < boxes.length;
  }
}

async function runSearch({ resetPage = true, clearSelection = true } = {}) {
  const s = state.search;
  if (s.controller) {
    try { s.controller.abort(); } catch (err) { /* ignore */ }
  }
  const controller = typeof AbortController !== 'undefined' ? new AbortController() : null;
  const requestId = ++s.requestId;
  s.controller = controller;
  if (resetPage) {
    s.page = 1;
    s.filters.page = 1;
  } else {
    s.filters.page = s.page;
  }
  if (clearSelection) {
    s.selected.clear();
    s.selectedTitles.clear();
  }
  s.loading = true;
  s.error = null;
  renderSearchResults();
  try {
    const data = await api('/api/search', {
      method: 'POST',
      body: { source: s.source, filters: s.filters },
      signal: controller ? controller.signal : undefined,
    });
    if (requestId !== s.requestId) return;
    s.results = (data.works || []).map((work) => ({
      ...work,
      source: work.source || data.source || s.source,
    }));
    s.total = data.total || 0;
    s.page = data.page || 1;
    s.resultsPage = s.page;
    s.pages = data.pages || 0;
    s.search_url = data.search_url || null;
    if (data.filters) {
      s.filters = normalizeSearchFilters(s.source, data.filters);
    }
    s.error = null;
  } catch (err) {
    if (requestId !== s.requestId) return;
    if (err && err.name === 'AbortError') return;
    s.error = err.message;
    s.results = null;
  } finally {
    if (requestId === s.requestId) {
      s.loading = false;
      s.controller = null;
      if (state.view === 'search') renderSearchResults();
    }
  }
}

function stopSearch() {
  const s = state.search;
  if (!s.loading) return;
  s.requestId += 1;
  if (s.controller) {
    try { s.controller.abort(); } catch (err) { /* ignore */ }
    s.controller = null;
  }
  s.loading = false;
  s.error = null;
  if (s.results !== null) {
    s.page = s.resultsPage || 1;
    s.filters.page = s.page;
  }
  if (state.view === 'search') renderSearchResults();
  toast('Search stopped.', 'info', { duration: 2200 });
}

function onSearchResultsClick(event) {
  const target = event.target.closest('[data-action], .summary-toggle, .tag-more');
  if (!target) return;
  const action = target.dataset.action;
  const s = state.search;
  if (action === 'open-filters') {
    openDrawer(s.ensurePanel ? s.ensurePanel().el : null);
    return;
  }
  if (action === 'stop-search') {
    stopSearch();
    return;
  }
  if (action === 'download-work') {
    event.preventDefault();
    openDownloadModal(target.dataset.workSource || s.source, Number(target.dataset.workId), target.dataset.title || '');
    return;
  }
  if (action === 'toggle-summary') {
    const text = target.previousElementSibling;
    if (!text) return;
    text.classList.toggle('clamped');
    target.textContent = text.classList.contains('clamped') ? 'More' : 'Less';
    return;
  }
  if (action === 'toggle-tags') {
    const list = target.closest('.tag-list');
    if (!list) return;
    list.classList.toggle('collapsed');
    const extra = target.dataset.extra || '';
    target.textContent = list.classList.contains('collapsed') ? `+${extra} more` : 'Show less';
    return;
  }
  if (action === 'filter-tag') {
    s.filters = normalizeSearchFilters(s.source, addTagFilter(s.filters, target.dataset));
    s.page = 1;
    if (s.panel) s.panel.setFilters(s.filters);
    runSearch({ resetPage: true });
    window.scrollTo({ top: 0, behavior: 'auto' });
    return;
  }
  if (action === 'download-selected') {
    const ids = [...s.selected];
    if (!ids.length) return;
    const titles = Object.fromEntries(s.selectedTitles);
    openBatchDownloadModal(ids, titles, s.source);
    return;
  }
  if (action === 'download-all') {
    openBulkDownloadModal();
    return;
  }
  if (action === 'search-page') {
    const page = Number(target.dataset.page);
    if (!Number.isFinite(page) || page < 1) return;
    s.page = page;
    s.filters.page = page;
    runSearch({ resetPage: false, clearSelection: false });
    if (s.resultsEl) {
      const reduceMotion = window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches;
      s.resultsEl.scrollIntoView({ behavior: reduceMotion ? 'auto' : 'smooth', block: 'start' });
    }
    return;
  }
  if (action === 'retry-search') {
    runSearch({ resetPage: false, clearSelection: false });
  }
}

function onSearchResultsChange(event) {
  const target = event.target;
  const s = state.search;
  if (target.matches('.result-select')) {
    const id = Number(target.dataset.workId);
    const work = (s.results || []).find((w) => w.id === id);
    if (target.checked) {
      s.selected.add(id);
      if (work) s.selectedTitles.set(id, work.title);
    } else {
      s.selected.delete(id);
      s.selectedTitles.delete(id);
    }
    updateSearchSelectionUi();
    return;
  }
  if (target.id === 'select-all-results') {
    const works = s.results || [];
    for (const work of works) {
      if (target.checked) {
        s.selected.add(work.id);
        s.selectedTitles.set(work.id, work.title);
      } else {
        s.selected.delete(work.id);
        s.selectedTitles.delete(work.id);
      }
    }
    updateSearchSelectionUi();
  }
}

/* ------------------------------------------------------------------------- *
 *  Download modals
 * ------------------------------------------------------------------------- */

function formatGridHtml({ formats, selected, existing = [], descriptions = {} }) {
  return `<div class="format-grid">
    ${formats.map((fmt) => {
      const isExisting = existing.includes(fmt);
      const checked = selected.includes(fmt);
      const desc = descriptions[fmt] || FORMAT_DESCRIPTIONS[fmt] || '';
      return `<label class="format-option">
        <input type="checkbox" name="download-format" value="${esc(fmt)}" ${checked ? 'checked' : ''} />
        <span>
          <span class="format-name">${esc(fmt)}</span>
          ${isExisting ? '<span class="badge badge-success" style="margin-left:4px">In library</span>' : ''}
          <span class="format-desc" style="display:block">${esc(desc)}</span>
        </span>
      </label>`;
    }).join('')}
  </div>`;
}

function collectFormats(modalEl) {
  return [...modalEl.querySelectorAll('input[name="download-format"]:checked')].map((el) => el.value);
}

function bindModalCloseButtons(modal) {
  modal.modalEl.querySelectorAll('[data-close]').forEach((btn) => btn.addEventListener('click', modal.close));
}

function openDownloadModal(source, workId, title) {
  const workSource = String(source || 'ao3').toLowerCase();
  const label = sourceLabel(workSource);
  const modal = openModal({
    title: title || `Work ${workId}`,
    subtitle: 'Choose download formats',
    bodyHtml: `<div class="modal-spinner"><span class="spinner"></span> Checking available formats on ${esc(label)}…</div>`,
    footHtml: `<button type="button" class="btn" data-close>Close</button>`,
  });
  bindModalCloseButtons(modal);
  const workUrl = workSource === 'ao3'
    ? `/api/ao3/work/${workId}`
    : `/api/sources/${encodeURIComponent(workSource)}/work/${workId}`;
  api(workUrl).then((data) => {
    if (!modal.isOpen()) return;
    const work = data.work || {};
    const available = data.formats || [];
    const allowedFormats = sourceFormats(workSource);
    const formats = allowedFormats.filter((fmt) => fmt === 'html' || available.includes(fmt));
    const descriptions = {};
    if (formats.includes('html')) {
      if (workSource === 'ffn') {
        descriptions.html = 'Assembled chapter-by-chapter HTML (no official download; one request per chapter)';
      } else if (workSource === 'wattpad') {
        descriptions.html = 'Assembled chapter-by-chapter HTML with cover and inline images (one API request per chapter)';
      } else {
        descriptions.html = available.includes('html')
          ? 'Official AO3 HTML download'
          : 'HTML saved from the full work page (official HTML not listed)';
      }
    }
    const authors = (work.authors || []).join(', ') || 'Anonymous';
    const fandoms = (work.fandoms || []).join(', ');
    const titleEl = modal.modalEl.querySelector('.modal-title');
    if (titleEl) titleEl.textContent = work.title || title || `Work ${workId}`;
    const subtitleEl = modal.modalEl.querySelector('.modal-subtitle');
    if (subtitleEl) subtitleEl.textContent = authors;
    modal.body.innerHTML = `
      <div class="modal-note success">
        ${sourceBadge(workSource)}
        <strong>${esc(work.title || title || `Work ${workId}`)}</strong><br />
        ${esc(authors)}${fandoms ? ` · ${esc(fandoms)}` : ''}
      </div>
      <p class="hint">HTML is selected by default.${workSource === 'ao3' ? ' Pick one or more formats to download all of them in a single job.' : workSource === 'wattpad' ? ' Wattpad stories are assembled chapter by chapter with polite request spacing; cover and inline images are included in the HTML and EPUB.' : ' FanFiction.Net stories are assembled chapter by chapter with polite request spacing.'}</p>
      ${formatGridHtml({ formats, selected: ['html'], descriptions })}
      <div class="modal-note error hidden" data-modal-error style="margin-top:12px"></div>`;
    modal.foot.innerHTML = `<button type="button" class="btn" data-close>Cancel</button>
      <button type="button" class="btn btn-primary" data-submit-download>${ICONS.download} Download</button>`;
    bindModalCloseButtons(modal);
    const submitBtn = modal.modalEl.querySelector('[data-submit-download]');
    const errorBox = modal.modalEl.querySelector('[data-modal-error]');
    submitBtn.addEventListener('click', async () => {
      const selected = collectFormats(modal.modalEl);
      if (!selected.length) {
        errorBox.textContent = 'Select at least one format.';
        errorBox.classList.remove('hidden');
        return;
      }
      submitBtn.disabled = true;
      errorBox.classList.add('hidden');
      try {
        const job = await api('/api/downloads', {
          method: 'POST',
          body: {
            source: workSource,
            work_ids: [workId],
            formats: selected,
            titles: { [String(workId)]: work.title || title || `Work ${workId}` },
          },
        });
        modal.close();
        toast(`Download queued for "${work.title || title || `Work ${workId}`}".`, 'success', {
          action: { label: 'View queue', run: () => navigate('queue') },
        });
        refreshJobs(false);
        return job;
      } catch (err) {
        errorBox.textContent = err.message;
        errorBox.classList.remove('hidden');
        submitBtn.disabled = false;
      }
    });
  }).catch((err) => {
    if (!modal.isOpen()) return;
    const loginHint = err.status === 401 && workSource === 'ao3'
      ? '<br />Log in to AO3 in <strong>Settings</strong> to access restricted works.'
      : '';
    modal.body.innerHTML = `<div class="modal-note error">${esc(err.message)}${loginHint}</div>`;
    modal.foot.innerHTML = `<button type="button" class="btn" data-close>Close</button>
      ${err.status === 401 && workSource === 'ao3' ? '<button type="button" class="btn btn-primary" data-open-settings>Open settings</button>' : ''}
      <button type="button" class="btn btn-primary" data-retry>Retry</button>`;
    bindModalCloseButtons(modal);
    modal.modalEl.querySelector('[data-retry]').addEventListener('click', () => {
      modal.close();
      openDownloadModal(workSource, workId, title);
    });
    const settingsBtn = modal.modalEl.querySelector('[data-open-settings]');
    if (settingsBtn) {
      settingsBtn.addEventListener('click', () => {
        modal.close();
        navigate('settings');
      });
    }
  });
}

function openBatchDownloadModal(workIds, titles, source = 'ao3') {
  const workSource = String(source || 'ao3').toLowerCase();
  const formats = sourceFormats(workSource);
  const modal = openModal({
    title: `Download ${workIds.length} selected ${sourceLabel(workSource)} work${workIds.length === 1 ? '' : 's'}`,
    subtitle: 'Choose formats',
    bodyHtml: `
      <div class="modal-note">Select the formats to request. ${workSource === 'ffn'
        ? 'FanFiction.Net stories are downloaded as assembled HTML chapter by chapter.'
        : workSource === 'wattpad'
          ? 'Wattpad stories are downloaded as assembled HTML chapter by chapter with their cover and inline images.'
          : 'For each work AO3 will provide whichever of these formats it offers; HTML falls back to the full work page when needed.'}</div>
      ${formatGridHtml({ formats, selected: ['html'] })}
      <div class="modal-note error hidden" data-modal-error style="margin-top:12px"></div>`,
    footHtml: `<button type="button" class="btn" data-close>Cancel</button>
      <button type="button" class="btn btn-primary" data-submit-batch>${ICONS.download} Download ${workIds.length}</button>`,
  });
  bindModalCloseButtons(modal);
  const submitBtn = modal.modalEl.querySelector('[data-submit-batch]');
  const errorBox = modal.modalEl.querySelector('[data-modal-error]');
  submitBtn.addEventListener('click', async () => {
    const selected = collectFormats(modal.modalEl);
    if (!selected.length) {
      errorBox.textContent = 'Select at least one format.';
      errorBox.classList.remove('hidden');
      return;
    }
    submitBtn.disabled = true;
    errorBox.classList.add('hidden');
    try {
      await api('/api/downloads', {
        method: 'POST',
        body: { source: workSource, work_ids: workIds, formats: selected, titles },
      });
      modal.close();
      toast(`Queued ${workIds.length} work${workIds.length === 1 ? '' : 's'} for download.`, 'success', {
        action: { label: 'View queue', run: () => navigate('queue') },
      });
      refreshJobs(false);
    } catch (err) {
      errorBox.textContent = err.message;
      errorBox.classList.remove('hidden');
      submitBtn.disabled = false;
    }
  });
}

function openBulkDownloadModal() {
  const s = state.search;
  const workSource = String(s.source || 'ao3').toLowerCase();
  const label = sourceLabel(workSource);
  const filters = normalizeSearchFilters(workSource, { ...s.filters, page: 1 });
  const activeCount = countSearchFilters(workSource, filters);
  const formats = sourceFormats(workSource);
  const defaults = sourceDefaults(workSource);
  const total = Number.isFinite(s.total) && s.total > 0 ? s.total : 0;
  const chunkSize = Math.max(1, defaults.bulkMax || 200);
  const collectMax = Math.max(chunkSize, defaults.bulkCollectMax || 10000);
  const defaultStart = 1;
  const defaultCount = Math.max(1, Math.min(
    total ? total : (defaults.bulkLimit || 50),
    defaults.bulkLimit || 50,
    collectMax,
  ));
  const filterNote = activeCount
    ? `<div class="modal-note success">Using the current search filters (${activeCount} active filter${activeCount === 1 ? '' : 's'}). Results are fetched from ${esc(label)} in their current sort order.</div>`
    : `<div class="modal-note warning">No search filters are applied. This will pull works from across all of ${esc(label)} — consider adding keywords or a category first.</div>`;
  const totalNote = total
    ? `The current search has <strong>${fmtNum(total)}</strong> result${total === 1 ? '' : 's'}.`
    : '';
  const allLabel = total > collectMax
    ? `Use first ${fmtNum(collectMax)} results`
    : `Use all ${fmtNum(total)} results`;
  const modal = openModal({
    title: 'Download results from search',
    subtitle: `Collect work IDs once, then queue download jobs of up to ${fmtNum(chunkSize)} works`,
    bodyHtml: `
      ${filterNote}
      ${totalNote ? `<p class="hint" style="margin-bottom:10px">${totalNote}</p>` : ''}
      <div class="form-grid" style="max-width:460px">
        <div class="field">
          <label for="bulk-offset-input">Start at result #</label>
          <input class="input" id="bulk-offset-input" type="number" min="1" ${total ? `max="${total}"` : ''} value="${defaultStart}" />
        </div>
        <div class="field">
          <label for="bulk-limit-input">How many results</label>
          <input class="input" id="bulk-limit-input" type="number" min="1" max="${collectMax}" value="${defaultCount}" />
        </div>
      </div>
      <div class="form-row" style="margin-top:8px;align-items:center">
        ${total ? `<button type="button" class="btn btn-sm" data-bulk-all>${esc(allLabel)}</button>` : ''}
        <span class="hint" data-bulk-summary></span>
      </div>
      <p class="hint" style="margin-top:8px">The selected range is scraped <strong>once</strong> to collect ${workSource === 'ffn' ? 'FanFiction.Net story' : workSource === 'wattpad' ? 'Wattpad story' : 'AO3 work'} IDs, so the batch stays stable even if search results change. Each chunk of up to ${fmtNum(chunkSize)} IDs is queued as its own download job as soon as it is collected, so downloads can start while collection is still running (up to ${fmtNum(collectMax)} results per bulk request). ${esc(label)} is rate-limited politely; large batches can be followed or cancelled in the Queue.${workSource === 'ffn' ? ' FF.net stories download chapter by chapter, so multi-chapter works take many spaced requests.' : workSource === 'wattpad' ? ' Wattpad stories download chapter by chapter, so multi-chapter works take many spaced requests.' : ''}</p>
      <label class="check-row" for="bulk-skip-existing" style="margin-top:10px">
        <input type="checkbox" id="bulk-skip-existing" checked />
        <span>Skip works already in library with all selected formats (no ${esc(label)} work-page or file request for them)</span>
      </label>
      <p class="field-label" style="margin-top:14px">Formats</p>
      ${formatGridHtml({ formats, selected: ['html'] })}
      <div class="modal-note error hidden" data-modal-error style="margin-top:12px"></div>`,
    footHtml: `<button type="button" class="btn" data-close>Cancel</button>
      <button type="button" class="btn btn-primary" data-submit-bulk>${ICONS.download} Collect IDs &amp; queue downloads</button>`,
  });
  bindModalCloseButtons(modal);
  const submitBtn = modal.modalEl.querySelector('[data-submit-bulk]');
  const errorBox = modal.modalEl.querySelector('[data-modal-error]');
  const offsetInput = modal.modalEl.querySelector('#bulk-offset-input');
  const limitInput = modal.modalEl.querySelector('#bulk-limit-input');
  const skipExistingInput = modal.modalEl.querySelector('#bulk-skip-existing');
  const summaryEl = modal.modalEl.querySelector('[data-bulk-summary]');

  const readRange = () => {
    const start = Math.max(1, Math.floor(Number(offsetInput.value) || 1));
    let count = Math.max(1, Math.floor(Number(limitInput.value) || 1));
    if (total) count = Math.min(count, Math.max(0, total - start + 1));
    const jobs = Math.max(1, Math.ceil(count / chunkSize));
    return { start, count, jobs };
  };
  const updateSummary = () => {
    const { start, count, jobs } = readRange();
    if (!summaryEl) return;
    if (count <= 0) {
      summaryEl.textContent = 'No results in that range.';
      return;
    }
    const over = count > collectMax ? ` · over the ${fmtNum(collectMax)} limit` : '';
    const skipNote = skipExistingInput?.checked ? ' · works already in library skipped' : '';
    summaryEl.textContent = `Results ${fmtNum(start)}–${fmtNum(start + count - 1)} · ${fmtNum(count)} work${count === 1 ? '' : 's'} · ${jobs} download job${jobs === 1 ? '' : 's'} after IDs are collected${over}${skipNote}`;
  };
  offsetInput.addEventListener('input', updateSummary);
  limitInput.addEventListener('input', updateSummary);
  if (skipExistingInput) skipExistingInput.addEventListener('change', updateSummary);
  const allBtn = modal.modalEl.querySelector('[data-bulk-all]');
  if (allBtn) {
    allBtn.addEventListener('click', () => {
      offsetInput.value = '1';
      limitInput.value = String(Math.min(total, collectMax));
      updateSummary();
    });
  }
  updateSummary();

  submitBtn.addEventListener('click', async () => {
    const selected = collectFormats(modal.modalEl);
    if (!selected.length) {
      errorBox.textContent = 'Select at least one format.';
      errorBox.classList.remove('hidden');
      return;
    }
    const start = Math.floor(Number(offsetInput.value) || 1);
    const requestedCount = Math.floor(Number(limitInput.value) || 0);
    if (!Number.isFinite(start) || start < 1) {
      errorBox.textContent = 'Start must be at least 1.';
      errorBox.classList.remove('hidden');
      return;
    }
    if (!Number.isFinite(requestedCount) || requestedCount < 1) {
      errorBox.textContent = 'Enter at least 1 result to download.';
      errorBox.classList.remove('hidden');
      return;
    }
    if (total && start > total) {
      errorBox.textContent = `Start must be between 1 and ${fmtNum(total)} (the search has ${fmtNum(total)} results).`;
      errorBox.classList.remove('hidden');
      return;
    }
    const remaining = total ? total - start + 1 : requestedCount;
    const count = Math.min(requestedCount, remaining);
    if (count < 1) {
      errorBox.textContent = 'No results in that range.';
      errorBox.classList.remove('hidden');
      return;
    }
    if (count > collectMax) {
      errorBox.textContent = `Up to ${fmtNum(collectMax)} results can be collected per bulk request. Choose a smaller range or raise AO3_BULK_COLLECT_MAX.`;
      errorBox.classList.remove('hidden');
      return;
    }
    const jobs = Math.max(1, Math.ceil(count / chunkSize));
    const skipExisting = Boolean(skipExistingInput?.checked);
    submitBtn.disabled = true;
    errorBox.classList.add('hidden');
    try {
      await api('/api/downloads/bulk', {
        method: 'POST',
        body: {
          source: workSource,
          filters,
          formats: selected,
          limit: count,
          offset: start - 1,
          skip_existing: skipExisting,
        },
      });
      modal.close();
      const range = `results ${fmtNum(start)}–${fmtNum(start + count - 1)}`;
      const skipToast = skipExisting ? ' Works already in library with the selected formats will be skipped.' : '';
      toast(`Collecting ${fmtNum(count)} result ID${count === 1 ? '' : 's'} (${range}); ${jobs} download job${jobs === 1 ? '' : 's'} will be queued.${skipToast}`, 'success', {
        action: { label: 'View queue', run: () => navigate('queue') },
      });
      refreshJobs(false);
    } catch (err) {
      errorBox.textContent = err.message;
      errorBox.classList.remove('hidden');
      submitBtn.disabled = false;
    }
  });
}

/* ------------------------------------------------------------------------- *
 *  Library view
 * ------------------------------------------------------------------------- */

function renderLibraryView(root) {
  const lib = state.library;
  const wrap = document.createElement('div');
  wrap.className = 'view-inner library-view';
  wrap.innerHTML = `
    <div class="page-header">
      <div>
        <h1 class="page-title">Library</h1>
        <p class="page-subtitle">Everything you have downloaded. Filter it like on AO3, read it here, or update it from the source.</p>
      </div>
      <form class="library-quick-search" role="search">
        <input class="input" type="search" id="library-quick-search" placeholder="Title, author, summary, tags…" aria-label="Search your library" title="Press / to search" value="${esc(lib.filters.query)}" />
      </form>
    </div>
    <section id="library-continue" aria-label="Continue reading" hidden></section>
    <div class="workspace">
      <div id="library-filter-slot"></div>
      <section class="results-panel" id="library-results" aria-live="polite"></section>
    </div>`;
  root.appendChild(wrap);

  const buildPanel = () => {
    const panel = new FilterPanel('library', lib.filters, {
      onApply: (filters) => {
        lib.filters = normalizeFilters({ ...filters, page: 1 });
        lib.page = 1;
        lib.selected.clear();
        runLibrarySearch({ resetPage: false });
      },
      onReset: (empty) => {
        lib.filters = empty;
        lib.page = 1;
        lib.selected.clear();
        runLibrarySearch({ resetPage: false });
      },
    });
    lib.panel = panel;
    const slot = wrap.querySelector('#library-filter-slot');
    if (slot) slot.replaceWith(panel.el);
    return panel;
  };
  lib.ensurePanel = () => lib.panel || buildPanel();
  if (!isMobileFilterLayout()) lib.ensurePanel();
  lib.resultsEl = wrap.querySelector('#library-results');
  lib.continueEl = wrap.querySelector('#library-continue');
  lib.quickSearchEl = wrap.querySelector('#library-quick-search');
  let quickSearchTimer = null;
  const quickSearch = () => {
    window.clearTimeout(quickSearchTimer);
    const query = lib.quickSearchEl.value.trim();
    if (state.view !== 'library' || query === lib.filters.query) return;
    applyLibraryFilters({ query }, { silent: true });
  };
  lib.quickSearchEl.addEventListener('input', () => {
    window.clearTimeout(quickSearchTimer);
    quickSearchTimer = window.setTimeout(quickSearch, 300);
  });
  wrap.querySelector('.library-quick-search').addEventListener('submit', (event) => {
    event.preventDefault();
    quickSearch();
  });
  renderContinueReading();
  loadContinueReading();

  lib.resultsEl.addEventListener('click', onLibraryResultsClick);
  lib.resultsEl.addEventListener('change', onLibraryResultsChange);
  if (lib.results === null || lib.loading) {
    renderLibraryResults();
    if (!lib.loading) {
      loadLibraryFacets().catch(() => {});
      runLibrarySearch({ resetPage: false });
    }
  } else {
    // Show the cached page immediately; refresh silently when data is stale.
    renderLibraryResults();
    if (!lib.facets || lib.dirty) {
      loadLibraryFacets().catch(() => {});
      if (lib.dirty) runLibrarySearch({ resetPage: false, silent: true });
    }
  }
}

function applyLibraryFilters(changes, { silent = false } = {}) {
  const lib = state.library;
  lib.filters = normalizeFilters({ ...lib.filters, ...changes, page: 1 });
  lib.page = 1;
  lib.selected.clear();
  if (lib.panel) lib.panel.setFilters(lib.filters);
  // While typing the field is the source of truth, otherwise the filters are.
  if (!silent && lib.quickSearchEl) lib.quickSearchEl.value = lib.filters.query;
  return runLibrarySearch({ resetPage: false, silent });
}

function renderContinueReading() {
  const lib = state.library;
  if (!lib.continueEl) return;
  const show = lib.continueReading.length > 0 && !countActiveFilters(lib.filters) && lib.page === 1;
  lib.continueEl.hidden = !show;
  if (!show) return;
  lib.continueEl.innerHTML = `<h2 class="shelf-title">Continue reading</h2>
    <div class="shelf">${lib.continueReading.map((work) => `
      <a class="card shelf-card" href="${readerHref(work)}">
        <span class="shelf-card-title">${esc(work.title)}</span>
        <span class="shelf-card-author">${esc((work.authors || []).join(', ') || 'Anonymous')}</span>
        ${readingProgressHtml(work)}
      </a>`).join('')}</div>`;
}

async function loadContinueReading() {
  const lib = state.library;
  try {
    await state.reader.saving;
    const data = await api('/api/library/search', {
      method: 'POST',
      body: { filters: { reading_status: 'reading', sort_column: 'last_read' }, per_page: 10 },
    });
    lib.continueReading = (data.works || []).filter((work) => (
      (work.files || []).some((file) => file.format === 'html')
    ));
  } catch (err) {
    return; // The shelf is a shortcut; the library below reports real errors.
  }
  if (state.view === 'library') renderContinueReading();
}

async function loadLibraryFacets() {
  try {
    const source = (state.library.filters && state.library.filters.source) || '';
    const facets = await api('/api/library/facets', { params: source ? { source } : {} });
    state.library.facets = facets;
    return facets;
  } catch (err) {
    console.warn('Could not load library facets', err);
    return null;
  }
}

async function refreshLibraryCurrent({ silent = false } = {}) {
  await loadLibraryFacets();
  if (state.view === 'library') {
    loadContinueReading();
    await runLibrarySearch({ resetPage: false, silent });
  }
}

function libraryResultsSkeleton() {
  let html = '';
  for (let i = 0; i < 3; i += 1) {
    html += `<div class="skeleton skeleton-card">
      <div class="skeleton-line w-60 h-18"></div>
      <div class="skeleton-line w-40"></div>
      <div class="skeleton-line w-80"></div>
    </div>`;
  }
  return html;
}

// Selection actions replace the library-wide menu while works are selected.
function libraryActionsHtml() {
  const lib = state.library;
  const count = lib.selected.size;
  // With a single page the "Select all" checkbox already covers everything.
  const selectAll = lib.pages > 1 && count < lib.total
    ? `<button type="button" class="btn btn-sm" data-action="select-all-filtered" title="Select every work matching the current filters, on all pages">Select all ${fmtNum(lib.total)}</button>`
    : '';
  if (count) {
    return `
        <strong class="selection-count">${fmtNum(count)} selected</strong>
        ${selectAll}
        <button type="button" class="btn btn-sm" data-action="update-selected">${ICONS.refresh} Update</button>
        <button type="button" class="btn btn-sm" data-action="save-selected">${ICONS.download} Save ZIP</button>
        <button type="button" class="btn btn-sm" data-action="convert-selected">Convert to EPUB</button>
        <button type="button" class="btn btn-sm btn-secondary" data-action="convert-selected-force" title="Rebuild converted EPUBs from HTML">Rebuild EPUB</button>
        <button type="button" class="btn btn-sm btn-danger" data-action="delete-selected">${ICONS.trash} Delete</button>
        <button type="button" class="btn btn-sm btn-ghost" data-action="clear-selection">Clear</button>`;
  }
  return `
        ${selectAll}
        <button type="button" class="btn btn-sm" data-action="refresh-library">${ICONS.refresh} Refresh</button>
        <details class="menu">
          <summary class="btn btn-sm">Library actions</summary>
          <div class="menu-list card">
            <button type="button" data-action="update-wips">Update works in progress</button>
            <button type="button" data-action="find-duplicates">Remove duplicates…</button>
            <button type="button" data-action="convert-all">Convert all to EPUB</button>
            <button type="button" data-action="convert-all-force">Rebuild all converted EPUBs</button>
          </div>
        </details>`;
}

function renderLibraryResults() {
  const lib = state.library;
  const container = lib.resultsEl;
  if (!container) return;
  renderContinueReading();
  if (lib.quickSearchEl && document.activeElement !== lib.quickSearchEl) {
    lib.quickSearchEl.value = lib.filters.query;
  }
  if (lib.loading) {
    container.innerHTML = `
      <div class="results-toolbar">
        <div class="results-meta">
          ${filtersButtonHtml(countActiveFilters(lib.filters))}
          <span>Loading library…</span>
        </div>
      </div>
      <div class="results-list">${libraryResultsSkeleton()}</div>`;
    return;
  }
  if (lib.error) {
    container.innerHTML = `
      <div class="results-toolbar">
        <div class="results-meta">
          ${filtersButtonHtml(countActiveFilters(lib.filters))}
        </div>
      </div>
      <div class="empty-state">
        <div class="empty-icon">${ICONS.alert}</div>
        <div class="empty-title">Could not load the library</div>
        <div class="empty-text">${esc(lib.error)}</div>
        <button type="button" class="btn btn-primary" data-action="retry-library">Try again</button>
      </div>`;
    return;
  }
  const works = lib.results || [];
  const pageInfo = lib.pages > 0 ? `· Page ${lib.page} of ${lib.pages}` : '';
  const activeFilters = countActiveFilters(lib.filters);
  const selectAllChecked = works.length > 0 && works.every((work) => lib.selected.has(libraryWorkKey(work)));
  const someSelected = works.some((work) => lib.selected.has(libraryWorkKey(work)));
  const sourceFilter = lib.filters.source || '';
  const librarySourceEntries = [
    { id: '', label: 'All' },
    ...sourceList().map((entry) => ({
      id: entry.id,
      label: sourceButtonLabel(entry.id),
    })),
  ];
  const sourceSwitch = `<div class="source-switch library-source-switch" role="group" aria-label="Filter library by source">
    ${librarySourceEntries.map((entry) => `<button type="button" class="btn btn-sm ${sourceFilter === entry.id ? 'btn-primary' : ''}" data-action="library-source" data-library-source="${esc(entry.id)}" aria-pressed="${sourceFilter === entry.id ? 'true' : 'false'}">${esc(entry.label)}</button>`).join('')}
  </div>`;
  const statusSwitch = `<div class="source-switch library-source-switch" role="group" aria-label="Filter library by reading status">
    ${READING_STATUSES.map((entry) => `<button type="button" class="btn btn-sm ${lib.filters.reading_status === entry.value ? 'btn-primary' : ''}" data-action="library-status" data-status="${entry.value}" aria-pressed="${lib.filters.reading_status === entry.value}">${entry.label}</button>`).join('')}
  </div>`;
  let html = `
    <div class="results-toolbar library-toolbar${lib.selected.size ? ' has-selection' : ''}">
      <div class="results-meta">
        ${filtersButtonHtml(activeFilters)}
        ${sourceSwitch}
        ${statusSwitch}
        <label class="check-row" style="align-items:center">
          <input type="checkbox" id="library-select-all" ${selectAllChecked ? 'checked' : ''} ${works.length ? '' : 'disabled'} />
          <span>${lib.pages > 1 ? 'Select page' : 'Select all'}</span>
        </label>
        <span><strong>${fmtNum(lib.total)}</strong> work${lib.total === 1 ? '' : 's'}</span>
        ${pageInfo ? `<span class="muted">${pageInfo}</span>` : ''}
        ${activeFilters ? '<button type="button" class="btn btn-sm btn-ghost" data-action="clear-library-filters">Clear filters</button>' : ''}
      </div>
      <div class="results-actions">${libraryActionsHtml()}</div>
    </div>`;
  if (lib.results === null) {
    html += `<div class="empty-state">
        <div class="empty-icon">${ICONS.book}</div>
        <div class="empty-title">Loading library…</div>
      </div>`;
  } else if (!works.length) {
    const isFiltered = activeFilters > 0 || Boolean(lib.filters.source);
    html += `<div class="empty-state">
        <div class="empty-icon">${ICONS.book}</div>
        <div class="empty-title">${isFiltered ? 'No matching works' : 'Your library is empty'}</div>
        <div class="empty-text">${isFiltered
          ? 'No downloaded works match these filters. Try loosening the filters or clearing them.'
          : 'Search for a work and download it — it will appear here with all of its formats and metadata.'}</div>
        ${isFiltered ? '<button type="button" class="btn btn-secondary" data-action="clear-library-filters">Clear filters</button>' : '<button type="button" class="btn btn-primary" data-action="go-search">Search works</button>'}
      </div>`;
  } else {
    html += `<div class="results-list">${works.map(libraryWorkCard).join('')}</div>`;
  }
  if (lib.pages > 1) {
    html += `<div class="pagination">
        <button type="button" class="btn btn-sm" data-action="library-page" data-page="${lib.page - 1}" ${lib.page <= 1 ? 'disabled' : ''}>← Previous</button>
        <span class="pagination-info">Page ${lib.page} of ${lib.pages}</span>
        <button type="button" class="btn btn-sm" data-action="library-page" data-page="${lib.page + 1}" ${lib.page >= lib.pages ? 'disabled' : ''}>Next →</button>
      </div>`;
  }
  container.innerHTML = html;
  const selectAll = container.querySelector('#library-select-all');
  if (selectAll) selectAll.indeterminate = someSelected && !selectAllChecked;
}

async function runLibrarySearch({ resetPage = true, silent = false } = {}) {
  const lib = state.library;
  if (resetPage) {
    lib.page = 1;
    lib.filters.page = 1;
    lib.selected.clear();
  } else {
    lib.filters.page = lib.page;
  }
  const requestId = ++lib.requestId;
  const quiet = silent && lib.results !== null;
  if (!quiet) {
    lib.loading = true;
    lib.error = null;
    renderLibraryResults();
  } else {
    lib.loading = false;
  }
  try {
    await state.reader.saving;
    let data = await api('/api/library/search', {
      method: 'POST',
      body: { filters: lib.filters, page: lib.page, per_page: 20 },
    });
    if (requestId !== lib.requestId) return;
    if (data.pages > 0 && lib.page > data.pages) {
      // The last page emptied, for example after deleting its works.
      data = await api('/api/library/search', {
        method: 'POST',
        body: { filters: lib.filters, page: data.pages, per_page: 20 },
      });
      if (requestId !== lib.requestId) return;
    }
    lib.results = data.works || [];
    for (const work of lib.results) {
      const key = libraryWorkKey(work);
      if (lib.selected.has(key)) lib.selected.set(key, work);
    }
    lib.total = data.total || 0;
    lib.page = data.page || 1;
    lib.pages = data.pages || 0;
    const keepSource = lib.filters.source || '';
    if (data.filters) lib.filters = normalizeFilters(data.filters);
    if (keepSource) lib.filters.source = keepSource;
    lib.error = null;
    lib.dirty = false;
  } catch (err) {
    if (requestId !== lib.requestId) return;
    if (!quiet) {
      lib.error = err.message;
      lib.results = null;
    }
  } finally {
    if (requestId !== lib.requestId) return;
    lib.loading = false;
    if (state.view === 'library') renderLibraryResults();
  }
}

function libraryWorkById(id, source = null) {
  const works = (state.library.results || []);
  const wantedSource = source ? String(source).toLowerCase() : null;
  return works.find((w) => (
    w.id === Number(id) && (!wantedSource || String(w.source || 'ao3').toLowerCase() === wantedSource)
  )) || null;
}

function updateLibrarySelectionUi() {
  const lib = state.library;
  const container = lib.resultsEl;
  if (!container) return;
  container.querySelectorAll('.library-select').forEach((checkbox) => {
    const id = Number(checkbox.dataset.workId);
    const source = checkbox.dataset.workSource || 'ao3';
    const key = `${source}:${id}`;
    const checked = lib.selected.has(key);
    checkbox.checked = checked;
    const card = checkbox.closest('.work-card');
    if (card) card.classList.toggle('selected', checked);
  });
  const actions = container.querySelector('.library-toolbar .results-actions');
  if (actions) {
    actions.innerHTML = libraryActionsHtml();
    actions.parentElement.classList.toggle('has-selection', lib.selected.size > 0);
  }
  const selectAll = container.querySelector('#library-select-all');
  if (selectAll) {
    const boxes = [...container.querySelectorAll('.library-select')];
    const checkedCount = boxes.filter((box) => box.checked).length;
    selectAll.checked = boxes.length > 0 && checkedCount === boxes.length;
    selectAll.indeterminate = checkedCount > 0 && checkedCount < boxes.length;
  }
}

async function selectAllFiltered(button) {
  const lib = state.library;
  const requestId = lib.requestId;
  button.disabled = true;
  button.textContent = 'Selecting…';
  try {
    const data = await api('/api/library/select', { method: 'POST', body: { filters: lib.filters } });
    // The list was reloaded meanwhile, maybe with other filters.
    if (requestId !== lib.requestId) return;
    lib.selected = new Map(data.works.map((work) => [libraryWorkKey(work), work]));
  } catch (err) {
    toast(err.message, 'error');
  }
  updateLibrarySelectionUi();
}

// "Select all" makes it easy to start hours of work with one click.
async function confirmLargeSelection(what, message) {
  const count = state.library.selected.size;
  if (count <= 100) return true;
  return confirmDialog({
    title: `${what} ${fmtNum(count)} works?`,
    message: `${message} You can follow or cancel it in the Queue.`,
    confirmLabel: what,
  });
}

function onLibraryResultsChange(event) {
  const target = event.target;
  const lib = state.library;
  if (target.matches('.library-select')) {
    const id = Number(target.dataset.workId);
    const source = target.dataset.workSource || 'ao3';
    const key = `${source}:${id}`;
    const work = libraryWorkById(id, source);
    if (target.checked && work) lib.selected.set(key, work);
    else lib.selected.delete(key);
    updateLibrarySelectionUi();
    return;
  }
  if (target.id === 'library-select-all') {
    const works = lib.results || [];
    for (const work of works) {
      const key = libraryWorkKey(work);
      if (target.checked) lib.selected.set(key, work);
      else lib.selected.delete(key);
    }
    updateLibrarySelectionUi();
  }
}

function updateLibraryWorkInState(updated) {
  const lib = state.library;
  if (!lib.results || !updated) return;
  const source = String(updated.source || 'ao3').toLowerCase();
  const index = lib.results.findIndex((work) => (
    work.id === updated.id && String(work.source || 'ao3').toLowerCase() === source
  ));
  if (index >= 0) lib.results[index] = updated;
}

async function convertSingleWorkEpub(workId, button = null, source = 'ao3') {
  const original = button ? button.textContent : '';
  if (button) {
    button.disabled = true;
    button.textContent = 'Converting…';
  }
  try {
    const data = await api(libraryWorkApi(source, workId, '/convert-epub'), { method: 'POST' });
    updateLibraryWorkInState(data.work);
    if (state.view === 'library') renderLibraryResults();
    toast('EPUB created.', 'success');
    return data.work;
  } catch (err) {
    toast(err.message, 'error');
    if (button && document.body.contains(button)) {
      button.disabled = false;
      button.textContent = original;
    }
    return null;
  }
}

async function queueLibraryConversion(workKeys, { force = false } = {}) {
  const items = [];
  const seen = new Set();
  for (const raw of workKeys) {
    let source;
    let id;
    const text = String(raw);
    if (text.includes(':')) {
      const parsed = parseLibraryWorkKey(text);
      source = parsed.source;
      id = parsed.id;
    } else {
      id = Number(raw);
      const work = Number.isFinite(id) ? libraryWorkById(id) : null;
      source = work ? (work.source || 'ao3') : 'ao3';
    }
    if (!Number.isFinite(id)) continue;
    const key = `${source}:${id}`;
    if (seen.has(key)) continue;
    seen.add(key);
    items.push({ source, id });
  }
  if (!items.length) return;
  try {
    await api('/api/library/convert-epub', {
      method: 'POST',
      body: { items, force },
    });
    state.library.selected.clear();
    if (state.view === 'library') updateLibrarySelectionUi();
    const actionLabel = force ? 'force reconversion' : 'conversion';
    toast(`Queued EPUB ${actionLabel} for ${items.length} work${items.length === 1 ? '' : 's'}.`, 'success', {
      action: { label: 'View queue', run: () => navigate('queue') },
    });
    refreshJobs(false);
  } catch (err) {
    toast(err.message, 'error');
  }
}

async function queueWholeLibraryConversion({ force = false } = {}) {
  const total = Number(state.library.total || 0);
  const totalNote = total ? ` (${fmtNum(total)} works total in library)` : '';
  const ok = await confirmDialog({
    title: force ? 'Force reconvert all works to EPUB?' : 'Convert whole library to EPUB?',
    message: force
      ? `Queue EPUB reconversion for every work in your library that has HTML${totalNote}. Converted EPUBs will be rebuilt from HTML; official AO3 EPUBs are never overwritten. This runs in the background and may take a while for a large library.`
      : `Queue EPUB conversion for every work in your library that has HTML but no EPUB yet${totalNote}. Existing EPUBs are never overwritten. This runs in the background and may take a while for a large library.`,
    confirmLabel: force ? 'Force reconvert' : 'Convert library',
  });
  if (!ok) return;
  try {
    const job = await api('/api/library/convert-epub', {
      method: 'POST',
      body: { all: true, force },
    });
    toast(`EPUB ${force ? 'force reconversion' : 'conversion'} queued for ${job.total ?? 'the'} works.`, 'success', {
      action: { label: 'View queue', run: () => navigate('queue') },
    });
    refreshJobs(false);
  } catch (err) {
    toast(err.message, 'error');
  }
}

function openSaveSelectedModal() {
  const lib = state.library;
  const works = [...lib.selected.values()];
  if (!works.length) {
    toast('Select at least one work to save.', 'info');
    return;
  }
  const order = ['html', 'epub', 'pdf', 'mobi', 'azw3'];
  const counts = new Map();
  for (const work of works) {
    const formats = new Set((work.files || []).map((file) => String(file.format || '').toLowerCase()).filter(Boolean));
    for (const format of formats) counts.set(format, (counts.get(format) || 0) + 1);
  }
  const formats = [...counts.keys()].sort((a, b) => {
    const ia = order.indexOf(a);
    const ib = order.indexOf(b);
    if (ia !== -1 || ib !== -1) return (ia === -1 ? 999 : ia) - (ib === -1 ? 999 : ib);
    return a.localeCompare(b);
  });
  if (!formats.length) {
    toast('The selected works have no saved files to export.', 'error');
    return;
  }
  const allHave = (format) => counts.get(format) === works.length;
  let defaultFormat = formats.find((format) => format === 'epub' && allHave(format))
    || formats.find((format) => format === 'html' && allHave(format));
  if (!defaultFormat) {
    defaultFormat = [...formats].sort((a, b) => (counts.get(b) || 0) - (counts.get(a) || 0))[0];
  }
  let saveController = null;
  const modal = openModal({
    title: 'Save selected works',
    subtitle: `${works.length} selected work${works.length === 1 ? '' : 's'} · ZIP archive`,
    onClose: () => {
      if (saveController) {
        saveController.abort();
        saveController = null;
      }
    },
    bodyHtml: `
      <p class="hint">Choose the format to save. Works without that format are skipped; by default files keep their library folder structure inside the ZIP archive.</p>
      <div class="field" style="max-width:320px;margin-top:10px">
        <label for="library-save-format">Format</label>
        <select class="select" id="library-save-format">
          ${formats.map((format) => `<option value="${esc(format)}" ${format === defaultFormat ? 'selected' : ''}>${esc(format.toUpperCase())} (${counts.get(format)} of ${works.length} work${works.length === 1 ? '' : 's'})</option>`).join('')}
        </select>
      </div>
      <label class="check-row" for="library-save-flat" style="margin-top:10px;align-items:flex-start">
        <input type="checkbox" id="library-save-flat" />
        <span>
          <strong>Flat files (no subfolders)</strong>
          <span class="hint" style="display:block">Store all files at the root of the ZIP instead of recreating the library folder structure.</span>
        </span>
      </label>
      <p class="hint" data-save-hint style="margin-top:8px"></p>
      <div class="modal-note error hidden" data-modal-error style="margin-top:12px"></div>`,
    footHtml: `<button type="button" class="btn" data-close>Cancel</button>
      <button type="button" class="btn btn-primary" data-submit-save>${ICONS.download} Save ZIP</button>`,
  });
  bindModalCloseButtons(modal);
  const formatSelect = modal.modalEl.querySelector('#library-save-format');
  const flatInput = modal.modalEl.querySelector('#library-save-flat');
  const hintEl = modal.modalEl.querySelector('[data-save-hint]');
  const errorBox = modal.modalEl.querySelector('[data-modal-error]');
  const submitBtn = modal.modalEl.querySelector('[data-submit-save]');
  const updateHint = () => {
    const format = formatSelect.value;
    const count = counts.get(format) || 0;
    const skipped = works.length - count;
    const layout = flatInput?.checked ? 'flat (no subfolders)' : 'preserving the library folder structure';
    hintEl.textContent = `Will save ${count} work${count === 1 ? '' : 's'} as ${format.toUpperCase()}, ${layout}`
      + (skipped ? `; ${skipped} selected work${skipped === 1 ? '' : 's'} skipped (no ${format.toUpperCase()} file).` : '.');
  };
  formatSelect.addEventListener('change', updateHint);
  if (flatInput) flatInput.addEventListener('change', updateHint);
  updateHint();
  submitBtn.addEventListener('click', async () => {
    const format = formatSelect.value;
    const controller = typeof AbortController !== 'undefined' ? new AbortController() : null;
    saveController = controller;
    submitBtn.disabled = true;
    submitBtn.textContent = 'Saving…';
    errorBox.classList.add('hidden');
    try {
      const result = await apiDownload('/api/library/export', {
        method: 'POST',
        signal: controller ? controller.signal : undefined,
        body: {
          items: works.map((work) => ({ source: work.source || 'ao3', id: work.id })),
          format,
          flat: Boolean(flatInput?.checked),
        },
      });
      if (saveController === controller) saveController = null;
      const exported = Number(result.headers.get('X-Exported-Works'));
      const skipped = Number(result.headers.get('X-Skipped-Works'));
      triggerBlobDownload(result.blob, `ao3downloader-${format}.zip`);
      modal.close();
      const fallback = Number.isFinite(exported) ? exported : works.length;
      const skippedCount = Number.isFinite(skipped) ? skipped : 0;
      toast(`Saved ${fallback} work${fallback === 1 ? '' : 's'} as ${format.toUpperCase()}`
        + (skippedCount ? ` (${skippedCount} skipped).` : '.'), 'success');
    } catch (err) {
      if (saveController === controller) saveController = null;
      if (err && err.name === 'AbortError') {
        toast('Save cancelled.', 'info');
        return;
      }
      submitBtn.textContent = 'Save ZIP';
      errorBox.textContent = err.message;
      errorBox.classList.remove('hidden');
      submitBtn.disabled = false;
    }
  });
}

async function onLibraryResultsClick(event) {
  const target = event.target.closest('[data-action], .summary-toggle, .tag-more');
  if (!target) return;
  const action = target.dataset.action;
  const lib = state.library;
  if (action === 'open-filters') {
    openDrawer(lib.ensurePanel ? lib.ensurePanel().el : null);
    return;
  }
  if (action === 'refresh-library') {
    await refreshLibraryCurrent({ silent: true });
    return;
  }
  if (action === 'retry-library') {
    runLibrarySearch({ resetPage: false });
    return;
  }
  if (action === 'go-search') {
    navigate('search');
    return;
  }
  if (action === 'clear-library-filters') {
    const { source, sort_column, sort_direction } = lib.filters;
    applyLibraryFilters({ ...emptyFilters(), source, sort_column, sort_direction });
    return;
  }
  if (action === 'library-status') {
    applyLibraryFilters({ reading_status: target.dataset.status || '' });
    return;
  }
  if (action === 'filter-tag') {
    applyLibraryFilters(addTagFilter(lib.filters, target.dataset));
    window.scrollTo({ top: 0, behavior: 'auto' });
    return;
  }
  if (action === 'library-page') {
    const page = Number(target.dataset.page);
    if (!Number.isFinite(page) || page < 1) return;
    lib.page = page;
    lib.filters.page = page;
    runLibrarySearch({ resetPage: false });
    window.scrollTo({ top: 0, behavior: 'auto' });
    return;
  }
  if (action === 'library-source') {
    const nextSource = target.dataset.librarySource || '';
    if ((lib.filters.source || '') === nextSource) return;
    applyLibraryFilters({ source: nextSource });
    loadLibraryFacets().then(() => {
      if (state.view === 'library' && lib.panel) lib.panel.setFilters(lib.filters);
    });
    return;
  }
  if (action === 'select-all-filtered') {
    selectAllFiltered(target);
    return;
  }
  if (action === 'convert-selected') {
    if (!await confirmLargeSelection('Convert', 'Existing EPUBs are kept. A large selection can take a while.')) return;
    queueLibraryConversion([...lib.selected.keys()]);
    return;
  }
  if (action === 'clear-selection') {
    lib.selected.clear();
    updateLibrarySelectionUi();
    return;
  }
  if (action === 'update-selected') {
    if (!await confirmLargeSelection('Update', 'Each work is checked on its site. Requests stay politely spaced, so a large selection can take many hours.')) return;
    if (await triggerUpdate([...lib.selected.values()].map((work) => ({ source: work.source || 'ao3', id: work.id })))) {
      lib.selected.clear();
      updateLibrarySelectionUi();
    }
    return;
  }
  if (action === 'delete-selected') {
    deleteWorksWithConfirm([...lib.selected.values()]);
    return;
  }
  if (action === 'find-duplicates') {
    openDuplicatesModal(target);
    return;
  }
  if (action === 'update-wips') {
    updateWorksInProgress();
    return;
  }
  if (action === 'save-selected') {
    openSaveSelectedModal();
    return;
  }
  if (action === 'convert-selected-force') {
    if (!await confirmLargeSelection('Rebuild', 'Converted EPUBs are rebuilt from HTML and their images downloaded again. A large selection can take a while.')) return;
    queueLibraryConversion([...lib.selected.keys()], { force: true });
    return;
  }
  if (action === 'convert-all') {
    queueWholeLibraryConversion();
    return;
  }
  if (action === 'convert-all-force') {
    queueWholeLibraryConversion({ force: true });
    return;
  }
  if (action === 'convert-epub') {
    convertSingleWorkEpub(Number(target.dataset.workId), target, target.dataset.workSource || 'ao3');
    return;
  }
  if (action === 'toggle-summary') {
    const text = target.previousElementSibling;
    if (!text) return;
    text.classList.toggle('clamped');
    target.textContent = text.classList.contains('clamped') ? 'More' : 'Less';
    return;
  }
  if (action === 'toggle-tags') {
    const list = target.closest('.tag-list');
    if (!list) return;
    list.classList.toggle('collapsed');
    const extra = target.dataset.extra || '';
    target.textContent = list.classList.contains('collapsed') ? `+${extra} more` : 'Show less';
    return;
  }
  const workId = Number(target.dataset.workId);
  const workSource = target.dataset.workSource || 'ao3';
  if (action === 'open-library-work') {
    openLibraryDetails(workId, workSource);
    return;
  }
  if (action === 'more-formats') {
    const work = libraryWorkById(workId, workSource);
    if (work) openMoreFormatsModal(work);
    return;
  }
  if (action === 'update-work') {
    triggerUpdate([{ source: workSource, id: workId }]);
    return;
  }
  if (action === 'delete-work') {
    const work = libraryWorkById(workId, workSource);
    if (!work) return;
    deleteWorksWithConfirm([work]);
  }
}

function publicMetaTagsHtml(work) {
  const rows = [];
  const meta = workSourceMeta(work);
  const genres = work.genres || meta.genres || [];
  if (work.fandoms && work.fandoms.length) rows.push(tagListHtml('Fandoms', work.fandoms, { max: 30, className: 'tag-fandom' }));
  if (genres.length) rows.push(tagListHtml('Genres', genres, { max: 30 }));
  if (work.archive_warnings && work.archive_warnings.length) rows.push(tagListHtml('Warnings', work.archive_warnings, { max: 30, className: 'tag-warning' }));
  if (work.categories && work.categories.length) rows.push(tagListHtml('Categories', work.categories, { max: 30 }));
  if (work.relationships && work.relationships.length) rows.push(tagListHtml('Relationships', work.relationships, { max: 30 }));
  if (work.characters && work.characters.length) rows.push(tagListHtml('Characters', work.characters, { max: 30 }));
  if (work.additional_tags && work.additional_tags.length) rows.push(tagListHtml('Additional Tags', work.additional_tags, { max: 30 }));
  return rows.join('');
}

function detailStatsHtml(work) {
  const meta = workSourceMeta(work);
  const source = String(work.source || 'ao3').toLowerCase();
  const stats = [
    ['Words', work.word_count !== null && work.word_count !== undefined ? fmtNum(work.word_count) : '—'],
    ['Chapters', fmtChapters(work)],
  ];
  if (source === 'ffn') {
    if (meta.favorites !== null && meta.favorites !== undefined) stats.push(['Favorites', fmtNum(meta.favorites)]);
    if (meta.follows !== null && meta.follows !== undefined) stats.push(['Follows', fmtNum(meta.follows)]);
    if (meta.reviews !== null && meta.reviews !== undefined) stats.push(['Reviews', fmtNum(meta.reviews)]);
  } else if (source === 'wattpad') {
    stats.push(['Reads', fmtNum(meta.reads ?? work.hits)]);
    stats.push(['Votes', fmtNum(meta.votes ?? work.kudos)]);
    stats.push(['Comments', fmtNum(meta.comments ?? work.comments)]);
  } else {
    stats.push(['Kudos', fmtNum(work.kudos)]);
    stats.push(['Hits', fmtNum(work.hits)]);
    stats.push(['Bookmarks', fmtNum(work.bookmarks)]);
    stats.push(['Comments', fmtNum(work.comments)]);
  }
  stats.push(['Published', fmtDate(work.published_at)]);
  stats.push(['Updated', fmtDate(work.updated_at)]);
  if (work.language) stats.push(['Language', esc(work.language)]);
  return `<div class="detail-stats">${stats.map(([label, value]) => (
    `<div class="detail-stat"><div class="label">${esc(label)}</div><div class="value">${value}</div></div>`
  )).join('')}</div>`;
}

function filesDetailHtml(work) {
  const files = [...(work.files || [])].sort((a, b) => formatOrder(a.format) - formatOrder(b.format));
  if (!files.length) return '<p class="muted">No files available.</p>';
  return `<div class="detail-files">${files.map((file) => `
    <div class="detail-file">
      <span class="fmt">${esc(file.format)}</span>
      ${file.origin === 'converted' ? '<span class="badge badge-info">converted</span>' : ''}
      <span class="meta">${fmtBytes(file.size)} · downloaded ${fmtDate(file.downloaded_at)}</span>
      <span class="actions">
        <a class="btn btn-sm" href="${esc(file.open_url)}" target="_blank" rel="noopener">Open</a>
        <a class="btn btn-sm" href="${esc(file.download_url)}">Save</a>
        <button type="button" class="btn btn-sm btn-danger" data-detail-delete-file="${esc(file.format)}" data-work-id="${work.id}" data-work-source="${esc(work.source || 'ao3')}">Delete</button>
      </span>
    </div>`).join('')}</div>`;
}

function openLibraryDetails(workId, source = 'ao3') {
  const work = libraryWorkById(workId, source);
  if (!work) {
    toast('That work is no longer in the current results.', 'error');
    return;
  }
  const workSource = String(work.source || source || 'ao3').toLowerCase();
  const url = work.url || (workSource === 'ffn'
    ? `https://www.fanfiction.net/s/${work.id}/1/`
    : workSource === 'wattpad' ? `https://www.wattpad.com/story/${work.id}` : `https://archiveofourown.org/works/${work.id}`);
  const detailFiles = work.files || [];
  const htmlFile = detailFiles.find((file) => file.format === 'html');
  const epubFile = detailFiles.find((file) => file.format === 'epub');
  const convertedEpub = Boolean(epubFile && epubFile.origin === 'converted');
  const modal = openModal({
    title: work.title,
    subtitle: (work.authors || []).join(', ') || 'Anonymous',
    size: 'modal-lg',
    bodyHtml: `
      <div class="detail-meta">
        ${sourceBadge(workSource)}
        ${ratingBadge(work.rating)}
        ${completeBadge(work.complete)}
        ${work.restricted ? '<span class="badge badge-outline">Restricted</span>' : ''}
        ${(work.fandoms || []).map((f) => `<span class="tag tag-fandom">${esc(f)}</span>`).join('')}
      </div>
      ${work.summary ? `<div class="detail-section"><h4>Summary</h4><p class="summary-text" style="margin-top:0">${esc(work.summary)}</p></div>` : ''}
      <div class="detail-section"><h4>Reading</h4>
        ${readingProgressHtml(work) || '<p class="muted">Not started yet.</p>'}
        <div class="work-actions" style="margin-top:8px">
          ${work.reading_status === 'finished' ? '' : '<button type="button" class="btn btn-sm" data-detail-mark="finished">Mark as finished</button>'}
          ${work.progress ? '<button type="button" class="btn btn-sm" data-detail-mark="unread">Mark as unread</button>' : ''}
        </div>
      </div>
      <div class="detail-section"><h4>Files</h4>${filesDetailHtml(work)}</div>
      <div class="detail-section"><h4>Metadata</h4>${publicMetaTagsHtml(work)}${detailStatsHtml(work)}</div>
      ${work.folder ? `<div class="detail-section"><h4>Folder</h4><div class="folder-path mono">${esc(work.folder)}</div></div>` : ''}`,
    footHtml: `
      <a class="btn btn-ghost" href="${esc(url)}" target="_blank" rel="noopener noreferrer">${ICONS.external} Open on ${esc(sourceLabel(workSource))}</a>
      <span class="spacer"></span>
      <button type="button" class="btn btn-danger" data-detail-delete-work>${ICONS.trash} Delete work</button>
      <button type="button" class="btn" data-detail-more-formats>Add format</button>
      ${htmlFile ? `<a class="btn btn-primary" href="${readerHref(work)}" data-close>${readLabel(work)}</a>` : ''}
      ${htmlFile && (!epubFile || convertedEpub) ? `<button type="button" class="btn" data-detail-convert-epub>${convertedEpub ? 'Rebuild EPUB' : 'Convert to EPUB'}</button>` : ''}
      <button type="button" class="btn" data-detail-update>${ICONS.refresh} Update</button>
      <button type="button" class="btn" data-close>Close</button>`,
  });
  bindModalCloseButtons(modal);
  modal.modalEl.querySelectorAll('[data-detail-mark]').forEach((btn) => {
    btn.addEventListener('click', async () => {
      const unread = btn.dataset.detailMark === 'unread';
      const chapter = Math.max(1, Number(work.chapters_current) || 1) - 1;
      btn.disabled = true;
      try {
        await api(libraryWorkApi(workSource, work.id, '/progress'), unread
          ? { method: 'DELETE' }
          : { method: 'POST', body: { chapter_index: chapter, scroll_percent: 100 } });
        modal.close();
        toast(`"${work.title}" marked as ${unread ? 'unread' : 'finished'}.`, 'success');
        await refreshLibraryCurrent({ silent: true });
      } catch (err) {
        toast(err.message, 'error');
        btn.disabled = false;
      }
    });
  });
  const detailConvertBtn = modal.modalEl.querySelector('[data-detail-convert-epub]');
  if (detailConvertBtn) {
    detailConvertBtn.addEventListener('click', () => {
      modal.close();
      convertSingleWorkEpub(work.id, null, workSource);
    });
  }
  modal.modalEl.querySelector('[data-detail-more-formats]').addEventListener('click', () => {
    modal.close();
    openMoreFormatsModal(work);
  });
  modal.modalEl.querySelector('[data-detail-update]').addEventListener('click', () => {
    modal.close();
    triggerUpdate([{ source: workSource, id: work.id }]);
  });
  modal.modalEl.querySelector('[data-detail-delete-work]').addEventListener('click', () => {
    modal.close();
    deleteWorksWithConfirm([work]);
  });
  modal.modalEl.querySelectorAll('[data-detail-delete-file]').forEach((btn) => {
    btn.addEventListener('click', async () => {
      const fmt = btn.dataset.detailDeleteFile;
      const ok = await confirmDialog({
        title: 'Delete file?',
        message: `Delete the ${fmt.toUpperCase()} file for "${work.title}" from disk? The work stays in your library if other formats remain.`,
        confirmLabel: 'Delete file',
        danger: true,
      });
      // The confirmation replaced this dialog: bring it back when declined.
      if (!ok) {
        if (state.view === 'library') openLibraryDetails(work.id, workSource);
        return;
      }
      try {
        await api(libraryWorkApi(workSource, work.id, `/files/${fmt}`), { method: 'DELETE' });
        toast(`Deleted ${fmt.toUpperCase()} file.`, 'success');
        await refreshLibraryCurrent({ silent: true });
      } catch (err) {
        toast(err.message, 'error');
      }
    });
  });
}

function openMoreFormatsModal(work) {
  const workSource = String(work.source || 'ao3').toLowerCase();
  const label = sourceLabel(workSource);
  const modal = openModal({
    title: work.title,
    subtitle: 'Add or re-download formats',
    bodyHtml: `<div class="modal-spinner"><span class="spinner"></span> Checking available formats on ${esc(label)}…</div>`,
    footHtml: `<button type="button" class="btn" data-close>Close</button>`,
  });
  bindModalCloseButtons(modal);
  const workUrl = workSource === 'ao3'
    ? `/api/ao3/work/${work.id}`
    : `/api/sources/${encodeURIComponent(workSource)}/work/${work.id}`;
  api(workUrl).then((data) => {
    if (!modal.isOpen()) return;
    const available = data.formats || [];
    const formats = sourceFormats(workSource).filter((fmt) => fmt === 'html' || available.includes(fmt));
    const existing = (work.files || []).map((f) => f.format);
    const missing = formats.filter((fmt) => !existing.includes(fmt));
    const selected = missing.length ? missing : [];
    const descriptions = {};
    if (formats.includes('html')) {
      if (workSource === 'ffn') {
        descriptions.html = 'Assembled chapter-by-chapter HTML from FanFiction.Net';
      } else if (workSource === 'wattpad') {
        descriptions.html = 'Assembled chapter-by-chapter HTML from Wattpad (includes cover and inline images)';
      } else {
        descriptions.html = available.includes('html')
          ? 'Official AO3 HTML download'
          : 'HTML saved from the full work page (official HTML not listed)';
      }
    }
    modal.body.innerHTML = `
      <div class="modal-note">Formats already in your library are marked. Select the formats you want to add or refresh.</div>
      ${formatGridHtml({ formats, selected, existing, descriptions })}
      <div class="modal-note error hidden" data-modal-error style="margin-top:12px"></div>`;
    modal.foot.innerHTML = `<button type="button" class="btn" data-close>Cancel</button>
      <button type="button" class="btn btn-primary" data-submit-formats>${ICONS.download} Download selected</button>`;
    bindModalCloseButtons(modal);
    const submitBtn = modal.modalEl.querySelector('[data-submit-formats]');
    const errorBox = modal.modalEl.querySelector('[data-modal-error]');
    submitBtn.addEventListener('click', async () => {
      const selectedFormats = collectFormats(modal.modalEl);
      if (!selectedFormats.length) {
        errorBox.textContent = 'Select at least one format.';
        errorBox.classList.remove('hidden');
        return;
      }
      submitBtn.disabled = true;
      errorBox.classList.add('hidden');
      try {
        await api('/api/downloads', {
          method: 'POST',
          body: {
            source: workSource,
            work_ids: [work.id],
            formats: selectedFormats,
            titles: { [String(work.id)]: work.title },
          },
        });
        modal.close();
        toast(`Queued ${selectedFormats.map((f) => f.toUpperCase()).join(', ')} for "${work.title}".`, 'success', {
          action: { label: 'View queue', run: () => navigate('queue') },
        });
        refreshJobs(false);
      } catch (err) {
        errorBox.textContent = err.message;
        errorBox.classList.remove('hidden');
        submitBtn.disabled = false;
      }
    });
  }).catch((err) => {
    if (!modal.isOpen()) return;
    const loginHint = err.status === 401 && workSource === 'ao3'
      ? '<br />Log in to AO3 in <strong>Settings</strong> to access restricted works.'
      : '';
    modal.body.innerHTML = `<div class="modal-note error">${esc(err.message)}${loginHint}</div>`;
    modal.foot.innerHTML = `<button type="button" class="btn" data-close>Close</button>
      ${err.status === 401 && workSource === 'ao3' ? '<button type="button" class="btn btn-primary" data-open-settings>Open settings</button>' : ''}
      <button type="button" class="btn btn-primary" data-retry>Retry</button>`;
    bindModalCloseButtons(modal);
    modal.modalEl.querySelector('[data-retry]').addEventListener('click', () => {
      modal.close();
      openMoreFormatsModal(work);
    });
    const settingsBtn = modal.modalEl.querySelector('[data-open-settings]');
    if (settingsBtn) {
      settingsBtn.addEventListener('click', () => {
        modal.close();
        navigate('settings');
      });
    }
  });
}

async function triggerUpdate(items, force = false) {
  const normalized = (items || []).map((entry) => {
    if (entry && typeof entry === 'object') return entry;
    return { source: 'ao3', id: Number(entry) };
  }).filter((entry) => Number.isFinite(Number(entry.id)));
  if (!normalized.length) return false;
  try {
    await api('/api/library/update', { method: 'POST', body: { items: normalized, force } });
    toast(`Update queued for ${normalized.length} work${normalized.length === 1 ? '' : 's'}.`, 'success', {
      action: { label: 'View queue', run: () => navigate('queue') },
    });
    refreshJobs(false);
    return true;
  } catch (err) {
    toast(err.message, 'error');
    return false;
  }
}

async function updateWorksInProgress() {
  const source = state.library.filters.source || '';
  const ok = await confirmDialog({
    title: 'Update works in progress?',
    message: `Check every incomplete ${source ? `${sourceLabel(source)} ` : ''}work in your library for new chapters. Requests stay politely spaced, so a large library can take a while; follow it in the Queue.`,
    confirmLabel: 'Check for updates',
  });
  if (!ok) return;
  try {
    const data = await api('/api/library/update', {
      method: 'POST',
      body: { all_incomplete: true, only_source: source || null },
    });
    const total = (data.jobs || [data]).reduce((sum, job) => sum + (job.total || 0), 0);
    toast(`Update queued for ${total} work${total === 1 ? '' : 's'} in progress.`, 'success', {
      action: { label: 'View queue', run: () => navigate('queue') },
    });
    refreshJobs(false);
  } catch (err) {
    toast(err.message, 'error');
  }
}

async function openDuplicatesModal(button) {
  button.disabled = true;
  let groups;
  try {
    groups = (await api('/api/library/duplicates')).groups;
  } catch (err) {
    toast(err.message, 'error');
    return;
  } finally {
    button.disabled = false;
  }
  if (state.view !== 'library') return;
  if (!groups.length) {
    toast('No duplicates found.', 'success');
    return;
  }
  const copyRow = (work, index) => `
      <label class="check-row">
        <input type="checkbox" data-duplicate="${esc(libraryWorkKey(work))}" ${work.likely ? 'checked' : ''} />
        <span>
          ${sourceBadge(work.source)} ${fmtNum(work.word_count || 0)} words · ${work.chapters_current || '?'}/${work.chapters_total || '?'} chapters · ${work.complete ? 'complete' : 'in progress'}${work.updated_at ? ` · ${esc(fmtDate(work.updated_at))}` : ''}${work.started ? ' · <strong>reading</strong>' : ''}
          ${work.files.some((file) => file.format === 'html') ? `<a href="${readerHref(work)}" target="_blank" rel="noopener">Read</a>` : ''}
          ${index && !work.likely ? '<span class="hint">Different length or chapters: check before deleting.</span>' : ''}
        </span>
      </label>`;
  const modal = openModal({
    title: 'Remove duplicates',
    subtitle: `${groups.length} ${groups.length === 1 ? 'story' : 'stories'} with more than one copy`,
    size: 'modal-lg',
    bodyHtml: `
      <p class="hint">Works with the same title, author and language, for example posted on two sites. Ticked copies will be deleted with their files.</p>
      ${groups.map((works) => `
        <fieldset class="duplicate-group">
          <legend>${esc(works[0].title)} <span class="muted">by ${esc(works[0].authors.join(', ') || 'Anonymous')}</span></legend>
          ${works.map(copyRow).join('')}
        </fieldset>`).join('')}`,
    footHtml: `<button type="button" class="btn" data-close>Cancel</button>
      <button type="button" class="btn btn-danger-solid" data-delete-duplicates></button>`,
  });
  bindModalCloseButtons(modal);
  const submit = modal.modalEl.querySelector('[data-delete-duplicates]');
  const ticked = () => [...modal.body.querySelectorAll('[data-duplicate]:checked')];
  const updateCount = () => {
    const count = ticked().length;
    submit.disabled = !count;
    submit.textContent = `Delete ${count} ${count === 1 ? 'copy' : 'copies'}`;
  };
  updateCount();
  modal.body.addEventListener('change', (event) => {
    const boxes = [...event.target.closest('.duplicate-group').querySelectorAll('[data-duplicate]')];
    if (boxes.every((box) => box.checked)) {
      event.target.checked = false;
      toast('At least one copy has to stay: untick the one to keep first.', 'info');
    }
    updateCount();
  });
  submit.addEventListener('click', () => {
    const byKey = new Map(groups.flat().map((work) => [libraryWorkKey(work), work]));
    deleteWorksWithConfirm(ticked().map((box) => byKey.get(box.dataset.duplicate)));
  });
}

async function deleteWorksWithConfirm(works) {
  if (!works.length) return;
  const many = works.length > 1;
  const what = many ? `${works.length} works` : `"${works[0].title}"`;
  const ok = await confirmDialog({
    title: many ? `Delete ${what} from library?` : 'Delete work from library?',
    message: `Delete ${what} and all of ${many ? 'their' : 'its'} downloaded files from disk? This cannot be undone.`,
    confirmLabel: many ? `Delete ${what}` : 'Delete work',
    danger: true,
  });
  if (!ok) return;
  let deleted = 0;
  let error = null;
  for (const work of works) {
    try {
      await api(libraryWorkApi(work.source || 'ao3', work.id), { method: 'DELETE' });
      state.library.selected.delete(libraryWorkKey(work));
      deleted += 1;
    } catch (err) {
      error = err;
    }
  }
  if (deleted) toast(`Deleted ${many ? `${deleted} work${deleted === 1 ? '' : 's'}` : what} from the library.`, 'success');
  if (error) toast(error.message, 'error');
  await refreshLibraryCurrent({ silent: true });
}

/* ------------------------------------------------------------------------- *
 *  Reader view
 * ------------------------------------------------------------------------- */

function loadStoredReaderFontSize() {
  try {
    const value = Number(localStorage.getItem('ao3-reader-font-size'));
    return Number.isFinite(value) && value >= 14 && value <= 32 ? value : 18;
  } catch (err) {
    return 18;
  }
}

function changeReaderFontSize(delta) {
  const r = state.reader;
  const next = Math.max(14, Math.min(32, r.fontSize + delta));
  if (next === r.fontSize) return;
  r.fontSize = next;
  try { localStorage.setItem('ao3-reader-font-size', String(next)); } catch (err) { /* ignore */ }
  if (r.el) {
    const percent = currentReaderScrollPercent();
    r.el.style.setProperty('--reader-font-size', `${next}px`);
    requestAnimationFrame(() => {
      if (state.view === 'read' && state.reader.data) {
        window.scrollTo(0, Math.round(measureReaderLayout() * percent / 100));
        updateReaderProgressBar();
      }
    });
  }
}

const READER_DISPLAY_OPTIONS = {
  tone: { label: 'Page colour', values: [['', 'Match app theme'], ['sepia', 'Sepia'], ['black', 'Black']] },
  font: { label: 'Font', values: [['', 'Serif'], ['sans', 'Sans serif']] },
  spacing: { label: 'Line spacing', values: [['compact', 'Compact'], ['', 'Normal'], ['relaxed', 'Relaxed']] },
  width: { label: 'Text width', values: [['narrow', 'Narrow'], ['', 'Normal'], ['wide', 'Wide']] },
};

function loadReaderDisplay() {
  try {
    return JSON.parse(localStorage.getItem('ao3-reader-display')) || {};
  } catch (err) {
    return {};
  }
}

function applyReaderDisplay(display) {
  const el = state.reader.el;
  if (!el) return;
  // CSS does the rest: .reader-view[data-reader-tone="sepia"] and so on.
  for (const key of Object.keys(READER_DISPLAY_OPTIONS)) {
    el.setAttribute(`data-reader-${key}`, display[key] || '');
  }
}

function openReaderDisplayModal() {
  const display = loadReaderDisplay();
  const modal = openModal({
    title: 'Reading display',
    bodyHtml: `<div class="form-grid">${Object.entries(READER_DISPLAY_OPTIONS).map(([key, option]) => `
      <div class="field">
        <label for="reader-display-${key}">${option.label}</label>
        <select class="select" id="reader-display-${key}" data-reader-display="${key}">
          ${option.values.map(([value, label]) => `<option value="${value}" ${(display[key] || '') === value ? 'selected' : ''}>${label}</option>`).join('')}
        </select>
      </div>`).join('')}</div>
      <p class="hint" style="margin-top:12px">Changes apply immediately and are remembered in this browser. Use ← and → to move between chapters.</p>`,
    footHtml: '<button type="button" class="btn btn-primary" data-close>Done</button>',
  });
  modal.modalEl.querySelectorAll('[data-reader-display]').forEach((select) => {
    select.addEventListener('change', () => {
      // Keep the reader on the same passage while the text reflows.
      const percent = currentReaderScrollPercent();
      display[select.dataset.readerDisplay] = select.value;
      try { localStorage.setItem('ao3-reader-display', JSON.stringify(display)); } catch (err) { /* ignore */ }
      applyReaderDisplay(display);
      window.scrollTo(0, Math.round(measureReaderLayout() * percent / 100));
      updateReaderProgressBar();
    });
  });
}

function measureReaderLayout() {
  const r = state.reader;
  if (state.view !== 'read' || !r.data) return 0;
  r.scrollMax = Math.max(0, document.documentElement.scrollHeight - window.innerHeight);
  return r.scrollMax;
}

function currentReaderScrollPercent() {
  const r = state.reader;
  const max = r.scrollMax || measureReaderLayout();
  // A chapter that fits on screen cannot scroll: it is all visible, so all read.
  if (max <= 0) return 100;
  return Math.max(0, Math.min(100, (window.scrollY / max) * 100));
}

function readerProgressPayload() {
  const r = state.reader;
  const data = r.data;
  if (!data) return null;
  const chapters = data.chapters || [];
  const chapter = chapters[r.chapterIndex];
  // While the saved position is being restored the page is still at the top.
  const percent = r.restoring ? r.restorePercent : currentReaderScrollPercent();
  return {
    chapter_index: r.chapterIndex,
    scroll_percent: Math.round(percent * 100) / 100,
    chapter_title: chapter ? chapter.title : null,
  };
}

async function persistReaderProgress({ keepalive = false } = {}) {
  const r = state.reader;
  const payload = readerProgressPayload();
  if (!payload || r.workId == null) return null;
  r.savedProgress = payload;
  state.library.dirty = true;
  const url = libraryWorkApi(r.source || 'ao3', r.workId, '/progress');
  try {
    if (keepalive) {
      // Views opened next wait for this so they show the position just saved.
      r.saving = fetch(url, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(payload),
        keepalive: true,
      }).catch(() => {});
      return payload;
    }
    await api(url, { method: 'POST', body: payload });
  } catch (err) {
    // Saving progress should never interrupt reading.
  }
  return payload;
}

function updateReaderProgressBar() {
  const r = state.reader;
  const data = r.data;
  if (!data || !r.el) return;
  const total = Math.max(1, (data.chapters || []).length);
  const scroll = currentReaderScrollPercent();
  const overall = Math.max(0, Math.min(100, ((r.chapterIndex + scroll / 100) / total) * 100));
  const bar = r.progressBar || (r.progressBar = r.el.querySelector('[data-reader-progress]'));
  if (bar) {
    const scale = (overall / 100).toFixed(4);
    if (r.lastProgressScale !== scale) {
      bar.style.transform = `scaleX(${scale})`;
      r.lastProgressScale = scale;
    }
  }
  const page = r.pageLabel || (r.pageLabel = r.el.querySelector('[data-reader-page]'));
  if (page) {
    const text = `Chapter ${r.chapterIndex + 1} of ${total} · ${Math.round(scroll)}%`;
    if (r.lastProgressText !== text) {
      page.textContent = text;
      r.lastProgressText = text;
    }
  }
}

function readerTocHtml(data) {
  const r = state.reader;
  const chapters = data.chapters || [];
  const items = chapters.map((chapter, index) => (
    `<li><button type="button" class="${index === r.chapterIndex ? 'active' : ''}" data-reader-chapter="${index}">${esc(chapter.title)}</button></li>`
  )).join('');
  return `<h3>Contents</h3><ol class="reader-toc-list">${items}</ol>`;
}

function scrollToReaderAnchor(id, smooth = true) {
  let element = null;
  try { element = document.getElementById(id); } catch (err) { element = null; }
  if (!element) return false;
  const reduceMotion = window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches;
  element.scrollIntoView({ behavior: smooth && !reduceMotion ? 'smooth' : 'auto', block: 'start' });
  return true;
}

function findReaderAnchorChapter(id) {
  const chapters = (state.reader.data && state.reader.data.chapters) || [];
  const escaped = String(id).replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
  const pattern = new RegExp(`id\\s*=\\s*["']${escaped}["']`);
  for (let index = 0; index < chapters.length; index += 1) {
    if (pattern.test(chapters[index].html || '')) return index;
  }
  return null;
}

function renderReaderChapter({ restorePercent = null } = {}) {
  const r = state.reader;
  const data = r.data;
  const wrap = r.el;
  if (!data || !wrap) return;
  const chapters = data.chapters || [];
  if (!chapters.length) {
    wrap.innerHTML = `<div class="empty-state"><div class="empty-icon">${ICONS.alert}</div><div class="empty-title">No readable chapters</div><div class="empty-text">This work has no readable chapters in its HTML file.</div><a class="btn btn-primary" href="#/library">Back to library</a></div>`;
    return;
  }
  r.chapterIndex = Math.max(0, Math.min(r.chapterIndex, chapters.length - 1));
  const chapter = chapters[r.chapterIndex];
  const token = ++r.renderToken;
  const paper = wrap.querySelector('#reader-paper');
  const intro = r.chapterIndex === 0 && data.intro_html
    ? `<details class="reader-work-intro"><summary>Summary &amp; notes</summary><div class="reader-intro-body">${data.intro_html}</div></details>`
    : '';
  paper.innerHTML = `${intro}<h1 class="reader-chapter-title">${esc(chapter.title)}</h1><div class="reader-chapter" id="reader-chapter-content">${chapter.html || '<p class="muted">This chapter is empty.</p>'}</div>`;
  const toc = wrap.querySelector('[data-reader-toc]');
  if (toc) toc.innerHTML = readerTocHtml(data);
  const prevBtn = wrap.querySelector('[data-reader-action="prev"]');
  const nextBtn = wrap.querySelector('[data-reader-action="next"]');
  if (prevBtn) prevBtn.disabled = r.chapterIndex <= 0;
  if (nextBtn) nextBtn.disabled = r.chapterIndex >= chapters.length - 1;

  const targetPercent = restorePercent !== null ? Math.max(0, Math.min(100, Number(restorePercent) || 0)) : 0;
  r.restoring = true;
  r.restorePercent = targetPercent;
  const applyScroll = () => {
    if (r.renderToken !== token) return;
    const max = measureReaderLayout();
    if (targetPercent > 0) {
      window.scrollTo(0, Math.round(max * targetPercent / 100));
    } else {
      window.scrollTo(0, 0);
    }
  };
  if (r.resizeObserver) {
    r.resizeObserver.disconnect();
    r.resizeObserver = null;
  }
  if (typeof ResizeObserver !== 'undefined') {
    r.resizeObserver = new ResizeObserver(() => {
      if (state.view !== 'read' || r.data !== data || r.el !== wrap) return;
      measureReaderLayout();
      updateReaderProgressBar();
    });
    r.resizeObserver.observe(paper);
  }
  window.scrollTo(0, 0);
  requestAnimationFrame(() => {
    applyScroll();
    requestAnimationFrame(() => {
      applyScroll();
      window.setTimeout(() => {
        if (r.renderToken !== token) return;
        if (r.pendingAnchor) {
          const id = r.pendingAnchor;
          r.pendingAnchor = null;
          scrollToReaderAnchor(id, false);
        } else if (targetPercent > 0) {
          applyScroll();
        }
        r.restoring = false;
        updateReaderProgressBar();
      }, 240);
    });
  });
  paper.querySelectorAll('img').forEach((img) => {
    if (!img.complete) {
      img.addEventListener('load', () => {
        if (r.renderToken === token && r.restoring) applyScroll();
      }, { once: true });
    }
  });
  updateReaderProgressBar();
}

function goToReaderChapter(index, { anchor = null } = {}) {
  const r = state.reader;
  const data = r.data;
  if (!data) return;
  const chapters = data.chapters || [];
  if (!chapters.length) return;
  const target = Math.max(0, Math.min(Number(index) || 0, chapters.length - 1));
  if (target === r.chapterIndex && !anchor) {
    const reduceMotion = window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches;
    window.scrollTo({ top: 0, behavior: reduceMotion ? 'auto' : 'smooth' });
    return;
  }
  r.chapterIndex = target;
  r.pendingAnchor = anchor;
  renderReaderChapter({ restorePercent: 0 });
  persistReaderProgress();
}

function openReaderTocModal() {
  const r = state.reader;
  const data = r.data;
  if (!data) return;
  const chapters = data.chapters || [];
  const modal = openModal({
    title: 'Contents',
    subtitle: data.title || '',
    bodyHtml: `<div class="reader-toc-list reader-toc-modal">
      ${chapters.map((chapter, index) => (
        `<button type="button" class="reader-toc-modal-item${index === r.chapterIndex ? ' active' : ''}" data-reader-modal-chapter="${index}">${esc(chapter.title)}</button>`
      )).join('')}
    </div>`,
    footHtml: '<button type="button" class="btn" data-close>Close</button>',
  });
  bindModalCloseButtons(modal);
  modal.modalEl.querySelectorAll('[data-reader-modal-chapter]').forEach((button) => {
    button.addEventListener('click', () => {
      const index = Number(button.dataset.readerModalChapter);
      modal.close();
      goToReaderChapter(index);
    });
  });
}

function onReaderClick(event) {
  const r = state.reader;
  const actionTarget = event.target.closest('[data-reader-action]');
  if (actionTarget) {
    const action = actionTarget.dataset.readerAction;
    if (action === 'toc') { openReaderTocModal(); return; }
    if (action === 'display') { openReaderDisplayModal(); return; }
    if (action === 'font-dec') { changeReaderFontSize(-2); return; }
    if (action === 'font-inc') { changeReaderFontSize(2); return; }
    if (action === 'prev') { goToReaderChapter(r.chapterIndex - 1); return; }
    if (action === 'next') { goToReaderChapter(r.chapterIndex + 1); return; }
  }
  const chapterButton = event.target.closest('[data-reader-chapter]');
  if (chapterButton) {
    goToReaderChapter(Number(chapterButton.dataset.readerChapter));
    return;
  }
  const link = event.target.closest('a');
  if (link) {
    const href = link.getAttribute('href') || '';
    if (href.startsWith('#') && !href.startsWith('#/') && href.length > 1) {
      event.preventDefault();
      const id = decodeURIComponent(href.slice(1));
      if (scrollToReaderAnchor(id)) return;
      const chapterIndex = findReaderAnchorChapter(id);
      if (chapterIndex !== null) goToReaderChapter(chapterIndex, { anchor: id });
    }
  }
}

function buildReaderDom(wrap, data) {
  const r = state.reader;
  const authors = (data.authors || []).map(esc).join(', ') || 'Anonymous';
  wrap.innerHTML = `
    <div class="reader-topbar card">
      <a class="btn btn-ghost btn-sm" href="#/library">← Library</a>
      <div class="reader-heading">
        <div class="reader-work-title">${esc(data.title || (data.work && data.work.title) || 'Reader')}</div>
        <div class="reader-byline">by ${authors}</div>
      </div>
      <div class="reader-tools">
        <button type="button" class="btn btn-sm" data-reader-action="toc">Contents</button>
        <button type="button" class="icon-btn" data-reader-action="font-dec" title="Smaller text" aria-label="Decrease font size">A−</button>
        <button type="button" class="icon-btn" data-reader-action="font-inc" title="Larger text" aria-label="Increase font size">A+</button>
        <button type="button" class="btn btn-sm" data-reader-action="display">Display</button>
      </div>
    </div>
    <div class="reader-progress-strip" aria-hidden="true"><div class="reader-progress-fill" data-reader-progress></div></div>
    <div class="reader-layout">
      <aside class="reader-sidebar card" data-reader-toc aria-label="Chapters"></aside>
      <div class="reader-main">
        <article class="card reader-paper" id="reader-paper"></article>
        <div class="reader-pager">
          <button type="button" class="btn" data-reader-action="prev">← Previous</button>
          <span class="reader-page-label" data-reader-page></span>
          <button type="button" class="btn btn-primary" data-reader-action="next">Next →</button>
        </div>
      </div>
    </div>`;
  r.progressBar = wrap.querySelector('[data-reader-progress]');
  r.pageLabel = wrap.querySelector('[data-reader-page]');
  r.lastProgressScale = null;
  r.lastProgressText = null;
  wrap.addEventListener('click', onReaderClick);
}

function renderReaderView(root, workId, source = 'ao3') {
  const r = state.reader;
  r.workId = workId;
  r.source = String(source || 'ao3').toLowerCase();
  r.data = null;
  r.loading = true;
  r.error = null;
  r.chapterIndex = 0;
  r.restoring = false;
  r.pendingAnchor = null;
  r.saveTimer = null;
  r.scrollMax = 0;
  r.progressBar = null;
  r.pageLabel = null;
  r.lastProgressScale = null;
  r.lastProgressText = null;
  if (r.resizeObserver) {
    r.resizeObserver.disconnect();
    r.resizeObserver = null;
  }
  const wrap = document.createElement('div');
  wrap.className = 'view-inner reader-view';
  wrap.style.setProperty('--reader-font-size', `${r.fontSize}px`);
  wrap.innerHTML = `<div class="card reader-loading-card"><span class="spinner"></span> Loading work…</div>`;
  root.appendChild(wrap);
  r.el = wrap;
  applyReaderDisplay(loadReaderDisplay());
  api(libraryWorkApi(r.source, workId, '/reader')).then((data) => {
    if (state.view !== 'read' || state.reader.workId !== workId || state.reader.source !== r.source || state.reader.el !== wrap) return;
    r.data = data;
    r.loading = false;
    const chapters = data.chapters || [];
    let chapterIndex = 0;
    let restorePercent = 0;
    if (data.progress) {
      const savedIndex = Number(data.progress.chapter_index);
      if (Number.isFinite(savedIndex) && savedIndex >= 0 && savedIndex < chapters.length) {
        chapterIndex = savedIndex;
        restorePercent = Math.max(0, Math.min(100, Number(data.progress.scroll_percent) || 0));
      }
    }
    r.chapterIndex = chapterIndex;
    buildReaderDom(wrap, data);
    renderReaderChapter({ restorePercent });
  }).catch((err) => {
    if (state.view !== 'read' || state.reader.workId !== workId || state.reader.source !== r.source || state.reader.el !== wrap) return;
    r.loading = false;
    r.error = err.message;
    wrap.innerHTML = `<div class="empty-state">
      <div class="empty-icon">${ICONS.alert}</div>
      <div class="empty-title">Could not open this work</div>
      <div class="empty-text">${esc(err.message)}</div>
      <a class="btn btn-primary" href="#/library">Back to library</a>
    </div>`;
  });
}

/* ------------------------------------------------------------------------- *
 *  Queue view
 * ------------------------------------------------------------------------- */

const JOB_STATUS_LABELS = {
  queued: 'Queued',
  running: 'Running',
  paused: 'Paused',
  completed: 'Completed',
  partial: 'Completed with errors',
  failed: 'Failed',
  cancelled: 'Cancelled',
  done: 'Done',
  skipped: 'Skipped',
};

const JOB_KIND_LABELS = {
  download: 'Download',
  bulk: 'Bulk download',
  update: 'Library update',
  convert: 'EPUB conversion',
  compress: 'Library compression',
};

function jobStatusBadge(status) {
  const cls = {
    queued: 'badge-neutral',
    running: 'badge-info',
    paused: 'badge-warning',
    completed: 'badge-success',
    partial: 'badge-warning',
    failed: 'badge-danger',
    cancelled: 'badge-neutral',
    done: 'badge-success',
    skipped: 'badge-info',
  }[status] || 'badge-neutral';
  return `<span class="badge ${cls}">${esc(JOB_STATUS_LABELS[status] || status)}</span>`;
}

function updateQueueToolbar() {
  const pauseBtn = document.getElementById('queue-pause-all-btn');
  const resumeBtn = document.getElementById('queue-resume-all-btn');
  const cancelBtn = document.getElementById('queue-cancel-all-btn');
  const clearBtn = document.getElementById('queue-clear-btn');
  const banner = document.getElementById('queue-paused-banner');
  if (!pauseBtn && !resumeBtn && !cancelBtn && !banner) return;
  const jobs = state.jobs || [];
  const pausable = jobs.filter((job) => (
    !job.cancel_requested && (
      job.status === 'queued' || (job.status === 'running' && !job.pause_requested)
    )
  )).length;
  const resumable = jobs.filter((job) => (
    job.status === 'paused' || (job.status === 'running' && job.pause_requested)
  )).length;
  const cancellable = jobs.filter((job) => (
    isPendingJob(job) && !job.cancel_requested
  )).length;
  if (pauseBtn) pauseBtn.disabled = state.queuePaused && pausable === 0;
  if (resumeBtn) resumeBtn.disabled = !state.queuePaused && resumable === 0;
  if (cancelBtn) cancelBtn.disabled = cancellable === 0;
  if (clearBtn) clearBtn.disabled = jobs.every(isPendingJob);
  if (banner) banner.hidden = !state.queuePaused;
}

function renderQueueView(root) {
  root.innerHTML = `
    <div class="view-inner">
      <div class="page-header">
        <div>
          <h1 class="page-title">Queue</h1>
          <p class="page-subtitle">Background downloads and library updates. Jobs keep running while you browse other views.</p>
        </div>
        <div class="page-actions">
          <button type="button" class="btn" id="queue-pause-all-btn">Pause all</button>
          <button type="button" class="btn" id="queue-resume-all-btn">Resume all</button>
          <button type="button" class="btn btn-danger" id="queue-cancel-all-btn">Cancel all</button>
          <button type="button" class="btn" id="queue-clear-btn">${ICONS.trash} Clear finished</button>
        </div>
      </div>
      <div id="queue-paused-banner" class="queue-paused-banner" hidden>
        <strong>Queue paused.</strong> Running jobs stop after their current work and new jobs wait until you resume.
      </div>
      <div id="queue-jobs" aria-live="polite"></div>
    </div>`;
  root.querySelector('#queue-pause-all-btn').addEventListener('click', async (event) => {
    event.currentTarget.disabled = true;
    try {
      await api('/api/jobs/pause', { method: 'POST' });
      toast('All jobs paused.', 'success');
      await refreshJobs(false);
    } catch (err) {
      toast(err.message, 'error');
    } finally {
      updateQueueToolbar();
    }
  });
  root.querySelector('#queue-resume-all-btn').addEventListener('click', async (event) => {
    event.currentTarget.disabled = true;
    try {
      await api('/api/jobs/resume', { method: 'POST' });
      toast('All jobs resumed.', 'success');
      await refreshJobs(false);
    } catch (err) {
      toast(err.message, 'error');
    } finally {
      updateQueueToolbar();
    }
  });
  root.querySelector('#queue-cancel-all-btn').addEventListener('click', async (event) => {
    event.currentTarget.disabled = true;
    try {
      const ok = await confirmDialog({
        title: 'Cancel all pending jobs?',
        message: 'Queued and paused jobs are cancelled immediately. Running jobs stop after their current work and are marked cancelled. Downloaded files and the library are not affected.',
        confirmLabel: 'Cancel all jobs',
        danger: true,
      });
      if (!ok) {
        updateQueueToolbar();
        return;
      }
      const data = await api('/api/jobs/cancel', { method: 'POST' });
      const count = Number(data.cancelled) || 0;
      toast(count > 0
        ? `Cancellation requested for ${count} job${count === 1 ? '' : 's'}.`
        : 'No pending jobs to cancel.', count > 0 ? 'success' : 'info');
      await refreshJobs(false);
    } catch (err) {
      toast(err.message, 'error');
    } finally {
      updateQueueToolbar();
    }
  });
  root.querySelector('#queue-clear-btn').addEventListener('click', async () => {
    const ok = await confirmDialog({
      title: 'Clear finished jobs?',
      message: 'Remove completed, failed, and cancelled jobs from the history? Downloaded files and the library are not affected.',
      confirmLabel: 'Clear history',
      danger: true,
    });
    if (!ok) return;
    try {
      await api('/api/jobs', { method: 'DELETE' });
      await refreshJobs(false);
      toast('Finished jobs cleared.', 'success');
    } catch (err) {
      toast(err.message, 'error');
    }
  });
  renderQueueList();
  updateQueueToolbar();
  refreshJobs(false);
}

function jobDetailsStale(job) {
  const detail = state.jobDetails[String(job.id)];
  return !detail || isActiveJob(job) || detail.updated_at !== job.updated_at;
}

function fetchJobDetails(jobId, force = false) {
  const key = String(jobId);
  if (!force && state.jobDetails[key]) return Promise.resolve(state.jobDetails[key]);
  if (state.jobDetailsLoading[key]) return Promise.resolve(null);
  state.jobDetailsLoading[key] = true;
  return api(`/api/jobs/${jobId}`)
    .then((detail) => {
      state.jobDetails[key] = detail;
      return detail;
    })
    .catch(() => null)
    .finally(() => {
      delete state.jobDetailsLoading[key];
    });
}

function jobProgress(job) {
  const items = job.items || [];
  const total = job.total || items.length || 0;
  let finished = 0;
  let failed = job.failed || 0;
  let cancelled = 0;
  if (items.length) {
    finished = items.filter((item) => !['queued', 'running'].includes(item.status)).length;
    failed = items.filter((item) => item.status === 'failed').length;
    cancelled = items.filter((item) => item.status === 'cancelled').length;
  } else {
    finished = Math.min(total, (job.completed || 0) + (job.failed || 0));
    if (total > 0 && ['completed', 'partial', 'failed', 'cancelled'].includes(job.status)) {
      finished = total;
    }
  }
  let percent = total > 0 ? Math.round((finished / total) * 100) : (job.status === 'running' ? 100 : 0);
  if (total > 0 && ['completed', 'partial', 'failed', 'cancelled'].includes(job.status)) percent = 100;
  return { total, finished, failed, cancelled, percent };
}

function jobItemHtml(item) {
  const source = String(item.source || 'ao3').toLowerCase();
  const files = (item.files_created || []).map((fmt) => (
    `<a class="file-chip" href="${libraryWorkApi(source, item.work_id, `/files/${encodeURIComponent(fmt)}`)}" target="_blank" rel="noopener">${esc(fmt)}</a>`
  )).join('');
  const formats = (item.formats || []).map((f) => esc(f.toUpperCase())).join(', ');
  const sourceLink = item.work_id
    ? (source === 'ffn'
      ? `https://www.fanfiction.net/s/${item.work_id}/1/`
      : source === 'wattpad'
        ? `https://www.wattpad.com/story/${item.work_id}`
        : `https://archiveofourown.org/works/${item.work_id}`)
    : null;
  const title = item.title || (item.work_id ? `Work ${item.work_id}` : 'Work');
  return `<div class="job-item">
    <div class="job-item-main">
      <div class="job-item-title">${sourceLink
        ? `<a href="${esc(sourceLink)}" target="_blank" rel="noopener noreferrer">${esc(title)}</a>`
        : esc(title)}
        ${item.work_id ? `<span class="muted"> #${item.work_id}</span>` : ''} ${sourceBadge(source)}
      </div>
      <div class="job-item-sub">Requested: ${formats || '—'}</div>
      ${item.message ? `<div class="job-item-note" data-job-item-progress>${esc(item.message)}</div>` : ''}
      ${files ? `<div class="job-item-files">${files}</div>` : ''}
      ${item.error ? `<div class="${item.status === 'failed' ? 'job-item-error' : 'job-item-note'}">${esc(item.error)}</div>` : ''}
    </div>
    ${jobStatusBadge(item.status)}
  </div>`;
}

function queueJobHtml(job) {
  const kindLabel = JOB_KIND_LABELS[job.kind] || job.kind;
  const progress = jobProgress(job);
  const detail = state.jobDetails[String(job.id)];
  const items = (detail && detail.items) || [];
  const totalWorks = job.total || items.length || 0;
  const isOpen = Object.prototype.hasOwnProperty.call(state.queueOpen, job.id)
    ? state.queueOpen[job.id]
    : false;
  let barClass = '';
  if (job.status === 'failed') barClass = 'danger';
  else if (job.status === 'partial') barClass = 'warning';
  else if (job.status === 'completed') barClass = 'success';
  let titleSuffix = '';
  if (job.kind === 'bulk' && job.payload) {
    const offset = Number(job.payload.offset || 0);
    const limit = Number(job.payload.limit || 0);
    if (limit > 0) {
      const range = `results ${fmtNum(offset + 1)}–${fmtNum(offset + limit)}`;
      titleSuffix = isActiveJob(job) ? ` (collecting ${range})` : ` (${range})`;
    }
  } else if (job.kind === 'download' && job.payload && job.payload.source === 'bulk') {
    const start = Number(job.payload.results_start || 0);
    const end = Number(job.payload.results_end || 0);
    if (start && end) titleSuffix = ` (results ${start}–${end})`;
  }
  let itemsHtml = '';
  if (job.kind !== 'bulk' && (totalWorks > 0 || items.length > 0)) {
    const count = items.length || totalWorks;
    const body = detail
      ? items.map(jobItemHtml).join('')
      : '<div class="job-item-sub">Loading work list…</div>';
    itemsHtml = `<details class="job-details" data-job-details="${job.id}" ${isOpen ? 'open' : ''}>
      <summary>${count} work${count === 1 ? '' : 's'}</summary>
      <div class="job-items">${body}</div>
    </details>`;
  }
  const canCancel = isPendingJob(job) && !job.cancel_requested;
  // Bulk collectors have no per-work items to retry.
  const canRetry = job.kind !== 'bulk' && ['partial', 'failed', 'cancelled'].includes(job.status);
  const canPause = !job.cancel_requested && (
    job.status === 'queued' || (job.status === 'running' && !job.pause_requested)
  );
  const canResume = !job.cancel_requested && (
    job.status === 'paused' || (job.status === 'running' && job.pause_requested)
  );
  let moveButtons = '';
  if (job.status === 'queued' || job.status === 'paused') {
    const jobSource = String(job.source || 'ao3').toLowerCase();
    const movable = (state.jobs || []).filter((entry) => (
      (entry.status === 'queued' || entry.status === 'paused')
      && String(entry.source || 'ao3').toLowerCase() === jobSource
    ));
    const index = movable.findIndex((entry) => entry.id === job.id);
    const upDisabled = index <= 0;
    const downDisabled = index < 0 || index >= movable.length - 1;
    moveButtons = `
          <button type="button" class="btn btn-sm" data-action="move-job" data-direction="up" data-job-id="${job.id}" ${upDisabled ? 'disabled' : ''} title="Move up" aria-label="Move job #${job.id} up">↑</button>
          <button type="button" class="btn btn-sm" data-action="move-job" data-direction="down" data-job-id="${job.id}" ${downDisabled ? 'disabled' : ''} title="Move down" aria-label="Move job #${job.id} down">↓</button>`;
  }
  return `<article class="job-card" data-job-id="${job.id}">
    <div class="job-head">
      <div>
        <div class="job-title">${esc(kindLabel)}${esc(titleSuffix)} ${sourceBadge(job.source)} ${jobStatusBadge(job.status)}</div>
        <div class="job-meta">Job #${job.id} · created ${fmtDateTimeShort(job.created_at)} · updated ${fmtDateTimeShort(job.updated_at)}</div>
      </div>
      <div class="job-actions">
        ${moveButtons}
        ${canResume ? `<button type="button" class="btn btn-sm" data-action="resume-job" data-job-id="${job.id}">Resume</button>` : ''}
        ${canPause ? `<button type="button" class="btn btn-sm" data-action="pause-job" data-job-id="${job.id}">Pause</button>` : ''}
        ${canRetry ? `<button type="button" class="btn btn-sm" data-action="retry-job" data-job-id="${job.id}">${ICONS.refresh} ${job.status === 'cancelled' ? 'Resume cancelled' : `Retry failed${job.failed ? ` (${job.failed})` : ''}`}</button>` : ''}
        ${canCancel ? `<button type="button" class="btn btn-sm btn-danger" data-action="cancel-job" data-job-id="${job.id}">Cancel</button>` : ''}
        ${job.cancel_requested && isPendingJob(job) ? '<span class="badge badge-warning">Cancelling…</span>' : ''}
        ${job.status === 'running' && job.pause_requested && !job.cancel_requested ? '<span class="badge badge-warning">Pausing…</span>' : ''}
      </div>
    </div>
    <div class="progress"><div class="progress-bar ${barClass}" style="width:${progress.percent}%"></div></div>
    <div class="job-message ${job.error ? 'error' : ''}">
      ${job.error
        ? esc(job.error)
        : esc(job.message || `${progress.finished} of ${progress.total || job.total} work${(progress.total || job.total) === 1 ? '' : 's'} finished${progress.failed ? ` · ${progress.failed} failed` : ''}`)}
    </div>
    ${itemsHtml}
  </article>`;
}

function queueRenderSignature() {
  const jobs = state.jobs || [];
  const jobSig = jobs.map((j) => [
    j.id, j.source || 'ao3', j.kind, j.status, j.total, j.completed, j.failed,
    j.message || '', j.error || '', j.cancel_requested ? 1 : 0,
    j.pause_requested ? 1 : 0, j.sort_order || 0, j.updated_at,
  ].join(':')).join('|');
  const expandedIds = Object.keys(state.queueOpen).filter((id) => state.queueOpen[id]).sort();
  const detailSig = expandedIds.map((id) => {
    const detail = state.jobDetails[String(id)];
    if (!detail) return `${id}:none`;
    const items = detail.items || [];
    const counts = { queued: 0, running: 0, done: 0, failed: 0, skipped: 0, cancelled: 0 };
    for (const item of items) {
      if (Object.prototype.hasOwnProperty.call(counts, item.status)) counts[item.status] += 1;
    }
    const itemSources = [...new Set(items.map((item) => `${item.source || 'ao3'}:${item.work_id}`))].join(',');
    const itemProgress = items.map((item) => item.message || '').join('~');
    return `${id}:${items.length}:${counts.queued}:${counts.running}:${counts.done}:${counts.failed}:${counts.skipped}:${counts.cancelled}:${itemSources}:${itemProgress}`;
  }).join('|');
  return `${jobSig}||${detailSig}`;
}

function renderQueueList() {
  const container = document.getElementById('queue-jobs');
  if (!container) return;
  state.queueRenderKey = queueRenderSignature();
  const jobs = state.jobs || [];
  if (!jobs.length) {
    container.innerHTML = `<div class="empty-state">
      <div class="empty-icon">${ICONS.queue}</div>
      <div class="empty-title">No jobs yet</div>
      <div class="empty-text">Downloads you start from Search or the Library will appear here with live progress and per-work status.</div>
      <a class="btn btn-primary" href="#/search">Search works</a>
    </div>`;
    return;
  }
  const itemScroll = new Map([...container.querySelectorAll('details[data-job-details]')].map((details) => (
    [details.dataset.jobDetails, details.querySelector('.job-items').scrollTop]
  )));
  container.innerHTML = `<div class="queue-list">${jobs.map(queueJobHtml).join('')}</div>`;
  container.querySelectorAll('details[data-job-details]').forEach((details) => {
    details.querySelector('.job-items').scrollTop = itemScroll.get(details.dataset.jobDetails) || 0;
  });
  container.querySelectorAll('details[data-job-details]').forEach((details) => {
    details.addEventListener('toggle', async () => {
      const jobId = Number(details.dataset.jobDetails);
      const wasOpen = Boolean(state.queueOpen[jobId]);
      if (details.open === wasOpen) return;
      state.queueOpen[jobId] = details.open;
      if (!details.open) return;
      const job = (state.jobs || []).find((entry) => entry.id === jobId);
      if (job && jobDetailsStale(job)) {
        const detail = await fetchJobDetails(jobId, true);
        if (detail && state.view === 'queue') renderQueueList();
      }
    });
  });
  container.querySelectorAll('[data-action="cancel-job"]').forEach((btn) => {
    btn.addEventListener('click', async () => {
      btn.disabled = true;
      try {
        await api(`/api/jobs/${btn.dataset.jobId}/cancel`, { method: 'POST' });
        toast('Job cancellation requested.', 'success');
        await refreshJobs(false);
      } catch (err) {
        toast(err.message, 'error');
        btn.disabled = false;
      }
    });
  });
  container.querySelectorAll('[data-action="retry-job"]').forEach((btn) => {
    btn.addEventListener('click', async () => {
      btn.disabled = true;
      try {
        await api(`/api/jobs/${btn.dataset.jobId}/retry`, { method: 'POST' });
        toast('Unfinished works queued again.', 'success');
        await refreshJobs(false);
      } catch (err) {
        toast(err.message, 'error');
        btn.disabled = false;
      }
    });
  });
  container.querySelectorAll('[data-action="pause-job"], [data-action="resume-job"]').forEach((btn) => {
    btn.addEventListener('click', async () => {
      btn.disabled = true;
      const action = btn.dataset.action === 'pause-job' ? 'pause' : 'resume';
      try {
        await api(`/api/jobs/${btn.dataset.jobId}/${action}`, { method: 'POST' });
        toast(action === 'pause' ? 'Job pause requested.' : 'Job resumed.', 'success');
        await refreshJobs(false);
      } catch (err) {
        toast(err.message, 'error');
        btn.disabled = false;
      }
    });
  });
  container.querySelectorAll('[data-action="move-job"]').forEach((btn) => {
    btn.addEventListener('click', async () => {
      btn.disabled = true;
      try {
        await api(`/api/jobs/${btn.dataset.jobId}/move`, {
          method: 'POST',
          body: { direction: btn.dataset.direction },
        });
        await refreshJobs(false);
      } catch (err) {
        toast(err.message, 'error');
        btn.disabled = false;
      }
    });
  });
}

function jobSummaryMessage(job) {
  const label = JOB_KIND_LABELS[job.kind] || 'Job';
  if (job.kind === 'bulk') {
    if (job.status === 'completed') return job.message || 'Search result IDs collected; download jobs queued.';
    if (job.status === 'cancelled') return job.message || 'Bulk ID collection was cancelled.';
  }
  const failed = job.failed || 0;
  if (job.status === 'completed') {
    return failed
      ? `${label} finished with ${failed} failed item${failed === 1 ? '' : 's'}.`
      : `${label} finished.`;
  }
  if (job.status === 'partial') return `${label} finished with ${failed} failed item${failed === 1 ? '' : 's'}.`;
  if (job.status === 'failed') return `${label} failed${job.error ? `: ${job.error}` : '.'}`;
  if (job.status === 'cancelled') return `${label} was cancelled.`;
  return `${label} finished.`;
}

let jobsPollTimer = null;

function clearJobsPoll() {
  if (jobsPollTimer) {
    window.clearTimeout(jobsPollTimer);
    jobsPollTimer = null;
  }
}

function scheduleJobsPoll() {
  clearJobsPoll();
  if (document.hidden) return;
  const pending = (state.jobs || []).some(isPendingJob);
  jobsPollTimer = window.setTimeout(async () => {
    jobsPollTimer = null;
    await refreshJobs(true);
    if (!jobsPollTimer) scheduleJobsPoll();
  }, pending ? 4000 : 15000);
}

async function refreshJobs(notify = true) {
  if (document.hidden && notify) return;
  let data;
  try {
    const pageSize = 200;
    const allJobs = [];
    let offset = 0;
    let total = null;
    let paused = false;
    for (let page = 0; page < 100; page += 1) {
      const response = await api('/api/jobs', { params: { limit: pageSize, offset } });
      paused = Boolean(response.paused);
      const pageJobs = response.jobs || [];
      allJobs.push(...pageJobs);
      const responseTotal = Number(response.total);
      if (!Number.isFinite(responseTotal)) break;
      total = responseTotal;
      offset += pageJobs.length;
      if (!pageJobs.length || allJobs.length >= total) break;
    }
    data = { jobs: allJobs, paused, total };
  } catch (err) {
    return;
  }
  const jobs = data.jobs || [];
  state.queuePaused = Boolean(data.paused);
  const oldStatuses = state.jobStatuses || {};
  const oldCompleted = state.jobCompleted;
  let libraryNeedsRefresh = false;
  for (const job of jobs) {
    const old = oldStatuses[job.id];
    const changedLibrary = Boolean(oldCompleted) && job.kind !== 'bulk'
      && (job.completed || 0) !== (oldCompleted[job.id] || 0);
    // Re-rendering for every finished work would be distracting: the visible
    // library updates once the job is over, the cached one on its next visit.
    if (changedLibrary) state.library.dirty = true;
    const wasActive = old === 'queued' || old === 'running' || old === 'paused';
    const nowFinished = ['completed', 'partial', 'failed', 'cancelled'].includes(job.status);
    if (notify && wasActive && nowFinished) {
      const type = job.status === 'completed'
        ? (job.failed ? 'warning' : 'success')
        : job.status === 'partial' ? 'warning' : job.status === 'failed' ? 'error' : 'info';
      const isBulkCollector = job.kind === 'bulk';
      const action = isBulkCollector
        ? { label: 'View queue', run: () => navigate('queue') }
        : { label: 'Open library', run: () => navigate('library') };
      toast(jobSummaryMessage(job), type, action ? { action } : {});
    }
    if (nowFinished && old !== job.status && state.library.dirty) libraryNeedsRefresh = true;
  }
  state.jobStatuses = Object.fromEntries(jobs.map((job) => [job.id, job.status]));
  state.jobCompleted = Object.fromEntries(jobs.map((job) => [job.id, job.completed || 0]));
  const currentIds = new Set(jobs.map((job) => String(job.id)));
  for (const key of Object.keys(state.jobDetails)) {
    if (!currentIds.has(key)) delete state.jobDetails[key];
  }
  state.jobs = jobs;
  updateChrome();
  if (state.view === 'queue') {
    updateQueueToolbar();
    await Promise.all(jobs.map(async (job) => {
      if (state.queueOpen[job.id] && jobDetailsStale(job)) await fetchJobDetails(job.id, true);
    }));
    if (state.view === 'queue' && queueRenderSignature() !== state.queueRenderKey) {
      renderQueueList();
    }
  }
  if (libraryNeedsRefresh && state.view === 'library') refreshLibraryCurrent({ silent: true });
  scheduleJobsPoll();
}

/* ------------------------------------------------------------------------- *
 *  Settings view
 * ------------------------------------------------------------------------- */

function accountBannerHtml() {
  const auth = state.auth;
  if (auth.authenticated) {
    return `<div class="account-banner logged-in">
      <span class="status-dot"></span>
      <div><strong>Logged in as ${esc(auth.username || 'AO3 user')}</strong><div class="hint">Restricted works and logged-in downloads are available.</div></div>
    </div>`;
  }
  return `<div class="account-banner">
    <span class="status-dot"></span>
    <div><strong>Not logged in</strong><div class="hint">Public works can be searched and downloaded. Log in to access restricted works.</div></div>
  </div>`;
}

function settingsPresetsHtml() {
  if (!state.presets.length) {
    return '<p class="hint" style="margin-top:10px">No saved presets yet. Save filters from the Search or Library filter panel.</p>';
  }
  return `<div class="preset-list">${state.presets.map((preset) => `
    <div class="preset-item">
      <span>${esc(preset.name)} ${sourceBadge(preset.source || 'ao3')}</span>
      <span class="work-actions">
        <button type="button" class="btn btn-sm" data-settings-use-preset="${preset.id}">Use in Search</button>
        <button type="button" class="btn btn-sm btn-danger" data-settings-delete-preset="${preset.id}" aria-label="Delete preset ${esc(preset.name)}">${ICONS.trash}</button>
      </span>
    </div>`).join('')}</div>`;
}

function renderSettingsView(root) {
  const meta = state.meta;
  root.innerHTML = `
    <div class="view-inner">
      <div class="page-header">
        <div>
          <h1 class="page-title">Settings</h1>
          <p class="page-subtitle">Per-source download settings, AO3 account, local storage, and app information.</p>
        </div>
      </div>
      <div class="settings-grid">
        <div class="cards-stack settings-stack">
          <section class="card settings-card" id="settings-account-card"></section>
          <section class="card settings-card" id="settings-sources-card"></section>
          <section class="card settings-card" id="settings-runtime-card"></section>
          <section class="card settings-card">
            <h2>Saved filter presets</h2>
            <p class="hint">Presets are scoped to their source and can be reused in Search or the local library filters.</p>
            <div id="settings-presets">${settingsPresetsHtml()}</div>
          </section>
        </div>
        <div class="settings-stack">
          <section class="card settings-card">
            <h2>App information</h2>
            <dl class="info-list">
              <div class="info-row"><dt>Version</dt><dd>${esc(meta.version)}</dd></div>
              <div class="info-row"><dt>Listen address</dt><dd class="mono">${esc(meta.host)}:${esc(meta.port)}</dd></div>
              <div class="info-row"><dt>Data directory</dt><dd class="mono">${esc(meta.data_dir)}</dd></div>
              <div class="info-row"><dt>Downloads folder</dt><dd class="mono">${esc(meta.downloads_dir)}</dd></div>
            </dl>
            <p class="hint" style="margin-top:12px">Listen address, port, data directory, source base URLs, and <span class="mono">FFN_ENABLED</span>/<span class="mono">WATTPAD_ENABLED</span> come from environment variables and need a restart to change. Per-source spacing, workers, concurrency, retries, bulk limits, and timeout are editable in the download settings card and apply immediately.</p>
          </section>
          <section class="card settings-card">
            <h2>Respectful use</h2>
            <p class="hint">Each source has its own request limiter and background workers; requests are spaced out and downloads run in the background to avoid hammering the sites. Please download responsibly, respect authors' wishes, and follow each site's Terms of Service and robots.txt. The app never bypasses logins, CAPTCHAs, or anti-bot challenges.</p>
          </section>
        </div>
      </div>
    </div>`;

  renderSettingsAccount();
  renderSettingsSources();
  renderSettingsRuntime();
  root.querySelector('#settings-presets').addEventListener('click', async (event) => {
    const useBtn = event.target.closest('[data-settings-use-preset]');
    if (useBtn) {
      const preset = state.presets.find((p) => String(p.id) === String(useBtn.dataset.settingsUsePreset));
      if (!preset) return;
      const presetSource = String(preset.source || 'ao3').toLowerCase();
      const info = sourceInfo(presetSource);
      if (!info || info.enabled === false) {
        toast(`${sourceLabel(presetSource)} is not enabled on this server.`, 'error');
        return;
      }
      state.search.source = presetSource;
      try { localStorage.setItem('ao3-search-source', presetSource); } catch (err) { /* ignore */ }
      state.search.filters = normalizeSearchFilters(presetSource, { ...preset.filters, page: 1 });
      state.search.page = 1;
      state.search.panel = null;
      state.search.ensurePanel = null;
      state.search.pendingRun = true;
      navigate('search');
      return;
    }
    const delBtn = event.target.closest('[data-settings-delete-preset]');
    if (delBtn) {
      const preset = state.presets.find((p) => String(p.id) === String(delBtn.dataset.settingsDeletePreset));
      if (!preset) return;
      const ok = await confirmDialog({
        title: 'Delete preset?',
        message: `Delete the saved preset "${preset.name}"?`,
        confirmLabel: 'Delete preset',
        danger: true,
      });
      if (!ok) return;
      try {
        await api(`/api/presets/${preset.id}`, { method: 'DELETE' });
        state.presets = state.presets.filter((p) => p.id !== preset.id);
        const wrap = document.getElementById('settings-presets');
        if (wrap) {
          wrap.innerHTML = settingsPresetsHtml();
        }
        toast('Preset deleted.', 'success');
      } catch (err) {
        toast(err.message, 'error');
      }
    }
  });
}


function renderSettingsSources() {
  const card = document.getElementById('settings-sources-card');
  if (!card) return;
  const sources = sourceList();
  const rows = sources.map((entry) => {
    const caps = entry.capabilities || {};
    const features = [
      caps.search ? 'search' : null,
      caps.bulk ? 'bulk' : null,
      caps.autocomplete ? 'autocomplete' : null,
      caps.auth ? 'account login' : null,
      caps.chapter_progress ? 'chapter-by-chapter fetch' : null,
    ].filter(Boolean).join(', ');
    return `
      <div class="info-row">
        <dt>${sourceBadge(entry.id)} ${esc(entry.name || sourceLabel(entry.id))}</dt>
        <dd>
          <span class="badge ${entry.enabled ? 'badge-success' : 'badge-neutral'}">${entry.enabled ? 'enabled' : 'disabled'}</span>
          <span class="hint">${esc((entry.formats || []).map((fmt) => fmt.toUpperCase()).join(', '))}${features ? ` · ${esc(features)}` : ''}</span>
        </dd>
      </div>`;
  }).join('');
  const ffn = sourceInfo('ffn');
  const wattpad = sourceInfo('wattpad');
  card.innerHTML = `
    <h2>Sources</h2>
    <p class="hint">Each enabled source has its own HTTP session, request limiter, and worker pool, so jobs from different sites can run concurrently.</p>
    <dl class="info-list" style="margin-top:10px">${rows}</dl>
    ${ffn && !ffn.enabled ? '<p class="hint" style="margin-top:10px">FanFiction.Net support is disabled. Set <span class="mono">FFN_ENABLED=true</span> and restart the server to enable it.</p>' : ''}
    ${wattpad && !wattpad.enabled ? '<p class="hint" style="margin-top:10px">Wattpad support is disabled. Set <span class="mono">WATTPAD_ENABLED=true</span> and restart the server to enable it.</p>' : ''}
    <p class="hint" style="margin-top:10px">FanFiction.Net and Wattpad have no official combined download in this app: public stories are fetched one chapter request at a time with polite spacing, and Wattpad stories include their cover and inline images. The app does not bypass logins, age gates, CAPTCHAs, or Cloudflare challenges; blocked requests fail with a clear error.</p>`;
}

function renderSettingsRuntime() {
  const card = document.getElementById('settings-runtime-card');
  if (!card) return;
  const meta = state.meta;
  const numField = (field, label, min, max, step = 1) => `
    <div class="field">
      <label for="setting-${field}">${esc(label)}</label>
      <input class="input" id="setting-${field}" data-setting="${field}" type="number"
        min="${min}" max="${max}" step="${step}" value="${esc(meta[field] ?? '')}" />
    </div>`;
  const ffnInfo = sourceInfo('ffn');
  const ffnFields = `
      <div class="filter-section-title" style="margin-top:16px">FanFiction.Net${ffnInfo && !ffnInfo.enabled ? ' (disabled via FFN_ENABLED)' : ''}</div>
      <div class="form-grid">
        ${numField('ffn_job_workers', 'Parallel FFN background jobs', 1, 32)}
        ${numField('ffn_concurrency', 'Parallel FFN works per job', 1, 32)}
        ${numField('ffn_min_interval', 'FFN request spacing (seconds, min 1)', 1, 300, 0.5)}
        ${numField('ffn_timeout', 'FFN request timeout (seconds)', 1, 600, 1)}
        ${numField('ffn_retries', 'FFN retries on rate limit / errors', 0, 10)}
      </div>
      <div class="form-row" style="margin-top:8px;align-items:center">
        <span class="hint">FFN spacing presets:</span>
        <button type="button" class="btn btn-sm" data-ffn-spacing-preset="5">5s recommended</button>
        <button type="button" class="btn btn-sm" data-ffn-spacing-preset="2">2s balanced</button>
        <button type="button" class="btn btn-sm" data-ffn-spacing-preset="1">1s fast</button>
      </div>
      <p class="hint" style="margin-top:4px">FanFiction.Net stories download chapter by chapter, so keeping polite spacing is especially important. The minimum is 1s; 5s is recommended.</p>`;
  const wattpadInfo = sourceInfo('wattpad');
  const wattpadFields = `
      <div class="filter-section-title" style="margin-top:16px">Wattpad${wattpadInfo && !wattpadInfo.enabled ? ' (disabled via WATTPAD_ENABLED)' : ''}</div>
      <div class="form-grid">
        ${numField('wattpad_job_workers', 'Parallel Wattpad background jobs', 1, 32)}
        ${numField('wattpad_concurrency', 'Parallel Wattpad works per job', 1, 32)}
        ${numField('wattpad_min_interval', 'Wattpad request spacing (seconds, min 1)', 1, 300, 0.5)}
        ${numField('wattpad_timeout', 'Wattpad request timeout (seconds)', 1, 600, 1)}
        ${numField('wattpad_retries', 'Wattpad retries on rate limit / errors', 0, 10)}
      </div>
      <div class="form-row" style="margin-top:8px;align-items:center">
        <span class="hint">Wattpad spacing presets:</span>
        <button type="button" class="btn btn-sm" data-wattpad-spacing-preset="5">5s recommended</button>
        <button type="button" class="btn btn-sm" data-wattpad-spacing-preset="2">2s balanced</button>
        <button type="button" class="btn btn-sm" data-wattpad-spacing-preset="1">1s fast</button>
      </div>
      <p class="hint" style="margin-top:4px">Wattpad stories download chapter by chapter, so keeping polite spacing is especially important. The minimum is 1s; 5s is recommended.</p>`;
  card.innerHTML = `
    <h2>Download &amp; source settings</h2>
    <p class="hint">Saved locally and applied immediately to new requests and jobs. Listener address, port, data directory, and enabled sources are environment-only and need a restart.</p>
    <form id="runtime-settings-form" autocomplete="off" style="margin-top:12px">
      <div class="filter-section-title">AO3</div>
      <div class="form-grid">
        ${numField('job_workers', 'Parallel AO3 background jobs', 1, 32)}
        ${numField('concurrency', 'Parallel AO3 works per job', 1, 32)}
        ${numField('min_interval', 'AO3 request spacing (seconds, min 1)', 1, 300, 0.5)}
        ${numField('timeout', 'Request timeout (seconds)', 1, 600, 1)}
        ${numField('retries', 'Retries on rate limit / errors', 0, 10)}
        ${numField('bulk_limit', 'Bulk default results', 1, 100000)}
        ${numField('bulk_max', 'Max works per download job', 1, 100000)}
        ${numField('bulk_collect_max', 'Max results per bulk collect', 1, 1000000)}
      </div>
      <div class="form-row" style="margin-top:8px;align-items:center">
        <span class="hint">AO3 spacing presets:</span>
        <button type="button" class="btn btn-sm" data-spacing-preset="5">5s recommended</button>
        <button type="button" class="btn btn-sm" data-spacing-preset="2">2s balanced</button>
        <button type="button" class="btn btn-sm" data-spacing-preset="1">1s fast</button>
      </div>
      <p class="hint" style="margin-top:4px">Lower spacing speeds up ID collection and downloads proportionally, but also increases the request rate to AO3. Keep 5s unless you have a reason to change it; use 2s/1s only if AO3 is not rate-limiting you. The minimum is 1s.</p>
      ${ffnFields}
      ${wattpadFields}
      <div class="field" style="margin-top:10px">
        <label for="setting-user_agent">User-Agent (shared by all sources)</label>
        <input class="input" id="setting-user_agent" data-setting="user_agent" type="text" maxlength="500" value="${esc(meta.user_agent || '')}" />
      </div>
      <p class="hint" style="margin-top:8px">AO3 effective parallel work slots: <strong data-runtime-slots>${esc(meta.job_workers * meta.concurrency)}</strong> (parallel jobs × works per job); each source has its own independent request-spacing limiter (minimum 1s; 5s recommended).</p>
      <div class="modal-note error hidden" data-runtime-error style="margin-top:10px"></div>
      <div class="form-row" style="margin-top:12px">
        <button type="submit" class="btn btn-primary">Save settings</button>
        <button type="button" class="btn" data-runtime-reset>Reset to env defaults</button>
      </div>
    </form>`;

  const form = card.querySelector('#runtime-settings-form');
  const errorBox = card.querySelector('[data-runtime-error]');
  const slotsEl = card.querySelector('[data-runtime-slots]');
  card.querySelectorAll('[data-spacing-preset]').forEach((btn) => {
    btn.addEventListener('click', () => {
      const input = form.querySelector('[data-setting="min_interval"]');
      if (input) {
        input.value = btn.dataset.spacingPreset || '5';
        input.focus();
      }
    });
  });
  card.querySelectorAll('[data-ffn-spacing-preset]').forEach((btn) => {
    btn.addEventListener('click', () => {
      const input = form.querySelector('[data-setting="ffn_min_interval"]');
      if (input) {
        input.value = btn.dataset.ffnSpacingPreset || '5';
        input.focus();
      }
    });
  });
  card.querySelectorAll('[data-wattpad-spacing-preset]').forEach((btn) => {
    btn.addEventListener('click', () => {
      const input = form.querySelector('[data-setting="wattpad_min_interval"]');
      if (input) {
        input.value = btn.dataset.wattpadSpacingPreset || '5';
        input.focus();
      }
    });
  });
  const updateSlots = () => {
    const jobs = Number(form.querySelector('[data-setting="job_workers"]')?.value) || 1;
    const works = Number(form.querySelector('[data-setting="concurrency"]')?.value) || 1;
    if (slotsEl) slotsEl.textContent = String(Math.max(1, Math.floor(jobs)) * Math.max(1, Math.floor(works)));
  };
  form.querySelector('[data-setting="job_workers"]')?.addEventListener('input', updateSlots);
  form.querySelector('[data-setting="concurrency"]')?.addEventListener('input', updateSlots);

  form.addEventListener('submit', async (event) => {
    event.preventDefault();
    const payload = {};
    form.querySelectorAll('[data-setting]').forEach((input) => {
      const field = input.dataset.setting;
      payload[field] = field === 'user_agent' ? input.value.trim() : Number(input.value);
    });
    const submitBtn = form.querySelector('button[type="submit"]');
    submitBtn.disabled = true;
    errorBox.classList.add('hidden');
    try {
      const updated = await api('/api/settings', { method: 'PUT', body: payload });
      state.meta = updated;
      updateChrome();
      toast('Settings saved and applied.', 'success');
      renderCurrentView();
    } catch (err) {
      errorBox.textContent = err.message;
      errorBox.classList.remove('hidden');
      submitBtn.disabled = false;
    }
  });

  card.querySelector('[data-runtime-reset]').addEventListener('click', async () => {
    const ok = await confirmDialog({
      title: 'Reset download settings?',
      message: 'Reset the download, worker, bulk, timeout, and User-Agent settings of every source to the values from the environment (and built-in defaults)?',
      confirmLabel: 'Reset settings',
      danger: true,
    });
    if (!ok) return;
    try {
      const updated = await api('/api/settings/reset', { method: 'POST' });
      state.meta = updated;
      updateChrome();
      toast('Settings reset to environment defaults.', 'success');
      renderCurrentView();
    } catch (err) {
      toast(err.message, 'error');
    }
  });
}

function renderSettingsAccount() {
  const card = document.getElementById('settings-account-card');
  if (!card) return;
  card.innerHTML = `
    <h2>AO3 account</h2>
    <p class="hint">Log in to search and download restricted works. Your password is sent only to AO3 and is never stored by this app.</p>
    ${accountBannerHtml()}
    <form id="login-form" autocomplete="on">
      <div class="form-grid">
        <div class="field">
          <label for="login-username">Username or email</label>
          <input class="input" id="login-username" name="username" type="text" autocomplete="username" required />
        </div>
        <div class="field">
          <label for="login-password">Password</label>
          <input class="input" id="login-password" name="password" type="password" autocomplete="current-password" required />
        </div>
      </div>
      <div class="modal-note error hidden" data-login-error style="margin-top:10px"></div>
      <div class="form-row" style="margin-top:12px">
        <button type="submit" class="btn btn-primary">Log in to AO3</button>
        <button type="button" class="btn" data-auth-verify ${state.auth.cookie_count ? '' : 'disabled'}>Verify session</button>
        ${state.auth.authenticated ? '<button type="button" class="btn btn-danger" data-auth-logout>Log out</button>' : ''}
      </div>
    </form>
    <hr class="divider" />
    <details>
      <summary class="field-label" style="cursor:pointer">Use a session cookie instead</summary>
      <p class="hint" style="margin:8px 0">In AO3 while logged in, open your browser's DevTools → Network → any AO3 request → copy the <span class="mono">Cookie</span> request header, then paste it here. The session cookie is stored locally in <span class="mono">library.db</span>.</p>
      <form id="cookie-form">
        <div class="field">
          <label for="cookie-input">Cookie header value</label>
          <textarea class="textarea" id="cookie-input" placeholder="_otwarchive_session=...; other_cookie=..." required></textarea>
        </div>
        <div class="modal-note error hidden" data-cookie-error style="margin-top:10px"></div>
        <div class="form-row" style="margin-top:10px">
          <button type="submit" class="btn btn-secondary">Import cookie</button>
          <span class="hint">Logging out clears the stored session.</span>
        </div>
      </form>
    </details>`;

  const loginForm = card.querySelector('#login-form');
  const loginError = card.querySelector('[data-login-error]');
  loginForm.addEventListener('submit', async (event) => {
    event.preventDefault();
    const username = card.querySelector('#login-username').value.trim();
    const password = card.querySelector('#login-password').value;
    if (!username || !password) {
      loginError.textContent = 'Enter your AO3 username/email and password.';
      loginError.classList.remove('hidden');
      return;
    }
    const submitBtn = loginForm.querySelector('button[type=submit]');
    submitBtn.disabled = true;
    loginError.classList.add('hidden');
    try {
      const data = await api('/api/auth/login', { method: 'POST', body: { username, password } });
      state.auth = { authenticated: data.authenticated, username: data.username, cookie_count: 1 };
      updateChrome();
      toast(`Logged in to AO3 as ${data.username}.`, 'success');
      renderSettingsAccount();
    } catch (err) {
      loginError.textContent = err.message;
      loginError.classList.remove('hidden');
      submitBtn.disabled = false;
    }
  });
  card.querySelector('[data-auth-verify]').addEventListener('click', async (event) => {
    const btn = event.currentTarget;
    btn.disabled = true;
    try {
      const data = await api('/api/auth/verify', { method: 'POST' });
      state.auth = data;
      updateChrome();
      if (data.authenticated) toast(`Session is active as ${data.username}.`, 'success');
      else toast('Session is not logged in.', 'warning');
      renderSettingsAccount();
    } catch (err) {
      toast(err.message, 'error');
      btn.disabled = false;
    }
  });
  const logoutBtn = card.querySelector('[data-auth-logout]');
  if (logoutBtn) {
    logoutBtn.addEventListener('click', async () => {
      try {
        const data = await api('/api/auth/logout', { method: 'POST' });
        state.auth = data;
        updateChrome();
        toast('Logged out of AO3.', 'success');
        renderSettingsAccount();
      } catch (err) {
        toast(err.message, 'error');
      }
    });
  }
  const cookieForm = card.querySelector('#cookie-form');
  const cookieError = card.querySelector('[data-cookie-error]');
  cookieForm.addEventListener('submit', async (event) => {
    event.preventDefault();
    const cookie = card.querySelector('#cookie-input').value.trim();
    if (!cookie) {
      cookieError.textContent = 'Paste the Cookie header value first.';
      cookieError.classList.remove('hidden');
      return;
    }
    const submitBtn = cookieForm.querySelector('button[type=submit]');
    submitBtn.disabled = true;
    cookieError.classList.add('hidden');
    try {
      const data = await api('/api/auth/cookie', { method: 'POST', body: { cookie } });
      state.auth = { authenticated: data.authenticated, username: data.username, cookie_count: 1 };
      updateChrome();
      toast(`Imported AO3 session for ${data.username}.`, 'success');
      renderSettingsAccount();
    } catch (err) {
      cookieError.textContent = err.message;
      cookieError.classList.remove('hidden');
      submitBtn.disabled = false;
    }
  });
}

/* ------------------------------------------------------------------------- *
 *  Bootstrap
 * ------------------------------------------------------------------------- */

function bindStaticEvents() {
  document.querySelectorAll('.nav-item[data-view]').forEach((el) => {
    el.addEventListener('click', () => navigate(el.dataset.view));
  });
  document.querySelectorAll('.theme-toggle').forEach((btn) => {
    btn.addEventListener('click', toggleTheme);
  });
  const backdrop = document.getElementById('drawer-backdrop');
  if (backdrop) backdrop.addEventListener('click', closeDrawer);
  document.addEventListener('keydown', (event) => {
    if (event.key === 'Escape') {
      if (modalState) {
        closeModal();
      } else if (document.body.classList.contains('drawer-open')) {
        closeDrawer();
      }
      return;
    }
    if (event.ctrlKey || event.metaKey || event.altKey || modalState) return;
    if (event.target instanceof Element && event.target.closest('input, textarea, select, [contenteditable]')) return;
    if (event.key === '/') {
      const field = document.getElementById(state.view === 'library' ? 'library-quick-search' : 'search-url-input');
      if (!field) return;
      event.preventDefault();
      field.focus();
    } else if (state.view === 'read' && state.reader.data && !event.shiftKey
      && (event.key === 'ArrowLeft' || event.key === 'ArrowRight')) {
      const next = state.reader.chapterIndex + (event.key === 'ArrowLeft' ? -1 : 1);
      if (next >= 0 && next < state.reader.data.chapters.length) goToReaderChapter(next);
    }
  });
  document.addEventListener('click', (event) => {
    document.querySelectorAll('details.menu[open]').forEach((menu) => {
      if (!event.target.closest('summary') || !menu.contains(event.target)) menu.open = false;
    });
  });
  const backToTop = document.getElementById('back-to-top');
  backToTop.addEventListener('click', () => window.scrollTo({ top: 0, behavior: 'auto' }));
  window.addEventListener('scroll', () => {
    backToTop.hidden = window.scrollY < 1200;
  }, { passive: true });
  window.addEventListener('hashchange', handleRoute);
  if (typeof window.matchMedia === 'function') {
    const filterMql = window.matchMedia('(max-width: 920px)');
    const onFilterLayoutChange = (event) => {
      if (!event.matches) ensureFilterPanelForLayout();
    };
    if (filterMql.addEventListener) filterMql.addEventListener('change', onFilterLayoutChange);
    else if (filterMql.addListener) filterMql.addListener(onFilterLayoutChange);
  }
  window.addEventListener('scroll', () => {
    if (state.view !== 'read' || !state.reader.data) return;
    if (!state.reader.scrollRaf) {
      state.reader.scrollRaf = requestAnimationFrame(() => {
        state.reader.scrollRaf = 0;
        if (state.view === 'read' && state.reader.data) updateReaderProgressBar();
      });
    }
    if (state.reader.restoring || state.reader.saveTimer) return;
    state.reader.saveTimer = window.setTimeout(() => {
      state.reader.saveTimer = null;
      if (state.view === 'read' && state.reader.data) persistReaderProgress();
    }, 700);
  }, { passive: true });
  window.addEventListener('resize', () => {
    if (state.view !== 'read' || !state.reader.data) return;
    if (state.reader.resizeRaf) return;
    state.reader.resizeRaf = requestAnimationFrame(() => {
      state.reader.resizeRaf = 0;
      if (state.view !== 'read' || !state.reader.data) return;
      measureReaderLayout();
      updateReaderProgressBar();
    });
  }, { passive: true });
  window.addEventListener('pagehide', () => {
    if (state.view === 'read' && state.reader.data) persistReaderProgress({ keepalive: true });
  });
  document.addEventListener('visibilitychange', () => {
    if (document.hidden && state.view === 'read' && state.reader.data) {
      persistReaderProgress({ keepalive: true });
    }
  });
}

async function init() {
  syncThemeColor();
  bindStaticEvents();
  try {
    const [meta, auth, presets] = await Promise.all([
      api('/api/meta'),
      api('/api/auth/status'),
      api('/api/presets'),
    ]);
    state.meta = meta;
    state.auth = auth;
    state.presets = (presets && presets.presets) || [];
    try {
      const storedSource = localStorage.getItem('ao3-search-source');
      const info = storedSource ? sourceInfo(storedSource) : null;
      if (info && info.enabled !== false) state.search.source = storedSource;
    } catch (err) { /* ignore */ }
  } catch (err) {
    const root = document.getElementById('view');
    if (root) {
      root.innerHTML = `<div class="view-inner"><div class="empty-state">
        <div class="empty-icon">${ICONS.alert}</div>
        <div class="empty-title">Could not start AO3Downloader</div>
        <div class="empty-text">${esc(err.message)}</div>
        <button type="button" class="btn btn-primary" onclick="window.location.reload()">Reload</button>
      </div></div>`;
    }
    return;
  }
  state.reader.fontSize = loadStoredReaderFontSize();
  if ('scrollRestoration' in window.history) window.history.scrollRestoration = 'manual';
  handleRoute();
  updateChrome();
  refreshJobs(false);
  scheduleJobsPoll();
  document.addEventListener('visibilitychange', () => {
    if (document.hidden) {
      clearJobsPoll();
    } else {
      refreshJobs(true);
      scheduleJobsPoll();
    }
  });
}

document.addEventListener('DOMContentLoaded', init);
