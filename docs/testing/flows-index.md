# Chỉ mục tổng hợp luồng nghiệp vụ Meta Gym (`flows-index.md`)

- **Repository:** `MetaGym-cleanup` (nhánh `codex/develop-cleanup`, nền `5d0e8bbf6d2588a69b71610cbb85bf46dd298304`)
- **Phạm vi vai trò chính thức:** Chỉ gồm **Admin, Coach, Member**. Đã loại hoàn toàn vai trò `Staff` (`#/admin/staff`) và trang UI Kit nội bộ (`#/admin/design`) khỏi danh sách luồng kiểm thử.
- **Tài liệu nguồn (giữ nguyên, không sửa):**
  - Member: [flows-member.md](flows-member.md) (`MEM-001` – `MEM-027`)
  - Coach: [flows-coach.md](flows-coach.md) (`COA-001` – `COA-020`)
  - Admin Web: [flows-admin.md](flows-admin.md) (`ADM-001` – `ADM-025`)

## 1. Tổng quan số luồng cần kiểm thử & quy tắc đếm

- **Tổng số luồng theo vai trò (chưa loại trùng):** **`72` luồng** (`27` Member + `20` Coach + `25` Admin).
- **Tổng số nghiệp vụ duy nhất sau đối chiếu/loại trùng:** **`69` nghiệp vụ (`BIZ-001` – `BIZ-069`)** (gộp đúng **`3` cặp** thật sự trùng mục tiêu, màn hình/API lõi & kết quả kiểm chứng; **`66` ID vai trò còn lại ánh xạ 1–1**).
- **Quy tắc đếm & loại trùng:**
  1. **Chỉ gộp khi cùng mục tiêu, cùng màn hình/API lõi và cùng kết quả kiểm chứng thực sự trùng** — không bỏ bất kỳ bước kiểm tra riêng nào của vai trò.
  2. **Không tự động gộp theo mã `SHARED-*`:** các luồng đối ứng 2 đầu (Coach soạn/xuất bản vs Member xem; Member đặt lịch vs Coach thiết lập/duyệt vs Admin giám sát; Admin CRUD gói/voucher vs Member mua) hoặc khác nền tảng/guard (`Auth` Flutter Member vs `Auth` Flutter Coach vs `Auth` Vite Admin Web) đều giữ tách riêng.
  3. **Tách số luồng khỏi số test case:** tổng số bài kiểm thử tự động (`Flutter`, `Admin Web`, `Backend PG`) **không** được cộng vào `72` hay `69`.
  4. **Mỗi ID trong `72` ID vai trò xuất hiện đúng một lần** trong bảng ánh xạ mục 4.

### 1.1. Tổng hợp theo vai trò

| Vai trò | Tài liệu nguồn | Số luồng theo vai trò | `P0` | `P1` | `P2` | Đạt (QA cục bộ) | Đạt một phần (Chặn tích hợp thật) | Chỉ có Mock/PG cục bộ | Chặn (Thiếu hạ tầng) |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| **Member** | [flows-member.md](flows-member.md) | **27** | 9 | 16 | 2 | 3 | 8 | 13 | 3 |
| **Coach** | [flows-coach.md](flows-coach.md) | **20** | 10 | 8 | 2 | 4 | 6 | 8 | 2 |
| **Admin** | [flows-admin.md](flows-admin.md) | **25** | 12 | 9 | 4 | 2 | 3 | 19 | 1 |
| **Tổng theo vai trò (chưa loại trùng)** | 3 tài liệu | **72** | **31** | **33** | **8** | **9** | **17** | **40** | **6** |
| **Tổng nghiệp vụ sau loại trùng (`BIZ-001`–`BIZ-069`)** | Giảm **`3`** cặp trùng | **69** | **30** | **33** | **6** | **9** | **16** | **39** | **5** |

*(Ghi chú quy tắc khi gộp 2 ID khác mức ưu tiên: ở `BIZ-007` = `MEM-007` (`P1`) + `COA-004` (`P2`), giữ mức ưu tiên cao hơn là **`P1`**.)*

### 1.2. Tổng hợp theo ưu tiên & trạng thái

