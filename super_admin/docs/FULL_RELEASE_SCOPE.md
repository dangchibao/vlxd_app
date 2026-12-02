# VLXD Super Admin 1.0.0 — Phạm vi phát hành toàn quyền

Trạng thái: đặc tả và code nền đang phát triển, **không phải bản cài production**. Không chạy deploy từ gói này. Không sửa dữ liệu thật hoặc Firestore Rules. URL chính thức hiện tại: https://vlxd-admin.pages.dev/. Giữ Cloudflare Pages Free, Firebase hiện có, hai tài khoản đã được duyệt; không cấp quyền mới cho DPHS, không bật billing. 

## Nguyên tắc sản phẩm
- Mở đúng dữ liệu cần sửa từ hàng hóa, kho, hóa đơn, khách hàng, giao hàng, nhân viên hoặc báo cáo. Không buộc người dùng gõ JSON, ID, revision, requestId. Dùng biểu mẫu, tên/mã nghiệp vụ, lịch ngày, chọn hàng, chọn lô và nút thêm/bỏ dòng.
- **Sửa hóa đơn gốc** giữ mã chứng từ, request ID và khoản tiền đã thực thu. Thay đổi số lượng/giá/dòng hàng/phí giao/giảm giá/khách/ngày; backend tính lại phân bổ lô, tồn, công nợ và báo cáo. Không mặc định tạo một hóa đơn mới chỉ để sửa thông tin. Nếu chứng từ đã phát hành hoặc thuộc trường hợp phải điều chỉnh/thay thế, giữ bản gốc và tạo chứng từ điều chỉnh theo nghiệp vụ; không xóa dấu vết.
- Kho: mở theo tên hàng -> xem danh sách từng lô và phiếu nhập/xuất -> sửa đúng phiếu hoặc tạo điều chỉnh. Giá nhập, lượng nhập, lượng còn, đơn vị, ngày, nhà cung cấp và ghi chú; giá vốn lịch sử là lựa chọn riêng và phải đối soát chứng từ liên quan. Không tự ghi số tồn vào một cột nếu trái với lượng giữ và lượng đã bán. Phiếu chuyển kho giảm nguồn/tăng đích trong một commit. Không tạo doanh thu mua/bán khi điều chuyển nội bộ.
- Xóa: dữ liệu chưa có lịch sử có thể xóa mềm, khôi phục; dữ liệu có lịch sử cần trình phân tích liên kết và giao dịch bù/hủy. Xóa vật lý chỉ sau khi thiết bị đồng bộ hỗ trợ tombstone, không xóa nhật ký hoặc chứng từ cần lưu giữ. Không ép xóa dữ liệu chờ đồng bộ trên thiết bị. Không tự hoàn tiền thật khi chỉnh số liệu.
- Mọi thay đổi dùng cùng một luồng: xem dữ liệu trước/sau -> nêu rõ ảnh hưởng số lượng, tiền và chứng từ -> lý do -> checkbox xác nhận -> đăng nhập lại khi cần -> giao dịch nguyên tử -> lưu bản trước/sau, lịch sử, kết quả và hoàn tác có kiểm tra. Không dùng checkbox làm quyền bảo mật.
- Website/PWA: icon có tooltip/aria-label, nhãn ngắn cho nghiệp vụ, nút lưu/xóa có chữ; không tràn màn hình 360/390/768/1280/1920px; thao tác nhóm hiện ngay khi chọn; menu kỹ thuật đóng mặc định. Không cache dữ liệu thật hoặc token trong service worker; cần mạng cho thao tác ghi.

