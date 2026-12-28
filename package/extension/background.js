// Mở (hoặc đưa lên trước) cửa sổ menu khi bấm phím tắt hoặc bấm biểu tượng extension.
let menuWindowId = null;

async function openMenu() {
  if (menuWindowId !== null) {
    try {
      await chrome.windows.update(menuWindowId, { focused: true });
      return;
    } catch {
      menuWindowId = null; // cửa sổ đã bị đóng
    }
  }
  // Mở đúng chiều cao và chỗ của lần trước (menu.js lưu lại) để cửa sổ không phải co giãn hay nhảy sau khi hiện
  const { height = 420, position } = await chrome.storage.local.get(["height", "position"]);
  const create = (place) => chrome.windows.create({
    url: "menu.html",
    type: "popup",
    width: 480,
    height,
    focused: true,
    ...place,
  });
  const win = await create(position).catch(async () => {
    await chrome.storage.local.remove("position"); // chỗ cũ nằm ngoài màn hình (đã rút màn hình phụ): menu.js đưa về giữa
    return create();
  });
  menuWindowId = win.id;
}

chrome.windows.onRemoved.addListener((id) => {
  if (id === menuWindowId) menuWindowId = null;
});

chrome.commands.onCommand.addListener((command) => {
  if (command === "open-menu") openMenu();
});

// Win+Alt+Q (SoundShortcut.ahk) báo qua chương trình phụ, nên không cần đặt phím tắt trong Chrome.
// Kết nối đang mở giữ cho service worker này sống. Mất kết nối thì nối lại ở lần đổi tab tới, hoặc sau 1 phút.
// Phím Ctrl+Shift+9 trong manifest là đường dự phòng khi không có chương trình phụ.
let hostPort = null;

function connectHost() {
  if (hostPort || !chrome.runtime.connectNative) return;
  const port = hostPort = chrome.runtime.connectNative("com.tabmediamenu.audio");
  port.onMessage.addListener((m) => { if (m.open) openMenu(); });
  port.onDisconnect.addListener(() => {
    void chrome.runtime.lastError; // chưa cài chương trình phụ, hoặc trình cài đang thay file
    hostPort = null;
    chrome.alarms.create("connect-host", { delayInMinutes: 1 });
    setTimeout(reloadIfUpdated, 5000);
  });
  port.postMessage({ cmd: "listen" });
}

// Trình cài vừa chép bản mới (nó tắt chương trình phụ nên kết nối bị ngắt): tự tải lại, khỏi bấm ↻ ở chrome://extensions.
// Extension nạp từ thư mục nên fetch đọc đúng file đang có trên đĩa.
async function reloadIfUpdated() {
  try {
    const { version } = await (await fetch(chrome.runtime.getURL("manifest.json"), { cache: "no-store" })).json();
    if (version !== chrome.runtime.getManifest().version) chrome.runtime.reload();
  } catch { /* đang chép dở: lần kiểm tra sau sẽ thấy */ }
}

chrome.runtime.onStartup.addListener(connectHost);
chrome.runtime.onInstalled.addListener(connectHost);
chrome.tabs.onActivated.addListener(connectHost);
chrome.tabs.onUpdated.addListener(connectHost);
chrome.alarms.onAlarm.addListener(async () => { await reloadIfUpdated(); connectHost(); });
connectHost();

chrome.action.onClicked.addListener(() => openMenu());
