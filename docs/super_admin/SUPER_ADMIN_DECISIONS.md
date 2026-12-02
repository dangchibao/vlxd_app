# Quyết định Super Admin — 24/11/2026

Người dùng đã nghiệm thu giao diện DEMO và duyệt triển khai đầy đủ chức năng đã thống nhất trong môi trường thử. Phê duyệt mới thay thế các điểm dừng xin duyệt từng command ở prototype đầu, **không** cấp quyền ghi dữ liệu thật, migration, billing hoặc deploy.

| Phạm vi | Quyết định / hiện trạng |
| --- | --- |
| Kiến trúc | Giữ console Node loopback riêng, tái dùng domain Dart qua stdin/stdout; không đổi ứng dụng 1.0.12 |
| Ghi dữ liệu | DEMO bền vững local và Emulator cố định demo-vlxd-superadmin; production adapter chỉ đọc |
| Mutation | Preview immutable + digest + lý do + reauth 5 phút; CAS revision/generation/row + idempotency + receipt/audit/backup atomic |
| Hóa đơn/tài chính | Correction/reversal/replacement giữ chứng từ gốc; không sửa raw total/paid hoặc đoán đơn vị |
| Copy | Catalogue hai chiều, không chuyển tồn/lịch sử; checkpoint + retry + rollback chunk từ cuối |
| Hard-delete | Chỉ sandbox, hàng/khách không dependency; tài chính có chứng từ giữ lịch sử. Production chờ client deletion gate |
| Backup/undo | Before/after giữ cùng plan trước commit; backup đầy đủ có checksum; undo có CAS; không restore đè giao dịch mới |
| Data Doctor | Phân tích invariant và đối chiếu lượng giữ; không tự dựng tiền/lô thiếu hoặc xóa lịch sử |
| Security | UID allowlist server, revoked/disabled mỗi request; role Owner/Sales không cấp quyền hệ thống |
| Đồng bộ | Chặn xung đột server; không có telemetry/điều khiển Outbox offline từ xa |

Không có migration, Rules deployment, Hosting deployment hoặc cấp UID production trong lượt này. Supplemental collections `superAdminSandbox*` chỉ tồn tại trong Emulator. Chuyển vào vận hành thật cần review IAM/HTTPS/backup/retention và khả năng đọc client cũ, kiểm thử staging, rồi duyệt bản production cụ thể.

[Cách chạy, chức năng và giới hạn](../../super_admin/README.md) · [Tiến độ và bằng chứng](../../PROJECT_STATUS.md) · [API](SUPER_ADMIN_API_CONTRACT.md).
