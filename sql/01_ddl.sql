-- =============================================================================
-- IF4040 Pemodelan Data Lanjut - Project IV: Temporal Database (Valid Time)
-- 01_ddl.sql: Extensions, Custom Types, Valid-Time Schema, Indexes & Constraints
-- Representational Model: 1D Valid-Time Snodgrass Tuple-Timestamped Scheme (1NF)
--                         enhanced with PostgreSQL TSRANGE & GiST constraints
-- =============================================================================

CREATE EXTENSION IF NOT EXISTS btree_gist;

DROP SCHEMA IF EXISTS clinical_vt CASCADE;
CREATE SCHEMA clinical_vt;
SET search_path TO clinical_vt, public;

-- -----------------------------------------------------------------------------
-- Custom Composite Type: vt_period (explicit valid-time interval [vs, ve))
-- -----------------------------------------------------------------------------
CREATE TYPE vt_period AS (
    vs TIMESTAMP,
    ve TIMESTAMP
);

CREATE OR REPLACE FUNCTION make_vt_period(p_vs TIMESTAMP, p_ve TIMESTAMP)
RETURNS vt_period
LANGUAGE sql
IMMUTABLE STRICT
AS $$
    SELECT CASE
        WHEN p_vs < p_ve THEN ROW(p_vs, p_ve)::clinical_vt.vt_period
        ELSE NULL::clinical_vt.vt_period
    END;
$$;

CREATE OR REPLACE FUNCTION vt_to_tsrange(p vt_period)
RETURNS TSRANGE
LANGUAGE sql
IMMUTABLE STRICT
AS $$
    SELECT tsrange(p.vs, p.ve, '[)');
$$;

CREATE OR REPLACE FUNCTION tsrange_to_vt(r TSRANGE)
RETURNS vt_period
LANGUAGE sql
IMMUTABLE STRICT
AS $$
    SELECT ROW(lower(r), upper(r))::clinical_vt.vt_period;
$$;

-- -----------------------------------------------------------------------------
-- 1. Snapshot Reference Relation: patients
-- -----------------------------------------------------------------------------
CREATE TABLE patients (
    subject_id        INTEGER PRIMARY KEY,
    gender            CHAR(1) NOT NULL CHECK (gender IN ('M', 'F')),
    anchor_age        INTEGER NOT NULL CHECK (anchor_age >= 0),
    anchor_year       INTEGER NOT NULL,
    anchor_year_group VARCHAR(20) NOT NULL,
    dod               DATE NULL
);

-- -----------------------------------------------------------------------------
-- 2. Valid-Time Relation: admissions_vt (Hospital Admissions)
--    R = (hadm_id, subject_id, ..., vs, ve) + generated TSRANGE valid_period
-- -----------------------------------------------------------------------------
CREATE TABLE admissions_vt (
    hadm_id              INTEGER PRIMARY KEY,
    subject_id           INTEGER NOT NULL REFERENCES patients(subject_id),
    admission_type       VARCHAR(40) NOT NULL,
    admission_location   VARCHAR(60),
    discharge_location   VARCHAR(60),
    insurance            VARCHAR(30),
    hospital_expire_flag SMALLINT NOT NULL DEFAULT 0,
    vs                   TIMESTAMP NOT NULL,
    ve                   TIMESTAMP NOT NULL,
    valid_period         TSRANGE GENERATED ALWAYS AS (tsrange(vs, ve, '[)')) STORED,
    CONSTRAINT chk_admissions_vt_valid CHECK (vs < ve),
    CONSTRAINT excl_admissions_no_overlap EXCLUDE USING gist (
        subject_id WITH =,
        valid_period WITH &&
    )
);

CREATE INDEX idx_admissions_vt_period ON admissions_vt USING gist (valid_period);
CREATE INDEX idx_admissions_vt_subject ON admissions_vt (subject_id);

