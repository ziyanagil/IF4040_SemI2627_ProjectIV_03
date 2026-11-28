# Hasil Pengujian Operasi Basis Data Temporal (`sql/06_test_queries.sql`)

- **DBMS:** PostgreSQL 17 (`clinical_vt` schema)
- **Dataset:** MIMIC-IV Clinical Database Demo v2.2 (`100` pasien, `275` admisi, `915` *care-unit stays*, `140` *ICU stays*, `16.861` resep valid)
- **Raw Output:** [`output/test_results.txt`](test_results.txt)

---

## TEST 1: Allen's 13 Interval Relationships — Synthetic Matrix Verification

Memastikan seluruh 13 fungsi predikat Allen (`allen_before` .. `allen_equals`) serta `allen_relation()` bersifat *mutually exclusive* dan *collectively exhaustive* (`true_predicate_count = 1` pada setiap kasus).

| case_name | detected_relation | true_predicate_count |
| --- | --- | ---: |
| 1. before | `before` | 1 |
| 2. after | `after` | 1 |
| 3. meets | `meets` | 1 |
| 4. met_by | `met_by` | 1 |
| 5. overlaps | `overlaps` | 1 |
| 6. overlapped_by | `overlapped_by` | 1 |
| 7. starts | `starts` | 1 |
| 8. started_by | `started_by` | 1 |
| 9. during | `during` | 1 |
| 10. contains | `contains` | 1 |
| 11. finishes | `finishes` | 1 |
| 12. finished_by | `finished_by` | 1 |
| 13. equals | `equals` | 1 |

*(13 rows)*

---

## TEST 2: Allen's 13 Interval Relationships pada Data Nyata MIMIC-IV

### (a) Distribusi Relasi Allen Antar Pasangan Resep Pasien `10003400` (`hadm_id = 26467376`)

| allen_rel | pair_count |
| --- | ---: |
| `before` | 245 |
| `contains` | 153 |
| `finished_by` | 147 |
| `overlaps` | 87 |
| `starts` | 14 |
| `equals` | 13 |
| `started_by` | 4 |
| `meets` | 3 |

*(8 rows)*

### (b) Transisi Unit Perawatan Berurutan Menggunakan `allen_meets()` (`subject_id = 10003400`)

| hadm_id | from_unit | from_vs | transition_time | to_unit | to_ve | relation |
| ---: | --- | --- | --- | --- | --- | --- |
| 26090619 | Emergency Department | 2134-06-05 21:42:00 | 2134-06-06 03:44:00 | Med/Surg/Trauma | 2134-06-07 15:05:14 | `meets` |
| 29483621 | Emergency Department | 2136-11-04 16:08:00 | 2136-11-04 22:12:00 | Medicine | 2136-11-10 21:15:15 | `meets` |
| 29483621 | Medicine | 2136-11-04 22:12:00 | 2136-11-10 21:15:15 | Medicine | 2136-11-12 17:40:42 | `meets` |
| 26467376 | Emergency Department | 2136-12-09 13:16:00 | 2136-12-09 14:45:10 | Medicine | 2136-12-09 17:53:42 | `meets` |
| 26467376 | Medicine | 2136-12-09 14:45:10 | 2136-12-09 17:53:42 | Cardiac Surgery | 2136-12-11 17:57:35 | `meets` |
| 26467376 | Cardiac Surgery | 2136-12-09 17:53:42 | 2136-12-11 17:57:35 | Cardiac Surgery | 2136-12-15 16:28:54 | `meets` |
| 27296885 | Emergency Department | 2136-12-31 13:41:00 | 2137-01-01 00:35:00 | Medicine | 2137-01-01 19:04:37 | `meets` |
| 27296885 | Medicine | 2137-01-01 00:35:00 | 2137-01-01 19:04:37 | Medicine | 2137-01-03 17:05:56 | `meets` |
| 22390287 | Emergency Department | 2137-02-07 13:06:00 | 2137-02-07 21:44:00 | Hematology/Oncology | 2137-02-09 21:41:52 | `meets` |
| 22390287 | Hematology/Oncology | 2137-02-07 21:44:00 | 2137-02-09 21:41:52 | Hematology/Oncology | 2137-02-10 22:03:22 | `meets` |

*(10 rows)*

