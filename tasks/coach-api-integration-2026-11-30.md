# Bàn giao Anti — hoàn thiện liên kết API cho role Coach

Mốc lập kế hoạch: 30/11/2026. Repo làm việc: `F:/MetaGym`; nhánh `feature/mobile/coach-experience`; nền đã review/merge `b7a63fe`. Đây là phần chi tiết bổ sung cho kế hoạch MVP hiện có, không thay thế các task cũ.

## Mục tiêu và phạm vi

Hoàn tất từng luồng Coach từ giao diện → API → DB → phía Member liên quan; có bằng chứng trên môi trường kiểm thử thật. Anti thực hiện các bước dưới đây theo thứ tự phụ thuộc, bàn giao Codex review tại các checkpoint. Không coi HTTP 200 với danh sách rỗng, widget test dùng adapter, hoặc GET lịch sử là bằng chứng luồng ghi/provider thật đã hoàn tất.

Giữ nguyên UI đã duyệt và các bản sửa R1–R3/RR1–RR2. Không tạo lại các API đang có chỉ vì chưa test được. Chỉ đề xuất endpoint mới khi có một thao tác sản phẩm đã được chốt nhưng không có contract hiện hữu đáp ứng, kèm bằng chứng và test trước/sau.

## 1. Hiện trạng đã có bằng chứng

- Local đã tích hợp Coach và UI Member ở `b7a63fe`; Flutter 466/466, analyze exit 0 (12 info), backend 120 pass/53 skip, APK debug đạt ở lượt merge. Đây là baseline, không phải kết quả của các task tương lai.
- Render: `https://metagym-api.onrender.com/api/v1`.
- Đã tạo qua Admin một Coach riêng: `coach.api.test.20261130@metagym.local`, tên `TEST Coach API 30-11`, ACTIVE, chưa có học viên. Thông tin đăng nhập nằm ngoài Git tại `C:/Users/thong/AppData/Local/MetaGym-api-review-20261130/coach-credentials-private.json`.
- Login đúng COACH; 18 GET trả 200, gồm roster, requests, training sessions, bookings, notifications, packages, profile/work slots, blocks, conversations, calls/incoming, AI, notification preferences và termination requests. Phần lớn danh sách rỗng.
- PUT lịch riêng tài khoản TEST đã đạt: payload sai trả 422; payload đúng trả 200; GET đọc lại khớp 6 ngày/24 khung. Lịch TEST hiện là thứ 2–7, các giờ 06:00, 07:30, 09:00, 10:30.
- App đã chạy trên emulator với Render và `ENABLE_LOCAL_DEMO=false`, nhưng chưa đăng nhập/điều hướng Coach bằng UI vì công cụ cửa sổ bị lỗi vùng chụp. Không ghi nhận UI Coach đã đạt.
- Bằng chứng gốc: `C:/Users/thong/AppData/Local/MetaGym-api-review-20261130/RESULTS.md` và các JSON kết quả bên cạnh. Không copy file mật khẩu/token vào repo.

## 2. Còn thiếu API nào?

### 2.1. Đã xác nhận thiếu hoặc không tương thích trên Render

| Method và endpoint | Local | Render đã gọi trực tiếp | Việc cần làm |
| --- | --- | --- | --- |
| GET `/coach-payment-holds/quote` | Đã có, app đã gọi | 422 VALIDATION_ERROR, thông báo mã giữ suất không hợp lệ | Đồng bộ đúng backend/route mới; quote phải được match trước `/:id` |
| GET `/loyalty/me` | Đã có | 404 | Đồng bộ router, schema và dữ liệu khởi tạo theo migration |
| GET `/loyalty/rewards` | Đã có | 404 | Như trên |
| GET `/loyalty/redemptions/me` | Đã có | 404 | Như trên |

Đây là contract Member mua gói PT/ưu đãi Coach, không phải bốn API quản trị dành riêng cho role Coach. Không gọi bằng token Coach rồi coi 403 đúng phân quyền là lỗi thiếu API.