-- -----------------------------------------------------------------------------
-- 3. Valid-Time Relation: careunit_stays_vt (Ward / Care-Unit Transfers)
--    Models each continuous care-unit interval [intime, outtime)
-- -----------------------------------------------------------------------------
CREATE TABLE careunit_stays_vt (
    transfer_id  INTEGER PRIMARY KEY,
    subject_id   INTEGER NOT NULL REFERENCES patients(subject_id),
    hadm_id      INTEGER NULL REFERENCES admissions_vt(hadm_id),
    eventtype    VARCHAR(20) NOT NULL,
    careunit     VARCHAR(100) NOT NULL,
    vs           TIMESTAMP NOT NULL,
    ve           TIMESTAMP NOT NULL,
    valid_period TSRANGE GENERATED ALWAYS AS (tsrange(vs, ve, '[)')) STORED,
    CONSTRAINT chk_careunit_vt_valid CHECK (vs < ve),
    CONSTRAINT excl_careunit_no_overlap EXCLUDE USING gist (
        subject_id WITH =,
        valid_period WITH &&
    )
);

CREATE INDEX idx_careunit_vt_period ON careunit_stays_vt USING gist (valid_period);
CREATE INDEX idx_careunit_vt_subj_unit ON careunit_stays_vt (subject_id, careunit);

-- -----------------------------------------------------------------------------
-- 4. Valid-Time Relation: icu_stays_vt (Intensive Care Unit Stays)
-- -----------------------------------------------------------------------------
CREATE TABLE icu_stays_vt (
    stay_id        INTEGER PRIMARY KEY,
    subject_id     INTEGER NOT NULL REFERENCES patients(subject_id),
    hadm_id        INTEGER NOT NULL REFERENCES admissions_vt(hadm_id),
    first_careunit VARCHAR(100) NOT NULL,
    last_careunit  VARCHAR(100) NOT NULL,
    vs             TIMESTAMP NOT NULL,
    ve             TIMESTAMP NOT NULL,
    valid_period   TSRANGE GENERATED ALWAYS AS (tsrange(vs, ve, '[)')) STORED,
    CONSTRAINT chk_icu_vt_valid CHECK (vs < ve),
    CONSTRAINT excl_icu_no_overlap EXCLUDE USING gist (
        subject_id WITH =,
        valid_period WITH &&
    )
);

CREATE INDEX idx_icu_vt_period ON icu_stays_vt USING gist (valid_period);
CREATE INDEX idx_icu_vt_subject ON icu_stays_vt (subject_id);

-- -----------------------------------------------------------------------------
-- 5. Valid-Time Relation: prescriptions_vt (Medication Prescriptions)
--    Multiple concurrent medications allowed for the same patient.
-- -----------------------------------------------------------------------------
CREATE TABLE prescriptions_vt (
    rx_id        BIGSERIAL PRIMARY KEY,
    subject_id   INTEGER NOT NULL REFERENCES patients(subject_id),
    hadm_id      INTEGER NOT NULL REFERENCES admissions_vt(hadm_id),
    pharmacy_id  BIGINT NOT NULL,
    drug         VARCHAR(150) NOT NULL,
    drug_type    VARCHAR(20) NOT NULL,
    dose_val_rx  VARCHAR(60),
    dose_unit_rx VARCHAR(40),
    route        VARCHAR(40),
    vs           TIMESTAMP NOT NULL,
    ve           TIMESTAMP NOT NULL,
    valid_period TSRANGE GENERATED ALWAYS AS (tsrange(vs, ve, '[)')) STORED,
    CONSTRAINT chk_rx_vt_valid CHECK (vs < ve)
);

CREATE INDEX idx_rx_vt_period ON prescriptions_vt USING gist (valid_period);
CREATE INDEX idx_rx_vt_subj_drug ON prescriptions_vt (subject_id, drug);
CREATE INDEX idx_rx_vt_hadm ON prescriptions_vt (hadm_id);