### (c) Relasi Allen antara `careunit_stays_vt` dan `icu_stays_vt` di Seluruh Pasien

| allen_rel | pair_count |
| --- | ---: |
| `meets` | 127 |
| `met_by` | 118 |
| `equals` | 111 |
| `before` | 89 |
| `after` | 87 |
| `starts` | 29 |
| `finishes` | 29 |
| `during` | 6 |

*(8 rows)*

---

## TEST 3: COALESCE (`range_agg` vs SQL Window Function) — Pasien `10003400`

### (a) Data Mentah `careunit_stays_vt` (12 baris pertama)

| transfer_id | hadm_id | eventtype | careunit | vs | ve |
| ---: | ---: | --- | --- | --- | --- |
| 33347721 | 26090619 | ED | Emergency Department | 2134-06-05 21:42:00 | 2134-06-06 03:44:00 |
| 34674153 | 26090619 | admit | Med/Surg/Trauma | 2134-06-06 03:44:00 | 2134-06-07 15:05:14 |
| 34948767 | 29483621 | ED | Emergency Department | 2136-11-04 16:08:00 | 2136-11-04 22:12:00 |
| 37667168 | 29483621 | admit | Medicine | 2136-11-04 22:12:00 | 2136-11-10 21:15:15 |
| 30642078 | 29483621 | transfer | Medicine | 2136-11-10 21:15:15 | 2136-11-12 17:40:42 |
| 33678912 | 26467376 | ED | Emergency Department | 2136-12-09 13:16:00 | 2136-12-09 14:45:10 |
| 39257822 | 26467376 | admit | Medicine | 2136-12-09 14:45:10 | 2136-12-09 17:53:42 |
| 37564185 | 26467376 | transfer | Cardiac Surgery | 2136-12-09 17:53:42 | 2136-12-11 17:57:35 |
| 34331623 | 26467376 | transfer | Cardiac Surgery | 2136-12-11 17:57:35 | 2136-12-15 16:28:54 |
| 36976997 | 27296885 | ED | Emergency Department | 2136-12-31 13:41:00 | 2137-01-01 00:35:00 |
| 30569566 | 27296885 | admit | Medicine | 2137-01-01 00:35:00 | 2137-01-01 19:04:37 |
| 36793080 | 27296885 | transfer | Medicine | 2137-01-01 19:04:37 | 2137-01-03 17:05:56 |

*(12 rows)*

### (b) Hasil `vt_coalesce_careunit_stays(10003400)` (`merged_tuple_count > 1` menandai penggabungan)

| subject_id | careunit | vs | ve | merged_tuple_count |
| ---: | --- | --- | --- | ---: |
| 10003400 | Emergency Department | 2134-06-05 21:42:00 | 2134-06-06 03:44:00 | 1 |
| 10003400 | Med/Surg/Trauma | 2134-06-06 03:44:00 | 2134-06-07 15:05:14 | 1 |
| 10003400 | Emergency Department | 2136-11-04 16:08:00 | 2136-11-04 22:12:00 | 1 |
| 10003400 | Medicine | 2136-11-04 22:12:00 | 2136-11-12 17:40:42 | **2** |
| 10003400 | Emergency Department | 2136-12-09 13:16:00 | 2136-12-09 14:45:10 | 1 |
| 10003400 | Medicine | 2136-12-09 14:45:10 | 2136-12-09 17:53:42 | 1 |
| 10003400 | Cardiac Surgery | 2136-12-09 17:53:42 | 2136-12-15 16:28:54 | **2** |
| 10003400 | Emergency Department | 2136-12-31 13:41:00 | 2137-01-01 00:35:00 | 1 |
| 10003400 | Medicine | 2137-01-01 00:35:00 | 2137-01-03 17:05:56 | **2** |
| 10003400 | Emergency Department | 2137-02-07 13:06:00 | 2137-02-07 21:44:00 | 1 |
| 10003400 | Hematology/Oncology | 2137-02-07 21:44:00 | 2137-02-18 19:06:18 | **3** |
| 10003400 | Medicine | 2137-02-24 14:05:00 | 2137-02-25 19:43:32 | 1 |

*(12 rows)*

### (c) Uji Ekivalensi `vt_coalesce_careunit_stays()` vs `vt_coalesce_careunit_stays_sql()`

| diff_rows |
| ---: |
| 0 |

