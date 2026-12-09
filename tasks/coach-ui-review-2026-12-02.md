# Rà soát giao diện Coach trên emulator — 02/12/2026

## Kết luận

Đã kiểm tra trực tiếp ứng dụng Android, chụp và tuyển chọn **51 ảnh** của các màn/trạng thái Coach. Có **2 lỗi luồng P1**, **6 vấn đề UI/UX P2**, **2 đề xuất tổ chức/thiết kế P3**. Đây là review giao diện và thao tác tại các màn đã mở, không phải xác nhận toàn bộ nghiệp vụ hoặc dịch vụ ngoài hoạt động.

Hai việc cần xử lý trước: **Gói PT mở màn dành cho Member** và **chat CSKH báo thành công nhưng không mở chat**. Các lỗi chạm nhỏ, tương phản, form và mật độ bố cục nên sửa trong lượt hoàn thiện tiếp theo.

- [Gallery đầy đủ — mở ảnh gốc](evidence/coach-ui-2026-12-02/index.html)
- [Bảng ảnh các vấn đề nổi bật](evidence/coach-ui-2026-12-02/issues-overview.jpg)
- [Tổng quan 1](evidence/coach-ui-2026-12-02/overview-1.jpg) · [Tổng quan 2](evidence/coach-ui-2026-12-02/overview-2.jpg) · [Tổng quan 3](evidence/coach-ui-2026-12-02/overview-3.jpg) · [Tổng quan 4](evidence/coach-ui-2026-12-02/overview-4.jpg)

## Bản được kiểm tra và phương pháp

- Repository: `F:/MetaGym`; nhánh `fix/mobile/coach-online-followups`, HEAD lúc review `a6944aa`.
- APK đang cài cập nhật ngày 01/12/2026 12:24, version 1.0.0. APK được build từ `6cf45d2`; cây source tương đương bản sửa `c835327` đã cherry-pick sang nhánh mới. Không build bản khác hoặc pull thay đổi mới trong lượt này.
- Kết nối API Render thực: `https://metagym-api.onrender.com/api/v1`; local demo tắt trong bản build đang kiểm tra.
- Coach: `coach@gmail.com`; 1/8 học viên, Member test chính có Gym/PT hoạt động. Không đưa mật khẩu/token vào báo cáo hoặc gói ảnh.
- AVD `Pixel_6_Pro`, `emulator-5554`, ảnh gốc 1440×3120. Density override 615 tương đương khoảng **374,6dp** chiều rộng; Home còn được kiểm tra density 560, khoảng **411,4dp**.
- Chữ mặc định 1,0× và mẫu 1,3×; màn dọc và Home/Lịch dạy màn ngang. Chế độ tối; có kiểm tra Cài đặt ở chế độ sáng.
- Điều khiển ADB theo yêu cầu trước của chủ dự án; ảnh lấy từ `screencap`, cây UI từ `uiautomator`. Ảnh gốc không sửa nội dung; contact sheet chỉ thu nhỏ và thêm tên màn ở ngoài ảnh.
- Đối chiếu spec và DESIGN của workspace thiết kế, DESIGN ứng dụng, brief Member–Coach và source Flutter hiện tại. Bảo toàn phong cách Futuristic Performance Glass đã duyệt.
- Impeccable: review native thủ công; detector DOM/web và overlay trình duyệt không áp dụng cho Flutter Android. Không dùng kết quả detector rỗng để kết luận native sạch lỗi.
- Không sửa source, không lưu hồ sơ/giáo trình/thực đơn, không gửi câu hỏi AI, tin nhắn hoặc thực hiện cuộc gọi. Chuyển theme phục vụ review rồi trả lại tối; font/density/xoay được trả về trạng thái ban đầu. Emulator để ở Home Coach.

## Danh sách vấn đề và bằng chứng

### CUI-01 — P1: Gói PT & Bảng giá mở sai luồng Member

**Tái hiện:** Home → Gói PT & Bảng giá. Home hiển thị 3 gói mở bán nhưng trang đích báo **“Chỉ Member được giữ suất thuê Coach”**, không hiện bảng giá. Profile cũng dùng cùng màn đích.

**Ảnh:** [Trang lỗi](evidence/coach-ui-2026-12-02/15-pt-packages-loaded.png), [Điểm vào trên Home](evidence/coach-ui-2026-12-02/08-home-bottom.png).

