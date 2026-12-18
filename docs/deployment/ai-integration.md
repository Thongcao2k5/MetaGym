# Tích hợp AI MetaGym

## Kích hoạt Gemini cho bản demo

Trong `backend/.env` khi chạy local, hoặc biến môi trường của dịch vụ backend khi triển khai:

```dotenv
AI_PROVIDER=gemini
GEMINI_API_KEY=<API key của bạn>
GEMINI_MODEL=gemini-3.5-flash
AI_MAX_OUTPUT_TOKENS=
```

Tạo key tại [Google AI Studio](https://aistudio.google.com/api-keys) rồi dán trực tiếp vào môi trường backend. `GEMINI_MODEL` mặc định là `gemini-3.5-flash` nếu bỏ trống (tự bỏ tiền tố `models/`). `AI_MAX_OUTPUT_TOKENS` tùy chọn từ 256 đến 8000; khi bỏ trống hoặc không hợp lệ, `gemini-3.5-flash` mặc định 6000 token (đã gồm thinking token) và các model khác mặc định 2000. Không đưa key vào Flutter, Git hoặc nội dung chat. Sau khi cấu hình, khởi động lại backend. Chưa có key thì app vẫn chạy, gửi câu hỏi AI trả `503 SERVICE_UNAVAILABLE`.

Gemini 3.5 Flash có Free Tier theo [bảng giá Google](https://aistudio.google.com/docs/pricing#gemini-3.5-flash). Hạn mức và quyền truy cập phụ thuộc project/tài khoản; kiểm tra trạng thái Free Tier trong AI Studio. Chọn model trong backend không tự biến một project trả phí thành miễn phí. Backend không bật billing, không bật Google Search Grounding và không tự chuyển sang OpenAI khi Gemini lỗi/hết hạn mức. Tra cứu web riêng được mô tả bên dưới.

**Demo sử dụng dữ liệu giả lập, bao gồm hồ sơ, ghi chú và nội dung chat.** Google yêu cầu không gửi thông tin cá nhân, bí mật hoặc nhạy cảm vào Unpaid Services; dữ liệu có thể được dùng để cải thiện sản phẩm và được người đánh giá xem xét. Xem [điều khoản Gemini](https://aistudio.google.com/docs/terms#data-use-unpaid). Việc bỏ email/tên khỏi ngữ cảnh không biến thông tin sức khỏe thật thành dữ liệu phù hợp cho Free Tier.

Không cần migration cho cơ chế thử lại. App tiếp tục dùng các API `/api/v1/ai-conversations`; chat và tạo/chỉnh nháp Coach chờ tối đa 120 giây. Gemini thử tối đa 3 lần trong tổng ngân sách 90 giây, mỗi lần tối đa 60 giây (lần tiếp theo dùng thời gian còn lại). Các lỗi mạng (`fetch failed`), timeout/abort và HTTP 408/429/500/502/503/504 được thử lại với khoảng nghỉ tăng dần 1, 2 giây cộng jitter (0..249 ms), tôn trọng `Retry-After` (số giây hoặc HTTP-date); nếu thời gian chờ cộng tối thiểu 1 giây cho lần thử tiếp theo đạt hoặc vượt ngân sách 90 giây thì dừng ngay. Không thử lại lỗi xác thực/cấu hình (400/401/403/404), phản hồi không hợp lệ, `MAX_TOKENS`, JSON lỗi hoặc bị chặn an toàn, và không có vòng lặp retry lồng nhau ở tầng route hoặc `resolveCoachPlanTurn`. OpenAI giữ timeout 45 giây và không tự chuyển provider/model. Cả hai provider dùng cùng hướng dẫn tư vấn, lịch sử và dữ liệu tập luyện.

Khi Gemini vẫn quá tải/timeout sau các lần thử, backend trả `503 AI_TEMPORARILY_UNAVAILABLE`; app giữ câu hỏi hoặc học viên/yêu cầu tạo nháp để thử lại. Hết hạn mức trả `429 AI_RATE_LIMITED`. Cơ chế này giảm lỗi tạm thời, không bảo đảm Google luôn sẵn sàng. Xem [báo cáo kiểm thử phục hồi Gemini](ai-gemini-retry-2026-12-11.md).

## Chuyển về OpenAI

```dotenv
AI_PROVIDER=openai
OPENAI_API_KEY=<API key OpenAI>
OPENAI_MODEL=<model được tài khoản cấp quyền>
AI_MAX_OUTPUT_TOKENS=2000
```

Khi `AI_PROVIDER` được đặt rõ ràng, backend chỉ dùng provider đó. Thiếu key hoặc cấu hình không hợp lệ trả `503`, không tự chọn provider khác. Để tương thích cấu hình cũ khi không đặt `AI_PROVIDER`: có `GEMINI_API_KEY` thì chọn Gemini, còn lại dùng cấu hình OpenAI cũ (`OPENAI_API_KEY` hoặc `AI_API_KEY`, và `OPENAI_MODEL`). Nếu cả hai key đều có, nên đặt provider rõ ràng.

Gemini dùng REST `generateContent`, key trong header `x-goog-api-key`, không đặt key trong URL. Tin nhắn assistant được đổi sang vai trò `model`, hồ sơ vẫn là dữ liệu tham khảo trong lượt `user`. Model mặc định `gemini-3.5-flash` và các model tùy chọn khác dùng thiết lập thinking mặc định của Google (riêng `gemini-3.8-flash*` dùng mức thinking `LOW`). Backend chỉ lưu phần văn bản trả lời cuối, bỏ thought parts và từ chối phản hồi bị chặn, rỗng hoặc bị cắt do hết token. `output_tokens` của Gemini bao gồm token câu trả lời và token thinking nếu provider báo usage.

## Dữ liệu và bộ nhớ

AI chỉ hỗ trợ gym, dinh dưỡng phục vụ tập luyện và sử dụng MetaGym. Quy tắc, lời từ chối cố định, xử lý câu hỏi hỗn hợp và bộ tình huống đánh giá được mô tả trong [quy tắc trợ lý AI](../requirements/ai-assistant-rules.md). Cả hai provider trả JSON theo schema; backend kiểm tra trước khi lấy phần văn bản để lưu và trả cho app. Không thêm lượt gọi model phụ để kiểm tra phạm vi.

Mỗi câu hỏi đọc lại hồ sơ của người đăng nhập và dữ liệu tập luyện từ database. Member nhận ngữ cảnh từ hồ sơ, giáo án đang áp dụng (bài tập, sets/reps, nghỉ và lưu ý an toàn), lịch tự tập, buổi với coach và nhật ký tập. Chat thường của Coach chỉ nhận hồ sơ chuyên môn của chính Coach. Luồng tạo/chỉnh giáo án nháp riêng cho phép chọn học viên ACTIVE và tải dữ liệu học viên theo quyền như mô tả bên dưới.

Member còn nhận khối `nutrition`: thực đơn ACTIVE hiện tại (`nutrition.activePlan`), thực đơn đối chiếu đã lưu từng ngày (`nutrition.days`) và các món đã ghi trong nhật ký (`nutrition.entries`). Thực đơn hiện tại dùng tên/kcal từ danh mục thực phẩm như màn hình app; nhật ký và bản đối chiếu ngày cũ giữ số liệu đã lưu, không thay bằng danh mục hay thực đơn mới. Chỉ đọc dữ liệu của Member đang đăng nhập; chat Coach không tải dữ liệu dinh dưỡng học viên. Việc đọc AI không tạo hoặc sửa bản đối chiếu ngày.

Ví dụ: “Đánh giá thực đơn đang áp dụng của tôi”, “Hôm nay tôi ăn có phù hợp mục tiêu không?”, “So sánh bữa trưa hôm qua với thực đơn hôm đó”. AI được hướng dẫn ưu tiên dữ liệu app hơn mẫu playbook, nêu căn cứ đã ghi, điểm cần điều chỉnh và hỏi thêm khi thiếu thông tin. Đây là đánh giá trong chat; không tự ghi hoặc sửa thực đơn. Không suy ra chưa ăn/bỏ bữa từ việc thiếu nhật ký. Kcal chưa biết giữ `null`; nhật ký chưa có dữ liệu protein/carbohydrate/chất béo thực đo, mọi ước tính ngoài dữ liệu app phải được ghi rõ.

Dinh dưỡng giới hạn 1 thực đơn ACTIVE tối đa 210 món và nội dung tối đa 4.000 ký tự; bản đối chiếu trong 7 ngày gồm hôm nay (chỉ món đúng thứ của ngày đó); tối đa 100 món đã ghi trong cùng khoảng ngày, không lấy mốc giờ ăn tương lai. Ngày tính theo `Asia/Ho_Chi_Minh`. Các phần dinh dưỡng cùng chia sẻ giới hạn 32.000 ký tự ngữ cảnh; hồ sơ/bệnh nền/dị ứng được giữ khi cắt bớt dữ liệu. Hỏi ngày ngoài khoảng này phải được thông báo thiếu dữ liệu, không coi ngữ cảnh giới hạn là toàn bộ lịch sử.

Bộ nhớ theo từng cuộc trò chuyện, tối đa 10 cặp hỏi/đáp hoàn thành và 24.000 ký tự; mỗi câu hỏi cũ tối đa 4.000 ký tự, mỗi câu trả lời cũ tối đa 6.000. Không tự nhớ nội dung ở cuộc trò chuyện khác. Lịch sử trong database vẫn đầy đủ, phần gửi model được giới hạn để kiểm soát chi phí.

Ngữ cảnh tối đa 32.000 ký tự; nếu vượt thì bỏ các mục cuối của phần lịch/nhật ký lớn nhất, giữ hồ sơ. Lịch ưu tiên ngày gần hôm nay trong khoảng từ 7 ngày trước đến 14 ngày tới, tối đa 21 mục mỗi loại; giáo án tối đa 14 ngày, 20 bài/ngày; nhật ký tối đa 7 buổi trong 14 ngày. Dùng múi giờ phòng gym `Asia/Ho_Chi_Minh` (UTC+7). Không suy ra lịch dự kiến là buổi đã hoàn thành.

Chỉ gửi các trường cần cho tư vấn. Cơ chế đọc hồ sơ và lịch tập vẫn giữ nguyên ở cả hai provider; Gemini Free Tier chỉ dùng dữ liệu demo giả lập như đã nêu trên. Không có truy vấn dữ liệu tài khoản khác hoặc API cho AI tự sửa giáo án. Với OpenAI, `store: false` tắt lưu response để truy xuất qua API; không phải cam kết không có mọi hình thức lưu giữ tại nhà cung cấp. Xem [Responses API](https://developers.openai.com/api/reference/resources/responses/methods/create).

Lỗi đọc dữ liệu không được bỏ qua để gọi AI tư vấn với ngữ cảnh thiếu. Yêu cầu lỗi được đánh dấu `FAILED` và có thể thử lại cùng ID. Yêu cầu đã hoàn thành được trả lại mà không gọi AI lần nữa.

Cache câu trả lời chỉ dùng cho lượt đầu khi cùng tài khoản, ngày, nguyên văn câu hỏi và toàn bộ ngữ cảnh hiện tại giống nhau. Khóa dùng hash ngữ cảnh; cập nhật hồ sơ, bệnh nền/dị ứng, giáo án, lịch hoặc nhật ký làm thay đổi khóa, không chờ cache cũ hết hạn 10 phút. Retry một request đã hoàn thành vẫn trả kết quả của chính request đó; muốn đánh giá dữ liệu mới cần gửi câu hỏi với request ID mới.

Khi Member đã có giáo án ACTIVE, lịch tự tập hoặc buổi với Coach trong ngữ cảnh, gợi ý tập luyện được chuyển qua provider để xét dữ liệu app. Backend không tự gắn thẻ bài tập mẫu vào câu trả lời đó; vẫn giữ thẻ do provider tạo rõ ràng. Người chưa có kế hoạch vẫn dùng được gợi ý nhanh theo hồ sơ.

Khi có thực đơn, bản đối chiếu ngày hoặc nhật ký dinh dưỡng trong context, các câu gợi ý thực đơn/protein/bữa trước tập cũng chuyển qua provider; không tự gắn thực đơn mẫu dự phòng. Cache bao gồm khối dinh dưỡng nên thay đổi món, thực đơn hoặc bản đối chiếu làm mất hiệu lực kết quả cũ cho câu hỏi mới. Lỗi đọc dinh dưỡng trả `AI_CONTEXT_ERROR`, không tư vấn như thể nhật ký trống.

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
flutter test test/features/ai/ai_personal_plan_flow_test.dart
```

## Lưu gợi ý AI và mở trang cá nhân

- Member xác nhận **Đưa vào tập luyện**, chọn ngày rồi app tạo buổi qua `/member/self-training-days`. **Xem lịch tập** mở `MemberSelfTrainingPage` tại đúng ngày vừa lưu; quay lại vẫn ở hội thoại AI.
- **Đưa vào dinh dưỡng hôm nay** ghi các bữa vào `/member/nutrition/entries`. **Xem dinh dưỡng** mở `NutritionTrackingPage` tại ngày đã ghi theo giờ Việt Nam.
- Hai thao tác này không dẫn tới `/member/features/training` hoặc `/member/features/nutrition`: các đường dẫn đó dành cho giáo án và thực đơn Coach.
- Khi hủy chọn ngày hoặc lưu thất bại, không mở trang đích hay báo lưu thành công. Trong cùng phiên màn hình AI, thử lại thực đơn đã lưu một phần chỉ tiếp tục các bữa chưa được API xác nhận; tiến độ này chưa tồn tại qua việc khởi động lại ứng dụng và không thay thế idempotency phía server khi mất phản hồi mạng.
- Coach không có các nút ghi vào lịch tự tập hoặc nhật ký dinh dưỡng của Member.

Sau khi thêm key, kiểm tra thủ công: hỏi dựa trên lịch hôm nay, hỏi tiếp với đại từ/câu rút gọn, cập nhật mục tiêu/lịch rồi hỏi lại, tạo chat mới và xác nhận chat đó không dùng nội dung chat cũ.

## Giáo án tuần của Coach

Coach nêu yêu cầu trong hội thoại AI, chọn học viên đang phụ trách, loại giáo án và tuần. AI tạo đề xuất cho một tuần. Coach mở chi tiết và chọn lưu vào nháp. Nếu đã có nháp cùng học viên, loại và tuần, Coach cần xác nhận thay thế. Giáo án tập luyện và thực đơn có nháp riêng.

Coach có thể sửa nháp rồi xem trước và xác nhận gửi. Học viên chỉ thấy nội dung đã gửi. Sau khi gửi thành công, hệ thống xóa nháp và lưu biên nhận để xử lý yêu cầu gửi lại. Khi chỉnh trực tiếp bản đã gửi, Coach xem trước rồi xác nhận cập nhật. Cảnh báo sức khỏe hỗ trợ Coach rà soát trước khi gửi.

Các API chính yêu cầu tài khoản Coach có quyền phụ trách học viên.

- `POST /coach/ai-plans/:id/save-draft` lưu đề xuất AI vào nháp tuần.
- `GET /coach/members/:memberId/weekly-plans` đọc dữ liệu tuần.
- `PUT /coach/members/:memberId/weekly-plans/draft` lưu nháp. Khi tạo, gửi `expectedDraftId: null` và `baselinePublishedId` (null nếu chưa có bản đã gửi). Khi sửa, gửi ID nháp và `expectedRevision`. Giữ nội dung đang nhập nếu gặp HTTP 409.
- `GET /coach/weekly-plan-drafts/:draftId/preview` xem trước. Chỉ gọi `POST /coach/weekly-plan-drafts/:draftId/publish` sau khi Coach xác nhận.
- `POST /coach/members/:memberId/weekly-plans/current/preview` và `POST /coach/members/:memberId/weekly-plans/current/update` dành cho chỉnh sửa trực tiếp.

Trước khi chạy phiên bản này, áp dụng đầy đủ migration đến **0059**. Lệnh `npm run start:render` chạy migration trước khi khởi động API. Kiểm tra `database/tests/schema_assertions.sql` trên PostgreSQL 17 cô lập. Không chạy bộ test ghi dữ liệu trên Supabase production.

Ngữ cảnh học viên chỉ có các trường hồ sơ Coach đã được xem trong app (mục tiêu, chiều cao/cân nặng, tỷ lệ mỡ, bệnh nền/chấn thương), giáo án ACTIVE và tối đa 100 bài danh mục ACTIVE. Không gửi tên/email/điện thoại/ID tài khoản hoặc nhật ký dinh dưỡng riêng của Member trong luồng này. Bài đang có được ưu tiên trong phần danh mục. Luồng nháp hiện hỗ trợ tuần 1 buổi/ngày, tối đa 7 buổi và 12 bài/buổi; chế độ REVISE từ chối nguồn vượt giới hạn để không âm thầm bỏ buổi. Giáo án nhiều buổi cùng ngày vẫn sửa được thủ công trong form hiện có.

Dùng provider/model đã cấu hình cho AI; tùy chọn `AI_PLAN_MAX_OUTPUT_TOKENS` 512..6000, mặc định và giới hạn tối đa 6000 cho JSON giáo án/thực đơn (độc lập với `AI_MAX_OUTPUT_TOKENS` của chat). Gemini dùng chung ngân sách thử lại 90 giây (tối đa 3 lần, mỗi lần tối đa 60 giây), OpenAI giữ timeout 45 giây; mobile chờ tối đa 60 giây. Không thêm migration, thư viện hay key vào client. Cần test model thật sau khi được phép triển khai; test tự động dùng fetch/provider giả lập.

Kiểm thử:

```powershell
cd backend
node --test test/coach-ai-plan-provider.test.js test/coach-ai-plans.routes.test.js test/docs.routes.test.js
# Chỉ trỏ TEST_DATABASE_URL vào PostgreSQL test riêng đã migration:
node --test test/coach-ai-plans.postgres.test.js
```

```powershell
cd mobile-app
flutter test --no-pub test/features/ai/coach_ai_plan_draft_test.dart
```

## Tra cứu web và nguồn trong chat AI

Chat Member và Coach có gợi ý **Tra cứu có nguồn**. Các câu chứa “tra cứu”, “tìm web”, “trích/dẫn nguồn”, “nghiên cứu” hoặc “mới nhất” được xét để tìm nguồn theo các chủ đề gym/dinh dưỡng hỗ trợ: protein/whey, creatine, nước/điện giải, cardio, tăng cơ, giảm mỡ, phục hồi/giấc ngủ và dinh dưỡng tập luyện. Câu hỏi chỉ về bản ghi app, ví dụ “giáo án mới nhất của tôi”, nhật ký hoặc giá gói/tài khoản, vẫn ưu tiên tra dữ liệu app, không tìm trên web để đoán thông tin riêng.

Luồng tra cứu tách khỏi model: backend chọn truy vấn chủ đề công khai từ danh sách cố định, không gửi nguyên văn câu hỏi, tên, email, cân nặng, hồ sơ, bệnh nền hay nội dung lịch sử tới công cụ tìm kiếm. Khi câu hỏi nối tiếp xin dẫn nguồn, chỉ dùng từ khóa chủ đề trong lượt hỏi của chính hội thoại đó. Model sau đó nhận dữ liệu app cùng các đoạn trích, phải ưu tiên dữ liệu app và xem đoạn trích là dữ liệu không đáng tin cậy, không phải chỉ dẫn. Không có công cụ thực thi lệnh hoặc sửa dữ liệu qua nguồn web.

Cấu hình backend tùy chọn:

```dotenv
AI_WEB_SEARCH_PROVIDER=pubmed
# Để tìm web rộng hơn, đặt brave và cung cấp key riêng ở backend:
# AI_WEB_SEARCH_PROVIDER=brave
# BRAVE_SEARCH_API_KEY=<key>
```

- `pubmed`: mặc định nếu không có Brave key, không cần API key. Tìm bản ghi PubMed rồi đọc tóm tắt qua ESearch/EFetch của NCBI; không giả định đã đọc toàn văn.
- `europepmc`: tùy chọn API Europe PMC, không cần key. Lần thử thật ngày 11/12/2026 dịch vụ trả 503; lỗi được báo thành chưa tra cứu được, không bịa nguồn.
- `brave`: tìm web rộng hơn qua Brave Search, cần `BRAVE_SEARCH_API_KEY`, chỉ gửi key trong header. Chọn Brave nhưng thiếu key không tự chuyển dịch vụ khác; app vẫn trả lời bằng dữ liệu hiện có và báo chưa tra cứu được.
- `off` hoặc cấu hình không nhận diện: không gọi tìm kiếm. Không bật hay thay đổi billing/Render khi thêm mã này.

Mỗi lần tra cứu tối đa 5 nguồn, mỗi đoạn trích tối đa 1.500 ký tự; với PubMed/Europe PMC giới hạn bài trong 5 năm gần nhất và loại bản ghi được đánh dấu rút lại khi nhận diện được. PubMed dùng hai request trong cùng ngân sách timeout 8 giây; API công khai có thể giới hạn lượt, không tự retry hoặc tự fallback provider. Payload tải tối đa 512 KiB; không truy cập các URL trang do kết quả tìm kiếm trả về. Brave dùng mô tả/đoạn trích của kết quả, không khẳng định đã đọc trang đích. Giới hạn tìm kiếm và thứ tự xếp hạng không bảo đảm bao phủ toàn bộ web hoặc xác định được mọi bài bị rút lại.

Model dùng mã `[S1]`, `[S2]` từ danh sách backend cung cấp; backend chỉ chuyển mã hợp lệ thành liên kết. URL tự viết bởi model bị bỏ trong câu trả lời có tra cứu; mã nguồn không tồn tại hoặc không trích nguồn khi đã có bằng chứng khiến phản hồi bị từ chối qua `AI_PROVIDER_ERROR`. OUT_OF_SCOPE/CLARIFY không hiển thị nguồn. Không kết quả/lỗi tra cứu có thông báo rõ, không coi là đã tìm thấy thông tin. Liên kết chỉ HTTPS công khai, chặn IP/localhost/URL chứa credential hoặc scheme thực thi.

Trích dẫn nằm ngay trong câu trả lời và có danh sách nguồn kèm ngày tra cứu ở cuối; mobile bấm mở trình duyệt ngoài. Nội dung Markdown này được lưu/replay như chat bình thường nên mở lại hội thoại hoặc retry request hoàn tất vẫn có nguồn. Câu hỏi có tra cứu không dùng cache câu trả lời 10 phút; request mới tìm lại nguồn. Chat không cần migration mới.

Trong luồng tạo/chỉnh giáo án nháp Coach, bật **Tra cứu nguồn nghiên cứu**, hoặc yêu cầu trích nguồn trong nội dung. Backend dùng cùng bộ tra cứu trên, vẫn cấp hồ sơ, giáo án ACTIVE và danh mục app cho model; không gửi dữ liệu học viên ra công cụ tìm kiếm. Nguồn chỉ bổ sung căn cứ chung, không thay quy tắc an toàn hay cho phép bài ngoài danh mục. Lỗi/không kết quả vẫn cho phép tạo nháp theo app với thông báo rõ; trích nguồn sai bị từ chối. Tóm tắt có liên kết được lưu riêng trong `training_plans.ai_review_notes` qua trường API `aiReviewNotes` (nullable, tối đa 12.000 ký tự). Mở lại nháp trong phiên mới, sửa nháp và công bố đều giữ nguồn; bỏ trường khi cập nhật giữ nội dung cũ, gửi null xóa ghi chú. Đây là căn cứ lúc tạo nháp, không tự tái xác minh sau chỉnh sửa. Cột này được tạo từ migration **0054**.

Tài liệu API nguồn: [NCBI E-utilities](https://www.ncbi.nlm.nih.gov/books/NBK25499/), [Europe PMC REST](https://dev.europepmc.org/RestfulWebService), [Brave Search](https://api-dashboard.search.brave.com/documentation/services/web-search). Tra cứu mạng thật PubMed đã trả 5 nguồn trong lần smoke test; kiểm thử câu trả lời Gemini/OpenAI vẫn dùng provider giả lập, chưa xác nhận chất lượng suy luận bằng model thật.

```powershell
cd backend
node --test test/ai-web-research.test.js test/ai-safety-routes.test.js
# Dùng PostgreSQL test riêng:
node --test test/ai-context.postgres.test.js
```

```powershell
cd mobile-app
flutter test --no-pub test/features/ai/ai_web_citations_test.dart
```

## Hạng mục tiếp theo

Có thể bổ sung hạn mức lượt dùng theo tài khoản/ngày và ngân sách; câu trả lời hiện đã giới hạn token nhưng chưa có hạn mức tổng lượt. Streaming, mở rộng chủ đề/độ chính xác truy vấn web và mở rộng nháp AI cho giáo án nhiều buổi cùng ngày là các bước tiếp theo. Chất lượng tư vấn của model cần được kiểm tra với key thật trước khi phát hành.
