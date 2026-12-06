/**
 * Trang Quản trị: Tổng quan (số liệu mọi tài khoản), Chi tiết một tài khoản, Nhật ký thao tác,
 * cộng/trừ ngày dùng, nhắn khách và thao tác hàng loạt.
 * Máy chủ tính số liệu (GET /api/admin/overview, /api/admin/users/:id/detail); trang này chỉ hiển thị.
 */
import { buildXlsx, downloadBytes } from './xlsx-writer.js';

const DAY_MS = 24 * 60 * 60 * 1000;
const IDLE_DAYS = 7;

let ctx = null;
let overview = null;
let filter = 'all';
let search = '';
let sort = { key: 'orders', dir: -1 };
const selected = new Set();
let detailUserId = null;
let currentTab = 'overview';
let auditKind = '';
let auditEntries = [];
let daysTarget = null; // { ids: [...], user? }
let daysSign = 1;
let notifyTargets = [];

const $ = (s, el = document) => el.querySelector(s);
const $$ = (s, el = document) => [...el.querySelectorAll(s)];
const esc = (s) => ctx.esc(s);

/* ---------- Định dạng ---------- */
const fmtN = (n) => Math.round(Number(n) || 0).toLocaleString('vi-VN');
function fmtMoney(n) {
  const v = Number(n) || 0;
  const a = Math.abs(v);
  const short = (x) => (x >= 100 ? Math.round(x) : Math.round(x * 10) / 10).toLocaleString('vi-VN');
  if (a >= 1e9) return `${short(v / 1e9)} tỷ`;
  if (a >= 1e6) return `${short(v / 1e6)}tr`;
  if (a >= 1e3) return `${Math.round(v / 1e3).toLocaleString('vi-VN')}k`;
  return `${fmtN(v)}đ`;
}
const fmtDate = (ts) => (ts ? new Date(ts).toLocaleDateString('vi-VN') : '—');
const pad = (n) => String(n).padStart(2, '0');
const hm = (ts) => {
  const d = new Date(ts);
  return `${pad(d.getHours())}:${pad(d.getMinutes())}`;
};
function whenText(ts, now = Date.now()) {
  if (!ts) return '—';
  const diff = now - ts;
  if (diff < 60 * 1000) return 'Vừa xong';
  if (diff < 60 * 60 * 1000) return `${Math.floor(diff / 60000)} phút trước`;
  const d = new Date(ts);
  const today = new Date(now);
  if (d.toDateString() === today.toDateString()) return `Hôm nay ${hm(ts)}`;
  const y = new Date(now - DAY_MS);
  if (d.toDateString() === y.toDateString()) return `Hôm qua ${hm(ts)}`;
  return `${pad(d.getDate())}/${pad(d.getMonth() + 1)} ${hm(ts)}`;
}
function durationText(ms) {
  const m = Math.max(0, Math.round(ms / 60000));
  return m >= 60 ? `${Math.floor(m / 60)} giờ ${pad(m % 60)}` : `${m} phút`;
}
const daysLeft = (endsAt) => Math.ceil((endsAt - Date.now()) / DAY_MS);
function growthHtml(pct) {
  if (pct === null || pct === undefined) return '<span class="adm-muted">—</span>';
  if (pct === 0) return '<span class="adm-muted">0%</span>';
  return pct > 0 ? `<span class="adm-up">▲ ${pct}%</span>` : `<span class="adm-down">▼ ${-pct}%</span>`;
}
const growth = (cur, prev) => (prev > 0 ? Math.round(((cur - prev) / prev) * 100) : null);
// So tên theo tiếng Việt: "Đồ Si" đứng cạnh "Dép", không bị đẩy xuống sau chữ Z.
const viCollator = new Intl.Collator('vi', { sensitivity: 'base', numeric: true });
/** Tên thiết bị: phiên đăng nhập trước khi có ghi nhận thì không biết máy gì. */
const deviceName = (label) => label || 'Máy chưa rõ';
const lastSeenText = (ts) => (ts ? `dùng ${whenText(ts)}` : 'chưa ghi nhận lần dùng');
const waybillSub = (w) =>
  `${fmtN(w.returned)} hoàn · ${fmtN(w.cancelled)} huỷ${w.outside ? ` · ${fmtN(w.outside)} mã ngoài app` : ''}`;

/* ---------- Gọi máy chủ ---------- */
async function api(path, options) {
  const res = await ctx.apiFetch(path, options);
  const data = await res.json().catch(() => ({}));
  if (!res.ok || data.ok === false) throw new Error(data.error || 'Máy chủ báo lỗi');
  return data;
}
const post = (path, body, method = 'POST') => api(path, { method, body: JSON.stringify(body || {}) });

/* ---------- Hạn dùng ---------- */
function accessBadge(u) {
  const a = u.access || {};
  if (u.locked) return '<span class="status-pill-badge locked">Đã khoá</span>';
  if (a.status === 'plan') return `<span class="status-pill-badge ${u.expiringSoon ? 'trial' : 'active'}">Gói</span>`;
  if (a.status === 'trial') return '<span class="status-pill-badge plan">Dùng thử</span>';
  if (a.status === 'expired') return '<span class="status-pill-badge locked">Hết hạn</span>';
  return '';
}
function accessLine(u) {
  const a = u.access || {};
  if (a.status === 'plan' || a.status === 'trial') {
    const d = daysLeft(a.endsAt);
    return d > 0 ? `còn ${d} ngày · đến ${fmtDate(a.endsAt)}` : 'hết hạn trong hôm nay';
  }
  if (a.status === 'expired') {
    const end = a.planEndsAt || a.trialEndsAt;
    return end ? `hết hạn ${Math.max(0, Math.floor((Date.now() - end) / DAY_MS))} ngày` : 'hết hạn';
  }
  return '';
}
function accessBar(u) {
  const a = u.access || {};
  if (a.status !== 'plan' && a.status !== 'trial') return '<div class="adm-bar"><i style="width:0"></i></div>';
  const d = Math.max(0, daysLeft(a.endsAt));
  const pct = Math.min(100, Math.round((d / 30) * 100));
  const cls = u.expiringSoon ? 'warn' : 'ok';
  return `<div class="adm-bar ${cls}"><i style="width:${pct}%"></i></div>`;
}

