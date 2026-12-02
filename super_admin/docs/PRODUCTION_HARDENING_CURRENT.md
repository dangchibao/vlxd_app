# Bản tổng hợp chuẩn bị phát hành (chưa phải production)

Operator đã báo `VLXD_SOURCE_PREPARED` sau khi áp dụng bản vá đồng bộ vào source chính. Giữ nguyên source chính, Firestore Rules đang dùng và bản build Emulator đã tạo. Không triển khai, không tạo khóa thật, không thay mật khẩu.

Thay đổi mới:
- Kiểm tra bản xem trước hết hạn sau 5 phút (dung sai đồng hồ tương lai 30 giây) trước khi commit; kết quả đã lưu vẫn được trả lại khi retry đúng digest, không ghi trùng. Kiểm tra này dùng ở API Operations và giao dịch REST.
- Lưu plan/backup/job ở production đọc marker rollout trong cùng giao dịch với ghi, không chỉ đọc trước giao dịch. Nhánh production vẫn bị khóa; chưa nghiệm thu nhánh này bằng writer thật.
- Đọc các chunk của bản sao/kế hoạch bằng batchGet thay vì mỗi chunk một HTTP request; sắp lại theo tên tài liệu và xác minh checksum. Giảm số request, không chứng minh đã đạt giới hạn CPU Free với dữ liệu thật.
- Duy trì chính xác bản vá AuthApiError đã chạy trên Cloudflare. Launcher và kiểm tra source chấp nhận đúng bản nguyên gốc hoặc bản đã vá theo manifest hash, từ chối source lẫn lộn hoặc sửa ngoài phiên bản. Không xóa STAGE_PATH, build, node_modules, bundle hoặc bản sao đã có trên máy operator.

Kiểm thử tại môi trường tạo gói: 60/60 ca Node tập trung đạt; kiểm tra source gốc/đã vá/sửa ngoài manifest 3/3 đạt. Đợt mở rộng 68 ca có 65 đạt và 3 không thực hiện thành công do DART_UNAVAILABLE (không có SDK ở môi trường tạo gói); không tính các bài đó là đạt. Chưa chạy lại Firebase Emulator hoặc Cloudflare sau các sửa đổi mới.

RELEASE_READY=false. Còn thiếu quản trị Auth thật, nghiệp vụ/xử lý chứng từ liên quan chưa đầy đủ, nghiệm thu writer trên môi trường cô lập, giới hạn Cloudflare Free với dữ liệu kích thước thực tế, phát hành Windows/PWA production và xác minh các thiết bị đã cập nhật. Không bỏ khóa để deploy. Chưa cần operator kiểm thử lại các bản cũ hoặc build lại.