*(1 row — hasil identik 100% di seluruh tabel)*

### (d) Coalesce Resep Obat (`vt_coalesce_prescriptions(10003400, 'Furosemide')`)

| subject_id | drug | vs | ve | merged_tuple_count |
| ---: | --- | --- | --- | ---: |
| 10003400 | Furosemide | 2134-06-06 10:00:00 | 2134-06-07 19:00:00 | 1 |
| 10003400 | Furosemide | 2136-11-10 18:00:00 | 2136-11-12 22:00:00 | 1 |
| 10003400 | Furosemide | 2137-01-01 02:00:00 | 2137-01-01 07:00:00 | 1 |
| 10003400 | Furosemide | 2137-01-01 12:00:00 | 2137-01-03 21:00:00 | 1 |
| 10003400 | Furosemide | 2137-02-08 01:00:00 | 2137-02-17 10:00:00 | **2** |
| 10003400 | Furosemide | 2137-02-28 11:00:00 | 2137-03-03 15:00:00 | **5** |
| 10003400 | Furosemide | 2137-03-04 12:00:00 | 2137-03-05 11:00:00 | 1 |
| 10003400 | Furosemide | 2137-03-05 14:00:00 | 2137-03-06 11:00:00 | 1 |
| 10003400 | Furosemide | 2137-03-09 03:00:00 | 2137-03-10 04:00:00 | **2** |
| 10003400 | Furosemide | 2137-03-10 13:00:00 | 2137-03-10 21:00:00 | 1 |

*(10 rows)*

---

## TEST 4: Temporal Projection ($\pi^V_D$) & Temporal Selection ($\sigma^V_P$)

### (a) Temporal Projection ke `(subject_id, careunit)` — `vt_project_careunit(10003400)`

| subject_id | careunit | vs | ve |
| ---: | --- | --- | --- |
| 10003400 | Emergency Department | 2134-06-05 21:42:00 | 2134-06-06 03:44:00 |
| 10003400 | Med/Surg/Trauma | 2134-06-06 03:44:00 | 2134-06-07 15:05:14 |
| 10003400 | Emergency Department | 2136-11-04 16:08:00 | 2136-11-04 22:12:00 |
| 10003400 | Medicine | 2136-11-04 22:12:00 | 2136-11-12 17:40:42 |
| 10003400 | Emergency Department | 2136-12-09 13:16:00 | 2136-12-09 14:45:10 |
| 10003400 | Medicine | 2136-12-09 14:45:10 | 2136-12-09 17:53:42 |
| 10003400 | Cardiac Surgery | 2136-12-09 17:53:42 | 2136-12-15 16:28:54 |
| 10003400 | Emergency Department | 2136-12-31 13:41:00 | 2137-01-01 00:35:00 |
| 10003400 | Medicine | 2137-01-01 00:35:00 | 2137-01-03 17:05:56 |
| 10003400 | Emergency Department | 2137-02-07 13:06:00 | 2137-02-07 21:44:00 |

*(10 rows)*

### (b) Temporal Selection: Unit Perawatan `'%Cardiac%'` — `vt_select_careunit('%Cardiac%', 10003400)`

| transfer_id | hadm_id | eventtype | careunit | vs | ve |
| ---: | ---: | --- | --- | --- | --- |
| 37564185 | 26467376 | transfer | Cardiac Surgery | 2136-12-09 17:53:42 | 2136-12-11 17:57:35 |
| 34331623 | 26467376 | transfer | Cardiac Surgery | 2136-12-11 17:57:35 | 2136-12-15 16:28:54 |

*(2 rows)*

### (c) Temporal Selection: Resep IV Furosemide — `vt_select_prescriptions('Furosemide', 'IV', 10003400)`

