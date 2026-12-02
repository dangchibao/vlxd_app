# Kiến trúc đề xuất và bản thực thi

> Bản mô tả prototype chỉ đọc được giữ làm bằng chứng thiết kế ban đầu. Hiện trạng sau duyệt ngày 24/11/2026: xem [DECISIONS](SUPER_ADMIN_DECISIONS.md), [API](SUPER_ADMIN_API_CONTRACT.md) và [README module](../../super_admin/README.md); các câu “chưa ghi/chưa apply” dưới đây không còn mô tả sandbox hiện tại. Production vẫn chỉ đọc.

```mermaid
flowchart LR
  B[Browser quản trị] -->|Bearer token, cùng origin| A[Node API trên máy tin cậy]
  B -->|Email/password, HTTPS| F[Firebase Authentication]
  A -->|Verify token + revoked + disabled + UID allowlist| F
  A -->|Admin SDK, ADC, chỉ đọc| D[Firestore hai cửa hàng]
  V[VLXD Flutter + SQLite + Outbox] -->|Repository + Rules hiện có| D
```

Chọn Node HTTP + HTML/CSS/ES modules: website nhỏ, không cần bundler/framework/dependency UI. Dùng lại firebase-admin của công cụ backup. React/Next phù hợp khi có nhiều form nghiệp vụ, hiện tăng pipeline/dependency; Flutter Web có lợi nếu dùng lại UI/domain nhưng bundle/khởi tạo nặng hơn cho console riêng. Không rewrite hoặc di chuyển app hiện tại.

Server bind loopback, không có route mutation. Browser không nhận ADC, không dùng Admin SDK. UID hệ thống được cấu hình ngoài repo; không tự dùng role owner làm quyền hệ thống. Giai đoạn sau nên tái sử dụng domain Dart qua command boundary đã kiểm thử, không viết lại công thức tài chính bằng JavaScript.

Đọc theo trang; không listener, không preload ảnh. Mỗi trang/overview kiểm tra meta trước/sau, báo 409 nếu revision/generation thay đổi. Các trang khác nhau chưa phải một snapshot toàn hệ thống; profile tài khoản không cùng giao thức revision nghiệp vụ. Counts gồm document ẩn/ngừng; không gắn nhãn doanh thu khi mới đếm số đơn.

## Vận hành và chi phí

Bản local không cần VPS/domain/build UI; máy tin cậy phải mở. Firestore/Auth vẫn dùng quota chung với app, không cam kết 0 đồng vô hạn. Hosting tĩnh không tự chạy Node API đặc quyền. Deploy Cloud Functions cần Blaze theo [tài liệu Firebase](https://firebase.google.com/docs/functions/get-started); chưa bật billing hoặc deploy gì. [Pricing plans](https://firebase.google.com/docs/projects/billing/firebase-pricing-plans), đối chiếu 24/11/2026. Chưa thẩm định nhà cung cấp cloud khác.

Nguồn hiện trạng: `FirestoreRepository._read/transact`, `ShopData.checkout/recordPayment/correctPayment`, `StoreProfile.profilesPath`, `OfflineCheckoutCommand`, `ShopSnapshotCache`; không khẳng định đã nghiệm thu live từ source/test cục bộ.