| Chiều phân loại | Giá trị | Trên `72` luồng vai trò | Trên `69` nghiệp vụ sau loại trùng | Chênh lệch |
|---|---|---:|---:|---:|
| **Ưu tiên** | `P0` | 31 | 30 | -1 (`BIZ-025`: `MEM-025` + `COA-018`) |
| **Ưu tiên** | `P1` | 33 | 33 | 0 |
| **Ưu tiên** | `P2` | 8 | 6 | -2 (`BIZ-007` giữ `P1`; `BIZ-026` gộp `P2`) |
| **Trạng thái** | `Đạt (QA cục bộ)` | 9 | 9 | 0 |
| **Trạng thái** | `Đạt một phần (Chặn tích hợp thật)` | 17 | 16 | -1 (`BIZ-025`) |
| **Trạng thái** | `Chỉ có Mock/PG cục bộ` | 40 | 39 | -1 (`BIZ-007`) |
| **Trạng thái** | `Chặn (Thiếu hạ tầng)` | 6 | 5 | -1 (`BIZ-026`) |

## 2. Giới hạn `AG-08`, lỗi `MEM-010` & các tích hợp còn bị chặn

### 2.1. Giới hạn phạm vi `AG-08` (Admin Web)
- Bằng chứng QA trình duyệt thật ở Vòng 3 (báo cáo QA ngoài Git: vòng 3 Antigravity, kiểm tra web AG-08) và kiểm thử/build vòng `6B` (báo cáo QA ngoài Git: `round6/6B`: `78/78` bài unit/UI + Vite build) **chỉ xác nhận** đăng nhập Admin Web (`ADM-001` / `BIZ-045`) và Dashboard KPI/biểu đồ (`ADM-003` / `BIZ-047`).
- **Không suy rộng** kết quả `AG-08` sang **23** luồng quản trị CRUD, đối soát, chuyển Coach, tranh chấp D5, sự cố D1/D2, hoàn tiền mô phỏng D3 hay nhật ký hệ thống còn lại (`ADM-002`, `ADM-004`–`ADM-025`).

### 2.2. MEM-010 (BIZ-010) sau vòng 11
1. **Đã sửa lỗi xác minh thanh toán bị ẩn sau khi tải lại danh sách** ở vòng 11. Kiểm thử cục bộ xác nhận thử lại đúng giao dịch và xóa lỗi khi đổi tài khoản. AG-07 vẫn cần sandbox thật.
2. **Hiển thị chuỗi thô `'EXPIRED'` trong `Payment.statusLabel`:** `mobile-app/lib/features/membership/domain/membership_models.dart` chỉ ánh xạ `PENDING`, `SUCCESS`, `FAILED`, `CANCELLED`. Nếu máy chủ trả `'EXPIRED'`, giao diện sẽ hiển thị nguyên văn `'EXPIRED'`.
- Bằng chứng: `mobile-app/test/features/membership/payment_status_return_regression_test.dart`, báo cáo QA ngoài Git: `round8/8D2`, cập nhật vòng 11A.

### 2.3. Các tích hợp thật còn bị chặn (theo báo cáo QA ngoài Git: `round8/8B`)

