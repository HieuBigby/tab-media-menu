// Mỗi nguồn âm thanh là một dòng:
//   - Tab Chrome có nhạc/video (đang phát hoặc đã phát dở): mở tab, dừng/phát, tua, bài trước/sau, cửa sổ nổi.
//   - Ứng dụng khác trên Windows: âm lượng, tắt tiếng; dừng/phát, tua và bài trước/sau nếu app hỗ trợ.
//     Danh sách này do chương trình phụ audio-host gửi sang; chưa cài thì phần này không hiện.

const t = (key) => chrome.i18n.getMessage(key);

const ICON_PLAY = '<svg viewBox="0 0 14 14"><path d="M4 2.2v9.6a.6.6 0 0 0 .9.5l7.6-4.8a.6.6 0 0 0 0-1L4.9 1.7a.6.6 0 0 0-.9.5z" fill="currentColor"/></svg>';
const ICON_PAUSE = '<svg viewBox="0 0 14 14"><rect x="3" y="2" width="3" height="10" rx="1" fill="currentColor"/><rect x="8" y="2" width="3" height="10" rx="1" fill="currentColor"/></svg>';
const ICON_SOUND = '<svg viewBox="0 0 24 24"><path d="M4 9.5v5h3.2L12 18.6V5.4L7.2 9.5z" fill="currentColor"/><path d="M15.2 9a4.2 4.2 0 0 1 0 6M17.8 6.4a8 8 0 0 1 0 11.2" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round"/></svg>';
const ICON_MUTED = '<svg viewBox="0 0 24 24"><path d="M4 9.5v5h3.2L12 18.6V5.4L7.2 9.5z" fill="currentColor"/><path d="m15.5 9.5 5 5m0-5-5 5" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round"/></svg>';
const ICON_NEXT = '<svg viewBox="0 0 24 24"><path d="M6 6.3v11.4a.8.8 0 0 0 1.2.7l8.6-5.7a.8.8 0 0 0 0-1.4L7.2 5.6a.8.8 0 0 0-1.2.7z" fill="currentColor"/><rect x="16.6" y="5.5" width="2.2" height="13" rx="1" fill="currentColor"/></svg>';
const ICON_PREVIOUS = ICON_NEXT.replace("<path", '<g transform="matrix(-1 0 0 1 24 0)"><path').replace("</svg>", "</g></svg>");
const ICON_PIP = '<svg viewBox="0 0 24 24"><path d="M20.5 10.5V7a2 2 0 0 0-2-2h-13a2 2 0 0 0-2 2v10a2 2 0 0 0 2 2H10" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round"/><rect x="12.5" y="13" width="9" height="6.5" rx="1.2" fill="currentColor"/></svg>';
const skipIcon = (flip) => `<svg viewBox="0 0 24 24"><g fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"${flip ? ' transform="matrix(-1 0 0 1 24 0)"' : ""}><path d="M12 4.5a8 8 0 1 1-7.7 5.8"/><path d="M12.6 1.6 9.4 4.5l3.2 2.9"/></g><text x="12" y="15.6" font-size="8" font-weight="700" text-anchor="middle" fill="currentColor">10</text></svg>`;