| rx_id | hadm_id | drug | dose_val_rx | dose_unit_rx | route | vs | ve |
| ---: | ---: | --- | ---: | --- | --- | --- | --- |
| 941 | 22390287 | Furosemide | 20 | mg | IV | 2137-02-08 02:00:00 | 2137-02-09 01:00:00 |
| 1082 | 20214994 | Furosemide | 20 | mg | IV | 2137-02-28 11:00:00 | 2137-03-01 10:00:00 |
| 1084 | 20214994 | Furosemide | 20 | mg | IV | 2137-02-28 19:00:00 | 2137-03-01 18:00:00 |
| 1095 | 20214994 | Furosemide | 20 | mg | IV | 2137-03-01 13:00:00 | 2137-03-02 12:00:00 |
| 1102 | 20214994 | Furosemide | 20 | mg | IV | 2137-03-02 12:00:00 | 2137-03-03 11:00:00 |
| 1111 | 20214994 | Furosemide | 20 | mg | IV | 2137-03-02 20:00:00 | 2137-03-03 15:00:00 |
| 1123 | 20214994 | Furosemide | 20 | mg | IV | 2137-03-04 12:00:00 | 2137-03-05 11:00:00 |
| 1134 | 20214994 | Furosemide | 20 | mg | IV | 2137-03-05 14:00:00 | 2137-03-06 11:00:00 |

*(8 rows)*

---

## TEST 5: Temporal Union ($\cup^V$) & Temporal Set Difference ($-^V$)

### (a) Temporal Union: `careunit_stays_vt (ICU)` $\cup^V$ `icu_stays_vt` (`subject_id = 10003400`)

| subject_id | careunit | vs | ve |
| ---: | --- | --- | --- |
| 10003400 | Medical/Surgical Intensive Care Unit (MICU/SICU) | 2137-02-25 23:37:19 | 2137-03-10 21:29:36 |
| 10003400 | Medical/Surgical Intensive Care Unit (MICU/SICU) | 2137-08-10 19:54:51 | 2137-08-13 17:54:54 |
| 10003400 | Coronary Care Unit (CCU) | 2137-08-17 17:36:37 | 2137-09-02 19:17:11 |
| 10003400 | Medical Intensive Care Unit (MICU) | 2137-08-18 20:54:06 | 2137-09-02 19:17:11 |

*(4 rows)*

### (b) Temporal Set Difference: `admissions_vt` $-^V$ `icu_stays_vt` (`subject_id = 10003400`)
*(Admisi `20214994` dan `23559586` terbelah secara otomatis oleh masa ICU)*

| subject_id | hadm_id | admission_type | vs | ve |
| ---: | ---: | --- | --- | --- |
| 10003400 | 26090619 | EW EMER. | 2134-06-06 02:25:00 | 2134-06-07 15:05:00 |
| 10003400 | 29483621 | EW EMER. | 2136-11-04 20:43:00 | 2136-11-12 17:40:00 |
| 10003400 | 26467376 | EW EMER. | 2136-12-09 14:44:00 | 2136-12-15 16:00:00 |
| 10003400 | 27296885 | EW EMER. | 2136-12-31 21:40:00 | 2137-01-03 17:05:00 |
| 10003400 | 22390287 | EW EMER. | 2137-02-07 19:42:00 | 2137-02-18 18:30:00 |
| 10003400 | 20214994 | URGENT | 2137-02-24 10:00:00 | 2137-02-25 23:37:19 |
| 10003400 | 20214994 | URGENT | 2137-03-10 21:29:36 | 2137-03-19 15:45:00 |
| 10003400 | 23559586 | URGENT | 2137-08-04 00:07:00 | 2137-08-10 19:54:51 |
| 10003400 | 23559586 | URGENT | 2137-08-13 17:54:54 | 2137-08-17 17:36:37 |

*(9 rows)*

### (c) Temporal Set Difference: `careunit_stays_vt` $-^V$ `icu_stays_vt` (unit ICU pasien `10003400`)

| subject_id | careunit | vs | ve |
| ---: | --- | --- | --- |
| 10003400 | Medical Intensive Care Unit (MICU) | 2137-08-18 20:54:06 | 2137-09-02 19:17:11 |

*(1 row)*

---

## TEST 6: Temporal Join ($\bowtie^V$) & Temporal Timeslice ($\tau^V_t$)

### (a) Temporal Join: `careunit_stays_vt` $\bowtie^V$ `prescriptions_vt` (`Furosemide`, pasien `10003400`)