Ba endpoint loyalty sau đã có trong source nhưng CHƯA được thử trên Render: GET `/loyalty/transactions/me`, POST `/loyalty/redemptions`, POST `/loyalty/redemptions/:redemptionId/use`. Sau đồng bộ phải kiểm tra cả sáu endpoint loyalty, không mặc định các thao tác ghi đã hoạt động.

Local `backend/docs/openapi.yaml` cũng chưa mô tả nhóm `/loyalty/*` trong lần đối chiếu này. Cần bổ sung tài liệu contract; source có router không có nghĩa Swagger đã đầy đủ. Spec Render có 248 paths, local 249; chênh lệch một path quote không phản ánh hết các route chưa được tài liệu hóa.

### 2.2. API đã có — cần kiểm tra luồng đầy đủ, chưa được kết luận là thiếu

Mọi path bên dưới tính từ `/api/v1`. `{id}` là placeholder, không gửi nguyên văn.

| Chức năng | Contract hiện có | Bằng chứng/thiếu hụt hiện tại |
| --- | --- | --- |
| Đăng nhập, hồ sơ Coach | POST `/auth/sessions`; GET/PATCH `/users/me`; POST/DELETE `/users/me/avatar`; PATCH `/users/me/password` | Login/GET đạt; sửa hồ sơ/avatar, đổi mật khẩu, token hết hạn chưa E2E |
| Trang chủ Coach | GET `/coaches/{coachId}`, `/coach/members`, `/coach/training-sessions`, `/coach-bookings`, `/coach-notifications`, `/coach-packages`, `/coaches/{coachId}/work-slots`, `/coach-bookings/blocks` | Đã nối và GET đạt; chưa kiểm chứng tổng hợp có dữ liệu/lỗi từng nguồn. Chưa có lý do bắt buộc tạo API dashboard mới |
| Học viên | GET `/coach/members`, `/coach/members/{memberId}` | GET danh sách rỗng đạt; chi tiết, lọc, điều hướng đúng học viên và quyền sở hữu chưa E2E |
| Yêu cầu Coach cũ nếu còn được sản phẩm dùng | GET `/coach/requests`, `/coach/requests/{id}`; PATCH `/coach/requests/{id}` | GET list đạt; write V1 có thể bị retire. Xác minh điểm vào UI trước khi quyết định hỗ trợ |
| Lịch làm việc | GET `/coaches/{coachId}/work-slots`; PUT `/coach/work-slots` | Read/write đạt với Coach TEST; thêm ca có commitments, xung đột và UI |
| Khung bận | GET/PUT `/coach-bookings/blocks` | GET đạt; bật/tắt, xung đột lịch hẹn, reload chưa thử |
| Buổi PT V2 | GET `/coach-bookings`; PATCH `/coach-bookings/{id}` với action CANCEL/COMPLETE/NO_SHOW; GET `/coach-entitlements` | List rỗng đạt; chưa đối chiếu trừ buổi, lịch sử, lặp request và đồng thời. RESCHEDULE là quyền Member theo source, không thêm quyền Coach tùy tiện |
| Giáo án V2 | GET `/coach/members/{memberId}/training-plans`, `/training-plans/{id}`; PUT `/coach/members/{memberId}/training-plans/current`; Member GET `/training-plans/me/active` | Đã nối. Runtime CoachTrainingApi lưu qua V2 current; cần test dữ liệu thật và Member nhận được |
| Thực đơn có cấu trúc | GET/PUT `/coach/meal-plans/{memberId}`; GET `/nutrition-foods`; Member GET `/meal-plans/me` | Đã nối qua MealPlansPage; chưa thử CRUD/reload với học viên và thực phẩm thật |
| Chấm dứt quan hệ sớm | POST `/relationships/{relationshipId}/early-termination-requests`; GET `/early-termination-requests/me`; PATCH `/early-termination-requests/{id}/respond` | GET rỗng đạt; vòng đời, quyền hai bên, hết hạn/tranh chấp chưa E2E |
| Thành quả và đồng ý công khai | GET/POST `/coach/members/{memberId}/outcomes`; DELETE `/coach/outcomes/{id}`; GET `/coaches/{coachId}/outcomes`; GET/PATCH `/member/coach-outcomes[/{id}]` theo method/source | Đã có; chưa test submit → Member consent → public → rút consent/ảnh |
| Tin nhắn và ảnh | GET/POST `/conversations`; GET/POST `/conversations/{id}/messages`; PATCH `/conversations/{id}/read-state`; POST `/media/images`; GET `/media/images/{id}/access-url` | Chỉ GET list đạt; chưa gửi/nhận/retry/upload/access control trên hai phiên |
| Cuộc gọi | GET/POST `/calls`; GET `/calls/incoming`, `/calls/{id}`; PATCH `/calls/{id}`; POST `/calls/{id}/access-tokens` | Chỉ GET list/incoming đạt; chưa chứng minh LiveKit, audio/video hoặc thu hồi quyền |
| AI | GET/POST `/ai-conversations`; GET/PATCH/DELETE `/ai-conversations/{id}`; GET/POST `/ai-conversations/{id}/messages` | GET list đạt; provider trả câu trả lời thật, retry/lỗi/giới hạn chưa thử |
| Thông báo | GET `/coach-notifications`; PATCH `/coach-notifications/{id}/read`; GET `/notifications`, `/notifications/unread-count`, `/notifications/preferences`; PATCH read/read-all; PUT preferences; POST/DELETE device-tokens | Các GET đạt; chưa thử trigger, đọc/unread, deep link, FCM foreground/background |
| Thiết bị, bài tập, thông tin Gym | GET `/equipment`, `/equipment/{id}`, `/exercises`, `/gym-profile` | Client đã có; cần kiểm tra dữ liệu, media và item bị ẩn trong ngữ cảnh Coach |

