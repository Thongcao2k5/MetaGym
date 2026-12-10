# Tích hợp AI MetaGym

## Kích hoạt Gemini cho bản demo

Trong `backend/.env` khi chạy local, hoặc biến môi trường của dịch vụ backend khi triển khai:

```dotenv
AI_PROVIDER=gemini
GEMINI_API_KEY=<API key của bạn>
GEMINI_MODEL=gemini-3.8-flash
AI_MAX_OUTPUT_TOKENS=2000
```

Tạo key tại [Google AI Studio](https://aistudio.google.com/api-keys) rồi dán trực tiếp vào môi trường backend. `GEMINI_MODEL` mặc định là `gemini-3.8-flash` nếu bỏ trống. `AI_MAX_OUTPUT_TOKENS` tùy chọn, từ 256 đến 8000, mặc định 2000 nếu bỏ trống hoặc không hợp lệ. Không đưa key vào Flutter, Git hoặc nội dung chat. Sau khi cấu hình, khởi động lại backend. Chưa có key thì app vẫn chạy, gửi câu hỏi AI trả `503 SERVICE_UNAVAILABLE`.

Gemini 3.8 Flash có Free Tier theo [bảng giá Google](https://aistudio.google.com/docs/pricing#gemini-3.8-flash). Hạn mức và quyền truy cập phụ thuộc project/tài khoản; kiểm tra trạng thái Free Tier trong AI Studio. Chọn model trong backend không tự biến một project trả phí thành miễn phí. Backend không bật billing, không dùng công cụ tìm kiếm hoặc tự chuyển sang OpenAI khi Gemini lỗi/hết hạn mức.

**Demo sử dụng dữ liệu giả lập, bao gồm hồ sơ, ghi chú và nội dung chat.** Google yêu cầu không gửi thông tin cá nhân, bí mật hoặc nhạy cảm vào Unpaid Services; dữ liệu có thể được dùng để cải thiện sản phẩm và được người đánh giá xem xét. Xem [điều khoản Gemini](https://aistudio.google.com/docs/terms#data-use-unpaid). Việc bỏ email/tên khỏi ngữ cảnh không biến thông tin sức khỏe thật thành dữ liệu phù hợp cho Free Tier.

Không cần migration hoặc thay giao diện Flutter. App tiếp tục dùng các API `/api/v1/ai-conversations`; nhận câu trả lời tối đa 60 giây, trong khi lời gọi provider timeout sau 45 giây. Cả hai provider dùng cùng hướng dẫn tư vấn, lịch sử và dữ liệu tập luyện.

## Chuyển về OpenAI

```dotenv
AI_PROVIDER=openai
OPENAI_API_KEY=<API key OpenAI>
OPENAI_MODEL=<model được tài khoản cấp quyền>
AI_MAX_OUTPUT_TOKENS=2000
```

Khi `AI_PROVIDER` được đặt rõ ràng, backend chỉ dùng provider đó. Thiếu key hoặc cấu hình không hợp lệ trả `503`, không tự chọn provider khác. Để tương thích cấu hình cũ khi không đặt `AI_PROVIDER`: có `GEMINI_API_KEY` thì chọn Gemini, còn lại dùng cấu hình OpenAI cũ (`OPENAI_API_KEY` hoặc `AI_API_KEY`, và `OPENAI_MODEL`). Nếu cả hai key đều có, nên đặt provider rõ ràng.

Gemini dùng REST `generateContent`, key trong header `x-goog-api-key`, không đặt key trong URL. Tin nhắn assistant được đổi sang vai trò `model`, hồ sơ vẫn là dữ liệu tham khảo trong lượt `user`. Model mặc định dùng mức thinking `low`; model tùy chọn khác dùng thiết lập mặc định của Google. Backend chỉ lưu phần văn bản trả lời cuối, bỏ thought parts và từ chối phản hồi bị chặn, rỗng hoặc bị cắt do hết token. `output_tokens` của Gemini bao gồm token câu trả lời và token thinking nếu provider báo usage.

## Dữ liệu và bộ nhớ

AI chỉ hỗ trợ gym, dinh dưỡng phục vụ tập luyện và sử dụng MetaGym. Quy tắc, lời từ chối cố định, xử lý câu hỏi hỗn hợp và bộ tình huống đánh giá được mô tả trong [quy tắc trợ lý AI](../requirements/ai-assistant-rules.md). Cả hai provider trả JSON theo schema; backend kiểm tra trước khi lấy phần văn bản để lưu và trả cho app. Không thêm lượt gọi model phụ để kiểm tra phạm vi.

Mỗi câu hỏi đọc lại hồ sơ của người đăng nhập và dữ liệu tập luyện từ database. Member nhận ngữ cảnh từ hồ sơ, giáo án đang áp dụng (bài tập, sets/reps, nghỉ và lưu ý an toàn), lịch tự tập, buổi với coach và nhật ký tập. Coach chỉ nhận hồ sơ chuyên môn của chính mình; chưa hỗ trợ chọn học viên trong chat AI.

Bộ nhớ theo từng cuộc trò chuyện, tối đa 10 cặp hỏi/đáp hoàn thành và 24.000 ký tự; mỗi câu hỏi cũ tối đa 4.000 ký tự, mỗi câu trả lời cũ tối đa 6.000. Không tự nhớ nội dung ở cuộc trò chuyện khác. Lịch sử trong database vẫn đầy đủ, phần gửi model được giới hạn để kiểm soát chi phí.

Ngữ cảnh tối đa 32.000 ký tự; nếu vượt thì bỏ các mục cuối của phần lịch/nhật ký lớn nhất, giữ hồ sơ. Lịch ưu tiên ngày gần hôm nay trong khoảng từ 7 ngày trước đến 14 ngày tới, tối đa 21 mục mỗi loại; giáo án tối đa 14 ngày, 20 bài/ngày; nhật ký tối đa 7 buổi trong 14 ngày. Dùng múi giờ phòng gym `Asia/Ho_Chi_Minh` (UTC+7). Không suy ra lịch dự kiến là buổi đã hoàn thành.

Chỉ gửi các trường cần cho tư vấn. Cơ chế đọc hồ sơ và lịch tập vẫn giữ nguyên ở cả hai provider; Gemini Free Tier chỉ dùng dữ liệu demo giả lập như đã nêu trên. Không có truy vấn dữ liệu tài khoản khác hoặc API cho AI tự sửa giáo án. Với OpenAI, `store: false` tắt lưu response để truy xuất qua API; không phải cam kết không có mọi hình thức lưu giữ tại nhà cung cấp. Xem [Responses API](https://developers.openai.com/api/reference/resources/responses/methods/create).

Lỗi đọc dữ liệu không được bỏ qua để gọi AI tư vấn với ngữ cảnh thiếu. Yêu cầu lỗi được đánh dấu `FAILED` và có thể thử lại cùng ID. Yêu cầu đã hoàn thành được trả lại mà không gọi AI lần nữa.

Provider trả HTTP `429` thì API MetaGym trả `429 AI_RATE_LIMITED` với lời nhắc chờ rồi thử lại. Không tự gọi lại liên tục và không tự chuyển provider. Các lỗi provider khác trả `502 AI_PROVIDER_ERROR`; không đưa nội dung lỗi upstream hoặc key vào phản hồi app.

## Kiểm thử không cần API key

Trong `backend/`:

```powershell
node --test test/providers.test.js test/gemini-provider.test.js test/ai-context.test.js test/ai-policy.test.js
```

Với một PostgreSQL test riêng đã chạy migration, đặt `TEST_DATABASE_URL` rồi chạy:

```powershell
node --test --test-concurrency=1 test/ai-context.postgres.test.js test/capi11-coach-ai-notifications.postgres.test.js
```

Các bài test dùng provider/fetch giả lập, không gọi OpenAI/Gemini hoặc phát sinh phí. Luồng end-to-end chạy với cả hai provider: kiểm tra quyền sở hữu, cô lập hội thoại, dữ liệu mới cập nhật, giới hạn ngữ cảnh, thử lại khi lỗi/hết quota và loại bỏ trường riêng tư không cần thiết.

Trong `mobile-app/`:

```powershell
flutter test test/features/ai/ai_messages_api_test.dart test/features/ai/ai_conversations_page_test.dart
```

Sau khi thêm key, kiểm tra thủ công: hỏi dựa trên lịch hôm nay, hỏi tiếp với đại từ/câu rút gọn, cập nhật mục tiêu/lịch rồi hỏi lại, tạo chat mới và xác nhận chat đó không dùng nội dung chat cũ.

## Hạng mục tiếp theo

Có thể bổ sung hạn mức lượt dùng theo tài khoản/ngày và ngân sách; câu trả lời hiện đã giới hạn token nhưng chưa có hạn mức tổng lượt. Streaming và tạo giáo án dạng bản nháp là các bước mở rộng riêng. Chất lượng tư vấn của model cần được kiểm tra với key thật trước khi phát hành.
