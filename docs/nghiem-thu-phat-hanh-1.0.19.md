# Nghiệm thu phát hành 1.0.19+20

Chuẩn bị ngày 05/12/2026. **Đã làm (chủ duyệt từng bước), ngày 05/12: Rules 16:22, Web/PWA 1.0.19 16:52, cài Windows 1.0.19 trên máy này 16:56. Chủ cho push nhánh `n5a/money-entry` rồi push `main` lên GitHub (repo công khai). Chưa deploy Super Admin.** Mọi bước có tác động thật tiếp theo cần chủ đồng ý riêng.

## Super Admin — đã rà để chuẩn bị deploy, chưa deploy (05/12)

Chỉ đọc: cấu hình công khai và tệp tĩnh của trang thật, danh sách deployment trên Cloudflare. Không deploy, không đăng nhập, không đọc hay ghi Firebase, không đổi mã.

**Không được deploy nguyên bundle `VLXD_SuperAdmin_bundle_1.0.19`.** Bundle này khóa ghi (`RELEASE_READY=false`, mã `vlxd-admin-1.0.0-candidate`), trong khi trang thật đang mở ghi. Deploy nguyên trạng làm Super Admin chỉ còn xem.

| | Đang chạy | Bundle 1.0.19 |
|---|---|---|
| Deployment | `73db3f63-a6cb-42b0-b3a2-b74644d2057d` (khoảng 03/12, nguồn ghi `bf9ae46`) | chưa deploy |
| Ghi dữ liệu | mở (`readOnly=false`, `vlxd-admin-1.0.0`) | khóa |
| Số lệnh | 70 | 71 khi mở ghi (thêm `business.quoteRestore`; `business.fundOpen`, `business.fundClose` đổi định nghĩa) |
| Tệp tĩnh trùng trang thật | — | 8/16 |

- `73db3f63` chưa có trong sổ trước lượt này. So với gói đã lưu của `497e175c` (`.qa/admin-mobile/pages-production`), 15/16 tệp tĩnh trùng; `style.css` đang chạy có thêm một khối CSS bảng trên màn rộng, khối này đã có trong repo. Worker của `73db3f63` không đối chiếu được; máy này không có gói đúng của nó.
- Deploy sẽ đưa lên lần đầu các thay đổi từ sau bản đang chạy: giao diện (xuất CSV, xem lại thay đổi, nhóm phiếu nhập nhà cung cấp, khôi phục báo giá, mã chứng từ dễ đọc) và domain Dart 1.0.19.
- Bản cũ bật `RELEASE_READY=true`, `vlxd-admin-1.0.0` bằng cách thay hai dòng trong `_worker.js` của gói deploy; repo vẫn giữ khóa. Giữ đúng mã `vlxd-admin-1.0.0`, mã khác sẽ không khớp marker mở ghi (marker không đọc lại trong lượt này).
- Tên biến môi trường mà Worker mới đọc trùng Worker của `497e175c`; không thấy cần thêm biến hay secret.
- So `bf9ae46` với mã hiện tại, không thấy trường lưu mới trong `ShopData`/`Product`. Worker đang chạy có thể cũ hơn `bf9ae46` (tệp tĩnh live khác commit này), nên phép so chưa phủ hết. Chưa chạy thử Super Admin đang chạy trên dữ liệu do app 1.0.19 ghi.

Đã kiểm bundle khóa trong runtime Cloudflare tại máy (`wrangler pages dev`, chỉ loopback, cấu hình giả): trang và `app.js` trả 200; sai host hoặc Origin 403; đường dẫn lạ 404; POST ghi 503 `RELEASE_LOCKED`; thiếu danh sách quản trị 503. `verify` ngày 05/12 đã gồm bộ test Super Admin, không chạy lại.

Còn thiếu trước khi deploy:

- Chủ đồng ý dựng gói mở ghi, rồi đồng ý deploy riêng.
- Gói mở ghi chưa dựng, chưa kiểm. Đăng nhập bằng tài khoản thật và ghi qua HTTPS bằng mã mới chưa nghiệm thu; Super Admin ghi bằng tài khoản dịch vụ nên Firestore Rules không chặn lỗi của nó.
- Điều kiện trong `release-policy.mjs` và `docs/super_admin/GO_LIVE.md` (thiết bị thật, diễn tập khôi phục, quyền và xoay khóa) chưa đóng. `GO_LIVE.md` còn ghi marker có hạn 27/11, cũ hơn trang đang chạy.
- Bản sao lưu 16:47 không gồm `superAdminControlSystem` và Auth; sao lưu lại nếu đã phát sinh giao dịch.

Quay lui: Cloudflare dashboard → Workers & Pages → `vlxd-admin` → Deployments → `73db3f63` → Rollback to this deployment. Quay lui chỉ đổi mã, không hoàn dữ liệu đã ghi. Khóa ghi khẩn cấp theo `GO_LIVE.md` (đặt `enabled=false` ở `superAdminControlSystem/rollout`) là một thao tác ghi production, cần duyệt riêng.

## Cài Windows trên máy này (bước 4) — xong

- Nâng `1.0.18+19` → `1.0.19+20` bằng bộ cài đã dựng (đúng hash), chạy im lặng. 25 file chương trình trùng bản build.
- Trước khi cài: chép 7 file dữ liệu cục bộ vào `D:\VLXD_Backups\windows-before-1.0.19-20261205-165547` (có `SHA256.txt`). Sau khi cài và sau khi mở thử, cả 7 file không đổi.
- Outbox đời dữ liệu hiện tại của cả hai cửa hàng trống. File cũ `vlxd_bayhai_local.sqlite` (trước reset, bản hiện tại không mở) còn 1 mục `receive-stock.v1` ở trạng thái `pending`; giữ nguyên, không gửi.
- Mở thử tới màn chọn cửa hàng rồi đóng; không chọn cửa hàng, không đăng nhập.
- Quay lui: chạy `release\installers\VLXD_App_Setup_1.0.18.exe`.
- **Nghiệm thu của chủ, 05/12:** chủ báo "Chạy tốt" cho câu hỏi bản Windows mới đăng nhập và dùng được ở cả hai cửa hàng. Máy in, PWA cài đặt, gửi tay khi mất mạng và đơn vượt tồn chưa được báo riêng.

## Deploy Web/PWA (bước 3) — xong

- Trước: Hosting `0e2bf9e8f7104521` (1.0.18). Sau: `b2e09fc318ba5ca6`, manifest `FA67A49ACAF3210FF726A0AB`, `version.json` 1.0.19+20; 41 file đang phục vụ trùng gói `.qa/release-1.0.19/public`; billing tắt. Chỉ deploy Hosting.
- Mở trang chính thức bằng trình duyệt tạm (máy tính và khổ điện thoại, không đăng nhập) 8/8: hai cửa hàng, cache đúng bản mới, tải lại khi mất mạng, không lỗi chưa bắt.
- Deploy khi chủ chưa xác nhận bản 1.0.18 ghi được sau khi đổi Rules.
- Chưa kiểm: đăng nhập và ghi dữ liệu trên bản mới, PWA đã cài trên điện thoại tự nhận bản mới.
- Quay lui Web: lệnh ở mục "Trước khi cập nhật".
- **Nghiệm thu của chủ, 05/12:** trên máy thật, chủ báo "Chạy tốt" cho câu hỏi bản Web mới đăng nhập và ghi được ở cả hai cửa hàng. Không ghi chi tiết thao tác; máy in, PWA cài đặt, gửi tay khi mất mạng và đơn vượt tồn chưa được báo riêng.

## Gói để chủ kiểm tra trực tiếp (05/12)

Mã ứng dụng không đổi từ lúc đóng gói, nên bản chính thức dùng lại; chỉ dựng thêm bản thử và bundle Super Admin. Mọi gói nằm ngoài Git.

### Bản thử (an toàn để mở)