// Chạy bên trong trang (từng khung): làm lệnh nếu có, rồi trả về trạng thái của thẻ <video>/<audio> chính.
// Phải tự đủ, không dùng được biến bên ngoài hàm.
async function mediaAgent(command, value) {
  const all = [...document.querySelectorAll("video, audio")];
  const isPlaying = (m) => !m.paused && !m.ended;
  // Thẻ chính: đang phát và có tiếng > đang phát > thẻ đã chọn lần trước > thẻ dài nhất.
  const score = (m) =>
    (isPlaying(m) ? 4 : 0) + (isPlaying(m) && !m.muted ? 2 : 0) + (m === globalThis.__tabMediaMain ? 1 : 0);
  const used = all.filter((m) => !m.paused || m.currentTime > 0);
  const main = used.sort((a, b) => score(b) - score(a) || (b.duration || 0) - (a.duration || 0))[0];
  if (!main) return null;
  globalThis.__tabMediaMain = main;

  if (command === "pause") all.forEach((m) => m.pause());
  if (command === "play") main.play().catch(() => {});
  if (command === "seek") main.currentTime = value;
  if (command === "skip") main.currentTime = Math.max(0, Math.min(main.duration, main.currentTime + value));
  // Chrome chỉ cho mở cửa sổ nổi khi lệnh đến từ một cú bấm thật trong menu
  const inPip = () => document.pictureInPictureElement === main;
  if (command === "pip") await (inPip() ? document.exitPictureInPicture() : main.requestPictureInPicture()).catch(() => {});

  const meta = navigator.mediaSession?.metadata;
  const width = (a) => parseInt(a.sizes, 10) || 0;
  const art = [...(meta?.artwork || [])].sort((a, b) => width(b) - width(a))[0];
  return {
    playing: isPlaying(main),
    muted: main.muted,
    time: main.currentTime,
    duration: Number.isFinite(main.duration) ? main.duration : 0, // 0 = phát trực tiếp, không tua được
    title: meta?.title || "",
    artist: meta?.artist || "",
    art: art?.src || "",
    canPip: document.pictureInPictureEnabled && main.videoWidth > 0 && !main.disablePictureInPicture,
    inPip: inPip(),
  };
}

// Cũng chạy bên trong trang, nhưng chung môi trường với code của trang (MAIN) để gọi được hàm page-hook.js đã nhớ.
// Trả về trang có bài trước / bài sau hay không.
function trackAgent(command) {
  const actions = globalThis.__tabMediaActions || {};
  const isYouTube = /(^|\.)youtube\.com$/.test(location.hostname);
  const find = (action, selector) => {
    if (typeof actions[action] === "function") return () => { actions[action]({ action }); };
    // Video lẻ trên YouTube không khai báo "bài sau", nhưng nút Next của trình phát vẫn dùng được
    const button = isYouTube && document.querySelector(selector + '[aria-disabled="false"]');
    return button ? () => button.click() : null;
  };
  const previous = find("previoustrack", ".ytp-prev-button");
  const next = find("nexttrack", ".ytp-next-button");
  if (command === "previous") previous?.();
  if (command === "next") next?.();
  return { previous: Boolean(previous), next: Boolean(next) };
}

const wait = (ms) => new Promise((done) => setTimeout(() => done(null), ms));

async function runIn(target, ...args) {
  const frames = await chrome.scripting.executeScript({ target, func: mediaAgent, args });
  return frames.filter((f) => f.result).map((f) => ({ ...f.result, frameId: f.frameId }));
}

async function runTrack(target, command) {
  const frames = await chrome.scripting.executeScript({ target, world: "MAIN", func: trackAgent, args: [command] });
  return frames.filter((f) => f.result?.previous || f.result?.next).map((f) => ({ ...f.result, frameId: f.frameId }));
}

// Ưu tiên khung đang phát, không thì khung nào có nút trước/sau.
const trackFrame = (frames, state) => frames.find((f) => f.frameId === state?.frameId) || frames[0] || null;

// Tab có nhiều khung (video nhúng): lấy khung đang phát có tiếng, rồi tới khung dài nhất.
function mainFrame(frames) {
  const score = (f) => (f.playing ? 2 : 0) + (f.playing && !f.muted ? 1 : 0);
  return frames.sort((a, b) => score(b) - score(a) || b.duration - a.duration)[0] || null;
}

async function findMediaTabs() {
  const tabs = await chrome.tabs.query({});
  const items = await Promise.all(
    tabs.map(async (tab) => {
      if (tab.discarded || !/^(https?|file):/.test(tab.url || "")) return null;
      // state = null: trang không cho chạy script, hoặc phát bằng Web Audio; chỉ hiện nếu đang kêu.
      // Tab đang tải dở có thể trả lời rất lâu: không chờ quá 700 ms.
      const target = { tabId: tab.id, allFrames: true };
      const [state, tracks] = await Promise.all([
        Promise.race([runIn(target).then(mainFrame, () => null), wait(700)]),
        Promise.race([runTrack(target, null).catch(() => null), wait(700)]),
      ]);
      return state || tab.audible ? { tab, state, track: trackFrame(tracks || [], state) } : null;
    })
  );
  // Tab đang phát lên đầu, sau đó tab vừa dùng gần đây.
  return items
    .filter(Boolean)
    .map(tabItem)
    .sort((a, b) => b.view().playing - a.view().playing || (b.tab.lastAccessed || 0) - (a.tab.lastAccessed || 0));
}