Các method/path đầy đủ lấy từ service tương ứng khi triển khai; dòng outcome/notifications viết gọn không phải contract để copy nguyên văn.

### 2.3. Không được coi là lỗi thiếu API

- Coach không được đọc nhật ký/biểu đồ cá nhân Member ngoài phạm vi được sản phẩm cho phép; 403 đúng quyền không được sửa bằng cách mở quyền.
- Danh sách rỗng của Coach mới là trạng thái hợp lệ, không dùng dữ liệu bịa để che trạng thái đó.
- `ENABLE_COACH_WORKFLOWS` chỉ điều khiển một số write V1; không bật đại trà để lách 410. Runtime V2 lưu current plan/structured meal plan đã tồn tại. Chốt xử lý DRAFT/publish hoặc request cũ nếu thực sự còn đường UI dùng chúng.
- Chưa gửi được ảnh/gọi/AI không tự động có nghĩa thiếu REST endpoint; còn phụ thuộc storage, quyền, LiveKit, FCM và AI provider.

## 3. Thứ tự triển khai cho Anti

Mỗi task có commit nhỏ nếu có sửa code; chỉ sửa phần có bằng chứng hỏng. Các task kiểm chứng có thể chỉ tạo báo cáo/test runner. Khi task chạm nhiều hơn một luồng độc lập, chia tiếp trước khi làm.

### CAPI-00 — Khóa baseline và bảng contract

Phụ thuộc: không. Phạm vi nhỏ, tài liệu và runner.

- Xác minh HEAD/dirty files; giữ nguyên `.gitkeep` và `google-services.json`, không reset/clean/stash bỏ quên hoặc chuyển về develop làm mất bản Coach đã merge.
- Tạo `tasks/evidence/coach-api-2026-11-30/api-matrix.md`: màn/CTA → method/path → service → handler → role → trạng thái quan hệ → expected/actual → bằng chứng.
- Đánh dấu riêng code có, runtime verified, unverified và confirmed gap; 18 GET đã đạt không được biến thành 18 luồng E2E đạt.

