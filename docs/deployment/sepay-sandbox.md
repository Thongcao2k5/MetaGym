# SePay Sandbox

## Runtime local

- Public origin cố định: `https://immature-acre-cresting.ngrok-free.dev`
- IPN: `https://immature-acre-cresting.ngrok-free.dev/api/v1/payments/sepay/ipn`
- Launcher: `D:\MetaGym\.tmp\Start-MetaGym-Ngrok.cmd` và `D:\MetaGym\.tmp\Stop-MetaGym-Ngrok.cmd`
- Launcher chạy backend SePay trong worktree hiện tại ở cổng 3001 và giữ tunnel ngrok cố định.

Chạy `Start-MetaGym-Ngrok.cmd` trước khi tạo checkout. Không đưa các giá trị secret trong `backend/.env` vào Git hoặc client.

## Biến môi trường backend

Đặt trong `backend/.env`: `SEPAY_ENV=sandbox`, merchant ID/secret do SePay cấp, một `SEPAY_IPN_SECRET` riêng tối thiểu 32 ký tự, một `SEPAY_CHECKOUT_SECRET` riêng tối thiểu 32 ký tự và `SEPAY_PUBLIC_ORIGIN` đúng origin HTTPS. Đặt `PAYMENT_GATEWAY=SEPAY`.

Chạy migration bằng `npm run db:migrate`. Migration 0050 thêm cột transaction, checkout URL và các ràng buộc chống xác nhận thiếu bằng chứng provider.

## Build mobile

```powershell
flutter run --dart-define=PAYMENT_GATEWAY=SEPAY `
  --dart-define=SEPAY_PUBLIC_ORIGIN=https://immature-acre-cresting.ngrok-free.dev `
  --dart-define=API_BASE_URL=https://immature-acre-cresting.ngrok-free.dev/api/v1
```

App chỉ mở checkout nếu URL đúng origin SePay đã build vào app và đường dẫn capability đúng payment ID. Sau khi thanh toán Sandbox, IPN được xác minh lại qua Order Detail API trước khi cấp membership.

## Production

Cấu hình này chỉ cho Sandbox (`SP-TEST-*`, `pay-sandbox.sepay.vn`, `pgapi-sandbox.sepay.vn`). Trước khi chuyển production cần một rollout riêng với credentials, origin HTTPS ổn định và review lại callback, secrets, rate limit và monitoring.
