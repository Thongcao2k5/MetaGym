# Báo cáo Tổng hợp Tích hợp & Nâng cấp Trợ lý AI MetaGym

- **Nhánh làm việc:** `feature/mobile/new-feature` (tách từ `develop` — commit gốc `43548b3`)
- **Ngày cập nhật:** 2026-12-10
- **Trạng thái Git:** Thay đổi đang ở local, chưa commit/push lên GitHub.

---

## Phần I. Nền tảng AI Gemini ban đầu

1. **Kết nối Provider & Bảo mật khóa API**
   - Backend gọi Gemini (hoặc OpenAI qua biến môi trường cấu hình) bằng API key trong `backend/.env`; key không đưa xuống Flutter.
   - Model demo đang chạy: `gemini-3.5-flash-lite` (model mặc định trong mã nguồn/tài liệu: `gemini-3.8-flash`).
   - Flutter ([`mobile-app/lib/features/ai/data/ai_service.dart`](mobile-app/lib/features/ai/data/ai_service.dart)) tăng timeout nhận phản hồi AI lên **60 giây**.
   - Xử lý thiếu key, hết quota (`429`), lỗi dịch vụ (`502`/`503`), kiểm tra định dạng phản hồi trước khi lưu DB và hỗ trợ thử lại idempotent (`clientRequestId`).

2. **Bộ nhớ hội thoại & Ngữ cảnh người dùng**
   - Gửi tối đa **10 cặp hỏi/đáp gần nhất** trong từng hội thoại cho model; lịch sử đầy đủ vẫn lưu trong PostgreSQL ([`backend/src/modules/communication/ai-context.js`](backend/src/modules/communication/ai-context.js)).
   - Mỗi câu hỏi tự động đọc lại hồ sơ (chiều cao, cân nặng, mục tiêu, ghi chú bệnh nền/chấn thương), giáo án đang hoạt động, lịch tự tập, lịch PT với Coach và nhật ký tập luyện gần nhất đúng người dùng.

3. **Kiểm soát phạm vi & Chống bẻ rule**
   - Bộ rule tại [`backend/src/modules/communication/ai-policy.js`](backend/src/modules/communication/ai-policy.js) chỉ cho phép hỗ trợ gym, dinh dưỡng phục vụ tập luyện và cách sử dụng MetaGym (`GYM`, `METAGYM`, `MIXED`).
   - Từ chối cố định câu hỏi ngoài phạm vi (`OUT_OF_SCOPE`), yêu cầu làm rõ (`CLARIFY`) và chống prompt injection / giả danh bỏ qua rule.

4. **Môi trường Demo PostgreSQL độc lập**
   - Cụm PostgreSQL riêng `metagym_ai_demo` chạy tại `127.0.0.1:5433` cùng bộ script khởi chạy tại `.tmp/ai-demo/` (`start.ps1`, `stop.ps1`, `run-android.ps1`) phục vụ kiểm thử Web và Android Emulator (`10.0.2.2:3000`).

---

## Phần II. Các phần mới đã triển khai & tối ưu thêm

### 1. Kiến trúc 3 tầng tối ưu hiệu năng & phân luồng thông minh
Triển khai tại [`backend/src/modules/communication/ai-playbooks.js`](backend/src/modules/communication/ai-playbooks.js):
- **Kho Playbook mẫu chuẩn hóa:**
  - **9 giáo án tập luyện chi tiết** phân theo **3 dải cân nặng** (`< 60 kg`, `60–75 kg`, `> 75 kg`), **3 trình độ** (`Người mới`, `Trung cấp`, `Nâng cao`), **3 mục tiêu** (`Tăng cơ`, `Giảm mỡ`, `Giữ dáng`) và các buổi chuyên nhóm cơ (`Ngực & Tay sau`, `Lưng & Tay trước`, `Chân & Mông`).
  - **3 bộ thực đơn mẫu** (`Tăng cơ`, `Giảm mỡ giữ cơ`, `Giữ dáng`) chia đủ 4 bữa (`Bữa sáng`, `Bữa trưa`, `Bữa phụ/Trước tập`, `Bữa tối`), tự tính `kcal` và `gram protein` theo cân nặng.
  - Mỗi câu trả lời tập luyện đều đầy đủ: tần suất/tuần, thời lượng, danh sách bài tập (`sets × reps`), thời gian nghỉ, lộ trình tăng tiến 4 tuần và dinh dưỡng đi kèm.
- **Tầng Fast-Path (< 5ms, 0 tốn quota Gemini) vs Gemini AI:**
  - **Fast-Path** chỉ kích hoạt cho **4 Quick Prompt chuẩn** hoặc **câu hỏi xin mẫu ngắn gọn** (`<= 15 từ`), trả lời tức thì không cần gọi Gemini.
  - **Chuyển thẳng Gemini AI** cho mọi câu hỏi tự do có chi tiết cụ thể (định lượng `gram`/`lon`/`quả`, liệt kê món ăn, câu hỏi đánh giá *"có được không"*, so sánh, chấn thương/bệnh nền).
- **Response Cache & Context tinh gọn:**
  - Cache in-memory (TTL 10 phút, tối đa 200 mục) cho câu hỏi lặp lại ở lượt đầu.
  - Hàm `selectCompactPlaybookContext` chỉ gửi đúng phần Playbook khớp chủ đề câu hỏi (tập luyện hoặc dinh dưỡng) cho Gemini để giảm ~30–40% token đầu vào.