Nghiệm thu: mọi CTA Coach có đích rõ hoặc được ghi là chưa ánh xạ; có SHA baseline và danh sách thay đổi local. File chính: app_router.dart, meta_gym_app.dart, các service ở bảng trên.

### CAPI-01 — Dựng stack kiểm thử độc lập và chạy đúng bản backend

Phụ thuộc: 00. Tách DB dùng để chạy API có fixtures khỏi DB sạch dành cho integration suite.

- Dùng PostgreSQL 17 local/test DB riêng; khởi chạy backend đúng source b7a63fe hoặc commit sửa mới đã review. Flutter truyền API_BASE_URL tường minh và ENABLE_LOCAL_DEMO=false; không phụ thuộc default 10.0.2.2 khi nhắm Render/staging.
- Kiểm tra migration ledger trước khi migrate. DB mới chạy đủ 0001–0047; DB nâng cấp từ 0046 phải qua 0047. Nếu môi trường đã áp dụng bản 0047 khác checksum, không sửa SQL đã phát hành hoặc ledger âm thầm; thiết kế migration tiếp theo theo quy trình repo.
- Chạy schema assertions; kiểm kê sớm trạng thái đã cấu hình/chưa cấu hình của storage, LiveKit, AI và FCM (không in giá trị bí mật), ghi blocker để không chờ đến các task cuối mới phát hiện thiếu provider. Không thêm biến môi trường production, không bật MOCK/callback thanh toán cho Render chỉ để test.

Nghiệm thu: health/DB đạt, startup command và SHA được ghi, schema phù hợp code. File chính: backend/scripts/migrate.js, database/migrations, database/tests/schema_assertions.sql, ApiConfig và cấu hình chạy riêng; không commit secrets.

### CAPI-02 — Đồng bộ quote và loyalty, bổ sung OpenAPI

Phụ thuộc: 01. Đây là nhóm gap đã xác nhận, ưu tiên cao.

- Kiểm tra GET quote trước route `/:id`; số tiền và quyền đủ điều kiện theo server; không Gym ACTIVE không hứa giảm; thiếu quote/lỗi HTTP vẫn khóa checkout và có retry.
- Mount đúng loyalty router, chạy migration/dữ liệu theo source; bổ sung sáu contract loyalty còn thiếu trong OpenAPI, method/role/error schema khớp implementation. Kiểm tra GET transactions và POST redeem/use trên DB kiểm thử, không dùng ví người thật.
- Chạy hồi quy R1/R2/R3/RR1/RR2: pending giữ voucher kể cả qua hạn; hủy/fail giải phóng; consume nguyên tử; quote membership có minimum payment; snapshot giá Coach và refund từ tiền thực trả. Không làm lại client discount fallback.

Nghiệm thu: matrix local/staging trả contract đúng, docs route test bao phủ nhóm mới, regression đạt trên PostgreSQL thật. File chính: loyalty.routes.js, services/loyalty.js, coach-payment-holds.routes.js, openapi.yaml và các regression hiện có; Flutter chỉ sửa nếu test mới chứng minh lỗi.

### CAPI-03 — Tạo fixtures có vòng đời và kiểm tra đăng nhập Coach thật

Phụ thuộc: 02.

- Seed riêng trong môi trường test: Admin; Coach A/B; Member ACTIVE, PAUSED/hết Gym, ENDED, mới/chưa giáo án và tài khoản bị khóa. Thêm gói Gym/PT, entitlements ACTIVE/QUEUED/exhausted, bookings, tin nhắn và thông báo qua fixture có nhãn TEST.
- Tái sử dụng seed_coach_fullflow.js khi phù hợp; script hiện chỉ cho localhost, không bỏ guard để chạy vào Render. Không gán dữ liệu hội viên có sẵn cho Coach TEST hoặc fake thanh toán trên DB thật. Có manifest UUID và cách dọn chỉ dữ liệu thuộc test.
- Đăng nhập Coach trên emulator/thành công tới trang chủ, đúng role và base URL; chạy hai phiên Member/Coach. Nếu native window capture vẫn lỗi, dùng quy trình kiểm thử app được dự án hỗ trợ hoặc nhờ người dùng đưa cửa sổ về vùng hiển thị; không ghi UI pass từ login HTTP.

