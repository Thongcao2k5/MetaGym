# Chuẩn bị phát hành Coach — 01/12/2026

Đã cấu hình trên dashboard, chưa push, merge hoặc kích hoạt deploy mới.
Source kiểm tra: `feature/mobile/coach-experience` tại `e3888ba`.

## Cập nhật theo quyết định của chủ dự án

Ngày 01/12/2026, theo yêu cầu giữ Render chạy nhánh dev, đã đổi nguồn Render
từ `main` về **`develop`** và xác minh dashboard hiển thị `develop`.
Không kích hoạt deploy thủ công. Sau yêu cầu tiếp theo, Cloudflare Web Admin
cũng đã được khôi phục về **`develop`**, dashboard xác nhận
`Production branch: develop`, tự động build khi có commit mới vẫn bật.
Các mục quy trình phát hành qua main bên dưới là phương án trước quyết định này:
workflow GitHub hiện vẫn chỉ gọi hook từ main và truyền SHA main, nên không dùng
workflow đó để phát hành develop trước khi điều chỉnh luồng CI cho phù hợp.

## Render — metagym-api

| Thiết lập | Trạng thái đã xác minh |
| --- | --- |
| Source branch | `develop` — đã khôi phục theo yêu cầu chủ dự án |
| Root Directory | Để trống |
| Build | `npm ci --prefix backend` |
| Start | `npm run start:render --prefix backend` |
| Auto-Deploy | `Off`; deploy thủ công develop sau review/CI |
| Health | `/api/v1/health` |
| NODE_ENV | `production`, giữ nguyên |
| CORS_ALLOWED_ORIGINS | `https://metagym-admin.pages.dev`, giữ nguyên |
| ENABLE_API_DOCS | Đã thêm `true` |
| TRUST_PROXY | Đã thêm `1` |
| ENABLE_DB_UI | Đã đổi `true` → `false` |

Các biến được lưu bằng **Save only**, chỉ áp dụng vào lần deploy tiếp theo.
`DATABASE_URL`, `JWT_SECRET`, `SUPABASE_URL`, `SUPABASE_SECRET_KEY`,
`SUPABASE_STORAGE_BUCKET` và ba biến FCM đã tồn tại; không đọc hoặc thay giá trị
secret. Việc có tên biến chưa chứng minh dịch vụ bên ngoài hoạt động đúng.

Không cần bật `ENABLE_COACH_WORKFLOWS`: Coach V2 không phụ thuộc cờ này;
middleware vẫn trả 410 cho các đường ghi V1 đã ngừng sử dụng.

Đã kiểm tra GitHub repository secret **RENDER_DEPLOY_HOOK_URL** tồn tại
(chỉ đọc tên và thời điểm cập nhật, chưa gọi hook).

## Cloudflare Pages — metagym-admin

- Production branch: `develop` (đã khôi phục theo yêu cầu), tự deploy khi có commit mới
  trên production branch vẫn bật. Các nhánh khác tiếp tục là preview.
- Root `admin-web`, build `npm run build`, output `dist`.
- Production `VITE_API_BASE_URL=https://metagym-api.onrender.com/api/v1`
  đã đúng nên giữ nguyên. Đây là giá trị lúc build, cần build mới để áp dụng
  thay đổi source. Không đưa secret backend vào biến `VITE_*`.
- Hook cũ `manual-develop` vẫn trỏ `develop`; không dùng hook đó để phát hành
  production theo quy trình mới.

Sau khi lưu cấu hình, bản live vẫn là backend `672839e` và Web Admin
`a1e283c`; không có deployment mới xuất hiện trong lần kiểm tra này.

## Triển khai develop để kiểm thử online

Theo quyết định của chủ dự án, cả Render và Cloudflare đều giữ nguồn
`develop`. Chưa phát hành lên `main` trong đợt này.

1. Push `feature/mobile/coach-experience`, mở PR vào `develop`.
2. Chờ CI và reviewer theo branch protection, squash merge PR.
3. Cloudflare tự build từ commit develop mới. Kiểm tra deployment SHA.
4. Render Auto-Deploy vẫn Off: deploy thủ công đúng commit develop đã merge;
   không chạy workflow gọi hook từ main cho đợt kiểm thử này.
5. Theo dõi migration 0047, Render Live và health; kiểm tra Swagger và các
   luồng Coach/Member/Admin trên API online. Không tạo thanh toán thật.

Backup mới và restore/upgrade thử đã đạt, xem
[biên bản kiểm chứng](production-backup-migration-check-2026-12-01.md).
Backup gồm public + metagym_ops, không gồm Auth/Storage/role/ACL. Không
chạy baseline lại; ledger production đã có 0001–0046 khớp checksum local.

LiveKit hai thiết bị, AI thật và FCM trên thiết bị thật vẫn được hoãn theo yêu
cầu trước đó; không coi các dịch vụ này đã nghiệm thu production.

## Kiểm chứng trong lần chuẩn bị

- Backend auth-config + docs routes: **7/7 passed**.
- Web Admin: **66/66 passed**.
- Web Admin production build với URL Render phía trên: **exit 0**.
  Vite còn cảnh báo bundle lớn hơn 500 kB; không làm build thất bại.
- Không chạy migration trên production hoặc gọi deploy hook.

Lưu ý workflow hiện chạy `npm test` trước migration và chưa đặt
`TEST_DATABASE_URL`, nên job đó không thay thế kết quả integration PostgreSQL
đã chạy trong CAPI-13. Khi review PR, cần đối chiếu bằng chứng regression
CAPI-13 cùng các thay đổi mới sau mốc đó.