| Hạng mục | Hạ tầng còn thiếu | Luồng `BIZ-xxx` / ID vai trò bị ảnh hưởng | Ghi chú phân biệt Mock vs Thật |
|---|---|---|---|
| **AG-01 / AG-02** (P0) | URL staging HTTPS, tài khoản staging & thiết bị Android vật lý | `BIZ-001` (`MEM-001`), `BIZ-002` (`MEM-002`), `BIZ-028` (`COA-001`), `BIZ-045` (`ADM-001`) | Test router `8A` đã khóa tự động cục bộ nhưng không thay thế runtime Android thật. |
| **AG-05** (P0) | Khóa AI provider thử (`GEMINI_API_KEY`, `OPENAI_API_KEY`, `GROQ_API_KEY`) | `BIZ-027` (`MEM-027`), `BIZ-041` (`COA-015`), `BIZ-042` (`COA-016`), `BIZ-044` (`COA-020`) | Test widget `8C1`/`8C2` dùng fake cục bộ — **không** đánh dấu `AG-05` đạt. |
| **AG-06** (P0) | Supabase Realtime thử (`SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY`, `SUPABASE_REALTIME_JWT_SECRET`) & 2 thiết bị vật lý | `BIZ-025` (`MEM-025` + `COA-018`), `BIZ-016` (`MEM-016`), `BIZ-038` (`COA-012`) | Giả lập `8D1` **không** thay thế đồng bộ Supabase Realtime thật. |
| **AG-07** (P0) | Sandbox thanh toán thật (VNPay / MoMo / ZaloPay / VietQR + webhook SePay) | `BIZ-010` (`MEM-010`), `BIZ-011` (`MEM-011`), `BIZ-012` (`MEM-012`), `BIZ-013` (`MEM-013`), `BIZ-056` (`ADM-012`), `BIZ-060` (`ADM-016`) | Kiểm thử cục bộ `8D2` **không** thay thế giao dịch sandbox thật. |
| **AG-12** (P1) | Thiết bị camera/quầy Face ID, `FACE_ID_ENCRYPTION_KEY`, `LIVEKIT_*`/`CALL_TOKEN_SERVICE_*`, `google-services.json`/`FCM_*`, `SUPABASE_STORAGE_*` (`#364`), SMTP | `BIZ-005` (`MEM-005`), `BIZ-008` (`MEM-008`), `BIZ-019` (`MEM-019`), `BIZ-024` (`MEM-024`), `BIZ-026` (`MEM-026` + `COA-019`), `BIZ-031` (`COA-005`), `BIZ-036` (`COA-010`), `BIZ-048` (`ADM-004`), `BIZ-057` (`ADM-013`), `BIZ-064` (`ADM-020`), `BIZ-066` (`ADM-022`) | Đã có unit/PG test cục bộ; bài `#364` Storage đang bỏ qua. |

### 2.4. Phạm vi đã loại trừ khỏi kiểm thử
- **`#/admin/staff`** (`admin-web/src/pages/staff.js`) — loại do phạm vi chính thức chỉ gồm **Admin, Coach, Member**.
- **`#/admin/design`** (`admin-web/src/pages/design-system.js`) — trang UI Kit nội bộ, không phải nghiệp vụ vận hành.

## 3. Giải trình 3 cặp gộp hợp lệ & các nhóm `SHARED-*` giữ tách

### 3.1. Chỉ 3 cặp gộp hợp lệ (`72 → 69`)

| Mã `BIZ` | ID vai trò gộp | Liên kết tài liệu | Lý do gộp | Kiểm tra riêng vai trò vẫn giữ nguyên |
|---|---|---|---|---|
| **BIZ-007** | `MEM-007` + `COA-004` | [flows-member.md](flows-member.md), [flows-coach.md](flows-coach.md) | Cùng mục tiêu tra cứu phòng gym, thiết bị & thư viện bài tập chỉ đọc; dùng chung 3 màn `GymEquipmentPage`/`EquipmentDetailPage`/`ExerciseLibraryPage` và cùng 3 API `GET /gym-profile`, `/equipment`, `/exercises`. | Kiểm tra route prefix `/member/features/gym` vs `/coach/features/gym`; giữ mức ưu tiên cao hơn (`P1`). |
| **BIZ-025** | `MEM-025` + `COA-018` | [flows-member.md](flows-member.md), [flows-coach.md](flows-coach.md) | Cùng mục tiêu nhắn tin 1:1 realtime giữa cặp Member–Coach; dùng chung `ConversationsPage`/`ChatDetailPage`, `MessagingSessionCache`, cùng API `/conversations` & Supabase Realtime, cùng bộ test hồi quy `8D1`. | Vẫn kiểm tra cả cờ `coachMode: true`, route `/coach/features/messages` vs `/member/features/messages`, cách ly 2 Coach và đổi phiên hai chiều. |
| **BIZ-026** | `MEM-026` + `COA-019` | [flows-member.md](flows-member.md), [flows-coach.md](flows-coach.md) | Cùng mục tiêu cuộc gọi thoại/video 1:1 qua LiveKit; dùng chung `CallsPage`/`LiveCallPage`, cùng API `/calls`, `/calls/incoming` và cùng điều kiện hạ tầng LiveKit (`AG-12`). | Vẫn kiểm tra cả cờ `coachMode: true`, route `/coach/features/calls` vs `/member/features/calls` và chiều gọi đi/đến hai bên. |

### 3.2. Các nhóm `SHARED-*` không tự động gộp (giữ tách để không mất bước riêng)

