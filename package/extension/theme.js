// Màu và nền do người dùng chọn. Chạy trong <head>, trước khi vẽ, nên dùng localStorage (đọc được ngay) để khỏi nháy.
const look = {
  hue: Number(localStorage.getItem("hue") ?? 165),
  theme: localStorage.getItem("theme") ?? "system", // system | light | dark
};

function setLook(changes) {
  Object.assign(look, changes);
  for (const key in changes) localStorage.setItem(key, changes[key]);
  const root = document.documentElement.style;
  root.setProperty("--hue", look.hue);
  root.colorScheme = look.theme === "system" ? "light dark" : look.theme;
}
setLook({});
