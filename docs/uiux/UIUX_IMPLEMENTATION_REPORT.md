# Nghiệm thu UI/UX local · 28/11/2026

Bản DEMO dùng kho dữ liệu mẫu riêng. Bằng chứng ảnh trước/sau nằm tại [bảng đối chiếu](comparison/index.html). Chọn màn hình và kích thước rồi bấm vào ảnh để xem chi tiết.

| Mẫu trong approved | Đối chiếu với ứng dụng |
| --- | --- |
| 01 Tổng quan | Giữ KPI tính từ đơn, khoản thu và chuyến giao. Hai nhóm công việc và đơn gần đây dùng bố cục hiện có. Thu gọn lề trang dùng chung. |
| 02 Hàng hóa | Danh sách gọn trên desktop tách tên, mã/quy cách, giá bán, tồn và trạng thái thành các cột. Mở dòng để xem giá vốn, quy đổi và thao tác. Bộ lọc mở cạnh nút trên desktop và dưới màn hình trên mobile. |
| 03 POS | Tăng số cột khi đủ rộng. Ảnh co theo chiều cao còn lại, giữ tỷ lệ. Giỏ co giãn theo chiều rộng. |
| 04 Báo giá | Trên desktop hiển thị màn hình báo giá hiện có trong hộp thoại từ POS. |
| 05 Lịch sử đơn | Desktop mở bảng nổi từ POS. Điện thoại dùng trang riêng. |
| 06 Kho và lô | Chế độ gọn có các cột tên, mã, tồn khả dụng, trạng thái và thao tác. Bung dòng để xem lô. |
| 07 Nhập hàng | Tái sử dụng biểu mẫu nhập kho và các trường thanh toán hiện có. Đã mở và chụp popup trong Chrome desktop 1366×768. |
| 08 Công nợ | Số phải thu, số đã thu và còn nợ do ứng dụng tính. Giữ ba mục khách hàng, nhà cung cấp và nhân viên. |
| 09 Báo cáo | Giữ các bộ lọc và số liệu đang có. |
| 10 Hóa đơn | Giữ bảng, bộ lọc, bản chụp giao dịch và hai khổ in hiện có. |
| 11 POS thêm khách | Giữ popup tạo khách và tự chọn sau khi lưu. Thêm tìm khách theo tên hoặc điện thoại ngay trong giỏ. |
| 12 Sổ kinh doanh | Sáu chỉ tiêu và bảng tổng hợp thu gọn theo chiều rộng. |
| 13 Kết quả kinh doanh | Làm nổi bật lãi gộp, kết quả trước thuế và các cảnh báo. |
| 14 Nhật ký thao tác | Bảng bốn cột trên desktop, danh sách trên điện thoại, có tìm kiếm và phân trang. |
| 15 Cài đặt cửa hàng | Hai cột trên màn hình rộng, một cột trên màn hình hẹp. |

## Cách mở bản DEMO

Phiên nghiệm thu hiện tại ở http://127.0.0.1:7373. Tại thư mục dự án, chạy `node tools/uiux-browser.mjs --serve` rồi mở http://127.0.0.1:7358. Chọn **Dùng thử với vai trò Chủ**. Để tái tạo ma trận ảnh bằng Edge, dùng `node tools/uiux-browser.mjs --matrix`; có thể đặt `VLXD_QA_PORT` sang cổng localhost khác nếu máy chủ đang chạy. Dùng `--tour` để đi qua các màn hình chính. Mỗi lần chụp dùng phiên trình duyệt độc lập.

## Phạm vi bằng chứng

