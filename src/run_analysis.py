"""
Run the utilization analyses
=============================

Executes every numbered analysis in ``sql/`` (01..NN) against the DuckDB
warehouse, prints a readable summary to the console, and writes each result set
to ``outputs/<name>.csv``. Also emits a small ``outputs/summary.md`` recap.

Usage:
    python src/run_analysis.py --db warehouse.duckdb
"""

from __future__ import annotations

import argparse
import glob
import os

import duckdb
import pandas as pd

pd.set_option("display.width", 160)
pd.set_option("display.max_columns", 30)


def analysis_files(sql_dir: str) -> list[str]:
    # Numbered analyses only -- 00_schema is applied by build_database.
    files = sorted(glob.glob(os.path.join(sql_dir, "[0-9][0-9]_*.sql")))
    return [f for f in files if not os.path.basename(f).startswith("00_")]


def run(db_path: str, sql_dir: str, out_dir: str) -> None:
    os.makedirs(out_dir, exist_ok=True)
    con = duckdb.connect(db_path, read_only=True)

    summary_lines = ["# Utilization Analysis -- Results Summary\n"]
    for path in analysis_files(sql_dir):
        name = os.path.splitext(os.path.basename(path))[0]
        with open(path) as fh:
            query = fh.read()

        # Pull the human title from the second comment line of each file.
        title = name
        for line in query.splitlines():
            stripped = line.strip("- ").strip()
            if stripped and not stripped.startswith("=") and "sql" not in stripped.lower():
                title = stripped
                break

        df = con.execute(query).df()
        csv_path = os.path.join(out_dir, f"{name}.csv")
        df.to_csv(csv_path, index=False)

        print("\n" + "=" * 78)
        print(f"{name}  --  {title}")
        print("=" * 78)
        print(df.to_string(index=False))

        summary_lines.append(f"## {name} -- {title}\n")
        summary_lines.append(df.head(12).to_markdown(index=False))
        summary_lines.append("")

    con.close()
    with open(os.path.join(out_dir, "summary.md"), "w") as fh:
        fh.write("\n".join(summary_lines))
    print(f"\nAll results written to {out_dir}/ (CSV per analysis + summary.md)")


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--db", default="warehouse.duckdb")
    ap.add_argument("--sql", default="sql")
    ap.add_argument("--out", default="outputs")
    args = ap.parse_args()
    run(args.db, args.sql, args.out)


if __name__ == "__main__":
    main()
