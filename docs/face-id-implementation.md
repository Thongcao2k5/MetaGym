# FaceID MetaGym: camera Android và xác nhận giao dịch thử nghiệm

## Phạm vi

Module mới `backend/src/modules/face-id/` sử dụng Human 3.3.6, cùng mô hình với demo cũ. CPU inference chạy trong worker riêng, dùng model đóng gói cục bộ. Mẫu được backend tạo từ ảnh, mã hóa AES-256-GCM và lưu theo hội viên. Ảnh không được lưu vào database. Dữ liệu FaceID không được đưa vào cache/hàng đợi offline của app.

Hai điểm nối backend hiện có: đăng ký router trong `app.js` và kiểm tra quyền FaceID trong transaction tạo thanh toán, sau bước tính số tiền hiện có. Không thay đổi công thức giá/voucher, cổng ZaloPay hiện tại, callback, đối soát hoặc kích hoạt gói. Tắt tính năng thì điểm nối không truy vấn bảng FaceID.

## Giới hạn sử dụng

Đây là bản nhận diện camera thường, CHƯA có liveness/chống ảnh hoặc video phát lại đáng tin cậy. Không coi vòng oval là bằng chứng người thật. Backend từ chối bật module khi `NODE_ENV=production`. Chỉ dùng tài khoản và giao dịch thử nghiệm. Tài khoản hội viên Android được hỗ trợ; iOS/web và điểm danh tại quầy chưa được nâng cấp trong phạm vi này.

Ngưỡng similarity giữ ở 0.60 để tương thích demo; đó không phải tỷ lệ chính xác. Cần hiệu chỉnh và kiểm thử người thật trước khi đánh giá chất lượng. Mỗi tài khoản hiện liên kết một thiết bị cho đăng nhập FaceID; đăng ký lại thu hồi thiết bị cũ. Không lưu mật khẩu hoặc dùng tài khoản demo để đăng nhập FaceID thật.

## Cấu hình và chạy thử (PowerShell)

1. Cài dependencies trong `backend` bằng `npm ci`; trong `mobile-app` bằng `flutter pub get`.
2. Kiểm tra các migration đang chờ trước khi chạy `npm run db:migrate`. Migration mới `0049_face_id` tạo bốn bảng riêng và sửa đúng đoạn mô tả FaceID mặc định cũ (nếu chưa được admin chỉnh); không sửa/xóa dữ liệu giao dịch cũ. Nếu có migration cũ khác chưa chạy, phải đánh giá riêng trước khi áp dụng vào database đang dùng. Migration down xóa dữ liệu FaceID và giữ mô tả minh bạch về quyền riêng tư.
3. Tạo khóa bằng `node -e "console.log(require('node:crypto').randomBytes(32).toString('hex'))"`. Lưu vào biến môi trường hoặc `.env` cục bộ, không commit khóa:

```dotenv
ENABLE_FACE_ID=true
FACE_ID_ENCRYPTION_KEY=<64 ký tự hex từ khóa đã tạo>
```

Giữ khóa ổn định qua các lần khởi động và bảo vệ cùng bản sao lưu. Mất khóa thì không thể giải mã mẫu cũ; cần người dùng xác thực mật khẩu để xóa/đăng ký lại. Các biến môi trường thanh toán hiện có giữ nguyên. Khởi động backend bằng lệnh hiện tại của dự án, ở môi trường development/test.

4. Chạy app Android với các cấu hình API hiện đang sử dụng, bổ sung `--dart-define=ENABLE_FACE_ID=true`. Không dùng `ENABLE_FACE_ID_DEMO` để bật module mới. Khi cả hai cờ bật, màn hình quản lý mới thay cho demo cũ.

## Thao tác thử

1. Đăng nhập hội viên bằng mật khẩu, vào Hồ sơ → Bảo mật → Xác thực khuôn mặt, hoặc nút đăng ký khuôn mặt tại Gói tập.
2. Đọc thông báo giới hạn, chọn đăng ký và nhập mật khẩu tài khoản. Đưa mặt vào oval, bấm quét. Khi thành công, mẫu lưu trên server và liên kết thiết bị lưu trong Flutter Secure Storage.
3. Tắt/mở lại màn hình để kiểm tra trạng thái vẫn còn. Bật/tắt đăng nhập hoặc thanh toán, đăng ký lại và xóa mẫu đều yêu cầu mật khẩu.
4. Đăng xuất, nhập email, bấm đăng nhập bằng khuôn mặt. App tự mở camera và chụp sau khi camera sẵn sàng; nếu thất bại, căn mặt rồi bấm thử lại. Mỗi lần thử tạo challenge mới.
5. Chọn gói/voucher rồi bấm thanh toán. Nếu đã bật xác thực thanh toán, app mở camera và hiển thị tên gói/số tiền. Hủy hoặc sai mặt sẽ không gửi yêu cầu tạo thanh toán.
6. Đúng khuôn mặt chỉ cấp quyền tiếp tục checkout. Giao dịch vẫn PENDING cho đến khi backend xác nhận cổng thanh toán. Không dùng kết quả quét để tự đặt SUCCESS.

## Bảo vệ giao dịch

Challenge có hạn hai phút, dùng một lần. Quyền thanh toán có hạn 90 giây, gắn tài khoản, phiên đăng nhập, phiên bản mẫu, gói, cổng, voucher và số tiền. Quyền được tiêu thụ trong cùng transaction tạo payment. Nếu transaction rollback, quyền không bị mất. Retry cùng idempotency key trả lại giao dịch cũ; dùng quyền cho giao dịch mới bị từ chối.

Đổi/xóa mẫu hoặc thay cài đặt thu hồi challenge cũ. Đổi mật khẩu làm thay đổi session version nên liên kết FaceID cũ không thể đăng nhập; cần đăng ký lại. Có giới hạn 30 yêu cầu FaceID/15 phút theo IP và định danh; không dùng chung bộ đếm với đăng nhập mật khẩu. Khi camera, mạng hoặc bộ nhận diện lỗi, app không tự bỏ qua xác thực.

## Kiểm thử

Backend dùng `node --test test/face-id.test.js`. Với database TEST đã migrate, thêm `test/face-id.postgres.test.js` và cấu hình `TEST_DATABASE_URL` chỉ tới database tách biệt; không chạy test lên database thật. Test PostgreSQL dùng model giả để kiểm tra nghiệp vụ; test CPU chạy mô hình Human thật với ảnh trống, không chứng minh độ chính xác nhận diện người.

Flutter: `flutter test test/features/face_id`. Chạy thêm test đăng nhập, membership, profile và offline để kiểm tra hồi quy. Kiểm thử camera/nhận diện trực tiếp cần thiết bị Android; unit/widget test không thay thế bước này.
