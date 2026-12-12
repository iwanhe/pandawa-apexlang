# Deploy, CI, dan testing

## 1. CI (GitHub Actions, sudah ada di template)

| Workflow | Trigger | Isi |
| --- | --- | --- |
| `ci.yml` | push/PR | Untuk setiap `app.yaml` (root dan `examples/*`): generate → pastikan output sudah di-commit → SQLcl `apex validate` (tanpa DB) → artifact zip. **database-test**: container `gvenzl/oracle-free` → `database/install.sql` → compile schema, gagal bila ada objek INVALID → `tests/db/test_*.sql` → uji `database/upgrade_code.sql` (dua kali: di atas kode terpasang, lalu setelah package, trigger dan view di-drop), gagal bila jumlah baris atau isi tabel `APX_<APP>_*` berubah atau ada objek INVALID → `tests/db/test_*.sql` sekali lagi. **skill**: `.claude/skills/pandawa-apexlang` sinkron dengan plugin, artifact zip skill |
| `e2e-playwright.yml` | manual | Playwright ke aplikasi di oracleapex.com: regression side menu (HP/desktop) dan smoke test semua halaman di `tests/e2e/pages.json` |

Secret untuk E2E: `APEX_APP_URL` (mis. `https://oracleapex.com/ords/r/<ws>/<alias>`), `APEX_USERNAME`, `APEX_PASSWORD`. Gunakan akun khusus test, mis. `<APP>_E2E`. Beri role yang cukup agar semua halaman di smoke test terbuka. Halaman list default memakai `app-users` = minimal 1 role.

Secret opsional `APEX_ROLE_PASSWORD`: password bersama (`c_password`) yang dipakai saat menjalankan `create_users.sql`. Dengan secret ini, `tests/e2e/tests/roles.spec.ts` login sebagai satu user demo per kombinasi role (`users:` di `app.yaml`) dan mengecek matriks akses dari `tests/e2e/pages.json` (GENERATED):

- setiap halaman, termasuk form modal dan admin, terbuka bila skemanya mengizinkan role user, dan menampilkan "Akses ditolak" bila tidak (ADMIN lolos semua);
- tombol **Create** di halaman list tampil hanya bila skema create mengizinkan.

Tanpa secret ini test akses per role di-skip (workflow memberi warning). Test fungsional khusus aplikasi ada di `tests/e2e/tests/features.spec.ts` (contoh DEMO, read-only). Sebut REQ-ID di judul test agar tercatat di `docs/traceability.md`.

| File test | Isi | Akun |
| --- | --- | --- |
| `smoke.spec.ts` | Semua halaman non-modal terbuka tanpa error | `APEX_USERNAME` |
| `nav-menu.spec.ts` | Side menu di HP (regression UT 26.2.1) | `APEX_USERNAME` |
| `roles.spec.ts` | Matriks akses per role (halaman + tombol Create) | user demo + `APEX_ROLE_PASSWORD` |
| `features.spec.ts` | Fungsi spesifik aplikasi (DEMO: validasi, LOV aktif, facet, master-detail) | `APEX_USERNAME` |
| `config.spec.ts` | Konfigurasi aman dari `deployments/default.json`: `debug=YES` di URL diabaikan, Home menolak argumen URL tanpa checksum (Session State Protection), link Edit di report tetap membuka form. Gagal bila zip yang terpasang dari generator ≤ 1.6.0 | `APEX_USERNAME` |

## 2. Deploy ke oracleapex.com

1. **Database:** SQL Workshop → SQL Scripts → Upload `database/install.sql` → Run, pastikan 0 error.
   Instal ulang dari nol: jalankan dulu `database/generated/99_deinstall.sql`, yang menghapus semua objek `APX_<APP>_*`.
   **Upgrade aplikasi yang sudah terisi data:** jangan jalankan `install.sql` lagi. Jalankan `database/upgrade_code.sql`: script ini memasang ulang package, trigger dan view (`03`, `04`, `05` ditambah `custom_sql` yang hanya berisi kode), lalu compile ulang objek `APX_<APP>_*` dan gagal bila masih ada yang INVALID. Tidak ada `create table`, `insert`, `update`, `delete`, `merge` atau `commit`, jadi data tidak tersentuh dan script aman dijalankan ulang. Perubahan struktur tabel, config seed dan `seed_sql` tidak termasuk; buat script migrasi sendiri untuk itu. Pesan `OK: upgrade kode selesai` di akhir menandakan berhasil.
2. **Aplikasi:** App Builder → Import → `dist/<alias>-apexlang.zip` (dari generate lokal atau artifact CI `apexlang-root`). Upload apa adanya, jangan diekstrak.
   - Upgrade: pilih **Replace Existing Application**, setelah `upgrade_code.sql` di langkah 1.
   - Bila muncul error ORDS, lihat gotcha I1.
   - Zip memakai `deployments/default.json`: debug mati dan Session State Protection aktif. Aplikasi yang dulu di-import dengan generator ≤ 1.6.0 masih debug menyala sampai di-import ulang.
   - Butuh debug di workspace pengembangan? Import lewat SQLcl dengan `deployments/dev.json` (tidak ikut zip):
     `apex import -input apex/<alias> -deployment apex/<alias>/deployments/dev.json`.
     Jangan pakai `dev.json` untuk UAT atau produksi.
3. **User:** SQL Workshop → SQL Scripts → `database/admin/create_users.sql` → Run → View Results (password tercetak di sini).
   - `c_password` (di salinan, jangan commit): password sama untuk semua user.
   - `c_extra_admin`: akun workspace Anda sebagai ADMIN.
   - Script aman dijalankan ulang. Untuk menghapus user: `remove_users.sql`.
4. **Uji:** login per user, lalu jalankan skenario simulasi di README.

## 3. Test lokal (opsional)

```bash
pip install pyyaml
scripts/generate.sh                                  # generate + cek struktur
SQLCL_BIN=~/sqlcl/bin/sql scripts/validate.sh        # apex validate (SQLcl 26.2+, Java 17/21)
DB_CONN=apx/pwd@localhost:1521/FREEPDB1 SQLCL_BIN=~/sqlcl/bin/sql tests/db/run.sh
# + simulasi sesi APEX (hanya database TANPA APEX, mis. Oracle Free di bawah):
# DB_SYS_CONN=system/x@localhost:1521/FREEPDB1 DB_CONN=... tests/db/run.sh
cd tests/e2e && npm install && npx playwright install chromium
APEX_APP_URL=... APEX_USERNAME=... APEX_PASSWORD=... APEX_ROLE_PASSWORD=... npx playwright test --project=desktop-chrome
```

Oracle Free lokal:

```bash
docker run -d -p 1521:1521 -e ORACLE_PASSWORD=x -e APP_USER=apx -e APP_USER_PASSWORD=pwd gvenzl/oracle-free:23-slim-faststart
```

## 4. Diagnosa bug UI tanpa akses browser user

1. Reproduksi dulu dengan Playwright di CI, misalnya emulasi HP Pixel 7.
2. Instrumentasi: rekam perubahan class body, event `theme42layoutchanged`, stack trace dari `apex.jQuery.event.trigger`, dan event pointer/focus/resize.
3. Cetak ke log job (artifact bisa tidak terjangkau dari sandbox agent).
4. Bandingkan dengan aplikasi wizard Oracle di workspace yang sama untuk membedakan bug platform dan bug aplikasi.
5. Uji workaround dengan menyuntikkan script (`page.addScriptTag`) ke aplikasi live **sebelum** deploy.

Teknik ini menemukan bug side menu Universal Theme 26.2.1 di MBMS setelah tiga tebakan gagal.
