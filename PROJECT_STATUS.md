# Tiến độ VLXD Hai Sóc – Bảy Hải

Cập nhật: **07/12/2026**, Asia/Saigon. Đây là điểm tiếp tục công việc; kết quả cũ không thay thế kiểm tra mới.

## Rà soát hiệu năng và ổn định Web/PWA — 07/12/2026 (đã phát hành 1.0.23+24)

**Phát hành** (người dùng yêu cầu đẩy lên Web/PWA và Windows):
- Web: **1.0.23+24**, mã bản `03C31DD2093DE8639224539D`, chỉ Hosting, tắt tự gửi Outbox. Trang thật khớp 43/43 tệp, đều `no-cache`; Edge ẩn giữ 1.0.22 đã lên 1.0.23 (thử bằng hai gói trên localhost), mở mới trang thật ra màn chọn cửa hàng, không lỗi trang.
- Windows: đã cài 1.0.23 trên máy này (trước đó 1.0.20), tắt tự gửi Outbox. 23/23 tệp cài khớp build, mở được rồi đóng, 8/8 tệp dữ liệu cục bộ giữ nguyên SHA-256 (chưa chọn cửa hàng). Bộ cài `release/installers/VLXD_App_Setup_1.0.23.exe`, chưa ký, SHA-256 `B33D524CA9EDAE243A044070C22DAE50100F27564AEDC3C128FB8A86D7DF9F20`. Bản sao dữ liệu `D:/VLXD_Backups/windows-before-1.0.23-20261207-192431`.
- Quay lui Web: `firebase deploy --only hosting --project vlxd-bay-hai --config .qa/release-1.0.22/firebase.json`. Quay lui Windows: bộ cài 1.0.20.
- Không đụng Rules, schema, Super Admin hay dữ liệu thật. Đã push lên `main` ngày 07/12 theo yêu cầu.

Phạm vi: 6 lỗi người dùng gặp và rà soát mở rộng. Đo trên Edge + Firebase Emulator `demo-vlxd-tests`, CPU chậm 4 lần; **chưa thử trên iPhone/Android thật**. Không đụng Rules, schema, xác thực, Outbox hay dữ liệu thật.

**P0 — đã sửa**
- Mạng chậm không tải nổi dữ liệu lần đầu: lượt thử 25 s rồi 12 s, hết lượt là báo lỗi (thử 1,6 Mbps, 100 hàng có ảnh: sau 170 s vẫn chưa vào được). Nay tải toàn bộ được chờ 120 s, không bị mở lại kết nối giữa chừng; sau 12 s màn chờ báo "Kết nối chậm". Cùng cấu hình: vào được sau 45 s.

**P1 — đã sửa**
- Đăng nhập xong phải tải lại mới đồng bộ; bấm đồng bộ chờ rất lâu: không có gì mở lại kết nối Firestore bị treo. Nay đọc tài liệu nhỏ quá 10 s (hoặc quay lại sau 30 s ở nền) thì tắt/bật mạng Firestore (không khi đang ghi, tối đa 20 s một lần, không được treo); nút đồng bộ trả lời trong 15 s, chỉ báo thành công khi máy chủ xác nhận.
- Ô tìm kiếm Bán hàng mất bàn phím: ô bị dời vào danh sách khi thân trang thấp hơn 430 px. Nay ô luôn đứng đầu.
- Bàn phím che ô nhập và nút thanh toán trong giỏ trên điện thoại: bottom sheet cao cố định 90%. Nay giỏ kết thúc trên bàn phím.
- Giật/đứng màn hình khi dữ liệu có nhiều ảnh: mỗi lần kiểm tra máy chủ sao chép toàn bộ dữ liệu qua JSON và ghi lại bản lưu dù không đổi. Nay sao chép theo cấu trúc; revision không đổi thì chỉ cập nhật giờ xác nhận. Đo cùng cấu hình (400 hàng có ảnh, 200 khách, 1200 đơn): đăng nhập tới dữ liệu mới nhất 24 s → 10 s; giao diện còn bận sau đó 15 s → 4 s; lần đứng dài nhất 10 s → 2,6 s.

**P2 — đã sửa**
- Ảnh sản phẩm giải mã lại mỗi lần cuộn quay lại, giữ trùng trong RAM.
- Mã lỗi kỹ thuật (`deadline-exceeded`) hiện trên thanh trạng thái; nay chỉ còn ở "Sao chép chi tiết".
- Giao dịch chưa đồng bộ trống trên iPhone là đúng thiết kế (riêng theo máy và tài khoản); đã ghi rõ trên màn hình.

**Cần duyệt (chưa làm)**
- Mỗi lần mở app tải lại toàn bộ dữ liệu, gồm ảnh trong tài liệu sản phẩm. Dùng bản lưu trên máy làm mốc để chỉ tải phần đổi sẽ giảm mạnh thời gian và lượt đọc; đổi cơ chế đồng bộ nên cần duyệt.
- Khi dữ liệu đổi, bản lưu cục bộ vẫn ghi lại cả bộ (kèm ảnh) trên luồng giao diện; tách ảnh khỏi bản lưu là đổi định dạng lưu cục bộ.

**P2 — còn lại, chưa sửa**
- Với 400 hàng và CPU chậm 4 lần, gõ tìm kiếm trễ 0,2–0,4 s mỗi ký tự; chuyển trang còn lần đứng 0,6–1,2 s.

**P3 — chỉ ghi nhận**
- Công nợ mỗi khách quét lại toàn bộ đơn (số khách × số đơn); chưa đáng kể ở quy mô hiện tại.

**Chưa xác minh trên máy thật**
- Lỗi vuốt khi bàn phím mở bị trễ 1–2 giây: không tái hiện được trên máy tính; đã bỏ hai nguồn tốn CPU/giải mã nêu trên, cần thử lại trên iPhone.
- Bàn phím iOS, gõ Telex/VNI, vòng đời PWA ở nền, Android, xoay màn hình.

**Kiểm tra:** `flutter analyze` sạch; 800/800 ca Flutter đạt. Edge + Emulator: đăng nhập tự đồng bộ, Firestore treo thì báo "Kết nối chậm" sau 15 s và tự phục hồi không tải lại, ô tìm kiếm giữ chữ và con trỏ khi màn hình co.

## Cập nhật phiên bản Web/PWA — 07/12/2026 (1.0.22+23, đã thay bằng 1.0.23+24)

- Bản **1.0.22+23**, mã bản `32DF47F531F6D1505241F246`, người dùng duyệt deploy 07/12; chỉ Hosting, build `-DisableAutoSync`; không đụng Rules, Windows, Super Admin hay dữ liệu thật. Đã push `n5a/money-entry` và `main` ngày 07/12 theo yêu cầu, sau analyze và 787 ca Flutter đạt; mọi mã đang chạy, kể cả phần Codex, đã nằm trong Git. Khác 1.0.21 ở `offline-sw.js`: tệp trùng SHA-256 và module Firebase được chép từ cache cũ, chỉ tải tệp đổi (18 ca Node đạt).
- Kiểm tra trang thật: 43/43 tệp khớp build, 14/14 đường dẫn mẫu `no-cache`. Edge ẩn giữ sẵn 1.0.21 mở **một lần** đã sang 1.0.22, worker chỉ tải manifest, `version.json`, `build.json` (mã Dart không đổi); giữ localStorage, mở offline được, cache cũ tự dọn, không lỗi trang. Khi mã Dart đổi, thử local tải khoảng 6,5 MB chưa nén thay vì 38 MB.
- Quay lui: `firebase deploy --only hosting --project vlxd-bay-hai --config .qa/release-1.0.21/firebase.json` (gói khớp 43/43 bản chạy trước đó); máy nhận bản quay lui ở lần mở kế tiếp.
- Mạng chậm: F5 chờ tối đa khoảng 20 giây rồi mở bản cũ, tải xong mới hiện "Có phiên bản mới".

Lịch sử đợt đầu (1.0.21+22):

- Người dùng duyệt deploy Web ngày 07/12. Đã phát hành **1.0.21+22** lên https://vlxd-bay-hai.web.app lúc 17:05, chỉ Hosting, build `-DisableAutoSync`, mã bản `BFCF8520A0D3370E02580A10`. Mã app so với bản 1.0.20+21 chỉ thêm phần cập nhật phiên bản. Không đụng Rules, Windows, Super Admin; không đăng nhập hoặc ghi dữ liệu thật.
- Sau deploy: 43/43 tệp công khai khớp bản build; 14 đường dẫn mẫu đều `Cache-Control: no-cache`, wasm đúng `application/wasm`. Edge ẩn giữ sẵn PWA 1.0.20 đã lên 1.0.21, giữ localStorage, kiểm tra cập nhật báo mới nhất, mở offline được, cache cũ tự dọn, không lỗi trang.
- Quay lui: gói `.qa/release-1.0.20/public` (39/39 tệp khớp bản đang chạy trước deploy), chạy `firebase deploy --only hosting --project vlxd-bay-hai --config .qa/release-1.0.20/firebase.json`. Worker 1.0.20 không `skipWaiting`, nên sau quay lui máy chỉ đổi khi đóng hết tab/PWA.
- Nguyên nhân F5 vẫn thấy bản cũ: `web/offline-sw.js` trả `index.html` và tệp ứng dụng từ cache trước, không `skipWaiting`, nên bản mới chờ đến khi đóng hết tab/PWA; Ctrl+F5 bỏ qua Service Worker nên mới thấy. Ngoài ra chỉ kiểm tra khi load/focus, và `main.dart.js`, wasm, asset, đường dẫn sâu được Hosting cho cache 1 giờ.
- Sửa: Service Worker tải đủ bản mới, đối chiếu SHA-256 rồi mới nhận quyền; trang đang mở giữ đúng tệp bản cũ; cache cũ chỉ xóa khi không còn trang dùng. `web/app-update.js` kiểm tra khi mở, F5, quay lại từ nền, có mạng lại và mỗi 30 phút; chỉ tự tải lại trước khi app khởi động (một lần cho mỗi bản). Khi app đang chạy chỉ hiện "Có phiên bản mới" (**Cập nhật ngay** / **Để sau**); không cập nhật khi đang lưu giao dịch, đang mở hộp thoại thì phải bấm lần hai. Cài đặt có phiên bản hiện tại và **Kiểm tra cập nhật**. Không đụng IndexedDB, localStorage, đăng nhập, Outbox.
- Phiên bản tự động: `tools/build-web-offline.ps1` sinh `build.json` và hash từng tệp; mã bản đổi khi bất kỳ tệp hay Service Worker đổi. `firebase.json` đặt `Cache-Control: no-cache` cho mọi tệp.
- Super Admin không bị lỗi F5 (chỉ dùng mạng, `no-store`); thêm thông báo khi tab/PWA để mở lâu trong `super_admin/integration/public/pwa.js`. Khóa phát hành giữ nguyên.
- Đã kiểm tra: `node --test tools/pwa-worker.test.mjs tools/pwa-update.test.mjs` (15), `super_admin/online/pwa.test.mjs` (3), `flutter test test/app_update_test.dart test/widget_test.dart test/ui_layout_test.dart test/finance_settings_test.dart`, analyze. Edge ẩn với app mẫu: nâng từ worker cũ, F5, kiểm tra khi đang mở, offline, giữ localStorage/IndexedDB. Bản build thật cấu hình Emulator hiện đúng thông báo. Chưa chạy toàn bộ suite, chưa thử PWA cài trên điện thoại.
- Máy đang dùng 1.0.20+21 trở về trước: lần mở đầu tiên sau deploy vẫn là bản cũ (worker cũ phục vụ, đồng thời tải bản mới); F5 hoặc đóng-mở sau khi tải xong mới là bản mới. Thử trên localhost là lần thứ hai; trên trang thật lần thứ hai còn đang tải, lần thứ ba mới đổi.
- Super Admin chưa phát hành phần thông báo này; cần duyệt và dựng gói riêng.
- Mã gửi phiếu nhập của Codex (bản 1.0.20+21, 11 file) đã commit riêng ở `a4fe1f2`.

## Gửi phiếu nhập kho khi có mạng — 07/12/2026

- Phiếu nhập tồn trước đây luôn xếp vào Outbox. Bản Web/PWA 1.0.19+20 tắt tự gửi hàng đợi, nên các phiếu này chờ gửi thủ công ngay cả khi có mạng.
- Mã local gửi ngay phiếu mới theo luồng giao dịch Firestore có sẵn, cập nhật tồn theo phản hồi máy chủ. Phiếu chắc chắn chưa gửi do kết nối nằm lại trên máy. Phiếu chưa rõ kết quả giữ nguyên mã và phải đối chiếu trên máy chủ trước khi gửi lại. Phiếu mua có thanh toán hoặc công nợ vẫn giữ chốt đối chiếu giao dịch cũ. Màn hình mang tên **Giao dịch chưa đồng bộ**.
- 227 ca Flutter và 6 ca Firestore Emulator đạt. Đã kiểm tra nhập tồn có và không có NCC, trả đủ, trả một phần, ghi nợ, mất phản hồi và từ chối ghi trùng cùng mã trong từng cửa hàng. Analyze và kiểm tra diff đạt.
- Đã phát hành Web/PWA **1.0.20+21** lên Hosting chính thức cho hai cửa hàng theo duyệt ngày 07/12. Phiên bản Hosting `77119525a4ed3847`, cache `6EF1F3D675C877E90CD3F18B`. Kiểm tra tệp công khai khớp 41/41 và URL gốc khớp index, header cập nhật đúng, 3 ca Service Worker đạt. Bản quay lui `b2e09fc318ba5ca6`, gói `.qa/release-1.0.19/public`.
- Chỉ deploy Hosting với `-DisableAutoSync`. Không đăng nhập, ghi dữ liệu thật hoặc gửi các phiếu đang chờ. Chưa kiểm tra PWA đã cài trên thiết bị thật.
- Đã cài Windows **1.0.20+21** trên máy này ngày 07/12, tắt tự gửi Outbox. 23/23 tệp cài đặt khớp bản build và 8/8 tệp dữ liệu cục bộ giữ nguyên SHA-256 sau lần mở kiểm tra, trước khi chọn cửa hàng. Bộ cài `release/installers/VLXD_App_Setup_1.0.20.exe`, SHA-256 `EA20FA15FA12BB5A101B3FD14962B16EDC7466EF50575F25CB2E6D0B2608FEA6`. Bản sao cục bộ `D:/VLXD_Backups/windows-before-1.0.20-20261207-162756`. Bản quay lui là bộ cài 1.0.19.

## Nhập tồn kiểm kê Bảy Hải — 07/12/2026

- Đã nhập gói người dùng duyệt qua Super Admin, chỉ Bảy Hải. Bản xem trước có 50 bản ghi mới và không sửa/xóa bản ghi cũ. Đọc lại Firestore revision 119, khớp 14 mặt hàng, 8 NCC, 4 nhóm, 14 lô, 15 ảnh và tổng giá vốn 35.241.500 đ. Không có hóa đơn bán, công nợ NCC hay chi quỹ phát sinh từ lần nhập.
- Bản sao trước nhập ở `D:/VLXD_Backups/vlxd-before-bay-hai-import-20261207/bay-hai.json`, revision 118. Kiểm tra nội dung tại `.qa/bay-hai-import-20261207`. Hai Sóc ngoài phạm vi thao tác.

## Super Admin sửa REST 502 và lưu trữ lịch sử — 07/12/2026

- Đã phát hành Super Admin production `c039d732-83b5-40b3-8e66-0fbc43269927` từ `6173fef` theo yêu cầu. Bản quay lui `be9f8508-fb33-4f4e-a822-a315db724296`. Đối chiếu 16/16 tệp và cấu hình quản trị. Phiên Edge đã xác thực mở đủ bốn trang ở cả hai cửa hàng. Kiểm tra dữ liệu báo Bảy Hải chưa có dữ liệu nghiệp vụ, Hai Sóc có 5 mục đồng bộ cần đối chiếu. Lịch sử sao chép chưa có bản ghi. Lịch sử nghiệp vụ đọc được ở cả hai cửa hàng, chưa đặt mốc làm mới. Không chạy thao tác ghi dữ liệu hoặc thử hoàn tác/khôi phục trên production.

- Runtime Cloudflare local tái hiện `Illegal invocation` khi lớp REST đặc quyền gọi `this.#fetcher(...)`; phiên bản Pages đang chạy chứa cách gọi này. API danh mục dùng lời gọi `fetcher(...)` độc lập. Bản sửa gọi đúng ngữ cảnh, phân biệt lỗi mạng/hết thời gian/quyền/lỗi Firestore và thử lại tối đa một lần cho lượt đọc an toàn. Ba danh sách quản trị hỗ trợ tải thêm, chi tiết sao chép chỉ tải khi mở.
- Lịch sử nghiệp vụ có mốc lưu trữ một lần cho hai cửa hàng. Chỉ ghi mốc chung trong bộ điều khiển khi quản trị viên xác nhận thao tác. Chứng từ audit, lịch sử quản trị, bản hoàn tác và bản sao lưu giữ tại chỗ. Kiểm tra chỉ đọc 43 bản audit Bảy Hải và 294 bản Hai Sóc đều có revision hợp lệ trong phạm vi kho.
- 17 test API/Cloudflare và 3 test Firebase Emulator đạt, gồm cửa hàng trống/có dữ liệu, phân trang, lưu trữ rồi hoàn tác và chuyển kho hai chiều. Edge chạy bốn trang và luồng lịch sử với API mẫu, Cloudflare bundle local dựng thành công. Chưa deploy, chưa đặt mốc lịch sử trên dữ liệu thật.

## Super Admin chuyển hàng giữa hai cửa hàng — 07/12/2026

- Bản UI local: tự chọn lô duy nhất, giải thích trường hợp thiếu lô/hết khả dụng, tính tồn lô còn lại khi nhập và có nút **Chuyển hết**. Tách lựa chọn hàng nhận bằng radio và kiểm tra mã mới kể cả khi trùng hàng đã ẩn. Chẩn đoán chỉ đọc ghi nhận danh mục Bảy Hải chưa có sản phẩm, 62 sản phẩm đang hoạt động ở Hai Sóc chưa có lô trong bản ghi. App không tự tạo lô để bù dữ liệu thiếu. Đạt 12 ca nghiệp vụ, 2 ca Emulator, 13 ca đọc dữ liệu/API và Edge mẫu ở 390/1440 px. Chưa phát hành bản UI này.

- Đã phát hành lên Cloudflare Pages production `vlxd-admin` theo yêu cầu ngày 07/12. Deployment `be9f8508-fb33-4f4e-a822-a315db724296` từ commit `91d8323`. Bản quay lui `36e5bed0-eb45-40ea-9b85-627858f59e28`. Xác nhận 16/16 tệp công khai khớp gói phát hành, trang chính công bố chế độ cho ghi với 71 lệnh và API chuyển kho yêu cầu đăng nhập. Phát hành mã Super Admin, không tạo giao dịch production.

- Chọn hàng nhận theo ID hoặc sao chép thành mã mới. Phiếu hiển thị mã hai đầu, lượng gửi/nhận và tồn dự kiến. Backend chỉ cho phép quy đổi khác đơn vị chính khi danh mục có hệ số rõ ràng, người dùng xác nhận và số lượng cùng giá vốn quy đổi chính xác. Hai đầu ghi cùng phiếu, lưu ID đối ứng và nguồn gốc lô. Cặp gợi ý do người dùng lưu trên trình duyệt, dùng được hai chiều và có thể thay hoặc hủy.
- 11 ca Super Admin đạt, gồm Dart domain, sao chép, quy đổi, chuyển ngược, mất phản hồi, bản xem trước cũ và lỗi lưu giả lập. Edge ở 390/1440 px qua luồng chọn, tìm không dấu và nhớ/hủy liên kết với API mẫu.
- `node tools/vlxd.mjs test-emulator backend-emulator` đạt 2/2 trên Auth và Firestore Emulator `demo-vlxd-superadmin`. Phiếu mẫu chuyển 2,88 m² (90.000 đ/m²) thành 2 thùng (129.600 đ/thùng), rồi chuyển ngược 1 thùng thành 1,44 m². Tổng giá trị hai kho của cặp hàng mẫu là 1.230.000 đ ở cả ba mốc. Gửi lại từng phiếu trả đúng biên nhận và giữ nguyên ảnh chụp dữ liệu, gồm cả tồn, phiếu kho và phiên bản. Chưa thử trên điện thoại thật.

## Chốt phiên bản 1.0.19+20 — kết thúc giai đoạn phát triển (05/12)

Chủ yêu cầu chốt bản và kết thúc giai đoạn phát triển. Từ đây chỉ vận hành; sửa mã hoặc tác động production khi chủ yêu cầu mới.

| Phần | Đang chạy | Quay lui |
|---|---|---|
| Firestore Rules | `aea740f5-0798-42d9-b024-b6e476761fd5` | bản `0ef0010b-…` |
| Web/PWA 1.0.19+20 | Hosting `b2e09fc318ba5ca6`; chủ báo chạy tốt | `0e2bf9e8f7104521` (1.0.18) |
| Windows 1.0.19+20 | cài trên máy này; chủ báo chạy tốt | bộ cài 1.0.18 |
| Super Admin | Pages `36e5bed0-eb45-40ea-9b85-627858f59e28`, mở ghi `vlxd-admin-1.0.0`, 71 lệnh; chủ báo đăng nhập được | `73db3f63-a6cb-42b0-b3a2-b74644d2057d` |

- Lệnh, đường dẫn gói, sao lưu và giới hạn: `docs/nghiem-thu-phat-hanh-1.0.19.md`.
- Mã nguồn giữ khóa Super Admin (`RELEASE_READY=false`); gói mở ghi nằm ngoài Git.
- Chưa nghiệm thu, ghi nhận mang sang: máy in/PDF, PWA cài trên điện thoại, gửi tay khi mất mạng, đơn vượt tồn trên máy thật; ghi dữ liệu bằng Super Admin mới; diễn tập khôi phục; điều kiện `docs/super_admin/GO_LIVE.md`. Chưa dựng APK/iOS. Máy Windows khác (nếu có) chưa cập nhật.
- P3 ghi nhận ở các mục dưới, không sửa trong đợt này.

## Kế hoạch hoàn thiện (người dùng duyệt 05/12/2026)

Nguyên tắc: mục "Nguyên tắc của đợt hoàn thiện" trong AGENTS.md. Rules và Web/PWA 1.0.19 đã deploy production 05/12, Windows máy này đã cài 1.0.19; nhánh `n5a/money-entry` và `main` đã push (repo công khai).

| # | Nhóm | Trạng thái |
|---|---|---|
| 1 | N5b: chống ghi trùng trả hàng NCC, trả hàng khách | xong mức checkpoint local 05/12 (mục N5b dưới) |
| 2 | PH1–PH8: chỉ giữ vấn đề ảnh hưởng an toàn dữ liệu/nghiệp vụ; đổi Rules phải xin duyệt | xong 05/12; Rules PH1/PH2 đã soạn và qua Emulator, đã deploy 05/12 |
| 3 | Logic nghiệp vụ; kiểm tra dữ liệu nhập đúng/sai/thiếu và thông báo | xong 05/12 (mục nhóm 3) |
| 4 | UI/UX: N2, N3; chuẩn hóa Web/PWA, Windows, Super Admin | xong phần P2 05/12 (mục nhóm 4) |
| 5 | Nghiệm thu cuối (suite, Rules, Windows integration, build) | đạt trên máy này 05/12 (mục nghiệm thu); chưa thiết bị thật, chưa phát hành |

### Nhóm 4: UI/UX — 05/12 (commit local; mã vấn đề theo `.qa/uiux-baseline/BAO_CAO_GIAI_DOAN_0.md`)

- N2: bảng công nợ giữ cột "Còn nợ" theo bề rộng khung (hẹp thì thẻ). N3: màn bán hàng thấp hơn 430 px cuộn tới được sản phẩm, thanh giỏ ghim đáy.
- C5: nút "Chốt đơn" ghim đáy khung giỏ máy tính. C2: danh sách hóa đơn thu gọn cột hoặc chuyển thẻ để không khuất cột tiền. C3: số tiền trên thẻ thu nhỏ thay vì ngắt giữa chữ số.
- C1: mốc giao diện máy tính 980 px để cửa sổ Windows nhỏ nhất giữ menu ngang; chiều cao tối thiểu Windows hạ 700 → 560.
- C6/T6: form thêm/sửa hàng hỏi trước khi bỏ dữ liệu đang nhập; hàng mới không điền sẵn giá. Super Admin hỏi trước khi rời bước chỉnh sửa đã nhập.
- C7: Super Admin ghim cột tên (mọi cỡ) và cột thao tác (từ 768 px); giữ dạng bảng cuộn ngang đã duyệt 02/12. Đã xem bằng bảng mẫu trên Edge không giao diện ở 390/780/1024, chưa chạy trên Super Admin thật.
- T7: đăng nhập bỏ trống báo ô còn thiếu; sai mật khẩu không mất tên tài khoản.
- P3, chỉ ghi nhận: C4 (menu quanh 1000–1120 px), T1–T5 (Super Admin: đang tải, trạng thái sau lưu, vị trí lỗi, bảng lô điện thoại, zoom), T8 (lý do khóa giỏ sau lưu offline; nút nay nằm trong cụm ghim, chưa thử riêng), T9 (chờ SDK), T10 (câu cửa hàng trống).

