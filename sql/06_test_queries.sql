-- =============================================================================
-- IF4040 Pemodelan Data Lanjut - Project IV: Temporal Database (Valid Time)
-- 06_test_queries.sql: Comprehensive Verification Queries for All Temporal Ops
-- =============================================================================

SET search_path TO clinical_vt, public;
\pset pager off
\pset border 2

\echo '============================================================================='
\echo 'TEST 1: ALLEN 13 INTERVAL RELATIONSHIPS - SYNTHETIC MATRIX VERIFICATION'
\echo '============================================================================='
WITH cases (case_name, a, b) AS (
    VALUES
        ('1. before',        tsrange('2136-11-01 08:00', '2136-11-01 10:00', '[)'), tsrange('2136-11-01 12:00', '2136-11-01 14:00', '[)')),
        ('2. after',         tsrange('2136-11-01 12:00', '2136-11-01 14:00', '[)'), tsrange('2136-11-01 08:00', '2136-11-01 10:00', '[)')),
        ('3. meets',         tsrange('2136-11-01 08:00', '2136-11-01 10:00', '[)'), tsrange('2136-11-01 10:00', '2136-11-01 14:00', '[)')),
        ('4. met_by',        tsrange('2136-11-01 10:00', '2136-11-01 14:00', '[)'), tsrange('2136-11-01 08:00', '2136-11-01 10:00', '[)')),
        ('5. overlaps',      tsrange('2136-11-01 08:00', '2136-11-01 12:00', '[)'), tsrange('2136-11-01 10:00', '2136-11-01 14:00', '[)')),
        ('6. overlapped_by', tsrange('2136-11-01 10:00', '2136-11-01 14:00', '[)'), tsrange('2136-11-01 08:00', '2136-11-01 12:00', '[)')),
        ('7. starts',        tsrange('2136-11-01 08:00', '2136-11-01 10:00', '[)'), tsrange('2136-11-01 08:00', '2136-11-01 14:00', '[)')),
        ('8. started_by',    tsrange('2136-11-01 08:00', '2136-11-01 14:00', '[)'), tsrange('2136-11-01 08:00', '2136-11-01 10:00', '[)')),
        ('9. during',        tsrange('2136-11-01 09:00', '2136-11-01 12:00', '[)'), tsrange('2136-11-01 08:00', '2136-11-01 14:00', '[)')),
        ('10. contains',     tsrange('2136-11-01 08:00', '2136-11-01 14:00', '[)'), tsrange('2136-11-01 09:00', '2136-11-01 12:00', '[)')),
        ('11. finishes',     tsrange('2136-11-01 10:00', '2136-11-01 14:00', '[)'), tsrange('2136-11-01 08:00', '2136-11-01 14:00', '[)')),
        ('12. finished_by',  tsrange('2136-11-01 08:00', '2136-11-01 14:00', '[)'), tsrange('2136-11-01 10:00', '2136-11-01 14:00', '[)')),
        ('13. equals',       tsrange('2136-11-01 08:00', '2136-11-01 14:00', '[)'), tsrange('2136-11-01 08:00', '2136-11-01 14:00', '[)'))
)
SELECT
    case_name,
    allen_relation(a, b) AS detected_relation,
    (
        allen_before(a,b)::int + allen_after(a,b)::int +
        allen_meets(a,b)::int + allen_met_by(a,b)::int +
        allen_overlaps(a,b)::int + allen_overlapped_by(a,b)::int +
        allen_starts(a,b)::int + allen_started_by(a,b)::int +
        allen_during(a,b)::int + allen_contains(a,b)::int +
        allen_finishes(a,b)::int + allen_finished_by(a,b)::int +
        allen_equals(a,b)::int
    ) AS true_predicate_count
FROM cases;

\echo '============================================================================='
\echo 'TEST 2: ALLEN 13 INTERVAL RELATIONSHIPS ON REAL MIMIC-IV DATA'
\echo '  (a) Distribution across prescription pairs of patient 10003400'
\echo '============================================================================='
SELECT
    allen_relation(p1.valid_period, p2.valid_period) AS allen_rel,
    COUNT(*) AS pair_count
FROM prescriptions_vt p1
JOIN prescriptions_vt p2
  ON p1.subject_id = p2.subject_id
 AND p1.rx_id < p2.rx_id
WHERE p1.subject_id = 10003400
  AND p1.hadm_id = 26467376
  AND p2.hadm_id = 26467376
GROUP BY 1
ORDER BY pair_count DESC;

