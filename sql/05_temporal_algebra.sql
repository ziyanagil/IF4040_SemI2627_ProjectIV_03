-- =============================================================================
-- IF4040 Pemodelan Data Lanjut - Project IV: Temporal Database (Valid Time)
-- 05_temporal_algebra.sql: Coalesce & Temporal Relational Algebra Operators
--   1. Coalesce (range_agg multirange + classic SQL window function implementation)
--   2. Temporal Projection
--   3. Temporal Selection
--   4. Temporal Union
--   5. Temporal Set Difference
--   6. Temporal Join
--   7. Temporal Timeslice (point instant & interval slice)
-- =============================================================================

SET search_path TO clinical_vt, public;

-- =============================================================================
-- 1. COALESCE (Fungsi Khusus)
--    Merges value-equivalent tuples whose valid-time intervals overlap or meet.
-- =============================================================================

-- 1a. Generic interval array coalescer (TSRANGE[] -> SETOF TSRANGE)
CREATE OR REPLACE FUNCTION vt_coalesce_ranges(p_ranges TSRANGE[])
RETURNS SETOF TSRANGE
LANGUAGE sql
IMMUTABLE
AS $$
    SELECT unnest(range_agg(r))
    FROM unnest(p_ranges) AS r
    WHERE r IS NOT NULL AND NOT isempty(r);
$$;

-- 1b. Coalesce careunit_stays_vt by (subject_id, careunit) using PostgreSQL multirange
CREATE OR REPLACE FUNCTION vt_coalesce_careunit_stays(p_subject_id INTEGER DEFAULT NULL)
RETURNS TABLE (
    subject_id         INTEGER,
    careunit           VARCHAR(100),
    vs                 TIMESTAMP,
    ve                 TIMESTAMP,
    valid_period       TSRANGE,
    merged_tuple_count BIGINT
)
LANGUAGE sql
STABLE
AS $$
    WITH grouped AS (
        SELECT
            c.subject_id,
            c.careunit,
            range_agg(c.valid_period) AS mr
        FROM careunit_stays_vt c
        WHERE p_subject_id IS NULL OR c.subject_id = p_subject_id
        GROUP BY c.subject_id, c.careunit
    ),
    unpacked AS (
        SELECT
            g.subject_id,
            g.careunit,
            unnest(g.mr) AS coalesced_period
        FROM grouped g
    )
    SELECT
        u.subject_id,
        u.careunit,
        lower(u.coalesced_period) AS vs,
        upper(u.coalesced_period) AS ve,
        u.coalesced_period AS valid_period,
        (
            SELECT COUNT(*)
            FROM careunit_stays_vt c2
            WHERE c2.subject_id = u.subject_id
              AND c2.careunit = u.careunit
              AND c2.valid_period <@ u.coalesced_period
        ) AS merged_tuple_count
    FROM unpacked u
    ORDER BY u.subject_id, lower(u.coalesced_period);
$$;

-- 1c. Classic SQL Window-Function Coalesce (gap-and-island algorithm from lecture)
CREATE OR REPLACE FUNCTION vt_coalesce_careunit_stays_sql(p_subject_id INTEGER DEFAULT NULL)
RETURNS TABLE (
    subject_id         INTEGER,
    careunit           VARCHAR(100),
    vs                 TIMESTAMP,
    ve                 TIMESTAMP,
    valid_period       TSRANGE,
    merged_tuple_count BIGINT
)
LANGUAGE sql
STABLE
AS $$
    WITH ordered AS (
        SELECT
            c.subject_id,
            c.careunit,
            c.vs,
            c.ve,
            MAX(c.ve) OVER (
                PARTITION BY c.subject_id, c.careunit
                ORDER BY c.vs, c.ve
                ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING
            ) AS prev_max_ve
        FROM careunit_stays_vt c
        WHERE p_subject_id IS NULL OR c.subject_id = p_subject_id
    ),
    flagged AS (
        SELECT
            subject_id,
            careunit,
            vs,
            ve,
            CASE
                WHEN prev_max_ve IS NULL OR vs > prev_max_ve THEN 1
                ELSE 0
            END AS is_new_island
        FROM ordered
    ),
    islands AS (
        SELECT
            subject_id,
            careunit,
            vs,
            ve,
            SUM(is_new_island) OVER (
                PARTITION BY subject_id, careunit
                ORDER BY vs, ve
            ) AS island_id
        FROM flagged
    )
    SELECT
        subject_id,
        careunit,
        MIN(vs) AS vs,
        MAX(ve) AS ve,
        tsrange(MIN(vs), MAX(ve), '[)') AS valid_period,
        COUNT(*) AS merged_tuple_count
    FROM islands
    GROUP BY subject_id, careunit, island_id
    ORDER BY subject_id, MIN(vs);