// Mọi item đều có: view() = những gì thẻ cần hiện, send(lệnh, giá trị), open() nếu bấm vào thẻ được.
function tabItem({ tab, state, track }) {
  const item = {
    tab,
    state,
    track,
    view() {
      const s = item.state;
      return {
        playing: s ? s.playing : true,
        canToggle: Boolean(s),
        title: s?.title || tab.title || tab.url,
        artist: s?.artist,
        art: s?.art,
        time: s?.time,
        duration: s?.duration || 0,
        canPrevious: Boolean(item.track?.previous),
        canNext: Boolean(item.track?.next),
        canPip: Boolean(s?.canPip),
        inPip: Boolean(s?.inPip),
        icon: /^https?:|^data:/.test(tab.favIconUrl || "") ? tab.favIconUrl : "",
        source: hostOf(tab.url),
      };
    },
    send: (command, value) => sendToTab(item, command, value),
    open: () => openTab(item),
  };
  return item;
}

function appItem(app) {
  const item = {
    app,
    view() {
      const { media, name, icon, active, volume, muted } = item.app;
      return {
        playing: media ? media.playing : active,
        canToggle: Boolean(media?.canToggle),
        title: media?.title || name,
        artist: media?.artist,
        art: media?.art,
        time: media?.time,
        duration: media?.canSeek ? media.duration : 0,
        canPrevious: Boolean(media?.canPrevious),
        canNext: Boolean(media?.canNext),
        icon,
        source: media?.title ? name : t("app"),
        volume,
        muted,
      };
    },
    // Lệnh không có trả lời: đoán trước kết quả cho thẻ đổi ngay, lần hỏi kế tiếp sẽ sửa lại theo thực tế.
    async send(command, value) {
      const { media, id } = item.app;
      if (command === "skip") {
        command = "seek";
        value = Math.max(0, Math.min(media.duration, media.time + value));
      }
      audioHost.post({ cmd: command, id, value });
      if (command === "volume") item.app.volume = value;
      if (command === "mute") item.app.muted = value;
      if (command === "seek") media.time = value;
      if (command === "play" || command === "pause") media.playing = command === "play";
      item.holdUntil = Date.now() + 600; // bỏ qua danh sách đã gửi đi từ trước lệnh này
      item.update();
    },
  };
  return item;
}

// Chương trình phụ trên Windows. Chrome tự chạy khi kết nối và tắt khi menu đóng.
const audioHost = {
  port: null,
  connect(onApps, onUnavailable) {
    // Extension vừa cập nhật mà chưa bấm tải lại thì chưa có quyền nativeMessaging: bỏ qua phần ứng dụng
    if (!chrome.runtime.connectNative) return onUnavailable();
    this.port = chrome.runtime.connectNative("com.tabmediamenu.audio");
    this.port.onMessage.addListener((m) => { if (m.apps) onApps(m.apps); });
    this.port.onDisconnect.addListener(() => {
      void chrome.runtime.lastError; // chưa cài chương trình phụ: menu vẫn dùng được phần tab
      this.port = null;
      onUnavailable();
    });
    this.post({ cmd: "list" });
  },
  post(message) { this.port?.postMessage(message); },
};

// Gửi lệnh rồi cập nhật thẻ theo trạng thái mới.
async function sendToTab(item, command, value) {
  if (command === "previous" || command === "next") {
    if (item.track) await runTrack({ tabId: item.tab.id, frameIds: [item.track.frameId] }, command).catch(() => {});
    return; // tên bài mới và nút còn dùng được: lần cập nhật kế tiếp sẽ thấy
  }
  if (command === null) await refreshTrack(item);
  if (!item.state) return;
  const target = command === "pause"
    ? { tabId: item.tab.id, allFrames: true }
    : { tabId: item.tab.id, frameIds: [item.state.frameId] };
  try {
    const frames = await runIn(target, command, value ?? null);
    const state = frames.find((f) => f.frameId === item.state.frameId);
    if (state) item.state = state;
    item.update();
  } catch { /* tab vừa đóng hoặc đang tải trang khác */ }
}

