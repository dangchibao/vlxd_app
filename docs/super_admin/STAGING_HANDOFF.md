# Bàn giao Super Admin staging, Windows và PWA

Gói gồm Windows x64 portable và PWA DEMO đã có, mã backend staging, công cụ sao lưu/khôi phục và bảng SHA-256. Gói dùng project `vlxd-staging` và giữ `RELEASE_READY=false`. Bản Windows/PWA chạy độc lập với Worker, dùng dữ liệu mẫu cục bộ.

## Chuẩn bị backend

1. `backend/wrangler.json.example` có tên Worker `vlxd-super-admin-staging`, binding `SAMPLE_STATE`, Preview URLs tắt và `STAGING_WRITE_MODE=locked`. UID, email thử và Firebase Web API key để trống trong mẫu.
2. Khi cần cấu hình cho staging, chạy `./tools/prepare-super-admin-staging.ps1 -Email '<email thử staging>'`. Lệnh đọc project và tài khoản staging, kiểm tra billing tắt, rồi tạo một thư mục runtime mới. Không có lệnh publish trong script. Giữ thư mục cấu hình đã điền ngoài ZIP, Git và thư mục chia sẻ.
   Thêm `-EnableAdminAlias` để kèm tài khoản `admin` đã tạo trên Firebase staging. Tài khoản này chỉ xem dữ liệu mẫu khi Worker khóa ghi.
3. `locked` giữ các luồng đọc có xác thực và khóa POST quản trị. `sample` mở luồng ghi vào Durable Object mẫu của Worker. Firestore staging dùng công cụ riêng với tài khoản probe đọc và tài khoản ghi 5 quyền, mượn danh ngắn hạn. Danh bạ nhân sự mẫu của Worker tách khỏi Firebase Auth dùng đăng nhập. Không chuyển OAuth của công cụ Firestore vào trình duyệt hay Worker.
4. Candidate trong workspace tách `VLXD_IAM_SECRET` (Firestore) và `VLXD_AUTH_IAM_SECRET` (tài khoản riêng `vlxd-super-admin-auth`, chỉ cấp quyền Firebase Auth cần thiết). Nhánh quản trị Auth từ chối cấu hình thiếu secret riêng hoặc sai danh tính. Trước phát hành, nghiệm thu các quyền và danh sách UID trong môi trường đại diện. Các cờ `VLXD_ENABLE_WRITES`, `VLXD_ENABLE_AUTH_LOOKUP`, `VLXD_ENABLE_AUTH_LIFECYCLE` chưa được bật. ZIP staging đã phát hành vẫn giữ mã đã nghiệm thu trước đó. [Quản lý Secrets trên Worker](https://developers.cloudflare.com/workers/configuration/secrets/)

## Sao lưu và quay lui

1. Dùng thư mục NTFS có sẵn, ngoài repo/gói ZIP và giới hạn quyền đọc. Đề xuất giữ 14 bản ngày và 4 bản tuần. Tạo thêm một bản trước mỗi thay đổi phiên bản. Chuyển một bản đã xác minh sang nơi lưu độc lập do người vận hành quản lý. Không có lịch tự chạy hoặc tự xóa trong gói.
2. Chạy `./tools/backup-super-admin-staging.ps1 -BackupDirectory 'D:\VLXD-SaoLuu'` khi bắt đầu nghiệm thu. Công cụ chỉ đọc Firestore staging, xuất riêng từng cửa hàng, xác minh nội dung và ghi `MANIFEST.json` với mã, thời điểm và hash của từng tệp. Hai snapshot có thời điểm riêng. Chỉ thư mục đã hoàn tất mới xuất hiện dưới tên chính thức. `*.pending` là bộ dở.
3. Sao lưu dữ liệu mẫu của Worker qua trang **Sao lưu và khôi phục → Sao lưu hai cửa hàng → Tải bản sao lưu**. Bản này độc lập với dữ liệu mẫu Firestore. Kiểm tra JSON bằng `./tools/restore-super-admin-staging.ps1 -VerifyBackup '<tệp.json>'`. Backup nghiệp vụ bỏ qua Firebase Auth, quyền cửa hàng, ảnh bên ngoài và Outbox. Khi lập kế hoạch chính thức, lưu riêng danh mục UID/quyền cần phục hồi và giữ trạng thái Outbox trên từng thiết bị. Không chép token hay mật khẩu vào bản sao.
4. Khi cần quay lui trên staging đã được nghiệm thu, trước tiên đặt chế độ ghi `locked` ở bản Worker hỗ trợ cờ này, hoặc ngừng cấp quyền ghi tạm nếu dùng Firestore. Ghi lại version Worker, hash gói, revision của hai kho và mã biên nhận liên quan. Tra biên nhận trước khi thử gửi lại. Chỉ dùng hoàn tác đã kiểm tra revision hoặc giao dịch bù nếu dữ liệu đã đổi. Hủy phiếu nhập nhầm là bút toán sổ sách. [Quay lui phiên bản Cloudflare Worker](https://developers.cloudflare.com/workers/versions-and-deployments/rollbacks/)
5. Quay lại phiên bản Worker/PWA không phục hồi dữ liệu. Giữ bản Windows cũ tại thư mục riêng và gói PWA trước đó để quay phiên bản giao diện. Giữ nguyên SQLite, Outbox và nhật ký. Với dữ liệu mẫu Firestore, diễn tập khôi phục vào vùng trống có `-DrillId` mới. Luồng CLI này dùng bộ dữ liệu tổng hợp đi kèm. Để xem trước bản JSON đã xuất, nhập vào Super Admin mẫu rồi dùng mục Khôi phục.

## Windows/PWA

- Trong gói đăng nhập trực tiếp, giải nén toàn bộ rồi chạy `CHAY_WINDOWS.cmd` để mở Super Admin staging ở cửa sổ ứng dụng Edge. Nếu máy thiếu Edge, launcher mở trình duyệt mặc định. `CHAY_PWA.cmd` và `MO_SUPER_ADMIN_STAGING.url` mở cùng link staging trong trình duyệt.
- Nhập `admin` và mật khẩu staging đã thiết lập. Cả hai launcher cần mạng và chỉ xem dữ liệu mẫu. Dùng `CHAY_WINDOWS_DEMO.cmd` để mở Windows portable cục bộ hoặc `CHAY_PWA_DEMO.cmd` để chạy DEMO qua Node ở `http://127.0.0.1:8800/`.
- `SHA256SUMS.txt` xác minh các tệp trong gói. Giữ gói cũ để quay phiên bản. Gói này chưa ký hoặc phát hành chính thức. Các launcher không chạy công cụ quản trị backend.
- Lượt bàn giao này hoãn kiểm thử nghiệp vụ, cài PWA và khôi phục theo yêu cầu. Các thao tác thay đổi dịch vụ hoặc dữ liệu production thuộc đợt phát hành riêng.
