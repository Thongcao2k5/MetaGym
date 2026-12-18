# Sửa ba lỗi AI sau PR #56 — 18/12/2026

## Phạm vi và nguyên nhân

1. **Coach tạo giáo án tập trả 502:** tái hiện bằng dữ liệu danh mục đọc qua API app (48 bài). Groq trả HTTP 413 `rate_limit_exceeded`, yêu cầu 10.589 token trong khi tài khoản giới hạn 8.000 TPM. Backend che thành `AI_PROVIDER_ERROR`. Bỏ riêng `catalog[].instructions` dài khỏi request Groq cho giáo án tập; giữ toàn bộ ID, tên, safetyNotes, hồ sơ, ngày và giáo án hiện có. Các hướng dẫn động tác vẫn được backend lấy từ danh mục để lưu/hiển thị. Request thực tế sau rút gọn có 6.003 input token.
2. **Groq thỉnh thoảng trả JSON không hợp lệ:** đã quan sát HTTP 400 `json_validate_failed` với số hiệp là chuỗi, hoặc phần tử chuỗi rỗng trong mảng. Cũng quan sát GYM nhưng plan null. Chỉ các lỗi tạo cấu trúc đã nhận diện này được tạo lại dưới cùng một budget 90 giây, tối đa 3 lần (gồm cả retry mạng/quota); lần sau nhắc lại yêu cầu kiểu dữ liệu. Không sửa/coerce hoặc sử dụng `failed_generation`. Không retry lỗi 400 khác, lỗi xác thực, JSON HTTP 200 bị hỏng hay output bị cắt. HTTP 413 còn lại trả lỗi giới hạn dữ liệu rõ ràng, không biến thành lỗi 502 chung.
3. **Lịch thực đơn sai tuần:** `CoachAiNutritionContent` trước đây lấy thứ Hai từ `DateTime.now()`. Nay nhận tuần của đề xuất, khởi tạo đúng tuần đó và cập nhật khi đổi đề xuất. Có fallback tuần hiện tại cho dữ liệu cũ thiếu ngày.
4. **Ghi chú kcal lệch khẩu phần:** contract yêu cầu model không tự ghi số năng lượng ước tính trong notes/answer. Parser đổi các tham chiếu số kcal/calo/calories do AI sinh thành tham chiếu đến khẩu phần app, giữ ghi chú dị ứng và số gram. Kcal vẫn tính từ grams × kcalPer100g; không lưu thêm tổng kcal tĩnh trong notes có thể lỗi thời sau khi Coach sửa khẩu phần. Không sửa định lượng hoặc tự cân chỉnh thực đơn.

## Test hồi quy

- `groq-provider.test.js`: danh mục 48 bài, không mất hồ sơ/safety/currentPlan, không mutate input; 413 không lộ response body; tạo lại JSON bị provider từ chối; GYM thiếu plan; dừng sau 3 lần; 400 khác không retry.
- `ai-nutrition-calorie-notes.test.js`: bỏ số kcal AI ước tính ở notes/answer, giữ lượng gram và lưu ý dị ứng; khoảng năng lượng và cách viết tiếng Anh.
- `coach_ai_nutrition_week_test.dart`: mở đúng tuần tương lai, chuyển sang đề xuất khác cập nhật tuần, giữ phép tính 150g × 210 kcal/100g = 315 kcal.
- Đã xác nhận RED trước sửa, GREEN sau sửa.

## Kiểm chứng thực tế

Môi trường local riêng, PostgreSQL 17 loopback `127.0.0.1:55441`, DB kiểm thử và emulator tách nhau; 59 migrations. Không ghi vào database production. Model thật Groq `openai/gpt-oss-20b`, không dùng mock. Thử thêm `120b` để đối chiếu nhưng không đổi model cấu hình production.

- Request giáo án tập với danh mục thực tế: GYM, 2 ngày đúng tuần, khoảng 2,4 giây.
- Luồng Coach qua Express local: trả `PLAN_RESULTS`, giáo án tập khoảng 2,9 giây; thực đơn khoảng 2,8 giây, thẻ PROPOSED và chưa gửi.
- Member qua Express local: COMPLETED, GROQ / openai/gpt-oss-20b, khoảng 1,7 giây, không cache/fast path.
- APK debug local kết nối backend đã sửa trên Pixel_6_Pro. Mở thẻ giáo án tập và chi tiết thành công; chi tiết thực đơn hiển thị TUẦN SAU / 21–27/12/2026 khớp header; notes không còn tuyên bố 2000 kcal khác với khẩu phần.
- Chỉ xem đề xuất. Không bấm lưu/thay thế nháp hoặc gửi cho học viên.

Ảnh emulator thật:

- `evidence/groq-fixes-2026-12-18/01-training-card.png`
- `evidence/groq-fixes-2026-12-18/02-training-detail.png`
- `evidence/groq-fixes-2026-12-18/03-nutrition-week-and-calories.png`

## Kiểm thử tự động

- Flutter full: **695 pass, 0 fail**.
- Flutter analyze: **0 error, 0 warning**, 6 info cũ ngoài phạm vi.
- Bộ Groq/retry/nutrition sau sửa cuối: **16 pass, 0 fail**.
- Backend full trước bổ sung ca GYM thiếu plan: **383 tests, 382 pass, 0 fail, 1 storage skip**.
- Backend full sau sửa cuối: **384 tests, 383 pass, 0 fail, 1 skip** (Supabase Storage local chưa cấu hình). `npm run check` và `git diff --check` đạt.

## Giới hạn và triển khai

Đây là sửa transport, hợp đồng dữ liệu và hiển thị; không phải xác nhận giáo án đáp ứng mục tiêu hay phù hợp sức khỏe. Dữ liệu giả lập ít món tạo ra tổng kcal thấp và vẫn có health warnings. Một đề xuất tập còn có bài squat dù yêu cầu thân trên/tránh quá tải gối: Coach vẫn phải xem/sửa, cơ chế cảnh báo tham khảo được giữ theo quyết định sản phẩm trước đó.

Quota miễn phí và tính không ổn định của upstream vẫn áp dụng. Retry hữu hạn không bảo đảm mọi request thành công; đã thấy 429 khi gọi liên tiếp. Không tăng quota, không tự đổi model hoặc fallback nhà cung cấp trả phí.

Bản sửa không tự viết lại ghi chú/giáo án cũ đã lưu hoặc nội dung Coach nhập tay; chuẩn hóa lời ghi chú áp dụng khi AI tạo đề xuất mới.

Không có migration mới. Backend cần merge PR và deploy Render; phần lịch cần build/cài APK mới. Server online hiện vẫn là PR #56 cho tới khi người dùng duyệt/merge bản sửa. Không truy cập hay sửa `F:\MetaGym`; các thay đổi và file không liên quan trong worktree tích hợp được giữ nguyên.