**Source:** `mobile-app/lib/features/coach/presentation/coach_home_page.dart:499`, `mobile-app/lib/features/profile/presentation/profile_page.dart:1106` mở `CoachOffersPage`; `mobile-app/lib/features/coaching/presentation/coach_offers_page.dart:203` tải quote checkout Member.

**Ảnh hưởng:** Coach không xem được thông tin đã được chính Home hứa hiển thị. Nút Thử lại không giải quyết sai role. Đây là lỗi route/tích hợp phía client, không phải chỉ màu sắc hay server ngẫu nhiên lỗi.

**Đề xuất / nghiệm thu:** Màn Coach chỉ đọc catalog giá và quyền lợi gói phù hợp quyền Coach, hoặc route riêng cho Coach. Không gọi quote/hold checkout dành cho Member. Cả hai điểm vào Home/Profile phải hoạt động; không cấp thêm quyền Member cho Coach để che lỗi.

### CUI-02 — P1: Chat CSKH báo đã mở nhưng không mở cuộc trò chuyện

**Tái hiện:** Profile → Tài khoản & bảo mật → Phòng tập & Hỗ trợ → Liên hệ hỗ trợ ngay → Chat trực tuyến với CSKH. Modal đóng, vẫn ở trang hỗ trợ; snackbar nói **“Đã mở phòng chat Hỗ trợ Meta Gym”**.

**Ảnh:** [Chọn kênh](evidence/coach-ui-2026-12-02/73-support-actions.png), [Kết quả sau bấm](evidence/coach-ui-2026-12-02/74-support-chat-result.png).

**Source:** `mobile-app/lib/features/profile/presentation/widgets/profile_secondary_pages.dart:2181`: nhánh chat chỉ gọi `onShowToast`, không điều hướng/tạo hoặc mở conversation.

**Ảnh hưởng:** Người dùng tưởng đã vào kênh hỗ trợ nhưng không thể nhắn tin. Modal còn có badge “Trực tuyến” và hứa phản hồi ~2 phút, chưa có trạng thái dịch vụ thực chứng minh trong màn này.

**Đề xuất / nghiệm thu:** Mở kênh CSKH thật và chỉ báo thành công sau khi mở; nếu chưa triển khai thì hiển thị rõ chưa khả dụng, không thông báo thành công. Rà lại badge trực tuyến/SLA và thông tin liên hệ tĩnh với chủ sản phẩm. Không kết luận số điện thoại/địa chỉ sai chỉ từ việc chúng hardcode. Chưa gọi hotline hay gửi email trong lượt này.

### CUI-03 — P2: Vùng chạm của nhiều chip nhỏ hơn 48dp

Đo node clickable đầy đủ ở density 615, font 1,0×; đổi pixel sang dp bằng `px / (615 / 160)`:

| Thành phần | Kích thước xấp xỉ | Ảnh |
|---|---|---|
| Giờ 06:00 trong lịch tuần | 54×32dp | [Lịch tuần](evidence/coach-ui-2026-12-02/09-workweek.png) |
| Tab Hôm nay của Lịch dạy | 81×44dp | [Lịch dạy](evidence/coach-ui-2026-12-02/39-sessions-loaded.png) |
| Chip Tất cả trong lịch sử | 60×34dp | [Lịch sử](evidence/coach-ui-2026-12-02/13-session-history-loaded.png) |
| Chip Tất cả trong thông báo | 60×30dp | [Thông báo](evidence/coach-ui-2026-12-02/16-notifications.png) |

**Source xác nhận:** `_SchedulePillButton` trong `coach_schedule_management_pages.dart:1888` dùng padding nhỏ, không có min hit area; `_SessionStatusSegmentButton` trong `coach_sessions_page.dart:1784` đặt minHeight 44.

**Đề xuất / nghiệm thu:** Có hit area tối thiểu 48×48dp; có thể giữ pill nhìn gọn, mở rộng vùng chạm ngoài pill nhưng không chồng lên vùng chạm bên cạnh. Kiểm tra cả font 1,0× và 1,3×. Đây là kích thước node UI cộng đối chiếu source, không phải suy từ vẻ nhỏ trên contact sheet.

### CUI-04 — P2: Chữ nhỏ trắng trên tab cam chưa đủ tương phản

