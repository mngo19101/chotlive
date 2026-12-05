/**
 * Đếm kết nối WebSocket chưa đăng nhập. Ai trên Internet cũng mở được loại kết nối này, nên mỗi IP và cả server
 * chỉ giữ được một số chỗ. App iPhone/Android luôn nối kèm token nên không bị tính; chỉ trang đăng nhập web dùng.
 */
export function createGuestSlots({ perIp, total }) {
  const byIp = new Map();
  let count = 0;
  return {
    get count() {
      return count;
    },
    countFor(ip) {
      return byIp.get(ip) || 0;
    },
    /** Giữ một chỗ cho IP này. null khi IP hoặc cả server đã đủ chỗ. Gọi hàm trả về để trả chỗ (gọi lại không sao). */
    hold(ip) {
      const n = byIp.get(ip) || 0;
      if (count >= total || n >= perIp) return null;
      byIp.set(ip, n + 1);
      count++;
      let held = true;
      return () => {
        if (!held) return;
        held = false;
        count--;
        const left = (byIp.get(ip) || 1) - 1;
        if (left > 0) byIp.set(ip, left);
        else byIp.delete(ip);
      };
    }
  };
}
