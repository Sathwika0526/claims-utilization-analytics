"""
Build the analysis database
============================

Loads the Parquet extracts in ``data/`` into a DuckDB database file and applies
the schema/views in ``sql/00_schema.sql``. Idempotent -- safe to re-run.

Usage:
    python src/build_database.py --db warehouse.duckdb --data data
"""

from __future__ import annotations

import argparse
import os
import sys

import duckdb


def build(db_path: str, data_dir: str, schema_file: str) -> None:
    required = ["patients.parquet", "eligibility.parquet", "claims.parquet"]
    missing = [f for f in required if not os.path.exists(os.path.join(data_dir, f))]
    if missing:
        sys.exit(
            f"Missing data files: {missing}\n"
            f"Run: python src/generate_synthetic_data.py first."
        )

    con = duckdb.connect(db_path)
    print(f"Loading Parquet extracts from {data_dir}/ ...")
    for name in ("patients", "eligibility", "claims"):
        con.execute(
            f"CREATE OR REPLACE TABLE {name} AS "
            f"SELECT * FROM read_parquet('{data_dir}/{name}.parquet')"
        )
        n = con.execute(f"SELECT COUNT(*) FROM {name}").fetchone()[0]
        print(f"  {name:<12} {n:>12,} rows")

    print(f"Applying schema from {schema_file} ...")
    with open(schema_file) as fh:
        con.execute(fh.read())

    con.close()
    print(f"Database ready: {db_path}")


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--db", default="warehouse.duckdb")
    ap.add_argument("--data", default="data")
    ap.add_argument("--schema", default="sql/00_schema.sql")
    args = ap.parse_args()
    build(args.db, args.data, args.schema)


if __name__ == "__main__":
    main()
