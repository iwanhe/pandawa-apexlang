# pandawa-apexlang

[![CI](https://github.com/iwanhe/pandawa-apexlang/actions/workflows/ci.yml/badge.svg)](https://github.com/iwanhe/pandawa-apexlang/actions/workflows/ci.yml)

Template dan skill **Tim PANDAWA** untuk membangun aplikasi **Oracle APEX 26.2** dengan **APEXlang**, dari Blueprint sampai E2E testing.

```
Blueprint → FRS → app.yaml → generator → CI (apex validate + test DB Oracle) → oracleapex.com → simulasi & E2E Playwright
```

Spesifikasi aplikasi ditulis sekali di [`app.yaml`](app.yaml). Generator membuat semua bagian berikut, mengikuti **standar Pandawa** (`APX_<APP>_*`, rentang halaman, MVC, `package_version`, authorization di setiap halaman):

- tabel, constraint, trigger, dan view;
- **core module**: security/role, penomoran dokumen, approval engine 2 level dengan maker-checker;
- aplikasi APEXlang: home/dashboard (metric card), list (Interactive Report atau faceted search), form (drawer/modal), halaman master-detail, approval inbox, admin. Pola UI mengikuti Oracle APEX UX Pattern Catalog dan setiap halaman membawa metadata AI di `comments`;
- script user;
- konfigurasi E2E;
- validasi format kolom (`semantic`: email, telepon, URL, NPWP) di database dan form, serta `SARAN:` pola halaman saat generate (tabel keputusan di skill: `references/page-patterns.md`);
- matriks traceability `docs/traceability.md`: requirement FRS ber-ID gaya EARS (`REQ-x.y`) → `app.yaml`, halaman, SQL custom, dan test (contoh: [`docs/02-frs.md`](docs/02-frs.md)).

Halaman yang belum didukung generator ditulis di `apex-custom/` (tidak ditimpa saat generate ulang), dengan contoh pola UX Oracle yang valid di skill (`references/ux-patterns/`).

Toolkit ini lahir dari proyek MBMS (PT. Multisarana Niaga Mandiri). Semua *lessons learned* dari proyek itu sudah ditanam di generator dan skill.

---

## Tiga cara memakai

### 1. Repository template: untuk proyek baru

1. Klik **Use this template → Create a new repository**. Alternatif: `gh repo create <org>/<repo> --template iwanhe/pandawa-apexlang --private --clone`.
2. Buka repo dengan Claude Code. Skill `pandawa-apexlang`, skill APEXlang Oracle (26.2), dan skill Oracle Database (`db`) otomatis aktif dari `.claude/skills/`.
3. Minta Claude: *"Pakai skill pandawa-apexlang, buat aplikasi <X> dari blueprint ini"*. Atau kerjakan manual mengikuti [alur kerja](plugins/pandawa-apexlang/skills/pandawa-apexlang/references/workflow.md).

### 2. Plugin Claude Code: dipakai di repo mana pun

```bash
claude plugin marketplace add iwanhe/pandawa-apexlang
claude plugin install pandawa-apexlang@pandawa
```

Di dalam sesi: `/plugin marketplace add iwanhe/pandawa-apexlang`. Skill tersedia sebagai `pandawa-apexlang:pandawa-apexlang`.

### 3. Skill di claude.ai

1. Unduh `pandawa-apexlang-skill.zip` dari artifact workflow **CI**, atau jalankan `scripts/build-skill-zip.sh`.
2. Upload di claude.ai → Settings → Capabilities → Skills, atau sebagai skill organisasi.

---

## Mulai cepat

```bash
pip install pyyaml
scripts/doctor.sh              # cek kesiapan: Python, PyYAML, spec, Java, SQLcl, Node, salinan skill (--deep: + generate & apex validate)
scripts/generate.sh            # app.yaml -> database/, apex/<alias>/, tests/e2e/pages.json, dist/<alias>-apexlang.zip
git add -A && git commit -m "Generate" && git push   # CI: apex validate + test database
```

Deploy ke oracleapex.com:

1. SQL Workshop → SQL Scripts → `database/install.sql`. Aplikasi yang sudah terpasang dan berisi data: `database/upgrade_code.sql` (kode saja, data tidak tersentuh).
2. App Builder → Import → `dist/<alias>-apexlang.zip`.
3. SQL Workshop → SQL Scripts → `database/admin/create_users.sql`.

Lihat [deployment-testing.md](plugins/pandawa-apexlang/skills/pandawa-apexlang/references/deployment-testing.md).

`app.yaml` bawaan berisi contoh **DEMO Permintaan Barang**:

- master Department & Item;
- dokumen Permintaan dengan approval Manager → Director (> 10 jt);
- baris detail terkunci saat diajukan;
- laporan rekap;
- dashboard.

Ganti isinya dengan aplikasi Anda.

## Struktur

| Path | Isi |
| --- | --- |
| `app.yaml` | **Spesifikasi aplikasi Anda** (format: [app-spec.md](plugins/pandawa-apexlang/skills/pandawa-apexlang/references/app-spec.md)) |
| `docs/` | Blueprint, FRS, dan matriks acceptance proyek (template: `assets/templates/docs/` di skill) |
| `docs/wiki/` | Halaman [Wiki](https://github.com/iwanhe/pandawa-apexlang/wiki); disinkronkan otomatis oleh workflow **Sinkron Wiki** saat push ke `main` |
| `database/custom/`, `database/seed/` | Logic bisnis manual (package, view laporan, validate hook) & data dummy |
| `database/generated/`, `database/install.sql`, `database/upgrade_code.sql`, `database/admin/` | **Generated.** Jangan diedit |
| `apex/<alias>/` | **Generated** source APEXlang |
| `tests/db/` | Runner + test PL/SQL (dijalankan CI di Oracle Free) |
| `tests/e2e/` | Playwright: regression side menu (HP) & smoke test semua halaman |
| `scripts/` | `doctor.sh`, `generate.sh`, `validate.sh`, `sync-skill.sh`, `build-skill-zip.sh`, `check-links.py` |
| `plugins/pandawa-apexlang/` | **Plugin & skill kanonik:** `SKILL.md`, `references/`, `assets/`, `scripts/apexgen/` (generator) |
| `.claude/skills/pandawa-apexlang/` | Salinan skill (disinkronkan `scripts/sync-skill.sh`, dicek CI) |
| `.claude/skills/apexlang/` | Skill APEXlang resmi Oracle (folder 26.2, UPL) |
| `.claude/skills/db/`, `skills-lock.json` | Skill Oracle Database resmi ([oracle/skills](https://github.com/oracle/skills/tree/main/db), UPL): SQL, PL/SQL, SQLcl, ORDS, tuning, keamanan. Dipasang dengan `npx skills add oracle/skills/db`, diperbarui dengan `npx skills update db`. Standar Pandawa tetap menjadi acuan utama |
| `.claude-plugin/marketplace.json` | Marketplace plugin `pandawa` |
| `examples/` | Contoh aplikasi lain |

## CI

| Workflow | Isi |
| --- | --- |
| **CI** (`ci.yml`, push/PR) | Untuk setiap `app.yaml`: generate → output sudah di-commit → SQLcl `apex validate` → artifact zip. Install di **Oracle Free** + compile + `tests/db/test_*.sql`. Skill sinkron + artifact zip skill |
| **Sinkron Wiki** (`wiki-sync.yml`, push ke `main`) | Menyalin `docs/wiki/` ke GitHub Wiki |
| **E2E Playwright** (manual) | Butuh secret `APEX_APP_URL`, `APEX_USERNAME`, `APEX_PASSWORD`. Opsional `APEX_ROLE_PASSWORD` (password bersama dari `create_users.sql`) untuk test akses per role |

## Mengembangkan toolkit ini

Lihat [CONTRIBUTING.md](CONTRIBUTING.md). Ringkasnya:

1. Ubah generator, skill, atau referensi **hanya** di `plugins/pandawa-apexlang/skills/pandawa-apexlang/`.
2. Jalankan `scripts/sync-skill.sh`, `scripts/generate.sh`, dan `python3 scripts/check-links.py`.
3. Commit, lalu push. CI memastikan semua contoh tetap lolos `apex validate`, test database, sinkron skill, dan link dokumentasi.
4. Untuk rilis: naikkan `version` di `plugins/pandawa-apexlang/.claude-plugin/plugin.json` dan tambahkan entri beserta buktinya di [CHANGELOG.md](CHANGELOG.md).

Masalah keamanan: [SECURITY.md](SECURITY.md).

## Lisensi

Toolkit ini (generator, skill, template, dan dokumentasinya) dilisensikan di bawah [Apache License 2.0](LICENSE). Salinan lisensi juga ada di folder plugin dan skill, sehingga ikut terbawa saat dipasang sebagai plugin atau di-upload ke claude.ai. Dengan berkontribusi, Anda setuju kontribusi Anda dilisensikan dengan lisensi yang sama.

Materi pihak ketiga dari Oracle tetap di bawah lisensi aslinya, Universal Permissive License (UPL) 1.0. Daftar lengkapnya ada di [NOTICE](NOTICE):

- Skill APEXlang Oracle: `.claude/skills/apexlang/` (`LICENSE.txt`).
- Skill Oracle Database: `.claude/skills/db/`, dari repo yang sama ([oracle/skills](https://github.com/oracle/skills)).
- Kerangka aplikasi `assets/apex-base/` di folder skill (`LICENSE-oracle-skills.txt`).
- Halaman UX Pattern Catalog (`references/ux-patterns/`), icon allowlist Font APEX, dan konvensi metadata AI (`comments`), dari [oracle/apex](https://github.com/oracle/apex/tree/26.2) (`assets/LICENSE-oracle-apex.txt` di folder skill).