Nghiệm thu: có ảnh đăng nhập/trang chủ Coach và bằng chứng fixture; restart giữ session đúng, expired/disabled token bị chặn. File chính: seed/verify_coach_fullflow.js, test harness và auth/session nếu phát hiện regression.

**Checkpoint A — Codex review nền tảng:** bàn giao 00–03, route matrix, migration ledger/assertions và regression tài chính. Chưa deploy Render hoặc đổi môi trường production.

### CAPI-04 — Trang chủ và học viên, quyền sở hữu

Phụ thuộc: 03. File chính: coach_home_page.dart, coach_members_page.dart, coach_member_detail_page.dart, coach_members_service.dart.

- Dữ liệu tổng hợp, số học viên/giới hạn 8, lịch và badge đúng API/DB; không âm thầm biến lỗi nguồn thành dữ liệu rỗng/thành công. Loading/empty/error/retry được phân biệt.
- Từ roster mở đúng memberId; mở lịch, giáo án, thực đơn, chat giữ đúng học viên; refresh sau ghi không cần khởi động lại app.
- Coach B không đọc/sửa học viên của A; Member không gọi endpoint Coach; PAUSED/ENDED bị giới hạn đúng contract, lịch sử còn được đọc theo quyền.

Nghiệm thu: một luồng có dữ liệu + ca rỗng + lỗi mạng + các ca quyền có response và ảnh UI. Không tạo API dashboard mới nếu vấn đề chỉ là client chưa dùng nguồn có sẵn.

### CAPI-05 — Lịch và vòng đời buổi PT

Phụ thuộc: 04. Chia thành 05a lịch cố định/khung bận và 05b thao tác buổi PT; mỗi phần một commit nếu cần sửa.

- 05a: UI đọc/lưu lịch theo quy tắc 6 ngày, tối thiểu 4 khung 90 phút liên tiếp; bật/tắt block; timezone Asia/Ho_Chi_Minh; có commitments/xung đột thì giữ dữ liệu cũ và báo lỗi.
- 05b: COMPLETE, Coach CANCEL có lý do, NO_SHOW theo contract; test sát giờ, quá hạn, hết buổi và thao tác lặp/đồng thời. Phân biệt V2 booking với training-session V1 để không update nhầm bảng/ID.
- Đối chiếu remaining_sessions/charged_at, notifications, Member calendar và lịch sử; không trừ buổi hai lần. Không tự mở quyền RESCHEDULE cho Coach.

Nghiệm thu: API/DB và hai UI thống nhất sau reload. File chính: coach_schedule_management_pages.dart, coach_sessions_page.dart, coach-bookings.routes.js, coach-schedule.routes.js, coach-entitlements service và regression liên quan.

### CAPI-06 — Giáo án V2, Member nhận đúng bản đã lưu

Phụ thuộc: 04; có thể làm sau 05 theo thứ tự bàn giao.

- Mở danh sách/chi tiết đúng học viên, lấy bài tập từ catalog; lưu qua PUT current bằng CoachTrainingApi, đọc lại và Member GET active khớp ngày/bài/số hiệp/lần/thời lượng.
- Xác nhận rõ V2 current tạo/cập nhật ACTIVE; không ép chạy create/publish V1 để mô phỏng workflow khác. Nếu UI còn nút DRAFT/publish thực sự được dùng, ghi contract và xử lý nhất quán; không mở cờ legacy chỉ để tránh lỗi.
- Sửa lại plan, retry sau timeout/lỗi validation, PAUSED/ENDED/khác Coach bị chặn; không phá lịch sử phiên bản/Member privacy.

Nghiệm thu: Coach lưu → Member thấy → restart/reload vẫn đúng; có negative ownership test. File chính: coach_training_service.dart, coach_training_page.dart, coach_plan_form_page.dart, coach_plan_detail_page.dart, training.routes.js.

