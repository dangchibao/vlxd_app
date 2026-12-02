# VLXD Hai Sóc – Bảy Hải

Quản lý bán hàng, sản phẩm/lô kho, công nợ, giao hàng, hóa đơn PDF và tài khoản. Chọn cửa hàng trước đăng nhập; dữ liệu hai cửa hàng tách riêng.

Đọc [PROJECT_STATUS.md](PROJECT_STATUS.md) để xem kết quả kiểm tra và phần chờ duyệt; [AGENTS.md](AGENTS.md) là quy tắc phát triển.

[Super Admin](super_admin/README.md) có server thử trên Firebase Emulator. Xem [quyết định phát hành](docs/super_admin/SUPER_ADMIN_DECISIONS.md) trước khi thao tác với môi trường thật.

## Công nghệ và offline

Flutter/Dart + GetX, Firebase Authentication và Cloud Firestore. Drift/SQLite lưu giỏ nháp, cache theo tài khoản và Outbox. Firestore xác nhận chứng từ chính thức; bán hàng, nhập kho và thu nợ có luồng Outbox. Không phải mọi thao tác đều ghi được offline.

Tự đồng bộ kiểm tra mỗi 20 giây khi ứng dụng đang mở, có phiên hợp lệ và xác minh được máy chủ. Lỗi/xung đột cần đối chiếu; không chạy khi đóng app.

Bảy Hải dùng `stores/bay-hai` và hồ sơ `users/{uid}`; Hai Sóc dùng `stores/hai-soc` và `stores/hai-soc/members/{uid}`. Local DB tách theo cửa hàng/generation. Mật khẩu thuộc Firebase Auth, không đặt trong source.

## Chạy local bằng VS Code

Mở thư mục chứa `pubspec.yaml` và chạy trong terminal. Cần Flutter/Dart theo lockfile, Node 22+, JDK 21 và Firebase CLI/Emulator đã cài để chạy Super Admin và Rules. Nếu máy mới cần tải dependency Flutter, dùng `flutter pub get` hoặc `flutter pub get --offline` khi cache đã đủ.

| Lệnh | Kết quả |
| --- | --- |
| `node tools/vlxd.mjs build-web` | Build Web DEMO vào `build/cleanup-web` |
| `node tools/vlxd.mjs preview-web` | Mở [Web/PWA dữ liệu mẫu](http://127.0.0.1:7368/) |
| `node tools/vlxd.mjs preview-admin` | Mở [Super Admin dữ liệu mẫu](http://127.0.0.1:8808/), thông tin đăng nhập thử in trên terminal |
| `node tools/vlxd.mjs test-app` | Flutter analyze và toàn bộ Flutter test |
| `node tools/vlxd.mjs test-admin` | Node, Worker và các ca Super Admin qua Emulator |
| `node tools/vlxd.mjs test-emulator` | Các ca tích hợp Emulator và Rules |
| `node tools/vlxd.mjs emulator` | Chạy Auth/Firestore loopback thuộc project demo |
| `node tools/vlxd.mjs verify` | Các bộ App, Super Admin và Rules |
| `node tools/vlxd.mjs backup bay-hai D:/app/vlxd_archive/bay-hai-demo.json` | Sao lưu dữ liệu mẫu của preview Super Admin khi đã đặt `FIRESTORE_EMULATOR_HOST=127.0.0.1:8080` |
| `node tools/vlxd.mjs verify-backup D:/app/vlxd_archive/bay-hai-demo.json` | Kiểm tra nội dung và SHA-256 bản sao |
| `node tools/vlxd.mjs build-windows` | Build DEMO Windows khi đã đến lượt nghiệm thu native |

Chạy kiểm thử Emulator và preview Super Admin lần lượt vì dùng chung cổng 8080/9099. Dùng Ctrl+C để đóng preview. Biến `VLXD_FLUTTER_ROOT`, `JAVA_HOME` và `VLXD_FIREBASE_CLI` dùng để chỉ đến bộ công cụ sẵn có trên máy. Log tại `.qa/checks/`.

## Bản đồ mã nguồn

| Đường dẫn | Vai trò |
| --- | --- |
| `lib/` | Flutter App. UI trong `ui/`, nghiệp vụ trong `domain/`, Firestore/SQLite/Outbox trong `data/` |
| `assets/`, `android/`, `ios/`, `macos/`, `web/`, `windows/` | Tài nguyên và cấu hình nền tảng |
| `super_admin/` | Nguồn Super Admin duy nhất. Gateway và UI trong `integration/`, backend trong `super_admin/`, Worker trong `cloud/` và `online/` |
| `test/`, `integration_test/` | Kiểm thử Flutter |
| `tools/` | Điều phối local, kiểm thử Rules và công cụ vận hành |
| `docs/`, `design/` | Tài liệu thiết kế, tiến độ và nghiệm thu |

Giữ `app_database.g.dart` trong mã nguồn. Xem [báo cáo dọn dự án](docs/PROJECT_CLEANUP.md) để tra vị trí các bộ cài, patch và bản nguồn đã lưu trữ.

## Build, phát hành và dọn cache

- `tools/build-web-offline.ps1` tạo Web có manifest/cache offline. Bản production mặc định không tự gửi Outbox. Sau khi kiểm kê hàng đợi trên thiết bị, dùng `tools/build-production-autosync.ps1` nếu cần bật tự gửi.
- `-RunBrowserQa` cần script QA riêng không có trong Git; thiếu script thì dừng ngay. Dùng integration test đã có thay thế.
- Build native release sau integration cần Flutter tái tạo plugin registrant; không dùng `--no-pub` cho lượt build đó, không sửa generated registrant bằng tay.
- Windows phải phân phối cả Release gồm DLL/data. Android đang ký debug, chưa phải gói ký Play Store.
- `.firebaserc` mặc định đang trỏ `open-loyalty-app`, khác project ứng dụng. Chưa tự đổi project ID. Lệnh Firebase cho app phải ghi rõ `--project vlxd-bay-hai`; deploy Rules/Hosting cần duyệt riêng cho bản sắp triển khai.
- PDF còn tải font qua PdfGoogleFonts; lần in đầu offline, máy in KV804 và điện thoại thật chưa được nghiệm thu ở lượt này.
- `flutter clean` dọn cache/đầu ra build, sau đó chạy `flutter pub get`. Không xóa DB người dùng, Outbox, backup hoặc bộ cài để chữa lỗi đồng bộ.
