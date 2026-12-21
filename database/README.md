# Meta Gym Database

Meta Gym có 59 migration từ `0001` đến `0059` và 89 bảng trong schema `public`. Bảng lịch sử của trình chạy migration nằm riêng trong `metagym_ops`.

## Yêu cầu

Tự động cập nhật database trên Render và ghi lịch sử migration: xem
[hướng dẫn GitHub Actions + Render](../docs/render-migrations.md).

- PostgreSQL 17 hoặc phiên bản tương thích.
- Quyền tạo extension `citext` và `btree_gist`.
- Một database trống.

## Thứ tự migration

Danh sách dưới đây theo thứ tự chạy của `npm run db:migrate --prefix backend`.

1. `0001_foundation.up.sql`
2. `0002_coaching_and_content.up.sql`
3. `0003_training_and_nutrition.up.sql`
4. `0004_progress_tracking.up.sql`
5. `0005_communication_ai_audit.up.sql`
6. `0006_auth_rate_limits.up.sql`
7. `0007_password_reset_limits.up.sql`
8. `0008_member_journal.up.sql`
9. `0009_direct_conversations.up.sql`
10. `0010_coach_package_catalog.up.sql`
11. `0011_coach_weekly_schedule.up.sql`
12. `0012_coach_payment_holds.up.sql`
13. `0013_coach_entitlements.up.sql`
14. `0014_coach_slot_blocks.up.sql`
15. `0015_coach_notifications.up.sql`
16. `0016_structured_nutrition.up.sql`
17. `0017_coach_expiry_reminders.up.sql`
18. `0018_daily_training_meals.up.sql`
19. `0019_backfill_member_journal.up.sql`
20. `0020_gym_checkins.up.sql`
21. `0021_member_self_training_days.up.sql`
22. `0022_member_health_declaration.up.sql`
23. `0023_coach_outcomes.up.sql`
24. `0024_membership_renewals.up.sql`
25. `0025_vnpay_sandbox.up.sql`
26. `0026_momo_sandbox.up.sql`
27. `0027_zalopay_sandbox.up.sql`
28. `0028_member_nutrition_tracking.up.sql`
29. `0029_web_admin_hard_cap_and_packages.up.sql`
30. `0030_coach_lock_incidents_and_freeze.up.sql`
31. `0031_simulated_refunds_and_payment_adjustments.up.sql`
32. `0032_early_termination_v2_disputes.up.sql`
33. `0033_web_admin_reporting_and_audit_indexes.up.sql`
34. `0034_image_server_core.up.sql`
35. `0035_image_server_sharing_api_analytics.up.sql`
36. `0036_membership_plan_cards.up.sql`
37. `0037_membership_plan_sale_window.up.sql`
38. `0038_system_info_defaults.up.sql`
39. `0039_staff_positions.up.sql`
40. `0040_vouchers.up.sql`
41. `0041_member_self_training_multi_session.up.sql`
42. `0042_notifications_v2.up.sql`
43. `0043_exercise_videos.up.sql`
44. `0044_equipment_icons.up.sql`
45. `0045_notifications_automation.up.sql`
46. `0046_news_articles.up.sql`
47. `0047_loyalty_meta_points.up.sql`
48. `0048_admin_account_identity.up.sql`
49. `0049_face_id.up.sql`
50. `0050_face_id_admin_template.up.sql`
51. `0051_vietqr_sepay_webhook.up.sql`
52. `0052_ai_workout_suggestions.up.sql`
53. `0053_ai_meal_suggestions.up.sql`
54. `0054_training_plan_ai_review_notes.up.sql`
55. `0055_ai_conversation_workspaces.up.sql`
56. `0056_weekly_coach_plans.up.sql`
57. `0057_ai_plan_access.up.sql`
58. `0058_ai_proposals.up.sql`
59. `0059_weekly_publish_receipts.up.sql`

Nếu muốn chạy thủ công trên database trống, có thể dùng PowerShell và `psql`. Chỉ chọn một cách chạy để tránh áp dụng migration hai lần.

```powershell
$env:DATABASE_URL = 'postgresql://postgres:password@localhost:5432/meta_gym'
Get-ChildItem database/migrations/*.up.sql |
  Sort-Object Name |
  ForEach-Object { psql $env:DATABASE_URL -v ON_ERROR_STOP=1 -f $_.FullName }
```

Rollback chạy các file `*.down.sql` theo thứ tự ngược lại.

