# Bộ 15 ảnh tham chiếu UI/UX — vlxd_app

Bộ mẫu trong `approved/` đã duyệt đủ 15 ảnh. Mẫu 12–15 lần lượt là Sổ kinh doanh – Tổng hợp, Kết quả kinh doanh, Nhật ký thao tác và Cài đặt cửa hàng. Số liệu minh họa chỉ dùng để tham chiếu bố cục.

## Quy tắc triển khai
- Giữ nguyên nghiệp vụ, schema, dữ liệu, quyền hạn, công thức, trạng thái và khả năng offline/sync. Không deploy production.
- Ảnh 03 và 11 dùng chung cho POS; 11 bổ sung chọn/thêm khách. Form khách hàng hiện tại gồm Họ tên/công trình, Số điện thoại, Địa chỉ. Không bỏ các nút đang có.
- Ảnh 04 và 05 chỉ tham chiếu cách trình bày nội dung; ưu tiên popup/drawer thay vì chuyển toàn màn hình. Không tự bổ sung tab hoặc trạng thái nghiệp vụ chưa có.
- Ảnh 08: KPI công nợ phải thu trong ảnh bị sai so với screenshot gốc (0 đ); chỉ lấy bố cục, không lấy số liệu hoặc gán đơn hàng sai khách.
- Ảnh 09: biểu đồ minh họa không phải số liệu thật; không thêm biểu đồ hay chỉ tiêu chưa có nếu không được duyệt.
- Các ảnh cũ có thể chứa tên, giá, số lượng, đường biểu đồ hoặc nút minh họa không khớp mã nguồn. Chỉ giữ các thao tác và trường dữ liệu thật; không tạo quyền mới.
- Không đưa các ảnh AI đã bị loại vì trộn POS với kế toán, thay POS bằng danh sách hóa đơn, hoặc thêm tờ khai/thuế giả vào thư mục.
- Ảnh 12–13 giữ tám tab Sổ kinh doanh; không tự tính thuế.
- Ảnh 14 Nhật ký chỉ đọc; ảnh 15 giữ các thiết lập hiện có, hai switch thông báo đang vô hiệu hóa.
- Chạy local/emulator, chụp trước/sau và kiểm thử theo prompt triển khai đã duyệt.