async function refreshTrack(item) {
  try {
    item.track = trackFrame(await runTrack({ tabId: item.tab.id, allFrames: true }, null), item.state);
    item.update();
  } catch { /* tab vừa đóng hoặc đang tải trang khác */ }
}

// App chỉ phát tiếng (game, Discord…) thì không dừng được: tắt / mở tiếng thay thế.
function toggle(item) {
  const v = item.view();
  if (v.canToggle) return item.send(v.playing ? "pause" : "play");
  if (v.volume !== undefined) return item.send("mute", !v.muted);
}

// Chọn tab trước rồi mới đưa cửa sổ lên: cửa sổ kia được focus là menu tự đóng (sự kiện blur).
async function openTab(item) {
  await chrome.tabs.update(item.tab.id, { active: true });
  await chrome.windows.update(item.tab.windowId, { focused: true });
  window.close();
}

function hostOf(url) {
  try { return new URL(url).hostname.replace(/^www\./, ""); } catch { return ""; }
}

function clock(seconds) {
  const s = Math.floor(seconds), h = Math.floor(s / 3600), m = Math.floor(s / 60) % 60;
  const two = (n) => String(n).padStart(2, "0");
  return h ? `${h}:${two(m)}:${two(s % 60)}` : `${m}:${two(s % 60)}`;
}

function el(tag, cls, text) {
  const e = document.createElement(tag);
  if (cls) e.className = cls;
  if (text !== undefined) e.textContent = text;
  return e;
}

function iconButton(cls, svg, label, onClick) {
  const b = el("button", cls);
  b.innerHTML = svg;
  b.title = label;
  b.setAttribute("aria-label", label);
  b.addEventListener("click", (e) => { e.stopPropagation(); onClick(); });
  return b;
}

function setIcon(btn, svg, label) {
  if (btn.title === label) return;
  btn.title = label;
  btn.setAttribute("aria-label", label);
  btn.innerHTML = svg;
}

// Thanh kéo. set() không làm gì khi đang kéo, để thanh không bị giật về chỗ cũ.
function slider(cls, label, { onInput = () => {}, onChange = () => {}, onStep }) {
  const bar = el("input", cls);
  bar.type = "range";
  bar.min = 0;
  bar.step = "any";
  bar.setAttribute("aria-label", label);
  let dragging = false;
  const paint = () => bar.style.setProperty("--done", `${(bar.value / (bar.max || 1)) * 100}%`);
  bar.addEventListener("input", () => { dragging = true; paint(); onInput(Number(bar.value)); });
  bar.addEventListener("change", async () => { await onChange(Number(bar.value)); dragging = false; });
  // Kéo đi rồi kéo về đúng chỗ cũ thì trình duyệt không báo "change"
  bar.addEventListener("pointerup", () => setTimeout(() => { dragging = false; }, 700));
  bar.addEventListener("click", (e) => e.stopPropagation());
  bar.addEventListener("keydown", (e) => {
    const step = { ArrowLeft: -1, ArrowDown: -1, ArrowRight: 1, ArrowUp: 1 }[e.key];
    if (step) { e.preventDefault(); onStep(step); }
  });
  const set = (value, max) => {
    if (dragging) return false;
    bar.max = max;
    bar.value = value;
    paint();
    return true;
  };
  return { bar, set };
}

