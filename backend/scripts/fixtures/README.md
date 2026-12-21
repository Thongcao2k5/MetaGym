# Dữ liệu kiểm thử Meta Gym

Các script ở đây dành cho database thử cô lập. Không nạp vào database vận hành. Không tự động chạy khi khởi động API.

- Bốn script `seed_demo_data.js`, `cleanup_demo_data.js`, `seed_coaches.js` và `seed_coach_schedule.js` chỉ đọc kết nối từ `TEST_DATABASE_URL` trỏ đến PostgreSQL cục bộ. Chúng có thể thay đổi hoặc xóa dữ liệu. Dùng database thử riêng có thể tạo lại. Đặt `NODE_ENV=test`.
- Với bộ Coach, giữ các lệnh `npm run seed:coach:preview`, `npm run seed:coach` và `npm run verify:coach-data` ở thư mục backend. Các lệnh này dùng `DATABASE_URL` nên cần kiểm tra nó trỏ đến đúng database thử cục bộ. Xem [quy trình Coach](../../../docs/testing/coach-fullflow-data.md).
- Bộ CAPI dùng `seed_capi_supplemental.js` và `cleanup_capi_fixtures.js` cùng dữ liệu Coach. Xem các test vòng đời trong [backend/test](../../test/capi-fixtures-lifecycle.postgres.test.js). Không dùng cleanup_demo_data để dọn bộ Coach.
- SQL mẫu nằm trong [database/fixtures](../../../database/fixtures). Dữ liệu nền và migration vẫn giữ nguyên vị trí.