/** Mốc hết hạn mới nếu cộng/trừ `days` (giống access.js ở máy chủ): để xem trước trong hộp thoại. */
function previewAdjust(access, days, now = Date.now()) {
  if (!access || access.status === 'admin') return { error: 'Tài khoản Admin không cần hạn dùng.' };
  if (access.status === 'plan' || access.status === 'trial') return { before: access.endsAt, after: access.endsAt + days * DAY_MS };
  if (days < 0) return { error: 'Tài khoản đã hết hạn, không còn ngày để giảm.' };
  return { before: null, after: now + days * DAY_MS };
}

/* ============================================================
   Tab
   ============================================================ */
const TABS = ['overview', 'users', 'log', 'support'];

export function showAdminTab(tab) {
  currentTab = tab;
  $$('[data-admin-tab]').forEach((b) => b.classList.toggle('active', b.dataset.adminTab === tab));
  for (const t of TABS) {
    const el = $(`#admin-tab-${t}`);
    if (el) el.hidden = t !== tab;
  }
  $('#admin-tab-detail').hidden = true;
  detailUserId = null;
  if (tab === 'overview') loadOverview();
  if (tab === 'log') loadLogTab();
}

/** Mở trang Admin (hoặc dữ liệu đổi): nạp lại phần đang xem. */
export function refreshAdminMonitor({ quiet = false } = {}) {
  if (detailUserId) return openDetail(detailUserId, { quiet: true });
  if (currentTab === 'overview') return loadOverview({ quiet });
  if (currentTab === 'log') return loadAudit();
}

let refreshTimer = null;
/** Danh sách tài khoản vừa đổi (qua WebSocket): gộp nhiều lần báo trong 2 giây thành một lần tải lại. */
export function onAdminUsersChanged() {
  if (!$('#view-admin')?.classList.contains('active')) return;
  clearTimeout(refreshTimer);
  refreshTimer = setTimeout(() => refreshAdminMonitor({ quiet: true }), 2000);
}

/* ============================================================
   Tổng quan
   ============================================================ */
async function loadOverview({ quiet = false, fresh = false } = {}) {
  if (!overview && !quiet) $('#adm-table').innerHTML = '<p class="adm-empty">Đang tải số liệu…</p>';
  try {
    overview = await api(`/api/admin/overview${fresh ? '?fresh=1' : ''}`);
    renderOverview();
  } catch (err) {
    if (!quiet) $('#adm-table').innerHTML = `<p class="adm-empty">Không tải được số liệu: ${esc(err.message)}</p>`;
  }
}

const members = () => (overview?.users || []).filter((u) => u.role !== 'admin');
const isIdle = (u) => {
  const a = u.access || {};
  if (u.locked || (a.status !== 'plan' && a.status !== 'trial') || u.liveNow.length) return false;
  const since = u.stats.lastLiveAt || u.createdAt;
  return Date.now() - since >= IDLE_DAYS * DAY_MS;
};

const FILTERS = [
  ['all', 'Tất cả', () => true],
  ['live', '● Đang live', (u) => u.liveNow.length > 0],
  ['expiring', 'Sắp hết hạn', (u) => u.expiringSoon],
  ['expired', 'Hết hạn', (u) => !u.locked && u.access.status === 'expired'],
  ['trial', 'Dùng thử', (u) => u.access.status === 'trial'],
  ['idle', `Không live ${IDLE_DAYS} ngày`, isIdle],
  ['locked', 'Đã khoá', (u) => u.locked]
];

const SORTS = {
  name: (u) => String(u.username),
  ends: (u) => (u.access.status === 'plan' || u.access.status === 'trial' ? u.access.endsAt : 0),
  orders: (u) => u.stats.ordersMonth,
  comments: (u) => u.commentsMonth,
  rate: (u) => u.closeRatePct ?? -1,
  revenue: (u) => u.stats.revenueMonth,
  waybills: (u) => u.waybills.total,
  live: (u) => (u.liveNow.length ? Infinity : u.stats.lastLiveAt || 0)
};

function visibleRows() {
  const f = FILTERS.find((x) => x[0] === filter) || FILTERS[0];
  const q = search.toLowerCase();
  const key = SORTS[sort.key] || SORTS.orders;
  return members()
    .filter(f[2])
    .filter((u) => !q || String(u.username).toLowerCase().includes(q))
    .sort((a, b) => {
      const x = key(a);
      const y = key(b);
      if (typeof x === 'string') return viCollator.compare(x, y) * sort.dir;
      return (x < y ? -1 : x > y ? 1 : 0) * sort.dir;
    });
}

function kpi(label, value, sub, cls = '') {
  return `<div class="adm-kpi ${cls}"><div class="adm-kpi-l">${label}</div><div class="adm-kpi-v">${value}</div><div class="adm-kpi-d">${sub}</div></div>`;
}

function renderOverview() {
  if (!overview) return;
  const t = overview.totals;
  const m = overview.monthNumber;
  const rate = t.commentsMonth ? `${(Math.round((t.ordersMonth / t.commentsMonth) * 1000) / 10).toLocaleString('vi-VN')}% bình luận thành đơn` : 'Chưa có bình luận';
  $('#adm-kpis').innerHTML = [
    kpi('Tài khoản đang dùng', `${fmtN(t.active)}<small> / ${fmtN(t.accounts)}</small>`, `${fmtN(t.trial)} dùng thử · ${fmtN(t.locked)} khoá`),
    kpi('Đang live lúc này', `${t.liveNow ? '<span class="adm-live-dot"></span>' : ''}${fmtN(t.liveNow)}`, `${fmtN(t.onlineDevices)} thiết bị đang mở app`),
    kpi(`Đơn chốt tháng ${m}`, fmtN(t.ordersMonth), `${growthHtml(growth(t.ordersMonth, t.ordersPrev))} so với cùng kỳ T${overview.prevMonthNumber}`, 'hl'),
    kpi(`Bình luận tháng ${m}`, fmtN(t.commentsMonth), rate),
    kpi(`Doanh thu tháng ${m}`, fmtMoney(t.revenueMonth), 'Tính như trang Doanh số: món nào vào ngày chốt món đó'),
    kpi('Vận đơn VTP tháng này', fmtN(t.waybillsMonth), waybillSub({ returned: t.waybillsReturned, cancelled: t.waybillsCancelled, outside: t.waybillsOutside })),
    kpi('Sắp hết hạn', fmtN(t.expiring), `${fmtN(t.expired)} đã hết hạn chưa gia hạn`, t.expiring ? 'warn' : '')
  ].join('');

  $('#adm-chips').innerHTML = FILTERS.map(
    ([k, label, fn]) => `<button type="button" class="chip-pill ${filter === k ? 'active' : ''}" data-adm-filter="${k}">${label} · ${members().filter(fn).length}</button>`
  ).join('');
  renderTable();
}