| subject_id | hadm_id | careunit | drug | dose_val_rx | dose_unit_rx | vs | ve | allen_rel |
| ---: | ---: | --- | --- | ---: | --- | --- | --- | --- |
| 10003400 | 26090619 | Med/Surg/Trauma | Furosemide | 40 | mg | 2134-06-06 10:00:00 | 2134-06-07 15:05:14 | `overlaps` |
| 10003400 | 29483621 | Medicine | Furosemide | 80 | mg | 2136-11-10 18:00:00 | 2136-11-10 21:15:15 | `overlaps` |
| 10003400 | 29483621 | Medicine | Furosemide | 80 | mg | 2136-11-10 21:15:15 | 2136-11-12 17:40:42 | `during` |
| 10003400 | 27296885 | Medicine | Furosemide | 40 | mg | 2137-01-01 02:00:00 | 2137-01-01 07:00:00 | `contains` |
| 10003400 | 27296885 | Medicine | Furosemide | 40 | mg | 2137-01-01 12:00:00 | 2137-01-01 19:04:37 | `overlaps` |
| 10003400 | 27296885 | Medicine | Furosemide | 40 | mg | 2137-01-01 19:04:37 | 2137-01-03 17:05:56 | `during` |
| 10003400 | 22390287 | Hematology/Oncology | Furosemide | 20 | mg | 2137-02-08 01:00:00 | 2137-02-09 21:41:52 | `overlaps` |
| 10003400 | 22390287 | Hematology/Oncology | Furosemide | 20 | mg | 2137-02-08 02:00:00 | 2137-02-09 01:00:00 | `contains` |
| 10003400 | 22390287 | Hematology/Oncology | Furosemide | 20 | mg | 2137-02-09 21:41:52 | 2137-02-10 22:03:22 | `during` |
| 10003400 | 22390287 | Hematology/Oncology | Furosemide | 20 | mg | 2137-02-10 22:03:22 | 2137-02-17 10:00:00 | `overlapped_by` |
| 10003400 | 20214994 | Medical/Surgical Intensive Care Unit (MICU/SICU) | Furosemide | 20 | mg | 2137-02-28 11:00:00 | 2137-03-01 10:00:00 | `contains` |
| 10003400 | 20214994 | Medical/Surgical Intensive Care Unit (MICU/SICU) | Furosemide | 20 | mg | 2137-02-28 19:00:00 | 2137-03-01 18:00:00 | `contains` |

*(12 rows)*

### (b) Temporal Join: `admissions_vt` $\bowtie^V$ `icu_stays_vt` (`subject_id = 10003400`)

| subject_id | hadm_id | stay_id | admission_type | first_careunit | vs | ve | allen_rel |
| ---: | ---: | ---: | --- | --- | --- | --- | --- |
| 10003400 | 20214994 | 32128372 | URGENT | Medical/Surgical Intensive Care Unit (MICU/SICU) | 2137-02-25 23:37:19 | 2137-03-10 21:29:36 | `during` |
| 10003400 | 23559586 | 34577403 | URGENT | Medical/Surgical Intensive Care Unit (MICU/SICU) | 2137-08-10 19:54:51 | 2137-08-13 17:54:54 | `during` |
| 10003400 | 23559586 | 38383343 | URGENT | Coronary Care Unit (CCU) | 2137-08-17 17:36:37 | 2137-09-02 17:05:00 | `overlapped_by` |

*(3 rows)*

### (c) Temporal Timeslice Keadaan Lengkap Pasien pada `2136-12-10 12:00:00`

| snapshot_time | subject_id | gender | anchor_age | hadm_id | admission_type | careunit | in_icu | active_drugs |
| --- | ---: | --- | ---: | ---: | --- | --- | --- | --- |
| 2136-12-10 12:00:00 | 10003400 | F | 72 | 26467376 | EW EMER. | Cardiac Surgery | `false` | 0.9% Sodium Chloride (Mini Bag Plus) (100 mL), CeftriaXONE (1 gm), Diltiazem (30 mg), Docusate Sodium (100 mg), Heparin Flush (10 units/ml) (5 mL), Heparin Flush (100 units/ml) (5 mL), Metoprolol Tartrate (50 mg), OxycoDONE (Immediate Release) (10 mg), Polyethylene Glycol (17 g), Potassium Chloride (40 mEq), Potassium Chloride (60 mEq), Senna (8.6 mg), Sodium Chloride 0.9% Flush (10 mL), Sodium Chloride 0.9% Flush (3 mL), SW (400 mL), Tucks Hemorrhoidal Oint 1% (1 Appl), Vitamin D (1000 UNIT) |

*(1 row)*