## Đồng bộ database giữa hai máy sau khi cập nhật Git

Git chỉ đồng bộ mã nguồn và migration, không chuyển dữ liệu PostgreSQL hay ảnh đã tải lên. Trước khi nâng cấp một database đang dùng, sao lưu bằng `pg_dump --format=custom`; giữ `DATABASE_URL` trong cấu hình riêng của từng máy.

- Với database mới, chạy đủ migration, kiểm tra `database/tests/schema_assertions.sql`, rồi nạp baseline. Chỉ nạp dữ liệu mẫu ở môi trường thử.
- Với database đã có lịch sử trong `metagym_ops.schema_migrations`, sao lưu rồi chạy `npm run db:migrate --prefix backend` từ thư mục gốc. Trình chạy kiểm tra checksum và áp dụng các bản còn thiếu.
- Với database cũ tạo thủ công, xác minh cấu trúc thực tế và phiên bản cuối đã áp dụng trước khi đánh dấu baseline. Đặc biệt chú ý các phiên bản cũ có file `0008_daily_training_meals` khác tên hiện tại.

Không chạy lại toàn bộ migration hoặc seed trên database đã có dữ liệu. Với database từng chạy SQL thủ công, cần xác nhận điểm xuất phát và khởi tạo baseline trước khi dùng runner `npm run db:migrate --prefix backend`; sau đó runner lưu lịch sử trong `metagym_ops.schema_migrations`. Xem hướng dẫn Render ở trên. Nếu muốn **hai máy có cùng cả dữ liệu**, xuất một bản `pg_dump` và phục hồi vào database trống của máy còn lại; sao chép thêm thư mục `MEDIA_STORAGE_DIR` nếu có ảnh. Hai database tách rời sẽ tiếp tục khác nhau sau đó. Nếu cả hai cần cùng dữ liệu theo thời gian thực, hãy trỏ backend của hai máy tới cùng một PostgreSQL server.

Mã QR tĩnh ở migration `0020` được tạo ngẫu nhiên trên từng database. Sau khi nâng cấp, Admin mở trang Phòng gym để in mã của đúng database mà ứng dụng Member đang kết nối.

## Baseline seed

Baseline chỉ tạo một Admin và `gym_profile` có dữ liệu hợp lệ. Không chứa Member, Coach, gói tập hoặc dữ liệu demo.

```powershell
psql $env:DATABASE_URL -v ON_ERROR_STOP=1 `
  -v admin_id='00000000-0000-4000-8000-000000000001' `
  -v admin_email='admin@example.com' `
  -v admin_password_hash='<bcrypt-hash>' `
  -v admin_full_name='Meta Gym Admin' `
  -v gym_name='Meta Gym' `
  -v gym_address='Địa chỉ phòng gym' `
  -f database/seeds/0001_baseline.sql
```

Không đưa mật khẩu gốc vào câu lệnh hoặc file seed. `admin_password_hash` phải là hash bcrypt được tạo bên ngoài database.

## Demo seed (chỉ development/test)

Sau khi chạy migration và baseline seed, có thể tạo bộ dữ liệu demo riêng:

```powershell
psql $env:DATABASE_URL -v ON_ERROR_STOP=1 `
  -v demo_seed_environment='development' `
  -f database/fixtures/0002_demo.sql
```

Seed này dùng UUID cố định và upsert nên có thể chạy lặp mà không tạo bản ghi
trùng. Seed sẽ đặt lại tài khoản Admin hiện có và tạo một Coach, một Member,
một gói tập, một thiết bị và một bài tập mẫu.

| Vai trò | Email | Mật khẩu |
|---|---|---|
| Admin | `admin@metagym.local` | `MetaGymAdmin!2026` |
| Coach | `coach@metagym.local` | `MetaGymCoach!2026` |
| Member | `member@metagym.local` | `MetaGymMember!2026` |

Các thông tin trên chỉ dành cho local/test demo, không được dùng ở production.
File seed chỉ chứa bcrypt hash; không chứa khóa API hoặc thông tin production.
Seed từ chối chạy nếu không truyền `demo_seed_environment` bằng `development`
hoặc `test`.

Nếu cần thêm gói Gym mẫu, chạy `database/fixtures/0003_gym_plans_demo.sql` sau `0002_demo.sql` cùng biến `demo_seed_environment`.

Kiểm tra riêng dữ liệu demo:

```powershell
psql $env:DATABASE_URL -v ON_ERROR_STOP=1 `
  -f database/tests/demo_seed_assertions.sql
```

