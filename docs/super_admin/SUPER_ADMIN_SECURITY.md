# Bảo mật và quyền

> Bản mô tả prototype chỉ đọc được giữ làm bằng chứng thiết kế ban đầu. Hiện trạng sau duyệt ngày 24/11/2026: xem [DECISIONS](SUPER_ADMIN_DECISIONS.md), [API](SUPER_ADMIN_API_CONTRACT.md) và [README module](../../super_admin/README.md); các câu “chưa ghi/chưa apply” dưới đây không còn mô tả sandbox hiện tại. Production vẫn chỉ đọc.

| Người gọi | Đọc console | Preview copy | Ghi/xóa console hiện tại |
| --- | --- | --- | --- |
| Chưa đăng nhập / token giả/hết hạn/thu hồi | Không | Không | Không |
| Owner/Sales ngoài allowlist | Không | Không | Không |
| UID allowlist nhưng Auth bị khóa | Không | Không | Không |
| UID allowlist, token hợp lệ và tài khoản mở | Có | Có | Không |
| Demo local | Chỉ fixture | Chỉ fixture | Không |

`systemAuthenticator` gọi `verifyIdToken(token, true)` rồi kiểm tra UID allowlist và `getUser().disabled` cho mỗi request; tài liệu [verify token](https://firebase.google.com/docs/auth/admin/verify-id-tokens), [revocation](https://firebase.google.com/docs/auth/admin/manage-sessions). Không tin custom role do client gửi. Không có API tự thêm allowlist hoặc đặt mật khẩu.

Bearer chỉ giữ RAM browser, không localStorage/cookie; reload cần đăng nhập lại. Không hỗ trợ refresh token lâu dài trong bản này. Password gửi trực tiếp Firebase HTTPS, không gửi API cục bộ. Live không chấp nhận emulator overrides. ADC chỉ trên máy server; [Admin SDK setup](https://firebase.google.com/docs/admin/setup).

Host/origin allowlist chống DNS rebinding/CSRF từ site khác; API không CORS, CSP script tự host, DOM dùng textContent, không render JSON thành HTML. Kiểm tra store/collection/ID, limit <=100, body <=64KiB, rate limit, thông báo lỗi không lộ credential. Chưa security audit độc lập.

Rủi ro: **Critical** nếu mở Admin SDK mutation chung cho raw JSON; **High** nếu hard-delete không có tombstone hoặc dùng backup cũ ghi đè giao dịch mới; **High** nếu deploy public trước HTTPS/IAM/reauth/audit/limits; **Medium** nếu coi một trang là toàn bộ dữ liệu/Outbox. Hiện khóa ghi nên không triển khai các rủi ro này vào production.

Giai đoạn write bắt buộc: quyền hệ thống server, reauth thao tác nguy hiểm, validation domain, dependency graph đầy đủ, CAS, backup verified, audit append-only độc lập (không nút xóa), idempotency/checkpoint, retention và recovery. Không sửa Rules để Owner/Sales có quyền hệ thống. Cấp IAM/UID hoặc bật billing phải được duyệt cụ thể.
