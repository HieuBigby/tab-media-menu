# Tab Media Menu

Dừng/phát nhạc từng tab Chrome và chỉnh âm lượng bằng phím tắt, không cần mở Chrome lên (Windows).

- **Win + Alt + Q**: mở menu các tab có nhạc: bấm vào tên để mở tab đó (Shift + 1–9), bấm nút ▶ hoặc số 1–9 để dừng/phát. Kéo hoặc bấm trên thanh thời gian để tua, hoặc rê chuột vào dòng để bấm ±10 giây (trừ phát trực tiếp). Nút bảng màu ở góc trên: đổi màu, nền sáng / tối. Trang có hỗ trợ thì có thêm nút bài trước / bài sau và cửa sổ nổi (picture-in-picture). Menu mở tới khi bấm ra ngoài hoặc Esc, và nhớ chỗ bạn kéo tới. **Win + Alt + W / S**: tăng / giảm âm lượng.
- Cùng menu đó có phần **Ứng dụng khác**: âm lượng và tắt tiếng riêng cho từng app Windows đang kêu (game, Discord…), kéo thanh loa hoặc lăn chuột trên dòng để chỉnh; app có báo cho Windows (mpv, Spotify…) thì dừng/phát, tua, chuyển bài được. Chrome phải đang mở.
- Icon nốt nhạc ở khay hệ thống: nháy đúp để bật/tắt phím tắt; chuột phải để đổi cả ba phím trên (**Đổi phím tắt…**, lưu ở `hotkeys.ini` trong thư mục cài, cập nhật không mất), chọn khởi động cùng Windows, kiểm tra cập nhật, gỡ, thoát.
- Lỡ thoát app thì nháy đúp `TabMediaMenu.lnk` trong thư mục cài để bật lại.

## Cài

1. Nháy đúp `package\Setup.cmd` (máy khác: chép `tab-media-menu.zip`, giải nén rồi nháy đúp file đó). Trình cài hỏi chỗ cài, mặc định là `%USERPROFILE%\Tools\TabMediaMenu`; chạy lại rồi chọn chỗ khác thì nó dọn bản ở chỗ cũ.
2. Ở `chrome://extensions`: bật Developer mode → Load unpacked → chọn thư mục `extension` trong chỗ cài (đường dẫn đã chép sẵn vào clipboard).

Không phải đặt phím trong Chrome: Win + Alt + Q báo thẳng cho extension qua chương trình phụ.

## Cập nhật

Chuột phải vào icon → **Kiểm tra cập nhật…**. Có bản mới thì app hỏi, tải `tab-media-menu.zip` từ nhánh `main` của repo này rồi tự cài. Chỗ cài, phím tắt đã đổi và lựa chọn khởi động cùng Windows giữ nguyên; extension tự tải lại trong khoảng một phút.

Ra bản mới: tăng `version` trong `package/extension/manifest.json`, tạo lại zip (xem dưới), rồi push cả hai lên `main`.

## Gỡ

Chuột phải vào icon → Gỡ cài đặt…, hoặc Settings → Apps. Sau đó bấm Remove trên thẻ extension trong Chrome.

## Sửa

- `package/audio-host/`: chương trình phụ đọc âm thanh của Windows (C#). Trình cài biên dịch nó trên từng máy bằng `csc.exe` có sẵn trong Windows, rồi đăng ký với Chrome (native messaging, chỉ extension này gọi được). Extension bật nó cùng Chrome để chờ Win + Alt + Q (sự kiện Windows `Local\TabMediaMenu.Open`), và thêm một lần mỗi khi menu mở để đọc âm thanh. Không biên dịch được thì script quay về gửi Ctrl+Shift+9, phím tắt Global của extension; Chrome cũng không nhận phím đó thì mở thẳng `menu.html` bằng dòng lệnh.
- `package/` là bản gốc; bản đang chạy nằm ở thư mục cài. Sửa xong chạy lại `Setup.cmd` (hoặc `install.ps1 -Startup yes -NoChrome` để khỏi hỏi; `-Dest <thư mục>` để chỉ định chỗ cài);
  nếu sửa extension thì bấm thêm nút tải lại (↻) ở `chrome://extensions`. Tab mở sẵn từ trước cần tải lại thì mới có nút bài trước / bài sau (`page-hook.js` phải chạy trước code của trang).
- File `.ps1` và `.ahk` lưu UTF-8 có BOM (Windows PowerShell 5.1 cần).
- Tạo lại zip:
  `Compress-Archive -Path .\package\* -DestinationPath .\tab-media-menu.zip -Force`
