# Xác minh backup và migration production — 01/12/2026

Kiểm tra trực tiếp Supabase project `meta-gym` (`gnfmwjceqhrkmvzbvbaj`),
nhánh database `main PRODUCTION`. Đây là tên nhánh database Supabase, không
phải nhánh Git deploy của Render (đang giữ `develop`).

## Backup

- Dashboard Database Backups xác nhận: Free Plan không bao gồm project backups.
- Bản dump ứng dụng local còn tồn tại tại
  `C:\Users\thong\AppData\Local\MetaGym\backups\before-automated-migrations-1795262696183.dump`.
- Dung lượng: 195081 byte; header pg_dump ghi tạo ngày 21/11/2026 lúc 19:04:56.
  Custom archive, PostgreSQL 17.11, 399 TOC entries.
- `pg_restore --list` đọc được mục lục; `pg_restore --file=NUL` đọc toàn bộ
  archive và giải nén thành SQL đạt exit 0. Không restore vào database trong
  lần kiểm tra này; không khẳng định đã kiểm thử phục hồi mới.
- Theo tài liệu thiết lập, dump chỉ chứa schema public và dữ liệu ứng dụng,
  không bao gồm Supabase Auth/Storage. Bản này cũ hơn các migration 0032–0046
  và dữ liệu hiện tại, không đủ làm mốc rollback ngay trước deploy Coach.

Kết quả ở trên là lần kiểm tra ban đầu. Sau khi chủ dự án yêu cầu thực hiện,
đã tạo backup mới và kiểm thử phục hồi như mục cập nhật bên dưới.

## Ledger production và 0047

Truy vấn `SELECT` chạy trong `BEGIN READ ONLY` / `COMMIT`:

- `metagym_ops.schema_migrations` tồn tại, có **46** bản ghi.
- Mới nhất: `0046_news_articles.up.sql`.
- Thời điểm áp dụng mới nhất: `2026-11-29 12:14:31.228417+00`
  (19:14:31 ngày 29/11/2026, GMT+7).
- Số bản ghi tên bắt đầu `0047`: **0**.
- Schema public có **78** bảng. Cả bốn bảng `loyalty_accounts`,
  `loyalty_rewards`, `loyalty_redemptions`, `loyalty_point_transactions`
  đều chưa tồn tại (`to_regclass` trả NULL).

Đã tính SHA-256 của từng file up local theo đúng runner: chuẩn hóa CRLF thành
LF, trim nội dung trước khi hash. Đối chiếu toàn bộ ledger qua fingerprint
`md5(string_agg(name || ':' || checksum, E'\n' ORDER BY name))`:

- Production: `27ac061b9fe708d6d08090f429ab01b9`.
- Local 0001–0046: `27ac061b9fe708d6d08090f429ab01b9`.

**Tên và checksum của toàn bộ 46 migration đã áp dụng khớp source local.**
Điều này xác minh lịch sử file, không thay thế kiểm tra mọi schema/dữ liệu nếu
database đã từng bị sửa thủ công.

File pending local: `0047_loyalty_meta_points.up.sql`, SHA-256
`c4a7967385ef1a29807bb2a0a2a8fe77f1773c03674db2d5745ee87b859a0224`.
Không có xung đột checksum 0047 trong ledger vì production chưa ghi file này.
Không cần chạy baseline lại. Sau backup mới và review phát hành, runner dự kiến
áp dụng một migration 0047; chưa thực thi trong lần kiểm tra này.

Không chạy migrate, baseline, rollback, sửa bảng hoặc thay dữ liệu ứng dụng.
SQL Editor có tạo một snippet truy vấn kiểm tra trong tài khoản dashboard.

## Cập nhật: backup mới và phục hồi đã đạt

- Backup mới tại
  `C:\Users\thong\AppData\Local\MetaGym\backups\coach-predeploy-20261201\application-and-ledger.dump`.
  Dung lượng 468223 byte; SHA-256
  `62e21f625689eea8d5c0e946cba41fa9481456d23ffa34c59e0bd8bbefc93b6d`.
- Scope public + metagym_ops, cùng snapshot PostgreSQL repeatable-read/read-only
  với manifest kiểm chứng; không gồm Auth, object Storage, role/ownership/ACL.
  Khi khôi phục production cần áp dụng lại quyền truy cập backend-only.
- Restore PostgreSQL 17 local tại 127.0.0.1:15461/metagym_restore: exit 0.
  Cần tạo extension citext và btree_gist trước, loại entry tạo schema public
  khỏi TOC do schema này đã được tạo để chứa extension.
- Đối chiếu **79/79 bảng** (78 public + ledger): số dòng và hash dữ liệu
  khớp snapshot, không có mismatch.
- Upgrade bản sao qua runner: **1 migration 0047**, chạy lại **0 migration**;
  schema assertions đạt, 82 bảng public và 47 ledger. Số dòng 78 bảng cũ
  không thay đổi. Không chạy bộ integration test có thể xóa dữ liệu trên bản sao.
- Kiểm tra lại production sau thử nghiệm: vẫn **46 ledger**, mới nhất 0046,
  **0047 = 0**. Chưa deploy hoặc migrate production.
- Hướng dẫn phục hồi và JSON manifest/kết quả được giữ cạnh dump, ngoài Git.
  Server thử đã dừng sau kiểm chứng. File environment tải tạm từ Render đã xóa.

Backup và thử phục hồi ứng dụng đã đạt tại snapshot này. Nếu còn phát sinh dữ
liệu trước khi deploy, cần tạo backup mới sát thời điểm phát hành.