function spark(values) {
  const max = Math.max(1, ...values);
  if (!values.some(Boolean)) return '<span class="adm-muted">—</span>';
  const w = 84;
  const h = 24;
  const pts = values.map((v, i) => `${((i / (values.length - 1)) * w).toFixed(1)},${(h - 2 - (v / max) * (h - 4)).toFixed(1)}`).join(' ');
  return `<svg class="adm-spark" width="${w}" height="${h}" viewBox="0 0 ${w} ${h}" aria-hidden="true"><polyline points="${pts}"/></svg>`;
}

function liveCell(u) {
  if (u.liveNow.length) {
    const since = Math.min(...u.liveNow.map((l) => l.startedAt || Date.now()));
    return `<span class="adm-live-text"><span class="adm-live-dot"></span>Đang live ${durationText(Date.now() - since)}</span>`;
  }
  return u.stats.lastLiveAt ? whenText(u.stats.lastLiveAt) : '<span class="adm-muted">Chưa live</span>';
}

function deviceCell(u) {
  if (u.onlineCount > 0) return `<span class="adm-online">● ${u.onlineCount} đang mở</span>${u.lastDevice ? `<div class="adm-sub">${esc(deviceName(u.lastDevice.label))}</div>` : ''}`;
  if (!u.lastDevice) return '<span class="adm-muted">Chưa đăng nhập</span>';
  const more = u.devices > 1 ? ` · ${u.devices} máy` : '';
  return `${esc(deviceName(u.lastDevice.label))}<div class="adm-sub">${u.lastDevice.lastSeenAt ? whenText(u.lastDevice.lastSeenAt) : 'chưa ghi nhận'}${more}</div>`;
}

function th(key, label, num = false) {
  const on = sort.key === key;
  return `<th class="${num ? 'num' : ''}"><button type="button" class="adm-sort ${on ? 'on' : ''}" data-adm-sort="${key}">${label}${on ? (sort.dir < 0 ? ' ▾' : ' ▴') : ''}</button></th>`;
}

function renderTable() {
  const rows = visibleRows();
  const allOn = rows.length > 0 && rows.every((u) => selected.has(u.id));
  const head = `<thead><tr>
    <th class="adm-check-col"><input type="checkbox" data-adm-select-all ${allOn ? 'checked' : ''} aria-label="Chọn tất cả" /></th>
    ${th('name', 'Tài khoản')}${th('ends', 'Hạn dùng')}${th('orders', 'Đơn tháng', true)}<th>30 ngày</th>
    ${th('comments', 'Bình luận', true)}${th('rate', 'Tỉ lệ chốt', true)}${th('revenue', 'Doanh thu', true)}${th('waybills', 'Vận đơn', true)}
    ${th('live', 'Live gần nhất')}<th>Thiết bị</th><th class="adm-actions"></th></tr></thead>`;
  const body = rows
    .map((u) => {
      const s = u.stats;
      return `<tr class="${selected.has(u.id) ? 'sel' : ''} ${u.locked ? 'locked' : ''}" data-adm-row="${esc(u.id)}">
        <td class="adm-check-col"><input type="checkbox" data-adm-select="${esc(u.id)}" ${selected.has(u.id) ? 'checked' : ''} aria-label="Chọn ${esc(u.username)}" /></td>
        <td><button type="button" class="adm-who" data-adm-open="${esc(u.id)}"><span class="user-circle-avatar ${u.liveNow.length ? 'adm-av-live' : u.onlineCount ? 'adm-av-on' : ''}">${esc(String(u.username).slice(0, 2).toUpperCase())}</span><span><b>${esc(u.username)}</b>${u.liveNow.length ? ' <span class="badge-live-tag">LIVE</span>' : ''}<span class="adm-sub">Tạo ${fmtDate(u.createdAt)}</span></span></button></td>
        <td>${accessBadge(u)}<div class="adm-sub">${accessLine(u)}</div>${accessBar(u)}</td>
        <td class="num"><b class="adm-big">${fmtN(s.ordersMonth)}</b><div class="adm-sub">${growthHtml(s.ordersGrowthPct)}</div></td>
        <td>${spark(u.spark)}</td>
        <td class="num">${fmtN(u.commentsMonth)}</td>
        <td class="num">${u.closeRatePct === null ? '<span class="adm-muted">—</span>' : `${u.closeRatePct.toLocaleString('vi-VN')}%`}</td>
        <td class="num">${fmtMoney(s.revenueMonth)}</td>
        <td class="num">${u.waybills.total ? `${fmtN(u.waybills.total)}${u.waybills.returned ? `<div class="adm-sub adm-down">${fmtN(u.waybills.returned)} hoàn</div>` : ''}` : '<span class="adm-muted">—</span>'}</td>
        <td>${liveCell(u)}</td>
        <td>${deviceCell(u)}</td>
        <td class="adm-actions"><div><button type="button" class="btn-admin-act" data-adm-days="${esc(u.id)}">± Ngày</button><button type="button" class="btn-admin-act" data-adm-open="${esc(u.id)}">Chi tiết</button></div></td>
      </tr>`;
    })
    .join('');
  $('#adm-table').innerHTML = rows.length
    ? `<table class="adm-table">${head}<tbody>${body}</tbody></table>`
    : '<p class="adm-empty">Không có tài khoản nào khớp bộ lọc.</p>';
  const time = overview ? whenText(overview.generatedAt) : '';
  $('#adm-foot').innerHTML = `<span>${rows.length} / ${members().length} tài khoản · số liệu lúc ${esc(time)}</span><button type="button" class="btn-ghost-pill" data-adm-reload>Tải lại</button>`;
  renderBulkBar();
}