// Tạo dòng một lần; item.update() chỉ sửa phần thay đổi.
function createCard(item) {
  const li = el("li", item.open ? "card link" : "card");
  const iconUrl = item.view().icon || "icons/icon32.png";

  // Ảnh bìa; trang không khai báo hoặc ảnh lỗi thì hiện icon
  const art = el("div", "art");
  const cover = el("img");
  cover.alt = "";
  const showIcon = () => { art.classList.add("plain"); cover.src = iconUrl; };
  cover.onerror = () => {
    if (!art.classList.contains("plain")) showIcon();
    else if (!cover.src.endsWith("icons/icon32.png")) cover.src = "icons/icon32.png";
  };
  art.append(cover);
  if (item.number <= 9) art.append(el("span", "key", String(item.number)));

  const text = el("div", "text");
  const title = el("div", "title");
  const meta = el("div", "meta");
  const favicon = el("img");
  favicon.alt = "";
  favicon.onerror = () => { favicon.onerror = null; favicon.src = "icons/icon32.png"; };
  favicon.src = iconUrl;
  const source = el("span", "source");
  const artist = el("span", "artist");
  meta.append(favicon, source, artist);
  text.append(title, meta);

  const buttons = el("div", "buttons");
  const back = iconButton("small on-hover back10", skipIcon(false), t("back10"), () => item.send("skip", -10));
  const forward = iconButton("small on-hover forward10", skipIcon(true), t("forward10"), () => item.send("skip", 10));
  const previous = iconButton("small previous", ICON_PREVIOUS, t("previous"), () => item.send("previous"));
  const next = iconButton("small next", ICON_NEXT, t("next"), () => item.send("next"));
  const pip = iconButton("small pip", "", "", () => item.send("pip"));
  const toggleBtn = iconButton("toggle", "", "", () => toggle(item));
  // Nút dừng/phát luôn ở ngoài cùng, nên thẳng hàng giữa các dòng dù dòng nào thiếu nút
  buttons.append(back, forward, pip, previous, next, toggleBtn);

  // Âm lượng: chỉ ứng dụng ngoài Chrome mới có
  const sound = el("div", "sound");
  const mute = iconButton("small mute", "", "", () => item.send("mute", !item.view().muted));
  const setVolume = (volume) => item.send("volume", Math.max(0, Math.min(1, volume)));
  const level = slider("level", t("volume"), {
    onInput: setVolume,
    onStep: (step) => setVolume(item.view().volume + step * 0.05),
  });
  const percent = el("span", "percent");
  sound.append(mute, level.bar, percent);
  item.setVolume = setVolume;

  const seek = el("div", "seek");
  const now = el("span", "now");
  const total = el("span", "total");
  const bar = slider("bar", t("seek"), {
    onInput: (v) => { now.textContent = clock(v); },
    onChange: (v) => item.send("seek", v),
    onStep: (step) => item.send("skip", step * 5),
  });
  seek.append(now, bar.bar, total);

  let shownArt = null;
  item.update = () => {
    const v = item.view();
    const hasVolume = v.volume !== undefined;
    li.classList.toggle("playing", v.playing);
    li.classList.toggle("muted", Boolean(v.muted));
    title.textContent = title.title = v.title;
    source.textContent = v.source;
    artist.textContent = v.artist || "";

    // Ứng dụng chỉ có tiếng (game, Discord…): không dừng được, chỉ còn phần âm lượng
    const soundOnly = !v.canToggle && hasVolume;
    li.classList.toggle("compact", soundOnly);
    toggleBtn.hidden = soundOnly;
    toggleBtn.disabled = !v.canToggle;
    setIcon(toggleBtn, v.playing ? ICON_PAUSE : ICON_PLAY, v.playing ? t("pause") : t("play"));

    back.hidden = forward.hidden = seek.hidden = !v.duration; // phát trực tiếp: không tua được
    previous.hidden = !v.canPrevious;
    next.hidden = !v.canNext;
    pip.hidden = !v.canPip;
    pip.classList.toggle("on", Boolean(v.inPip));
    setIcon(pip, ICON_PIP, v.inPip ? t("exitPip") : t("pip"));

    sound.hidden = !hasVolume;
    if (hasVolume) {
      level.set(v.volume, 1);
      percent.textContent = `${Math.round(v.volume * 100)}%`;
      setIcon(mute, v.muted ? ICON_MUTED : ICON_SOUND, v.muted ? t("unmute") : t("mute"));
    }

    const artUrl = /^https?:|^data:/.test(v.art || "") ? v.art : "";
    if (artUrl !== shownArt) {
      shownArt = artUrl;
      art.classList.remove("plain");
      if (artUrl) cover.src = artUrl; else showIcon();
    }
    if (v.duration && bar.set(v.time, v.duration)) {
      now.textContent = clock(v.time);
      total.textContent = clock(v.duration);
      bar.bar.setAttribute("aria-valuetext", `${clock(v.time)} / ${clock(v.duration)}`);
    }
  };

  const top = el("div", "top");
  top.append(text, buttons);
  const body = el("div", "body");
  body.append(top, seek, sound);
  li.append(art, body);
  if (item.open) li.addEventListener("click", item.open);
  item.card = li;
  item.update();
  return li;
}