$$;

-- 1d. Coalesce prescriptions_vt by (subject_id, drug)
CREATE OR REPLACE FUNCTION vt_coalesce_prescriptions(
    p_subject_id   INTEGER DEFAULT NULL,
    p_drug_pattern TEXT DEFAULT '%'
)
RETURNS TABLE (
    subject_id         INTEGER,
    drug               VARCHAR(150),
    vs                 TIMESTAMP,
    ve                 TIMESTAMP,
    valid_period       TSRANGE,
    merged_tuple_count BIGINT
)
LANGUAGE sql
STABLE
AS $$
    WITH grouped AS (
        SELECT
            p.subject_id,
            p.drug,
            range_agg(p.valid_period) AS mr
        FROM prescriptions_vt p
        WHERE (p_subject_id IS NULL OR p.subject_id = p_subject_id)
          AND p.drug ILIKE p_drug_pattern
        GROUP BY p.subject_id, p.drug
    ),
    unpacked AS (
        SELECT
            g.subject_id,
            g.drug,
            unnest(g.mr) AS coalesced_period
        FROM grouped g
    )
    SELECT
        u.subject_id,
        u.drug,
        lower(u.coalesced_period) AS vs,
        upper(u.coalesced_period) AS ve,
        u.coalesced_period AS valid_period,
        (
            SELECT COUNT(*)
            FROM prescriptions_vt p2
            WHERE p2.subject_id = u.subject_id
              AND p2.drug = u.drug
              AND p2.valid_period <@ u.coalesced_period
        ) AS merged_tuple_count
    FROM unpacked u
    ORDER BY u.subject_id, u.drug, lower(u.coalesced_period);
$$;

-- =============================================================================
-- 2. TEMPORAL PROJECTION (pi^V_D(r))
--    Projects non-timestamp attributes to subset D and coalesces timestamps
--    of value-equivalent tuples so no redundant/unmerged intervals remain.
-- =============================================================================

-- Project careunit_stays_vt onto (subject_id, careunit)
CREATE OR REPLACE FUNCTION vt_project_careunit(p_subject_id INTEGER DEFAULT NULL)
RETURNS TABLE (
    subject_id   INTEGER,
    careunit     VARCHAR(100),
    vs           TIMESTAMP,
    ve           TIMESTAMP,
    valid_period TSRANGE
)
LANGUAGE sql
STABLE
AS $$
    SELECT subject_id, careunit, vs, ve, valid_period
    FROM vt_coalesce_careunit_stays(p_subject_id);
$$;

-- Project prescriptions_vt onto (subject_id, drug)
CREATE OR REPLACE FUNCTION vt_project_prescription_drugs(
    p_subject_id   INTEGER DEFAULT NULL,
    p_drug_pattern TEXT DEFAULT '%'
)
RETURNS TABLE (
    subject_id   INTEGER,
    drug         VARCHAR(150),
    vs           TIMESTAMP,
    ve           TIMESTAMP,
    valid_period TSRANGE
)
LANGUAGE sql
STABLE
AS $$
    SELECT subject_id, drug, vs, ve, valid_period
    FROM vt_coalesce_prescriptions(p_subject_id, p_drug_pattern);
