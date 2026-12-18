# Member — không suy luận dinh dưỡng khi thiếu căn cứ

Worktree `C:\Users\thong\.codex\worktrees\groq-online-pr58\MetaGym`, nhánh `codex/member-context-budget`, nền PR58 `894b61a`. Giữ toàn bộ thay đổi rút gọn context và các báo cáo cũ. Chưa commit/push/deploy; không truy cập/sửa `F:\MetaGym`.

## Nguyên nhân và sửa đổi

Model thật vẫn suy diễn thiếu bữa, thiếu kcal/protein và tự đặt mục tiêu dù prompt đã nói dữ liệu là mẫu. Vì vậy chỉ sửa prompt không đủ.

Thêm `member-nutrition-evidence.js`, gọi ở điểm cuối của luồng chat Member, sau model/cache/fast-path và trước lưu reply. Với câu hỏi đánh giá mức đủ/thiếu dinh dưỡng, tuân thủ hoặc tổng năng lượng, contract nhật ký hiện chưa có xác nhận đầy đủ ngày, macro thực đo và mục tiêu được xác nhận. Backend không hiển thị kết luận tự sinh; thay bằng phản hồi CLARIFY giải thích dữ liệu chưa đủ và hỏi thêm bữa ăn/khẩu phần, thực đơn cùng ngày và mục tiêu đối chiếu. Gỡ thẻ thực đơn/bài tập gợi ý khỏi lời hỏi bổ sung.

Số mục ghi/kcal tổng hợp được trình bày bằng phép tính server từ dữ liệu đã tải, ghi rõ phạm vi; không gọi số mục là số bữa và không coi kcal bản ghi là tổng lượng thực ăn cả ngày. Mục kcal chưa biết không thành 0; query cap được nêu rõ. Không dùng thực đơn hiện tại thay snapshot ngày cũ. Bệnh nền/chấn thương/dị ứng tiếp tục giữ trong context.

Lời hỏi tiếp như “Đã ghi đủ rồi” vẫn không mở lại kết luận khi mục tiêu/macro/snapshot còn thiếu. Tư vấn thực phẩm chung, câu hỏi tập luyện, Coach và phản hồi ngoài phạm vi giữ nguyên. Không sửa schema/endpoint/Flutter hoặc migration.

Đây là chế độ thận trọng: ngay cả nhật ký có ba bữa không tự chứng minh đầy đủ; chưa triển khai hội thoại cấu trúc để tiếp nhận và xác minh mọi chỉ số bổ sung. Với đánh giá cả ngày chưa đủ dữ liệu có cấu trúc, app tiếp tục hỏi thay vì đưa chấm điểm/kết luận. Phần tư vấn chung của AI ngoài luồng đánh giá này vẫn cần người dùng xem xét.

## Test hồi quy

- Unit `member-nutrition-evidence.test.js`: dữ liệu mẫu, thiếu snapshot ngày cũ, unknown kcal/query cap, không bịa macro/mục tiêu; câu tiếp nối; không ảnh hưởng Coach/general/training/out-of-scope; có ba bữa vẫn không được tự suy ra mục tiêu hoặc macro.
- PostgreSQL `member-nutrition-evidence.postgres.test.js`: inject model cố ý trả kết luận sai, kiểm reply API, cache, gửi lại idempotent, followup và lịch sử lưu DB đều không chứa kết luận sai; category trong DB là CLARIFY. Chỉ category lưu nội bộ, không thay API response để phục vụ test.
- Đã xác nhận RED trước sửa (kể cả followup), GREEN sau sửa. Sửa normalize tiếng Việt viết hoa Đ để câu “Đánh giá…” không lọt kiểm tra.
- Full backend trên PostgreSQL17 cô lập/59 migrations: **422 tests / 421 pass / 0 fail / 1 Supabase Storage skip**, khoảng 738,8 giây. Bộ test này chạy trong quá trình bổ sung; không coi là rerun từ đầu sau các chỉnh sửa/test nhỏ cuối.
- Bộ hồi quy cuối (`member-nutrition-evidence`, PG integration, `member-ai-budget`, `ai-context`): **24/24 pass**, 0 skip.
- `npm run check` đạt ở lượt chạy full; syntax module mới và `git diff --check` đạt sau sửa cuối. Không sửa Flutter nên không chạy lại full Flutter. Dùng APK local đã build ở lượt trước.

## Groq thật trên app

- Model `openai/gpt-oss-20b`, backend local cổng 3007, PG17 loopback 55442/database `member_budget_emu`, Pixel_6_Pro/emulator-5554. Hồ sơ/98 mục nhật ký là fixture tổng hợp; tổng kcal rất cao do dữ liệu stress test lặp, không phải dữ liệu ăn thực tế.
- Gửi qua UI: “Đánh giá dinh dưỡng và nhật ký hôm nay. Tôi có thiếu kcal hay bỏ bữa không?”. Groq thật trả output, backend hiển thị lời hỏi bổ sung, chỉ nêu 98 mục ghi/19714,5 kcal trong phần dữ liệu app tải và nói rõ không kết luận cả ngày. Không hiện thiếu bữa, thiếu protein hoặc mục tiêu 1800–2000 kcal do model tự đặt.
- Gửi tiếp “Đã ghi đủ rồi”: tiếp tục hỏi mục tiêu/thực đơn và chỉ số còn thiếu, không quay lại kết luận.
- DB xác nhận cả hai reply `GROQ/openai/gpt-oss-20b/COMPLETED/CLARIFY`; metrics input/output lưu trong evidence, không chứa token xác thực hoặc raw model output.
- Ảnh emulator thật: `evidence/nutrition-evidence-2026-12-18/01-asks-instead-of-concluding.png`, `02-followup-still-asks.png`.
- Không có 413/429/502/503/timeout ở hai lượt UI trên; quota miễn phí và lỗi upstream vẫn có thể xảy ra ở lượt khác. Không dùng mock cho kiểm chứng app, không đổi provider/key để né quota.

Không sửa hồ sơ/nhật ký/giáo án production; không lưu đề xuất vào lịch. Sau kiểm chứng dừng backend, PG local và emulator. Online vẫn chưa có các sửa đổi local này.
