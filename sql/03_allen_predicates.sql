-- =============================================================================
-- IF4040 Pemodelan Data Lanjut - Project IV: Temporal Database (Valid Time)
-- 03_allen_predicates.sql: Allen's 13 Interval Relationship Predicates
-- Semantics: Half-open non-empty valid-time intervals [vs, ve) where vs < ve.
-- =============================================================================

SET search_path TO clinical_vt, public;

-- Helper validation: ensures both TSRANGE arguments are non-null, non-empty, and bounded.
CREATE OR REPLACE FUNCTION _allen_valid_pair(a TSRANGE, b TSRANGE)
RETURNS BOOLEAN
LANGUAGE sql
IMMUTABLE
AS $$
    SELECT a IS NOT NULL
       AND b IS NOT NULL
       AND NOT isempty(a)
       AND NOT isempty(b)
       AND NOT lower_inf(a)
       AND NOT upper_inf(a)
       AND NOT lower_inf(b)
       AND NOT upper_inf(b);
$$;

-- 1. before (X < Y): upper(a) < lower(b)
CREATE OR REPLACE FUNCTION allen_before(a TSRANGE, b TSRANGE)
RETURNS BOOLEAN LANGUAGE sql IMMUTABLE AS $$
    SELECT _allen_valid_pair(a, b) AND upper(a) < lower(b);
$$;

-- 2. after (X > Y): lower(a) > upper(b)
CREATE OR REPLACE FUNCTION allen_after(a TSRANGE, b TSRANGE)
RETURNS BOOLEAN LANGUAGE sql IMMUTABLE AS $$
    SELECT _allen_valid_pair(a, b) AND lower(a) > upper(b);
$$;

-- 3. meets (X m Y): upper(a) = lower(b)
CREATE OR REPLACE FUNCTION allen_meets(a TSRANGE, b TSRANGE)
RETURNS BOOLEAN LANGUAGE sql IMMUTABLE AS $$
    SELECT _allen_valid_pair(a, b) AND upper(a) = lower(b);
$$;

-- 4. met_by (X mi Y): lower(a) = upper(b)
CREATE OR REPLACE FUNCTION allen_met_by(a TSRANGE, b TSRANGE)
RETURNS BOOLEAN LANGUAGE sql IMMUTABLE AS $$
    SELECT _allen_valid_pair(a, b) AND lower(a) = upper(b);
$$;

-- 5. overlaps (X o Y): lower(a) < lower(b) < upper(a) < upper(b)
CREATE OR REPLACE FUNCTION allen_overlaps(a TSRANGE, b TSRANGE)
RETURNS BOOLEAN LANGUAGE sql IMMUTABLE AS $$
    SELECT _allen_valid_pair(a, b)
       AND lower(a) < lower(b)
       AND lower(b) < upper(a)
       AND upper(a) < upper(b);
$$;

-- 6. overlapped_by (X oi Y): lower(b) < lower(a) < upper(b) < upper(a)
CREATE OR REPLACE FUNCTION allen_overlapped_by(a TSRANGE, b TSRANGE)
RETURNS BOOLEAN LANGUAGE sql IMMUTABLE AS $$
    SELECT _allen_valid_pair(a, b)
       AND lower(b) < lower(a)
       AND lower(a) < upper(b)
       AND upper(b) < upper(a);
$$;

-- 7. starts (X s Y): lower(a) = lower(b) AND upper(a) < upper(b)
CREATE OR REPLACE FUNCTION allen_starts(a TSRANGE, b TSRANGE)
RETURNS BOOLEAN LANGUAGE sql IMMUTABLE AS $$
    SELECT _allen_valid_pair(a, b)
       AND lower(a) = lower(b)
       AND upper(a) < upper(b);
$$;

-- 8. started_by (X si Y): lower(a) = lower(b) AND upper(a) > upper(b)
CREATE OR REPLACE FUNCTION allen_started_by(a TSRANGE, b TSRANGE)
RETURNS BOOLEAN LANGUAGE sql IMMUTABLE AS $$
    SELECT _allen_valid_pair(a, b)
       AND lower(a) = lower(b)
       AND upper(a) > upper(b);
$$;