// Bấm bằng chuột xong thì bỏ focus, để bấm phím số sau đó không hiện khung viền
addEventListener("click", (e) => { if (e.detail) document.activeElement.blur(); }, true);

// SoundShortcut.ahk tự mở menu.html#direct khi Chrome không nhận phím tắt: cửa sổ khi đó có cỡ và chỗ mặc định của Chrome.
const openedDirectly = location.hash === "#direct";
let placed = false;

// Lần chỉnh đầu tiên: đặt cửa sổ vào chỗ người dùng để lần trước, chưa có thì giữa màn hình. Sau đó nhớ chỗ mỗi khi bị kéo đi.
async function placeWindow(win, height) {
  placed = true;
  const { position } = await chrome.storage.local.get("position");
  const center = {
    left: Math.round(screen.availLeft + (screen.availWidth - 480) / 2),
    top: Math.round(screen.availTop + (screen.availHeight - height) / 2),
  };
  const move = (place) => chrome.windows.update(win.id, { width: 480, height, ...place });
  const moveToCenter = async () => {
    await move(center);
    await chrome.storage.local.set({ position: center });
  };
  if (!position) await moveToCenter();
  else if (openedDirectly) await move(position).catch(moveToCenter); // chỗ cũ nằm ngoài màn hình
  chrome.windows.onBoundsChanged.addListener((w) => {
    if (w.id === win.id && w.state === "normal") chrome.storage.local.set({ position: { left: w.left, top: w.top } });
  });
}

// Co giãn chiều cao cửa sổ cho vừa danh sách.
async function fitWindow() {
  const win = await chrome.windows.getCurrent();
  const frame = window.outerHeight - window.innerHeight;
  const height = Math.min(document.body.scrollHeight + frame, 720);
  if (!placed) await placeWindow(win, height);
  if (Math.abs(height - win.height) > 4) await chrome.windows.update(win.id, { height });
  if (document.getElementById("look").hidden) await chrome.storage?.local.set({ height }); // background.js mở cửa sổ lần sau với chiều cao này
}

document.documentElement.lang = chrome.i18n.getUILanguage();
document.querySelectorAll("[data-i18n]").forEach((e) => { e.textContent = t(e.dataset.i18n); });

// Bảng chọn màu và nền; setLook ở theme.js
function setUpLook() {
  const panel = document.getElementById("look");
  const button = document.getElementById("lookButton");
  const hue = document.getElementById("hue");
  const themes = [...document.querySelectorAll("#themes button")];
  const swatches = [["green", 165], ["blue", 240], ["purple", 290], ["pink", 0], ["orange", 50], ["yellow", 90]].map(([name, h]) => {
    const b = el("button");
    b.style.setProperty("--h", h);
    b.title = t(name);
    b.setAttribute("aria-label", b.title);
    b.addEventListener("click", () => change({ hue: h }));
    document.getElementById("swatches").append(b);
    return [b, h];
  });
  const change = (changes) => {
    setLook(changes);
    hue.value = look.hue;
    for (const [b, h] of swatches) b.setAttribute("aria-pressed", h === look.hue);
    for (const b of themes) b.setAttribute("aria-pressed", b.dataset.theme === look.theme);
  };
  hue.setAttribute("aria-label", t("anyColor"));
  hue.title = t("anyColor");
  hue.addEventListener("input", () => change({ hue: Number(hue.value) }));
  for (const b of themes) b.addEventListener("click", () => change({ theme: b.dataset.theme }));
  button.title = t("look");
  button.setAttribute("aria-label", button.title);
  button.addEventListener("click", () => {
    panel.hidden = !panel.hidden;
    button.setAttribute("aria-expanded", !panel.hidden);
    fitWindow().catch(() => {});
  });
  change({});
}
setUpLook();