$$;

-- =============================================================================
-- 3. TEMPORAL SELECTION (sigma^V_P(r))
--    Selects tuples satisfying non-timestamp predicate P (and optional time window).
-- =============================================================================

CREATE OR REPLACE FUNCTION vt_select_careunit(
    p_careunit_pattern TEXT DEFAULT '%',
    p_subject_id       INTEGER DEFAULT NULL,
    p_window           TSRANGE DEFAULT NULL
)
RETURNS TABLE (
    transfer_id  INTEGER,
    subject_id   INTEGER,
    hadm_id      INTEGER,
    eventtype    VARCHAR(20),
    careunit     VARCHAR(100),
    vs           TIMESTAMP,
    ve           TIMESTAMP,
    valid_period TSRANGE
)
LANGUAGE sql
STABLE
AS $$
    SELECT
        c.transfer_id, c.subject_id, c.hadm_id, c.eventtype, c.careunit,
        c.vs, c.ve, c.valid_period
    FROM careunit_stays_vt c
    WHERE c.careunit ILIKE p_careunit_pattern
      AND (p_subject_id IS NULL OR c.subject_id = p_subject_id)
      AND (p_window IS NULL OR c.valid_period && p_window)
    ORDER BY c.subject_id, c.vs;
$$;

CREATE OR REPLACE FUNCTION vt_select_prescriptions(
    p_drug_pattern TEXT DEFAULT '%',
    p_route        TEXT DEFAULT NULL,
    p_subject_id   INTEGER DEFAULT NULL
)
RETURNS TABLE (
    rx_id        BIGINT,
    subject_id   INTEGER,
    hadm_id      INTEGER,
    drug         VARCHAR(150),
    dose_val_rx  VARCHAR(60),
    dose_unit_rx VARCHAR(40),
    route        VARCHAR(40),
    vs           TIMESTAMP,
    ve           TIMESTAMP,
    valid_period TSRANGE
)
LANGUAGE sql
STABLE
AS $$
    SELECT
        p.rx_id, p.subject_id, p.hadm_id, p.drug,
        p.dose_val_rx, p.dose_unit_rx, p.route,
        p.vs, p.ve, p.valid_period
    FROM prescriptions_vt p
    WHERE p.drug ILIKE p_drug_pattern
      AND (p_route IS NULL OR p.route = p_route)
      AND (p_subject_id IS NULL OR p.subject_id = p_subject_id)
    ORDER BY p.subject_id, p.vs, p.drug;
$$;

-- =============================================================================
-- 4. TEMPORAL UNION (r1 U^V r2)
--    Union of two union-compatible valid-time relations (subject_id, careunit),
--    coalescing timestamps of value-equivalent tuples across r1 and r2.
--    Case study: ICU stays recorded in careunit_stays_vt U^V icu_stays_vt.
-- =============================================================================
CREATE OR REPLACE FUNCTION vt_union_icu_careunits(p_subject_id INTEGER DEFAULT NULL)
RETURNS TABLE (
    subject_id   INTEGER,
    careunit     VARCHAR(100),
    vs           TIMESTAMP,
    ve           TIMESTAMP,
    valid_period TSRANGE
)
LANGUAGE sql
STABLE
AS $$
    WITH r1 AS (
        SELECT c.subject_id, c.careunit, c.valid_period
        FROM careunit_stays_vt c
        WHERE (c.careunit ILIKE '%ICU%' OR c.careunit ILIKE '%Intensive%' OR c.careunit ILIKE '%Stepdown%' OR c.careunit ILIKE '%CCU%')
          AND (p_subject_id IS NULL OR c.subject_id = p_subject_id)
    ),
    r2 AS (
        SELECT i.subject_id, i.first_careunit AS careunit, i.valid_period
        FROM icu_stays_vt i
        WHERE p_subject_id IS NULL OR i.subject_id = p_subject_id
    ),
    combined AS (
        SELECT subject_id, careunit, valid_period FROM r1
        UNION ALL
        SELECT subject_id, careunit, valid_period FROM r2
    ),
    coalesced AS (
        SELECT subject_id, careunit, unnest(range_agg(valid_period)) AS valid_period
        FROM combined
        GROUP BY subject_id, careunit
    )
    SELECT
        subject_id,
        careunit,
        lower(valid_period) AS vs,
        upper(valid_period) AS ve,
        valid_period
    FROM coalesced
    ORDER BY subject_id, lower(valid_period), careunit;