function renderBulkBar() {
  // Bỏ chọn những tài khoản không còn trong danh sách (đã xoá).
  const ids = new Set(members().map((u) => u.id));
  for (const id of selected) if (!ids.has(id)) selected.delete(id);
  $('#adm-bulk').hidden = selected.size === 0;
  $('#adm-bulk-count').textContent = `Đã chọn ${selected.size} tài khoản`;
}

function exportExcel() {
  const rows = visibleRows();
  const statusText = (u) => (u.locked ? 'Đã khoá' : { plan: 'Có gói', trial: 'Dùng thử', expired: 'Hết hạn' }[u.access.status] || '');
  const data = [
    ['Tài khoản', 'Trạng thái', 'Hạn dùng đến', 'Còn (ngày)', `Đơn tháng ${overview.monthNumber}`, `Đơn cùng kỳ T${overview.prevMonthNumber}`,
      'Bình luận tháng', 'Tỉ lệ đơn/bình luận (%)', 'Doanh thu tháng (đ)', 'Vận đơn VTP', 'Vận đơn hoàn', 'Mã VTP ngoài app', 'Đang live', 'Live gần nhất',
      'Thiết bị đang đăng nhập', 'Ngày tạo'],
    ...rows.map((u) => {
      const active = u.access.status === 'plan' || u.access.status === 'trial';
      return [
        u.username, statusText(u), active ? fmtDate(u.access.endsAt) : '', active ? daysLeft(u.access.endsAt) : '',
        u.stats.ordersMonth, u.stats.ordersPrev, u.commentsMonth, u.closeRatePct ?? '', u.stats.revenueMonth,
        u.waybills.total, u.waybills.returned, u.waybills.outside || 0, u.liveNow.length ? 'Có' : '',
        u.stats.lastLiveAt ? new Date(u.stats.lastLiveAt).toLocaleString('vi-VN') : '', u.devices, fmtDate(u.createdAt)
      ];
    })
  ];
  const d = new Date();
  downloadBytes(
    buildXlsx(data, { sheetName: 'Tai khoan', colWidths: [22, 12, 13, 10, 11, 13, 14, 12, 16, 11, 11, 14, 9, 18, 12, 12] }),
    `chotlive-tai-khoan-${d.getFullYear()}${pad(d.getMonth() + 1)}${pad(d.getDate())}.xlsx`
  );
}

/* ============================================================
   Chi tiết một tài khoản
   ============================================================ */
async function openDetail(userId, { quiet = false } = {}) {
  detailUserId = userId;
  for (const t of TABS) $(`#admin-tab-${t}`).hidden = true;
  const box = $('#admin-tab-detail');
  box.hidden = false;
  if (!quiet) box.innerHTML = '<p class="adm-empty">Đang tải…</p>';
  try {
    const d = await api(`/api/admin/users/${encodeURIComponent(userId)}/detail`);
    if (detailUserId !== userId) return;
    box.innerHTML = renderDetail(d);
  } catch (err) {
    if (detailUserId !== userId) return;
    box.innerHTML = `<button type="button" class="back-header-btn" data-adm-back>← Quay lại</button><p class="adm-empty">${esc(err.message)}</p>`;
  }
}

function chartSvg(daily) {
  const W = 640;
  const H = 160;
  const padB = 2;
  const n = daily.length;
  const bw = W / n;
  const maxO = Math.max(1, ...daily.map((d) => d.orders));
  const maxC = Math.max(1, ...daily.map((d) => d.comments));
  const bars = daily
    .map((d, i) => {
      const h = d.orders ? Math.max(3, (d.orders / maxO) * (H - padB - 10)) : 2;
      const dt = new Date(d.date);
      return `<rect class="${d.orders ? 'o' : 'z'}" x="${(i * bw + bw * 0.15).toFixed(1)}" y="${(H - padB - h).toFixed(1)}" width="${(bw * 0.7).toFixed(1)}" height="${h.toFixed(1)}" rx="2"><title>${pad(dt.getDate())}/${pad(dt.getMonth() + 1)}: ${fmtN(d.orders)} đơn · ${fmtN(d.comments)} bình luận · ${fmtMoney(d.revenue)}</title></rect>`;
    })
    .join('');
  const pts = daily.map((d, i) => `${(i * bw + bw / 2).toFixed(1)},${(H - padB - (d.comments / maxC) * (H - padB - 10)).toFixed(1)}`).join(' ');
  // Nhãn ngày nằm ngoài hình vẽ: hình co giãn theo bề ngang, chữ trong đó sẽ bị kéo méo.
  const labels = daily
    .filter((_, i) => (n - 1 - i) % 7 === 0)
    .map((d) => {
      const dt = new Date(d.date);
      return `<span>${pad(dt.getDate())}/${pad(dt.getMonth() + 1)}</span>`;
    })
    .join('');
  return `<svg class="adm-chart" viewBox="0 0 ${W} ${H}" preserveAspectRatio="none" role="img" aria-label="Đơn và bình luận 30 ngày">${bars}<polyline class="c" points="${pts}"/></svg><div class="adm-chart-axis">${labels}</div>`;
}

