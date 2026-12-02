# Tiến độ triển khai Super Admin — 24/11/2026

Thiết kế DEMO đã được người dùng duyệt; không mở lại phần chỉ đọc đã hoàn thành.

1. Đã có command boundary tái dùng domain Dart, preview/before-after/hash, CAS/idempotency và commit receipt/audit/checkpoint trong DEMO/Emulator.
2. Đã nối UI: CRUD danh mục an toàn, nhập/điều chỉnh lô, chỉnh hóa đơn theo chứng từ thay thế, thu tiền/công nợ, khách/giao hàng/lương, JSON allowlist và Data Doctor.
3. Đã có backup checksum/import/selective/full restore có CAS, undo có đối chiếu row/meta; copy catalogue hai chiều với chunk/resume/retry/rollback.
4. Kiểm thử Node/domain, Auth + Firestore Emulator, hai client, browser responsive và regression Flutter. Kết quả cuối ghi ở PROJECT_STATUS, không lấy test prototype thay kết quả mới.
5. Chưa đưa production: IAM/UID/HTTPS/retention và diễn tập staging cần chốt. Hard-delete thật cần thiết kế tombstone/client cache/Outbox tương thích, có thể cần migration được duyệt. Không tự mở ghi, deploy hoặc push.

Điểm tiếp tục: đọc PROJECT_STATUS, DECISIONS và README module; sửa lỗi có bằng chứng trước. Không viết lại hệ thống, không gọi Firebase thật để nghiệm thu, không nâng SDK/DB hoặc tạo build setup. Những mở rộng như Auth admin, telemetry, Excel, chuyển tồn chỉ làm khi người dùng giao phạm vi riêng.