### CAPI-07 — Thực đơn có cấu trúc

Phụ thuộc: 04.

- Luồng chính dùng MealPlansPage + GET/PUT `/coach/meal-plans/:memberId`, không chuyển nhầm sang nutrition-guide V1; lấy thực phẩm thật và đúng kcal/grams/day/meal.
- Thêm/sửa/xóa một mục rồi lưu, đọc lại, Member xem được; thực phẩm đã ẩn/mất, payload sai, danh sách rỗng và lỗi lưu không làm mất bản server.
- ACTIVE được ghi; PAUSED/ENDED/khác Coach bị chặn theo contract; biểu đồ/tổng số không dùng fixture giả trong runtime.

Nghiệm thu: so sánh payload, DB, UI Coach và Member. File chính: meal_plans_page.dart, coach_nutrition_page.dart, structured-nutrition.routes.js, tests liên quan.

**Checkpoint B — Codex review nghiệp vụ chính:** bàn giao 04–07 với ít nhất một học viên xuyên suốt lịch → giáo án → thực đơn và đối chiếu quyền.

### CAPI-08 — Chấm dứt sớm và thành quả công khai

Phụ thuộc: 04; chia 08a termination và 08b outcomes thành hai lượt nhỏ.

- 08a: gửi/đọc/phản hồi qua early-termination contract hiện có; hai bên thấy đúng trạng thái; lặp thao tác, thời hạn/tranh chấp và tiếp tục quyền PT theo contract. Không thay bằng endpoint termination V1 đã retire.
- 08b: Coach tạo outcome với ảnh thật trong storage test; Member chấp nhận/từ chối/rút consent; public view và access ảnh thay đổi đúng quyền. Chưa consent thì không công khai tên/ảnh.
- Xác minh media không còn quyền không truy cập được bằng URL cũ theo cơ chế hiện có; không lấy nhật ký cá nhân Member làm nguồn public nếu chưa được phép.

Nghiệm thu: bằng chứng từ Coach, Member và public/unauthorized actor. File chính: coach_members_service.dart, coach_outcome_service.dart, coach_member_detail_page.dart, coaching.routes.js, coach-outcomes.routes.js, media handlers.

### CAPI-09 — Messaging và upload ảnh trên hai phiên

Phụ thuộc: 03/04. File chính: messaging_service.dart, conversations_page.dart, chat_detail_page.dart, chat_message_image.dart và communication/messaging.routes.js.

- Tạo/mở conversation đúng quan hệ; gửi text, nhận ở phiên kia; unread/read-state, pagination, refresh/reconnect hoạt động.
- Upload ảnh qua media thật, gửi mediaId, access-url hợp lệ; retry cùng clientMessageId không tạo tin nhắn trùng; offline/error không hiển thị đã gửi khi server chưa nhận.
- PAUSED/ENDED/DISABLED đúng read-only/history contract; người ngoài không đọc nội dung hoặc file ảnh. Không gửi nội dung kiểm thử cho tài khoản người thật.

Nghiệm thu: ảnh/video hai phiên + message ID/DB; chỉ có GET list 200 chưa đủ.

### CAPI-10 — Cuộc gọi thoại/video thật

Phụ thuộc: 09. Chia 10a cấu hình/provider và 10b UI hai thiết bị.

- Xác minh LIVEKIT_URL, LIVEKIT_API_KEY, LIVEKIT_API_SECRET trên môi trường test; khóa nằm ở backend. Test POST call (live=true), incoming, access-token theo room/call/user đúng quyền.
- Hai thiết bị/phiên thật: gọi thoại/video → nhận/từ chối/hủy/kết thúc → lịch sử; kiểm tra mic/camera bị từ chối và provider không sẵn sàng.
- Hết hạn/khóa/quan hệ kết thúc phải chặn hoặc thu hồi quyền theo contract; không coi tạo call_log thành công là đã có audio/video.