-- 9. during (X d Y): lower(a) > lower(b) AND upper(a) < upper(b)
CREATE OR REPLACE FUNCTION allen_during(a TSRANGE, b TSRANGE)
RETURNS BOOLEAN LANGUAGE sql IMMUTABLE AS $$
    SELECT _allen_valid_pair(a, b)
       AND lower(a) > lower(b)
       AND upper(a) < upper(b);
$$;

-- 10. contains (X di Y): lower(a) < lower(b) AND upper(a) > upper(b)
CREATE OR REPLACE FUNCTION allen_contains(a TSRANGE, b TSRANGE)
RETURNS BOOLEAN LANGUAGE sql IMMUTABLE AS $$
    SELECT _allen_valid_pair(a, b)
       AND lower(a) < lower(b)
       AND upper(a) > upper(b);
$$;

-- 11. finishes (X f Y): lower(a) > lower(b) AND upper(a) = upper(b)
CREATE OR REPLACE FUNCTION allen_finishes(a TSRANGE, b TSRANGE)
RETURNS BOOLEAN LANGUAGE sql IMMUTABLE AS $$
    SELECT _allen_valid_pair(a, b)
       AND lower(a) > lower(b)
       AND upper(a) = upper(b);
$$;

-- 12. finished_by (X fi Y): lower(a) < lower(b) AND upper(a) = upper(b)
CREATE OR REPLACE FUNCTION allen_finished_by(a TSRANGE, b TSRANGE)
RETURNS BOOLEAN LANGUAGE sql IMMUTABLE AS $$
    SELECT _allen_valid_pair(a, b)
       AND lower(a) < lower(b)
       AND upper(a) = upper(b);
$$;

-- 13. equals (X = Y): lower(a) = lower(b) AND upper(a) = upper(b)
CREATE OR REPLACE FUNCTION allen_equals(a TSRANGE, b TSRANGE)
RETURNS BOOLEAN LANGUAGE sql IMMUTABLE AS $$
    SELECT _allen_valid_pair(a, b)
       AND lower(a) = lower(b)
       AND upper(a) = upper(b);
$$;

-- Classifier returning the exact Allen relationship name (mutually exclusive & exhaustive)
CREATE OR REPLACE FUNCTION allen_relation(a TSRANGE, b TSRANGE)
RETURNS TEXT
LANGUAGE sql
IMMUTABLE
AS $$
    SELECT CASE
        WHEN NOT _allen_valid_pair(a, b) THEN NULL
        WHEN upper(a) < lower(b) THEN 'before'
        WHEN lower(a) > upper(b) THEN 'after'
        WHEN upper(a) = lower(b) THEN 'meets'
        WHEN lower(a) = upper(b) THEN 'met_by'
        WHEN lower(a) = lower(b) AND upper(a) = upper(b) THEN 'equals'
        WHEN lower(a) = lower(b) AND upper(a) < upper(b) THEN 'starts'
        WHEN lower(a) = lower(b) AND upper(a) > upper(b) THEN 'started_by'
        WHEN upper(a) = upper(b) AND lower(a) > lower(b) THEN 'finishes'
        WHEN upper(a) = upper(b) AND lower(a) < lower(b) THEN 'finished_by'
        WHEN lower(a) > lower(b) AND upper(a) < upper(b) THEN 'during'
        WHEN lower(a) < lower(b) AND upper(a) > upper(b) THEN 'contains'
        WHEN lower(a) < lower(b) AND upper(a) > lower(b) AND upper(a) < upper(b) THEN 'overlaps'
        WHEN lower(a) > lower(b) AND lower(a) < upper(b) AND upper(a) > upper(b) THEN 'overlapped_by'
    END;
$$;

-- Convenience overload for custom composite type vt_period
CREATE OR REPLACE FUNCTION allen_relation(a vt_period, b vt_period)
RETURNS TEXT
LANGUAGE sql
IMMUTABLE
AS $$
    SELECT allen_relation(vt_to_tsrange(a), vt_to_tsrange(b));
$$;

-- Convenience overload for raw (vs, ve) timestamp pairs
CREATE OR REPLACE FUNCTION allen_relation(
    a_vs TIMESTAMP, a_ve TIMESTAMP,
    b_vs TIMESTAMP, b_ve TIMESTAMP
)
RETURNS TEXT
LANGUAGE sql
IMMUTABLE
AS $$
    SELECT allen_relation(tsrange(a_vs, a_ve, '[)'), tsrange(b_vs, b_ve, '[)'));
$$;
