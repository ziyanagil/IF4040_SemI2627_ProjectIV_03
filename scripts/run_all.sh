#!/usr/bin/env bash
set -euo pipefail

# Run all SQL scripts against a PostgreSQL database (defaults to postgres://localhost/project4_temporal)
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
PSQL_BIN="${PSQL_BIN:-/opt/homebrew/opt/postgresql@17/bin/psql}"
DB_NAME="${DB_NAME:-project4_temporal}"
PG_HOST="${PG_HOST:-localhost}"
PG_PORT="${PG_PORT:-5432}"
PG_USER="${PG_USER:-${USER}}"

cd "${PROJECT_DIR}"
mkdir -p output

echo "[1/6] Loading DDL..."
"${PSQL_BIN}" -h "${PG_HOST}" -p "${PG_PORT}" -U "${PG_USER}" -d "${DB_NAME}" -v ON_ERROR_STOP=1 -f sql/01_ddl.sql

echo "[2/6] Loading MIMIC-IV Demo CSV data..."
"${PSQL_BIN}" -h "${PG_HOST}" -p "${PG_PORT}" -U "${PG_USER}" -d "${DB_NAME}" -v ON_ERROR_STOP=1 -f sql/02_load_data.sql

echo "[3/6] Installing Allen's 13 interval predicates..."
"${PSQL_BIN}" -h "${PG_HOST}" -p "${PG_PORT}" -U "${PG_USER}" -d "${DB_NAME}" -v ON_ERROR_STOP=1 -f sql/03_allen_predicates.sql

echo "[4/6] Installing Valid-Time DML functions..."
"${PSQL_BIN}" -h "${PG_HOST}" -p "${PG_PORT}" -U "${PG_USER}" -d "${DB_NAME}" -v ON_ERROR_STOP=1 -f sql/04_temporal_dml.sql

echo "[5/6] Installing Temporal Relational Algebra & Coalesce functions..."
"${PSQL_BIN}" -h "${PG_HOST}" -p "${PG_PORT}" -U "${PG_USER}" -d "${DB_NAME}" -v ON_ERROR_STOP=1 -f sql/05_temporal_algebra.sql

echo "[6/6] Running verification queries and saving output/test_results.txt..."
"${PSQL_BIN}" -h "${PG_HOST}" -p "${PG_PORT}" -U "${PG_USER}" -d "${DB_NAME}" -v ON_ERROR_STOP=1 -f sql/06_test_queries.sql | tee output/test_results.txt

echo "Done! Results saved to ${PROJECT_DIR}/output/test_results.txt"