## Ma trận phải nghiệm thu trong một bản phát hành
| Màn hình | Chức năng | Điều kiện nghiệm thu |
|---|---|---|
| Hàng hóa | Thêm/sửa mọi trường, mã/quy đổi, giá/ảnh/ghi chú, hàng loạt, ngừng bán, ẩn, xóa, khôi phục | Không trùng mã; giữ liên kết và tồn; sửa đơn vị/giá vốn có lịch sử đi qua kế hoạch riêng |
| Kho | Thêm/sửa lô, nhập/xuất, sửa phiếu, điều chỉnh giá vốn/số lượng, xử lý phiếu sai, chuyển kho | Đối soát lượng giữ, lượng nhập/đã xuất; bảo toàn giá vốn khi chuyển; không ghi một nửa |
| Hóa đơn | Thêm, sửa ngay chứng từ gốc, thêm/bỏ dòng, giá/chiết khấu/phí giao, khách, ngày, hủy/trả | Giữ mã gốc khi được phép; kho/công nợ/báo cáo khớp; bảo toàn khoản thực thu; xử lý giao hàng có liên quan |
| Công nợ và thanh toán | Thêm/sửa/hủy phiếu thu/chi, đối chiếu sổ, điều chỉnh sai | Không âm bất hợp lý, không tự giả tiền mặt; giữ lịch sử phiếu |
| Khách/nhà cung cấp | Thêm/sửa/ngừng/xóa/khôi phục | Không mất liên kết chứng từ |
| Giao hàng | Thêm/sửa/hủy/hoàn tất, xử lý phí và chi phí | Hóa đơn và chuyến giao nhất quán |
| Lương, nhân viên | Thêm/sửa lương/ứng, quyền cửa hàng, khóa, đặt lại mật khẩu, thu hồi phiên | Kiểm tra quyền server, bảo vệ chủ cuối, không lộ mật khẩu |
| Sao chép | Chọn một/nhiều/tất cả; hai chiều; thêm/cập nhật/chọn trường; xung đột | Không chuyển tồn/đơn/nợ; nguồn/đích kiểm tra đồng thời; checkpoint, retry, rollback |
| Nhập/xuất | CSV và XLSX khi hỗ trợ; mẫu, xem trước, lỗi từng dòng | Không ghi nhầm cột, tiền, đơn vị; xử lý công thức nguy hiểm |
| Báo cáo và Data Doctor | Theo kỳ, lọc cửa hàng, tồn/giá vốn/công nợ, mở trực tiếp dữ liệu sai | Dùng tính toán domain gốc; không báo tổng nếu truy vấn thiếu |
| Sao lưu/khôi phục | Bản đầy đủ, chọn lọc, trước mỗi thao tác, hoàn tác, lịch sử | Bền vững khi máy tắt, diễn tập phục hồi; không đè thay đổi mới |
| Đồng bộ | Windows/PWA/Android, thiết bị offline, retry, xóa và đổi phiên bản | Không mất Outbox, không phục sinh bản ghi, không tạo hóa đơn trùng |
| Web/PWA | Cùng URL, hai tài khoản, quyền theo backend, responsive | Kiểm tra truy cập trái phép, tải lại, cài PWA và không lộ dữ liệu offline |

## Những chốt kỹ thuật xác nhận từ source hiện tại
- `firestore.release-test.rules`: `orders` chỉ cho update nhóm status/payment/refund/cancel/return; không cho sửa lines, total, customer. `audit` và `stockMoves` append-only. Không có quyền xóa vật lý.
- `lib/data/firestore_repository.dart`: `_read()` chỉ gộp documents revision mới, không tự loại bản ghi bị xóa vật lý; `storeDataGeneration` là gate của client. Không tự tăng generation hoặc xóa Outbox để né lỗi.
- `super_admin/operations.mjs`: engine V4 chỉ cho ghi adapter `writable && isolated`. `order.replace` tạo hóa đơn thay thế. `order.amend` trong gói này là thay đổi mới sandbox, giữ nguyên ID, request và tiền thu, chưa chạy Dart. Còn từ chối giao hàng chưa hủy, sửa trạng thái riêng, tổng nhỏ hơn tiền đã thu. Không phải tính năng online.
- Cloudflare Pages online hiện dùng Firebase ID token và quyền Firestore hiện có. Muốn đầy đủ quyền nghiệp vụ cần một backend đặc quyền xác thực UID thật và chỉ chạy command đã whitelist; quyền IAM/credential không nằm trong frontend/ZIP/Git/chat. Không mở wildcard hoặc raw Firestore proxy; lựa chọn quyền tối thiểu, nơi lưu backup, giới hạn quota/CPU và audit. Phải nghiệm thu với dữ liệu staging và thiết bị thực tế trước khi bật.

## Code mới trong gói này
- `reviewed-transaction.mjs`: xây dựng yêu cầu Firestore REST Commit từ kế hoạch tin cậy đã lưu server, bảo vệ phiên bản, dữ liệu trước/sau và điều chuyển hai kho trong cùng giao dịch; không gửi mạng. Chưa nối vào backend, chưa có storage kế hoạch/receipt production, chưa chứng minh Rules hay IAM thực tế. Không cho xóa vật lý hoặc ghi đè nhật ký. Từ chối copy chỉ đọc nguồn cho tới khi có transaction read precondition. 8 test Node đã chạy đạt.
- `domain_bridge.dart`, `operations.mjs`, `public/admin-ui.js`, `public/form-ui.js`: phác thảo code luồng sửa hóa đơn gốc chạy sandbox, dùng checkout hiện có và giữ thanh toán thực tế, có hướng hoàn tác. Chỉ kiểm tra cú pháp JS; test Dart `order-amend.test.mjs` chưa chạy. Không ghi đè vào V4 hoặc website đang dùng.

## Gate phát hành duy nhất
Một ZIP cập nhật chính thức chỉ được coi là xong khi toàn bộ ma trận trên đạt, quyền ghi/ủy quyền và lưu trữ được cấu hình, có backup đã thử phục hồi, test app offline trước/sau, kiểm tra quota Cloudflare/Firebase, kiểm tra cả hai tài khoản. Nếu cần thay đổi ứng dụng chính hoặc Rules, có migration và rollback riêng, không ghi đè app đang bán. Không triển khai từ tài liệu này và không công bố các chức năng chưa kiểm chứng là đã hoàn thiện.
