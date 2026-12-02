# Nghiệm thu bản tổng hợp mới

- Nghiệp vụ hàng hóa, sửa hóa đơn, nhập kho, công nợ, giao hàng, lương, sao chép, chuyển kho, nhật ký và hoàn tác: có code sandbox; không đồng nghĩa đủ mọi trường hoặc mọi trường hợp.
- Hình ảnh, tự quy đổi và chênh lệch kho/nợ: UI patch đã gộp.
- Quyền cửa hàng: bổ sung API cấp/đổi/khóa quyền profile cho tài khoản mẫu có sẵn; chưa quản lý Auth thật.
- Xóa và khôi phục nhóm: tối đa 25; kiểm tra nghiệp vụ và từ chối khi phụ thuộc; chưa hỗ trợ xóa hàng đã có chứng từ.
- Đồng bộ: giữ bản vá Flutter và Rules đã được người dùng kiểm thử trước đó; chưa áp dụng source hay deploy.
- IAM đọc đã được người dùng thử trên hai metadata thật trước đây; bản hiện tại không chứa khóa, ghi production bị khóa.
- Các test Node đã chạy trên bản gộp: 20 tập trung + 32 online, đều đạt. Chưa chạy bộ tổng thể trên Windows; không tuyên bố sản phẩm hoàn chỉnh.