| Phần | Cách mở | Dữ liệu |
|---|---|---|
| Web/PWA (Emulator) | Nhấp đúp `D:\app\vlxd_app\release\1.0.19-thu\Mo-Web-thu.cmd`, chờ dòng "Mở:", vào `http://127.0.0.1:7419/` bằng Chrome/Edge | Hai cửa hàng mẫu, đăng nhập thật trên Emulator |
| Windows DEMO, chạy luôn | `D:\app\vlxd_app\release\1.0.19-thu\windows-demo\vlxd_app.exe` | Một cửa hàng mẫu, chọn vai trò Chủ/Nhân viên, không Firebase |
| Windows DEMO, bộ cài | `D:\app\vlxd_app\release\1.0.19-thu\VLXD_DEMO_Setup_1.0.19.exe` (cài thành "VLXD DEMO", thư mục riêng) | Như trên |
| Super Admin (Emulator) | Nhấp đúp `D:\app\vlxd_app\release\1.0.19-thu\Mo-SuperAdmin-thu.cmd`, vào `http://127.0.0.1:8808/` | Dữ liệu mẫu hai cửa hàng |

- Tài khoản và mật khẩu thử hiện trong cửa sổ lệnh. Ctrl+C để tắt. Web thử và Super Admin thử dùng chung cổng Emulator: mở lần lượt. Mỗi lần mở, dữ liệu Emulator được nạp lại từ đầu.
- Web thử cần mạng ở lần tải đầu (SDK tĩnh từ `www.gstatic.com`). Nút "Super Admin" ở màn chọn cửa hàng của bản này mở trang **thật**: đừng bấm.
- Gửi Outbox thủ công trên Web thử: đăng nhập, F12 → Network → Offline, "Lưu đơn offline", bật mạng lại, mở "Trạng thái đồng bộ" rồi gửi.
- Thử F06: chọn số lượng lớn hơn tồn (Bảy Hải có "Gạch demo hết tồn"), nhập lý do, xác nhận, xem "Nhật ký".
- Windows DEMO lưu dữ liệu ở `%APPDATA%\vn.bayhai\vlxdDEMO`, tách khỏi bản đang dùng; không có đăng nhập, Outbox. Không dựng bản Windows nối Emulator vì chưa xác minh được là không đụng phiên đăng nhập đã lưu của bản đang dùng.
- Super Admin thử chạy từ mã nguồn hiện tại với bộ Rules ứng viên riêng của nó, không phải Rules production.

### Bản chính thức

Thư mục `D:\app\vlxd_app\release\1.0.19-chinh-thuc`, hash trong `SHA256.txt`. Các bản này nối Firebase **thật**.

| Gói | File | Ghi chú |
|---|---|---|
| Windows | `VLXD_App_Setup_1.0.19.exe` | Chạy là ghi đè bản 1.0.18 đang dùng |
| Web/PWA | `VLXD_Web_1.0.19.zip` (manifest `FA67A49ACAF3210FF726A0AB`) | Đã deploy Hosting 05/12 |
| Super Admin | `VLXD_SuperAdmin_bundle_1.0.19.zip` (kèm thư mục giải nén cùng tên) | Bundle dựng mới, khóa `RELEASE_READY=false`, chưa deploy; không deploy nguyên trạng (xem mục Super Admin) |

### Đã mở thử

Web thử: chủ vào Bảy Hải, nhân viên bán hàng vào Hai Sóc tới màn Bán hàng, không phản hồi ngoài `127.0.0.1` và SDK tĩnh. Windows DEMO bản chạy luôn mở được; 7 file dữ liệu của bản đang dùng không đổi. Super Admin thử đăng nhập được. Bộ cài DEMO và bundle Super Admin chưa cài, chưa triển khai. Không chạy lại bộ test.

Hash bản thử: bộ cài DEMO `D1128765ACF1C43DA26CC8F2B156956AD7155BEA83495BE938F00B230BB653E4`; Web thử manifest `0C561882662A2FD2E3175486` (gửi Outbox thủ công). Dựng lại bản thử: `release\1.0.19-thu\_dung\dung-ban-thu.ps1`.

### Kết quả chủ kiểm tra

05/12: chủ báo **Đạt** sau khi thử bản DEMO/Emulator (không ghi chi tiết từng phần). Kết quả này không thay nghiệm thu trên thiết bị thật, dữ liệu thật, PWA cài đặt và máy in ở mục dưới, và chưa phải lệnh deploy Hosting hay cài bản chính thức.

