/**
 * Nháp app đẩy mà shop lại duyệt thẳng trên viettelpost.vn / app Viettel Post: vận đơn mang đúng mã nháp.
 * Máy chủ gắn mã đó vào các đơn đang giữ nháp và chuyển Đang giao, ở ba lúc:
 * - webhook Viettel Post báo mã đó (routes/vtp.js);
 * - iPhone vừa gửi mã nháp lên mà sổ vận đơn đã có bản tin của mã đó từ trước (đẩy nháp lúc mất mạng rồi duyệt ngay);
 * - máy chủ khởi động lại.
 */
import * as sqlite from '../db.js';
import * as vtp from '../vtp.js';
import { db } from './database.js';

/** Bản tin Viettel Post dựng lại từ dòng sổ vận đơn. */
const eventFromJournal = (code, row) => ({
  code,
  status: Number(row.status),
  statusName: row.statusName || '',
  at: '',
  note: '',
  location: '',
  fee: Number(row.fee) || 0,
  cod: row.cod ?? null
});

/** Có đơn nào đang giữ nháp chưa thành vận đơn không (để khỏi tra sổ khi không cần). */
export const hasOpenDrafts = (st) => (st?.orders || []).some((o) => o?.ship?.draftCode && !o.ship.vtpCode && o.status !== 'cancelled');

/**
 * Gọi trong mutateState: nháp nào sổ vận đơn đã có bản tin còn sống (trạng thái dương, chưa huỷ) thì gắn ngay.
 * Trả về [{ code, ids, cod }] để ghi sổ bằng `recordAdoptedDrafts` sau khi mutateState xong.
 */
export function adoptJournaledDrafts(userId, st) {
  const out = [];
  const codes = new Set(
    (st.orders || []).filter((o) => o?.ship?.draftCode && !o.ship.vtpCode && o.status !== 'cancelled').map((o) => o.ship.draftCode)
  );
  for (const code of codes) {
    const row = sqlite.getWaybill(db, userId, code);
    if (!row || !(Number(row.status) > 0)) continue;
    const ev = eventFromJournal(code, row);
    const ids = vtp.adoptApprovedDraft(st, ev);
    if (ids.length) out.push({ code, ids, cod: ev.cod });
  }
  return out;
}

/** Ghi sổ vận đơn cho các nháp vừa gắn: mã từng "unmatched" (bản tin về trước khi biết nháp) nay đã có đơn. */
export function recordAdoptedDrafts(userId, list) {
  for (const { code, ids, cod } of list) {
    try {
      const row = sqlite.getWaybill(db, userId, code);
      const set = { orderIds: ids, ref: 'duyệt nháp trên Viettel Post' };
      if (!row) Object.assign(set, { source: 'draft', state: 'created' });
      else if (row.state === 'unmatched') set.state = 'created';
      if (cod != null && !row?.cod) set.cod = cod;
      sqlite.recordWaybill(db, userId, code, set);
    } catch (e) {
      console.warn(`[vtp] Không ghi được sổ vận đơn ${code}:`, e.message);
    }
    console.log(`[vtp] nháp ${code} đã duyệt trên Viettel Post → ${ids.length} đơn sang Đang giao`);
  }
}