| Mã `SHARED-*` | Lý do giữ tách |
|---|---|
| `SHARED-AUTH` | Khác vai trò, khác route guard (`/member/test-flows`, `/coach/test-flows`, `#/admin/login` + màn chặn Flutter `/admin`), khác luồng đăng ký Member (`MEM-001`) và xuất bản chính sách (`ADM-024`). |
| `SHARED-PROFILE` | Member có hồ sơ tập luyện (`MEM-004`), Coach có hồ sơ chuyên môn/chứng chỉ (`COA-002`), Admin đổi mật khẩu thu hồi phiên (`ADM-002`). |
| `SHARED-NOTIF` | Danh sách `_memberAllowedRoutes` (`MEM-008`) khác `_coachAllowedRoutes` (`COA-005`) và hoàn toàn khác luồng phát Broadcast của Admin (`ADM-004`). |
| `SHARED-COACHING` | Tách rõ các bước đối ứng: Member tìm/giữ chỗ/khai báo sức khỏe/đồng ý outcome (`MEM-013`–`MEM-015`) vs Coach duyệt/quản lý/xem gói/kết thúc sớm/tạo outcome (`COA-006`–`COA-010`) vs Admin khóa D1/chuyển D2/tranh chấp D5 (`ADM-006`, `ADM-008`–`ADM-010`, `ADM-015`). |
| `SHARED-BOOKINGS` | Member đặt/dời/hủy (`MEM-016`) vs Coach mở `work-slots`/`blocks` (`COA-011`) & hoàn thành/hủy buổi (`COA-012`) vs Admin xem tổng hợp ca trực (`ADM-007`). |
| `SHARED-WEEKLY-PLANS` | Member chỉ đọc bản xuất bản & ghi ăn uống (`MEM-017`, `MEM-020`) vs Coach soạn/lưu nháp/xem trước/xuất bản (`COA-013`, `COA-014`) vs Admin quản trị danh mục thực phẩm (`ADM-018`). |
| `SHARED-PROGRESS` | Member ghi/xem tiến độ, số đo, ảnh (`MEM-021`, `MEM-023`, `MEM-024`) vs Coach chỉ đọc học viên được phân công & bình luận (`COA-017`). |
| `SHARED-AI-CHAT` | Trợ lý AI hỏi đáp cá nhân & nhập giáo án Member (`MEM-027`) khác ngữ cảnh làm rõ yêu cầu & dữ liệu học viên của Coach (`COA-020`). |
| `SHARED-ADMIN-REF` | Hành động quản trị backoffice (khóa tài khoản, thu tại quầy/đảo D6, hoàn tiền D3, Face check-in quầy, CRUD gói/voucher, audit T18) khác hoàn toàn luồng sử dụng phía Member. |

## 4. Bảng ánh xạ đầy đủ 72 ID vai trò → 69 nghiệp vụ duy nhất (`BIZ-001` – `BIZ-069`)