## Kiểm tra schema

Sau migration, chạy:

```powershell
psql $env:DATABASE_URL -v ON_ERROR_STOP=1 -f database/tests/schema_assertions.sql
```

Kiểm tra xác nhận đủ 89 bảng trong schema `public`, các FK sở hữu quan trọng, constraint chỉ cho phép tối
đa một Admin và constraint chống chồng ngày membership. Sự tồn tại của Admin
và `gym_profile` được kiểm tra khi chạy baseline seed.

### Kiểm tra RLS mặc định cho ba bảng riêng tư của Coach

`database/tests/schema_assertions.sql` kiểm tra mặc định trên ba bảng riêng tư của Coach (`coach_ai_plan_results`, `coach_weekly_plan_drafts`, `coach_weekly_publish_receipts`):

```powershell
psql $env:DATABASE_URL -v ON_ERROR_STOP=1 -f database/tests/schema_assertions.sql
```

Kiểm tra xác nhận RLS đang bật, không có quyền truy cập cho `PUBLIC`/`anon`/`authenticated` và **yêu cầu `0` policy** trên cả ba bảng nêu trên. Đây là chế độ chuẩn dùng cho `gym_tests` và CI.

- Cấu hình và script phân quyền QA cục bộ (nếu dùng role backend không phải owner trên môi trường QA riêng) được quản lý **ngoài PR/CI này** và **không suy rộng** sang production. Nếu production dùng role không phải owner, cần thiết kế bảo mật và kiểm thử riêng.

### Lưu ý chạy lặp kiểm thử backend trên `gym_tests` (lịch sử 6A và khắc phục 7A)

- **Lịch sử 6A (trước vòng 7A):** Trong kiểm thử cũ, `backend/test/web-admin-t13-incidents-transfer.postgres.test.js` chỉ khôi phục `price` mà bỏ sót `status`, còn `backend/test/web-admin-t18-privacy-invariants.postgres.test.js` cập nhật `status = 'ACTIVE'` cho gói `BASIC`/`STANDARD` mà không hoàn tác. Do đó, lần chạy đầu trên `gym_tests` sạch đạt nhưng để lại ba gói `BASIC`, `STANDARD`, `ADVANCED` ở trạng thái `ACTIVE`, khiến lần chạy thứ hai trên cùng database bị lỗi bài `#100` và `#159` (`421` đạt, `2` lỗi, `1` bỏ qua).
- **Khắc phục ở vòng 7A:** Cả `T13` và `T18` hiện lưu snapshot `status` và `price` ban đầu của các gói bị sửa và khôi phục nguyên trạng trong `finally` (không hardcode `'INACTIVE'`, không nuốt lỗi khôi phục, giữ nguyên toàn bộ assertions). Kiểm chứng hai lượt `npm test` liên tiếp trên cùng một `gym_tests` sạch (không reset giữa hai lượt) đều đạt **`423` đạt, `0` lỗi, `1` bỏ qua** (Supabase Storage `#364`), và cả ba gói giữ nguyên trạng thái trước, giữa và sau hai lượt chạy.
- Nếu chạy trên một database cũ đã bị lượt kiểm thử trước vòng 7A làm đổi trạng thái gói, hãy tạo lại `gym_tests` sạch từ migrations trước khi kiểm tra lại.

## Quy tắc nằm ở backend

PostgreSQL bảo vệ cấu trúc, ownership tĩnh, trạng thái của từng dòng và uniqueness. Những quy tắc động sau phải được kiểm tra trong transaction tại Node.js:

- Vai trò thực tế của Member, Coach và Admin.
- Payment phải `SUCCESS` trước khi tạo membership.
- Xác nhận `MOCK_QR`, tạo membership và kích hoạt quyền là một transaction idempotent.
- Giới hạn Coach và việc `ACTIVE`/`PAUSED` cùng chiếm suất.
- Quyền đọc dữ liệu theo trạng thái quan hệ.
- Media phải `READY`, đúng `purpose` và `access_scope` trước khi gắn.
- Giáo trình đã công bố và progress đã có nhận xét không được sửa.
- Participant chat phải đúng hai người của relationship; read cursor không được lùi.
- Caller/receiver phải đúng cặp Member–Coach.
- AI reply phải trỏ tới tin `USER`; cập nhật timeout/provider response dùng conditional update.