- Baseline Playwright của năm màn hình tại tám viewport là 40 ảnh. Kịch bản kiểm tra service worker, cache PWA và chặn HTTP ra ngoài localhost. Các ảnh mockup chỉ tham chiếu bố cục.
- Trước khi sửa, test tạo khách trong giỏ lỗi ở cả 390 và 1700 px do finder chọn cả dropdown khách hàng và dropdown phương thức thu. Test đã chuyển sang nhận diện đúng dropdown.
- Firebase Rules đạt 20/20 trên emulator của project demo. Integration trên Windows debug vào vai trò Chủ rồi mở Bán hàng đạt.
- Camera, máy in KV804, mở bàn phím trên điện thoại thật, Safari iPhone và Windows display scaling thực tế cần nghiệm thu trên thiết bị. Chưa có số đo RAM hoặc FPS đủ điều kiện so sánh.
- Edge chụp 40 cặp trước/sau ở tám kích thước. Khi chụp độc lập lại trên cùng bản sau, pixelmatch báo 0 pixel khác cho cả 40 ảnh. Edge còn chụp 12 màn hình ở cả 390×844 và 1366×768. Chrome mở, chụp rồi đóng bốn hộp thoại. [Ảnh bản sau](after/index.html).
- Flutter analyze không phát hiện vấn đề. Web release DEMO build thành công.
- Android SDK cấu hình tại C:/Android/Sdk có platform 34–36 và platform-tools, thiếu thư mục build-tools. Chưa build APK.

- [Đối chiếu 15 mẫu đã duyệt với màn hình thực tế](comparison/design.html). Trong 40 cặp baseline/sau có 23 ảnh thay đổi và 17 ảnh giống nhau ở ngưỡng pixelmatch đã cấu hình.
- Bản Windows release DEMO đã build, chạy EXE và kiểm tra tiến trình phản hồi sau 6 giây. Tổng thư mục Windows 97.065.877 byte, thư mục Web 48.153.342 byte. Số đo trước build chỉ có main.dart.js, tăng từ 6.006.906 lên 6.013.809 byte.
- Một phiên Edge local ở hệ số điểm ảnh 1,5 đo từ mở trang đến nút đăng nhập DEMO là 2.737 ms, từ Tổng quan đến khi thấy giỏ là 611 ms. Bộ nhớ JavaScript trong năm lần đổi kích thước là 37–52 MiB. Số liệu này chỉ mô tả một phiên, không đủ kết luận tốc độ cải thiện. [Số đo](comparison/local-metrics.json).

- Kiểm tra cỡ chữ thực tế của ứng dụng bằng tùy chọn 145% trong Cài đặt. Gõ mã hàng bằng bàn phím, thu chiều cao POS từ 844 xuống 450 px và kiểm tra kết quả vẫn còn đúng một mặt hàng. [Ảnh sau khi thu chiều cao](after/pos-large-text-short-viewport.png).
- Khi kiểm tra Cài đặt, phát hiện dòng hướng dẫn cũ mô tả sai quyền sửa lương của nhân viên. Đã sửa câu hướng dẫn để khớp với quyền hiện hành và kiểm thử công nợ/lương.

- Hàng hóa và Bán hàng nhớ riêng từ khóa và bộ lọc trong phiên. Khi rời phiên, ứng dụng xóa trạng thái lọc. Việc này chỉ liên quan đến hiển thị.
- Integration Firebase dùng Auth và Firestore Emulator: 1 đơn, 1 lần gửi, trạng thái synced. Integration chuyển cửa hàng xác minh kho, quyền truy cập và đơn chờ của Hai Sóc tách khỏi Bảy Hải. Cả hai bài đều đạt.

## Kết quả bàn giao

Flutter test trên mã cuối đạt **338/338**, gồm ba golden từ ảnh ứng dụng và các test hồi quy về tìm khách, chuyển trang, giỏ, tiền, kho, in và outbox. Flutter analyze đạt. Ba integration riêng đã chạy thành công trên Windows với dữ liệu DEMO/emulator. Bộ kiểm thử thiết bị thật, bản cài Android và tải với dữ liệu lớn ở quy mô vận hành chưa được nghiệm thu. Các log kiểm tra nằm tại `.qa/uiux-verified-suite.log`, `.qa/uiux-verified-analyze.log`, `.qa/uiux-implementation-native.log`, `.qa/uiux-latest-sync.log` và `.qa/uiux-final-store-sync.log`.