## Deploy Rules (bước 1) — xong

- Trước: ruleset `0ef0010b-b434-4939-b17e-0c7c0f4b17e7`, trùng bản lưu lúc phát hành 1.0.17. Sau: `aea740f5-0798-42d9-b024-b6e476761fd5`, đọc lại trùng `firestore.rules` trong repo. Billing vẫn tắt. Chỉ deploy Rules; không đọc hay ghi dữ liệu cửa hàng.
- Trước khi deploy, bản mới và bản quay lui đều biên dịch được (dry-run).
- Quay lui Rules (chạy tại `D:\app\vlxd_app`, bản cũ lưu ngoài Git trong `.qa/release-1.0.19/rollback`):

```powershell
firebase deploy --only firestore:rules --project vlxd-bay-hai --config .qa\release-1.0.19\rollback\firebase.json
```

- Chưa làm trước khi deploy Rules: kiểm Outbox trên các máy và sao lưu dữ liệu hai cửa hàng. Hai việc này vẫn phải xong trước khi cập nhật app.
- Chưa xác nhận trên máy thật rằng 1.0.18 ghi được với Rules mới (bước 2 dưới).

## Gói ứng viên

Dựng ngày 05/12/2026 từ mã F06 (`c08c594`) với số bản 1.0.19+20; cả Web và Windows tắt tự gửi Outbox (cách dựng như 1.0.18). Gói nằm ngoài Git, chỉ có trên máy này.

| Gói | Đường dẫn | SHA-256 |
|---|---|---|
| Web (49 file, manifest `FA67A49ACAF3210FF726A0AB`) | `.qa/release-1.0.19/public`, cấu hình Hosting `.qa/release-1.0.19/firebase.json` | `main.dart.js`: `FEA505C8C361E6C660EB76A3417CFBA6CD72A7E0B78553E2D60B03DF5BD9D9E5` |
| Web nén | `.qa/release-1.0.19/VLXD_Web_1.0.19.zip` | `CC48FB796DCD4987B15F63090777C9EDE65E904E2953948D6181D62C625CE12E` |
| Bộ cài Windows | `release/installers/VLXD_App_Setup_1.0.19.exe` | `7FB2C04545B9F166EABC6979A96576451D154A25B1CAA7179B049649DE567B8E` |
| Rules đi kèm | `firestore.rules` | `58E2A418A772FDAD91FFA13FEC1D1DC5A31E42AA765BFDF3FC6262E4B4EF70A8` |

Bản để quay lui: bộ cài `release/installers/VLXD_App_Setup_1.0.18.exe`; Web 1.0.18 manifest `75D8DA61BAD3AEA7D0491734`, Hosting `projects/vlxd-bay-hai/sites/vlxd-bay-hai/versions/0e2bf9e8f7104521`.

Đã kiểm trước khi đóng gói (chỉ DEMO/Emulator): `node tools/vlxd.mjs verify` đạt (Super Admin, Rules dự án và sao lưu 34/34, Flutter 772/772, analyze sạch); Service Worker 3/3; Windows integration 2/2; phát lại bộ ghi thật với Rules mới 114/114; Web F06 bằng tài khoản bán hàng 10/10. Gói Web ứng viên: mở màn chọn cửa hàng và tải lại khi máy chủ web đã tắt 4/4 (chặn Auth/Firestore, chưa đăng nhập). Bộ cài Windows chưa cài, chưa mở.

## Trước khi cập nhật

05/12 16:47: sao lưu chỉ đọc xong (chủ duyệt; lượt 16:45 dừng vì phiên ADC hết hiệu lực, chủ đăng nhập lại). Thư mục `D:\VLXD_Backups\vlxd-before-1.0.19-20261205-164716`, ngoài Git, chứa dữ liệu thật; hash từng file trong `SHA256.txt`. Không ghi gì vào production; billing tắt.

