# Quản trị quyền cửa hàng qua REST/IAM — candidate

RELEASE_READY=false. Bản này kế thừa bộ Tổng hợp chuẩn bị phát hành. Không deploy.

- Bổ sung adapter dùng cùng REST engine cho quyền hồ sơ **đã tồn tại** ở `users` (Bảy Hải) và `stores/hai-soc/members` (Hai Sóc). Không tạo tài khoản Firebase Auth, không đặt lại mật khẩu, không thu hồi phiên toàn hệ thống, không yêu cầu cấp IAM bổ sung.
- Lưu bản xem trước bền vững phía server; kiểm tra actor, digest, lý do, xác nhận, hạn 5 phút; retry đúng giao dịch trả lại receipt. Khi ghi, đọc danh sách chủ cửa hàng và marker rollout (nhánh production) trong transaction, cập nhật theo mask ba trường displayName/role/active, lưu receipt và nhật ký accountAudit cùng commit. Không thay mustChangePassword hoặc trường khác; không cho sửa hai UID quản trị hệ thống, chính mình hoặc khóa chủ hoạt động cuối cùng.
- Chế độ UI iam-existing chỉ hiển thị sửa hồ sơ có sẵn, không hiển thị tạo/cấp quyền mới. Giữ nguyên adapter Emulator cũ. Chưa dùng với Cloudflare/Firebase thật.
- 21/21 bài test Node tập trung đạt với HTTP mô phỏng, gồm 3 bài mới. Chưa chạy Emulator thật cho adapter quyền mới, chưa test production branch, Dart/Flutter/bundle Cloudflare mới hoặc Chromium. Kiểm thử mô phỏng không chứng minh hành vi cạnh tranh thật của Firestore.
- Giới hạn hiện tại: tối đa 200 hồ sơ/cửa hàng, 500 lịch sử trước khi yêu cầu phân trang bổ sung. Chưa hoàn thiện quyền Auth, nghiệp vụ còn thiếu và rollout thiết bị; chưa phát hành. Không đổi mật khẩu, Rules, dữ liệu thật, Cloudflare hay app đang kinh doanh.