(async () => {
  let items = [];
  let lastNumber = 0;
  const $ = (id) => document.getElementById(id);
  const addCard = (item, list) => {
    item.number = ++lastNumber;
    items.push(item);
    list.append(createCard(item));
  };
  const remove = (item) => {
    item.card.remove();
    items = items.filter((i) => i !== item);
  };
  // Gọi sau mỗi lần danh sách hoặc trạng thái đổi.
  let shownCount = -1;
  const refresh = () => {
    $("pauseAll").disabled = !items.some((i) => i.view().playing && i.view().canToggle);
    const tabs = items.filter((i) => i.tab).length;
    const apps = items.length - tabs;
    $("empty").hidden = tabs > 0;
    $("empty").textContent = t("empty");
    $("tabsTitle").hidden = $("appsTitle").hidden = apps === 0;
    const changed = items.length !== shownCount;
    shownCount = items.length;
    return changed ? fitWindow().catch(() => {}) : undefined;
  };

  const showApps = (apps) => {
    for (const item of items.filter((i) => i.app)) {
      const app = apps.find((a) => a.id === item.app.id);
      if (!app) remove(item); // app đã đóng
      else if (Date.now() > (item.holdUntil || 0)) {
        item.app = app;
        item.update();
      }
    }
    // Chỉ thêm app đang kêu, đang bị tắt tiếng, hoặc có nhạc/video để phát lại. Đã hiện thì giữ tới khi đóng menu.
    apps
      .filter((a) => (a.active || a.muted || a.media) && !items.some((i) => i.app?.id === a.id))
      .sort((a, b) => b.active - a.active)
      .forEach((a) => addCard(appItem(a), $("apps")));
  };

  // Hỏi tab và app cùng lúc, có đủ thì mới hiện. App trả lời chậm quá thì hiện tab trước.
  let ready = false;
  const firstApps = new Promise((done) => {
    audioHost.connect((apps) => {
      if (!ready) return done(apps);
      showApps(apps);
      refresh();
    }, () => done(null));
  });
  const [tabs, apps] = await Promise.all([findMediaTabs(), Promise.race([firstApps, wait(800)])]);
  ready = true;
  tabs.forEach((item) => addCard(item, $("tabs")));
  if (apps) showApps(apps);
  await refresh();
  document.querySelector("main").classList.remove("loading");
  if (openedDirectly) document.title += " ·"; // báo cho SoundShortcut.ahk: đã đúng cỡ và chỗ, hiện cửa sổ được rồi

  $("pauseAll").addEventListener("click", async () => {
    const playing = items.filter((i) => i.view().playing && i.view().canToggle);
    await Promise.all(playing.map((i) => i.send("pause")));
    refresh();
  });

  document.addEventListener("keydown", (e) => {
    if (e.key === "Escape") window.close();
    // Dùng e.code vì khi giữ Shift thì e.key là "!", "@"…
    const n = Number(/^(?:Digit|Numpad)([1-9])$/.exec(e.code)?.[1]);
    const item = items.find((i) => i.number === n);
    if (!item || e.repeat) return;
    if (e.shiftKey) item.open?.(); else toggle(item);
  });

  // Lăn chuột trên dòng của một ứng dụng: âm lượng. Danh sách dài phải cuộn thì lăn chỉ để cuộn.
  // Phải để passive: khi thử với passive: false, Chrome không hề báo cú lăn tới đây.
  addEventListener("wheel", (e) => {
    const item = items.find((i) => i.card.contains(e.target));
    const volume = item?.view().volume;
    if (volume === undefined || !e.deltaY || document.documentElement.scrollHeight > innerHeight) return;
    item.setVolume(volume - Math.sign(e.deltaY) * 0.04);
  }, { passive: true });

  chrome.tabs.onRemoved.addListener((id) => {
    const item = items.find((i) => i.tab?.id === id);
    if (item) remove(item);
    refresh();
  });

  // Menu mở thì cập nhật mỗi giây: thanh tiến độ chạy, bài mới thì đổi tên và ảnh.
  setInterval(async () => {
    audioHost.post({ cmd: "list" });
    await Promise.all(items.filter((i) => i.tab).map((i) => i.send(null)));
    refresh();
  }, 1000);
})();

// Bấm ra ngoài (cửa sổ mất focus) thì tự đóng.
window.addEventListener("blur", () => window.close());