Nghiệm thu: audio/video hai phía và trạng thái call/API thống nhất, token không vào log/repo. File chính: calls_service.dart, live_call_page.dart, IncomingCallListener, calls routes và config/livekit.js.

### CAPI-11 — AI và thông báo thật

Phụ thuộc: 03, 05–07; chia 11a AI và 11b notification/push.

- 11a: xác minh OPENAI_API_KEY hoặc AI_API_KEY và OPENAI_MODEL từ backend; tạo/đổi tên/xóa conversation test; gửi prompt thử được nhà cung cấp trả lời, mở lại đúng lịch sử; timeout/503/quota/ownership có UI đúng. Ghi providerRequestId khi có, không in key hay nội dung nhạy cảm. Dùng prompt ngắn và model đã cấu hình; ghi nhận chi phí/giới hạn hiện có, không tùy tiện đổi model hoặc budget.
- 11b: thay đổi booking/plan/meal tạo thông báo đúng người, đúng một lần; mark read/read-all/unread count/deep link đúng màn và đúng memberId/bookingId. Phân biệt coach-notifications với notifications tổng quát để không đếm đôi.
- Push: cấu hình FCM_PROJECT_ID/FCM_CLIENT_EMAIL/FCM_PRIVATE_KEY và Firebase app/device token đúng môi trường; foreground/background/tap-to-open và bỏ token khi logout. Permission denied/provider lỗi không làm hỏng nghiệp vụ chính.

Nghiệm thu: response AI thật và thông báo/push được nhận ở thiết bị đích test; GET conversation/unread không thay thế kiểm chứng provider. File chính: ai_service.dart, providers.js, notification services/router/listener, config/fcm.js và dispatch/scheduler.

### CAPI-12 — Hồ sơ, thư viện và dọn nhánh preview khỏi runtime

Phụ thuộc: 04; thực hiện trước kiểm thử tổng cuối.

- Hồ sơ chuyên môn Coach, avatar upload/delete, xem lại sau restart đúng API; đổi mật khẩu chỉ trên tài khoản test và theo contract thu hồi session. Theme/reduceBlur là tùy chọn local của controller, không invent API server cho chúng.
- Thiết bị/bài tập/Gym profile/media dùng catalog thật; item bị ẩn không xuất hiện; điều hướng năm tab Coach không tạo route trùng hoặc đưa sang vai trò Member.
- Audit previewMode, mock, dữ liệu fallback và CTA chưa hoạt động trong đường chạy thật. Ẩn mục “Tài khoản demo” ở login khi ENABLE_LOCAL_DEMO=false theo yêu cầu người dùng trước đó; giữ fixture preview cho tests nếu còn cần. Không đổi layout đã duyệt để che lỗi API.

Nghiệm thu: profile/catalog trên tài khoản test có ảnh và response, demo flag false không lộ điều khiển demo, trạng thái lỗi rõ. File chính: ProfileApi, profile_page/secondary pages, catalog services/screens, app_router, login_page.dart.

**Checkpoint C — Codex review tích hợp:** bàn giao 08–12; mỗi provider có kết quả pass/fail/blocked riêng. Không gộp “provider chưa thử” vào pass chung.

### CAPI-13 — Hồi quy tổng và xử lý test baseline còn đỏ

Phụ thuộc: 00–12.

- Chạy backend check/test và các PostgreSQL integration phù hợp trên DB test sạch với TEST_DATABASE_URL tường minh; không ghi “full pass” khi DB tests bị skip. Chạy schema fresh/upgrade/cycle nếu có migration mới.
- Test coach-payment-holds.postgres.test.js tại assertion alreadyConsumed đã thất bại cả develop a1e283c và fc7f5e6; backend b7a63fe khớp fc7f5e6. Xử lý bằng task test riêng: lần đầu và replay có thể khác metadata nhưng phải cùng entitlement, chỉ một tác dụng; kiểm chứng contract trước khi sửa assertion, không skip/delete để xanh. Không nới logic thanh toán chỉ để hai object giống hệt.
- Flutter analyze, toàn bộ test, APK; emulator thực 375dp, sáng/tối, text scale 1.3, reduce blur, empty/error/retry, token expired và round-trip Member–Coach. Regression mới phải bắt được lỗi bằng hành vi, không chỉ lặp implementation.