### Kết quả sàng lọc PH1–PH8 — 05/12 (commit local, chưa push/deploy)

Nội dung gốc của từng mục ở phần "Điều kiện BẮT BUỘC trước phát hành" bên dưới.

- **PH1, PH2 — đã soạn Rules, qua Emulator và deploy 05/12** (mục ngay dưới).
- **PH3 — đã đủ chặn:** lưu lại trong cùng hộp thoại không ghi trùng (thông báo rõ hơn); domain vốn từ chối tạo hàng trùng tên, đơn vị, quy cách nên mở hộp thoại mới nhập lại cũng không cộng hàng/nợ lần hai (thêm test). Đường này vẫn không qua Outbox; đổi một trong ba yếu tố thì không nhận ra.
- **PH4 — đã vá:** phiếu nhập lưu số lần kiểm kho lúc lập; đã kiểm thêm thì không ghi. Phiếu lưu từ trước giữ cách cũ.
- **PH5 — đã mở lối ra:** chủ đóng được đơn bán chưa xác minh mà máy chủ không có (kể cả bán âm, bị từ chối sau lượt chưa rõ): dấu `abandon-<mã>` cùng giao dịch, mã không ghi được nữa. Thay quyết định N1 "giữ bản ghi". Còn lại, chấp nhận giữ: bản của tài khoản khác trên cùng máy chủ không xử lý được; phạm vi khóa khác giữ nguyên; phép đoán "chứng từ giống ghi sau" chỉ dùng để từ chối gửi lại.
- **PH6 — xong:** Windows integration đạt 2/2. Nguyên nhân lượt hỏng: bộ đệm Firestore demo trên đĩa còn từ lượt trước; test nay dùng tên ứng dụng phụ riêng mỗi lượt và xóa bộ đệm demo của ứng dụng mặc định (chỉ đổi tên chưa đủ).
- **PH7 — đã vá hai đường:** chuyến giao giữ một mã mỗi hộp thoại; không sửa tay lương khi máy còn `salaryPay` chưa xác minh của dòng đó. Chấp nhận giữ: các đường ghi thẳng chỉ dựa trạng thái/mã gốc/số tuyệt đối; trả NCC từ Super Admin chưa đánh giá.
- **PH8 — chấp nhận là giới hạn**, không thêm mã.

### Rules PH1/PH2 — 05/12 (commit local; người dùng duyệt và ĐÃ deploy production)

- **Deploy 05/12 16:22:** Rules live `0ef0010b-…` → `aea740f5-0798-42d9-b024-b6e476761fd5`, đọc lại trùng repo; billing tắt; không đọc/ghi dữ liệu cửa hàng. Chưa xác nhận trên máy thật bản 1.0.18 ghi được; chưa kiểm Outbox và chưa sao lưu trước deploy. Lệnh quay lui: `docs/nghiem-thu-phat-hanh-1.0.19.md`.

- **Đổi trong `firestore.rules`, chỉ thêm điều kiện tạo mới:** dấu `offline-*` phải đúng loại thao tác và đi cùng chứng từ trong cùng giao dịch (khóa mã: chỉ chủ, không kèm chứng từ); `abandon-*` chỉ chủ, khi chưa có biên nhận đơn; `reconcile-*` chỉ chủ; mã đơn đã đóng không tạo được đơn; mã chứng từ đã có dấu `offline-<mã>` không tạo thêm được. Quyền đọc và nghiệp vụ khác giữ nguyên.
- **Bằng chứng (chỉ `demo-vlxd-tests`):** Rules dự án, chốt phát hành trả một phần và sao lưu 36/36 (chủ, nhân viên, hai cửa hàng, dấu giả, vượt khóa mã); phát lại đường ghi mới 104/104; chứng từ tiền N5a 64/64; bộ ghi sinh từ mã bản phát hành `40acdc4` 38/38.
- **Web release + Emulator với Rules mới:** trả hàng 11/11; chứng từ tiền 37/37; phiếu nhập, gửi Outbox, quyền 31/31; đóng đơn chưa có và kết thúc đối chiếu 5/5. Super Admin hỏi trước khi rời biểu mẫu 14/14 (preview + Emulator, 1366 và 390 px). Không chạy lại toàn bộ suite Flutter vì không đổi mã Dart.
- **Thứ tự cập nhật đề xuất:** (1) giữ Rules live `0ef0010b-…` làm bản quay lui; (2) deploy Rules mới trước (gồm cả điều kiện `supplierReceipt` chưa live), bản 1.0.18 vẫn ghi được, dữ liệu cũ không đổi; (3) phát hành app mới (gửi Outbox thủ công, `VLXD_PARTIAL_RETURN_REVIEWED=true`); (4) kiểm tra sau phát hành ở từng cửa hàng. Trục trặc thì trả Rules cũ; theo đọc Rules, app mới vẫn ghi được nhưng mất cưỡng chế.
- **Giới hạn:** Rules không buộc mọi chứng từ phải kèm dấu (máy bản cũ, đường ghi thẳng); `receive-stock.v1`/`collect-payment.v1` chỉ đòi sản phẩm/đơn được ghi cùng giao dịch; không kiểm nội dung `operationPayload`; tạo phiếu trả NCC có hoàn tiền sát trần 1000 biểu thức từ trước (phần dư đo được giảm từ 31 còn 23 đơn vị đệm), thêm điều kiện sau này phải đo lại.
- `super_admin/integration/firestore.epoch.rules` và `super_admin/migration/rules/firestore.rules` là bản ứng viên cũ, chưa có các điều kiện này; phải dựng lại trên Rules mới trước khi triển khai (`RELEASE_READY=false`).
- **F06:** người dùng đã chốt sau đợt này (mục F06 dưới).

### F06 bán vượt tồn — người dùng chốt và đã sửa 05/12 (commit local, chưa push/deploy)

- Chủ và nhân viên bán hàng đều bán được vượt tồn: cảnh báo số thiếu từng mặt hàng, bắt buộc lý do (ít nhất 5 ký tự), hỏi "Không đủ tồn kho. Bạn có muốn tiếp tục bán?" trước khi chốt và trước khi lưu offline. Nhật ký "Chốt đơn vượt tồn" ghi người, thời điểm, lượng thiếu, lý do. Giữ hàng vẫn phải đủ tồn. Tồn âm (lô `AM-<requestId>`) và giá vốn (chưa có cho phần thiếu) giữ nguyên. Không có duyệt đơn lớn; quyền khác không đổi. Lý do còn sót ở ô đã ẩn không ghi vào đơn đủ hàng.
- Đổi kèm theo để quyết định dùng được khi mất mạng: đơn vượt tồn lưu trên máy trước đây không gửi được từ máy, nay gửi tay được (cùng mã, đọc máy chủ trước, cảnh báo lại số thiếu); vẫn không bao giờ tự gửi.
- `node tools/vlxd.mjs verify` đạt: Super Admin, Rules dự án và sao lưu 34/34, Flutter 772/772, analyze sạch; test Service Worker 3/3.
- Rules không đổi: phát lại bộ ghi thật 114/114 hai cửa hàng, gồm bán vượt tồn 1 và 25 dòng của chủ, nhân viên và bán tiếp khi tồn đã âm. Web release + Emulator với tài khoản bán hàng 10/10 (`.qa/rules-ph/web-oversell.log`).
- Giới hạn: Rules không kiểm tồn hay bắt buộc lý do, nên điều kiện này do ứng dụng giữ; máy bản 1.0.18 vẫn chỉ cho chủ bán vượt tồn đến khi cập nhật; lượng thiếu khi gửi muộn có thể lớn hơn lúc xác nhận, nhật ký ghi lượng thực tại lúc ghi.

### Phát hành 1.0.19+20 — 05/12 (Web/PWA đã deploy, Windows máy này đã cài; đã push nhánh)

- **Push (chủ yêu cầu, đã được báo repo công khai):** 34 commit lên `origin/n5a/money-entry`. Quét trước push 11.651 dòng thêm mới: không thấy khóa, token, email hay số điện thoại mới; không có file nhị phân. Lúc đó `main` giữ `40acdc4`.
- **Push `main` (chủ yêu cầu):** fast-forward `40acdc4` → `3cd637e`, sau đó cùng commit ghi sổ; `main` cục bộ cập nhật theo, thư mục làm việc vẫn ở nhánh `n5a/money-entry`. Repo không có workflow, webhook hay deployment chạy theo `main`.

- **16:56 cài Windows máy này (chủ duyệt):** 1.0.19+20, 25 file trùng build; 7 file dữ liệu cục bộ không đổi, bản chép ở `D:/VLXD_Backups/windows-before-1.0.19-20261205-165547`; mở tới màn chọn cửa hàng. Chưa đăng nhập thử trên Windows.
- Ghi nhận (P3, không sửa): DB cục bộ trước reset `vlxd_bayhai_local.sqlite` còn 1 `receive-stock.v1` pending; bản hiện tại không mở file này.

- **16:52 deploy Web/PWA (chủ duyệt):** Hosting `0e2bf9e8f7104521` → `b2e09fc318ba5ca6`, manifest `FA67A49ACAF3210FF726A0AB`, 41 file khớp gói; trang chính thức mở thử không đăng nhập 8/8. Chưa kiểm đăng nhập/ghi trên bản mới và PWA đã cài.

- Số bản 1.0.19+20. Đã dựng gói Web (manifest `FA67A49ACAF3210FF726A0AB`) và bộ cài Windows, tắt tự gửi Outbox; gói Web mở và tải lại khi mất máy chủ web 4/4 với Auth/Firestore bị chặn.
- Hồ sơ nghiệm thu, hash, thứ tự cập nhật (Rules trước), quay lui và danh sách thử thiết bị thật: `docs/nghiem-thu-phat-hanh-1.0.19.md`.
- Đã đóng gói để chủ kiểm tra: bản chính thức ở `release/1.0.19-chinh-thuc` (dùng lại, thêm bundle Super Admin mới), bản thử Web Emulator, Windows DEMO (dữ liệu riêng) và Super Admin Emulator ở `release/1.0.19-thu`; đường dẫn và cách mở trong hồ sơ trên. Chưa deploy, chưa cài.
- 05/12: chủ kiểm tra bản thử DEMO/Emulator và báo **Đạt**.
- 05/12 16:47: sao lưu chỉ đọc production tại `D:/VLXD_Backups/vlxd-before-1.0.19-20261205-164716`: hai cửa hàng và hồ sơ tài khoản, checksum và số tài liệu khớp máy chủ, revision Bảy Hải 118, Hai Sóc 136. Chưa diễn tập khôi phục.
- 05/12: chủ báo "Trạng thái đồng bộ" trên các máy đã trống. Đối chiếu chỉ đọc: Hosting đang phục vụ `0e2bf9e8f7104521`, trùng gói 1.0.18 đã lưu.
- 05/12: chủ báo bản Web mới trên máy thật **chạy tốt** (đăng nhập và ghi ở cả hai cửa hàng).
- 05/12: chủ báo bản Windows mới **chạy tốt** (đăng nhập và dùng ở cả hai cửa hàng).
- 05/12 rà Super Admin (chỉ đọc, chưa deploy): trang thật là deployment `73db3f63` (chưa từng ghi sổ), **đang mở ghi** `vlxd-admin-1.0.0`, 70 lệnh. Bundle 1.0.19 khóa ghi, **không deploy nguyên trạng**. Bundle khóa chạy được trong runtime Cloudflare tại máy. Điều kiện còn thiếu và quay lui ở hồ sơ nghiệm thu.
- **Deploy Super Admin (chủ duyệt, bỏ qua kiểm thử bổ sung):** gói mở ghi chỉ khác bundle 1.0.19 hai dòng khóa; `73db3f63` → `36e5bed0`; trang 200, 16/16 tệp trùng gói, 71 lệnh. Sao lưu trước deploy: `D:/VLXD_Backups/vlxd-before-superadmin-1.0.19-20261205-171119` (hai cửa hàng, hồ sơ, dữ liệu điều khiển). Không đổi Rules, Web/PWA, Windows; không ghi giao dịch thử.
- 05/12: chủ báo Super Admin mới trên trang chính thức **đăng nhập được**.
- Còn chờ chủ: nghiệm thu máy in, PWA cài đặt, gửi tay khi mất mạng, đơn vượt tồn. Chưa dựng APK/iOS.

### Nhóm 3: dữ liệu nhập và thông báo — 05/12

- Báo lỗi theo từng ô cho sản phẩm, đơn bán, lương, báo giá; số lượng viết kiểu ngăn hàng nghìn (`2.000`) bị từ chối thay vì đọc thành 2 (`1.5`, `1,5`, `1.125` giữ nguyên; `2.500` vẫn đọc là 2,5).
- Sửa câu "Chỉ chủ được quản lý tài khoản…" hiện cho mọi thao tác chỉ-chủ; bản gửi thủ công không còn hứa tự gửi.
- Toàn bộ suite 747/747, analyze sạch.
- Ghi nhận, chưa sửa: thanh "Đã đồng bộ" không đổi khi không tới được máy chủ; F06 (bán âm/duyệt đơn lớn) chờ chủ chốt (đã chốt, xem mục F06).

### Nghiệm thu cuối — 05/12 (máy Windows này, chỉ DEMO/Emulator)

- `node tools/vlxd.mjs verify` đạt: biên dịch domain, test Super Admin (API, tích hợp, online, Worker, Emulator, migration Rules), Rules dự án và sao lưu 30/30, Flutter 762/762, analyze sạch. Lượt đầu hỏng một test Super Admin còn chờ câu báo lỗi lương cũ; đã sửa test.
- Windows integration `firebase_sync_test.dart` 2/2. Phép thử tạm (không giữ trong repo) trên Windows + Emulator với Rules dự án: trả hàng NCC, trả một phần đơn 1, 10, 25 dòng được nhận; gửi lại không ghi thêm.
- Build: Web release và Windows release (kết quả ghi ở dòng dưới). Không build APK/iOS. Chưa thử thiết bị thật, PWA cài đặt, Super Admin thật sau thay đổi giao diện. Chưa push, deploy hay đụng production; production chưa có bản vá nào của đợt này.
- Sau mục này: Rules và Web/PWA 1.0.19 đã deploy, Windows máy này đã cài, F06 đã chốt và sửa. Còn nghiệm thu thiết bị thật.
- Web release (cấu hình mặc định) và Windows release build đạt tại `build/web`, `build/windows/x64/runner/Release`; chỉ là build kiểm tra, không phải gói phát hành (chưa đặt cờ gửi thủ công, chưa đóng gói).

## UI/UX Giai đoạn 0, đo hiện trạng — 04/12/2026

- Đã đo Web/PWA, Super Admin và Windows bằng DEMO/Emulator và dữ liệu giả. Không sửa mã ứng dụng, không commit/deploy, không ghi production. Chưa thử thiết bị vật lý. Báo cáo, thứ tự sửa và bằng chứng ở `.qa/uiux-baseline/BAO_CAO_GIAI_DOAN_0.md` (ngoài Git). Chưa bắt đầu Giai đoạn 1; chờ phản biện và duyệt.
- **N1 (bản vá riêng, P1–P4 + S1–S4 + đợt 2 + đợt chốt): checkpoint commit local ngày 04/12 trên nhánh `checkpoint/n1`; chưa push, chưa deploy, chưa nghiệm thu phát hành.** Chi tiết, bảng đối chiếu và giới hạn: `.qa/uiux-baseline/BAO_CAO_N1.md`, mục 13–15 (ngoài Git).
  - **Nguyên nhân:** trên Web, FlutterFire bọc lỗi Dart trong `runTransaction` nên `catch` theo kiểu không bắt được; mọi nền tảng: đối chiếu chốt đơn chỉ theo requestId, kết quả chưa rõ không được ghi lại nên giỏ vẫn sửa và gửi được cùng mã, khôi phục nháp xóa nháp đã sửa.
  - **P1–P4, S1–S4:** giữ lỗi gốc của giao dịch và đối chiếu biên nhận; so toàn bộ nội dung đã gửi ("Cần đối chiếu" nếu khác); ghi bản `unverified:` vào Outbox trước khi gửi và khóa riêng giỏ đó; khôi phục không xóa nháp.
  - **Đợt 2:** gửi thủ công từng bản ghi ở mọi bản build (giữ requestId và nội dung, đọc máy chủ trước, có xác nhận); nhận ra giao dịch gốc sau giao hàng, hủy, trả toàn bộ, trả một phần; kiểm tra tự động giãn dần và có giới hạn; đăng xuất khi đang gửi không còn lỗi; bản `syncing` quá 3 phút được xét lại.
  - **Đợt chốt:** "Kết thúc đối chiếu" chỉ dành cho chủ cửa hàng (kiểm tra ở xử lý, đọc lại hồ sơ trên máy chủ) và chỉ cho bản "Cần đối chiếu", tức máy chủ có hóa đơn cùng mã nhưng khác nội dung; bắt buộc lý do, ghi nhật ký, giữ lịch sử. Máy chủ không thấy đơn thì giữ bản ghi, kể cả đơn bán âm. Gửi lại bị từ chối sau một lượt chưa rõ kết quả không biến bản ghi thành bỏ được.
  - **Bằng chứng 04/12:** đợt 2: analyze sạch, 535 test đạt (`n1-r2-final-suite.log`), Web release + Emulator (`r2-*-log.txt`). Sau đợt chốt: analyze sạch, 152 test liên quan đạt (`n1-final-focused.log`, `n1-final-focused2.log`), 3 ca Web + Emulator đạt (`n1-final-log.txt`: chủ đóng đối chiếu, nhân viên không đóng được, gửi tay đúng một lần). Không chạy lại toàn bộ suite, Rules test và Windows integration.
  - **Bản ghi chưa có lối ra (chấp nhận giữ):** đơn bán âm chưa xác minh mà máy chủ không có; đơn gửi lại bị từ chối sau lượt chưa rõ; bản "Cần đối chiếu" do nhân viên bán hàng tạo (chủ chưa xem được bản của tài khoản khác trên cùng máy). Máy đó còn "giao dịch chưa xử lý". Đính chính 04/12 khi phân tích N4: khóa này chặn cả phiếu nhập có thanh toán, chuyển quỹ và đảo giao dịch quỹ, trả hàng NCC, kiểm kê/hao hụt, sửa đơn vị, tự tạo mã NCC và xóa báo giá đã lưu.
  - **Rules chưa cưỡng chế ở máy chủ:** mọi nhân sự hợp lệ vẫn tạo được dòng `audit`, nên quyền "chỉ chủ" mới được kiểm ở ứng dụng. Từ 05/12 đây là điều kiện bắt buộc trước phát hành (mục PH1); Rules đã soạn 05/12 (mục Rules PH1/PH2), production chưa đổi.
  - **Giới hạn:** chưa thử thiết bị thật, tắt tiến trình thật, iOS/Android; bộ đếm kiểm tra tự động chỉ nằm trong bộ nhớ; ở bản tự đồng bộ, bản lỗi tạm thời được tự gửi lại mà bị từ chối vẫn bỏ được sau khi kiểm máy chủ (hành vi có từ trước; bản phát hành gửi thủ công không đi đường này).
- **N4 — nghiệm thu mức checkpoint local ngày 05/12 (ChatGPT), CHƯA nghiệm thu production: nhập kho có công nợ NCC ghi trùng sau kết quả chưa rõ** (có từ trước N1; tái hiện 04/12 ở tầng dữ liệu: 2 lô, 2 công nợ 128.000 đ, 2 lần chi 50.000 đ). Checkpoint là commit local trên nhánh `n4/paid-receipt`, con trực tiếp của `2c6eb7e`; `main` và `checkpoint/n1` giữ nguyên. Chưa push/deploy/ghi production; production 1.0.18+19 chưa có bản vá. Báo cáo, bằng chứng, giới hạn và cách chuyển phiên: `.qa/n4/BAO_CAO_N4.md` (ngoài Git, chỉ có trên máy này).
  - **Cách làm:** phiếu `receive-stock-paid.v1` được lưu bền vào Outbox trước khi gửi (lưu lỗi thì không gửi); lô, tồn, công nợ, tiền chi và dấu `offline-<mã>` chứa toàn bộ nội dung ghi cùng một giao dịch; gửi lại đối chiếu nội dung; giữ ngày gốc, không ghi khoản chi vào quỹ đã đặt/kiểm sau khi lập phiếu; chủ có thể khóa mã phiếu chưa ghi (bắt buộc lý do, giữ lịch sử) để yêu cầu cũ không ghi được nữa. Không đổi Rules, schema Drift hay cấu hình Firebase.
  - **Bằng chứng 04/12:** analyze sạch; toàn bộ suite 591/591; Rules Emulator 29/29; Web release + Emulator 17 ca, 81/81 kiểm tra (`.qa/n4/n4-*.log`). Windows integration không chạy. Gửi tay phiếu nhập kho và phiếu thu nợ (kể cả mất phản hồi khi thu nợ) đã thử trên Web + Emulator: ghi đúng một lần, không tự gửi.
  - **Kiểm riêng khóa mã 05/12** (`.qa/n4/n4-lock-isolation.log`, 6/6): lấy đúng commit ứng dụng đã soạn, sau khi khóa sửa revision thành hợp lệ rồi gửi: HTTP 403, dữ liệu không đổi; chỉ đổi mã dấu `offline-<mã>` trong cùng commit thì HTTP 200. Vậy dấu khóa tự chặn yêu cầu đến muộn, không chỉ nhờ revision cũ. 5 lần 403 của ca Web ngày 04/12 gửi nguyên bản cũ nên không tách được hai nguyên nhân. Bảo đảm này chỉ đúng khi bên gửi ghi đúng dấu: Rules không buộc chứng từ phiếu nhập đi kèm dấu.
  - **Giới hạn:** không chặn trùng giữa nhiều máy (đã quyết định chưa cảnh báo); máy chạy bản cũ vẫn ghi trực tiếp; chưa thử thiết bị thật, tắt tiến trình thật, iOS/Android; bảo đảm khóa mã không gồm trường hợp công cụ Admin SDK hạ revision mà không đổi đợt dữ liệu.
- **Điều kiện BẮT BUỘC trước phát hành (chốt 05/12):**
  - **PH1.** Cưỡng chế quyền đối chiếu và khóa mã bằng Rules phía máy chủ (hiện chỉ ứng dụng kiểm; nhân viên bán hàng vẫn tạo được dấu).
  - **PH2.** Bảo vệ dấu xác nhận giao dịch khỏi ghi giả hoặc sửa trái phép. Hiện Rules đã chặn sửa/xóa `audit`, nhưng chưa chặn tạo dấu giả `offline-*`/`reconcile-*` và chưa buộc chứng từ phiếu nhập đi kèm đúng dấu.
  - **PH3.** Kiểm chứng và bảo vệ luồng tạo sản phẩm mới kèm nhập kho có công nợ (`lib/ui/catalog.dart`, chưa qua Outbox).
  - **PH4.** Xử lý an toàn phiếu gửi lại sau kiểm kho (hiện chỉ cảnh báo, có thể tính hàng hai lần).
  - **PH5.** Có lối ra cho bản ghi N1/N4 bị kẹt và thu hẹp phạm vi khóa nghiệp vụ khi máy còn giao dịch chưa xử lý. Thêm từ N5a: kiểm "chứng từ giống ghi sau" chỉ suy đoán theo nhóm + số tiền + quỹ, chỉ dùng để **từ chối gửi lại**, không xác nhận, không đóng, không xóa bản ghi. Nguy cơ chặn nhầm: khoản hợp lệ giống hệt do máy khác ghi (hoặc khoản ghi tay khác trùng ba yếu tố) làm bản cũ không gửi lại được, chỉ còn Kiểm tra hoặc chủ Khóa mã rồi lập mới. Nguy cơ bỏ sót: cùng khoản tiền nhưng ghi lại khác số tiền, khác quỹ hoặc khác nhóm thì vẫn gửi lại được và thành hai khoản.
  - **PH6.** Xác minh dứt điểm Windows integration và hoàn thành N5.
  - **PH7. Đường ghi tiền chưa được bảo vệ sau kết quả chưa rõ** (ghi nhận 05/12 khi chốt N5a; phải xử lý hoặc được chấp nhận rõ trước phát hành):
    - Sửa lương trực tiếp (`editSalary`, `lib/ui/operations.dart`): ghi đè tổng lương và số đã ứng/đã trả bằng số tuyệt đối; không Outbox, không dấu, không chứng từ quỹ, không bị chặn khi còn `salaryPay` treo; chỉ kiểm bản lương lúc mở hộp thoại. Cộng tay khoản mà chứng từ lương đã ghi thì số đã trả bị tính hai lần (đọc mã, chưa tái hiện).
    - Trả hàng NCC và trả hàng khách một phần: đã vá ở N5b (checkpoint local).
    - Tạo sản phẩm mới kèm nhập có công nợ (PH3). Trả NCC từ Super Admin (`business.supplierPay`): đường riêng, lập kế hoạch mới sau kết quả chưa rõ **chưa đánh giá**.
    - Tạo chuyến giao: mã mới mỗi lần lưu, chuyến trùng cộng chi phí giao hai lần vào báo cáo lãi (đọc mã, chưa tái hiện).
    - Hủy đơn giữ, trả toàn bộ đơn, sửa/hủy lần thu, sửa sổ công nợ khách, điều chỉnh lương, đảo khoản chi/giao dịch quỹ, lập công nợ NCC từ phiếu nhập: ghi thẳng, không Outbox/dấu; chỉ dựa trạng thái, mã gốc hoặc số tuyệt đối để không trùng tiền (căn cứ ở mục 4.2 `.qa/n5/BAO_CAO_N5.md`); chưa thử mất phản hồi qua giao diện.
  - **PH8. Giới hạn của N5a cần được chấp nhận hoặc xử lý trước phát hành:** hai máy cùng nhập mới một khoản vẫn ghi cả hai; máy chạy bản cũ ghi thẳng không dấu; Rules chưa cưỡng chế dấu và quyền khóa (PH1/PH2); khóa mã không gồm trường hợp Admin SDK hạ revision mà không đổi đợt dữ liệu; thiết bị không lưu được Outbox thì không gửi được chứng từ tiền; kiểm quỹ trên dữ liệu thật vẫn bị chặn; chưa chạy Windows integration, thiết bị thật, tắt tiến trình thật, iOS/Android, Web cỡ 390 px.
