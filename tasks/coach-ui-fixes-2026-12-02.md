# Sửa hai lỗi luồng Coach — 02/12/2026

Nhánh: `fix/mobile/coach-online-followups`. Chỉ xử lý CUI-01 và CUI-02 từ báo cáo UI cùng ngày; các vấn đề bố cục, vùng chạm và tương phản còn lại giữ nguyên để review riêng.

## CUI-01 — Gói PT & Bảng giá

Commit `6df3a1c`: `CoachOffersPage` khi người xem là Coach chỉ tải `/coach-packages` và thông tin Coach. Không gọi danh sách giữ suất, báo giá Member, memberships, entitlements, relationship hoặc khai báo thể trạng của Member.

Commit bổ sung `3cb42d5` bỏ cả nhãn Chọn gói/Đã chọn và trạng thái chọn trên thẻ catalog Coach. Thẻ chỉ để đọc; Member vẫn giữ lựa chọn gói.

Coach xem giá niêm yết và quyền lợi; không có chọn gói để mua, khai báo sức khỏe hay checkout. Cả điểm vào Home và Profile vẫn sử dụng cùng màn đã sửa. Luồng Member giữ báo giá có thẩm quyền và điều kiện checkout hiện tại.

Regression mới: `mobile-app/test/features/coaching/coach_offers_coach_view_test.dart`. Adapter từ chối mọi API ngoài hai API đọc được phép; test xác nhận catalog hiển thị, không có UI checkout và có thể thử lại khi catalog trả lỗi 503. Chạy cùng các test checkout/quote Member hiện có.

## CUI-02 — Chat CSKH báo thành công giả

Commit `6ad9366`: modal ghi rõ **Chat CSKH · Chưa khả dụng**, hướng người dùng sang hotline/email. Bỏ badge trực tuyến, lời hứa phản hồi hai phút và thông báo “Đã mở phòng chat”. Bấm mục chat chỉ giải thích tình trạng chưa khả dụng.

Đây là sửa phản hồi UI sai sự thật, **không phải triển khai dịch vụ chat CSKH mới**. Hiện chưa có API support conversation tương ứng trong hệ thống. Giữ các mục hotline/email; lượt này không chứng nhận tổng đài hay địa chỉ email thực sự có nhân viên phục vụ.

Test modal đã cập nhật để chặn badge/SLA và thông báo thành công giả; tiếp tục kiểm tra các kênh khác và ma trận responsive của trang Profile.

## Kiểm chứng

- RED: test mới tái hiện catalog Coach bị chặn bởi API Member; test support phát hiện badge trực tuyến không có căn cứ.
- Focused: **38/38 pass**, gồm catalog Coach, retry, checkout Member, quote lỗi/khôi phục và Profile settings/support.
- Toàn bộ Flutter: **498/498 pass**, exit 0.
- `flutter analyze --no-fatal-infos`: exit 0; 0 error, 0 warning, 12 info có sẵn ngoài các file sửa.
- `git diff --check`: pass; các cảnh báo line ending của file local cũ không phải lỗi diff.
- Sau bước hoàn thiện thẻ chỉ đọc: chạy lại toàn bộ Flutter **498/498 pass**, exit 0; `dart analyze` trên cả 4 file source/test thay đổi: **No issues found**, exit 0.
- APK debug dùng API Render, `APP_ENV=production`, `ENABLE_LOCAL_DEMO=false`: build thành công; đã cài lên emulator. Có cảnh báo plugin KGP hiện tại từ LiveKit/WebRTC, không chặn build và không xử lý ngoài phạm vi task.
- Bảng giá từ Home và Profile đã được kiểm tra trực tiếp trên emulator: 3 gói 2.500.000đ / 4.500.000đ / 6.200.000đ, số buổi/thời hạn đúng catalog; không còn lỗi quyền, khai báo thể trạng, nút chọn hoặc thanh toán cho Coach.
- Ảnh: [Home → Bảng giá](evidence/coach-ui-fixes-2026-12-02/13-final-catalog-home.png), [Profile → Bảng giá](evidence/coach-ui-fixes-2026-12-02/16-final-catalog-profile.png).
- CSKH đã kiểm tra trên APK cuối: modal không có badge trực tuyến/SLA; bấm mục chat hiện đúng hướng dẫn chưa khả dụng, không còn thông báo đã mở chat. Ảnh: [Modal](evidence/coach-ui-fixes-2026-12-02/24-final-support-modal.png), [Phản hồi thực tế](evidence/coach-ui-fixes-2026-12-02/25-final-support-message.png).

Không thay đổi backend/DB/migration, không mở thêm quyền Coach và không bật local demo. Các file local có trước được giữ nguyên. Hai commit sửa hiện ở local; chưa push/merge/deploy trong lượt này.

## Đồng bộ màu card Gói PT theo yêu cầu tiếp theo

Card Coach, ba card gói và card ghi chú của role Coach dùng cùng `surfaceSolid` / `borderSolid` từ theme thay cho kính trong. Màu nền không còn bị ảnh phía sau làm lệch tông; giữ accent cam và badge Phổ biến. Luồng Member giữ nguyên cách hiển thị/chọn gói.

Đã chạy 10/10 test catalog/checkout/quote hiện có, build APK online/demo=false thành công, cài và xem trực tiếp trên emulator. [Ảnh sau đồng bộ](evidence/coach-ui-fixes-2026-12-02/29-pt-card-colors.png).

**Đính chính theo phản hồi của chủ dự án:** bản graphite ở trên không đúng tông app mong muốn. Đã khôi phục cùng token Warm Smoked Glass của app cho card Coach, các gói PT và ghi chú. Không dùng nền graphite đen cho trang này. Ảnh graphite ở trên chỉ là lịch sử phương án đã bị từ chối, không phải phương án cuối.

Đã chạy lại 2 test catalog Coach, build/cài APK online thành công và kiểm tra màu trên emulator. [Ảnh cuối — kính ấm đã khôi phục](evidence/coach-ui-fixes-2026-12-02/31-pt-warm-restored.png).
