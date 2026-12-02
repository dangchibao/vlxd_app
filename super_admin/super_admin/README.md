HISTORICAL REFERENCE ONLY — NOT DEPLOYABLE FROM THIS CANDIDATE. RELEASE_READY=false.

# VLXD Super Admin — sandbox có kiểm chứng

Cập nhật 24/11/2026. Console độc lập với VLXD App 1.0.12. **Ghi chỉ hoạt động trong DEMO và Firebase Emulator**; adapter Firebase thật vẫn chỉ đọc. Không sửa `lib/`, Rules, DB version, Hosting hay pipeline phát hành.

## Chạy DEMO

Tại thư mục dự án, PowerShell:

```powershell
& 'C:\Program Files\nodejs\node.exe' super_admin/server.mjs --demo
```

Mở [Super Admin cục bộ](http://127.0.0.1:8797), bấm **Mở dữ liệu DEMO cục bộ**, chọn cửa hàng. Không cần npm install/build hoặc Firebase. Cần Node 22+, Dart SDK và `.dart_tool/package_config.json` hiện có của dự án. Nếu SDK ở chỗ khác, đặt `SUPER_ADMIN_DART` tại terminal, không sửa biến hệ thống.

DEMO ghi bền vững vào `super_admin/.state/demo.json` (Git bỏ qua), không tự seed lại khi khởi động. File có checksum, ghi tạm + fsync + rename; lỗi checksum thì dừng, không tự reset. Chỉ chạy một writer: `demo.lock` chứa PID; nếu máy tắt đột ngột, xác minh PID đã dừng trước khi xóa **lock**, giữ nguyên `demo.json`. Dừng bằng Ctrl+C. Không tunnel/public server loopback này.

## Chức năng đã nối UI/API

- Hàng hóa: tạo/sửa, ngừng/ẩn/xóa mềm/khôi phục; lô nhập, số lượng và giá vốn; đính chính đơn vị qua domain có kiểm tra chứng từ.
- Hóa đơn: đính chính snapshot liên hệ/ngày/ghi chú; thay thế đơn bằng đảo phân bổ + checkout gốc, giữ liên kết chứng từ; hủy/trả/xuất đơn giữ. Giá, quy đổi và giá vốn đơn khác giữ nguyên.
- Thu tiền: correct/void giữ lịch sử, thu nợ, điều chỉnh sổ khách; sửa khách, giao hàng và lương.
- Sao chép danh mục hai chiều: chọn field/SKU, dry run, job chunk 1–10, checkpoint/resume/retry/rollback từ cuối. Giữ ID/lô/tồn đích, SKU mới không có tồn. Website chọn nhiều trang hoặc toàn danh mục (tối đa 2.000 SKU, không tự sao chép hàng đã ẩn/xóa). Tạo job từ digest preview, chạy theo checkpoint, retry tạo job cùng yêu cầu không sinh job trùng.
- Data Doctor đọc snapshot toàn phạm vi giới hạn; sửa lượng giữ dựa vào đơn giữ. JSON patch chỉ cho field allowlist; tiền/tồn dùng command nghiệp vụ, không ghi raw JSON.
- Backup đầy đủ một/hai cửa hàng, tải/nhập kiểm tra SHA-256, preview restore đầy đủ/chọn lọc. Backup không chứa Auth, Outbox hoặc nội dung ảnh nằm ngoài Firestore.
- Nhật ký quản trị: receipt + chuỗi hash, before/after immutable, tải JSON, undo qua command bù. Phiên mới hơn/row đổi ngoài revision sẽ chặn undo.

**Luồng chuẩn:** Xem JSON → Chỉnh sửa hoặc Thao tác quản trị → nhập lý do/ID/tham số → xem BEFORE/AFTER và sổ nợ → gõ APPLY. Xóa vật lý cần thêm PURGE SANDBOX. Mọi ghi được server kiểm tra lại actor, digest, revision/generation và beforeimage. Hàng/khách chưa có dependency mới được xóa vật lý; lịch sử tài chính không bị xóa để làm khớp số.

Backup nhập phải có metadata revision/generation hợp lệ, đủ collection và ID duy nhất; dữ liệu số phải là số nguyên an toàn. Mã bản sao, người tạo, thời gian và độ sâu JSON được kiểm tra trước lưu. SHA-256 kiểm tra tính toàn vẹn, không xác thực nguồn phát hành file.

Phục hồi chọn lọc hóa đơn kèm request index **gốc trong backup**, cùng một commit; không tạo mã mới hoặc gán request đã dùng sang đơn khác. Phạm vi chọn lọc cần collection và 1–180 ID khác nhau; thiếu collection thì từ chối thay vì tự chuyển sang phục hồi toàn bộ. Cần có sản phẩm/lô và khách gốc trước; chuyến giao cần hóa đơn gốc. Thiếu quan hệ thì từ chối, không tự tạo dữ liệu thay thế. Snapshot revision hỏng không được mặc định thành 0; revision không thể tăng vượt số nguyên an toàn.

Hoàn tác copy gắn với chỉ số chunk đã chọn. Retry hoặc hai yêu cầu cùng lúc trả cùng receipt, không tự lùi thêm chunk. Nhật ký không cho Undo riêng thao tác thuộc job; dùng **Job sao chép → Hoàn tác chunk cuối** để cập nhật checkpoint đồng thời. Sau cập nhật này, tải lại toàn bộ trang Super Admin nếu tab cũ báo thiếu chỉ số chunk; không cần sửa dữ liệu job hoặc migration.

## Firebase Emulator cô lập

Dùng SDK đã khóa/cài ở `tools/vlxd_backup_safe/node_modules`; không cài thêm dependency. Cố định project **demo-vlxd-superadmin**, hai host phải loopback, không dùng ADC hoặc key production.

```powershell
$env:JAVA_HOME = 'D:\jdk21'
$env:Path = "C:\Program Files\nodejs;$env:JAVA_HOME/bin;$env:Path"
$env:SUPER_ADMIN_UIDS = '<UID tài khoản Auth trong Emulator được cấp quyền hệ thống>'
& 'C:\Users\HOA\AppData\Roaming\npm\firebase.cmd' emulators:exec --only firestore,auth --project demo-vlxd-superadmin --config firebase.emulator.json "node super_admin/server.mjs --emulator"
```

Emulator không tự seed kho. Test riêng bên dưới xóa **chỉ project Emulator này**, tạo fixture và Auth thử. Không chạy test trên phiên Emulator đang cần giữ dữ liệu thử; không bật biến test trên server bình thường.

## Kiểm thử

```powershell
& 'C:\Program Files\nodejs\node.exe' --test super_admin/test/*.test.mjs
$env:JAVA_HOME = 'D:\jdk21'
$env:Path = "C:\Program Files\nodejs;$env:JAVA_HOME/bin;$env:Path"
$env:SUPER_ADMIN_EMULATOR_TEST = '1'
& 'C:\Users\HOA\AppData\Roaming\npm\firebase.cmd' emulators:exec --only firestore,auth --project demo-vlxd-superadmin --config firebase.emulator.json "node --test super_admin/test/emulator.test.mjs"
Remove-Item Env:SUPER_ADMIN_EMULATOR_TEST
```

Bộ Node thường bỏ qua ca Emulator khi biến test chưa bật; ca đó chạy riêng. Regression kiểm tra domain gốc, crash/restart, CAS hai client, mất ACK, stock/debt, backup checksum, quyền/reauth/Origin và rollback copy. Bằng chứng và kết quả cuối ở [PROJECT_STATUS](../PROJECT_STATUS.md).

## Giới hạn và đưa vào sử dụng thật

- Production vẫn khóa toàn bộ mutation. Adapter live chỉ đọc cần ADC/IAM read-only, UID allowlist server và Firebase Web API key công khai; không đặt credential trong frontend/chat/Git. Không kiểm thử adapter này bằng dữ liệu thật trong lượt triển khai.
- Thao tác ghi yêu cầu đăng nhập lại trong 5 phút; demo dùng actor fixture riêng. Owner/Sales không tự là Super Admin. Token chỉ trong RAM browser, kiểm tra revoked/disabled/UID mỗi request.
- Không biết Outbox máy offline, không ép xóa queue/tăng generation. Không thể gọi sandbox là đã nghiệm thu đồng bộ với App 1.0.12 trên thiết bị thật.
- Hard-delete production chưa tương thích client delta cache hiện tại. Cần duyệt tombstone/client gate/migration trước khi mở; không có cờ môi trường mở production writes trong bản này.
- Không đổi SKU có lịch sử, không suy lô/đơn vị gốc còn thiếu; không tự hồi tiền đã chi thực tế. Undo sau nghiệp vụ mới dùng giao dịch bù có đối chiếu, không đè bản cũ. Restore backup chỉ vào sandbox trống hoặc cùng revision, tối đa 180 document/plan.
- Snapshot tối đa 2.000 dòng/collection và 8 MiB/store, plan tối đa 25 command danh mục hoặc một command tài chính/kho; journal list Emulator tối đa 500, DEMO state tối đa 64 MiB. Không cam kết xử lý vô hạn; dữ liệu lớn cần thiết kế job/export streaming riêng trước mở rộng.
- UI nghiệp vụ chuyên sâu có biểu mẫu theo command và JSON nâng cao đã validation; chưa có telemetry thiết bị, quản lý Auth/cấp quyền, Excel import, chuyển tồn giữa kho hay vận hành cloud. Những mục này không tự được bật từ yêu cầu quản trị dữ liệu hiện tại.

Lộ trình chính thức: kiểm thử bản sao staging và tương thích client/Outbox → duyệt quyền IAM/UID và nơi lưu backup/journal → backup có diễn tập phục hồi → duyệt client deletion gate/migration nếu cần → duyệt riêng bản production sắp phát hành. Không deploy hoặc bật billing tự động. Xem [quyết định](../docs/super_admin/SUPER_ADMIN_DECISIONS.md).

## Bản nâng cấp tiếp nối Codex

- Dùng **Thao tác quản trị** hoặc mở **Chi tiết** từ bảng để vào biểu mẫu có sẵn. Nhập số lượng theo đơn vị thực, không dùng dấu phân nhóm; tối đa 4 số lẻ (1,5 = 15.000 nội bộ). Tiền nhập số nguyên VND. Không mặc định giá vốn. Công nợ điền tổng phải thu/đã thu đúng sau điều chỉnh, không phải trường adjustment. Các trường chưa biết để trống; không suy giá hay số lượng lịch sử.
- Sao chép: chọn nguồn/đảo chiều, phạm vi (chọn nhiều trang/toàn danh mục), trường và xử lý trùng → xem trước → nhập COPY/lý do → tạo job → chạy chunk kế tiếp hoặc tối đa 10 chunk/lần. Digest và per-row hash khóa phạm vi đã xem. Job cũ không có `reviewedRows` giữ cơ chế revision trước đây; không tự migration. Nếu dữ liệu đổi, dừng và phân tích lại; không ghi đè để ép job chạy.
- Backup: chọn một hoặc hai cửa hàng; phục hồi cần chọn cửa hàng đích và phạm vi rõ ràng, không tự biến ID chọn lọc thành full restore.
- Khi thiếu Dart hoặc `.dart_tool/package_config.json`, dashboard vẫn xem số lượng document và báo chưa xác định số tiền. Phải khôi phục SDK/package_config và kiểm thử trước khi dùng các command. `flutter pub get --offline` ở root chỉ cần khi package_config không có; không build lại Windows.
- Giữ server loopback và production chỉ đọc. Không tunnel hoặc đưa demo ra Internet. Online đòi hỏi backend được host từ xa có thể chạy Dart domain, xác thực UID/IAM, HTTPS, nơi lưu backup/audit, xác minh chi phí; không chỉ upload thư mục public lên Hosting. Chưa quyết định nhà cung cấp, không tự bật billing.

## V2 — giao diện nghiệp vụ

Mục Công cụ nâng cao và JSON mặc định đóng. Tìm kiếm nhiều trang (1.500 bản ghi/loại/cửa hàng), so sánh danh mục (2.000/cửa hàng), trang hàng ngừng/ẩn/xóa mềm, sửa hàng loạt tối đa 25 hàng và CSV trang đang xem. Form hóa đơn chọn hàng theo tên, phục hồi chọn bản ghi từ backup. Vẫn chỉ ghi sandbox; xem PROJECT_STATUS.md để biết kết quả và giới hạn kiểm thử.

## V3 — bản nâng cấp tích lũy giao diện và nghiệp vụ

- Chuyển hàng: chọn cửa hàng gửi/nhận, hàng và lô có thể xuất, nhập số lượng thực tế. Đích phải có cùng mã, đơn vị và quy đổi. Kế hoạch hai cửa hàng dùng command domain hiện có, kiểm tra bảo toàn lượng/giá vốn, lưu cùng một giao dịch atomic; phiếu chuyển không tính như mua hàng. Muốn chuyển lại dùng phiếu chuyển ngược, không xóa lịch sử. Chưa nghiệm thu Dart và Emulator cho chức năng mới.
- Nhập danh mục từ Excel: dùng mẫu CSV UTF-8, tối đa 25 dòng/lần; chỉ danh mục. Không ghi tồn/lô, không đổi mã/đơn vị hàng đã tồn tại. Xem trước và xác nhận như thao tác cũ.
- Báo cáo theo khoảng ngày giờ Việt Nam: giá trị các đơn hiện ở trạng thái Đã bán; không phải dòng tiền trong kỳ hoặc doanh thu thuế. Giới hạn 2.000 chứng từ/cửa hàng; nếu thiếu dữ liệu thì không báo tổng đầy đủ.
- Xem hóa đơn/lô/phiếu liên quan từ chi tiết hàng. Kiểm tra dữ liệu thêm mã trùng không phân biệt hoa thường, lô thiếu, hàng thiếu và lượng giữ. Không tự xóa chứng từ đã sử dụng hoặc tự tạo số liệu bù.
- Tài khoản: DEMO có hồ sơ quyền mẫu bền vững (không tạo đăng nhập thật). Emulator cấp quyền theo cửa hàng cho tài khoản Auth thử đã tồn tại, thay đổi vai trò/khóa quyền, lưu lịch sử giao dịch và bảo vệ quản trị hệ thống/chủ cuối cùng. Chưa nghiệm thu SDK Emulator cho phần mới. Không thay mật khẩu, khóa Auth toàn hệ thống hay thu hồi phiên; quyền production vẫn chỉ đọc. Mẫu không mô phỏng được xác thực thực tế.
- Sao lưu tự động DEMO: khi server chạy, kiểm tra mỗi 15 phút và tạo tối đa một bản/ngày Việt Nam từ state đã ghi bền vững. Lưu `super_admin/.state/automatic_backups/`, tối đa 14 bản, không tự xóa hoặc thay thế bản cũ. Xem/tải trong Sao lưu và khôi phục. Không gồm hồ sơ tài khoản, nhật ký quản trị ngoài snapshot, Outbox, ảnh ngoài Firestore. Không sao lưu lúc máy tắt; cần lưu bản sao ra ổ khác khi dùng dài hạn.
- Thông tin kỹ thuật mặc định thu gọn; ngày giờ dùng lịch chọn, tên vai trò tiếng Việt, các thao tác thường dùng xuất hiện ở dashboard. Không thay đổi dữ liệu thật, Rules, code Flutter hoặc bản 1.0.12.

### Điều kiện đưa lên Internet và production

Bản V3 vẫn chỉ chạy loopback, không phải bản đã phát hành online. Không mở port, tunnel hoặc công khai demo. Cần host có Node + Dart domain và SDK đã khóa, HTTPS, IAM/UID riêng, secret manager/ADC và kho backup bền vững, xác minh chi phí trước chọn dịch vụ; Firebase Hosting tĩnh đơn thuần không chạy backend này. Production vẫn khóa ghi, hard-delete cần tương thích client offline, telemetry cần cập nhật chính ứng dụng và test nhiều thiết bị. Không thể bảo đảm hoàn chỉnh các phần đó chỉ bằng ZIP Super Admin. Không tự bật billing hoặc triển khai.

## V4 — thao tác chọn hàng và gói chuẩn bị web

- Tích chọn hàng hiển thị thanh thao tác ngay (chỉnh sửa, sao chép sang cửa hàng kia, ngừng bán, xóa mềm, bỏ chọn). Có ô chọn tất cả hàng hợp lệ đang hiển thị, trạng thái chọn một phần và tô dòng đã chọn. Lọc trang sẽ bỏ chọn dòng bị ẩn, chuyển trang/cửa hàng xóa lựa chọn. Chọn hàng rồi sao chép sẽ chuyển đúng cửa hàng và danh sách đã chọn; đảo chiều không giữ nhầm lựa chọn.
- Chỉnh sửa/ngừng bán/xóa mềm nhóm tối đa 25 sản phẩm, cùng một loại thao tác, lý do và kiểm tra phiên bản trang. Domain Dart kiểm tra từng hàng; cả nhóm chỉ được ghi khi kế hoạch hợp lệ. Xóa mềm giữ bản ghi kỹ thuật và lịch sử; không xóa hàng có lô, tồn, chứng từ. Xóa vật lý không đưa vào thanh thao tác hàng loạt. Vẫn sandbox-only.
- Sau khi xem trước sao chép và xác nhận, hệ thống tạo lần sao chép và tự chạy tối đa 10 nhóm, hiển thị tiến độ thực; nếu gián đoạn, mở tiến độ để tiếp tục từ vị trí lưu. Không khởi chạy lại toàn bộ.
- Chế độ online chỉ xem: cấu hình Origin HTTPS chính xác, adapter live rõ ràng, từ chối mọi adapter ghi/DEMO/Emulator và origin/host sai; HSTS khi chạy qua proxy HTTPS. Có gói Docker chuẩn bị độc lập; không đổi Firebase Hosting site đang dùng, không cấp quyền, không bật billing. Xem `deploy/README_ONLINE.md`.