function auditText(e, withTarget = true) {
  const who = `<b>${esc(e.adminName)}</b>`;
  // Trong trang chi tiết không ghi lại tên tài khoản: bỏ luôn chữ "cho", "của" đi kèm.
  const name = withTarget && e.targetName ? `<b>${esc(e.targetName)}</b>` : '';
  const of = (word) => (name ? ` ${word} ${name}` : '');
  const obj = name ? ` ${name}` : ' tài khoản';
  const d = e.detail || {};
  const range = (a, b) => (a || b ? ` · ${a ? fmtDate(a) : 'hết hạn'} → ${fmtDate(b)}` : '');
  switch (e.action) {
    case 'days':
      return `${who} ${d.days > 0 ? `cộng <b class="adm-up">+${d.days} ngày</b>${of('cho')}` : `trừ <b class="adm-down">${-d.days} ngày</b>${of('của')}`}${range(d.before, d.after)}`;
    case 'plan':
      return `${who} cấp <b>gói ${d.months} tháng</b>${of('cho')} · đến ${fmtDate(d.after)}`;
    case 'plan_revoke':
      return `${who} thu hồi gói${of('của')}`;
    case 'lock':
      return `${who} khoá${obj}`;
    case 'unlock':
      return `${who} mở khoá${obj}`;
    case 'password':
      return `${who} đổi mật khẩu${of('cho')}`;
    case 'create':
      return `${who} tạo tài khoản${name ? ` ${name}` : ''}${d.role === 'admin' ? ' (Admin)' : ''}`;
    case 'delete':
      return `${who} xoá tài khoản${name ? ` ${name}` : ''}`;
    case 'notify':
      return `${who} nhắn${name ? ` ${name}` : ' khách'}: “${esc(d.text || '')}”`;
    case 'logout_device':
      return `${who} đăng xuất một thiết bị${of('của')}${d.ip ? ` (IP ${esc(d.ip)})` : ''}`;
    case 'logout_all':
      return `${who} đăng xuất${obj} khỏi mọi thiết bị`;
    default:
      return `${who} ${esc(e.action)}${name ? ` ${name}` : ''}`;
  }
}
const AUDIT_ICON = { days: '±', plan: '★', plan_revoke: '☆', lock: '🔒', unlock: '🔓', password: '🔑', create: '+', delete: '×', notify: '💬', logout_device: '⏻', logout_all: '⏻' };
function auditRow(e, withTarget = true) {
  const reason = e.detail?.reason ? ` · Lý do: “${esc(e.detail.reason)}”` : '';
  return `<div class="adm-log"><span class="adm-log-ic adm-log-${esc(e.action)}">${AUDIT_ICON[e.action] || '•'}</span><div><div>${auditText(e, withTarget)}</div><div class="adm-sub">${whenText(e.at)}${reason}</div></div></div>`;
}

function renderDetail(d) {
  const u = d.user;
  const s = u.stats;
  const a = u.access || {};
  const isMember = u.role !== 'admin';
  const self = ctx.currentUserId() === u.id;
  const primary = String(u.username).toLowerCase() === 'admin';
  const monthN = new Date().getMonth() + 1;
  const sessions = d.sessions.length
    ? `<table class="adm-table compact"><thead><tr><th>Bắt đầu</th><th>Thời lượng</th><th>Kênh TikTok</th><th class="num">Bình luận</th><th class="num">Bình luận có giá</th><th class="num">Đơn</th><th class="num">Doanh thu</th></tr></thead><tbody>${d.sessions
        .map(
          (x) => `<tr><td>${whenText(x.startTs)}</td><td>${x.isLive ? '<span class="adm-live-text"><span class="adm-live-dot"></span>Đang live</span>' : durationText((x.endTs || x.startTs) - x.startTs)}</td><td>${x.tiktok ? '@' + esc(x.tiktok) : '—'}</td><td class="num">${fmtN(x.comments)}</td><td class="num">${fmtN(x.priced)}</td><td class="num"><b>${fmtN(x.orders)}</b></td><td class="num">${fmtMoney(x.revenue)}</td></tr>`
        )
        .join('')}</tbody></table>`
    : '<p class="adm-empty">Chưa có phiên live nào.</p>';
  const devices = d.devices.length
    ? d.devices
        .map(
          (x) => `<div class="adm-dev"><div><b>${esc(deviceName(x.label))}</b>${x.current ? ' <span class="adm-online">● máy bạn đang dùng</span>' : x.online ? ' <span class="adm-online">● đang mở</span>' : ''}<div class="adm-sub">${x.ip ? `IP ${esc(x.ip)} · ` : ''}${lastSeenText(x.lastSeenAt)} · đăng nhập ${fmtDate(x.createdAt)}</div></div>${x.current ? '' : `<button type="button" class="btn-admin-act lock-btn" data-adm-dev="${esc(x.id)}" title="Đăng xuất thiết bị này">Đăng xuất</button>`}</div>`
        )
        .join('')
    : '<p class="adm-empty">Không có thiết bị nào đang đăng nhập.</p>';
  const logins = d.logins.length
    ? d.logins.slice(0, 10).map((x) => `<div class="adm-dev"><div><b>${esc(deviceName(x.label))}</b><div class="adm-sub">IP ${esc(x.ip || '?')}</div></div><span class="adm-sub">${whenText(x.at)}</span></div>`).join('')
    : '<p class="adm-empty">Chưa có lần đăng nhập nào được ghi.</p>';
  const audit = d.audit.length ? d.audit.map((e) => auditRow(e, false)).join('') : '<p class="adm-empty">Chưa có thao tác nào.</p>';

  return `
    <div class="adm-detail-head">
      <button type="button" class="back-header-btn" data-adm-back>← Tổng quan</button>
      <div class="adm-detail-title">
        <span class="user-circle-avatar warm adm-av-big">${esc(String(u.username).slice(0, 2).toUpperCase())}</span>
        <div>
          <h2>${esc(u.username)} ${accessBadge(u)} ${u.liveNow.length ? '<span class="badge-live-tag">● LIVE</span>' : ''}</h2>
          <div class="adm-sub">${isMember ? `${esc(accessLine(u))} · ` : 'Quản trị viên · '}tạo ${fmtDate(u.createdAt)} · đã gia hạn ${d.renewals} lần · đăng nhập gần nhất ${whenText(u.lastLoginAt)}</div>
        </div>
      </div>
      <div class="adm-detail-actions">
        ${isMember ? `<button type="button" class="btn-orange-pill" data-adm-days="${esc(u.id)}">± Ngày dùng</button><button type="button" class="btn-outline-pill" data-admin-plan-id="${esc(u.id)}">Cấp gói</button>` : ''}
        ${self ? '' : `<button type="button" class="btn-outline-pill" data-adm-notify="${esc(u.id)}">Nhắn khách</button>
        <button type="button" class="btn-outline-pill" data-adm-chat="${esc(u.id)}">Xem chat</button>`}
        <button type="button" class="btn-outline-pill" data-admin-pass-id="${esc(u.id)}" data-admin-pass-name="${esc(u.username)}">Đổi mật khẩu</button>
        ${self ? '' : `<button type="button" class="btn-outline-pill" data-adm-logout-all="${esc(u.id)}">Đăng xuất mọi thiết bị</button>`}
        ${primary || self ? '' : `<button type="button" class="btn-admin-act ${u.locked ? 'unlock-btn' : 'lock-btn'}" data-admin-lock-id="${esc(u.id)}" data-admin-locked="${u.locked ? '1' : '0'}">${u.locked ? 'Mở khoá' : 'Khoá'}</button>`}
      </div>
    </div>

    <div class="adm-kpis">
      ${kpi(`Đơn chốt tháng ${monthN}`, fmtN(s.ordersMonth), `${growthHtml(s.ordersGrowthPct)} · cùng kỳ: ${fmtN(s.ordersPrev)}`, 'hl')}
      ${kpi(`Bình luận tháng ${monthN}`, fmtN(u.commentsMonth), `${growthHtml(growth(u.commentsMonth, u.commentsPrev))} · cùng kỳ: ${fmtN(u.commentsPrev)}`)}
      ${kpi('Tỉ lệ chốt', u.closeRatePct === null ? '—' : `${u.closeRatePct.toLocaleString('vi-VN')}%`, 'Đơn / bình luận trong tháng')}
      ${kpi(`Doanh thu tháng ${monthN}`, fmtMoney(s.revenueMonth), `${growthHtml(growth(s.revenueMonth, s.revenuePrev))} · TB ${s.ordersMonth ? fmtMoney(s.revenueMonth / s.ordersMonth) : '—'}/đơn`)}
      ${kpi('Live trong tháng', `${fmtN(s.sessionsMonth)} <small>phiên</small>`, `Tổng ${durationText(s.liveMsMonth)}`)}
      ${kpi('Vận đơn VTP', fmtN(u.waybills.total), waybillSub(u.waybills))}
    </div>

    <div class="adm-detail-grid">
      <div class="adm-stack">
        <div class="clean-white-card">
          <div class="barchart-header"><h3 class="card-title">Đơn và bình luận 30 ngày qua</h3><span class="adm-legend"><i class="o"></i>Đơn chốt / ngày <i class="c"></i>Bình luận / ngày</span></div>
          ${chartSvg(d.daily)}
        </div>
        <div class="admin-accounts-panel">
          <div class="admin-panel-header"><h3 class="card-title">Các phiên live gần đây</h3><span class="admin-panel-sub">${fmtN(s.sessionsMonth)} phiên trong tháng</span></div>
          <div class="adm-table-wrap">${sessions}</div>
        </div>
        <div class="admin-accounts-panel">
          <div class="admin-panel-header"><h3 class="card-title">Thao tác của Admin với tài khoản này</h3></div>
          <div>${audit}</div>
        </div>
      </div>
      <div class="adm-stack">
        <div class="admin-accounts-panel">
          <div class="admin-panel-header"><h3 class="card-title">Thiết bị đang đăng nhập</h3><span class="admin-panel-sub">${d.devices.length} thiết bị</span></div>
          <div>${devices}</div>
        </div>
        <div class="admin-accounts-panel">
          <div class="admin-panel-header"><h3 class="card-title">Lần đăng nhập gần đây</h3></div>
          <div>${logins}</div>
        </div>
      </div>
    </div>`;
}

