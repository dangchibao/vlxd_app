# V9 — Kiểm toán nghiệp vụ local, 29/11/2026

## Trạng thái và điểm tiếp tục

Ứng dụng ở `lib/`. Lúc kiểm toán V9, bản tích hợp Super Admin nằm trong gói One Run. Lượt [dọn dự án](PROJECT_CLEANUP.md) đã chuyển bản này về `super_admin/` và lưu backend cũ ngoài workspace. Bản Pages đã phát hành ngày 27/11 được ghi tại PROJECT_STATUS.md. Build review mới nằm trong build/v9-local, độc lập với bản đang kinh doanh. Mốc Git, diff trước sửa, bản gốc các tệp đã sửa và log nằm trong .qa/v9-audit/.

| Phát hiện | Tác động và xử lý |
| --- | --- |
| Cao — xuất/hủy đơn giữ có nhiều dòng cùng lô | Khi dữ liệu giữ thực tế thiếu, kiểm tra riêng từng dòng vẫn đạt. Trên dữ liệu mẫu tổng cần 20.000, lô giữ 15.000, cả xuất và hủy đều để lại −5.000. Đã kiểm tra tổng từng lô và tổng từng dòng trước khi ghi tại lib/domain/shop.dart. |
| Cao — trả toàn bộ theo phân bổ sai | Dòng bán 20.000 nhưng phân bổ 20.001 vẫn được cộng kho và đóng đơn. Đã từ chối khi tổng phân bổ lệch số lượng dòng trước khi tạo bút toán hoặc hoàn tiền. Không tự sửa chứng từ cũ. |
| Kiểm thử Super Admin — danh mục truy vấn lỗi thời | Test IAM giả lập chờ 18 lượt đọc cho hai cửa hàng, trong khi mô hình hiện có thêm businessEntries. Thay việc đếm tổng bằng kiểm tra chính xác tên từng collection ở từng cửa hàng, phát hiện cả thiếu, thừa và trùng. Bộ IAM mục tiêu đạt 3/3. |

## Bằng chứng

- Phân tích tĩnh Flutter sạch. Toàn bộ 368 Flutter test đạt, gồm in ấn hồi quy. Test mới kiểm tra từ chối nguyên tử và 80 tình huống sinh với seed 9029 đối chiếu tồn, công nợ, phí giao và thu ròng sau gửi lại. Bằng chứng trước sửa là script tái hiện trực tiếp trong checkpoint.
- Coverage theo dòng có mặt trong LCOV Flutter 7.244/13.094 (55,3%). Domain 1.566/1.985 (78,9%), data 572/1.196 (47,8%). Không tính Node, native hay module không được thu thập.
- Flutter bao gồm đăng nhập, chọn cửa hàng, giỏ, quy đổi, FIFO, điều chỉnh giá lô, giữ/cọc, thu/chi, giao hàng, báo giá, khách/nhà cung cấp, lương, thuế/sổ, hóa đơn, hoàn tiền, outbox/cache/retry. Mỗi test chỉ bảo chứng các đầu vào và trạng thái mà test thực sự kiểm tra.
- 20/20 Rules Emulator. Backend gốc 68/68 ca trực tiếp và 1/1 ca qua emulator. Super Admin tích hợp 207/208 ở lượt đầu, 208/208 sau khi sửa test IAM. Emulator tích hợp đã sửa hóa đơn, kiểm tra tồn/nợ, hoàn tác và chuyển hàng mẫu giữa hai cửa hàng. Ca quản trị Auth và ca adminEpoch đều đạt khi chạy riêng trên emulator mới. Cần emulator trống riêng cho test có tiền điều kiện kho trống.
- Web release DEMO tại build/v9-local/web; Playwright Edge mở các màn hình ở 390×844 và 1366×768, xác nhận service worker và cache, chặn truy cập ngoài localhost. So sánh ảnh trong lượt này không dùng baseline. [Web local](http://127.0.0.1:7389/) · [Super Admin emulator](http://127.0.0.1:8798/).
- Luồng đọc tăng dần của FirestoreRepository phụ thuộc revision và adminEpoch; các listener của ShopController và bộ hẹn giờ của AutoSyncCoordinator có đường hủy. Chưa đo chi phí đọc khi có nhiều thiết bị thật.
- Windows cài thực tế là 1.0.13+14; source hiện tại 1.0.15+16. Bản cài cũ trỏ project thật, chưa kiểm chứng đồng bộ chéo phiên bản bằng EXE đó. Không chạy EXE cũ để ghi thử. Chưa đủ bằng chứng để kết luận cần nâng cấp đồng loạt. Chính sách bán âm/duyệt đơn lớn vẫn theo quyết định hiện có.

- Windows DEMO đã chốt và mở lại hóa đơn mẫu DH-1, tổng 345.600 đ, đã thu đủ. Setup local riêng đã biên dịch. Windows ghi đúng một request mỗi cửa hàng qua emulator, Edge đọc đúng tồn ở hai kích thước và Super Admin đọc đúng tồn 2 m² cùng tổng tiền 100.000 đ và 110.000 đ theo cửa hàng.

## Điều kiện phát hành

Xác minh bản 1.0.13 bằng bản build/test fixture gắn emulator trước khi khuyến nghị rollout. Nếu phát hành sau nghiệm thu, lưu phiên bản Hosting và bộ cài cũ, đối chiếu outbox và bản sao khôi phục được, cập nhật thử một thiết bị mỗi cửa hàng rồi mở rộng. Khi quay lại phiên bản cũ, bảo toàn database và outbox; nếu đã phát sinh chứng từ thì đối chiếu và dùng chứng từ bù. V9 không thay schema, Rules, IAM, billing hay production.