$$;

-- =============================================================================
-- 5. TEMPORAL SET DIFFERENCE (r1 -^V r2)
--    Computes valid-time intervals in r1 that are NOT covered by r2.
-- =============================================================================

-- 5a. Non-ICU periods during hospital admissions: admissions_vt -^V icu_stays_vt
--     Demonstrates interval splitting when ICU stay falls inside an admission!
CREATE OR REPLACE FUNCTION vt_diff_admission_minus_icu(p_subject_id INTEGER DEFAULT NULL)
RETURNS TABLE (
    subject_id     INTEGER,
    hadm_id        INTEGER,
    admission_type VARCHAR(40),
    vs             TIMESTAMP,
    ve             TIMESTAMP,
    valid_period   TSRANGE
)
LANGUAGE sql
STABLE
AS $$
    WITH icu_per_adm AS (
        SELECT
            i.subject_id,
            i.hadm_id,
            range_agg(i.valid_period) AS icu_mr
        FROM icu_stays_vt i
        WHERE p_subject_id IS NULL OR i.subject_id = p_subject_id
        GROUP BY i.subject_id, i.hadm_id
    ),
    diff_mr AS (
        SELECT
            a.subject_id,
            a.hadm_id,
            a.admission_type,
            a.valid_period::TSMULTIRANGE - COALESCE(ic.icu_mr, '{}'::TSMULTIRANGE) AS non_icu_mr
        FROM admissions_vt a
        LEFT JOIN icu_per_adm ic
          ON ic.subject_id = a.subject_id AND ic.hadm_id = a.hadm_id
        WHERE p_subject_id IS NULL OR a.subject_id = p_subject_id
    ),
    unpacked AS (
        SELECT
            subject_id,
            hadm_id,
            admission_type,
            unnest(non_icu_mr) AS valid_period
        FROM diff_mr
        WHERE NOT isempty(non_icu_mr)
    )
    SELECT
        subject_id,
        hadm_id,
        admission_type,
        lower(valid_period) AS vs,
        upper(valid_period) AS ve,
        valid_period
    FROM unpacked
    ORDER BY subject_id, hadm_id, lower(valid_period);
$$;

-- 5b. Schema-compatible set difference:
--     careunit_stays_vt(subject_id, careunit) -^V icu_stays_vt(subject_id, first_careunit)
CREATE OR REPLACE FUNCTION vt_diff_careunit_minus_icu(p_subject_id INTEGER DEFAULT NULL)
RETURNS TABLE (
    subject_id   INTEGER,
    careunit     VARCHAR(100),
    vs           TIMESTAMP,
    ve           TIMESTAMP,
    valid_period TSRANGE
)
LANGUAGE sql
STABLE
AS $$
    WITH r1 AS (
        SELECT c.subject_id, c.careunit, range_agg(c.valid_period) AS mr1
        FROM careunit_stays_vt c
        WHERE p_subject_id IS NULL OR c.subject_id = p_subject_id
        GROUP BY c.subject_id, c.careunit
    ),
    r2 AS (
        SELECT i.subject_id, i.first_careunit AS careunit, range_agg(i.valid_period) AS mr2
        FROM icu_stays_vt i
        WHERE p_subject_id IS NULL OR i.subject_id = p_subject_id
        GROUP BY i.subject_id, i.first_careunit
    ),
    diff_mr AS (
        SELECT
            r1.subject_id,
            r1.careunit,
            r1.mr1 - COALESCE(r2.mr2, '{}'::TSMULTIRANGE) AS res_mr
        FROM r1
        LEFT JOIN r2 ON r2.subject_id = r1.subject_id AND r2.careunit = r1.careunit
    ),
    unpacked AS (
        SELECT subject_id, careunit, unnest(res_mr) AS valid_period
        FROM diff_mr
        WHERE NOT isempty(res_mr)
    )
    SELECT
        subject_id, careunit,
        lower(valid_period) AS vs,
        upper(valid_period) AS ve,
        valid_period
    FROM unpacked
    ORDER BY subject_id, lower(valid_period), careunit;