/* ============================================================
   Cộng / trừ ngày
   ============================================================ */
const QUICK_DAYS = [1, 3, 7, 15, 30, 90];

function openDaysModal(ids) {
  const users = ids.map((id) => (overview?.users || []).find((u) => u.id === id) || ctx.findUser(id)).filter(Boolean);
  if (!users.length) return;
  daysTarget = { ids: users.map((u) => u.id), users };
  daysSign = 1;
  $('#adm-days-target').innerHTML = users.length === 1 ? `Tài khoản: <b>${esc(users[0].username)}</b>` : `Áp dụng cho <b>${users.length} tài khoản</b> đã chọn`;
  $('#adm-days-now').innerHTML =
    users.length === 1
      ? `<span>Hạn hiện tại</span><b>${users[0].access?.status === 'expired' ? 'Đã hết hạn' : esc(accessLine(users[0]))}</b>`
      : `<span>Mỗi tài khoản cộng/trừ trên hạn của chính nó</span>`;
  $('#adm-days-input').value = '7';
  $('#adm-days-reason').value = '';
  $('#adm-days-notify').checked = true;
  updateDaysModal();
  $('#modal-admin-days').showModal();
}

function daysValue() {
  const n = Math.round(Math.abs(Number($('#adm-days-input').value) || 0));
  return n * daysSign;
}

function updateDaysModal() {
  $$('[data-days-mode]').forEach((b) => b.classList.toggle('active', Number(b.dataset.daysMode) === daysSign));
  const n = Math.abs(daysValue());
  $('#adm-days-quick').innerHTML = QUICK_DAYS.map(
    (q) => `<button type="button" class="chip-pill ${q === n ? 'active' : ''}" data-days-quick="${q}">${daysSign > 0 ? '+' : '−'}${q}</button>`
  ).join('');
  const box = $('#adm-days-preview');
  const days = daysValue();
  if (!days) {
    box.className = 'adm-days-preview';
    box.textContent = 'Nhập số ngày.';
    return;
  }
  if (daysTarget.users.length === 1) {
    const p = previewAdjust(daysTarget.users[0].access, days);
    if (p.error) {
      box.className = 'adm-days-preview bad';
      box.textContent = p.error;
      return;
    }
    const left = Math.ceil((p.after - Date.now()) / DAY_MS);
    box.className = `adm-days-preview ${left > 0 ? 'ok' : 'bad'}`;
    box.innerHTML = `<span>${p.before ? fmtDate(p.before) : 'Hết hạn'} → <b>${fmtDate(p.after)}</b></span><span>${left > 0 ? `còn ${left} ngày` : 'tài khoản sẽ hết hạn ngay'}</span>`;
    return;
  }
  const blocked = days < 0 ? daysTarget.users.filter((u) => u.access?.status === 'expired').length : 0;
  box.className = 'adm-days-preview ok';
  box.innerHTML = `<span>${days > 0 ? 'Cộng' : 'Trừ'} <b>${Math.abs(days)} ngày</b> cho ${daysTarget.users.length - blocked} tài khoản</span>${blocked ? `<span>${blocked} tài khoản đã hết hạn sẽ bị bỏ qua</span>` : ''}`;
}