\echo '  (b) Consecutive care-unit transitions using allen_meets() for subject 10003400'
SELECT
    c1.hadm_id,
    c1.careunit AS from_unit,
    c1.vs AS from_vs,
    c1.ve AS transition_time,
    c2.careunit AS to_unit,
    c2.ve AS to_ve,
    allen_relation(c1.valid_period, c2.valid_period) AS relation
FROM careunit_stays_vt c1
JOIN careunit_stays_vt c2
  ON c1.subject_id = c2.subject_id
 AND allen_meets(c1.valid_period, c2.valid_period)
WHERE c1.subject_id = 10003400
ORDER BY c1.vs
LIMIT 10;

\echo '  (c) ICU stays vs Care-Unit stays Allen relationships across all patients'
SELECT
    allen_relation(c.valid_period, i.valid_period) AS allen_rel,
    COUNT(*) AS pair_count
FROM careunit_stays_vt c
JOIN icu_stays_vt i
  ON c.subject_id = i.subject_id
 AND c.hadm_id = i.hadm_id
GROUP BY 1
ORDER BY pair_count DESC;

\echo '============================================================================='
\echo 'TEST 3: COALESCE (range_agg vs SQL Window Function) - Patient 10003400'
\echo '============================================================================='
\echo '  (a) Raw careunit_stays_vt (first 12 rows of subject 10003400):'
SELECT transfer_id, hadm_id, eventtype, careunit, vs, ve
FROM careunit_stays_vt
WHERE subject_id = 10003400
ORDER BY vs
LIMIT 12;

\echo '  (b) Coalesced via vt_coalesce_careunit_stays(10003400) (merged_tuple_count > 1 highlighted):'
SELECT subject_id, careunit, vs, ve, merged_tuple_count
FROM vt_coalesce_careunit_stays(10003400)
ORDER BY vs
LIMIT 12;

\echo '  (c) Equivalence check between multirange COALESCE and SQL window COALESCE (expected 0 diffs):'
SELECT COUNT(*) AS diff_rows
FROM (
    (SELECT subject_id, careunit, vs, ve FROM vt_coalesce_careunit_stays(NULL)
     EXCEPT
     SELECT subject_id, careunit, vs, ve FROM vt_coalesce_careunit_stays_sql(NULL))
    UNION ALL
    (SELECT subject_id, careunit, vs, ve FROM vt_coalesce_careunit_stays_sql(NULL)
     EXCEPT
     SELECT subject_id, careunit, vs, ve FROM vt_coalesce_careunit_stays(NULL))
) diffs;

\echo '  (d) Coalesce prescriptions for subject 10003400 (Furosemide):'
SELECT subject_id, drug, vs, ve, merged_tuple_count
FROM vt_coalesce_prescriptions(10003400, 'Furosemide')
ORDER BY vs
LIMIT 10;

\echo '============================================================================='
\echo 'TEST 4: TEMPORAL PROJECTION (pi^V_D) & TEMPORAL SELECTION (sigma^V_P)'
\echo '============================================================================='
\echo '  (a) Temporal Projection onto (subject_id, careunit) for subject 10003400:'
SELECT subject_id, careunit, vs, ve
FROM vt_project_careunit(10003400)
ORDER BY vs
LIMIT 10;

\echo '  (b) Temporal Selection: Cardiac care units for subject 10003400:'
SELECT transfer_id, hadm_id, eventtype, careunit, vs, ve
FROM vt_select_careunit('%Cardiac%', 10003400);

\echo '  (c) Temporal Selection: IV Furosemide prescriptions for subject 10003400 (first 8):'
SELECT rx_id, hadm_id, drug, dose_val_rx, dose_unit_rx, route, vs, ve
FROM vt_select_prescriptions('Furosemide', 'IV', 10003400)
LIMIT 8;

\echo '============================================================================='
\echo 'TEST 5: TEMPORAL UNION (U^V) & TEMPORAL SET DIFFERENCE (-^V)'
\echo '============================================================================='
\echo '  (a) Temporal Union: ICU careunit_stays U^V icu_stays for subject 10003400:'
SELECT subject_id, careunit, vs, ve
FROM vt_union_icu_careunits(10003400);

\echo '  (b) Temporal Set Difference: admissions_vt -^V icu_stays_vt for subject 10003400:'
\echo '      (Notice admission 23559586 splits around two separate ICU stays!)'
SELECT subject_id, hadm_id, admission_type, vs, ve
FROM vt_diff_admission_minus_icu(10003400)
ORDER BY vs;

\echo '  (c) Temporal Set Difference: careunit_stays_vt -^V icu_stays_vt for subject 10003400 (ICU units):'
SELECT subject_id, careunit, vs, ve
FROM vt_diff_careunit_minus_icu(10003400)
WHERE careunit ILIKE '%ICU%' OR careunit ILIKE '%CCU%'
ORDER BY vs;

