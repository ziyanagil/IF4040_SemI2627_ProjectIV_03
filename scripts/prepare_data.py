import csv
import gzip
from pathlib import Path

PROJECT_DIR = Path(__file__).resolve().parent.parent
MIMIC_DIR = PROJECT_DIR / "data" / "raw" / "mimic-iv-clinical-database-demo-2.2"
OUT_DIR = PROJECT_DIR / "data" / "extracted"


def read_gz_csv(rel_path: str) -> list[dict[str, str]]:
    path = MIMIC_DIR / rel_path
    with gzip.open(path, "rt", encoding="utf-8", newline="") as f:
        return list(csv.DictReader(f))


def write_csv(filename: str, fieldnames: list[str], rows: list[dict[str, object]]) -> int:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    out_path = OUT_DIR / filename
    with open(out_path, "w", encoding="utf-8", newline="") as f:
        writer = csv.DictWriter(f, fieldnames=fieldnames)
        writer.writeheader()
        writer.writerows(rows)
    return len(rows)


def main() -> None:
    patients_raw = read_gz_csv("hosp/patients.csv.gz")
    patients_rows = [
        {
            "subject_id": r["subject_id"],
            "gender": r["gender"],
            "anchor_age": r["anchor_age"],
            "anchor_year": r["anchor_year"],
            "anchor_year_group": r["anchor_year_group"],
            "dod": r["dod"],
        }
        for r in sorted(patients_raw, key=lambda x: int(x["subject_id"]))
    ]
    n_pat = write_csv(
        "patients.csv",
        ["subject_id", "gender", "anchor_age", "anchor_year", "anchor_year_group", "dod"],
        patients_rows,
    )

    adms_raw = read_gz_csv("hosp/admissions.csv.gz")
    adms_rows = [
        {
            "hadm_id": r["hadm_id"],
            "subject_id": r["subject_id"],
            "admission_type": r["admission_type"],
            "admission_location": r["admission_location"],
            "discharge_location": r["discharge_location"],
            "insurance": r["insurance"],
            "hospital_expire_flag": r["hospital_expire_flag"],
            "vs": r["admittime"],
            "ve": r["dischtime"],
        }
        for r in sorted(adms_raw, key=lambda x: (int(x["subject_id"]), x["admittime"]))
        if r["admittime"] and r["dischtime"] and r["admittime"] < r["dischtime"]
    ]
    n_adm = write_csv(
        "admissions_vt.csv",
        [
            "hadm_id",
            "subject_id",
            "admission_type",
            "admission_location",
            "discharge_location",
            "insurance",
            "hospital_expire_flag",
            "vs",
            "ve",
        ],
        adms_rows,
    )

    transfers_raw = read_gz_csv("hosp/transfers.csv.gz")
    careunit_rows = [
        {
            "transfer_id": r["transfer_id"],
            "subject_id": r["subject_id"],
            "hadm_id": r["hadm_id"],
            "eventtype": r["eventtype"],
            "careunit": r["careunit"],
            "vs": r["intime"],
            "ve": r["outtime"],
        }
        for r in sorted(transfers_raw, key=lambda x: (int(x["subject_id"]), x["intime"]))
        if r["intime"] and r["outtime"] and r["careunit"] and r["intime"] < r["outtime"]
    ]
    n_cu = write_csv(
        "careunit_stays_vt.csv",
        ["transfer_id", "subject_id", "hadm_id", "eventtype", "careunit", "vs", "ve"],
        careunit_rows,
    )

    icu_raw = read_gz_csv("icu/icustays.csv.gz")
    icu_rows = [
        {
            "stay_id": r["stay_id"],
            "subject_id": r["subject_id"],
            "hadm_id": r["hadm_id"],
            "first_careunit": r["first_careunit"],
            "last_careunit": r["last_careunit"],
            "vs": r["intime"],
            "ve": r["outtime"],
        }
        for r in sorted(icu_raw, key=lambda x: (int(x["subject_id"]), x["intime"]))
        if r["intime"] and r["outtime"] and r["intime"] < r["outtime"]
    ]
    n_icu = write_csv(
        "icu_stays_vt.csv",
        ["stay_id", "subject_id", "hadm_id", "first_careunit", "last_careunit", "vs", "ve"],
        icu_rows,
    )

    rx_raw = read_gz_csv("hosp/prescriptions.csv.gz")
    rx_rows = []
    skipped_rx = 0
    for idx, r in enumerate(
        sorted(rx_raw, key=lambda x: (int(x["subject_id"]), x["starttime"], x["drug"])),
        start=1,
    ):
        if not r["starttime"] or not r["stoptime"] or r["starttime"] >= r["stoptime"]:
            skipped_rx += 1
            continue
        rx_rows.append(
            {
                "rx_id": idx,
                "subject_id": r["subject_id"],
                "hadm_id": r["hadm_id"],
                "pharmacy_id": r["pharmacy_id"],
                "drug": r["drug"],
                "drug_type": r["drug_type"],
                "dose_val_rx": r["dose_val_rx"],
                "dose_unit_rx": r["dose_unit_rx"],
                "route": r["route"],
                "vs": r["starttime"],
                "ve": r["stoptime"],
            }
        )
    for i, row in enumerate(rx_rows, start=1):
        row["rx_id"] = i
    n_rx = write_csv(
        "prescriptions_vt.csv",
        [
            "rx_id",
            "subject_id",
            "hadm_id",
            "pharmacy_id",
            "drug",
            "drug_type",
            "dose_val_rx",
            "dose_unit_rx",
            "route",
            "vs",
            "ve",
        ],
        rx_rows,
    )

    print(
        f"Exported: patients={n_pat}, admissions_vt={n_adm}, "
        f"careunit_stays_vt={n_cu}, icu_stays_vt={n_icu}, "
        f"prescriptions_vt={n_rx} (skipped invalid/zero-length rx={skipped_rx})"
    )


if __name__ == "__main__":
    main()
