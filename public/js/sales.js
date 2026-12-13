/**
 * Tính doanh số từ đơn hàng thật, theo giờ của thiết bị.
 * Một đơn có thể kéo dài qua nhiều ngày (khách chốt thêm món vào đơn đang mở) nên tiền được tính
 * theo từng món vào đúng ngày chốt món đó; phí ship và giảm giá tính vào ngày của đơn.
 */
const WEEKDAY = ['CN', 'T2', 'T3', 'T4', 'T5', 'T6', 'T7'];
const WEEK_DAYS = 7;
const PERIOD_BUCKETS = 5;
const PERIOD_BUCKET_DAYS = 6;

const startOfDay = (ts) => {
  const d = new Date(ts);
  d.setHours(0, 0, 0, 0);
  return d.getTime();
};

/** Cộng theo lịch, không cộng 24 giờ, để không lệch ở nơi có đổi giờ mùa hè. */
const addDays = (dayStart, n) => {
  const d = new Date(dayStart);
  d.setDate(d.getDate() + n);
  return d.getTime();
};

const pad2 = (n) => String(n).padStart(2, '0');

/** Tiền một đơn tách theo thời điểm: từng món vào lúc chốt món đó, phần ship/giảm giá vào lúc của đơn. */
export function moneyEvents(order) {
  if (!order || order.status === 'cancelled') return [];
  const orderTs = Number(order.ts) || 0;
  const items = Array.isArray(order.items) ? order.items : [];
  const events = items.map((it) => ({
    ts: Number(it?.ts) || orderTs,
    sessionId: it?.sessionId || null,
    amount: (Number(it?.price) || 0) * (Number(it?.qty) || 1)
  }));
  const itemsTotal = events.reduce((s, e) => s + e.amount, 0);
  const total = Number(order.total);
  if (order.total != null && Number.isFinite(total) && total !== itemsTotal) {
    // Phí/giảm giá vẫn tính vào ngày của đơn, đi cùng lượt chốt cuối để không sinh thêm lượt.
    const latest = events.reduce((last, e) => !last || e.ts > last.ts ? e : last, null);
    events.push({ ts: orderTs, amount: total - itemsTotal, sessionId: latest?.sessionId || null });
  }
  return events.filter((e) => e.ts > 0);
}

/** Mỗi đơn tính một lần mỗi phiên có món. Đơn tay và đơn cũ thiếu phiên vẫn tính theo đơn. */
export function salesBySession(order) {
  const sessions = new Map();
  for (const event of moneyEvents(order)) {
    if (!sessions.has(event.sessionId)) sessions.set(event.sessionId, []);
    sessions.get(event.sessionId).push(event);
  }
  return [...sessions.values()];
}

function customerKeyOf(order) {
  return String(order.uniqueId || order.userId || order.nickname || '').trim().toLowerCase();
}

function growthPct(current, previous) {
  return previous > 0 ? Math.round(((current - previous) / previous) * 100) : null;
}

