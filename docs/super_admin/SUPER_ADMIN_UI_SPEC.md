# UI/UX

> Bản mô tả prototype chỉ đọc được giữ làm bằng chứng thiết kế ban đầu. Hiện trạng sau duyệt ngày 24/11/2026: xem [DECISIONS](SUPER_ADMIN_DECISIONS.md), [API](SUPER_ADMIN_API_CONTRACT.md) và [README module](../../super_admin/README.md); các câu “chưa ghi/chưa apply” dưới đây không còn mô tả sandbox hiện tại. Production vẫn chỉ đọc.

Prototype chạy thực tế: `super_admin/public/`, không cần Claude Artifact hoặc framework mới. Sidebar navy, nền xám nhạt, bảng trắng, nút xanh; cảnh báo dữ liệu demo/đọc-only luôn rõ. Responsive sidebar thành thanh cuộn ngang trên điện thoại. Không dùng icon/animation trang trí.

Đã có: login; tổng quan hai store; danh sách hàng hóa/kho-lô, hóa đơn/khoản thu theo đơn, nhập xuất, khách, giao hàng, account profiles, payroll, audit; JSON dialog và tra cứu ID chính xác; copy preview; Data Doctor cơ bản; hướng dẫn backup; thông báo giới hạn telemetry. Khoản thu theo đơn chưa thay thế sổ công nợ khách hàng.

Luồng copy: chọn cửa hàng nguồn → đích tự xác định cửa hàng còn lại → chọn trường + sản phẩm → chọn skip/update → preview → xem BEFORE/AFTER. Không có nút Apply giả. Chọn lại store bỏ màn hình cũ; response trễ không được hiển thị nhầm store. Dialog JSON chỉ đọc.

Tìm kiếm ghi rõ **trong trang hiện tại**; có cursor trước/sau, không giả tìm toàn kho. Xuất JSON ghi rõ chỉ một trang. Chưa có lọc ngày toàn hệ thống hoặc tiền tổng hợp; hiển thị chưa xác định thay vì 0 giả.

Các màn hình tương lai: kho/lô chuyên sâu, công nợ/thu tiền đối soát, supplier theo schema được duyệt, transfer, JSON Editor có diff/validation, reconciliation toàn kho, system audit, cấu hình quyền hệ thống. Các màn ghi phải hiện store, đối tượng, before/after, lý do, dependency/backup và trạng thái stale trước xác nhận.

Đã thử browser demo: login, hai store overview, chọn sản phẩm, preview, JSON, desktop và viewport 390px. Không coi demo là nghiệm thu production hoặc toàn bộ module quản trị.

## Giao diện nâng cấp sau Codex

Sidebar navy chia nhóm, icon SVG nội bộ, KPI và thẻ từng cửa hàng, truy cập nhanh. Bảng hàng hiển thị đơn vị/quy đổi, tồn/giữ/khả dụng, giá bán, trạng thái; bảng hóa đơn phân biệt tổng đơn và khoản thu hiệu lực (không thay sổ công nợ). Chọn store rõ ràng khi mở trang cần phạm vi.

Biểu mẫu command theo trường thực, số lượng 4 chữ số lẻ, tiền nguyên VND, chọn từng lô hoặc dòng hóa đơn; JSON nâng cao tùy chọn. Mọi thay đổi vẫn cần preview/lý do/APPLY, purge cần xác nhận riêng. Nếu đổi tham số, bỏ preview cũ. Công nợ lấy tổng sổ khách từ domain. Copy nhiều trang/toàn danh mục tối đa 2.000, đảo chiều, tóm tắt create/update/skip/conflict, tạo job từ digest, checkpoint và chạy tối đa 10 chunk/lần. Backup chọn phạm vi và store rõ ràng. Không mở thêm quyền production.

## V2

Ưu tiên nội dung nghiệp vụ, thu gọn kỹ thuật. Preview trước/sau bằng bảng/giá trị, thông tin raw JSON mở khi cần. Menu tìm kiếm nhiều trang, so sánh danh mục, hàng ngừng/ẩn/xóa mềm; bulk edit theo 25 hàng, CSV trang, chọn hàng/khách trong sửa đơn, chọn bản ghi trong backup. Checkbox xác nhận thông thường; xóa vật lý vẫn cần xác nhận rõ. Không thay đổi giao thức và điều kiện an toàn ghi.
