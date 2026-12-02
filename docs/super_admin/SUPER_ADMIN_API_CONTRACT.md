# API Super Admin — 24/11/2026

Loopback `http://127.0.0.1:8797`, no-store, CSP/Host/Origin kiểm tra server. Ngoại trừ config/assets, mọi route có Bearer ID token được kiểm tra UID allowlist + revoked/disabled. Token demo chỉ dùng khi CLI --demo.

## Đọc (DEMO/Emulator/live read-only)

- GET `/api/config`, `/api/session` — mode/readOnly/project/commands/stores; không lộ credential.
- GET `/api/stores/{store}/overview`, `/{collection}?limit=25&after={id}`, `/{collection}/{id}`.
- POST `/api/copy/preview` — dry run catalogue tối đa 100 ID; executable=false, không tự ghi.

## Ghi và điều tra sandbox

Không có route generic PUT/PATCH/DELETE. `/api/admin/*` khóa ở adapter production. Mọi POST admin yêu cầu same Origin và auth_time trong 300 giây (không nhận timestamp client).

| Route dưới `/api/admin` | Nội dung |
| --- | --- |
| POST `/preview` | `{store,commands:[{type,id,args,reason}]}` → plan immutable có digest, expected meta, changes before/after, beforeBooks/afterBooks, warnings |
| GET `/plans`, `/plans/{id}` | Manifest / đầy đủ kế hoạch và backup operation |
| POST `/plans/{id}/apply` | `{digest,confirm:"APPLY",purgeConfirmation?:"PURGE SANDBOX"}` → receipt; retry cùng ID trả receipt cũ |
| GET `/operations`, `/operations/{id}` | Nhật ký append-only, hash chain và beforeMeta/afterMeta |
| POST `/undo/{operationId}` | `{reason}` → preview giao dịch bù; chặn stale meta/row; chưa tự apply |
| GET `/doctor?store=...` | Phân tích snapshot nghiệp vụ; không bao gồm Outbox offline |
| POST `/backups` | `{stores:[...]}` → verified snapshot/checksum |
| POST `/backups/import` | `{backup}` → verify checksum + metadata/cấu trúc/quan hệ/domain; lưu bản có ID mới |
| GET `/backups`, `/backups/{id}` | Manifest / đầy đủ JSON |
| POST `/restore` | `{backupId,store,collection?,ids?,reason}` → preview restore có kiểm tra; hóa đơn kèm request index gốc; không đè giao dịch mới |
| POST `/copy/preview` | `{source,target,scope:"selected" hoặc "all",ids? (chỉ selected),fields,strategy}` → dry run tối đa 2.000 ID với digest và tóm tắt before/after (ảnh chỉ số lượng/hash) |
| POST `/jobs` | Cùng selection đã preview + `{previewDigest,reason,chunkSize}` → job catalogue checkpoint; 409 nếu preview đổi, retry cùng yêu cầu trả job cũ |
| GET `/jobs`, `/jobs/{id}` | Danh sách / full input + tiến độ |
| POST `/jobs/{id}/step` | `{cursor}` → commit chunk atomic + checkpoint; tự kiểm tra lại nguồn/đích, không chạy nền vô hạn |
| POST `/jobs/{id}/rollback` | `{reason,index}` → hoàn tác đúng chunk đã chọn + checkpoint; retry trả receipt cũ, chặn thay đổi ngoài job |

Command công khai là allowlist ở `operations.mjs`. `internal.*` chỉ server tạo cho undo; client không gọi trực tiếp được. Số lượng lượng kho scale 10.000; tiền nguyên VND. Không nhận raw tổng tiền/paid/audit/request để overwrite. JSON patch dịch sang domain command allowlist.

Plan tài chính/kho một command; danh mục tối đa 25. Snapshot Emulator tối đa 2.000 dòng/collection, 8 MiB/store, change set tối đa 180 doc. Journal list tối đa 500; không coi đó là kiểm toán toàn lịch sử. Source copy cần cùng revision/generation; target meta và từng row phải khớp trước commit. Global admin hash head cũng được CAS. Commit gồm row changes, meta, business audit, admin receipt và job checkpoint khi có.

Lỗi: 400 input/confirmation, 401 login, 403 quyền/origin/reauth/production-write-disabled, 404 ID, 405 route không hỗ trợ, 409 stale/conflict/idempotency, 413 payload/size limit, 415 non-JSON, 422 domain/checksum, 429 throttle, 503/504 domain SDK/timeout. Lỗi hạ tầng không lộ secret; sau mất ACK kiểm tra operation ID trước khi tạo yêu cầu mới.

Import/restore từ chối snapshot sai revision/generation, ID trùng/sai, số không an toàn hoặc thiếu quan hệ khách/đơn/request. Legacy generation null được chấp nhận; metadata hỏng không tự chuyển revision thành 0. Hóa đơn chọn lọc phục hồi đúng request index từ backup trong cùng commit, request dành cho đơn khác trả 409. Không tự tạo khách/đơn/lô để thỏa dependency. JSON quá 64 tầng hoặc header backup sai trả 422 trước lưu. SHA-256 không phải chữ ký xác thực nguồn backup.

Phục hồi chọn lọc yêu cầu collection hợp lệ và 1–180 ID khác nhau; ids không có collection không được chuyển thành full restore. Lý do 5–1.000 ký tự. Phạm vi/lý do sai bị chặn trước tải backup hoặc gọi Dart.

`index` rollback bắt buộc là số nguyên an toàn không âm, lấy từ `job.rollbackIndex ?? job.operationIds.length - 1`. Thiếu/sai kiểu trả 400; chưa đến checkpoint đó trả 409. Operation ID gắn với job + index nên retry sau mất ACK (kể cả job đã rolledback) trả receipt cũ, không hoàn tác chunk trước. Hai preview trùng ID dùng kế hoạch bền vững đầu tiên, apply vẫn xác minh actor/digest/CAS. `/undo/{id}` từ chối operation thuộc job với `JOB_UNDO_ROUTE`; không bỏ qua checkpoint. Không đổi schema job hoặc API của Flutter App.

Bản nâng cấp: `POST /api/admin/jobs` bắt buộc `previewDigest`; route chỉ đọc `/api/copy/preview` cũ vẫn tối đa 100. Job mới giữ hash từng dòng đã xem để phát hiện thay đổi ngoài revision. Job cũ không migration tự động. Cho phép top-level document navigation GET `/` từ liên kết ngoài (không Origin); API cross-site tiếp tục bị chặn. Dashboard chỉ trả số document nếu Dart không sẵn, `financials:null` và `financialsUnavailable`.