export function computeSales(orders = [], { now = Date.now(), sessions = [] } = {}) {
  const list = (Array.isArray(orders) ? orders : []).filter(Boolean);
  const perOrder = list.map((order) => ({ order, events: moneyEvents(order) }));
  const allEvents = perOrder.flatMap((x) => x.events);
  const revenue = (from, to) => allEvents.reduce((s, e) => (e.ts >= from && e.ts < to ? s + e.amount : s), 0);

  const today = startOfDay(now);
  const tomorrow = addDays(today, 1);
  const yesterday = addDays(today, -1);
  const nowDate = new Date(today);
  const year = nowDate.getFullYear();
  const month = nowDate.getMonth();
  const dayOfMonth = nowDate.getDate();
  const monthStart = new Date(year, month, 1).getTime();
  const prevMonthStart = new Date(year, month - 1, 1).getTime();
  const prevMonthDays = new Date(year, month, 0).getDate();
  // So với cùng số ngày của tháng trước: đầu tháng mà so với cả tháng trước thì lúc nào cũng giảm.
  const prevMonthSamePeriodEnd = new Date(year, month - 1, Math.min(dayOfMonth, prevMonthDays) + 1).getTime();

  const todayRevenue = revenue(today, tomorrow);
  const yesterdayRevenue = revenue(yesterday, today);
  const monthRevenue = revenue(monthStart, tomorrow);
  const prevMonthRevenue = revenue(prevMonthStart, prevMonthSamePeriodEnd);

  const todayOrders = perOrder.filter((x) => x.events.some((e) => e.ts >= today && e.ts < tomorrow));
  const firstSeen = new Map();
  for (const { order, events } of perOrder) {
    const key = customerKeyOf(order);
    if (!key) continue;
    for (const e of events) {
      if (!firstSeen.has(key) || e.ts < firstSeen.get(key)) firstSeen.set(key, e.ts);
    }
  }
  const todayGuests = new Set(todayOrders.map((x) => customerKeyOf(x.order)).filter(Boolean));
  const newGuests = [...todayGuests].filter((k) => firstSeen.get(k) >= today).length;

  const statusCounts = { new: 0, printed: 0, shipping: 0, done: 0 };
  for (const { order } of todayOrders) {
    const status = order.status || 'new';
    if (status in statusCounts) statusCounts[status] += 1;
  }

  // Tỉ lệ chốt: số bình luận có giá hôm nay đã thành món trong đơn. Không có dữ liệu thì không đoán.
  const pricedComments = (Array.isArray(sessions) ? sessions : [])
    .filter((s) => Number(s?.startTs) >= today && Number(s?.startTs) < tomorrow)
    .reduce((sum, s) => sum + (Number(s.priceCount) || 0), 0);
  let closedComments = 0;
  for (const { order } of perOrder) {
    if (order.status === 'cancelled') continue;
    for (const it of Array.isArray(order.items) ? order.items : []) {
      const ts = Number(it?.ts) || Number(order.ts) || 0;
      if (it?.commentId && ts >= today && ts < tomorrow) closedComments += 1;
    }
  }
  const closeRatePct = pricedComments > 0 ? Math.min(100, Math.round((closedComments / pricedComments) * 100)) : null;

  const days = [];
  for (let i = WEEK_DAYS - 1; i >= 0; i--) {
    const start = addDays(today, -i);
    days.push({ label: WEEKDAY[new Date(start).getDay()], amount: revenue(start, addDays(start, 1)), isCurrent: i === 0 });
  }

  const periods = [];
  for (let i = PERIOD_BUCKETS - 1; i >= 0; i--) {
    const end = addDays(tomorrow, -i * PERIOD_BUCKET_DAYS);
    const start = addDays(end, -PERIOD_BUCKET_DAYS);
    const d = new Date(start);
    periods.push({ label: `${pad2(d.getDate())}/${pad2(d.getMonth() + 1)}`, amount: revenue(start, end), isCurrent: i === 0 });
  }

  return {
    todayRevenue,
    yesterdayRevenue,
    todayGrowthPct: growthPct(todayRevenue, yesterdayRevenue),
    monthRevenue,
    prevMonthRevenue,
    monthGrowthPct: growthPct(monthRevenue, prevMonthRevenue),
    monthNumber: month + 1,
    prevMonthNumber: new Date(prevMonthStart).getMonth() + 1,
    todayOrderCount: todayOrders.length,
    todayGuests: todayGuests.size,
    newGuests,
    statusCounts,
    averageOrderValue: todayOrders.length ? Math.round(todayRevenue / todayOrders.length) : 0,
    closeRatePct,
    days,
    periods
  };
}

/**
 * Tính doanh thu chi tiết cho một khoảng ngày bất kỳ [startDay, endDay] (tính cả hai đầu, giờ thiết bị),
 * dùng cho hộp thoại "Doanh thu theo tháng & từng ngày" khi bấm vào thẻ Doanh thu tháng trên Web.
 */
