# Member — rút gọn context gửi Groq

Worktree `C:\Users\thong\.codex\worktrees\groq-online-pr58\MetaGym`, nhánh `codex/member-context-budget`, nền `894b61a` (PR58). Chưa commit/push/deploy; không truy cập hoặc sửa `F:\MetaGym`. Các báo cáo/ảnh production có sẵn giữ nguyên ngoài phạm vi.

## Thay đổi

- Thêm `member-ai-budget.js`, chỉ áp dụng projection cho Member khi gửi Groq. Không thay bản ghi app hoặc dữ liệu cache, không đổi luồng Coach hay provider khác.
- Giữ nguyên object profile được loader tải, gồm bệnh nền/chấn thương/dị ứng/chế độ ăn; hỗ trợ cả các trường sức khỏe legacy ở cấp root. Nếu riêng dữ liệu bắt buộc đã vượt ngân sách thì báo lỗi rõ, không cắt mất khai báo sức khỏe. Loader vẫn có giới hạn trường vốn có; không tuyên bố chuyển cả hồ sơ DB không giới hạn.
- Câu hỏi tập luyện lấy lịch/buổi/bài liên quan; câu hỏi dinh dưỡng lấy thực đơn và nhật ký liên quan. Chọn hôm nay/hôm qua/ngày mai hoặc ngày ISO/ngày Việt Nam; câu hỏi theo tuần/thứ giữ một tập mục gần đây có giới hạn. Tiếp nối ngắn dùng chủ đề câu hỏi gần nhất. Ngày lịch và phiên Coach xử lý đúng trường app và múi giờ Việt Nam.
- Context provider tối đa 6000 ký tự; lịch sử tối đa 1200 ký tự và 2 cặp hỏi/đáp hoàn chỉnh. Giữ nguyên câu hỏi hiện tại. Có thông tin phạm vi/rút gọn, không coi phần bị bỏ là chưa tập/chưa ăn. Không biến calories null thành 0; không thay thực đơn snapshot ngày cũ bằng thực đơn hiện tại.
- Tổng hợp số mục nhật ký, kcal đã biết và số mục kcal chưa biết theo ngày **trước** khi loader cắt chi tiết. Đánh dấu nếu chạm giới hạn truy vấn 100 mục. Chỉ dẫn riêng nhắc model không coi mẫu là tổng ăn cả ngày hoặc tự suy ra thiếu năng lượng/bỏ bữa.

## Test

- Test mới: `member-ai-budget.test.js` (9 ca); thêm test aggregate vào `ai-context.test.js`.
- Kiểm tra topic/ngày, giữ profile sức khỏe, trường legacy, không mutate input, complete history pairs, ngân sách request thực gửi qua Groq transport, ngày VN và query-limit/unknown-calories. Bộ cuối `member-ai-budget`, `ai-context`, `groq-provider`: **26/26 pass**.
- Đã chạy RED trước triển khai module rồi GREEN. `npm run check`, kiểm tra syntax module và `git diff --check` đạt.
- Full backend trên DB mới `member_budget_tests`, 59 migrations: **412 tests, 411 pass, 0 fail, 1 skip** (Supabase Storage local), khoảng 694,5 giây. Các bổ sung aggregate/date cuối cùng trong lúc suite đang chạy được kiểm chứng riêng bởi bộ 26 test trên; không trình bày số full-suite này như một lần chạy lại từ đầu sau tất cả bổ sung cuối.
- Không sửa Flutter; APK local build thành công (267 giây). Không chạy lại full Flutter vì không có thay đổi mã Flutter.

## Groq thật trên app local

Groq `openai/gpt-oss-20b`, Express local cổng 3007, PostgreSQL17 mới tại loopback 55442 (`member_budget_emu`), 59 migrations; không dùng mock/DB production. Tài khoản tổng hợp có tiểu đường type2, huyết áp, đau gối và dị ứng hải sản. Thêm 96 mục nhật ký tổng hợp để tạo context lớn; không dùng đây làm dữ liệu dinh dưỡng thực tế.

- Context kiểm thử đầy đủ khoảng **31573 ký tự**, câu hỏi khởi động còn **1072 ký tự**, profile được so sánh giữ nguyên. Số detail rows trước projection là 51 do loader cũ đã chặn 32000 ký tự; aggregate mới được tính từ tập log trước bước cắt đó.
- Member qua API local đã COMPLETED/GROQ khoảng 8,8 giây. Trên emulator: khởi động và nhiều lượt đánh giá dinh dưỡng đều nhận phản hồi, không gặp 413/429/502/503/timeout trong các lượt local này.
- DB xác nhận các reply `GROQ/openai/gpt-oss-20b/COMPLETED`; các lượt mẫu khoảng 2685–3890 input tokens, 441–645 output tokens trước bổ sung aggregate cuối. Metrics của lượt cuối được lưu riêng trong evidence.
- Ảnh emulator thật tại `evidence/member-context-budget-2026-12-18/`: `01-member-warmup-real.png`, `02-member-nutrition-first.png`, `03-member-nutrition-with-summary.png`. JSON chỉ chứa số đo, không token xác thực/profile/prompt.

## Giới hạn và vấn đề còn lại

**Đây là sửa ngân sách dữ liệu, không phải nghiệm thu chất lượng tư vấn.** Model thật vẫn có lượt tự suy ra mục tiêu kcal hoặc kết luận thiếu bữa từ dữ liệu rút gọn dù đã được nhắc. Lượt cuối có aggregate đọc đúng tổng kcal đã ghi nhưng vẫn nhầm số detail rows với số bữa, và tự nêu khoảng kcal/protein. Cần xử lý riêng trước khi coi phần đánh giá dinh dưỡng là đáng tin cậy; báo cáo giữ cả ảnh phản hồi chưa đạt, không chỉ ảnh thành công.

Quota miễn phí và lỗi upstream vẫn có thể xảy ra; các lượt thành công không chứng minh hết lỗi production. Bản sửa chưa online, app Render vẫn chưa có thay đổi này. Không gửi/sửa giáo án hay nhật ký thật.