$$;

-- =============================================================================
-- 6. TEMPORAL JOIN (r |><|^V s)
--    Joins tuples matching on join keys with overlapping valid-time periods;
--    result timestamp is the intersection: x[V] * y[V].
-- =============================================================================

-- 6a. Join careunit_stays_vt |><|^V prescriptions_vt on subject_id
--     Answers: "Which medications were active in which care unit, and for what exact overlapping interval?"
CREATE OR REPLACE FUNCTION vt_join_careunit_prescriptions(
    p_subject_id       INTEGER DEFAULT NULL,
    p_drug_pattern     TEXT DEFAULT '%',
    p_careunit_pattern TEXT DEFAULT '%'
)
RETURNS TABLE (
    subject_id   INTEGER,
    hadm_id      INTEGER,
    careunit     VARCHAR(100),
    drug         VARCHAR(150),
    dose_val_rx  VARCHAR(60),
    dose_unit_rx VARCHAR(40),
    route        VARCHAR(40),
    vs           TIMESTAMP,
    ve           TIMESTAMP,
    valid_period TSRANGE,
    allen_rel    TEXT
)
LANGUAGE sql
STABLE
AS $$
    SELECT
        c.subject_id,
        COALESCE(c.hadm_id, p.hadm_id) AS hadm_id,
        c.careunit,
        p.drug,
        p.dose_val_rx,
        p.dose_unit_rx,
        p.route,
        lower(c.valid_period * p.valid_period) AS vs,
        upper(c.valid_period * p.valid_period) AS ve,
        (c.valid_period * p.valid_period) AS valid_period,
        allen_relation(c.valid_period, p.valid_period) AS allen_rel
    FROM careunit_stays_vt c
    JOIN prescriptions_vt p
      ON c.subject_id = p.subject_id
     AND c.valid_period && p.valid_period
    WHERE (p_subject_id IS NULL OR c.subject_id = p_subject_id)
      AND p.drug ILIKE p_drug_pattern
      AND c.careunit ILIKE p_careunit_pattern
    ORDER BY c.subject_id, lower(c.valid_period * p.valid_period), p.drug;
$$;

-- 6b. Join admissions_vt |><|^V icu_stays_vt on (subject_id, hadm_id)
CREATE OR REPLACE FUNCTION vt_join_admissions_icu(p_subject_id INTEGER DEFAULT NULL)
RETURNS TABLE (
    subject_id     INTEGER,
    hadm_id        INTEGER,
    stay_id        INTEGER,
    admission_type VARCHAR(40),
    first_careunit VARCHAR(100),
    vs             TIMESTAMP,
    ve             TIMESTAMP,
    valid_period   TSRANGE,
    allen_rel      TEXT
)
LANGUAGE sql
STABLE
AS $$
    SELECT
        a.subject_id,
        a.hadm_id,
        i.stay_id,
        a.admission_type,
        i.first_careunit,
        lower(a.valid_period * i.valid_period) AS vs,
        upper(a.valid_period * i.valid_period) AS ve,
        (a.valid_period * i.valid_period) AS valid_period,
        allen_relation(i.valid_period, a.valid_period) AS allen_rel
    FROM admissions_vt a
    JOIN icu_stays_vt i
      ON a.subject_id = i.subject_id
     AND a.hadm_id = i.hadm_id
     AND a.valid_period && i.valid_period
    WHERE p_subject_id IS NULL OR a.subject_id = p_subject_id
    ORDER BY a.subject_id, lower(a.valid_period * i.valid_period);
