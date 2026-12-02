# Yêu cầu và mức hoàn thiện

Ngày: 24/11/2026. **GO WITH CHANGES** cho thiết kế, prototype và đọc dữ liệu; **NO-GO** cho sửa/xóa production trước khi duyệt các điều kiện trong DECISIONS. Yêu cầu ngoài file xin viết code; các điều kiện thẩm định/không thao tác production trong file vẫn được giữ.

| Nhóm | Bản này | Còn phải thiết kế/triển khai |
| --- | --- | --- |
| Tổng quan | Đếm document hai cửa hàng, revision/generation | Tiền bán/nhập, giá vốn/lợi nhuận, sổ nợ toàn kỳ với đối soát đầy đủ |
| Hàng hóa/kho | Danh sách, JSON, lô trong chi tiết, kiểm tra dữ liệu trang | CRUD, Excel, sửa SKU, merge, correction đơn vị/giá vốn có chứng từ |
| Hóa đơn/công nợ | Đọc chứng từ và kiểm tra tổng cơ bản | Điều chỉnh/thay thế dòng, thanh toán, công nợ và các ảnh hưởng kho/giao hàng |
| Danh mục liên cửa hàng | Dry run hai chiều, chọn trường, bỏ qua/cập nhật SKU, BEFORE/AFTER | Áp dụng, backup, CAS, checkpoint, retry, undo, sao chép toàn bộ |
| Khách/nhà cung cấp/giao hàng | Đọc collection đã có | Gộp khách có sổ nợ; supplier hiện là chuỗi trên Product, không tự tạo bảng |
| Tài khoản/lương | Đọc profile/payroll; quyền hệ thống riêng | Tạo/khóa/thu hồi Auth, cấp quyền, sửa lương có audit |
| Data Doctor | ID/money/tổng đơn/trùng SKU trong trang, JSON chỉ đọc | Đối soát toàn sổ, dependency graph, sửa dữ liệu mồ côi, hard delete |
| Backup/sync | Dẫn công cụ backup, ghi rõ dữ liệu chưa biết | Lịch sử backup có nguồn xác thực, selective restore, telemetry được duyệt |
| Điều chuyển | Chưa có | Giai đoạn sau; không tính thành bán hàng |

Tiêu chí chung: không giả dữ liệu thật, không sửa snapshot cũ, không xóa Outbox, không thay schema/generation hoặc mất idempotency. Tài khoản Owner/Sales không tự nâng quyền. Nút chưa có backend không được mô tả là hoạt động.

Phần đọc chạy độc lập trong `super_admin/`; Flutter, Rules và Firebase Hosting config giữ nguyên. Đây không phải lời xác nhận toàn bộ master requirements đã hoàn tất.