### 2. Lưu bài tập & thực đơn trực tiếp từ khung chat AI
- **Database Migrations:**
  - [`database/migrations/0048_ai_workout_suggestions.up.sql`](database/migrations/0048_ai_workout_suggestions.up.sql) (`.down.sql`): Bổ sung cột `workout_suggestion jsonb` vào `ai_messages`.
  - [`database/migrations/0049_ai_meal_suggestions.up.sql`](database/migrations/0049_ai_meal_suggestions.up.sql) (`.down.sql`): Bổ sung cột `meal_suggestion jsonb` vào `ai_messages`.
- **Thẻ Bài tập & Nút `Đưa vào tập luyện`:**
  - Backend ([`ai-policy.js`](backend/src/modules/communication/ai-policy.js), [`ai-conversations.routes.js`](backend/src/modules/communication/ai-conversations.routes.js)) trả về khối cấu trúc `workoutSuggestion` (`title`, `notes`, `exercises`).
  - Flutter ([`ai_messages_page.dart`](mobile-app/lib/features/ai/presentation/ai_messages_page.dart)) hiển thị thẻ bài tập kèm nút **`Đưa vào tập luyện`** -> chọn nhanh **Hôm nay / Ngày mai / Chọn ngày khác** -> lưu vào `POST /member/self-training-days` (với `startTime: '18:00'`) -> hiện nút **`Xem lịch tập`** mở `/member/features/training`.
- **Thẻ Thực đơn & Nút `Đưa vào dinh dưỡng hôm nay`:**
  - Trả về khối cấu trúc `mealSuggestion` (`title`, `totalCalories`, `proteinGrams`, `meals`) cho cả Playbook mẫu lẫn Gemini khi tư vấn/đánh giá bữa ăn.
  - Bấm **`Đưa vào dinh dưỡng hôm nay`** -> ghi các bữa vào nhật ký hôm nay (`POST /member/nutrition/entries`) -> hiện nút **`Xem dinh dưỡng`** mở `/member/features/nutrition`.

### 3. Nâng cấp trải nghiệm & hiển thị Flutter + Offline Demo
- **Quick Prompts 1 chạm:** 4 chip gợi ý cho Hội viên (`Bài tập hôm nay`, `Người mới tập sao?`, `Thực đơn mẫu`, `Tính Protein/ngày`) — chạm là gửi ngay.
- **Optimistic UI:** Tin nhắn người dùng hiển thị tức thì khi bấm gửi, tự động cuộn mượt.
- **Hiển thị Markdown (`_FormattedAiContent`):** Tự động render tiêu đề `###` thành chữ đậm cỡ lớn (ẩn dấu `###`) và dòng `> ` thành khối ghi chú có thanh viền cam bên trái (ẩn dấu `>`).
- **Offline Demo Parity ([`local_demo_interceptor.dart`](mobile-app/lib/core/network/local_demo_interceptor.dart)):** Hỗ trợ đầy đủ Playbook mẫu, `workoutSuggestion` và `mealSuggestion` khi chạy Demo Offline.

---

## Phần III. Danh sách toàn bộ file trên nhánh `feature/mobile/new-feature`

| Nhóm | Đường dẫn |
|---|---|
| **Database Migrations** | `database/migrations/0048_ai_workout_suggestions.up.sql`, `.down.sql`, `database/migrations/0049_ai_meal_suggestions.up.sql`, `.down.sql` |
| **Backend AI** | `backend/src/config/providers.js`, `backend/src/modules/communication/ai-context.js`, `backend/src/modules/communication/ai-policy.js`, `backend/src/modules/communication/ai-playbooks.js`, `backend/src/modules/communication/ai-conversations.routes.js`, `backend/.env.example` |
| **Flutter App** | `mobile-app/lib/features/ai/data/ai_service.dart`, `mobile-app/lib/features/ai/domain/ai_message.dart`, `mobile-app/lib/features/ai/presentation/ai_messages_page.dart`, `mobile-app/lib/core/network/local_demo_interceptor.dart` |
| **Kiểm thử** | `backend/test/providers.test.js`, `backend/test/gemini-provider.test.js`, `backend/test/ai-context.test.js`, `backend/test/ai-context.postgres.test.js`, `backend/test/ai-policy.test.js`, `backend/test/ai-playbooks.test.js`, `mobile-app/test/features/ai/ai_messages_api_test.dart` |
| **Tài liệu** | `docs/deployment/ai-integration.md`, `docs/requirements/ai-assistant-rules.md`, `docs/requirements/api-contract.md`, `backend/docs/openapi.yaml`, `docs/deployment/free-cloud-deployment-plan.md` |

---

## Phần IV. Kết quả kiểm thử & Trạng thái môi trường

- **Database Demo (`127.0.0.1:5433`):** Đã áp dụng đầy đủ cả 2 migration mới (`0048` và `0049`).
- **Backend API:** Đang chạy nền tại `http://0.0.0.0:3000`.
- **Backend Unit Tests:** `test/providers.test.js`, `test/gemini-provider.test.js`, `test/ai-context.test.js`, `test/ai-policy.test.js`, `test/ai-playbooks.test.js` — **25/25 pass**.
- **Flutter Tests:** `test/features/ai/` và `test/core/network/local_demo_interceptor_test.dart` — **18/18 pass**.