**Ảnh:** [Tab Hôm nay](evidence/coach-ui-2026-12-02/39-sessions-loaded.png), [Tab Đã hủy](evidence/coach-ui-2026-12-02/40-sessions-cancelled.png).

`_SessionStatusSegmentButton` dùng nền `MetaGymTheme.brandOrange` = `#FF5E36`, chữ `#FFFFFF`, font 12, bold. Tương phản màu theo công thức WCAG là **3,04:1**, thấp hơn mức 4,5:1 cho chữ nhỏ. Không đánh đồng mọi nút cam đều cùng lỗi: nút dùng token cam đậm accessible cần đánh giá riêng.

**Đề xuất / nghiệm thu:** Giữ bản sắc coral, dùng nền cam accessible đã có hoặc biến thể viền/chữ cam trên graphite cho nhãn nhỏ. Xác nhận cặp màu active thực tế ở cả hai theme đạt chuẩn, không chỉ thay màu trong ảnh.

### CUI-05 — P2: Form thành quả xuyên nội dung phía sau, nhãn chỉ số bị cắt

**Ảnh:** [Mặc định](evidence/coach-ui-2026-12-02/22-outcome-form.png), [Mở bàn phím](evidence/coach-ui-2026-12-02/23-outcome-keyboard.png), [Chữ 1,3×](evidence/coach-ui-2026-12-02/69-outcome-form-font130.png).

Nội dung cũ phía sau nhìn xuyên qua cả vùng form, thêm nhiễu khi nhập số. Hai nhãn `% mỡ trước · tùy chọn` / `% mỡ sau · tùy chọn` bị rút gọn, mất dấu hiệu tùy chọn. Chữ lớn không khắc phục được. Form vẫn mở, cuộn và đóng được; chưa thấy bằng chứng thao tác bị khóa.

**Source:** `mobile-app/lib/features/coaching/presentation/coach_member_detail_page.dart:1434` dùng `overlayGlass`; hai ô hẹp đặt trong Row ở `:1535`, `:1554`.

**Đề xuất / nghiệm thu:** Tăng độ đặc của bề mặt form; nhãn đầy đủ ở ngoài ô hoặc tự chuyển một cột khi hẹp/chữ lớn. Phân nhóm Trước/Sau rõ ràng và giữ đơn vị kg/%; không bắt người dùng nhập để biết trường có tùy chọn hay không. Kiểm tra có bàn phím và màn ngang.

### CUI-06 — P2: Bộ chọn ngày chiếm quá nhiều chiều cao; chữ lớn bị cắt ở Home

**Ảnh:** [Chi tiết giáo trình](evidence/coach-ui-2026-12-02/28-training-detail.png), [Editor đầu trang](evidence/coach-ui-2026-12-02/31-training-editor-loaded.png), [Home chữ lớn](evidence/coach-ui-2026-12-02/58-home-font130.png).

Sáu chip ngày kèm tên xếp thành sáu hàng dọc ở 375dp, đẩy bài tập xuống dưới màn đầu. Ở Home 1,3×, nhãn “Dinh dưỡng”, “Tổng quan công việc”, “Lịch tuần” và số thông báo bị ellipsis. Đây là giảm khả năng quét thông tin; không có bằng chứng bản ghi mất hoặc toàn bộ nội dung không thể cuộn tới.

**Source:** `mobile-app/lib/features/training/presentation/training_plan_content.dart:258` dùng Wrap với nhãn ngày + tiêu đề dài; editor có cấu trúc tương tự.

**Đề xuất / nghiệm thu:** Bộ chọn ngày ngắn, tên ngày đã chọn hiển thị riêng hoặc dùng danh sách ngang có dấu hiệu cuộn. Home cho nhãn tác vụ xuống dòng/đổi bố cục khi text scale tăng. Giữ style hiện tại, không nhân dịp thay toàn bộ dashboard. Xác nhận chọn ngày cuối không cần cuộn xuyên một danh sách điều hướng dài trước khi đọc bài.

### CUI-07 — P2: Copy lịch tuần mang ngôn ngữ triển khai

**Ảnh:** [Lịch tuần](evidence/coach-ui-2026-12-02/09-workweek.png), [Chữ lớn](evidence/coach-ui-2026-12-02/60-workweek-font130.png).

