# Kiểm thử

> Bản mô tả prototype chỉ đọc được giữ làm bằng chứng thiết kế ban đầu. Hiện trạng sau duyệt ngày 24/11/2026: xem [DECISIONS](SUPER_ADMIN_DECISIONS.md), [API](SUPER_ADMIN_API_CONTRACT.md) và [README module](../../super_admin/README.md); các câu “chưa ghi/chưa apply” dưới đây không còn mô tả sandbox hiện tại. Production vẫn chỉ đọc.

Lệnh: `node --test super_admin/test/admin.test.mjs`. Không gọi Firebase thật.

Đã có 13 test: token/thu hồi/locked/allowlist; không login; Owner/Sales bị từ chối; write routes không tồn tại; validate host/origin/store/collection/ID/limit/body/content-type; cursor/tách store; lỗi không lộ secret; rate limit; preview giữ ID/lots/tồn và tạo mới lots rỗng; chặn đổi quy đổi/trùng mã/ẩn/xóa mềm; không đoán numeric field thiếu; input bẩn fail trước read; preview hai chiều; ID collision; stale-read 409; Data Doctor không đoán khi thiếu dữ liệu; không công khai credential nhập nhầm thay Web API key.

Browser: demo login → overview hai store → copy select → BEFORE/AFTER → JSON lots rỗng → kiểm tra viewport 390px và desktop. Chưa kiểm tra live Firebase Auth/ADC hoặc Firestore SDK integration; adapter live phải qua emulator/staging với cả role cho phép và từ chối trước vận hành thực tế. Hiện live không cho emulator env; cần harness injection riêng, không tắt guard.

Giai đoạn ghi phải bổ sung trước phát hành:

- Hai admin/thiết bị cùng sửa; CAS/revision/generation, token revoked giữa preview/apply.
- Crash trước commit, sau commit mất ack, retry cùng operationId, checkpoint giữa các chunk và bảo toàn atomicity trong chunk.
- Đổi đơn có nhiều lô, đơn cọc/nợ/trả/hủy, void payment, phí giao/discount, đơn vị/snapshot và tổng sổ nợ.
- Xóa dữ liệu có dependency; tombstone tới client cũ/SQLite; không khôi phục dữ liệu từ Outbox cũ; không xóa Outbox để che lỗi.
- Copy SKU trùng, create với stock 0, update giữ lô/ID/history, đổi đơn vị bị chặn, hai chiều, >100 hàng, resume, undo sau giao dịch mới bị từ chối.
- Backup checksum/completeness, staging restore, selective restore xung đột; Auth/ảnh/Outbox không bị tuyên bố đã backup nếu chưa có.
- XSS/CSRF/payload sửa/hash giả/body lớn/rate/permission; audit không sửa/xóa được qua console.

Không chạy lại toàn Flutter suite chỉ vì thêm website độc lập. Phần UI/UX Flutter trước đó vẫn là việc đang dở, không lấy kết quả Node này để nghiệm thu Flutter.