\echo '============================================================================='
\echo 'TEST 6: TEMPORAL JOIN (|><|^V) & TEMPORAL TIMESLICE (tau^V_t)'
\echo '============================================================================='
\echo '  (a) Temporal Join: careunit_stays_vt |><|^V prescriptions_vt (Furosemide, subject 10003400):'
SELECT subject_id, hadm_id, careunit, drug, dose_val_rx, dose_unit_rx, vs, ve, allen_rel
FROM vt_join_careunit_prescriptions(10003400, 'Furosemide', '%')
ORDER BY vs
LIMIT 12;

\echo '  (b) Temporal Join: admissions_vt |><|^V icu_stays_vt for subject 10003400:'
SELECT subject_id, hadm_id, stay_id, admission_type, first_careunit, vs, ve, allen_rel
FROM vt_join_admissions_icu(10003400);

\echo '  (c) Temporal Timeslice at 2136-12-10 12:00:00 for subject 10003400:'
SELECT * FROM vt_timeslice_patient_state('2136-12-10 12:00:00'::TIMESTAMP, 10003400);

\echo '  (d) Active prescriptions at 2136-12-10 12:00:00 for subject 10003400 (first 10):'
SELECT subject_id, hadm_id, drug, dose_val_rx, dose_unit_rx, route, vs, ve
FROM vt_timeslice_prescriptions('2136-12-10 12:00:00'::TIMESTAMP, 10003400)
LIMIT 10;

\echo '============================================================================='
\echo 'TEST 7: VALID-TIME DML (INSERT, SEQUENCED UPDATE, SEQUENCED DELETE)'
\echo '  Executed in a transaction and rolled back to keep source dataset clean.'
\echo '============================================================================='
BEGIN;

\echo '  (a) Before DML - careunit stays of subject 10003400 in admission 26090619:'
SELECT transfer_id, subject_id, hadm_id, eventtype, careunit, vs, ve
FROM careunit_stays_vt
WHERE subject_id = 10003400 AND hadm_id = 26090619
ORDER BY vs;

\echo '  (b) Valid-Time INSERT with p_coalesce_adjacent := TRUE (extending Med/Surg/Trauma):'
SELECT * FROM vt_insert_careunit_stay(
    10003400, 26090619, 'transfer', 'Med/Surg/Trauma',
    '2134-06-07 15:05:14'::TIMESTAMP, '2134-06-08 10:00:00'::TIMESTAMP, TRUE
);

\echo '  (c) Sequenced Valid-Time UPDATE: split Med/Surg/Trauma during [2134-06-06 12:00, 2134-06-07 08:00) -> Observation Unit:'
SELECT * FROM vt_update_careunit_stay(
    10003400, 'Observation Unit', 'transfer',
    '2134-06-06 12:00:00'::TIMESTAMP, '2134-06-07 08:00:00'::TIMESTAMP
);

\echo '  (d) Sequenced Valid-Time DELETE: remove [2134-06-07 18:00, 2134-06-08 02:00) -> splits remaining interval:'
SELECT * FROM vt_delete_careunit_stay(
    10003400,
    '2134-06-07 18:00:00'::TIMESTAMP, '2134-06-08 02:00:00'::TIMESTAMP
);

\echo '  (e) Final state of careunit_stays_vt for admission 26090619 after Insert + Update + Delete:'
SELECT transfer_id, subject_id, hadm_id, eventtype, careunit, vs, ve
FROM careunit_stays_vt
WHERE subject_id = 10003400 AND hadm_id = 26090619
ORDER BY vs;

\echo '  (f) Valid-Time Prescription DML (Insert, Sequenced Dose Update, Sequenced Delete):'
SELECT * FROM vt_insert_prescription(
    10003400, 26090619, 99990001, 'Test-Heparin', 'MAIN', '5000', 'UNIT', 'SC',
    '2134-06-06 08:00:00'::TIMESTAMP, '2134-06-07 08:00:00'::TIMESTAMP
);
SELECT * FROM vt_update_prescription_dose(
    10003400, 'Test-Heparin', '7500', 'UNIT',
    '2134-06-06 14:00:00'::TIMESTAMP, '2134-06-06 20:00:00'::TIMESTAMP
);
SELECT * FROM vt_delete_prescription(
    10003400, 'Test-Heparin',
    '2134-06-06 16:00:00'::TIMESTAMP, '2134-06-07 00:00:00'::TIMESTAMP
);
SELECT rx_id, drug, dose_val_rx, dose_unit_rx, vs, ve
FROM prescriptions_vt
WHERE subject_id = 10003400 AND drug = 'Test-Heparin'
ORDER BY vs;

ROLLBACK;
