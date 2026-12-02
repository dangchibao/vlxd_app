# Super Admin

Chạy từ thư mục dự án bằng `node tools/vlxd.mjs preview-admin` và mở [Super Admin local](http://127.0.0.1:8808/). Tài khoản mẫu hiện trong terminal. Firebase Emulator tạo dữ liệu mẫu cho cả Bảy Hải và Hai Sóc mỗi phiên.

- `integration/` chứa gateway, UI dùng chung và server local. `integration/BUILD_DOMAIN.mjs` biên dịch nghiệp vụ Dart từ `lib/domain/`.
- `super_admin/` chứa backend và kiểm thử đơn vị. `cloud/` chứa Worker hợp nhất. `online/` chứa Worker tương thích, có kiểm tra bundle bằng `node super_admin/online/BUILD.mjs --verify`.
- `migration/` lưu quy trình chuẩn bị và đối chiếu Rules/đồng bộ. Xem [quyết định phát hành](../docs/super_admin/SUPER_ADMIN_DECISIONS.md) trước khi dùng.

Dùng `node tools/vlxd.mjs test-admin` để chạy các bộ Node và Emulator. Cấu hình review dùng `RELEASE_READY=false`. Bản Cloudflare bundle để review có thể tạo bằng `node super_admin/cloud/BUILD.mjs`.
