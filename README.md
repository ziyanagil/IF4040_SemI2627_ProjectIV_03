# IF4040 Pemodelan Data Lanjut — Project IV (Temporal Database & PostgreSQL)
### Sistem Riwayat Perawatan Klinis dan Terapi Obat Pasien Rumah Sakit (Valid-Time Temporal Database)

[![PostgreSQL](https://img.shields.io/badge/PostgreSQL-17+-blue.svg)](https://www.postgresql.org/)
[![Python](https://img.shields.io/badge/Python-3.10+-yellow.svg)](https://www.python.org/)
[![MIMIC-IV](https://img.shields.io/badge/Dataset-MIMIC--IV%20Demo%20v2.2-green.svg)](https://doi.org/10.13026/07hj-2a80)

---

## 1. Deskripsi Singkat

Basis data temporal ini mengimplementasikan pengelolaan data temporal 1 dimensi (**Valid Time**) menggunakan **PostgreSQL 17** dan model representasi fisik **1NF Tuple-Timestamped** (*Snodgrass' Tuple-Timestamped Representation Scheme* untuk dimensi *valid time*):

$$R = (A_1, \dots, A_n, V_s, V_e)$$

dengan semantik interval setengah-terbuka $[V_s, V_e)$ ($V_s < V_e$) yang diperkuat oleh fitur temporal native PostgreSQL: tipe komposit kustom `vt_period`, kolom turunan `valid_period TSRANGE`, `TSMULTIRANGE` (`range_agg()`), indeks `GiST`, ekstensi `btree_gist`, serta *exclusion constraint* `EXCLUDE USING gist` untuk mencegah tumpang-tindih riwayat perawatan per pasien.

Studi kasus menggunakan dataset rekam medis elektronik **MIMIC-IV Clinical Database Demo v2.2** ([PhysioNet](https://physionet.org/content/mimiciv/2.2/) | DOI: `10.13026/07hj-2a80`) pada skema `clinical_vt` yang terdiri atas **5 relasi** (1 relasi *snapshot* + 4 relasi *valid-time*):

1. **`patients`** *(snapshot entity)*: Data demografis 100 pasien (`subject_id`, `gender`, `anchor_age`, `anchor_year`, `anchor_year_group`, `dod`).
2. **`admissions_vt`** *(valid-time)*: 275 catatan masa rawat inap rumah sakit (`[admittime, dischtime)`), dilindungi constraint anti-overlap per pasien.
3. **`careunit_stays_vt`** *(valid-time)*: 915 catatan perpindahan bangsal/unit perawatan (`[intime, outtime)`), dilindungi constraint anti-overlap per pasien.
4. **`icu_stays_vt`** *(valid-time)*: 140 catatan masa perawatan intensif ICU (`[intime, outtime)`), dilindungi constraint anti-overlap per pasien.
5. **`prescriptions_vt`** *(valid-time)*: 16.861 catatan terapi resep obat valid (`[starttime, stoptime)`), mengizinkan *concurrent medications* (beberapa obat aktif sekaligus pada waktu yang sama).

---

## 2. Struktur Direktori

```text
IF4040_SemI2627_ProjectIV_03/
├── README.md                                         # Dokumentasi terpadu & panduan menjalankan program
├── data/
│   ├── raw/
│   │   └── mimic-iv-clinical-database-demo-2.2/      # Dataset mentah MIMIC-IV Demo v2.2 (.csv.gz)
│   └── extracted/                                    # Data sample bersih (.csv) hasil ETL untuk PostgreSQL
│       ├── patients.csv                              # 100 pasien
│       ├── admissions_vt.csv                         # 275 admisi rumah sakit [vs, ve)
│       ├── careunit_stays_vt.csv                     # 915 perpindahan unit perawatan [vs, ve)
│       ├── icu_stays_vt.csv                          # 140 perawatan ICU [vs, ve)
│       └── prescriptions_vt.csv                      # 16.861 resep obat valid [vs, ve)
├── scripts/
│   ├── prepare_data.py                               # Script Python ekstraksi & pembersihan dari data/raw ke data/extracted
│   └── run_all.sh                                    # Menjalankan 01..06 SQL secara berurutan & menyimpan output
├── sql/
│   ├── 01_ddl.sql                                    # Ekstensi btree_gist, tipe vt_period, tabel, indeks & constraint
│   ├── 02_load_data.sql                              # Memuat seluruh file CSV dari data/extracted ke schema clinical_vt
│   ├── 03_allen_predicates.sql                       # 13 predikat relasi interval Allen + allen_relation()
│   ├── 04_temporal_dml.sql                           # Valid-time Insert, Sequenced Update, Sequenced Delete
│   ├── 05_temporal_algebra.sql                       # Coalesce, Projection, Selection, Union, Difference, Join, Timeslice
│   └── 06_test_queries.sql                           # Query pengujian menyeluruh untuk seluruh fungsi
└── output/
    ├── test_results.txt                              # Hasil eksekusi aktual seluruh query uji (raw psql output)
    └── test_results.md                               # Hasil eksekusi terformat dalam tabel Markdown
```

---

## 3. Prasyarat & Instalasi Software

Proyek ini memanfaatkan tipe `TSMULTIRANGE` dan agregat `range_agg()` (tersedia sejak **PostgreSQL 14+**, diuji penuh pada **PostgreSQL 17**) serta ekstensi standar `btree_gist` (termasuk dalam paket `postgresql-contrib` / Homebrew PostgreSQL).

### macOS (Homebrew)
```bash
# 1. Instal PostgreSQL 17 (atau 18) dan Python 3
brew install postgresql@17 python

# 2. Arahkan perintah CLI (psql, createdb, dropdb) ke PostgreSQL 17
brew link --force --overwrite postgresql@17

# 3. Jalankan layanan PostgreSQL
brew services restart postgresql@17

# 4. Verifikasi versi aktif & buat superuser role 'postgres'
psql --version
createuser -s postgres 2>/dev/null || true
```

> **Catatan Troubleshooting (macOS):**
> - Jika muncul error `could not connect to server` atau `psql: command not found`, pastikan layanan Homebrew aktif (`brew services list`) dan PATH mengarah ke `/opt/homebrew/opt/postgresql@17/bin`.
> - Jika menggunakan versi PostgreSQL lain (misalnya `@18`), sesuaikan variabel `PSQL_BIN=$(which psql)` saat menjalankan `scripts/run_all.sh`.

### Linux (Ubuntu / Debian)
```bash
sudo apt update && sudo apt install -y postgresql postgresql-contrib python3
sudo systemctl enable --now postgresql
sudo -u postgres createuser -s postgres 2>/dev/null || true
```

### Windows
Instal **PostgreSQL 14–17** melalui [EnterpriseDB](https://www.enterprisedb.com/downloads/postgres-postgresql-downloads) (pastikan komponen `Command Line Tools` ikut terinstal) dan **Python 3.10+** dari [python.org](https://www.python.org/downloads/). Jalankan perintah `psql` melalui *SQL Shell (psql)* atau *Git Bash* / *WSL*.

---

## 4. Cara Menjalankan Program

Jalankan seluruh perintah berikut dari direktori utama proyek (`IF4040_SemI2627_ProjectIV_03/`):

### Langkah 1 (Opsional): Ekstrak Ulang Data Bersih dari `data/raw/`
> *Catatan: Hasil ekstraksi bersih sudah tersedia di `data/extracted/*.csv`, sehingga langkah ini dapat dilewati kecuali jika ingin menjalankan ulang proses ETL dari arsip `.csv.gz`.*

```bash
python3 scripts/prepare_data.py
```
Script `prepare_data.py` secara otomatis:
1. Membaca arsip `.csv.gz` dari `data/raw/mimic-iv-clinical-database-demo-2.2/`.
2. Menyaring penanda kejadian sesaat (*discharge marker* tanpa `outtime`/`careunit`) dan catatan resep anomali dengan interval nol/negatif (`starttime >= stoptime`).
3. Menulis 5 file CSV bersih ke folder `data/extracted/`.

### Langkah 2: Siapkan Database Target
```bash
# (Opsional) Hapus database lama jika ingin reset bersih dari awal
dropdb -U postgres --if-exists project4_temporal

# Buat database baru
createdb -U postgres project4_temporal
```

### Langkah 3A: Eksekusi Otomatis Seluruh Skrip (`run_all.sh`)
Cara tercepat untuk membangun skema, memuat data, memasang seluruh fungsi temporal, dan menjalankan seluruh query pengujian:

```bash
# macOS (Homebrew PostgreSQL 17)
PG_USER=postgres DB_NAME=project4_temporal ./scripts/run_all.sh

# Linux / sistem lain dengan psql di PATH
PSQL_BIN=$(which psql) PG_USER=postgres DB_NAME=project4_temporal ./scripts/run_all.sh
```
> **Variabel Konfigurasi `run_all.sh`:** `PSQL_BIN` (default `/opt/homebrew/opt/postgresql@17/bin/psql`), `DB_NAME` (default `project4_temporal`), `PG_HOST` (default `localhost`), `PG_PORT` (default `5432`), dan `PG_USER` (default `$USER`).

### Langkah 3B: Eksekusi Manual Langkah demi Langkah (Alternatif)
Jika ingin mengeksekusi masing-masing skrip SQL secara terpisah (misalnya di Linux/Windows):

```bash
psql -U postgres -d project4_temporal -v ON_ERROR_STOP=1 -f sql/01_ddl.sql
psql -U postgres -d project4_temporal -v ON_ERROR_STOP=1 -f sql/02_load_data.sql
psql -U postgres -d project4_temporal -v ON_ERROR_STOP=1 -f sql/03_allen_predicates.sql
psql -U postgres -d project4_temporal -v ON_ERROR_STOP=1 -f sql/04_temporal_dml.sql
psql -U postgres -d project4_temporal -v ON_ERROR_STOP=1 -f sql/05_temporal_algebra.sql
psql -U postgres -d project4_temporal -v ON_ERROR_STOP=1 -f sql/06_test_queries.sql > output/test_results.txt
```

### Langkah 4: Periksa Hasil Pengujian
Seluruh output query verifikasi (7 blok pengujian) tersimpan di [`output/test_results.txt`](output/test_results.txt) serta versi tabel Markdown di [`output/test_results.md`](output/test_results.md). Dapat terhubung juga secara interaktif menggunakan:
```bash
psql -U postgres -d project4_temporal
```
lalu menyetel skema aktif dengan `SET search_path TO clinical_vt, public;`.

### Langkah 5 (Opsional): Kompilasi Ulang Laporan PDF
```bash
cd report
pdflatex -interaction=nonstopmode IF4040_SemI2627_ProjectIV_01.tex
pdflatex -interaction=nonstopmode IF4040_SemI2627_ProjectIV_01.tex
```
> **Catatan Pengumpulan:** Sebelum mengunggah ke Edunex, sesuaikan nomor kelompok, daftar anggota pada bagian pembagian tugas, dan tautan video presentasi di dalam file `.tex`, serta pastikan nama file PDF mengikuti format `IF4040_SemI2627_ProjectIV_<nokelompok>.pdf`.

---

## 5. Daftar Fungsi & Operasi Temporal yang Diimplementasikan

### A. Tipe Data Buatan & Utilitas (`sql/01_ddl.sql`)
- Tipe komposit `vt_period AS (vs TIMESTAMP, ve TIMESTAMP)`
- Fungsi pembantu: `make_vt_period(vs, ve)`, `vt_to_tsrange(vt_period)`, `tsrange_to_vt(TSRANGE)`

### B. Predikat Allen's 13 Interval Relationships (`sql/03_allen_predicates.sql`)
Menggunakan evaluasi eksplisit terhadap batas `lower()` dan `upper()` interval setengah-terbuka `[vs, ve)` (menghindari ambiguitas operator bawaan `<<` pada `TSRANGE` yang menganggap interval bertemu sebagai `before`):
- `allen_before(a, b)`, `allen_after(a, b)`
- `allen_meets(a, b)`, `allen_met_by(a, b)`
- `allen_overlaps(a, b)`, `allen_overlapped_by(a, b)`
- `allen_starts(a, b)`, `allen_started_by(a, b)`
- `allen_during(a, b)`, `allen_contains(a, b)`
- `allen_finishes(a, b)`, `allen_finished_by(a, b)`
- `allen_equals(a, b)`
- `allen_relation(a, b)` *(tersedia overload untuk `TSRANGE`, `vt_period`, dan 4 parameter `TIMESTAMP`)*

### C. Valid-Time DML (`sql/04_temporal_dml.sql`)
- **Insert:** `vt_insert_careunit_stay(...)` (mendukung validasi overlap dan opsi `p_coalesce_adjacent`), `vt_insert_prescription(...)`
- **Sequenced Update:** `vt_update_careunit_stay(...)`, `vt_update_prescription_dose(...)` — memecah interval eksisting menjadi `PRESERVED_PREFIX`, `UPDATED_SLICE`, dan `PRESERVED_SUFFIX` sesuai rentang waktu pembaruan.
- **Sequenced Delete:** `vt_delete_careunit_stay(...)`, `vt_delete_prescription(...)` — menghapus tepat pada rentang `[vs, ve)` dan melakukan *trim* atau *split* pada sisa interval di luar rentang hapus.

### D. Fungsi Khusus Coalesce & Aljabar Relasional Temporal (`sql/05_temporal_algebra.sql`)
- **Coalesce:** `vt_coalesce_ranges()`, `vt_coalesce_careunit_stays()` (`range_agg` / `TSMULTIRANGE`), `vt_coalesce_careunit_stays_sql()` (algoritma *gap-and-island* dengan SQL Window Function), `vt_coalesce_prescriptions()`
- **Temporal Projection ($\pi^V_D$):** `vt_project_careunit()`, `vt_project_prescription_drugs()`
- **Temporal Selection ($\sigma^V_P$):** `vt_select_careunit()`, `vt_select_prescriptions()`
- **Temporal Union ($\cup^V$):** `vt_union_icu_careunits()`
- **Temporal Set Difference ($-^V$):** `vt_diff_admission_minus_icu()`, `vt_diff_careunit_minus_icu()`
- **Temporal Join ($\bowtie^V$):** `vt_join_careunit_prescriptions()`, `vt_join_admissions_icu()`
- **Temporal Timeslice ($\tau^V_t$):** `vt_timeslice_careunit()`, `vt_timeslice_prescriptions()`, `vt_timeslice_patient_state()`

### E. Ringkasan Hasil Pengujian (`sql/06_test_queries.sql` $\rightarrow$ `output/test_results.txt`)
- **Matriks 13 Relasi Allen:** 13/13 kasus terklasifikasi akurat dengan `true_predicate_count = 1` per baris (*mutually exclusive & exhaustive*).
- **Data Klinis Nyata:** Seluruh 13 relasi Allen terdeteksi alami pada pasangan resep dan perpindahan unit pasien `10003400` serta perbandingan `careunit_stays_vt` vs `icu_stays_vt`.
- **Verifikasi Coalesce:** Perbandingan `vt_coalesce_careunit_stays()` (`TSMULTIRANGE`) dan `vt_coalesce_careunit_stays_sql()` (*Window Function*) menghasilkan **`diff_rows = 0`** di seluruh tabel.
- **Set Difference & DML:** Operasi selisih temporal `vt_diff_admission_minus_icu(10003400)` berhasil membelah interval admisi `20214994` dan `23559586` di sekitar masa ICU, serta pengujian DML dalam blok `BEGIN; ... ROLLBACK;` memverifikasi perilaku *coalesce*, *split*, dan *trim*.

---

## 6. Informasi Kelompok

- **Mata Kuliah:** IF4040 Pemodelan Data Lanjut
- **Institusi:** Institut Teknologi Bandung
- **Tahun Akademik:** Semester I 2026/2027
- **Kelompok:** 3
- **Anggota:**
  1. 13523068 - Muh Rusmin Nurwadin
  2. 13523072 - Sabilul Huda
  3. 13622076 - Ziyan Agil Nur Ramadhan
  4. 18223038 - Rafli Dwi Nugraha