$$;

-- =============================================================================
-- 7. TEMPORAL TIMESLICE (tau^V_t(r))
--    Returns the snapshot state valid at instant p_at (valid_period @> p_at).
-- =============================================================================

CREATE OR REPLACE FUNCTION vt_timeslice_careunit(
    p_at         TIMESTAMP,
    p_subject_id INTEGER DEFAULT NULL
)
RETURNS TABLE (
    subject_id  INTEGER,
    hadm_id     INTEGER,
    transfer_id INTEGER,
    careunit    VARCHAR(100),
    eventtype   VARCHAR(20),
    vs          TIMESTAMP,
    ve          TIMESTAMP
)
LANGUAGE sql
STABLE
AS $$
    SELECT c.subject_id, c.hadm_id, c.transfer_id, c.careunit, c.eventtype, c.vs, c.ve
    FROM careunit_stays_vt c
    WHERE c.valid_period @> p_at
      AND (p_subject_id IS NULL OR c.subject_id = p_subject_id)
    ORDER BY c.subject_id;
$$;

CREATE OR REPLACE FUNCTION vt_timeslice_prescriptions(
    p_at         TIMESTAMP,
    p_subject_id INTEGER DEFAULT NULL
)
RETURNS TABLE (
    subject_id   INTEGER,
    hadm_id      INTEGER,
    drug         VARCHAR(150),
    dose_val_rx  VARCHAR(60),
    dose_unit_rx VARCHAR(40),
    route        VARCHAR(40),
    vs           TIMESTAMP,
    ve           TIMESTAMP
)
LANGUAGE sql
STABLE
AS $$
    SELECT p.subject_id, p.hadm_id, p.drug, p.dose_val_rx, p.dose_unit_rx, p.route, p.vs, p.ve
    FROM prescriptions_vt p
    WHERE p.valid_period @> p_at
      AND (p_subject_id IS NULL OR p.subject_id = p_subject_id)
    ORDER BY p.subject_id, p.drug;
$$;

CREATE OR REPLACE FUNCTION vt_timeslice_patient_state(
    p_at         TIMESTAMP,
    p_subject_id INTEGER
)
RETURNS TABLE (
    snapshot_time  TIMESTAMP,
    subject_id     INTEGER,
    gender         CHAR(1),
    anchor_age     INTEGER,
    hadm_id        INTEGER,
    admission_type VARCHAR(40),
    careunit       VARCHAR(100),
    in_icu         BOOLEAN,
    active_drugs   TEXT
)
LANGUAGE sql
STABLE
AS $$
    SELECT
        p_at AS snapshot_time,
        pt.subject_id,
        pt.gender,
        pt.anchor_age,
        a.hadm_id,
        a.admission_type,
        c.careunit,
        (i.stay_id IS NOT NULL) AS in_icu,
        COALESCE(
            (
                SELECT STRING_AGG(
                    DISTINCT p.drug || COALESCE(' (' || p.dose_val_rx || ' ' || COALESCE(p.dose_unit_rx, '') || ')', ''),
                    ', '
                    ORDER BY p.drug || COALESCE(' (' || p.dose_val_rx || ' ' || COALESCE(p.dose_unit_rx, '') || ')', '')
                )
                FROM prescriptions_vt p
                WHERE p.subject_id = pt.subject_id
                  AND p.valid_period @> p_at
            ),
            '(none)'
        ) AS active_drugs
    FROM patients pt
    LEFT JOIN admissions_vt a
      ON a.subject_id = pt.subject_id AND a.valid_period @> p_at
    LEFT JOIN careunit_stays_vt c
      ON c.subject_id = pt.subject_id AND c.valid_period @> p_at
    LEFT JOIN icu_stays_vt i
      ON i.subject_id = pt.subject_id AND i.valid_period @> p_at
    WHERE pt.subject_id = p_subject_id;
$$;
