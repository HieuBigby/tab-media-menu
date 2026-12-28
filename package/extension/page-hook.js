// Chạy trong mọi trang, trước code của trang: nhớ lại hàm "bài trước / bài sau" mà trang khai báo với trình duyệt
// (phím media trên bàn phím cũng dùng hàm này), để menu gọi được. Không đọc hay gửi gì khác.
(() => {
  if (!globalThis.MediaSession || globalThis.__tabMediaActions) return;
  const actions = {};
  Object.defineProperty(globalThis, "__tabMediaActions", { value: actions });
  const original = MediaSession.prototype.setActionHandler;
  MediaSession.prototype.setActionHandler = function setActionHandler(action, handler) {
    const result = original.apply(this, arguments);
    if (action === "previoustrack" || action === "nexttrack") actions[action] = handler;
    return result;
  };
})();