| File | Nội dung | Đối chiếu |
|---|---|---|
| `bay-hai.json` | 43 nhật ký; hàng, đơn, khách, kho và chứng từ đều 0; revision 118 | checksum khớp; số tài liệu bằng máy chủ; revision không đổi |
| `hai-soc.json` | 62 hàng, 294 nhật ký, 5 mã yêu cầu, 6 chứng từ sổ; còn lại 0; revision 136 | như trên |
| `ho-so-tai-khoan.json` (bổ sung) | `users` 4, `accountAudit` 1, `hai-soc/members` 2, `hai-soc/accountAudit` 2 | checksum đọc lại và số tài liệu khớp |

Không có trong bản sao: tài khoản và mật khẩu Firebase Auth, `superAdminControlSystem` (dữ liệu điều khiển Super Admin). File bổ sung không có lệnh khôi phục dựng sẵn. Lượt này chưa diễn tập khôi phục. Các bản sao cũ mà sổ ghi tại `D:\VLXD_Backups` (gồm bản trước reset 02/12) không còn trong thư mục này.

- [x] Trên mọi máy bán hàng, mở "Trạng thái đồng bộ" ở cả hai cửa hàng: không còn mục cần xử lý, hoặc đã ghi lại từng mục. (Chủ báo "Đã trống" ngày 05/12.)
- [x] Sao lưu chỉ đọc cả hai cửa hàng và kiểm checksum (`tools/vlxd_backup_safe`). Làm lại nếu cửa hàng phát sinh nhiều giao dịch trước ngày cập nhật.
- [x] Ghi lại phiên bản Hosting đang chạy để quay lui (Rules đã ghi ở mục trên). 05/12: đang phục vụ `0e2bf9e8f7104521`; 41 file trùng gói 1.0.18 lưu ở `.qa/official-1.0.18/public` (manifest `75D8DA61BAD3AEA7D0491734`); billing tắt. Quay lui Web là deploy lại gói đó:

```powershell
firebase deploy --only hosting --project vlxd-bay-hai --config .qa\official-1.0.18\firebase.json
```

## Thứ tự cập nhật

1. ~~Deploy Rules (gồm điều kiện hồ sơ nhà cung cấp trên phiếu nhập và PH1/PH2).~~ Xong 05/12.
2. Dùng bản 1.0.18 đang chạy, ghi một thao tác bình thường mỗi cửa hàng: vẫn được nhận.
3. ~~Deploy Hosting từ thư mục gói Web; đối chiếu mã manifest đang phục vụ.~~ Xong 05/12.
4. ~~Cài bộ cài Windows 1.0.19 (giữ bộ cài 1.0.18 để quay lui).~~ Xong trên máy này 05/12.
5. Tải lại Web/PWA trên từng điện thoại cho đến khi nhận bản mới.

Quay lui: trả Rules về bản đã ghi, Hosting về phiên bản trước, cài lại 1.0.18. Dữ liệu đã ghi không bị sửa khi quay lui.

## Nghiệm thu trên thiết bị thật (mỗi cửa hàng)

Dùng giao dịch thật của cửa hàng; không tạo đơn giả trên kho thật.

- [ ] Chủ và nhân viên đăng nhập; số tồn, công nợ, quỹ khớp trước khi cập nhật.
- [ ] Bán một đơn đủ tồn; in hóa đơn.
- [ ] Khi có đơn vượt tồn thật: thấy số thiếu, phải nhập lý do, có câu "Không đủ tồn kho. Bạn có muốn tiếp tục bán?"; Nhật ký có người, giờ, lý do.
- [ ] Một phiếu nhập kho, một lần thu nợ, một chứng từ tiền.
- [ ] Nhân viên không khóa mã, không đóng đối chiếu, không quản lý tài khoản.
- [ ] Tắt mạng một điện thoại, lưu một đơn, có mạng lại thì gửi tay: chỉ có một hóa đơn.
- [ ] PWA cài trên màn hình chính mở được và cập nhật được.
- [ ] Máy in và bản PDF tiếng Việt.

## Chưa kiểm trong lượt chuẩn bị

Thiết bị thật, PWA cài đặt, máy in, tắt tiến trình thật, APK và iOS (không dựng).