Hướng dẫn cho Coach có nguyên câu “Lưu ý backend … (409)”. Form vẫn mở để chọn mẫu/giờ dù cảnh báo chung nói lịch có thể bị khóa. Không bấm lưu để tạo lỗi server trong lượt này; hành vi 409 với gói hiệu lực đã được kiểm tra ở lượt online trước.

**Source:** `mobile-app/lib/features/coach/presentation/coach_schedule_management_pages.dart:606`.

**Đề xuất / nghiệm thu:** Viết theo việc Coach cần làm, ví dụ lịch đang được bảo vệ vì có gói học viên hiệu lực. Dùng trạng thái khóa đã xác minh để vô hiệu hóa thao tác phù hợp hoặc giải thích rõ điều kiện được sửa. Không đưa từ backend/status HTTP vào copy thông thường.

### CUI-08 — P2: Màn gọi gắn nhãn học viên PT cho danh sách hội thoại

**Ảnh:** [Cuộc gọi](evidence/coach-ui-2026-12-02/44-calls-loaded.png), [Roster thật](evidence/coach-ui-2026-12-02/18-members-loaded.png).

Roster hiện có Member Test Coach 0112, nhưng “Gọi nhanh học viên (1)” liệt kê Thong từ danh sách trò chuyện và gắn “Học viên PT 1:1”. Member được phép trò chuyện trước khi mua gói, nên có hội thoại không đồng nghĩa đang là học viên phụ trách.

**Source:** `mobile-app/lib/features/calls/data/calls_service.dart:65` lấy `/conversations` và chỉ lọc `canSend`; `coach_calls_view.dart:299`, `:543` gắn nhãn học viên.

**Đề xuất / nghiệm thu:** Nếu là gọi nhanh liên hệ thì đặt đúng tên, không suy ra quan hệ PT từ canSend. Nếu mục tiêu chỉ học viên đang phụ trách thì lấy/join quan hệ active chính xác và phân biệt liên hệ khác. Không suy ra lỗ hổng quyền gọi từ screenshot; chưa bấm gọi, chưa xác nhận LiveKit.

### CUI-09 — P3: Yêu cầu đã kết thúc chiếm diện tích trang học viên mặc định

**Ảnh:** [Học viên](evidence/coach-ui-2026-12-02/18-members-loaded.png), [Chữ lớn](evidence/coach-ui-2026-12-02/65-members-font130-loaded.png).

Ngay sau một học viên active là bốn thẻ yêu cầu cũ đã xử lý, mỗi thẻ lặp tên và hiển thị toàn bộ lý do/phản hồi/admin note. Nhãn trạng thái đã rõ, không phải lỗi mất trạng thái; vấn đề là ưu tiên công việc.

**Đề xuất:** Đặt yêu cầu cần phản hồi lên trước; lịch sử đã giải quyết mặc định thu gọn hoặc tab riêng. Không xóa lịch sử/audit. Text `TEST_...` là fixture do lượt test trước tạo, không phải lỗi font hay dữ liệu ứng dụng tự bịa.

### CUI-10 — P3: Bề mặt tác vụ dày thông tin còn dùng nhiều kính ấm

**Ảnh:** [Lịch tuần](evidence/coach-ui-2026-12-02/09-workweek.png), [Form thành quả](evidence/coach-ui-2026-12-02/22-outcome-form.png), [Editor](evidence/coach-ui-2026-12-02/32-training-editor-day.png).

Các màn lịch/form vẫn mang khá nhiều mặt kính màu ấm và nền trang trí. Theo spec workspace, kính dành cho Home/navigation/card nổi bật; form, lịch, danh sách dày dùng graphite ổn định. Đây là đề xuất cân chỉnh vật liệu theo loại màn, không phải lệnh bỏ giao diện kính đã duyệt. Điểm xuyên chữ ở modal đã được tách thành CUI-05 có tác động cụ thể.

**Đề xuất:** Giữ Home/dock và accent, dùng bề mặt đặc hơn cho vùng nhập/đọc dài. Không redesign toàn ứng dụng trong một task sửa lỗi.

## Những điểm đang ổn

