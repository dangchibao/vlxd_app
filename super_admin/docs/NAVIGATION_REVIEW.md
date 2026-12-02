# Cập nhật điều hướng

- Màn hình riêng cho chi tiết, các thao tác thêm/chỉnh sửa theo bản ghi và chỉnh sửa hàng loạt.
- Xem trước giao dịch và đổi quyền nhân viên mở màn xác nhận riêng; nút Quay lại giữ biểu mẫu khi rời màn xác nhận.
- Sao chép mở màn kiểm tra riêng; nếu chạy chưa hết, xem tiến độ.
- Khi API xác nhận thành công, đóng các màn và tải lại danh sách; thông báo thành công. Khi API báo lỗi, giữ màn xác nhận.
- Không thay backend, Firebase Rules, dữ liệu mẫu hoặc mã nguồn VLXD App chính. Một số công cụ như tạo bản sao lưu và quản lý job vẫn giữ giao diện cũ.
- Kiểm thử Chromium bằng API mô phỏng: luồng hàng hóa, xác nhận, giữ bản nhập, xử lý lỗi, thông báo, cập nhật danh sách và màn hình rộng 390 px. Chưa nghiệm thu toàn bộ phân hệ hoặc Firebase thật.
