# Thử PWA trên Edge và thiết lập staging riêng

Gói Windows/PWA hiện chạy dữ liệu DEMO. Worker Super Admin hiện có ghim project `vlxd-bay-hai` và địa chỉ production. Giữ nguyên các chốt đó và dùng một Worker độc lập để thử đường đi **Cloudflare → IAM → Firestore staging**. Probe kiểm thử quyền đọc, không thay thế nghiệm thu đầy đủ giao diện Super Admin trên staging.

## Thử cài PWA trên Edge

1. Giải nén toàn bộ gói Phiếu chi. Chạy `CHAY_PWA.cmd` từ thư mục vừa giải nén và giữ cửa sổ đó mở. Đợi hiện `PWA thử nghiệm: http://127.0.0.1:8800/`.
2. Mở [PWA cục bộ](http://127.0.0.1:8800/) trên **cùng máy Windows**. Xác nhận màn hình hiển thị dữ liệu mẫu. Nếu Edge báo lỗi kết nối, kiểm tra cửa sổ Node còn chạy. Nếu cổng 8800 đang bận hoặc Edge báo mã lỗi, giữ nguyên dịch vụ đang sử dụng cổng và ghi lại thông báo để chẩn đoán.
3. Bấm **App available** ở thanh địa chỉ rồi **Install**. Nếu dùng menu, vào **… → More tools → Apps → Install this site as an app**. Kiểm tra tên **VLXD Phiếu chi (Thử nghiệm)** và xác nhận app mở trong cửa sổ riêng. Có thể xem danh sách ứng dụng đã cài tại `edge://apps`. [Hướng dẫn Edge của Microsoft](https://learn.microsoft.com/microsoft-edge/progressive-web-apps-chromium/ux)
4. Sau khi app đã tải xong, đóng cửa sổ app. Dừng đúng cửa sổ máy chủ thử bằng `Ctrl+C` rồi mở lại app từ `edge://apps`. Đạt nếu vẫn vào màn hình dữ liệu mẫu. Ghi riêng hai kết quả **cài được** và **mở lại khi tắt máy chủ được**.

## Tạo Google Cloud staging

1. Dùng project **VLXD Staging** có Project ID `vlxd-staging`. Nếu thiết lập trên tài khoản khác, có thể dùng ID dạng `vlxd-staging-xxxx` (hậu tố từ 4 đến 12 chữ thường hoặc số). Tạo Cloud Firestore **Native mode**, database `(default)`. Nếu màn hình yêu cầu thêm billing hoặc nâng gói, dừng trước khi chấp nhận. Giữ Rules mặc định chặn client nếu dùng Firebase Console.
2. Trong database mới, tạo đúng một tài liệu thử `staging_checks/iam_probe` có trường `kind` kiểu string và giá trị `synthetic-v1`. Kiểm tra tên project trên thanh chọn project trước khi lưu. Không import dữ liệu từ Bảy Hải hoặc Hai Sóc.
3. Tạo service account `vlxd-staging-probe` trong project mới. Cấp **Cloud Datastore Viewer** (`roles/datastore.viewer`) tại project staging. Cho riêng tài khoản Google chạy test quyền **Service Account Token Creator** (`roles/iam.serviceAccountTokenCreator`) trên chính service account đó. Bật **IAM Service Account Credentials API** trong project staging nếu CLI báo API chưa bật. Không cấp hai role này ở project production. [Vai trò Firestore](https://docs.cloud.google.com/iam/docs/roles-permissions/firestore) · [Mượn danh service account](https://docs.cloud.google.com/docs/authentication/use-service-account-impersonation)

## Kiểm thử Worker staging trên Cloudflare

1. Dùng Worker **`vlxd-iam-probe-staging`** hiện có. Triển khai [probe](../../tools/staging-iam-probe.mjs) với `STAGING_PROJECT_ID=vlxd-staging`, bật `workers.dev` và tắt Preview URLs. Cơ chế Bearer chạy ngay trong Worker, không cần đăng ký Zero Trust. [Web Crypto của Cloudflare](https://developers.cloudflare.com/workers/runtime-apis/web-crypto/)
2. Tạo 32 byte ngẫu nhiên bằng bộ sinh số mật mã, mã hóa thành 64 ký tự hex chữ thường và đưa vào Worker Secret `STAGING_PROBE_TOKEN`. Gửi token qua header `Authorization: Bearer …` bằng PowerShell hoặc HTTP client. Không đặt token trong URL, log, repo hay chat. Yêu cầu thiếu hoặc sai token phải trả `401`. Token đúng phải trả `503 staging-config-required` khi chưa có token Google. [Worker Secrets](https://developers.cloudflare.com/workers/configuration/secrets/)
3. Khi xác thực đã đạt, lấy OAuth token của `vlxd-staging-probe@vlxd-staging.iam.gserviceaccount.com` với `gcloud auth print-access-token --project=vlxd-staging --impersonate-service-account=vlxd-staging-probe@vlxd-staging.iam.gserviceaccount.com --lifetime=600s`. Truyền giá trị trực tiếp từ bộ nhớ vào Worker Secret `STAGING_ACCESS_TOKEN`. Đạt khi yêu cầu hợp lệ trả `200 staging-read-ok`, yêu cầu thiếu/sai token vẫn trả `401` và `POST` có xác thực trả `405`. [Firestore REST và OAuth](https://docs.cloud.google.com/firestore/native/docs/use-rest-api)
4. Xóa `STAGING_ACCESS_TOKEN` khỏi Worker sau lần thử. Kiểm tra lại token đúng trả `503 staging-config-required` và yêu cầu ẩn danh trả `401`. Secret xác thực riêng có thể được xoay trước lần thử sau.

## Phiên Super Admin và khôi phục staging

- Worker staging có `/super-admin-qa/session` và `/super-admin-qa/reauth` để thử Firebase Auth qua HTTPS. Hai route chỉ trả trạng thái, không đọc dữ liệu nghiệp vụ hay thực hiện ghi. Đặt `STAGING_ADMIN_UID`, `STAGING_ADMIN_EMAIL` và `STAGING_FIREBASE_API_KEY` bằng thông tin tài khoản và Web App thử trong `vlxd-staging`. Có thể rút ngắn ngưỡng xác thực lại bằng `STAGING_QA_REAUTH_SECONDS` trong khoảng 1–300 giây. Gửi Firebase ID token qua `Authorization: Bearer …`. [Xác minh token và thu hồi phiên](https://firebase.google.com/docs/auth/admin/manage-sessions)
- Đối chiếu tài khoản được phép, UID khác, chữ ký sai, Origin khác, phiên cũ, đăng nhập lại và token đã thu hồi. Gỡ cấu hình QA khỏi Worker sau lượt thử và xác nhận route trả `503 staging-admin-not-configured`. Giữ tài khoản mẫu tắt sau khi nghiệm thu.
- Tách kiểm tra ghi Firestore khỏi Worker. Tài khoản dịch vụ staging chỉ cần `datastore.databases.get` và `datastore.entities.create`, `.get`, `.list`, `.update` cho luồng thử. Dùng OAuth ngắn hạn, kiểm tra lệnh xóa và truy cập thư mục Auth bị từ chối, gỡ quyền tạm sau khi thử. Firebase Admin và Firestore có phạm vi IAM riêng. [Quyền IAM Firestore](https://firebase.google.com/docs/firestore/security/iam)
- Diễn tập khôi phục bằng backup ứng dụng với dữ liệu mẫu, xác minh đích trống trước khi ghi và đối chiếu dữ liệu nguồn, tồn, chứng từ, tiền thu và request index sau khi ghi. Luồng này dùng Firestore hiện có và không cần dịch vụ backup có quản lý.

## Giao diện Super Admin HTTPS tạm thời

- `tools/staging-super-admin.mjs` phục vụ giao diện unified từ bản sao candidate, dùng Firebase `vlxd-staging` để xác minh UID/phiên. Gateway vẫn yêu cầu đăng nhập gần đây trong 5 phút khi ghi. Auth và Firestore nghiệp vụ của hai cửa hàng đều ở emulator `demo-vlxd-superadmin` tại `127.0.0.1:19181` và `127.0.0.1:18181`.
- Khởi động emulator riêng bằng bản sao `integration/firebase.epoch-link.json` với các cổng trên. Giữ bản sao candidate chứa `super_admin`, `integration/public` và `integration/generated/domain_web.js`. Chỉ trong bản sao kiểm thử, thêm `export { sharedGateway };` vào `integration/gateway.mjs`. Không chỉnh ZIP hoặc gateway phát hành.
- Trỏ Cloudflare Quick Tunnel tới `http://127.0.0.1:18889`. Đặt `STAGING_ADMIN_ORIGIN` theo HTTPS hostname tunnel, `STAGING_PROJECT_ID=vlxd-staging`, `STAGING_ADMIN_UID`, `STAGING_ADMIN_EMAIL`, `STAGING_FIREBASE_API_KEY` cho tài khoản mẫu, `STAGING_CANDIDATE_DIR`, `SUPER_ADMIN_PROJECT_ROOT`, `GCLOUD_PROJECT=demo-vlxd-superadmin` và hai biến host emulator tương ứng. Chạy `node tools/staging-super-admin.mjs`. Link chỉ hoạt động trong thời gian tiến trình tunnel và emulator còn chạy. [Cloudflare Quick Tunnels](https://developers.cloudflare.com/tunnel/get-started/quick-tunnels/)

## Giao diện Super Admin HTTPS cố định

- Chạy `./tools/prepare-super-admin-staging.ps1 -Email '<email thử staging>'` từ repo bằng PowerShell để chuẩn bị bản Worker trong thư mục tạm mới. Lệnh đọc Web config và UID từ `vlxd-staging`, đối chiếu billing đang tắt, chép đúng các file runtime và tạo `wrangler.json` với chế độ ghi `locked`. Dùng `-Template` để xuất mẫu trống không cần truy cập cloud. Có thể chỉ định thư mục mới bằng `-Output` và đường dẫn CLI đã cài bằng `-Gcloud`. Xem [quy trình bàn giao và quay lui](STAGING_HANDOFF.md).
- Worker `vlxd-super-admin-staging` chạy độc lập với Quick Tunnel. Workspace triển khai chứa ba module `staging-super-admin-worker.mjs`, `staging-super-admin-sample-auth.mjs`, `staging-admin-session.mjs` và cùng bản sao `candidate` ở trên. Chèn nút đặt mật khẩu và `staging-super-admin-reset.js` vào bản sao UI, giữ nguyên bản đóng gói.
- Wrangler dùng `nodejs_compat`, ASSETS trỏ `candidate/integration/public` với `run_worker_first`, binding `SAMPLE_STATE` trỏ `SampleState`, migration `v1` với `new_sqlite_classes`. Chỉ deploy vào Worker staging và tắt Preview URLs. Giữ `STAGING_PROJECT_ID=vlxd-staging` và các biến định danh Firebase Web của staging. [SQLite Durable Objects](https://developers.cloudflare.com/durable-objects/platform/limits/)
- Giữ bảng SQLite mẫu dưới 1 MiB theo giới hạn trong app. Quản trị nhân sự trong giao diện thao tác trên danh bạ giả lập với địa chỉ `@example.test`. Thông tin đăng nhập thử trên điện thoại thuộc Firebase staging và kiểm tra theo UID/email mỗi yêu cầu. Không lưu mật khẩu tạm vào bản sao hoặc nhật ký.
- Thêm `-EnableAdminAlias` khi chuẩn bị Worker để hỗ trợ tên đăng nhập `admin`. Script tra đúng tài khoản Firebase riêng trong `vlxd-staging` và ghi UID vào config cục bộ. Worker chỉ chấp nhận alias khi `STAGING_WRITE_MODE=locked`, dữ liệu đều là mẫu. Đặt lại mật khẩu qua email vẫn dùng email nhận thư đã được cấp quyền.

## IAM và khôi phục mẫu trong gói Windows/PWA

Mở PowerShell tại thư mục đã giải nén. Dùng Node.js 22+, gcloud CLI và tài khoản vận hành đã được cấp quyền staging.

```powershell
./tools/restore-super-admin-staging.ps1 -IamStatus
./tools/restore-super-admin-staging.ps1 -Store hai-soc
```

- Lệnh đầu đối chiếu tài khoản dịch vụ ghi, 5 quyền Firestore, binding của project và trạng thái billing. Lệnh sau chỉ đọc, dùng tài khoản dịch vụ probe và báo dừng nếu đích có dữ liệu nghiệp vụ hoặc metadata. Hai kho staging hiện có dữ liệu mẫu từ các lần thử trước.
- Chỉ khi đích staging được xác nhận trống và có chủ đích nạp dữ liệu mẫu, chạy `./tools/restore-super-admin-staging.ps1 -Store hai-soc -ApplySampleRestore`. Công cụ tạo backup từ dữ liệu mẫu đi kèm, đối chiếu checksum và chỉ tạo mới bản ghi nghiệp vụ. Sau khi ghi, công cụ đối chiếu lại dữ liệu và revision. Đích có dữ liệu được giữ nguyên.
- Lệnh ghi dùng OAuth 10 phút và binding có điều kiện hết hạn 30 phút, gỡ binding trong bước dọn dẹp. Công cụ cố định project `vlxd-staging` và dừng nếu billing bật. [Điều kiện thời hạn IAM](https://docs.cloud.google.com/iam/docs/conditions-attribute-reference#date-time)
- Nút Sao lưu/Khôi phục trong giao diện staging chạy trên dữ liệu mẫu của Worker. Công cụ dòng lệnh chạy riêng trên Firestore staging. ZIP chứa bản Windows/PWA DEMO có sẵn và công cụ IAM mới. Việc giải nén hoặc chuẩn bị Worker không phát hành lên mạng.

### Diễn tập vào bản sao trống riêng

```powershell
$drill = 'drill-' + [Guid]::NewGuid().ToString('N')
./tools/restore-super-admin-staging.ps1 -Store hai-soc -DrillId $drill
./tools/restore-super-admin-staging.ps1 -Store hai-soc -DrillId $drill -ApplySampleRestore
./tools/restore-super-admin-staging.ps1 -IamStatus
```

`-DrillId` giới hạn nghiệp vụ, metadata và nhật ký vào `staging_restore_drills/<mã>` trong Firestore staging, tách khỏi hai kho mẫu hiện có. Khi thực thi, script đối chiếu nội dung sau khôi phục và gửi lại cùng kế hoạch để kiểm tra receipt/revision. Dữ liệu mẫu ở bản sao được giữ lại làm bằng chứng.

### Đối soát tiền và tồn kho hai cửa hàng

```powershell
$drill = 'drill-' + [Guid]::NewGuid().ToString('N')
./tools/restore-super-admin-staging.ps1 -Store both -DrillId $drill -ReconcileSample
./tools/restore-super-admin-staging.ps1 -IamStatus
```

Kịch bản dùng hóa đơn mẫu có phí giao 50.000 ₫, sửa lượng bán để đối chiếu tồn lô, ghi thu vượt 62.000 ₫, lập hai phiếu chi 20.000 và 50.000 ₫ rồi hủy phiếu 50.000 ₫ nhập nhầm. Từng bước so sánh công nợ với sổ khách, kiểm tra gửi lại cùng kế hoạch, giữ chỉ mục giao dịch và đối chiếu cửa hàng còn lại. Chỉ dùng mã mới cho mỗi lượt để giữ bằng chứng cũ.

### Bản sao độc lập với Firestore staging

```powershell
./tools/restore-super-admin-staging.ps1 -Store hai-soc -ExportBackup 'D:\VLXD-SaoLuu\hai-soc-staging.json'
./tools/restore-super-admin-staging.ps1 -VerifyBackup 'D:\VLXD-SaoLuu\hai-soc-staging.json'
```

- Chọn thư mục lưu có sẵn trên NTFS và đường dẫn tệp mới. Export chỉ đọc đúng một cửa hàng ở `vlxd-staging`, kiểm tra marker dữ liệu mẫu, tạo JSON tương thích Super Admin và công bố tệp hoàn chỉnh sau khi ghi. Tệp cũ được giữ nguyên. Verify kiểm tra định dạng, checksum, cửa hàng và cấu trúc dữ liệu ngay trên máy, không cần đăng nhập Google.
- Giữ bản sao ngoài thư mục mã và ZIP phát hành. JSON chứa snapshot nghiệp vụ, bỏ qua Auth, quyền cửa hàng, Outbox, ảnh bên ngoài và nhật ký quản trị ngoài snapshot. Dùng chức năng nhập bản sao trên Super Admin mẫu khi cần xem trước khôi phục. CLI ghi staging vẫn giới hạn ở bộ dữ liệu tổng hợp có sẵn và đích rỗng.
