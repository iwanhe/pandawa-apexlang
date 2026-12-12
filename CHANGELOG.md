# Changelog

Semua perubahan toolkit pandawa-apexlang (generator, skill, template repo). Versi mengikuti `version` di [`plugins/pandawa-apexlang/.claude-plugin/plugin.json`](plugins/pandawa-apexlang/.claude-plugin/plugin.json). Setiap versi mencantumkan bukti pengujiannya; "belum diuji" ditulis apa adanya.

Proyek yang dibuat dari versi lama: ambil skill terbaru, jalankan `scripts/generate.sh`, lalu commit hasilnya.

## Belum dirilis

- **Keamanan (#11): otorisasi fail-closed.** `has_role` dan `has_any_role` di `APX_<APP>_SEC_PKG` tidak lagi mengembalikan TRUE untuk semua user selama belum ada ADMIN. User tanpa role selalu ditolak, dan role non-ADMIN tidak pernah dapat hak ADMIN, sebelum maupun sesudah ADMIN pertama terdaftar. `bootstrap_mode` tetap ada sebagai informasi (setup belum selesai) dan tidak memberi akses. ADMIN pertama didaftarkan lewat `database/admin/create_users.sql` (akun yang menjalankannya otomatis jadi ADMIN). Versi package `01.01.00`.
- Trigger baru `APX_<APP>_USER_ROLES_ADMIN_TRG` (compound, per statement): menghapus atau menurunkan ADMIN terakhir ditolak dengan `ORA-20130`. Baris ADMIN di `APX_<APP>_ROLES` dikunci selama transaksi supaya dua sesi tidak bisa menghapus dua ADMIN terakhir bersamaan.
- Test DB `tests/db/test_security.sql` (DEMO, REQ-3.1 dan REQ-3.4) dan `examples/mbms/tests/db/test_mbms_security.sql`. Teks bantuan halaman Users & Roles, `core-module.md`, troubleshooting, gotcha I4, dan template README aplikasi diperbarui.

  Dampak ke proyek turunan: ambil skill terbaru, `scripts/generate.sh`, lalu jalankan ulang `database/generated/03_core_packages.sql` dan `04_triggers.sql` di workspace dan import ulang zip. **Pastikan sudah ada minimal satu ADMIN di `APX_<APP>_USER_ROLES` sebelum package baru dipasang**, karena tanpa ADMIN tidak ada yang bisa masuk. `remove_users.sql` kini gagal bila akan menghapus ADMIN terakhir.

  Bukti: CI pada PR ini (database-test menjalankan test baru di Oracle Free). E2E di sandbox belum dijalankan.

- **Keamanan (#12): bypass dan user test tidak lagi bisa terbawa ke request lain.** `set_bypass(true)` di `APX_<APP>_APPROVAL_PKG` kini hanya berlaku sampai commit atau rollback berikutnya. Transaksi berikutnya di sesi database yang sama (misalnya request APEX lain di sesi pool) selalu tanpa bypass, walau `set_bypass(false)` lupa dipanggil. Engine approval menyimpan dan mengembalikan status bypass sebelumnya. `set_bypass` masih publik dan baru akan dikeluarkan dari spec sebelum 2.0. Versi package `01.01.00`.
- `set_test_user` di `APX_<APP>_SEC_PKG` diabaikan bila dipanggil dari sesi APEX, dan `app_user` di sesi APEX selalu `APP_USER`, jadi kode di halaman atau proses tidak bisa menyamar sebagai user lain (misalnya pengaju yang menyetujui dokumennya sendiri). Di luar APEX, unit test tetap bisa memakainya. Versi package `01.02.00`.
- Test DB `tests/db/test_session_guard.sql` (DEMO, REQ-5.5 dan REQ-5.9) dan `examples/mbms/tests/db/test_mbms_session_guard.sql`. CI kini membuat context `APEX$SESSION` tiruan di Oracle Free (tanpa APEX) lewat `DB_SYS_CONN`, supaya test bisa mensimulasikan sesi APEX. Tanpa `DB_SYS_CONN`, atau di database yang sudah ada APEX-nya, bagian sesi APEX di-SKIP.

  Dampak ke proyek turunan: ambil skill terbaru, `scripts/generate.sh`, lalu jalankan ulang `database/generated/03_core_packages.sql` di workspace. Seed yang memakai `set_bypass(true)` harus menyelesaikan insert dokumennya sebelum `commit`. Tidak ada perubahan halaman.

  Bukti: CI pada PR ini. Sesi APEX di test adalah simulasi (context tiruan); uji di aplikasi yang berjalan digabung ke gate E2E 1.7.0.

- **Konfigurasi aman (T4, T5 sebagian).** `deployments/default.json` hasil generate kini menulis `debugging: false` (sebelumnya `true`, sehingga semua aplikasi turunan ter-deploy dengan debug menyala) dan menyalakan Session State Protection. File baru `deployments/dev.json` menyalakan debug untuk import lewat SQLcl di workspace pengembangan; file ini tidak ikut `dist/<alias>-apexlang.zip`. `application.apx` kini mengisi `version`, `security` (`deepLinking: true`, `embedInFrames: allowSameOrigin`) dan `sessionManagement` (default 8 jam panjang sesi dan 8 jam idle, seperti starter app Oracle 26.2).
- Key `app.yaml` baru, semuanya opsional: `version` (string, default `Release 1.0`), `id` (mengunci ID aplikasi di `deployments/*.json`), `session: {max_hours, idle_hours}`, dan `language` (`globalization.primaryLanguage`, default tidak diisi). Nilai yang salah ditolak dengan `SPEC ERROR` sebelum file ditulis. DEMO dan MBMS tidak mengubah spec, jadi diff output hanya di `application.apx` dan `deployments/`. Error handling function (T5) menyusul di PR terpisah.

  Dampak ke proyek turunan: ambil skill terbaru, `scripts/generate.sh`, commit output, lalu import ulang zip dengan **Replace Existing Application**. Tidak ada perubahan database. Setelah import, debug mati, dan sesi berakhir setelah 8 jam atau 8 jam idle kecuali `session` diatur. Checksum salt Session State Protection sengaja tidak ditulis ke repo, jadi APEX membuat salt sendiri dan URL dengan checksum lama (bookmark) bisa perlu dibuka ulang dari menu.

  Bukti: `apex validate` lokal (SQLcl 26.3.1.301.1413) lolos untuk DEMO, MBMS, dan DEMO dengan semua key baru terisi; CI pada PR ini. `apex validate` tidak membaca `deployments/*.json`, jadi efek debug dan Session State Protection baru terbukti setelah import di sandbox (gate E2E 1.7.0).

- **Upgrade kode tanpa menyentuh data (T3).** Generator kini menulis `database/upgrade_code.sql` untuk aplikasi yang sudah terpasang lewat `install.sql`. Isinya `03_core_packages.sql`, `04_triggers.sql`, `05_views.sql`, dan file `custom_sql` yang hanya berisi `create or replace` package, trigger, function, procedure atau view. File `custom_sql` lain (DDL tabel, DML, `commit`, blok anonim) dilewati dan disebut di header script; contoh MBMS melewati `05_stock_doc_types.sql`. Script memeriksa dulu bahwa semua tabel aplikasi ada, lalu compile ulang objek `APX_<APP>_*` dan gagal dengan `ORA-20191` bila masih ada yang INVALID. Tidak ada `create`/`alter`/`drop table`, `insert`, `update`, `delete`, `merge` atau `commit`, jadi aman dijalankan ulang. Config seed, `seed_sql` dan perubahan struktur tabel tidak termasuk. Generator berhenti dengan error bila file generated `03`–`05` suatu saat berisi hal lain selain kode.
- `tests/db/run.sh` menguji upgrade di CI: setelah test biasa, isi semua tabel `APX_<APP>_*` (jumlah baris dan hash isi tiap kolom) dicatat, `upgrade_code.sql` dijalankan di atas kode terpasang, lalu sekali lagi setelah semua package, trigger dan view aplikasi di-drop. Tiap kali dicek: data sama persis dan semua objek VALID. Lalu test DB dijalankan ulang di atas kode hasil upgrade. Dokumentasi deploy (`deployment-testing.md` §2, `workflow.md`, `app-spec.md`, template README aplikasi, README, wiki Mulai Cepat) dan daftar file generated diperbarui.

  Dampak ke proyek turunan: ambil skill terbaru, `scripts/generate.sh`, commit `database/upgrade_code.sql`. Untuk aplikasi yang sudah terisi data, jalankan `database/upgrade_code.sql` lewat SQL Workshop → SQL Scripts, menggantikan langkah "jalankan ulang `03_core_packages.sql` dan `04_triggers.sql`" di entri lain, lalu import ulang zip dengan **Replace Existing Application**. Bila header script menyebut file `custom_sql` yang dilewati padahal berisi kode, pisahkan kodenya ke file sendiri. Perubahan struktur tabel tetap butuh script migrasi sendiri.

  Bukti: CI pada PR ini (database-test di Oracle Free untuk DEMO dan MBMS). Menjalankan `upgrade_code.sql` lewat SQL Workshop di sandbox belum dilakukan dan masuk gate E2E 1.7.0.

- CI: SQLcl di-pin ke `26.3.1.301.1413` (versi run CI hijau terakhir, [46665520107](https://github.com/iwanhe/pandawa-apexlang/actions/runs/46665520107)) dengan verifikasi SHA-256, menggantikan `sqlcl-latest.zip` (#16). Job database-test kini juga mencetak `sql -V`. Cara upgrade di CONTRIBUTING.

- Lisensi Apache-2.0 untuk toolkit: `LICENSE` dan `NOTICE` di root, salinannya di `plugins/pandawa-apexlang/` dan `LICENSE.txt` di folder skill; field `license` di `plugin.json`; bagian Lisensi di README. Materi Oracle tetap UPL 1.0 dan didaftar di `NOTICE`.

Bukti: CI pada PR ini. Tidak ada perubahan generator, `.apx`, atau SQL.

## 1.6.0 – 2026-11-08

- `scripts/doctor.sh` (skill: `scripts/doctor.py`): cek kesiapan lingkungan dengan tingkat bukti *terbukti* / *terdeteksi*; `--deep` generate ulang di folder sementara dan menjalankan `apex validate`.
- Matriks acceptance per rilis: template `assets/templates/docs/04-acceptance.md` dan contoh DEMO `docs/04-acceptance.md`.
- Kebersihan repo: CHANGELOG, SECURITY, CONTRIBUTING, issue template; action GitHub di-pin ke SHA dengan `persist-credentials: false`; `scripts/check-links.py` di CI.
- `SKILL.md` diringkas; detail dipindah ke `references/`.

Bukti: lihat PR #7.

## 1.5.0 – 2026-11-04

- E2E akses per role (`roles.spec.ts`): satu user demo per role; halaman dan form (dibuka lewat dialog seperti user) harus terbuka atau "Akses ditolak" sesuai skema. Secret opsional `APEX_ROLE_PASSWORD`.
- Test fitur DEMO (`features.spec.ts`): REQ-4.3, 5.1, 7.1, 7.2, 7.3. Seed DEMO: department HR nonaktif.
- Generator menulis matriks akses dan halaman pembuka form ke `tests/e2e/pages.json`.
- Wiki di `docs/wiki/`, disinkronkan oleh workflow **Sinkron Wiki**.
- Gotcha E5 (halaman modal: HTTP 400, link `a-dialog-open`, field wajib) dan E6 (facet `role=option`).

Bukti: [CI 41924437313](https://github.com/iwanhe/pandawa-apexlang/actions/runs/41924437313), [E2E 41924718277](https://github.com/iwanhe/pandawa-apexlang/actions/runs/41924718277) (21 lulus). PR #5, #6. Run E2E pertama setelah PR #5 gagal karena asumsi test yang keliru; diperbaiki di PR #6.

## 1.4.0 – 2026-11-04

- Tabel keputusan pola halaman (`references/page-patterns.md`) dan `SARAN:` saat generate.
- Kolom `semantic: email | phone | url | npwp`: check constraint, normalisasi, jenis input, validasi format.

Bukti: [CI 41800404267](https://github.com/iwanhe/pandawa-apexlang/actions/runs/41800404267). Validasi format di form MBMS belum dicoba di oracleapex.com. PR #4.

## 1.3.0 – 2026-11-04

- Referensi 18 halaman Oracle APEX UX Pattern Catalog 26.2 di skill (`references/ux-patterns/`).
- Overlay `apex-custom/` untuk halaman manual.
- FRS dengan REQ-ID gaya EARS, field `req:`, dan `docs/traceability.md`.

Bukti: [CI 41796375194](https://github.com/iwanhe/pandawa-apexlang/actions/runs/41796375194). PR #3.

## 1.2.0 – 2026-11-04

- Faceted search (`list_type: faceted-cards | faceted-report`).
- Halaman master-detail (`workspace`).

Bukti: [CI 41789783914](https://github.com/iwanhe/pandawa-apexlang/actions/runs/41789783914), [E2E 41794238601](https://github.com/iwanhe/pandawa-apexlang/actions/runs/41794238601); import DEMO 1.2 ke oracleapex.com dicek manual. PR #2.

## 1.1.0 – 2026-11-04

- Metadata AI di `comments` halaman dan region.
- KPI dashboard sebagai metric card.
- Form drawer (`form_style`).
- Validasi ikon terhadap allowlist Font APEX.

Bukti: [CI 41782899815](https://github.com/iwanhe/pandawa-apexlang/actions/runs/41782899815), [E2E 41787946791](https://github.com/iwanhe/pandawa-apexlang/actions/runs/41787946791); metric card dan drawer dicek manual di oracleapex.com. PR #1.

## 1.0.0 – 2026-11-02

- Template awal: generator `app.yaml` → DDL, core security/penomoran/approval, trigger, view, aplikasi APEXlang, script user, konfigurasi E2E.
- CI: `apex validate` (SQLcl) dan install + test di Oracle Free. E2E Playwright (side menu HP, smoke test).
- Skill `pandawa-apexlang`, plugin marketplace, zip skill. Contoh DEMO dan MBMS.

Bukti: [CI 41338543814](https://github.com/iwanhe/pandawa-apexlang/actions/runs/41338543814), [E2E 41426426517](https://github.com/iwanhe/pandawa-apexlang/actions/runs/41426426517); approval DEMO dicek manual di oracleapex.com.