| Mã `BIZ` | ID vai trò ánh xạ | Tài liệu nguồn | Tên nghiệp vụ | Ưu tiên | Trạng thái | Gộp / Lý do |
|---|---|---|---|---|---|---|
| **BIZ-001** | `MEM-001` | [flows-member.md](flows-member.md) | Đăng ký tài khoản Member & điều khoản | P0 | Chỉ có Mock/PG cục bộ | Riêng (1–1) |
| **BIZ-002** | `MEM-002` | [flows-member.md](flows-member.md) | Đăng nhập, khôi phục phiên, đăng xuất & chặn vai trò/Workbench (Member) | P0 | Đạt một phần (Chặn tích hợp thật) | Riêng (1–1) — khác guard vai trò |
| **BIZ-003** | `MEM-003` | [flows-member.md](flows-member.md) | Quên mật khẩu & đặt lại mật khẩu (Member) | P1 | Chỉ có Mock/PG cục bộ | Riêng (1–1) |
| **BIZ-004** | `MEM-004` | [flows-member.md](flows-member.md) | Hồ sơ cá nhân, đổi mật khẩu, ảnh đại diện & giao diện (Member) | P1 | Chỉ có Mock/PG cục bộ | Riêng (1–1) — có hồ sơ tập luyện riêng |
| **BIZ-005** | `MEM-005` | [flows-member.md](flows-member.md) | Cài đặt & đăng ký Face ID | P1 | Chặn (Thiếu hạ tầng) | Riêng (1–1) |
| **BIZ-006** | `MEM-006` | [flows-member.md](flows-member.md) | Trang chủ Member (Dashboard & Tin tức) | P1 | Chỉ có Mock/PG cục bộ | Riêng (1–1) |
| **BIZ-007** | `MEM-007`, `COA-004` | [flows-member.md](flows-member.md), [flows-coach.md](flows-coach.md) | Phòng gym, thiết bị & thư viện bài tập (chỉ đọc trên app) | P1 | Chỉ có Mock/PG cục bộ | **Gộp (2→1):** cùng màn hình & API đọc catalog; giữ ưu tiên `P1` |
| **BIZ-008** | `MEM-008` | [flows-member.md](flows-member.md) | Trung tâm thông báo, tùy chọn & điều hướng deep-link (Member) | P1 | Đạt một phần (Chặn tích hợp thật) | Riêng (1–1) — `_memberAllowedRoutes` |
| **BIZ-009** | `MEM-009` | [flows-member.md](flows-member.md) | Xem gói tập Gym, thẻ NFC & trạng thái hội viên | P0 | Đạt một phần (Chặn tích hợp thật) | Riêng (1–1) |
| **BIZ-010** | `MEM-010` | [flows-member.md](flows-member.md) | Mua/gia hạn gói tập, VietQR/online, app-return & đối soát | P0 | Đạt một phần (Chặn tích hợp thật) | Riêng (1–1) — đã kiểm tra lại lỗi xác minh cục bộ |
| **BIZ-011** | `MEM-011` | [flows-member.md](flows-member.md) | Lịch sử thanh toán & chi tiết giao dịch | P1 | Chỉ có Mock/PG cục bộ | Riêng (1–1) |
| **BIZ-012** | `MEM-012` | [flows-member.md](flows-member.md) | Điểm thưởng Meta Points, đổi quà & áp dụng voucher | P1 | Chỉ có Mock/PG cục bộ | Riêng (1–1) |
| **BIZ-013** | `MEM-013` | [flows-member.md](flows-member.md) | Khám phá Coach, xem hồ sơ, gói PT & giữ chỗ/mua gói Coach | P0 | Đạt một phần (Chặn tích hợp thật) | Riêng (1–1) |
| **BIZ-014** | `MEM-014` | [flows-member.md](flows-member.md) | Khai báo sức khỏe & theo dõi Coach của tôi / yêu cầu ghép Coach | P1 | Chỉ có Mock/PG cục bộ | Riêng (1–1) |
| **BIZ-015** | `MEM-015` | [flows-member.md](flows-member.md) | Kết thúc sớm, khóa Coach & đồng ý chia sẻ thành tựu (Member) | P1 | Chỉ có Mock/PG cục bộ | Riêng (1–1) |
| **BIZ-016** | `MEM-016` | [flows-member.md](flows-member.md) | Đặt lịch tập 1:1 với Coach, dời lịch, hủy & lịch sử buổi (Member) | P0 | Đạt (QA cục bộ) | Riêng (1–1) |
| **BIZ-017** | `MEM-017` | [flows-member.md](flows-member.md) | Xem giáo án tập luyện tuần do Coach xuất bản | P0 | Đạt (QA cục bộ) | Riêng (1–1) |
| **BIZ-018** | `MEM-018` | [flows-member.md](flows-member.md) | Tự lập lịch tập cá nhân (Self-training) | P2 | Chỉ có Mock/PG cục bộ | Riêng (1–1) |
| **BIZ-019** | `MEM-019` | [flows-member.md](flows-member.md) | Điểm danh phòng gym (check-in thường & Face check-in phía Member) | P1 | Đạt một phần (Chặn tích hợp thật) | Riêng (1–1) |
| **BIZ-020** | `MEM-020` | [flows-member.md](flows-member.md) | Xem thực đơn dinh dưỡng tuần & ghi nhật ký ăn uống | P0 | Đạt (QA cục bộ) | Riêng (1–1) |
| **BIZ-021** | `MEM-021` | [flows-member.md](flows-member.md) | Tổng quan tiến độ & bình luận phản hồi (Member) | P1 | Chỉ có Mock/PG cục bộ | Riêng (1–1) |
| **BIZ-022** | `MEM-022` | [flows-member.md](flows-member.md) | Nhật ký cá nhân riêng tư (Private Journal) | P1 | Chỉ có Mock/PG cục bộ | Riêng (1–1) — bất biến riêng tư T18 |
| **BIZ-023** | `MEM-023` | [flows-member.md](flows-member.md) | Số đo cơ thể & biểu đồ theo dõi (Member) | P1 | Chỉ có Mock/PG cục bộ | Riêng (1–1) |
| **BIZ-024** | `MEM-024` | [flows-member.md](flows-member.md) | Ảnh tiến trình (tải lên / xem / xóa) | P1 | Đạt một phần (Chặn tích hợp thật) | Riêng (1–1) |
| **BIZ-025** | `MEM-025`, `COA-018` | [flows-member.md](flows-member.md), [flows-coach.md](flows-coach.md) | Nhắn tin 1:1 Member–Coach (Realtime, ảnh, đã đọc, đổi phiên — `AG-06`) | P0 | Đạt một phần (Chặn tích hợp thật) | **Gộp (2→1):** cùng màn hình, cache phiên, API & Realtime |
| **BIZ-026** | `MEM-026`, `COA-019` | [flows-member.md](flows-member.md), [flows-coach.md](flows-coach.md) | Cuộc gọi thoại/video Member–Coach (LiveKit — `AG-12`) | P2 | Chặn (Thiếu hạ tầng) | **Gộp (2→1):** cùng màn hình, API & hạ tầng LiveKit |
| **BIZ-027** | `MEM-027` | [flows-member.md](flows-member.md) | Trợ lý AI cá nhân cho Member (hỏi đáp, nguồn web, nhập giáo án) | P1 | Chặn (Thiếu hạ tầng) | Riêng (1–1) |
| **BIZ-028** | `COA-001` | [flows-coach.md](flows-coach.md) | Đăng nhập, khôi phục phiên, quên mật khẩu, đăng xuất & chặn vai trò/Workbench (Coach) | P0 | Đạt một phần (Chặn tích hợp thật) | Riêng (1–1) — khác guard vai trò |
| **BIZ-029** | `COA-002` | [flows-coach.md](flows-coach.md) | Hồ sơ tài khoản & hồ sơ chuyên môn Coach | P1 | Chỉ có Mock/PG cục bộ | Riêng (1–1) — có hồ sơ chuyên môn riêng |
| **BIZ-030** | `COA-003` | [flows-coach.md](flows-coach.md) | Trang chủ Coach (Dashboard, ca dạy hôm nay & công suất học viên) | P1 | Chỉ có Mock/PG cục bộ | Riêng (1–1) |
| **BIZ-031** | `COA-005` | [flows-coach.md](flows-coach.md) | Trung tâm thông báo Coach & điều hướng deep-link | P1 | Đạt một phần (Chặn tích hợp thật) | Riêng (1–1) — `_coachAllowedRoutes` |
| **BIZ-032** | `COA-006` | [flows-coach.md](flows-coach.md) | Xem, duyệt hoặc từ chối yêu cầu ghép Coach | P0 | Chỉ có Mock/PG cục bộ | Riêng (1–1) |
| **BIZ-033** | `COA-007` | [flows-coach.md](flows-coach.md) | Quản lý danh sách học viên & hồ sơ chi tiết học viên | P0 | Đạt (QA cục bộ) | Riêng (1–1) |
| **BIZ-034** | `COA-008` | [flows-coach.md](flows-coach.md) | Xem danh sách gói PT của chính Coach | P1 | Chỉ có Mock/PG cục bộ | Riêng (1–1) |
| **BIZ-035** | `COA-009` | [flows-coach.md](flows-coach.md) | Yêu cầu kết thúc sớm quan hệ huấn luyện (Coach) | P1 | Chỉ có Mock/PG cục bộ | Riêng (1–1) |
| **BIZ-036** | `COA-010` | [flows-coach.md](flows-coach.md) | Tạo, quản lý ảnh trước/sau & xóa hồ sơ thành tựu (Outcome) | P1 | Chỉ có Mock/PG cục bộ | Riêng (1–1) |
| **BIZ-037** | `COA-011` | [flows-coach.md](flows-coach.md) | Thiết lập lịch làm việc tuần & chặn khung giờ nghỉ | P0 | Đạt (QA cục bộ) | Riêng (1–1) |
| **BIZ-038** | `COA-012` | [flows-coach.md](flows-coach.md) | Quản lý buổi tập 1:1, hoàn thành/hủy & lịch sử buổi (Coach) | P0 | Đạt một phần (Chặn tích hợp thật) | Riêng (1–1) |
| **BIZ-039** | `COA-013` | [flows-coach.md](flows-coach.md) | Tạo, sửa, lưu nháp, xem trước & xuất bản giáo án tập luyện tuần (`AG-04`) | P0 | Đạt (QA cục bộ) | Riêng (1–1) |
| **BIZ-040** | `COA-014` | [flows-coach.md](flows-coach.md) | Tạo, sửa khẩu phần, lưu nháp, xem trước & xuất bản thực đơn tuần (`AG-04`) | P0 | Đạt (QA cục bộ) | Riêng (1–1) |
| **BIZ-041** | `COA-015` | [flows-coach.md](flows-coach.md) | Coach AI giáo án tập luyện — tạo/sửa/lưu nháp không gửi/gửi (`AG-05`) | P0 | Đạt một phần (Chặn tích hợp thật) | Riêng (1–1) |
| **BIZ-042** | `COA-016` | [flows-coach.md](flows-coach.md) | Coach AI thực đơn dinh dưỡng — tạo/sửa khẩu phần/lưu nháp/gửi (`AG-05`) | P0 | Đạt một phần (Chặn tích hợp thật) | Riêng (1–1) |
| **BIZ-043** | `COA-017` | [flows-coach.md](flows-coach.md) | Xem tiến độ, số đo, ảnh tiến trình học viên & bình luận (Coach) | P1 | Chỉ có Mock/PG cục bộ | Riêng (1–1) |
| **BIZ-044** | `COA-020` | [flows-coach.md](flows-coach.md) | Trợ lý AI hỏi đáp & làm rõ yêu cầu cho Coach (`AG-05`) | P1 | Chặn (Thiếu hạ tầng) | Riêng (1–1) |
| **BIZ-045** | `ADM-001` | [flows-admin.md](flows-admin.md) | Đăng nhập, khôi phục phiên, xử lý `401`, đăng xuất Admin Web & chặn trên Mobile | P0 | Đạt (QA cục bộ) | Riêng (1–1) — khác nền tảng Web Admin |
| **BIZ-046** | `ADM-002` | [flows-admin.md](flows-admin.md) | Hồ sơ Quản trị viên & đổi mật khẩu thu hồi phiên cũ | P1 | Chỉ có Mock/PG cục bộ | Riêng (1–1) |
| **BIZ-047** | `ADM-003` | [flows-admin.md](flows-admin.md) | Tổng quan vận hành — Dashboard KPI, cảnh báo & so sánh kỳ (`AG-08`) | P0 | Đạt (QA cục bộ) | Riêng (1–1) — chỉ Dashboard |
| **BIZ-048** | `ADM-004` | [flows-admin.md](flows-admin.md) | Thông báo vận hành & phát thông báo Broadcast | P1 | Đạt một phần (Chặn tích hợp thật) | Riêng (1–1) |
| **BIZ-049** | `ADM-005` | [flows-admin.md](flows-admin.md) | Quản lý tài khoản Hội viên, gói Gym, mật khẩu tạm, khóa/mở & mẫu Face ID | P0 | Chỉ có Mock/PG cục bộ | Riêng (1–1) |
| **BIZ-050** | `ADM-006` | [flows-admin.md](flows-admin.md) | Quản lý tài khoản Huấn luyện viên, trần 8 suất, mật khẩu tạm & khóa D1 | P0 | Chỉ có Mock/PG cục bộ | Riêng (1–1) |
| **BIZ-051** | `ADM-007` | [flows-admin.md](flows-admin.md) | Lịch làm việc & ca trực Coach tổng hợp (Ngày/Tuần/Tháng) | P1 | Chỉ có Mock/PG cục bộ | Riêng (1–1) |
| **BIZ-052** | `ADM-008` | [flows-admin.md](flows-admin.md) | Quản lý quan hệ Hội viên–Coach & lịch sử chuyển Coach | P0 | Chỉ có Mock/PG cục bộ | Riêng (1–1) |
| **BIZ-053** | `ADM-009` | [flows-admin.md](flows-admin.md) | Xử lý kết thúc sớm & phân xử tranh chấp quá 72h (D5) | P0 | Chỉ có Mock/PG cục bộ | Riêng (1–1) |
| **BIZ-054** | `ADM-010` | [flows-admin.md](flows-admin.md) | Xử lý sự cố khóa Coach (`COACH_LOCKED` — D1/D2) & chuyển Coach cộng bù | P0 | Chỉ có Mock/PG cục bộ | Riêng (1–1) |
| **BIZ-055** | `ADM-011` | [flows-admin.md](flows-admin.md) | Tạo & đối soát hoàn tiền mô phỏng gói Coach (D3) | P0 | Chỉ có Mock/PG cục bộ | Riêng (1–1) |
| **BIZ-056** | `ADM-012` | [flows-admin.md](flows-admin.md) | Thu tiền gói Gym tại quầy, lịch sử giao dịch & đảo giao dịch (D6) | P0 | Chỉ có Mock/PG cục bộ | Riêng (1–1) |
| **BIZ-057** | `ADM-013` | [flows-admin.md](flows-admin.md) | Điểm danh Face ID liên tục tại quầy & xoay mã check-in (`AG-12`) | P1 | Chặn (Thiếu hạ tầng) | Riêng (1–1) |
| **BIZ-058** | `ADM-014` | [flows-admin.md](flows-admin.md) | Quản trị danh mục Gói Gym (giá, thời hạn, đợt bán, ảnh thẻ 2 mặt) | P0 | Chỉ có Mock/PG cục bộ | Riêng (1–1) |
| **BIZ-059** | `ADM-015` | [flows-admin.md](flows-admin.md) | Quản trị danh mục Gói Coach & hội viên đang dùng gói Coach | P0 | Chỉ có Mock/PG cục bộ | Riêng (1–1) |
| **BIZ-060** | `ADM-016` | [flows-admin.md](flows-admin.md) | Quản trị Voucher khuyến mãi VND/%, điều kiện & banner WebP | P1 | Chỉ có Mock/PG cục bộ | Riêng (1–1) |
| **BIZ-061** | `ADM-017` | [flows-admin.md](flows-admin.md) | Quản trị Thiết bị phòng tập & Thư viện bài tập/video | P1 | Chỉ có Mock/PG cục bộ | Riêng (1–1) |
| **BIZ-062** | `ADM-018` | [flows-admin.md](flows-admin.md) | Quản trị danh mục Thực phẩm & kcal/100g | P1 | Chỉ có Mock/PG cục bộ | Riêng (1–1) |
| **BIZ-063** | `ADM-019` | [flows-admin.md](flows-admin.md) | Quản trị Tin tức, danh mục bài viết, tác giả & tin nổi bật | P2 | Chỉ có Mock/PG cục bộ | Riêng (1–1) |
| **BIZ-064** | `ADM-020` | [flows-admin.md](flows-admin.md) | Thư viện ảnh, bộ sưu tập, chỉnh sửa ảnh, xóa sạch & đồng bộ Supabase | P1 | Đạt một phần (Chặn tích hợp thật) | Riêng (1–1) |
| **BIZ-065** | `ADM-021` | [flows-admin.md](flows-admin.md) | Chia sẻ liên kết ảnh bảo mật & cấp khóa API tích hợp Media | P2 | Chỉ có Mock/PG cục bộ | Riêng (1–1) |
| **BIZ-066** | `ADM-022` | [flows-admin.md](flows-admin.md) | Thống kê lưu trữ, hạn mức, dọn tệp mồ côi & cấu hình Media/WebP/SMTP | P2 | Đạt một phần (Chặn tích hợp thật) | Riêng (1–1) |
| **BIZ-067** | `ADM-023` | [flows-admin.md](flows-admin.md) | Cập nhật Thông tin phòng gym công khai (ảnh bìa, mô tả, nội quy) | P2 | Chỉ có Mock/PG cục bộ | Riêng (1–1) |
| **BIZ-068** | `ADM-024` | [flows-admin.md](flows-admin.md) | Quản trị Thông tin hệ thống (chính sách, điều khoản, icon, thanh toán) | P1 | Chỉ có Mock/PG cục bộ | Riêng (1–1) |
| **BIZ-069** | `ADM-025` | [flows-admin.md](flows-admin.md) | Nhật ký hệ thống (Audit Logs) & bất biến quyền riêng tư (T18) | P0 | Chỉ có Mock/PG cục bộ | Riêng (1–1) |
