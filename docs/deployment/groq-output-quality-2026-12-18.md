# Groq — sửa đầu ra giáo án và kiểm thử local bằng model thật

## Phạm vi

Worktree `C:\Users\thong\.codex\worktrees\groq-online-pr57\MetaGym`, nhánh `codex/groq-output-quality`, nền PR57 `1cf7d5c`. Kiểm thử hoàn tất trước commit/push; bản sửa được bàn giao qua PR vào `develop`, chưa merge/deploy. Không truy cập hoặc sửa `F:\MetaGym`. Các thay đổi cũ và ảnh PR57 có sẵn được giữ nguyên. Không thay cấu hình Render/Supabase hoặc ghi giáo án thử vào production.

## Nguyên nhân và sửa đổi

1. **502 khi model muốn hỏi thêm:** log local với Groq thật xác nhận Zod `too_small` tại `answer`. Prompt chat chung yêu cầu CLARIFY trả `answer` rỗng, nhưng contract dinh dưỡng lại bắt buộc nội dung. Tách `AI_DOMAIN_RULES` (phạm vi/an toàn) khỏi định dạng chat. Coach dùng quy tắc phạm vi và định dạng riêng; lời hỏi thiếu rỗng có fallback ngắn, không tự tạo thực đơn. GYM thiếu nội dung/kế hoạch vẫn bị từ chối. Đây là nguyên nhân tái hiện được trong lượt này; không khẳng định có log upstream cho mọi lỗi 502 production trước đây.
2. **Sai ID danh mục:** request Groq dùng mã ngắn E1/F1 có enum giới hạn theo catalog của chính request. Server chỉ ánh xạ mã chính xác trở lại UUID, không đoán theo tên hoặc đổi một ID lạ thành bài khác. Kết quả vẫn qua kiểm tra UUID và allowlist. Mã ngắn xuất hiện trong ghi chú được hiển thị bằng tên app. Hồ sơ/safety notes/current plan được giữ, dữ liệu đầu vào không bị mutate.
3. **Sai cấu trúc/số buổi:** Coach output sai JSON/Zod, ngày/tuần, ID hoặc số buổi được tạo lại trong cùng budget 90 giây, tối đa 3 lần gồm cả retry mạng/quota. Không lấy `failed_generation`, ép kiểu số hoặc cắt bớt ngày để giả vờ đúng. Số buổi lấy từ chỉ dẫn Coach gần nhất, được gửi có cấu trúc và đối chiếu sau generation; ngày nghỉ không thành buổi tập. Sửa một ngày tiếp tục giữ các ngày khác theo luồng hiện có.
4. **Năng lượng thực đơn:** nếu chưa có mục tiêu kcal cho thực đơn cả tuần, hỏi Coach xác nhận; không suy ra mục tiêu từ bệnh nền/cân nặng. Tính từng ngày bằng `grams × kcalPer100g / 100` từ catalog, kiểm đủ 7 ngày, số bữa được yêu cầu và sai số ±10% so với mục tiêu. Không bù bằng ghi chú hay nhân gram tùy tiện ở backend. Từ chối bữa chính chỉ gồm whey/bột bổ sung, dầu hoặc các loại hạt đã nhận diện; yêu cầu model chọn lại hoặc hỏi bổ sung.
5. **Quota và chẩn đoán:** giữ phân biệt 429, 503/timeout, giới hạn prompt và đầu ra không hợp lệ. Nếu hết lượt tạo lại trả `AI_INVALID_OUTPUT` thay lỗi mơ hồ. Log chỉ chứa model/loại tác vụ/số lần/trạng thái và mã/path lỗi schema được lọc, không prompt/key/output/PII. Khi Groq thiếu Retry-After, dùng thời gian reset quota từ header, vẫn tôn trọng deadline chung; không đợi hàng giờ khi hết quota ngày.

Không có migration, API payload mới hoặc thay đổi Flutter. Nút lưu nháp/gửi và cảnh báo sức khỏe tham khảo giữ luồng đã chốt.

## Test hồi quy

- `groq-output-validation.test.js`: ID ngoài catalog, retry giới hạn, kiểu grams sai, UUID sai, JSON hỏng, Member chat không đổi hành vi retry; số buổi, alias, thiếu mục tiêu kcal, đủ từng ngày và tên hiển thị.
- `coach-ai-plan-requirements.test.js`: số/từ tiếng Việt, phân biệt thứ trong tuần, mục tiêu năng lượng theo ngày, đủ ngày/bữa, không lấy trung bình tuần để che ngày thiếu, bữa chính không chỉ dùng bột bổ sung.
- `coach-ai-clarification-contract.test.js`: không còn chỉ dẫn CLARIFY mâu thuẫn; hỏi thiếu rỗng không thành 502.
- `groq-rate-limit.test.js`: parse header reset, retry theo quota token, không vượt budget do quota ngày.
- Cập nhật test catalog để kiểm mã request, tên/safety/input nguyên vẹn và mã lỗi công khai cuối budget.