### (d) Resep Aktif pada `2136-12-10 12:00:00` (`subject_id = 10003400`, 10 baris pertama)

| subject_id | hadm_id | drug | dose_val_rx | dose_unit_rx | route | vs | ve |
| ---: | ---: | --- | ---: | --- | --- | --- | --- |
| 10003400 | 26467376 | 0.9% Sodium Chloride (Mini Bag Plus) | 100 | mL | IV | 2136-12-10 02:00:00 | 2136-12-13 15:00:00 |
| 10003400 | 26467376 | CeftriaXONE | 1 | gm | IV | 2136-12-10 02:00:00 | 2136-12-13 15:00:00 |
| 10003400 | 26467376 | Diltiazem | 30 | mg | PO/NG | 2136-12-09 20:00:00 | 2136-12-12 08:00:00 |
| 10003400 | 26467376 | Docusate Sodium | 100 | mg | PO/NG | 2136-12-09 21:00:00 | 2136-12-11 15:00:00 |
| 10003400 | 26467376 | Heparin Flush (10 units/ml) | 5 | mL | IV | 2136-12-10 08:00:00 | 2136-12-15 20:00:00 |
| 10003400 | 26467376 | Heparin Flush (100 units/ml) | 5 | mL | IV | 2136-12-09 22:00:00 | 2136-12-15 20:00:00 |
| 10003400 | 26467376 | Metoprolol Tartrate | 50 | mg | PO/NG | 2136-12-09 20:00:00 | 2136-12-12 15:00:00 |
| 10003400 | 26467376 | OxycoDONE (Immediate Release) | 10 | mg | PO/NG | 2136-12-09 22:00:00 | 2136-12-11 15:00:00 |
| 10003400 | 26467376 | Polyethylene Glycol | 17 | g | PO/NG | 2136-12-09 21:00:00 | 2136-12-11 15:00:00 |
| 10003400 | 26467376 | Potassium Chloride | 60 | mEq | PO | 2136-12-10 08:00:00 | 2136-12-11 15:00:00 |

*(10 rows)*

---

## TEST 7: Valid-Time DML (`INSERT`, `SEQUENCED UPDATE`, `SEQUENCED DELETE`)

*Dijalankan di dalam transaksi `BEGIN; ... ROLLBACK;` agar dataset sumber tetap bersih.*

### (a) Kondisi Awal `careunit_stays_vt` (`subject_id = 10003400`, `hadm_id = 26090619`)

| transfer_id | subject_id | hadm_id | eventtype | careunit | vs | ve |
| ---: | ---: | ---: | --- | --- | --- | --- |
| 33347721 | 10003400 | 26090619 | ED | Emergency Department | 2134-06-05 21:42:00 | 2134-06-06 03:44:00 |
| 34674153 | 10003400 | 26090619 | admit | Med/Surg/Trauma | 2134-06-06 03:44:00 | 2134-06-07 15:05:14 |

*(2 rows)*

### (b) Valid-Time `INSERT` dengan `p_coalesce_adjacent := TRUE`

| action | transfer_id | subject_id | hadm_id | careunit | vs | ve |
| --- | ---: | ---: | ---: | --- | --- | --- |
| `INSERTED_COALESCED` | 40000001 | 10003400 | 26090619 | Med/Surg/Trauma | 2134-06-06 03:44:00 | 2134-06-08 10:00:00 |

*(1 row)*

### (c) Sequenced Valid-Time `UPDATE`: `[2134-06-06 12:00, 2134-06-07 08:00)` $\rightarrow$ `Observation Unit`

| segment_role | transfer_id | subject_id | hadm_id | eventtype | careunit | vs | ve |
| --- | ---: | ---: | ---: | --- | --- | --- | --- |
| `PRESERVED_PREFIX` | 40000001 | 10003400 | 26090619 | transfer | Med/Surg/Trauma | 2134-06-06 03:44:00 | 2134-06-06 12:00:00 |
| `UPDATED_SLICE` | 40000002 | 10003400 | 26090619 | transfer | Observation Unit | 2134-06-06 12:00:00 | 2134-06-07 08:00:00 |
| `PRESERVED_SUFFIX` | 40000003 | 10003400 | 26090619 | transfer | Med/Surg/Trauma | 2134-06-07 08:00:00 | 2134-06-08 10:00:00 |