- Cấu trúc Coach riêng rõ: Học viên, Giáo trình, Dinh dưỡng, Lịch dạy; trạng thái có chữ đi kèm màu và icon.
- Các trang chi tiết có Back, form dài cuộn được, nhiều CTA lưu có vị trí cố định. Bàn phím ở form thành quả vẫn cho thấy hành động và có thể đóng.
- Hồ sơ Coach không còn tự có chứng chỉ/kinh nghiệm mẫu; avatar thực đã hiện ở Profile. Cài đặt giữ theme ở đúng trang cài đặt.
- Empty state lịch hôm nay, lịch sử cuộc gọi và khung giờ bận có giải thích. Các chip cài đặt từng sửa đạt vùng chạm lớn hơn nhóm lịch cũ; không kết luận toàn app đều thiếu 48dp.
- Chế độ sáng của trang Cài đặt vẫn đọc rõ; chữ 1,3× có wrap ở nhiều hàng. Chưa thấy crash hoặc log RenderFlex overflow trong mẫu log lấy cuối lượt, nhưng ellipsis và bố cục kém hiệu quả vẫn tồn tại.

## Phạm vi ảnh đã chụp

Home đầu/cuối; roster; hồ sơ học viên; outcome đã rút công khai và form gửi; chọn học viên giáo trình; danh sách/chi tiết/editor giáo trình; chọn học viên dinh dưỡng; editor và thêm món; lịch hôm nay rỗng/lịch hủy/chi tiết booking; lịch tuần; chặn ca; lịch sử; gói PT lỗi; thông báo; tin nhắn; gọi; AI; Profile/nhóm công việc; chuyên môn đầu/cuối; bảo mật; cài đặt tối/sáng; hỗ trợ/modal/kết quả chat; các mẫu chữ lớn và màn ngang.

Đây là **51 ảnh của màn/trạng thái**, không phải 51 route khác nhau. Manifest trong thư mục ảnh liệt kê tên từng file. Các ảnh loading/login/khởi động đen không đưa vào gallery.

## Giới hạn

- Chỉ một AVD Android; chưa chứng nhận iOS, tablet, TalkBack traversal, thiết bị vật lý, FPS hay GPU/performance. Không cho điểm tổng hiệu năng dựa vào ảnh.
- Màn ngang được xem ở Home/Lịch dạy; không suy ra tất cả form đều đã đạt landscape. Mẫu 411dp chỉ Home; Light chỉ Cài đặt.
- Account có 1 học viên; không chứng nhận roster lớn, tên cực dài hoặc tất cả tình huống mạng lỗi/offline. Một số text dài là dữ liệu fixture có chủ đích.
- Không kiểm tra cuộc gọi/AI/FCM thực vì các dịch vụ này được hoãn trước đó. Badge “Sẵn sàng” trên màn gọi không được coi là bằng chứng kết nối LiveKit thành công.
- Ba vấn đề ONL-03–05 từ báo cáo 01/12 vẫn chưa sửa; lỗi thực đơn **Member** và số liệu Home **Member** không nằm trong ảnh Coach hôm nay. Không gộp chúng vào số lỗi mới ở trên.
- Không commit/push/deploy báo cáo hoặc sửa source trong lượt này. Những sửa mobile đã push trước nằm trên nhánh fix, chưa mặc nhiên có ở develop.

## Thứ tự xử lý đề nghị

1. `/impeccable harden`: CUI-01 và CUI-02, nối đúng màn/luồng và bỏ thông báo thành công giả; test điều hướng và lỗi API.
2. `/impeccable audit` + `/impeccable adapt`: CUI-03/04, hit area và tương phản; kiểm tra component dùng chung ở cả hai theme.
3. `/impeccable layout` + `/impeccable typeset`: CUI-05/06, form thành quả và điều hướng ngày/chữ lớn.
4. `/impeccable clarify`: CUI-07/08, copy lịch và nhãn liên hệ gọi đúng dữ liệu.
5. `/impeccable distill`: CUI-09/10 nếu chủ sản phẩm duyệt phạm vi; giữ quyết định thiết kế đã chốt.
6. `/impeccable polish`: kiểm tra lại ảnh ở đúng dữ liệu, viewport và font của báo cáo sau khi sửa.

Lượt này chỉ bàn giao bằng chứng và đề xuất. Không cần phê duyệt thiết kế để hoàn tất việc chụp/review; việc chọn phạm vi sửa là bước tiếp theo riêng.