Đã xác nhận RED các lỗi ID/JSON/contract CLARIFY/bữa chính trước sửa tương ứng, GREEN sau sửa.

## Groq thật trên app

Model `openai/gpt-oss-20b`, Express local cổng 3007, PostgreSQL17 loopback 55441, database cô lập `metagym_groq_quality_emu`. Tài khoản/hồ sơ học viên tổng hợp. Catalog thực phẩm 20 món đọc qua API online và sao chép vào DB local để tránh chỉ kiểm bằng fixture hai món; production chỉ đọc danh mục, không sửa dữ liệu. APK debug build với `APP_ENV=local`, API `http://10.0.2.2:3007/api/v1`; cài và thao tác trên Pixel_6_Pro/emulator-5554.

- Member qua local API: COMPLETED/GROQ khoảng 1,8s. Trên app cũng nhận câu trả lời, DB xác nhận `GROQ | openai/gpt-oss-20b | COMPLETED`.
- Coach tạo tập qua API khoảng 1,7s; trên app chọn học viên rồi nhận đề xuất, chi tiết đúng tuần 21–27/12 và **2 ngày / 2/7** thay vì 7 ngày cho yêu cầu 2 buổi. ID được đối chiếu với catalog trước lưu đề xuất.
- Coach thực đơn trên app: thiếu mục tiêu → hỏi kcal; nhập 2000 kcal/ngày và 3 bữa → tạo đủ tuần. Các lượt sau sửa đối chiếu lần lượt khoảng 2044, 2024 kcal/ngày. Phát hiện whey/hạt thành bữa chính trong lượt trung gian, đã bổ sung kiểm tra và tạo lại bằng code cuối: **1981 kcal/ngày × 7 ngày, 3 bữa/ngày** (DB xác nhận từng ngày; app hiển thị nhất quán).
- Chỉ xem đề xuất, không lưu vào nháp hoặc gửi. Một nháp OPEN là fixture có sẵn; các đề xuất thử không liên kết vào nháp.
- Có gặp **429 thật** khi thử liên tiếp; không đổi key/model để né quota. Các lượt cuối sau sửa nhận kết quả, không treo tải và không gặp 503/timeout. Không khẳng định loại bỏ lỗi upstream hoặc tăng quota.

## Ảnh emulator thật

`docs/deployment/evidence/groq-quality-2026-12-18/`:

- `01-coach-training-card.png`, `02-coach-training-two-sessions.png`
- `03-coach-asks-daily-energy.png`, `04-coach-nutrition-card.png`
- `05-coach-nutrition-validated-energy.png`: lượt trung gian đạt số kcal, còn dùng whey/hạt; không phải kết quả nghiệm thu cuối.
- `06-coach-nutrition-main-meals-final.png`: code cuối, 1981 kcal/ngày, ba bữa chính từ catalog.
- `07-member-real-groq.png`

## Giới hạn

Đạt số buổi và số kcal không đồng nghĩa tối ưu chuyên môn. Menu cuối còn lặp món/khẩu phần đơn giản (mỗi bữa một món); chưa có dữ liệu macro đầy đủ trong catalog để chứng minh cân bằng protein/chất béo/chất xơ. Bài tập/thời lượng thực tế và bệnh nền vẫn cần Coach xem/sửa theo quyết định sản phẩm. Parser mục tiêu hỗ trợ cách diễn đạt số phổ biến, chưa bao phủ mọi câu tự nhiên, khoảng/ràng buộc phức tạp hoặc yêu cầu loại bỏ mục tiêu cũ. Không nâng đây thành chứng nhận an toàn y tế.

## Kiểm thử tự động

- Full backend trên DB mới `metagym_quality_verify`, 59 migrations: **403 tests, 402 pass, 0 fail, 1 skipped** (Supabase Storage chưa cấu hình local), 257,7 giây. `npm run check` đạt.
- Bộ 5 file hồi quy trọng tâm: **29/29 pass**; bổ sung hai ca tích hợp quota sau đó, riêng `groq-rate-limit.test.js` **3/3 pass**. Full backend cuối cũng bao gồm các ca quota bổ sung.
- Flutter full: **695/695 pass**, 2 phút 49 giây. Flutter analyze: **0 error, 0 warning**, 6 info có sẵn. Không sửa mã Flutter trong lượt này.
- APK local build thành công. `git diff --check` đạt. Không chạy hay deploy bản sửa lên Render trong lượt này.

Đã dừng backend local và PostgreSQL tạm sau kiểm chứng; emulator giữ ảnh kết quả đang xem. File `verified-plan-counts.jsonl` trong thư mục evidence xác nhận giáo án tập 2 buổi/0 ID ngoài danh mục và thực đơn 1981 kcal × 7 ngày/3 bữa mỗi ngày. Phiên bản online vẫn là PR57, chưa có các sửa đổi trong báo cáo này.