- **N5 — CHẶN PHÁT HÀNH: `supplierPay` và chứng từ tiền cùng lớp ghi trùng khi nhập lại sau kết quả chưa rõ.** N5a (hộp thoại chung) đã vá ở mức checkpoint local; N5b đã vá ở mức checkpoint local (mục con N5b). Phân tích: `.qa/n5/BAO_CAO_N5.md` (ngoài Git, chỉ có trên máy này), thực hiện trên `n4/paid-receipt` tại `dc56116`.
  - **N5b — checkpoint local 05/12 (commit trên `n5a/money-entry`; mốc N5a giữ ở `checkpoint/n5a` = `d937565`); chưa push/deploy/production.** Trả hàng NCC và khách trả một phần lưu Outbox trước khi gửi (`supplier-return.v1`, `partial-return.v1`), dấu `offline-<mã>` cùng giao dịch; mất phản hồi thì đóng phiếu, báo "chưa xác minh", xử lý ở Trạng thái đồng bộ (kiểm tra, gửi lại thủ công, chủ khóa mã). Gửi lần đầu và gửi lại cùng điều kiện: phiếu nhập/đơn, lượt trả, công nợ, kiểm kê lô, quỹ hoàn, sổ nợ khách không đổi; giữ ngày lập. Phiếu trả một phần/thu nợ chưa rõ chặn trả tiếp và trả toàn bộ cùng đơn; trả toàn bộ thêm kiểm dữ liệu cũ (kiểm kê, sổ nợ, quỹ). Không đổi Rules, schema Drift. Bằng chứng: analyze sạch, toàn bộ suite 739/739 (18 ca mới `test/return_slip_test.dart`). Rules và Windows cho đường mới đã thử ở nghiệm thu cuối 05/12; Web release + Emulator đã thử ở đợt Rules PH1/PH2.
    - Giới hạn: máy khác lập phiếu mới sau khi đã đồng bộ vẫn là lượt trả mới hợp lệ; kiểm kê thực tế làm trước khi mở phiếu không phân biệt được; máy bản cũ ghi thẳng; Rules chưa cưỡng chế dấu (PH1/PH2); trả toàn bộ không qua Outbox (dựa trạng thái đơn); trả hàng từ Super Admin chưa đánh giá.
    - Đọc mã, chưa tái hiện: Rules giới hạn `businessEntries.note` 12000 ký tự, phiếu trả một phần lưu cả đơn gốc nên đơn rất nhiều dòng có thể bị từ chối.
  - **N5a — nghiệm thu mức checkpoint local ngày 05/12 (ChatGPT), CHƯA nghiệm thu production; chưa push, deploy.** Checkpoint là commit local trên nhánh `n5a/money-entry`, con trực tiếp của `dc56116`; `main`, `checkpoint/n1`, `n4/paid-receipt` giữ nguyên. Mười loại chứng từ được lưu Outbox trước khi gửi, dấu `offline-<mã>` cùng giao dịch, dùng chung đường gửi với N4; gửi lại thủ công giữ nguyên mã và nội dung, có kiểm điều kiện gốc; đặt số dư/kiểm quỹ không gửi lại; chỉ chủ khóa mã, bắt buộc lý do. Không đổi Rules, schema Drift, cấu hình Firebase. Production vẫn gửi Outbox thủ công và chưa có bản vá.
  - **Bằng chứng:** analyze sạch; toàn bộ suite 721/721; Rules Emulator hai cửa hàng 64/64 và Rules dự án 29/29; Web release + Emulator 28 ca, 156/156 kiểm tra, trong đó cả 14 ca có gửi lại chạy trên bản dựng cuối (89/89; chạy lại 11 ca khi chốt: 63/63). Probe ngoài Git 7/7: chứng từ giống nhau chỉ làm từ chối gửi lại, bản ghi giữ nguyên, không bỏ được; xác nhận chỉ dựa vào dấu của chính chứng từ. Windows integration không chạy; chưa thử thiết bị thật. Báo cáo, diff, giới hạn, danh mục bằng chứng: `.qa/n5a/BAO_CAO_N5a.md`, `.qa/n5a/BANG_CHUNG.md` (ngoài Git).
  - **Giới hạn:** xem PH5 (chặn nhầm, bỏ sót), PH7 (đường ghi tiền chưa bảo vệ), PH8 (giới hạn của N5a).
  - **Ngoài phạm vi, chỉ ghi nhận:** phiếu nhập trả ngay N4 có lẽ vẫn báo "Chỉ chủ được quản lý tài khoản và cấp quyền" khi nhân viên gửi lại (đọc mã, chưa tái hiện); tài khoản bán hàng thấy mục Sổ kinh doanh dù trang chỉ cho chủ; câu danh sách trống ở Trạng thái đồng bộ chỉ nói "đơn offline".
  - **Nguyên nhân:** hộp thoại tạo mã mới mỗi lần mở và ghi trực tiếp bằng `change`, không lưu gì trên máy trước khi gửi; domain và Rules chỉ chống trùng theo mã. Hộp thoại còn hiện "Chưa lưu." trước câu "có thể đã lưu".
  - **Bị ghi trùng:** `supplierPay`, `salaryPay`, thu/chi khác, chi phí, góp/rút vốn, chuyển quỹ, trả hàng NCC, trả hàng khách một phần; nhập lại đặt số dư quỹ có thể làm mất khoản chi chen giữa, kiểm quỹ thêm một dòng.
  - **Bằng chứng (máy chủ giả và Emulator demo):** qua hộp thoại thật, `supplierPay` và chi phí ghi hai lần; probe Flutter 24/24, Rules 6/6, phát lại 12 dạng bộ ghi kèm dấu 12/12. Chưa chạy Web release + Emulator, thiết bị thật, Windows integration.
  - **Quyết định duyệt N5a (ChatGPT, 05/12):** dùng chung cơ chế N1/N4; cho gửi lại thủ công khi chứng minh được an toàn (giữ mã, nội dung, đối tượng, ngày, điều kiện gốc); không gửi lại mù quáng đặt số dư/kiểm quỹ; "không thấy trên máy chủ" chưa phải thất bại; tách trả hàng thành N5b; gộp PH1/PH2 thành đợt Rules chung sau N5. Hai mục trên mô tả hiện trạng trước khi sửa.
  - **Phát hiện ngoài phạm vi, mới đọc mã, chưa tái hiện:** tạo chuyến giao có thể trùng (`lib/ui/operations.dart`, chi phí giao vào báo cáo lãi); nhân viên có thể tạo trước `reconcile-<requestId>` làm mất dòng nhật ký khi chủ đóng đối chiếu N1 (liên quan PH2).
- **Windows integration (đã giải quyết 05/12, xem PH6):** lượt hỏng 04–05/12 với `deadline-exceeded` do bộ đệm Firestore demo cũ trên đĩa.
- **N1 còn tồn, nghiệm thu trước phát hành (không xử lý trong đợt N4):** (1) Windows integration chưa ổn định; (2) ba loại bản ghi chưa có lối ra và khóa nêu trên; (3) Rules chưa cưỡng chế "chỉ chủ" cho nhật ký `reconcile-*`; (4) bản tự đồng bộ: lỗi tạm thời được tự gửi lại rồi bị từ chối vẫn bỏ được; (5) chưa thử thiết bị thật, tắt tiến trình thật, iOS/Android; bộ đếm kiểm tra tự động chỉ trong bộ nhớ; (6) toàn bộ suite và Rules test đã chạy lại trong đợt N4 trên mã đã gồm checkpoint N1 (xem mục N4); Windows integration thì chưa.
- **Phát hiện ngoài phạm vi, chưa sửa:** thanh "Đã đồng bộ" không đổi khi không tới được máy chủ; phiếu tạm lập lúc đó chỉ gửi ở lượt đồng bộ sau; `accounts.dart` tự gọi `runTransaction`; `main.dart` đặt mặc định `AUTO_SYNC_OUTBOX`/`ALLOW_PRODUCTION_AUTO_SYNC` = true (script build gửi thủ công truyền false); dòng chữ "tự đồng bộ" vẫn hiện trên bản gửi thủ công.
- Vấn đề UI chính: Công nợ khách khuất cột Còn nợ (cả Windows tối đa); Bán hàng không thấy sản phẩm ở zoom 200%; Windows ở cỡ tối thiểu chuyển sang giao diện điện thoại; bảng Hóa đơn và Super Admin khuất cột ở màn hẹp.

## Phát hành chính thức 1.0.18+19 — 03/12/2026

- Web/PWA trên `vlxd-bay-hai.web.app` trả đúng version và manifest `75D8DA61BAD3AEA7D0491734`. Chỉ triển khai Hosting. Giữ chế độ gửi Outbox thủ công.
- Đã tạo `release/installers/VLXD_App_Setup_1.0.18.exe` và cập nhật máy Windows hiện tại. Phiên bản đã cài là 1.0.18+19, mã ứng dụng khớp bản build. Theo yêu cầu, lượt phát hành này bỏ qua chạy lại test nghiệp vụ.

## Khôi phục kết nối Firebase trên Web/PWA — 03/12/2026