async function submitDays() {
  const days = daysValue();
  const reason = $('#adm-days-reason').value.trim();
  if (!days) return ctx.fieldError('#adm-days-input', 'Nhập số ngày lớn hơn 0');
  if (!reason) return ctx.fieldError('#adm-days-reason', 'Ghi lý do để lưu vào nhật ký');
  const notify = $('#adm-days-notify').checked;
  const btn = $('#adm-days-submit');
  btn.disabled = true;
  try {
    if (daysTarget.ids.length === 1) {
      const r = await post(`/api/admin/users/${encodeURIComponent(daysTarget.ids[0])}/days`, { days, reason, notify });
      ctx.toast(`Đã ${days > 0 ? 'cộng' : 'trừ'} ${Math.abs(days)} ngày cho "${r.user.username}", hạn mới ${fmtDate(r.change.after)}`, '🎫', 3500);
    } else {
      const r = await post('/api/admin/bulk/days', { ids: daysTarget.ids, days, reason, notify });
      ctx.toast(`Đã ${days > 0 ? 'cộng' : 'trừ'} ${Math.abs(days)} ngày cho ${r.done} tài khoản${r.skipped.length ? `, bỏ qua ${r.skipped.length}` : ''}`, '🎫', 3500);
      selected.clear();
    }
    $('#modal-admin-days').close();
    ctx.onUsersUpdated();
    refreshAdminMonitor({ quiet: true });
  } catch (err) {
    ctx.toast(err.message, '⚠️');
  } finally {
    btn.disabled = false;
  }
}

/* ============================================================
   Nhắn khách
   ============================================================ */
const NOTICE_TEMPLATES = [
  ['Nhắc gia hạn', 'Gói Chốt LIVE của bạn sắp hết hạn. Nhắn lại tin này để được gia hạn, tránh gián đoạn khi đang live nhé.'],
  ['Đã nhận tiền', 'Mình đã nhận được thanh toán và gia hạn tài khoản cho bạn. Cảm ơn bạn đã tin dùng Chốt LIVE!'],
  ['Bảo trì', 'Máy chủ Chốt LIVE sẽ bảo trì ít phút. Trong lúc đó bạn tạm dừng live trên app giúp mình nhé.']
];

function openNotifyModal(ids) {
  const users = ids.map((id) => (overview?.users || []).find((u) => u.id === id) || ctx.findUser(id)).filter(Boolean);
  if (!users.length) return;
  notifyTargets = users.map((u) => u.id);
  $('#adm-notify-target').innerHTML = users.length === 1 ? `Gửi tới <b>${esc(users[0].username)}</b>` : `Gửi tới <b>${users.length} tài khoản</b> đã chọn (mỗi người nhận riêng)`;
  $('#adm-notify-templates').innerHTML = NOTICE_TEMPLATES.map(([label], i) => `<button type="button" class="chip-pill" data-notify-tpl="${i}">${label}</button>`).join('');
  $('#adm-notify-text').value = '';
  $('#modal-admin-notify').showModal();
}

async function submitNotify() {
  const text = $('#adm-notify-text').value.trim();
  if (!text) return ctx.fieldError('#adm-notify-text', 'Nhập nội dung tin nhắn');
  const btn = $('#adm-notify-submit');
  btn.disabled = true;
  try {
    if (notifyTargets.length === 1) await post(`/api/admin/users/${encodeURIComponent(notifyTargets[0])}/notify`, { text });
    else await post('/api/admin/bulk/notify', { ids: notifyTargets, text });
    $('#modal-admin-notify').close();
    ctx.toast(notifyTargets.length === 1 ? 'Đã gửi tin cho khách' : `Đã gửi tin cho ${notifyTargets.length} tài khoản`, '💬');
    if (detailUserId) openDetail(detailUserId, { quiet: true });
  } catch (err) {
    ctx.toast(err.message, '⚠️');
  } finally {
    btn.disabled = false;
  }
}

/* ============================================================
   Nhật ký
   ============================================================ */
const AUDIT_FILTERS = [
  ['', 'Tất cả'],
  ['days', 'Hạn dùng'],
  ['lock', 'Khoá / mở'],
  ['password', 'Mật khẩu & thiết bị'],
  ['account', 'Tạo / xoá'],
  ['notify', 'Nhắn khách']
];

function loadLogTab() {
  loadAudit();
}

async function loadAudit({ more = false } = {}) {
  $('#adm-audit-chips').innerHTML = AUDIT_FILTERS.map(
    ([k, label]) => `<button type="button" class="chip-pill ${auditKind === k ? 'active' : ''}" data-audit-kind="${k}">${label}</button>`
  ).join('');
  const before = more && auditEntries.length ? auditEntries[auditEntries.length - 1].id : 0;
  try {
    const r = await api(`/api/admin/audit?kind=${encodeURIComponent(auditKind)}&limit=50${before ? `&before=${before}` : ''}`);
    auditEntries = more ? [...auditEntries, ...r.entries] : r.entries;
    $('#adm-audit-list').innerHTML = auditEntries.length ? auditEntries.map((e) => auditRow(e)).join('') : '<p class="adm-empty">Chưa có thao tác nào.</p>';
    $('#adm-audit-more').hidden = r.entries.length < 50;
  } catch (err) {
    $('#adm-audit-list').innerHTML = `<p class="adm-empty">${esc(err.message)}</p>`;
  }
}

/* ============================================================
   Gắn sự kiện
   ============================================================ */
