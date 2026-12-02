# Bản đồ dữ liệu đã đối chiếu

> Bản mô tả prototype chỉ đọc được giữ làm bằng chứng thiết kế ban đầu. Hiện trạng sau duyệt ngày 24/11/2026: xem [DECISIONS](SUPER_ADMIN_DECISIONS.md), [API](SUPER_ADMIN_API_CONTRACT.md) và [README module](../../super_admin/README.md); các câu “chưa ghi/chưa apply” dưới đây không còn mô tả sandbox hiện tại. Production vẫn chỉ đọc.

| Dữ liệu | Đường dẫn/cấu trúc | Bất biến |
| --- | --- | --- |
| Bảy Hải | `stores/bay-hai/*`, profile `users/{uid}` | Không lẫn namespace Hai Sóc |
| Hai Sóc | `stores/hai-soc/*`, profile `stores/hai-soc/members/{uid}` | Chung Auth không có nghĩa chung dữ liệu |
| Envelope | `{value, revision, mutationId, updatedBy, updatedAt}` | `value.id == documentId` |
| Meta | `stores/{store}/meta/state` | revision + generation trước/sau đọc; CAS khi ghi |
| Product | id/code/name/size/unit?/secondaryUnit?/ratio/price/minimum/supplier/note?/images/lots/status flags | Không copy nguyên document đè lô đích |
| Lot | id/date/area/reserved/cost, các field bổ sung giữ nguyên | stock=sum(area), reserved=sum(reserved), available=stock-reserved |
| Order | customer snapshot, lines, subtotal/discount/ship/total, payments/status/requestId | subtotal đã trừ discount; total=subtotal+ship |
| Dòng bán | base area/price/ratio/allocations + saleUnit?/saleQuantity?/salePrice? | Snapshot gốc, không thay bằng catalog hiện tại |
| Thanh toán | id/amount/at/actor, voided/correction theo domain | Thu nợ không tạo doanh thu mới |
| Liên quan | customers/deliveries/payroll/audit/notifications/stockMoves/requests | Giữ chứng từ và revision/idempotency |
| Local | Drift cache/nháp/Outbox theo user/store/generation | Không thể đọc từ Firestore toàn bộ hàng đợi offline |

Tiền integer VND, lượng scale 10.000; core chỉ kiểm tra số nguyên an toàn, không tính lại giá vốn hoặc công nợ. Đơn vị legacy phụ mặc định thùng theo Product, trừ m³ khi không có secondaryUnit. Không đoán đơn vị bán gốc bị thiếu.

Quan hệ: Product → lots; Order.lines → productId + allocations.lot; Order → customerId → sổ công nợ; Delivery → order; requests → requestId/orderId. Sổ nợ có các điều chỉnh domain, không bằng riêng tổng các đơn trên một trang.

## Ma trận CRUD đích (chưa mở ghi)

| Đối tượng | Tạo/sửa | Loại bỏ/khôi phục |
| --- | --- | --- |
| Danh mục Product | Patch allowlist; đổi SKU/đơn vị cần dependency check | Soft-delete/ẩn; hard-delete chỉ nháp không lịch sử + đồng bộ tương thích |
| Lot/phiếu nhập/stockMove | Command điều chỉnh, phân bổ lô và cost theo domain | Giao dịch bù, không xóa move để làm khớp tồn |
| Order/lines | Correction/replacement có liên kết và snapshot mới | Hủy/trả theo nghiệp vụ; không xóa chứng từ cần lưu |
| Payment/công nợ | Correct/void + audit và số dư nhất quán | Hoàn tác có revision; không xóa lịch sử thu |
| Customer | Sửa/gộp với toàn bộ đơn/nợ/phân bổ thu | Ngừng dùng; hard-delete chỉ khi không dependency |
| Supplier | Hiện là chuỗi Product, chưa tự tạo model mới | Cần thiết kế nếu có sổ nhà cung cấp |
| Delivery | Command chỉnh thông tin/trạng thái, kiểm tra order | Hủy/điều chỉnh giữ lịch sử |
| Profile/Auth/payroll | Server-only system permission; lương theo chứng từ | Khóa/thu hồi; không lộ password/token |
| Audit/request | Append-only, idempotency index | Không xóa/sửa qua console |
| Backup/job | Immutable manifest/checksum + checkpoint/CAS | Retention/undo được duyệt, không ghi đè giao dịch mới |

Nguồn: `lib/domain/shop.dart` (`Product`, `CartLine`, `ShopData`), `unit_rules.dart`, `firestore_repository.dart`, `store_profile.dart`, `data_generation.dart`. Không có migration mới. Hard-delete chưa an toàn: `_read` ghép delta vào checkpoint, document biến mất không tự xóa khỏi checkpoint; phải chốt tombstone/change-feed và nâng client trước.
