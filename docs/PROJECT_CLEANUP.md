# Dọn dự án VLXD — 29/11/2026

## Cấu trúc và bảo toàn

Flutter tiếp tục dùng `lib/`, `assets/`, các thư mục nền tảng, `test/` và `integration_test/`. Trước đây Super Admin tích hợp nằm sâu trong gói One Run, bên cạnh backend cũ ở thư mục gốc. Nguồn tích hợp hiện ở `super_admin/`, gồm backend, gateway, UI, Worker và các bài kiểm thử đi cùng. Worker hợp nhất và Worker tương thích có entrypoint và test riêng.

ZIP, bộ cài cũ, overlay UI, backend cũ, bản vá đã áp dụng và các bundle review dư được chuyển sang D:/app/vlxd_archive/2026-11-29-consolidation. Kiểm tra được bằng từng dòng trong `moves.jsonl`. Patch epoch cũ có bản trùng khớp SHA-256 cho model và test trong App. Các bản cập nhật mới hơn còn ở luồng App hiện tại, đã đối chiếu bằng hồi quy. Giữ các cấu hình Firebase và Flutter, trình build production có chốt, các tài liệu còn liên kết, cache SDK/dependency, build V9 và build đang có tiến trình sử dụng.

Điểm chạy thống nhất là `node tools/vlxd.mjs`. Hai script staging đã dùng vị trí nguồn mới. Build Worker tương thích phát hiện bundle cũ lệch với các module nguồn. Đã tái sinh bundle từ script hiện có và kiểm tra lại theo byte. Khối lệnh trong Dart bridge chỉ thay cấu trúc cú pháp để qua analyzer khi đưa vào thư mục chuẩn.

## Rollback

1. Đóng hai server thử của lượt này nếu cần khôi phục đường dẫn đang được chúng dùng. Tạm lưu riêng các thay đổi phát sinh sau lượt dọn.
2. Dùng `moves.jsonl` từ dưới lên. Mỗi dòng có `original` và `location`. Chuyển mục từ `location` về `original` khi đích còn trống. Nếu có file mới trùng tên, chuyển file mới sang thư mục tạm trước.
3. Bản trước chỉnh sửa nằm trong `checkpoint/config` và `checkpoint/active-admin`. Vị trí trong `active-admin` tính từ gốc thư mục nguồn Super Admin. `online/worker-before.js` là bản gốc của `online/public/_worker.js`. Danh mục Git gồm HEAD, status, diff working tree và diff index. Dùng để đối chiếu thay đổi sẵn có trước lượt dọn.

## Kiểm tra

Các log `.qa/cleanup/` và `.qa/checks/` ghi kết quả của lượt này. Các kết quả V9 trước dọn ở [kiểm toán V9](V9_AUDIT.md).

| Kiểm tra | Kết quả sau dọn |
| --- | --- |
| Flutter | Analyze sạch và 368/368 bài đạt, bằng mốc V9. |
| Super Admin | 208/208 ca Node. 6/6 ca Emulator gồm SDK, gateway, vòng đời Auth, hai bộ epoch và Worker. |
| Rules và sao lưu | 21/21 ca, gồm lượt sao lưu và khôi phục dữ liệu mẫu. Kiểm tra SHA-256 của bản sao riêng từ preview cũng đạt. |
| Web/PWA | Build release DEMO thành công. Edge xác minh cache và 24 ảnh có 0 pixel khác so với mốc V9 ở 390×844 và 1366×768. |
| Super Admin local | Edge đăng nhập Firebase Emulator và tải tổng quan Bảy Hải, Hai Sóc. Dart biên dịch JS trùng SHA-256 bản V9. |

Ca SDK từng đòi xóa hẳn sản phẩm mới sau hoàn tác sao chép. Đã cập nhật kiểm thử theo quyết định giữ bản ghi để đồng bộ. Ca chạy thật giờ kiểm tra bản ghi tồn tại với trạng thái đã ẩn, không có lô tồn và giữ các kiểm tra trước đó về số lượng, giá, chống ghi trùng và khôi phục. Các bộ Emulator chạy lần lượt để tránh tranh cổng hub/log.

[Web/PWA local](http://127.0.0.1:7368/) · [Super Admin local](http://127.0.0.1:8808/)

Kiểm kê thư mục dự án, bỏ qua .git và junction, tính cả build/cache và log tại lúc đo. Từ **22,768 file, 6,256 thư mục, 6.94 GB** xuống **18,287 file, 4,926 thư mục, 4.59 GB** sau khi tạo build Web. Danh mục có **149 mục di chuyển**. Archive cùng ổ D: nên dung lượng workspace giảm, dung lượng trống của ổ không tăng tương ứng.