export function initAdminMonitor(context) {
  ctx = context;
  $$('[data-admin-tab]').forEach((btn) => btn.addEventListener('click', () => showAdminTab(btn.dataset.adminTab)));

  $('#adm-chips').addEventListener('click', (e) => {
    const b = e.target.closest('[data-adm-filter]');
    if (!b) return;
    filter = b.dataset.admFilter;
    renderOverview();
  });
  $('#adm-search').addEventListener('input', (e) => {
    search = e.target.value.trim();
    renderTable();
  });
  $('#adm-export').addEventListener('click', () => overview && exportExcel());

  $('#admin-tab-overview').addEventListener('click', (e) => {
    const sortBtn = e.target.closest('[data-adm-sort]');
    if (sortBtn) {
      const key = sortBtn.dataset.admSort;
      sort = sort.key === key ? { key, dir: -sort.dir } : { key, dir: key === 'name' ? 1 : -1 };
      return renderTable();
    }
    if (e.target.closest('[data-adm-reload]')) return loadOverview({ fresh: true });
    const open = e.target.closest('[data-adm-open]');
    if (open) return openDetail(open.dataset.admOpen);
    const days = e.target.closest('[data-adm-days]');
    if (days) return openDaysModal([days.dataset.admDays]);
  });
  $('#admin-tab-overview').addEventListener('change', (e) => {
    if (e.target.matches('[data-adm-select-all]')) {
      for (const u of visibleRows()) (e.target.checked ? selected.add(u.id) : selected.delete(u.id));
      return renderTable();
    }
    const one = e.target.closest('[data-adm-select]');
    if (one) {
      if (one.checked) selected.add(one.dataset.admSelect);
      else selected.delete(one.dataset.admSelect);
      one.closest('tr')?.classList.toggle('sel', one.checked);
      renderBulkBar();
      const all = $('[data-adm-select-all]');
      if (all) all.checked = visibleRows().every((u) => selected.has(u.id));
    }
  });
  $('#adm-bulk-days').addEventListener('click', () => openDaysModal([...selected]));
  $('#adm-bulk-notify').addEventListener('click', () => openNotifyModal([...selected]));
  $('#adm-bulk-clear').addEventListener('click', () => {
    selected.clear();
    renderTable();
  });

  // Nút Khoá, Đổi mật khẩu, Cấp gói trong trang chi tiết dùng chung xử lý với tab Tài khoản (app.js).
  const detail = $('#admin-tab-detail');
  detail.addEventListener('click', async (e) => {
    if (e.target.closest('[data-adm-back]')) return showAdminTab('overview');
    const days = e.target.closest('[data-adm-days]');
    if (days) return openDaysModal([days.dataset.admDays]);
    const notify = e.target.closest('[data-adm-notify]');
    if (notify) return openNotifyModal([notify.dataset.admNotify]);
    const chat = e.target.closest('[data-adm-chat]');
    if (chat) {
      showAdminTab('support');
      return ctx.openSupportThread(chat.dataset.admChat);
    }
    const dev = e.target.closest('[data-adm-dev]');
    if (dev) {
      if (!(await ctx.askConfirm({ title: 'Đăng xuất thiết bị này?', message: 'Thiết bị phải đăng nhập lại mới dùng tiếp được.', ok: 'Đăng xuất', danger: true }))) return;
      try {
        await api(`/api/admin/users/${encodeURIComponent(detailUserId)}/devices/${encodeURIComponent(dev.dataset.admDev)}`, { method: 'DELETE' });
        ctx.toast('Đã đăng xuất thiết bị');
        openDetail(detailUserId, { quiet: true });
      } catch (err) {
        ctx.toast(err.message, '⚠️');
      }
      return;
    }
    const all = e.target.closest('[data-adm-logout-all]');
    if (all) {
      if (!(await ctx.askConfirm({ title: 'Đăng xuất mọi thiết bị?', message: 'Mọi thiết bị của tài khoản này phải đăng nhập lại. Live đang chạy trên máy chủ vẫn tiếp tục.', ok: 'Đăng xuất hết', danger: true }))) return;
      try {
        await post(`/api/admin/users/${encodeURIComponent(all.dataset.admLogoutAll)}/logout-all`);
        ctx.toast('Đã đăng xuất mọi thiết bị');
        openDetail(detailUserId, { quiet: true });
      } catch (err) {
        ctx.toast(err.message, '⚠️');
      }
      return;
    }
    ctx.onUserAction(e);
  });

  // Hộp thoại cộng/trừ ngày
  $$('[data-days-mode]').forEach((b) =>
    b.addEventListener('click', () => {
      daysSign = Number(b.dataset.daysMode);
      updateDaysModal();
    })
  );
  $$('[data-days-step]').forEach((b) =>
    b.addEventListener('click', () => {
      const v = Math.max(1, Math.min(3650, Math.abs(Number($('#adm-days-input').value) || 0) + Number(b.dataset.daysStep)));
      $('#adm-days-input').value = String(v);
      updateDaysModal();
    })
  );
  $('#adm-days-input').addEventListener('input', updateDaysModal);
  $('#adm-days-quick').addEventListener('click', (e) => {
    const q = e.target.closest('[data-days-quick]');
    if (!q) return;
    $('#adm-days-input').value = q.dataset.daysQuick;
    updateDaysModal();
  });
  $('#adm-days-submit').addEventListener('click', submitDays);

  // Hộp thoại nhắn khách
  $('#adm-notify-templates').addEventListener('click', (e) => {
    const t = e.target.closest('[data-notify-tpl]');
    if (t) $('#adm-notify-text').value = NOTICE_TEMPLATES[Number(t.dataset.notifyTpl)][1];
  });
  $('#adm-notify-submit').addEventListener('click', submitNotify);

  // Nhật ký
  $('#adm-audit-chips').addEventListener('click', (e) => {
    const b = e.target.closest('[data-audit-kind]');
    if (!b) return;
    auditKind = b.dataset.auditKind;
    loadAudit();
  });
  $('#adm-audit-more').addEventListener('click', () => loadAudit({ more: true }));
}

/** Cho tab Tài khoản (app.js) mở hộp thoại ± Ngày và trang chi tiết. */
export const openAdminDays = (id) => openDaysModal([id]);
export const openAdminDetail = (id) => openDetail(id);
