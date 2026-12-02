# Tích hợp Cloudflare – candidate sau nghiệm thu Windows/Web

**RELEASE_READY=false.** Gói này là bước phát triển tiếp theo, không phải bản 1.0.0 production. Không thay đổi các bản build Windows/Web Emulator đã tạo trên máy operator.

- Operator đã báo `FULL_REVIEW_CHECKS_PASSED` và `VLXD_SYNC_BUILDS_READY`. Hai kết quả này thuộc bản trước; không phải chứng nhận Cloudflare thật.
- `cloud/worker.mjs` là entrypoint Cloudflare Pages mới, dùng API `integration/gateway.mjs` chung với preview. Đọc thật qua IAM sau Firebase accounts:lookup + exact UID/email + mã truy cập riêng. Cả hai account ngang quyền. API không có đường dẫn đọc tùy ý. Danh sách phân trang 25, metadata so revision/generation/adminEpoch, tài khoản được lọc trường.
- `super_admin/privileged-rest.mjs` có factory writer production cùng transaction engine với Emulator. Factory bị từ chối trước OAuth bởi hằng RELEASE_READY=false. Không thể bật bằng env, URL, input người dùng hoặc vai trò. `Operations` chỉ nhận backend production đã được factory xác thực. Khi được phát triển và nghiệm thu tiếp, commit sẽ yêu cầu marker rollout trên Firestore đọc trong transaction; marker xác nhận hai cửa hàng, rules, backup và có hạn trong 24h. Đây chỉ là chốt kiểm tra xác nhận thủ công, không phải telemetry chứng minh mọi thiết bị đã nâng cấp. Không có script tạo marker hoặc mở khóa trong gói.
- Giao diện đã nghiệm thu được dùng làm asset source; bổ sung mã truy cập riêng chỉ khi server yêu cầu, lưu trong bộ nhớ phiên, xóa khi thoát/lỗi. Có thể nhập tên `admin` thay email kỹ thuật trên màn hình Cloud. Preview cũ không cần mã này. Chế độ chỉ đọc ẩn thao tác không khả dụng.
- `cloud/BUILD.mjs` chuẩn bị một bundle review _worker.js + UI/PWA, dùng esbuild đã có trong Wrangler nếu tìm thấy và biên dịch domain Dart. Không tự cài công cụ; không build lại Flutter Windows/Web; không deploy. Script chưa chạy đầy đủ trong môi trường tạo gói vì thiếu Dart và esbuild; chỉ đã kiểm tra cú pháp. Tài liệu Pages Advanced mode: https://developers.cloudflare.com/pages/functions/advanced-mode/
- Kiểm thử Node ở môi trường tạo gói: 58/58 đạt, bao gồm 6 ca mới cloud/worker.test.mjs. Chỉ sử dụng dữ liệu/khóa mô phỏng, không gửi request thật. Không chạy lại Flutter, Dart/Emulator, Chromium sau thay đổi này hoặc Wrangler runtime. Khóa phát hành cũ vẫn giữ. Không tạo/cấp khóa thật, không sửa Rules thật.

## Còn thiếu trước production
1. Nghiệm thu bundle trên Wrangler/Cloudflare Free, CPU/subrequests/quota với dữ liệu kích thước thực tế. Hiện engine đọc toàn snapshot khi tạo plan, không thể đảm bảo giới hạn free CPU; nếu quá giới hạn cần tối ưu trước khi phát hành.
2. Nghiệm thu chính writer IAM trong môi trường cô lập; luồng phê duyệt rollout và trường hợp marker hết hạn/thu hồi trong transaction; kiểm tra bảo toàn metadata và đối chiếu kiểu dữ liệu production. Kiểm tra các thao tác hủy/xóa, backup/restore, phân quyền trên nhiều thiết bị thực tế.
3. Hoàn thiện quyền quản trị Auth thật, hồ sơ nhà cung cấp/thu chi, sửa chứng từ nhập đã dùng và xử lý hàng có lịch sử; không xóa chứng từ cần lưu. Gói chưa mở quyền xóa toàn bộ dữ liệu hoặc toàn quyền mọi nghiệp vụ.
4. Chuẩn bị bản Windows/PWA production từ nguồn đã vá, sao lưu/đối chiếu Outbox, cập nhật thiết bị, triển khai Rules thích hợp trước khi quyền ghi đặc quyền có thể hoạt động. Không dùng hai bản build Emulator thay app thật.
5. Chỉ sau các điều kiện trên, cung cấp bí mật qua Cloudflare Secrets, nghiệm thu bảo mật/rollout/rollback và phát hành vào cùng Pages project. Không tác động DPHS, không yêu cầu billing. Chưa kiểm chứng chi phí/CPU của bản đầy đủ.

Không chạy DEPLOY.mjs hoặc tự thay RELEASE_READY. Không cần nghiệm thu lặp lại từng chức năng đã qua. Mọi thông tin xác thực thực tế giữ riêng ngoài source.