*(3 rows)*

### (d) Sequenced Valid-Time `DELETE`: Hapus `[2134-06-07 18:00, 2134-06-08 02:00)`

| action | transfer_id | subject_id | careunit | vs | ve |
| --- | ---: | ---: | --- | --- | --- |
| `SPLIT_LEFT_RETAINED` | 40000003 | 10003400 | Med/Surg/Trauma | 2134-06-07 08:00:00 | 2134-06-07 18:00:00 |
| `SPLIT_RIGHT_RETAINED` | 40000004 | 10003400 | Med/Surg/Trauma | 2134-06-08 02:00:00 | 2134-06-08 10:00:00 |

*(2 rows)*

### (e) Keadaan Akhir `careunit_stays_vt` Setelah Insert + Update + Delete

| transfer_id | subject_id | hadm_id | eventtype | careunit | vs | ve |
| ---: | ---: | ---: | --- | --- | --- | --- |
| 33347721 | 10003400 | 26090619 | ED | Emergency Department | 2134-06-05 21:42:00 | 2134-06-06 03:44:00 |
| 40000001 | 10003400 | 26090619 | transfer | Med/Surg/Trauma | 2134-06-06 03:44:00 | 2134-06-06 12:00:00 |
| 40000002 | 10003400 | 26090619 | transfer | Observation Unit | 2134-06-06 12:00:00 | 2134-06-07 08:00:00 |
| 40000003 | 10003400 | 26090619 | transfer | Med/Surg/Trauma | 2134-06-07 08:00:00 | 2134-06-07 18:00:00 |
| 40000004 | 10003400 | 26090619 | transfer | Med/Surg/Trauma | 2134-06-08 02:00:00 | 2134-06-08 10:00:00 |

*(5 rows)*

### (f) Valid-Time Prescription DML (`vt_insert_prescription`, `vt_update_prescription_dose`, `vt_delete_prescription`)

1. **Insert (`Test-Heparin`, `5000 UNIT`):**

| action | rx_id | drug | dose | vs | ve |
| --- | ---: | --- | --- | --- | --- |
| `INSERTED` | 16862 | Test-Heparin | 5000 UNIT | 2134-06-06 08:00:00 | 2134-06-07 08:00:00 |

2. **Sequenced Update Dose (`7500 UNIT` pada `[2134-06-06 14:00, 2134-06-06 20:00)`):**

| segment_role | rx_id | drug | dose_val_rx | dose_unit_rx | vs | ve |
| --- | ---: | --- | ---: | --- | --- | --- |
| `PRESERVED_PREFIX` | 16863 | Test-Heparin | 5000 | UNIT | 2134-06-06 08:00:00 | 2134-06-06 14:00:00 |
| `UPDATED_SLICE` | 16864 | Test-Heparin | 7500 | UNIT | 2134-06-06 14:00:00 | 2134-06-06 20:00:00 |
| `PRESERVED_SUFFIX` | 16865 | Test-Heparin | 5000 | UNIT | 2134-06-06 20:00:00 | 2134-06-07 08:00:00 |

3. **Sequenced Delete (`[2134-06-06 16:00, 2134-06-07 00:00)`):**

| action | rx_id | drug | vs | ve |
| --- | ---: | --- | --- | --- |
| `TRIMMED_RIGHT` | 16866 | Test-Heparin | 2134-06-06 14:00:00 | 2134-06-06 16:00:00 |
| `TRIMMED_LEFT` | 16867 | Test-Heparin | 2134-06-07 00:00:00 | 2134-06-07 08:00:00 |

4. **Keadaan Akhir `Test-Heparin` Sebelum `ROLLBACK`:**

| rx_id | drug | dose_val_rx | dose_unit_rx | vs | ve |
| ---: | --- | ---: | --- | --- | --- |
| 16863 | Test-Heparin | 5000 | UNIT | 2134-06-06 08:00:00 | 2134-06-06 14:00:00 |
| 16866 | Test-Heparin | 7500 | UNIT | 2134-06-06 14:00:00 | 2134-06-06 16:00:00 |
| 16867 | Test-Heparin | 5000 | UNIT | 2134-06-07 00:00:00 | 2134-06-07 08:00:00 |

*(3 rows — diakhiri `ROLLBACK`)*
