# Trạng thái thực tế

> Cập nhật 26/11/2026: bảng bên dưới là báo cáo lịch sử lúc tạo candidate, không còn là kết luận kiểm thử hiện tại. Bộ One Run đã tích hợp Auth lifecycle/full-control và chạy lại bằng Dart, Firebase Auth/Firestore Emulator trên Windows. Xem `../../TRANG_THAI.txt` và `../../NGHIEM_THU.json` ở gói One Run để biết kết quả, giới hạn và fingerprint mã đã kiểm thử. Production vẫn khóa; chưa phát hành Windows/PWA chính thức.

| Nhóm | Đã có trong gói | Chưa hoàn thành |
|---|---|---|
| Hàng hóa | V4 sandbox và online CRUD giới hạn, form đơn vị chính/phụ và quy đổi mới trong sandbox | Hợp nhất form online, upload ảnh trực tiếp, chỉnh đơn vị lịch sử có kiểm thử Dart |
| Kho/phiếu nhập | V4 nhập/điều chỉnh lô/chuyển kho, thêm code hủy lô chưa dùng | Ghi thật, sửa đầy đủ chứng từ nhập, đối soát báo cáo nhập sau hủy, xử lý lô đã xuất |
| Hóa đơn | V4 thay thế/hủy, thêm code lập và sửa hóa đơn gốc | Dart, bảo toàn thanh toán, giao hàng, giá vốn lịch sử; backend online |
| Khách/nợ/thu/giao/lương | V4 nghiệp vụ sandbox, bổ sung form và lương | CRUD còn thiếu (nhà cung cấp riêng, quản trị danh tính Firebase), kiểm thử thật |
| Xóa/hoàn tác | V4 xóa/khôi phục có điều kiện, transaction compiler, REST sandbox | Tombstone/migration/đối soát thiết bị offline; quyền xóa toàn hệ thống chưa có |
| Sao chép/nhập/xuất/báo cáo | V4 có luồng mở rộng, online create/copy giới hạn | Hợp nhất online, XLSX, kiểm tra quota và dữ liệu lớn |
| Xác thực/IAM | UID check của web, bộ đổi token server mới | Service account tối thiểu, secret binding, bảo vệ tài khoản, xác thực thực tế |
| Sao lưu | V4 local backup, REST sandbox plan storage | Kho lưu bền vững production, backup đầy đủ, diễn tập phục hồi |
| Web/PWA | Bản online hiện có được giữ nguyên; form sandbox bổ sung | Hợp nhất toàn bộ UI mới vào PWA, test responsive/trình duyệt sau hợp nhất |

## Kiểm thử trong môi trường tạo gói
- `super_admin`: 85 test: 60 đạt, 24 lỗi, 1 bỏ qua. 24 lỗi xuất phát từ việc không có Dart SDK (bao gồm assertion phụ thuộc kết quả Dart). Các test mong đợi từ chối có thể đạt khi thiếu Dart; không coi là chứng minh nghiệp vụ. Không có kết quả chạy Dart hoặc emulator thực tế.
- `online`: 25/25 test Node đạt, đối chiếu bundle thành công. Đây là bộ code online trước đó, không phải chứng minh các chức năng mới hoạt động online.
- 14 test con mới về unit/reason, OAuth ký giả lập, REST sandbox đọc/lưu mock và transaction compiler đều đạt (nằm trong 60 test trên). Chưa kiểm thử transaction REST commit với emulator thật.
- Không test trình duyệt mới, không deploy, không sửa Firestore Rules, không thay đổi app đang kinh doanh, không chứa khóa service account thật. `VERIFY_ALL.mjs` đã kiểm tra cú pháp, chưa chạy toàn bộ. RELEASE_READY=false.