export function computeRangeSales(orders = [], { startTs, endTs, compareStartTs = null, compareEndTs = null, now = Date.now() } = {}) {
  const today = startOfDay(now);
  const rawStart = startOfDay(Number(startTs) || today);
  const rawEnd = startOfDay(Number(endTs) || rawStart);
  const lo = Math.min(rawStart, rawEnd);
  const hi = Math.max(rawStart, rawEnd);
  const clampedHi = Math.min(hi, today);
  const afterHi = addDays(hi, 1);

  const list = (Array.isArray(orders) ? orders : []).filter(Boolean);
  const perOrder = list.flatMap((order) => salesBySession(order).map((events) => ({ order, events })));

  const firstSeen = new Map();
  let earliestTs = null;
  for (const { order, events } of perOrder) {
    const key = customerKeyOf(order);
    for (const e of events) {
      if (earliestTs === null || e.ts < earliestTs) earliestTs = e.ts;
      if (key && (!firstSeen.has(key) || e.ts < firstSeen.get(key))) firstSeen.set(key, e.ts);
    }
  }

  let revenue = 0;
  let prevRevenue = 0;
  let spanDays = 0;
  for (let cur = lo; cur <= hi; cur = addDays(cur, 1)) spanDays += 1;
  const prevLo = compareStartTs !== null ? startOfDay(Number(compareStartTs)) : addDays(lo, -spanDays);
  const prevAfterHi = compareEndTs !== null ? addDays(startOfDay(Number(compareEndTs)), 1) : lo;

  const dayRev = new Map();
  const dayOrders = new Map();
  const dayGuests = new Map();
  const topMap = new Map();
  const rangeGuests = new Set();
  const matchedOrders = [];
  let orderCount = 0;

  for (let idx = 0; idx < perOrder.length; idx += 1) {
    const { order, events } = perOrder[idx];
    const key = customerKeyOf(order);
    const oid = String(order.id || idx);
    let inRangeOrder = false;
    let orderRangeAmt = 0;
    let latestEventTs = 0;

    for (const e of events) {
      if (e.ts >= prevLo && e.ts < prevAfterHi) prevRevenue += e.amount;
      if (e.ts >= lo && e.ts < afterHi) {
        revenue += e.amount;
        orderRangeAmt += e.amount;
        if (e.ts > latestEventTs) latestEventTs = e.ts;
        inRangeOrder = true;
        const d = startOfDay(e.ts);
        dayRev.set(d, (dayRev.get(d) || 0) + e.amount);
        if (!dayOrders.has(d)) dayOrders.set(d, new Set());
        // Các phiên của cùng một đơn gộp có chung oid nhưng là các lượt chốt khác nhau.
        dayOrders.get(d).add(idx);
        if (key) {
          rangeGuests.add(key);
          if (!dayGuests.has(d)) dayGuests.set(d, new Set());
          dayGuests.get(d).add(key);
        }
      }
    }

    if (inRangeOrder) {
      orderCount += 1;
      const displayName = String(order.receiver || order.nickname || order.uniqueId || 'Khách').trim() || 'Khách';
      matchedOrders.push({
        id: String(order.id || ''),
        name: displayName,
        amount: orderRangeAmt,
        latestTs: latestEventTs,
        status: String(order.status || 'new')
      });
      const tKey = key || `order:${oid}`;
      const curTop = topMap.get(tKey) || {
        key: tKey,
        name: displayName,
        uniqueId: String(order.uniqueId || '').trim(),
        total: 0,
        orders: 0
      };
      curTop.total += orderRangeAmt;
      curTop.orders += 1;
      topMap.set(tKey, curTop);
    }
  }

  const dailyRows = [];
  if (clampedHi >= lo) {
    for (let cur = lo; cur <= clampedHi; cur = addDays(cur, 1)) {
      const dt = new Date(cur);
      dailyRows.push({
        dayTs: cur,
        weekday: WEEKDAY[dt.getDay()],
        label: `${pad2(dt.getDate())}/${pad2(dt.getMonth() + 1)}`,
        fullLabel: `${pad2(dt.getDate())}/${pad2(dt.getMonth() + 1)}/${dt.getFullYear()}`,
        revenue: dayRev.get(cur) || 0,
        orders: dayOrders.get(cur)?.size || 0,
        customers: dayGuests.get(cur)?.size || 0
      });
    }
  }
  dailyRows.reverse();

  const daysSold = dailyRows.filter((r) => r.revenue > 0).length;
  const newCustomers = [...rangeGuests].filter((k) => {
    const f = firstSeen.get(k);
    return f != null && f >= lo && f < afterHi;
  }).length;
  const top = [...topMap.values()].sort((a, b) => b.total - a.total);

  matchedOrders.sort((a, b) => b.latestTs - a.latestTs);

  return {
    startTs: lo,
    endTs: hi,
    spanDays,
    revenue,
    prevRevenue,
    growthPct: growthPct(revenue, prevRevenue),
    orders: orderCount,
    customers: rangeGuests.size,
    newCustomers,
    daysSold,
    avgPerSoldDay: daysSold > 0 ? Math.round(revenue / daysSold) : 0,
    dailyRows,
    matchedOrders,
    top,
    firstSaleMonthTs: earliestTs !== null ? new Date(new Date(earliestTs).getFullYear(), new Date(earliestTs).getMonth(), 1).getTime() : null
  };
}