- [Preview điện thoại dùng Firebase staging](https://vlxd-staging--firebase-reconnect-y4rde3u6.web.app/index.html) đến 12:52 ngày 10/12/2026 (GMT+7). Gói `A1A6EE94FE859D59221E6F21` chạy độc lập với PC, dùng Auth và Firestore của `vlxd-staging`. Tái tạo bằng `tools/build-web-offline.ps1 -Staging -Output .qa/firebase-staging-mobile/public`. Dùng tài khoản mẫu vai trò bán hàng và dữ liệu QA sẵn có của hai cửa hàng.
- Rules staging bổ sung `businessEntries` vào danh sách đọc của nhân sự có quyền tại cửa hàng. Đã xác nhận tài khoản mẫu đọc được ở cả hai cửa hàng và truy cập ẩn danh bị từ chối. Edge mô phỏng điện thoại 390 px đã đăng nhập, tải dữ liệu và hiện trạng thái đồng bộ ở cả Bảy Hải lẫn Hai Sóc khi chặn localhost/production. Analyze sạch, 7 test làm mới dữ liệu đạt. Billing staging tắt. Chưa thử thiết bị vật lý. Kết quả tại `.qa/firebase-staging-mobile`.

- Chờ UID/token trước khi đọc quyền và dữ liệu cửa hàng. Lần đầu giới hạn 25 giây, lỗi tạm thời thử lại sau 2/5/10 giây. Lỗi quyền/xác thực làm mới token một lần và đọc lại một lần. Dữ liệu Drift theo UID/cửa hàng mở với banner kết nối lại khi hồ sơ còn hiệu lực. Xác nhận bị từ chối sẽ khóa hiển thị và giữ dữ liệu nghiệp vụ trong bộ nhớ lưu trữ. Có thử lại, chi tiết mã/bước và nhật ký cục bộ tối đa 50 dòng.
- FlutterFire Web dùng bộ nhớ và bật tự phát hiện long polling; Drift vẫn giữ dữ liệu offline. Hosting bổ sung no-cache cho các tệp khởi động/version và Web báo khi service worker mới đang chờ. Bản kiểm thử dùng Firebase Emulator để tách khỏi production.
- Analyze sạch, 477 Flutter test và 3 test Service Worker đạt. Edge xác nhận Bảy Hải và Hai Sóc đều mở lại dữ liệu Drift khi chặn Firestore và làm mới sau khi lấy focus.
- Đã phát hành [preview Firebase reconnect](https://vlxd-bay-hai--firebase-reconnect-8vu0vkiw.web.app/index.html), hết hạn 12:22 ngày 10/12/2026 (GMT+7). Manifest `A831BF37040CBC375814E2F3` và mã Flutter tải về khớp với gói đã kiểm thử. Edge trên máy chạy Auth/Firestore Emulator đăng nhập và tải dữ liệu mẫu của cả hai cửa hàng sau khi cho phép truy cập mạng cục bộ. Manifest kênh chính trước và sau đều là `FC40E6AA125D6353A4B42381`. Bằng chứng triển khai ở `.qa/firebase-reconnect-preview/published.json`.

## Phát hành VLXD 1.0.17+18 — 02/12/2026

- Web/PWA chính thức dùng bản Hosting `2527756e8cf3e33c`, manifest `52DDAA5C09C26C42723CC3FD`. Đối chiếu SHA-256 đủ 41 tệp. Bản quay lui `089f6e4f0cb6f80c`. Firebase billing tắt, Rules live `0ef0010b-b434-4939-b17e-0c7c0f4b17e7`. Gói phát hành giữ chế độ gửi Outbox thủ công.
- Bộ cài `release/installers/VLXD_App_Setup_1.0.17.exe` đã cập nhật máy Windows hiện tại. Đối chiếu 25 tệp cài với build và SHA-256 hai tệp SQLite trước/sau. Bộ cài 1.0.16 vẫn có trong cùng thư mục để quay lui. Chưa mở phiên Windows với dữ liệu thật sau khi cài.
- Trước yêu cầu dừng test, Analyze sạch, 473 test Flutter và 3 test Service Worker đạt, Edge mở được hai cửa hàng và tải lại được màn chọn cửa hàng khi offline. Ca tích hợp Windows hết thời gian đọc Firebase Emulator; lượt chạy lại chưa có kết quả đạt. Sau yêu cầu dừng test, chỉ đóng gói, phát hành, cài và đối chiếu tệp. Nhật ký tại `.qa/official-1.0.17`.

## Hộp thoại nhập hàng — 02/12/2026

- Hàng hóa và Kho dùng chung nhãn thanh toán, lỗi tại trường và khung tổng nhập. Chỉ hiển thị số lượng và giá quy đổi khi nhập theo đơn vị phụ. Bổ sung số còn phải trả khi trả một phần hoặc ghi nợ. Các phép tính và đường lưu chứng từ giữ nguyên.
- Flutter Analyze sạch và 37 test liên quan đạt, gồm validation, quy đổi, nhập lô, mua mới có thanh toán, NCC và sổ nhập. Kiểm tra trực tiếp cả hai hộp thoại trên Edge Demo ở 390 và 1440 px. Chưa chạy ứng dụng Windows native hoặc phát hành production.

## Cân đối chiều rộng Sổ kinh doanh — 02/12/2026

- Bỏ giới hạn chiều rộng theo số cột trong `_bookTable` và giới hạn 760 px của Kết quả kinh doanh. Bảng dùng toàn bộ khung chứa, giữ căn giữa và tỷ lệ cột theo nội dung; các bố cục thẻ trên màn hẹp vẫn được giữ. Component bảng dùng chung cũng được sử dụng trong vài màn Công nợ; không thay nghiệp vụ hoặc quyền.
- Dùng lưới KPI tự chia hàng theo chiều rộng thực tế và cỡ chữ, không thu nhỏ chữ để ép vừa. Kết quả kinh doanh dùng cùng bảng, giữ cách tính và dấu cộng/trừ, cảnh báo thiếu dữ liệu, chi tiết chi phí, thanh toán lương, xếp hạng và lô tồn. Chỉ tiêu lãi/lỗ vẫn là tạm tính trước thuế. Không đổi báo cáo domain hoặc Excel.
- Bổ sung `test/ledger_full_width_layout_test.dart` và mở rộng `test/uiux_v83_payment_layout_test.dart`. Kiểm tra cấu trúc/diff, ZIP và script cập nhật/khôi phục; chưa chạy Flutter Analyze, widget test, build hoặc kiểm tra trình duyệt vì môi trường sửa ZIP không có Flutter SDK. Chưa deploy hoặc tác động dữ liệu thật.

## Trình bày Kết quả kinh doanh — 02/12/2026

- Trong `lib/ui/accounting.dart`, báo cáo nối doanh thu, giá vốn, lãi gộp, tổng chi phí, thu khác và lãi/lỗ trước thuế thành một bảng. Số tiền căn phải, dấu thể hiện tác động vào kết quả. Tổng chi phí mở được bốn khoản thành phần. Lương đã ứng/trả và còn phải trả nằm trong mục theo dõi riêng. Báo cáo vẫn ghi rõ các chỉ tiêu thiếu dữ liệu.
- Chỉ sửa giao diện Flutter. Công thức nghiệp vụ, số liệu gốc và tệp xuất Excel giữ nguyên. Theo yêu cầu lượt này, chưa chạy test, build hoặc triển khai.

## Thêm hàng, chi phí quỹ và phản hồi khi lưu — 02/12/2026

- Kho cho tạo hàng từ tên vừa tìm. Hủy quay lại đúng ô tìm kiếm. Trong biểu mẫu thêm hàng, chọn nhập ngay hoặc sau ở đầu biểu mẫu. Có thể xem mã hàng cũ hoặc mở phiếu nhập cho mã đó rồi quay lại bản nháp. Khi chỉ tạo mã hàng, thông báo có nút nhập kho đúng sản phẩm vừa lưu.
- Chi phí & quỹ đưa Ghi chi phí và Thêm khoản thu khác lên đầu, gom các nghiệp vụ còn lại vào menu. Từng thẻ quỹ mở thiết lập/kiểm tra đúng tiền mặt hoặc ngân hàng. Thanh tìm chứng từ lọc lịch sử. Từ thông báo hoặc menu lịch sử có thể xem dòng tiền theo ID của phiếu trong Sổ thu chi. Trả NCC khi đang chọn một nhà cung cấp chỉ liệt kê các khoản của hồ sơ đó và kiểm tra lại liên kết lúc ghi.
- Biểu mẫu thêm/sửa hàng, nhập kho, hồ sơ NCC và chứng từ hiển thị trạng thái lưu, khóa gửi lặp và giữ dữ liệu để sửa khi gặp lỗi. Chỉ xác nhận đã ghi sau khi thao tác lưu hoàn tất. Phiếu lưu vào Outbox hiện thông báo đang chờ máy chủ xác nhận.
- Mã nằm ở `lib/ui/app.dart`, `catalog.dart`, `operations.dart`, `business_ledger_ui.dart` và `accounting.dart`. Các ca tương tác ở `test/product_fund_workflow_test.dart` và `test/receive_stock_price_regression_test.dart`. Đã chạy 466 test Flutter. Sau tinh chỉnh bố cục và dòng ghi chú cuối, Analyze và 53 test liên quan đạt. Ca thử ghi 120.000 đ từ quỹ ngân hàng ban đầu 500.000 đ cho kết quả 380.000 đ sau lỗi lưu và nhấn lại hai lần. Ca trả NCC kiểm tra hai hồ sơ độc lập.
- Edge chạy Demo qua localhost với 9 chiều rộng từ 320 đến 1920 px. Đã mở biểu mẫu từ Kho với tên vừa tìm, hủy và quay lại, thử lỗi ghi chi phí, lưu khoản chi ngân hàng 120.000 đ và mở phiếu từ thông báo. Gói Web/PWA (49 tệp, manifest `56A20BA0F8946C223FDDF849`) và Windows Release (28 tệp) đã đối chiếu từng tệp với bản build. Bằng chứng, ảnh và hai gói ZIP ở `C:/Users/HOA/AppData/Local/VLXD-QA/workflows-20261202`. Chưa thử điện thoại thật. Chưa triển khai production.
- Ca tích hợp trên runner Windows Debug dùng cùng mã giao diện, khởi động bằng `main()` với Demo và khóa lưu cục bộ riêng. Mở và hủy biểu mẫu hàng, thử lưu chi phí trống, ghi chi qua ngân hàng và xem dòng −120.000 đ trong Sổ thu chi đều đạt. Ảnh trực tiếp từ cửa sổ thử nghiệm ở `windows-them-hang.png`, `windows-phieu-quy.png`. Nhật ký ở `native-acceptance.log`.

## Tiêu đề cửa sổ Windows — 02/12/2026

- Đã sửa ở `lib/main.dart` và `windows/runner/flutter_window.cpp`. Windows dùng UTF-8 sang UTF-16 và `SetWindowTextW` cho tiêu đề khi khởi động và khi chọn cửa hàng. Runner Windows duy trì kích thước tối thiểu 1000 × 700 theo DPI. Lượt kiểm tra đầu cho thấy thư viện quản lý cửa sổ cũ đổi cửa sổ sang ANSI. Sau khi chuyển giới hạn kích thước sang runner, Win32 xác nhận cửa sổ Unicode.
- Analyze `lib/main.dart` và build Windows Release Demo đạt. Đã mở bản mới, chụp ảnh tiêu đề và đọc lại chính xác `Quản lý cửa hàng VLXD` bằng Win32. Kích thước tối thiểu đúng 1250 × 875 tại 120 DPI. Phiên kiểm tra dùng Demo cục bộ.
- Gói `packages/VLXD-Demo-Windows-Unicode.zip`, ảnh `evidence/windows-title-unicode.png` và log `evidence/windows-title-verified.log` nằm tại `C:/Users/HOA/AppData/Local/VLXD-QA/supplier-20261202`. Đã đối chiếu 28 tệp trong ZIP với bản Release. Chưa triển khai production.

## Công nợ nhà cung cấp và Sổ kinh doanh — 02/12/2026

- Giao diện Công nợ → Nhà cung cấp dùng hai bảng 35/65 trên màn rộng và hai tab ở chiều rộng nội dung dưới 840 px. Hai danh sách phân trang độc lập, 10 dòng/trang. Trên màn hẹp, bảng giao dịch cuộn ngang trong khung. Tìm kiếm theo NCC hoặc phiếu, lọc loại giao dịch, chọn NCC để xem lịch sử và đặt lại về toàn bộ giao dịch.
- Ghi nợ nhập hàng đọc chứng từ từ biến động nhập kho, kể cả lô đã bán hết. Dùng số lượng và giá trên phiếu hoặc bản đính chính có đối chiếu. Hiện lý do khi phiếu đã có công nợ, đã hủy, thiếu mã hoặc thiếu giá trị xác nhận. Tự dùng hồ sơ NCC từ phiếu có liên kết. Với phiếu chưa liên kết, người dùng chọn theo mã hoặc tên. Lúc lưu kiểm tra lại hồ sơ, giá trị chứng từ và điều kiện chống trùng trong giao dịch hiện có. Phiếu chỉ ghi kho mới trong Demo có mã từ lúc lập.
- Sổ Công nợ dùng cùng dữ liệu đã lọc cho bảng, phân trang, số tổng hợp và Excel. Hai tệp Excel thực tế qua đối chiếu. Phải trả có 13 dòng, 1.025.000 đ. Phải thu có 1 dòng, 238.000 đ.
- Analyze đạt. Suite Flutter 460 test đạt ở lượt đầu. Lượt cuối 37 test theo phạm vi đạt, gồm phiếu nhập bán hết, số tiền vượt giá trị và chống mở nợ lặp. Edge kiểm 320, 390, 430, 768, 1024, 1280, 1366, 1440 và 1920 px với 13 NCC, tên dài, tìm kiếm rỗng, phân trang và chọn một NCC. Đã vuốt ngang bảng tại 320 px và xác minh Service Worker lưu main.dart.js của Demo. Windows Release Demo đã mở trực tiếp bố cục hai bảng và hộp thoại ghi nợ ở trạng thái rỗng. Lỗi dấu trên tiêu đề cửa sổ được ghi nhận ở lượt này. Bản sửa và ảnh nghiệm thu ở mục Tiêu đề cửa sổ Windows.
- Emulator `demo-vlxd-tests` đã xác nhận luồng tạo hàng có NCC → nhập kho → ghi nợ 65.000 đ → Sổ kinh doanh → Super Admin chỉ đọc ở cả Bảy Hải và Hai Sóc. Đối chiếu từng khoản với một mã phiếu và đúng mã NCC. Khi ghi nợ, số lượng kho và phiếu nhập giữ nguyên. Lượt chạy ở từng cửa hàng xác nhận dữ liệu thử của cửa hàng còn lại giữ nguyên.
- Gói Demo và bằng chứng nằm tại `C:/Users/HOA/AppData/Local/VLXD-QA/supplier-20261202`. Đối chiếu hash từng tệp trong ZIP Web/PWA (49) và Windows (28) với bản build. Manifest Web `2D1B1686444A34A71D404E68`. Tệp minh chứng gồm `browser-verified.log`, `excel-verified.log`, `emulator-verified.log`, `flutter-final.log`, ảnh đủ chiều rộng, ảnh Windows và ảnh Super Admin từng cửa hàng. Chưa thử trên điện thoại thật và bàn phím ảo thiết bị. Chưa triển khai production.

## Đồng bộ Web/PWA và Windows — 02/12/2026

- Sao lưu mã trước khi sửa tại D:/VLXD_Backups/source-pre-sync-20261202-165842, đã đối chiếu hash các tệp đầu mối. Bản sửa local, chưa triển khai.
- Nguyên nhân trong mã: ShopController chỉ cập nhật từ listener, lọc bỏ sự kiện cache và gộp cùng revision ngay cả sau khi lần đọc lỗi. Lịch sử khách hàng cũng liệt kê khách `active=false`, trong khi Super Admin dùng trạng thái này khi xóa khỏi danh sách. Thiết bị Safari iPhone/4G chưa được quan sát trực tiếp.
- SessionController kiểm tra hồ sơ và tải từ Firebase khi mở, trở lại foreground, online/pageshow và mỗi phút trong foreground. Có nút tải dữ liệu ngay và thời điểm xác nhận. Repository kiểm tra `isFromCache` và `hasPendingWrites`, giới hạn thời gian đọc và đối chiếu revision/epoch. Khi đổi epoch, tải lại toàn bộ các collection nghiệp vụ để loại bản ghi bị xóa. Cache Drift từ chối ghi đè epoch/revision mới bằng bản cũ. Giao dịch và xác minh requestId vẫn qua cơ chế hiện có. Giữ nguyên dữ liệu, lược đồ, Service Worker, Rules và cấu hình Outbox production.
- Bổ sung test cho retry, metadata, UID/phiên cũ, cache hai tab, xóa mềm khách và xóa vật lý giữa hai client khi offline. Kết quả local: 460 test Flutter, 22 test Rules/backup, 1 test epoch và 35 test Super Admin, 3 test Service Worker và Analyze đạt. Bản Web Emulator build/sync-refresh-final có manifest 00D40C04A1551E8A9C1DD7A1. Edge dùng hai phiên độc lập cho mỗi cửa hàng, kiểm tra thêm/sửa/ngừng dùng/khôi phục/xóa khách, offline reload, reconnect, reload online và nút đồng bộ khi trình duyệt báo online nhưng Firestore bị chặn. Mở đủ 12 mục ứng dụng mỗi cửa hàng, kiểm tra thanh trạng thái và nút đồng bộ ở 320, 390 và 430 px. [Log trình duyệt](.qa/sync-refresh/browser-verified.log). Windows build Debug và ca tích hợp độc lập xóa khách, offline, reconnect, mở repository mới và từ chối lệnh epoch cũ đã đạt. Suite tích hợp Windows đầy đủ còn lỗi: Emulator mới timeout khi đọc collection; lượt chạy lại trên Emulator đã hoạt động trả permission-denied tại bước hai client chốt cùng requestId, trong khi ca xóa ngoại tuyến tiếp tục đạt. Chưa xác minh Safari iPhone trên 4G; chưa đủ điều kiện triển khai production. [Ca Windows đạt](.qa/sync-refresh/windows-target-final.log), [lượt timeout](.qa/sync-refresh/windows-warm.log) và [lượt checkout đồng thời](.qa/sync-refresh/windows-suite.log). Nhật ký nghiệm thu tại .qa/sync-refresh.

### Chuẩn bị bản phát hành đồng bộ

- Web/PWA khóa đúng 41 tệp tại .qa/sync-refresh/hosting-release, manifest B181307D3719F9BC1C1BD8FE. So với gói đang chạy, chỉ main.dart.js và offline-manifest.js có hash khác. Edge mở được màn đăng nhập của cả hai cửa hàng với Firebase nghiệp vụ bị chặn. Cấu hình phát hành chỉ gồm Hosting.
- Windows Release build đạt. Bộ cài ứng viên .qa/sync-refresh/windows-release/VLXD_App_Setup_1.0.16_sync_candidate.exe tạo từ script Inno hiện có, SHA-256 CF1C646A00D67E600FC90CD69DE45C50C54E5AE698E9B2843028B06A94B478E6, chưa ký và chưa cài. Hai gói giữ chế độ gửi Outbox thủ công.
- Đọc lại các ca checkout đồng thời trong Emulator. Các ca có hóa đơn đều có đúng một biên nhận tương ứng. Ca lỗi gần nhất có 0 hóa đơn, 0 biên nhận, tồn giữ nguyên 1.440.000 đơn vị lưu trữ. Đây là ca chốt không thành công, cản trở nghiệm thu phát hành. Billing production xác nhận false. Rules live 0ef0010b-b434-4939-b17e-0c7c0f4b17e7 khác bản local ở ràng buộc nhà cung cấp khi ghi biến động kho. Đã kiểm tra web chính thức vẫn phục vụ manifest trước. Chưa deploy Hosting/Rules hoặc cài Windows ứng viên.

## Reset dữ liệu nghiệp vụ hai cửa hàng — 02/12/2026

- Người dùng chốt cả Bảy Hải và Hai Sóc, giữ nhà cung cấp và danh mục hàng giữ lại, đưa kho/vốn về 0, xóa hóa đơn cũ. Người dùng xác nhận chỉ xóa hai mặt hàng Ngừng bán tại Hai Sóc và đưa Bảy Hải về danh mục trống.
- Đã sao lưu chỉ đọc các collection nghiệp vụ bằng công cụ hiện có tại D:/VLXD_Backups/vlxd-before-reset-20261202-164949. Hai file qua kiểm tra SHA-256. Bảy Hải có 0 hàng, hóa đơn và khách hàng theo snapshot. Hai Sóc có 64 hàng, gồm 2 trạng thái Ngừng bán, 4 hóa đơn, 4 khách, 34 biến động kho và 6 bản ghi hồ sơ nhà cung cấp. Đã diễn tập từ bản sao trên Emulator, sau đó áp dụng một transaction Firestore production với 119 thao tác ghi/xóa, đối chiếu toàn bộ snapshot trước ghi và đọc lại sau commit. Bảy Hải 0 mặt hàng và 0 nhà cung cấp. Hai Sóc giữ 62 mặt hàng với danh sách lô rỗng, giữ nguyên 6 bản ghi hồ sơ nhà cung cấp và xóa đúng 2 mặt hàng Ngừng bán. Cả hai có 0 hóa đơn, khách hàng, biến động kho, tồn, lượng giữ và vốn tồn kho. Phiên đồng bộ adminEpoch tăng lên 1 trong cùng transaction. Đã giữ tài khoản, phân quyền, nhật ký và mã chống ghi trùng. [Log nghiệm thu Emulator](.qa/store-reset/rehearse.log) và [log đọc lại production](.qa/store-reset/production.log).

## Tối ưu Super Admin Mobile PWA — 02/12/2026

- UI tại `super_admin/integration/public/style.css` và `index.html`. CSS riêng đến 767 px chuẩn hóa tiêu đề, bộ lọc, khoảng cách, nút, bảng và hộp thoại. Bảng rộng cuộn ngang trong khung, hàng dùng mã nghiệp vụ hiện có. Cấu hình viewport hỗ trợ trình duyệt tương thích thu vùng nội dung khi mở bàn phím.
- Edge local với Firebase Emulator `demo-vlxd-superadmin`: 27 mục điều hướng và 5 trạng thái/màn bổ sung cho mỗi cửa hàng. Kiểm đủ 11 chiều rộng (320, 360, 375, 390, 414, 430, 768, 1280, 1366, 1440, 1920 px), tổng 704 lượt. 128 cặp ảnh đối chứng Desktop trước/sau tại 4 chiều rộng cho 32 màn Bảy Hải khớp byte từng cặp. Không phát hiện tràn trang, lỗi căn bảng Mobile hoặc ký tự thay thế UTF-8.
- Đã thử chạm menu, danh sách nhà cung cấp, lỗi tải và nút thử lại, lọc giữ vị trí cuộn ngang, xuất CSV, mở/đóng chi tiết, hủy xóa vĩnh viễn và nút gửi biểu mẫu trong viewport thu thấp. 28 bài test UI đạt. Bundle local `super_admin/cloud/bundle-review-UG42Ka` khớp hai tệp nguồn. Nghiệm thu bằng dữ liệu mẫu. Chưa thử bàn phím hoặc PWA trên điện thoại thật. Đã triển khai Super Admin production 497e175c trên Workers Free từ gói .qa/admin-mobile/pages-production, chỉ đổi style.css và index.html. Xác minh 16/16 tệp và /api/config khớp bản trước. Bản quay lui f52a8fef. Web bán hàng vẫn là bản đã phát hành 1.0.16+17, manifest xác minh 050909897B9C26598F160997.
- Minh chứng [log trình duyệt](.qa/admin-mobile/verified-browser.log), [log thao tác](.qa/admin-mobile/verified-flows.log), [ảnh hàng hóa trước](.qa/admin-mobile/before-products-390.png), [ảnh hàng hóa sau](.qa/admin-mobile/after-products-390.png), [ảnh báo cáo sau](.qa/admin-mobile/after-report-results-390.png) và [ảnh menu sau](.qa/admin-mobile/after-menu-390.png).

## Nghiệm thu bảng Sổ kinh doanh và Super Admin — 02/12/2026

- Chuẩn bị phát hành ngày 02/12. Gói Hosting tại `.qa/ledger-tables/hosting-production/public`, phiên bản 1.0.16+17, manifest `050909897B9C26598F160997`, Outbox thủ công. Gồm 41 tệp như gói chính thức trước; ba tệp thay đổi là main.dart.js, flutter_bootstrap.js và offline-manifest.js. Edge local mở được màn chọn cả hai cửa hàng; 3 test service worker đạt. Đã phát hành riêng Firebase Hosting theo xác nhận chỉ dùng gói miễn phí. Cloud Billing API trả billingEnabled=false cho vlxd-bay-hai. Bản live 089f6e4f0cb6f80c, bản quay lui 96eb8fed50748f66. Đối chiếu lại toàn bộ 41/41 tệp trên vlxd-bay-hai.web.app bằng SHA-256: khớp gói đã duyệt.
- Trước đợt cập nhật, Super Admin production trên Cloudflare Pages chạy deployment `ad949149-cfff-4f14-b7ae-515b29fd7c2b`, cấu hình công khai cho biết 70 lệnh, phiên duy trì và thiết bị tin cậy đang bật. Đã chuẩn bị ba tệp UI dựa trên hash bản đang phục vụ trong `.qa/ledger-tables/admin-production-ui`. Worker của bundle review dùng RELEASE_READY=false. Đã tìm được nhật ký deploy gốc và bundle-review-09s3Qn tương ứng. Đã dựng lại Worker theo đúng hai thay thế của lệnh phát hành cũ (SHA-256 F6051521D9EE22B98D3BF5A0782864B9CE177BD01D15DCB9840CB038D6A9DA30). Đã tải 16 tài nguyên từ tên miền chính thức và đối chiếu các tệp có trong bản lưu. Gói .qa/ledger-tables/admin-pages-production gồm 18 tệp, thay ba tệp UI, kiểm tra cú pháp Worker và hai tệp JS đạt. API Cloudflare xác nhận deployment hiện tại, nhưng mục subscriptions và billing/profile đều trả 403. Người dùng xác nhận Workers Free. Đã triển khai bản f52a8fef trên nhánh main của vlxd-admin. Wrangler tải ba tệp thay đổi; 16/16 tài nguyên trên tên miền chính thức khớp SHA-256. /api/config khớp trước và sau phát hành; kiểm tra preview ẩn danh trả 401, sai Origin trả 403. Bản quay lui ad949149-cfff-4f14-b7ae-515b29fd7c2b.
- Flutter dùng bảng chung trong `lib/ui/accounting.dart` và `lib/ui/business_ledger_ui.dart`. Bản PWA Emulator `build/ledger-review` có mã manifest `6CAA32446B43BA50A8744808`. Đã so SHA-256 của main.dart.js phục vụ tại localhost với tệp build. Trên Edge mới, cả hai cửa hàng hiển thị phiếu chi 120.000 đ ở bảng sáu cột (1440 px) và thẻ chứng từ (390 px). Menu mở được “Ghi bút toán bù”, đóng được và không còn dòng phân trang “0 dòng”. [Desktop Bảy Hải](.qa/ledger-tables/accepted-bh-1440.png) · [Mobile Bảy Hải](.qa/ledger-tables/accepted-bh-390.png) · [Desktop Hai Sóc](.qa/ledger-tables/accepted-hs-1440.png) · [Mobile Hai Sóc](.qa/ledger-tables/accepted-hs-390.png).
- Trước lần bỏ dòng phân trang, `current-0.log` và `current-1.log` đủ 8 tab × 9 chiều rộng (320–1920 px) × 3 cỡ chữ (100%, 125%, 145%) × 2 cửa hàng. Toàn bộ 456 test Flutter đã đạt ở lượt trước đó. Bản cuối qua Analyze và 52 test liên quan, gồm kiểm tra bố cục và thao tác trong `test/uiux_v83_payment_layout_test.dart`.
- Super Admin sửa `super_admin/integration/public/style.css`, `app.js` và `workflow-ui.js`. Log ghi nhận 27 mục điều hướng mỗi cửa hàng, kiểm riêng báo cáo, chứng từ quản trị, chi tiết hàng và báo giá. 26 test UI và một test Rules epoch qua Emulator đạt. Bundle local đã build. [Bằng chứng và log](.qa/ledger-tables/).
- Mobile được kiểm tra bằng viewport Edge trên Windows. Chưa nghiệm thu điện thoại thật hoặc bàn phím ảo thiết bị. Đợt này chỉ dùng dữ liệu thử, chưa triển khai production.

## Đóng gói VLXD 1.0.16+17 — 01/12/2026

- 02/12: Tái hiện trên Edge local việc tab thường còn thấy bản cũ trong khi hồ sơ ẩn danh nhận bản mới. Service worker đã tải bản mới nhưng chờ mọi tab/PWA cùng hồ sơ đóng. Mở lại trong cùng hồ sơ nhận bản mới. Hosting chính thức trả `1.0.16+17`. Chưa xác minh trạng thái cache trên máy người dùng.
- Web/PWA 1.0.16+17 đã phát hành tại [link chính thức](https://vlxd-bay-hai.web.app/) bằng gói ZIP 41 tệp. Hosting hiện tại `96eb8fed50748f66`, bản quay lui `aaae1f446bd7e5cc`. Năm tệp chính trên CDN khớp SHA-256; Edge thấy cả hai cửa hàng và cache đúng phiên bản. Rules trước và sau vẫn `0ef0010b-b434-4939-b17e-0c7c0f4b17e7`, billing tắt. Chỉ triển khai Hosting, kiểm tra trình duyệt ở màn chọn cửa hàng.
- Web/PWA: `output/VLXD_Web_PWA_1.0.16.zip`, đối chiếu SHA-256 của 41 tệp với bản build. Edge hiện hai lựa chọn cửa hàng và cache được ứng dụng cùng SQLite. Ba test service worker đạt. Bản đóng gói dùng chế độ gửi Outbox thủ công.
- Windows: `release/installers/VLXD_App_Setup_1.0.16.exe` đã cập nhật tại chỗ từ 1.0.13 lên 1.0.16+17. Đối chiếu 25 tệp cài với build. Hai SQLite giữ nguyên checksum, Outbox đều trống trước khi cài. Giữ gửi Outbox thủ công và cờ nghiệp vụ của bản Windows. Chưa mở phiên dữ liệu thật sau khi cài.
- Đối chiếu chỉ đọc Rules production. Rules đang phục vụ chưa có điều kiện kiểm tra hồ sơ NCC của phiếu nhập đã bổ sung trong mã nguồn. Không thay Rules hoặc dữ liệu production trong đợt này.

## Rà soát tiếng Việt và dữ liệu hiển thị — 01/12/2026

- Kiểm thử đầu cuối trên Edge và Firebase Emulator bằng `node tools/pwa-offline-emulator.mjs --reverse`. Tài khoản Super Admin mẫu đăng nhập qua Auth Emulator và được xác minh theo UID. Cả sáu lượt sửa, xem trước và xác nhận trên giao diện đều thành công. PWA hiển thị chi tài xế 45.000 đ và lương còn 1.400.000 đ ở mỗi cửa hàng, báo giá 130.000 đ tại Bảy Hải và 140.000 đ tại Hai Sóc. Dữ liệu cập nhật trong cùng phiên khi mở từng mục. Mỗi lượt chỉ ghi cửa hàng được chọn. Log `.qa/checks/v94-operations-auth-ui.log`.
- Kiểm thử chiều Super Admin → Web/PWA bằng `node tools/pwa-offline-emulator.mjs --reverse` trên Edge và Firebase Emulator. API Super Admin xem trước và áp dụng ba chỉnh sửa mẫu mỗi cửa hàng. PWA thấy tên tài xế mới và chi 45.000 đ, lương còn trả 1.400.000 đ, báo giá 130.000 đ ở Bảy Hải và 140.000 đ ở Hai Sóc khi mở từng mục trong cùng phiên. Hóa đơn, tồn kho, bản báo giá gốc và cửa hàng còn lại giữ nguyên. Phiên Super Admin dùng xác thực giả lập. Log `.qa/checks/v94-operations-reverse.log`.
- Kiểm thử bổ sung giao hàng, lương và báo giá trên Edge với `demo-vlxd-tests`. Mỗi cửa hàng tạo một chuyến từ hóa đơn, xác nhận hoàn tất, lưu một kỳ lương có ứng và một báo giá từ giỏ. Super Admin đọc cùng Firestore qua tuyến chỉ đọc thử nghiệm, hiển thị đúng phí giao 50.000 đ, chi tài xế 35.000 đ, lương còn 1.100.000 đ và báo giá lần lượt 125.000 đ (Bảy Hải), 135.000 đ (Hai Sóc). Báo giá giữ nguyên hóa đơn và tồn. Cửa hàng còn lại giữ nguyên ở từng lượt.
- Bổ sung cột phí/chi giao hàng, kỳ lương, ứng và còn phải trả, đồng bộ cột CSV, thêm đường mở hóa đơn gốc từ chuyến. Xem báo giá giữ độ chính xác của số lẻ. 24 test Node đạt. Chạy lại bằng `node tools/pwa-offline-emulator.mjs --operations` với bản Emulator chạy ở cổng 7374. Log `.qa/checks/v94-operations-cross.log`. Không triển khai production.

- Sửa 83 dòng lỗi mã hóa trong `lib/ui/app.dart` và `lib/ui/shell.dart`, gồm tiêu đề, menu, trạng thái, tiền và các điều kiện đọc trạng thái của Tổng quan. Quét lại mã nguồn giao diện Flutter, Web/PWA và Super Admin; không thấy chuỗi lỗi mã hóa còn lại trong phạm vi quét. Mục quản trị nội bộ dùng tên Sổ kinh doanh.
- Super Admin hiển thị thu ròng và còn nợ theo đơn, nhận diện khoản thu đã hủy và phiếu hoàn, kết nối hồ sơ khách với hóa đơn theo ID. Mục Nhập xuất kho và CSV đọc số lượng, ngày và NCC ghi trên phiếu. Hồ sơ NCC ở App và Super Admin phân biệt phiếu có ghi công nợ và phiếu chỉ ghi kho. Super Admin chỉ xem cũng tra được NCC. Các liên kết dùng dữ liệu đúng cửa hàng, không thêm bảng hoặc thay đổi sổ gốc.
- Flutter Analyze sạch, 432 test Flutter, 19 test Node liên quan và bộ kiểm thử Super Admin qua API/REST Emulator đạt. Không triển khai production.
- Bản PWA trên Edge chạy với `demo-vlxd-tests`: ở mỗi cửa hàng thử bán, nhập kho có NCC, thu nợ khi mất mạng rồi kết nối lại hai lần. Super Admin chạy đúng mã giao diện qua tuyến chỉ đọc thử nghiệm lấy chứng từ từ cùng Emulator. Đối chiếu mỗi nơi chỉ có một đơn, một lần nhập và một khoản thu mới, đúng NCC, thu ròng 147.000 đ và còn nợ theo đơn 191.000 đ. Theo dõi log `.qa/checks/v94-display-cross.log`.

## V9.4.2 — Menu gọn, mã đối tác, tự tạo NCC từ danh mục

- Desktop giữ Lịch sử khách hàng một dòng; Cài đặt và Đăng xuất cố định. Menu thiếu chỗ chuyển mục phụ sang menu thêm, ưu tiên lịch sử. Hai Sóc có dòng Gò Dầu • Tây Ninh. Lịch sử có bảng khách hàng và dòng hóa đơn gọn, giữ giỏ mua lại hiện tại.
- Chủ đăng nhập Firebase online: tự rà soát tên NCC cũ, tạo hồ sơ thiếu theo lô tối đa 5 bằng giao dịch revision hiện có nếu không còn Outbox chưa xử lý. Tên gần giống/xung đột được giữ để đối chiếu; bí danh lịch sử của NCC đổi tên được bảo toàn. Không sửa chứng từ, tồn, quỹ, số dư hay suy ra NCC cho lô cũ. Không thêm trường vào schema.
- Mã NCC dùng mã hồ sơ đã lưu, mã mới NCC-001...; KH legacy dạng số và mã hiển thị từ ID UUID được rút gọn bằng base36 của checksum cũ; không dùng mã hiển thị để ghi dữ liệu. Mã KH không phải khóa duy nhất toàn hệ thống. App và Super Admin nguồn tích hợp hiển thị cùng quy tắc, tách theo cửa hàng. Giữ ID nội bộ. Không đổi mã các loại chứng từ khác.
- Node: 6 test mã hiển thị/báo giá đạt, JS syntax đạt. UI review đầy đủ bị thiếu source service-account.mjs trong ZIP; chưa chạy Flutter SDK, Emulator, browser, Windows hoặc build Cloudflare. Bổ sung test hồi quy Dart nhưng chưa thực thi. Chưa deploy. Không thay Rules, dữ liệu thật hoặc cấu hình Firebase.

## V9.4.1 Lịch sử khách hàng và mã NCC danh mục — 01/12/2026

- Thêm trang chính ID 11, không đổi ID trang cũ. Desktop ngay sau Công nợ; Mobile có lối tắt Lịch sử. Tái sử dụng giỏ V9.3, không pop shell khi chuyển bán hàng.
- Form thêm/sửa sản phẩm luôn có bộ chọn NCC theo mã (mở danh sách khi chưa gõ) hoặc theo tên (gợi ý từng ký tự). Một lựa chọn dùng chung cho nhập đầu kỳ; Kho sử dụng cùng component.
- Hiển thị mã NCC trên danh mục khi hồ sơ khớp chính xác hoặc phiếu nhập có ID rõ ràng. Chủ có thao tác Gán mã NCC hàng hóa cũ với xem trước; tạo hồ sơ thiếu theo nhóm tên chính xác, mỗi giao dịch tối đa 5, không ghi công nợ/chi quỹ/lô cũ. Tên gần giống hoặc bằng chứng xung đột cần đối chiếu. Không thêm trường supplierId vào Product vì Rules và client cũ không hỗ trợ; ID thực tế vẫn trên phiếu nhập, tên danh mục là thông tin gợi ý.
- Chưa chạy Flutter Analyze, widget tests, Emulator hoặc build vì môi trường sửa ZIP thiếu Flutter SDK. Có test mới và cập nhật kịch bản cũ. Chưa deploy.

## V9.4 Liên kết Sổ kinh doanh — 01/12/2026

- Đính chính nguồn NCC: Hàng hóa và Kho dùng chung bộ chọn theo mã hoặc các từ trong tên, lấy hồ sơ từ Công nợ. Tạo mới tự cấp mã `NCC-…` trong giao dịch hiện có và giữ kiểm tra trùng tên/mã. Phiếu mua mới bắt buộc chọn hồ sơ và cách thanh toán. Phiếu nhập tồn cũ có thể lưu ID NCC trên phiếu mà không ghi phải trả hoặc chi quỹ.
- Phiếu có NCC mang ID và tên NCC tại lúc nhập. Sổ nhập hàng và Excel lấy liên kết từ chứng từ gốc, còn công nợ dùng hồ sơ liên kết hiệu lực và giới hạn đổi NCC đã có. Tên NCC văn bản trên hàng hóa cũ vẫn đọc được, không dùng để gán ngược vào các lô cũ. Super Admin có thể chọn hồ sơ khi nhập lô chỉ ghi kho. Rules địa phương giới hạn liên kết trong cùng cửa hàng.
- Outbox dùng kiểu `receive-stock-ncc.v1` cho phiếu có NCC. Payload kiểu cũ giữ nguyên và vẫn đồng bộ được. Client cũ không gửi được kiểu mới từ cùng hàng đợi, cần mở lại bằng client đã cập nhật. Mua mới có thanh toán và tạo hồ sơ NCC vẫn cần phiên online. Không phát hành Rules hoặc migration production.
- Đính chính NCC qua Flutter Analyze, 420 Flutter test (gồm thao tác ở Hàng hóa/Kho), 21 test Rules và một lần kiểm riêng giao dịch mua có trả một phần, 14 test Super Admin. Tương thích cũ được kiểm qua dữ liệu, payload và quyền ghi kiểu cũ trên Emulator. Chưa chạy bộ cài Windows đời cũ.
- PWA đính chính đã build và chạy lại trên Edge với `demo-vlxd-tests`. Mỗi cửa hàng đồng bộ đúng một phiếu tồn cũ có ID NCC của mình, một đơn bán và một khoản thu nợ. Sổ công nợ và quỹ không sinh chứng từ từ phiếu tồn cũ. Lần kết nối lại thứ hai giữ nguyên dữ liệu. Log `.qa/checks/v94-supplier-pwa.log`.
- Super Admin qua API và REST Emulator xác nhận ở cả hai cửa hàng: tự cấp mã hồ sơ, liên kết trên phiếu chỉ ghi kho, kế thừa NCC từ phiếu khi ghi công nợ sau, chặn hủy phiếu đã có công nợ và gửi lại khoản trả đúng một lần.
- Sổ nhập hàng tra mã và tên NCC qua phiếu nhập gốc, dòng công nợ và hồ sơ cùng cửa hàng. Hóa đơn mua, lượng trả theo lô và tiền trả được đối chiếu qua chứng từ hiện có. Lô chỉ ghi kho hoặc thiếu bằng chứng vẫn hiển thị phần cần đối chiếu. App và Excel dùng chung dòng dữ liệu. Công nợ tách phải thu khách và phải trả NCC theo số dư hiện tại, còn thu chi và kết quả kinh doanh theo ngày chứng từ tương ứng.
- Nhập hàng có xác nhận thanh toán dùng chung giao dịch kho, công nợ và quỹ. Trả NCC và thu nợ chỉ ảnh hưởng công nợ và quỹ. Chi phí giá vốn dựa trên phân bổ đã bán. Chuyển quỹ và vốn chủ tách khỏi kết quả kinh doanh. Khoản hoàn khi trả toàn đơn dùng quỹ đã khai báo, hoặc để chưa xác định. Chứng từ cũ giữ nguyên.
- Super Admin dùng cùng dữ liệu cửa hàng. Đổi NCC có lý do và chỉ đổi liên kết đã có khi chưa trả tiền/trả hàng. Chặn sửa trực tiếp giá trị, ngày hoặc hủy phiếu nhập đã ghi công nợ. Xử lý phần thay đổi bằng chứng từ trả hàng hoặc đối chiếu trước. Chưa có nghiệp vụ kê khai thuế hay tái lập báo cáo theo số đã chốt từng kỳ.
- Kiểm thử ngày 01/12: Analyze sạch, 417 Flutter test đạt, gồm đọc lại XLSX, thử lại Outbox và giao diện 320/390/430/768/1440 px. 13 Node test liên quan đạt. Super Admin qua Auth/Firestore Emulator đối chiếu nhập, trả NCC, thử ghi lại và tách hai cửa hàng. [Web DEMO local](http://127.0.0.1:7368/) build và phục vụ thành công. Không phát hành production.
- PWA trên Edge đã đạt kiểm thử đầu cuối với Auth/Firestore Emulator `demo-vlxd-tests` ở cả Bảy Hải và Hai Sóc. Mỗi cửa hàng xếp 1 đơn bán, 1 phiếu nhập chỉ ghi kho và 1 khoản thu nợ vào Outbox khi trình duyệt offline. Khi bật mạng, kiểm tra trực tiếp Firestore thấy đúng 3 lần ghi, tồn tăng ròng 2 m², nợ từ 238.000 đ còn 191.000 đ. Không trùng sau lần kết nối lại thứ hai và cửa hàng còn lại không thay đổi. Kịch bản ở `tools/pwa-offline-emulator.mjs`, log ở `.qa/checks/pwa-offline-emulator.log`. Phạm vi là PWA đang mở trên Edge, chưa kiểm tra đóng/mở lại ứng dụng khi offline hoặc Safari iPhone.

## V9.3 Lịch sử mua hàng — 01/12/2026

- Vào Công nợ → Lịch sử mua hàng. Tìm khách theo tên, mã hoặc SĐT, xem hóa đơn mới nhất, tổng mua theo giá trị đơn còn hiệu lực và công nợ từ sổ khách. Đơn hủy/trả vẫn tra cứu được, còn hóa đơn Super Admin đã xóa mềm được ẩn theo cờ dữ liệu.
- Mua thêm chọn khách trong giỏ Bán hàng. Mua lại kiểm tra hàng khả dụng, giá và quy đổi hiện hành, giữ nguyên hóa đơn cũ. Giỏ đang có hàng cần chọn cách tiếp tục. Nếu thuộc khách khác thì mở giỏ đó để xử lý trước. Route đọc snapshot của đúng controller cửa hàng và có nhãn khi đang dùng bản lưu cục bộ.
- 15 ca riêng và 408/408 toàn bộ Flutter test đạt. Analyze sạch. Web build bằng `node tools/vlxd.mjs build-web`. Edge kiểm tra đường vào lịch sử và quay về bán hàng ở 390/1440 px cùng PWA cache. Widget test kiểm tra 320/390/430/768/1440 px. Ca offline và đồng bộ dùng dữ liệu fixture cùng Outbox thử hiện có, chưa chạy PWA kết nối Firebase đầu cuối. [Web DEMO local](http://127.0.0.1:7368/). Log tại `.qa/purchase-history/`.

## Giao diện Super Admin Web/PWA — 01/12/2026

- Tổng quan có bốn lối tắt Tìm hóa đơn, Hàng hóa, Kho và Công nợ. Tìm hóa đơn chọn sẵn loại kết quả. Các công cụ còn lại mở từ menu.
- Màn sửa và xác nhận hiển thị cửa hàng. Bản xem trước làm nổi bật tiền, số lượng khả dụng và công nợ có thay đổi, lấy từ kết quả đối chiếu của backend. Phiếu chuyển hiển thị hướng gửi → nhận. Bản xem trước cũ khóa nút lưu và cho tải lại hóa đơn.
- 24/24 test Node đạt. Edge kiểm tra 390 px và 1366 px, xác nhận bộ lọc cửa hàng, thao tác xem trước cũ, lưu hóa đơn mẫu qua Emulator và service worker hoạt động. Đã đối chiếu SHA-256 các tài nguyên Web/PWA với bundle review Cloudflare. [Super Admin local](http://127.0.0.1:8808/). Log tại `.qa/admin-ui-refresh/`. Chưa phát hành bản này lên production.

## Hồi quy nghiệp vụ PWA — 01/12/2026

- Bán hàng và thu tiền dùng kiểm tra VND nguyên. `150.000` là 150.000 đ, còn `-100`, `1.5`, chữ và tiền vượt giới hạn bị chặn. Kiểm thử xác nhận đơn/công nợ giữ nguyên khi nhập sai.
- Cộng các dòng của cùng sản phẩm trước khi cảnh báo vượt tồn. Giữ quyền hiện có của Chủ. Khi giỏ, số tiền, khách hoặc phiên thay đổi trong lúc mở xác nhận, yêu cầu xác nhận lại ngay cả khi tổng tiền bằng cũ.
- Trước khi ghi checkout vào Outbox, kiểm tra định dạng lệnh, đơn vị/số lượng, phương thức thu, giới hạn tiền và khách đang khả dụng. Khi thử lại cùng requestId, bài hồi quy kiểm tra số hóa đơn và tồn kho.
- Service worker cài đủ cache rồi chờ tab cũ đóng. Edge chạy logic Dart biên dịch JS, thử chuyển bản trong trình duyệt và mở lại Web DEMO khi mất mạng. Flutter Analyze sạch. Suite Flutter có 392 ca đạt trước khi chạy lại file có một assertion fixture sai. File đó chạy lại đạt 5/5, tổng cộng 393 ca khác nhau đạt. Service worker Node 3/3.
- Firebase Emulator qua hai client Flutter Windows debug đạt. Lệnh gửi lại giữ đúng một đơn và số tồn. Web DEMO đã kiểm tra PWA/offline riêng trên Edge, chưa chạy PWA kết nối Firebase Emulator đầu cuối. Các ô tiền khác ngoài chốt đơn và thu nợ vẫn dùng formatter hiện có.
- Lệnh kiểm tra nhanh từ thư mục dự án:

  ```powershell
  & 'D:/development/flutter/bin/flutter.bat' test --no-pub test/money_input_formatter_test.dart test/sales_group1_ui_test.dart test/debt_view_test.dart test/offline_checkout_preflight_test.dart test/shop_offline_checkout_test.dart test/offline_checkout_command_test.dart test/sync_engine_test.dart
  node --test tools/pwa-worker.test.mjs
  ```

Web DEMO tại [preview local](http://127.0.0.1:7373/), log tại `.qa/pwa-logic/`. Flutter test runner Chrome ở môi trường này treo khi khởi tạo iframe. Kiểm thử chạy mã Dart biên dịch JS và service worker bằng Edge qua Playwright đã đạt.

## Dọn dự án — 29/11/2026

Nguồn Super Admin tích hợp đã chuyển về `super_admin/`. Điểm chạy mới là `node tools/vlxd.mjs`. Cấu trúc, danh mục lưu trữ, rollback và kiểm thử ở [báo cáo dọn dự án](docs/PROJECT_CLEANUP.md).

## V9 local — 29/11/2026

Đã sửa kiểm tra phân bổ lô khi xuất/hủy giữ và trả toàn bộ. Kết quả, giới hạn tương thích Windows và bằng chứng nghiệm thu tại [kiểm toán V9](docs/V9_AUDIT.md).

## Phát hành giao diện Web/PWA — 28/11/2026

Đã phát hành 15 mẫu đã duyệt lên [Web/PWA chính thức](https://vlxd-bay-hai.web.app), chỉ cập nhật Hosting. Manifest PWA 544F0915BD175C93090B9940. Đã đối chiếu SHA-256 của index.html, main.dart.js, offline-sw.js và offline-manifest.js trên Hosting với bản build production.

## Triển khai UI/UX local — 28/11/2026

Tiến độ hiện tại, ảnh trước/sau và giới hạn nghiệm thu trong [báo cáo UI/UX](docs/uiux/UIUX_IMPLEMENTATION_REPORT.md). Đã hoàn thiện bốn mẫu cuối, đủ 15 mẫu đã duyệt. Web DEMO local đã build, 338 bài kiểm thử đạt và flutter analyze sạch. Các kết quả của lượt chuẩn bị bên dưới là lịch sử.

## Chuẩn bị kiểm thử UI/UX local — 28/11/2026

- Flutter SDK có sẵn tại `D:/development/flutter`. Tận dụng Edge, Playwright, pngjs và pixelmatch đã cài. Không cài thêm SDK, package, trình duyệt hoặc driver.
- Build Web DEMO riêng tại `build/uiux-web`. Máy chủ chỉ nghe tại `127.0.0.1:7358`, yêu cầu dấu nhận dạng DEMO và phục vụ manifest offline không gắn Firebase. Playwright mở phiên Edge riêng, chặn kết nối ngoài và xác minh service worker/cache local.
- 15 ảnh Web chờ duyệt tại `.qa/uiux-review/index.html`: đăng nhập DEMO, Tổng quan, Hàng hóa, Bán hàng và Kho, mỗi trang ở 390×844, 768×1024 và 1440×900. So với lượt chụp độc lập, cả 15 ảnh có 0 pixel khác ở ngưỡng đã cấu hình.
- 3 Flutter Golden Test màn hình đăng nhập đạt ở chế độ so sánh, riêng cho ba kích thước. 10 Widget Test responsive/thao tác đạt ở lượt chạy tuần tự. Integration Test DEMO vào vai trò Chủ và mở Bán hàng đạt trên Windows debug. Linker Windows báo thiếu PDB thư viện Firebase nhưng build và test hoàn thành. DevTools phục vụ cổng 9100, HTTP 200. Chưa gắn DevTools với VM service để đo hiệu năng, chưa nghiệm thu Safari hay cài PWA trên thiết bị thật.
- Chỉ bổ sung kịch bản QA và test, dùng dữ liệu mẫu, không đổi giao diện, nghiệp vụ, database hay production. Đợi duyệt ảnh trước khi triển khai thay đổi UI/UX.

Chạy lại từ thư mục dự án:

```powershell
& 'D:/development/flutter/bin/flutter.bat' build web --release --no-pub --no-web-resources-cdn --pwa-strategy=none --output=build/uiux-web --dart-define=DEMO_MODE=true --dart-define=DEMO_STORAGE_KEY=vlxd.uiux --dart-define=VLXD_PARTIAL_RETURN_REVIEWED=true
node tools/uiux-browser.mjs --serve
# Dừng máy chủ trước khi chụp; kịch bản chụp tự mở và đóng máy chủ.
node tools/uiux-browser.mjs
$env:VLXD_QA_BASELINE = (Resolve-Path .qa/uiux-review).Path
$env:VLXD_QA_RUN = 'uiux-recheck'
node tools/uiux-browser.mjs
Remove-Item Env:VLXD_QA_BASELINE,Env:VLXD_QA_RUN
# Chạy từng lệnh Flutter tuần tự để tránh tranh khóa native assets.
& 'D:/development/flutter/bin/flutter.bat' test --no-pub test/uiux_golden_test.dart test/ui_responsive_real_source_v3_test.dart test/mobile_responsive_sales_test.dart
& 'D:/development/flutter/bin/flutter.bat' test --no-pub -d windows integration_test/uiux_demo_test.dart
& 'D:/development/flutter/bin/cache/dart-sdk/bin/dart.exe' devtools --host 127.0.0.1 --port 9100
```

Đặt `VLXD_QA_NODE_MODULES` nếu bộ node_modules chứa Playwright, pngjs và pixelmatch nằm ngoài vị trí mặc định. Ảnh Golden của màn hình đăng nhập dùng Noto Sans và Material Icons được nạp riêng trong test. Bộ ảnh trình duyệt là bộ để duyệt giao diện thực tế.

## Rà soát 16 nhóm và phát hành bổ sung Super Admin — 27/11/2026

| Nhóm | Phạm vi đối chiếu |
| --- | --- |
| 01–02 | Danh mục gọn, tìm kiếm, bán hàng ba chế độ, tiền nhập nhanh và nháp. |
| 03–05 | Chỉ số kho, kiểm kê/hàng hỏng, công nợ ba nhóm, báo cáo theo kỳ và theo mặt hàng. |
| 06–07 | Sổ kinh doanh, mã hiển thị BH/HS, Excel giữ mã gốc, thu chi/quỹ, kết quả kinh doanh cuối sổ. |
| 08 | Super Admin xem trước, duyệt ghi, lưu lịch sử, khóa và thu hồi phiên. Bổ sung nút kiểm kê và ghi hàng hỏng trong từng lô. |
| 09–11 | Hồ sơ nhà cung cấp gắn phiếu nhập, chuyển quỹ, thu chi khác, vốn, trả nhà cung cấp theo lô gốc. |
| 12–14 | Cập nhật danh mục hàng loạt, nhân bản không kèm tồn, lịch sử giá/kho, công cụ tính và quy đổi. Super Admin có thêm nhân bản trong cửa hàng và đổi nhóm nhiều mặt hàng. |
| 15–16 | Cảnh báo, đối chiếu giao dịch, báo giá có phiên bản, in, Excel và chuyển đơn. |

- Báo cáo Super Admin dùng giá vốn phân bổ của đơn đã lưu, bổ sung thu/chi khác và chứng từ hủy quỹ, bỏ chuyển quỹ và vốn khỏi lợi nhuận. Đọc ngày trả hàng để giới hạn ảnh hưởng theo kỳ. Thiếu chứng từ gốc thì đánh dấu cần đối chiếu.
- Kiểm tra 29 ca Node và 26 ca Flutter đạt. Kiểm kê/hao hụt chạy qua domain biên dịch trên hai bộ dữ liệu mẫu, xác minh một chứng từ, một biến động tồn, từ chối lô đã đổi và giữ cửa hàng kia nguyên trạng. Đổi nhóm và nhân bản qua xem trước, từ chối trùng sản phẩm đích hoặc trùng mã hàng. Chưa chạy hết từng luồng trên thiết bị thật.
- Super Admin chính thức `vlxd-admin.pages.dev` đã lên deployment `ad949149-cfff-4f14-b7ae-515b29fd7c2b`. Bản quay lui `75c69226-7cc0-4ffb-8979-cc52a77be625`. Năm tệp live khớp SHA-256, giữ 70 lệnh và cơ chế phiên/thiết bị tin cậy. HTTPS từ chối 401 cho POST ẩn danh, 403 với Origin sai.
- Sao lưu mới chỉ đọc ở `D:/VLXD_Backups/vlxd-before-super-admin-audit-20261127-025752`, checksum đạt cho cả hai cửa hàng. Không có ghi thử production hoặc thay IAM, Rules, billing. Web/PWA bán hàng giữ bản `1.0.15+16`. Không build Windows/Android.
- Giới hạn còn lại: khóa xóa vật lý dữ liệu nghiệp vụ production cho tới khi nghiệm thu đồng bộ thiết bị offline. Hoàn tác các nghiệp vụ đã phát sinh tiền thật theo chứng từ đính chính/bù có đối chiếu. Super Admin cần mạng; các nghiệp vụ tài chính mới trên Web/PWA ghi bằng transaction trực tuyến.

## Báo giá trong Super Admin — 27/11/2026

- Đã phát hành mục Báo giá cho Bảy Hải và Hai Sóc trên `vlxd-admin.pages.dev`, deployment `75c69226-7cc0-4ffb-8979-cc52a77be625`. Bản quay lui `c04b2431-b5b8-4641-91e5-9467b56e77a5`. Giữ thiết bị tin cậy, phiên duy trì, quyền ghi và chuyển báo giá thành đơn.
- Tạo và sửa bằng luồng xem trước/xác nhận, ghi kế tiếp vào `quote` / `quoteRevision`. Chặn sửa từ phiên bản cũ hoặc báo giá đã chuyển đơn. In A4 và xuất `.xlsx` dùng bản đã lưu và đối chiếu tiền theo nhóm sản phẩm/đơn giá.
- Kiểm tra dữ liệu mẫu hai cửa hàng đạt cho tạo, sửa, gửi lại, từ chối lượng sai và cách ly. Đã kiểm tra PDF A4 một trang bằng Edge và đối chiếu XML, CRC, ô tiền của hai tệp Excel mẫu. Production từ chối POST ẩn danh và sai Origin, tệp Excel JavaScript live khớp bundle. Không ghi thử vào production, không đổi Firebase Rules/billing/IAM và không build Windows/Android.

## Web/PWA 1.0.15 và Super Admin — 27/11/2026

- Web/PWA `1.0.15+16` đã phát hành tại `vlxd-bay-hai.web.app`, Hosting `fe07a7339d39b936`, Rules `0ef0010b-b434-4939-b17e-0c7c0f4b17e7`. SHA-256 JavaScript đang phục vụ khớp bản build, fingerprint tài nguyên offline `1630D87E31F765827C884F9E`.
- Super Admin đã phát hành tại `vlxd-admin.pages.dev`, deployment `c04b2431-b5b8-4641-91e5-9467b56e77a5`, giữ mã phát hành `vlxd-admin-1.0.0` tương thích marker ghi dài hạn. Giữ 47 lệnh cũ và có tổng 69 lệnh, thiết bị tin cậy, phiên duy trì, thu hồi thiết bị và Auth tách quyền. HTTPS trả 401 cho POST ẩn danh, 403 khi sai Origin. Tệp ứng dụng live khớp SHA-256.
- Sao lưu trước phát hành tại `D:/VLXD_Backups/vlxd-before-1.0.15-20261127-023911-3912074d`, checksum 42 tài liệu Bảy Hải và 298 Hai Sóc đã xác minh cùng revision/generation/adminEpoch. Rollback Web `8bcc5df1fa9c45bc`, Rules `0b2280c2-4fd2-45b9-9dfc-975392b9716d`, Pages `8816f1d9-ff26-4a58-85f6-0bd33a5152ac`. Chủ cửa hàng xác nhận hàng đợi các thiết bị trống. Outbox Windows đọc riêng hai cửa hàng đều 0 giao dịch chưa giải quyết.
- Nhóm 01, 02, 12, 14: thu gọn bộ lọc/form, bán hàng theo ba chế độ, nhân bản hàng không kèm tồn, cập nhật theo nhóm có xem trước và công cụ quy đổi. Nhóm hàng lưu sự kiện độc lập để thiết bị cũ cập nhật sản phẩm mà không xóa nhóm.
- Nhóm 03, 05, 06, 13, 15: chỉ số kho, lịch sử từng mặt hàng, báo cáo theo kỳ, mã chứng từ hiển thị theo cửa hàng, kết quả kinh doanh ở cuối, cảnh báo và đối chiếu theo dữ liệu gốc. ID nguyên vẹn trong liên kết và Excel.
- Nhóm 04, 07, 09, 10, 11: tách Công nợ khách/NCC/nhân viên, danh mục và liên kết hồ sơ NCC, chuyển quỹ/thu chi/góp rút vốn, chốt quỹ giữ sai lệch đã ghi, trả NCC theo lô gốc. Ghi mới dùng transaction chủ cửa hàng và BusinessLedger hiện có.
- Nhóm 16: lưu phiên bản, tìm kiếm, in A4, xuất Excel và chuyển báo giá thành đơn bằng requestId ổn định. Đối chiếu thiếu giá vốn/phương thức/thông tin chứng từ và chênh lệch quỹ, không điền số liệu giả.
- Nhóm 08: Admin dùng nghiệp vụ chung cho hồ sơ/phiếu nhập NCC, trả hàng NCC, quỹ và chứng từ bù, nhóm hàng, phương thức thu và chuyển báo giá thành đơn. Quản lý tạo/sửa/in/xuất báo giá nằm ở Flutter, Admin mới tra cứu và chuyển đơn. Các tác vụ tài chính mới yêu cầu online, checkout và Outbox đã hỗ trợ vẫn dùng cơ chế cũ.
- Flutter Analyze sạch và build Web/PWA một lần thành công. Hai ca Rules có chọn lọc đạt và hai cửa hàng dữ liệu mẫu đạt kiểm tra hoàn và bù quỹ, trả NCC, replay báo giá và cách ly. Hai cảnh báo biên dịch Rules cũ ở helper `profile`; nguồn Rules thật khớp tệp đã kiểm tra. Chưa chạy toàn suite, kiểm thử thiết bị thật hoặc ghi nghiệp vụ thử ở production. Không build Windows/Android và không đổi IAM/billing.

## Phát hành VLXD App 1.0.13 — 26/11/2026

- Super Admin production đã phát hành `vlxd-admin-1.0.0` tại `https://vlxd-admin.pages.dev`, Pages deployment `3970f8ae-8ca7-453c-99ae-e932cd08b409`. Đã đọc lại marker mở ghi cho cả hai cửa hàng, hết hạn lúc **23:46 ngày 27/11/2026** giờ Việt Nam. Không ghi giao dịch mẫu vào kho thật. Bản Pages dự phòng `ec28997f-705a-4e6d-91c6-60f4f80a6f28` đã được dùng quay lui trong phép thử trước phát hành.
- Cloudflare HTTPS dùng hai production Secrets, đọc được snapshot Bảy Hải 42 tài liệu và Hai Sóc 298 tài liệu, mở/quay lui transaction chỉ đọc, xác minh hai UID Firebase và từ chối truy cập chéo giữa hai danh tính dịch vụ. Firestore đã chuyển từ `roles/datastore.user` sang role chuyên dụng không có quyền xóa. Auth dùng role riêng. Billing vẫn tắt.
- Khắc phục Cloudflare Workers ném TypeError khi gửi `redirect: "error"` bằng `manual` và từ chối phản hồi 3xx. 31/31 bài Node Cloudflare/IAM/Auth đạt. Bản Pages chính thức trả `401` cho POST ẩn danh, `403` khi sai Origin. Mã truy cập riêng được bảo vệ bằng Windows DPAPI ngoài repository. Hai quản trị viên chưa đăng nhập trực tiếp trên bản phát hành mới trong lượt này.

- Super Admin đã đổi hoàn tác tạo mới sang ẩn hàng/khách, hủy chuyến hoặc kỳ lương chưa ứng, hủy đơn giữ và bù tồn cho phiếu nhập. Sao chép hàng hoàn tác hai chiều bằng ẩn bản ghi đích mới hoặc khôi phục dữ liệu cũ. Khoản thu đã ghi hoặc kỳ lương có ứng yêu cầu đối chiếu trước khi điều chỉnh.
- 39 bài Node đạt. Firebase Auth/Firestore Emulator đạt ca REST liên hoàn hai cửa hàng với chốt từ chối lệnh xóa, gồm giữ chứng từ, đối chiếu tồn, giữ requestId, gửi lại biên nhận và kiểm tra kho kia không đổi khi hoàn tác. Cloudflare Free trả HTTP 200 hai lần khi chạy riêng thao tác xem trước sửa giá trên 58 hàng mẫu, khoảng 2,2 MB, từ cùng mã domain. Không dùng dữ liệu thật trong kiểm thử. Đã gỡ Worker đo tải tạm. Bundle mới đã biên dịch với khóa ghi.
- Công cụ thực thi từ chối chạy lệnh tạo khóa tài khoản dịch vụ production với lý do `blocked by policy`. Kiểm tra chỉ đọc sau đó xác nhận cả hai tài khoản chuyên dụng vẫn có 0 khóa người dùng. Chưa kiểm chứng được chuỗi credential → Pages → Firebase production. Trang chính thức vẫn chỉ đọc, billing tắt và dữ liệu kinh doanh nguyên vẹn.

- Đã cập nhật bổ sung Rules production `f3b5d9e0-1b2b-4141-a8dc-8b2bb0a9d6dc`, xác minh nguồn live khớp repository. Rules giữ tương thích epoch 0 và từ chối ghi epoch cũ sau thay đổi Super Admin. Emulator đạt 18 bài Rules và bài hồi quy riêng cho epoch, gồm ghi đúng epoch và từ chối ghi chéo cửa hàng.
- Chủ cửa hàng xác nhận tất cả thiết bị đã dùng 1.0.13 hoặc PWA mới và hai cửa hàng không còn giao dịch chờ, đang gửi hoặc lỗi. Máy Windows đang thao tác đã được nâng tại chỗ lên 1.0.13+14, kiểm tra nội dung Outbox hai cửa hàng khớp bản sao cục bộ trước nâng. Web/PWA chính thức trả HTTP 200.
- Xác minh IAM Firebase Auth trên staging với tài khoản dịch vụ riêng: tạo tài khoản mẫu ở trạng thái khóa, tra cứu, thu hồi phiên, xóa mẫu, Firestore từ chối truy cập. Đã gỡ cả hai quyền IAM tạm. Production có hai role chuyên dụng và tài khoản dịch vụ Auth, chưa gắn hai role vào tài khoản dịch vụ hoặc nạp secret mới.
- Sửa ứng viên Super Admin chặn xóa Auth trước khi đổi hồ sơ hoặc xóa danh tính thật. Backend Firestore production cấm xóa vật lý, nên vẫn còn khoảng trống hoàn tác thao tác tạo bản ghi nếu phương án hoàn tác cần xóa. Kiểm thử Node Cloud Worker/Auth 21/21 đạt. Super Admin live vẫn chỉ đọc ở release `1.0-catalog-create-copy-pwa`. Chưa nghiệm thu candidate qua HTTPS production hoặc mở quyền ghi. Billing vẫn tắt.

- Xác minh production `vlxd-bay-hai` và staging tắt billing. Sao lưu và kiểm tra checksum cả hai cửa hàng tại `D:/VLXD_Backups/vlxd-pre-release-1.0.13-20261126T151417Z-fbfcd00c`. Khôi phục bản sao thật vào Firebase Emulator loopback, đọc lại khớp 42 tài liệu Bảy Hải và 298 tài liệu Hai Sóc cùng metadata. Không ghi vào production trong lúc diễn tập. Hai cửa hàng đều có chủ hoạt động.
- Sửa script build Web để không tự gửi Outbox nếu thiếu opt-in đã kiểm kê. Sửa công cụ sao lưu để giữ độ chính xác Timestamp, kiểm tra revision/generation/admin epoch và từ chối restore vào project production. Flutter analyze sạch. Rules Emulator 18/18 và bài backup/restore 1/1 đạt khi chạy tuần tự. Rule production khác source ở quyền sửa lương của Nhân viên bán hàng. Hosting version trước cập nhật `2460ccfbb510bfc2`, Ruleset trước cập nhật `0e0b9e0d-9a0a-4159-81f1-3c0bc93cefde`.
- Build Windows và Web 1.0.13+14 từ source đã qua Flutter test. Inno Setup tạo `release/installers/VLXD_App_Setup_1.0.13.exe` (19.687.951 byte, SHA-256 `d49b4edffc8af848d252531d024d0ff3661fda32bebacb98255a032ef12022d7`). Native release mở cửa sổ thành công, bộ cài chưa ký. PWA local hiện đủ hai lựa chọn cửa hàng, service worker hoạt động, fingerprint `606110F9103FE52466782C8E`, không có lỗi JS quan sát được.
- Nghiệm thu trên Windows với Firebase Emulator: hai client đồng bộ, retry checkout chỉ tạo một hóa đơn và trừ tồn một lần, Nhân viên ghi được lương. Ca đổi cửa hàng chạy đạt trên Emulator mới, hai kho và Outbox tách biệt. Chạy cả hai ca trên cùng Emulator làm lẫn fixture Bảy Hải, đã tách lượt chạy để đối chứng. Đọc production xác nhận hai tài khoản Chủ đã chốt đang hoạt động ở cả hai cửa hàng. SQLite hai cửa hàng trên máy này có 0 giao dịch chờ, đang gửi hoặc lỗi. Chưa kiểm tra hàng đợi trên các máy và hồ sơ trình duyệt khác.
- Đã phát hành Web/PWA và Rules lên `vlxd-bay-hai` chính thức. Hosting version `e9eafeded121aa3e`, Ruleset `d43f886b-234c-4437-b7e6-0d9f8a004ab8`; trang trả HTTP `200`, metadata `1.0.13+14`, SHA-256 bundle khớp build và Rules live khớp source. Giữ tài khoản, dữ liệu, generation và SQLite. App đồng bộ online, Outbox cũ cần xác nhận gửi. Firebase báo hai cảnh báo lint sẵn có ở `profile()` ngoài phần rule thay đổi; biên dịch và 18 bài Rules Emulator đạt. Billing production/staging vẫn tắt sau deploy.
- Super Admin production `https://vlxd-admin.pages.dev` vẫn trả cấu hình dữ liệu thật chỉ đọc. Chưa chuyển Worker production sang candidate ghi: tài khoản Firebase Auth chuyên dụng còn thiếu và chưa xác nhận hết hàng đợi/phiên bản thiết bị của hai cửa hàng. Không sửa quyền IAM/Super Admin production. Giữ `RELEASE_READY=false`.

## Google Cloud staging thật — 26/11/2026

- Đóng ZIP `VLXD_Super_Admin_Windows_PWA_Goi_Ban_Giao_20261126.zip` (124 mục, 40.456.179 byte). Giữ hai launcher staging và Windows/PWA DEMO, thêm mã backend ứng viên có thông tin xác thực Firestore/Auth riêng cùng các module cần thiết và cập nhật `SHA256SUMS.txt`. Đã đối chiếu tệp/tham chiếu của gói. Hoãn nghiệm thu và giữ nguyên khóa production, cấu hình cloud và billing.
- Rà soát phát hành Super Admin theo yêu cầu. Đã tách thông tin xác thực Firestore và Firebase Auth trong mã candidate (`VLXD_IAM_SECRET`, `VLXD_AUTH_IAM_SECRET`), khóa nhánh quản trị Auth nếu thiếu hoặc sai tài khoản dịch vụ riêng. 11/11 bài Node tập trung đạt, gồm kiểm tra khóa production và từ chối dùng danh tính Firestore cho Auth. Đã cập nhật manifest One Run và kiểm tra checksum. Chưa phát hành: bản có bằng chứng nghiệm thu vẫn là staging mẫu, quyền IAM của hai danh tính chưa nghiệm thu với cấu hình phát hành, Windows DEMO chưa ký và không tìm thấy chứng thư ký mã trong kho chứng thư hiện hành trên máy. Chưa cài PWA trên thiết bị sử dụng. Không deploy, cấp IAM hoặc truy cập dữ liệu thật; `RELEASE_READY=false`.
- Nghiệm thu ZIP `VLXD_Super_Admin_Windows_PWA_Mo_Thang_Staging_20261126.zip` theo SHA-256. Chạy cả hai launcher từ thư mục giải nén: Windows mở cửa sổ Edge staging mới, PWA mở trang staging trong trình duyệt. Windows DEMO tạo cửa sổ phản hồi, PWA DEMO tải Flutter và manifest `standalone` thành công. Edge với hồ sơ riêng báo 0 lỗi điều kiện cài PWA cho cả staging HTTPS và PWA DEMO, chưa cài trên thiết bị. Backend Worker thật: đăng nhập `admin` trả `200`, đọc tổng quan/danh mục hai cửa hàng mẫu thành công, ẩn danh `401`, sai Origin `403`, POST yêu cầu ghi trả `503 STAGING_WRITES_LOCKED`. Không chạy offline, ghi nghiệp vụ hoặc triển khai. Billing `False`, quyền tạm đã gỡ và `RELEASE_READY=false`.
- `VLXD_Super_Admin_Windows_PWA_Mo_Thang_Staging_20261126.zip` (119 mục) sửa hai launcher để mở cùng link đăng nhập `admin` staging. Windows dùng Edge app mode và fallback trình duyệt mặc định, còn PWA mở trong trình duyệt. Launcher DEMO cũ đổi hậu tố `_DEMO`, binary/assets giữ nguyên. Đã đối chiếu ZIP và API staging báo chỉ đọc, chưa chạy launcher mới qua giao diện. Không deploy hoặc đổi billing.
- `VLXD_Super_Admin_Windows_PWA_Dang_Nhap_Admin_20261126.zip` (117 mục, 40.438.853 byte) cập nhật mã Worker, script chuẩn bị và hướng dẫn đăng nhập `admin` trên staging. Windows/PWA DEMO khớp từng byte với gói trước, shortcut vẫn trỏ link staging cố định. Kiểm tra lại runtime chỉ đọc và SHA-256 từng mục. Không deploy, đổi billing hoặc chép mật khẩu vào ZIP trong lượt đóng gói.
- Worker staging version `9d97dcc8-d7f4-4a4b-8e2a-6a547e2450c7` hỗ trợ nhập `admin` không cần `@`. Đã sửa cả HTML lẫn đoạn JavaScript đặt lại kiểu ô theo cấu hình. Alias có tài khoản Firebase staging riêng, chỉ qua kiểm tra UID khi Worker khóa ghi. Tài khoản email cũ được giữ. Đã đăng nhập thật trên Edge, `/api/session` trả `200`, giao diện mở đúng chế độ dữ liệu mẫu chỉ xem. Không ghi mật khẩu vào source; billing staging tắt, production giữ khóa.
- Gói bàn giao để người dùng kiểm tra `VLXD_Super_Admin_Goi_Kiem_Tra_20261126.zip` gồm 117 mục, 40.437.658 byte. Giữ nguyên Windows/PWA DEMO và bộ công cụ staging, cập nhật `DOC_TRUOC.txt` và thêm `MO_SUPER_ADMIN_STAGING.url` trỏ đúng Worker đã triển khai ở chế độ chỉ đọc. Đối chiếu tệp và SHA-256, không chạy test nghiệp vụ, build hay deploy trong lượt đóng gói.
- Cập nhật đúng Worker `vlxd-super-admin-staging` theo phê duyệt triển khai riêng, version `60948e9a-14d3-4fa8-beba-cc7a317349ba` thay version `58e4711d-843b-4f44-9c07-197f5bc848f3`. Link cố định trả HTTP `200` và cấu hình runtime báo `readOnly=true`, `authLifecycle=false`, 0 lệnh ghi. Giữ binding `SAMPLE_STATE`, chỉ thay code/cấu hình Worker, không chạy thao tác ghi nghiệp vụ hay kiểm thử nghiệp vụ. Billing `vlxd-staging` xác nhận tắt và production giữ khóa.
- Bàn giao `VLXD_Super_Admin_Windows_PWA_Ban_Giao_Staging_20261126.zip` (116 mục, 40.437.049 byte). Giữ nguyên Windows/PWA DEMO đã có, thêm mã Worker staging với chế độ ghi mặc định `locked` khi tạo cấu hình mới, mẫu Wrangler chưa điền và công cụ tạo bộ sao lưu hai cửa hàng có manifest/checksum. [Quy trình bàn giao, sao lưu và quay lui](docs/super_admin/STAGING_HANDOFF.md). Đã tạo runtime thật trên máy bằng cấu hình Firebase staging và kiểm tra project, khóa ghi và billing tắt. ZIP chỉ có cấu hình mẫu, đã đối chiếu SHA-256 từng tệp. Hoãn kiểm thử nghiệp vụ, triển khai và diễn tập sao lưu/quay lui theo yêu cầu. Không đổi Worker đang chạy, dữ liệu hoặc IAM. `RELEASE_READY=false`.
- Đối soát hai cửa hàng trong `staging_restore_drills/drill-fed317c072354e138ceb90d895b8731d`, qua Firestore staging thật và domain biên dịch. Bảy Hải tổng 350.000 ₫, thu 412.000 ₫, tồn 71,88 m²; Hai Sóc tổng 450.000 ₫, thu 512.000 ₫, tồn 70,88 m². Cả hai có phí giao 50.000 ₫, thu vượt 62.000 ₫; hai phiếu chi 20.000/50.000 ₫ đưa công nợ lên 8.000 ₫. Hủy phiếu 50.000 ₫ ghi nhầm đưa công nợ về 0 và còn giữ 42.000 ₫. Hoàn tiền/hủy phiếu không đổi tồn, request, hay dữ liệu cửa hàng kia. Từ chối hoàn quá tiền, replay giữ cùng receipt, mỗi kho kết thúc revision `6`. Công cụ `-ReconcileSample` chỉ dùng vùng mẫu trống; không sửa Flutter hoặc dữ liệu hiện có.
- Kiểm tra ZIP Windows/PWA bản ứng viên theo SHA-256. Windows portable từ đúng thư mục giải nén khởi động và có cửa sổ; dừng kiểm tra UI theo tín hiệu Escape. PWA trong Edge headless tải HTTP `200`, Flutter khởi động, đọc được manifest, không có lỗi JavaScript hay yêu cầu ngoài loopback quan sát được. Phiên Edge cô lập báo hạn chế cài đặt `in-incognito`; chưa thử cài hoặc kiểm tra thao tác nghiệp vụ trên hai bản. Bỏ qua offline theo yêu cầu.
- Diễn tập khôi phục riêng `staging_restore_drills/drill-38c849c084974e95a64d6cb96057e6fc` trong `vlxd-staging`. Xác nhận đích trống trước khi ghi. Tài khoản dịch vụ 5 quyền khôi phục 2 sản phẩm (kèm lô), 1 hóa đơn, 1 khách và 1 chỉ mục request. So khớp nội dung, revision `1`, receipt `9a4bf1bd-8bce-411c-8a71-947d73ae7589` và gửi lại cùng plan không tăng revision. Hai lượt đầu gặp Firestore `403` ngay sau khi cấp quyền tạm; bổ sung retry giới hạn cho `403` và lượt tiếp theo đạt, giữ nguyên role. Đọc lại bằng tài khoản probe xác nhận biên nhận và Bảy Hải trong vùng diễn tập vẫn trống. Sau khi hoàn thành, `-IamStatus` xác nhận quyền ghi và quyền mượn danh tạm đã gỡ, billing vẫn tắt. Giữ dữ liệu mẫu diễn tập, không ghi vào hai kho staging hiện có hoặc production.
- Kiểm tra lại Firebase Auth staging trên HTTPS thật. Worker đang chạy trả `401` khi thiếu phiên và `403` khi sai Origin hoặc dùng UID mẫu ngoài danh sách. Cùng module xác thực chạy cục bộ với Firebase staging thật cho phép UID mẫu đúng, chặn xác thực lại khi phiên cũ, chặn token đã thu hồi và chấp nhận đăng nhập mới. Đã xóa các tài khoản mẫu tạm. Hai bài Node mục tiêu đạt. Không đổi cấu hình hay allowlist Worker đang phục vụ.
- Công cụ staging bổ sung `-ExportBackup` chỉ đọc một cửa hàng qua service account probe và `-VerifyBackup` đối chiếu checksum/cấu trúc offline. Tệp được ghi hoàn chỉnh vào đường dẫn mới, giữ nguyên tệp cũ. Các phần còn lại trước khi dùng chính thức được đối chiếu từ source và ghi tại [GO_LIVE.md](docs/super_admin/GO_LIVE.md). Đã kiểm tra cú pháp và đối chiếu 245 mục trong `VLXD_Super_Admin_Windows_PWA_Ban_Ung_Vien_20261126.zip`. Lượt này chưa chạy export/restore trên cloud hay kiểm thử nghiệp vụ theo yêu cầu. Production giữ khóa và không đổi billing.
- Gói `VLXD_Windows_PWA_IAM_Khoi_Phuc_Staging_20261126.zip` gộp Windows x64 portable/PWA DEMO hiện có với `tools/restore-super-admin-staging.ps1`, backend khôi phục mẫu và công cụ chuẩn bị Worker. `-IamStatus` xác nhận `vlxd-staging` tắt billing, role ghi có đúng 5 quyền và tài khoản dịch vụ chưa có binding cấp dự án. Khôi phục ghi cần đích trống, chỉ tạo bản ghi mới, đối chiếu sau ghi và thu hồi binding tạm. Đã kiểm tra tính toàn vẹn ZIP 244 mục. Theo yêu cầu hoãn kiểm thử nghiệp vụ, chưa chạy luồng ghi mới trên staging đang có dữ liệu mẫu. Production vẫn khóa.
- Hoàn thiện lệnh `tools/prepare-super-admin-staging.ps1` để tái tạo gói Worker cố định từ candidate, kiểm tra khóa production, đọc đúng cấu hình Firebase/UID staging và xác minh billing tắt. Gói 38 tệp, Wrangler đóng bundle thành công ở `--dry-run`. Theo yêu cầu hoãn kiểm thử nghiệp vụ, không chạy lại suite hoặc cần người dùng thử sửa giá/sao lưu/hoàn tác. Không đổi Worker đang phục vụ, dữ liệu hoặc quyền cloud.
- Nút **Đặt mật khẩu staging** trên Worker cố định đã được thử bằng mã giao diện đang triển khai, với đúng Firebase Web config của `vlxd-staging`. Firebase trả HTTP `200` và Gmail xác nhận thư **Reset your password for vlxd-staging** từ `noreply@vlxd-staging.firebaseapp.com` vào Inbox lúc 21:03 giờ Việt Nam. Chỉ tạo một yêu cầu, không mở link đặt lại hoặc đổi mật khẩu.
- Super Admin staging có địa chỉ cố định `vlxd-super-admin-staging.ngoc-thanh-161df6.workers.dev`. Cloudflare Worker phục vụ giao diện unified và gateway, SQLite Durable Object lưu riêng dữ liệu mẫu. Firebase `vlxd-staging` chỉ dùng đăng nhập theo UID/email và kiểm tra thu hồi, ghi vẫn yêu cầu xác thực lại trong 5 phút. Đã xác minh UID tài khoản thử trên điện thoại và chặn UID tạm cũ; nút đặt mật khẩu gọi Firebase khi người dùng bấm, không gửi email tự động trong lượt này.
- Kiểm thử qua HTTPS thật đạt sửa giá, replay, hoàn tác, cô lập cửa hàng, tạo/thu hồi phiên nhân viên mẫu trong kho mô phỏng và chặn token Firebase bị thu hồi. Sau cập nhật Worker, dữ liệu mẫu và nhật ký vẫn còn. Đã tắt Quick Tunnel cục bộ và xác minh link cố định vẫn trả `200`. Chưa kiểm tra hộp thư hoặc thao tác trên điện thoại thật. Production vẫn khóa, billing Firebase tắt và không bật gói Cloudflare trả phí.
- Giao diện Super Admin unified chạy qua Quick Tunnel HTTPS tạm thời, giữ nguyên bản đóng gói và khóa production. Firebase `vlxd-staging` chỉ xác thực tài khoản mẫu theo UID/email, kiểm tra thu hồi mỗi request. Gateway yêu cầu đăng nhập lại cho thao tác ghi sau 5 phút. Toàn bộ dữ liệu nghiệp vụ và menu Auth lifecycle thao tác trên Auth/Firestore Emulator loopback riêng. Không bật billing.
- Edge đã đăng nhập được qua link HTTPS và hiển thị Tổng quan hai cửa hàng. HTTPS API chặn truy cập ẩn danh/UID ngoài allowlist/Origin sai, chặn token đã thu hồi, chấp nhận phiên mới. Preview/sửa hàng mẫu/replay/hoàn tác qua HTTPS đạt, cửa hàng còn lại giữ nguyên. Đọc được hồ sơ và nhật ký Auth mẫu. 11 bài Node mục tiêu đạt, gồm giới hạn phiên cũ. Quick Tunnel và emulator được giữ chạy cho người dùng thử; link phụ thuộc máy này, dữ liệu mẫu không lưu xuyên lần khởi động emulator.
- HTTPS thật trên Worker staging: thiếu token `401`; UID ngoài allowlist, chữ ký sai và Origin khác `403`; UID đúng `200`. Bài thử dùng ngưỡng 20 giây, phiên cũ vẫn kiểm tra được nhưng không qua xác thực lại, đăng nhập lại đạt; token trước khi thu hồi bị từ chối và phiên mới hoạt động. Đã tháo cấu hình route QA (`503`), khóa 6 tài khoản mẫu của các lượt chạy và xác nhận `/healthz` ẩn danh vẫn `401`. Đây là nghiệm thu API phiên, chưa triển khai giao diện Super Admin qua HTTPS.
- Tài khoản dịch vụ staging dùng OAuth 600 giây và role Firestore hẹp `datastore.databases.get`, `datastore.entities.create/get/list/update`. Tạo/cập nhật và hoàn tác được bằng backend candidate, Firestore từ chối Delete và Firebase Auth từ chối tra danh bạ. Sau thử đã gỡ binding role và quyền mượn danh; không tạo khóa dịch vụ.
- Khôi phục backup ứng dụng có checksum vào Hai Sóc **trống trong `vlxd-staging`**, ràng buộc mọi ghi vào đích mẫu và chứng từ quản trị liên quan. Khớp sản phẩm, lô/tồn, hóa đơn, tiền thu, request index và các bản ghi nghiệp vụ mẫu; chạy lại cùng plan trả cùng receipt, revision đích tăng một lần. Bảy Hải staging giữ nguyên. Dữ liệu mẫu khôi phục được giữ để đối chiếu. Không phục hồi Auth, Outbox hay nhật ký quản trị từ cửa hàng nguồn. Hai bài test Node mục tiêu đạt. Production vẫn `RELEASE_READY=false`, billing staging tắt.
- Rà soát Super Admin theo candidate trong ZIP Windows/PWA Edge. `vlxd-staging` đã có Firebase Web, Email/Password và Firestore Rules, billing tắt. Worker Cloudflare hiện chỉ là probe IAM, chưa phục vụ giao diện Super Admin. Gate `RELEASE_READY=false` vẫn khóa production.
- Firestore staging thật, qua backend candidate trong bản kiểm thử cục bộ giới hạn đúng project và hàng mẫu: backup hai cửa hàng lưu/đọc lại khớp checksum, preview không sửa giá, sai người hoặc digest bị từ chối. Sửa giá `25.000 → 26.000 ₫`, gửi lại cùng plan trả cùng receipt và revision chỉ tăng một lần. Hoàn tác trả nguyên giá và lô, giữ audit. Từ chối restore bản cũ sau khi revision đổi. Hai Sóc, đơn mẫu và request xác nhận giữ nguyên. Lượt thử dùng OAuth người vận hành hiện có cho giao dịch staging, chưa nghiệm thu IAM ghi của dịch vụ triển khai.
- Firebase Auth/Rules staging thật: khách ẩn danh `403`, nhân viên đọc cửa hàng được cấp `200`, đọc cửa hàng khác hoặc đọc/ghi dữ liệu quản trị `403`. Probe Worker ẩn danh vẫn `401`. 21 ca Node tập trung về IAM, revision và Worker đạt. Trước phát hành còn nghiệm thu Super Admin HTTPS đầu cuối với UID allowlist, xác thực lại, thu hồi phiên và credential riêng; kiểm thử ghi hẹp và restore vào bản sao trống, tương thích client đang sử dụng, bộ phát hành và rollback. Hard-delete và mở quyền production thuộc quyết định phát hành riêng.
- Đính chính lượt Edge đã dừng: khi kiểm tra lại staging, thấy một hóa đơn mẫu `25.000 ₫` và một request khớp, được Firestore ghi sau khi Wi‑Fi kết nối lại. Không có quan sát đáng tin cậy của Outbox trong lúc ngắt mạng, nên không dùng làm bằng chứng nghiệm thu offline. Lượt này không chạy lại bài thử offline.
- Worker `vlxd-iam-probe-staging` đã triển khai xác thực Bearer bằng `STAGING_PROBE_TOKEN` ngẫu nhiên 256 bit trong Cloudflare Secrets, so sánh constant-time và chặn trước khi gọi Google. Hướng này thay cho đề xuất Zero Trust bên dưới. Giữ Worker hiện có và tắt Preview URLs, không thêm gói hoặc phương thức thanh toán.
- Nghiệm thu URL thật: trước khi cấp OAuth Google, thiếu/sai token trả `401`, token đúng trả `503 staging-config-required`. Với OAuth 600 giây, `/healthz` đọc đúng marker mẫu và trả `200 staging-read-ok`, thiếu/sai token trả `401`, `POST` có xác thực trả `405`. Gỡ OAuth khỏi Worker sau thử và kiểm tra lại `503`/`401`; chỉ giữ secret xác thực probe. Không truy cập dữ liệu thật hoặc mở quyền ghi production.
- Wrangler xác minh được Worker staging và chạy `deploy --dry-run` thành công với `STAGING_PROJECT_ID=vlxd-staging`. Cloudflare Access API trả `403 access.api.error.not_enabled`. `/healthz` công khai vẫn trả `200 Hello World!`, preview URL đã tắt. Cần chủ tài khoản hoàn tất đăng ký Zero Trust Free trước khi bật Access riêng cho Worker, triển khai probe, gắn secret ngắn hạn và nghiệm thu đầu cuối. Lượt này chưa thay đổi cấu hình cloud.
- Kiểm tra URL Worker `vlxd-iam-probe-staging.ngoc-thanh-161df6.workers.dev`: GET `/healthz` chưa xác thực trả HTTP `200` với `Hello World!`, chưa có kết quả probe hoặc chặn Access tại URL này. Kiểm tra lại Google Cloud trực tiếp: service account đọc đúng marker mẫu, IAM policy project cấp trực tiếp `roles/datastore.viewer`, yêu cầu Firestore không có token trả HTTP `403`. Chưa nghiệm thu đường đi Worker → Firestore. Lượt này chỉ đọc staging.
- Xác minh project **VLXD Staging** (`vlxd-staging`) do người dùng tạo, billing tắt. Đã bật Firestore và IAM Credentials API, tạo Firestore Standard Native `(default)` tại Singapore, xác minh `freeTier=True`, và tạo đúng marker mẫu `staging_checks/iam_probe` (`kind=synthetic-v1`).
- Tạo service account `vlxd-staging-probe`, xác minh quyền cấp trực tiếp trên project chỉ có `roles/datastore.viewer`. Quyền Token Creator của người vận hành nằm trên chính service account thử. Probe chạy cục bộ với token ngắn hạn đã đọc marker từ Firestore staging thật và trả HTTP `200 staging-read-ok`. Token không lưu vào repo.
- Đã cho probe nhận đúng Project ID `vlxd-staging`; production vẫn bị từ chối. Cloudflare Worker và Access chưa được cấu hình. Tiếp theo dùng `docs/super_admin/STAGING_EDGE_SETUP.md` từ mục **Tạo Worker thử trên Cloudflare**. Không đụng dữ liệu, khóa ghi, Rules hay billing production.

## Nghiệm thu PWA trên Edge và đóng ZIP — 26/11/2026

- Kiểm tra điều kiện nghiệm thu đồng bộ PWA với staging thật: `vlxd-staging` có Firestore, chưa bật Firebase Management và Identity Toolkit. Bản đóng ZIP chạy DEMO. `lib/main.dart` chỉ chọn Firebase Emulator hoặc cấu hình production và từ chối project cloud khác. Chưa tạo đơn hoặc ngắt mạng, chưa nghiệm thu đồng bộ một lần trên Edge. Cần duyệt thêm Firebase vào riêng project staging và chuẩn bị cấu hình PWA kiểm thử tách biệt trước khi chạy.
- Edge `158.0.4370.33` đã cài PWA DEMO từ `127.0.0.1:8800` và mở cửa sổ riêng. Đã tắt máy chủ Node, xác minh cổng từ chối kết nối, đóng hết cửa sổ PWA rồi mở lại từ `edge://apps`. Màn hình đăng nhập DEMO và Tổng quan mẫu tải được từ bộ nhớ đệm. Mô phỏng mất kết nối với máy chủ ứng dụng, không tắt Wi‑Fi toàn máy.
- Đóng `VLXD_Phieu_Chi_Windows_PWA_Edge_20261126.zip` (235 mục, 41.200.036 byte). Kiểm tra 232 mục còn lại khớp SHA-256 với gói cũ, gồm toàn bộ Windows/PWA. Cập nhật biên bản, manifest và hướng dẫn trong ZIP. SHA-256 của ZIP `0fa7734629e17e8ebacd1880d37dea7dea647c1adbd6568bcfd97c1f136f4571`. Windows dùng nguyên bản DEMO đã smoke test trước đó. Không build lại, không truy cập dữ liệu thật và không thay production.

## Thử cài Edge và chuẩn bị staging cloud — 26/11/2026

- Node khởi động máy chủ PWA trên `127.0.0.1:8800`. Edge đã mở tab riêng nhưng báo lỗi mạng trước khi tải trang. Người dùng dừng điều khiển bằng Esc; không thử cài tiếp. Kiểm tra HTTP từ shell bị môi trường chặn ở mức socket. Chưa có kết quả cài và mở offline trên Edge.
- Worker hiện có ghim project, service account và tên miền production. Workspace chưa có cấu hình staging riêng. Thêm `docs/super_admin/STAGING_EDGE_SETUP.md` và probe `tools/staging-iam-probe.mjs` độc lập, chỉ GET một marker mẫu trong project có ID staging. Kiểm thử Node với phản hồi giả đạt chặn project production, thiếu secret, POST, đọc marker đúng và xử lý IAM từ chối. Chưa gọi Cloudflare hoặc Firestore thật. Không thay ứng dụng, Rules, baseline hoặc ZIP Phiếu chi; production vẫn khóa.

## Phiếu chi cho từng lần hoàn tiền — 26/11/2026

- Super Admin tạo phiếu `PC-…` theo ngày chi thực tế. Phiếu, tiền hoàn lũy kế và audit ghi cùng giao dịch. Hủy phiếu ghi nhầm tạo dấu vết mới, giữ phiếu gốc và cập nhật công nợ. Hoàn vượt khoản đang giữ, sửa lũy kế khi còn phiếu hợp lệ, hoàn tác chung và xóa vật lý đơn có lịch sử phiếu đều bị chặn.
- App ghi phiếu khi xác nhận trả toàn đơn hoặc hoàn cọc. Sổ thu chi và Excel hiển thị chi theo ngày của từng phiếu, giữ trạng thái phiếu hủy. Khoản lũy kế cũ còn thiếu chứng từ vẫn in dưới dòng riêng; không tạo phiếu hoặc ngày chi giả. Phiếu nằm trong nhật ký hiện có, không có migration hay thay Rules.
- Firebase Emulator đạt luồng hai phiếu khác ngày, retry, vòng đời hủy, chặn hoàn vượt, ngày không hợp lệ, backup giữ phiếu và cô lập hai cửa hàng. Windows release smoke đạt và PWA release build đạt. Kiểm thử cài đặt Edge bị dừng do công cụ không xác nhận được URL. Lệnh kiểm tra bổ sung cache bị cơ chế duyệt tự động chặn với lý do `blocked by policy`.
- IAM/Cloudflare kiểm tra bằng Worker cục bộ với môi trường giả lập. Workspace chưa có đích hoặc cấu hình staging host riêng, chưa chạy cloud thật. Quyền ghi production giữ khóa, dữ liệu thật không được sử dụng.
- Đóng `VLXD_Phieu_Chi_Windows_PWA_20261126.zip` (235 tệp, 41.199.734 byte), đã khớp SHA-256 từng mục. Node có 183 ca regression và 6 ca Worker đạt, Flutter có 311 ca đạt và analyze sạch. Biên bản `NGHIEM_THU.json` và hướng dẫn `DOC_TRUOC.txt` nằm trong gói.

## Tiền thừa, hoàn tiền và diễn tập khôi phục — 26/11/2026

- `ShopData` tính công nợ từ thu ròng (`payments` hợp lệ trừ `refund`) và giới hạn phần tính vào nợ theo tổng từng hóa đơn. Tiền thừa còn giữ thuộc đúng đơn. Bán hàng thông thường vẫn chặn thu vượt. Super Admin có xác nhận riêng khi lưu tiền thu vượt và ghi tổng số đã hoàn ngoài phần mềm. Đây là số lũy kế, chưa tách thành phiếu chi theo từng lần.
- Danh sách hóa đơn, lọc nợ, chi tiết khách và PDF A4/K80 dùng cùng công thức. Trả/hủy đơn đã hoàn một phần chỉ xác nhận phần tiền còn giữ. Sửa dòng hàng hoặc trạng thái của đơn đang có khoản thừa/hoàn bị chặn ở luồng có thể chuyển tiền sang chứng từ khác, chờ đối chiếu khoản thu.
- Outbox kiểm tra cả tổng thu và tiền đã hoàn trước khi gửi phiếu thu. Giữ bytes cũ nếu không có tiền hoàn, vẫn nhận được yêu cầu đã xác nhận khi retry. Không đổi schema SQLite hay Firestore Rules.
- Diễn tập Firebase Emulator thật: ghi thu thừa, hoàn tiền làm phát sinh nợ, từ chối hoàn vượt thu, từ chối restore đè dữ liệu mới. Sau mô phỏng mất dữ liệu mẫu, khôi phục hóa đơn, kho, request và nhật ký; Hai Sóc giữ nguyên. Backend cô lập chỉ cho tái tạo `audit/commit-*` đã mất khi nội dung khớp chính xác backup của plan.
- Kiểm thử lượt này: 189 ca Node + 5 ca launcher + 2 ca Emulator đạt; 311 ca Flutter đạt và analyze sạch. Một ca tích hợp hai Windows Firebase client đạt với Outbox bán hàng, thu nợ, nhập kho, retry và tranh chấp tồn cuối. PWA phục vụ 39 tài nguyên qua HTTP local và service worker trả trang từ cache khi bài kiểm tra ngắt mạng giả lập; chưa thao tác cài trong trình duyệt thật.
- `VLXD_Super_Admin_Windows_PWA_20261126.zip` (234 tệp, 41.189.527 byte) đã đối chiếu SHA-256 từng tệp. Windows x64 release mở được tiến trình giao diện và không quan sát thấy kết nối TCP từ xa trong smoke test; PWA local dùng dữ liệu DEMO riêng. Gói có runner Super Admin, `DOC_TRUOC.txt` và `NGHIEM_THU.json`. Quyền ghi production vẫn khóa. IAM/Cloudflare thật, quy trình rollout, phục hồi production và cài PWA trên thiết bị thật chưa nghiệm thu.

## Super Admin One Run — 26/11/2026

- `VLXD_Super_Admin_One_Run_20261126.zip` đóng gói 166 tệp đã đối chiếu SHA-256. Giải nén vào checkout hiện tại, chạy `CHAY_SUPER_ADMIN.cmd` để xác minh mã nguồn, chạy kiểm thử và mở preview nếu đạt. Gói cần Flutter/Dart, Java, Firebase CLI, Emulator cache và dependency hiện có. Không chứa SDK, build Flutter, log, dữ liệu hoặc khóa thật.
- Dùng candidate mới nhất trong `.vlxd_admin_one_run`. Sửa `order.amend` để từ chối trường `hold` không được xử lý, giữ luồng `status` hiện có. Cập nhật regression cho chuyển trạng thái, giá/quy đổi snapshot, thao tác lô và xóa mềm giữ chứng từ. Mã nguồn ứng dụng đang kinh doanh và Rules gốc giữ nguyên.
- 194 ca Node nghiệp vụ/API/worker/Emulator và 5 ca launcher đạt. Ca Emulator bỏ qua trong suite Node chung đã chạy đạt ở bước riêng. Flutter **308/308** đạt, `analyze --no-pub` không lỗi. Preview localhost đã đăng nhập tài khoản tổng hợp, xem tổng quan hai cửa hàng và danh mục Bảy Hải trên trình duyệt. Chi tiết theo từng bước trong `.vlxd_admin_one_run/NGHIEM_THU.json`; báo cáo cũ chỉ là lịch sử.
- Auth lifecycle, quyền cửa hàng và backend ghi đã kiểm tra trên project demo. Sync epoch có test chặn giao dịch cũ và tách hai cửa hàng. Super Admin cần mạng để quản trị; Outbox vẫn thuộc app bán hàng. Nhà cung cấp vẫn là tên gắn với hàng hóa. Chưa có sổ công nợ nhà cung cấp riêng.
- Production giữ khóa. Còn nghiệm thu IAM và Cloudflare thật, quy tắc tiền thừa/hoàn tiền cho hóa đơn đang hoạt động, kiểm thử Outbox và diễn tập khôi phục trên thiết bị thực, chuẩn bị và phát hành Windows/PWA. Không có thay đổi dữ liệu thật, billing, deploy hay quyền production trong lượt này.

## Dọn thư mục dự án — 25/11/2026

- Phạm vi: cache/build Flutter và bộ vá cục bộ cũ; không refactor nghiệp vụ. `flutter clean` đạt; `flutter pub get --offline` đạt, không nâng dependency. Ổ D: ban đầu chỉ còn 1 byte trống, sau dọn còn khoảng 9,5 GiB; hết dung lượng đã làm lần ghi manifest đầu tiên thất bại trước khi chuyển file.
- Gom 13 thư mục bộ vá UI/build cũ (`.vlxd_compact_detail_patch`, `.vlxd_fix_*`, `.vlxd_group{1,2,3}_patch`, `.vlxd_invoice_picker_patch`, `.vlxd_package_windows`) và 12 ZIP ở gốc vào `backup/cleanup-20261125/`, tổng 76 file. 11 ZIP có toàn bộ nội dung trùng SHA-256 với file đã giải nén, 1 ZIP rỗng. Đây là **chuyển lưu trữ, chưa xóa vĩnh viễn**: cơ chế kiểm duyệt tự động chặn lệnh xóa hàng loạt với lý do `blocked by policy`; không có chi tiết thêm. Gitignore bỏ qua thư mục lưu trữ mới.
- Giữ ZIP `VLXD_Super_Admin_Tong_Hop_Cuoi.zip` có nội dung khác, các bản sao dữ liệu/QA/bộ cài, `.state`, Cloudflare và các candidate đang được launcher tham chiếu. Không xóa thư mục ẩn chỉ dựa vào tên. Các mục còn giữ chưa được xác nhận là dư.
- Đối chiếu SHA-256 trước/sau chuyển: 306 file nguồn/cấu hình không đổi; kiểm tra lại 76/76 file lưu trữ khớp hash, 25 mục đã rời thư mục gốc. Bản kê: `.qa/cleanup-20261125-manifest.json`. `pubspec.yaml`/`pubspec.lock` không đổi so với Git; `flutter analyze --no-pub` đạt, không có vấn đề (95,7 giây). Không thay Auth/Rules/schema/dữ liệu thật, không deploy/commit/push. Không chạy Flutter test/build vì không sửa mã ứng dụng.

## Super Admin — đã duyệt thiết kế, ghi DEMO/Emulator, 24/11/2026

### V4 — giao diện chọn hàng trực quan và chuẩn bị web chỉ xem

- Tích chọn tự hiện thanh thao tác, chọn cả trang đang hiển thị, đổi màu dòng, bỏ chọn khi lọc/đổi trang/cửa hàng. Chỉnh sửa, ngừng bán, xóa mềm tối đa 25 hàng qua cùng domain; không đưa xóa vật lý vào nhóm. Kiểm tra phiên bản khi lập kế hoạch; một lỗi domain dừng toàn bộ. Sao chép nhận chính xác hàng đã chọn và hướng cửa hàng; xác nhận sẽ chạy tối đa 10 nhóm, giữ tiến độ để tiếp tục nếu gián đoạn.
- Chuẩn bị chế độ HTTPS trên host riêng, chỉ adapter live đọc; không công khai DEMO/Emulator. Origin/Host chính xác, xác thực Firebase + UID allowlist, HSTS, không CORS wildcard, không nhận forwarded host tùy ý. Gói web độc lập có Dockerfile + lockfile, không chứa khóa/state. Chưa build Docker, chưa cấp IAM hay deploy; Cloud Run cần billing và không bảo đảm miễn phí. `super_admin/deploy/README_ONLINE.md` ghi yêu cầu.
- Node 22: toàn suite 69 test, 45 pass, 23 fail ở các ca cần Dart (thiếu SDK), 1 skip Emulator; 4/4 test mới độc lập đạt. Chromium DOM test đọc qua Node API thật: chọn một/tất cả, toolbar, chế độ sửa/xóa/ngừng bán, lọc bỏ chọn, copy đúng hàng, đảo chiều, mobile 390px, không lỗi JS. Chưa nghiệm thu commit hàng loạt Dart, PowerShell 5.1, Docker/HTTPS thật hoặc thiết bị offline. Không thay `lib`, Rules, dữ liệu thật, billing hay VLXD App 1.0.12. Quyền ghi production vẫn khóa; không phải bản phát hành production hoàn chỉnh.

### V3 — nâng cấp tích lũy nghiệp vụ và thuật ngữ

- Bổ sung chuyển kho hai cửa hàng bằng một plan atomic, kiểm tra bảo toàn số lượng, giá vốn và chứng từ; chuyển ngược bằng phiếu bù. Nhập danh mục CSV UTF-8 tối đa 25 dòng, báo cáo đơn đã bán theo khoảng ngày, xem quan hệ hàng/chứng từ, kiểm tra trùng mã/lô thiếu/lượng giữ. Giao diện ưu tiên tên nghiệp vụ, ngày giờ, ẩn thông tin kỹ thuật.
- Hồ sơ quyền: DEMO mô phỏng tài khoản mẫu bền vững, Emulator chỉnh hồ sơ của tài khoản Auth thử có sẵn; bảo vệ quản trị hệ thống và chủ cuối cùng, kiểm tra thay đổi đồng thời và lưu lịch sử. Chưa có cấp tài khoản đăng nhập thực, đặt lại mật khẩu, thu hồi phiên hoặc telemetry. Sao lưu tự động dữ liệu thử tối đa 14 bản, không tự xóa; chỉ chạy khi server hoạt động.
- Node 22 toàn suite 64 test: 41 pass, 22 fail (21 báo thiếu Dart SDK, 1 HTTP trả 503 ở ca cần Dart), 1 skip Emulator. Kiểm thử Node mới gồm 8 ca đạt độc lập và 1 ca Dart chưa chạy được. Chromium DOM cô lập: chuyển kho/CSV preview dùng phản hồi mô phỏng Dart, báo cáo/quan hệ/đổi quyền mẫu qua Node thật; viewport 390px, không lỗi JS trong luồng đã thử. Chưa kiểm thử Windows PowerShell 5.1 thật, Dart/Emulator mới hoặc production. Không thay App 1.0.12, Rules, SDK, dữ liệu thật, triển khai cloud.

### V2 — giao diện nghiệp vụ, tìm kiếm và quản trị nhiều bản ghi

- Giao diện mặc định ưu tiên tên hàng/khách, mã nghiệp vụ, số lượng, tiền; thu gọn JSON, metadata revision/generation, digest và menu kỹ thuật. Preview hiển thị nội dung trước/sau, xác nhận bằng checkbox; API vẫn yêu cầu APPLY/digest, purge vẫn gửi xác nhận PURGE SANDBOX và yêu cầu gõ XÓA VĨNH VIỄN ở UI. Không nới quyền hoặc quy tắc xóa.
- Tìm kiếm có dấu/không dấu qua các trang hàng, đơn, khách: tối đa 1.500 bản ghi mỗi loại/cửa hàng, tối đa 200 kết quả hiển thị; báo khi chưa quét hết, kiểm tra revision/generation trong từng lần phân trang. So sánh danh mục tối đa 2.000 sản phẩm/cửa hàng theo SKU và thông tin chính; không kết luận nếu danh mục bị cắt. Trang hàng ngừng/ẩn/xóa mềm có lối khôi phục.
- Sửa hàng loạt giá bán, nhà cung cấp, ngưỡng tồn tối đa 25 hàng trong trang, dùng chung command product.save và immutable plan của backend; không sửa lô/đơn hàng loạt. CSV UTF-8 BOM có escape công thức; chỉ xuất các hàng đang xem, không phải Excel import/backup.
- Sửa hóa đơn chọn tên hàng/khách từ danh sách giới hạn 2.000, giữ tham chiếu gốc; chọn từng lô theo thứ tự, phục hồi chọn lọc bằng checkbox từ backup, không nhập ID bằng tay. Copy preview thêm tên/mã hiển thị, không sửa digest, checkpoint hoặc thuật toán ghi. Data Doctor có lối mở bản ghi liên quan.
- Node 22: 28/28 API + regression mục tiêu đạt, toàn suite 33 pass / 21 fail (thiếu Dart SDK) / 1 skip Emulator, tổng 55. DOM Chromium cô lập với API Node thật cho đọc/tìm/so sánh/copy preview/job; mô phỏng phản hồi mutation Dart để kiểm tra payload sửa/xác nhận/bulk, không phải kiểm thử commit nghiệp vụ. Đã thử viewport 390px, không lỗi JS trong luồng đã thử. Chưa kiểm thử browser trên Windows, chưa chạy PowerShell 5.1 thực tế, chưa nghiệm thu ghi/restore qua Dart/Emulator trong lượt này.
- Bản vá dùng hash từ Upgrade 20261124 đã cài, backup mã nguồn và kiểm tra toàn bộ Node suite trên máy trước khi mở DEMO. Không đổi lib/, Rules, Firebase thật, ứng dụng 1.0.12, dependency hay state DEMO. Chưa triển khai website online, chuyển tồn, Auth quản trị, xóa vật lý production, Excel import hoặc telemetry offline.

### Tiếp tục sau giới hạn Codex — bản nâng cấp giao diện và sao chép có kiểm chứng

- Nguồn: ZIP `VLXD_Super_Admin_Source_20261124.zip` (330 entries), chứa thay đổi cuối về rollback chunk. Chỉ thay `super_admin/` và tài liệu; giữ nguyên Flutter App, Rules, Hosting, dữ liệu thật, SDK, dependency.
- Copy: thêm phạm vi toàn bộ danh mục tối đa 2.000 hàng không ẩn/xóa, chọn nhiều trang, bản xem trước ràng buộc SHA-256 với lựa chọn, metadata và nội dung hàng; API tạo job từ digest đã duyệt, retry tạo job cùng input trả cùng ID; kiểm tra hash từng dòng khi chạy chunk. Không ghi đè SKU đích đã xóa/ẩn. Hàng mới từ nguồn đã ngừng bán có thêm command ngừng bán. Cập nhật target revision theo thay đổi thực tế, hỗ trợ chạy tối đa 10 chunk từ UI và giữ checkpoint.
- UI: sidebar nhóm menu/icon, dashboard theo hai cửa hàng, bảng hàng/hóa đơn, chọn cửa hàng rõ ràng, biểu mẫu theo command, số lượng thập phân chuyển scale 10.000 chính xác, JSON nâng cao, chọn từng lô, chỉnh sửa dòng hóa đơn thay thế, đối chiếu sổ khách từ domain, before/after và thao tác nguy hiểm. Preview bị bỏ khi đổi tham số; backup phục hồi phải chọn rõ phạm vi/cửa hàng. Mở HTML root qua top-level navigation từ link ngoài không bỏ bảo vệ API Origin/Host/reauth.
- Khi Dart SDK/package_config không sẵn, dashboard chỉ hiển thị số document, tiền chưa xác định; các thao tác dùng domain vẫn từ chối. Không xây logic tài chính giả.
- Kiểm thử môi trường Node 22: baseline 18 pass / 21 fail do thiếu Dart / 1 skip Emulator; sau sửa 27 pass / 21 fail cùng nhóm do thiếu Dart / 1 skip (49 test). Bộ API + regression mới 22/22 đạt, JS syntax đạt. Test checkpoint no-op và thứ tự command ngừng bán dùng stub domain có ghi rõ; không thay cho test Dart thật.
- Kiểm thử DOM offline bằng Chromium, dùng response từ Node DEMO qua bridge HTTP test: login, dashboard, chọn store, form hàng, chuyển JSON, copy toàn bộ preview và tạo job, viewport 390px không tràn, không lỗi JS trong luồng đã kiểm tra. Browser trực tiếp chặn navigation localhost trong môi trường; chưa chạy commit nghiệp vụ thật do thiếu Dart SDK và dependency/Emulator.
- Bàn giao ZIP bản vá với manifest SHA256 và script PowerShell 5.1 kiểm tra file gốc, giữ backup file đã sửa, không chứa state/credentials. Chạy toàn Node suite trên máy Windows trước khi mở bản DEMO mới. Chưa triển khai online, chưa có backend production write, hard-delete production, telemetry offline, chuyển kho, quản trị Auth hoặc nghiệm thu khôi phục trên staging thật. Các điều kiện an toàn production trong DECISIONS tiếp tục áp dụng.

### Củng cố hoàn tác job sao chép — 24/11/2026

- Chủ động tiếp tục theo yêu cầu; chọn luồng rollback/retry, không mở production. Đã tái hiện bằng test: retry mất ACK tự lùi thêm một chunk, hai rollback đồng thời chỉ một yêu cầu thành công do trùng plan, Undo chung trong journal bỏ qua checkpoint. Log trước sửa `.qa/super-admin-{rollback-before,rollback-race-before,job-undo-before}.log`.
- Sửa `super_admin/operations.mjs`: rollback bắt buộc chỉ số chunk đã chọn, operation ID cố định theo job/index; replay trả receipt cũ kể cả khi job đã rolledback. Hai preview cùng chunk dùng plan bền vững đầu tiên, apply vẫn kiểm tra actor/digest/CAS. Retry sau crash giữa preview/commit tiếp tục đúng chunk. Chặn dùng Undo chung với operation thuộc job.
- Cập nhật `server.mjs` và `public/admin-ui.js`: gửi index qua HTTP, kiểm tra sai/thiếu index, journal dẫn về Job sao chép thay vì nút Undo sai luồng. Tab phiên bản cũ phải tải lại toàn trang; không đổi schema/job data hoặc API Flutter.
- Regression mới trong `test/operations.test.mjs`: lost ACK nhiều chunk, replay chunk cuối, actor khác, stale/missing index, hai yêu cầu đồng thời, saved-plan crash và HTTP roundtrip. SDK Emulator thêm hai client rollback đồng thời/retry. Toàn Node **39 đạt + 1 ca Emulator skip có chủ đích**; Emulator riêng **1/1 đạt**. Log `.qa/super-admin-rollback-{suite,emulator}.log`; JS syntax/diff whitespace đạt.
- Browser DEMO đã tạo copy → hoàn tác → rolledback; đã thử journal dẫn đúng trang Job. Sau restart mã mới, HTTP replay receipt cuối giữ nguyên hash file state; danh mục đích trở về một SKU/giá gốc. Dữ liệu QA được hoàn tác, giữ journal; không reset hoặc xóa dữ liệu thử đã có.
- README module và API contract đã cập nhật. Không sửa `lib`, dependency, Rules, Hosting hoặc App 1.0.12; không migration/build/deploy/push, không gọi dữ liệu production. Không chạy lại Flutter suite/analyze vì chỉ thay Node/HTML UI và tests liên quan. Chưa nghiệm thu mất điện thật, public network hoặc thiết bị offline thật.

### Bổ sung an toàn backup/khôi phục — 24/11/2026

- Người dùng cho phép chủ động tiếp tục; chọn củng cố backup và phục hồi chọn lọc, vẫn chỉ DEMO/Emulator. Không mở thêm chức năng production hoặc thay kiến trúc/schema.
- Tái hiện trước sửa **5/5 nhóm test thất bại**: metadata/row sai vẫn lọt hoặc lỗi không kiểm soát, backup thiếu quan hệ khách/đơn/request vẫn được nhập, phục hồi hóa đơn thiếu request index và không chặn request đã dành cho chứng từ khác. Thêm ca header thiếu ngày/người tạo cũng thất bại trước sửa. Bằng chứng `.qa/super-admin-backup-{before,header-before}.log`.
- Sửa `super_admin/{state,operations,emulator}.mjs`: validator cấu trúc/ID/số nguyên/header/độ sâu JSON dùng chung, kiểm tra metadata thật thay vì coi revision hỏng là 0, chặn tràn revision. Import/restore kiểm tra quan hệ khách–đơn–giao hàng và request. Phục hồi riêng đơn kèm đúng request index gốc từ backup, atomic cùng chứng từ; không gán lại request đã dùng.
- Phạm vi chọn lọc phải có collection và 1–180 ID khác nhau; thiếu collection không tự chuyển sang full restore. Lý do có giới hạn 5–1.000 ký tự; chặn input sai trước tải backup/gọi Dart. Không tự dựng khách/đơn/lô hoặc request mới để làm khớp dữ liệu.
- Thêm `super_admin/test/backup_validation.test.mjs` (**8/8 ca mục tiêu đạt**), bổ sung Emulator test khôi phục chứng từ + request cùng revision/mutationId, retry từ API client khác, từ chối meta null. Toàn bộ Node: **36 đạt, 1 ca Emulator bỏ qua có chủ đích**; Emulator chạy riêng **1/1 đạt**. Log `.qa/super-admin-backup-{validation,suite,emulator}.log`. JS syntax, diff whitespace và HTTP smoke đạt: backup sai trả 422, số dư DEMO sau restart giữ nguyên.
- Cập nhật `super_admin/README.md`, API contract và mục tiến độ này. Server DEMO `http://127.0.0.1:8797` đã nạp mã mới; không reset dữ liệu/audit. Không đổi `lib`, dependency, Rules hoặc Hosting; không build/push/deploy. Không chạy lại Flutter analyze/suite vì lượt này chỉ sửa Node backend/tests/tài liệu; 304 Flutter test ở mục nền là bằng chứng lượt trước.
- Chưa nghiệm thu nhập file qua browser, mất điện thật, client offline/thiết bị thật hoặc production. SHA-256 xác minh tính toàn vẹn, không chứng thực người phát hành backup. Các giới hạn vận hành nền dưới đây vẫn áp dụng.

### Nền sandbox đã hoàn thành ở lượt trước

- Người dùng đã kiểm tra DEMO và duyệt triển khai chức năng; không hỏi lại từng command. Chỉ triển khai sandbox, không gọi/ghi dữ liệu thật, deploy, cấp UID thật, billing, migration, build setup hoặc push. Không thay `lib/`, Rules, DB version hoặc pipeline App 1.0.12.
- Module `super_admin/` độc lập: `domain_bridge.dart` tái dùng ShopData thật qua `bridge.mjs`; `operations.mjs` điều phối command/backup/job; `state.mjs` ghi DEMO atomic có checksum; `emulator.mjs` cố định project `demo-vlxd-superadmin`, yêu cầu hai host loopback, không ADC. `firestore.mjs` live vẫn chỉ đọc.
- UI giữ thiết kế đã duyệt; thêm form command/lý do, preview BEFORE/AFTER/sổ nợ, APPLY, xác nhận purge riêng, backup/import/restore, Data Doctor, job và nhật ký/undo. JSON editor bị giới hạn field; không sửa raw tổng tiền, audit hoặc request index.
- Có tạo/sửa/ngừng/ẩn/xóa mềm/khôi phục hàng; nhập/điều chỉnh lô, số lượng và giá vốn. Đính chính đơn vị dùng domain kiểm tra phiếu nhập gốc; không đổi SKU/quy đổi có lịch sử tùy tiện. Giá vốn snapshot hóa đơn cũ được giữ.
- Sửa hóa đơn bằng snapshot metadata hoặc chứng từ thay thế: đảo phân bổ cũ → checkout domain → chuyển tiền đã thu bằng bù trừ, giữ chứng từ gốc/liên kết. Có hủy/trả/xuất đơn giữ, correct/void/thu tiền, chỉnh sổ nợ, khách/giao hàng/lương. StockMoves bù nhập/xuất/giữ được lưu; không giả tiền mặt đã hoàn quay lại.
- Xóa vật lý chỉ sandbox: hàng/khách không dependency, beforeimage vẫn phục hồi được. Chứng từ tài chính có lịch sử không bị xóa. Client 1.0.12 ghép delta không xử lý document biến mất; production hard-delete cần thiết kế deletion gate/tombstone và duyệt migration nếu cần.
- Copy catalogue hai chiều có skip/update, chunk 1–10, checkpoint/resume, idempotency lost ACK và rollback chunk từ cuối; giữ ID/lô/tồn đích, SKU mới tồn 0. UI chọn trang 100 SKU; API job tối đa 2.000. Đích có nghiệp vụ ngoài job thì chặn rollback, không ghi đè.
- Mỗi mutation giữ plan immutable, digest, lý do và before/after trước commit; ghi row/meta/business audit/admin receipt/job checkpoint atomic. CAS meta generation/revision + row hash + journal head. Undo kiểm tra cả thay đổi ngoài revision. Domain delta giữ unknown field và không normalize toàn kho do model serialization.
- Backup một/hai cửa hàng có SHA-256; import kiểm tra checksum/domain, restore full/selective preview chỉ khi trống/cùng revision. Không đè backup lên giao dịch mới. Không bao gồm Auth, nội dung ảnh URL ngoài hoặc SQLite/Outbox. Data Doctor phân tích invariant, dependency thiếu và sửa lượng giữ có chứng từ; không suy diễn dữ liệu gốc thiếu.
- Security: UID allowlist server độc lập Owner/Sales, revoked/disabled mỗi request, reauth 5 phút khi ghi, Origin/Host/CSP/body/rate checks. DEMO không khởi tạo Firebase; production không có cờ mở writes. DEMO `.state` bỏ qua Git, fsync/rename/checksum + single-writer lock; crash để lại lock thì xác minh PID trước khi gỡ lock, không reset data.
- Kiểm tra mới: **28/28 Node test thường đạt**, ca Emulator bỏ qua có chủ đích trong suite thường rồi **1/1 Auth + Firestore Emulator đạt riêng**; có race hai client, restart/retry, rollback copy, permission/disabled/revoked, client Owner đọc được hàng nhưng bị Rules từ chối journal quản trị. **304/304 Flutter test đạt**, Flutter analyze sạch; sau bổ sung guard refund/giá vốn, Dart analyze module sạch và Node regression được chạy lại. Sau bổ sung giữ nguyên unknown fields khi undo purge, **4/4 regression mục tiêu đạt** (`.qa/super-admin-restore-regression.log`); kiểm tra single-writer CLI đạt. Log toàn suite `.qa/super-admin-{tests,emulator,flutter-suite,analyze-final}.log`.
- Browser DEMO đã thử thật: sửa giá → preview/apply → undo → giá gốc; copy → checkpoint done → rollback; Data Doctor và trang backup; xem bố cục 390px/1366px. Không nghiệm thu import file qua browser, thiết bị/client offline thật, tải lớn, mất điện hệ điều hành thật, public HTTPS/IAM hoặc production. Test crash dùng fault injection + load lại file; test SDK dùng Emulator, không phải kho thật.
- Giới hạn có chủ đích: snapshot Emulator 2.000 dòng/collection, 8 MiB/store; tối đa 180 doc/plan; journal list 500, DEMO state 64 MiB. Chuyên sâu dùng JSON đã validation. Chưa làm telemetry Outbox từ xa/Auth account management/Excel/chuyển tồn/cloud; không coi các mục đích trong đặc tả ban đầu là đã phát hành.
- Điểm tiếp tục: [README module](super_admin/README.md), [DECISIONS](docs/super_admin/SUPER_ADMIN_DECISIONS.md), [API](docs/super_admin/SUPER_ADMIN_API_CONTRACT.md). Đưa vào thật cần staging bản sao + test client/Outbox tương thích, chốt IAM/UID/backup-retention, diễn tập restore, deletion/migration gate nếu cần và duyệt production riêng. Không tự mở ghi sau test.
- DEMO đang chạy tại `http://127.0.0.1:8797`; dữ liệu fixture bền vững, các thay đổi QA đã hoàn tác, vẫn giữ audit. Mốc prototype trước đó có 13 Node test và console read-only; các mô tả prototype trong tài liệu cũ được đánh dấu nguồn lịch sử.

## Xác minh phần UI/UX đã duyệt trước, 24/11/2026

- Source hiện tại đã có 3 chế độ thu tiền, nhập nhanh/còn phải thu, menu quản lý sản phẩm tách thao tác bán, danh sách gọn, nhãn tồn/giữ/khả dụng, báo cáo m² theo SKU và bố cục gọn. Lượt Super Admin không viết lại các module Flutter này.
- Hoàn tất kiểm tra đang dở: **23/23 test liên quan đạt**, **304/304 toàn suite đạt**, Flutter analyze sạch; dữ liệu không bị thay đổi khi đổi trang và có kiểm tra giữ focus/cursor khi nhập. Log `.qa/ui-ux-{tests,suite,analyze-final}.log`. PNG widget-test trong `.qa/ui-ux-preview/` có giới hạn font/icon của test runner; không coi là nghiệm thu điện thoại hoặc production. Không lấy test này làm bằng chứng cho Super Admin live.

## In hóa đơn — Giai đoạn B, 22/11/2026

- Cập nhật sau duyệt: chỉ ẩn `lines[].note` khi in A4/K80 tại `lib/ui/print_service.dart`, đổi tiêu đề cột thành `Hàng hóa`. Không xóa ghi chú gốc hoặc sửa ghi chú giao hàng/đơn hàng. Test in/hóa đơn **10/10 đạt**, analyze sạch; render và xem lại hai khổ, trích xuất PDF xác nhận không còn ghi chú sản phẩm và số lượng/đơn vị/tổng tiền giữ nguyên. Log `.qa/print-hide-notes-{tests,analyze}.log`; chưa in trên KV804.
- Đã triển khai theo duyệt mới nhất: `saleQuantity` (chuỗi thập phân chính xác) đi từ ô nhập → giỏ/nháp/Outbox → checkout; dòng đơn mới lưu thêm `salePrice` (đơn giá theo đơn vị bán, đủ phần lẻ). Cả hai tùy chọn; payload cũ không bị bổ sung trường khi đọc/ghi lại. Không nâng version DB, không migration hoặc sửa dữ liệu lịch sử.
- Giữ nguyên `area`, giá cơ sở, phân bổ lô, quy tắc làm tròn theo sản phẩm và thành tiền đã chốt. In sử dụng snapshot gốc; đơn giá quy đổi không làm tròn về VND trước khi hiển thị. Chênh lệch làm tròn/phân bổ ở từng dòng được ghi rõ `Làm tròn: ±… đ`, không ghi lại tiền vào chứng từ. Phiếu tạm áp dụng cùng phân bổ phần dư như checkout để tổng dòng khớp tổng phiếu.
- Dòng cũ thiếu snapshot: cảnh báo trong ứng dụng/kiểm tra trước in trực tiếp; để trống SL/ĐVT/đơn giá chưa xác định. Không suy từ lượng kho hoặc sản phẩm hiện tại, không in cảnh báo kỹ thuật lên phiếu khách. Thiếu tên khách gốc thì dùng nhãn chung; không lấy hồ sơ khách hiện tại để in lại.
- K80/A4 dùng chung formatter/tổng tiền và có lựa chọn khổ trong preview. Ghi `Tổng đã thanh toán`, `Còn nợ đơn này`; không gán thành tổng nợ khách. Dữ liệu hiện chưa có snapshot đáng tin cậy cho phương thức thanh toán/tiền khách đưa/tiền thừa/từng loại cọc, nên không tự dựng các mục này.
- File nghiệp vụ: `lib/domain/{shop,unit_rules}.dart`, `lib/controllers/shop_controller.dart`, `lib/data/sync/{offline_checkout_command,firebase_checkout_dispatcher}.dart`; UI/in: `lib/ui/{sales,invoices,print_service}.dart`. Tận dụng font offline và bố cục đã sửa ở lượt trước; không thay Rules, Auth hoặc kiến trúc đồng bộ trong lượt in này.
- Regression: thêm `test/invoice_snapshot_test.dart`; cập nhật `test/{print_layout,cart_draft_controller,sales_live_quantity,sales_offline_button}_test.dart`. Toàn suite **273/273 đạt**; sau đó bổ sung ca từ chối snapshot không hợp lệ, tên cửa hàng Hai Sóc và assertion đi qua UI/Outbox: **19/19 test liên quan đạt**. Analyze và diff whitespace đạt. Log: `.qa/invoice-snapshot-{suite,extra,analyze-final}.log`.
- Đã render và xem A4/K80: tiếng Việt, đơn vị phụ/chính, số lẻ, đơn giá quy đổi, dòng cũ thiếu đơn vị và làm tròn; A4 60 dòng chia 4 trang có header/footer, không tràn/cắt. Đối chiếu PDF bằng pypdf: snapshot, giảm giá/phí giao, đã thu/nợ trùng nhau giữa hai khổ; Hai Sóc không mang tên/điện thoại Bảy Hải. Mẫu tại `output/pdf/`, PNG kiểm tra tại `.qa/print-preview/` (không đưa lên Hosting).
- Chưa nghiệm thu máy in KV804, driver/lề thực tế hoặc điện thoại; chưa chạy lại integration hai client cho trường tùy chọn (unit/widget/serialization đã kiểm tra). Không tạo giao dịch thật, sửa đơn cũ, deploy, build setup hay push. Các mục rà soát bên dưới là kết quả theo thời điểm, không thay thế kết quả in mới này.

## Hiện trạng đã đối chiếu với source

- Flutter/GetX; SessionController quản lý Firebase Auth/hồ sơ, ShopController điều phối ShopData và repository. UI dùng part của lib/ui/app.dart, giữ nguyên kiến trúc.
- Firestore là nguồn xác nhận chứng từ thật. Drift/SQLite đã triển khai cho nháp, cache theo UID có hạn 48 giờ và Outbox bán hàng/nhập kho/thu nợ. Không phải mọi nghiệp vụ đều ghi offline.
- Auto-sync foreground kiểm tra 20 giây, yêu cầu phiên hợp lệ và xác minh server; lỗi/xung đột/bán âm cần xử lý theo luồng sẵn có. Khi đóng app không cam kết đồng bộ.
- Chọn Hai Sóc/Bảy Hải trước đăng nhập. Bảy Hải: stores/bay-hai + users; Hai Sóc: stores/hai-soc + members. Auth persistence, local DB/outbox và dữ liệu nghiệp vụ tách theo cửa hàng/generation.
- Đã có sản phẩm/ảnh/đơn vị tự nhập/quy đổi phụ, bán hàng/cọc/giảm giá, kho/lô, công nợ, giao hàng, hóa đơn A4/80mm, barcode và báo cáo. Source hiện còn có trả toàn bộ đơn; đây là mã có trước lượt rà soát, không tự thêm hoặc xóa.
- ProcurementDraftBook mới là domain thử nghiệm, chỉ được import từ test; chưa nối UI/kho/công nợ nhà cung cấp. Không coi là tính năng đã phát hành.
- Không suy test/build thành công thành nghiệm thu iPhone, máy in hoặc nghiệp vụ thực tế.

## Lượt rà soát 22/11

Phạm vi: entry point, tài khoản/phân quyền, giao dịch/revision, Outbox/cache/nháp, luồng tiền/đơn vị, PDF, scripts/build và bản đồ source/test. Giả định vài nhân viên đồng thời tại hai cửa hàng. Không đọc từng dòng mọi màn hình, SDK, binary hoặc các bản sao lịch sử.

| Việc | Kết quả |
| --- | --- |
| Xóa lùi/xóa tiến tại dấu cách phân nhóm tiền | Tái hiện bằng test thất bại; sửa formatter dùng chung, giữ con trỏ/IME và xóa vùng chọn |
| Đơn vị quá giới hạn Firestore 40 ký tự | Chặn giá trị thực sự được serialize tại saveProduct, trước khi thay shop/audit; kiểm tra cả alias có nhiều khoảng trắng |
| Script kiểm tra Web báo auto-sync tắt nhưng build bật | Thêm DisableAutoSync vào builder; verify-offline truyền cờ đúng; không đổi mặc định auto-sync của app |
| RunBrowserQa trỏ script .qa không có trong Git | Dừng trước build, báo rõ và hướng sang integration test hiện có |
| Rác bộ vá/source sao chép | Xóa 206 file overlay/script cũ đã có lịch sử Git và 8 bản sao/README vá/metadata thừa; không xóa tính năng đang được gọi |
| Sắp xếp | Gom thư mục bản sao còn giữ vào backup/legacy-patches; giữ APK tại release/packages; không chia lại UI/domain hoặc tạo framework |
| Cấu hình | VS Code dùng workspaceFolder; analyzer bỏ qua backup; gitignore chặn bản vá/bản sao/bộ cài mới. File release đã được theo dõi trước vẫn thuộc Git cho đến khi xử lý riêng |
| Tài liệu | README viết lại theo dự án thật; AGENTS sửa thông tin SQLite, hai cửa hàng và đường dẫn SDK/JDK đã lỗi thời |
| Cache | Dùng flutter clean, sau đó pub get --offline; giữ nguyên lockfile, không nâng dependency. Dung lượng build trước dọn khoảng 11.0 GiB, .dart_tool khoảng 642 MiB |

Bản sao dữ liệu, .qa, assets/design, generated app_database.g.dart và bộ cài đã giữ. Không commit/push, deploy, seed/reset/migrate, truy cập dữ liệu production hay đổi mật khẩu trong lượt này.

## Kiểm tra của lượt này

- Baseline: analyze đạt, 255/255 Flutter test đạt.
- Test tái hiện trước sửa: 3 ca thất bại đúng lỗi; sau sửa formatter/đơn vị: 9/9 ca liên quan đạt. Kiểm tra alias đơn vị được bổ sung cùng test giới hạn.
- Regression toàn suite ở lượt sửa đầu: 262/262 đạt. Sau khi bổ sung kiểm tra đơn vị theo đúng chuỗi serialize, chạy lại 9/9 test liên quan và analyze đều đạt. Kết quả ở các log bên dưới.
- Rules Emulator: **17/18 đạt**, duy nhất ca nhân viên sửa lương thất bại. Không đổi test để che lỗi và không tự đổi chính sách quyền.
- PowerShell scripts parse đạt; builder được kiểm tra bằng stub cho cờ bật/tắt và tổ hợp cờ sai, không chạy build/deploy thật.
- Chưa chạy integration Windows, build release, điện thoại/máy in, đo tải/quota hoặc restore thực tế trong lượt này. Không đổi giao thức Auth/sync/schema.
- Bằng chứng cục bộ: .qa/review-20261122-{analyze-final,tests-final,targeted-final,rules,clean,pub-get}.log; không đưa .qa lên Hosting/Git.

## Vấn đề và nâng cấp cần duyệt

| ID / ưu tiên | Bằng chứng và tình huống cụ thể | Hướng xử lý / nghiệm thu |
| --- | --- | --- |
| R1 / P1 | AGENTS ghi Chủ và Nhân viên được sửa lương; domain setSalary, UI history/finance_settings/debt và Rules payroll hiện chỉ cho Chủ. Rules test nhân viên bị từ chối | Chốt một chính sách trước; sửa đồng bộ UI/domain/Rules/test, kiểm thử cả hai cửa hàng và vai trò bị chặn; deploy phải duyệt riêng |
| F02 / P1 | FirestoreRepository._read tải đủ 8 collection + meta trước/sau; watch/load/transact lặp lại khi revision đổi. Lịch sử/ảnh càng nhiều, càng nhiều reads mỗi thiết bị | Đo baseline hai máy, rồi đề xuất đồng bộ tăng dần/phân trang có checkpoint; giữ revision/idempotency, chưa tự đổi repository |
| F04 / P1 | PrintService.theme gọi PdfGoogleFonts qua mạng. Thiết bị chưa có font có thể không in PDF lần đầu khi offline | Duyệt đóng gói font có giấy phép; test PDF tiếng Việt với mạng tắt và máy KV804 |
| F07 / P1 | Rules kiểm tra vai trò/envelope và một số trường; không chứng minh toàn bộ phép tính lô/thu tiền như domain | Chốt mức tin cậy nhân viên; bổ sung test ghi trực tiếp giả số dư/lô trước thiết kế gia cố. Không coi client validation là bảo mật server tuyệt đối |
| F08 / P1 | Có công cụ backup/verify/restore-staging ở tools/vlxd_backup_safe, nhưng lượt này chưa diễn tập khôi phục và Auth không thuộc JSON nghiệp vụ | Duyệt diễn tập trên staging trống, so khớp tồn/nợ/chứng từ, ảnh và tài khoản; không restore vào kho thật |
| R2 / P1 | .firebaserc mặc định open-loyalty-app, trong khi firebase_options trỏ vlxd-bay-hai; chạy Firebase thiếu --project có thể nhắm nhầm project | Mọi lệnh phải chỉ rõ project; cần duyệt việc sửa alias mặc định. Lượt này giữ nguyên IDs/config thật |
| R3 / P2 | pubspec version 1.0.0+1; nhiều bộ cài đặt tên 1.0.x ở release, Android cấu hình ký debug | Duyệt version/build number và khóa ký release, thử nâng cấp giữ DB trên thiết bị; không tự tạo khóa hay ký phát hành |
| R4 / P2 | ProcurementDraftBook chỉ có test; material_ui là dependency trực tiếp chưa thấy import trong lib/test/integration, nhưng có thể còn dependency bắc cầu của SDK | Chốt giữ/xóa phần thử nghiệm và dependency sau dependency audit/build. Không xóa cả package chỉ vì không thấy một import |

F06: đã chốt 05/12 (mục F06 ở đầu tài liệu). Các nhận định F01/F03 “chưa có SQLite/nháp bền vững” từ 04/11 đã lỗi thời, được thay bằng hiện trạng trên.

## Tools, skills và MCP hiện có

- Kiểm kê metadata của **300 tool** được cung cấp trong phiên: built-in 13; Codex desktop 50; GitHub 89; Ad Superpowers 51; ChatGPT Space 39; Sites 25; Pets 11; Plugin Management 6; Safety 5; Artifact Session 3; Document Control 3; Node REPL 3; Search 1; Hotline 1.
- Config cục bộ .codex/config.toml có MCP node_repl; gọi JavaScript tối thiểu đã chạy được. Danh sách tool khả dụng không chứng minh quyền đăng nhập hay sức khỏe mọi dịch vụ; không gọi API quảng cáo/email/ghi GitHub chỉ để thử.
- Skills có nhóm Dart/Flutter (test, analyze, layout, integration, dependency...), Ponytail (audit/review/lean), computer-use, tài liệu/PDF/bảng tính/slide, visualize, plugin-management, Sites/Pages, cloud-environment, OpenAI docs và Ad Superpowers/Pets. Chỉ đọc/áp dụng skill liên quan, không cài thêm.
- Dùng Ponytail cho rà soát/sửa gọn, Plugin Management để kiểm kê; Dart unit-test và static-analysis để kiểm tra. Dart/Flutter MCP, LSP runtime tools, Graphify và Superpowers chuyên lập trình không xuất hiện trong tool inventory, nên dùng CLI có sẵn.
- Flutter 3.50.0 / Dart 3.14.0 ở D:/development/flutter; JDK 21 ở D:/jdk21. PATH terminal chưa sẵn Flutter/Firebase nên truyền PATH tạm theo README; không sửa cài đặt máy/global permissions.

## Tiếp tục lần sau

1. Đọc tài liệu này và git diff hiện tại; có nhiều xóa bộ vá lịch sử, không nhầm là xóa runtime.
2. Chốt R1 quyền lương và R2 alias Firebase trước; không tự deploy bản sửa này.
3. Với nhiệm vụ nhỏ chỉ đọc module/test trong bảng README. Source: main → controllers → domain/data → UI; không đọc backup/build/Pub cache để tìm code đang chạy.
4. Giữ tiền nguyên VND, lượng 1/10.000, snapshot hóa đơn và revision/requestId. Không xóa Outbox hoặc reset DB để giải quyết test.
5. Các lần phát hành/reset trước (10–14/11) là lịch sử; không suy ra production hiện còn dữ liệu như lúc đó. Source/tài liệu 15–22/11 có bản vá mới hơn; lượt này không xác minh lại dữ liệu thật.
