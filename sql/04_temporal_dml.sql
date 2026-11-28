-- =============================================================================
-- IF4040 Pemodelan Data Lanjut - Project IV: Temporal Database (Valid Time)
-- 04_temporal_dml.sql: Valid-Time Insert, Sequenced Update, Sequenced Delete
-- =============================================================================

SET search_path TO clinical_vt, public;

CREATE SEQUENCE IF NOT EXISTS seq_careunit_transfer_id START WITH 40000001 INCREMENT BY 1;

-- -----------------------------------------------------------------------------
-- 1. Valid-Time INSERT for careunit_stays_vt
--    Supports optional coalescing of adjacent value-equivalent stays.
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION vt_insert_careunit_stay(
    p_subject_id        INTEGER,
    p_hadm_id           INTEGER,
    p_eventtype         VARCHAR(20),
    p_careunit          VARCHAR(100),
    p_vs                TIMESTAMP,
    p_ve                TIMESTAMP,
    p_coalesce_adjacent BOOLEAN DEFAULT FALSE
)
RETURNS TABLE (
    action      TEXT,
    transfer_id INTEGER,
    subject_id  INTEGER,
    hadm_id     INTEGER,
    careunit    VARCHAR(100),
    vs          TIMESTAMP,
    ve          TIMESTAMP
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_range     TSRANGE;
    v_exact_id  INTEGER;
    v_merged    TSRANGE;
    v_new_id    INTEGER;
    v_conflict  RECORD;
BEGIN
    IF p_vs IS NULL OR p_ve IS NULL OR p_vs >= p_ve THEN
        RAISE EXCEPTION 'Invalid valid-time interval: vs (%) must be strictly before ve (%)', p_vs, p_ve;
    END IF;

    v_range := tsrange(p_vs, p_ve, '[)');

    -- Case 1: Exact value-equivalent interval already exists (no-op)
    SELECT c.transfer_id INTO v_exact_id
    FROM careunit_stays_vt c
    WHERE c.subject_id = p_subject_id
      AND c.careunit = p_careunit
      AND c.valid_period = v_range
    LIMIT 1;

    IF v_exact_id IS NOT NULL THEN
        RETURN QUERY
        SELECT 'NOOP_ALREADY_EXISTS'::TEXT, c.transfer_id, c.subject_id, c.hadm_id, c.careunit, c.vs, c.ve
        FROM careunit_stays_vt c
        WHERE c.transfer_id = v_exact_id;
        RETURN;
    END IF;

    -- Case 2: Check for overlapping different careunit
    SELECT c.transfer_id, c.careunit, c.vs, c.ve INTO v_conflict
    FROM careunit_stays_vt c
    WHERE c.subject_id = p_subject_id
      AND c.valid_period && v_range
      AND (NOT p_coalesce_adjacent OR c.careunit <> p_careunit)
    LIMIT 1;

    IF v_conflict IS NOT NULL THEN
        RAISE EXCEPTION 'Temporal overlap conflict for subject_id=%: existing stay transfer_id=% (% [%, %)) overlaps [%, %)',
            p_subject_id, v_conflict.transfer_id, v_conflict.careunit, v_conflict.vs, v_conflict.ve, p_vs, p_ve;
    END IF;

    -- Case 3: Coalesce adjacent/overlapping value-equivalent stays if requested
    IF p_coalesce_adjacent THEN
        WITH matched AS (
            SELECT c.transfer_id, c.valid_period
            FROM careunit_stays_vt c
            WHERE c.subject_id = p_subject_id
              AND c.careunit = p_careunit
              AND (c.valid_period && v_range OR c.valid_period -|- v_range)
        ),
        merged_m AS (
            SELECT COALESCE(range_agg(valid_period), '{}'::TSMULTIRANGE) + v_range::TSMULTIRANGE AS mr
            FROM matched
        ),
        deleted AS (
            DELETE FROM careunit_stays_vt c
            USING matched m
            WHERE c.transfer_id = m.transfer_id
            RETURNING c.transfer_id
        )
        SELECT unnest(mr) INTO v_merged FROM merged_m;

        v_new_id := nextval('seq_careunit_transfer_id');
        INSERT INTO careunit_stays_vt (transfer_id, subject_id, hadm_id, eventtype, careunit, vs, ve)
        VALUES (v_new_id, p_subject_id, p_hadm_id, p_eventtype, p_careunit, lower(v_merged), upper(v_merged));

        RETURN QUERY
        SELECT 'INSERTED_COALESCED'::TEXT, c.transfer_id, c.subject_id, c.hadm_id, c.careunit, c.vs, c.ve
        FROM careunit_stays_vt c
        WHERE c.transfer_id = v_new_id;
        RETURN;
    END IF;

    -- Case 4: Standard non-overlapping valid-time insert
    v_new_id := nextval('seq_careunit_transfer_id');
    INSERT INTO careunit_stays_vt (transfer_id, subject_id, hadm_id, eventtype, careunit, vs, ve)
    VALUES (v_new_id, p_subject_id, p_hadm_id, p_eventtype, p_careunit, p_vs, p_ve);

    RETURN QUERY
    SELECT 'INSERTED'::TEXT, c.transfer_id, c.subject_id, c.hadm_id, c.careunit, c.vs, c.ve
    FROM careunit_stays_vt c
    WHERE c.transfer_id = v_new_id;
END;
$$;

-- -----------------------------------------------------------------------------
-- 2. Sequenced Valid-Time UPDATE for careunit_stays_vt
--    Updates careunit/eventtype only during [p_upd_vs, p_upd_ve); splits
--    any partially overlapping intervals to preserve historical accuracy.
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION vt_update_careunit_stay(
    p_subject_id    INTEGER,
    p_new_careunit  VARCHAR(100),
    p_new_eventtype VARCHAR(20),
    p_upd_vs        TIMESTAMP,
    p_upd_ve        TIMESTAMP
)
RETURNS TABLE (
    segment_role TEXT,
    transfer_id  INTEGER,
    subject_id   INTEGER,
    hadm_id      INTEGER,
    eventtype    VARCHAR(20),
    careunit     VARCHAR(100),
    vs           TIMESTAMP,
    ve           TIMESTAMP
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_upd_range TSRANGE;
    v_rec       RECORD;
    v_id        INTEGER;
BEGIN
    IF p_upd_vs IS NULL OR p_upd_ve IS NULL OR p_upd_vs >= p_upd_ve THEN
        RAISE EXCEPTION 'Invalid update interval: vs (%) must be strictly before ve (%)', p_upd_vs, p_upd_ve;
    END IF;

    v_upd_range := tsrange(p_upd_vs, p_upd_ve, '[)');

    FOR v_rec IN
        SELECT * FROM careunit_stays_vt c
        WHERE c.subject_id = p_subject_id
          AND c.valid_period && v_upd_range
        ORDER BY c.vs
    LOOP
        DELETE FROM careunit_stays_vt c WHERE c.transfer_id = v_rec.transfer_id;

        -- Left unchanged remnant [v_rec.vs, p_upd_vs)
        IF v_rec.vs < p_upd_vs THEN
            INSERT INTO careunit_stays_vt (transfer_id, subject_id, hadm_id, eventtype, careunit, vs, ve)
            VALUES (v_rec.transfer_id, v_rec.subject_id, v_rec.hadm_id, v_rec.eventtype, v_rec.careunit, v_rec.vs, p_upd_vs);

            segment_role := 'PRESERVED_PREFIX';
            transfer_id  := v_rec.transfer_id;
            subject_id   := v_rec.subject_id;
            hadm_id      := v_rec.hadm_id;
            eventtype    := v_rec.eventtype;
            careunit     := v_rec.careunit;
            vs           := v_rec.vs;
            ve           := p_upd_vs;
            RETURN NEXT;
        END IF;

        -- Updated intersection slice [GREATEST(v_rec.vs, p_upd_vs), LEAST(v_rec.ve, p_upd_ve))
        v_id := CASE
            WHEN v_rec.vs >= p_upd_vs THEN v_rec.transfer_id
            ELSE nextval('seq_careunit_transfer_id')
        END;
        INSERT INTO careunit_stays_vt (transfer_id, subject_id, hadm_id, eventtype, careunit, vs, ve)
        VALUES (
            v_id,
            v_rec.subject_id,
            v_rec.hadm_id,
            p_new_eventtype,
            p_new_careunit,
            GREATEST(v_rec.vs, p_upd_vs),
            LEAST(v_rec.ve, p_upd_ve)
        );

        segment_role := 'UPDATED_SLICE';
        transfer_id  := v_id;
        subject_id   := v_rec.subject_id;
        hadm_id      := v_rec.hadm_id;
        eventtype    := p_new_eventtype;
        careunit     := p_new_careunit;
        vs           := GREATEST(v_rec.vs, p_upd_vs);
        ve           := LEAST(v_rec.ve, p_upd_ve);
        RETURN NEXT;

        -- Right unchanged remnant [p_upd_ve, v_rec.ve)
        IF v_rec.ve > p_upd_ve THEN
            v_id := nextval('seq_careunit_transfer_id');
            INSERT INTO careunit_stays_vt (transfer_id, subject_id, hadm_id, eventtype, careunit, vs, ve)
            VALUES (v_id, v_rec.subject_id, v_rec.hadm_id, v_rec.eventtype, v_rec.careunit, p_upd_ve, v_rec.ve);

            segment_role := 'PRESERVED_SUFFIX';
            transfer_id  := v_id;
            subject_id   := v_rec.subject_id;
            hadm_id      := v_rec.hadm_id;
            eventtype    := v_rec.eventtype;
            careunit     := v_rec.careunit;
            vs           := p_upd_ve;
            ve           := v_rec.ve;
            RETURN NEXT;
        END IF;
    END LOOP;
END;
$$;

-- -----------------------------------------------------------------------------
-- 3. Sequenced Valid-Time DELETE for careunit_stays_vt
--    Removes [p_del_vs, p_del_ve) from valid-time history; trims or splits
--    overlapping intervals cleanly.
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION vt_delete_careunit_stay(
    p_subject_id INTEGER,
    p_del_vs     TIMESTAMP,
    p_del_ve     TIMESTAMP
)
RETURNS TABLE (
    action      TEXT,
    transfer_id INTEGER,
    subject_id  INTEGER,
    careunit    VARCHAR(100),
    vs          TIMESTAMP,
    ve          TIMESTAMP
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_del_range TSRANGE;
    v_rec       RECORD;
    v_new_id    INTEGER;
BEGIN
    IF p_del_vs IS NULL OR p_del_ve IS NULL OR p_del_vs >= p_del_ve THEN
        RAISE EXCEPTION 'Invalid delete interval: vs (%) must be strictly before ve (%)', p_del_vs, p_del_ve;
    END IF;

    v_del_range := tsrange(p_del_vs, p_del_ve, '[)');

    FOR v_rec IN
        SELECT * FROM careunit_stays_vt c
        WHERE c.subject_id = p_subject_id
          AND c.valid_period && v_del_range
        ORDER BY c.vs
    LOOP
        DELETE FROM careunit_stays_vt c WHERE c.transfer_id = v_rec.transfer_id;

        IF v_rec.vs >= p_del_vs AND v_rec.ve <= p_del_ve THEN
            action      := 'DELETED_COMPLETELY';
            transfer_id := v_rec.transfer_id;
            subject_id  := v_rec.subject_id;
            careunit    := v_rec.careunit;
            vs          := v_rec.vs;
            ve          := v_rec.ve;
            RETURN NEXT;
            CONTINUE;
        END IF;

        IF v_rec.vs < p_del_vs THEN
            INSERT INTO careunit_stays_vt (transfer_id, subject_id, hadm_id, eventtype, careunit, vs, ve)
            VALUES (v_rec.transfer_id, v_rec.subject_id, v_rec.hadm_id, v_rec.eventtype, v_rec.careunit, v_rec.vs, p_del_vs);

            action      := CASE WHEN v_rec.ve > p_del_ve THEN 'SPLIT_LEFT_RETAINED' ELSE 'TRIMMED_RIGHT' END;
            transfer_id := v_rec.transfer_id;
            subject_id  := v_rec.subject_id;
            careunit    := v_rec.careunit;
            vs          := v_rec.vs;
            ve          := p_del_vs;
            RETURN NEXT;
        END IF;

        IF v_rec.ve > p_del_ve THEN
            v_new_id := CASE WHEN v_rec.vs < p_del_vs THEN nextval('seq_careunit_transfer_id') ELSE v_rec.transfer_id END;
            INSERT INTO careunit_stays_vt (transfer_id, subject_id, hadm_id, eventtype, careunit, vs, ve)
            VALUES (v_new_id, v_rec.subject_id, v_rec.hadm_id, v_rec.eventtype, v_rec.careunit, p_del_ve, v_rec.ve);

            action      := CASE WHEN v_rec.vs < p_del_vs THEN 'SPLIT_RIGHT_RETAINED' ELSE 'TRIMMED_LEFT' END;
            transfer_id := v_new_id;
            subject_id  := v_rec.subject_id;
            careunit    := v_rec.careunit;
            vs          := p_del_ve;
            ve          := v_rec.ve;
            RETURN NEXT;
        END IF;
    END LOOP;
END;
$$;

-- -----------------------------------------------------------------------------
-- 4. Valid-Time DML for prescriptions_vt (Insert, Update Dose, Delete Period)
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION vt_insert_prescription(
    p_subject_id   INTEGER,
    p_hadm_id      INTEGER,
    p_pharmacy_id  BIGINT,
    p_drug         VARCHAR(150),
    p_drug_type    VARCHAR(20),
    p_dose_val_rx  VARCHAR(60),
    p_dose_unit_rx VARCHAR(40),
    p_route        VARCHAR(40),
    p_vs           TIMESTAMP,
    p_ve           TIMESTAMP
)
RETURNS TABLE (
    action   TEXT,
    rx_id    BIGINT,
    drug     VARCHAR(150),
    dose     TEXT,
    vs       TIMESTAMP,
    ve       TIMESTAMP
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_existing_id BIGINT;
    v_new_id      BIGINT;
BEGIN
    IF p_vs IS NULL OR p_ve IS NULL OR p_vs >= p_ve THEN
        RAISE EXCEPTION 'Invalid valid-time interval: vs (%) must be strictly before ve (%)', p_vs, p_ve;
    END IF;

    SELECT p.rx_id INTO v_existing_id
    FROM prescriptions_vt p
    WHERE p.subject_id = p_subject_id
      AND p.hadm_id = p_hadm_id
      AND p.drug = p_drug
      AND COALESCE(p.dose_val_rx, '') = COALESCE(p_dose_val_rx, '')
      AND p.valid_period = tsrange(p_vs, p_ve, '[)')
    LIMIT 1;

    IF v_existing_id IS NOT NULL THEN
        RETURN QUERY
        SELECT 'NOOP_ALREADY_EXISTS'::TEXT, p.rx_id, p.drug,
               TRIM(COALESCE(p.dose_val_rx, '') || ' ' || COALESCE(p.dose_unit_rx, '')), p.vs, p.ve
        FROM prescriptions_vt p WHERE p.rx_id = v_existing_id;
        RETURN;
    END IF;

    INSERT INTO prescriptions_vt (subject_id, hadm_id, pharmacy_id, drug, drug_type, dose_val_rx, dose_unit_rx, route, vs, ve)
    VALUES (p_subject_id, p_hadm_id, p_pharmacy_id, p_drug, p_drug_type, p_dose_val_rx, p_dose_unit_rx, p_route, p_vs, p_ve)
    RETURNING prescriptions_vt.rx_id INTO v_new_id;

    RETURN QUERY
    SELECT 'INSERTED'::TEXT, p.rx_id, p.drug,
           TRIM(COALESCE(p.dose_val_rx, '') || ' ' || COALESCE(p.dose_unit_rx, '')), p.vs, p.ve
    FROM prescriptions_vt p WHERE p.rx_id = v_new_id;
END;
$$;

CREATE OR REPLACE FUNCTION vt_update_prescription_dose(
    p_subject_id    INTEGER,
    p_drug          VARCHAR(150),
    p_new_dose_val  VARCHAR(60),
    p_new_dose_unit VARCHAR(40),
    p_upd_vs        TIMESTAMP,
    p_upd_ve        TIMESTAMP
)
RETURNS TABLE (
    segment_role TEXT,
    rx_id        BIGINT,
    drug         VARCHAR(150),
    dose_val_rx  VARCHAR(60),
    dose_unit_rx VARCHAR(40),
    vs           TIMESTAMP,
    ve           TIMESTAMP
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_upd_range TSRANGE;
    v_rec       RECORD;
    v_new_id    BIGINT;
BEGIN
    IF p_upd_vs IS NULL OR p_upd_ve IS NULL OR p_upd_vs >= p_upd_ve THEN
        RAISE EXCEPTION 'Invalid update interval: vs (%) must be strictly before ve (%)', p_upd_vs, p_upd_ve;
    END IF;

    v_upd_range := tsrange(p_upd_vs, p_upd_ve, '[)');

    FOR v_rec IN
        SELECT * FROM prescriptions_vt p
        WHERE p.subject_id = p_subject_id
          AND p.drug = p_drug
          AND p.valid_period && v_upd_range
        ORDER BY p.vs, p.rx_id
    LOOP
        DELETE FROM prescriptions_vt p WHERE p.rx_id = v_rec.rx_id;

        IF v_rec.vs < p_upd_vs THEN
            INSERT INTO prescriptions_vt (subject_id, hadm_id, pharmacy_id, drug, drug_type, dose_val_rx, dose_unit_rx, route, vs, ve)
            VALUES (v_rec.subject_id, v_rec.hadm_id, v_rec.pharmacy_id, v_rec.drug, v_rec.drug_type, v_rec.dose_val_rx, v_rec.dose_unit_rx, v_rec.route, v_rec.vs, p_upd_vs)
            RETURNING prescriptions_vt.rx_id INTO v_new_id;

            segment_role := 'PRESERVED_PREFIX'; rx_id := v_new_id; drug := v_rec.drug;
            dose_val_rx := v_rec.dose_val_rx; dose_unit_rx := v_rec.dose_unit_rx;
            vs := v_rec.vs; ve := p_upd_vs;
            RETURN NEXT;
        END IF;

        INSERT INTO prescriptions_vt (subject_id, hadm_id, pharmacy_id, drug, drug_type, dose_val_rx, dose_unit_rx, route, vs, ve)
        VALUES (
            v_rec.subject_id, v_rec.hadm_id, v_rec.pharmacy_id, v_rec.drug, v_rec.drug_type,
            p_new_dose_val, p_new_dose_unit, v_rec.route,
            GREATEST(v_rec.vs, p_upd_vs), LEAST(v_rec.ve, p_upd_ve)
        )
        RETURNING prescriptions_vt.rx_id INTO v_new_id;

        segment_role := 'UPDATED_SLICE'; rx_id := v_new_id; drug := v_rec.drug;
        dose_val_rx := p_new_dose_val; dose_unit_rx := p_new_dose_unit;
        vs := GREATEST(v_rec.vs, p_upd_vs); ve := LEAST(v_rec.ve, p_upd_ve);
        RETURN NEXT;

        IF v_rec.ve > p_upd_ve THEN
            INSERT INTO prescriptions_vt (subject_id, hadm_id, pharmacy_id, drug, drug_type, dose_val_rx, dose_unit_rx, route, vs, ve)
            VALUES (v_rec.subject_id, v_rec.hadm_id, v_rec.pharmacy_id, v_rec.drug, v_rec.drug_type, v_rec.dose_val_rx, v_rec.dose_unit_rx, v_rec.route, p_upd_ve, v_rec.ve)
            RETURNING prescriptions_vt.rx_id INTO v_new_id;

            segment_role := 'PRESERVED_SUFFIX'; rx_id := v_new_id; drug := v_rec.drug;
            dose_val_rx := v_rec.dose_val_rx; dose_unit_rx := v_rec.dose_unit_rx;
            vs := p_upd_ve; ve := v_rec.ve;
            RETURN NEXT;
        END IF;
    END LOOP;
END;
$$;

CREATE OR REPLACE FUNCTION vt_delete_prescription(
    p_subject_id INTEGER,
    p_drug       VARCHAR(150),
    p_del_vs     TIMESTAMP,
    p_del_ve     TIMESTAMP
)
RETURNS TABLE (
    action TEXT,
    rx_id  BIGINT,
    drug   VARCHAR(150),
    vs     TIMESTAMP,
    ve     TIMESTAMP
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_del_range TSRANGE;
    v_rec       RECORD;
    v_new_id    BIGINT;
BEGIN
    IF p_del_vs IS NULL OR p_del_ve IS NULL OR p_del_vs >= p_del_ve THEN
        RAISE EXCEPTION 'Invalid delete interval: vs (%) must be strictly before ve (%)', p_del_vs, p_del_ve;
    END IF;

    v_del_range := tsrange(p_del_vs, p_del_ve, '[)');

    FOR v_rec IN
        SELECT * FROM prescriptions_vt p
        WHERE p.subject_id = p_subject_id
          AND p.drug = p_drug
          AND p.valid_period && v_del_range
        ORDER BY p.vs, p.rx_id
    LOOP
        DELETE FROM prescriptions_vt p WHERE p.rx_id = v_rec.rx_id;

        IF v_rec.vs >= p_del_vs AND v_rec.ve <= p_del_ve THEN
            action := 'DELETED_COMPLETELY'; rx_id := v_rec.rx_id; drug := v_rec.drug;
            vs := v_rec.vs; ve := v_rec.ve;
            RETURN NEXT;
            CONTINUE;
        END IF;

        IF v_rec.vs < p_del_vs THEN
            INSERT INTO prescriptions_vt (subject_id, hadm_id, pharmacy_id, drug, drug_type, dose_val_rx, dose_unit_rx, route, vs, ve)
            VALUES (v_rec.subject_id, v_rec.hadm_id, v_rec.pharmacy_id, v_rec.drug, v_rec.drug_type, v_rec.dose_val_rx, v_rec.dose_unit_rx, v_rec.route, v_rec.vs, p_del_vs)
            RETURNING prescriptions_vt.rx_id INTO v_new_id;

            action := CASE WHEN v_rec.ve > p_del_ve THEN 'SPLIT_LEFT_RETAINED' ELSE 'TRIMMED_RIGHT' END;
            rx_id := v_new_id; drug := v_rec.drug; vs := v_rec.vs; ve := p_del_vs;
            RETURN NEXT;
        END IF;

        IF v_rec.ve > p_del_ve THEN
            INSERT INTO prescriptions_vt (subject_id, hadm_id, pharmacy_id, drug, drug_type, dose_val_rx, dose_unit_rx, route, vs, ve)
            VALUES (v_rec.subject_id, v_rec.hadm_id, v_rec.pharmacy_id, v_rec.drug, v_rec.drug_type, v_rec.dose_val_rx, v_rec.dose_unit_rx, v_rec.route, p_del_ve, v_rec.ve)
            RETURNING prescriptions_vt.rx_id INTO v_new_id;

            action := CASE WHEN v_rec.vs < p_del_vs THEN 'SPLIT_RIGHT_RETAINED' ELSE 'TRIMMED_LEFT' END;
            rx_id := v_new_id; drug := v_rec.drug; vs := p_del_ve; ve := v_rec.ve;
            RETURN NEXT;
        END IF;
    END LOOP;
END;
$$;
