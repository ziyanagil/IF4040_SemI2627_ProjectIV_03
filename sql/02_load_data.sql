-- =============================================================================
-- IF4040 Pemodelan Data Lanjut - Project IV: Temporal Database (Valid Time)
-- 02_load_data.sql: Load cleaned MIMIC-IV Demo v2.2 CSVs into clinical_vt
-- Run from Project-4-Temporal_Database/ directory with psql.
-- =============================================================================

SET search_path TO clinical_vt, public;

TRUNCATE TABLE prescriptions_vt, icu_stays_vt, careunit_stays_vt, admissions_vt, patients RESTART IDENTITY CASCADE;

\copy patients (subject_id, gender, anchor_age, anchor_year, anchor_year_group, dod) FROM 'data/extracted/patients.csv' WITH (FORMAT csv, HEADER true, NULL '');

\copy admissions_vt (hadm_id, subject_id, admission_type, admission_location, discharge_location, insurance, hospital_expire_flag, vs, ve) FROM 'data/extracted/admissions_vt.csv' WITH (FORMAT csv, HEADER true, NULL '');

\copy careunit_stays_vt (transfer_id, subject_id, hadm_id, eventtype, careunit, vs, ve) FROM 'data/extracted/careunit_stays_vt.csv' WITH (FORMAT csv, HEADER true, NULL '');

\copy icu_stays_vt (stay_id, subject_id, hadm_id, first_careunit, last_careunit, vs, ve) FROM 'data/extracted/icu_stays_vt.csv' WITH (FORMAT csv, HEADER true, NULL '');

\copy prescriptions_vt (rx_id, subject_id, hadm_id, pharmacy_id, drug, drug_type, dose_val_rx, dose_unit_rx, route, vs, ve) FROM 'data/extracted/prescriptions_vt.csv' WITH (FORMAT csv, HEADER true, NULL '');

-- Synchronize serial sequence after explicit rx_id load
SELECT setval(pg_get_serial_sequence('prescriptions_vt', 'rx_id'), COALESCE(MAX(rx_id), 1)) FROM prescriptions_vt;

-- Row count verification
SELECT 'patients' AS table_name, COUNT(*) AS row_count FROM patients
UNION ALL
SELECT 'admissions_vt', COUNT(*) FROM admissions_vt
UNION ALL
SELECT 'careunit_stays_vt', COUNT(*) FROM careunit_stays_vt
UNION ALL
SELECT 'icu_stays_vt', COUNT(*) FROM icu_stays_vt
UNION ALL
SELECT 'prescriptions_vt', COUNT(*) FROM prescriptions_vt
ORDER BY table_name;
