# Meta Gym mobile

Ứng dụng Flutter được chia theo hai lớp chính:

- `lib/app`: khai báo ứng dụng và router.
- `lib/core`: cấu hình API, theme và API client dùng chung.
- `lib/features`: mã theo từng nghiệp vụ công khai, Member và Coach.

## Chạy theo môi trường

Android emulator dùng địa chỉ backend `http://10.0.2.2:3000/api/v1`:

```powershell
F:\flutter\bin\flutter.bat run --dart-define=APP_ENV=emulator
```

Flutter web hoặc Windows chạy cùng máy backend dùng loopback:

```powershell
F:\flutter\bin\flutter.bat run -d chrome --dart-define=APP_ENV=local
```

Production chỉ chấp nhận HTTPS. Nếu không truyền API_BASE_URL, ứng dụng dùng API production trên Render. Để kiểm thử với staging, truyền URL HTTPS của staging như sau.

```powershell
F:\flutter\bin\flutter.bat run --release `
  --dart-define=APP_ENV=production `
  --dart-define=API_BASE_URL=https://api.your-domain.com/api/v1
```

Có thể truyền `API_BASE_URL` để ghi đè URL ở môi trường local hoặc emulator.

### Build APK Android dùng API online và Face ID

Từ gốc repository, dùng script để luôn đóng gói cờ Face ID vào APK:

```powershell
.\scripts\build-android.ps1 -BuildNumber 4 -FlutterCommand F:\flutter\bin\flutter.bat
```

Chọn `BuildNumber` lớn hơn bản đã cài. Mặc định build debug để tiếp tục luồng
cài thử hiện có; thêm `-Mode release` khi cần bản release. Giữ cùng khóa ký
khi cài cập nhật. Có thể chọn backend HTTPS khác bằng `-ApiBaseUrl`.
File APK nằm trong `mobile-app/build/app/outputs/flutter-apk/`.

Backend phải được cấu hình Face ID riêng. Việc bật cờ trong APK không tự bật
module trên server. Không commit khóa backend hoặc `google-services.json`.

### Thử cuộc gọi qua Internet

Cả hai thiết bị dùng cùng URL HTTPS của backend MetaGym trong `API_BASE_URL`.
URL này cần kết thúc bằng `/api/v1`. Backend xử lý đăng nhập, lời mời gọi và
cấp token phòng. Sau khi nhận token, ứng dụng kết nối trực tiếp với LiveKit
Cloud để truyền âm thanh và video.

Để thử khi máy tính phát triển đã tắt, chạy Node.js và PostgreSQL trên hosting.
Với một dịch vụ Node.js như Render, đặt thư mục gốc là `backend`, lệnh build
là `npm ci`, lệnh chạy là `npm start`, và đường dẫn health check là
`/api/v1/health`. Cấu hình `NODE_ENV=production`, `DATABASE_URL`, `JWT_SECRET`,
`CORS_ALLOWED_ORIGINS` và ba biến `LIVEKIT_*` trong môi trường của dịch vụ.
Khởi tạo schema trên PostgreSQL của hosting theo hướng dẫn trong
`database/README.md`. Tạo hai tài khoản dành riêng cho thử nghiệm và thiết lập
quan hệ Member–Coach đang hoạt động.

Mở `<URL backend>/api/v1/health` từ điện thoại qua Wi-Fi hoặc dữ liệu di động.
Khi API và PostgreSQL báo `AVAILABLE`, build app với lệnh production ở trên.
Mở app trên cả hai máy để thử cuộc gọi đến.

API client chuẩn hóa response `{data, pagination?}` và chuyển lỗi mạng, xác
thực, phân quyền, validation hoặc lỗi máy chủ thành `ApiException`. Log mạng
chỉ chứa phương thức, trạng thái và loại lỗi; không ghi header hoặc body.

## Khung kiểm thử luồng Member và Coach

Ở môi trường `local` hoặc `emulator`, sau khi đăng nhập hãy mở nút **Kiểm thử
các luồng** trên trang chính. Các nhóm chức năng dẫn tới biểu mẫu gọi API thật:
điền mã đối tượng lấy từ phản hồi bước trước, chỉnh JSON theo hợp đồng API tại
`docs/requirements/api-contract.md`, rồi bấm **Thực hiện**. Màn hình thể hiện
đang tải, lỗi, dữ liệu rỗng và phản hồi có phân trang. Thao tác xóa có xác nhận.
Khung này tự ẩn và không thể mở qua router trong `APP_ENV=production`.

Khung ưu tiên kiểm thử tích hợp, chưa phải giao diện sản phẩm cuối. Phần tải ảnh
multipart lên `/media/images` và gọi thoại/video trực tiếp qua SDK chưa có;
chỉ kiểm thử được metadata cuộc gọi và URL ảnh. Chức năng AI/token cuộc gọi sẽ
trả 503 nếu backend chưa cấu hình dịch vụ tương ứng. Các biểu mẫu JSON là mẫu
khởi đầu; mã UUID của Coach/Member/quan hệ/ảnh phải thay bằng mã thật.

Trang chính Member và Coach có danh mục điều hướng theo vai trò. Các trang
UI02–UI27 đã có giao diện cơ bản để gọi API và kiểm thử luồng; đây chưa phải
thiết kế sản phẩm cuối. Khung JSON vẫn là công cụ phụ trong môi trường phát
triển.

## Kiểm tra

```powershell
F:\flutter\bin\flutter.bat analyze
F:\flutter\bin\flutter.bat test
F:\flutter\bin\flutter.bat build apk --debug
```

Trên Windows, nếu dự án và Pub cache ở hai ổ đĩa khác nhau, Kotlin incremental
cache của plugin có thể lỗi khi tính đường dẫn tương đối. Dự án tắt Kotlin
incremental trong `android/gradle.properties` để APK vẫn build được trong cấu
hình này; đổi lại thời gian build Android có thể tăng.

### Công cụ phát triển

Workbench nằm trong `lib/dev/workbench`. Bộ mô phỏng ngoại tuyến nằm trong `lib/dev/demo`. Các màn hình cũ chỉ còn dùng trong test được lưu dưới `test/support/legacy`.

- Dùng `--dart-define=APP_ENV=emulator` hoặc `--dart-define=APP_ENV=local` khi kiểm thử Workbench. Đặt môi trường rõ ràng để API cũng dùng máy chủ thử.
- Với `APP_ENV=production`, router không đăng ký hai đường dẫn Workbench, kể cả khi truyền `ENABLE_LOCAL_DEMO=true` ứng dụng vẫn tắt mô phỏng. Bản profile và release thiếu APP_ENV cũng tắt hai công cụ.
- Khi thiếu APP_ENV, bản debug dùng local trên web và emulator trên các nền tảng khác. Profile và release mặc định production. API và Workbench đọc chung ApiConfig.buildEnvironment.