Nghiệm thu: không lỗi P1/P2 còn mở; mọi skipped/blocked được liệt kê, có bằng chứng cho từng luồng. Full suite sau cùng chạy một lượt trên source cuối, chỉ chạy lại khi có thay đổi liên quan.

### CAPI-14 — Chuẩn bị triển khai, kiểm tra lại contract trên môi trường đích

Phụ thuộc: 13 và Codex review cuối.

- Chuẩn bị commit/PR theo CONTRIBUTING, diff migration, env cần cấu hình, backup DB và cách rollback app tương thích schema. Không sửa trực tiếp remote develop/main, không tự push/deploy khi task hiện tại chỉ là lập kế hoạch hoặc sửa/test local.
- Sau khi người dùng cho phép triển khai vào môi trường đích, migrate/deploy đúng SHA rồi gọi lại toàn bộ route matrix bằng token đúng role; nhắm quote và loyalty 404/422 đã ghi nhận. Không chỉ kiểm tra Swagger/health.
- Chạy smoke end-to-end với tài khoản TEST và dữ liệu được phép; đối chiếu remote URL trong bản app, build flags và version backend. Không dùng mock payment trên production để tạo quyền PT.

Nghiệm thu: Codex re-review đạt trước gộp/phát hành; route matrix cập nhật actual trên môi trường đích và có kết quả phục hồi nếu deploy lỗi.

## 4. Lệnh kiểm chứng nền

Chạy tại thư mục phù hợp, dùng biến môi trường test riêng. Không chạy DB suites vào DB chứa dữ liệu người dùng.

```powershell
# F:/MetaGym/backend
npm run check
npm test
node --test --test-concurrency=1 test/loyalty-voucher-coach-pricing.postgres.test.js
node --test test/docs.routes.test.js

# F:/MetaGym/mobile-app
flutter analyze --no-fatal-infos
flutter test
flutter build apk --debug

# Chạy app vào backend kiểm thử đã chọn; thay URL bằng môi trường đúng.
flutter run -d emulator-5554 --dart-define=APP_ENV=production --dart-define=API_BASE_URL=https://metagym-api.onrender.com/api/v1 --dart-define=ENABLE_LOCAL_DEMO=false
```

Lệnh cuối đang nhắm Render hiện tại còn thiếu contract mới; không dùng nó để kết luận staging/local đã deploy. Backend local cần APP_ENV và URL phù hợp thay vì bắt buộc production.

## 5. Mẫu bàn giao mỗi checkpoint cho Codex

1. Branch/HEAD, commit list, file diff và dirty files; xác nhận giữ nguyên hai file local ban đầu.
2. Task IDs đã làm, contract V1/V2 được dùng, API nào thêm/sửa và lý do; API nào chỉ kiểm chứng.
3. Ma trận method/path/actor/state/expected/actual; response mẫu đã bỏ token/dữ liệu nhạy cảm.
4. Môi trường, migration ledger/schema, fixture IDs; test command, exit code, pass/fail/skip, lỗi baseline có đối chứng.
5. Ảnh/video UI và đối chiếu API/DB cho cùng học viên/booking; provider thật hay adapter ghi riêng.
6. Lỗi còn mở, cách tái hiện, phạm vi ảnh hưởng, phần chưa kiểm chứng; không kết luận “đã liên kết đầy đủ” khi còn blocked.

Chưa có thay đổi implementation nào được thực hiện bởi tài liệu này. Bắt đầu Anti bằng CAPI-00 → CAPI-03 rồi bàn giao Checkpoint A; sau review mới xử lý các lát cắt tiếp theo, không làm cả 15 task trong một commit.
